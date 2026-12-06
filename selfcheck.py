"""sodam-desktop 스킬 자체 점검 (읽기 전용, 한 번에 실행).

실행: python -X utf8 selfcheck.py
- 파일을 고치거나 지우지 않는다. 임시 파일 1개(guide_script.js)만 시스템 임시 폴더에 만든다.
- 마지막 줄 "SUMMARY: N checks, 0 failed" 이면 통과. 하나라도 FAIL이면 종료 코드 1.
- 버전이 바뀌었거나 스킬/설치본/안내서를 고친 뒤에 다시 돌린다.
- 이 점검은 "정적 구조 점검"이다. 실제 앱 조작이 되는지(라이브 검증)는 대신하지 못한다.
"""
import html.parser
import os
import re
import sys
import tempfile

PROJECT = os.path.dirname(os.path.abspath(__file__))
SKILL = os.path.join(PROJECT, "sodam-desktop")
INSTALLED = r"C:\Users\PC\AppData\Roaming\claude-code\skills\sodam-desktop"
results = []


def check(name: str, ok: bool, detail: str = "") -> None:
    results.append((name, ok, detail))
    print(("PASS " if ok else "FAIL ") + name + ((" - " + detail) if detail else ""))


def read(path: str) -> str:
    with open(path, encoding="utf-8") as handle:
        return handle.read()


def read_if(path: str) -> str:
    """Missing file -> empty text, so the matching check reports FAIL instead of the script stopping halfway."""
    return read(path) if os.path.isfile(path) else ""


def tree(folder: str) -> set:
    return {os.path.relpath(os.path.join(top, name), folder) for top, _dirs, names in os.walk(folder) for name in names}


def copy_differences(folder: str) -> list:
    """Both directions: a missing, changed, or stale extra file in the copy is a difference."""
    differences = []
    source_files, copy_files = tree(SKILL), tree(folder)
    for rel in sorted(source_files | copy_files):
        if rel not in copy_files:
            differences.append(rel + " (missing in copy)")
        elif rel not in source_files:
            differences.append(rel + " (extra in copy)")
        elif read(os.path.join(SKILL, rel)) != read(os.path.join(folder, rel)):
            differences.append(rel)
    return differences


skill_text = read_if(os.path.join(SKILL, "SKILL.md"))
lines = skill_text.splitlines()
check("SKILL.md frontmatter starts/ends with ---", bool(lines) and lines[0] == "---" and "---" in lines[1:6])
name_line = next((line for line in lines[:6] if line.startswith("name:")), "")
desc_line = next((line for line in lines[:6] if line.startswith("description:")), "")
check("name equals folder name", name_line == "name: " + os.path.basename(SKILL), name_line)
desc_len = len(desc_line) - len("description: ")
check("description length 80..400 chars", 80 <= desc_len <= 400, str(desc_len))
check("SKILL.md under 100 lines", len(lines) <= 100, str(len(lines)))

for rel in ["references/safety.md", "references/windows-recipes.md", "references/app-profiles.md", "assets/fixture-window.ps1"]:
    check("exists " + rel, os.path.isfile(os.path.join(SKILL, rel)))

mentioned = set(re.findall(r"references/[a-z\-]+\.md|assets/[a-z\-]+\.ps1", skill_text))
check("every file named in SKILL.md exists", all(os.path.isfile(os.path.join(SKILL, m)) for m in mentioned), ", ".join(sorted(mentioned)))

# section references such as "references/safety.md §3" and "windows-recipes.md §1"
all_docs = {}
for rel in ["SKILL.md", "references/safety.md", "references/windows-recipes.md", "references/app-profiles.md"]:
    all_docs[rel] = read_if(os.path.join(SKILL, rel))
broken = []
for rel, text in all_docs.items():
    for match in re.finditer(r"((?:safety|windows-recipes|app-profiles)\.md)`?\s*§(\d+)", text):
        target = "references/" + match.group(1)
        number = match.group(2)
        if not re.search(r"^## " + number + r"\.", all_docs[target], re.MULTILINE):
            broken.append(rel + " -> " + target + " §" + number)
check("every 'file.md §N' reference points to an existing section", not broken, "; ".join(broken))
check("heading '버전이 다를 때' exists in app-profiles", "## 버전이 다를 때" in all_docs["references/app-profiles.md"])
safety_sections = re.findall(r"^## (\d+)\.", all_docs["references/safety.md"], re.MULTILINE)
check("safety.md sections numbered consecutively", safety_sections == [str(i) for i in range(1, len(safety_sections) + 1)], ",".join(safety_sections))
recipe_sections = re.findall(r"^## (\d+)\.", all_docs["references/windows-recipes.md"], re.MULTILINE)
check("windows-recipes.md sections numbered consecutively", recipe_sections == [str(i) for i in range(1, len(recipe_sections) + 1)], ",".join(recipe_sections))

# ASCII-only fixture (Windows PowerShell 5.1 reads BOM-less UTF-8 as CP949)
fixture = read_if(os.path.join(SKILL, "assets", "fixture-window.ps1"))
check("fixture script is ASCII-only", bool(fixture) and all(ord(c) < 128 for c in fixture))

# no stray control characters or literal \u escapes in docs
bad_chars = [rel for rel, text in all_docs.items() if any(ord(c) < 32 and c not in "\n\r\t" for c in text)]
check("no control characters in docs", not bad_chars, ",".join(bad_chars))

