# 세모귀 디펜스 (Godot 4.7)

HTML 프로토타입을 옮긴 출시용 프로젝트입니다. 한 프로젝트로 스팀(PC, 마우스)과 구글 플레이(안드로이드, 터치)에 모두 냅니다.

## 내 PC에서 열기

1. Godot 4.7 (Standard 판)을 받습니다: https://godotengine.org/download
2. Godot를 켜고 **가져오기(Import)** → 이 `godot` 폴더의 `project.godot` 선택 → **가져오기 및 편집**.
3. 오른쪽 위 ▶ (F5) 를 누르면 게임이 실행됩니다. 편집기에서 실행하면 늘 **개발자 판**이라 왼쪽 아래 🐞 버튼이 보입니다.

## 개발자 판과 정식 판

| | 개발자 판 | 정식 판 (스토어) |
|---|---|---|
| 만드는 법 | 편집기 실행, 또는 내보내기 "PC 개발자" / "Android 개발자" | 내보내기 "PC 정식 (Steam)" / "Android 정식 (Google Play)" |
| 개발 도구 (`dev/` 폴더) | 들어 있음 (🐞 디버그, 편집기들) | 폴더째 빠짐 |
| 저장 위치 | `user://dev/` | `user://` |

### 수치 편집기 (개발자 판)

🐞 → **수치 편집기**. 경제·타워·특화·적·유닛·보스전·전장 카드의 숫자를 −/+ 버튼이나 직접 입력으로 바꿉니다. 바꾼 값은 바로 게임에 반영되고, 노란 글씨로 원래 값이 보입니다.

- **실제 게임에 저장**: Godot 편집기에서 실행했으면 `data/balance.json`(정식 판에도 들어가는 진짜 수치 파일)에 씁니다. 내보낸 개발자 판에서는 `user://dev/balance.json`에 쓰고, 다음 실행부터 그 값을 씁니다.
- 저장하기 전에 기존 파일을 `user://dev/backups/`에 백업합니다. **되돌리기**는 마지막으로 저장한 값으로 돌립니다.
- 저장한 뒤에는 git에서 `data/balance.json` 변경을 확인하고 커밋하면 됩니다.

개발 도구는 `Build.dev_tools_script()` 로만 불러옵니다. 게임 코드에서 `res://dev/` 를 직접 적으면 자동 테스트가 실패합니다.

## 확인 도구

```bash
godot --headless --path . -s res://tests/run_tests.gd   # 규칙 자동 테스트
godot --headless --path . -s res://tools/simulate.gd    # 밸런스 봇 6판
GODOT=godot tools/shots.sh                               # PC·모바일 화면 캡처 → build/shots/
```

## 폴더

- `scripts/sim/` 게임 규칙 (화면과 무관, 테스트 대상)
- `scripts/view/` 3D 화면 (툰 셰이딩, 모델, 이펙트, 카메라)
- `scripts/ui/`, `scripts/main.gd` 화면 UI와 입력 (마우스·터치·키보드)
- `data/balance.json` 수치, `data/assets.json` 블렌더 GLB 목록
- `dev/` 개발자 판 전용 도구
