extends Node
## 빌드 종류 구분: 개발자 판(dev) / 정식 판(release)
##
## - 개발자 판: Godot 편집기에서 실행하거나, 내보내기 설정의 "개발자" 판(기능 태그 "dev")으로 만든 실행 파일.
##   개발 도구(res://dev/)가 들어 있고, 🐞 디버그 버튼과 편집기 화면을 열 수 있다.
## - 정식 판: 스토어(스팀, 구글 플레이)에 올리는 판. 내보내기 설정에서 res://dev/ 폴더를 빼고 만든다.
##   그래서 개발 도구 코드가 아예 들어가지 않는다.
## - 저장 파일도 나눈다: 개발자 판은 user://dev/ 아래, 정식 판은 user:// 바로 아래.

const DEV_TOOLS := "res://dev/dev_tools.gd"

var is_dev := false
var save_dir := "user://"


func _ready() -> void:
	is_dev = (OS.has_feature("dev") or OS.has_feature("editor")) and ResourceLoader.exists(DEV_TOOLS)
	save_dir = "user://dev/" if is_dev else "user://"
	DirAccess.make_dir_recursive_absolute(save_dir)


## 개발 도구 스크립트 (정식 판에는 없으므로 null)
func dev_tools_script() -> Script:
	if not is_dev:
		return null
	return load(DEV_TOOLS)


## 터치 화면 기기인지 (모바일 UI 크기와 안내 문구에 사용)
func is_touch() -> bool:
	# --touch: PC에서 모바일 화면을 흉내 낼 때 (화면 캡처 도구가 사용)
	return DisplayServer.is_touchscreen_available() or OS.has_feature("mobile") or OS.get_cmdline_user_args().has("--touch")


func save_path(file: String) -> String:
	return save_dir + file
