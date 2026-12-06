class_name MapScale
extends RefCounted
## 맵 키우기: 16×9 로 그린 맵을 난이도에 맞는 큰 판(예: 20×11, 25×14)으로 늘린다. 화면과 무관한 규칙 (테스트 대상)
##
## - 길: 꺾이는 점 좌표를 비율대로 늘린다. 같은 줄에 있던 점은 같은 줄에 남으므로 길은 그대로 가로·세로로 이어지고,
##   모양(굽이·갈림길·합류)은 같고 길이만 길어진다. 보드 밖 입구(-1)와 성 쪽 출구(cols)는 새 가장자리 밖으로.
## - 막힌 칸(나무·바위): 새 칸마다 "원래 맵에서 어느 칸이었나"를 거꾸로 찾아, 그 칸이 막혀 있었으면 막는다 (길 위 제외).
##   그래서 나무 한 그루가 작은 숲이 되고, 3-1 다리처럼 가장자리를 다 막은 맵은 큰 판에서도 가장자리가 막힌다.
## - 넓어진 빈 풀밭에는 길에서 떨어진 칸에만 나무·바위를 조금(7%) 흩뿌린다. 맵 id 로 정해지므로 늘 같은 자리.
## - 맵 편집기로 16×9 맵을 고치면 큰 판도 자동으로 따라온다 (따로 그릴 필요 없음).


## m 을 cols×rows 로 늘린 새 맵. 원래 크기는 m.cols/m.rows, 없으면 base_cols×base_rows
static func scaled(m: Dictionary, cols: int, rows: int, base_cols := 16, base_rows := 9) -> Dictionary:
	var c0 := int(m.get("cols", base_cols))
	var r0 := int(m.get("rows", base_rows))
	if cols <= c0 and rows <= r0:
		return m
	cols = maxi(cols, c0)
	rows = maxi(rows, r0)
	var out := m.duplicate(true)
	out.cols = cols
	out.rows = rows
	var paths := []
	for p in m.paths:
		var np := []
		for pt in p:
			np.append([_fwd(int(pt[0]), c0, cols), _fwd(int(pt[1]), r0, rows)])
		paths.append(np)
	out.paths = paths
	var on_path := {}
	for p in paths:
		for t in path_tiles(p, cols, rows):
			on_path[t] = true
	var old_blocked := {}
	for b in m.blocked:
		old_blocked[Vector2i(int(b[0]), int(b[1]))] = true
	var blocked := []
	for x in range(cols):
		for y in range(rows):
			var t := Vector2i(x, y)
			if on_path.has(t):
				continue
			if old_blocked.has(Vector2i(_back(x, c0, cols), _back(y, r0, rows))):
				blocked.append([x, y])
			elif not _near_path(t, on_path) and _hash01(str(m.get("id", "")), x, y) < SCATTER:
				blocked.append([x, y])  # 넓어진 빈 풀밭에 나무·바위를 조금 흩뿌림 (길 옆 칸은 그대로 둠)
	out.blocked = blocked
	return out


const SCATTER := 0.07


static func _near_path(t: Vector2i, on_path: Dictionary) -> bool:
	for dx in [-1, 0, 1]:
		for dy in [-1, 0, 1]:
			if on_path.has(t + Vector2i(dx, dy)):
				return true
	return false


## 맵 id·칸마다 늘 같은 0~1 값 (판을 열 때마다 나무 자리가 바뀌지 않게)
static func _hash01(id: String, x: int, y: int) -> float:
	var h := (hash(id) & 0x7fffffff) ^ (x * 73856093) ^ (y * 19349663)
	h = ((h >> 16) ^ h) * 0x45d9f3b & 0x7fffffff
	h = ((h >> 16) ^ h) * 0x45d9f3b & 0x7fffffff
	h = (h >> 16) ^ h
	return float(h & 0xffff) / 65536.0


## 원래 좌표 → 새 좌표 (-1 과 n 은 보드 밖이라 새 판 밖으로)
static func _fwd(v: int, n: int, big: int) -> int:
	if v < 0:
		return -1
	if v >= n:
		return big
	return int(round(float(v) * (big - 1) / (n - 1)))


## 새 칸 → 원래 칸
static func _back(v: int, n: int, big: int) -> int:
	return int(round(float(v) * (n - 1) / (big - 1)))


## 길 (꺾이는 점 목록)이 지나는 보드 안 칸
static func path_tiles(p: Array, cols: int, rows: int) -> Array:
	var out := []
	for i in range(p.size() - 1):
		var x := int(p[i][0])
		var y := int(p[i][1])
		var bx := int(p[i + 1][0])
		var by := int(p[i + 1][1])
		while true:
			if x >= 0 and y >= 0 and x < cols and y < rows:
				out.append(Vector2i(x, y))
			if x == bx and y == by:
				break
			x += signi(bx - x)
			y += signi(by - y)
	return out
