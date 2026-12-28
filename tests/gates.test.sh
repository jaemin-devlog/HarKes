#!/usr/bin/env bash
# 범위 검사와 통합 흐름을 임시 저장소에서 확인한다. 모델을 호출하지 않는다.
set -euo pipefail
unset CI VERIFY_LOG_DIR VERIFY_TIMEOUT
templates="$(cd "$(dirname "$0")/.." && pwd)/templates"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
export TMPDIR="$tmp" GIT_CONFIG_GLOBAL="$tmp/gitconfig" GIT_CONFIG_NOSYSTEM=1
git config --global user.name t
git config --global user.email t@example.invalid
git config --global init.defaultBranch main
git config --global diff.renames true

# expect <종료 코드> <출력에 있어야 할 문자열> <사례 이름> <명령...>
expect() {
  local out code=0 want=$1 text=$2 name=$3
  shift 3
  out="$("$@" 2>&1)" || code=$?
  if [ "$code" -ne "$want" ] || [[ "$out" != *"$text"* ]]; then
    printf '실패: %s. 기대 %s/%s, 실제 %s\n%s\n' "$name" "$want" "$text" "$code" "$out"
    exit 1
  fi
  echo "ok $name"
}
commit() { git add -A && git commit -qm "$1"; }

# --- 범위 검사 ---
git init -q "$tmp/scope"
cd "$tmp/scope"
mkdir src
echo 1 >src/a.js
echo 1 >other.js
echo 1 >"with space.js"
seq 50 >move.js
echo 'ignored.log' >.gitignore
commit base
base="$(git rev-parse HEAD)"
scope() { bash "$templates/check-scope.sh" "$@"; }
reset() { git update-index --no-assume-unchanged other.js; git checkout -q -f main && git reset -q --hard "$base" && git clean -qfdx; }
violation() { # <사례> <드러나야 할 경로> [허용 파일...]
  local name=$1 path=$2
  shift 2
  expect 1 "위반  $path" "범위 위반: $name" scope "$base" "$@"
  reset
}

expect 0 "PASS" "변경 없음" scope "$base"
echo 2 >src/a.js && echo new >"new file.js"
expect 0 "허용  src/a.js" "승인한 수정과 새 파일" scope "$base" src/a.js "new file.js"
(cd src && expect 0 "PASS" "하위 폴더에서 실행" scope "$base" src/a.js "new file.js")
commit work
expect 0 "PASS" "승인한 파일을 커밋한 뒤" scope "$base" src/a.js "new file.js"
reset

echo 2 >other.js; violation "수정" other.js src/a.js
echo 2 >other.js; git add -A; violation "스테이징" other.js src/a.js
echo 2 >other.js; git add -A; echo 1 >other.js; violation "스테이징한 뒤 작업 폴더만 되돌림" other.js src/a.js
echo 2 >other.js; commit x; violation "커밋" other.js src/a.js
echo 2 >other.js; commit x; echo 1 >other.js; commit y; violation "커밋한 뒤 되돌리는 커밋" other.js src/a.js
echo 2 >new.js; violation "새 파일" new.js src/a.js
mkdir d; echo 2 >d/new.js; violation "새 폴더 안의 파일" d/new.js src/a.js
rm other.js; violation "삭제" other.js src/a.js
rm "with space.js"; violation "공백이 있는 경로 삭제" 'with\ space.js' src/a.js
git mv move.js moved.js; violation "이동: 원래 경로" move.js moved.js
git mv move.js moved.js; violation "이동: 새 경로" moved.js move.js
git mv move.js moved.js; commit x; violation "커밋한 이동" move.js moved.js
echo 2 >src/a.js.bak; violation "허용 경로로 시작하는 다른 파일" src/a.js.bak src/a.js
echo 2 >src/a.js; violation "폴더 이름은 허용 목록이 아니다" src/a.js src src/ 'src/*'
echo 2 >src/a.js; violation "허용 목록이 없으면 모두 위반" src/a.js

expect 2 "기준 커밋이 없습니다" "없는 기준 커밋" scope no-such-commit src/a.js
expect 2 "사용:" "인자 없음" scope
git checkout -q --orphan unrelated && git commit -qm unrelated
expect 2 "이어지지 않습니다" "다른 이력의 기준 커밋" scope "$base" src/a.js
reset
git update-index --assume-unchanged other.js; echo 2 >other.js
expect 2 "assume-unchanged" "변경을 숨기는 표시" scope "$base" src/a.js
reset
echo 2 >ignored.log
expect 0 "PASS" "알려진 한계: 무시된 파일은 보지 못한다" scope "$base" src/a.js
printf 'broken' >.git/index
expect 2 "check-scope:" "Git 명령이 실패하면 통과시키지 않는다" scope "$base" src/a.js

