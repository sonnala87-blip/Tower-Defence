class_name ExpeditionUI
extends ColorRect
## 미니 원정 지도 화면. 규칙은 Expedition(sim), 여기서는 그리기와 누르기만.
## 전투 칸에 들어가면 battle 신호 → main 이 전투를 시작한다.

signal battle(node_id: String)
signal quit_expedition

const KIND_ICON := {"battle": "⚔", "raid": "⚡", "chest": "🎁", "merchant": "🛒", "boss": "🏰"}
const KIND_COLOR := {"battle": "3f7cff", "raid": "e8833a", "chest": "d4af37", "merchant": "2e9d6a", "boss": "c0392b"}

var ex: Expedition
var title: Label
var info: Label
var map_area: Control
var node_btns := {}
var popup: PanelContainer
var pop_v: VBoxContainer
var footer: Label
var shade: ColorRect


func _init() -> void:
	color = Color("1d2a3a")
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	var m := MarginContainer.new()
	m.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		m.add_theme_constant_override("margin_" + side, 24)
	add_child(m)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	m.add_child(v)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 12)
	v.add_child(top)
	title = UIKit.label("원정 지도", 26, UIKit.ACCENT)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(title)
	info = UIKit.label("", 16, UIKit.TEXT)
	top.add_child(info)
	var quit := UIKit.button("원정 그만두기", 14, 40)
	quit.pressed.connect(func(): quit_expedition.emit())
	top.add_child(quit)
	map_area = Control.new()
	map_area.size_flags_vertical = Control.SIZE_EXPAND_FILL
	map_area.draw.connect(_draw_map)
	map_area.resized.connect(_place)
	v.add_child(map_area)
	footer = UIKit.label("", 15, UIKit.MUTED, false)
	footer.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	footer.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(footer)

	shade = ColorRect.new()
	shade.color = Color(0, 0, 0, 0.5)
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_STOP
	shade.visible = false
	add_child(shade)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	shade.add_child(center)
	popup = PanelContainer.new()
	popup.add_theme_stylebox_override("panel", UIKit.box(UIKit.NAVY, UIKit.GOLD, 18, 2, 20))
	popup.custom_minimum_size = Vector2(420, 0)
	center.add_child(popup)
	pop_v = VBoxContainer.new()
	pop_v.add_theme_constant_override("separation", 10)
	popup.add_child(pop_v)


func open(p_ex: Expedition) -> void:
	ex = p_ex
	title.text = ex.def.name
	for c in map_area.get_children():
		c.queue_free()
	node_btns.clear()
	for n in ex.def.nodes:
		var b := Button.new()
		b.custom_minimum_size = Vector2(132, 84)
		var id: String = n.id
		b.pressed.connect(func(): _press(id))
		map_area.add_child(b)
		node_btns[id] = b
	shade.visible = false
	visible = true
	refresh()
	_place.call_deferred()


func refresh() -> void:
	if ex == null:
		return
	info.text = "★ %d   별 조각 %d   카드 %d장" % [ex.stars, ex.shards, ex.cards.size()] + ("   유물 %d" % ex.relics.size() if ex.relics.size() > 0 else "")
	for id in node_btns:
		var b: Button = node_btns[id]
		var n := ex.node(id)
		var seen: bool = ex.revealed.has(id)
		var done: bool = ex.cleared.has(id)
		var here: bool = id == ex.current and not done
		var can: bool = ex.can_enter(id) or here
		b.text = ("%s\n%s" % [KIND_ICON.get(n.kind, "?"), n.name]) if seen else "?\n안개"
		var col := Color(KIND_COLOR.get(n.kind, "3f7cff")) if seen else Color("455066")
		if done:
			col = col.darkened(0.55)
		elif not can:
			col = col.darkened(0.5)  # 지나친 갈림길이나 아직 못 가는 칸
		b.modulate.a = 1.0 if (can or done or not seen) else 0.6
		var border := UIKit.GOLD if can else Color(1, 1, 1, 0.25)
		for st in ["normal", "hover", "pressed", "disabled"]:
			var c2 := col.lightened(0.15) if st == "hover" and can else col
			b.add_theme_stylebox_override(st, UIKit.box(c2, border, 16, 4 if can else 2, 8))
		b.add_theme_color_override("font_disabled_color", Color(1, 1, 1, 0.6))
		b.add_theme_font_size_override("font_size", 16)
		b.disabled = not can
	if ex.finished:
		footer.text = "원정 완료! 다음 원정에서는 다른 갈림길과 카드를 골라 봐요."
	elif ex.cleared.has(ex.current):
		footer.text = "금테 칸 중 하나를 골라 나아가요. 갈림길에서 고르지 않은 칸은 지나쳐요."
	else:
		footer.text = "금테 칸을 눌러 시작해요."
	map_area.queue_redraw()


