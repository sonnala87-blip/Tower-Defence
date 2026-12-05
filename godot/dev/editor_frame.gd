extends ColorRect
## 개발자 편집기 공통 틀: 남색 바탕 + 금테 패널, 위쪽 제목·변경 수·되돌리기·저장·닫기, 아래 안내 줄.
## 수치·웨이브·맵 편집기가 이어받는다. 모두 GameData.data 를 직접 고치고(바로 반영), 저장은 stat_data.gd 로.

const SD := preload("res://dev/stat_data.gd")

var main: Node
var data: Dictionary
var original: Dictionary
var was_paused := true
var title_l: Label
var changed_l: Label
var status_l: Label
var top: HBoxContainer
var body: Control


func _init() -> void:
	color = Color(0.04, 0.05, 0.08, 0.7)
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	theme = UIKit.make_theme()
	var m := MarginContainer.new()
	m.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		m.add_theme_constant_override("margin_" + side, 16)
	add_child(m)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UIKit.box(Color(26 / 255.0, 35 / 255.0, 80 / 255.0, 0.97), UIKit.GOLD, 16, 2, 14))
	m.add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	panel.add_child(v)
	top = HBoxContainer.new()
	top.add_theme_constant_override("separation", 8)
	v.add_child(top)
	title_l = UIKit.label("", 22, UIKit.ACCENT)
	top.add_child(title_l)
	changed_l = UIKit.label("", 15, UIKit.MUTED, false)
	changed_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(changed_l)
	add_top_button("되돌리기", revert_all)
	var save := add_top_button("실제 게임에 저장", save_now)
	UIKit.tint_button(save, Color("e8833a"), UIKit.GOLD)
	add_top_button("닫기", close_editor)
	body = HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 10)
	v.add_child(body)
	status_l = UIKit.label("", 13, UIKit.MUTED, false)
	status_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(status_l)


func add_top_button(text: String, cb: Callable, at: int = -1) -> Button:
	var b := UIKit.button(text, 15, 44)
	b.custom_minimum_size.x = 96
	b.pressed.connect(cb)
	top.add_child(b)
	if at >= 0:
		top.move_child(b, at)
	return b


func open() -> void:
	data = GameData.data
	original = data.duplicate(true)
	var f := GameData.load_json(SD.save_target())
	if not f.is_empty():
		original = f
	if main != null:
		was_paused = main.paused
		main.paused = true
	visible = true
	refresh()
	hint()


func close_editor() -> void:
	visible = false
	if main != null:
		main.paused = was_paused
		main.update_hud()


## 이어받는 쪽에서 다시 그리기
func refresh() -> void:
	count_changes()


## 저장 전 검사 (이어받는 쪽에서). 문제 목록
func problems() -> Array:
	return []


func hint(extra: String = "") -> void:
	var where := "게임 파일(res://data/balance.json)" if SD.save_target().begins_with("res://") else "개발자 판 저장 파일(user://dev/balance.json)"
	status_l.text = (extra + "\n" if extra != "" else "") + "바꾼 내용은 바로 게임에 반영돼요. 저장하면 %s에 쓰고, 기존 파일은 백업해 둬요." % where


func count_changes() -> int:
	var n := SD.diff(original, data).size()
	# 배열 길이가 달라진 것(웨이브·맵·길 추가/삭제)은 diff 가 못 세므로 따로
	if JSON.stringify(original) != JSON.stringify(data) and n == 0:
		n = 1
	changed_l.text = ("  저장 안 한 변경 있음 (%d)" % n) if n > 0 else "  변경 없음"
	changed_l.add_theme_color_override("font_color", UIKit.ACCENT if n > 0 else UIKit.MUTED)
	return n


func revert_all() -> void:
	# GameData.data 객체는 그대로 두고 내용만 바꾼다 (게임과 화면이 이 객체를 들고 있음)
	for k in original:
		data[k] = original[k].duplicate(true) if (original[k] is Dictionary or original[k] is Array) else original[k]
	refresh()
	hint("저장된 값으로 되돌렸어요.")


func save_now() -> void:
	var probs := problems()
	if probs.size() > 0:
		hint("저장 못 했어요. 먼저 고칠 것: " + " / ".join(probs.slice(0, 4)))
		return
	var r := SD.save(data)
	if r.ok:
		original = data.duplicate(true)
		refresh()
		hint("저장했어요: %s%s" % [r.path, ("  (백업: %s)" % ProjectSettings.globalize_path(r.backup)) if r.backup != "" else ""])
		if main != null:
			main.toast("저장했어요")
	else:
		hint("저장 못 했어요: " + str(r.error))


## −/값/+ 한 묶음 (터치용 큰 버튼 + 직접 입력)
func stepper(label: String, value: float, step: float, on_set: Callable, width: int = 64) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 2)
	if label != "":
		var l := UIKit.label(label, 12, UIKit.MUTED, false)
		h.add_child(l)
	var minus := UIKit.button("−", 16, 40)
	minus.custom_minimum_size.x = 40
	var e := LineEdit.new()
	e.custom_minimum_size = Vector2(width, 40)
	e.alignment = HORIZONTAL_ALIGNMENT_CENTER
	e.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_NUMBER_DECIMAL
	e.text = fmt(value)
	var plus := UIKit.button("+", 16, 40)
	plus.custom_minimum_size.x = 40
	minus.pressed.connect(func(): on_set.call(snappedf(float(e.text) - step, 0.01)))
	plus.pressed.connect(func(): on_set.call(snappedf(float(e.text) + step, 0.01)))
	e.text_submitted.connect(func(t): on_set.call(float(t) if t.is_valid_float() else -1.0))
	for c in [minus, e, plus]:
		h.add_child(c)
	return h


static func fmt(v: float) -> String:
	if v == floorf(v):
		return str(int(v))
	return str(snappedf(v, 0.01))
