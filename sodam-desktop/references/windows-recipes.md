# 레시피 (Windows, 이 PC 기준)

표기: **[실측]** 이 PC에서 실행해 확인 / **[문서]** 공식 문서 근거(미실행).

**시험 창 주의:** §2~§4의 한 줄 명령은 응답을 그대로 화면에 내는 **문법 예시**다. 시험 창에는 그대로 쓰지 말고, §5처럼 응답을 변수에 받아 비교 결과만 출력한다(`references/app-profiles.md` "입력 섞임 대비").

## 1. 앱 이름으로 열기 [실측: 프리캐드]
`launch`는 "프리캐드" 같은 표시 이름을 못 쓰고 **실제 경로**가 필요하다.

0. 이미 켜져 있는지: `@((agent-desktop list-apps --app freecad.exe | ConvertFrom-Json).data.apps).Count`. 앱 목록은 **`data.apps`** 배열이다(항목: `name`, `pid`, `presentation`, `process_instance`). **`@($r.data).Count`로 세면 `data`가 객체 하나라 빈 결과도 항상 1이 나온다** [실측: 실사용에서 실제로 오판함]. 이미 있으면 새로 열지 않고 기존 것을 쓸지 사용자에게 묻는다. (`launch`는 기본적으로 켜진 앱에 붙는다 [문서])
1. 바로가기에서 경로 읽기. 사용자 바탕화면 **과 공용 바탕화면**을 먼저 본다. 사용자가 한글로 말해도(예: "프리캐드") 바로가기 이름은 영문일 수 있으니 영문·한글 이름을 모두 시도한다(PowerShell 인라인 명령에서는 한글 리터럴이 정상 동작 [실측]).
```powershell
$dirs = @([Environment]::GetFolderPath('Desktop'), 'C:\Users\Public\Desktop')
$found = Get-ChildItem $dirs -Filter '*.lnk' -ErrorAction SilentlyContinue | Where-Object { $_.BaseName -like '*FreeCAD*' -or $_.BaseName -like '*프리캐드*' }
foreach ($x in $found) { $s = (New-Object -ComObject WScript.Shell).CreateShortcut($x.FullName); $x.Name + ' -> ' + $s.TargetPath }
```
   - 바탕화면에 없으면 **시작 메뉴**를 본다(대부분의 앱은 여기에만 있다) [실측: 프리캐드가 여기서도 찾아짐]: 위 `$dirs`를 `@("$env:ProgramData\Microsoft\Windows\Start Menu\Programs", "$env:APPDATA\Microsoft\Windows\Start Menu\Programs")`로 바꾸고 `Get-ChildItem … -Recurse`로 같은 방식으로 찾는다.
   - 모든 `.lnk` 이름을 나열해 보여주지 않는다(개인정보). **못 찾으면** 사용자에게 설치 경로나 바로가기 이름을 묻는다.
   - 대상 경로가 비어 있으면(스토어 앱 등) 이 방법으로는 못 연다 → 사용자에게 알린다.
2. 열기: **1단계에서 읽은 경로 값을 그대로** 쓴다(이 문서의 예시 경로 `C:\Program Files\FreeCAD 1.1\bin\freecad.exe`는 이 PC의 한 예일 뿐, 버전 폴더가 다를 수 있다).
   - PowerShell: `agent-desktop launch 'C:\Program Files\FreeCAD 1.1\bin\freecad.exe'` (백슬래시 한 번)
   - Git Bash: `agent-desktop launch "C:\\Program Files\\FreeCAD 1.1\\bin\\freecad.exe"` (백슬래시 두 번 또는 `/` 슬래시) [실측: 두 번 방식 성공]
