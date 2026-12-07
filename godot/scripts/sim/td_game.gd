class_name TDGame
extends RefCounted
## 게임 규칙 전부 (렌더링과 완전히 분리). HTML 프로토타입 js/sim.js 를 그대로 옮긴 것.
## 화면 없이도 돌아가므로 자동 테스트와 밸런스 시뮬레이션에 그대로 쓴다.
## 좌표 단위는 "칸". 칸 (tx, ty) 의 중심은 (tx + 0.5, ty + 0.5).
## 화면(view)은 events 를 읽어 연출하고, 상태(towers, units, enemies ...)를 그린다.


# ======================================================================
# 엔티티
# ======================================================================
class Enemy:
	extends RefCounted
	var uid := 0
	var type := ""
	var def: Dictionary
	var hp := 0.0
	var max_hp := 0.0
	var speed := 0.0
	var armor := 0.0
	var reward := 0.0
	var life_damage := 0
	var flying := false
	var boss := false
	var path: TDPath
	var path_index := 0
	var d := 0.0
	var x := 0.0
	var y := 0.0
	var dir_x := 1.0
	var dir_y := 0.0
	var blocked_by: Unit = null
	var atk_cd := 0.5
	var dead := false
	var leaked := false
	var slow_amt := 0.0
	var slow_until := 0.0
	var stun_until := 0.0
	var frozen_until := 0.0
	var burn_until := 0.0
	var burn_rate := 0.0
	var vuln := 0.0
	var vuln_until := 0.0
	var expose := 0.0
	var expose_until := 0.0
	var mark := 0.0
	var mark_until := 0.0
	var shred := 0.0
	var shred_until := 0.0
	var held_until := 0.0
	var hold_x := 0.0
	var hold_y := 0.0
	var eating_until := 0.0
	var grounded_until := 0.0
	var duel_ready_at := 0.0
	var roared := false
	var cheese_done := false
	var rage := 0.0


class Unit:
	extends RefCounted
	var uid := 0
	var kind := ""
	var def: Dictionary
	var owner := -1          # 병영 타워 uid (-1 = 없음)
	var x := 0.0
	var y := 0.0
	var home_x := 0.0
	var home_y := 0.0
	var hp := 0.0
	var max_hp := 0.0
	var cd := 0.0
	var engaged: Array = []  # 막고 있는 적 (Enemy)
	var dead := false
	var respawn_at := 0.0
	var heal_cd := 0.0
	var facing := 0.0
	var removed := false
	var slot := 0
	var moving := false
	var walking := false
	var shield := 0.0
	var shield_until := 0.0


class Tower:
	extends RefCounted
	var uid := 0
	var type := ""
	var tx := 0
	var ty := 0
	var x := 0.0
	var y := 0.0
	var level := 1
	var special := ""        # "" = 특화 전
	var cd := 0.0
	var ability_cd := 3.0
	var heal_cd := 0.0
	var invested := 0
	var aim := 0.0
	var units: Array = []
	var traps: Array = []    # { id, x, y, ready_at }
	var trap_key := ""
	var haste_until := 0.0
	var bless_wave := 0
	var bless_until := 0.0
	var rally := {}          # { x, y, in_range, manual }


class Projectile:
	extends RefCounted
	var uid := 0
	var kind := ""
	var color := ""
	var tower_uid := -1
	var target: Enemy
	var x := 0.0
	var y := 0.0
	var sx := 0.0
	var sy := 0.0
	var tx := 0.0
	var ty := 0.0
	var h0 := 1.1
	var speed := 9.0
	var dmg := 0.0
	var dmg_type := "physical"
	var splash := 0.0
	var splash_hits_air := false
	var stats: Dictionary = {}
	var done := false


class Zone:
	extends RefCounted
	var uid := 0
	var kind := ""           # fire / hole / spike
	var x := 0.0
	var y := 0.0
	var r := 1.0
	var dps := 0.0
	var until := 0.0
	var burn: Dictionary = {}


class Duel:
	extends RefCounted
	var boss: Enemy
	var t := 0.0
	var duration := 30.0
	var slow := 0.35
	var intro := 0.0
	var intro_total := 0.0
	var combo := 0
	var last_atk := -9.0
	var atk_ready_at := 0.0
	var arena := {}          # { x, y, r }
	var attacks: Array = []
	var next_attack := 0.0
	var attack_n := 0
	var cds := {}
	var dir := Vector2.ZERO
	var move_to = null       # Vector2 또는 null
	var dash_until := 0.0
	var dash_x := 0.0
	var dash_y := 0.0
	var dash_spd := 0.0
	var dash_kind := ""
	var dash_hit: Array = []
	var guard_until := 0.0
	var invuln_until := 0.0
	var atk_up_until := 0.0
	var roared := false
	var cheese_done := false
	var eat = null           # { at } 또는 null
	var stagger_until := 0.0
	var view_roared := false # 화면 연출용 (등장 포효를 한 번만)
	var stats := {"hero_damage": 0.0, "hits": 0, "dodges": 0, "tower_skills": 0}


# ======================================================================
# 상태
# ======================================================================
const FORMATION := [Vector2(0, 0), Vector2(-0.28, 0.22), Vector2(0.28, 0.22), Vector2(0, -0.3)]

var data: Dictionary
var map: Dictionary
var cols := 16
var rows := 9
var paths: Array[TDPath] = []
var path_set := {}
var blocked_set := {}
var build_set := {}            # 지을 수 있는 칸: 길 바로 옆 한 줄 (입구 포털 둘레 제외)
var stand_set := {}            # 영웅·병사가 설 수 있는 칸: 길 (포털·성 칸 제외)
var portal_tiles: Array = []   # 입구 포털이 서는 칸 (길마다 보드 안 첫 칸)
var castle_tiles: Array = []   # 성이 서는 칸 (길 끝 보드 안 마지막 칸)
var path_samples: Array = []   # { x, y, path, d }

var gold := 0
var lives := 20
var wave_index := 0
var phase := "prep"            # prep / wave
var prep_timer = null          # float 또는 null (첫 웨이브 전에는 기다림)
var towers: Array = []
var units: Array = []
var enemies: Array = []
var projectiles: Array = []
var zones: Array = []
var pending: Array = []
var spawn_queue: Array = []
var wave_time := 0.0
var wave_total := 0             # 이번 웨이브에 나오는 적 수 (화면 위 진행 막대용)
var time := 0.0
var events: Array = []
var result = null              # { win, stars } 또는 null
var uid := 1
var log: Array = []
var cur_log = null
var cat: Unit
var duel: Duel = null
var duel_opts := {"auto_hero": false, "auto_towers": false}
var rng := RandomNumberGenerator.new()
# 전장 카드 (판 안 보상): 5·10웨이브를 막으면 3장 중 1장
var cards_on := false
var cards: Array = []          # 고른 카드 id
var card_offer: Array = []     # 지금 고를 수 있는 카드 (Dictionary)
var card_rng := RandomNumberGenerator.new()
var items_allowed = null       # 이 스테이지에서 살 수 있는 아이템 id (null = 전부, [] = 상점 없음)
var item_uses := {}            # 상점 아이템 id -> 이번 판 사용 횟수
var item_ready := {}           # 상점 아이템 id -> 다시 쓸 수 있는 시각
var drum_until := 0.0          # 전투 북: 이 시각까지 모든 타워 공격 속도 drum_mult 배
var drum_mult := 1.0
var kill_gold_mult := 1.0      # 처치 골드 배율 (왕국 포격 중 0.5)
var wave_limit := 0            # 0 = 맵의 웨이브 전부 (정찰대 습격은 5)
# 스테이지 (캠페인) 설정. 자유 판·원정은 기본값 = balance.json 그대로
var waves: Array = []          # 이 판의 웨이브 목록 (기본 data.waves)
var hp_mult := 1.0             # 적 체력 배율 (보스 제외)
var boss_hp_mult := 1.0        # 보스 체력 배율
var hp_growth := -1.0          # 웨이브마다 체력 증가 (음수 = economy.enemyHpGrowthPerWave)
var allowed_towers: Array = [] # 지을 수 있는 타워 (빈 배열 = 전부)
var specials_on := true        # 3단계 다음 특화 전직 가능
var start_lives := 0           # 별 계산 기준 (시작 생명)
# 무한 디펜스: 웨이브를 그때그때 만든다 (Endless.wave)
var wave_source := Callable()  # func(k: int) -> Dictionary, 비어 있으면 끝이 있는 판
var wave_maker: RefCounted     # wave_source 를 가진 객체 (Endless). 판이 붙잡고 있어야 사라지지 않음
var prep_override := -1.0      # 웨이브 사이 준비 시간 (음수 = economy.prepTime)
var card_every := 0            # N웨이브마다 전장 카드 (0 = data.cards.waves)
var early_gold := -1.0         # 일찍 부르기 초당 골드 (음수 = economy.earlyCallGoldPerSec)


func _init(p_data: Dictionary, map_id: String = "", map_def: Dictionary = {}) -> void:
	data = p_data
	waves = data.waves
	map = data.maps[0]
	for m in data.maps:
		if m.id == map_id:
			map = m
	if not map_def.is_empty():
		map = map_def  # 스테이지 전용 맵 (data/stages.json)
	# 맵마다 크기가 다를 수 있음 (난이도가 높을수록 큰 판: MapScale). 없으면 balance.json 의 grid
	cols = int(map.get("cols", data.grid.cols))
	rows = int(map.get("rows", data.grid.rows))
	for pts in map.paths:
		paths.append(TDPath.from_points(pts))
	for pts in map.paths:
		for i in range(pts.size() - 1):
			var a: Array = pts[i]
			var b: Array = pts[i + 1]
			var sx := signi(int(b[0]) - int(a[0]))
			var sy := signi(int(b[1]) - int(a[1]))
			var x := int(a[0])
			var y := int(a[1])
			while true:
				path_set[Vector2i(x, y)] = true
				if x == int(b[0]) and y == int(b[1]):
					break
				x += sx
				y += sy
	for b in map.blocked:
		blocked_set[Vector2i(int(b[0]), int(b[1]))] = true
	_build_tile_sets()

	# 길 위 표본점 (집결지, 운석 위치 등). 보드 밖은 제외
	for pi in range(paths.size()):
		var p := paths[pi]
		var d := 0.0
		while d <= p.total:
			var pt := p.point_at(d)
			if pt.x > 0 and pt.y > 0 and pt.x < cols and pt.y < rows:
				path_samples.append({"x": pt.x, "y": pt.y, "path": pi, "d": d})
			d += 0.25

	var eco: Dictionary = data.economy
	gold = int(eco.startGold)
	lives = int(eco.lives)
	start_lives = lives

	# 영웅 고양이: 성 앞 길에서 시작
	var last := path_samples.filter(func(s): return s.path == 0)
	var start: Dictionary = last[maxi(0, last.size() - 8)]
	var sp := snap_to_path(start.x, start.y)
	cat = make_unit("cat", -1, sp.x, sp.y)
	cat.home_x = sp.x
	cat.home_y = sp.y
	units.append(cat)


## 칸 집합 만들기: 지을 수 있는 칸(길 옆 한 줄), 설 수 있는 칸(길), 포털·성 칸
func _build_tile_sets() -> void:
	portal_tiles = []
	castle_tiles = []
	for pts in map.paths:
		var a: Array = pts[0]
		var z: Array = pts[pts.size() - 1]
		var pt := Vector2i(clampi(int(a[0]), 0, cols - 1), clampi(int(a[1]), 0, rows - 1))
		var ct := Vector2i(clampi(int(z[0]), 0, cols - 1), clampi(int(z[1]), 0, rows - 1))
		if not portal_tiles.has(pt):
			portal_tiles.append(pt)
		if not castle_tiles.has(ct):
			castle_tiles.append(ct)
	stand_set = {}
	for t in path_set:
		if in_bounds(t.x, t.y) and not portal_tiles.has(t) and not castle_tiles.has(t):
			stand_set[t] = true
	if stand_set.is_empty():  # 아주 짧은 길: 포털·성 칸이라도 서게 둠
		for t in path_set:
			if in_bounds(t.x, t.y):
				stand_set[t] = true
	build_set = {}
	for x in range(cols):
		for y in range(rows):
			var t := Vector2i(x, y)
			if path_set.has(t) or blocked_set.has(t) or not _next_to_path(t) or _near_portal(t):
				continue
			build_set[t] = true