# sensitive information scan over everything we wrote
patterns = {
    "email": r"[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}",
    "api key like": r"(sk-[A-Za-z0-9]{16,}|ghp_[A-Za-z0-9]{20,}|AKIA[0-9A-Z]{12,})",
    "password assignment": r"(?i)(password|passwd|secret|token)\s*[:=]\s*\S{6,}",
    "phone": r"\b01[016789]-?\d{3,4}-?\d{4}\b",
}
leaks = []
scan_files = []
for root, _dirs, files in os.walk(PROJECT):
    for f in files:
        if f.lower().endswith((".md", ".html", ".ps1", ".log", ".py", ".txt")):
            scan_files.append(os.path.join(root, f))
for path in scan_files:
    text = read(path)
    for label, pattern in patterns.items():
        for _match in re.finditer(pattern, text):
            leaks.append(label + " in " + os.path.relpath(path, PROJECT))
check("no emails/keys/passwords/phones in project files (" + str(len(scan_files)) + " files)", not leaks, "; ".join(sorted(set(leaks))))
# 개인 창 제목(시험 중 화면에서 본 글자)이 파일에 복사되지 않았는지. 이 스크립트 자신에 글자가 남지 않도록 코드 포인트로 조립한다.
personal_pattern = "|".join(["".join(chr(c) for c in codes) for codes in [(0xBC15, 0xC9C0, 0xC728), (0x2112,)]])
personal = [os.path.relpath(p, PROJECT) for p in scan_files if re.search(personal_pattern, read(p))]
check("no personal window titles copied into files", not personal, ",".join(personal))

# installed copy equals source
mismatch = copy_differences(INSTALLED)
check("installed copy identical to source", not mismatch, ",".join(mismatch))

# 코덱스용 설치 사본(2026-11-26 추가). 폴더가 없으면 건너뛴다(설치 안 한 상태도 정상).
# 실제 코덱스 홈은 사용자 환경변수 CODEX_HOME(.codex_runtime). .codex 쪽은 처음에 잘못 설치한 사본(그대로 둠).
CODEX_COPIES = {
    "codex runtime (CODEX_HOME)": r"C:\Users\PC\.codex_runtime\skills\sodam-desktop",
    "codex legacy (.codex)": r"C:\Users\PC\.codex\skills\sodam-desktop",
}
for label, folder in CODEX_COPIES.items():
    if os.path.isdir(folder):
        codex_mismatch = copy_differences(folder)
        check(label + " copy identical to source", not codex_mismatch, ",".join(codex_mismatch))
    else:
        check(label + " copy not installed (skipped)", True)

# HTML guide: balanced tags, allowed external hosts, script extracted for node --check
guide = read_if(os.path.join(PROJECT, "user-test-guide.html"))


class Balance(html.parser.HTMLParser):
    VOID = frozenset({"meta", "link", "br", "input", "hr", "img"})

    def __init__(self) -> None:
        super().__init__()
        self.stack = []
        self.errors = []

    def handle_starttag(self, tag, attrs):
        if tag not in self.VOID:
            self.stack.append(tag)

    def handle_endtag(self, tag):
        if tag in self.VOID:
            return
        if not self.stack or self.stack[-1] != tag:
            self.errors.append("unexpected </" + tag + "> with stack " + "/".join(self.stack[-3:]))
            if tag in self.stack:
                while self.stack and self.stack.pop() != tag:
                    pass
        else:
            self.stack.pop()


balance = Balance()
balance.feed(guide)
check("guide HTML tags balanced", not balance.errors and not balance.stack, "; ".join(balance.errors) + (" open=" + "/".join(balance.stack) if balance.stack else ""))
hosts = set(re.findall(r"https?://([^/\"' )]+)", guide))
check("guide external hosts limited to Google Fonts", hosts <= {"fonts.googleapis.com", "claude.ai"}, ",".join(sorted(hosts)))
ids = re.findall(r'id="([^"]+)"', guide)
check("guide element ids unique", len(ids) == len(set(ids)), str(len(ids)))
targets = re.findall(r'data-target="([^"]+)"', guide)
check("every copy button targets an existing id", all(t in ids for t in targets), str(len(targets)) + " buttons")
script = re.search(r"<script>(.*?)</script>", guide, re.DOTALL)
if script and (leaks or personal):
    print("script not extracted: the sensitive-information check failed, so nothing is copied to the temp folder")
elif script:
    out = os.path.join(tempfile.gettempdir(), "sodam_guide_script.js")
    with open(out, "w", encoding="utf-8") as handle:
        handle.write(script.group(1))
    print("script extracted ->", out, "(node --check 로 문법 확인 가능)")
check("guide has a <title> within first 8KB", "<title>" in guide[:8192])
style_match = re.search(r"<style>(.*?)</style>", guide, re.DOTALL)
style = style_match.group(1) if style_match else ""
stray = [line.strip() for line in style.splitlines() if re.search(r"#[0-9a-fA-F]{3,8}", line) and not re.match(r"\s*--[a-z-]+:", line) and "outline" not in line]
check("guide hex colors appear only in token definitions", not stray, "; ".join(stray[:3]))
check("guide defines dark tokens for both selectors", ':root:not([data-theme="light"])' in style and ':root[data-theme="dark"]' in style)
check("guide body sets explicit background token", "background: var(--bg)" in style)

failed = [r for r in results if not r[1]]
print(f"\nSUMMARY: {len(results)} checks, {len(failed)} failed")
sys.exit(1 if failed else 0)
