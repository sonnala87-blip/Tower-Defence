extends Node
## 밸런스 데이터 (res://data/balance.json). 모든 수치는 이 파일에서만 고친다.
## HTML 프로토타입의 data/balance.js 와 같은 내용이다.

const PATH := "res://data/balance.json"

var data: Dictionary = {}


func _ready() -> void:
	data = load_json(PATH)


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