## 길 칸과 맞닿은 칸 (대각선 포함): 길을 따라 한 줄로 이어짐
func _next_to_path(t: Vector2i) -> bool:
	for dx in [-1, 0, 1]:
		for dy in [-1, 0, 1]:
			if path_set.has(t + Vector2i(dx, dy)):
				return true
	return false


## 시작 위치(입구 포털) 칸 바로 옆 (대각선 포함)
func _near_portal(t: Vector2i) -> bool:
	for p in portal_tiles:
		if absi(t.x - p.x) <= 1 and absi(t.y - p.y) <= 1:
			return true
	return false


# ---------------- 도우미 ----------------
static func dist(ax: float, ay: float, bx: float, by: float) -> float:
	return sqrt((ax - bx) * (ax - bx) + (ay - by) * (ay - by))


static func num(d: Dictionary, key: String, def_value: float = 0.0) -> float:
	var v = d.get(key)
	if v == null:
		return def_value
	if v is bool:
		return 1.0 if v else 0.0
	return float(v)


func next_uid() -> int:
	uid += 1
	return uid - 1


func emit(ev: Dictionary) -> void:
	events.append(ev)


func is_endless() -> bool:
	return wave_source.is_valid()


func total_waves() -> int:
	if is_endless():
		return 1 << 30
	if wave_limit > 0:
		return mini(wave_limit, waves.size())
	return waves.size()


## 원정 칸·스테이지 설정: { cards_on, cards, wave_limit, gold, lives, seed }
## 스테이지 전용: { waves, hp_mult, boss_hp_mult, hp_growth, towers, specials, items, start_gold, start_lives }
func setup_run(opts: Dictionary) -> void:
	cards_on = bool(opts.get("cards_on", false))
	cards = (opts.get("cards", []) as Array).duplicate()
	wave_limit = int(opts.get("wave_limit", 0))
	if opts.has("waves"):
		waves = opts.waves
	hp_mult = float(opts.get("hp_mult", 1.0))
	boss_hp_mult = float(opts.get("boss_hp_mult", hp_mult))
	hp_growth = float(opts.get("hp_growth", -1.0))
	allowed_towers = (opts.get("towers", []) as Array).duplicate()
	specials_on = bool(opts.get("specials", true))
	if opts.has("items"):
		var it = opts.items
		set("items_allowed", (it as Array).duplicate() if it is Array else ([] if it == false else null))
	if opts.has("start_gold"):
		gold = int(opts.start_gold)
	if opts.has("start_lives"):
		lives = int(opts.start_lives)
	gold += int(opts.get("gold", 0))
	lives += int(opts.get("lives", 0))
	start_lives = lives
	card_rng.seed = int(opts.get("seed", 1))


## 이 판에서 지을 수 있는 타워인지 (스테이지가 막은 타워는 카드가 잠김)
func tower_allowed(type: String) -> bool:
	return allowed_towers.is_empty() or allowed_towers.has(type)


# ---------------- 전장 카드 ----------------
func card_def(id: String) -> Dictionary:
	for c in data.get("cards", {}).get("list", []):
		if c.id == id:
			return c
	return {}


func has_card(id: String) -> bool:
	return cards.has(id)


## 지어 둔 타워에 맞는 카드가 더 자주 나온다 (맞으면 3, 공용 2, 안 맞으면 1)
func offer_cards() -> Array:
	var built := {"cat": true}
	for t in towers:
		built[t.type] = true
	var pool := []
	for c in data.cards.list:
		if not c.get("once", false) and cards.has(c.id):
			continue
		var w := 2.0 if c.tag == "" else (3.0 if built.has(c.tag) else 1.0)
		pool.append({"card": c, "w": w})
	var out := []
	while out.size() < 3 and pool.size() > 0:
		var total := 0.0
		for it in pool:
			total += it.w
		var r := card_rng.randf() * total
		var idx := pool.size() - 1
		for i in pool.size():
			r -= pool[i].w
			if r <= 0:
				idx = i
				break
		out.append(pool[idx].card)
		pool.remove_at(idx)
	card_offer = out
	emit({"type": "cardOffer", "cards": out, "wave": wave_index})
	return out


func pick_card(id: String) -> bool:
	var c := {}
	for o in card_offer:
		if o.id == id:
			c = o
	if c.is_empty():
		return false
	card_offer = []
	if c.get("once", false):
		if c.id == "gold150":
			gold += 150
		elif c.id == "lives3":
			lives += 3
	else:
		cards.append(c.id)
		for t in towers:
			if t.type == "trap":
				t.trap_key = ""  # 덫 수가 바뀌면 다시 깔기
	emit({"type": "cardPick", "card": c})
	return true



# ---------------- 전투 중 상점 (일회용 아이템) ----------------
## data.items.list 의 아이템. 그 판에서 번 골드로 사서 바로 쓴다.
## 쓸 때마다 값이 costStep 만큼 오르고(판마다 초기화), 아이템마다 재사용 대기가 있다.
func item_list() -> Array:
	return data.get("items", {}).get("list", [])


func item_def(id: String) -> Dictionary:
	for it in item_list():
		if it.id == id:
			return it
	return {}


func item_allowed(id: String) -> bool:
	return items_allowed == null or (items_allowed as Array).has(id)


func item_cost(id: String) -> int:
	var it := item_def(id)
	return int(num(it, "cost") + num(it, "costStep") * int(item_uses.get(id, 0)))


## 상점 칸 표시용: { cost, uses, left(-1 = 제한 없음), cd(남은 재사용 초), cd_frac, ok, reason }
func item_state(id: String) -> Dictionary:
	var it := item_def(id)
	var uses := int(item_uses.get(id, 0))
	var max_uses := int(num(it, "maxUses"))
	var cd := maxf(0.0, float(item_ready.get(id, 0.0)) - time)
	var cost := item_cost(id)
	var reason := ""
	if it.is_empty():
		reason = "없는 아이템"
	elif not item_allowed(id):
		reason = "이 스테이지에서는 못 써요"
	elif result != null:
		reason = "끝난 판"
	elif max_uses > 0 and uses >= max_uses:
		reason = "이번 판에서 다 썼어요"
	elif duel != null:
		reason = "보스전 중에는 못 써요"
	elif phase != "wave":
		reason = "웨이브 중에만 써요"
	elif cd > 0:
		reason = "재사용 대기 %d초" % ceili(cd)
	elif gold < cost:
		reason = "골드가 부족해요"
	var cdt := num(it, "cooldown")
	return {"cost": cost, "uses": uses, "left": (max_uses - uses) if max_uses > 0 else -1, "cd": cd,
		"cd_frac": (cd / cdt) if cdt > 0 else 0.0, "ok": reason == "", "reason": reason}


## 아이템 사서 쓰기. 자리를 고르는 아이템(target "area")은 x, y 에 쓴다. 성공하면 true
func use_item(id: String, x: float = 0.0, y: float = 0.0) -> bool:
	var st := item_state(id)
	if not st.ok:
		return false
	var it := item_def(id)
	var r := num(it, "radius")
	match str(it.id):
		"freeze":
			for e in enemies_near(x, y, r, true):
				stun(e, num(it, "bossFreeze") if e.boss else num(it, "freeze"), true)
				damage(e, num(it, "damage"), "magic")
		"firebomb":
			area_damage(x, y, r, num(it, "damage"), "magic", true)
			var z := Zone.new()
			z.uid = next_uid()
			z.kind = "fire"
			z.x = x
			z.y = y
			z.r = r
			z.dps = num(it, "dps")
			z.until = time + num(it, "duration")
			zones.append(z)
			emit({"type": "zone", "kind": "fire", "x": x, "y": y, "r": r, "dur": num(it, "duration")})
			emit({"type": "explode", "x": x, "y": y, "r": r, "color": Color("ff7043"), "big": true})
		"drum":
			drum_until = maxf(drum_until, time + num(it, "duration"))
			drum_mult = maxf(1.0, num(it, "atkSpeedMult", 2.0))
			x = cols / 2.0
			y = rows / 2.0
			r = maxf(cols, rows)
		"bombard":
			if enemies.is_empty():
				return false
			# 예고 뒤 적마다 한 발씩 (그때 맵에 있는 적 전부)
			var delay := num(it, "delay")
			pending.append({"at": time + delay, "kind": "bombard", "item": it})
			for e in enemies:
				emit({"type": "bombardMark", "x": e.x, "y": e.y, "delay": delay})
			x = cols / 2.0
			y = rows / 2.0
			r = maxf(cols, rows)
		_:
			return false
	gold -= st.cost
	item_uses[id] = st.uses + 1
	item_ready[id] = time + num(it, "cooldown")
	if cur_log != null:
		cur_log.items.append(id)
	emit({"type": "ability", "tower": null, "item": true, "id": "item_" + str(it.id), "name": it.name, "x": x, "y": y, "r": r,
		"dur": num(it, "freeze") if it.id == "freeze" else num(it, "duration"), "cost": st.cost})
	return true


## 왕국 포격이 떨어짐: 일반 적은 최대 체력 hpPct, 보스는 bossHpPct 만큼 (방어 무시)
func _land_bombard(it: Dictionary) -> void:
	kill_gold_mult = num(it, "goldMult", 1.0)
	for e in enemies.duplicate():
		if e.dead:
			continue
		var amt: float = e.max_hp * (num(it, "bossHpPct") if e.boss else num(it, "hpPct"))
		e.hp -= amt
		emit({"type": "explode", "x": e.x, "y": e.y, "r": 0.6, "color": Color("ef5350")})
		if e.hp <= 0:
			kill_enemy(e)
	kill_gold_mult = 1.0


func is_path(tx: int, ty: int) -> bool:
	return path_set.has(Vector2i(tx, ty))


func is_blocked(tx: int, ty: int) -> bool:
	return blocked_set.has(Vector2i(tx, ty))


func in_bounds(tx: int, ty: int) -> bool:
	return tx >= 0 and ty >= 0 and tx < cols and ty < rows


func tower_at(tx: int, ty: int) -> Tower:
	for t in towers:
		if t.tx == tx and t.ty == ty:
			return t
	return null


func tower_by_uid(id: int) -> Tower:
	for t in towers:
		if t.uid == id:
			return t
	return null


## 지을 수 있는 칸 (타워가 없을 때): 길 바로 옆 한 줄, 입구 포털 둘레 제외
func is_build_tile(tx: int, ty: int) -> bool:
	return build_set.has(Vector2i(tx, ty))


func can_build_at(tx: int, ty: int) -> bool:
	return in_bounds(tx, ty) and is_build_tile(tx, ty) and tower_at(tx, ty) == null


## 영웅·병사가 설 수 있는 칸: 적이 지나는 길 (포털·성 칸 제외). 타워·조형물 위는 지나가기만 함
func is_stand_tile(tx: int, ty: int) -> bool:
	return stand_set.has(Vector2i(tx, ty))


const STAND_MARGIN := 0.12


## (x, y) 에서 가장 가까운 설 수 있는 자리. 이미 길 위면 그대로.
## max_r >= 0 이면 (cx, cy) 에서 max_r 안의 자리만 (병영 사거리). 없으면 {}
func snap_to_path(x: float, y: float, cx := 0.0, cy := 0.0, max_r := -1.0) -> Dictionary:
	var best := {}
	var bd := INF
	for t in stand_set:
		var px := clampf(x, t.x + STAND_MARGIN, t.x + 1.0 - STAND_MARGIN)
		var py := clampf(y, t.y + STAND_MARGIN, t.y + 1.0 - STAND_MARGIN)
		if max_r >= 0.0 and dist(cx, cy, px, py) > max_r:
			# 사거리 밖: 칸 중심 쪽으로 당겨서 사거리 안 지점을 찾음
			var found := false
			for k in range(1, 5):
				var f := k / 4.0
				var qx := lerpf(px, t.x + 0.5, f)
				var qy := lerpf(py, t.y + 0.5, f)
				if dist(cx, cy, qx, qy) <= max_r:
					px = qx
					py = qy
					found = true
					break
			if not found:
				continue
		var d := dist(x, y, px, py)
		if d < bd:
			bd = d
			best = {"x": px, "y": py}
	return best


func build_cost(type: String) -> int:
	return int(data.towers[type].levels[0].cost)


func can_afford(type: String) -> bool:
	return tower_allowed(type) and gold >= build_cost(type)


