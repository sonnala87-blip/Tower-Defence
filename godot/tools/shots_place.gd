extends "res://tools/shots.gd"
## 배치 규칙 캡처: 길 옆 한 줄 건설 칸, 포털 둘레 금지, 고양이·병사는 길 위에만
##   xvfb-run -a godot --path . --rendering-driver opengl3 -s res://tools/shots_place.gd -- --size=1920x1080 --tag=pc
## 장면: place_<스테이지>_<난이도> (건설 카드를 든 상태 + 고양이를 풀밭/타워 쪽으로 눌러 길 위로 옮김 + 병영 집결지)


func _run() -> void:
	await frames(10)
	var camp: Campaign = main.camp
	camp.unlock_all()
	for sd in [["1-2", "normal"], ["2-4", "normal"], ["3-3", "hard"], ["3-3", "hardcore"]]:
		main.start_stage(sd[0], sd[1])
		var g: TDGame = main.game
		g.gold += 4000
		var towers := []
		for ty in ["arrow", "barracks", "arrow", "magic", "cannon"]:
			if g.tower_allowed(ty):
				var t := build_best(ty)
				if t != null:
					towers.append(t)
		main.hide_hint()
		g.start_wave()
		await advance(8.0)
		# 고양이: 타워가 있는 칸을 눌러도 옆 길 위로 감
		if not towers.is_empty():
			var t0: TDGame.Tower = towers[0]
			g.move_cat(t0.x, t0.y)
		await advance(3.0)
		# 병영을 골라 집결지를 풀밭 쪽으로 눌러도 길 위로
		var bk: TDGame.Tower = null
		for t in towers:
			if t.type == "barracks":
				bk = t
		if bk != null:
			g.set_rally(bk.uid, bk.x + 1.2, bk.y + 0.8)
			await advance(2.0)
			main.select({"kind": "tower", "uid": bk.uid})
		main.update_hud()
		await shot("place_%s_%s" % [sd[0], sd[1]])
	quit()
