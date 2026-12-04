extends ColorRect
## 개발자용 수치 편집기. 개발자 판에서만 (res://dev/ 는 정식 판에 들어가지 않음).
## - 왼쪽: 그룹(경제·타워·특화·적·유닛·보스전·전장 카드) → 가운데: 항목 → 오른쪽: 숫자 칸
## - −/+ 버튼(터치) 또는 직접 입력(마우스·키보드). 바꾼 값은 바로 게임에 반영
## - "실제 게임에 저장": 편집기에서 열었으면 res://data/balance.json, 내보낸 개발자 판이면 user://dev/balance.json
##   저장 전에 기존 파일을 user://dev/backups/ 에 백업

const SD := preload("res://dev/stat_data.gd")

var main: Node
var data: Dictionary          # GameData.data (게임이 쓰는 바로 그 값)
var original: Dictionary      # 파일에 저장된 값 (바뀐 값 비교·되돌리기용)
var group := "economy"
var item := ""
var was_paused := true

var group_box: VBoxContainer
var item_box: VBoxContainer
var field_box: VBoxContainer
var field_scroll: ScrollContainer
var changed_l: Label
var status_l: Label
var title_l: Label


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
	panel.add_theme_stylebox_override("panel", UIKit.box(UIKit.NAVY, UIKit.GOLD, 16, 2, 14))
	m.add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	panel.add_child(v)

	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 8)
	v.add_child(top)
	title_l = UIKit.label("수치 편집기", 22, UIKit.ACCENT)
	top.add_child(title_l)
	changed_l = UIKit.label("", 15, UIKit.MUTED, false)
	changed_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(changed_l)
	var revert := UIKit.button("되돌리기", 15, 44)
	revert.pressed.connect(revert_all)
	var save := UIKit.button("실제 게임에 저장", 15, 44)
	UIKit.tint_button(save, Color("e8833a"), UIKit.GOLD)
	save.pressed.connect(save_now)
	var close := UIKit.button("닫기", 15, 44)
	close.pressed.connect(close_tuner)
	for b in [revert, save, close]:
		b.custom_minimum_size.x = 96
		top.add_child(b)

	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 10)
	v.add_child(body)
	group_box = VBoxContainer.new()
	group_box.custom_minimum_size.x = 130
	group_box.add_theme_constant_override("separation", 6)
	body.add_child(group_box)
	var item_scroll := ScrollContainer.new()
	item_scroll.custom_minimum_size.x = 190
	item_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	body.add_child(item_scroll)
	item_box = VBoxContainer.new()
	item_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	item_box.add_theme_constant_override("separation", 6)
	item_scroll.add_child(item_box)
	field_scroll = ScrollContainer.new()
	field_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	field_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	body.add_child(field_scroll)
	field_box = VBoxContainer.new()
	field_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	field_box.add_theme_constant_override("separation", 4)
	field_scroll.add_child(field_box)

	status_l = UIKit.label("", 13, UIKit.MUTED, false)
	status_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(status_l)


func open() -> void:
	data = GameData.data
	original = data.duplicate(true)
	var f := GameData.load_json(SD.save_target())
	if not f.is_empty():
		original = f  # 비교 기준은 저장된 파일
	if main != null:
		was_paused = main.paused
		main.paused = true
	title_l.text = "수치 편집기 (개발자 판)"
	_hint()
	_groups()
	select_group(group)
	visible = true


func close_tuner() -> void:
	visible = false
	if main != null:
		main.paused = was_paused
		main.update_hud()
		if main.has_method("refresh_panel"):
			main.refresh_panel()


func _hint(extra: String = "") -> void:
	var where := "게임 파일(res://data/balance.json)" if SD.save_target().begins_with("res://") else "개발자 판 저장 파일(user://dev/balance.json)"
	status_l.text = (extra + "\n" if extra != "" else "") + "바꾼 값은 바로 게임에 반영돼요 (적 체력은 새로 나오는 적부터). 저장하면 %s에 쓰고, 기존 파일은 백업해 둬요." % where


func _groups() -> void:
	for c in group_box.get_children():
		c.queue_free()
	for g in SD.GROUPS:
		if not data.has(g[2]):
			continue
		var b := UIKit.button(g[1], 15, 44)
		var gid: String = g[0]
		b.pressed.connect(func(): select_group(gid))
		b.set_meta("id", gid)
		group_box.add_child(b)


func select_group(gid: String) -> void:
	group = gid
	for b in group_box.get_children():
		_mark(b, b.get_meta("id", "") == gid)
	for c in item_box.get_children():
		c.queue_free()
	var its := SD.items(data, gid)
	for it in its:
		var b := UIKit.button(it.name, 14, 40)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.clip_text = true
		var key: String = it.key
		b.pressed.connect(func(): select_item(key))
		b.set_meta("id", key)
		item_box.add_child(b)
	item_box.get_parent().visible = its.size() > 1
	select_item(its[0].key if its.size() > 0 else "")