# ---------------- 타워 스탯 ----------------
func raw_stats(t: Tower) -> Dictionary:
	var base: Dictionary = data.towers[t.type]
	var s := base.duplicate()
	s.erase("levels")
	s.erase("specials")
	if t.special != "":
		s.merge(data.specials[t.special], true)
	else:
		s.merge(base.levels[t.level - 1], true)
	s.name = data.specials[t.special].name if t.special != "" else base.name
	return s


## 지원 타워 강화: (x, y) 를 반경 안에 둔 지원 타워들의 효과. 같은 종류는 가장 높은 것 하나만
func aura_at(x: float, y: float, self_uid: int = -1) -> Dictionary:
	var a := {"atk_speed": 0.0, "unit_armor": 0.0, "dmg": 0.0, "range": 0.0, "star": 0.0, "magic_cdr": 0.0,
		"regen": 0.0, "respawn_cut": 0.0, "gold": 0.0, "haste": false}
	for sp in towers:
		if sp.type != "support" or sp.uid == self_uid:
			continue
		var s := raw_stats(sp)
		if dist(sp.x, sp.y, x, y) > num(s, "range") + 0.01:
			continue
		a.atk_speed = maxf(a.atk_speed, num(s, "atkSpeed"))
		a.unit_armor = maxf(a.unit_armor, num(s, "unitArmor"))
		a.dmg = maxf(a.dmg, num(s, "dmgBonus"))
		a.range = maxf(a.range, num(s, "rangeBonus"))
		a.magic_cdr = maxf(a.magic_cdr, num(s, "magicCdr"))
		a.regen = maxf(a.regen, num(s, "unitRegen"))
		a.respawn_cut = maxf(a.respawn_cut, num(s, "respawnCut"))
		a.gold = maxf(a.gold, num(s, "goldBonus"))
		if sp.haste_until > time:
			a.haste = true
		if s.has("starDmg"):
			var n := 0
			for o in towers:
				if o.type != "support" and dist(sp.x, sp.y, o.x, o.y) <= num(s, "range") + 0.01:
					n += 1
			a.star = maxf(a.star, minf(num(s, "starMax"), n * num(s, "starDmg")))
	return a


func tower_stats(t: Tower) -> Dictionary:
	var s := raw_stats(t)
	if t.type == "support" or t.type == "barracks":
		return s
	var a := aura_at(t.x, t.y, t.uid)
	s.aura = a
	if s.has("interval"):
		var fast := maxf(2.0 if a.haste else 1.0, drum_mult if drum_until > time else 1.0)
		s.interval = snappedf(num(s, "interval") / (1.0 + a.atk_speed) / fast, 0.001)
	if s.has("damage"):
		s.damage = num(s, "damage") * (1.0 + a.dmg + a.star)
	if s.has("range") and a.range > 0:
		s.range = snappedf(num(s, "range") * (1.0 + a.range), 0.01)
	if t.type == "arrow" and has_card("arrow_rate") and s.has("interval"):
		s.interval = snappedf(num(s, "interval") / (1.0 + num(card_def("arrow_rate"), "rate")), 0.001)
	if t.type == "magic" and has_card("magic_dmg") and s.has("damage"):
		s.damage = num(s, "damage") * (1.0 + num(card_def("magic_dmg"), "dmg"))
	if s.has("ability") and t.type == "magic" and a.magic_cdr > 0:
		var ab: Dictionary = s.ability.duplicate()
		ab.cooldown = roundf(num(ab, "cooldown") * (1.0 - a.magic_cdr))
		s.ability = ab
	return s


## 다음 업그레이드: 1→2→3 단계, 3단계에서 특화 선택. 반환 {} = 더 없음
func upgrade_info(t: Tower) -> Dictionary:
	if t.special != "":
		return {}
	var base: Dictionary = data.towers[t.type]
	if t.level < 3:
		return {"kind": "level", "cost": int(base.levels[t.level].cost)}
	if not specials_on:
		return {}
	var opts := []
	for id in base.specials:
		var sp: Dictionary = data.specials[id]
		opts.append({"id": id, "name": sp.name, "cost": int(sp.cost), "desc": sp.desc, "ability": sp.get("ability"), "color": sp.color})
	return {"kind": "special", "options": opts}


func build(type: String, tx: int, ty: int) -> Tower:
	if result != null or not can_build_at(tx, ty) or not can_afford(type):
		return null
	var cost := build_cost(type)
	var t := Tower.new()
	t.uid = next_uid()
	t.type = type
	t.tx = tx
	t.ty = ty
	t.x = tx + 0.5
	t.y = ty + 0.5
	t.invested = cost
	gold -= cost
	towers.append(t)
	if type == "barracks":
		t.rally = find_rally(t)
		sync_barracks(t)
	emit({"type": "build", "tower": t})
	return t


func upgrade(id: int) -> bool:
	var t := tower_by_uid(id)
	if t == null or result != null:
		return false
	var info := upgrade_info(t)
	if info.is_empty() or info.kind != "level" or gold < info.cost:
		return false
	gold -= info.cost
	t.invested += info.cost
	t.level += 1
	if t.type == "barracks":
		sync_barracks(t)
	emit({"type": "upgrade", "tower": t, "special": false})
	return true


func specialize(id: int, special_id: String) -> bool:
	var t := tower_by_uid(id)
	if t == null or result != null:
		return false
	var info := upgrade_info(t)
	if info.is_empty() or info.kind != "special":
		return false
	var opt = null
	for o in info.options:
		if o.id == special_id:
			opt = o
	if opt == null or gold < opt.cost:
		return false
	gold -= opt.cost
	t.invested += opt.cost
	t.special = special_id
	t.ability_cd = 2.0
	if t.type == "barracks":
		sync_barracks(t)
	emit({"type": "upgrade", "tower": t, "special": true})
	return true


func sell_value(t: Tower) -> int:
	return int(floor(t.invested * num(data.economy, "sellRefund")))


func sell(id: int) -> bool:
	var t := tower_by_uid(id)
	if t == null or result != null:
		return false
	gold += sell_value(t)
	for u in t.units.duplicate():
		kill_unit(u, true)
	towers.erase(t)
	emit({"type": "sell", "tower": t})
	return true


# ---------------- 병영 / 유닛 ----------------
func find_rally(t: Tower) -> Dictionary:
	var rr := num(data.towers.barracks, "rallyRange")
	var best = null
	var bd := INF
	for s in path_samples:
		if not is_stand_tile(floori(s.x), floori(s.y)):
			continue
		var d := dist(t.x, t.y, s.x, s.y)
		if d < bd:
			bd = d
			best = s
	if best == null:
		best = snap_to_path(t.x, t.y)
		bd = dist(t.x, t.y, best.x, best.y)
	return {"x": best.x, "y": best.y, "in_range": bd <= rr, "manual": false}


func barracks_unit_info(t: Tower) -> Dictionary:
	if t.special != "":
		var sp: Dictionary = data.specials[t.special]
		return {"unit": sp.unit, "count": int(sp.count)}
	var lv: Dictionary = data.towers.barracks.levels[t.level - 1]
	return {"unit": lv.unit, "count": int(lv.count)}


func sync_barracks(t: Tower) -> void:
	var info := barracks_unit_info(t)
	# 기존 유닛은 새 병종으로 교체 (현재 위치 유지, 체력 회복)
	var old: Array = t.units.duplicate()
	t.units = []
	for i in range(info.count):
		var prev: Unit = old[i] if i < old.size() else null
		var alive_prev := prev != null and not prev.dead
		var u := make_unit(info.unit, t.uid, prev.x if alive_prev else t.x, prev.y if alive_prev else t.y)
		u.slot = i
		u.moving = prev == null or prev.dead or prev.moving  # 새로 나온 병사는 집결지에 먼저 도착한 뒤 싸움
		_set_soldier_home(u, t.rally.x, t.rally.y)
		if prev != null and prev.dead:
			u.dead = true
			u.respawn_at = prev.respawn_at
		t.units.append(u)
		units.append(u)
	for u in old:
		kill_unit(u, true)


## 병사 자리: 집결지 + 대형 간격, 길 밖으로 나가면 가장 가까운 길 위로
func _set_soldier_home(u: Unit, rx: float, ry: float) -> void:
	var p := snap_to_path(rx + FORMATION[u.slot].x, ry + FORMATION[u.slot].y)
	if p.is_empty():
		p = {"x": rx, "y": ry}
	u.home_x = p.x
	u.home_y = p.y


## 집결지(웨이 포인트)로 실제 갈 자리: 병영 사거리 안의 길 위. 누른 곳이 길이 아니거나 타워·조형물 위면
## 가장 가까운 길 위 자리로 옮김. 누른 곳이 사거리 밖이거나 사거리 안에 길이 없으면 {}
func rally_spot(t: Tower, x: float, y: float) -> Dictionary:
	if t == null or t.type != "barracks" or not in_bounds(floori(x), floori(y)):
		return {}
	var rr := num(data.towers.barracks, "rallyRange")
	if dist(t.x, t.y, x, y) > rr:
		return {}
	return snap_to_path(x, y, t.x, t.y, rr)


func can_rally_at(t: Tower, x: float, y: float) -> bool:
	return not rally_spot(t, x, y).is_empty()


func set_rally(id: int, x: float, y: float) -> bool:
	var t := tower_by_uid(id)
	if result != null:
		return false
	var sp := rally_spot(t, x, y)
	if sp.is_empty():
		return false
	x = sp.x
	y = sp.y
	t.rally = {"x": x, "y": y, "in_range": true, "manual": true}
	for u in t.units:
		_set_soldier_home(u, x, y)
		for e in u.engaged:
			if e.blocked_by == u:
				e.blocked_by = null
		u.engaged = []
		u.moving = true  # 새 집결지에 먼저 도착
		if has_card("rally_guard"):
			u.shield = 99999.0
			u.shield_until = time + num(card_def("rally_guard"), "duration")
	emit({"type": "rally", "tower": t, "x": x, "y": y})
	return true


func make_unit(kind: String, owner_uid: int, x: float, y: float) -> Unit:
	var def: Dictionary = data.units[kind]
	var u := Unit.new()
	u.uid = next_uid()
	u.kind = kind
	u.def = def
	u.owner = owner_uid
	u.x = x
	u.y = y
	u.home_x = x
	u.home_y = y
	u.hp = num(def, "hp")
	u.max_hp = u.hp
	return u


func kill_unit(u: Unit, remove: bool) -> void:
	for e in u.engaged:
		if e.blocked_by == u:
			e.blocked_by = null
	u.engaged = []
	if remove:
		u.removed = true
		units.erase(u)
		return
	u.dead = true
	u.hp = 0
	var respawn := num(u.def, "respawn") if u.kind == "cat" else num(data.towers.barracks, "respawn")
	var owner := tower_by_uid(u.owner) if u.owner >= 0 else null
	if owner != null:
		respawn *= 1.0 - aura_at(owner.x, owner.y).respawn_cut  # 치료소: 부활 시간 단축
	u.respawn_at = time + respawn
	emit({"type": "unitDeath", "unit": u})


## 영웅 고양이 이동: 언제든, 쿨타임 없음. 길 위에만 설 수 있어서, 길 밖·타워·조형물을 누르면 가장 가까운 길 위로
func move_cat(x: float, y: float) -> bool:
	if result != null or not in_bounds(floori(x), floori(y)):
		return false
	var sp := snap_to_path(x, y)
	if sp.is_empty():
		return false
	x = sp.x
	y = sp.y
	var c := cat
	c.home_x = x
	c.home_y = y
	for e in c.engaged:
		if e.blocked_by == c:
			e.blocked_by = null
	c.engaged = []
	c.moving = true
	emit({"type": "catMove", "x": x, "y": y})
	return true


# ---------------- 웨이브 ----------------
## 이번 웨이브에서 아직 남은 적 (안 나온 적 + 살아 있는 적)
func wave_left() -> int:
	var n := spawn_queue.size()
	for e in enemies:
		if not e.dead and not e.leaked:
			n += 1
	return n


## 지금 맵에 살아 있는 보스 (체력이 가장 많이 남은 보스, 없으면 null)
func live_boss() -> Enemy:
	var best: Enemy = null
	for e in enemies:
		if e.boss and not e.dead and not e.leaked and (best == null or e.hp > best.hp):
			best = e
	return best


func early_bonus() -> int:
	if phase != "prep" or prep_timer == null:
		return 0
	return int(ceil(prep_timer) * (early_gold if early_gold >= 0 else float(data.economy.earlyCallGoldPerSec)))


