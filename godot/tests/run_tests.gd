extends SceneTree
## 자동 테스트 (화면 없이): 게임 규칙 + 보스전 + 에셋 목록 + 빌드 구분
## 실행: godot --headless --path godot -s res://tests/run_tests.gd
## HTML 프로토타입의 tests/run.js 를 그대로 옮기고, Godot 전용 검사를 더했다.

const GameDataScript := preload("res://scripts/autoload/game_data.gd")

var DATA: Dictionary
var pass_n := 0
var fail_n := 0


func _init() -> void:
	DATA = GameDataScript.load_json("res://data/balance.json")
	campaign()
	endless_mode()
	basic()
	barracks()
	placement_rules()
	blocking()
	traps()
	trap_specials()
	support()
	support_specials()
	duel_intro()
	duel_basic()
	duel_dodge()
	duel_patterns()
	duel_hero_skills()
	duel_towers_and_end()
	duel_auto_hero()
	duel_finish()
	duel_random()
	battle_cards()
	shop_items()
	expedition()
	stat_editor()
	wave_editor()
	map_editor()
	assets()
	toon_hud()
	build_split()
	print("테스트: %d 통과, %d 실패" % [pass_n, fail_n])
	quit(1 if fail_n > 0 else 0)


func check(name: String, ok: bool, info = null) -> void:
	if ok:
		pass_n += 1
	else:
		fail_n += 1
	print(("  ✓ " if ok else "  ✗ ") + name + ("" if ok or info == null else "  " + str(info)))


func run(g: TDGame, sec: float, each: Callable = Callable()) -> void:
	var i := 0
	while i < sec * 60 and g.result == null:
		if each.is_valid():
			each.call(g, i)
		g.update(1.0 / 60.0)
		i += 1


func game(map_id: String = "plains") -> TDGame:
	return TDGame.new(DATA, map_id)


# ---------------- 스토리 모드 (data/stages.json) ----------------
func campaign() -> void:
	print("스토리 모드")
	var c := Campaign.new(DATA)
	var list := c.stages()
	check("스테이지 30개, 장 3개, 난이도 3개", list.size() == 30 and c.regions().size() == 3 and c.difficulties().size() == 3, [list.size(), c.regions().size()])
	var bad := []
	for s in list:
		var m := c.map_def(s.map)
		if m.id != s.map:
			bad.append(s.id + " 맵 없음")
		for w in s.waves:
			for gr in w.groups:
				if not DATA.enemies.has(gr[0]) or int(gr[1]) < 1:
					bad.append(s.id + " 적 " + str(gr))
		for t in s.towers:
			if not DATA.towers.has(t):
				bad.append(s.id + " 타워 " + t)
	check("모든 스테이지의 맵·적·타워가 실제로 있음", bad.is_empty(), bad)
	var mbad := []
	for m in c.def.maps:
		var g := TDGame.new(DATA, "", m)
		for b in m.blocked:
			if g.is_path(int(b[0]), int(b[1])):
				mbad.append("%s 길 위 막힌 칸 %s" % [m.id, b])
		for pts in m.paths:
			if int(pts[0][0]) != -1 or int(pts[pts.size() - 1][0]) != 16:
				mbad.append(m.id + " 길이 왼쪽에서 오른쪽 성으로 가지 않음")
			for i in range(pts.size() - 1):
				if int(pts[i][0]) != int(pts[i + 1][0]) and int(pts[i][1]) != int(pts[i + 1][1]):
					mbad.append(m.id + " 대각선 길")
		var free := 0
		for x in range(16):
			for y in range(9):
				if g.can_build_at(x, y):
					free += 1
		if free < 30:
			mbad.append("%s 건설 칸 %d" % [m.id, free])
	check("새 맵: 길은 가로세로, 막힌 칸이 길 위에 없고 건설 칸(길 옆 한 줄) 30칸 이상", mbad.is_empty(), mbad)
	# 배우는 순서: 타워는 한 번에 늘기만 하고, 1-1 은 화살만, 마지막 장은 전부
	var grow := true
	for i in range(1, list.size()):
		for t in list[i - 1].towers:
			if not list[i].towers.has(t):
				grow = false
	check("1-1 은 화살 타워만, 타워는 스테이지마다 늘기만 함", list[0].towers == ["arrow"] and grow)
	var last: Dictionary = list[list.size() - 1]
	check("최종 스테이지: 타워 6종·특화·카드·아이템 4종 전부, 보스 3", last.towers.size() == 6 and last.specials and last.cards and (last.items as Array).size() == 4 and _boss_count(last) == 3)
	var r1_items := true
	for s in c.region_stages(0):
		if not (s.items is bool and s.items == false):
			r1_items = false
	check("1장은 골드 아이템 없음 (배우기), 2장부터 하나씩", r1_items and (c.stage("2-1").items as Array).size() == 1)
	# 곡선: 장이 오를수록 생명은 줄고 웨이브는 늘어남
	check("장이 오를수록 생명 20 → 15 → 10, 웨이브 5 → 20", int(list[0].lives) == 20 and int(c.stage("2-1").lives) == 15 and int(last.lives) == 10 and list[0].waves.size() == 5 and last.waves.size() == 20)

	# 스테이지 판 설정
	var g1 := c.make_game("1-1")
	check("1-1: 화살만 지을 수 있음", g1.tower_allowed("arrow") and not g1.tower_allowed("cannon") and g1.build("cannon", 0, 0) == null)
	check("1-1: 시작 골드·생명·웨이브가 스테이지 값", g1.gold == int(list[0].gold) and g1.lives == 20 and g1.total_waves() == 5)
	var t1 := g1.build("arrow", 5, 2)
	g1.gold = 9999
	g1.upgrade(t1.uid)
	g1.upgrade(t1.uid)
	check("특화가 막힌 스테이지는 3단계에서 멈춤", t1.level == 3 and g1.upgrade_info(t1).is_empty())
	var gn := c.make_game("2-1", "normal")
	var gh := c.make_game("2-1", "hard")
	var gx := c.make_game("2-1", "hardcore")
	check("하드: 적 체력 ↑, 골드 ↓ / 하드코어: 생명 절반", gh.hp_mult > gn.hp_mult and gh.gold < gn.gold and gx.lives == int(round(gn.lives * 0.5)), [gn.lives, gx.lives])
	gn.start_wave()
	var e := gn.spawn({"enemy": "grunt", "path": 0})
	check("스테이지 체력 배율이 적 체력에 들어감", is_equal_approx(e.max_hp, 40.0 * gn.hp_mult), [e.max_hp, gn.hp_mult])
	check("스테이지 웨이브를 씀 (balance.json 웨이브와 다름)", gn.waves == c.stage("2-1").waves and gn.total_waves() == c.stage("2-1").waves.size())

	# 열림 규칙과 보상
	check("처음엔 노멀 1-1만 열림", c.is_unlocked("1-1", "normal") and not c.is_unlocked("1-2", "normal") and not c.is_unlocked("1-1", "hard"))
	var lose := c.record("1-1", "normal", {"win": false, "stars": 0})
	check("지면 아무것도 안 열림", lose.crowns == 0 and not c.is_unlocked("1-2", "normal"))
	var win := c.record("1-1", "normal", {"win": true, "stars": 2})
	check("이기면 다음 스테이지·하드 1-1 열림 + 첫 클리어 왕국 골드", win.first_clear and win.crowns > 0 and c.is_unlocked("1-2", "normal") and c.is_unlocked("1-1", "hard") and c.crowns == win.crowns)
	var again := c.record("1-1", "normal", {"win": true, "stars": 3})
	check("다시 깨면 별만 갱신, 골드는 처음 한 번", again.crowns == 0 and c.best_stars("1-1", "normal") == 3)
	check("어려운 난이도·뒤쪽 장일수록 보상이 큼", c.reward_for("1-1", "hard") > c.reward_for("1-1", "normal") and c.reward_for("3-1", "normal") > c.reward_for("1-1", "normal") and c.reward_for("1-1", "hardcore") > c.reward_for("1-1", "hard"))
	check("무한 디펜스는 처음엔 잠김", not c.endless_unlocked("normal"))
	for s in list:
		c.record(s.id, "normal", {"win": true, "stars": 1})
	check("최종 스테이지를 노멀로 깨면 노멀 무한 디펜스만 열림", c.endless_unlocked("normal") and not c.endless_unlocked("hard"))
	var g3 := c.make_game("3-1", "hardcore")
	check("별은 그 판의 시작 생명 기준", g3.start_lives == g3.lives and g3.start_lives == 5)

	# 난이도별 판 크기: 하드·하드코어는 더 큰 판, 더 긴 길 (MapScale)
	var sn := c.board_size("normal")
	var sh := c.board_size("hard")
	var sx := c.board_size("hardcore")
	check("판 크기: 노멀 16×9 < 하드 < 하드코어", sn == Vector2i(16, 9) and sh.x > sn.x and sh.y > sn.y and sx.x > sh.x and sx.y > sh.y, [sn, sh, sx])
	var sbad := []
	for m0 in c.def.maps + DATA.maps:
		var mn := c.map_def(m0.id, "normal")
		var gn0 := TDGame.new(DATA, "", mn)
		for d in ["hard", "hardcore"]:
			var md := c.map_def(m0.id, d)
			var gd := TDGame.new(DATA, "", md)
			var sz := c.board_size(d)
			if gd.cols != sz.x or gd.rows != sz.y:
				sbad.append("%s %s 크기 %dx%d" % [m0.id, d, gd.cols, gd.rows])
			if md.paths.size() != mn.paths.size():
				sbad.append(m0.id + " 길 수가 다름")
			for pi in range(md.paths.size()):
				var pts: Array = md.paths[pi]
				if int(pts[0][0]) != -1 or int(pts[pts.size() - 1][0]) != gd.cols:
					sbad.append("%s %s 길이 왼쪽 밖에서 성 쪽 밖으로 가지 않음" % [m0.id, d])
				for i in range(pts.size() - 1):
					if int(pts[i][0]) != int(pts[i + 1][0]) and int(pts[i][1]) != int(pts[i + 1][1]):
						sbad.append(m0.id + " 대각선 길")
				if gd.paths[pi].total < gn0.paths[pi].total * 1.15:
					sbad.append("%s %s 길이 충분히 길어지지 않음 %.1f → %.1f" % [m0.id, d, gn0.paths[pi].total, gd.paths[pi].total])
			for b in md.blocked:
				if gd.is_path(int(b[0]), int(b[1])) or int(b[0]) >= gd.cols or int(b[1]) >= gd.rows:
					sbad.append("%s %s 막힌 칸이 길 위/판 밖 %s" % [m0.id, d, b])
			if JSON.stringify(md) != JSON.stringify(c.map_def(m0.id, d)):
				sbad.append(m0.id + " 열 때마다 맵이 다름")
	check("큰 판: 모든 맵이 난이도 크기로 늘고, 길은 가로세로로 더 길게, 막힌 칸은 길 밖, 늘 같은 모양", sbad.is_empty(), sbad)
	var gbig := c.make_game("3-3", "hardcore")
	check("하드코어 스테이지 판은 하드코어 크기, 노멀 맵 데이터는 그대로", gbig.cols == sx.x and gbig.rows == sx.y and int(c.map_def("citadel").get("cols", 16)) == 16 and c.make_game("3-3").cols == 16)
	var kh := c.size_hp(c.stage("3-3"), "hard")
	var gh2 := c.make_game("3-3", "hard")
	check("큰 판 체력 보정(sizeHp)이 적 체력 배율에 들어감", is_equal_approx(gh2.hp_mult, float(c.stage("3-3").hp) * 1.25 * kh), [gh2.hp_mult, kh])


