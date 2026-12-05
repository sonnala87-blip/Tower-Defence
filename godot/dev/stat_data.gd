extends RefCounted
## 수치 편집기의 규칙 (화면과 무관, 테스트 대상). 개발자 판 전용.
## - 그룹별 숫자 항목 목록 만들기, 값 바꾸기, balance.json 을 원래 모양 그대로 다시 쓰기

const DATA_PATH := "res://data/balance.json"

## 편집할 그룹: [id, 이름, data 의 키]. waves·maps·grid 는 따로(웨이브·맵 편집기)
const GROUPS := [
	["economy", "경제", "economy"],
	["towers", "타워", "towers"],
	["specials", "특화 타워", "specials"],
	["enemies", "적", "enemies"],
	["units", "유닛·고양이", "units"],
	["duel", "보스전", "duel"],
	["cards", "전장 카드", "cards"],
	["items", "상점 아이템", "items"],
]

const NAMES := {
	"damage": "피해", "interval": "공격 간격(초)", "range": "사거리(칸)", "cost": "비용", "hp": "체력",
	"speed": "속도", "armor": "방어", "reward": "처치 골드", "lifeDamage": "생명 피해", "splash": "범위",
	"startGold": "시작 골드", "lives": "생명", "clearBonusBase": "클리어 보너스", "clearBonusPerWave": "웨이브당 보너스",
	"earlyCallGoldPerSec": "일찍 부르기 골드/초", "prepTime": "준비 시간(초)", "sellRefund": "철거 환불 비율",
	"enemyHpGrowthPerWave": "웨이브당 적 체력 배수", "cooldown": "재사용(초)", "duration": "지속(초)",
	"stun": "기절(초)", "slow": "감속", "radius": "반경", "dps": "초당 피해", "respawn": "부활(초)",
	"traps": "덫 수", "rate": "비율", "dmg": "피해 비율", "atk": "공격 비율", "count": "개수",
	"projectileSpeed": "투사체 속도", "multishot": "동시 발사 수", "chain": "연쇄 수", "chainFalloff": "연쇄 감소",
	"armorShred": "방어 깎기", "shredDuration": "방어 깎기 지속(초)", "execute": "즉사 체력 비율", "expose": "받는 피해 증가",
	"exposeDuration": "받는 피해 증가 지속(초)", "vuln": "약점 배율", "freeze": "빙결(초)", "knock": "밀치기", "push": "밀기 거리",
	"pushWidth": "밀기 폭", "atkSpeed": "공격 속도 증가", "dmgBonus": "피해 증가", "rangeBonus": "사거리 증가",
	"goldBonus": "골드 보너스", "goldMult": "골드 배율", "waveGold": "웨이브 골드", "healPct": "회복 비율", "regen": "초당 회복",
	"unitArmor": "유닛 방어 증가", "unitRegen": "유닛 초당 회복", "respawnCut": "부활 시간 감소", "magicCdr": "마법 재사용 감소",
	"rallyRange": "집결지 거리", "sight": "시야", "attackInterval": "공격 간격(초)", "firstAttack": "첫 공격(초)",
	"heroDamageMult": "영웅 피해 배율", "heroSpeedMult": "영웅 속도 배율", "arenaRadius": "경기장 반경", "comboWindow": "연타 허용(초)",
	"attackUp": "공격 증가", "staggerBonus": "빈틈 피해 증가", "staggerTime": "빈틈(초)", "staggerRange": "빈틈 거리",
	"trapRadius": "덫 반경", "triggerRange": "발동 거리", "rearm": "재장전(초)", "spots": "자리 수", "shield": "보호막",
	"shieldTime": "보호막 지속(초)", "buffTime": "강화 지속(초)", "starDmg": "별 하나당 피해", "starMax": "별 최대", "warn": "예고(초)",
	"width": "폭", "distance": "거리", "time": "시간(초)", "amount": "양", "pct": "비율", "cap": "최대", "threshold": "기준",
	"ticks": "횟수", "intro": "등장 연출(초)", "guardCut": "방어 시 피해 감소", "reach": "닿는 거리", "spread": "퍼짐",
	"retriggerDelay": "재발동(초)", "hpPct": "체력 비율", "shells": "포탄 수", "rockHits": "바위 수",
	"costStep": "쓸 때마다 값 증가", "maxUses": "판당 최대 횟수(0=무제한)", "bossFreeze": "보스 빙결(초)",
	"bossHpPct": "보스 체력 비율", "delay": "예고(초)", "atkSpeedMult": "공격 속도 배율",
}


## 그룹 안의 항목들 (타워 종류, 적 종류 …). [{ key, name }]
static func items(data: Dictionary, group: String) -> Array:
	var g = data.get(_key(group))
	var out := []
	if group == "economy":
		return [{"key": "", "name": "경제"}]
	if group == "cards" or group == "items":
		for i in (g.list as Array).size():
			out.append({"key": "list/%d" % i, "name": g.list[i].name})
		return out
	if g is Dictionary:
		for k in g:
			var v = g[k]
			out.append({"key": str(k), "name": str(v.get("name", k)) if v is Dictionary else str(k)})
	return out


