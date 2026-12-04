extends Node
## 개발자 판 전용 도구. 정식 판 내보내기에서는 res://dev/ 폴더째 빠지므로 이 코드가 들어가지 않는다.
## main.gd 는 Build.dev_tools_script() 로만 이 파일을 불러온다 (직접 preload 금지).
##
## 지금 들어 있는 것: 🐞 디버그 버튼 + 패널 (수치·웨이브·맵 편집기, +500 골드, 생명 +10, 웨이브 건너뛰기, 보스 소환, 로그 복사)
## 편집기 3개(수치·웨이브·맵) 모두 "실제 게임에 저장" 버튼이 있다.

var main: Node
var btn: Button
var panel: PanelContainer
var tuner: Control
var tuner_layer: CanvasLayer
var editors := {}


func attach(m: Node) -> void:
	main = m
	var layer := CanvasLayer.new()
	layer.layer = 20
	add_child(layer)
	tuner_layer = CanvasLayer.new()
	tuner_layer.layer = 25
	add_child(tuner_layer)
	btn = UIKit.button("🐞", 20, 44)
	btn.custom_minimum_size = Vector2(48, 44)
	btn.tooltip_text = "개발자 도구 (개발자 판에만 있음)"
	btn.anchor_left = 0
	btn.anchor_top = 1
	btn.anchor_bottom = 1
	btn.offset_left = 8
	btn.offset_top = -170
	btn.offset_bottom = -126
	btn.offset_right = 56
	btn.pressed.connect(func(): panel.visible = not panel.visible)
	layer.add_child(btn)

	panel = PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UIKit.box(UIKit.PANEL, UIKit.GOLD, 10, 2, 10))
	panel.anchor_top = 1
	panel.anchor_bottom = 1
	panel.offset_left = 64
	panel.offset_top = -456
	panel.offset_bottom = -126
	panel.visible = false
	layer.add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	panel.add_child(v)
	v.add_child(UIKit.label("개발자 도구", 15, UIKit.GOLD))
	for it in [["tuner", "수치 편집기"], ["waves", "웨이브 편집기"], ["map", "맵 편집기"], ["gold", "+500 골드"], ["lives", "생명 +10"], ["skip", "웨이브 건너뛰기"], ["boss", "보스 소환"], ["log", "로그 복사"]]:
		var b := UIKit.button(it[1], 14, 34)
		var act: String = it[0]
		b.pressed.connect(func(): run(act))
		v.add_child(b)


func run(act: String) -> void:
	var game: TDGame = main.game
	if game == null:
		return
	match act:
		"tuner":
			panel.visible = false
			if tuner == null:
				tuner = load("res://dev/stat_tuner.gd").new()
				tuner.main = main
				tuner_layer.add_child(tuner)
			tuner.open()
		"waves", "map":
			panel.visible = false
			if not editors.has(act):
				var ed: Control = load("res://dev/wave_editor.gd" if act == "waves" else "res://dev/map_editor.gd").new()
				ed.main = main
				tuner_layer.add_child(ed)
				editors[act] = ed
			editors[act].open()
		"gold":
			game.gold += 500
		"lives":
			game.lives += 10
		"skip":
			for e in game.enemies:
				e.dead = true
				e.blocked_by = null
			for u in game.units:
				u.engaged = []
			if game.phase == "prep":
				game.start_wave()
			game.spawn_queue = []
		"log":
			main.copy_log()
		"boss":
			if game.cat.dead:
				main.toast("고양이가 부활하면 불러요")
			else:
				game.debug_spawn_boss()
				main.paused = false
				main.hide_overlay()
	main.update_hud()
