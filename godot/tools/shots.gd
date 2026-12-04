extends SceneTree
## 화면 캡처 도구: 실제 게임 화면을 PC·모바일 크기로 찍어 build/shots/ 에 저장한다.
##
## 실행 (화면이 없는 서버에서는 xvfb-run 으로):
##   godot --path . -s res://tools/shots.gd -- --size=1920x1080 --tag=pc
##   godot --path . -s res://tools/shots.gd -- --size=2400x1080 --tag=mobile --touch
## 장면: start(시작 화면), plan(타워 짓고 웨이브 진행 + 타워 선택), duel(보스전),
##       shop(전투 중 상점: 얼음 결정 겨누기), bombard(왕국 포격 예고),
##       card(전장 카드 고르기), result(원정 결과 화면 남은 진행), map(원정 지도), merchant(상인)

const STEP := 1.0 / 60.0
var main: Node
var out_dir := "res://build/shots/"
var tag := "pc"
var only := ""


func _initialize() -> void:
	var size := Vector2i(1920, 1080)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--size="):
			var p := a.substr(7).split("x")
			size = Vector2i(int(p[0]), int(p[1]))
		elif a.begins_with("--tag="):
			tag = a.substr(6)
		elif a.begins_with("--only="):
			only = a.substr(7)
	DisplayServer.window_set_size(size)
	root.size = size
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(out_dir))
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	_run.call_deferred()


func frames(n: int) -> void:
	for i in n:
		await process_frame


func advance(sec: float) -> void:
	var n := int(sec / STEP)
	for i in n:
		main.game.update(STEP)
		if i % 6 == 5:
			main.paused = true
			var evs: Array = main.game.drain_events()
			main.handle_events(evs)
			main.view.sync(main.game, STEP * 6, evs)
			await process_frame
	main.update_hud()


func shot(name: String) -> void:
	await frames(4)
	var img := root.get_texture().get_image()
	var path := out_dir + "%s_%s.png" % [tag, name]
	img.save_png(ProjectSettings.globalize_path(path))
	print("저장: ", path, " ", img.get_size())


func build_best(type: String) -> TDGame.Tower:
	var sim := load("res://tools/simulate.gd")
	var t: Vector2i = sim.best_tile(main.game, type)
	return main.game.build(type, t.x, t.y)


func _run() -> void:
	await frames(10)
	if only == "" or only == "start":
		await shot("start")
	# 평소 화면: 타워 몇 개 짓고 웨이브 3까지 진행
	main.new_game("plains")
	var g: TDGame = main.game
	g.gold += 3000
	var a := build_best("arrow")
	build_best("barracks")
	var m := build_best("magic")
	build_best("cannon")
	build_best("support")
	for i in 2:
		g.upgrade(a.uid)
		g.upgrade(m.uid)
	for w in 3:
		main.start_wave()
		await advance(9.0 if w < 2 else 7.0)
		if g.phase == "wave" and w < 2:
			await advance(14.0)
	main.select({"kind": "tower", "uid": a.uid})
	await frames(3)
	if only == "" or only == "plan":
		await shot("plan")
	main.hide_panel()
	# 보스전
	g.debug_spawn_boss()
	for i in 40:
		await advance(0.25)
		if g.duel != null:
			break
	await advance(3.5)  # 등장 연출이 끝나고 싸움 중
	for i in 3:
		await frames(2)
		main.refresh_duel_ui()
	if only == "" or only == "duel":
		await shot("duel")

	# 전투 중 상점: 웨이브 4, 전투 북·화염 단지를 쓰고 얼음 결정을 겨누는 중
	main.new_game("plains")
	g = main.game
	g.gold += 900
	build_best("arrow")
	build_best("barracks")
	build_best("magic")
	build_best("cannon")
	g.wave_index = 3
	main.start_wave()
	await advance(9.0)
	main._item_pressed("drum")
	var tgt: Dictionary = g.densest(8, 4.5, 20, 1.2, false)
	if not tgt.is_empty():
		main._use_item("firebomb", tgt.x, tgt.y)
	await advance(0.4)
	main._item_pressed("freeze")
	var lead: TDGame.Enemy = null
	for e in g.enemies:
		if lead == null or e.d > lead.d:
			lead = e
	if lead != null:
		main._pointer_move(main.view.to_screen(lead.x, lead.y), false)
	main.update_hud()
	await frames(3)
	if only == "" or only == "shop":
		await shot("shop")
	if lead != null:
		main._use_item("freeze", lead.x, lead.y)
	main._disarm_item()
	await advance(1.0)
	# 왕국 포격: 한 번 눌러 확인 문구 → 한 번 더 눌러 발사, 예고 중 장면
	main._item_pressed("bombard")
	main._item_pressed("bombard")
	await advance(0.6)
	if only == "" or only == "bombard":
		await shot("bombard")
	await advance(1.0)

	# 전장 카드: 5웨이브를 막은 순간
	main.new_game("plains")
	g = main.game
	g.gold += 3000
	build_best("arrow")
	build_best("cannon")
	build_best("barracks")
	await advance(0.5)
	g.wave_index = 5
	g.offer_cards()
	main.handle_events(g.drain_events())
	await frames(3)
	if only == "" or only == "card":
		await shot("card")
	main.card_pick.visible = false

	# 미니 원정: 첫 칸 승리 → 결과 화면 → 원정 지도
	main.start_expedition()
	await frames(3)
	if only == "" or only == "map0":
		await shot("map0")
	main.exp_ui._press("n1")
	await advance(1.0)
	g = main.game
	g.cards = ["arrow_rate", "cannon_fire"]
	g.lives = 20
	g.result = {"win": true, "stars": 3}
	main.handle_events([{"type": "end", "result": g.result}])
	await create_timer(0.8).timeout
	await frames(3)
	if only == "" or only == "result":
		await shot("result")
	main.ov_next.pressed.emit()
	await frames(3)
	if only == "" or only == "map":
		await shot("map")
	# 정찰대 습격을 이기고 상인 칸으로
	main.exp_ui._press("n3")
	main.game.result = {"win": true, "stars": 2}
	main.exped.finish_battle(main.game)
	main.hide_overlay()
	main.exp_ui.open(main.exped)
	main.exp_ui._press("n4")
	await frames(3)
	if only == "" or only == "merchant":
		await shot("merchant")

	# 개발자 수치 편집기 (저장은 하지 않고 값 하나만 바꿔 보여 준 뒤 되돌림)
	if main.dev_tools != null:
		main.exp_ui.visible = false
		main.dev_tools.run("tuner")
		var tn = main.dev_tools.tuner
		tn.select_group("towers")
		tn.select_item("arrow")
		tn.data.towers.arrow.levels[0].damage = 9.0
		tn._fields()
		await frames(3)
		if only == "" or only == "tuner":
			await shot("tuner")
		tn.revert_all()
		tn.close_tuner()
	quit()