func select_item(key: String) -> void:
	item = key
	for b in item_box.get_children():
		_mark(b, b.get_meta("id", "") == key)
	_fields()


func _mark(b: Button, on: bool) -> void:
	if on:
		UIKit.tint_button(b, UIKit.PRIMARY, UIKit.GOLD)
	else:
		for st in ["normal", "hover", "pressed"]:
			b.remove_theme_stylebox_override(st)


func _fields() -> void:
	for c in field_box.get_children():
		c.queue_free()
	for f in SD.fields(data, group, item):
		field_box.add_child(_row(f))
	field_scroll.scroll_vertical = 0
	_count()


func _row(f: Dictionary) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	var path: String = f.path
	var l := UIKit.label(f.label, 14, UIKit.TEXT, false)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.clip_text = true
	l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	l.tooltip_text = path
	l.mouse_filter = Control.MOUSE_FILTER_PASS
	row.add_child(l)
	var orig_l := UIKit.label("", 12, UIKit.ACCENT, false)
	orig_l.custom_minimum_size.x = 86
	orig_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(orig_l)
	var minus := UIKit.button("−", 18, 40)
	minus.custom_minimum_size.x = 44
	var edit := LineEdit.new()
	edit.custom_minimum_size = Vector2(92, 40)
	edit.alignment = HORIZONTAL_ALIGNMENT_CENTER
	edit.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_NUMBER_DECIMAL
	var plus := UIKit.button("+", 18, 40)
	plus.custom_minimum_size.x = 44
	for c in [minus, edit, plus]:
		row.add_child(c)
	var show := func():
		var v: float = SD.get_at(data, path)
		edit.text = _fmt(v)
		var o = SD.get_at(original, path)
		var changed: bool = o != null and not is_equal_approx(float(o), v)
		orig_l.text = ("원래 " + _fmt(float(o))) if changed else ""
		l.add_theme_color_override("font_color", UIKit.ACCENT if changed else UIKit.TEXT)
		_count()
	var apply := func(v: float):
		if not SD.set_at(data, path, v):
			_hint("이 값은 쓸 수 없어요: " + str(v))
		show.call()
	minus.pressed.connect(func():
		var v: float = SD.get_at(data, path)
		apply.call(snappedf(v - SD.step_for(v), 0.001)))
	plus.pressed.connect(func():
		var v: float = SD.get_at(data, path)
		apply.call(snappedf(v + SD.step_for(v), 0.001)))
	edit.text_submitted.connect(func(t): apply.call(float(t) if t.is_valid_float() else NAN))
	edit.focus_exited.connect(func():
		if edit.text.is_valid_float() and not is_equal_approx(float(edit.text), SD.get_at(data, path)):
			apply.call(float(edit.text))
		else:
			show.call())
	show.call()
	return row


static func _fmt(v: float) -> String:
	if v == floorf(v):
		return str(int(v))
	return str(snappedf(v, 0.001))


func _count() -> void:
	var n := SD.diff(original, data).size()
	changed_l.text = ("  저장 안 한 변경 %d개" % n) if n > 0 else "  변경 없음"
	changed_l.add_theme_color_override("font_color", UIKit.ACCENT if n > 0 else UIKit.MUTED)


func revert_all() -> void:
	# GameData.data 를 같은 객체로 유지한 채 값만 되돌린다 (게임이 이 객체를 들고 있음)
	_copy_into(data, original)
	_fields()
	_hint("저장된 값으로 되돌렸어요.")


static func _copy_into(dst, src) -> void:
	if dst is Dictionary:
		for k in src:
			if dst.has(k) and (dst[k] is Dictionary or dst[k] is Array) and typeof(dst[k]) == typeof(src[k]):
				_copy_into(dst[k], src[k])
			else:
				dst[k] = src[k] if not (src[k] is Dictionary or src[k] is Array) else src[k].duplicate(true)
	elif dst is Array:
		for i in mini(dst.size(), src.size()):
			if (dst[i] is Dictionary or dst[i] is Array) and typeof(dst[i]) == typeof(src[i]):
				_copy_into(dst[i], src[i])
			else:
				dst[i] = src[i]


func save_now() -> void:
	var r := SD.save(data)
	if r.ok:
		original = data.duplicate(true)
		_fields()
		_hint("저장했어요: %s%s" % [r.path, ("  (백업: %s)" % ProjectSettings.globalize_path(r.backup)) if r.backup != "" else ""])
		if main != null:
			main.toast("수치를 저장했어요")
	else:
		_hint("저장 못 했어요: " + str(r.error))
