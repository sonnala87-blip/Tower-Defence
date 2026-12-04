class_name Expedition
extends RefCounted
## 5칸 미니 원정 지도 (화면과 무관한 규칙. 테스트 대상)
##
## - 칸을 깨면 다음 칸들의 안개가 걷히고, 그중 하나를 골라 나아간다 (갈림길).
## - 원정 안에서 이어지는 것: 전장 카드, 유물, 별 조각, 상인에게 산 물건.
## - 원정이 끝나면 모두 처음으로 (지금은 영구 성장 없음).

var data: Dictionary
var def: Dictionary
var nodes := {}            # id → 칸 정의
var cleared: Array = []    # 깬 칸 id (순서대로)
var current := ""          # 지금 도전할 칸 id ("" = 첫 칸 고르기 전)
var revealed := {}         # id → true (안개 걷힘)
var shards := 0            # 별 조각
var stars := 0             # 이번 원정에서 얻은 별
var cards: Array = []      # 이어지는 전장 카드 id
var relics: Array = []     # 유물 id
var bonus_gold := 0        # 다음 전투 시작 골드 (유물·상인)
var bonus_lives := 0
var finished := false
var won := false
var seed_base := 1


func _init(p_data: Dictionary, p_seed: int = 1) -> void:
	data = p_data
	def = data.expedition
	seed_base = p_seed
	for n in def.nodes:
		nodes[n.id] = n
	var first: Dictionary = def.nodes[0]
	current = first.id
	revealed[first.id] = true
	for nx in first.next:
		revealed[nx] = true  # 첫 칸에서 갈림길 끝까지 보인다


func node(id: String) -> Dictionary:
	return nodes.get(id, {})


func is_battle(id: String) -> bool:
	return ["battle", "raid", "boss"].has(node(id).get("kind", ""))


## 지금 칸에서 갈 수 있는 다음 칸
func choices() -> Array:
	if current == "" or not cleared.has(current):
		return []
	return node(current).next


func can_enter(id: String) -> bool:
	return not finished and choices().has(id)


func enter(id: String) -> bool:
	if not can_enter(id):
		return false
	current = id
	revealed[id] = true
	return true


## 전투 칸 TDGame 설정
func battle_opts() -> Dictionary:
	var n := node(current)
	var g := bonus_gold
	for r in relics:
		g += int(_find(def.chest, r).get("startGold", 0))
	return {"cards_on": true, "cards": cards.duplicate(), "wave_limit": int(n.get("waves", 0)),
		"gold": g, "lives": bonus_lives, "seed": seed_base * 101 + cleared.size()}


## 전투 결과 반영. 이긴 경우만 다음 칸으로 갈 수 있다 (진 경우 같은 칸 다시)
func finish_battle(game: TDGame) -> Dictionary:
	var n := node(current)
	var r: Dictionary = game.result
	cards = game.cards.duplicate()
	var got := 0
	if r.win:
		got = int(r.stars) * (int(def.raidShardMult) if n.kind == "raid" else 1)
		stars += int(r.stars)
		shards += got
		bonus_gold = 0
		bonus_lives = 0
		_clear(current)
	return {"win": r.win, "shards": got}


## 보물 상자: 별 조각 또는 유물 고르기
func pick_chest(id: String) -> bool:
	if node(current).get("kind") != "chest" or cleared.has(current):
		return false
	var c := _find(def.chest, id)
	if c.is_empty():
		return false
	shards += int(c.get("shards", 0))
	if c.has("startGold"):
		relics.append(id)
	_clear(current)
	return true


## 떠돌이 상인: 별 조각으로 사기 (여러 개 가능), leave 로 떠남
func buy(id: String) -> bool:
	if node(current).get("kind") != "merchant" or cleared.has(current):
		return false
	var it := _find(def.merchant, id)
	if it.is_empty() or shards < int(it.cost):
		return false
	shards -= int(it.cost)
	bonus_gold += int(it.get("startGold", 0))
	bonus_lives += int(it.get("lives", 0))
	return true


func leave_merchant() -> bool:
	if node(current).get("kind") != "merchant" or cleared.has(current):
		return false
	_clear(current)
	return true


func _clear(id: String) -> void:
	cleared.append(id)
	for nx in node(id).next:
		revealed[nx] = true
	if node(id).next.is_empty():
		finished = true
		won = true


func _find(list: Array, id: String) -> Dictionary:
	for x in list:
		if x.id == id:
			return x
	return {}


## 보스 성채까지 남은 칸 (지금 칸 포함, 가장 짧은 길)
func steps_to_boss(from: String = "") -> int:
	var start := from if from != "" else current
	if cleared.has(start):
		var best := 99
		for nx in node(start).next:
			best = mini(best, steps_to_boss(nx))
		return 0 if node(start).next.is_empty() else best
	var d := 1
	var frontier: Array = [start]
	while frontier.size() > 0:
		var nxt := []
		for id in frontier:
			if node(id).next.is_empty():
				return d
			nxt.append_array(node(id).next)
		frontier = nxt
		d += 1
	return d


## 결과 화면의 "다음까지 남은 것" (항상 3줄 이상)
func progress_lines(game: TDGame = null) -> Array:
	var lines := []
	var left := steps_to_boss()
	if finished:
		lines.append("원정 완료! 보스 성채를 지켜 냈어요")
	else:
		lines.append("보스 성채까지 %d칸" % left)
	var nxt := choices() if cleared.has(current) else [current]
	if not finished and nxt.size() > 0:
		var names := []
		for id in nxt:
			names.append(node(id).name)
		lines.append("다음 칸: " + " 또는 ".join(names))
	var cheapest := 999
	for it in def.merchant:
		cheapest = mini(cheapest, int(it.cost))
	if shards >= cheapest:
		lines.append("별 조각 %d개: 상인에게서 살 수 있어요" % shards)
	else:
		lines.append("별 조각 %d개 (상인 물건까지 %d개 더)" % [shards, cheapest - shards])
	var nc := cards.size()
	if game != null:
		nc = game.cards.size()
	lines.append("모은 전장 카드 %d장 · 다음 전투에도 이어져요" % nc)
	return lines
