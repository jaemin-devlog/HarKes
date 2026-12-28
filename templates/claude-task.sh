#!/usr/bin/env bash
# Claude Code에 작업 파일 하나를 한 번만 맡긴다.
# 사용: claude-task.sh <기준 커밋> <작업 파일> <수정 허용 파일>   (작업할 Worktree에서 실행)
# 폴더 신뢰 확인 화면이 나오지 않으므로 내용을 확인한 저장소에서만 쓴다.
set -euo pipefail
die() { echo "claude-task: $*" >&2; exit 2; }

[ $# -eq 3 ] || die "사용: claude-task.sh <기준 커밋> <작업 파일> <수정 허용 파일>"
cd "$(git rev-parse --show-toplevel)"
base="$(git rev-parse --verify --quiet "$1^{commit}")" || die "기준 커밋이 없습니다: $1"
[ "$(git rev-parse HEAD)" = "$base" ] || die "HEAD가 기준 커밋과 다릅니다: $base"
[ -z "$(git status --porcelain)" ] || die "커밋하지 않은 변경이 있습니다"
[ -f "$2" ] || die "작업 파일이 없습니다: $2"
# 권한 규칙에서 특별한 뜻을 갖는 문자를 막아 허용 범위가 넓어지지 않게 한다
[[ "$3" =~ ^[A-Za-z0-9_][A-Za-z0-9_./-]*$ && "$3" != *..* && "$3" != */ ]] || die "수정 허용 파일은 저장소 기준 파일 경로 하나여야 합니다: $3"

commands=("bash scripts/verify.sh" "git rev-parse HEAD" "git status --short" "git diff")
allow=("Edit(/$3)") # 앞의 /가 없으면 하위 폴더의 같은 이름 파일도 허용된다
for c in "${commands[@]}"; do allow+=("Bash($c)"); done

{
  echo "$2 를 읽고 그 작업만 수행해. 기준 커밋은 $base 이고 실행 전에 확인했다."
  echo "수정할 수 있는 파일은 $3 하나다. 파일 조회는 Read, Glob, Grep 도구로 한다."
  echo "Bash는 아래 명령만 쓸 수 있다. 다른 명령과 묶지 말고 한 번에 하나씩 그대로 실행해."
  printf -- '- %s\n' "${commands[@]}"
  echo "명령 하나가 거부돼도 나머지 명령은 쓸 수 있다. 시도하지 않은 명령을 거부됐다고 보고하지 마."
} | timeout "${TASK_TIMEOUT:-600}" claude -p --output-format stream-json --verbose \
  --permission-mode dontAsk --strict-mcp-config \
  --tools "Read,Glob,Grep,Edit,Write,Bash" --allowedTools "${allow[@]}"