func endless_mode() -> void:
	print("무한 디펜스")
	var c := Campaign.new(DATA)
	var g := c.make_endless("citadel", "normal", 5)
	check("무한 디펜스 판: 끝이 없음, 시작 골드·생명", g.is_endless() and g.total_waves() > 100000 and g.gold == int(c.endless_cfg().gold) and g.lives == int(c.endless_cfg().lives))
	var ex := Endless.new(c.endless_cfg(), 5)
	var w1 := ex.wave(1)
	check("같은 시드면 같은 단계", JSON.stringify(w1) == JSON.stringify(Endless.new(c.endless_cfg(), 5).wave(1)))
	var cnt := func(w: Dictionary, boss: bool) -> int:
		var n := 0
		for gr in w.groups:
			if (gr[0] == "boss") == boss:
				n += int(gr[1])
		return n
	check("10단계마다 보스 +1 (10단계 1, 20단계 2), 그 외엔 없음", cnt.call(ex.wave(10), true) == 1 and cnt.call(ex.wave(20), true) == 2 and cnt.call(ex.wave(11), true) == 0)
	check("단계가 오를수록 적이 많아짐", cnt.call(ex.wave(30), false) > cnt.call(ex.wave(5), false) * 2, [cnt.call(ex.wave(5), false), cnt.call(ex.wave(30), false)])
	check("1단계 시작하면 웨이브가 만들어짐", g.start_wave() and g.wave_index == 1 and g.waves.size() == 1 and g.spawn_queue.size() > 0)
	var g2 := c.make_endless("citadel", "normal", 5)
	g2.start_wave()
	g2.spawn_queue.clear()
	g2.enemies.clear()
	g2.update(0.05)
	check("단계 사이 준비 시간은 무한 디펜스 값, 일찍 누르면 남은 초 × 5골드", g2.phase == "prep" and is_equal_approx(float(g2.prep_timer), float(c.endless_cfg().prepTime)) and g2.early_bonus() == int(c.endless_cfg().prepTime) * int(c.endless_cfg().earlyGoldPerSec), [g2.prep_timer, g2.early_bonus()])
	var gh := c.make_endless("citadel", "hardcore", 5)
	check("무한 디펜스도 난이도 배율 (하드코어 체력↑ 생명 절반, 큰 판)", gh.hp_mult > g.hp_mult and gh.lives == g.lives / 2 and gh.cols == c.board_size("hardcore").x and g.cols == 16)
	var r1 := c.record_endless("normal", 9)
	var r2 := c.record_endless("normal", 25)
	var r3 := c.record_endless("normal", 22)
	check("10단계를 처음 넘길 때마다 왕국 골드, 최고 기록 유지", r1.crowns == 0 and r2.crowns > 0 and r2.new_best and r3.crowns == 0 and not r3.new_best and int(c.endless_best.normal) == 25, [r1, r2, r3])


func _boss_count(s: Dictionary) -> int:
	var n := 0
	for w in s.waves:
		for gr in w.groups:
			if gr[0] == "boss":
				n += int(gr[1])
	return n


func near(a: float, b: float, eps: float = 1e-6) -> bool:
	return absf(a - b) < eps


# ---------------------------------------------------------------
func basic() -> void:
	print("[기본 규칙]")
	var g := game()
	check("시작 골드", g.gold == int(DATA.economy.startGold))
	var t := g.build("arrow", 4, 3)
	check("타워 건설", t != null and g.gold == int(DATA.economy.startGold) - 70)
	check("길 위에는 못 지음", g.build("arrow", 0, 1) == null)
	g.gold += 9999
	g.upgrade(t.uid)
	g.upgrade(t.uid)
	check("3단계까지 업그레이드", t.level == 3)
	check("3단계에서 특화 선택지", g.upgrade_info(t).kind == "special")
	g.specialize(t.uid, "ranger")
	check("특화 전직", t.special == "ranger")
	var b := g.build("barracks", 4, 5)
	check("병영 병사 생성", b.units.size() == int(DATA.towers.barracks.levels[0].count))
	g.start_wave()
	run(g, 60)
	check("웨이브 진행", g.wave_index >= 1 and g.result == null)


## 배치 규칙: 영웅·병사는 길 위에만, 타워는 길 옆 한 줄에만, 입구 포털 둘레엔 못 지음 (모든 맵 × 난이도 판 크기)
func placement_rules() -> void:
	print("[배치 규칙 (길 위에만 서기 · 길 옆 한 줄 건설 · 포털 둘레 금지)]")
	var g := game()
	g.gold += 99999
	check("길 옆 칸은 지음", g.can_build_at(4, 3))
	check("길에서 두 칸 떨어진 풀밭은 못 지음", not g.can_build_at(5, 3) and not g.can_build_at(10, 4))
	check("입구 포털 바로 옆 칸은 못 지음", not g.can_build_at(0, 0) and not g.can_build_at(1, 2) and not g.can_build_at(0, 2), g.portal_tiles)
	check("포털에서 두 칸 떨어진 길 옆 칸은 지음", g.can_build_at(2, 2))
	check("풀밭을 누르면 고양이는 가장 가까운 길 위로", g.move_cat(5.5, 3.5) and g.is_stand_tile(floori(g.cat.home_x), floori(g.cat.home_y)), [g.cat.home_x, g.cat.home_y])
	var tw := g.build("arrow", 4, 3)
	check("타워 위를 누르면 고양이는 옆 길 위로 (타워 칸에는 서지 않음)", g.move_cat(4.5, 3.5) and floori(g.cat.home_x) == 3 and floori(g.cat.home_y) == 3, [g.cat.home_x, g.cat.home_y])
	check("길 위를 누르면 그 자리 그대로", g.move_cat(7.5, 4.4) and near(g.cat.home_x, 7.5) and near(g.cat.home_y, 4.4))
	check("포털·성 칸에는 서지 않음", g.move_cat(0.5, 1.5) and floori(g.cat.home_x) != 0 and g.move_cat(15.5, 7.5) and floori(g.cat.home_x) != 15, [g.cat.home_x, g.cat.home_y])
	var bk := g.build("barracks", 4, 5)
	var on_path := true
	for u in bk.units:
		if not g.is_stand_tile(floori(u.home_x), floori(u.home_y)):
			on_path = false
	check("병사 자리(대형 포함)도 길 위", on_path)
	check("다른 타워 위를 집결지로 누르면 옆 길 위로", g.set_rally(bk.uid, tw.x, tw.y) and g.is_stand_tile(floori(bk.rally.x), floori(bk.rally.y)), bk.rally)

	var c := Campaign.new(DATA)
	var bad := []
	var ids := []
	for m in c.def.maps:
		ids.append(m.id)
	for m in DATA.maps:
		ids.append(m.id)
	for id in ids:
		for d in c.difficulties():
			var gm := TDGame.new(DATA, "", c.map_def(id, d.id))
			var tag := "%s %s" % [id, d.id]
			var nb := 0
			for x in gm.cols:
				for y in gm.rows:
					if not gm.is_build_tile(x, y):
						continue
					nb += 1
					var t := Vector2i(x, y)
					var near_path := false
					for dx in [-1, 0, 1]:
						for dy in [-1, 0, 1]:
							if gm.is_path(x + dx, y + dy):
								near_path = true
					if not near_path or gm.is_path(x, y) or gm.is_blocked(x, y):
						bad.append("%s 길 옆이 아닌 건설 칸 %s" % [tag, t])
					for p in gm.portal_tiles:
						if absi(p.x - x) <= 1 and absi(p.y - y) <= 1:
							bad.append("%s 포털 옆 건설 칸 %s" % [tag, t])
			if nb < 30:
				bad.append("%s 건설 칸 %d" % [tag, nb])
			if not gm.is_stand_tile(floori(gm.cat.home_x), floori(gm.cat.home_y)):
				bad.append(tag + " 고양이 시작이 길 밖")
			gm.gold = 999999
			for x in gm.cols:
				for y in gm.rows:
					if gm.can_build_at(x, y):
						var bt := gm.build("barracks", x, y)
						if bt != null:
							for u in bt.units:
								if not gm.is_stand_tile(floori(u.home_x), floori(u.home_y)):
									bad.append("%s 병사 자리가 길 밖 (%d,%d)" % [tag, x, y])
									break
							gm.sell(bt.uid)
	check("모든 맵 × 노멀·하드·하드코어: 건설은 길 옆 한 줄만, 포털 옆 금지, 고양이·병사는 길 위", bad.is_empty(), bad.slice(0, 8))


