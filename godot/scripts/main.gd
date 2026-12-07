extends Node
## 게임 화면: UI, 입력(마우스·터치·키보드), 게임 루프. HTML 판 main.js 를 옮긴 것.
##
## 입력 설계 (PC 마우스 + 모바일 터치를 처음부터 함께)
## - 평소 화면: 손가락 하나 = 마우스 하나. 터치는 마우스로 흉내 내서(emulate_mouse_from_touch) 같은 코드로 처리.
##   카드 끌어 짓기 / 카드 누른 뒤 칸 누르기 / 타워 누르기 / 고양이 끌기 / 병영 집결지 누르기
## - 보스전: 여러 손가락을 동시에 (왼손 가상 조이스틱 + 오른손 평타·기술). 터치는 ScreenTouch 를 직접 읽고,
##   마우스는 진짜 마우스 이벤트만 읽는다 (터치를 흉내 낸 마우스 이벤트는 무시해 두 번 눌리지 않게).
## - 키보드(PC): 1~6 타워, C 고양이, Space 웨이브, F 배속, P 일시정지, U 업그레이드, 보스전 WASD·F/J·Q·E·R·Space·1~4

const STEP := 1.0 / 60.0
const DRAG_PX := 8.0
const JOY_R := 60.0

var DATA: Dictionary
var TYPES: Array = []
var view: TDView
var game: TDGame
var assets: TDAssets
var speed := 1
var paused := true
var acc := 0.0
var hud_timer := 0.0
var current_map := ""
var armed := ""                 # 탭-탭 건설용으로 고른 타워 종류
var selected := {}              # { kind: "tower", uid } | { kind: "cat" }
var drag := {}                  # { mode, type/uid, start, started, ghost, tile }
var hint_shown := true
var rally_tip_shown := false
var panel_key := ""
var saved_opts := {}
var dev_tools: Node
var exped: Expedition = null    # 미니 원정 중이면 원정 상태
var exp_node := ""              # 지금 싸우는 원정 칸
var exp_ui: ExpeditionUI
var card_pick: CardPick
var camp: Campaign               # 스토리 모드 진행
var stage_ui: StageSelectUI
var cur_stage := ""             # 지금 싸우는 스테이지 id ("" = 스토리 모드 아님)
var cur_diff := "normal"
var cur_endless := ""           # 무한 디펜스 맵 id ("" = 아님)
var ov_lines: Label
var ov_next: Button

# UI
var ui: CanvasLayer
var root_ui: Control
var topbar: Control
var banner: WaveBanner
var crowns_l: Label
var gold_l: Label
var lives_l: Label
var wave_l: Label
var btn_start: Button
var btn_speed: Button
var btn_pause: Button
var btn_menu: Button
var roster: HBoxContainer
var roster_bg: Panel
var cards := {}
var cat_card: TowerCard
var item_cards := {}            # 전투 중 상점: 아이템 id -> TowerCard
var shop_sep: Control
var armed_item := ""            # 자리를 고르려고 집어 든 아이템 (또는 확인을 기다리는 아이템)
var hint: Label
var toast_l: Label
var toast_t := 0.0
var floaters: Control
var panel: PanelContainer
var p_name: Label
var p_level: Label
var p_stats: RichTextLabel
var p_btns: VBoxContainer
var p_tip: Label
var overlay: ColorRect
var ov_title: Label
var ov_text: Label
var ov_maps: VBoxContainer
var ov_retry: Button
var ov_copy: Button
var ov_resume: Button

# 보스전 UI
var duel_ui: Control
var d_boss_name: Label
var d_stagger: Label
var d_time: Label
var d_boss_hp: Panel
var d_cat_hp: Panel
var d_help: Label
var d_attack: DuelButton
var d_skills := {}
var d_towers: VBoxContainer
var d_tower_btns := {}
var d_tower_key := "-"
var d_none: Label
var d_opt_hero: Button
var d_opt_towers: Button
var intro_ui: Control
var intro_name: Label
var bars: Array = []
var edge: Panel
var joy_ui: Control
var joy := {}                   # { id, origin, v }
var keys := {}


func _ready() -> void:
	DATA = GameData.data
	TYPES = DATA.towers.keys()
	camp = Campaign.new(DATA, {}, Build.save_path("campaign.json"))
	current_map = DATA.maps[0].id
	assets = TDAssets.new()
	assets.load_all()
	if assets.errors.size() > 0:
		push_warning("에셋 불러오기 실패: " + str(assets.errors))
	view = TDView.new()
	add_child(view)
	view.setup(DATA, assets)
	_load_opts()
	_build_ui()
	get_viewport().size_changed.connect(_layout)
	game = TDGame.new(DATA, current_map)
	_apply_opts()
	view.build_board(game)
	_layout.call_deferred()
	update_hud()
	show_start_screen("세모귀 디펜스", _intro_text(), "")
	# 개발자 판에서만: 🐞 디버그 버튼과 편집기 (정식 판에는 코드가 없음)
	var dt_script := Build.dev_tools_script()
	if dt_script != null:
		dev_tools = dt_script.new()
		dev_tools.name = "DevTools"
		add_child(dev_tools)
		dev_tools.attach(self)


func _intro_text() -> String:
	var t := "길 옆 풀밭에 타워를 지어 마을을 지켜요.\n타워는 3단계까지 올린 뒤 특화 타워로 전직해요.\n영웅 고양이는 언제든 끌어서 옮길 수 있어요.\n보스가 고양이와 마주치면 보스전! 고양이를 직접 조작해요.\n웨이브 중에는 오른쪽 아래 상점에서 골드로 아이템을 사서 바로 써요."
	if not Build.is_touch():
		t += "\nPC: 1~6 타워, C 고양이, Q W E R 상점 아이템, Space 웨이브 시작"
	return t


