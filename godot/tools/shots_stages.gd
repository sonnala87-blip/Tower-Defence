extends "res://tools/shots.gd"
## 스토리 모드 화면 캡처 (shots.gd 와 같은 방식, build/shots/ 에 저장)
##   xvfb-run -a godot --path . --rendering-driver opengl3 -s res://tools/shots_stages.gd -- --size=1920x1080 --tag=pc
## 장면: stages(스테이지 고르기), stage_info(출전 안내 창), s1-1(1-1 화살만), s3-10(최종 스테이지 전투), stage_result(클리어 결과),
##       endless_open(3장을 다 깨서 무한 디펜스가 열린 화면), endless_maps(무한 디펜스 맵 고르기), endless(무한 디펜스 전투)


func _run() -> void:
	await frames(10)
	var camp: Campaign = main.camp
	camp.stars = {}
	camp.crowns = 0
	# 1장을 노멀로 다 깨고 2-3까지 진행한 상태
	for id in ["1-1", "1-2", "1-3", "1-4", "1-5", "1-6", "1-7", "1-8", "1-9", "1-10", "2-1", "2-2"]:
		camp.record(id, "normal", {"win": true, "stars": 3 if id < "1-5" else 2})
	camp.record("1-1", "hard", {"win": true, "stars": 1})
	main.open_stage_select()
	main.stage_ui.region = 1
	main.stage_ui.refresh()
	await shot("stages")
	main.stage_ui._show_stage("2-3")
	await shot("stage_info")
	main.stage_ui.shade.visible = false

	# 1-1: 화살 타워만, 안내 문구
	main.start_stage("1-1", "normal")
	await frames(6)
	await shot("s1-1")

	# 최종 스테이지: 타워 여러 개 짓고 몇 웨이브 진행
	main.start_stage("3-10", "normal")
	var g: TDGame = main.game
	g.gold += 4000
	for ty in ["arrow", "barracks", "magic", "cannon", "support", "trap", "magic", "arrow"]:
		var t := build_best(ty)
		if t != null and ty != "support":
			g.upgrade(t.uid)
			g.upgrade(t.uid)
	main.hide_hint()
	for w in 6:
		g.start_wave()
		await advance(16.0)
	g.start_wave()
	await advance(9.0)
	main.update_hud()
	await shot("s3-10")

	# 결과 화면
	main.start_stage("2-3", "normal")
	var g2: TDGame = main.game
	g2.lives -= 2
	g2.result = {"win": true, "stars": 2}
	var rec := camp.record("2-3", "normal", g2.result)
	main.show_stage_result(g2.result, rec)
	await shot("stage_result")

	# 무한 디펜스: 노멀로 전부 깬 상태
	for st in camp.stages():
		camp.record(st.id, "normal", {"win": true, "stars": 3})
	camp.record_endless("normal", 23)
	main.hide_overlay()
	main.open_stage_select()
	main.stage_ui.region = 2
	main.stage_ui.refresh()
	await shot("endless_open")
	main.stage_ui._show_endless()
	await shot("endless_maps")
	main.stage_ui.shade.visible = false
	main.start_endless("normal", "twin")
	var g3: TDGame = main.game
	g3.gold += 5000
	for ty in ["arrow", "barracks", "magic", "cannon", "arrow", "magic", "trap", "support", "arrow"]:
		var t3 := build_best(ty)
		if t3 != null and ty != "support":
			g3.upgrade(t3.uid)
			g3.upgrade(t3.uid)
	main.hide_hint()
	for w in 11:
		g3.start_wave()
		await advance(7.0)
	main.update_hud()
	await shot("endless")
	main.camp.reset()
	quit()
