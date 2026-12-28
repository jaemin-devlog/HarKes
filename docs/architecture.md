# 검증 구조

HarKes는 에이전트의 변경을 사람이 승인한 계약과 실제 실행 결과로 판정한다. 자동 검증은 셸 스크립트와 Git, 프로젝트의 기존 검사만 쓰며 모델을 호출하지 않는다. 사용 방법은 [README](../README.md)에 있다.

## 흐름

```mermaid
flowchart TD
  A[사람: 작업 계약 승인<br/>task.md] --> B[단일 또는 두 세션 실행]
  B --> C[범위 검사 check-scope.sh<br/>관련 검사 verify.sh fast]
  C --> D[사람: 변경 통합]
  D --> E[전체 필수 검사 verify.sh]
  E --> F[근거 기록: SHA, 종료 코드, 시간, 로그<br/>PR 양식]
  F --> G[PR CI: 같은 verify.sh]
  G --> H{자동 검사와 사람 검토}
  H -->|통과 및 승인| I[사람: merge]
  H -->|실패 또는 근거 부족| J[중단하고 원인 보고]
```

## 무엇이 무엇을 보장하나

| 구분 | 담당 | 내용 |
|---|---|---|
| 코드로 강제 | `claude-task.sh` | 실행 전 기준 커밋과 깨끗한 상태, 파일 하나와 정해진 명령만 허용, 커넥터 차단, 실행 후 범위 검사 |
| | `check-scope.sh` | 기준 커밋 이후의 커밋, 스테이징, 작업 폴더, 새 파일을 승인한 경로와 비교 |
| | `verify.sh` | 필수 검사의 실패·시간 초과·명령 없음·미실행·미설정 차단, 검사 중 변경 감지, 근거 만료 확인 |
| 문서로 규정 | `AGENTS.md`, `task.md` | 역할, 유지할 동작, 수용 기준과 검증 방법, 보고 방식 |
| 사람이 판단 | PR 양식 | 테스트가 기준을 제대로 검사하는지, 선택 검사의 위험, 검증 정책 변경, merge |

수용 기준과 테스트의 연결은 사람이 표에 적고 확인한다. 스크립트는 그 표가 맞는지 판정하지 않는다.

## 보장하지 않는 것

- **보안 격리가 아니다.** 범위 검사는 `.gitignore`에 걸린 파일, Worktree 밖의 변경, 네트워크 호출, 저장소에 남지 않는 작용을 보지 못한다. 프로젝트 검사는 에이전트가 쓴 테스트 코드를 실행하므로 그 코드는 실행한 사용자의 권한을 갖는다.
- **근거는 위조를 막지 않는다.** 요약 파일은 서명이 없는 텍스트다. 실수로 지난 결과를 쓰는 것을 막는다.
- **PR은 자기 검사를 바꿀 수 있다.** `scripts/verify.sh`, 테스트, CI가 바뀐 PR은 CI가 통과해도 그 변경을 사람이 따로 검토한다.
- **로컬과 PR의 SHA는 다르다.** `pull_request` 이벤트는 PR과 대상 브랜치를 합친 커밋을 검사한다. 둘 다 기록한다.
- **CI가 있다고 merge가 막히는 것은 아니다.** 필수 상태 검사는 저장소 소유자가 따로 설정해야 한다.
- 테스트가 0개인데 성공하는 러너, 틀린 테스트, 코드의 전체 정확성은 판정하지 않는다.

## 설계안에서 바꾸거나 정한 것

