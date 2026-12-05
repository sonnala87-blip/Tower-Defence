class_name TowerCard
extends Control
## 아래쪽 타워 카드 (영웅 고양이 카드 포함). 누르고 끌면 건설·이동, 짧게 누르면 선택.
## 마우스와 터치 모두 같은 이벤트로 들어온다 (터치는 마우스로 흉내 냄).

signal down(card: TowerCard, pos: Vector2)
signal moved(card: TowerCard, pos: Vector2)
signal up(card: TowerCard, pos: Vector2)

var kind := ""          # 타워 종류 또는 "cat"
var color := Color.WHITE
var key_text := ""
var name_label: Label
var cost_label: Label
var armed := false:
	set(v):
		armed = v
		queue_redraw()
var poor := false:
	set(v):
		poor = v
		cost_label.add_theme_color_override("font_color", UIKit.BAD if v else (UIKit.GOOD if kind == "cat" else UIKit.ACCENT))
		queue_redraw()
var icon_tex: Texture2D
var cd_frac := 0.0:     # 상점 아이템 재사용 대기 (1 = 막 씀, 0 = 준비됨)
	set(v):
		if absf(v - cd_frac) > 0.004 or (v == 0.0) != (cd_frac == 0.0):
			cd_frac = v
			queue_redraw()


func setup(p_kind: String, p_name: String, p_cost: String, p_color: Color, p_key: String) -> void:
	kind = p_kind
	color = p_color
	key_text = p_key
	custom_minimum_size = Vector2(96, 84)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var v := VBoxContainer.new()
	v.set_anchors_preset(Control.PRESET_FULL_RECT)
	v.alignment = BoxContainer.ALIGNMENT_END
	v.add_theme_constant_override("separation", 0)
	v.offset_bottom = -6
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(v)
	name_label = UIKit.label(p_name, 13)
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cost_label = UIKit.label(p_cost, 12, UIKit.ACCENT)
	cost_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(name_label)
	v.add_child(cost_label)
	poor = false


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		var gp: Vector2 = get_global_transform_with_canvas() * event.position
		if event.pressed:
			down.emit(self, gp)
		else:
			up.emit(self, gp)
		accept_event()
	elif event is InputEventMouseMotion and (event.button_mask & MOUSE_BUTTON_MASK_LEFT):
		moved.emit(self, get_global_transform_with_canvas() * event.position)
		accept_event()


func _draw() -> void:
	var r := Rect2(Vector2.ZERO, size)
	var bg := UIKit.box(Color(1, 1, 1, 0.14 if armed else 0.07), color if armed else UIKit.LINE, 12, 2, 0)
	draw_style_box(bg, r)
	var f := UIKit.font_bold
	draw_string(f, Vector2(7, 14), key_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, UIKit.MUTED)
	var c := Vector2(size.x / 2, 26)
	if icon_tex != null:
		draw_texture_rect(icon_tex, Rect2(c - Vector2(18, 18), Vector2(36, 36)), false)
	elif kind.begins_with("item:"):
		_item_icon(c, kind.substr(5))
	else:
		_icon(c)
	if cd_frac > 0:
		# 재사용 대기: 위에서부터 어둡게 덮고 아래로 걷힘
		draw_style_box(UIKit.box(Color(0, 0, 0, 0.55), Color(0, 0, 0, 0), 12, 0, 0), Rect2(Vector2.ZERO, Vector2(size.x, size.y * cd_frac)))


