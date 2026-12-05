class_name StageSelectUI
extends ColorRect
## 스토리 모드 스테이지 고르기 화면. 규칙은 Campaign(sim), 여기서는 그리기와 누르기만.
## 위: 난이도 (노멀/하드/하드코어) · 장 (1~3장). 가운데: 스테이지 10칸. 누르면 안내 창 → 출전.

signal play(stage_id: String, diff_id: String)
signal back
signal endless(diff_id: String, map_id: String)

const DIFF_COLOR := {"normal": "3f7cff", "hard": "e8833a", "hardcore": "c0392b"}

var camp: Campaign
var diff := "normal"
var region := 0
var title: Label
var info: Label
var diff_row: HBoxContainer
var region_row: HBoxContainer
var grid: GridContainer
var region_desc: Label
var endless_btn: Button
var shade: ColorRect
var pop_v: VBoxContainer
var dev_unlock: Button


func _init() -> void:
	color = Color("1d2a3a")
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	var m := MarginContainer.new()
	m.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		m.add_theme_constant_override("margin_" + side, 20)
	add_child(m)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	m.add_child(v)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 12)
	v.add_child(top)
	title = UIKit.label("스토리 모드", 26, UIKit.ACCENT)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(title)
	info = UIKit.label("", 16, UIKit.TEXT)
	top.add_child(info)
	dev_unlock = UIKit.button("(개발) 전부 열기", 13, 40)
	dev_unlock.pressed.connect(func():
		camp.unlock_all()
		camp.save_progress()
		refresh())
	dev_unlock.visible = false
	top.add_child(dev_unlock)
	var quit := UIKit.button("처음 화면", 14, 40)
	quit.pressed.connect(func(): back.emit())
	top.add_child(quit)

	diff_row = HBoxContainer.new()
	diff_row.add_theme_constant_override("separation", 8)
	v.add_child(diff_row)
	region_row = HBoxContainer.new()
	region_row.add_theme_constant_override("separation", 8)
	v.add_child(region_row)
	region_desc = UIKit.label("", 15, UIKit.MUTED, false)
	region_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(region_desc)

	var center := CenterContainer.new()
	center.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(center)
	grid = GridContainer.new()
	grid.columns = 5
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 12)
	center.add_child(grid)

	endless_btn = UIKit.button("", 16, 52)
	endless_btn.pressed.connect(_show_endless)
	v.add_child(endless_btn)

	shade = ColorRect.new()
	shade.color = Color(0, 0, 0, 0.55)
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_STOP
	shade.visible = false
	add_child(shade)
	var c2 := CenterContainer.new()
	c2.set_anchors_preset(Control.PRESET_FULL_RECT)
	c2.mouse_filter = Control.MOUSE_FILTER_IGNORE
	shade.add_child(c2)
	var popup := PanelContainer.new()
	popup.add_theme_stylebox_override("panel", UIKit.box(UIKit.NAVY, UIKit.GOLD, 18, 2, 20))
	popup.custom_minimum_size = Vector2(440, 0)
	c2.add_child(popup)
	pop_v = VBoxContainer.new()
	pop_v.add_theme_constant_override("separation", 10)
	popup.add_child(pop_v)


func open(p_camp: Campaign, p_diff := "", p_region := -1) -> void:
	camp = p_camp
	if p_diff != "":
		diff = p_diff
	if p_region >= 0:
		region = p_region
	else:
		region = _first_open_region()
	dev_unlock.visible = Build.is_dev
	shade.visible = false
	visible = true
	refresh()


func _first_open_region() -> int:
	# 아직 안 깬 첫 스테이지가 있는 장
	for s in camp.stages():
		if camp.is_unlocked(s.id, diff) and not camp.is_cleared(s.id, diff):
			return int(s.region)
	return 0


