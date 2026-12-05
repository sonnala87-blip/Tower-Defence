extends SceneTree
## 캠페인 밸런스 봇: godot --headless --path . -s res://tools/stage_bot.gd -- [옵션]
##   --stages 1-1,1-2   (기본: 전부)
##   --tiers 1,2,3      봇 실력 (기본: 전부)
##        1 초보: 화살 타워만 짓고 올림. 특화·카드·영웅·아이템 안 씀
##        2 기본: 여러 타워를 빌드 오더대로 + 특화. 카드·영웅 조작·아이템 안 씀
##        3 숙련: 2 + 전장 카드(가장 많이 지은 타워에 맞는 카드) + 보스전 영웅 자동 조작·타워 능력
##                + 골드 아이템(있으면. 아이템을 쓴 판과 안 쓴 판 중 나은 쪽: 잘하는 사람은 헛돈을 안 쓰므로)
##   --diff normal|hard|hardcore
##   --hp 1.4           스테이지 체력 배율 덮어쓰기 (곡선 맞추기용)
##   --json             한 줄 JSON 으로 출력
##   --small            난이도와 상관없이 노멀 크기(16×9) 판에서 (큰 판 보정 sizeHp 맞추기용: tools/calibrate_sizes.py)
##   --no-items         숙련 봇도 골드 아이템을 안 씀 (아이템이 꼭 필요한지 확인용)
##   --endless citadel  무한 디펜스 (맵 id). 결과는 버틴 단계. --wait 이면 다음 단계를 일찍 안 누름
## 각 실력마다 빌드 오더 여러 개를 해 보고 가장 잘한 판을 고른다 (사람은 맵을 보고 고르므로).
## 봇은 고양이를 성 앞에 세워 두기만 하므로, 사람이 고양이를 잘 옮기면 봇보다 쉬워야 정상이다.

const GameDataScript := preload("res://scripts/autoload/game_data.gd")

# 타워 종류 순서와 3단계 뒤 특화. 막힌 타워는 건너뛴다
const PROFILES := {
	"화살·병영": {"types": ["arrow", "barracks", "arrow", "cannon", "magic", "magic", "arrow", "cannon", "barracks", "magic"],
		"special": {"arrow": "ranger", "barracks": "paladins", "cannon": "mortar", "magic": "fire", "trap": "spike", "support": "cheer"}},
	"마법 원소": {"types": ["arrow", "barracks", "magic", "magic", "cannon", "arrow", "magic", "barracks", "magic", "cannon"],
		"special": {"arrow": "ranger", "barracks": "berserkers", "cannon": "shock", "magic": "dark", "trap": "net", "support": "cheer"}},
	"화살 위주": {"types": ["arrow", "arrow", "barracks", "arrow", "magic", "arrow", "cannon", "arrow", "magic", "support"],
		"special": {"arrow": "ranger", "barracks": "paladins", "cannon": "mortar", "magic": "fire", "trap": "spike", "support": "cheer"}},
	"함정·지원": {"types": ["arrow", "trap", "barracks", "support", "magic", "cannon", "trap", "magic", "arrow", "support"],
		"special": {"arrow": "ranger", "barracks": "paladins", "cannon": "mortar", "magic": "fire", "trap": "spike", "support": "cheer"}},
}
const NOVICE := {"types": ["arrow"], "special": {}}

var DATA: Dictionary
var camp: Campaign
var endless_map := ""
var wait := false
var no_items := false
var small := false


func _init() -> void:
	DATA = GameDataScript.load_json("res://data/balance.json")
	camp = Campaign.new(DATA)
	var args := OS.get_cmdline_user_args()
	var ids: Array = []
	var tiers := [1, 2, 3]
	var diff := "normal"
	var hp := -1.0
	var as_json := "--json" in args
	for i in range(args.size()):
		var a: String = args[i]
		if a == "--stages":
			ids = Array(args[i + 1].split(","))
		elif a == "--tiers":
			tiers = Array(args[i + 1].split(",")).map(func(x): return int(x))
		elif a == "--diff":
			diff = args[i + 1]
		elif a == "--hp":
			hp = float(args[i + 1])
		elif a == "--endless":
			endless_map = args[i + 1]
	wait = "--wait" in args
	no_items = "--no-items" in args
	small = "--small" in args
	if endless_map != "":
		var row2 := {"endless": endless_map, "diff": diff, "wait": wait}
		for t in tiers:
			row2["t%d" % t] = best_run("", t, diff, hp)
		if as_json:
			print("JSON " + JSON.stringify(row2))
		else:
			print("무한 %s %s%s | " % [endless_map, diff, " (기다림)" if wait else ""] + " | ".join(tiers.map(func(t): return "실력%d: %d단계" % [t, row2["t%d" % t].wave - 1])))
		quit()
		return
	if ids.is_empty():
		ids = camp.stages().map(func(s): return s.id)
	for id in ids:
		var row := {"stage": id, "diff": diff}
		for t in tiers:
			row["t%d" % t] = best_run(id, t, diff, hp)
		if as_json:
			print("JSON " + JSON.stringify(row))
		else:
			print(line(row, tiers))
	quit()


