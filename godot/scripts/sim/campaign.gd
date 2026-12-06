class_name Campaign
extends RefCounted
## 캠페인 (스토리 모드): 3장 × 10스테이지, 난이도 노멀/하드/하드코어. 화면과 무관한 규칙 (테스트 대상)
##
## - 스테이지 데이터: res://data/stages.json (balance.json 과 따로. 수치 편집기 저장과 섞이지 않게)
## - 열림 규칙: 같은 난이도에서 앞 스테이지를 깨면 다음이 열린다. 하드는 노멀로 깬 스테이지만, 하드코어는 하드로 깬 스테이지만.
## - 보상: 스테이지를 그 난이도로 처음 깨면 왕국 골드 (장이 높을수록 많이). 왕국 골드는 판이 끝나도 남는다.
## - 무한 디펜스: 마지막 스테이지를 그 난이도로 깨면 같은 난이도의 무한 디펜스가 열린다.

const PATH := "res://data/stages.json"
const REGION_REWARD := [1.0, 1.5, 2.0]

var data: Dictionary          # balance.json
var def: Dictionary           # stages.json
var save_file := ""           # "" = 저장 안 함 (테스트·봇)
# 진행: stars["1-3"]["hard"] = 2, crowns = 왕국 골드
var stars := {}
var crowns := 0
var endless_best := {}        # 난이도 → 무한 디펜스 최고 단계 (막아 낸 웨이브 수)


func _init(p_data: Dictionary, p_def: Dictionary = {}, p_save := "") -> void:
	data = p_data
	def = p_def if not p_def.is_empty() else load_def()
	save_file = p_save
	load_progress()


static func load_def() -> Dictionary:
	var f := FileAccess.open(PATH, FileAccess.READ)
	if f == null:
		push_error("스테이지 파일을 열 수 없어요: " + PATH)
		return {"stages": [], "regions": [], "maps": [], "difficulties": []}
	var parsed = JSON.parse_string(f.get_as_text())
	return parsed if parsed is Dictionary else {}


# ---------------- 데이터 ----------------
func stages() -> Array:
	return def.get("stages", [])


func stage(id: String) -> Dictionary:
	for s in stages():
		if s.id == id:
			return s
	return {}


func index_of(id: String) -> int:
	var list := stages()
	for i in range(list.size()):
		if list[i].id == id:
			return i
	return -1


func next_stage_id(id: String) -> String:
	var i := index_of(id)
	if i < 0 or i + 1 >= stages().size():
		return ""
	return stages()[i + 1].id


func regions() -> Array:
	return def.get("regions", [])


func region_stages(r: int) -> Array:
	return stages().filter(func(s): return int(s.region) == r)


func difficulties() -> Array:
	return def.get("difficulties", [])


func difficulty(id: String) -> Dictionary:
	for d in difficulties():
		if d.id == id:
			return d
	return difficulties()[0] if difficulties().size() > 0 else {"id": "normal", "name": "노멀", "hp": 1.0, "gold": 1.0, "lives": 1.0, "reward": 0}


func diff_index(id: String) -> int:
	var list := difficulties()
	for i in range(list.size()):
		if list[i].id == id:
			return i
	return 0


## 맵 정의: 스테이지 전용 맵(stages.json) → 없으면 balance.json 맵.
## 난이도에 판 크기(cols/rows)가 있으면 그 크기로 늘린 맵 (하드·하드코어는 더 큰 판, 더 긴 길)
func map_def(map_id: String, diff_id: String = "normal") -> Dictionary:
	var m: Dictionary = data.maps[0]
	var found := false
	for mm in def.get("maps", []):
		if mm.id == map_id:
			m = mm
			found = true
			break
	if not found:
		for mm in data.maps:
			if mm.id == map_id:
				m = mm
				break
	var sz := board_size(diff_id)
	return MapScale.scaled(m, sz.x, sz.y, int(data.grid.cols), int(data.grid.rows))


## 난이도별 판 크기 (칸 수). 난이도에 없으면 balance.json 의 grid (16×9)
func board_size(diff_id: String) -> Vector2i:
	var d := difficulty(diff_id)
	return Vector2i(int(d.get("cols", data.grid.cols)), int(d.get("rows", data.grid.rows)))


## 큰 판 보정: 길이 길고 지을 칸이 많아 쉬워지는 만큼 적 체력을 더 준다 (tools/calibrate_sizes.py 로 맞춤)
func size_hp(s: Dictionary, diff_id: String) -> float:
	return float(s.get("sizeHp", {}).get(diff_id, 1.0))


