extends RefCounted
## 맵 편집기의 규칙 (화면과 무관, 테스트 대상). 개발자 판 전용.
## 맵 = { id, name, desc, paths: [[[x,y], ...], ...], blocked: [[x,y], ...] }
## 길은 가로·세로 선분으로 이어진 점들. 첫 점은 보드 밖(입구), 마지막 점도 보드 밖(성)으로 나간다.


## 길 위의 칸들 (보드 안만)
static func path_tiles(path: Array, cols: int, rows: int) -> Array:
	var out := []
	for i in range(path.size() - 1):
		var a: Array = path[i]
		var b: Array = path[i + 1]
		var x := int(a[0])
		var y := int(a[1])
		var sx := signi(int(b[0]) - x)
		var sy := signi(int(b[1]) - y)
		while true:
			if x >= 0 and y >= 0 and x < cols and y < rows and not out.has(Vector2i(x, y)):
				out.append(Vector2i(x, y))
			if x == int(b[0]) and y == int(b[1]):
				break
			x += sx
			y += sy
	return out


static func all_path_tiles(m: Dictionary, cols: int, rows: int) -> Dictionary:
	var s := {}
	for p in m.paths:
		for t in path_tiles(p, cols, rows):
			s[t] = true
	return s


static func is_blocked(m: Dictionary, t: Vector2i) -> bool:
	for b in m.blocked:
		if int(b[0]) == t.x and int(b[1]) == t.y:
			return true
	return false


## 막힌 칸(바위·나무) 켜고 끄기. 길 위는 막을 수 없음
static func toggle_blocked(m: Dictionary, t: Vector2i, cols: int, rows: int) -> bool:
	if t.x < 0 or t.y < 0 or t.x >= cols or t.y >= rows:
		return false
	if all_path_tiles(m, cols, rows).has(t):
		return false
	for i in m.blocked.size():
		if int(m.blocked[i][0]) == t.x and int(m.blocked[i][1]) == t.y:
			m.blocked.remove_at(i)
			return true
	m.blocked.append([t.x, t.y])
	return true


## 가장 가까운 보드 밖 칸 (가장자리 칸에서 밖으로 한 칸)
static func outside(t: Vector2i, cols: int, rows: int) -> Vector2i:
	var d := {Vector2i(-1, t.y): t.x, Vector2i(cols, t.y): cols - 1 - t.x, Vector2i(t.x, -1): t.y, Vector2i(t.x, rows): rows - 1 - t.y}
	var best := Vector2i(-1, t.y)
	var bd := 999
	for k in d:
		if d[k] < bd:
			bd = d[k]
			best = k
	return best


## 길에 칸 이어 붙이기. 빈 길이면 가장자리에서 시작(보드 밖 입구 점 자동 추가).
## 같은 줄·칸이 아니면 가로 먼저, 그다음 세로로 꺾어 잇는다. 반환: 성공 여부
static func extend_path(path: Array, t: Vector2i, cols: int, rows: int) -> bool:
	if t.x < 0 or t.y < 0 or t.x >= cols or t.y >= rows:
		return false
	if path.is_empty():
		if not (t.x == 0 or t.y == 0 or t.x == cols - 1 or t.y == rows - 1):
			return false  # 입구는 가장자리 칸
		var o := outside(t, cols, rows)
		path.append([o.x, o.y])
		path.append([t.x, t.y])
		return true
	var last: Array = path[path.size() - 1]
	var lx := int(last[0])
	var ly := int(last[1])
	if lx == t.x and ly == t.y:
		return false
	if lx != t.x and ly != t.y:
		path.append([t.x, ly])
	path.append([t.x, t.y])
	_merge(path)
	return true


## 길 끝내기: 마지막 칸에서 가장 가까운 보드 밖(성 쪽)으로
static func finish_path(path: Array, cols: int, rows: int) -> bool:
	if path.size() < 2:
		return false
	var last: Array = path[path.size() - 1]
	var t := Vector2i(int(last[0]), int(last[1]))
	if t.x < 0 or t.y < 0 or t.x >= cols or t.y >= rows:
		return false  # 이미 끝남
	if not (t.x == 0 or t.y == 0 or t.x == cols - 1 or t.y == rows - 1):
		return false
	var o := outside(t, cols, rows)
	path.append([o.x, o.y])
	_merge(path)
	return true