func barracks() -> void:
	print("[병영 · 집결지 · 1:1 막기]")
	var g := game()
	g.gold += 99999
	var b := g.build("barracks", 4, 3)
	var counts := [b.units.size()]
	g.upgrade(b.uid)
	counts.append(b.units.size())
	g.upgrade(b.uid)
	counts.append(b.units.size())
	check("병영 병사 수 = 단계 + 1 (2·3·4명)", counts == [2, 3, 4], counts)
	g.specialize(b.uid, "paladins")
	check("특화 병영도 4명", b.units.size() == 4)
	var caps_ok := true
	for k in DATA.units:
		if int(DATA.units[k].cap) != (2 if k == "paladin" or k == "cat" else 1):
			caps_ok = false
	check("성기사·영웅 고양이만 적 2명, 나머지는 1명만 막음", caps_ok)
	check("병영 사거리 밖은 집결지로 못 고름", not g.set_rally(b.uid, 12.5, 7.5))
	check("길이 아닌 풀밭을 누르면 가장 가까운 길 위로 집결", g.set_rally(b.uid, 5.5, 3.5) and g.is_stand_tile(floori(b.rally.x), floori(b.rally.y)) \
		and TDGame.dist(b.x, b.y, b.rally.x, b.rally.y) <= float(DATA.towers.barracks.rallyRange), b.rally)
	var rx := 3.5
	var ry := 1.5
	var moved: bool = g.set_rally(b.uid, rx, ry) and b.rally.x == rx
	for u in b.units:
		if not (u.moving and absf(u.home_x - rx) < 0.4):
			moved = false
	check("집결지 옮기기", moved)
	run(g, 3)
	var arrived := true
	for u in b.units:
		if not (TDGame.dist(u.x, u.y, u.home_x, u.home_y) < 0.2 and not u.moving):
			arrived = false
	check("병사들이 새 집결지에 도착", arrived)
	var u: TDGame.Unit = b.units[0]
	g.kill_unit(u, false)
	u.respawn_at = g.time
	g.update(1.0 / 60.0)
	var e := g.spawn({"enemy": "grunt", "path": 0})
	e.x = (u.x + u.home_x) / 2
	e.y = (u.y + u.home_y) / 2
	e.speed = 0
	e.d = 0
	var grabbed_early := false
	var i := 0
	while i < 60 * 3 and u.moving:
		g.update(1.0 / 60.0)
		if u.engaged.size() > 0 and u.moving:
			grabbed_early = true
		i += 1
	check("부활한 병사는 집결지에 먼저 도착", not u.moving and TDGame.dist(u.x, u.y, u.home_x, u.home_y) < 0.2)
	check("가는 길에는 적을 붙잡지 않음", not grabbed_early)


func blocking() -> void:
	var g := game()
	g.gold += 99999
	var b := g.build("barracks", 4, 3)
	g.upgrade(b.uid)
	g.upgrade(b.uid)
	run(g, 3)
	g.start_wave()
	var st := {"over": 0}
	run(g, 40, func(gg: TDGame, _i):
		var by := {}
		for e in gg.enemies:
			if e.blocked_by != null and e.blocked_by.kind != "rock":
				by[e.blocked_by.uid] = by.get(e.blocked_by.uid, 0) + 1
		for u in gg.units:
			if u.kind == "rock":
				continue
			var n := maxi(u.engaged.size(), by.get(u.uid, 0))
			if n > int(u.def.cap):
				st.over += 1
		if gg.wave_index == 1 and gg.time > 25 and b.special == "":
			gg.specialize(b.uid, "paladins"))
	check("웨이브 내내 막는 적 수가 한도를 넘지 않음 (병사 1명, 성기사·고양이 2명)", st.over == 0, st.over)


# ---------------------------------------------------------------
func spawn_at(g: TDGame, type: String, tr: Dictionary) -> TDGame.Enemy:
	var e := g.spawn({"enemy": type, "path": 0})
	var best = null
	var bd := INF
	for s in g.path_samples:
		if s.path != 0:
			continue
		var d := TDGame.dist(s.x, s.y, tr.x, tr.y)
		if d < bd:
			bd = d
			best = s
	e.d = best.d
	var p := e.path.point_at(e.d)
	e.x = p.x
	e.y = p.y
	return e


func trap_tower(special: String) -> Array:
	var g := game()
	g.gold += 99999
	g.cat.x = 0.5
	g.cat.home_x = 0.5
	g.cat.y = 8.5
	g.cat.home_y = 8.5
	var t := g.build("trap", 4, 3)
	if special != "":
		g.upgrade(t.uid)
		g.upgrade(t.uid)
		g.specialize(t.uid, special)
	g.update(1.0 / 60.0)
	return [g, t]


func traps() -> void:
	print("[함정 타워 · 지원 타워]")
	var r := trap_tower("")
	var g: TDGame = r[0]
	var t: TDGame.Tower = r[1]
	check("함정 타워 건설 (90G)", t != null and int(DATA.towers.trap.levels[0].cost) == 90)
	var ok := t.traps.size() == 2
	for tr in t.traps:
		if not (g.is_path(floori(tr.x), floori(tr.y)) and TDGame.dist(t.x, t.y, tr.x, tr.y) <= 2.5):
			ok = false
	check("사거리 안 길 위에 덫 2개", ok, t.traps)
	var e := spawn_at(g, "grunt", t.traps[0])
	var hp := e.hp
	g.update(1.0 / 60.0)
	check("덫을 밟으면 피해 + 멈춤", e.hp < hp and e.stun_until > g.time)
	check("밟은 덫은 다시 장전될 때까지 쉼", t.traps[0].ready_at > g.time)
	var f := spawn_at(g, "flyer", t.traps[1])
	var fh := f.hp
	g.update(1.0 / 60.0)
	check("공중 적은 덫을 밟지 않음", f.hp == fh)
	g.upgrade(t.uid)
	g.upgrade(t.uid)
	g.update(1.0 / 60.0)
	check("3단계 덫 4개", t.traps.size() == 4)
	check("특화 5종", DATA.towers.trap.specials.size() == 5 and g.upgrade_info(t).options.size() == 5)


func trap_specials() -> void:
	var r := trap_tower("spike")
	var g: TDGame = r[0]
	var t: TDGame.Tower = r[1]
	var a := spawn_at(g, "armored", t.traps[0])
	var b := spawn_at(g, "armored", t.traps[0])
	g.update(1.0 / 60.0)
	check("가시 덫: 여러 마리를 한 번에 + 방어력 감소", a.hp < a.max_hp and b.hp < b.max_hp and g.eff_armor(a) < a.armor)
	t.ability_cd = 0
	g.update(1.0 / 60.0)
	check("가시 밭: 길 위에 가시 지역", g.zones.filter(func(z): return z.kind == "spike").size() == 3)

	r = trap_tower("sticky")
	g = r[0]
	t = r[1]
	var e := spawn_at(g, "runner", t.traps[0])
	g.update(1.0 / 60.0)
	check("끈끈이 덫: 이동 -60%", near(e.slow_amt, 0.6) and e.slow_until > g.time)
	var m := spawn_at(g, "grunt", t.traps[1])
	g.update(1.0 / 60.0)
	check("끈끈이 덫: 생쥐는 제자리", m.stun_until - g.time > 1)

	r = trap_tower("net")
	g = r[0]
	t = r[1]
	var f := spawn_at(g, "flyer", t.traps[0])
	g.update(1.0 / 60.0)
	check("그물 덫: 공중 적이 땅으로 떨어짐", not f.flying and f.grounded_until > g.time)
	t.traps = []
	t.ability_cd = 999
	run(g, 3.5)
	check("그물에서 풀리면 다시 날아오름", f.dead or f.flying)

	r = trap_tower("firework")
	g = r[0]
	t = r[1]
	var s1 := spawn_at(g, "swarm", t.traps[0])
	var d0 := s1.d
	g.update(1.0 / 60.0)
	check("폭죽 덫: 터지며 피해 + 작은 적을 뒤로", s1.dead or s1.d < d0)

	r = trap_tower("cheese")
	g = r[0]
	t = r[1]
	var rat := spawn_at(g, "grunt", t.traps[0])
	var run1 := spawn_at(g, "runner", t.traps[1])
	g.update(1.0 / 60.0)
	check("치즈 미끼 덫: 쥐는 2초간 멈춤", rat.dead or rat.stun_until - g.time > 1.8)
	check("치즈 미끼 덫: 쥐가 아니면 약한 피해만", run1.stun_until <= g.time and run1.max_hp - run1.hp <= 10 + 1e-6)
	var names := []
	for k in ["spike", "sticky", "net", "firework", "cheese"]:
		names.append(DATA.specials[k].ability.name)
	check("함정 ★ 기술 이름은 타워 고유 이름", ",".join(names) == "가시 밭,끈끈이 폭탄,하늘 그물,연쇄 폭죽,치즈 잔치")


