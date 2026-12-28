#!/usr/bin/env bash
# 기준 커밋 이후 바뀐 모든 파일이 승인된 목록 안에 있는지 확인한다. 모델을 호출하지 않는다.
# 사용: check-scope.sh <기준 커밋> [허용 파일...]   (검사할 Worktree에서 실행. 목록이 없으면 변경을 하나도 허용하지 않는다)
# 허용 목록은 작업을 승인한 사람이 적는다. 파일 경로가 정확히 같아야 하고 폴더나 와일드카드는 받지 않는다.
# 종료 코드: 0 범위 안, 1 범위 밖 변경, 2 확인 불가
# .gitignore에 걸린 파일, Worktree 밖의 변경, 네트워크 같은 외부 작용은 보지 못한다. 보안 격리가 아니다.
set -euo pipefail
die() { echo "check-scope: $*" >&2; exit 2; }

[ $# -ge 1 ] || die "사용: check-scope.sh <기준 커밋> [허용 파일...]"
top="$(git rev-parse --show-toplevel)" || die "Git 저장소가 아닙니다"
cd "$top"
base="$(git rev-parse --verify --quiet "$1^{commit}")" || die "기준 커밋이 없습니다: $1"
shift
git merge-base --is-ancestor "$base" HEAD || die "HEAD가 기준 커밋에서 이어지지 않습니다: $base"
flags="$(git ls-files -v)" || die "파일 목록을 읽지 못했습니다"
# 이 표시가 있는 파일은 수정돼도 git diff에 나오지 않는다
! grep -q '^[a-zS]' <<<"$flags" || die "assume-unchanged 또는 skip-worktree 표시가 있는 파일이 있습니다 (git ls-files -v)"

list="$(mktemp)"
trap 'rm -f "$list"' EXIT
# 커밋마다, 커밋→스테이징, 스테이징→작업 폴더, 새 파일 순서로 모든 단계를 본다. --no-renames는 이동을 삭제와 추가로 나눠 두 경로를 모두 보여 준다
diff=(--name-only --no-renames --ignore-submodules=none -z)
{
  git log -m --format= "${diff[@]}" "$base..HEAD" &&
    git diff --cached "${diff[@]}" &&
    git diff "${diff[@]}" &&
    git ls-files --others --exclude-standard -z
} >"$list" || die "변경 목록을 만들지 못했습니다"

echo "== 변경 범위: $base → $(git rev-parse HEAD) + 작업 폴더"
violations=0
while IFS= read -r -d '' file; do
  [ -n "$file" ] || continue
  status=위반
  for allowed in "$@"; do [ "$file" != "$allowed" ] || status=허용; done
  [ "$status" = 허용 ] || violations=$((violations + 1))
  printf '%s  %q\n' "$status" "$file"
done < <(sort -zu "$list")
if [ "$violations" -gt 0 ]; then
  echo "범위 검사: FAIL (범위 밖 ${violations}개). 통합하지 말고 확인한다"
  exit 1
fi
echo "범위 검사: PASS"
