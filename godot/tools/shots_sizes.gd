extends "res://tools/shots.gd"
## 난이도별 판 크기 캡처 (노멀 16×9 · 하드 · 하드코어), build/shots/ 에 저장
##   xvfb-run -a godot --path . --rendering-driver opengl3 -s res://tools/shots_sizes.gd -- --size=1920x1080 --tag=pc
## 장면: size_<스테이지>_<난이도> (타워 몇 개 짓고 몇 웨이브 진행), size_info_hardcore (출전 안내 창)


func _run() -> void:
	await frames(10)
	var camp: Campaign = main.camp
	camp.unlock_all()
	var stage := "3-3"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--stage="):
			stage = a.substr(8)
	for diff in ["normal", "hard", "hardcore"]:
		main.start_stage(stage, diff)
		var g: TDGame = main.game
		g.gold += 4000
		for ty in ["arrow", "barracks", "magic", "cannon", "arrow", "magic", "trap", "support"]:
			var t := build_best(ty)
			if t != null and ty != "support":
				g.upgrade(t.uid)
				g.upgrade(t.uid)
		main.hide_hint()
		g.start_wave()
		await advance(22.0)
		g.start_wave()
		await advance(10.0)
		main.update_hud()
		await shot("size_%s_%s" % [stage, diff])
	main.open_stage_select()
	main.stage_ui.region = 2
	main.stage_ui.diff = "hardcore"
	main.stage_ui.refresh()
	main.stage_ui._show_stage(stage)
	await shot("size_info_hardcore")
	main.camp.reset()
	quit()
