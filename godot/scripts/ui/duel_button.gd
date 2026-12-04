class_name DuelButton
extends Control
## 보스전 버튼 (평타, 기술, 타워 능력). 여러 손가락 터치를 받기 위해 누르기 판정은 main.gd 가 직접 한다.

var title := ""
var key_text := ""
var sub := ""           # 연속기 표시 / 타워 이름
var cd_text := ""
var is_ready := true
var color := Color("e8833a")
var big := false
var flash_t := 0.0


func setup(p_title: String, p_key: String, p_color: Color, p_big: bool = false) -> void:
	title = p_title
	key_text = p_key
	color = p_color
	big = p_big
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(112, 112) if big else Vector2(86, 64)


func set_state(p_ready: bool, p_cd: String, p_sub: String = "") -> void:
	if p_ready != is_ready or p_cd != cd_text or p_sub != sub:
		is_ready = p_ready
		cd_text = p_cd
		sub = p_sub
		queue_redraw()


func press_fx() -> void:
	flash_t = 0.12
	queue_redraw()


func _process(dt: float) -> void:
	if flash_t > 0:
		flash_t -= dt
		queue_redraw()


func _draw() -> void:
	var r := Rect2(Vector2.ZERO, size)
	var bg := color if is_ready else Color(color.darkened(0.5), 0.75)
	if flash_t > 0:
		bg = bg.lightened(0.3)
	var radius := int(size.y / 2) if big else 14
	draw_style_box(UIKit.box(bg, UIKit.GOLD, radius, 2, 0), r)
	var f := UIKit.font_bold
	var fs := 20 if big else 14
	var ty := size.y / 2 + fs * 0.35 - (8 if sub != "" or cd_text != "" else 0)
	draw_string(f, Vector2(0, ty), title, HORIZONTAL_ALIGNMENT_CENTER, size.x, fs, Color.WHITE if is_ready else Color(1, 1, 1, 0.55))
	if key_text != "":
		if big:  # 둥근 버튼은 모서리가 비어 있으므로 위쪽 가운데에
			draw_string(f, Vector2(0, size.y * 0.24), key_text, HORIZONTAL_ALIGNMENT_CENTER, size.x, 12, Color(1, 1, 1, 0.8))
		else:
			draw_string(f, Vector2(8, 15), key_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(1, 1, 1, 0.75))
	var line2 := cd_text if cd_text != "" else sub
	if line2 != "":
		draw_string(f, Vector2(0, ty + fs * 0.95), line2, HORIZONTAL_ALIGNMENT_CENTER, size.x, 12, UIKit.ACCENT if cd_text == "" else Color(1, 1, 1, 0.8))