func start_wave() -> bool:
	if phase != "prep" or result != null or wave_index >= total_waves() or not card_offer.is_empty():
		return false
	var bonus := early_bonus()
	if bonus > 0:
		gold += bonus
		emit({"type": "earlyBonus", "gold": bonus})
	if is_endless() and wave_index >= waves.size():
		waves.append(wave_source.call(wave_index + 1))
	var wave: Dictionary = waves[wave_index]
	wave_index += 1
	phase = "wave"
	prep_timer = null
	wave_time = 0.0
	var q := []
	var path_count := paths.size()
	var n := 0
	for g in wave.groups:
		for i in range(int(g[1])):
			q.append({"t": float(g[3]) + i * float(g[2]), "enemy": g[0], "path": n % path_count})
			n += 1
	q.sort_custom(func(a, b): return a.t < b.t)
	spawn_queue = q
	wave_total = q.size()
	var tw := []
	for t in towers:
		tw.append((t.special if t.special != "" else t.type) + ("" if t.special != "" else " Lv%d" % t.level))
	cur_log = {"wave": wave_index, "gold_start": gold, "lives_start": lives, "lives_lost": 0, "towers": tw, "cat_deaths": 0, "items": []}
	emit({"type": "waveStart", "wave": wave_index})
	# 생선 가게: 웨이브 시작마다 골드
	var fish_gold := 0
	for t in towers:
		if t.special == "fish":
			fish_gold += int(data.specials.fish.waveGold)
	if fish_gold > 0:
		gold += fish_gold
		emit({"type": "fishGold", "gold": fish_gold})
	return true


func spawn(s: Dictionary) -> Enemy:
	var def: Dictionary = data.enemies[s.enemy]
	var growth := hp_growth if hp_growth > 0 else num(data.economy, "enemyHpGrowthPerWave")
	var hp := num(def, "hp") * pow(growth, wave_index - 1) * (boss_hp_mult if bool(def.get("boss", false)) else hp_mult)
	var pi: int = int(s.path)
	var path := paths[pi]  # 공중 유닛도 정해진 길을 따라 이동 (길막기만 무시)
	var e := Enemy.new()
	e.uid = next_uid()
	e.type = s.enemy
	e.def = def
	e.hp = hp
	e.max_hp = hp
	e.speed = num(def, "speed")
	e.armor = num(def, "armor")
	e.reward = num(def, "reward")
	e.life_damage = int(num(def, "lifeDamage"))
	e.flying = bool(def.get("flying", false))
	e.boss = bool(def.get("boss", false))
	e.path = path
	e.path_index = pi
	e.x = path.pts[0].x
	e.y = path.pts[0].y
	enemies.append(e)
	emit({"type": "spawn", "enemy": e})
	return e


# ---------------- 피해 ----------------
func eff_armor(e: Enemy) -> float:
	return maxf(0.0, e.armor - (e.shred if e.shred_until > time else 0.0))


func dmg_mult(e: Enemy) -> float:
	var stag := 0.0
	if duel != null and duel.boss == e and duel.stagger_until > duel.t:
		stag = num(data.duel, "staggerBonus")
	return 1.0 + (e.vuln if e.vuln_until > time else 0.0) + (e.expose if e.expose_until > time else 0.0) \
		+ (e.mark if e.mark_until > time else 0.0) + stag


func damage(e: Enemy, amount: float, type: String, opts: Dictionary = {}) -> float:
	if e.dead:
		return 0.0
	var amt := maxf(1.0, amount - eff_armor(e)) if type == "physical" else amount
	amt *= dmg_mult(e)
	e.hp -= amt
	var ex := num(opts, "execute")
	if ex > 0 and not e.boss and e.hp > 0 and e.hp <= e.max_hp * ex:
		e.hp = 0
		emit({"type": "execute", "enemy": e})
	if e.hp <= 0:
		kill_enemy(e)
	return amt


func kill_enemy(e: Enemy) -> void:
	if e.dead:
		return
	e.dead = true
	var mult: float = 1.0 + aura_at(e.x, e.y).gold
	# 생선 가게 ★ 축복: 반경 안 처치 골드 2배
	for t in towers:
		if t.special != "fish" or not (t.bless_until > time):
			continue
		var s := raw_stats(t)
		if dist(t.x, t.y, e.x, e.y) <= num(s, "range") + 0.01:
			mult = maxf(mult, (1.0 + num(s, "goldBonus")) * num(s.ability, "goldMult"))
	var g := int(roundf(e.reward * mult * kill_gold_mult))
	gold += g
	if e.blocked_by != null:
		release(e)
	emit({"type": "kill", "enemy": e, "gold": g})


## 아군 유닛이 피해를 받음: 지원 타워 방어력 + 보호막 먼저 깎임
func unit_armor(u: Unit) -> float:
	return num(u.def, "armor") + aura_at(u.x, u.y).unit_armor


func hurt_unit(u: Unit, amount: float) -> float:
	if u.shield > 0 and u.shield_until > time:
		var take := minf(u.shield, amount)
		u.shield -= take
		amount -= take
	u.hp -= amount
	return amount


func release(e: Enemy) -> void:
	var u := e.blocked_by
	if u != null:
		u.engaged.erase(e)
	e.blocked_by = null


func stun(e: Enemy, dur: float, frozen: bool = false) -> void:
	e.stun_until = maxf(e.stun_until, time + dur)
	if frozen:
		e.frozen_until = maxf(e.frozen_until, time + dur)


func enemies_near(x: float, y: float, r: float, air: bool) -> Array:
	var out := []
	for e in enemies:
		if e.dead or (e.flying and not air):
			continue
		if dist(x, y, e.x, e.y) <= r:
			out.append(e)
	return out


func area_damage(x: float, y: float, r: float, amount: float, type: String, air: bool, extra: Dictionary = {}) -> Array:
	var list := enemies_near(x, y, r, air)
	for e in list:
		apply_hit(e, amount, type, extra)
	return list


## 피해 + 부가 효과
func apply_hit(e: Enemy, amount: float, type: String, fx: Dictionary = {}) -> void:
	if num(fx, "stun") > 0:
		stun(e, num(fx, "stun"))
	if num(fx, "armorShred") > 0:
		e.shred = maxf(e.shred if e.shred_until > time else 0.0, num(fx, "armorShred"))
		e.shred_until = time + num(fx, "shredDuration")
	var curse = fx.get("curse")
	if curse is Dictionary:
		e.slow_amt = maxf(e.slow_amt if e.slow_until > time else 0.0, num(curse, "slow"))
		e.slow_until = time + num(curse, "duration")
		e.vuln = num(curse, "vuln")
		e.vuln_until = time + num(curse, "duration")
	damage(e, amount, type, fx)


## 적이 가장 많이 모인 지점 (사거리 안). 반환 {} = 없음
func densest(cx: float, cy: float, rng_r: float, r: float, air: bool) -> Dictionary:
	var best: Enemy = null
	var bn := 0
	for e in enemies_near(cx, cy, rng_r, air):
		var n := enemies_near(e.x, e.y, r, air).size()
		if n > bn:
			bn = n
			best = e
	if best == null:
		return {}
	return {"x": best.x, "y": best.y, "n": bn}


## 성에 더 가까운 적 먼저 (같으면 먼저 나온 적: JS 의 안정 정렬과 같은 결과)
static func _ahead(a: Enemy, b: Enemy) -> bool:
	var ra := a.path.total - a.d
	var rb := b.path.total - b.d
	return ra < rb if ra != rb else a.uid < b.uid


func pick_targets(x: float, y: float, rng_r: float, air: bool, mode: String, count: int = 1) -> Array:
	var list := enemies_near(x, y, rng_r, air)
	if list.is_empty():
		return []
	if mode == "strongest":
		list.sort_custom(func(a, b): return a.hp > b.hp if a.hp != b.hp else a.uid < b.uid)
	else:
		list.sort_custom(func(a, b): return _ahead(a, b))
	return list.slice(0, maxi(1, count))


# ---------------- 타워 동작 ----------------
func update_tower(t: Tower, dt: float) -> void:
	var s := tower_stats(t)
	if t.type == "barracks":
		update_barracks(t, dt)
		return
	if t.type == "trap":
		update_traps(t, s)
		tick_ability(t, s, dt)
		return
	if t.type == "support":
		tick_ability(t, s, dt)
		return

	t.cd -= dt
	if t.cd <= 0:
		var targets := pick_targets(t.x, t.y, num(s, "range"), bool(s.get("air", false)), str(s.get("target", "first")), int(num(s, "multishot", 1)))
		if targets.size() > 0:
			t.cd = num(s, "interval")
			t.aim = atan2(targets[0].x - t.x, targets[0].y - t.y)
			var pk := str(s.get("projectile", ""))
			if pk == "beam":
				fire_beam(t, s, targets[0])
			elif pk == "torrent":
				fire_torrent(t, s, targets[0])
			else:
				for target in targets:
					fire_projectile(t, s, target)
		else:
			t.cd = 0

	var heal = s.get("heal")
	if heal is Dictionary:
		t.heal_cd -= dt
		if t.heal_cd <= 0:
			t.heal_cd = num(heal, "interval")
			var healed := []
			for u in units:
				if not u.dead and u.kind != "rock" and u.hp < u.max_hp and dist(t.x, t.y, u.x, u.y) <= num(s, "range"):
					u.hp = minf(u.max_hp, u.hp + num(heal, "amount"))
					healed.append(u)
			if healed.size() > 0:
				emit({"type": "heal", "tower": t, "units": healed})

	tick_ability(t, s, dt)


func tick_ability(t: Tower, s: Dictionary, dt: float) -> void:
	if not (s.get("ability") is Dictionary):
		return
	t.ability_cd -= dt
	# 보스전 중 보스 근처 타워는 능력을 아껴 둔다 (플레이어가 직접 발동)
	var held := duel != null and dist(t.x, t.y, duel.boss.x, duel.boss.y) <= num(s, "range") + 0.3
	if t.ability_cd <= 0 and not held and cast_ability(t, s, s.ability):
		t.ability_cd = num(s.ability, "cooldown")
	elif t.ability_cd < 0:
		t.ability_cd = 0


# ---------------- 함정 타워 ----------------
## 사거리 안 길 위에 덫을 고르게 깐다 (서로 0.8칸 이상 떨어지게)
func lay_traps(t: Tower, s: Dictionary) -> void:
	var rr := num(s, "range")
	var cand := path_samples.filter(func(p): return dist(t.x, t.y, p.x, p.y) <= rr)
	cand.sort_custom(func(a, b): return a.path < b.path if a.path != b.path else a.d < b.d)
	var picked := []
	var n := int(num(s, "traps"))
	if has_card("trap_plus"):
		n += int(num(card_def("trap_plus"), "traps"))
	var gap := 0.8
	# 길을 따라 고르게: 후보 목록을 n 등분해서 각 구간 가운데부터 고름
	for k in range(n):
		if cand.is_empty():
			break
		var idx := int(floor((k + 0.5) / n * cand.size()))
		for j in range(cand.size()):
			var c: Dictionary = cand[(idx + j) % cand.size()]
			var ok := true
			for p in picked:
				if dist(p.x, p.y, c.x, c.y) < gap:
					ok = false
					break
			if ok:
				picked.append(c)
				break
	var old: Array = t.traps
	t.traps = []
	for i in range(picked.size()):
		t.traps.append({"id": i, "x": picked[i].x, "y": picked[i].y, "ready_at": old[i].ready_at if i < old.size() else 0.0})
	t.trap_key = "%d:%s" % [t.level, t.special]
	emit({"type": "traps", "tower": t})


func update_traps(t: Tower, s: Dictionary) -> void:
	if t.trap_key != "%d:%s" % [t.level, t.special]:
		lay_traps(t, s)
	var r := num(s, "trapRadius", 0.4)
	for tr in t.traps:
		if tr.ready_at > time:
			continue
		var list := enemies_near(tr.x, tr.y, r, bool(s.get("catchAir", false)))
		if list.is_empty():
			continue
		spring_trap(t, s, tr, list if s.get("multi", false) else [list[0]])


func is_rat(e: Enemy) -> bool:
	return bool(e.def.get("rat", false))


