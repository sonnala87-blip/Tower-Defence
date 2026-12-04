class_name CardPick
extends ColorRect
## 전장 카드 고르기 창: 3장 중 1장 (남색 바탕 + 금테). 고르면 picked 신호.

signal picked(id: String)

const TAG_COLOR := {"arrow": "c0392b", "barracks": "3949ab", "cannon": "607d8b", "magic": "8e44ad",
	"trap": "8d6e63", "support": "f39c12", "cat": "e8833a", "": "2e7d32"}
const TAG_NAME := {"arrow": "화살", "barracks": "병영", "cannon": "포탄", "magic": "마법",
	"trap": "함정", "support": "지원", "cat": "영웅", "": "공용"}

var title: Label
var row: HBoxContainer


func _init() -> void:
	color = Color(10 / 255.0, 12 / 255.0, 20 / 255.0, 0.55)
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UIKit.box(UIKit.NAVY, UIKit.GOLD, 18, 2, 20))
	center.add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	panel.add_child(v)
	title = UIKit.label("전장 카드", 24, UIKit.ACCENT)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(title)
	var sub := UIKit.label("이번 판에만 적용돼요. 하나를 골라요.", 14, UIKit.MUTED, false)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(sub)
	row = HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_child(row)


func show_cards(cards: Array, wave: int) -> void:
	title.text = "%d웨이브 돌파! 전장 카드" % wave
	for c in row.get_children():
		c.queue_free()
	for c in cards:
		row.add_child(_card(c))
	visible = true


func _card(c: Dictionary) -> Button:
	var b := Button.new()
	b.custom_minimum_size = Vector2(200, 150)
	var col := Color(TAG_COLOR.get(c.tag, "2e7d32"))
	b.add_theme_stylebox_override("normal", UIKit.box(Color(0.12, 0.15, 0.3, 0.98), col.lightened(0.2), 14, 3, 12))
	b.add_theme_stylebox_override("hover", UIKit.box(Color(0.18, 0.22, 0.42, 1), UIKit.GOLD, 14, 3, 12))
	b.add_theme_stylebox_override("pressed", UIKit.box(Color(0.22, 0.27, 0.5, 1), UIKit.GOLD, 14, 3, 12))
	var v := VBoxContainer.new()
	v.set_anchors_preset(Control.PRESET_FULL_RECT)
	v.offset_left = 12
	v.offset_right = -12
	v.offset_top = 12
	v.offset_bottom = -12
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_theme_constant_override("separation", 8)
	b.add_child(v)
	var tag := Label.new()
	tag.text = TAG_NAME.get(c.tag, "")
	tag.add_theme_font_size_override("font_size", 12)
	tag.add_theme_color_override("font_color", Color.WHITE)
	var tag_bg := PanelContainer.new()
	tag_bg.add_theme_stylebox_override("panel", UIKit.box(col, Color(0, 0, 0, 0), 8, 0, 4))
	tag_bg.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	tag_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tag_bg.add_child(tag)
	v.add_child(tag_bg)
	var n := UIKit.label(c.name, 18, UIKit.TEXT)
	n.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(n)
	var d := UIKit.label(c.desc, 14, UIKit.MUTED, false)
	d.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	d.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(d)
	for ch in [n, d, tag]:
		ch.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var id: String = c.id
	b.pressed.connect(func():
		visible = false
		picked.emit(id))
	return b