## TDGame.setup_run 에 넘길 설정
func battle_opts(id: String, diff_id: String = "normal", seed := 1) -> Dictionary:
	var s := stage(id)
	var d := difficulty(diff_id)
	var k := size_hp(s, diff_id)
	return {
		"waves": s.waves,
		"hp_mult": float(s.get("hp", 1.0)) * float(d.hp) * k,
		"boss_hp_mult": float(s.get("bossHp", 1.0)) * float(d.hp) * k,
		"hp_growth": float(s.get("growth", -1.0)),
		"towers": s.get("towers", []),
		"specials": bool(s.get("specials", true)),
		"cards_on": bool(s.get("cards", true)),
		"items": s.get("items", null),
		"start_gold": int(round(float(s.gold) * float(d.gold))),
		"start_lives": maxi(1, int(round(float(s.lives) * float(d.lives)))),
		"seed": seed,
	}


## 스테이지 판 만들기 (봇·테스트·화면 공용)
func make_game(id: String, diff_id: String = "normal", seed := 1) -> TDGame:
	var s := stage(id)
	var g := TDGame.new(data, "", map_def(s.map, diff_id))
	g.setup_run(battle_opts(id, diff_id, seed))
	return g


# ---------------- 진행 ----------------
func best_stars(id: String, diff_id: String) -> int:
	return int(stars.get(id, {}).get(diff_id, 0))


func is_cleared(id: String, diff_id: String) -> bool:
	return best_stars(id, diff_id) > 0


func is_unlocked(id: String, diff_id: String) -> bool:
	var i := index_of(id)
	if i < 0:
		return false
	var di := diff_index(diff_id)
	if di > 0 and not is_cleared(id, difficulties()[di - 1].id):
		return false
	return i == 0 or is_cleared(stages()[i - 1].id, diff_id)


func diff_unlocked(diff_id: String) -> bool:
	return is_unlocked(stages()[0].id, diff_id) if stages().size() > 0 else false


func reward_for(id: String, diff_id: String) -> int:
	var s := stage(id)
	var r := int(s.get("region", 0))
	return int(round(float(difficulty(diff_id).get("reward", 0)) * REGION_REWARD[clampi(r, 0, REGION_REWARD.size() - 1)]))


## 판 결과 반영 → { first_clear, crowns, unlocked_next, endless_unlocked }
func record(id: String, diff_id: String, result: Dictionary) -> Dictionary:
	var out := {"first_clear": false, "crowns": 0, "next": "", "endless_unlocked": false}
	if not bool(result.get("win", false)):
		return out
	var before := best_stars(id, diff_id)
	if before == 0:
		out.first_clear = true
		out.crowns = reward_for(id, diff_id)
		crowns += out.crowns
		if stages().size() > 0 and id == stages()[stages().size() - 1].id:
			out.endless_unlocked = true
	if not stars.has(id):
		stars[id] = {}
	stars[id][diff_id] = maxi(before, int(result.get("stars", 1)))
	out.next = next_stage_id(id)
	save_progress()
	return out


## 무한 디펜스: 그 난이도로 최종 스테이지를 깨면 열림
func endless_unlocked(diff_id: String) -> bool:
	return stages().size() > 0 and is_cleared(stages()[stages().size() - 1].id, diff_id)


func endless_cfg() -> Dictionary:
	return def.get("endless", {})


func make_endless(map_id: String, diff_id: String, seed := 1) -> TDGame:
	var g := TDGame.new(data, "", map_def(map_id, diff_id))
	Endless.new(endless_cfg(), seed).setup(g, difficulty(diff_id))
	return g


## 무한 디펜스 끝: cleared = 막아 낸 웨이브 수. 10단계마다 처음 넘으면 왕국 골드
## → { best, new_best, crowns }
func record_endless(diff_id: String, cleared: int) -> Dictionary:
	var before := int(endless_best.get(diff_id, 0))
	var step := maxi(1, int(endless_cfg().get("milestone", 10)))
	var got := 0
	var m := (before / step + 1) * step
	while m <= cleared:
		got += int(round(float(difficulty(diff_id).get("reward", 0)) * m / step))
		m += step
	crowns += got
	if cleared > before:
		endless_best[diff_id] = cleared
	save_progress()
	return {"best": maxi(before, cleared), "new_best": cleared > before, "crowns": got}


func total_stars() -> int:
	var n := 0
	for id in stars:
		for d in stars[id]:
			n += int(stars[id][d])
	return n


func unlock_all() -> void:
	for s in stages():
		stars[s.id] = {}
		for d in difficulties():
			stars[s.id][d.id] = maxi(1, best_stars(s.id, d.id))


func reset() -> void:
	stars = {}
	crowns = 0
	endless_best = {}
	save_progress()


func load_progress() -> void:
	if save_file == "" or not FileAccess.file_exists(save_file):
		return
	var f := FileAccess.open(save_file, FileAccess.READ)
	if f == null:
		return
	var p = JSON.parse_string(f.get_as_text())
	if p is Dictionary:
		stars = p.get("stars", {})
		crowns = int(p.get("crowns", 0))
		endless_best = p.get("endless", {})


func save_progress() -> void:
	if save_file == "":
		return
	var f := FileAccess.open(save_file, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify({"stars": stars, "crowns": crowns, "endless": endless_best}, " "))
