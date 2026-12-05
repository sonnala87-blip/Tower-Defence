class_name UIKit
extends RefCounted
## 화면 UI 공통 모양 (HTML 판 style.css 와 같은 색). 팝업은 남색 바탕 + 금테.

const BG := Color("2b3245")
const PANEL := Color(30 / 255.0, 36 / 255.0, 52 / 255.0, 0.92)
const NAVY := Color(26 / 255.0, 35 / 255.0, 80 / 255.0, 0.92)
const GOLD := Color("d4af37")
const LINE := Color(1, 1, 1, 0.14)
const TEXT := Color("f4f6fb")
const MUTED := Color("aab3c5")
const ACCENT := Color("ffca28")
const GOOD := Color("66dd55")
const BAD := Color("ff5252")
const PRIMARY := Color("3f7cff")

static var font_regular: Font
static var font_bold: Font


static func fonts() -> void:
	if font_bold == null:
		font_bold = load("res://fonts/Pretendard-Bold.otf")
		font_regular = load("res://fonts/Pretendard-Regular.otf")


static func box(bg: Color, border: Color = Color(0, 0, 0, 0), radius: int = 10, bw: int = 1, pad: int = 8) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(bw if border.a > 0 else 0)
	s.set_corner_radius_all(radius)
	s.content_margin_left = pad
	s.content_margin_right = pad
	s.content_margin_top = pad * 0.6
	s.content_margin_bottom = pad * 0.6
	s.anti_aliasing = true
	return s


static func make_theme() -> Theme:
	fonts()
	var t := Theme.new()
	t.default_font = font_bold
	t.default_font_size = 16
	for st in ["normal", "hover", "pressed", "disabled", "focus"]:
		var c := Color(1, 1, 1, 0.1)
		if st == "hover":
			c = Color(1, 1, 1, 0.16)
		elif st == "pressed":
			c = Color(1, 1, 1, 0.24)
		elif st == "disabled":
			c = Color(1, 1, 1, 0.05)
		var b := box(c, LINE, 10, 1, 12)
		if st == "focus":
			b = box(Color(0, 0, 0, 0), Color(0, 0, 0, 0))
		t.set_stylebox(st, "Button", b)
	t.set_color("font_color", "Button", TEXT)
	t.set_color("font_disabled_color", "Button", Color(TEXT, 0.4))
	t.set_color("font_hover_color", "Button", TEXT)
	t.set_color("font_pressed_color", "Button", TEXT)
	t.set_color("font_color", "Label", TEXT)
	t.set_stylebox("panel", "PanelContainer", box(PANEL, LINE, 14, 1, 12))
	t.set_color("default_color", "RichTextLabel", MUTED)
	t.set_font("normal_font", "RichTextLabel", font_regular)
	t.set_font("bold_font", "RichTextLabel", font_bold)
	t.set_font_size("normal_font_size", "RichTextLabel", 13)
	t.set_font_size("bold_font_size", "RichTextLabel", 13)
	return t


## 버튼 색 바꾸기 (primary 파랑, sell 빨강 등)
static func tint_button(b: Button, bg: Color, border: Color) -> void:
	b.add_theme_stylebox_override("normal", box(bg, border, 10, 1, 12))
	b.add_theme_stylebox_override("hover", box(bg.lightened(0.1), border, 10, 1, 12))
	b.add_theme_stylebox_override("pressed", box(bg.darkened(0.15), border, 10, 1, 12))
	b.add_theme_stylebox_override("disabled", box(Color(bg, bg.a * 0.4), Color(border, 0.4), 10, 1, 12))


static func label(text: String, size: int = 16, color: Color = TEXT, bold: bool = true) -> Label:
	fonts()
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_font_override("font", font_bold if bold else font_regular)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


static func button(text: String, size: int = 16, min_h: int = 44) -> Button:
	var b := Button.new()
	b.text = text
	b.add_theme_font_size_override("font_size", size)
	b.custom_minimum_size = Vector2(min_h, min_h)
	b.focus_mode = Control.FOCUS_NONE
	return b