static func undo_point(path: Array) -> void:
	if path.size() > 0:
		path.remove_at(path.size() - 1)
	if path.size() == 1:
		path.clear()


## 같은 방향으로 이어진 가운데 점 없애기
static func _merge(path: Array) -> void:
	var i := 1
	while i < path.size() - 1:
		var a: Array = path[i - 1]
		var b: Array = path[i]
		var c: Array = path[i + 1]
		var same_x: bool = int(a[0]) == int(b[0]) and int(b[0]) == int(c[0])
		var same_y: bool = int(a[1]) == int(b[1]) and int(b[1]) == int(c[1])
		if same_x or same_y:
			path.remove_at(i)
		else:
			i += 1


static func is_finished(path: Array, cols: int, rows: int) -> bool:
	if path.size() < 3:
		return false
	var a: Array = path[0]
	var z: Array = path[path.size() - 1]
	var out_a := int(a[0]) < 0 or int(a[1]) < 0 or int(a[0]) >= cols or int(a[1]) >= rows
	var out_z := int(z[0]) < 0 or int(z[1]) < 0 or int(z[0]) >= cols or int(z[1]) >= rows
	return out_a and out_z


## 지을 수 있는 칸 수 (게임 규칙과 같음: 길 바로 옆 한 줄, 막힌 칸·입구 포털 둘레 제외. TDGame._build_tile_sets)
static func build_count(m: Dictionary, cols: int, rows: int) -> int:
	var pt := all_path_tiles(m, cols, rows)
	var portals := []
	for p in m.paths:
		if p.size() > 0:
			portals.append(Vector2i(clampi(int(p[0][0]), 0, cols - 1), clampi(int(p[0][1]), 0, rows - 1)))
	var n := 0
	for x in cols:
		for y in rows:
			var t := Vector2i(x, y)
			if pt.has(t) or is_blocked(m, t):
				continue
			var near_path := false
			var near_portal := false
			for dx in [-1, 0, 1]:
				for dy in [-1, 0, 1]:
					if pt.has(t + Vector2i(dx, dy)):
						near_path = true
					if portals.has(t + Vector2i(dx, dy)):
						near_portal = true
			if near_path and not near_portal:
				n += 1
	return n


## 저장 전 검사: 문제 목록
static func problems(m: Dictionary, cols: int, rows: int) -> Array:
	var out := []
	if m.paths.is_empty():
		out.append("%s: 길이 없음" % m.name)
	for i in m.paths.size():
		var p: Array = m.paths[i]
		if not is_finished(p, cols, rows):
			out.append("%s: 길 %d이 보드 밖에서 시작해 보드 밖으로 끝나지 않음" % [m.name, i + 1])
		for k in range(p.size() - 1):
			if int(p[k][0]) != int(p[k + 1][0]) and int(p[k][1]) != int(p[k + 1][1]):
				out.append("%s: 길 %d에 대각선 구간" % [m.name, i + 1])
	var pt := all_path_tiles(m, cols, rows)
	for b in m.blocked:
		if pt.has(Vector2i(int(b[0]), int(b[1]))):
			out.append("%s: 길 위에 막힌 칸 (%d,%d)" % [m.name, int(b[0]), int(b[1])])
	if build_count(m, cols, rows) < 6:
		out.append("%s: 지을 칸이 너무 적음" % m.name)
	return out


## 길 위에 있는 막힌 칸 치우기 (길을 그린 뒤 자동으로)
static func clear_blocked_on_paths(m: Dictionary, cols: int, rows: int) -> void:
	var pt := all_path_tiles(m, cols, rows)
	m.blocked = m.blocked.filter(func(b): return not pt.has(Vector2i(int(b[0]), int(b[1]))))


static func new_map(data: Dictionary) -> Dictionary:
	var n: int = data.maps.size() + 1
	var id := "custom%d" % n
	var ids: Array = data.maps.map(func(m): return m.id)
	while ids.has(id):
		n += 1
		id = "custom%d" % n
	var m := {"id": id, "name": "맵 %d · 새 맵" % (data.maps.size() + 1), "desc": "편집기로 만든 맵.", "paths": [], "blocked": []}
	data.maps.append(m)
	return m
