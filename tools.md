# 도구 기록

2026-12-28 설치. 위치는 WSL2 `Ubuntu-24.04`, 사용자 `dev`의 `~/.local`이다. 관리자 권한으로 설치한 것은 apt 패키지뿐이다.

| 도구 | 고정 버전 | 출처 | 확인한 것 |
|---|---|---|---|
| Agent of Empires | 1.31.0 | GitHub 릴리스 `aoe-linux-amd64.tar.gz` | SHA-256 `2da2b445f9d8a70da95388acf93baa324c368f941bf60a3d240f734df3b81ff2` 일치 |
| OpenSpec | 2.4.2 | npm `@fission-ai/openspec` | `tools/openspec/package-lock.json`으로 고정, `npm audit` 0건 |
| Codex CLI | 0.180.0 | npm `@openai/codex` | `npm audit` 0건 |
| Claude Code | 2.1.352 (stable) | npm `@anthropic-ai/claude-code` | `npm audit` 0건 |
| Node.js | 26.15.1 LTS | nodejs.org | 공식 SHASUMS256 일치 |
| tmux / Git | 3.4 / 2.43.0 | Ubuntu apt | AoE 요구 버전은 tmux 3.4 이상 |

AoE와 OpenSpec 저장소에 게시된 보안 공지는 설치일 기준 없었다. 공지가 없다는 것이 안전하다는 증거는 아니다. 소스 감사는 하지 않았다.

## 적용한 설정

- **AoE** (`~/.config/agent-of-empires/config.toml`): `yolo_mode_default = false`, `pre_trust_agent_folders = false`, `agent_hooks = false`, `update_check_mode = "notify"`. 텔레메트리는 기본값이 꺼짐이다.
- **OpenSpec**: 기본으로 켜져 있던 텔레메트리를 `openspec config set telemetry.enabled false`로 껐다.
- **WSL** (`/etc/wsl.conf`): 기본 사용자 `dev`, `appendWindowsPath=false`. WSL에서 Windows용 `codex`/`claude`가 잘못 실행되는 것을 막는다.
- **실행할 때만 적용하는 제한**: `claude -p`의 `--strict-mcp-config`와 권한 옵션, `codex exec`의 `--disable apps`. 전역 설정은 바꾸지 않으므로 평소 쓰는 대화형 세션에는 커넥터가 그대로 붙는다.

## 계획과 다른 점

- **OpenSpec의 `tar` 교체**: 하위 의존성 `tar` 7.5.24에 high 등급 공지가 있어 `overrides`로 8.2.3을 쓴다. OpenSpec이 공식 지원하는 조합은 아니다. `init` 결과가 원래 구성과 같은 것만 확인했다. OpenSpec이 의존성을 올리면 이 override를 지운다.
- **AoE 로컬 데몬**: 1.31.0은 `aoe add`와 `aoe session start`에도 데몬이 필요하다. `aoe serve --core-only`로 켜면 웹 화면과 TCP 포트를 열지 않는다. 새 TCP 포트가 생기지 않는 것을 확인했다.
- **AoE 훅 승인**: `agent_hooks = false`여도 세션 시작 전에 `aoe hooks approve`가 필요하다. 승인하면 `~/.claude/settings.json`과 `~/.codex/hooks.json`에 세션 ID를 읽는 훅이 추가된다. 대상은 `aoe hooks status`로 볼 수 있다. 2026-12-28에 승인했고, 추가된 훅은 Claude 2개(`SessionStart`, `UserPromptSubmit`)와 Codex 1개(`SessionStart`)다. 되돌리려면 `~/.config/agent-of-empires/state.toml`의 `has_acknowledged_agent_hooks`를 `false`로 바꾸고 두 파일에서 `aoe-hooks` 항목을 지운다.

## 업데이트

릴리스 노트와 보안 공지를 확인한 뒤 버전을 직접 올리고 이 표를 고친다. AoE는 최신 릴리스에만 보안 수정을 제공하므로 오래 방치하지 않는다.
