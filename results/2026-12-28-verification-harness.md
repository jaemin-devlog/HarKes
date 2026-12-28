# 검증 하네스 구현과 검증 기록

2026-12-28, WSL Ubuntu 24.04에서 실행했다. 구조와 설계안에서 바꾼 점은 [docs/architecture.md](../docs/architecture.md)에 있다.

**결과**: 필수 검사 누락과 범위 밖 변경을 막는 하네스를 구현했고, 정상·실패 사례가 모두 기대대로 나왔다. 모델 호출은 0회다. 실제 PR에서의 CI는 아직 확인하지 않았다.

## 검증 대상

| 항목 | 값 |
|---|---|
| 기준 커밋 | `0d64ec3` |
| 검증한 구현 커밋 | `4ede1a5da975e8e3a47dd1bb2d10a37cca93835e` (`feat/verification-harness`) |
| 이 기록의 커밋 | 위 커밋 다음이다. 자기 SHA는 적을 수 없고, 이 커밋으로 위 근거는 만료된다. PR에는 마지막 커밋의 결과를 적는다 |
| 도구 | Claude Code 2.1.352, Codex CLI 0.180.0, Node.js 26.15.1, Git 2.43.0 |

## 전체 검사 결과

`bash scripts/verify.sh`, 종료 코드 0. 곧이어 실행한 `evidence`는 `근거 유효`였다.

| 검사와 명령 | 필수/선택 | 상태 | 종료 코드 | 시간 | 확인한 수 |
|---|---|---|---|---|---|
| `verify`: `bash tests/verify.test.sh` | 필수 | PASS | 0 | 9초 | 30 |
| `gates`: `bash tests/gates.test.sh` | 필수 | PASS | 0 | 3초 | 43 |
| `permissions`: `node tests/claude-task.test.mjs` | 필수 | PASS | 0 | 1초 | 테스트 3개 |

상세 로그는 WSL의 `~/dev/harness-logs/verification-harness/`에 있고 저장소에는 올리지 않았다.

## 기준별 근거

기준은 설계안의 최소 테스트 표다.

| 기준 | 기대 결과 | 검사와 사례 이름 | 결과 |
|---|---|---|---|
| 승인한 변경, 필수 검사 통과 | PASS | gates: 승인한 수정과 새 파일, 구현 역할: 범위·fast | pass |
| 범위 밖 수정·스테이징·커밋·새 파일·삭제·이동 | 범위 위반 | gates: `범위 위반: …` 15건 | pass |
| 필수 실패와 다른 검사 성공 | 전체 실패 | verify: `check a false; check b true` | pass |
| 필수 누락, 명령 없음, 시간 초과 | 완료 불가 | verify: `skip`, `no-such-command`, `sleep`, 종료 신호를 무시하는 명령 | pass |
| 선택 검사 미실행 | `NOT_RUN` 표시, 필수 판정은 따로 | verify: `optional skip b reason` | pass |
| 필수 검사 없음 | `NOT_CONFIGURED` | verify: 빈 목록, 선택만 있는 목록, 비적용만 있는 목록 | pass |
| 새 테스트가 기준본에서 실패, 통합본에서 통과 | 동작의 근거 확보 | gates: 새 테스트가 구현이 없는 기준본에서 실패, 같은 테스트가 통합본에서 통과 | pass |
| 역할별로는 통과, 통합하면 회귀 | 전체 검사 실패 | gates: `통합 회귀: …` 3건 | pass |
| 검증 뒤 코드 변경 | 근거 만료 | gates: 커밋하지 않은 변경·커밋·새 파일 뒤 만료 | pass |
| 실제 PR에서 필수 검사 실패 | CI 실패 | [Codex 작업 지시서](../tasks/github-pr-verification.md) | **미실행** |

## 테스트가 결함을 잡는지

스크립트를 한 곳씩 약하게 만든 변형 22개에 테스트를 실행했다. 처음에는 21개를 잡았다. 놓친 하나는 종료 신호를 무시하는 검사를 강제로 끝내는 옵션(`timeout -k`)을 뺀 변형이었다. 테스트가 `TIMEOUT` 문자열만 보고 있어서 종료 코드 137까지 확인하도록 고쳤고, 그 변형도 잡히는 것을 확인했다. 변형은 직접 고른 것이므로 다른 결함까지 모두 잡는다는 뜻은 아니다.

## 권한과 보안 회귀

- 이전 커밋의 권한 테스트 2건을 새 코드에 실행해 모두 통과했다. 기존 허용과 거부가 그대로다.
- 새로 허용한 명령은 `bash scripts/verify.sh fast` 하나다. 이미 허용된 전체 검사의 일부만 실행한다. `evidence`, 다른 인자, 환경 변수를 붙인 형태, 명령 묶음, `check-scope.sh`는 거부된다.
- 커넥터 차단, 파일 하나만 수정하는 규칙, `dontAsk` 모드는 바꾸지 않았다. 이를 약하게 만든 변형은 테스트가 잡았다.
- CI의 `contents: read`, Action SHA 고정, `persist-credentials: false`는 그대로다. 전역 설정과 의존성은 바꾸지 않았다.
- 이전 셸 테스트는 `skip` 사례에서 실패한다. 미실행 검사가 있어도 성공하던 동작을 설계안에 따라 바꾼 결과다.

## 다른 환경

- Windows Git Bash에서 `verify`와 `gates`가 통과했다. 권한 테스트는 WSL에서만 실행했다.
- `codex sandbox`로 모델 없이 확인했다. `workspace-write`에서는 `verify.sh`가 통과하고, 읽기 전용에서는 로그를 쓰지 못해 종료 코드 2로 멈춘다.
- [이전 병렬 실행](2026-12-28-parallel-json-output.md)에서 에이전트가 만든 Worktree 두 개에 범위 검사를 실행했다. 승인한 목록에서는 PASS, 다른 역할의 목록을 주면 위반으로 나왔다.

## 확인하지 않은 것

- `pull_request` 이벤트의 CI와 새 `scripts/verify.sh`의 GitHub 실행
- 실제 모델이 새 작업 양식과 `AGENTS.md`를 따르는지
- 단일 세션과 병렬 세션의 비교 (보류)
- 저장소의 필수 상태 검사 설정 여부