3. 반환 직후엔 `window`가 없을 수 있다 → `agent-desktop wait --event window-opened --app freecad.exe --timeout 60000` [실측: 성공]. 단 **창이 이미 열려 있으면 이 대기는 `TIMEOUT`이 된다**(기준 목록에 이미 있어서) [실측]. TIMEOUT은 "창이 안 뜸"이 아니므로, 다시 열기 전에 `list-windows`로 먼저 확인한다(이중 실행 방지). 직접 `Start-Process`로 띄운 창은 `wait` 대신 `list-windows`를 1초 간격으로 최대 30번(약 30~50초) 확인한다(뜨기 전에는 제목이 빈 숨은 창만 보일 수 있다 [실측 2026-11-26: 시험 창이 10~18초 뒤에 뜸]).
4. 앱을 연 직후 첫 화면에는 최근 파일 이름이 보일 수 있다. 읽으려면 결과를 **파일로 만들지 않고 변수에 받아** 통계만 본다. 프로세스가 사라졌으면 다시 열지 말고 사용자에게 알린다 [실측: 프리캐드가 측정 중 사라짐, 원인 미확인].

## 2. 읽기 (좁혀서)
```bash
# 전체 덤프는 화면에 출력하지 않고, 파일로도 저장하지 않는다(임시 폴더는 다른 계정도 읽고 바꿀 수 있다). 변수에 받아 필요한 것만 본다.
lw=$(agent-desktop list-windows --app freecad.exe 2>/dev/null)
snap=$(agent-desktop snapshot --window-id w-123 -i --compact --timeout-ms 30000 2>/dev/null)
# find 응답 원문(value 포함)은 화면에 내지 않는다. 필요한 필드(ref_id)만 내고, 해석 실패 시 원문 대신 고정 문구를 낸다(오류 출력도 숨긴다).
# 시험 창(소담 시험창)에는 find 를 쓰지 않는다(응답에 value 가 들어 있다).
agent-desktop find --window-id w-123 --role textfield --name "이름" --exact --first 2>/dev/null | python -c "import json,sys
try: print(json.load(sys.stdin)['data']['match']['ref_id'])
except Exception: print('해석 실패(원문 숨김)')"
# PowerShell(결과가 없거나 ok 가 아니거나 해석에 실패하면 항상 고정 문구): try { $r = (agent-desktop find --window-id w-123 --role textfield --name "이름" --exact --first 2>$null) | ConvertFrom-Json; if ($r.ok -eq $true -and $r.data.match.ref_id) { $r.data.match.ref_id } else { "결과 없음 또는 실패(원문 숨김)" } } catch { "해석 실패(원문 숨김)" }
```
- JSON 모양 [실측]: `list-windows`의 `data`는 **배열**이고 항목에 `id`, `title`, `pid`, `app_name`, `visible`이 있다. `find --first`는 `data.match`(안에 `ref_id`, `role`, `name`, `value`), 일반 `find`는 `data.matches[]`.
- 창 하나만 골라내기(다른 창 제목은 출력하지 않음) [실측]:
  - PowerShell: `@((agent-desktop list-windows --app powershell.exe | ConvertFrom-Json).data | Where-Object title -eq '소담 시험창')` — 항목이 하나여도 `@(...)`로 감싸 배열로 다룬다. 창 id는 `.id`. 제목만으로 첫 창을 고르지 말고 내가 띄운 프로세스 번호(`pid`)도 맞춘다(§5).
  - Git Bash: 파일 없이 변수로 처리하기 번거로우니 **PowerShell 방식을 쓴다**(해석 실패 시 원문이 나오지 않게 §5의 `Read-Ad`). 파일을 만들어야 하는 방식은 쓰지 않는다.