# ======================================================================
# UI 만들기
# ======================================================================
func _build_ui() -> void:
	ui = CanvasLayer.new()
	add_child(ui)
	root_ui = Control.new()
	root_ui.set_anchors_preset(Control.PRESET_FULL_RECT)
	root_ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root_ui.theme = UIKit.make_theme()
	ui.add_child(root_ui)

	floaters = Control.new()
	floaters.set_anchors_preset(Control.PRESET_FULL_RECT)
	floaters.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root_ui.add_child(floaters)

	# ---- 위쪽 (G1e 카툰풍): 왼쪽 메뉴·생명, 가운데 웨이브 배너, 오른쪽 웨이브 시작·배속·일시정지 ----
	topbar = Control.new()
	topbar.set_anchors_preset(Control.PRESET_TOP_WIDE)
	topbar.custom_minimum_size = Vector2(0, 66)
	topbar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root_ui.add_child(topbar)
	var left := HBoxContainer.new()
	left.add_theme_constant_override("separation", 10)
	left.position = Vector2(12, 10)
	left.mouse_filter = Control.MOUSE_FILTER_IGNORE
	topbar.add_child(left)
	btn_menu = UIKit.button("≡", 24, 48)
	btn_menu.tooltip_text = "메뉴"
	UIKit.toon_button(btn_menu, Color("6b7bd6"), 16)
	btn_menu.pressed.connect(func(): show_start_screen("일시정지", "맵을 고르면 새로 시작해요.", "menu"))
	left.add_child(btn_menu)
	lives_l = _pill(left, "ui.heart", UIKit.BERRY, "생명 (적이 성에 닿으면 줄어요)")
	wave_l = UIKit.toon_label("", 15, Color.WHITE, 5)
	wave_l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	left.add_child(wave_l)
	banner = WaveBanner.new()
	banner.anchor_left = 0.5
	banner.anchor_right = 0.5
	banner.offset_left = -WaveBanner.W / 2
	banner.offset_right = WaveBanner.W / 2
	banner.offset_top = 4
	banner.offset_bottom = 4 + WaveBanner.H
	topbar.add_child(banner)
	var right := HBoxContainer.new()
	right.add_theme_constant_override("separation", 8)
	right.anchor_left = 1.0
	right.anchor_right = 1.0
	right.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	right.offset_right = -12
	right.offset_top = 10
	right.mouse_filter = Control.MOUSE_FILTER_IGNORE
	topbar.add_child(right)
	btn_start = UIKit.button("웨이브 시작", 17, 48)
	UIKit.toon_button(btn_start, UIKit.ORANGE, 16)
	btn_start.custom_minimum_size.x = 176
	btn_start.pressed.connect(start_wave)
	btn_speed = UIKit.button("1x", 18, 48)
	btn_speed.tooltip_text = "배속 (F)"
	UIKit.toon_button(btn_speed, Color("3fa9f5"), 16)
	btn_speed.pressed.connect(func():
		speed = 2 if speed == 1 else 1
		update_hud())
	btn_pause = UIKit.button("II", 18, 48)
	btn_pause.tooltip_text = "일시정지 (P)"
	UIKit.toon_button(btn_pause, Color("3fa9f5"), 16)
	btn_pause.pressed.connect(toggle_pause)
	for bt in [btn_start, btn_speed, btn_pause]:
		right.add_child(bt)

	hint = UIKit.label("타워 카드를 끌어 길 옆 풀밭에 지으세요. 영웅 고양이는 끌어서 길목으로 옮겨요.", 14)
	hint.add_theme_stylebox_override("normal", UIKit.toon_box(Color("2f2a3d", 0.9), 14, 3, 14, UIKit.INK, 3))
	hint.set_anchors_preset(Control.PRESET_CENTER_TOP)
	hint.grow_horizontal = Control.GROW_DIRECTION_BOTH
	hint.position.y = 134
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	root_ui.add_child(hint)

	# ---- 아래쪽 카드 ----
	roster_bg = Panel.new()
	var rbs := UIKit.box(Color("5a3d2b", 0.94), UIKit.INK, 0, 0, 0)
	rbs.border_width_top = 4
	rbs.set_corner_radius_all(0)
	rbs.corner_radius_top_left = 22
	rbs.corner_radius_top_right = 22
	roster_bg.add_theme_stylebox_override("panel", rbs)
	roster_bg.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	roster_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root_ui.add_child(roster_bg)
	roster = HBoxContainer.new()
	roster.alignment = BoxContainer.ALIGNMENT_CENTER
	roster.add_theme_constant_override("separation", 8)
	roster.set_anchors_preset(Control.PRESET_FULL_RECT)
	roster.offset_top = 7
	roster.offset_bottom = -5
	roster.mouse_filter = Control.MOUSE_FILTER_IGNORE
	roster_bg.add_child(roster)
	# 왼쪽: 골드(이번 판) + 왕국 골드(남는 재화)
	var res := VBoxContainer.new()
	res.alignment = BoxContainer.ALIGNMENT_CENTER
	res.add_theme_constant_override("separation", 4)
	res.mouse_filter = Control.MOUSE_FILTER_IGNORE
	roster.add_child(res)
	gold_l = _pill(res, "ui.coin", Color("fbc02d"), "골드: 이번 판에서 타워·아이템에 써요", 36)
	crowns_l = _pill(res, "ui.gem", UIKit.SKY, "왕국 골드: 스테이지를 처음 깨면 받는, 판이 끝나도 남는 재화", 36)
	crowns_l.add_theme_font_size_override("font_size", 15)
	var res_gap := Control.new()
	res_gap.custom_minimum_size = Vector2(4, 0)
	res_gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	roster.add_child(res_gap)
	for type in TYPES:
		var d: Dictionary = DATA.towers[type]
		var c := TowerCard.new()
		c.setup(type, d.name, "%dG" % int(d.levels[0].cost), Color(d.color), d.key)
		c.tooltip_text = d.desc
		c.icon_tex = assets.icon("tower." + type)
		c.down.connect(_on_card_down)
		c.moved.connect(func(_c, p): _pointer_move(p, true))
		c.up.connect(func(_c, p): _pointer_up(p))
		roster.add_child(c)
		cards[type] = c
	cat_card = TowerCard.new()
	cat_card.setup("cat", "영웅 고양이", "출전", Color("ffa726"), "C")
	cat_card.tooltip_text = "영웅 고양이: 끌어서 또는 선택 후 땅을 눌러 이동 (쿨타임 없음)"
	cat_card.icon_tex = assets.icon("unit.cat")
	cat_card.down.connect(_on_card_down)
	cat_card.moved.connect(func(_c, p): _pointer_move(p, true))
	cat_card.up.connect(func(_c, p): _pointer_up(p))
	roster.add_child(cat_card)

	# ---- 전투 중 상점 (일회용 아이템, 그 판에서 번 골드로 삼) ----
	shop_sep = VBoxContainer.new()
	shop_sep.alignment = BoxContainer.ALIGNMENT_CENTER
	shop_sep.custom_minimum_size = Vector2(26, 0)
	shop_sep.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sep_l := UIKit.toon_label("상\n점", 15, UIKit.ACCENT, 5)
	sep_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sep_l.tooltip_text = "전투 중 상점: 웨이브 중에 골드로 사서 바로 써요"
	sep_l.mouse_filter = Control.MOUSE_FILTER_PASS
	shop_sep.add_child(sep_l)
	roster.add_child(shop_sep)
	for it in DATA.get("items", {}).get("list", []):
		var ic := TowerCard.new()
		ic.setup("item:" + str(it.id), it.name, "%dG" % int(it.cost), Color(it.color), str(it.get("key", "")))
		ic.custom_minimum_size = Vector2(80, 88)
		ic.tooltip_text = it.desc
		ic.icon_tex = assets.icon("item." + str(it.id))
		ic.down.connect(_on_card_down)
		ic.moved.connect(func(_c, p): _pointer_move(p, true))
		ic.up.connect(func(_c, p): _pointer_up(p))
		roster.add_child(ic)
		item_cards[str(it.id)] = ic

	# ---- 선택 패널 ----
	panel = PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	panel.custom_minimum_size = Vector2(260, 0)
	panel.offset_right = -12
	panel.offset_left = -272
	panel.offset_top = 76
	panel.add_theme_stylebox_override("panel", UIKit.toon_box(UIKit.NAVY, 16, 3, 12, UIKit.GOLD, 4))
	root_ui.add_child(panel)
	var pv := VBoxContainer.new()
	pv.add_theme_constant_override("separation", 6)
	panel.add_child(pv)
	var ph := HBoxContainer.new()
	pv.add_child(ph)
	p_name = UIKit.label("", 17)
	p_level = UIKit.label("", 13, UIKit.ACCENT)
	var phs := Control.new()
	phs.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var p_close := UIKit.button("×", 18, 32)
	p_close.pressed.connect(hide_panel)
	for n in [p_name, p_level, phs, p_close]:
		ph.add_child(n)
	p_stats = RichTextLabel.new()
	p_stats.bbcode_enabled = true
	p_stats.fit_content = true
	p_stats.scroll_active = false
	p_stats.custom_minimum_size = Vector2(236, 0)
	p_stats.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pv.add_child(p_stats)
	p_btns = VBoxContainer.new()
	p_btns.add_theme_constant_override("separation", 6)
	pv.add_child(p_btns)
	p_tip = UIKit.label("", 11, UIKit.MUTED, false)
	p_tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	p_tip.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	p_tip.custom_minimum_size = Vector2(236, 0)
	pv.add_child(p_tip)
	panel.visible = false

	# ---- 알림 ----
	toast_l = UIKit.label("", 16)
	toast_l.add_theme_stylebox_override("normal", UIKit.box(Color(20 / 255.0, 24 / 255.0, 36 / 255.0, 0.88), UIKit.GOLD, 12, 1, 16))
	toast_l.set_anchors_preset(Control.PRESET_CENTER)
	toast_l.grow_horizontal = Control.GROW_DIRECTION_BOTH
	toast_l.grow_vertical = Control.GROW_DIRECTION_BOTH
	toast_l.position.y = -150
	toast_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	toast_l.visible = false
	root_ui.add_child(toast_l)

	_build_duel_ui()
	_build_overlay()
	card_pick = CardPick.new()
	card_pick.picked.connect(func(id):
		game.pick_card(id)
		var c := game.card_def(id)
		toast("전장 카드: " + str(c.get("name", id)))
		update_hud())
	root_ui.add_child(card_pick)
	exp_ui = ExpeditionUI.new()
	exp_ui.battle.connect(_exp_battle)
	exp_ui.quit_expedition.connect(func():
		exped = null
		exp_ui.visible = false
		show_start_screen("세모귀 디펜스", _intro_text(), ""))
	root_ui.add_child(exp_ui)
	stage_ui = StageSelectUI.new()
	stage_ui.play.connect(start_stage)
	stage_ui.endless.connect(start_endless)
	stage_ui.back.connect(func():
		stage_ui.visible = false
		show_start_screen("세모귀 디펜스", _intro_text(), ""))
	root_ui.add_child(stage_ui)


## 아이콘 + 숫자 알약 (생명·골드·왕국 골드). 그림이 없으면 색 동그라미
func _pill(parent: Control, icon_id: String, c: Color, tip: String, h: int = 44) -> Label:
	var pc := PanelContainer.new()
	var st := UIKit.toon_box(Color("2f2a3d"), h / 2, 3, 10, UIKit.INK, 3)
	st.content_margin_left = 6
	st.content_margin_top = 2
	st.content_margin_bottom = 2
	pc.add_theme_stylebox_override("panel", st)
	pc.custom_minimum_size = Vector2(0, h)
	pc.tooltip_text = tip
	pc.mouse_filter = Control.MOUSE_FILTER_PASS
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 6)
	hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pc.add_child(hb)
	_icon_node(hb, icon_id, c, h - 10)
	var l := UIKit.toon_label("0", 20 if h >= 40 else 17, Color.WHITE, 5)
	l.custom_minimum_size.x = 34
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	hb.add_child(l)
	parent.add_child(pc)
	return l


func _icon_node(parent: Control, icon_id: String, c: Color, sz: int) -> void:
	var tex := assets.icon(icon_id)
	if tex != null:
		var tr := TextureRect.new()
		tr.texture = tex
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		tr.custom_minimum_size = Vector2(sz, sz)
		tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
		parent.add_child(tr)
	else:
		var dot := Panel.new()
		dot.add_theme_stylebox_override("panel", UIKit.toon_box(c, sz / 3, 2, 0, UIKit.INK, 0))
		dot.custom_minimum_size = Vector2(sz * 0.6, sz * 0.6)
		dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
		parent.add_child(dot)