static func line(row: Dictionary, tiers: Array) -> String:
	var parts := ["%-5s" % row.stage]
	for t in tiers:
		var r: Dictionary = row["t%d" % t]
		parts.append(("승 생명 %2d/%2d" % [r.lives, r.start]) if r.win else ("패 %2d/%2d웨이브" % [r.wave, r.waves]))
	return " | ".join(parts)


func best_run(id: String, tier: int, diff: String, hp: float) -> Dictionary:
	var best := {}
	var profs: Array = [NOVICE] if tier == 1 else PROFILES.values()
	var item_modes := [false, true] if tier == 3 and not no_items else [false]
	for p in profs:
		for use in item_modes:
			var r := run(id, tier, diff, hp, p, use)
			if best.is_empty() or score(r) > score(best):
				best = r
	return best


static func score(r: Dictionary) -> float:
	if r.win:
		return 1.0 + float(r.lives) / float(r.start)
	return float(r.wave) / float(r.waves)


func run(id: String, tier: int, diff: String, hp: float, prof: Dictionary, items_on := false) -> Dictionary:
	var g := camp.make_game(id, diff, 7) if endless_map == "" else camp.make_endless(endless_map, diff, 7)
	if small and endless_map == "":
		g = TDGame.new(DATA, "", camp.map_def(camp.stage(id).map))
		g.setup_run(camp.battle_opts(id, diff, 7))
	if hp > 0 and endless_map != "":
		var d0 := camp.difficulty(diff)
		g.hp_mult = hp * float(d0.hp)
		g.boss_hp_mult = hp * float(d0.hp)
	elif hp > 0:
		var d := camp.difficulty(diff)
		g.hp_mult = hp * float(d.hp)
		g.boss_hp_mult = hp * float(d.hp)
	if tier < 3:
		g.cards_on = false
	if tier < 3 or no_items or not items_on:
		g.set("items_allowed", [])
	g.duel_opts.auto_hero = tier >= 3
	g.duel_opts.auto_towers = tier >= 3
	var types: Array = prof.types.filter(func(t): return g.tower_allowed(t))
	if types.is_empty():
		types = g.allowed_towers.duplicate() if not g.allowed_towers.is_empty() else ["arrow"]
	var st := {"next": 0, "items_used": 0}
	var guard := 0
	var dt := 1.0 / 20.0
	while g.result == null and guard < 600000:
		guard += 1
		spend(g, types, prof.special, st)
		if not g.card_offer.is_empty():
			g.pick_card(pick_card(g) if tier >= 3 else g.card_offer[0].id)
		if tier >= 3:
			use_items(g, st)
		if g.phase == "prep" and (not wait or g.prep_timer == null):
			g.start_wave()
		if endless_map != "" and g.wave_index > 150:
			break
		g.update(dt)
		g.drain_events()
	var r = g.result if g.result != null else {"win": false, "stars": 0}
	return {"win": r.win, "stars": r.stars, "lives": g.lives, "start": g.start_lives, "wave": g.wave_index,
		"waves": g.total_waves(), "gold": g.gold, "items": st.items_used, "towers": g.towers.size()}