- 찾는 창이 없으면(0건) `--app` 이름을 바꿔 가며 계속 시도하지 않는다. 두 번 확인한 뒤 사용자에게 알린다.
- 앱 화면 안의 글자(상태줄·결과줄)는 `find --window-id … --text "결과"`로 읽는다. 응답에 **창 자체(role `window`)와 글자(role `statictext`)가 함께** 나오므로 `role == statictext`로 걸러 `name`을 쓴다. 글자 요소의 `ref_id`는 null이 정상(읽기 전용) [실측].
- `find` 응답의 `value`는 비어 있을 수 있다. 값 확인은 `get "<ref>" --property value` 또는 새 `snapshot`으로 한다.
- 창 개수 요약(앱 이름별, 제목 없이) [실측: 필터 적용 상태로 확인]: `(agent-desktop list-windows | ConvertFrom-Json).data | Where-Object visible | Group-Object app_name | ForEach-Object { $_.Name + ' ' + $_.Count }`. `--app` 없이 `list-windows`를 부르는 것은 가능하지만 출력은 이 집계로만 한다(파일로 저장하지 않는다). 최소화·숨김 창이 `visible`에서 어떻게 나오는지는 미측정.
- `-i --compact`가 기본. 큰 앱은 `--skeleton` 후 `--root @ref`로 내려간다 [문서].
- 첫 읽기가 얇은 크롬/Electron 앱은 `--timeout-ms 30000` [문서]. 최소화된 창은 `restore` 먼저 [문서].
- 이름 검색은 글자 라벨과 입력칸이 함께 나온다 → `--role` 병행 [실측].

## 3. 쓰기 (조용한 모드)
**ref는 `@스냅샷ID:eN` 한 쌍이다.** `snapshot`과 `find`를 부를 때마다 새 스냅샷 ID가 생기고 번호가 새로 매겨진다 [실측: 두 번의 `find`가 각각 `e1`을 돌려줬는데 서로 다른 요소였음]. 다른 호출에서 받은 번호를 섞어 쓰지 말고, 쓸 ref는 방금 받은 것 **전체 문자열**을 그대로 쓴다.
```bash
agent-desktop set-value "@<스냅샷ID>:e1" "홍길동"     # 한글 정상 [실측]
agent-desktop check "@<스냅샷ID>:e2"                  # 멱등 [실측]
agent-desktop set-value "@<스냅샷ID>:e3" "배"         # 콤보: select가 안 되면 이것 [실측: WinForms]
agent-desktop click "@<스냅샷ID>:e6"                  # delivered_unverified → 결과는 별도로 확인 [실측]
```
- PowerShell에서는 ref를 따옴표로 감싼다: `'@s8f3k2p9:e8'` [문서]. Git Bash에서는 `"@$ID:e1"` 처럼 변수를 쓸 때 큰따옴표.
- `STALE_REF`/`AMBIGUOUS_TARGET`이면 다시 스냅샷 [문서].
- **입력 크기·빈 값·잘못된 대상** [실측: 시험 창의 WinForms 입력칸]:
  - 빈 값 `set-value ""`는 `INVALID_ARGS`(exit 2) → 비우려면 **`clear`**.
  - 특수문자(`; = " ' < > & | % ^`), 이모지, 줄바꿈 포함 글은 정상(`delivered_verified`).
  - **한 번에 2,000자까지 정상, 3,000자부터 `APP_UNRESPONSIVE`**(한글·영문 동일)이고 **그 입력칸은 이후 모든 동작이 `AMBIGUOUS_TARGET`(`identity_not_unique`)으로 잠긴다**(`--timeout-ms`를 늘려도, `clear`로도 안 풀림). 앱을 닫고 다시 열어야 복구된다. 긴 글은 한 번에 넣지 말고 사용자에게 방법(직접 붙여넣기 등)을 묻는다. 다른 앱에서도 같은지는 미측정.
  - **`ACTION_FAILED`(`Post-action state does not match the requested change`, `delivered_unverified`, `retry: unsafe`)는 "안 됨"이 아니라 "확인 못 함"이다.** 진짜 실패(아래 없는 항목)일 수도 있고, 반영됐는데 확인이 어긋난 경우일 수도 있다. 같은 요청을 다시 보내기 전에 값을 **새로 읽는다** [실측 2026-11-21: 회귀 1회에서 콤보 `set-value`가 `ACTION_FAILED`였는데 값은 반영됐고, 이후 콤보 값이 시킨 적 없이 포도→배로 바뀌어 있었음. 같은 순서로 2회·총 10여 번 재현 실패 → 단발성, 원인 미확인(가능성: 시험 창 위에서의 사람 마우스 휠 같은 외부 입력)].
  - 콤보박스에 없는 항목 → `ACTION_FAILED`(조용한 성공이 아님, 값은 바뀌지 않음 [실측 재확인]). 체크박스 아닌 입력칸에 `check` → `ACTION_NOT_SUPPORTED`(`retry: safe`), 버튼에 `set-value` → `ACTION_NOT_SUPPORTED`, 버튼에 `toggle` → `ACTION_FAILED`(**`retry: unsafe`** → 다시 시도하지 말고 상태를 읽는다).
  - `@e1`처럼 스냅샷 ID 없는 ref → `INVALID_ARGS`, 없는 스냅샷 → `SNAPSHOT_NOT_FOUND`, 없는 창 id → `WINDOW_NOT_FOUND`, 없는 앱 → `APP_NOT_FOUND`(모두 `not_delivered`), 인자 누락 → exit 2. 닫힌 창의 낡은 ref → `WINDOW_NOT_FOUND`(`retry: safe`).
  - 암호칸에 넣은 비밀 값은 응답·스냅샷 어디에도 나오지 않는다(`secure`).