## 덫 발동
func spring_trap(t: Tower, s: Dictionary, tr: Dictionary, list: Array) -> void:
	tr.ready_at = time + num(s, "rearm")
	t.aim = atan2(tr.x - t.x, tr.y - t.y)
	if num(s, "splash") > 0:
		list = enemies_near(tr.x, tr.y, num(s, "splash"), false)
		emit({"type": "explode", "x": tr.x, "y": tr.y, "r": num(s, "splash"), "color": Color("ff7043")})
	for e in list:
		var dmg := num(s, "damage")
		var stp := num(s, "stop")
		if num(s, "ratStop") > 0 and is_rat(e):
			stp = num(s, "ratStop")
			dmg = num(s, "ratDamage")
			e.eating_until = time + num(s, "ratStop")
		if stp > 0 and not e.boss:
			stun(e, stp)
		elif stp > 0 and e.boss:
			stun(e, stp * 0.4)
		var slow = s.get("slow")
		if slow is Dictionary:
			e.slow_amt = maxf(e.slow_amt if e.slow_until > time else 0.0, num(slow, "amount"))
			e.slow_until = time + num(slow, "duration")
		var root = s.get("root")
		if root is Dictionary and e.type in root.types:
			stun(e, num(root, "duration"))
		if s.get("catchAir", false) and e.flying:
			ground_enemy(e, num(s, "ground"))
		if num(s, "knock") > 0 and not e.boss and num(e.def, "armor") == 0 and not e.flying:
			if e.blocked_by != null:
				release(e)
			e.d = maxf(0.0, e.d - num(s, "knock"))
		apply_hit(e, dmg, str(s.get("dmgType", "physical")), {"armorShred": num(s, "armorShred"), "shredDuration": num(s, "shredDuration")})
	emit({"type": "trap", "tower": t, "trap": tr, "special": t.special, "x": tr.x, "y": tr.y})


## 공중 적을 잠시 땅으로 떨어뜨림 (그물): 그동안 지상 적처럼 맞고 막힘
func ground_enemy(e: Enemy, dur: float) -> void:
	if not bool(e.def.get("flying", false)):
		return
	e.flying = false
	e.grounded_until = maxf(e.grounded_until, time + dur)
	stun(e, minf(1.0, dur))


func fire_projectile(t: Tower, s: Dictionary, target: Enemy) -> void:
	var p := Projectile.new()
	p.uid = next_uid()
	p.kind = str(s.get("projectile", "orb"))
	p.color = str(s.get("color", "#ffffff"))
	p.tower_uid = t.uid
	p.target = target
	p.x = t.x
	p.y = t.y
	p.sx = t.x
	p.sy = t.y
	p.tx = target.x
	p.ty = target.y
	p.speed = num(s, "projectileSpeed", 9)
	p.dmg = num(s, "damage")
	p.dmg_type = str(s.get("dmgType", "physical"))
	p.splash = num(s, "splash")
	p.splash_hits_air = bool(s.get("splashHitsAir", false)) or bool(s.get("air", false))
	p.stats = s
	projectiles.append(p)
	emit({"type": "shot", "tower": t, "projectile": p})


func fire_beam(t: Tower, s: Dictionary, first: Enemy) -> void:
	var hit := [first]
	var pts := [Vector2(t.x, t.y), Vector2(first.x, first.y)]
	var cur := first
	while hit.size() < int(num(s, "chain")):
		var next: Enemy = null
		var nd := 1.6
		for e in enemies:
			if e.dead or e in hit:
				continue
			var d := dist(cur.x, cur.y, e.x, e.y)
			if d < nd:
				nd = d
				next = e
		if next == null:
			break
		hit.append(next)
		pts.append(Vector2(next.x, next.y))
		cur = next
	var fly := []
	for e in hit:
		fly.append(e.flying)
	emit({"type": "beam", "tower": t, "pts": pts, "color": s.color, "fly": fly, "thick": false})
	for i in range(hit.size()):
		damage(hit[i], num(s, "damage") * pow(num(s, "chainFalloff"), i), "magic")


## 물줄기: 대상과, 대상 뒤쪽 길(밀려나는 구간)에 있는 적 모두 밀침
func fire_torrent(t: Tower, s: Dictionary, target: Enemy) -> void:
	var path := target.path
	var d0 := target.d
	var d1 := maxf(0.0, d0 - num(s, "push"))
	var sweep := []
	var d := d1
	while d <= d0 + 0.3:
		sweep.append(path.point_at(d))
		d += 0.25
	var pushed := []
	for e in enemies:
		if e.dead or (e.boss and e != target):
			continue
		if e.flying != target.flying:
			continue
		var near: bool = e == target
		if not near:
			for p in sweep:
				if dist(p.x, p.y, e.x, e.y) <= num(s, "pushWidth"):
					near = true
					break
		if near:
			pushed.append(e)
	var from := Vector2(target.x, target.y)
	for e in pushed:
		if e.blocked_by != null:
			release(e)
		e.d = maxf(0.0, e.d - (num(s, "push") * 0.4 if e.boss else num(s, "push")))
		var p: Dictionary = e.path.point_at(e.d)
		e.x = p.x
		e.y = p.y
	var spts := []
	for p in sweep:
		spts.append(Vector2(p.x, p.y))
	emit({"type": "torrent", "tower": t, "from": from, "pts": spts, "count": pushed.size()})
	for e in pushed:
		damage(e, num(s, "damage") if e == target else num(s, "damage") * 0.5, "magic")


func impact(p: Projectile) -> void:
	var s := p.stats
	var fx := {"stun": num(s, "stun"), "armorShred": num(s, "armorShred"), "shredDuration": num(s, "shredDuration"),
		"curse": s.get("curse"), "execute": num(s, "execute")}
	if p.kind == "fireball":
		var z := Zone.new()
		z.uid = next_uid()
		z.kind = "fire"
		z.x = p.x
		z.y = p.y
		z.r = num(s.zone, "radius")
		z.dps = num(s.zone, "dps")
		z.until = time + num(s.zone, "duration")
		z.burn = s.get("burn", {})
		zones.append(z)
		emit({"type": "zone", "kind": "fire", "x": p.x, "y": p.y, "r": z.r, "dur": num(s.zone, "duration")})
		if not p.target.dead:
			damage(p.target, p.dmg, "magic")
		return
	if p.splash > 0:
		area_damage(p.x, p.y, p.splash, p.dmg, p.dmg_type, p.splash_hits_air, fx)
		emit({"type": "explode", "x": p.x, "y": p.y, "r": p.splash, "color": Color("a1887f") if p.kind == "boulder" else Color("ffab40")})
		var src := tower_by_uid(p.tower_uid)
		if src != null and src.type == "cannon" and has_card("cannon_fire"):
			var cf := card_def("cannon_fire")
			var fz := Zone.new()
			fz.uid = next_uid()
			fz.kind = "fire"
			fz.x = p.x
			fz.y = p.y
			fz.r = p.splash * 0.8
			fz.dps = num(cf, "dps")
			fz.until = time + num(cf, "duration")
			zones.append(fz)
			emit({"type": "zone", "kind": "fire", "x": p.x, "y": p.y, "r": fz.r, "dur": num(cf, "duration")})
	elif not p.target.dead:
		apply_hit(p.target, p.dmg, p.dmg_type, fx)
		emit({"type": "hit", "projectile": p})


# ---------------- 특수 기술 ----------------
## focus: 보스전에서 플레이어가 지정한 대상 (없으면 자동으로 가장 효과적인 곳)
func cast_ability(t: Tower, s: Dictionary, a: Dictionary, focus: Enemy = null) -> bool:
	var spot := {}
	var list := []
	var F := {}
	if focus != null:
		F = {"x": focus.x, "y": focus.y, "n": 1}
	var rr := num(s, "range")
	match str(a.id):
		"arrowRain":
			spot = F if not F.is_empty() else densest(t.x, t.y, rr, num(a, "radius"), true)
			if spot.is_empty():
				return false
			for i in range(int(num(a, "ticks"))):
				pending.append({"at": time + 0.3 + i * 0.35, "kind": "area", "x": spot.x, "y": spot.y, "r": num(a, "radius"),
					"dmg": num(a, "damage"), "dmg_type": "physical", "air": true, "fx": {}, "vis": "arrows"})
		"headshot":
			list = [focus] if focus != null else pick_targets(t.x, t.y, rr, true, "strongest", 1)
			if list.is_empty():
				return false
			spot = {"x": list[0].x, "y": list[0].y}
			emit({"type": "beam", "tower": t, "pts": [Vector2(t.x, t.y), Vector2(spot.x, spot.y)], "color": "#ffffff", "fly": [list[0].flying], "thick": true})
			damage(list[0], num(a, "damage"), "magic")
		"barrage":
			var cand := path_samples.filter(func(p): return dist(t.x, t.y, p.x, p.y) <= rr)
			if cand.is_empty() or enemies_near(t.x, t.y, rr, false).is_empty():
				return false
			var fc: Dictionary = F if not F.is_empty() else densest(t.x, t.y, rr, 1.5, false)
			if fc.is_empty():
				return false
			cand.sort_custom(func(p, q): return dist(p.x, p.y, fc.x, fc.y) < dist(q.x, q.y, fc.x, fc.y))
			cand = cand.slice(0, maxi(int(num(a, "shells")) * 2, 8))
			for k in range(int(num(a, "shells"))):
				var c: Dictionary = cand[rng.randi_range(0, cand.size() - 1)]
				pending.append({"at": time + 0.7 + k * 0.18, "kind": "area", "x": c.x, "y": c.y, "r": num(a, "radius"),
					"dmg": num(a, "damage"), "dmg_type": "physical", "air": true, "fx": {}, "vis": "shell"})
			spot = fc
		"shockwave", "quake":
			list = enemies_near(t.x, t.y, rr, false)
			if list.is_empty():
				return false
			for e in list:
				stun(e, num(a, "stun"))
				damage(e, num(a, "damage"), "magic" if a.id == "quake" else "physical")
			spot = {"x": t.x, "y": t.y, "r": rr}
		"meteor":
			spot = F if not F.is_empty() else densest(t.x, t.y, rr, num(a, "radius"), false)
			if spot.is_empty():
				return false
			pending.append({"at": time + 0.9, "kind": "meteor", "x": spot.x, "y": spot.y, "r": num(a, "radius"), "dmg": num(a, "damage"), "hits": num(a, "rockHits")})
		"blizzard":
			spot = F if not F.is_empty() else densest(t.x, t.y, rr, num(a, "radius"), true)
			if spot.is_empty():
				return false
			for e in enemies_near(spot.x, spot.y, num(a, "radius"), true):
				stun(e, num(a, "freeze"), true)
				damage(e, num(a, "damage"), "magic")
		"judgment":
			list = [focus] if focus != null else pick_targets(t.x, t.y, rr, true, "strongest", 1)
			if list.is_empty():
				return false
			list[0].expose = num(a, "expose")
			list[0].expose_until = time + num(a, "exposeDuration")
			spot = {"x": list[0].x, "y": list[0].y}
			damage(list[0], num(a, "damage"), "magic")
		"blackhole":
			spot = F if not F.is_empty() else densest(t.x, t.y, rr, num(a, "radius"), true)
			if spot.is_empty():
				return false
			var z := Zone.new()
			z.uid = next_uid()
			z.kind = "hole"
			z.x = spot.x
			z.y = spot.y
			z.r = num(a, "radius")
			z.dps = num(a, "dps")
			z.until = time + num(a, "duration")
			zones.append(z)
			for e in enemies_near(spot.x, spot.y, num(a, "radius"), true):
				if e.boss:
					continue
				if e.blocked_by != null:
					release(e)
				e.held_until = time + num(a, "duration")
				e.hold_x = spot.x
				e.hold_y = spot.y
		# ---- 함정 타워 ★ ----
		"spikeField":
			var spots: Array = t.traps.duplicate()
			if enemies_near(t.x, t.y, rr + 0.5, false).is_empty() or spots.is_empty():
				return false
			if not F.is_empty():
				spots.sort_custom(func(p, q): return dist(p.x, p.y, F.x, F.y) < dist(q.x, q.y, F.x, F.y))
			for p in spots.slice(0, int(num(a, "spots"))):
				var z := Zone.new()
				z.uid = next_uid()
				z.kind = "spike"
				z.x = p.x
				z.y = p.y
				z.r = num(a, "radius")
				z.dps = num(a, "dps")
				z.until = time + num(a, "duration")
				zones.append(z)
				emit({"type": "zone", "kind": "spike", "x": p.x, "y": p.y, "r": z.r, "dur": num(a, "duration")})
			spot = F if not F.is_empty() else {"x": t.x, "y": t.y, "r": rr}
		"stickyBomb":
			spot = F if not F.is_empty() else densest(t.x, t.y, rr, num(a, "radius"), false)
			if spot.is_empty():
				return false
			for e in enemies_near(spot.x, spot.y, num(a, "radius"), false):
				stun(e, num(a, "stun"))
		"skyNet":
			list = enemies_near(t.x, t.y, rr, true).filter(func(e): return e.flying)
			if list.is_empty():
				return false
			for e in list:
				ground_enemy(e, num(a, "ground"))
			spot = {"x": t.x, "y": t.y, "r": rr}
		"chainPop":
			var armed := false
			for tr in t.traps:
				if not enemies_near(tr.x, tr.y, 1.0, false).is_empty():
					armed = true
			if not armed:
				return false
			for tr in t.traps:
				spring_trap(t, s, tr, enemies_near(tr.x, tr.y, num(s, "splash", 1), false))
				tr.ready_at = time  # 터진 자리는 즉시 장전
			spot = {"x": t.x, "y": t.y, "r": rr}
		"cheeseFeast":
			# 큰 치즈: 반경 안 쥐를 모아 붙잡음 (보스는 짧게)
			var rats := enemies_near(t.x, t.y, rr + num(a, "radius"), false).filter(func(e): return is_rat(e) or e.boss)
			if rats.is_empty():
				return false
			spot = F if not F.is_empty() else densest(t.x, t.y, rr, num(a, "radius"), false)
			if spot.is_empty():
				spot = {"x": rats[0].x, "y": rats[0].y}
			var held := 0
			for e in enemies_near(spot.x, spot.y, num(a, "radius"), false):
				if e.boss:
					stun(e, num(a, "bossHold"))
					held += 1
					continue
				if not is_rat(e):
					continue
				if e.blocked_by != null:
					release(e)
				e.held_until = time + num(a, "hold")
				e.hold_x = spot.x
				e.hold_y = spot.y
				e.eating_until = time + num(a, "hold")
				held += 1
			if held == 0:
				return false
		# ---- 지원 타워 ★ ----
		"bigCheer":
			if enemies_near(t.x, t.y, rr + 3, true).is_empty():
				return false
			t.haste_until = time + num(a, "duration")
			spot = {"x": t.x, "y": t.y, "r": rr}
		"flare":
			var sr := num(s, "sight", rr)
			list = enemies_near(t.x, t.y, sr, true)
			if list.is_empty():
				return false
			for e in list:
				e.mark = num(a, "vuln")
				e.mark_until = time + num(a, "duration")
			spot = {"x": t.x, "y": t.y, "r": sr}
		"churu", "resonance":
			var allies := units.filter(func(u): return not u.dead and u.kind != "rock" and dist(t.x, t.y, u.x, u.y) <= rr + 0.01)
			var hurt := allies.any(func(u): return u.hp < u.max_hp * 0.7)
			var charge: bool = a.id == "resonance" and towers.any(func(o): return o != t and o.ability_cd > 3 and o.type != "support" and dist(t.x, t.y, o.x, o.y) <= rr + 0.01)
			if not hurt and not charge:
				return false
			if a.id == "resonance" and not charge:
				return false
			if a.id == "churu":
				for u in allies:
					u.hp = u.max_hp
					u.shield = maxf(u.shield if u.shield_until > time else 0.0, num(a, "shield"))
					u.shield_until = time + num(a, "shieldTime")
				if allies.size() > 0:
					emit({"type": "heal", "tower": t, "units": allies})
			if a.id == "resonance":
				for o in towers:
					if o != t and o.type != "support" and dist(t.x, t.y, o.x, o.y) <= rr + 0.01:
						o.ability_cd = 0
			spot = {"x": t.x, "y": t.y, "r": rr}
		"jackpot":
			if phase != "wave" or t.bless_wave == wave_index or enemies.size() < 4:
				return false
			t.bless_wave = wave_index
			t.bless_until = time + num(a, "duration")
			spot = {"x": t.x, "y": t.y, "r": rr}
		_:
			return false
	var r := num(a, "radius")
	if r <= 0:
		r = num(spot, "r", 1.0)
	var dur := num(a, "duration")
	if dur <= 0:
		dur = num(a, "freeze")
	emit({"type": "ability", "tower": t, "id": a.id, "name": a.name, "x": spot.x, "y": spot.y, "r": r, "dur": dur})
	return true