func _pos(n: Dictionary) -> Vector2:
	var s := map_area.size
	return Vector2(float(n.x) * s.x, float(n.y) * s.y)


func _place() -> void:
	if ex == null:
		return
	for id in node_btns:
		var b: Button = node_btns[id]
		b.position = _pos(ex.node(id)) - b.custom_minimum_size / 2
	map_area.queue_redraw()


func _draw_map() -> void:
	if ex == null:
		return
	for n in ex.def.nodes:
		for nx in n.next:
			var a := _pos(n)
			var b := _pos(ex.node(nx))
			var walked: bool = ex.cleared.has(n.id) and (ex.cleared.has(nx) or ex.current == nx)
			var seen: bool = ex.revealed.has(nx)
			var col := UIKit.ACCENT if walked else (Color(1, 1, 1, 0.45) if seen else Color(1, 1, 1, 0.12))
			# 점선 길
			var dist := a.distance_to(b)
			var k := 0.0
			while k < dist:
				map_area.draw_line(a.lerp(b, k / dist), a.lerp(b, minf(dist, k + 10) / dist), col, 4.0, true)
				k += 18.0


func _press(id: String) -> void:
	if id != ex.current or ex.cleared.has(id):
		if not ex.enter(id):
			return
	refresh()
	var n := ex.node(id)
	match n.kind:
		"battle", "raid", "boss":
			battle.emit(id)
		"chest":
			_show_chest()
		"merchant":
			_show_merchant()


func _pop_clear(head: String, text: String) -> void:
	for c in pop_v.get_children():
		c.queue_free()
	var h := UIKit.label(head, 24, UIKit.ACCENT)
	h.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	pop_v.add_child(h)
	var t := UIKit.label(text, 15, UIKit.MUTED, false)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	t.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	t.custom_minimum_size = Vector2(380, 0)
	pop_v.add_child(t)
	shade.visible = true


func _show_chest() -> void:
	_pop_clear("🎁 보물 상자", "둘 중 하나를 가져가요.")
	for c in ex.def.chest:
		var b := UIKit.button(c.name + ("\n" + c.desc if c.has("desc") else ""), 16, 60)
		var cid: String = c.id
		b.pressed.connect(func():
			ex.pick_chest(cid)
			shade.visible = false
			refresh())
		pop_v.add_child(b)


func _show_merchant() -> void:
	_pop_clear("🛒 떠돌이 상인", "별 조각 %d개. 다음 전투에 쓸 물건을 사요." % ex.shards)
	for it in ex.def.merchant:
		var b := UIKit.button("%s  (별 조각 %d)" % [it.name, it.cost], 16, 52)
		b.disabled = ex.shards < int(it.cost)
		var iid: String = it.id
		b.pressed.connect(func():
			ex.buy(iid)
			_show_merchant()
			refresh())
		pop_v.add_child(b)
	var leave := UIKit.button("떠나기", 16, 48)
	UIKit.tint_button(leave, UIKit.PRIMARY, Color("6c9bff"))
	leave.pressed.connect(func():
		ex.leave_merchant()
		shade.visible = false
		refresh())
	pop_v.add_child(leave)
