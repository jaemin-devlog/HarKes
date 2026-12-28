# ai-workflow

Claude Code와 Codex를 같은 규칙과 검사로 쓰기 위한 재사용 설정이다. WSL에서는 `~/dev/ai-workflow`가 이 폴더를 가리킨다. 버전과 보안 설정은 [tools.md](tools.md)에 있다.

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
cp -n $T/verify.sh $T/claude-task.sh scripts/
cp -n $T/verify.yml .github/workflows/
cp -n $T/pull_request_template.md .github/
openspec init --scope project --tools claude,codex   # 복잡한 변경이 있는 저장소만
```

그다음 `scripts/verify.sh`에 프로젝트의 테스트·빌드·린트 명령을 넣고, `verify.yml`에 언어 설치 단계를 추가한다. 검사를 넣지 않으면 `NOT_CONFIGURED`로 실패한다.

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

Worktree는 `../<저장소>-worktrees/`에 생긴다. 작업 경로만 나눌 뿐 보안 격리는 아니다. 두 변경은 사람이 합치고, 합친 결과에서 `scripts/verify.sh`를 다시 실행한다.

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

[claude-task.sh](templates/claude-task.sh)는 지정한 파일 하나의 수정과 정해진 명령만 허용하고 외부 커넥터를 불러오지 않는다. 허용 명령을 바꾸면 작업 파일의 목록도 함께 고친다.

Codex는 `codex exec --json --sandbox workspace-write --disable apps - <작업지시.txt`로 실행한다. `--disable apps`가 ChatGPT 커넥터를 끈다. 샌드박스는 Worktree 전체의 수정을 허용하므로 바뀐 파일을 반드시 확인한다.

### 완료 판단

`aoe status`로 판단하지 않는다. AoE 1.31.0에서 확인한 표시는 다음과 같다. 대화형은 실제 에이전트 대신 작업 중 화면을 흉내 낸 출력으로 확인했다.

| 실제 상태 | 한 번 실행 (JSON 로그) | 대화형 화면 |
|---|---|---|
| 실행 중 | `idle` | `running` |
| 정상 종료 | `error` | `error` |

에이전트 훅을 끈 상태에서 AoE는 화면의 글자로 상태를 추정하는데, JSON 로그에는 알아볼 글자가 없다. `aoe status`의 요약 줄에는 `error`도 나오지 않는다. 다음 순서로 판단한다.

1. `$LOG/exit`가 생겼고 값이 0인지 본다. 124는 시간 초과다.
2. Worktree에서 `git status --short`로 허용한 파일만 바뀌었는지 본다.
3. `bash scripts/verify.sh`를 직접 실행한다.

첫 병렬 실행의 기록과 한계는 [results/2026-12-28-parallel-json-output.md](results/2026-12-28-parallel-json-output.md)에 있다.

## 이 저장소의 검사

WSL에서 실행한다. 둘 다 모델을 호출하지 않는다. `claude-task.test.mjs`는 실제 `claude`의 권한 판정을 시험하므로 Claude Code를 올릴 때마다 다시 실행한다.

```bash
bash tests/verify.test.sh
node tests/claude-task.test.mjs
```