func run_pending() -> void:
	var now := time
	var due := pending.filter(func(p): return p.at <= now)
	if due.is_empty():
		return
	pending = pending.filter(func(p): return p.at > now)
	for p in due:
		if p.kind == "bombard":
			_land_bombard(p.item)
		elif p.kind == "area":
			area_damage(p.x, p.y, p.r, p.dmg, p.dmg_type, p.air, p.fx)
			emit({"type": "explode", "x": p.x, "y": p.y, "r": p.r, "color": Color("d7ccc8") if p.vis == "arrows" else Color("ffab40"), "arrows": p.vis == "arrows"})
		elif p.kind == "meteor":
			area_damage(p.x, p.y, p.r, p.dmg, "magic", false, {})
			emit({"type": "explode", "x": p.x, "y": p.y, "r": p.r, "color": Color("ff5722"), "big": true})
			# 운석이 길을 막는다
			var best = null
			var bd := INF
			for s in path_samples:
				var d := dist(s.x, s.y, p.x, p.y)
				if d < bd:
					bd = d
					best = s
			var rock := Unit.new()
			rock.uid = next_uid()
			rock.kind = "rock"
			rock.def = {"cap": 99, "armor": 0}
			rock.x = best.x
			rock.y = best.y
			rock.home_x = best.x
			rock.home_y = best.y
			rock.hp = p.hits
			rock.max_hp = p.hits
			units.append(rock)
			emit({"type": "rock", "unit": rock})


# ---------------- 병영 유닛 / 고양이 ----------------
func update_barracks(t: Tower, _dt: float) -> void:
	for u in t.units:
		if u.dead and time >= u.respawn_at:
			u.dead = false
			u.hp = u.max_hp
			u.x = t.x
			u.y = t.y
			u.cd = 0
			u.moving = true  # 집결지로 먼저
			emit({"type": "respawn", "unit": u})


func update_unit(u: Unit, dt: float) -> void:
	var def := u.def
	if u.kind == "cat" and u.dead and time >= u.respawn_at:
		u.dead = false
		u.hp = u.max_hp
		u.x = u.home_x
		u.y = u.home_y
		emit({"type": "respawn", "unit": u})
	if u.dead or u.removed:
		return
	if duel != null and u == cat:
		return  # 보스전 중에는 플레이어가 직접 조작

	# 막고 있던 적 정리
	u.engaged = u.engaged.filter(func(e): return not e.dead and e.blocked_by == u)

	if u.kind == "rock":
		for e in enemies_near(u.x, u.y, 0.45, false):
			if e.blocked_by == null and e.held_until <= time:
				e.blocked_by = u
				u.engaged.append(e)
		return

	var guard := num(def, "guard", 1.0)
	var gx := u.home_x
	var gy := u.home_y
	# 이동 중인 유닛은 도착할 때까지 새 적을 잡지 않음
	var arrived := dist(u.x, u.y, u.home_x, u.home_y) < 0.15
	if u.moving and arrived:
		u.moving = false
	if not u.moving and u.engaged.size() < int(num(def, "cap", 1)):
		var cand: Enemy = null
		var cdist := INF
		for e in enemies:
			if e.dead or e.flying or e.blocked_by != null or e.held_until > time:
				continue
			var d := dist(gx, gy, e.x, e.y)
			if d <= guard and d < cdist:
				cdist = d
				cand = e
		if cand != null:
			cand.blocked_by = u
			u.engaged.append(cand)

	# 목표: 막고 있는 적 → 없으면 근처에서 다른 병사가 막은 적 지원 → 없으면 집결지
	var target: Enemy = u.engaged[0] if u.engaged.size() > 0 else null
	if target == null and not u.moving:
		var bd := guard
		for e in enemies:
			if e.dead or e.flying:
				continue
			var d := dist(gx, gy, e.x, e.y)
			if d <= bd:
				bd = d
				target = e
	var ranged := num(def, "range") > 1
	var mx := u.home_x
	var my := u.home_y
	if target != null and (not ranged or target.blocked_by == u):
		mx = target.x
		my = target.y
	var stop_at := 0.32 if target != null and (not ranged or target.blocked_by == u) else 0.02
	var dd := dist(u.x, u.y, mx, my)
	if dd > stop_at:
		var step := minf(dd - stop_at, num(def, "speed") * dt)
		u.x += (mx - u.x) / dd * step
		u.y += (my - u.y) / dd * step
		u.facing = atan2(mx - u.x, my - u.y)
		u.walking = true
	else:
		u.walking = false

	# 공격
	u.cd -= dt
	var atk: Enemy = null
	if ranged:
		atk = target if target != null and dist(u.x, u.y, target.x, target.y) <= num(def, "range") else null
		if atk == null:
			var near := enemies_near(u.x, u.y, num(def, "range"), bool(def.get("air", false)))
			near.sort_custom(func(a, b): return _ahead(a, b))
			atk = near[0] if near.size() > 0 else null
	elif target != null and dist(u.x, u.y, target.x, target.y) <= num(def, "range") + 0.12:
		atk = target
	if atk != null and u.cd <= 0:
		u.cd = num(def, "interval")
		u.facing = atan2(atk.x - u.x, atk.y - u.y)
		if ranged:
			var p := Projectile.new()
			p.uid = next_uid()
			p.kind = "arrow"
			p.color = str(def.get("color", "#ffffff"))
			p.target = atk
			p.x = u.x
			p.y = u.y
			p.sx = u.x
			p.sy = u.y
			p.tx = atk.x
			p.ty = atk.y
			p.h0 = 0.35
			p.speed = 12
			p.dmg = num(def, "damage")
			p.dmg_type = "physical"
			projectiles.append(p)
		elif num(def, "splash") > 0:
			area_damage(atk.x, atk.y, num(def, "splash"), num(def, "damage"), "physical", false, {})
		else:
			damage(atk, num(def, "damage"), "physical")
		emit({"type": "unitAttack", "unit": u, "target": atk})
	if u.cd < 0:
		u.cd = 0

	# 성기사 자가 치유, 고양이 회복
	var sh = def.get("selfHeal")
	if sh is Dictionary:
		u.heal_cd -= dt
		if u.heal_cd <= 0 and u.hp < u.max_hp * num(sh, "threshold"):
			u.heal_cd = num(sh, "cooldown")
			u.hp = minf(u.max_hp, u.hp + u.max_hp * num(sh, "pct"))
			emit({"type": "heal", "units": [u]})
	if num(def, "regen") > 0 and u.engaged.is_empty() and target == null:
		u.hp = minf(u.max_hp, u.hp + num(def, "regen") * dt)
	var ar: float = aura_at(u.x, u.y).regen  # 치료소
	if ar > 0 and u.hp < u.max_hp:
		u.hp = minf(u.max_hp, u.hp + ar * dt)


# ---------------- 보스전 (영웅 직접 조작) ----------------
## 보스가 영웅 고양이와 마주치면 시작. 영웅·보스는 실제 시간, 나머지는 느리게(slow).
## 끝: 보스 처치(win) / 시간 종료(timeout) / 고양이 쓰러짐(catDown) / 게임 종료(end)
func check_duel() -> void:
	var cfg = data.get("duel")
	if cfg == null or duel != null or result != null:
		return
	var c := cat
	if c.dead:
		return
	for e in enemies:
		if e.boss and not e.dead and not e.flying and e.duel_ready_at <= time and dist(c.x, c.y, e.x, e.y) <= num(cfg, "triggerRange"):
			start_duel(e)
			return


func start_duel(boss: Enemy) -> void:
	var cfg: Dictionary = data.duel
	var c := cat
	for e in c.engaged:
		if e != boss and e.blocked_by == c:
			e.blocked_by = null
	if boss.blocked_by != null and boss.blocked_by != c:
		release(boss)
	boss.blocked_by = c
	c.engaged = [boss]
	c.moving = false
	var d := Duel.new()
	d.boss = boss
	d.duration = num(cfg, "duration")
	d.slow = num(cfg, "slow")
	d.intro = num(cfg, "intro")
	d.intro_total = d.intro
	d.arena = {"x": boss.x, "y": boss.y, "r": num(cfg, "arenaRadius")}
	d.next_attack = num(cfg, "firstAttack")
	d.roared = boss.roared
	d.cheese_done = boss.cheese_done
	duel = d
	emit({"type": "duelStart", "boss": boss})