| 문제 | 근거 | 결정 |
|---|---|---|
| 검사 목록의 오타(`chek unit …`)가 오류만 출력하고 지나가 필수 검사가 빠진 채 통과한다. 설계안에 없던 경우다 | 재현: 오타 줄 뒤에도 스크립트가 계속 실행됨 | 검사 목록에서 실패한 줄을 필수 실패로 처리 |
| 최종 상태만 비교하면 스테이징이나 중간 커밋에 남은 범위 밖 변경을 놓친다 | 재현: 스테이징한 뒤 파일만 되돌린 경우, 커밋한 뒤 되돌린 경우 | 커밋마다, 스테이징, 작업 폴더를 단계별로 검사 |
| `assume-unchanged` 표시가 있는 파일은 수정돼도 `git diff`에 나오지 않는다 | 재현 | 표시가 있으면 확인 불가(2)로 멈춤 |
| 허용 명령인 검사가 다른 파일을 바꿀 수 있다. 파일 수정 권한 규칙은 검사 안에서 실행된 코드에 적용되지 않는다 | 재현: 검사가 `generated.txt`를 생성 | `claude-task.sh`가 끝날 때 범위 검사를 자동 실행 |
| 상세 로그를 둘 위치가 정해져 있지 않다 | Codex 샌드박스에서 Worktree의 `.git`은 읽기 전용 | 임시 폴더가 기본, `VERIFY_LOG_DIR`로 지정 |
| fast를 "작업에 대해 승인한 검사"로 하려면 검사 이름을 인자로 받아야 한다 | Claude 권한은 명령 전체가 일치해야 하므로 인자마다 권한이 늘어난다 | fast는 저장소 단위로 표시. 작업별로 볼 검사는 계약에 적는다 |
| 권한 목록에 fast를 더하면서 full을 뺄지 | full은 이미 허용돼 있고 fast는 그 일부만 실행한다 | 둘 다 정확한 명령으로 허용. `evidence`, 다른 인자, 명령 묶음, 범위 검사는 계속 거부 |
| "근거 만료"를 사람이 SHA를 비교해 판단해야 한다 | 커밋하지 않은 변경은 SHA에 나타나지 않는다 | `verify.sh evidence`가 커밋, 변경, 새 파일을 묶은 값을 비교 |

`skip`은 이전에 다른 검사가 통과하면 성공으로 끝났다. 이제 필수 미실행으로 완료를 막는다. 기존 저장소에 적용할 때 주의할 유일한 비호환 변경이다.

## 참고한 원본

2026-12-28에 원문을 열어 해당 내용이 있는지 확인했다. 파일을 복사하거나 설치하지 않고 원칙만 다시 썼다. 원문을 전부 감사한 것은 아니다.