func _build_overlay() -> void:
	overlay = ColorRect.new()
	overlay.color = Color(10 / 255.0, 12 / 255.0, 20 / 255.0, 0.6)
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	root_ui.add_child(overlay)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.add_child(center)
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", UIKit.box(UIKit.NAVY, UIKit.GOLD, 18, 2, 22))
	card.custom_minimum_size = Vector2(520, 0)
	center.add_child(card)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	card.add_child(v)
	ov_title = UIKit.label("세모귀 디펜스", 30)
	ov_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ov_text = UIKit.label("", 15, UIKit.MUTED, false)
	ov_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ov_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ov_text.custom_minimum_size = Vector2(476, 0)
	ov_lines = UIKit.label("", 16, UIKit.TEXT, false)
	ov_lines.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ov_lines.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ov_lines.custom_minimum_size = Vector2(476, 0)
	ov_lines.visible = false
	ov_maps = VBoxContainer.new()
	ov_maps.add_theme_constant_override("separation", 8)
	var btns := HBoxContainer.new()
	btns.alignment = BoxContainer.ALIGNMENT_CENTER
	btns.add_theme_constant_override("separation", 8)
	ov_retry = UIKit.button("다시 하기")
	UIKit.tint_button(ov_retry, UIKit.PRIMARY, Color("6c9bff"))
	ov_retry.pressed.connect(func():
		if cur_endless != "":
			start_endless(cur_diff, cur_endless)
		elif cur_stage != "":
			start_stage(cur_stage, cur_diff)
		elif exped != null and not exped.cleared.has(exp_node):
			_exp_battle(exp_node)
		else:
			new_game(current_map))
	ov_copy = UIKit.button("플레이 로그 복사")
	ov_copy.pressed.connect(copy_log)
	ov_resume = UIKit.button("계속하기")
	ov_resume.pressed.connect(func():
		hide_overlay()
		paused = false
		update_hud())
	ov_next = UIKit.button("다음 칸으로", 20, 56)
	UIKit.tint_button(ov_next, Color("e8833a"), UIKit.GOLD)
	ov_next.pressed.connect(func():
		hide_overlay()
		if cur_endless != "":
			open_stage_select()
			return
		if cur_stage != "":
			var nx := camp.next_stage_id(cur_stage)
			if game.result != null and game.result.win and nx != "" and camp.is_unlocked(nx, cur_diff):
				start_stage(nx, cur_diff)
			else:
				open_stage_select()
			return
		exp_ui.open(exped))
	ov_next.visible = false
	for b in [ov_retry, ov_copy, ov_resume]:
		btns.add_child(b)
	for n in [ov_title, ov_text, ov_lines, ov_next, ov_maps, btns]:
		v.add_child(n)


func _build_duel_ui() -> void:
	duel_ui = Control.new()
	duel_ui.set_anchors_preset(Control.PRESET_FULL_RECT)
	duel_ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	duel_ui.visible = false
	root_ui.add_child(duel_ui)

	# 붉은 테두리 + 위아래 검은 띠 (등장 연출)
	edge = Panel.new()
	var es := StyleBoxFlat.new()
	es.bg_color = Color(0, 0, 0, 0)
	es.border_color = Color(1, 0.1, 0.1, 0.55)
	es.set_border_width_all(10)
	edge.add_theme_stylebox_override("panel", es)
	edge.set_anchors_preset(Control.PRESET_FULL_RECT)
	edge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	duel_ui.add_child(edge)
	for top in [true, false]:
		var b := ColorRect.new()
		b.color = Color.BLACK
		b.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.set_anchors_preset(Control.PRESET_TOP_WIDE if top else Control.PRESET_BOTTOM_WIDE)
		b.custom_minimum_size = Vector2(0, 0)
		duel_ui.add_child(b)
		bars.append(b)

	# 위: 보스 체력, 고양이 체력, 남은 시간
	var top_panel := PanelContainer.new()
	top_panel.add_theme_stylebox_override("panel", UIKit.box(UIKit.NAVY, UIKit.GOLD, 14, 2, 12))
	top_panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
	top_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	top_panel.custom_minimum_size = Vector2(560, 0)
	top_panel.position.y = 62
	top_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	duel_ui.add_child(top_panel)
	var tv := VBoxContainer.new()
	tv.add_theme_constant_override("separation", 4)
	tv.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_panel.add_child(tv)
	var r1 := HBoxContainer.new()
	r1.mouse_filter = Control.MOUSE_FILTER_IGNORE
	d_boss_name = UIKit.label("보스", 17)
	d_stagger = UIKit.label("  빈틈! 받는 피해 2배", 14, Color("fff176"))
	var s1 := Control.new()
	s1.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s1.mouse_filter = Control.MOUSE_FILTER_IGNORE
	d_time = UIKit.label("30초", 17, UIKit.ACCENT)
	for n in [d_boss_name, d_stagger, s1, d_time]:
		r1.add_child(n)
	var bb := UIKit.bar(Color(0, 0, 0, 0.45), Color("e53935"), 14)
	d_boss_hp = bb[1]
	var r2 := HBoxContainer.new()
	r2.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var leon := UIKit.label("레온", 13, UIKit.MUTED)
	var cb := UIKit.bar(Color(0, 0, 0, 0.45), Color("43a047"), 10)
	cb[0].size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cb[0].size_flags_vertical = Control.SIZE_SHRINK_CENTER
	d_cat_hp = cb[1]
	r2.add_child(leon)
	r2.add_child(cb[0])
	d_help = UIKit.label("", 11, UIKit.MUTED, false)
	d_help.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	for n in [r1, bb[0], r2, d_help]:
		tv.add_child(n)

	# 오른쪽 아래: 평타 + 기술 + 자동 설정
	var right := VBoxContainer.new()
	right.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	right.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	right.grow_vertical = Control.GROW_DIRECTION_BEGIN
	right.position = Vector2(-16, -16)
	right.alignment = BoxContainer.ALIGNMENT_END
	right.add_theme_constant_override("separation", 8)
	right.mouse_filter = Control.MOUSE_FILTER_IGNORE
	duel_ui.add_child(right)
	var opts := HBoxContainer.new()
	opts.alignment = BoxContainer.ALIGNMENT_END
	opts.add_theme_constant_override("separation", 6)
	d_opt_hero = UIKit.button("고양이 자동 평타 끔", 12, 34)
	d_opt_hero.pressed.connect(func(): toggle_opt("auto_hero"))
	d_opt_towers = UIKit.button("타워 능력 자동 끔", 12, 34)
	d_opt_towers.pressed.connect(func(): toggle_opt("auto_towers"))
	opts.add_child(d_opt_hero)
	opts.add_child(d_opt_towers)
	right.add_child(opts)
	var skill_row := HBoxContainer.new()
	skill_row.alignment = BoxContainer.ALIGNMENT_END
	skill_row.add_theme_constant_override("separation", 8)
	skill_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	right.add_child(skill_row)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 8)
	grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	grid.size_flags_vertical = Control.SIZE_SHRINK_END
	skill_row.add_child(grid)
	for id in DATA.duel.skills:
		var sk: Dictionary = DATA.duel.skills[id]
		var b := DuelButton.new()
		b.setup(sk.name, "" if Build.is_touch() else str(sk.key), Color("5c6bc0"))
		b.tooltip_text = sk.desc
		grid.add_child(b)
		d_skills[id] = b
	d_attack = DuelButton.new()
	var a: Dictionary = DATA.duel.attack
	d_attack.setup(a.name, "" if Build.is_touch() else "%s·J" % a.key, Color("e8833a"), true)
	d_attack.size_flags_vertical = Control.SIZE_SHRINK_END
	skill_row.add_child(d_attack)

	# 왼쪽 아래: 보스 근처 특화 타워 능력
	d_towers = VBoxContainer.new()
	d_towers.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	d_towers.grow_vertical = Control.GROW_DIRECTION_BEGIN
	d_towers.position = Vector2(16, -16)
	d_towers.add_theme_constant_override("separation", 6)
	d_towers.mouse_filter = Control.MOUSE_FILTER_IGNORE
	duel_ui.add_child(d_towers)
	d_none = UIKit.label("보스 근처에 특화 타워가 있으면\n여기서 능력을 직접 쓸 수 있어요", 12, UIKit.MUTED, false)
	d_none.add_theme_stylebox_override("normal", UIKit.box(Color(20 / 255.0, 24 / 255.0, 36 / 255.0, 0.6), Color(0, 0, 0, 0), 8, 0, 8))

	# 가상 조이스틱
	joy_ui = Control.new()
	joy_ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	joy_ui.visible = false
	joy_ui.draw.connect(func():
		draw_joy())
	duel_ui.add_child(joy_ui)

	# 등장 연출 글자
	intro_ui = VBoxContainer.new()
	intro_ui.set_anchors_preset(Control.PRESET_CENTER)
	intro_ui.grow_horizontal = Control.GROW_DIRECTION_BOTH
	intro_ui.grow_vertical = Control.GROW_DIRECTION_BOTH
	intro_ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	intro_ui.position.y = 150
	var sub := UIKit.label("보스 등장", 18, Color("ff8a80"))
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	intro_name = UIKit.label("보스", 44)
	intro_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	intro_name.add_theme_color_override("font_outline_color", Color("3e2723"))
	intro_name.add_theme_constant_override("outline_size", 10)
	intro_ui.add_child(sub)
	intro_ui.add_child(intro_name)
	intro_ui.visible = false
	duel_ui.add_child(intro_ui)


func draw_joy() -> void:
	if joy.is_empty():
		return
	var o: Vector2 = joy.origin - joy_ui.global_position
	joy_ui.draw_circle(o, JOY_R, Color(1, 1, 1, 0.12))
	joy_ui.draw_arc(o, JOY_R, 0, TAU, 40, Color(1, 1, 1, 0.5), 2, true)
	joy_ui.draw_circle(o + joy.v * JOY_R, 26, Color(1, 1, 1, 0.55))


