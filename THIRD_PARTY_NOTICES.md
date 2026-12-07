# 외부 자료 고지 / Third-party notices

이 문서는 이 프로젝트가 **사용하거나 언급하는 외부 자료**와 그 라이선스를 정리합니다.
프로젝트 자체의 라이선스는 [LICENSE](LICENSE)(Apache-2.0)이고, 저작권 표시는 [NOTICE](NOTICE)에 있습니다.
This file lists third-party materials this project uses or refers to. The project itself is under Apache-2.0 (see LICENSE and NOTICE).

확인 날짜 / Checked on: 2026-12-06. "직접 확인"은 이 날 공식 저장소나 배포 정보를 읽어서 확인했다는 뜻입니다.

| 자료 / Material | 이 프로젝트에서의 쓰임 | 라이선스 / License | 프로젝트에 포함? | 확인 상태 |
|---|---|---|---|---|
| [agent-desktop](https://github.com/vercel-labs/agent-desktop) 1.3.1 (vercel-labs) | 이 스킬이 안전하게 쓰도록 돕는 대상 프로그램. 사용자가 npm으로 따로 설치 | Apache-2.0 | 아니오 (코드·공식 스킬을 복사하지 않음) | 직접 확인: GitHub 저장소 정보와 npm 정보가 모두 Apache-2.0 |
| Apache License 2.0 원문 | `LICENSE` 파일 | 해당 없음 (라이선스 본문) | 예 | 직접 확인: apache.org 원문과 agent-desktop 저장소의 사본이 바이트 단위로 같음 (11,358바이트) |
| Noto Sans KR (Google Fonts) | `user-test-guide.html`이 보는 순간 인터넷(fonts.googleapis.com)에서 글꼴을 불러옴 | SIL Open Font License 1.1 | 아니오 (글꼴 파일을 넣지 않음) | 직접 확인(2026-12-07): Google Fonts 저장소(google/fonts)의 `ofl/notosanskr`에서 METADATA가 `license: "OFL"`, `OFL.txt`가 SIL OFL 1.1이며 저작권 표시는 Adobe(Source Han Sans 기반). 글꼴 파일은 포함하지 않고 링크로만 불러옴. 사용자 PC에 실제로 내려오는 파일의 표기는 직접 확인하지 않음 |
| Claude Code, Claude Desktop (Anthropic) | 이 스킬을 읽고 쓰는 AI 도구 | 각 서비스 이용약관 | 아니오 | 약관·요금·상업 이용 조건은 확인하지 않음. 공식 사이트에서 확인 필요 |
| Codex CLI, Codex Desktop (OpenAI) | 이 스킬을 읽고 쓰는 AI 도구 | 각 서비스 이용약관 | 아니오 | 약관·요금·상업 이용 조건은 확인하지 않음. 공식 사이트에서 확인 필요 |
| FreeCAD 1.1.3 | 읽기 전용 측정과 빈 문서 시험의 대상 앱 (`measurements.md`) | FreeCAD 프로젝트 조건 | 아니오 | 라이선스는 확인하지 않음 |
| Node.js, npm, Python, ruff, Windows PowerShell | 설치·점검 도구 | 각자의 라이선스 | 아니오 | 라이선스는 하나씩 확인하지 않음 |

## 포함하지 않은 것 / Not included

- 이미지, 영상, 음원, 글꼴 파일, AI 모델과 모델 가중치, 데이터 세트는 이 프로젝트에 없습니다(2026-12-06 확장자 조사). 이 목록에 없는 외부 자료도 쓰지 않았습니다.
- `agent-desktop`의 코드나 공식 스킬 문서를 복사하지 않았습니다. 이 프로젝트의 문서는 그것을 대체하지 않고 위에 얹는 안전 규칙입니다.

## 라이선스 적용 범위 / Scope of the Apache-2.0 license

- 적용: 이 폴더에 직접 만든 문서(`README*`, `sodam-desktop\` 안의 5개 파일, 안내서 HTML, 요청문 텍스트), 점검·시험 스크립트(`.ps1`, `.cmd`, `.py`).
- 적용하지 않음: 위 표의 외부 자료. 그것들은 각자의 라이선스를 따릅니다.
- 작업 기록(`AUDIT.log`, `CHECKPOINT.md`, `_backup_*` 폴더)과 도구가 자동으로 만든 폴더(`.ruff_cache`, `.remember`, `.sodam-re`)는 배포용 자료가 아닙니다. 이 기록에 외부 자료를 새로 넣지 않았습니다.
- 이 문서들은 AI(Claude)의 도움을 받아 작성했습니다. AI의 도움을 받은 글의 저작권 보호 범위는 나라마다 달라, 법적 판단이 필요하면 전문가 확인이 필요합니다.