## 단순한 막대 (체력바)
static func bar(bg: Color, fg: Color, h: int = 12) -> Array:
	var back := Panel.new()
	back.add_theme_stylebox_override("panel", box(bg, Color(0, 0, 0, 0), h / 2, 0, 0))
	back.custom_minimum_size = Vector2(40, h)
	back.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var front := Panel.new()
	front.add_theme_stylebox_override("panel", box(fg, Color(0, 0, 0, 0), h / 2, 0, 0))
	front.mouse_filter = Control.MOUSE_FILTER_IGNORE
	back.add_child(front)
	front.anchor_bottom = 1.0
	front.anchor_right = 1.0
	return [back, front]


static func set_bar(front: Panel, ratio: float) -> void:
	front.anchor_right = clampf(ratio, 0.0, 1.0)
	front.offset_right = 0


# ======================================================================
# 카툰풍 전투 화면 (G1e): 굵은 진갈색 외곽선 + 아래 그림자, 밝은 면
# ======================================================================
const INK := Color("3e2723")          # 외곽선 (그림 기준과 같은 진갈색)
const CREAM := Color("fff4dc")
const ORANGE := Color("ff9f1c")       # 주 버튼 (주황)
const ORANGE_DARK := Color("e07b00")
const LEAF := Color("7cc84a")
const SKY := Color("4fb3ff")
const BERRY := Color("ef4b5f")


## 통통한 카툰 상자: 굵은 외곽선 + 아래쪽으로 깔린 그림자
static func toon_box(bg: Color, radius: int = 16, bw: int = 3, pad: int = 8, border: Color = INK, drop: int = 4) -> StyleBoxFlat:
	var s := box(bg, border, radius, bw, pad)
	s.set_border_width_all(bw)
	s.shadow_color = Color(INK, 0.55)
	s.shadow_size = 0
	s.shadow_offset = Vector2(0, drop)
	if drop > 0:
		s.shadow_size = 1
	return s


## 외곽선 있는 글자 (카툰 숫자·제목)
static func toon_label(text: String, size: int = 18, color: Color = Color.WHITE, outline: int = 6) -> Label:
	var l := label(text, size, color)
	l.add_theme_constant_override("outline_size", outline)
	l.add_theme_color_override("font_outline_color", INK)
	return l


## 카툰 버튼 색 (평소·눌림·꺼짐)
static func toon_button(b: Button, bg: Color, radius: int = 14) -> void:
	b.add_theme_stylebox_override("normal", toon_box(bg, radius, 3, 12))
	b.add_theme_stylebox_override("hover", toon_box(bg.lightened(0.12), radius, 3, 12))
	var p := toon_box(bg.darkened(0.12), radius, 3, 12, INK, 1)
	p.content_margin_top += 3
	b.add_theme_stylebox_override("pressed", p)
	b.add_theme_stylebox_override("disabled", toon_box(bg.lerp(Color("8d8d8d"), 0.6), radius, 3, 12, Color(INK, 0.7), 2))
	b.add_theme_constant_override("outline_size", 5)
	b.add_theme_color_override("font_outline_color", INK)
	for st in ["font_color", "font_hover_color", "font_pressed_color"]:
		b.add_theme_color_override(st, Color.WHITE)
	b.add_theme_color_override("font_disabled_color", Color(1, 1, 1, 0.75))


## 카툰 막대 (외곽선 있는 체력·진행 막대) → [바탕, 채움]
static func toon_bar(fg: Color, h: int = 22) -> Array:
	var back := Panel.new()
	back.add_theme_stylebox_override("panel", toon_box(Color("4a3426"), h / 2, 3, 0, INK, 3))
	back.custom_minimum_size = Vector2(60, h)
	back.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var front := Panel.new()
	var fs := box(fg, Color(0, 0, 0, 0), h / 2 - 3, 0, 0)
	fs.border_color = fg.lightened(0.35)
	fs.border_width_top = 3   # 위쪽 반짝임
	front.add_theme_stylebox_override("panel", fs)
	front.mouse_filter = Control.MOUSE_FILTER_IGNORE
	back.add_child(front)
	front.anchor_bottom = 1.0
	front.offset_left = 3
	front.offset_top = 3
	front.offset_bottom = -3
	return [back, front]


static func set_toon_bar(front: Panel, ratio: float) -> void:
	front.anchor_right = clampf(ratio, 0.0, 1.0)
	front.offset_right = -3 if ratio >= 0.999 else 0
	front.visible = ratio > 0.01