func support() -> void:
	var g := game()
	g.gold += 99999
	var arrow := g.build("arrow", 4, 3)
	var base: float = g.tower_stats(arrow).interval
	var sup := g.build("support", 4, 4)
	check("지원 타워 건설 (120G)", sup != null and int(DATA.towers.support.levels[0].cost) == 120)
	check("지원: 주변 타워 공격 속도 +8%", absf(g.tower_stats(arrow).interval - base / 1.08) < 0.002, [base, g.tower_stats(arrow).interval])
	var far := g.build("arrow", 12, 1)
	check("지원: 반경 밖 타워는 그대로", g.tower_stats(far).interval == base)
	var bar := g.build("barracks", 4, 5)
	var u: TDGame.Unit = bar.units[0]
	check("지원: 주변 병사 방어력 +1", g.unit_armor(u) == float(u.def.armor) + 1)
	var sup2 := g.build("support", 4, 2)
	g.upgrade(sup2.uid)
	g.upgrade(sup2.uid)
	check("같은 강화는 가장 센 것 하나만 (+16%)", absf(g.tower_stats(arrow).interval - base / 1.16) < 0.002)
	check("지원 특화 5종", g.upgrade_info(sup2).options.size() == 5)
	g.specialize(sup2.uid, "cheer")
	var dmg0 := float(DATA.towers.arrow.levels[0].damage)
	check("응원단: 주변 타워 피해 +20%", near(g.tower_stats(arrow).damage, dmg0 * 1.2))
	sup2.haste_until = g.time + 5
	check("큰 함성: 공격 속도 2배", absf(g.tower_stats(arrow).interval - base / 1.16 / 2) < 0.002)
	var names := []
	for k in ["cheer", "watch", "clinic", "fish", "starlight"]:
		names.append(DATA.specials[k].ability.name)
	check("지원 ★ 기술 이름은 타워 고유 이름", ",".join(names) == "큰 함성,조명탄,츄르 나눔,대박 한 판,별빛 공명")


func support_specials() -> void:
	var g := game()
	g.gold += 99999
	var sup := g.build("support", 6, 3)
	g.upgrade(sup.uid)
	g.upgrade(sup.uid)
	g.specialize(sup.uid, "fish")
	var gold0 := g.gold
	g.start_wave()
	check("생선 가게: 웨이브 시작 골드 +15", g.gold == gold0 + 15)
	var e := spawn_at(g, "grunt", {"x": 6.5, "y": 3.5})
	var gb := g.gold
	g.damage(e, 9999, "magic")
	var reward := float(DATA.enemies.grunt.reward)
	check("생선 가게: 반경 안 처치 골드 +25%", g.gold - gb == int(roundf(reward * 1.25)), g.gold - gb)
	sup.bless_until = g.time + 10
	var e2 := spawn_at(g, "grunt", {"x": 6.5, "y": 3.5})
	gb = g.gold
	g.damage(e2, 9999, "magic")
	check("대박 한 판: 처치 골드 2배", g.gold - gb == int(roundf(reward * 1.25 * 2)), g.gold - gb)

	var g2 := game()
	g2.gold += 99999
	var cl := g2.build("support", 6, 3)
	g2.upgrade(cl.uid)
	g2.upgrade(cl.uid)
	g2.specialize(cl.uid, "clinic")
	var bar := g2.build("barracks", 6, 4)
	var u: TDGame.Unit = bar.units[0]
	u.x = 5.5
	u.home_x = 5.5
	u.y = 4.5
	u.home_y = 4.5
	u.hp = 10
	g2.update_unit(u, 1)
	check("치료소: 주변 병사 초당 8 회복", u.hp >= 18 - 1e-6, u.hp)
	g2.kill_unit(u, false)
	check("치료소: 병영 부활 시간 -50%", near(u.respawn_at - g2.time, float(DATA.towers.barracks.respawn) * 0.5))

	var g3 := game()
	g3.gold += 99999
	var st := g3.build("support", 6, 4)
	g3.upgrade(st.uid)
	g3.upgrade(st.uid)
	g3.specialize(st.uid, "starlight")
	var m := g3.build("magic", 6, 3)
	g3.upgrade(m.uid)
	g3.upgrade(m.uid)
	g3.specialize(m.uid, "fire")
	g3.build("arrow", 6, 5)
	check("별빛 나눔탑: 타워 수만큼 피해 +5%", near(g3.tower_stats(m).damage, float(DATA.specials.fire.damage) * 1.1), g3.tower_stats(m).damage)
	check("별빛 나눔탑: 마법 타워 ★ 재사용 -25%", g3.tower_stats(m).ability.cooldown == roundf(float(DATA.specials.fire.ability.cooldown) * 0.75))
	check("원본 데이터는 바뀌지 않음", float(DATA.specials.fire.ability.cooldown) == 14)


# ---------------------------------------------------------------
func duel_game(keep_intro: bool = false) -> Dictionary:
	var g := game()
	g.move_cat(7.5, 4.5)
	run(g, 4)
	var boss := g.debug_spawn_boss()
	var started := false
	var i := 0
	while i < 60 * 15 and g.duel == null:
		g.update(1.0 / 60.0)
		i += 1
	for e in g.drain_events():
		if e.type == "duelStart":
			started = true
	if not keep_intro:
		while g.duel != null and g.duel.intro > 0:
			g.update(1.0 / 60.0)
	g.drain_events()
	return {"g": g, "boss": boss, "started": started}


func duel_intro() -> void:
	print("[보스전]")
	var r := duel_game(true)
	var g: TDGame = r.g
	var d := g.duel
	var t0 := g.time
	var intro_on := d.intro > 0
	g.update(1.0 / 60.0)
	check("보스 등장 연출 중에는 세계가 멈춤", intro_on and g.time == t0)
	check("연출 중에는 스킬·평타 불가", not g.duel_skill("spin") and not g.duel_attack())
	while g.duel != null and g.duel.intro > 0:
		g.update(1.0 / 60.0)
	check("연출이 끝나면 보스전 시작", g.duel != null and d.t == 0)


func duel_basic() -> void:
	var r := duel_game()
	var g: TDGame = r.g
	var d := g.duel
	var boss: TDGame.Enemy = r.boss
	check("보스가 고양이와 마주치면 보스전 시작", r.started and d != null)
	check("보스는 고양이에게 붙잡힘", boss.blocked_by == g.cat)
	var t0 := g.time
	var dt0 := d.t
	g.update(1.0 / 60.0)
	check("나머지 세계는 느리게 (slow 배율)", absf((g.time - t0) - float(DATA.duel.slow) / 60.0) < 1e-9 and absf((d.t - dt0) - 1.0 / 60.0) < 1e-9)
	var hp := boss.hp
	check("회전 베기 사용", g.duel_skill("spin") and boss.hp < hp)
	check("쿨타임 중 재사용 불가", not g.duel_skill("spin") and g.duel_skill_state("spin").left > 0)
	g.duel_dir(0, 0)
	d.cds = {}
	var hits := []
	for n in range(3):
		while not g.duel_attack_state().ready:
			g.update(1.0 / 60.0)
		var hb := boss.hp
		g.duel_attack()
		for e in g.drain_events():
			if e.type == "heroAttack":
				hits.append({"combo": e.combo, "hit": e.hit, "dmg": roundf(hb - boss.hp)})
	var combo_ok: bool = hits.size() == 3 and hits[0].combo == 0 and hits[2].combo == 2 and hits.all(func(h): return h.hit) and hits[2].dmg > hits[0].dmg
	check("평타 1타→2타→3타 연속기, 3타가 가장 셈", combo_ok, hits)
	check("평타 연타 간격 (바로 다시 못 누름)", not g.duel_attack())
	for w in range(60):
		g.update(1.0 / 60.0)
	check("한동안 안 누르면 1타부터 다시", g.duel_attack_state().next == 0)
	var x0 := g.cat.x
	g.duel_dir(1, 0)
	run(g, 0.3)
	g.duel_dir(0, 0)
	check("방향 입력으로 고양이 이동", g.cat.x != x0)
	g.duel_dir(-1, 0)
	run(g, 4)
	g.duel_dir(0, 0)
	check("아레나 안으로 제한", TDGame.dist(g.cat.x, g.cat.y, d.arena.x, d.arena.y) <= d.arena.r + 1e-6)


func duel_dodge() -> void:
	var r := duel_game()
	var g: TDGame = r.g
	var d := g.duel
	var c := g.cat
	var st := {"hit": 0}
	c.hp = c.max_hp
	run(g, 3.5, func(gg: TDGame, _i):
		for e in gg.drain_events():
			if e.type == "duelImpact" and e.hit:
				st.hit += 1)
	check("가만히 있으면 몽둥이 휘두르기에 맞음", st.hit >= 1 and c.hp < c.max_hp, st)
	var dodged := false
	var stag := false
	var i := 0
	while i < 60 * 25 and g.duel != null and not stag:
		var a = d.attacks[0] if d.attacks.size() > 0 else null
		if a != null and not a.weak and a.at - d.t < 0.6:
			var o := Vector2(c.x - a.x, c.y - a.y)
			if o.length() < 0.05:
				o = Vector2(-(d.boss.y - c.y), d.boss.x - c.x)
			o = o.normalized()
			g.duel_dir(o.x, o.y)
		else:
			g.duel_dir(0, 0)
		c.hp = c.max_hp
		g.update(1.0 / 60.0)
		for e in g.drain_events():
			if e.type == "duelImpact" and not e.hit and not e.attack.weak:
				dodged = true
				if e.stagger:
					stag = true
		i += 1
	g.duel_dir(0, 0)
	check("예고 원 밖으로 피하면 공격 회피", dodged)
	check("가까이서 피하면 보스 약점 (받는 피해 2배)", stag and g.dmg_mult(r.boss) >= 1.99, [stag, g.dmg_mult(r.boss)])


