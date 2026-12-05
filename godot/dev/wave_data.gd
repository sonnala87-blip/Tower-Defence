extends RefCounted
## 웨이브 편집기의 규칙 (화면과 무관, 테스트 대상). 개발자 판 전용.
## 웨이브 = { groups: [[적 id, 마리 수, 간격(초), 시작(초)], ...] }

const MIN_GAP := 0.05


static func group_end(g: Array) -> float:
	return float(g[3]) + (int(g[1]) - 1) * float(g[2])


## 웨이브 길이(초): 마지막 적이 나오는 시각
static func length(wave: Dictionary) -> float:
	var t := 0.0
	for g in wave.groups:
		t = maxf(t, group_end(g))
	return t


static func count(wave: Dictionary) -> int:
	var n := 0
	for g in wave.groups:
		n += int(g[1])
	return n


## 웨이브 n(1부터)의 적 체력 합 (웨이브마다 체력이 늘어나는 배수 포함)
static func total_hp(data: Dictionary, n: int) -> float:
	var wave: Dictionary = data.waves[n - 1]
	var growth := pow(float(data.economy.enemyHpGrowthPerWave), n - 1)
	var hp := 0.0
	for g in wave.groups:
		hp += float(data.enemies[g[0]].hp) * int(g[1]) * growth
	return hp


## 값 고치기. field: enemy / count / gap / start. 이상한 값은 false
static func set_field(wave: Dictionary, gi: int, field: String, value) -> bool:
	if gi < 0 or gi >= wave.groups.size():
		return false
	var g: Array = wave.groups[gi]
	match field:
		"enemy":
			g[0] = str(value)
		"count":
			if int(value) < 1 or int(value) > 200:
				return false
			g[1] = int(value)
		"gap":
			if float(value) < MIN_GAP or float(value) > 30:
				return false
			g[2] = snappedf(float(value), 0.01)
		"start":
			if float(value) < 0 or float(value) > 300:
				return false
			g[3] = snappedf(float(value), 0.1)
		_:
			return false
	return true


static func add_group(wave: Dictionary, enemy: String = "grunt") -> void:
	var start := snappedf(length(wave) + 1.0, 0.5) if wave.groups.size() > 0 else 0.0
	wave.groups.append([enemy, 5, 1.0, start])


static func remove_group(wave: Dictionary, gi: int) -> bool:
	if wave.groups.size() <= 1 or gi < 0 or gi >= wave.groups.size():
		return false  # 웨이브에 적 무리는 하나 이상
	wave.groups.remove_at(gi)
	return true


## 웨이브 추가: 마지막(보스) 웨이브 바로 앞에, 그 앞 웨이브를 복사해서
static func add_wave(data: Dictionary, after: int) -> int:
	var src: Dictionary = data.waves[clampi(after - 1, 0, data.waves.size() - 1)]
	var at := clampi(after, 0, data.waves.size())
	data.waves.insert(at, src.duplicate(true))
	return at + 1


static func remove_wave(data: Dictionary, n: int) -> bool:
	if data.waves.size() <= 1 or n < 1 or n > data.waves.size():
		return false
	data.waves.remove_at(n - 1)
	return true


## 모든 웨이브 검사: 문제 목록 (비어 있으면 저장 가능)
static func problems(data: Dictionary) -> Array:
	var out := []
	for i in data.waves.size():
		var w: Dictionary = data.waves[i]
		if w.groups.is_empty():
			out.append("웨이브 %d: 적이 없음" % (i + 1))
		for g in w.groups:
			if not data.enemies.has(g[0]):
				out.append("웨이브 %d: 없는 적 %s" % [i + 1, g[0]])
			if int(g[1]) < 1:
				out.append("웨이브 %d: 마리 수가 0" % (i + 1))
	return out
