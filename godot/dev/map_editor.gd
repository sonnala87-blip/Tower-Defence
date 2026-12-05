extends "res://dev/editor_frame.gd"
## 개발자용 맵 편집기: 적이 지나가는 길과 막힌 칸(바위·나무)을 화면에서 직접 찍는다.
## 길 그리기: 가장자리 칸을 누르면 입구, 이어서 칸을 누르면 가로→세로로 꺾여 이어짐, "길 끝내기"로 성 쪽 밖으로.
## 막힌 칸: 누르거나 끌어서 켜고 끄기. 길이 아닌 칸이 타워를 지을 수 있는 칸이다.

const MD := preload("res://dev/map_data.gd")
const PATH_COLORS := [Color("f4c27a"), Color("ffab91"), Color("a5d6a7"), Color("90caf9")]

var map_i := 0
var path_i := 0
var mode := "path"           # path / block
var map_list: VBoxContainer
var tools: VBoxContainer
var grid: Control
var info_l: Label
var paint := -1              # 끌기 중: 1 = 막기, 0 = 풀기
var last_tile := Vector2i(-99, -99)
var mode_btns := {}
var path_row: HBoxContainer


func _init() -> void:
	super._init()
	title_l.text = "맵 편집기 (개발자 판)"
	add_top_button("▶ 바로 해 보기", play_map, 2)
	var left := VBoxContainer.new()
	left.custom_minimum_size.x = 210
	left.add_theme_constant_override("separation", 6)
	body.add_child(left)
	left.add_child(UIKit.label("맵", 13, UIKit.MUTED, false))
	map_list = VBoxContainer.new()
	map_list.add_theme_constant_override("separation", 4)
	left.add_child(map_list)
	left.add_child(UIKit.label("도구", 13, UIKit.MUTED, false))
	var mrow := HBoxContainer.new()
	left.add_child(mrow)
	for it in [["path", "길 그리기"], ["block", "막힌 칸"]]:
		var b := UIKit.button(it[1], 14, 40)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var id: String = it[0]
		b.pressed.connect(func():
			mode = id
			refresh())
		mrow.add_child(b)
		mode_btns[id] = b
	path_row = HBoxContainer.new()
	path_row.add_theme_constant_override("separation", 4)
	left.add_child(path_row)
	tools = VBoxContainer.new()
	tools.add_theme_constant_override("separation", 4)
	left.add_child(tools)
	for it in [["한 점 취소", _undo], ["길 끝내기 (성 쪽 밖으로)", _finish], ["이 길 지우기", _clear_path], ["+ 길 추가 (갈래)", _add_path]]:
		var b := UIKit.button(it[0], 13, 38)
		b.pressed.connect(it[1])
		tools.add_child(b)
	info_l = UIKit.label("", 13, UIKit.TEXT, false)
	info_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info_l.custom_minimum_size.x = 200
	left.add_child(info_l)

	grid = Control.new()
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	grid.mouse_filter = Control.MOUSE_FILTER_STOP
	grid.draw.connect(_draw_grid)
	grid.gui_input.connect(_grid_input)
	grid.resized.connect(func(): grid.queue_redraw())
	body.add_child(grid)


func open() -> void:
	if main != null and main.game != null:
		var maps: Array = GameData.data.maps
		for i in maps.size():
			if maps[i].id == main.current_map:
				map_i = i
	super.open()


func cols() -> int:
	return int(data.grid.cols)


func rows() -> int:
	return int(data.grid.rows)


func cur() -> Dictionary:
	return data.maps[clampi(map_i, 0, data.maps.size() - 1)]


func refresh() -> void:
	map_i = clampi(map_i, 0, data.maps.size() - 1)
	var m := cur()
	path_i = clampi(path_i, 0, maxi(0, m.paths.size() - 1))
	for c in map_list.get_children():
		c.queue_free()
	for i in data.maps.size():
		var b := UIKit.button(str(data.maps[i].name), 14, 40)
		b.clip_text = true
		if i == map_i:
			UIKit.tint_button(b, UIKit.PRIMARY, UIKit.GOLD)
		var idx: int = i
		b.pressed.connect(func():
			map_i = idx
			path_i = 0
			refresh())
		map_list.add_child(b)
	var nb := UIKit.button("+ 새 맵", 14, 40)
	nb.pressed.connect(func():
		MD.new_map(data)
		map_i = data.maps.size() - 1
		path_i = 0
		mode = "path"
		refresh())
	map_list.add_child(nb)
	for id in mode_btns:
		if id == mode:
			UIKit.tint_button(mode_btns[id], UIKit.PRIMARY, UIKit.GOLD)
		else:
			for st in ["normal", "hover", "pressed"]:
				mode_btns[id].remove_theme_stylebox_override(st)
	for c in path_row.get_children():
		c.queue_free()
	for i in m.paths.size():
		var b := UIKit.button("길 %d" % (i + 1), 13, 36)
		b.add_theme_color_override("font_color", PATH_COLORS[i % PATH_COLORS.size()])
		if i == path_i:
			UIKit.tint_button(b, Color("2e4a8a"), PATH_COLORS[i % PATH_COLORS.size()])
		var pi: int = i
		b.pressed.connect(func():
			path_i = pi
			mode = "path"
			refresh())
		path_row.add_child(b)
	tools.visible = mode == "path"
	var probs := MD.problems(m, cols(), rows())
	var tip := "가장자리 칸을 눌러 입구를 정하고, 꺾이는 칸을 차례로 누르세요." if mode == "path" else "칸을 누르거나 끌어서 바위·나무를 놓고 치워요. 길 위에는 못 놓아요."
	info_l.text = "%s\n\n지을 수 있는 칸 %d개\n%s" % [tip, MD.build_count(m, cols(), rows()),
		("✓ 문제 없음" if probs.is_empty() else "고칠 것:\n· " + "\n· ".join(probs))]
	grid.queue_redraw()
	count_changes()