func duel_patterns() -> void:
	var names := []
	for p in DATA.duel.pattern:
		names.append(p.name)
	check("구르박 패턴 이름이 1편 그대로", ["몽둥이 휘두르기", "대지 강타", "바위 비", "박치기 돌진"].all(func(n): return n in names), names)
	check("보스 이름: 오소리 족장 구르박", DATA.enemies.boss.name == "오소리 족장 구르박")
	var r := duel_game()
	var g: TDGame = r.g
	var st := {"seen": {}, "weak_after": false, "rocks": 0, "line": 0}
	run(g, 16, func(gg: TDGame, _i):
		if gg.duel == null:
			return
		gg.cat.hp = gg.cat.max_hp
		for e in gg.drain_events():
			if e.type == "duelTelegraph":
				st.seen[e.attack.id] = 1
				if e.attack.id == "rockrain":
					st.rocks += 1
				if e.attack.id == "dash":
					st.line += 1
			if e.type == "duelImpact" and e.attack.weak and e.attack.last and gg.duel != null and gg.duel.stagger_until > gg.duel.t:
				st.weak_after = true)
	var seen: Dictionary = st.seen
	check("패턴이 차례로 나옴", seen.has("club") and seen.has("slam") and seen.has("rockrain") and seen.has("dash"), seen)
	check("바위 비는 여러 곳에 떨어짐", st.rocks >= int(DATA.duel.pattern[2].count), st.rocks)
	check("박치기 돌진은 한 줄로 예고", st.line >= 3, st.line)
	check("대지 강타·박치기 돌진 뒤 약점 노출", st.weak_after)
	var r2 := duel_game()
	var g2: TDGame = r2.g
	var boss2: TDGame.Enemy = r2.boss
	var n0 := g2.enemies.size()
	var roar := false
	boss2.hp = boss2.max_hp * 0.49
	g2.update(1.0 / 60.0)
	for e in g2.drain_events():
		if e.type == "duelRoar":
			roar = true
	check("체력 절반 아래에서 분노의 포효 + 부하 소환", roar and g2.enemies.size() == n0 + int(DATA.duel.roar.count) and boss2.rage > 0)
	boss2.hp = boss2.max_hp * 0.1
	var before := boss2.hp
	g2.duel.stagger_until = 0
	var cheese := []
	run(g2, 2, func(gg: TDGame, _i):
		gg.cat.hp = gg.cat.max_hp
		for e in gg.drain_events():
			if e.type == "duelCheese":
				cheese.append(e.phase))
	check("체력이 아주 낮으면 치즈 먹기로 회복", cheese.size() > 0 and cheese[0] == "start" and "eat" in cheese and boss2.hp > before, [cheese, boss2.hp, before])


func duel_hero_skills() -> void:
	var sk: Dictionary = DATA.duel.skills
	check("레온 기술 이름이 1편 그대로", sk.spin.name == "회전 베기" and sk.charge.name == "돌진 베기" and sk.roar.name == "전투의 함성" and sk.dash.name == "방패 돌진")
	var r := duel_game()
	var g: TDGame = r.g
	var c := g.cat
	var b: TDGame.Enemy = r.boss
	var hp := b.hp
	g.duel_dir(0, 0)
	check("돌진 베기 사용", g.duel_skill("charge"))
	run(g, 0.4)
	check("돌진 베기: 보스에게 피해", b.hp < hp)
	c.hp = c.max_hp * 0.5
	check("전투의 함성: 체력 회복", g.duel_skill("roar") and c.hp > c.max_hp * 0.5)
	check("전투의 함성: 공격 +30%", absf(g.hero_atk_mult() - 1.3) < 1e-9)
	var r2 := duel_game()
	var g2: TDGame = r2.g
	var d2 := g2.duel
	var c2 := g2.cat
	var base := 0.0
	var guarded := 0.0
	var j := 0
	while j < 60 * 4 and base == 0:
		var h0 := c2.hp
		g2.update(1.0 / 60.0)
		if c2.hp < h0:
			base = h0 - c2.hp
		j += 1
	c2.hp = c2.max_hp
	var i := 0
	while i < 60 * 6 and g2.duel != null and guarded == 0:
		var a = d2.attacks[0] if d2.attacks.size() > 0 else null
		if a != null and a.at - d2.t < 0.05 and g2.duel_skill_state("dash").ready:
			g2.duel_dir(0, 0)
			g2.duel_skill("dash")
		var hp0 := c2.hp
		g2.update(1.0 / 60.0)
		if c2.hp < hp0 and d2.guard_until > d2.t:
			guarded = hp0 - c2.hp
		i += 1
	check("방패 돌진 중 받는 피해 80% 감소", base > 0 and guarded > 0 and guarded < base * 0.5, [base, guarded])


func duel_towers_and_end() -> void:
	var r := duel_game()
	var g: TDGame = r.g
	var d := g.duel
	g.gold += 9999
	var t := g.build("magic", 8, 4)
	if t == null:
		t = g.build("magic", 8, 5)
	g.upgrade(t.uid)
	g.upgrade(t.uid)
	g.specialize(t.uid, "fire")
	t.ability_cd = 0
	g.update(1.0 / 60.0)
	check("보스 근처 타워는 능력을 아껴 둠", t.ability_cd <= 0)
	var list := g.duel_towers()
	check("보스전 타워 능력 목록", list.size() == 1 and list[0].ready and list[0].name == "메테오", list)
	check("타워 능력 직접 발동", g.duel_tower_skill(t.uid) and t.ability_cd > 0 and d.stats.tower_skills == 1)
	t.ability_cd = 0
	g.duel_opts.auto_towers = true
	g.update(1.0 / 60.0)
	check("타워 능력 자동 설정: 준비되면 보스에게 자동 발동", t.ability_cd > 0 and d.stats.tower_skills == 2)
	g.duel_opts.auto_towers = false
	d.t = d.duration
	g.update(1.0 / 60.0)
	var ev := g.drain_events().filter(func(e): return e.type == "duelEnd")
	check("시간이 끝나면 보스전 종료", g.duel == null and ev.size() == 1 and ev[0].reason == "timeout")
	check("보스가 다시 길을 따라감", r.boss.blocked_by != g.cat)
	g.update(1.0 / 60.0)
	check("바로 다시 시작되지 않음 (재시작 대기)", g.duel == null)


func duel_auto_hero() -> void:
	var r := duel_game()
	var g: TDGame = r.g
	g.duel_opts.auto_hero = true
	var st := {"n": 0}
	run(g, 2, func(gg: TDGame, _i):
		for e in gg.drain_events():
			if e.type == "heroAttack":
				st.n += 1)
	check("고양이 자동 평타 설정", st.n >= 3, st.n)
	var r0 := duel_game()
	var g0: TDGame = r0.g
	var st0 := {"n": 0}
	run(g0, 2, func(gg: TDGame, _i):
		for e in gg.drain_events():
			if e.type == "heroAttack":
				st0.n += 1)
	check("자동 평타 끄면 누를 때만 공격", st0.n == 0, st0.n)


func duel_finish() -> void:
	var r := duel_game()
	var g: TDGame = r.g
	r.boss.hp = 1
	g.duel_skill("spin")
	g.update(1.0 / 60.0)
	var ev := g.drain_events().filter(func(e): return e.type == "duelEnd")
	check("보스를 쓰러뜨리면 승리로 종료", g.duel == null and ev.size() == 1 and ev[0].reason == "win")
	var r2 := duel_game()
	var g2: TDGame = r2.g
	g2.cat.hp = 1
	run(g2, 4)
	var e2 := g2.drain_events().filter(func(e): return e.type == "duelEnd")
	check("고양이가 쓰러지면 종료", g2.cat.dead and e2.size() == 1 and e2[0].reason == "catDown")


func duel_random() -> void:
	var ok := true
	for n in range(5):
		var r := duel_game()
		var g: TDGame = r.g
		run(g, 40, func(gg: TDGame, i: int):
			if gg.duel == null:
				return
			if i % 20 == 0:
				gg.duel_dir(cos(i), sin(i * 1.3))
			if i % 50 == 0:
				gg.duel_skill(["spin", "dash", "roar", "charge"][i % 4]))
		if g.duel != null:
			ok = false
	check("무작위 조작 5판: 오류 없이 보스전이 끝남", ok)


# ---------------------------------------------------------------
## G1e 카툰 화면: 위 웨이브 배너 내용, 아이콘 칸
func toon_hud() -> void:
	print("[카툰 화면 (웨이브 배너·아이콘)]")
	var g := TDGame.new(DATA, "plains")
	var b := WaveBanner.info(g)
	check("배너: 시작 전 웨이브 0, 준비 표시", b.wave == "0" and b.timer == "준비" and not b.boss, b)
	g.gold += 2000
	g.build("arrow", 3, 2)
	g.start_wave()
	check("배너: 웨이브 시작하면 적 수를 셈", g.wave_total > 0 and g.wave_left() == g.wave_total, [g.wave_total, g.wave_left()])
	b = WaveBanner.info(g)
	check("배너: 웨이브 중 남은 적 막대 가득 + 시간 00:00", b.wave == "1" and is_equal_approx(b.ratio, 1.0) and b.timer == "00:00", b)
	run(g, 30)
	check("배너: 적이 줄면 막대도 줄어듦", g.wave_left() < g.wave_total and WaveBanner.info(g).ratio < 1.0, WaveBanner.info(g))
	var boss := g.debug_spawn_boss()
	b = WaveBanner.info(g)
	check("배너: 보스가 있으면 보스 이름과 체력", b.boss and str(b.bar).begins_with(str(boss.def.name)) and b.ratio > 0.99, b)
	boss.hp = boss.max_hp * 0.5
	check("배너: 보스 체력 반이면 막대 반", is_equal_approx(WaveBanner.info(g).ratio, 0.5))
	var M := GameDataScript.load_json("res://data/assets.json")
	var want := ["ui.coin", "ui.gem", "ui.heart", "ground.meadow"]
	for it in DATA.get("items", {}).get("list", []):
		want.append("item." + str(it.id))
	var icons: Dictionary = M.get("icons", {})
	var missing := want.filter(func(k): return not icons.has(k))
	check("아이콘 칸: 골드·보석·하트·풀밭·상점 아이템", missing.is_empty(), missing)
	var no_file := []
	for k in icons:
		if icons[k] and not ResourceLoader.exists("res://assets/" + str(icons[k])):
			no_file.append(k)
	check("아이콘 파일이 실제로 있음", no_file.is_empty(), no_file)