func end_duel(reason: String) -> void:
	var d := duel
	if d == null:
		return
	var b := d.boss
	var c := cat
	if not b.dead:
		if b.blocked_by == c:
			b.blocked_by = null
		b.duel_ready_at = time + num(data.duel, "retriggerDelay")
	c.engaged = c.engaged.filter(func(e): return e != b)
	var hp := snap_to_path(c.x, c.y)  # 보스전이 끝나면 가장 가까운 길 위로 돌아감
	c.home_x = hp.get("x", c.x)
	c.home_y = hp.get("y", c.y)
	c.moving = true
	c.walking = false
	duel = null
	emit({"type": "duelEnd", "reason": reason, "boss": b, "stats": d.stats})


## 이동 입력: 방향(키보드·조이스틱, 월드 좌표)
func duel_dir(dx: float, dy: float) -> void:
	if duel == null:
		return
	var l := Vector2(dx, dy).length()
	duel.dir = Vector2(dx, dy) / l if l > 1 else Vector2(dx, dy)
	if l > 0.01:
		duel.move_to = null


## 이동 입력: 목표 지점(탭)
func duel_move_to(x: float, y: float) -> void:
	if duel != null:
		duel.move_to = Vector2(x, y)
		duel.dir = Vector2.ZERO


## 평타 상태: { ready, next } (next = 다음 연속기 번호 0~2)
func duel_attack_state() -> Dictionary:
	if duel == null:
		return {}
	var a: Dictionary = data.duel.attack
	var n: int = (duel.combo + 1) % a.combo.size() if duel.t - duel.last_atk <= num(a, "comboWindow") else 0
	return {"ready": duel.intro <= 0 and duel.atk_ready_at <= duel.t and not cat.dead, "next": n}


## 평타: 누를 때마다 1타 → 2타 → 3타(강타) 연속기. 보스 쪽으로 살짝 파고들며 벤다
func duel_attack() -> bool:
	var st := duel_attack_state()
	if st.is_empty() or not st.ready:
		return false
	var d := duel
	var cfg: Dictionary = data.duel
	var a: Dictionary = cfg.attack
	var c := cat
	var b := d.boss
	var last_n: int = a.combo.size() - 1
	d.combo = st.next
	d.last_atk = d.t
	d.atk_ready_at = d.t + num(a, "cooldown") * (1.6 if d.combo == last_n else 1.0)
	var dx := b.x - c.x
	var dy := b.y - c.y
	var l := Vector2(dx, dy).length()
	if l == 0:
		l = 1
	var step := maxf(0.0, minf(num(a, "lunge"), l - num(cfg, "bossBody")))
	c.x += dx / l * step
	c.y += dy / l * step
	c.facing = atan2(dx, dy)
	var hit := dist(c.x, c.y, b.x, b.y) <= num(a, "reach")
	var dmg := 0.0
	if hit:
		dmg = damage(b, num(c.def, "damage") * num(cfg, "heroDamageMult") * float(a.combo[d.combo]) * hero_atk_mult(), "physical")
		d.stats.hero_damage += dmg
	emit({"type": "heroAttack", "unit": c, "target": b, "combo": d.combo, "last": d.combo == last_n, "hit": hit, "damage": dmg})
	emit({"type": "unitAttack", "unit": c, "target": b})
	return true


func duel_skill_state(id: String) -> Dictionary:
	if duel == null or not data.duel.skills.has(id):
		return {}
	var sk: Dictionary = data.duel.skills[id]
	var left := maxf(0.0, float(duel.cds.get(id, 0.0)) - duel.t)
	return {"id": id, "name": sk.name, "key": sk.key, "cooldown": num(sk, "cooldown"), "left": left,
		"ready": left <= 0 and not cat.dead and duel.intro <= 0}


## 전투의 함성: 공격 +30%
func hero_atk_mult() -> float:
	var m := 1.0 + (num(card_def("hero_atk"), "atk") if has_card("hero_atk") else 0.0)
	if duel != null and duel.atk_up_until > duel.t:
		return m + num(data.duel.skills.roar, "attackUp")
	return m


## 돌진(돌진 베기·방패 돌진) 방향: 이동 입력 → 탭 지점 → 보스 쪽
func duel_aim_dir(toward_boss: bool) -> Vector2:
	var d := duel
	var c := cat
	var v := d.dir
	if v == Vector2.ZERO and d.move_to != null:
		v = d.move_to - Vector2(c.x, c.y)
	if v == Vector2.ZERO:
		v = Vector2(d.boss.x - c.x, d.boss.y - c.y) if toward_boss else Vector2(c.x - d.boss.x, c.y - d.boss.y)
	var l := v.length()
	return v / l if l > 0 else Vector2(0, 1)


func duel_skill(id: String) -> bool:
	var st := duel_skill_state(id)
	if st.is_empty() or not st.ready:
		return false
	var d := duel
	var cfg: Dictionary = data.duel
	var sk: Dictionary = cfg.skills[id]
	var c := cat
	d.cds[id] = d.t + num(sk, "cooldown")
	if id == "spin":
		var mult := hero_atk_mult()
		for e in enemies_near(c.x, c.y, num(sk, "radius"), false):
			d.stats.hero_damage += damage(e, num(sk, "damage") * mult, "physical")
	elif id == "charge" or id == "dash":
		# 돌진 베기: 보스 쪽으로 파고들며 벰 / 방패 돌진: 입력 방향(없으면 보스 쪽)으로 방패를 앞세워 돌진
		var dir := duel_aim_dir(true)
		d.dash_x = dir.x
		d.dash_y = dir.y
		d.dash_until = d.t + num(sk, "time")
		d.dash_spd = num(sk, "distance") / num(sk, "time")
		d.dash_kind = id
		d.dash_hit = []
		if id == "dash":
			d.guard_until = d.t + num(sk, "guard")
		d.move_to = null
		c.facing = atan2(dir.x, dir.y)
	elif id == "roar":
		c.hp = minf(c.max_hp, c.hp + c.max_hp * num(sk, "healPct"))
		d.atk_up_until = d.t + num(sk, "buffTime")
		for u in units:
			if u != c and not u.dead and u.kind != "rock" and dist(u.x, u.y, c.x, c.y) <= num(sk, "radius"):
				u.hp = minf(u.max_hp, u.hp + u.max_hp * num(sk, "healPct"))
	emit({"type": "duelSkill", "id": id, "name": sk.name, "x": c.x, "y": c.y, "r": num(sk, "radius")})
	return true


## 보스를 사거리 안에 둔 특수 능력 타워 목록 (보스전 중 직접 발동)
func duel_towers() -> Array:
	var out := []
	if duel == null:
		return out
	for t in towers:
		var s := tower_stats(t)
		if not (s.get("ability") is Dictionary):
			continue
		if dist(t.x, t.y, duel.boss.x, duel.boss.y) > num(s, "range") + 0.3:
			continue
		out.append({"uid": t.uid, "name": s.ability.name, "tower": s.name, "ready": t.ability_cd <= 0, "left": maxf(0.0, t.ability_cd), "color": s.get("color", "#ffca28")})
	return out


func duel_tower_skill(id: int) -> bool:
	var d := duel
	var t := tower_by_uid(id)
	if d == null or t == null or d.intro > 0:
		return false
	var s := tower_stats(t)
	if not (s.get("ability") is Dictionary) or t.ability_cd > 0 or dist(t.x, t.y, d.boss.x, d.boss.y) > num(s, "range") + 0.3:
		return false
	if not cast_ability(t, s, s.ability, d.boss):
		return false
	t.ability_cd = num(s.ability, "cooldown")
	d.stats.tower_skills += 1
	return true


