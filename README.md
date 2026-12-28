# ai-workflow

Claude Code와 Codex를 같은 규칙과 검사로 쓰기 위한 재사용 설정이다. WSL에서는 `~/dev/ai-workflow`가 이 폴더를 가리킨다. 버전과 보안 설정은 [tools.md](tools.md), 검증 구조와 설계 근거는 [docs/architecture.md](docs/architecture.md)에 있다.

일반 작업은 한 세션으로 끝낸다. 서로 다른 파일을 다루는 독립 작업이 있을 때만 두 세션을 쓴다.

## 최초 1회 (사람이 직접)

PowerShell에서 `wsl -d Ubuntu-24.04`로 들어간 뒤 실행한다.

```bash
codex login            # ChatGPT 계정
codex login status
claude                 # 화면 안내에 따라 Claude 구독 계정 로그인
env | grep -c API_KEY  # 0이어야 구독 대신 API로 과금되지 않는다
aoe hooks status       # 바뀔 파일 확인
aoe hooks approve
```

저장소에서 세션을 처음 열면 폴더 신뢰 확인이 나온다. 파일을 확인한 저장소만 직접 승인한다. Codex의 승인은 Worktree가 아니라 저장소 전체에 적용된다.

`sudo`가 필요하면 PowerShell에서 `wsl -d Ubuntu-24.04 -u root passwd dev`로 비밀번호를 정한다.

## 프로젝트에 적용

저장소는 WSL의 `~/dev/` 아래에 둔다. `cp -n`은 기존 파일을 덮어쓰지 않는다. 이미 있는 `AGENTS.md`와 `CLAUDE.md`는 직접 합친다.

```bash
T=~/dev/ai-workflow/templates
mkdir -p scripts .github/workflows
cp -n $T/AGENTS.md $T/CLAUDE.md .
cp -n $T/verify.sh $T/check-scope.sh $T/claude-task.sh scripts/
cp -n $T/verify.yml .github/workflows/
cp -n $T/pull_request_template.md .github/
openspec init --scope project --tools claude,codex   # 복잡한 변경이 있는 저장소만
```

그다음 `scripts/verify.sh`에 프로젝트의 테스트·빌드·린트 명령을 넣고, `verify.yml`에 언어 설치 단계를 추가한다.

```bash
fast check unit npm test              # 필수. 작업 중(fast)과 전체 검사에서 모두 실행
check build npm run build             # 필수. 전체 검사에서만 실행
optional check lint npm run lint      # 선택. 실패해도 막지 않지만 결과에 표시
optional skip e2e "로컬에 테스트 DB 없음"
not_applicable migration "DB를 쓰지 않는 저장소"
```

테스트가 0개여도 성공하는 러너는 프로젝트 설정에서 실패하게 바꾼다. `verify.sh`는 종료 코드만 본다.

예전 `verify.sh`를 쓰던 저장소는 새 파일로 바꾸고 검사 줄을 옮긴다. `check`는 그대로 필수다. `skip`은 이제 완료를 막으므로 선택 검사라면 앞에 `optional`을 붙인다.

## 검증 순서

| 시점 | 명령 | 통과 조건 |
|---|---|---|
| 작업 전 | `templates/task.md`로 계약 작성 | 필수 기준마다 검증 방법이 있다. 사람이 승인한다 |
| 작업 중 | `bash scripts/verify.sh fast` | 완료 판정이 아니다 |
| 작업 후 | `bash $T/check-scope.sh <기준 커밋> <허용 파일...>` | 범위 밖 변경이 없다 |
| 통합 후 | 커밋한 뒤 `bash scripts/verify.sh` | 필수 검사가 모두 통과한다 |
| PR 전 | `bash scripts/verify.sh evidence <요약 파일>` | 검사한 뒤 코드가 바뀌지 않았다 |
| PR | CI가 같은 `bash scripts/verify.sh`를 실행 | 사람이 근거를 보고 merge를 결정한다 |

범위 검사는 `verify.sh`보다 먼저, Worktree 안의 사본이 아닌 `$T`의 원본으로 실행한다. 작업자가 검사 스크립트를 바꿨다면 여기서 드러난다. 허용 파일은 정확한 경로로 하나씩 적는다.

로그와 요약은 임시 폴더에 생기고 마지막 줄에 위치가 나온다. 남겨 둘 때는 저장소 밖의 폴더를 지정한다.

```bash
VERIFY_LOG_DIR=~/dev/harness-logs/<작업 ID> bash scripts/verify.sh
```

| 상태 | 필수 검사일 때 |
|---|---|
| `PASS` | 통과 |
| `FAIL` `TIMEOUT` `MISSING` `NOT_RUN` | 막는다 (종료 코드 1) |
| `NOT_CONFIGURED` | 실행한 필수 검사가 없다. 막는다 (종료 코드 2) |
| `NOT_APPLICABLE` | 사람이 미리 비적용으로 승인한 검사. 필수로 세지 않는다 |

## 단일 세션 (기본)

```bash
aoe serve --core-only
aoe add . --title change-01 --tool codex --terminal-view --launch
aoe
```