func assets() -> void:
	print("[에셋 목록 (data/assets.json)]")
	var M := GameDataScript.load_json("res://data/assets.json")
	var ids := {}
	for t in DATA.towers:
		ids["tower." + t] = 1
		ids["tower.%s.2" % t] = 1
		ids["tower.%s.3" % t] = 1
	for s in DATA.specials:
		ids["tower.special." + s] = 1
	for u in DATA.units:
		ids["unit." + u] = 1
	ids["unit.soldier"] = 1
	ids["unit.rock"] = 1
	for e in DATA.enemies:
		ids["enemy." + e] = 1
	for p in ["arrow", "bomb", "orb", "bullet", "fireball", "boulder", "curse"]:
		ids["proj." + p] = 1
	var models: Dictionary = M.get("models", {})
	var unknown := models.keys().filter(func(k): return not ids.has(k))
	var missing := ids.keys().filter(func(k): return not models.has(k))
	check("모델 ID 가 게임 ID 와 일치", unknown.is_empty(), unknown)
	check("모든 게임 ID 에 모델 칸이 있음", missing.is_empty(), missing)
	var bad_fx := []
	for k in M.get("effects", {}):
		var e: Dictionary = M.effects[k]
		if not (e.cols > 0 and e.rows > 0 and e.frames <= e.cols * e.rows and e.fps > 0 and e.size > 0):
			bad_fx.append(k)
	check("이펙트 칸 수·프레임 설정이 올바름", bad_fx.is_empty(), bad_fx)
	check("맵 배경 칸이 모든 맵에 있음", DATA.maps.all(func(m): return M.maps.has(m.id)))
	var files := []
	for k in models:
		if models[k].get("file"):
			files.append(models[k].file)
	for k in M.effects:
		if M.effects[k].get("file"):
			files.append(M.effects[k].file)
	for k in M.maps:
		for f in ["ground", "model", "backdrop"]:
			if M.maps[k].get(f):
				files.append(M.maps[k][f])
	for k in M.icons:
		if M.icons[k]:
			files.append(M.icons[k])
	var base: String = M.basePath
	var absent := files.filter(func(f): return not FileAccess.file_exists(base + f))
	check("목록에 적힌 파일이 모두 있음 (%d개)" % files.size(), absent.is_empty(), absent)
	var big := files.filter(func(f): return f.ends_with(".glb") and FileAccess.file_exists(base + f) and FileAccess.get_file_as_bytes(base + f).size() > 3 * 1024 * 1024)
	check("GLB 하나당 3MB 이하 (모바일 용량)", big.is_empty(), big)


## 웨이브 n 을 막은 상태로 만든다 (적 없음 → 다음 update 에서 웨이브 클리어)
func clear_wave(g: TDGame, n: int) -> void:
	g.wave_index = n
	g.phase = "wave"
	g.spawn_queue = []
	g.enemies = []
	g.update(1.0 / 60.0)


func battle_cards() -> void:
	print("전장 카드")
	var g := game()
	clear_wave(g, 5)
	check("카드를 켜지 않으면 5웨이브 뒤 카드 없음 (기존 규칙 그대로)", g.card_offer.is_empty())
	g = game()
	g.setup_run({"cards_on": true, "seed": 3})
	clear_wave(g, 4)
	check("4웨이브 뒤에는 카드 없음", g.card_offer.is_empty())
	clear_wave(g, 5)
	check("5웨이브를 막으면 카드 3장", g.card_offer.size() == 3, g.card_offer.size())
	var ids := g.card_offer.map(func(c): return c.id)
	check("3장이 서로 다름", ids[0] != ids[1] and ids[1] != ids[2] and ids[0] != ids[2], ids)
	var t0: float = g.prep_timer
	run(g, 3.0)
	check("카드를 고르는 동안 준비 시간이 멈춤", near(g.prep_timer, t0), [g.prep_timer, t0])
	check("카드를 고르기 전에는 웨이브 시작 안 됨", not g.start_wave())
	check("없는 카드는 못 고름", not g.pick_card("nope"))
	var gold0 := g.gold
	g.card_offer = [g.card_def("gold150"), g.card_def("arrow_rate"), g.card_def("trap_plus")]
	check("골드 카드: 즉시 +150", g.pick_card("gold150") and g.gold == gold0 + 150, g.gold - gold0)
	check("한 번 쓰는 카드는 목록에 남지 않음", not g.has_card("gold150"))
	check("고르면 웨이브 시작 가능", g.start_wave())
	clear_wave(g, 10)
	check("10웨이브를 막으면 다시 카드", g.card_offer.size() == 3)
	g.card_offer = []
	clear_wave(g, 15)
	check("마지막 웨이브 뒤에는 카드 대신 결과", g.card_offer.is_empty() and g.result != null)

	# 효과
	g = game()
	g.gold = 9999
	var tw := g.build("arrow", 2, 2) if g.can_build_at(2, 2) else null
	if tw == null:
		for x in g.cols:
			for y in g.rows:
				if tw == null and g.can_build_at(x, y):
					tw = g.build("arrow", x, y)
	var i0: float = TDGame.num(g.tower_stats(tw), "interval")
	g.cards = ["arrow_rate"]
	var i1: float = TDGame.num(g.tower_stats(tw), "interval")
	check("바람 깃 화살: 공격 간격 1/1.15", near(i1, snappedf(i0 / 1.15, 0.001), 0.002), [i0, i1])
	g.cards = ["hero_atk"]
	check("레온의 각오: 보스전 영웅 공격력 +20%", near(g.hero_atk_mult(), 1.2), g.hero_atk_mult())

	var tt := trap_tower("")
	var tg: TDGame = tt[0]
	var trap: TDGame.Tower = tt[1]
	var n0: int = trap.traps.size()
	tg.card_offer = [tg.card_def("trap_plus")]
	tg.pick_card("trap_plus")
	tg.update(1.0 / 60.0)
	check("덫 꾸러미: 덫 수 +1", trap.traps.size() == n0 + 1, [n0, trap.traps.size()])

	var bg := game()
	bg.gold += 99999
	var bk := bg.build("barracks", 4, 3)
	bg.cards = ["rally_guard"]
	var ok_rally := bg.set_rally(bk.uid, bk.rally.x, bk.rally.y)
	var sold: TDGame.Unit = bk.units[0]
	var dealt := bg.hurt_unit(sold, 50.0)
	check("질서 있는 후퇴: 집결지를 옮기면 병사가 피해를 받지 않음", ok_rally and dealt <= 0.0, [ok_rally, dealt])
	bg.time += 1.5
	check("1초 뒤에는 다시 피해를 받음", bg.hurt_unit(sold, 10.0) > 0.0)

	# 지어 둔 타워에 맞는 카드가 더 자주 (같은 씨앗 200번 중 화살 카드 등장 비율)
	var hit_built := 0
	var hit_none := 0
	for k in 200:
		var a := game()
		a.setup_run({"cards_on": true, "seed": k + 1})
		a.gold = 9999
		a.towers.append(tw)  # 화살 타워가 있는 판
		a.offer_cards()
		if a.card_offer.any(func(c): return c.id == "arrow_rate"):
			hit_built += 1
		var b := game()
		b.setup_run({"cards_on": true, "seed": k + 1})
		b.offer_cards()
		if b.card_offer.any(func(c): return c.id == "arrow_rate"):
			hit_none += 1
	check("지은 타워의 카드가 더 자주 나옴", hit_built > hit_none, [hit_built, hit_none])


func _spawn_n(g: TDGame, type: String, n: int, d0: float = 4.0) -> Array:
	var out := []
	for i in n:
		var e := g.spawn({"enemy": type, "path": 0})
		e.d = d0 + i * 0.3
		var p: Dictionary = e.path.point_at(e.d)
		e.x = p.x
		e.y = p.y
		out.append(e)
	return out