## 골드가 생기는 대로: 가장 낮은 단계 타워를 올리고(3단계면 특화), 모두 다 올렸으면 다음 타워를 짓는다
func spend(g: TDGame, types: Array, specials: Dictionary, st: Dictionary) -> void:
	for _i in range(20):
		# 1) 지을 타워가 2개 미만이면 먼저 짓기
		var want_build := g.towers.size() < 2
		var target: TDGame.Tower = null
		var tcost := 1 << 30
		if not want_build:
			for t in g.towers:
				var info := g.upgrade_info(t)
				if info.is_empty():
					continue
				var c := 0
				if info.kind == "level":
					c = int(info.cost)
				else:
					var sid: String = specials.get(t.type, "")
					if sid == "":
						continue
					for o in info.options:
						if o.id == sid:
							c = int(o.cost)
				if c > 0 and c < tcost:
					tcost = c
					target = t
			# 새 타워가 업그레이드보다 싸고 타워 수가 적으면 짓기
			var nt: String = types[st.next % types.size()]
			if target == null or (g.build_cost(nt) <= tcost and g.towers.size() < 4 + g.wave_index / 2):
				want_build = true
		if want_build:
			var nt2: String = types[st.next % types.size()]
			if g.gold < g.build_cost(nt2):
				return
			var tile := best_tile(g, nt2)
			if tile.x < 0:
				return
			if g.build(nt2, tile.x, tile.y) == null:
				return
			st.next += 1
			continue
		if g.gold < tcost:
			return
		var inf := g.upgrade_info(target)
		if inf.kind == "level":
			g.upgrade(target.uid)
		else:
			g.specialize(target.uid, specials[target.type])


## 전장 카드: 가장 많이 지은 타워에 맞는 카드 → 골드 → 첫 카드
static func pick_card(g: TDGame) -> String:
	var count := {}
	for t in g.towers:
		count[t.type] = int(count.get(t.type, 0)) + 1 + t.level
	var best := ""
	var best_n := 0
	for c in g.card_offer:
		var n := int(count.get(c.tag, 0)) if c.tag != "" else (3 if c.id == "gold150" else 1)
		if n > best_n:
			best_n = n
			best = c.id
	return best if best != "" else g.card_offer[0].id


## 골드 아이템 (아이템 상점이 있는 판에서만): 비상금처럼. 성 가까이 온 적이 생명을 깎을 것 같을 때만
func use_items(g: TDGame, st: Dictionary) -> void:
	if not g.has_method("use_item") or g.phase != "wave" or g.duel != null:
		return
	var alive: Array = g.enemies.filter(func(e): return not e.dead)
	if alive.is_empty():
		return
	var threat := 0          # 성 가까이(길 80% 넘음) 온 적이 깎을 생명
	var boss_near := false
	for e in alive:
		if e.d > e.path.total * 0.8:
			threat += e.life_damage
			if e.boss:
				boss_near = true
	var late := densest_late(g, alive)
	var plan := []
	if threat >= 4 or boss_near:
		plan.append(["freeze", late.x, late.y, late.n >= 2])
	if late.n >= 6:
		plan.append(["firebomb", late.x, late.y, true])
	if threat >= 3 and alive.size() >= 12:
		plan.append(["drum", 0.0, 0.0, true])
	if threat >= 6 and alive.size() >= 15 and g.lives <= g.start_lives * 0.7:
		plan.append(["bombard", 0.0, 0.0, true])
	for p in plan:
		if not p[3]:
			continue
		var s2: Dictionary = g.item_state(p[0])
		if bool(s2.get("ok", false)) and g.use_item(p[0], p[1], p[2]):
			st.items_used += 1
			return


static func densest_late(g: TDGame, alive: Array) -> Dictionary:
	var best := {"n": 0, "x": 0.0, "y": 0.0}
	for e in alive:
		if e.d < e.path.total * 0.6:
			continue
		var n := 0
		for o in alive:
			if TDGame.dist(e.x, e.y, o.x, o.y) <= 1.6:
				n += 1
		if n > best.n:
			best = {"n": n, "x": e.x, "y": e.y}
	return best


static func coverage(g: TDGame, tx: int, ty: int, rr: float) -> int:
	var n := 0
	for s in g.path_samples:
		if TDGame.dist(tx + 0.5, ty + 0.5, s.x, s.y) <= rr:
			n += 1
	return n


static func best_tile(g: TDGame, type: String) -> Vector2i:
	var rr: float = 1.6 if type in ["barracks", "trap"] else float(g.data.towers[type].levels[0].get("range", 2.5))
	var best := Vector2i(-1, -1)
	var best_n := -1
	for x in range(g.cols):
		for y in range(g.rows):
			if not g.can_build_at(x, y):
				continue
			var n := coverage(g, x, y, rr)
			if n > best_n:
				best_n = n
				best = Vector2i(x, y)
	return best
