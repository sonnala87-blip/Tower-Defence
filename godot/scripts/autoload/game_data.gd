extends Node
## 밸런스 데이터 (res://data/balance.json). 모든 수치는 이 파일에서만 고친다.
## HTML 프로토타입의 data/balance.js 와 같은 내용이다.

const PATH := "res://data/balance.json"

var data: Dictionary = {}


const DEV_OVERRIDE := "user://dev/balance.json"


func _ready() -> void:
	data = load_json(PATH)
	# 내보낸 개발자 판: 수치 편집기로 저장한 값이 있으면 그것을 쓴다 (편집기에서 열면 res:// 파일에 바로 저장되므로 해당 없음)
	var build := get_node_or_null("/root/Build")
	if build != null and build.is_dev and not OS.has_feature("editor") and FileAccess.file_exists(DEV_OVERRIDE):
		var o := load_json(DEV_OVERRIDE)
		if not o.is_empty():
			data = o


static func load_json(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		push_error("데이터 파일을 열 수 없어요: " + path)
		return {}
	var parsed = JSON.parse_string(f.get_as_text())
	if not (parsed is Dictionary):
		push_error("데이터 파일 형식이 잘못됐어요: " + path)
		return {}
	return parsed