func refresh() -> void:
	info.text = "왕국 골드 %d   ★ %d" % [camp.crowns, camp.total_stars()]
	for c in diff_row.get_children():
		c.queue_free()
	for d in camp.difficulties():
		var open := camp.diff_unlocked(d.id)
		var b := UIKit.button(d.name + ("" if open else " 🔒"), 15, 42)
		b.tooltip_text = d.desc
		var on: bool = d.id == diff
		UIKit.tint_button(b, Color(DIFF_COLOR.get(d.id, "3f7cff")).darkened(0.0 if on else 0.55), UIKit.GOLD if on else Color(1, 1, 1, 0.2))
		b.disabled = not open
		var did: String = d.id
		b.pressed.connect(func():
			diff = did
			region = _first_open_region()
			refresh())
		diff_row.add_child(b)
	var dd := camp.difficulty(diff)
	var dl := UIKit.label(dd.desc, 13, UIKit.MUTED)
	diff_row.add_child(dl)

	for c in region_row.get_children():
		c.queue_free()
	var regs := camp.regions()
	for i in range(regs.size()):
		var list := camp.region_stages(i)
		var open2 := list.size() > 0 and camp.is_unlocked(list[0].id, diff)
		var done := 0
		for s in list:
			if camp.is_cleared(s.id, diff):
				done += 1
		var b2 := UIKit.button("%s%s  %d/%d" % [regs[i].name, "" if open2 else " 🔒", done, list.size()], 15, 42)
		var on2 := i == region
		UIKit.tint_button(b2, Color("2e9d6a").darkened(0.0 if on2 else 0.55), UIKit.GOLD if on2 else Color(1, 1, 1, 0.2))
		var ri := i
		b2.pressed.connect(func():
			region = ri
			refresh())
		region_row.add_child(b2)
	region_desc.text = regs[region].desc if region < regs.size() else ""

	for c in grid.get_children():
		c.queue_free()
	for s in camp.region_stages(region):
		var open3 := camp.is_unlocked(s.id, diff)
		var st := camp.best_stars(s.id, diff)
		var boss := false
		for w in s.waves:
			for g in w.groups:
				if g[0] == "boss":
					boss = true
		var b3 := Button.new()
		b3.custom_minimum_size = Vector2(150, 92)
		b3.text = "%s%s\n%s\n%s" % [s.id, "  🏰" if boss else "", s.name, ("★★★".substr(0, st) + "☆☆☆".substr(st)) if open3 else "🔒"]
		b3.add_theme_font_size_override("font_size", 15)
		var col := Color("c0392b") if boss else Color("3f7cff")
		if not open3:
			col = Color("455066")
		elif st > 0:
			col = col.darkened(0.35)
		var border := UIKit.GOLD if open3 and st == 0 else Color(1, 1, 1, 0.2)
		for sty in ["normal", "hover", "pressed", "disabled"]:
			b3.add_theme_stylebox_override(sty, UIKit.box(col.lightened(0.12) if sty == "hover" else col, border, 14, 3 if border == UIKit.GOLD else 1, 6))
		b3.add_theme_color_override("font_disabled_color", Color(1, 1, 1, 0.5))
		b3.disabled = not open3
		var sid: String = s.id
		b3.pressed.connect(func(): _show_stage(sid))
		grid.add_child(b3)

	var eopen := camp.endless_unlocked(diff)
	var best := int(camp.endless_best.get(diff, 0))
	endless_btn.text = ("∞ 무한 디펜스 (%s)%s" % [dd.name, ("  최고 %d단계" % best) if best > 0 else ""]) if eopen else ("∞ 무한 디펜스 🔒  %s 난이도로 3-10을 깨면 열려요" % dd.name)
	endless_btn.disabled = not eopen
	UIKit.tint_button(endless_btn, Color("7b3fbf") if eopen else Color("455066"), UIKit.GOLD if eopen else Color(1, 1, 1, 0.2))