func _layout() -> void:
	var size := root_ui.get_viewport_rect().size
	var small := size.y < 600 or Build.is_touch()
	topbar.size = Vector2(size.x, 0)
	var rh := 100.0
	roster_bg.custom_minimum_size = Vector2(0, rh)
	roster_bg.offset_top = -rh
	await get_tree().process_frame
	view.fit(size, 96.0, rh)
	var _unused := small


# ======================================================================
# 게임 시작 / 화면 전환
# ======================================================================
func new_game(map_id: String = "", opts: Dictionary = {}, prepared: TDGame = null) -> void:
	if map_id != "":
		current_map = map_id
	if prepared != null:
		game = prepared  # 스토리 모드·무한 디펜스: Campaign 이 맵·웨이브·설정을 마친 판
	else:
		cur_stage = ""
		cur_endless = ""
		if opts.is_empty():
			exped = null  # 맵을 직접 고르면 자유 판 (전장 카드는 켬)
			opts = {"cards_on": true, "seed": randi()}
		game = TDGame.new(DATA, current_map)
		game.setup_run(opts)
	for type in TYPES:
		cards[type].visible = game.tower_allowed(type)  # 스테이지에서 아직 안 배운 타워는 숨김
	card_pick.visible = false
	view.clear_units()
	view.build_board(game)
	_apply_opts()
	set_duel_ui(false)
	armed = ""
	armed_item = ""
	selected = {}
	_cancel_drag()
	hide_panel()
	hide_overlay()
	paused = false
	update_hud()
	_layout()


func show_start_screen(title: String, text: String, mode: String) -> void:
	paused = true
	ov_title.text = title
	ov_text.text = text
	for c in ov_maps.get_children():
		c.queue_free()
	ov_lines.visible = false
	ov_next.visible = false
	ov_maps.visible = true
	var sb := UIKit.button("스토리 모드\n3장 30스테이지 · 노멀 / 하드 / 하드코어", 17, 64)
	UIKit.tint_button(sb, UIKit.PRIMARY, UIKit.GOLD)
	sb.pressed.connect(open_stage_select)
	ov_maps.add_child(sb)
	var eb := UIKit.button("미니 원정 시작\n칸 5개를 골라 나아가며 보스 성채까지", 15, 58)
	UIKit.tint_button(eb, Color("e8833a"), UIKit.GOLD)
	eb.pressed.connect(start_expedition)
	ov_maps.add_child(eb)
	for m in DATA.maps:
		var b := UIKit.button("%s\n%s" % [m.name, m.desc], 15, 58)
		var mid: String = m.id
		b.pressed.connect(func(): new_game(mid))
		ov_maps.add_child(b)
	ov_retry.visible = mode != ""
	ov_retry.text = "처음부터" if mode == "menu" else "다시 하기"
	ov_copy.visible = game != null and game.log.size() > 0
	ov_resume.visible = game != null and game.result == null and mode == "menu"
	overlay.visible = true


# ======================================================================
# 스토리 모드
# ======================================================================
func open_stage_select() -> void:
	hide_overlay()
	exped = null
	paused = true
	stage_ui.open(camp, cur_diff)


func start_stage(id: String, diff_id: String) -> void:
	var s := camp.stage(id)
	if s.is_empty():
		return
	exped = null
	cur_stage = id
	cur_diff = diff_id
	cur_endless = ""
	stage_ui.visible = false
	new_game(s.map, {}, camp.make_game(id, diff_id, randi()))
	cur_stage = id
	hint.text = s.tip
	hint.visible = true
	hint_shown = true
	toast.call_deferred("%s %s · %s" % [s.id, s.name, camp.difficulty(diff_id).name])


func start_endless(diff_id: String, map_id: String) -> void:
	exped = null
	cur_stage = ""
	cur_diff = diff_id
	stage_ui.visible = false
	new_game("", {}, camp.make_endless(map_id, diff_id, randi() % 100000 + 1))
	cur_endless = map_id
	hint.text = "무한 디펜스: 다음 단계를 일찍 누를수록 골드를 더 받아요. 얼마나 버틸 수 있을까요?"
	hint.visible = true
	hint_shown = true
	toast.call_deferred("∞ 무한 디펜스 · %s" % camp.difficulty(diff_id).name)


func show_endless_result(rec: Dictionary) -> void:
	paused = true
	var cleared := maxi(0, game.wave_index - 1)
	ov_title.text = "∞ %d단계까지 버텼어요" % cleared
	var t := "최고 기록 %d단계%s" % [rec.best, " · 새 기록!" if rec.new_best else ""]
	if rec.crowns > 0:
		t += "\n왕국 골드 +%d (모은 왕국 골드 %d)" % [rec.crowns, camp.crowns]
	ov_text.text = t
	ov_lines.visible = false
	ov_next.visible = true
	ov_next.text = "스테이지 선택"
	ov_maps.visible = false
	ov_retry.visible = true
	ov_retry.text = "다시 도전"
	ov_copy.visible = game.log.size() > 0
	ov_resume.visible = false
	overlay.visible = true


func show_stage_result(r: Dictionary, rec: Dictionary) -> void:
	paused = true
	var s := camp.stage(cur_stage)
	if r.win:
		ov_title.text = "%s 클리어! %s" % [s.id, "★★★".substr(0, r.stars) + "☆☆☆".substr(r.stars)]
		var t := "남은 생명 %d/%d" % [game.lives, game.start_lives]
		if rec.first_clear:
			t += "\n처음 클리어 보상: 왕국 골드 +%d (모은 왕국 골드 %d)" % [rec.crowns, camp.crowns]
		if rec.endless_unlocked:
			t += "\n∞ 무한 디펜스(%s)가 열렸어요!" % camp.difficulty(cur_diff).name
		ov_text.text = t
	else:
		ov_title.text = "%s 패배" % s.id
		ov_text.text = "웨이브 %d/%d에서 무너졌어요.\n%s" % [game.wave_index, game.total_waves(), s.tip]
	ov_lines.visible = false
	var nx := camp.next_stage_id(cur_stage)
	ov_next.visible = true
	ov_next.text = ("다음 스테이지 %s" % nx) if r.win and nx != "" else "스테이지 선택"
	ov_maps.visible = false
	ov_retry.visible = true
	ov_retry.text = "다시 하기"
	ov_copy.visible = game.log.size() > 0
	ov_resume.visible = false
	overlay.visible = true


# ======================================================================
# 미니 원정
# ======================================================================
func start_expedition() -> void:
	exped = Expedition.new(DATA, randi() % 100000 + 1)
	hide_overlay()
	exp_ui.open(exped)


func _exp_battle(node_id: String) -> void:
	exp_node = node_id
	var n := exped.node(node_id)
	var opts := exped.battle_opts()
	exp_ui.visible = false
	var keep := exped
	new_game(n.map, opts)
	exped = keep
	toast("%s · %d웨이브" % [n.name, game.total_waves()])


## 원정 전투 결과: 남은 진행 3줄 이상 + 큰 버튼 "다음 칸으로"
func show_exp_result(r: Dictionary, got: Dictionary) -> void:
	paused = true
	var n := exped.node(exp_node)
	if r.win:
		ov_title.text = "%s 승리! %s" % [n.name, "★★★".substr(0, r.stars) + "☆☆☆".substr(r.stars)]
		ov_text.text = "별 조각 +%d%s" % [got.shards, " (정찰대 습격 2배)" if n.kind == "raid" else ""]
	else:
		ov_title.text = "%s 패배" % n.name
		ov_text.text = "웨이브 %d에서 무너졌어요. 같은 칸을 다시 할 수 있어요." % game.wave_index
	var lines := exped.progress_lines(game)
	ov_lines.text = "다음까지 남은 것\n" + "\n".join(lines.map(func(l): return "· " + l))
	ov_lines.visible = true
	ov_next.visible = r.win and not exped.finished
	ov_next.text = "다음 칸으로"
	ov_maps.visible = false
	ov_retry.visible = not r.win
	ov_retry.text = "이 칸 다시 하기"
	ov_copy.visible = game.log.size() > 0
	ov_resume.visible = false
	if exped.finished:
		ov_next.visible = true
		ov_next.text = "원정 지도 보기"
	overlay.visible = true


func hide_overlay() -> void:
	overlay.visible = false


func update_hud() -> void:
	if game == null:
		return
	gold_l.text = str(game.gold)
	lives_l.text = str(game.lives)
	crowns_l.text = str(camp.crowns)
	if game.is_endless():
		wave_l.text = "무한 디펜스"
	elif cur_stage != "":
		wave_l.text = "%s · %s" % [cur_stage, str(camp.difficulty(cur_diff).get("name", cur_diff))]
	else:
		wave_l.text = "웨이브 %d/%d" % [game.wave_index, game.total_waves()]
	banner.refresh(game)
	if game.result != null:
		btn_start.disabled = true
		btn_start.text = "종료"
	elif game.phase == "prep":
		btn_start.disabled = false
		var bonus := game.early_bonus()
		btn_start.text = ("웨이브 시작" if game.wave_index == 0 else ("다음 단계" if game.is_endless() else "다음 웨이브")) + \
			(" %ds" % ceili(game.prep_timer) if game.prep_timer != null else "") + (" +%dG" % bonus if bonus > 0 else "")
	else:
		btn_start.disabled = true
		btn_start.text = "전투 중"
	btn_speed.text = "%dx" % speed
	btn_pause.text = "▶" if paused else "II"
	for type in TYPES:
		cards[type].poor = not game.can_afford(type)
		cards[type].armed = armed == type
	var c := game.cat
	cat_card.armed = selected.get("kind") == "cat"
	cat_card.cost_label.text = ("부활 %d초" % ceili(c.respawn_at - game.time)) if c.dead else ("체력 %d/%d" % [ceili(c.hp), int(c.max_hp)])
	cat_card.poor = c.dead
	_update_shop()
	if not selected.is_empty():
		refresh_panel()


