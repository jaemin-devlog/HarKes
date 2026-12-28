#!/usr/bin/env bash
# 프로젝트 필수 검사를 실행하고 종료 코드와 시간을 남긴다.
# 종료 코드: 0 전부 통과, 1 실패·시간 초과·명령 없음, 2 검사가 설정되지 않음
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.." || exit 2

limit="${VERIFY_TIMEOUT:-600}" # 검사 하나당 제한 시간(초)
ran=0
failed=0
summary=()

# check <이름> <명령...>
check() {
  local name=$1 start=$SECONDS code status
  shift
  echo "== $name: $*"
  timeout "$limit" "$@"
  code=$?
  case $code in
    0) status=PASS ;;
    124) status=TIMEOUT ;;
    127) status=MISSING ;;
    *) status=FAIL ;;
  esac
  ran=$((ran + 1))
  [ "$code" -eq 0 ] || failed=1
  summary+=("$status  $name  exit=$code  $((SECONDS - start))s")
}

# skip <이름> <이유> : 실행하지 못한 검사를 숨기지 않고 표시한다
skip() {
  summary+=("NOT_RUN  $1  이유: $2")
}

# --- 프로젝트 검사 시작 ---
# check unit npm test
# check lint npm run lint
# skip e2e "로컬에 테스트 DB 없음"
# --- 프로젝트 검사 끝 ---

echo
echo "== 검사 결과 ($(git rev-parse --short HEAD 2>/dev/null || echo '커밋 없음'))"
[ "${#summary[@]}" -eq 0 ] || printf '%s\n' "${summary[@]}"
if [ "$ran" -eq 0 ]; then
  echo "NOT_CONFIGURED  실행한 검사가 없습니다" >&2
  exit 2
fi
exit "$failed"