- **속도** [실측: 시험 창, 5회 중앙값]: `snapshot` 약 1.3초, `find` 약 1.0초, `set-value` 약 1.8초. 동작 하나에 `find`로 ref를 새로 받으면 약 3초이므로 4단계 작업은 약 12초를 예상한다.
- `type`·더블클릭·우클릭·드래그는 조용한 모드에서 거부된다 [실측: type]. 대안은 `set-value`. `type`은 ref만 받는다(`--window-id` 없음) [실측: `--help`].
- 저장 대화창 흐름(파일 → 다른 이름으로 저장 → 이름칸 `set-value` → 저장 클릭)은 저장 클릭 후 파일이 생기기까지 10초 넘게 걸릴 수 있어 `wait --window`로 제목 변화를 기다린다 [문서: 메모장 예]. 저장은 "실행 직전 1회 확인" 대상이다.

## 4. 확인과 정리
```bash
agent-desktop get "@<스냅샷ID>:e1" --property value     # text(기본)·value·title·bounds·role·states [실측: --help]. 값이 화면에 나오므로 시험 창에는 쓰지 않는다(§5)
agent-desktop is  "@<스냅샷ID>:e2" --property checked   # visible(기본)·enabled·checked·focused·expanded·selected [실측: --help]
agent-desktop wait --text "완료" --app <exe> --timeout 10000      # 고정 sleep 금지 [문서]
```
- 확인할 때는 **새로 읽는다**(새 `find`/`snapshot`). 한 스냅샷 안에서는 값이 바뀌어도 ref가 계속 유효했다 [실측: 사전 시험]. 그래도 UI가 크게 바뀌면(창이 열리고 닫힘, 목록 변경) 새 스냅샷이 안전하다.
- 앱 안의 효과는 가능하면 **독립 경로**로 확인한다(앱 화면의 결과줄, 파일이 생겼는지 등).
- 스냅샷 등은 파일로 만들지 않는다(변수에서 처리). 파일이 불가피한 상황이면 만들지 말고 사용자에게 알린다.
- 창 닫기: 전용 시험 창이 아니면 사용자에게 1회 확인한다. 제목줄 `닫기` 버튼은 `find --window-id <id> --role button --name "닫기" --exact --first`로 ref를 얻어 `click`한다 [실측: 시험 창 종료에 사용]. 응답이 `delivered_unverified`이고 `surfaces`에 `unclassified: ["sheet"]`가 보여도 정상일 수 있다.
- **닫혔는지 확인**: `list-windows --app <exe>`에서 그 창(id/제목)이 0건이면 닫힌 것이다 [실측]. `list-apps` 개수는 같은 이름의 다른 프로세스까지 세므로 기준으로 쓰지 않는다. 저장 확인창(시트)이 떴으면 창이 남는다 → 사용자에게 알린다.

