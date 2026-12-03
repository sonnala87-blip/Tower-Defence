class_name TDPath
extends RefCounted
## 적이 따라가는 길 하나. 좌표 단위는 "칸", 칸 (tx, ty) 의 중심은 (tx + 0.5, ty + 0.5).

var pts: Array[Vector2] = []
var segs: Array[float] = []
var total := 0.0


static func from_points(points: Array) -> TDPath:
	var p := TDPath.new()
	for q in points:
		p.pts.append(Vector2(float(q[0]) + 0.5, float(q[1]) + 0.5))
	for i in range(p.pts.size() - 1):
		var l := p.pts[i].distance_to(p.pts[i + 1])
		p.segs.append(l)
		p.total += l
	return p


## 길을 따라 d 만큼 간 지점. 반환: { x, y, dx, dy } (dx, dy = 진행 방향 단위 벡터)
func point_at(d: float) -> Dictionary:
	if d <= 0.0:
		var a0 := pts[0]
		var b0 := pts[1]
		var l0: float = segs[0] if segs.size() > 0 and segs[0] > 0.0 else 1.0
		return {"x": a0.x, "y": a0.y, "dx": (b0.x - a0.x) / l0, "dy": (b0.y - a0.y) / l0}
	for i in range(segs.size()):
		var len := segs[i]
		if d <= len or i == segs.size() - 1:
			var a := pts[i]
			var b := pts[i + 1]
			var t := minf(1.0, d / len)
			return {"x": a.x + (b.x - a.x) * t, "y": a.y + (b.y - a.y) * t, "dx": (b.x - a.x) / len, "dy": (b.y - a.y) / len}
		d -= len
	var last := pts[pts.size() - 1]
	return {"x": last.x, "y": last.y, "dx": 1.0, "dy": 0.0}
