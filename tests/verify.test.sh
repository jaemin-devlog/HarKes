#!/usr/bin/env bash
# templates/verify.sh가 성공·실패·시간 초과·명령 없음·미실행·미설정을 구분하는지 확인한다.
set -euo pipefail
template="$(cd "$(dirname "$0")/.." && pwd)/templates/verify.sh"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/scripts"

# expect <종료 코드> <출력에 있어야 할 문자열> <검사 줄>
expect() {
  local out code=0
  awk -v line="$3" '{print} /프로젝트 검사 시작/ {print line}' "$template" >"$tmp/scripts/verify.sh"
  out="$(VERIFY_TIMEOUT=1 bash "$tmp/scripts/verify.sh" 2>&1)" || code=$?
  if [ "$code" -ne "$1" ] || [[ "$out" != *"$2"* ]]; then
    printf '실패: [%s] 기대 %s/%s, 실제 %s\n%s\n' "$3" "$1" "$2" "$code" "$out"
    exit 1
  fi
  echo "ok $2"
}

expect 0 "PASS  a" 'check a true'
expect 1 "FAIL  a" 'check a false; check b true'
expect 1 "TIMEOUT  a" 'check a sleep 5'
expect 1 "MISSING  a" 'check a no-such-command'
expect 0 "NOT_RUN  b" 'check a true; skip b reason'
expect 2 "NOT_CONFIGURED" ''
expect 2 "NOT_CONFIGURED" 'skip b reason'