func update_duel(dt: float) -> void:
	var d := duel
	var cfg: Dictionary = data.duel
	var c := cat
	var b := d.boss
	if d.intro > 0:
		d.intro = maxf(0.0, d.intro - dt)
		c.walking = false
		c.facing = atan2(b.x - c.x, b.y - c.y)
		return
	d.t += dt
	if b.dead:
		end_duel("win")
		return
	if c.dead:
		end_duel("catDown")
		return
	if d.t >= d.duration:
		end_duel("timeout")
		return

	# 이동 (아레나 안, 보스 몸 안으로는 못 들어감)
	var spd := num(c.def, "speed") * num(cfg, "heroSpeedMult")
	var mv := Vector2.ZERO
	var dashing := d.dash_until > d.t
	if dashing:
		mv = Vector2(d.dash_x, d.dash_y)
		spd = d.dash_spd
	elif d.dir != Vector2.ZERO:
		mv = d.dir
	elif d.move_to != null:
		var tv: Vector2 = d.move_to - Vector2(c.x, c.y)
		var tl := tv.length()
		if tl < 0.06:
			d.move_to = null
		else:
			mv = tv / tl
			spd = minf(spd, tl / dt)
	if mv != Vector2.ZERO:
		var nx := c.x + mv.x * spd * dt
		var ny := c.y + mv.y * spd * dt
		var ax: float = nx - d.arena.x
		var ay: float = ny - d.arena.y
		var al := Vector2(ax, ay).length()
		if al > d.arena.r:
			nx = d.arena.x + ax / al * d.arena.r
			ny = d.arena.y + ay / al * d.arena.r
		var bx := nx - b.x
		var by := ny - b.y
		var bl := Vector2(bx, by).length()
		var core := num(cfg, "bossBody")
		if bl < core:
			if bl == 0:
				bl = 0.001
			nx = b.x + bx / bl * core
			ny = b.y + by / bl * core
		c.x = clampf(nx, 0.2, cols - 0.2)
		c.y = clampf(ny, 0.2, rows - 0.2)
		c.walking = true
	else:
		c.walking = false
	if not dashing:
		c.facing = atan2(b.x - c.x, b.y - c.y)
	c.home_x = c.x
	c.home_y = c.y

	# 돌진 중 부딪힘: 돌진 베기는 지나가는 적을 벰, 방패 돌진은 보스를 밀치고 멈춤
	if dashing:
		var sk: Dictionary = cfg.skills[d.dash_kind]
		var reach := num(sk, "width") if d.dash_kind == "charge" else num(cfg, "bossBody") + 0.25
		for e in enemies_near(c.x, c.y, reach, false):
			if e in d.dash_hit:
				continue
			d.dash_hit.append(e)
			var dealt := damage(e, num(sk, "damage") * hero_atk_mult(), "physical")
			d.stats.hero_damage += dealt
			emit({"type": "duelDashHit", "kind": d.dash_kind, "x": e.x, "y": e.y, "boss": e == b})
			if d.dash_kind == "dash" and e == b:
				var pv := Vector2(b.x - c.x, b.y - c.y)
				var pl := pv.length()
				if pl == 0:
					pl = 1
				var nb := Vector2(b.x, b.y) + pv / pl * num(sk, "push")
				var ov := nb - Vector2(d.arena.x, d.arena.y)
				var lim: float = d.arena.r - 0.6
				if ov.length() > lim:
					nb = Vector2(d.arena.x, d.arena.y) + ov.normalized() * lim
				b.x = nb.x
				b.y = nb.y
				d.dash_until = d.t

	# 자동 공격 설정: 고양이 평타 / 주변 타워 능력
	if duel_opts.auto_hero and d.atk_ready_at <= d.t and dist(c.x, c.y, b.x, b.y) <= num(cfg.attack, "reach") + num(cfg.attack, "lunge"):
		duel_attack()
	if duel_opts.auto_towers:
		for x in duel_towers():
			if x.ready:
				duel_tower_skill(x.uid)

	# 분노의 포효: 체력 절반 아래로 처음 내려가면 공격 +30% + 부하 생쥐 소환
	var roar = cfg.get("roar")
	if not d.roared and roar is Dictionary and b.hp <= b.max_hp * num(roar, "hpPct"):
		d.roared = true
		b.roared = true
		b.rage = num(roar, "attackUp")
		for ri in range(int(num(roar, "count"))):
			summon_near(b, roar.summon, ri)
		d.next_attack = maxf(d.next_attack, num(roar, "warn"))
		emit({"type": "duelRoar", "boss": b, "name": roar.name})
	# 치즈 먹기: 체력이 아주 낮으면 한 번, 잠시 뒤 회복 (그 사이 약점이 되면 못 먹음)
	var ch = cfg.get("cheese")
	if not d.cheese_done and ch is Dictionary and b.hp <= b.max_hp * num(ch, "hpPct") and d.eat == null:
		d.cheese_done = true
		b.cheese_done = true
		d.eat = {"at": d.t + num(ch, "warn")}
		d.next_attack = maxf(d.next_attack, num(ch, "warn") + 0.4)
		emit({"type": "duelCheese", "boss": b, "name": ch.name, "phase": "start"})
	if d.eat != null and d.eat.at <= d.t:
		var ok := d.stagger_until <= d.t
		if ok:
			b.hp = minf(b.max_hp, b.hp + b.max_hp * num(ch, "healPct"))
		d.eat = null
		emit({"type": "duelCheese", "boss": b, "name": ch.name, "phase": "eat" if ok else "stopped"})

	# 보스 공격: 예고 원 → 잠시 뒤 피해. 대지 강타·박치기 돌진은 치고 나면 약점 노출
	if d.stagger_until <= d.t and d.eat == null:
		d.next_attack -= dt
	if d.next_attack <= 0:
		var pat: Array = cfg.pattern
		var p: Dictionary = pat[d.attack_n % pat.size()]
		d.attack_n += 1
		var spots := []
		var tgt := str(p.target)
		if tgt == "self":
			spots.append(Vector2(b.x, b.y))
		elif tgt == "scatter":
			spots.append(Vector2(c.x, c.y))
			var cnt := int(num(p, "count"))
			for si in range(1, cnt):
				var ang := float(si) / (cnt - 1) * PI * 2.0 + d.t
				var rr := num(p, "spread") * (0.6 + 0.4 * float((si * 37) % 10) / 10.0)
				spots.append(Vector2(c.x + cos(ang) * rr, c.y + sin(ang) * rr))
		elif tgt == "line":
			# 보스 → 고양이 방향으로 아레나 끝까지 한 줄
			var lv := Vector2(c.x - b.x, c.y - b.y)
			var ll := lv.length()
			if ll == 0:
				ll = 1
			var len := minf(d.arena.r * 1.6, ll + 1.2)
			var li := 1
			while li * num(p, "radius") * 1.4 <= len:
				spots.append(Vector2(b.x, b.y) + lv / ll * li * num(p, "radius") * 1.4)
				li += 1
		else:
			spots.append(Vector2(c.x, c.y))
		var group := {"hit": false}
		for k in range(spots.size()):
			var sp: Vector2 = spots[k]
			var atk := {"id": p.id, "name": p.name, "x": sp.x, "y": sp.y, "r": num(p, "radius"), "start": d.t,
				"at": d.t + num(p, "warn") + (k * 0.12 if tgt == "scatter" else 0.0), "damage": num(p, "damage"),
				"weak": bool(p.get("weak", false)), "group": group, "first": k == 0, "last": k == spots.size() - 1,
				"line": spots if tgt == "line" else null}
			d.attacks.append(atk)
			emit({"type": "duelTelegraph", "attack": atk, "boss": b, "first": k == 0})
		d.next_attack = num(p, "interval")

	var keep := []
	for a in d.attacks:
		if a.at > d.t:
			keep.append(a)
			continue
		var hit: bool = not c.dead and not a.group.hit and dist(c.x, c.y, a.x, a.y) <= a.r and d.invuln_until <= d.t
		var taken := 0.0
		if hit:
			a.group.hit = true
			var raw: float = a.damage * (1.0 + b.rage) - unit_armor(c)
			if d.guard_until > d.t:
				raw *= 1.0 - num(cfg.skills.dash, "guardCut")  # 방패 돌진 중엔 피해 감소
			taken = maxf(1.0, raw)
			hurt_unit(c, taken)
			d.stats.hits += 1
			if c.hp <= 0:
				kill_unit(c, false)
		if a.last and a.line != null:  # 박치기 돌진: 줄 끝까지 달려감 (아레나 안)
			var ev := Vector2(a.x - d.arena.x, a.y - d.arena.y)
			var lim: float = d.arena.r - 0.6
			if ev.length() > lim:
				var np := Vector2(d.arena.x, d.arena.y) + ev.normalized() * lim
				b.x = np.x
				b.y = np.y
			else:
				b.x = a.x
				b.y = a.y
		if a.last:
			if a.weak:
				d.stagger_until = d.t + num(cfg, "staggerTime")  # 치고 나면 헐떡이며 약점 노출
			elif not a.group.hit and dist(c.x, c.y, b.x, b.y) <= num(cfg, "staggerRange"):
				d.stats.dodges += 1
				d.stagger_until = d.t + num(cfg, "staggerTime")
			if not a.group.hit and a.weak:
				d.stats.dodges += 1
		emit({"type": "duelImpact", "attack": a, "hit": hit, "dmg": taken, "guard": hit and d.guard_until > d.t,
			"stagger": a.last and d.stagger_until > d.t, "boss": b})
	d.attacks = keep


## 보스 곁에 부하 소환 (분노의 포효)
func summon_near(b: Enemy, type: String, i: int) -> Enemy:
	var e := spawn({"enemy": type, "path": b.path_index})
	e.d = maxf(0.0, b.d - 0.4 - i * 0.35)
	var p: Dictionary = e.path.point_at(e.d)
	e.x = p.x
	e.y = p.y
	return e


## 디버그: 고양이 바로 앞 길에 보스 소환
func debug_spawn_boss() -> Enemy:
	var c := cat
	var best = null
	var bd := INF
	for s in path_samples:
		var dd := dist(s.x, s.y, c.x, c.y)
		if dd < bd:
			bd = dd
			best = s
	if best == null:
		return null
	var e := spawn({"enemy": "boss", "path": best.path})
	e.d = maxf(0.0, best.d - 2.2)
	var p: Dictionary = e.path.point_at(e.d)
	e.x = p.x
	e.y = p.y
	e.duel_ready_at = 0
	return e


# ---------------- 메인 업데이트 ----------------
func update(dt: float) -> void:
	if result != null:
		return
	# 보스전: 영웅·보스는 실제 시간, 나머지 세계는 느리게. 등장 연출(intro) 동안은 세계가 멈춤
	if duel != null:
		update_duel(dt)
		if duel != null:
			dt *= 0.0 if duel.intro > 0 else duel.slow
	time += dt
	var eco: Dictionary = data.economy

	if phase == "prep" and prep_timer != null and card_offer.is_empty():
		prep_timer -= dt
		if prep_timer <= 0:
			prep_timer = 0.0
			start_wave()
	if phase == "wave":
		wave_time += dt
		while spawn_queue.size() > 0 and spawn_queue[0].t <= wave_time:
			spawn(spawn_queue.pop_front())

	# 적 이동 / 공격
	for i in range(enemies.size()):
		var e: Enemy = enemies[i]
		if e.dead:
			continue
		if e.blocked_by != null and (e.blocked_by.dead or e.blocked_by.removed):
			e.blocked_by = null
		if bool(e.def.get("flying", false)) and not e.flying and e.grounded_until <= time:  # 그물에서 풀려 다시 날아오름
			e.flying = true
			if e.blocked_by != null:
				release(e)
		var stunned := e.stun_until > time
		var held := e.held_until > time
		if held:
			var k := minf(1.0, dt * 4)
			e.x += (e.hold_x - e.x) * k
			e.y += (e.hold_y - e.y) * k
		elif not stunned and e.blocked_by == null:
			var slow := e.slow_amt if e.slow_until > time else 0.0
			e.d += e.speed * (1.0 - slow) * dt
			var p: Dictionary = e.path.point_at(e.d)
			# 블랙홀에서 풀린 적은 길로 부드럽게 복귀
			var kk := minf(1.0, dt * 8)
			e.x += (p.x - e.x) * kk
			e.y += (p.y - e.y) * kk
			if dist(e.x, e.y, p.x, p.y) < 0.05:
				e.x = p.x
				e.y = p.y
			e.dir_x = p.dx
			e.dir_y = p.dy
		if e.blocked_by != null and not stunned:
			var b := e.blocked_by
			e.dir_x = b.x - e.x
			e.dir_y = b.y - e.y
			e.atk_cd -= dt
			var in_duel := duel != null and duel.boss == e
			if not in_duel and e.atk_cd <= 0 and dist(e.x, e.y, b.x, b.y) <= 0.75 and num(e.def, "attack") > 0:
				e.atk_cd = num(e.def, "attackInterval")
				if b.kind == "rock":
					b.hp -= 1
				else:
					hurt_unit(b, maxf(1.0, num(e.def, "attack") - unit_armor(b)))
				emit({"type": "enemyAttack", "enemy": e, "unit": b})
				if b.hp <= 0:
					if b.kind == "rock":
						kill_unit(b, true)
						emit({"type": "rockBreak", "unit": b})
					else:
						if b.kind == "cat" and cur_log != null:
							cur_log.cat_deaths += 1
						kill_unit(b, false)
		# 화상
		if e.burn_until > time:
			damage(e, e.burn_rate * dt, "magic")
		if not e.dead and e.d >= e.path.total:
			e.dead = true
			e.leaked = true
			if e.blocked_by != null:
				release(e)
			lives = maxi(0, lives - e.life_damage)
			if cur_log != null:
				cur_log.lives_lost += e.life_damage
			emit({"type": "leak", "enemy": e})

	# 지속 지역 (불길, 블랙홀, 가시)
	zones = zones.filter(func(z): return z.until > time)
	for z in zones:
		for en in enemies_near(z.x, z.y, z.r, z.kind == "hole"):
			damage(en, z.dps * dt, "physical" if z.kind == "spike" else "magic")
			if z.kind == "fire" and not z.burn.is_empty() and en.burn_until <= time and not en.dead:
				en.burn_until = time + num(z.burn, "duration")
				en.burn_rate = en.max_hp * num(z.burn, "pct") / num(z.burn, "duration")

	for t in towers.duplicate():
		update_tower(t, dt)
	for u in units.duplicate():
		update_unit(u, dt)
	run_pending()
	check_duel()

	# 투사체
	for q in projectiles:
		if not q.target.dead:
			q.tx = q.target.x
			q.ty = q.target.y
		var dx: float = q.tx - q.x
		var dy: float = q.ty - q.y
		var ddd := sqrt(dx * dx + dy * dy)
		var step: float = q.speed * dt
		if ddd <= step:
			q.x = q.tx
			q.y = q.ty
			q.done = true
			impact(q)
		else:
			q.x += dx / ddd * step
			q.y += dy / ddd * step
	projectiles = projectiles.filter(func(q): return not q.done)
	enemies = enemies.filter(func(en): return not en.dead)

	if lives <= 0:
		finish_log()
		if duel != null:
			end_duel("end")
		result = {"win": false, "stars": 0}
		emit({"type": "end", "result": result})
		return
	if phase == "wave" and spawn_queue.is_empty() and enemies.is_empty():
		var bonus := int(eco.clearBonusBase) + wave_index * int(eco.clearBonusPerWave)
		gold += bonus
		emit({"type": "waveClear", "wave": wave_index, "gold": bonus})
		finish_log()
		if wave_index >= total_waves():
			var stars := 3 if lives >= start_lives else (2 if lives * 2 >= start_lives else 1)
			if duel != null:
				end_duel("win")
			result = {"win": true, "stars": stars}
			emit({"type": "end", "result": result})
		else:
			phase = "prep"
			prep_timer = prep_override if prep_override >= 0 else num(eco, "prepTime")
			var card_now := (wave_index % card_every == 0) if card_every > 0 else (data.cards.waves as Array).has(float(wave_index))
			if cards_on and card_now:
				offer_cards()


func finish_log() -> void:
	if cur_log == null:
		return
	cur_log.gold_end = gold
	log.append(cur_log)
	cur_log = null


func drain_events() -> Array:
	var ev := events
	events = []
	return ev


func log_text() -> String:
	var res := "진행 중"
	if result != null:
		res = ("승리 ★%d" % result.stars) if result.win else "패배"
	var lines := ["맵: %s | 결과: %s" % [map.name, res], "웨이브\t시작골드\t시작생명\t잃은생명\t고양이사망\t타워\t아이템"]
	for l in log:
		lines.append("%d\t%d\t%d\t%d\t%d\t%s\t%s" % [l.wave, l.gold_start, l.lives_start, l.lives_lost, l.cat_deaths, " / ".join(l.towers), " ".join(l.get("items", []))])
	return "\n".join(lines)