## 상점 아이템 그림
func _item_icon(c: Vector2, id: String) -> void:
	match id:
		"freeze":
			for i in 3:
				var a := i * PI / 3
				var d := Vector2(cos(a), sin(a)) * 13
				draw_line(c - d, c + d, Color("b3e5fc"), 3)
			draw_circle(c, 5, Color("4fc3f7"))
		"firebomb":
			draw_circle(c + Vector2(0, 4), 11, Color("6d4c41"))
			draw_rect(Rect2(c + Vector2(-4, -11), Vector2(8, 6)), Color("8d6e63"))
			draw_colored_polygon([c + Vector2(-5, -11), c + Vector2(5, -11), c + Vector2(1, -20)], Color("ff7043"))
			draw_circle(c + Vector2(0, 4), 5, Color("ff9800"))
		"drum":
			draw_set_transform(c + Vector2(0, -5), 0, Vector2(1, 0.4))
			draw_circle(Vector2.ZERO, 13, Color("ffe0b2"))
			draw_set_transform(Vector2.ZERO)
			draw_rect(Rect2(c + Vector2(-13, -5), Vector2(26, 16)), Color("c62828"))
			draw_line(c + Vector2(-13, -5), c + Vector2(13, 11), Color("ffca28"), 2)
			draw_line(c + Vector2(13, -5), c + Vector2(-13, 11), Color("ffca28"), 2)
		"bombard":
			draw_circle(c + Vector2(0, 2), 12, Color("37474f"))
			draw_circle(c + Vector2(-4, -2), 3, Color("90a4ae"))
			draw_line(c + Vector2(6, -8), c + Vector2(11, -15), Color("bcaaa4"), 2)
			draw_circle(c + Vector2(12, -16), 3, Color("ff7043"))
		_:
			draw_circle(c, 10, color)


## 카드 그림 (HTML 판 CSS 그림과 같은 모양)
func _icon(c: Vector2) -> void:
	match kind:
		"arrow":
			draw_rect(Rect2(c + Vector2(-6, -2), Vector2(12, 18)), Color("8d6e63"))
			draw_colored_polygon([c + Vector2(-10, -2), c + Vector2(10, -2), c + Vector2(0, -12)], Color("c62828"))
		"barracks":
			draw_rect(Rect2(c + Vector2(-11, 3), Vector2(22, 13)), Color("d7ccc8"))
			draw_colored_polygon([c + Vector2(-14, 3), c + Vector2(14, 3), c + Vector2(0, -9)], Color("3949ab"))
		"cannon":
			draw_rect(Rect2(c + Vector2(-11, 4), Vector2(22, 12)), Color("78909c"))
			draw_set_transform(c + Vector2(2, 0), 0.5)
			draw_rect(Rect2(Vector2(-4, -10), Vector2(8, 14)), Color("37474f"))
			draw_set_transform(Vector2.ZERO)
		"magic":
			draw_rect(Rect2(c + Vector2(-5, 0), Vector2(10, 16)), Color("9575cd"))
			draw_circle(c + Vector2(0, -6), 7, Color("b388ff", 0.35))
			draw_circle(c + Vector2(0, -6), 5.5, Color("b388ff"))
		"trap":
			draw_rect(Rect2(c + Vector2(-11, 5), Vector2(22, 11)), Color("bcaaa4"))
			draw_rect(Rect2(c + Vector2(-11, 5), Vector2(22, 3)), Color("6d4c41"))
			draw_arc(c + Vector2(0, 0), 6, PI, TAU, 10, Color("9e9e9e"), 3)
		"support":
			draw_rect(Rect2(c + Vector2(-1, -10), Vector2(2, 22)), Color("795548"))
			draw_rect(Rect2(c + Vector2(1, -10), Vector2(13, 10)), Color("ffb300"))
			draw_set_transform(c + Vector2(0, 12), 0, Vector2(1, 0.4))
			draw_circle(Vector2.ZERO, 10, Color("ffe0b2"))
			draw_set_transform(Vector2.ZERO)
		"cat":
			draw_circle(c + Vector2(0, 4), 11, Color("ffa726"))
			draw_colored_polygon([c + Vector2(-10, -1), c + Vector2(-8, -13), c + Vector2(-2, -6)], Color("ffa726"))
			draw_colored_polygon([c + Vector2(10, -1), c + Vector2(8, -13), c + Vector2(2, -6)], Color("ffa726"))
			draw_circle(c + Vector2(-4, 3), 1.8, Color("2b1d16"))
			draw_circle(c + Vector2(4, 3), 1.8, Color("2b1d16"))
