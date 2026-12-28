#!/usr/bin/env bash
# 프로젝트 검사를 실행하고 검사한 커밋, 종료 코드, 시간, 로그 위치를 남긴다. 모델을 호출하지 않는다.
# 사용: verify.sh                        전체 검사. 통합본과 PR의 완료 판정에 쓴다
#       verify.sh fast                   fast 표시가 붙은 검사만. 작업 중 확인용이며 완료 판정이 아니다
#       verify.sh evidence <요약 파일>   전체 검사 통과 기록이 지금 코드에도 유효한지 본다
# 종료 코드: 0 필수 검사 통과, 1 필수 검사 실패·시간 초과·명령 없음·미실행 또는 근거 만료, 2 검사 미설정·실행 불가
# 환경 변수: VERIFY_TIMEOUT 검사 하나당 제한 시간(초), VERIFY_LOG_DIR 로그 폴더(저장소 밖)
set -uo pipefail
die() { echo "verify: $*" >&2; exit 2; }

mode="${1:-full}"
evidence=
case "$mode:$#" in
  full:0 | full:1 | fast:1) ;;
  evidence:2) evidence="$(realpath -e -- "$2")" || die "요약 파일이 없습니다: $2" ;;
  *) die "사용: verify.sh [full | fast | evidence <요약 파일>]" ;;
esac
cd "$(dirname "${BASH_SOURCE[0]}")/.." || exit 2

# 커밋, 커밋하지 않은 변경, 새 파일을 하나의 값으로 만든다. .gitignore에 걸린 파일은 포함하지 않는다
snapshot() {
  {
    git rev-parse HEAD
    git diff --no-ext-diff --no-textconv --binary HEAD
    git ls-files -oz --exclude-standard | xargs -0 -r sha256sum --
  } 2>&1 | sha256sum | cut -c1-64
}
head="$(git rev-parse --verify --quiet HEAD 2>/dev/null)" || head="커밋 없음"

if [ -n "$evidence" ]; then
  [ "$head" != "커밋 없음" ] || die "커밋이 없어 근거를 확인할 수 없습니다"
  for line in "검사 종류: full" "스냅샷: $(snapshot)" "필수 검사: PASS"; do
    grep -qxF -- "$line" "$evidence" || { echo "근거 만료 또는 무효: '$line' 이 기록에 없습니다. 전체 검사를 다시 실행하세요"; exit 1; }
  done
  echo "근거 유효: $head"
  exit 0
fi

limit="${VERIFY_TIMEOUT:-600}"
logs="${VERIFY_LOG_DIR:-$(mktemp -d)}"
mkdir -p "$logs" && logs="$(cd "$logs" && pwd)" || die "로그 폴더를 만들 수 없습니다: $logs"
required=1 in_fast=0 # 아래 optional, fast가 바꾼다
ran=0 required_ran=0 blocked=0 optional_open=0
summary=() deferred=()

# 앞에 붙이는 표시. 예: fast check unit npm test / fast optional check lint npm run lint
optional() { local code; required=0; "$@"; code=$?; required=1; return "$code"; }
fast() { local code; in_fast=1; "$@"; code=$?; in_fast=0; return "$code"; }

selected() { [ "$mode" = full ] || [ "$in_fast" = 1 ] || { deferred+=("$1"); return 1; }; }
record() { # <상태> <이름> <내용>
  local kind=필수
  if [ "$required" = 0 ]; then
    kind=선택
    [ "$1" = PASS ] || optional_open=$((optional_open + 1))
  elif [ "$1" != PASS ]; then
    blocked=1
  fi
  summary+=("$1  $2  $kind  $3")
}

# check <이름> <명령...>
check() {
  local name=$1 start=$SECONDS code status log
  selected "$name" || return 0
  shift
  ran=$((ran + 1))
  [ "$required" = 0 ] || required_ran=$((required_ran + 1))
  log="$logs/$mode-$ran.log"
  echo "== $name: $*"
  timeout -k 5 "$limit" "$@" >"$log" 2>&1
  code=$?
  case $code in
    0) status=PASS ;;
    124) status=TIMEOUT ;;
    127) status=MISSING ;;
    137) [ $((SECONDS - start)) -ge "$limit" ] && status=TIMEOUT || status=FAIL ;; # 종료 신호를 무시해 강제로 끝낸 경우
    *) status=FAIL ;;
  esac
  # CI에서는 로그 파일이 사라지므로 전부 출력한다
  if [ -n "${CI:-}" ]; then cat "$log"; elif [ "$code" -ne 0 ]; then tail -n 40 "$log"; fi
  record "$status" "$name" "exit=$code  $((SECONDS - start))s  명령: $*  로그: $log"
}

# skip <이름> <이유> : 실행하지 못한 검사. 필수면 완료를 막는다
skip() { ! selected "$1" || record NOT_RUN "$1" "이유: $2"; }

# not_applicable <이름> <이유> : 사람이 미리 비적용으로 승인한 검사. 필수로 세지 않는다
not_applicable() { ! selected "$1" || summary+=("NOT_APPLICABLE  $1  -  이유: $2"); }

before="$(snapshot)"
dirty="$(git status --porcelain 2>/dev/null)"
# 아래 줄의 오타를 조용히 지나치면 필수 검사가 빠진 채 통과한다
trap 'blocked=1; summary+=("FAIL  설정 오류  필수  $LINENO번째 줄을 실행하지 못했습니다")' ERR
# --- 프로젝트 검사 시작 ---
fast check verify bash tests/verify.test.sh
fast check gates bash tests/gates.test.sh
check permissions node tests/claude-task.test.mjs # 실제 claude CLI가 필요하다
skip probe "의도한 미실행"
# --- 프로젝트 검사 끝 ---
trap - ERR

if [ "$(snapshot)" != "$before" ]; then
  blocked=1
  summary+=("FAIL  검사 중 변경  필수  검사하는 동안 파일이 바뀌어 결과를 한 커밋에 묶을 수 없습니다")
  git status --short
fi
code=0 verdict=PASS
if [ "$blocked" = 1 ]; then
  code=1 verdict=FAIL
elif [ "$required_ran" = 0 ]; then
  code=2 verdict="NOT_CONFIGURED (실행한 필수 검사가 없습니다)"
fi
{
  echo
  echo "== 검증 결과"
  echo "검사 종류: $mode"
  echo "커밋: $head"
  [ -z "$dirty" ] || echo "주의: 커밋하지 않은 변경을 포함한 결과다. 커밋한 뒤 다시 검사해야 이 SHA의 근거가 된다"
  echo "스냅샷: $before"
  [ "${#summary[@]}" -eq 0 ] || printf '%s\n' "${summary[@]}"
  [ "${#deferred[@]}" -eq 0 ] || echo "전체 검사에서 실행할 항목: ${deferred[*]}"
  [ "$optional_open" = 0 ] || echo "선택 검사: ${optional_open}개가 통과하지 않음. 사람이 위험을 검토한다"
  [ "$mode" = full ] || echo "fast 결과는 완료 판정이 아니다"
  echo "필수 검사: $verdict"
  echo "요약 파일: $logs/$mode-summary.txt"
} | tee "$logs/$mode-summary.txt" || die "요약 파일을 쓰지 못했습니다"
exit "$code"