## 한 항목의 숫자 칸들: [{ path, label, value }]. path 는 data 기준 "towers/arrow/levels/0/damage"
static func fields(data: Dictionary, group: String, item: String) -> Array:
	var base := _key(group) + ("/" + item if item != "" else "")
	var out := []
	_walk(get_at(data, base), base, "", out)
	return out


static func _walk(v, path: String, label: String, out: Array) -> void:
	if v is Dictionary:
		for k in v:
			var nm: String = NAMES.get(str(k), str(k))
			_walk(v[k], path + "/" + str(k), (label + " · " if label != "" else "") + nm, out)
	elif v is Array:
		var all_num := true
		for x in v:
			if not (x is float or x is int):
				all_num = false
		for i in (v as Array).size():
			var nm := ("%d단계" % (i + 1)) if label.ends_with("levels") else "[%d]" % (i + 1)
			if label.ends_with("levels"):
				_walk(v[i], path + "/" + str(i), label.trim_suffix("levels") + nm, out)
			elif not all_num or v.size() <= 6:
				_walk(v[i], path + "/" + str(i), label + " " + nm, out)
	elif (v is float or v is int) and not (v is bool):
		out.append({"path": path, "label": label, "value": float(v)})


static func _key(group: String) -> String:
	for g in GROUPS:
		if g[0] == group:
			return g[2]
	return group


static func get_at(data, path: String):
	var cur = data
	for p in path.split("/", false):
		if cur is Array:
			cur = cur[int(p)]
		elif cur is Dictionary:
			cur = cur.get(p)
		else:
			return null
	return cur


## 값 바꾸기. 숫자 칸이 아니거나 이상한 값이면 false
static func set_at(data, path: String, value: float) -> bool:
	if is_nan(value) or is_inf(value) or value < 0:
		return false
	var parts := path.split("/", false)
	var cur = data
	for i in parts.size() - 1:
		cur = cur[int(parts[i])] if cur is Array else cur.get(parts[i])
		if cur == null:
			return false
	var last := parts[parts.size() - 1]
	var old = cur[int(last)] if cur is Array else cur.get(last)
	if not (old is float or old is int) or old is bool:
		return false
	if path.ends_with("/interval") and value <= 0:
		return false
	if cur is Array:
		cur[int(last)] = value
	else:
		cur[last] = value
	return true


## 버튼 한 번에 바뀌는 양
static func step_for(v: float) -> float:
	var a := absf(v)
	if a == 0:
		return 1.0
	if a < 1:
		return 0.05
	if a < 5:
		return 0.1
	if a < 20:
		return 1.0
	if a < 200:
		return 5.0
	return 10.0


## 두 data 사이 바뀐 칸 수
static func diff(a, b, path: String = "") -> Array:
	var out := []
	if a is Dictionary and b is Dictionary:
		for k in a:
			out.append_array(diff(a[k], b.get(k), path + "/" + str(k)))
	elif a is Array and b is Array and a.size() == b.size():
		for i in a.size():
			out.append_array(diff(a[i], b[i], path + "/" + str(i)))
	elif (a is float or a is int) and (b is float or b is int):
		if not is_equal_approx(float(a), float(b)):
			out.append(path)
	elif typeof(a) != typeof(b) or a != b:
		out.append(path)
	return out


## balance.json 모양 그대로 (들여쓰기 1칸, 정수는 정수로)
static func to_json_text(data: Dictionary) -> String:
	return JSON.stringify(_ints(data), " ", false) + "\n"


static func _ints(v):
	if v is Dictionary:
		var d := {}
		for k in v:
			d[k] = _ints(v[k])
		return d
	if v is Array:
		return v.map(func(x): return _ints(x))
	if v is float and v == floorf(v) and absf(v) < 1e15:
		return int(v)
	if v is float:
		return snappedf(v, 0.0001)
	return v


## 저장 위치: 편집기에서 열었으면 진짜 게임 파일(res://), 내보낸 개발자 판이면 user://dev/
static func save_target() -> String:
	if OS.has_feature("editor"):
		return DATA_PATH
	return "user://dev/balance.json"


## 저장: 먼저 기존 파일을 user://dev/backups/ 에 백업. 반환 { ok, path, backup, error }
static func save(data: Dictionary, target: String = "") -> Dictionary:
	if target == "":
		target = save_target()
	var text := to_json_text(data)
	if JSON.parse_string(text) == null:
		return {"ok": false, "error": "JSON 변환 실패"}
	DirAccess.make_dir_recursive_absolute("user://dev/backups")
	var backup := ""
	if FileAccess.file_exists(target):
		var stamp := Time.get_datetime_string_from_system().replace(":", "").replace("-", "").replace("T", "_")
		backup = "user://dev/backups/balance_%s.json" % stamp
		var old := FileAccess.get_file_as_string(target)
		var bf := FileAccess.open(backup, FileAccess.WRITE)
		if bf == null:
			return {"ok": false, "error": "백업 실패"}
		bf.store_string(old)
		bf.close()
	var f := FileAccess.open(target, FileAccess.WRITE)
	if f == null:
		return {"ok": false, "error": "쓸 수 없음: %s (%d)" % [target, FileAccess.get_open_error()]}
	f.store_string(text)
	f.close()
	return {"ok": true, "path": target, "backup": backup}
