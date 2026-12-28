#!/usr/bin/env bash
# templates/verify.sh가 상태, 필수·선택, fast·full을 구분하고 필수 검사 누락을 막는지 확인한다.
set -euo pipefail
unset CI VERIFY_LOG_DIR # 바깥 실행의 설정이 섞이지 않게 한다
root="$(cd "$(dirname "$0")/.." && pwd)"
template="$root/templates/verify.sh"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
export TMPDIR="$tmp"
mkdir -p "$tmp/repo/scripts"

# expect <종료 코드> <출력에 있어야 할 문자열> <검사 줄> [verify.sh 인자...]
expect() {
  local out code=0 want=$1 text=$2 lines=$3
  shift 3
  awk -v line="$lines" '{print} /프로젝트 검사 시작/ {print line}' "$template" >"$tmp/repo/scripts/verify.sh"
  out="$(VERIFY_TIMEOUT=1 bash "$tmp/repo/scripts/verify.sh" "$@" 2>&1)" || code=$?
  if [ "$code" -ne "$want" ] || [[ "$out" != *"$text"* ]]; then
    printf '실패: [%s] 기대 %s/%s, 실제 %s\n%s\n' "$lines" "$want" "$text" "$code" "$out"
    exit 1
  fi
  echo "ok $want $text  <- $lines $*"
}

# 상태
expect 0 "PASS  a  필수" 'check a true'
expect 1 "FAIL  a" 'check a false; check b true'
expect 1 "TIMEOUT  a" 'check a sleep 5'
expect 1 "TIMEOUT  a  필수  exit=137" "check a bash -c 'trap \"\" TERM; sleep 20'"
expect 1 "MISSING  a" 'check a no-such-command'
expect 1 "실패한 이유" "check a bash -c 'echo 실패한 이유; exit 1'"
# 필수 검사는 이유가 있어도 건너뛸 수 없다
expect 1 "NOT_RUN  b  필수" 'check a true; skip b reason'
expect 1 "NOT_RUN  b  필수" 'skip b reason'
# 선택 검사는 완료를 막지 않지만 드러난다
expect 0 "NOT_RUN  b  선택" 'check a true; optional skip b reason'
expect 0 "FAIL  b  선택" 'check a true; optional check b false'
expect 0 "선택 검사: 2개가 통과하지 않음" 'check a true; optional check b no-such-command; optional skip c reason'
expect 1 "필수 검사: FAIL" 'optional check a true; check b false'
# 비적용은 이유를 남기고 필수로 세지 않는다
expect 0 "NOT_APPLICABLE  b  -  이유: reason" 'check a true; not_applicable b reason'
# 필수 검사가 하나도 없으면 통과하지 않는다
expect 2 "NOT_CONFIGURED" ''
expect 2 "NOT_CONFIGURED" 'optional check a true'
expect 2 "NOT_CONFIGURED" 'not_applicable a reason'
# 설정 줄의 오타를 지나치지 않는다
expect 1 "설정 오류" 'check a true; chek b true'
expect 1 "설정 오류" 'check a true; optional b true-typo'
expect 1 "설정 오류" 'check a true; fast optional b-typo true'
# fast는 표시한 검사만 실행하고 완료 판정이 아니라고 알린다
expect 0 "전체 검사에서 실행할 항목: b" 'fast check a true; check b false' fast
expect 0 "완료 판정이 아니다" 'fast check a true; skip b reason' fast
expect 1 "FAIL  a" 'fast check a false; check b true' fast
expect 2 "NOT_CONFIGURED" 'check a true' fast
expect 1 "FAIL  b" 'fast check a true; check b false' full
expect 0 "FAIL  b  선택" 'fast check a true; fast optional check b false; check c false' fast
expect 2 "사용:" 'check a true' quick
expect 2 "사용:" 'check a true' fast extra
expect 2 "요약 파일이 없습니다" 'check a true' evidence no-such-file

# 통과한 검사의 출력은 로그 파일에만 둔다. CI에서는 모두 출력한다
line="check a bash -c 'echo de\"\"tail'"
awk -v line="$line" '{print} /프로젝트 검사 시작/ {print line}' "$template" >"$tmp/repo/scripts/verify.sh"
! VERIFY_LOG_DIR="$tmp/logs" bash "$tmp/repo/scripts/verify.sh" | grep -qx detail
grep -qx detail "$tmp/logs/full-1.log"
grep -qx "필수 검사: PASS" "$tmp/logs/full-summary.txt"
CI=true bash "$tmp/repo/scripts/verify.sh" | grep -x detail >/dev/null
echo "ok 로그 분리"

# 이 저장소가 쓰는 사본은 검사 목록만 템플릿과 다르다
config='/프로젝트 검사 시작/ {print; skip=1} /프로젝트 검사 끝/ {skip=0} !skip'
diff <(awk "$config" "$template") <(awk "$config" "$root/scripts/verify.sh")
echo "ok scripts/verify.sh가 템플릿과 같다"
