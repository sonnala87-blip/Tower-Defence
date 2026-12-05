extends "res://dev/editor_frame.gd"
## 개발자용 웨이브 편집기: 몇 초에 어떤 적이 몇 마리 나오는지 정하고 바로 재생.
## 웨이브 = groups: [[적, 마리, 간격(초), 시작(초)], ...]

const WD := preload("res://dev/wave_data.gd")
const ENEMY_COLORS := {"grunt": "8d6e63", "runner": "ffa726", "swarm": "6d4c41", "armored": "78909c", "flyer": "7e57c2", "boss": "c62828"}

var wave_n := 1
var wave_list: VBoxContainer
var head_l: Label
var timeline: Control
var groups_box: VBoxContainer
var enemy_ids: Array = []


func _init() -> void:
	super._init()
	title_l.text = "웨이브 편집기 (개발자 판)"
	var left := VBoxContainer.new()
	left.custom_minimum_size.x = 120
	left.add_theme_constant_override("separation", 6)
	body.add_child(left)
	var sc := ScrollContainer.new()
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	left.add_child(sc)
	wave_list = VBoxContainer.new()
	wave_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	wave_list.add_theme_constant_override("separation", 4)
	sc.add_child(wave_list)
	var add_w := UIKit.button("+ 웨이브", 14, 40)
	add_w.pressed.connect(func():
		wave_n = WD.add_wave(data, wave_n) + 0
		refresh())
	var del_w := UIKit.button("− 웨이브", 14, 40)
	del_w.pressed.connect(func():
		if WD.remove_wave(data, wave_n):
			wave_n = clampi(wave_n, 1, data.waves.size())
		refresh())
	left.add_child(add_w)
	left.add_child(del_w)

	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_theme_constant_override("separation", 8)
	body.add_child(right)
	var hrow := HBoxContainer.new()
	right.add_child(hrow)
	head_l = UIKit.label("", 17, UIKit.TEXT)
	head_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hrow.add_child(head_l)
	var play := UIKit.button("▶ 이 웨이브 바로 재생", 15, 44)
	UIKit.tint_button(play, UIKit.PRIMARY, Color("6c9bff"))
	play.pressed.connect(play_wave)
	hrow.add_child(play)
	timeline = Control.new()
	timeline.custom_minimum_size.y = 96
	timeline.draw.connect(_draw_timeline)
	right.add_child(timeline)
	var gs := ScrollContainer.new()
	gs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	gs.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	right.add_child(gs)
	groups_box = VBoxContainer.new()
	groups_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	groups_box.add_theme_constant_override("separation", 6)
	gs.add_child(groups_box)


func open() -> void:
	enemy_ids = GameData.data.enemies.keys()
	if main != null and main.game != null:
		wave_n = clampi(maxi(1, main.game.wave_index), 1, GameData.data.waves.size())
	super.open()


func refresh() -> void:
	wave_n = clampi(wave_n, 1, data.waves.size())
	for c in wave_list.get_children():
		c.queue_free()
	for i in data.waves.size():
		var n: int = i + 1
		var boss: bool = data.waves[i].groups.any(func(g): return g[0] == "boss")
		var b := UIKit.button(("%d  보스" if boss else "%d") % n, 15, 40)
		if n == wave_n:
			UIKit.tint_button(b, UIKit.PRIMARY, UIKit.GOLD)
		b.pressed.connect(func():
			wave_n = n
			refresh())
		wave_list.add_child(b)
		if n == wave_n:
			(func(): if is_instance_valid(b): (wave_list.get_parent() as ScrollContainer).ensure_control_visible(b)).call_deferred()
	var w: Dictionary = data.waves[wave_n - 1]
	head_l.text = "웨이브 %d · 적 %d마리 · 길이 %s초 · 체력 합 %d" % [wave_n, WD.count(w), fmt(WD.length(w)), int(WD.total_hp(data, wave_n))]
	for c in groups_box.get_children():
		c.queue_free()
	for gi in w.groups.size():
		groups_box.add_child(_group_row(w, gi))
	var add := UIKit.button("+ 적 무리 추가", 14, 40)
	add.pressed.connect(func():
		WD.add_group(w)
		refresh())
	groups_box.add_child(add)
	timeline.queue_redraw()
	count_changes()