| 원본 | 확인한 내용 | 적용한 곳 |
|---|---|---|
| [OpenAI: Harness engineering](https://openai.com/index/harness-engineering/) | 문서만으로는 일관성이 유지되지 않아 린터와 구조 테스트로 강제한다 | 범위와 필수 검사를 스크립트로 강제 |
| [OpenAI: Codex best practices](https://learn.chatgpt.com/guides/best-practices) (설계안의 주소에서 옮겨짐) | 목표·제약·완료 조건을 적고 반복 규칙은 `AGENTS.md`에 둔다 | `task.md`, `AGENTS.md` |
| [OpenAI: Codex Prompting Guide](https://developers.openai.com/cookbook/examples/codex/codex_prompting_guide) | 관련 없는 변경을 보존하고, 대표 작업과 합격 검사를 남겨 지침을 하나씩 바꿔 비교한다 | 유지할 동작 항목 |
| [OpenAI: Rethinking skills and prompts](https://developers.openai.com/blog/rethinking-skills-and-prompts-for-gpt-6-astra) | 스킬과 지침이 많으면 문맥이 부풀고, 테스트를 재촉하는 지침은 불필요한 테스트로 이어질 수 있다 | 공통 규칙 7줄 유지, 작업 중에는 fast |
| [Anthropic: Claude Code best practices](https://code.claude.com/docs/en/best-practices) | 서브에이전트는 요청을 따로 보내고 문맥을 다시 모아야 한다 | 검증 에이전트를 두지 않음 |
| [Anthropic: Effective harnesses](https://www.anthropic.com/research/effective-harnesses-for-long-running-agents) | 제대로 검사하지 않고 완료로 표시하거나 일찍 끝났다고 판단한 사례가 있었다 | 완료는 종료 코드와 기록으로 판정 |
| [Anthropic: Building a C compiler](https://www.anthropic.com/research/building-c-compiler) | 출력은 몇 줄만 보여 주고 나머지는 로그 파일에 둔다. 이 글의 `--fast`는 무작위 1~10% 표본이다 | 로그 분리. fast의 의미는 가져오지 않음 |
| [Anthropic: Harness design](https://www.anthropic.com/research/harness-design-long-running-apps) | 평가를 분리하면 도움이 되지만 평가 모델도 문제를 보고 넘어간 일이 있었다 | 모델 의견을 통과 근거로 쓰지 않음 |
| [Anthropic: Demystifying evals](https://www.anthropic.com/research/demystifying-evals-for-ai-agents) | 코드·모델·사람 평가를 나누고 에이전트의 말이 아닌 결과 상태를 본다 | 자동 상태와 사람 확인을 분리 |
| [Google: Gemini CLI `GEMINI.md`](https://github.com/google-gemini/gemini-cli/blob/main/GEMINI.md) | 무거운 전체 검사는 마지막에 한 번, 고치는 동안은 빠른 개별 검사를 쓴다 | fast와 full의 실행 시점 |
| [Google: Code Review](https://google.github.io/eng-practices/review/reviewer/looking-for.html) | 코드가 틀렸을 때 테스트가 실제로 실패하는지 본다 | PR 확인 항목, 스크립트를 약화한 변형 시험 |
| [superpowers: verification-before-completion](https://github.com/obra/superpowers/blob/main/skills/verification-before-completion/SKILL.md) (MIT) | 새로 실행한 근거 없이 완료를 말하지 않는다. 에이전트의 완료는 변경 내용으로 확인한다 | 근거 만료, 범위 검사 |
| [ECC: verification-loop](https://github.com/affaan-m/ECC/blob/main/skills/verification-loop/SKILL.md) (MIT) | 빌드·타입·린트·테스트·보안·diff 단계, 비적용 상태를 구분한다 | 있는 검사만 등록, `NOT_APPLICABLE` |
| [OpenSpec: verify-change](https://github.com/Fission-AI/OpenSpec/blob/main/skills/openspec-verify-change/SKILL.md), [workflows](https://github.com/Fission-AI/OpenSpec/blob/main/docs/workflows.md) (MIT) | 결과는 조언이며 보관을 막지 않는다. 확인 못 한 항목을 따로 표시한다 | 필요할 때만 사용. 통과 판정에 쓰지 않음 |
| [Spec Kit: checklist](https://github.com/github/spec-kit/blob/main/templates/commands/checklist.md) (MIT) | 요구사항 문장 자체를 구현 전에 점검한다 | 검증 방법이 없는 필수 기준은 실행하지 않음 |
| [Anthropic: webapp-testing](https://github.com/anthropics/skills/blob/main/skills/webapp-testing/SKILL.md) | Playwright로 웹 동작을 확인한다 | 적용하지 않음. 웹 UI 프로젝트에서만 참고 |
| [GitHub: Secure use](https://docs.github.com/en/actions/reference/security/secure-use) | Action을 전체 SHA로 고정하고 토큰은 최소 권한으로, 신뢰하지 않는 PR에 `pull_request_target`을 쓰지 않는다 | 기존 CI 설정 유지 |
| [GitHub: Required status checks](https://docs.github.com/en/pull-requests/how-tos/merge-and-close-pull-requests/troubleshooting-required-status-checks) | 조건으로 건너뛴 job은 성공으로 보고된다 | CI 템플릿에 주의 문구 |
| [Gitleaks](https://github.com/gitleaks/gitleaks), [OSV-Scanner](https://github.com/google/osv-scanner) | 저장소가 열리는 것만 확인했다 | 기본 검사에 넣지 않음 |
