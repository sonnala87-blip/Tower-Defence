extends SceneTree
## 밸런스 자동 시뮬레이션: godot --headless --path godot -s res://tools/simulate.gd [-- -v] [-- --cards]
## 단순한 봇이 정해진 건설 순서(빌드 오더)를 골드가 모이는 대로 실행한다. (HTML 판 tools/simulate.js 와 같은 봇)
## 고양이는 움직이지 않으므로, 사람이 고양이와 특수 기술을 잘 쓰면 이보다 쉬워야 정상이다.

const GameDataScript := preload("res://scripts/autoload/game_data.gd")

const ORDERS := {
	"화살·병영 중심": [
		["b", "arrow"], ["b", "barracks"], ["b", "arrow"], ["u", 0], ["u", 1], ["b", "magic"], ["u", 0], ["b", "cannon"],
		["u", 2], ["u", 2], ["u", 1], ["s", 1, "paladins"], ["s", 0, "ranger"], ["u", 3], ["u", 3], ["s", 3, "fire"],
		["u", 4], ["u", 4], ["s", 4, "mortar"], ["s", 2, "musket"], ["b", "magic"], ["u", 5], ["u", 5], ["s", 5, "water"]
	],
	"마법 원소 중심": [
		["b", "arrow"], ["b", "barracks"], ["b", "magic"], ["u", 2], ["u", 2], ["s", 2, "dark"], ["u", 1], ["b", "magic"],
		["u", 3], ["u", 3], ["s", 3, "earth"], ["u", 0], ["u", 0], ["s", 0, "ranger"], ["u", 1], ["s", 1, "berserkers"],
		["b", "magic"], ["u", 4], ["u", 4], ["s", 4, "light"], ["b", "cannon"], ["u", 5], ["u", 5], ["s", 5, "shock"]
	],
	"함정·지원 섞기": [
		["b", "arrow"], ["b", "trap"], ["b", "barracks"], ["u", 1], ["b", "support"], ["u", 0], ["u", 1], ["s", 1, "spike"],
		["b", "magic"], ["u", 4], ["u", 4], ["s", 4, "fire"], ["u", 3], ["u", 3], ["s", 3, "cheer"], ["u", 0], ["s", 0, "ranger"],
		["b", "trap"], ["u", 5], ["u", 5], ["s", 5, "net"], ["u", 2], ["u", 2], ["s", 2, "paladins"], ["b", "cannon"], ["u", 6], ["u", 6], ["s", 6, "mortar"]
	]
}

var DATA: Dictionary


func _init() -> void:
	DATA = GameDataScript.load_json("res://data/balance.json")
	var verbose := "-v" in OS.get_cmdline_user_args()
	for m in DATA.maps:
		for name in ORDERS:
			var g := run_bot(m.id, ORDERS[name], verbose)
			print(summary(g, m.name, name))
	if "--cards" in OS.get_cmdline_user_args():
		print("--- 전장 카드 켬 (봇은 첫 번째 카드를 고름) ---")
		for m in DATA.maps:
			for name in ORDERS:
				var g2 := run_bot(m.id, ORDERS[name], false, true)
				print(summary(g2, m.name, name) + " | 카드 " + ",".join(g2.cards))
	quit()


static func summary(g: TDGame, map_name: String, order_name: String) -> String:
	var r = g.result
	var res := "?"
	if r != null:
		res = ("승리 ★%d" % r.stars) if r.win else ("패배 (웨이브 %d)" % g.wave_index)
	var tw := []
	for t in g.towers:
		tw.append(t.special if t.special != "" else t.type + str(t.level))
	return "%s | %s | %s | 생명 %d | 남은 골드 %d | 타워 %s" % [map_name, order_name, res, g.lives, g.gold, ",".join(tw)]


static func coverage(g: TDGame, tx: int, ty: int, rr: float) -> int:
	var n := 0
	for s in g.path_samples:
		if TDGame.dist(tx + 0.5, ty + 0.5, s.x, s.y) <= rr:
			n += 1
	return n


static func best_tile(g: TDGame, type: String) -> Vector2i:
	var rr: float = 1.6 if type == "barracks" else float(g.data.towers[type].levels[0].range)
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


func run_bot(map_id: String, order: Array, verbose: bool = false, cards := false) -> TDGame:
	var g := TDGame.new(DATA, map_id)
	if cards:
		g.setup_run({"cards_on": true, "seed": 1})
	var built := []
	var step := [0]
	var guard := 0
	var dt := 1.0 / 30.0
	var act := func():
		while step[0] < order.size():
			var o: Array = order[step[0]]
			var ok := false
			if o[0] == "b":
				if not g.can_afford(o[1]):
					return
				var t := best_tile(g, o[1])
				var tw: TDGame.Tower = g.build(o[1], t.x, t.y) if t.x >= 0 else null
				if tw != null:
					built.append(tw.uid)
				ok = true  # 자리가 없으면 건너뜀
			elif o[0] == "u":
				var tu: TDGame.Tower = g.tower_by_uid(built[o[1]]) if o[1] < built.size() else null
				if tu == null:
					step[0] += 1
					continue
				var info := g.upgrade_info(tu)
				if info.is_empty() or info.kind != "level":
					step[0] += 1
					continue
				if g.gold < info.cost:
					return
				ok = g.upgrade(tu.uid)
			else:
				var ts: TDGame.Tower = g.tower_by_uid(built[o[1]]) if o[1] < built.size() else null
				if ts == null:
					step[0] += 1
					continue
				var inf := g.upgrade_info(ts)
				if inf.is_empty() or inf.kind != "special":
					return
				var cost := 0
				for x in inf.options:
					if x.id == o[2]:
						cost = x.cost
				if g.gold < cost:
					return
				ok = g.specialize(ts.uid, o[2])
			if not ok:
				return
			step[0] += 1
	while g.result == null and guard < 400000:
		guard += 1
		act.call()
		if not g.card_offer.is_empty():
			g.pick_card(g.card_offer[0].id)
		if g.phase == "prep":
			g.start_wave()
		g.update(dt)
		g.drain_events()
	if verbose:
		print(g.log_text())
	return g