func _group_row(w: Dictionary, gi: int) -> Control:
	var g: Array = w.groups[gi]
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	var sw := ColorRect.new()
	sw.color = Color(ENEMY_COLORS.get(g[0], "888888"))
	sw.custom_minimum_size = Vector2(10, 40)
	row.add_child(sw)
	var ob := OptionButton.new()
	ob.custom_minimum_size = Vector2(170, 40)
	for i in enemy_ids.size():
		ob.add_item(str(data.enemies[enemy_ids[i]].name), i)
	ob.select(enemy_ids.find(g[0]))
	ob.item_selected.connect(func(i):
		WD.set_field(w, gi, "enemy", enemy_ids[i])
		refresh())
	row.add_child(ob)
	var set_f := func(field: String, v: float):
		if not WD.set_field(w, gi, field, v):
			hint("이 값은 쓸 수 없어요: %s" % fmt(v))
		refresh()
	row.add_child(stepper("마리", float(g[1]), 1.0, func(v): set_f.call("count", v), 52))
	row.add_child(stepper("간격", float(g[2]), 0.1, func(v): set_f.call("gap", v), 56))
	row.add_child(stepper("시작", float(g[3]), 0.5, func(v): set_f.call("start", v), 56))
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(sp)
	var del := UIKit.button("삭제", 13, 40)
	del.disabled = w.groups.size() <= 1
	del.pressed.connect(func():
		WD.remove_group(w, gi)
		refresh())
	row.add_child(del)
	return row


func _draw_timeline() -> void:
	if data.is_empty():
		return
	var w: Dictionary = data.waves[wave_n - 1]
	var s := timeline.size
	var total := maxf(10.0, WD.length(w) + 1.0)
	var left := 4.0
	var width := s.x - 8.0
	timeline.draw_rect(Rect2(Vector2.ZERO, s), Color(0, 0, 0, 0.25))
	var f := UIKit.font_bold
	# 눈금 (초)
	var tick := 1.0 if total <= 15 else (5.0 if total <= 60 else 10.0)
	var t := 0.0
	while t <= total:
		var x := left + t / total * width
		timeline.draw_line(Vector2(x, s.y - 16), Vector2(x, s.y - 10), Color(1, 1, 1, 0.4), 1)
		timeline.draw_string(f, Vector2(x - 10, s.y - 1), "%d초" % int(t), HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(1, 1, 1, 0.6))
		t += tick
	var lane_h := minf(16.0, (s.y - 22) / maxf(1, w.groups.size()))
	for gi in w.groups.size():
		var g: Array = w.groups[gi]
		var col := Color(ENEMY_COLORS.get(g[0], "888888"))
		var y: float = 4 + gi * lane_h
		var x0 := left + float(g[3]) / total * width
		var x1 := left + WD.group_end(g) / total * width
		timeline.draw_rect(Rect2(x0, y + 2, maxf(3.0, x1 - x0), lane_h - 4), Color(col, 0.45))
		for k in int(g[1]):
			var xx := left + (float(g[3]) + k * float(g[2])) / total * width
			timeline.draw_circle(Vector2(xx, y + lane_h / 2), maxf(2.0, lane_h * 0.22), col.lightened(0.3))


func problems() -> Array:
	return WD.problems(data)


## 지금 판에서 이 웨이브를 바로 재생 (지어 둔 타워 그대로)
func play_wave() -> void:
	if main == null:
		return
	var g: TDGame = main.game
	if g == null or g.result != null or g.duel != null:
		main.new_game(main.current_map)
		g = main.game
	for e in g.enemies:
		e.dead = true
		e.blocked_by = null
	for u in g.units:
		u.engaged = []
	g.spawn_queue = []
	g.card_offer = []
	g.wave_index = wave_n - 1
	g.phase = "prep"
	g.prep_timer = null
	g.start_wave()
	visible = false
	was_paused = false
	main.paused = false
	main.hide_overlay()
	main.update_hud()
	main.toast("웨이브 %d 재생" % wave_n)