## 상점 칸: 값(쓸수록 오름), 재사용 대기, 남은 횟수, 이 스테이지에서 쓸 수 있는지
func _update_shop() -> void:
	var any := false
	for id in item_cards:
		var ic: TowerCard = item_cards[id]
		ic.visible = game.item_allowed(id)
		any = any or ic.visible
		var st := game.item_state(id)
		if st.left == 0:
			ic.cost_label.text = "다 씀"
		elif st.cd > 0:
			ic.cost_label.text = "%d초" % ceili(st.cd)
		else:
			ic.cost_label.text = ("%dG" % st.cost) + (" ×%d" % st.left if st.left > 0 else "")
		ic.poor = game.gold < st.cost or st.left == 0
		if st.cd > 0 and st.left != 0:
			ic.cost_label.add_theme_color_override("font_color", UIKit.MUTED)
		ic.cd_frac = st.cd_frac
		ic.armed = armed_item == id
	shop_sep.visible = any
	if armed_item != "" and not game.item_state(armed_item).ok:
		_disarm_item()


func _item_target(id: String) -> String:
	return str(game.item_def(id).get("target", "none"))


func _disarm_item() -> void:
	if armed_item != "":
		armed_item = ""
		view.hide_overlay()


## 아이템 칸을 누름 (탭/단축키). 자리 고르는 아이템은 집어 들고, 바로 쓰는 아이템은 씀 (왕국 포격은 한 번 더 눌러 확인)
func _item_pressed(id: String) -> void:
	var st := game.item_state(id)
	if not st.ok:
		toast(st.reason)
		_disarm_item()
		update_hud()
		return
	armed = ""
	hide_panel()
	var it := game.item_def(id)
	match _item_target(id):
		"area":
			if armed_item == id:
				_disarm_item()
			else:
				armed_item = id
				toast("%s: 쓸 자리를 누르세요" % it.name)
		"all":
			if armed_item == id:
				_disarm_item()
				_use_item(id)
			else:
				armed_item = id
				toast("%s %dG: 한 번 더 누르면 발사" % [it.name, st.cost])
		_:
			_disarm_item()
			_use_item(id)
	update_hud()


func _use_item(id: String, x: float = 0.0, y: float = 0.0) -> bool:
	var st := game.item_state(id)
	if game.use_item(id, x, y):
		hide_hint()
		if _item_target(id) == "all":
			toast("%s 발사! 잠시 뒤 떨어져요" % game.item_def(id).name)
		update_hud()
		return true
	toast(st.reason if st.reason != "" else "맵에 적이 없어요")
	update_hud()
	return false


func start_wave() -> void:
	if game != null and game.start_wave():
		paused = false
		hide_hint()
		update_hud()


func toggle_pause() -> void:
	if game != null and game.result == null:
		paused = not paused
		update_hud()


func hide_hint() -> void:
	if hint_shown:
		hint_shown = false
		hint.visible = false


func toast(text: String) -> void:
	toast_l.text = text
	toast_l.visible = true
	toast_l.reset_size()
	# 가운데 기준(앵커)에서 좌우로 반씩 (position 은 부모 기준 좌표라 쓰면 왼쪽으로 밀림)
	var w := toast_l.size.x
	toast_l.offset_left = -w / 2
	toast_l.offset_right = w / 2
	toast_t = 1.2


func floater(x: float, y: float, h: float, text: String, color: Color = UIKit.ACCENT) -> void:
	if view.is_behind(x, y, h):
		return
	var p := view.to_screen(x, y, h)
	var l := UIKit.label(text, 15, color)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	l.add_theme_constant_override("outline_size", 4)
	floaters.add_child(l)
	l.reset_size()
	l.position = p - l.size / 2
	var tw := l.create_tween()
	tw.set_parallel(true)
	tw.tween_property(l, "position:y", l.position.y - 34, 0.8).set_ease(Tween.EASE_OUT)
	tw.tween_property(l, "modulate:a", 0.0, 0.8).set_delay(0.3)
	tw.chain().tween_callback(l.queue_free)


# ======================================================================
# 선택 패널
# ======================================================================
func select(sel: Dictionary) -> void:
	selected = sel
	armed = ""
	panel_key = ""
	panel.visible = true
	refresh_panel()
	update_hud()
	if sel.get("kind") == "tower":
		var st := game.tower_by_uid(sel.uid)
		if st != null and st.type == "barracks" and not rally_tip_shown:
			rally_tip_shown = true
			toast("땅을 누르면 병사 집결지를 옮겨요")


func hide_panel() -> void:
	selected = {}
	panel_key = ""
	panel.visible = false
	view.hide_overlay()


func _line(label: String, value) -> String:
	return "%s [color=#f4f6fb][b]%s[/b][/color]" % [label, str(value)]


func _fmt(v: float) -> String:
	return str(snappedf(v, 0.01)).trim_suffix(".0")


func tower_stats_text(t: TDGame.Tower) -> String:
	var s := game.tower_stats(t)
	var parts := []
	if t.type == "barracks":
		var info := game.barracks_unit_info(t)
		var u: Dictionary = DATA.units[info.unit]
		parts.append(_line(u.name, "×%d" % info.count) + " · " + _line("체력", int(u.hp)) + " · " + _line("방어", int(u.armor)) + " · " + _line("공격", int(u.damage)))
		if float(u.range) > 1:
			parts.append("원거리 %s칸%s" % [_fmt(u.range), ", 공중 공격" if u.get("air", false) else ""])
		if u.has("splash"):
			parts.append("광역 공격")
		if u.has("selfHeal"):
			parts.append("체력 50% 아래에서 자가 치유")
		parts.append("병사 1명이 적 1명을 막아요 · 쓰러지면 %d초 뒤 다시 나옴" % int(DATA.towers.barracks.respawn))
	elif t.type == "trap":
		parts.append(_line("덫", "%d개" % int(s.traps)) + " · " + _line("피해", roundi(s.damage)) + " · " + _line("장전", "%s초" % _fmt(s.rearm)) + " · " + _line("사거리", _fmt(s.range)))
		var stop := TDGame.num(s, "stop")
		var air := bool(s.get("catchAir", false))
		parts.append(("밟은 적 %s초 멈춤" % _fmt(stop) + (" · 공중 적도 걸림" if air else " · 지상만")) if stop > 0 else ("공중 적도 걸림" if air else "지상 적만 밟음"))
	elif t.type == "support":
		parts.append(_line("반경", "%s칸" % _fmt(s.range)) + " · 주변 타워 " + _line("공격 속도", "+%d%%" % roundi(float(s.atkSpeed) * 100)) + " · 병사·영웅 " + _line("방어", "+%d" % int(s.unitArmor)))
		parts.append("직접 공격하지 않아요. 같은 강화는 가장 센 것 하나만 적용")
	else:
		parts.append(_line("피해", roundi(s.damage)) + " · " + _line("간격", "%ss" % _fmt(s.interval)) + " · " + _line("사거리", _fmt(s.range)))
		parts.append(("방어력 무시" if s.get("dmgType") == "magic" else "물리 피해") + (" · 공중 공격" if s.get("air", false) else " · 지상만"))
		var au: Dictionary = s.get("aura", {})
		if not au.is_empty() and (au.atk_speed > 0 or au.dmg > 0 or au.star > 0 or au.range > 0):
			var bits := []
			if au.atk_speed > 0:
				bits.append("공속 +%d%%" % roundi(au.atk_speed * 100))
			if au.haste:
				bits.append("큰 함성 2배")
			if au.dmg + au.star > 0:
				bits.append("피해 +%d%%" % roundi((au.dmg + au.star) * 100))
			if au.range > 0:
				bits.append("사거리 +%d%%" % roundi(au.range * 100))
			parts.append("[color=#ffca28][b]지원 받는 중[/b][/color] " + " · ".join(bits))
	if t.special != "":
		parts.append(str(DATA.specials[t.special].desc))
	var ab = s.get("ability")
	if ab is Dictionary:
		var cd := ""
		if ab.get("perWave", false):
			cd = " (이번 웨이브 사용함)" if t.bless_wave == game.wave_index and game.wave_index > 0 else " (준비됨)"
		else:
			cd = (" (%d초)" % ceili(t.ability_cd)) if t.ability_cd > 0 else " (준비됨)"
		parts.append("[color=#ffca28][b]★ %s%s[/b][/color] %s%s" % [ab.name, cd, ab.desc, "" if ab.get("perWave", false) else ", %d초마다" % int(ab.cooldown)])
	return "\n".join(parts)


