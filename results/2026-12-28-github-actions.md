# HarKes GitHub Actions 검증 기록

2026-12-28, WSL Ubuntu 24.04와 GitHub Actions에서 실행했다. 기준은 로컬 `main`의 `f9a7441`이다. 기존 [개발 문서](../README.md)의 두 검사와 [도구 기록](../tools.md)의 버전을 사용했다.

## 저장소와 커밋 전 검사

- Windows Git Credential Manager로 GitHub API에 인증했다. `jaemin-devlog`의 `repo`, `workflow` 권한을 확인했다. 기존 원격은 없었고 HarKes 조회는 404였다.
- [HarKes](https://github.com/jaemin-devlog/HarKes)를 비공개로 생성했다. API에서 관리·쓰기 권한과 Actions 활성화를 확인했다. `origin`을 HTTPS로 연결하고 `main`을 기본 브랜치로 올렸다.
- 추적 파일, 무시된 파일, Git 설정 키와 URL을 검토했다. 테스트의 `ANTHROPIC_API_KEY`는 로컬 모의 서버용 `local-mock`이다. 원격 URL에 인증 정보는 없다. 기존 커밋에는 작성자 이메일이 포함되며 새 커밋에는 GitHub 비공개 주소를 사용했다.
- [Gitleaks 8.30.1](https://github.com/gitleaks/gitleaks/releases/tag/v8.30.1)의 Linux x64 배포본 SHA-256을 확인했다. `gitleaks git --redact=100 --log-opts=--all .`과 `gitleaks dir --redact=100 .`에서 탐지 0건이었다. 최초 이력 1개와 검증용 커밋을 포함한 이력 3개를 검사했다. `git diff --cached --check`도 통과했다. 탐지 결과는 해당 규칙과 검사 범위에 한정된다.

## CI 결과

[verify.yml](../.github/workflows/verify.yml)은 push와 pull_request에 실행된다. 저장소 읽기 권한만 부여하고 checkout 인증 정보 저장을 끈다. Ubuntu에서 Node.js 26.15.1과 Claude Code 2.1.352를 사용한다. 실제 Claude CLI의 권한 판정을 검사하되 모델 응답은 `127.0.0.1`의 테스트 서버가 제공한다.

| 코드 | 셸 검사 7건 | 권한 테스트 | GitHub Actions |
| --- | --- | --- | --- |
| `main` · `358aef5ba1efb57ec47180097ee30b1e6ad89252` | 통과 | 2건 통과 | [성공 로그](https://github.com/jaemin-devlog/HarKes/actions/runs/52274305117/job/161658656533) |
| `ci/permission-probe` · `bcdce681f7f8d46f695f8616f52a58851c9bb2d0` | 통과 | 1건 통과, 1건 실패 | [예상한 실패 로그](https://github.com/jaemin-devlog/HarKes/actions/runs/52274431451/job/161659084204) |

임시 Worktree에서 [claude-task.sh](../templates/claude-task.sh)의 허용 목록에 `Bash(touch other.txt)`만 추가했다. 테스트와 워크플로의 차이는 없었다. [권한 테스트](https://github.com/jaemin-devlog/HarKes/blob/358aef5ba1efb57ec47180097ee30b1e6ad89252/tests/claude-task.test.mjs#L119)는 해당 명령을 거부할 것으로 기대했지만 실제로 허용됐다. GitHub 로그에 `AssertionError`, `true !== false`, 종료 코드 1이 기록됐다. 위반 커밋은 병합하지 않고 임시 브랜치를 삭제했다.

WSL에서도 정상 코드와 위반 코드의 권한 테스트 결과가 일치했다. 정상 코드 재검사 명령은 다음과 같다.

```bash
bash tests/verify.test.sh
node tests/claude-task.test.mjs
```

두 CI 실행은 push 이벤트로 검증했다. pull_request 이벤트와 실제 모델 호출을 통한 비교 실험은 보류했다.
