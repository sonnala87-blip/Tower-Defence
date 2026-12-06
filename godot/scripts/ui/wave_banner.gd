class_name WaveBanner
extends Control
## 전투 화면 위 가운데 웨이브 배너 (G1e 카툰풍).
## 금색 방패 판에 "WAVE" + 큰 숫자, 뒤에 빨간 리본, 아래에 진행 막대(보스가 있으면 보스 체력)와 시간 알약.

const W := 460.0
const H := 124.0

var wave_l: Label
var tag_l: Label
var bar_back: Panel
var bar_front: Panel
var bar_l: Label
var timer_l: Label
var boss_mode := false


func _init() -> void:
	custom_minimum_size = Vector2(W, H)
	size = Vector2(W, H)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	tag_l = UIKit.toon_label("WAVE", 13, Color("fff3c4"), 4)
	tag_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tag_l.position = Vector2(W / 2 - 60, 5)
	tag_l.size = Vector2(120, 16)
	wave_l = UIKit.toon_label("0", 34, Color.WHITE, 8)
	wave_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	wave_l.position = Vector2(W / 2 - 70, 17)
	wave_l.size = Vector2(140, 42)
	var bb := UIKit.toon_bar(UIKit.LEAF, 28)
	bar_back = bb[0]
	bar_front = bb[1]
	bar_back.position = Vector2(14, 70)
	bar_back.size = Vector2(W - 28, 28)
	bar_l = UIKit.toon_label("", 14, Color.WHITE, 5)
	bar_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	bar_l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	bar_l.set_anchors_preset(Control.PRESET_FULL_RECT)
	bar_l.clip_text = true
	bar_back.add_child(bar_l)
	timer_l = UIKit.toon_label("", 13, Color.WHITE, 4)
	timer_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	timer_l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	timer_l.add_theme_stylebox_override("normal", UIKit.toon_box(Color("2f2a3d"), 11, 3, 10, UIKit.INK, 2))
	timer_l.position = Vector2(W / 2 - 66, 98)
	timer_l.size = Vector2(132, 24)
	for n in [bar_back, tag_l, wave_l, timer_l]:
		add_child(n)


## 배너에 보일 내용 (테스트하기 쉽게 게임 상태만으로 계산)
static func info(game: TDGame) -> Dictionary:
	var out := {"wave": str(game.wave_index), "endless": game.is_endless(), "boss": false, "ratio": 0.0, "bar": "", "timer": ""}
	if game.is_endless():
		out.wave = "∞%d" % game.wave_index
	var boss := game.live_boss()
	if boss != null:
		out.boss = true
		out.ratio = boss.hp / maxf(1.0, boss.max_hp)
		out.bar = "%s  %d / %d" % [boss.def.name, mini(ceili(boss.hp), ceili(boss.max_hp)), ceili(boss.max_hp)]
	elif game.phase == "wave" and game.wave_total > 0:
		var left := game.wave_left()
		out.ratio = float(left) / game.wave_total
		out.bar = "남은 적 %d / %d" % [left, game.wave_total]
	elif game.is_endless():
		out.ratio = 1.0
		out.bar = "준비 시간: 타워를 더 지어요" if game.wave_index > 0 else "타워를 짓고 시작하세요"
	else:
		var total := maxi(1, game.total_waves())
		out.ratio = float(game.wave_index) / total
		out.bar = ("웨이브 %d / %d 막음" % [game.wave_index, total]) if game.wave_index > 0 else "타워를 짓고 웨이브를 시작하세요"
	if game.phase == "prep":
		out.timer = ("다음 %d초" % ceili(game.prep_timer)) if game.prep_timer != null else "준비"
	else:
		var t := int(game.wave_time)
		out.timer = "%02d:%02d" % [t / 60, t % 60]
	return out


func refresh(game: TDGame) -> void:
	var d := info(game)
	wave_l.text = d.wave
	wave_l.add_theme_font_size_override("font_size", 34 if d.wave.length() <= 2 else (28 if d.wave.length() <= 3 else 22))
	bar_l.text = d.bar
	UIKit.set_toon_bar(bar_front, d.ratio)
	if d.boss != boss_mode:
		boss_mode = d.boss
		var c: Color = UIKit.BERRY if boss_mode else UIKit.LEAF
		var fs: StyleBoxFlat = bar_front.get_theme_stylebox("panel").duplicate()
		fs.bg_color = c
		fs.border_color = c.lightened(0.35)
		bar_front.add_theme_stylebox_override("panel", fs)
		queue_redraw()
	timer_l.text = d.timer


func _draw() -> void:
	var cx := W / 2
	# 리본 (방패 뒤): 양 끝이 V자로 파인 빨간 띠
	var rib := Color("6c4ad6") if boss_mode else UIKit.BERRY
	for side in [-1, 1]:
		var s := float(side)
		var pts := PackedVector2Array([
			Vector2(cx + s * 40, 22), Vector2(cx + s * 150, 22), Vector2(cx + s * 136, 37),
			Vector2(cx + s * 150, 52), Vector2(cx + s * 40, 52)])
		draw_colored_polygon(pts, rib)
		draw_colored_polygon(PackedVector2Array([pts[0], pts[1], Vector2(cx + s * 146, 27), Vector2(cx + s * 40, 27)]), rib.lightened(0.25))
		pts.append(pts[0])
		draw_polyline(pts, UIKit.INK, 3.0, true)
	# 방패 판 (금색): 아래 그림자 → 테두리 → 면 → 위쪽 반짝임
	var r := Rect2(cx - 62, 0, 124, 64)
	draw_style_box(UIKit.toon_box(Color("ffc93c"), 18, 4, 0, UIKit.INK, 4), r)
	draw_style_box(UIKit.box(Color("ffe38a"), Color(0, 0, 0, 0), 13, 0, 0), Rect2(r.position + Vector2(6, 5), Vector2(r.size.x - 12, 20)))
	# 발바닥 장식 (양옆 작은 점 무늬)
	for s in [-1, 1]:
		var p := Vector2(cx + s * 48, 46)
		draw_circle(p, 5, Color("e0a11b"))
		for k in 3:
			draw_circle(p + Vector2((k - 1) * 5, -7), 2.2, Color("e0a11b"))