func refresh_panel() -> void:
	if selected.is_empty():
		return
	if selected.kind == "cat":
		var c := game.cat
		var cd := c.def
		p_name.text = cd.name
		p_level.text = ""
		var txt := _line("체력", "%d/%d" % [ceili(c.hp), int(c.max_hp)]) + " · " + _line("방어", int(cd.armor)) + " · " + _line("공격", int(cd.damage)) + \
			"\n적 %d명까지 막고 싸움. 쉬는 동안 체력 회복. 쓰러지면 %d초 뒤 부활" % [int(cd.cap), int(cd.respawn)]
		if c.dead:
			txt += "\n[color=#ff5252][b]부활까지 %d초[/b][/color]" % ceili(c.respawn_at - game.time)
		p_stats.text = txt
		if panel_key != "cat":
			panel_key = "cat"
			for b in p_btns.get_children():
				b.queue_free()
			p_tip.text = "땅을 누르거나 고양이를 끌어서 이동 (쿨타임 없음)"
		if drag.is_empty():
			view.show_overlay(c.home_x, c.home_y, float(cd.guard), true)
		return
	var t := game.tower_by_uid(selected.uid)
	if t == null:
		hide_panel()
		return
	var s := game.tower_stats(t)
	p_name.text = s.name
	p_level.text = "특화" if t.special != "" else "%d단계" % t.level
	p_stats.text = tower_stats_text(t)
	var info := game.upgrade_info(t)
	var key := "%d:%d:%s" % [t.uid, t.level, t.special]
	if panel_key != key:
		panel_key = key
		for b in p_btns.get_children():
			b.queue_free()
		if not info.is_empty() and info.kind == "level":
			var up := UIKit.button("%d단계 업그레이드 · %dG" % [t.level + 1, info.cost], 15)
			UIKit.tint_button(up, UIKit.PRIMARY, Color("6c9bff"))
			up.set_meta("act", "up")
			up.pressed.connect(func(): _panel_act("up", ""))
			p_btns.add_child(up)
		elif not info.is_empty() and info.kind == "special":
			p_btns.add_child(UIKit.label("특화 타워로 전직", 12, UIKit.ACCENT))
			for o in info.options:
				var b := Button.new()
				b.focus_mode = Control.FOCUS_NONE
				b.alignment = HORIZONTAL_ALIGNMENT_LEFT
				b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
				b.custom_minimum_size = Vector2(236, 44)
				b.add_theme_font_size_override("font_size", 12)
				var ab = o.ability
				b.text = "%s · %dG\n%s%s" % [o.name, o.cost, o.desc, ("\n★ %s: %s" % [ab.name, ab.desc]) if ab is Dictionary else ""]
				var bs := UIKit.box(Color(1, 1, 1, 0.08), Color(o.color), 10, 1, 8)
				bs.border_width_left = 5
				b.add_theme_stylebox_override("normal", bs)
				b.add_theme_stylebox_override("hover", bs)
				b.add_theme_stylebox_override("pressed", bs)
				b.add_theme_stylebox_override("disabled", bs)
				b.set_meta("act", "spec")
				b.set_meta("id", o.id)
				b.set_meta("cost", o.cost)
				var oid: String = o.id
				b.pressed.connect(func(): _panel_act("spec", oid))
				p_btns.add_child(b)
		var sell := UIKit.button("철거 +%dG" % game.sell_value(t), 15)
		UIKit.tint_button(sell, Color(1, 82 / 255.0, 82 / 255.0, 0.16), Color(1, 82 / 255.0, 82 / 255.0, 0.4))
		sell.set_meta("act", "sell")
		sell.pressed.connect(func(): _panel_act("sell", ""))
		p_btns.add_child(sell)
		p_tip.text = "큰 원 안의 땅을 누르면 집결지를 옮겨요. 새 병사는 집결지에 먼저 간 뒤 싸워요" if t.type == "barracks" else \
			("덫은 사거리 안 길 위에 저절로 깔려요" if t.type == "trap" else ("반경 안에 타워를 모아 지으면 좋아요" if t.type == "support" else ""))
		p_tip.visible = p_tip.text != ""
	# 골드에 따라 버튼 활성화
	for b in p_btns.get_children():
		if not (b is Button) or not b.has_meta("act"):
			continue
		match b.get_meta("act"):
			"up":
				b.disabled = game.gold < info.cost
			"spec":
				b.disabled = game.gold < b.get_meta("cost")
				b.modulate.a = 0.5 if b.disabled else 1.0
			"sell":
				b.text = "철거 +%dG" % game.sell_value(t)
	if drag.is_empty():
		if t.type == "barracks":
			view.show_overlay(t.rally.x, t.rally.y, 1.0, true, {"x": t.x, "y": t.y, "r": float(DATA.towers.barracks.rallyRange)})
		else:
			view.show_overlay(t.x, t.y, TDGame.num(s, "range"), true)


func _panel_act(act: String, id: String) -> void:
	if selected.is_empty() or selected.kind != "tower":
		return
	if act == "up":
		game.upgrade(selected.uid)
	elif act == "spec":
		game.specialize(selected.uid, id)
	elif act == "sell":
		game.sell(selected.uid)
		hide_panel()
	update_hud()


# ======================================================================
# 입력: 평소 화면 (손가락 하나 = 마우스 하나)
# ======================================================================
func _build_range(type: String) -> float:
	return float(DATA.towers.barracks.rallyRange) if type == "barracks" else TDGame.num(DATA.towers[type].levels[0], "range")


func _ready_for_input() -> bool:
	return game != null and game.result == null and not overlay.visible


func _on_card_down(card: TowerCard, pos: Vector2) -> void:
	if not _ready_for_input() or game.duel != null:
		return
	if card.kind == "cat":
		drag = {"mode": "cat", "start": pos, "started": false, "from_card": true}
	elif card.kind.begins_with("item:"):
		drag = {"mode": "item", "id": card.kind.substr(5), "start": pos, "started": false}
	else:
		drag = {"mode": "build", "type": card.kind, "start": pos, "started": false}


func _cat_near(p: Dictionary) -> bool:
	var c := game.cat
	return not c.dead and Vector2(p.x - c.x, p.y - c.y).length() < 0.55


func _pointer_down(pos: Vector2) -> void:
	if not _ready_for_input():
		return
	var p := view.pick(pos)
	if p.is_empty():
		return
	if armed_item != "":
		var aid := armed_item
		if _item_target(aid) == "area" and game.in_bounds(p.tx, p.ty):
			_disarm_item()
			_use_item(aid, p.x, p.y)
			return
		_disarm_item()  # 확인 대기 중인 아이템은 땅을 누르면 취소
	if _cat_near(p):
		drag = {"mode": "cat", "start": pos, "started": false, "from_card": false}
		return
	var t := game.tower_at(p.tx, p.ty)
	# 영웅·병사는 타워 위에 설 수 없음: 고양이나 병영을 고른 채 타워를 누르면 가장 가까운 길 위로 옮김
	if t != null and armed == "":
		if selected.get("kind") == "cat":
			if game.move_cat(p.x, p.y):
				hide_hint()
			update_hud()
			return
		var rb := game.tower_by_uid(selected.uid) if selected.get("kind") == "tower" else null
		if rb != null and rb.type == "barracks" and rb != t and game.set_rally(rb.uid, p.x, p.y):
			panel_key = ""
			refresh_panel()
			update_hud()
			return
	if t != null:
		drag = {"mode": "tower", "uid": t.uid, "start": pos, "started": false}
		return
	if armed != "":
		if game.can_build_at(p.tx, p.ty) and game.can_afford(armed):
			var nt := game.build(armed, p.tx, p.ty)
			armed = ""
			hide_hint()
			if nt != null:
				select({"kind": "tower", "uid": nt.uid})
		else:
			toast("골드가 부족해요" if game.can_build_at(p.tx, p.ty) else "여기엔 지을 수 없어요")
		update_hud()
		return
	if selected.get("kind") == "cat":
		if game.move_cat(p.x, p.y):
			hide_hint()
		else:
			toast("고양이가 갈 수 없는 곳이에요")
		update_hud()
		return
	# 병영을 고른 상태에서 땅을 누르면 집결지(웨이 포인트) 옮기기
	var sb := game.tower_by_uid(selected.uid) if selected.get("kind") == "tower" else null
	if sb != null and sb.type == "barracks":
		if game.set_rally(sb.uid, p.x, p.y):
			panel_key = ""
			refresh_panel()
			update_hud()
			return
		if Vector2(p.x - sb.x, p.y - sb.y).length() <= float(DATA.towers.barracks.rallyRange):
			toast("병사가 갈 수 없는 곳이에요")
			return
	hide_panel()
	update_hud()


func _pointer_move(pos: Vector2, pressed: bool) -> void:
	if game == null:
		return
	if drag.is_empty():
		# 마우스로 타워를 고른 상태: 칸 위에 올리면 미리보기
		if armed_item != "" and not pressed and _item_target(armed_item) == "area":
			var ip := view.pick(pos)
			if not ip.is_empty():
				view.show_overlay(ip.x, ip.y, float(game.item_def(armed_item).radius), game.in_bounds(ip.tx, ip.ty))
			return
		if armed != "" and not pressed:
			var hp := view.pick(pos)
			if not hp.is_empty():
				view.show_overlay(hp.tx + 0.5, hp.ty + 0.5, _build_range(armed), game.can_build_at(hp.tx, hp.ty), {}, hp)
		return
	if drag.mode == "tower":
		return
	if not drag.started:
		if pos.distance_to(drag.start) < DRAG_PX:
			return
		if drag.mode == "build" and not game.can_afford(drag.type):
			toast("골드가 부족해요")
			drag = {}
			return
		if drag.mode == "item":
			var ist := game.item_state(drag.id)
			if _item_target(drag.id) != "area" or not ist.ok:
				if not ist.ok:
					toast(ist.reason)
				drag = {}
				return
			_disarm_item()
			hide_panel()
		if drag.mode == "cat" and game.cat.dead:
			toast("고양이가 부활 중이에요")
			drag = {}
			return
		drag.started = true
		if drag.mode == "build":
			var gm := view.models.ghost(drag.type)
			view.add_child(gm.root)
			drag.ghost = gm.root
			hide_panel()
		armed = ""
		hide_hint()
	var p := view.pick(pos)
	if p.is_empty():
		return
	drag.tile = p
	if drag.mode == "item":
		view.show_overlay(p.x, p.y, float(game.item_def(drag.id).radius), game.in_bounds(p.tx, p.ty))
	elif drag.mode == "build":
		drag.ghost.position = Vector3(p.tx + 0.5, 0.1, p.ty + 0.5)
		view.show_overlay(p.tx + 0.5, p.ty + 0.5, _build_range(drag.type), game.can_build_at(p.tx, p.ty), {}, p)
	else:
		# 고양이는 길 위에만: 놓일 자리(가장 가까운 길)를 미리 보여 줌
		var sp := game.snap_to_path(p.x, p.y) if game.in_bounds(p.tx, p.ty) else {}
		if sp.is_empty():
			view.show_overlay(p.x, p.y, float(game.cat.def.guard), false)
		else:
			view.show_overlay(sp.x, sp.y, float(game.cat.def.guard), true)