func _show_stage(id: String) -> void:
	var s := camp.stage(id)
	for c in pop_v.get_children():
		c.queue_free()
	var t := UIKit.label("%s  %s" % [s.id, s.name], 24, UIKit.ACCENT)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	pop_v.add_child(t)
	var tip := UIKit.label(s.tip, 15, UIKit.TEXT, false)
	tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tip.custom_minimum_size = Vector2(400, 0)
	tip.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	pop_v.add_child(tip)
	var o := camp.battle_opts(id, diff)
	var names := []
	for ty in s.towers:
		names.append(camp.data.towers[ty].name.replace(" 타워", ""))
	var lines := [
		"맵: %s (%d×%d 판) · %d웨이브 · %s" % [_map_name(camp.map_def(s.map).name), camp.board_size(diff).x, camp.board_size(diff).y, s.waves.size(), camp.difficulty(diff).name],
		"시작 골드 %d · 생명 %d" % [o.start_gold, o.start_lives],
		"타워: " + ", ".join(names) + ("" if s.specials else " (특화 전직 없음)"),
	]
	var extra := []
	if s.cards:
		extra.append("전장 카드")
	if s.items is Array and not (s.items as Array).is_empty():
		extra.append("골드 아이템 %d종" % (s.items as Array).size())
	if not extra.is_empty():
		lines.append("쓸 수 있는 것: " + ", ".join(extra))
	var first := not camp.is_cleared(id, diff)
	lines.append(("처음 깨면 왕국 골드 +%d" % camp.reward_for(id, diff)) if first else "최고 기록 " + "★★★".substr(0, camp.best_stars(id, diff)) + "☆☆☆".substr(camp.best_stars(id, diff)))
	var info2 := UIKit.label("\n".join(lines), 15, UIKit.MUTED, false)
	info2.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	pop_v.add_child(info2)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 10)
	var go := UIKit.button("출전!", 20, 56)
	go.custom_minimum_size.x = 180
	UIKit.tint_button(go, Color("e8833a"), UIKit.GOLD)
	go.pressed.connect(func():
		shade.visible = false
		play.emit(id, diff))
	var cancel := UIKit.button("닫기", 16, 56)
	cancel.pressed.connect(func(): shade.visible = false)
	row.add_child(cancel)
	row.add_child(go)
	pop_v.add_child(row)
	shade.visible = true


static func _map_name(n: String) -> String:
	# balance.json 맵 이름의 "맵 1 · " 머리 떼기
	var i := n.find(" · ")
	return n.substr(i + 3) if n.begins_with("맵") and i >= 0 else n


func _show_endless() -> void:
	for c in pop_v.get_children():
		c.queue_free()
	var t := UIKit.label("∞ 무한 디펜스 · %s" % camp.difficulty(diff).name, 24, UIKit.ACCENT)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	pop_v.add_child(t)
	var cfg := camp.endless_cfg()
	var txt := "끝없이 오는 단계를 얼마나 버티나요?\n단계가 오를수록 적이 늘고 단단해지고, %d단계마다 보스가 하나씩 더 와요.\n준비 시간 %d초. 다음 단계를 일찍 누를수록 골드를 더 받아요.\n%d단계를 처음 넘길 때마다 왕국 골드." % [int(cfg.get("milestone", 10)), int(cfg.get("prepTime", 12)), int(cfg.get("milestone", 10))]
	var l := UIKit.label(txt, 15, UIKit.TEXT, false)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(400, 0)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	pop_v.add_child(l)
	var row := HFlowContainer.new()
	row.alignment = FlowContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("h_separation", 8)
	row.add_theme_constant_override("v_separation", 8)
	for mid in cfg.get("maps", []):
		var b := UIKit.button(_map_name(camp.map_def(mid).name), 15, 48)
		UIKit.tint_button(b, Color("7b3fbf"), UIKit.GOLD)
		var m2: String = mid
		b.pressed.connect(func():
			shade.visible = false
			endless.emit(diff, m2))
		row.add_child(b)
	pop_v.add_child(row)
	var cancel := UIKit.button("닫기", 16, 48)
	cancel.pressed.connect(func(): shade.visible = false)
	pop_v.add_child(cancel)
	shade.visible = true