## 칸 크기와 그리는 자리 (보드 밖 한 칸씩 여유)
func _layout() -> Dictionary:
	var s := grid.size
	var cell := floorf(minf(s.x / (cols() + 2), s.y / (rows() + 2)))
	var origin := Vector2((s.x - cell * cols()) / 2, (s.y - cell * rows()) / 2)
	return {"cell": cell, "origin": origin}


func _tile_at(pos: Vector2) -> Vector2i:
	var l := _layout()
	var p: Vector2 = (pos - l.origin) / l.cell
	return Vector2i(floori(p.x), floori(p.y))


func _center(t: Array, l: Dictionary) -> Vector2:
	return l.origin + (Vector2(float(t[0]), float(t[1])) + Vector2(0.5, 0.5)) * l.cell


func _draw_grid() -> void:
	if data.is_empty():
		return
	var m := cur()
	var l := _layout()
	var cell: float = l.cell
	var pt := MD.all_path_tiles(m, cols(), rows())
	for x in cols():
		for y in rows():
			var t := Vector2i(x, y)
			var r := Rect2(l.origin + Vector2(x, y) * cell, Vector2(cell, cell)).grow(-1)
			var c := Color("6fbf4a")
			if pt.has(t):
				c = Color("d9b77e")
			elif MD.is_blocked(m, t):
				c = Color("3c5a32")
			grid.draw_rect(r, c)
			if MD.is_blocked(m, t):
				var cc := r.get_center()
				grid.draw_colored_polygon(PackedVector2Array([cc + Vector2(0, -cell * 0.32), cc + Vector2(cell * 0.26, cell * 0.22), cc + Vector2(-cell * 0.26, cell * 0.22)]), Color("1f6b2a"))
	grid.draw_rect(Rect2(l.origin, Vector2(cols(), rows()) * cell), UIKit.GOLD, false, 2)
	for i in m.paths.size():
		var p: Array = m.paths[i]
		var col: Color = PATH_COLORS[i % PATH_COLORS.size()]
		var w := 5.0 if i == path_i else 3.0
		for k in range(p.size() - 1):
			grid.draw_line(_center(p[k], l), _center(p[k + 1], l), Color(col.darkened(0.5), 0.9), w + 2)
			grid.draw_line(_center(p[k], l), _center(p[k + 1], l), col, w)
		for k in p.size():
			grid.draw_circle(_center(p[k], l), 6.0 if k == 0 or k == p.size() - 1 else 4.0, col)
		if p.size() > 0:
			var f := UIKit.font_bold
			grid.draw_string(f, _center(p[0], l) + Vector2(-14, -10), "입구", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color.WHITE)
			if MD.is_finished(p, cols(), rows()):
				grid.draw_string(f, _center(p[p.size() - 1], l) + Vector2(-8, -10), "성", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color.WHITE)


func _grid_input(ev: InputEvent) -> void:
	if ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_LEFT:
		if ev.pressed:
			_tap(_tile_at(ev.position), true)
		else:
			paint = -1
			last_tile = Vector2i(-99, -99)
	elif ev is InputEventMouseMotion and (ev.button_mask & MOUSE_BUTTON_MASK_LEFT) and mode == "block":
		_tap(_tile_at(ev.position), false)


func _tap(t: Vector2i, first: bool) -> void:
	var m := cur()
	if t == last_tile:
		return
	last_tile = t
	if mode == "block":
		var on := MD.is_blocked(m, t)
		if first:
			paint = 0 if on else 1
		if (paint == 1) != on:
			MD.toggle_blocked(m, t, cols(), rows())
	else:
		if not first:
			return
		if m.paths.is_empty():
			m.paths.append([])
			path_i = 0
		var p: Array = m.paths[path_i]
		if MD.is_finished(p, cols(), rows()):
			hint("이 길은 이미 끝났어요. '한 점 취소'로 끝을 풀거나 '+ 길 추가'로 새 갈래를 그려요.")
			return
		if not MD.extend_path(p, t, cols(), rows()):
			hint("입구는 보드 가장자리 칸에서 시작해요." if p.is_empty() else "이 칸으로는 이을 수 없어요.")
			return
		MD.clear_blocked_on_paths(m, cols(), rows())
	refresh()


func _undo() -> void:
	var m := cur()
	if m.paths.size() > 0:
		MD.undo_point(m.paths[path_i])
	refresh()


func _finish() -> void:
	var m := cur()
	if m.paths.is_empty() or not MD.finish_path(m.paths[path_i], cols(), rows()):
		hint("길 끝은 보드 가장자리 칸이어야 해요. 성 쪽 가장자리 칸까지 이은 뒤 눌러요.")
	refresh()


func _clear_path() -> void:
	var m := cur()
	if m.paths.size() > 0:
		m.paths.remove_at(path_i)
	refresh()


func _add_path() -> void:
	var m := cur()
	m.paths.append([])
	path_i = m.paths.size() - 1
	mode = "path"
	refresh()


func problems() -> Array:
	var out := []
	for m in data.maps:
		out.append_array(MD.problems(m, cols(), rows()))
	return out


## 이 맵으로 새 판 시작
func play_map() -> void:
	var probs := MD.problems(cur(), cols(), rows())
	if probs.size() > 0:
		hint("아직 해 볼 수 없어요: " + probs[0])
		return
	visible = false
	was_paused = false
	if main != null:
		main.new_game(cur().id)
		main.toast(str(cur().name) + " 시작")