func shop_items() -> void:
	print("전투 중 상점 (일회용 아이템)")
	var ids := (DATA.items.list as Array).map(func(it): return it.id)
	check("아이템 4종: 얼음 결정·화염 단지·전투 북·왕국 포격", ids == ["freeze", "firebomb", "drum", "bombard"], ids)
	var g := game()
	g.gold = 5000
	check("준비 시간에는 못 씀", not g.item_state("freeze").ok and g.item_state("freeze").reason == "웨이브 중에만 써요")
	check("준비 시간에 쓰기 거절 (골드 그대로)", not g.use_item("freeze", 3, 3) and g.gold == 5000)
	g.start_wave()
	g.spawn_queue = []
	var es := _spawn_n(g, "armored", 3)
	var fly: TDGame.Enemy = _spawn_n(g, "flyer", 1)[0]
	var e: TDGame.Enemy = es[0]
	var fz: Dictionary = g.item_def("freeze")
	check("얼음 결정 사용", g.use_item("freeze", e.x, e.y))
	check("값만큼 골드 빠짐", g.gold == 5000 - int(fz.cost))
	check("반경 안 적이 얼어붙음", es.all(func(x): return x.frozen_until > g.time and x.stun_until > g.time))
	check("공중 적도 얼림", fly.frozen_until > g.time or TDGame.dist(fly.x, fly.y, e.x, e.y) > float(fz.radius))
	check("쓸 때마다 값이 오름", g.item_cost("freeze") == int(fz.cost) + int(fz.costStep))
	check("재사용 대기 중엔 못 씀", not g.item_state("freeze").ok and g.item_state("freeze").cd > 0)
	var d0 := e.d
	run(g, 1.0)
	check("얼어 있는 동안 안 움직임", absf(e.d - d0) < 0.001)
	run(g, float(fz.cooldown))
	check("재사용 대기가 끝나면 다시 씀", g.item_state("freeze").ok or g.enemies.is_empty(), g.item_state("freeze"))

	# 화염 단지
	g = game()
	g.gold = 5000
	g.start_wave()
	g.spawn_queue = []
	es = _spawn_n(g, "armored", 2)
	e = es[0]
	var hp0 := e.hp
	check("화염 단지 사용", g.use_item("firebomb", e.x, e.y))
	check("즉시 큰 피해 (마법이라 방어 무시)", hp0 - e.hp >= float(g.item_def("firebomb").damage) - 0.01, hp0 - e.hp)
	check("불바다 지역이 생김", g.zones.size() == 1 and g.zones[0].kind == "fire")
	var hp1 := e.hp
	run(g, 0.5)
	check("불바다가 계속 태움", e.hp < hp1 or e.dead)

	# 전투 북
	g = game()
	g.gold = 5000
	var t := g.build("arrow", 4, 3)
	var iv := float(g.tower_stats(t).interval)
	g.start_wave()
	check("전투 북 사용", g.use_item("drum"))
	check("모든 타워 공격 속도 2배", near(float(g.tower_stats(t).interval), iv / 2.0, 0.01), [iv, g.tower_stats(t).interval])
	run(g, float(g.item_def("drum").duration) + 0.2)
	check("시간이 지나면 원래대로", near(float(g.tower_stats(t).interval), iv, 0.01))

	# 왕국 포격
	g = game()
	g.gold = 5000
	g.start_wave()
	g.spawn_queue = []
	check("적이 없으면 포격 안 함 (골드 그대로)", not g.use_item("bombard") and g.gold == 5000)
	es = _spawn_n(g, "armored", 5)
	var boss: TDGame.Enemy = _spawn_n(g, "boss", 1, 1.0)[0]
	boss.duel_ready_at = 9999.0  # 보스전이 열리지 않게
	var bd: Dictionary = g.item_def("bombard")
	check("왕국 포격 사용", g.use_item("bombard"))
	check("예고 동안은 아직 안 맞음", es.all(func(x): return not x.dead))
	var gold_before := g.gold
	var kills := []
	run(g, float(bd.delay) + 0.1, func(gg, _i):
		for ev in gg.events:
			if ev.type == "kill":
				kills.append(ev))
	check("일반 적은 모두 쓰러짐", es.all(func(x): return x.dead))
	check("보스는 체력 일부만 깎임", not boss.dead and near(boss.hp, boss.max_hp * (1.0 - float(bd.bossHpPct)), boss.max_hp * 0.05), [boss.hp, boss.max_hp])
	check("포격으로 쓰러뜨린 적 골드는 절반", kills.size() >= 5 and kills.all(func(k): return k.gold == int(roundf(k.enemy.reward * float(bd.goldMult)))), kills.map(func(k): return k.gold))
	check("처치 골드 배율은 포격 뒤 원래대로", g.kill_gold_mult == 1.0 and g.gold > gold_before)
	g.item_ready["bombard"] = 0.0
	_spawn_n(g, "grunt", 2)
	check("두 번째 포격 (값 오름)", g.use_item("bombard") and g.item_uses.bombard == 2)
	g.item_ready["bombard"] = 0.0
	check("판당 최대 횟수를 넘으면 못 씀", not g.item_state("bombard").ok and g.item_state("bombard").left == 0)

	# 스테이지별 허용 목록 · 보스전 · 골드 부족
	g = game()
	g.start_wave()
	g.items_allowed = ["freeze"]
	check("허용 목록에 없는 아이템은 못 씀", not g.item_allowed("firebomb") and not g.item_state("firebomb").ok and g.item_allowed("freeze"))
	g.items_allowed = null
	g.gold = 10
	check("골드가 부족하면 못 씀", g.item_state("freeze").reason == "골드가 부족해요")
	g.gold = 5000
	g.duel = TDGame.Duel.new()
	check("보스전 중에는 못 씀", not g.item_state("freeze").ok)
	g.duel = null
	g = game()
	g.gold = 5000
	g.start_wave()
	g.use_item("drum")
	check("새 판에서는 값·횟수 초기화", game().item_cost("drum") == int(g.item_def("drum").cost) and g.item_cost("drum") > int(g.item_def("drum").cost))
	check("로그에 쓴 아이템 기록", g.cur_log != null and g.cur_log.items == ["drum"])


func expedition() -> void:
	print("미니 원정 지도")
	var ex := Expedition.new(DATA, 7)
	check("칸 5개", ex.nodes.size() == 5)
	check("첫 칸은 전투", ex.is_battle(ex.current))
	check("처음에는 첫 칸과 갈림길만 보임 (안개)", ex.revealed.size() == 3 and not ex.revealed.has("n4"), ex.revealed.keys())
	check("첫 칸을 깨기 전에는 다음 칸으로 못 감", not ex.enter("n2"))
	var lines := ex.progress_lines()
	check("남은 진행이 3줄 이상", lines.size() >= 3, lines)
	check("보스 성채까지 4칸 (지금 칸 포함)", ex.steps_to_boss() == 4, ex.steps_to_boss())

	var g := TDGame.new(DATA, ex.node(ex.current).map)
	g.setup_run(ex.battle_opts())
	g.cards = ["magic_dmg"]
	g.result = {"win": false, "stars": 0}
	var r := ex.finish_battle(g)
	check("지면 같은 칸 다시 (다음 칸 못 감)", not r.win and not ex.enter("n2"))
	g.result = {"win": true, "stars": 3}
	r = ex.finish_battle(g)
	check("이기면 별 3개 = 별 조각 3개", r.shards == 3 and ex.shards == 3, ex.shards)
	check("전장 카드가 원정 안에서 이어짐", ex.cards.has("magic_dmg"))
	check("깬 뒤 갈 수 있는 칸 2개 (갈림길)", ex.choices().size() == 2, ex.choices())
	check("남은 진행: 다음 칸 이름이 보임", ex.progress_lines().any(func(l): return l.contains("보물 상자")), ex.progress_lines())

	check("정찰대 습격 칸으로", ex.enter("n3"))
	check("갈림길의 다른 칸은 못 감", not ex.enter("n2"))
	var o := ex.battle_opts()
	check("정찰대 습격은 5웨이브", int(o.wave_limit) == 5, o)
	check("이어진 카드가 전투 설정에 들어감", (o.cards as Array).has("magic_dmg"), o.cards)
	var g2 := TDGame.new(DATA, ex.node(ex.current).map)
	g2.setup_run(o)
	check("전투에 웨이브 수 반영", g2.total_waves() == 5)
	g2.result = {"win": true, "stars": 2}
	ex.finish_battle(g2)
	check("정찰대 습격은 별 조각 2배", ex.shards == 3 + 4, ex.shards)

	check("떠돌이 상인 칸으로", ex.enter("n4"))
	check("상인: 시작 골드 +50 사기", ex.buy("gold50") and ex.shards == 5)
	check("상인: 시작 생명 +3 사기", ex.buy("lives3") and ex.shards == 3)
	check("상인 칸은 떠나기 전엔 다음으로 못 감", not ex.enter("n5"))
	check("상인 떠나기", ex.leave_merchant() and ex.enter("n5"))
	var o5 := ex.battle_opts()
	check("산 물건이 다음 전투에 반영", int(o5.gold) == 50 and int(o5.lives) == 3, o5)
	var g5 := TDGame.new(DATA, "canyon")
	var base_gold := g5.gold
	g5.setup_run(o5)
	check("시작 골드·생명 적용", g5.gold == base_gold + 50 and g5.lives == 23, [g5.gold, g5.lives])
	g5.result = {"win": true, "stars": 1}
	ex.finish_battle(g5)
	check("보스 성채를 깨면 원정 완료", ex.finished and ex.won)
	check("완료 뒤 남은 진행도 3줄 이상", ex.progress_lines().size() >= 3, ex.progress_lines())

	var ex2 := Expedition.new(DATA, 1)
	var gg := TDGame.new(DATA, "plains")
	gg.result = {"win": true, "stars": 3}
	ex2.finish_battle(gg)
	ex2.enter("n2")
	check("보물 상자: 유물 고르기", ex2.pick_chest("relic_bell") and ex2.relics.has("relic_bell"))
	check("상자는 한 번만", not ex2.pick_chest("shards"))
	ex2.enter("n4")
	ex2.leave_merchant()
	ex2.enter("n5")
	check("유물: 시작 골드 +60", int(ex2.battle_opts().gold) == 60, ex2.battle_opts())


func stat_editor() -> void:
	print("수치 편집기 (개발자 판)")
	var SD = load("res://dev/stat_data.gd")
	var text := FileAccess.get_file_as_string("res://data/balance.json")
	var d: Dictionary = JSON.parse_string(text)
	check("저장 모양이 원래 파일과 글자 하나까지 같음 (안 바꾸면 변경 없음)", SD.to_json_text(d) == text)
	var groups := []
	for g in SD.GROUPS:
		if SD.items(d, g[0]).size() > 0:
			groups.append(g[0])
	check("그룹 8개 모두 항목이 있음 (상점 아이템 포함)", groups.size() == 8, groups)
	var itf: Array = SD.fields(d, "items", "list/1")
	check("상점 아이템: 값·쓸 때마다 값 증가·재사용이 보임", itf.any(func(x): return x.label == "비용") and itf.any(func(x): return x.label == "쓸 때마다 값 증가") and itf.any(func(x): return x.label == "재사용(초)"), itf.map(func(x): return x.label))
	var f: Array = SD.fields(d, "towers", "arrow")
	var labels := f.map(func(x): return x.label)
	check("화살 타워: 단계별 피해·간격·사거리·비용이 보임", labels.has("1단계 · 피해") and labels.has("3단계 · 공격 간격(초)") and labels.has("2단계 · 비용"), labels)
	var econ: Array = SD.fields(d, "economy", "")
	check("경제: 시작 골드가 보임", econ.any(func(x): return x.label == "시작 골드" and x.value == 220.0))
	check("값 바꾸기", SD.set_at(d, "economy/startGold", 300.0) and d.economy.startGold == 300.0)
	check("음수는 거절", not SD.set_at(d, "economy/startGold", -5.0) and d.economy.startGold == 300.0)
	check("공격 간격 0은 거절", not SD.set_at(d, "towers/arrow/levels/0/interval", 0.0))
	check("숫자가 아닌 칸(이름)은 못 바꿈", not SD.set_at(d, "towers/arrow/name", 3.0))
	check("없는 칸은 못 바꿈", not SD.set_at(d, "towers/nope/cost", 3.0))
	var orig: Dictionary = JSON.parse_string(text)
	check("바뀐 칸 수 = 1", SD.diff(orig, d).size() == 1, SD.diff(orig, d))
	var out: String = SD.to_json_text(d)
	check("저장 글자에서 바뀐 줄은 시작 골드 한 줄뿐", _diff_lines(text, out) == ["  \"startGold\": 300,"], _diff_lines(text, out))
	var tgt := "user://dev/test_balance.json"
	SD.save(orig, tgt)
	var r: Dictionary = SD.save(d, tgt)
	check("저장 성공 + 기존 파일 백업", r.ok and r.backup != "" and FileAccess.file_exists(r.backup), r)
	check("백업에는 예전 값", FileAccess.get_file_as_string(r.backup) == text)
	check("저장한 파일을 다시 읽으면 바꾼 값", GameDataScript.load_json(tgt).economy.startGold == 300.0)
	check("편집기 실행 중이 아니면 개발자 판 파일에 저장 (게임 파일은 안 건드림)", SD.save_target() == "user://dev/balance.json" or OS.has_feature("editor"))
	DirAccess.remove_absolute(tgt)
	DirAccess.remove_absolute(r.backup)


