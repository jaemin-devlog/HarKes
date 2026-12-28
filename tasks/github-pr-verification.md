# 작업: github-pr-verification (Codex용)

로컬에서 끝난 검증 하네스를 실제 PR에서 확인한다. 구현은 끝났으므로 코드를 고치는 작업이 아니다.

| 필드 | 내용 |
|---|---|
| 저장소와 브랜치 | `jaemin-devlog/HarKes`, 로컬 브랜치 `feat/verification-harness` (기준 `origin/main` `0d64ec3`) |
| 역할 | GitHub 작업과 결과 기록 |
| 변경 이유 | CI는 push 이벤트로만 확인했다. `pull_request` 이벤트에서 성공과 차단을 재현해야 한다 |
| 변경 범위 | `results/2026-12-28-github-pr.md` (새 파일) |
| 변경 금지 | 그 밖의 모든 파일. 실패 재현용 임시 브랜치에서는 `scripts/verify.sh`의 검사 목록 한 줄만 추가할 수 있다 |
| 유지할 동작 | CI의 `contents: read`, Action SHA 고정, `persist-credentials: false`, `pull_request_target` 미사용 |
| 제한 | 모델 실험과 API 키 사용 없음, 유료 러너 없음, 새 의존성 없음. 저장소 설정 변경과 merge를 하지 않는다 |

## 수용 기준

| 기준 | 기대 결과 | 검증 방법 | 필수 여부 |
|---|---|---|---|
| AC-1 | 정상 PR에서 CI가 성공하고 필수 검사 `verify`, `gates`, `permissions`가 모두 `PASS`다 | PR의 Actions 로그 | 필수 |
| AC-2 | 필수 검사가 실패하는 PR에서 CI가 실패한다 | 임시 브랜치에 `check probe false` 추가 | 필수 |
| AC-3 | 필수 검사를 건너뛴 PR에서 CI가 실패하고 `NOT_RUN`이 보인다 | 임시 브랜치의 줄을 `skip probe "의도한 미실행"`으로 교체 | 필수 |
| AC-4 | PR의 head SHA와 CI가 실제로 검사한 SHA(로그의 `커밋:`)를 각각 기록한다 | 로그와 PR 정보 비교 | 필수 |
| AC-5 | 임시 PR은 merge하지 않고 닫았고, 임시 원격 브랜치가 남지 않았다 | `gh pr view`, `git ls-remote --heads origin` | 필수 |
| AC-6 | `main`에 필수 상태 검사가 설정돼 있는지 조회해 그대로 기록한다 | 읽기 전용 API 조회 | 선택 |

## 절차

1. 작업 폴더가 깨끗한지, 브랜치가 `origin/main`에서 이어지는지 확인한다. `bash scripts/verify.sh`가 통과하지 않으면 멈추고 보고한다.
2. `feat/verification-harness`를 push하고 `main`을 대상으로 PR을 연다. 본문은 [PR 양식](../templates/pull_request_template.md)을 쓰고 근거는 [검증 기록](../results/2026-12-28-verification-harness.md)에서 옮긴다. 사람 확인 항목은 체크하지 않는다.
3. CI 결과를 기다려 AC-1과 AC-4를 기록한다. 실패하면 고치지 말고 로그와 원인을 보고한다.
4. `feat/verification-harness`에서 `ci/required-check-probe`를 만들어 AC-2의 한 줄을 `scripts/verify.sh`의 검사 목록에 넣고 초안 PR을 연다. 제목에 "merge 금지"를 적는다. 결과를 기록한 뒤 같은 브랜치에서 AC-3으로 바꿔 한 번 더 확인한다.
5. 임시 PR을 닫고 자신이 만든 `ci/required-check-probe` 브랜치만 지운다.
6. 결과 파일에 실행 링크, 이벤트 종류, 두 SHA, 상태 줄을 적어 `feat/verification-harness`에 커밋하고 push한다. 이 커밋으로 이전 근거는 만료되므로 마지막 CI 결과를 다시 확인해 PR 댓글에 남긴다.

## 보고

- 기준마다 결과와 로그 링크를 적고, 실행하지 못한 항목은 이유와 함께 미실행으로 적는다.
- 공개 저장소이므로 이메일, 토큰, 로컬 사용자 경로, 세션 로그를 올리지 않는다. 커밋 작성자는 GitHub 비공개 주소를 쓴다.
- 필수 상태 검사 설정과 merge는 소유자에게 남긴다.