func _pointer_up(_pos: Vector2, cancelled: bool = false) -> void:
	if drag.is_empty():
		return
	var d := drag
	drag = {}
	if not d.started:
		# 탭
		if d.mode == "tower":
			select({"kind": "tower", "uid": d.uid})
		elif d.mode == "item":
			_item_pressed(d.id)
			return
		elif d.mode == "cat":
			if selected.get("kind") == "cat" and d.from_card:
				hide_panel()
			else:
				select({"kind": "cat"})
		elif game.can_afford(d.type):
			armed = "" if armed == d.type else d.type
			_disarm_item()
			hide_panel()
			if armed != "":
				toast("지을 칸을 누르세요")
		else:
			toast("골드가 부족해요")
		update_hud()
		return
	if d.has("ghost"):
		d.ghost.queue_free()
	view.hide_overlay()
	var t: Dictionary = d.get("tile", {})
	if not cancelled and not t.is_empty():
		if d.mode == "item":
			if game.in_bounds(t.tx, t.ty):
				_use_item(d.id, t.x, t.y)
		elif d.mode == "build":
			var nt := game.build(d.type, t.tx, t.ty)
			if nt != null:
				select({"kind": "tower", "uid": nt.uid})
			else:
				toast("여기엔 지을 수 없어요")
		elif d.mode == "cat":
			if game.move_cat(t.x, t.y):
				select({"kind": "cat"})
			else:
				toast("고양이가 갈 수 없는 곳이에요")
	update_hud()


func _cancel_drag() -> void:
	if drag.has("ghost"):
		drag.ghost.queue_free()
	drag = {}


func _unhandled_input(event: InputEvent) -> void:
	if game == null:
		return
	if event is InputEventKey:
		_on_key(event)
		return
	if game.duel != null:
		return  # 보스전 입력은 _input 에서
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_pointer_down(event.position)
		else:
			_pointer_up(event.position)
	elif event is InputEventMouseMotion:
		_pointer_move(event.position, bool(event.button_mask & MOUSE_BUTTON_MASK_LEFT))


# ======================================================================
# 입력: 키보드 (PC)
# ======================================================================
func _on_key(ev: InputEventKey) -> void:
	var kc := ev.keycode
	var name := OS.get_keycode_string(kc).to_lower()
	if game.duel != null:
		keys[name] = ev.pressed
		if not ev.pressed or ev.echo:
			return
		for id in DATA.duel.skills:
			if str(DATA.duel.skills[id].key).to_lower() == name:
				_duel_skill(id)
		if name == str(DATA.duel.attack.key).to_lower() or name == "j":
			_duel_attack()
		if kc >= KEY_1 and kc <= KEY_4:
			_duel_tower_by_index(kc - KEY_1)
		if name == "p":
			toggle_pause()
		get_viewport().set_input_as_handled()
		return
	if not ev.pressed or ev.echo or overlay.visible:
		return
	for type in TYPES:
		if str(DATA.towers[type].key) == name:
			if game.can_afford(type):
				armed = "" if armed == type else type
				_disarm_item()
				hide_panel()
				update_hud()
			else:
				toast("골드가 부족해요")
			return
	for it in DATA.get("items", {}).get("list", []):
		if str(it.get("key", "")).to_lower() == name and item_cards.has(str(it.id)) and item_cards[str(it.id)].visible:
			_item_pressed(str(it.id))
			if armed_item != "" and _item_target(armed_item) == "area":
				_pointer_move(get_viewport().get_mouse_position(), false)
			return
	match kc:
		KEY_SPACE:
			start_wave()
		KEY_P:
			toggle_pause()
		KEY_F:
			speed = 2 if speed == 1 else 1
			update_hud()
		KEY_C:
			select({"kind": "cat"})
		KEY_U:
			if selected.get("kind") == "tower":
				game.upgrade(selected.uid)
				update_hud()
		KEY_ESCAPE:
			_disarm_item()
			armed = ""
			hide_panel()
			update_hud()


# ======================================================================
# 보스전
# ======================================================================
func _load_opts() -> void:
	var f := FileAccess.open(Build.save_path("settings.json"), FileAccess.READ)
	if f != null:
		var p = JSON.parse_string(f.get_as_text())
		if p is Dictionary:
			saved_opts = p


func _apply_opts() -> void:
	if game == null:
		return
	game.duel_opts.auto_hero = bool(saved_opts.get("auto_hero", false))
	game.duel_opts.auto_towers = bool(saved_opts.get("auto_towers", false))


func toggle_opt(key: String) -> void:
	game.duel_opts[key] = not game.duel_opts[key]
	saved_opts[key] = game.duel_opts[key]
	var f := FileAccess.open(Build.save_path("settings.json"), FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(saved_opts))
	refresh_duel_ui()


func set_duel_ui(on: bool) -> void:
	duel_ui.visible = on
	roster_bg.visible = not on
	banner.visible = not on
	if on:
		armed = ""
		_disarm_item()
		hide_panel()
		_cancel_drag()
		hide_hint()
		d_boss_name.text = game.duel.boss.def.name
		d_help.text = "왼쪽을 눌러 끌면 이동 · 평타 연타(3타 강타) · 빨간 원이 차오르면 피하기 · 피하면 보스에게 빈틈" if Build.is_touch() \
			else "WASD 이동 · F 평타 연타(3타 강타) · Q E R Space 기술 · 1~4 타워 능력 · 빨간 원이 차오르면 피하기"
		d_tower_key = "-"
		refresh_duel_ui()
	else:
		joy = {}
		joy_ui.visible = false
		keys = {}
		intro_ui.visible = false


func refresh_duel_ui() -> void:
	var d := game.duel if game != null else null
	if d == null:
		return
	var b := d.boss
	var c := game.cat
	UIKit.set_bar(d_boss_hp, b.hp / b.max_hp)
	UIKit.set_bar(d_cat_hp, c.hp / c.max_hp)
	d_time.text = "%d초" % maxi(0, ceili(d.duration - d.t))
	d_stagger.visible = d.stagger_until > d.t
	var intro := d.intro > 0
	intro_ui.visible = intro
	intro_name.text = b.def.name
	var vs := root_ui.get_viewport_rect().size
	var bar_h := vs.y * 0.11 if intro else 0.0
	for i in range(2):
		var r: ColorRect = bars[i]
		r.size = Vector2(vs.x, bar_h)
		r.position = Vector2(0, 0 if i == 0 else vs.y - bar_h)
	edge.visible = intro
	var ast := game.duel_attack_state()
	d_attack.set_state(ast.ready, "", ["1타", "2타", "3타 강타"][ast.next])
	d_opt_hero.text = "고양이 자동 평타 " + ("켬" if game.duel_opts.auto_hero else "끔")
	d_opt_towers.text = "타워 능력 자동 " + ("켬" if game.duel_opts.auto_towers else "끔")
	for btn in [d_opt_hero, d_opt_towers]:
		var on: bool = game.duel_opts.auto_hero if btn == d_opt_hero else game.duel_opts.auto_towers
		UIKit.tint_button(btn, Color("2e7d32") if on else Color(1, 1, 1, 0.1), UIKit.GOLD if on else UIKit.LINE)
	for id in d_skills:
		var st := game.duel_skill_state(id)
		d_skills[id].set_state(st.ready, "" if st.ready else "%.1f" % st.left)
	var list := game.duel_towers()
	var key := ",".join(list.map(func(x): return str(x.uid)))
	if key != d_tower_key:
		d_tower_key = key
		for n in d_towers.get_children():
			d_towers.remove_child(n)
			if n != d_none:
				n.queue_free()
		d_tower_btns = {}
		if list.is_empty():
			d_towers.add_child(d_none)
		var i := 0
		for x in list:
			var tb := DuelButton.new()
			tb.setup(x.name, "" if Build.is_touch() else str(i + 1), Color(x.color).darkened(0.25))
			tb.custom_minimum_size = Vector2(150, 56)
			d_towers.add_child(tb)
			d_tower_btns[x.uid] = tb
			i += 1
	for x in list:
		if d_tower_btns.has(x.uid):
			d_tower_btns[x.uid].set_state(x.ready, "" if x.ready else "%d초" % ceili(x.left), x.tower)