func wave_editor() -> void:
	print("웨이브 편집기 (개발자 판)")
	var WD = load("res://dev/wave_data.gd")
	var SD = load("res://dev/stat_data.gd")
	var d: Dictionary = GameDataScript.load_json("res://data/balance.json")
	var w1: Dictionary = d.waves[0]
	check("웨이브 1: 생쥐 8마리, 길이 7초", WD.count(w1) == 8 and is_equal_approx(WD.length(w1), 7.0), [WD.count(w1), WD.length(w1)])
	check("체력 합 = 생쥐 체력 × 8", is_equal_approx(WD.total_hp(d, 1), float(d.enemies.grunt.hp) * 8))
	check("마리 수 바꾸기", WD.set_field(w1, 0, "count", 10) and int(w1.groups[0][1]) == 10)
	check("마리 0은 거절", not WD.set_field(w1, 0, "count", 0))
	check("간격 0은 거절", not WD.set_field(w1, 0, "gap", 0.0))
	check("시작 음수는 거절", not WD.set_field(w1, 0, "start", -1.0))
	check("적 종류 바꾸기", WD.set_field(w1, 0, "enemy", "runner") and w1.groups[0][0] == "runner")
	WD.add_group(w1, "flyer")
	check("무리 추가: 앞 무리가 끝난 뒤에 시작", w1.groups.size() == 2 and float(w1.groups[1][3]) > WD.group_end(w1.groups[0]), w1.groups)
	check("무리 삭제", WD.remove_group(w1, 1) and w1.groups.size() == 1)
	check("마지막 무리는 못 지움", not WD.remove_group(w1, 0))
	var n0: int = d.waves.size()
	var at: int = WD.add_wave(d, 3)
	check("웨이브 추가 (3 뒤에 3을 복사)", d.waves.size() == n0 + 1 and at == 4 and JSON.stringify(d.waves[3]) == JSON.stringify(d.waves[2]))
	check("웨이브 삭제", WD.remove_wave(d, 4) and d.waves.size() == n0)
	check("문제 없음", WD.problems(d).is_empty(), WD.problems(d))
	d.waves[2].groups[0][0] = "dragon"
	check("없는 적은 문제로 잡힘", WD.problems(d).size() == 1)
	d.waves[2].groups[0][0] = "grunt"

	# 편집한 웨이브가 실제 게임에 그대로 나오는지
	var g := TDGame.new(d, "plains")
	g.start_wave()
	run(g, 3.0)
	var kinds := {}
	for e in g.enemies:
		kinds[e.type] = true
	check("편집한 웨이브 1이 게임에서 너구리 도둑으로 나옴", kinds.has("runner") and not kinds.has("grunt"), kinds.keys())
	var text: String = SD.to_json_text(d)
	var back: Dictionary = JSON.parse_string(text)
	check("저장 뒤 다시 읽어도 같은 웨이브", SD.diff(back.waves[0], d.waves[0]).is_empty() and back.waves[0].groups.size() == d.waves[0].groups.size())


func map_editor() -> void:
	print("맵 편집기 (개발자 판)")
	var MD = load("res://dev/map_data.gd")
	var d: Dictionary = GameDataScript.load_json("res://data/balance.json")
	var cols := int(d.grid.cols)
	var rows := int(d.grid.rows)
	var probs := []
	for m in d.maps:
		probs.append_array(MD.problems(m, cols, rows))
	check("지금 맵 2개는 문제 없음", probs.is_empty(), probs)
	var m: Dictionary = MD.new_map(d)
	check("새 맵: 겹치지 않는 id", m.id != "plains" and m.id != "canyon" and d.maps.size() == 3)
	check("새 맵은 길이 없어서 문제", MD.problems(m, cols, rows).size() > 0)
	var p := []
	m.paths.append(p)
	check("입구는 가장자리 칸에서만", not MD.extend_path(p, Vector2i(5, 5), cols, rows) and p.is_empty())
	check("왼쪽 가장자리에서 시작 → 보드 밖 입구 점 자동", MD.extend_path(p, Vector2i(0, 2), cols, rows) and p[0] == [-1, 2] and p[1] == [0, 2], p)
	MD.extend_path(p, Vector2i(6, 2), cols, rows)
	check("같은 줄은 곧게 이어지고 가운데 점은 합쳐짐", p.size() == 2 and p[1] == [6, 2], p)
	MD.extend_path(p, Vector2i(10, 6), cols, rows)
	check("다른 줄은 가로 먼저 꺾어 이음 (같은 줄 점은 합쳐짐)", p.size() == 3 and p[1] == [10, 2] and p[2] == [10, 6], p)
	MD.extend_path(p, Vector2i(15, 6), cols, rows)
	check("아직 안 끝난 길은 문제", not MD.is_finished(p, cols, rows))
	check("오른쪽 가장자리에서 길 끝내기 → 보드 밖으로", MD.finish_path(p, cols, rows) and p[p.size() - 1] == [16, 6], p)
	check("끝난 길", MD.is_finished(p, cols, rows))
	check("길 위는 막을 수 없음", not MD.toggle_blocked(m, Vector2i(3, 2), cols, rows))
	check("길 아닌 칸 막기·풀기", MD.toggle_blocked(m, Vector2i(3, 5), cols, rows) and MD.is_blocked(m, Vector2i(3, 5)) and MD.toggle_blocked(m, Vector2i(3, 5), cols, rows) and not MD.is_blocked(m, Vector2i(3, 5)))
	check("새 맵 문제 없음", MD.problems(m, cols, rows).is_empty(), MD.problems(m, cols, rows))
	var tiles: Array = MD.path_tiles(p, cols, rows)
	check("길 칸 수 = 11 + 4 + 5 = 20", tiles.size() == 20, tiles.size())
	check("지을 칸 = 길 옆 한 줄 − 입구 둘레 = 36", MD.build_count(m, cols, rows) == 36, MD.build_count(m, cols, rows))

	# 편집한 맵으로 실제 게임이 돌아가는지
	var g := TDGame.new(d, m.id)
	check("새 맵으로 게임 시작", g.map.id == m.id and g.paths.size() == 1)
	check("길 위에는 못 짓고 옆에는 지음", not g.can_build_at(3, 2) and g.can_build_at(3, 3))
	g.cat.x = 5.5
	g.cat.y = 8.5
	g.cat.home_x = 5.5
	g.cat.home_y = 8.5
	g.start_wave()
	run(g, 60.0)
	check("적이 새 길을 따라 성까지 감 (아무것도 안 지으면 생명이 줄어듦)", g.lives < int(d.economy.lives), g.lives)
	MD.undo_point(p)
	check("한 점 취소하면 다시 안 끝난 길", not MD.is_finished(p, cols, rows))


func _diff_lines(a: String, b: String) -> Array:
	var la := a.split("\n")
	var lb := b.split("\n")
	var out := []
	for i in mini(la.size(), lb.size()):
		if la[i] != lb[i]:
			out.append(lb[i])
	return out


func build_split() -> void:
	print("[개발자 판 / 정식 판 구분]")
	var cfg := ConfigFile.new()
	var err := cfg.load("res://export_presets.cfg")
	check("내보내기 설정 파일이 있음", err == OK)
	if err != OK:
		return
	var release := []
	var dev := []
	for sec in cfg.get_sections():
		if not sec.ends_with("options") and cfg.has_section_key(sec, "name"):
			var feats: String = cfg.get_value(sec, "custom_features", "")
			var excl: String = cfg.get_value(sec, "exclude_filter", "")
			var item := {"name": cfg.get_value(sec, "name"), "dev": "dev" in feats.split(","), "excl": excl}
			if item.dev:
				dev.append(item)
			else:
				release.append(item)
	check("정식 판 설정이 PC·안드로이드 모두 있음", release.size() >= 2, release)
	check("개발자 판 설정이 PC·안드로이드 모두 있음", dev.size() >= 2, dev)
	check("정식 판은 개발 도구 폴더(res://dev/)를 뺌", release.all(func(r): return "dev/*" in r.excl), release)
	check("개발자 판은 개발 도구를 포함", dev.all(func(r): return not ("dev/*" in r.excl)), dev)
	check("개발 도구 코드가 dev 폴더에만 있음 (게임 코드가 직접 부르지 않음)", _no_static_dev_refs(), "scripts 폴더에서 res://dev/ 를 preload 하는 곳이 있음")


## 게임 코드(scripts/, scenes/)가 res://dev/ 를 preload 하면 정식 판에서 깨지므로 금지. (Build.DEV_TOOLS 를 load 로만 연다)
func _no_static_dev_refs() -> bool:
	for dir in ["res://scripts/", "res://scenes/"]:
		for f in _files(dir):
			var text := FileAccess.get_file_as_string(f)
			if text.contains("preload(\"res://dev/") or text.contains("ext_resource") and text.contains("res://dev/"):
				return false
	return true


func _files(dir: String) -> Array:
	var out := []
	var da := DirAccess.open(dir)
	if da == null:
		return out
	for f in da.get_files():
		out.append(dir + f)
	for sub in da.get_directories():
		out.append_array(_files(dir + sub + "/"))
	return out