# --- 역할별 작업 → 통합 → 근거 ---
git init -q "$tmp/flow"
cd "$tmp/flow"
mkdir scripts tests
awk '{print} /프로젝트 검사 시작/ {print "fast check tests bash tests/run.sh"}' "$templates/verify.sh" >scripts/verify.sh
echo 'for t in tests/*.test.sh; do echo "$t"; bash "$t" || exit 1; done' >tests/run.sh
echo 'greet() { echo "hi $1"; }' >greet.sh
echo '. ./greet.sh; [ "$(greet kim)" = "hi kim" ]' >tests/greet.test.sh
commit base
base="$(git rev-parse HEAD)"
verify() { bash scripts/verify.sh "$@"; }

git checkout -qb impl
echo 'bye() { echo "bye $1"; }' >>greet.sh
expect 0 "PASS" "구현 역할: 범위" scope "$base" greet.sh
expect 0 "필수 검사: PASS" "구현 역할: fast" verify fast
commit impl
git checkout -qb test-role "$base"
echo '. ./greet.sh; [ "$(bye kim)" = "bye kim" ]' >tests/bye.test.sh
expect 0 "PASS" "테스트 역할: 범위" scope "$base" tests/bye.test.sh
expect 1 "FAIL  tests" "새 테스트가 구현이 없는 기준본에서 실패" verify fast
commit test
git checkout -qb integrated "$base" && git merge -q --no-edit impl && git merge -q --no-edit test-role
expect 0 "PASS" "통합본: 두 역할의 범위를 합친 목록" scope "$base" greet.sh tests/bye.test.sh
export VERIFY_LOG_DIR="$tmp/evidence"
summary="$tmp/evidence/full-summary.txt"
expect 0 "커밋: $(git rev-parse HEAD)" "같은 테스트가 통합본에서 통과" verify
grep -qx 'tests/bye.test.sh' "$tmp/evidence/full-1.log"

expect 0 "근거 유효" "코드가 그대로면 근거가 유효" verify evidence "$summary"
echo '# x' >>greet.sh
expect 1 "근거 만료" "커밋하지 않은 변경 뒤 근거 만료" verify evidence "$summary"
expect 0 "커밋하지 않은 변경을 포함한" "커밋하지 않은 변경은 결과에 표시" verify
commit later
expect 1 "근거 만료" "커밋하면 다시 만료" verify evidence "$summary"
expect 0 "필수 검사: PASS" "최종 재검사" verify
echo x >untracked.txt
expect 1 "근거 만료" "새 파일이 생겨도 만료" verify evidence "$summary"
rm untracked.txt
verify fast >/dev/null
expect 1 "검사 종류: full" "fast 결과는 완료 근거가 아니다" verify evidence "$tmp/evidence/fast-summary.txt"
echo 'false' >tests/z.test.sh && commit broken
verify >/dev/null || true
expect 1 "필수 검사: PASS" "실패한 결과는 근거가 아니다" verify evidence "$summary"
unset VERIFY_LOG_DIR

# 각자 통과했지만 합치면 깨지는 경우: 한쪽이 출력을 바꾸고 다른 쪽이 옛 출력에 의존한다
git checkout -qb change-output "$base"
echo 'greet() { echo "hello $1"; }' >greet.sh
echo '. ./greet.sh; [ "$(greet kim)" = "hello kim" ]' >tests/greet.test.sh
expect 0 "필수 검사: PASS" "통합 회귀: 첫 역할은 통과" verify
commit change
git checkout -qb use-output "$base"
echo '. ./greet.sh; [ "$(greet lee | cut -c1-3)" = "hi " ]' >tests/use.test.sh
expect 0 "필수 검사: PASS" "통합 회귀: 둘째 역할은 통과" verify
commit use
git merge -q --no-edit change-output
expect 1 "필수 검사: FAIL" "통합 회귀: 합치면 전체 검사 실패" verify

# 검사가 코드를 바꾸면 결과를 커밋에 묶을 수 없다
git checkout -qb self-change "$base"
echo 'echo "# changed" >>greet.sh' >tests/run.sh && commit self-change
expect 1 "검사 중 변경" "검사가 파일을 바꾸면 실패" verify