func _duel_attack() -> void:
	if game.duel_attack():
		d_attack.press_fx()
	refresh_duel_ui()


func _duel_skill(id: String) -> void:
	if game.duel_skill(id):
		d_skills[id].press_fx()
	refresh_duel_ui()


func _duel_tower(uid: int) -> void:
	if not game.duel_tower_skill(uid):
		toast("아직 준비 중이에요")
	elif d_tower_btns.has(uid):
		d_tower_btns[uid].press_fx()
	refresh_duel_ui()


func _duel_tower_by_index(i: int) -> void:
	var list := game.duel_towers()
	if i < list.size():
		_duel_tower(list[i].uid)


## 보스전 버튼 누르기 판정 (여러 손가락). 눌렀으면 true
func _duel_press_at(pos: Vector2) -> bool:
	if d_attack.get_global_rect().has_point(pos):
		_duel_attack()
		return true
	for id in d_skills:
		if d_skills[id].get_global_rect().has_point(pos):
			_duel_skill(id)
			return true
	for uid in d_tower_btns:
		if d_tower_btns[uid].get_global_rect().has_point(pos):
			_duel_tower(uid)
			return true
	return false


func _on_regular_ui(pos: Vector2) -> bool:
	for c in [topbar, d_opt_hero, d_opt_towers, overlay]:
		if c.is_visible_in_tree() and c.get_global_rect().has_point(pos):
			return true
	return false


func _input(event: InputEvent) -> void:
	if game == null or game.duel == null or paused:
		return
	# 터치: 손가락마다 따로 (조이스틱 + 버튼 동시)
	if event is InputEventScreenTouch:
		if _on_regular_ui(event.position):
			return
		if event.pressed:
			if not _duel_press_at(event.position) and joy.is_empty():
				_joy_down(event.index, event.position)
		elif not joy.is_empty() and joy.id == event.index:
			_joy_up()
		get_viewport().set_input_as_handled()
	elif event is InputEventScreenDrag:
		if not joy.is_empty() and joy.id == event.index:
			_joy_move(event.position)
		get_viewport().set_input_as_handled()
	elif event is InputEventMouse:
		if event.device == InputEvent.DEVICE_ID_EMULATION:
			# 터치를 흉내 낸 마우스: 보스전 버튼·조이스틱은 위에서 처리했으므로 일반 버튼에만 넘김
			if not _on_regular_ui(event.position):
				get_viewport().set_input_as_handled()
			return
		if _on_regular_ui(event.position):
			return
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				if not _duel_press_at(event.position):
					_joy_down(-1, event.position)
			elif not joy.is_empty() and joy.id == -1:
				_joy_up()
			get_viewport().set_input_as_handled()
		elif event is InputEventMouseMotion and not joy.is_empty() and joy.id == -1:
			_joy_move(event.position)
			get_viewport().set_input_as_handled()


func _joy_down(id: int, pos: Vector2) -> void:
	joy = {"id": id, "origin": pos, "v": Vector2.ZERO}
	joy_ui.visible = true
	joy_ui.queue_redraw()


func _joy_move(pos: Vector2) -> void:
	var dv: Vector2 = pos - joy.origin
	if dv.length() > JOY_R:
		dv = dv.normalized() * JOY_R
	var v := dv / JOY_R
	joy.v = v if v.length() >= 0.15 else Vector2.ZERO
	joy_ui.queue_redraw()


func _joy_up() -> void:
	joy = {}
	joy_ui.visible = false


## 매 프레임: 입력 → 카메라 기준 방향 → 월드 방향
func _duel_input() -> void:
	if game.duel == null or paused:
		return
	var fx := 0.0
	var fy := 0.0
	if not joy.is_empty() and joy.v != Vector2.ZERO:
		fx = joy.v.x
		fy = -joy.v.y
	else:
		if keys.get("a", false) or keys.get("left", false):
			fx -= 1
		if keys.get("d", false) or keys.get("right", false):
			fx += 1
		if keys.get("w", false) or keys.get("up", false):
			fy += 1
		if keys.get("s", false) or keys.get("down", false):
			fy -= 1
	if fx == 0 and fy == 0:
		game.duel_dir(0, 0)
		return
	var w := view.screen_to_world_dir(fx, fy)
	var m := minf(1.0, Vector2(fx, fy).length())
	w = w.normalized() * m
	game.duel_dir(w.x, w.y)


# ======================================================================
# 이벤트 → 글자·알림
# ======================================================================
func handle_events(events: Array) -> void:
	for ev in events:
		match ev.type:
			"kill":
				floater(ev.enemy.x, ev.enemy.y, 1.2 if ev.enemy.flying else 0.6, "+%d" % ev.gold)
			"leak":
				floater(ev.enemy.x, ev.enemy.y, 0.6, "-%d" % ev.enemy.life_damage, UIKit.BAD)
			"ability":
				floater(ev.x, ev.y, 1.4, ev.name, Color.WHITE)
			"execute":
				floater(ev.enemy.x, ev.enemy.y, 1.0, "즉사", Color("ce93d8"))
			"unitDeath":
				if ev.unit.kind == "cat":
					toast("고양이가 쓰러졌어요")
			"waveStart":
				var has_boss := false
				for g in game.waves[ev.wave - 1].groups:
					if g[0] == "boss":
						has_boss = true
				toast("웨이브 %d%s" % [ev.wave, " · 보스!" if has_boss else ""])
			"waveClear":
				toast("클리어 +%dG" % ev.gold)
			"cardOffer":
				card_pick.show_cards(ev.cards, ev.wave)
			"duelStart":
				set_duel_ui(true)
			"heroAttack":
				if ev.hit and ev.last:
					floater(ev.target.x, ev.target.y, 1.4, "강타! %d" % roundi(ev.damage), Color("ffe082"))
			"duelEnd":
				set_duel_ui(false)
				var msg = {"win": "보스를 물리쳤어요!", "timeout": "시간 종료! 보스가 다시 움직여요", "catDown": "고양이가 쓰러졌어요"}.get(ev.reason)
				if msg != null:
					toast(msg)
			"duelImpact":
				if ev.hit:
					floater(game.cat.x, game.cat.y, 0.9, ("막음 -" if ev.guard else "-") + str(roundi(ev.dmg)), Color("90caf9") if ev.guard else UIKit.BAD)
				elif ev.stagger:
					floater(ev.boss.x, ev.boss.y, 1.6, "약점!", Color("fff176"))
			"duelTelegraph":
				if ev.first:
					floater(ev.boss.x, ev.boss.y, 1.8, ev.attack.name, Color("ff8a80"))
			"duelRoar":
				floater(ev.boss.x, ev.boss.y, 2.0, ev.name + "!", UIKit.BAD)
				toast("구르박이 화났어요! 부하가 몰려와요")
			"duelCheese":
				var txt: String = {"start": ev.name + "…", "eat": "냠냠 회복", "stopped": "치즈를 놓쳤어요!"}[ev.phase]
				floater(ev.boss.x, ev.boss.y, 1.8, txt, Color("fff176") if ev.phase == "stopped" else Color("ffd54f"))
			"duelSkill":
				floater(ev.x, ev.y, 1.3, ev.name, Color("ffe082"))
			"fishGold":
				toast("생선 가게 +%dG" % ev.gold)
			"earlyBonus":
				toast("일찍 부르기 +%dG" % ev.gold)
			"end":
				var r: Dictionary = ev.result
				if cur_endless != "":
					var erec := camp.record_endless(cur_diff, maxi(0, game.wave_index - 1))
					get_tree().create_timer(0.6).timeout.connect(func(): show_endless_result(erec))
					continue
				if cur_stage != "":
					var rec := camp.record(cur_stage, cur_diff, r)
					get_tree().create_timer(0.6).timeout.connect(func(): show_stage_result(r, rec))
					continue
				if exped != null:
					var got := exped.finish_battle(game)
					get_tree().create_timer(0.6).timeout.connect(func(): show_exp_result(r, got))
					continue
				get_tree().create_timer(0.6).timeout.connect(func():
					var title := ("승리! " + "★★★".substr(0, r.stars) + "☆☆☆".substr(r.stars)) if r.win else "패배"
					var text := ("남은 생명 %d" % game.lives) if r.win else ("웨이브 %d에서 무너졌어요" % game.wave_index)
					show_start_screen(title, text + "\n같은 맵을 다시 하거나 다른 맵을 골라요.", "end"))


func copy_log() -> void:
	var text := game.log_text() if game != null else ""
	print(text)
	DisplayServer.clipboard_set(text)
	toast("로그를 복사했어요")


# ======================================================================
# 루프
# ======================================================================
func _process(delta: float) -> void:
	var real := minf(0.1, delta)
	var events := []
	if game != null and not paused and game.result == null:
		_duel_input()
		acc += real * (1 if game.duel != null else speed)  # 보스전은 항상 1배속 (나머지 세계는 규칙에서 느려짐)
		while acc >= STEP:
			game.update(STEP)
			acc -= STEP
	if game != null:
		events = game.drain_events()
		handle_events(events)
		view.sync(game, 0.0 if paused else real * (1 if game.duel != null else speed), events)
		if game.duel != null:
			refresh_duel_ui()
		hud_timer += real
		if hud_timer > 0.15 or events.size() > 0:
			hud_timer = 0
			update_hud()
	view.update_camera(game, real)
	if toast_t > 0:
		toast_t -= real
		toast_l.modulate.a = clampf(toast_t / 0.25, 0, 1)
		if toast_t <= 0:
			toast_l.visible = false