## 5. PowerShell 완전 예제: 시험 창 [2026-11-27 안전판. 가짜 도구 환경에서 확인, **이 판은 실제 창 미실행**. 이전 판(원문 출력)은 실제 창에서 실행해 확인했었음]
ref는 쓸 때마다 `find`로 새로 받는다. 한글 리터럴은 인라인 명령에서 정상. 띄우기 전 알림과 "입력 섞임 대비"는 `references/app-profiles.md`.
```powershell
# 내가 -PassThru로 띄웠으면 그 프로세스 번호를 넣는다. 사용자가 띄워 번호를 모르면 0(시험 창이 정확히 1개일 때만 진행)
$myPid = 0
# 모든 호출은 이 함수로 한다. 응답을 해석하지 못하면 PowerShell 오류에 원문이 섞여 나오므로 고정 문구만 낸다.
function Read-Ad {
    $raw = & agent-desktop @args 2>$null   # 오류 출력(stderr)도 화면에 내지 않는다
    try { return (($raw -join "`n") | ConvertFrom-Json) } catch { throw '도구 응답을 해석하지 못함(원문 숨김)' }
}
$list = Read-Ad list-windows --app powershell.exe
if ($list.ok -ne $true) { throw '창 목록 조회 실패' }
$wins = @($list.data | Where-Object { $_.title -ceq '소담 시험창' -and ($myPid -eq 0 -or $_.pid -eq $myPid) })
if ($wins.Count -ne 1) { throw ('대상 시험 창이 정확히 1개가 아님: ' + $wins.Count) }
$id = $wins[0].id
function Get-Ref($role, $name) {
    $f = Read-Ad find --window-id $id --role $role --name $name --exact --first
    if ($f.ok -ne $true -or -not $f.data.match.ref_id) { throw ('요소를 못 찾음: ' + $role) }
    $f.data.match.ref_id
}
# 동작 응답은 출력하지 않는다(입력칸 값이 섞여 나올 수 있음). 실패하면 오류 코드만 내고 멈춘다.
function Invoke-Step($verb, $ref, $value) {
    if ($null -eq $value) { $x = Read-Ad $verb $ref } else { $x = Read-Ad $verb $ref $value }
    if ($x.ok -ne $true) { throw ($verb + ' 실패: ' + $x.error.code) }
}
# 결과줄은 변수에만 받고, 원문 대신 비교 결과만 출력한다. 다르면 멈춘다.
function Test-Line($label, $expected) {
    $r = Read-Ad find --window-id $id --text '결과'
    $hit = @($r.data.matches | Where-Object { $_.role -eq 'statictext' })
    $actual = ''
    if ($r.ok -eq $true -and $hit.Count -eq 1) { $actual = [string]$hit[0].name }
    if ($actual -ceq $expected) { return ($label + ' 일치: ' + $expected) }
    throw ($label + ' 불일치(원문 숨김): 실제 ' + $actual.Length + '자, 기대 ' + $expected.Length + '자')
}
Test-Line '누르기 전' '결과: -'
Invoke-Step 'set-value' (Get-Ref 'textfield' '이름') '박소담'
Invoke-Step 'check'     (Get-Ref 'checkbox'  '동의')
Invoke-Step 'set-value' (Get-Ref 'combobox'  '과일') '사과'
Invoke-Step 'click'     (Get-Ref 'button'    '확인')
Test-Line '누른 후' '결과: name=박소담;agree=True;combo=사과;pw_len=0;file=fail'   # 파일 없는 실사용이라 끝의 ;file=fail 이 나온다(시험이 끝난 뒤 파일 부재 확인까지 되면 의도한 미저장으로 확정)
```
- 끝의 `;file=fail`은 `-OutFile '""'`로 띄웠을 때의 정상 표시다. 단 시험 중에는 **잠정**으로만 보고, **세 시점(가 띄우기 전, 나 창이 뜬 뒤 입력하기 전, 다 시험이 끝나 프로세스가 끝난 뒤) 모두 기본 파일 두 개가 없다는 확인이 있어야 확정**한다(`references/app-profiles.md`). 파일 방식(회귀 점검)으로 띄웠다면 `;file=fail`이 없는 것이 정상이다.
- 시험 창의 수명은 시작 시각·프로세스 번호·창 번호로 기록하고, 끝난 뒤 그 프로세스가 끝났고 그 창이 0건인지 확인한다. 예상 밖으로 사라지거나 조회가 실패하면 **판정 불가**로 알린다.
- 이미 한 번 쓴 시험 창은 "누르기 전"이 `결과: -`가 아니라서 여기서 멈춘다. 창을 닫고 새로 띄우거나, 직전에 내가 넣어 알고 있는 결과줄을 기대값으로 넣는다.
- 반영이 늦어 "누른 후"가 한 번 어긋날 수 있다. 입력·클릭을 **다시 보내지 말고** 사용자에게 알린다.

## 6. 환경 주의 [실측]
- Git Bash에서 JSON을 파이썬으로 볼 때 한글: `python -X utf8 …`.
- Git Bash 경로(`/c/Users/…`)는 **Windows 파이썬이 열지 못한다**(FileNotFoundError). 상대경로나 `C:\…` 경로를 쓴다.
- 한글이 든 `.ps1` 파일은 ASCII로 쓰고 한글은 코드번호로 만든다(PowerShell 5.1이 BOM 없는 UTF-8을 CP949로 읽음). 실행은 `-ExecutionPolicy Bypass`를 해당 프로세스에만.
- `agent-desktop skills get …` 출력은 JSON 한 줄이다. 같은 명령 안에서 변수에 받아 `.data.content`를 꺼내 읽는다(파일로 저장했다 읽지 않는다. 임시 폴더는 다른 계정도 바꿀 수 있다).
- 소담 가드는 `명령 | 파이썬` 같은 파이프를 막은 적이 있다 → PowerShell에서 `ConvertFrom-Json`으로 변수에 받아 처리한다(파이프 대신, 파일 저장도 하지 않는다).
- Bash/PowerShell 호출마다 작업 폴더가 처음 위치로 돌아간다 → 절대경로 사용.
- **`PERM_DENIED` + `private file DACL grants an untrusted principal`** [실측 2026-11-21, CLI와 MCP `desktop_status` 둘 다 재현]: agent-desktop은 상태 폴더(`%USERPROFILE%\.agent-desktop`)의 접근 권한에 신뢰할 수 없는 계정이 있으면 거부한다. 이 PC는 홈 폴더 `C:\Users\PC`가 `CodexSandboxUsers`에 수정 권한을 상속시키고 `.agent-desktop`에도 같은 계정의 읽기 권한이 따로 붙어 있다. 누가·언제 붙였는지는 미확인(11-21 03:35까지는 정상 동작). **스스로 권한·환경변수를 바꾸지 말고 멈춰서 알린다.** 사용자가 고를 해결: ①`AGENT_DESKTOP_HOME`을 상속을 끊은 전용 폴더로 지정(2회차 실사용에서 `C:\Users\PC\AppData\Local\agent-desktop-state`를 만들어 `find`까지 동작 확인. 새 폴더도 상위에서 `CodexSandboxUsers` 권한을 상속받아 같은 오류가 나므로 상속을 끊고 본인 계정만 남겨야 통과). 명령 한 번에만 지정하면 일시적, 사용자 환경변수로 등록하면 새 터미널·새 세션부터 적용(MCP까지 적용되는지는 미확인). **2026-11-21 사용자 승인으로 사용자 환경변수 `AGENT_DESKTOP_HOME`을 위 전용 폴더로 등록함**(등록 후 `status` ok 확인). 이미 등록돼 있으면 같은 오류가 다시 날 때만 의심: 새 터미널에서 `echo $env:AGENT_DESKTOP_HOME`이 비어 있는지, 전용 폴더 권한에 `CodexSandboxUsers`가 다시 붙었는지(`icacls`로 읽기만) 확인하고 사용자에게 알린다 ②`.agent-desktop`의 `CodexSandboxUsers` 권한 제거(Codex가 다시 붙이거나 Codex에 영향이 있을 수 있어 비추천).