화면을 닫아도 에이전트는 계속 실행된다. 끝나면 `aoe session stop change-01`, 데몬은 `aoe serve --stop`으로 멈춘다.

## 두 세션

`templates/task.md`로 역할별 작업 파일을 만들어 기준 브랜치에 커밋한 뒤 실행한다. 아래는 화면을 보며 진행하는 대화형 방식이다.

```bash
BASE_BRANCH=spec/json-output
aoe add . --title json-impl --tool codex --terminal-view \
  --worktree ai/json-impl --new-branch --base-branch "$BASE_BRANCH"
aoe add . --title json-tests --tool claude --terminal-view \
  --worktree ai/json-tests --new-branch --base-branch "$BASE_BRANCH"
git rev-parse "$BASE_BRANCH" ai/json-impl ai/json-tests   # 세 SHA가 같아야 한다
aoe session start json-impl && aoe session start json-tests
```

Worktree는 `../<저장소>-worktrees/`에 생긴다. 작업 경로만 나눌 뿐 보안 격리는 아니다. 두 변경은 사람이 합치고, 합친 결과에서 전체 검사를 실행한다.

### 한 번만 실행하고 끝내기

질문 없이 한 번 실행하고 로그를 남길 때 쓴다. 폴더 신뢰 확인이 나오지 않으므로 내용을 확인한 저장소에서만 쓴다. 로그는 Worktree 밖에 둔다.

```bash
LOG=~/dev/harness-logs/json-tests; mkdir -p "$LOG"
BASE=$(git rev-parse "$BASE_BRANCH")
aoe add . --title json-tests --tool claude --terminal-view \
  --worktree ai/json-tests --new-branch --base-branch "$BASE_BRANCH" \
  --cmd-override "bash -c 'bash scripts/claude-task.sh $BASE tasks/json-tests.md format.json.test.js >$LOG/out.jsonl 2>$LOG/err; echo \$? >$LOG/exit'"
aoe session start json-tests
```

[claude-task.sh](templates/claude-task.sh)는 지정한 파일 하나의 수정과 정해진 명령만 허용하고 외부 커넥터를 불러오지 않는다. 끝나면 `check-scope.sh`를 실행하고, 범위를 벗어났으면 종료 코드 1을 남긴다. 허용 명령을 바꾸면 작업 파일의 목록도 함께 고친다.

Codex는 `codex exec --json --sandbox workspace-write --disable apps - <작업지시.txt`로 실행한다. `--disable apps`가 ChatGPT 커넥터를 끈다. 샌드박스는 Worktree 전체의 수정을 허용하므로 `check-scope.sh`로 반드시 확인한다. 읽기 전용 샌드박스에서는 로그를 쓸 수 없어 `verify.sh`가 종료 코드 2로 멈춘다.

### 완료 판단

`aoe status`로 판단하지 않는다. AoE 1.31.0에서 확인한 표시는 다음과 같다. 대화형은 실제 에이전트 대신 작업 중 화면을 흉내 낸 출력으로 확인했다.

| 실제 상태 | 한 번 실행 (JSON 로그) | 대화형 화면 |
|---|---|---|
| 실행 중 | `idle` | `running` |
| 정상 종료 | `error` | `error` |

에이전트 훅을 끈 상태에서 AoE는 화면의 글자로 상태를 추정하는데, JSON 로그에는 알아볼 글자가 없다. `aoe status`의 요약 줄에는 `error`도 나오지 않는다. 다음 순서로 판단한다.

1. `$LOG/exit`가 생겼고 값이 0인지 본다. 124는 시간 초과다.
2. Worktree에서 `check-scope.sh`를 직접 실행한다.
3. `bash scripts/verify.sh`를 직접 실행한다. 계약에 예상 실패로 적은 것만 예외로 본다.

첫 병렬 실행의 기록과 한계는 [results/2026-12-28-parallel-json-output.md](results/2026-12-28-parallel-json-output.md)에 있다.

## 이 저장소의 검사

이 저장소도 같은 `verify.sh`를 쓴다. WSL에서 실행하며 모델을 호출하지 않는다. CI도 같은 명령을 실행한다.

```bash
bash scripts/verify.sh
```

- `verify`: 상태, 필수·선택, fast·full 구분
- `gates`: 범위 검사와 통합·근거 만료 흐름
- `permissions`: 실제 `claude`의 권한 판정. Claude Code를 올릴 때마다 다시 확인한다

`templates/verify.sh`를 고치면 `scripts/verify.sh`에도 같은 내용을 반영한다. 검사 목록 외에 차이가 있으면 `verify`가 실패한다. 구현과 검증 기록은 [results/2026-12-28-verification-harness.md](results/2026-12-28-verification-harness.md)에 있다.

[GitHub PR 검증 기록](results/2026-12-28-github-pr.md)에서 정상 PR의 통과와 필수 검사 실패·미실행 시 CI가 실패한 로그를 확인할 수 있다. 현재 `main`에는 필수 상태 검사가 설정돼 있지 않다.
