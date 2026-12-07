class_name TDView
extends Node3D
## 쿼터뷰 저폴리 3D 화면 (HTML 판 view.js 를 옮긴 것)
## - 고정 쿼터뷰 카메라(약 52도 내려다보기, 좁은 화각 30도), 화면비와 HUD 에 맞춰 보드가 꽉 차게 자동 맞춤
## - 툰 셰이딩(3단) + 뒤집은 외곽선, 실시간 그림자 대신 바닥 원형 그림자
## - 보스전: 보스와 영웅 고양이가 마주치면 고양이 어깨 너머 시점으로 부드럽게 이동, 등장 연출은 보스 얼굴 클로즈업

const PITCH := deg_to_rad(52.0)
const PLAN_FOV := 30.0
const ACT_DUR := {"attack": 0.42, "attack2": 0.34, "smash": 0.5, "hit": 0.26, "skill": 0.55, "slam": 0.4}

var data: Dictionary
var art: TDArt
var models: TDModels
var assets: TDAssets
var camera: Camera3D
var board: Node3D
var cols := 16
var rows := 9
var time := 0.0

var tower_m := {}
var unit_m := {}
var enemy_m := {}
var proj_m := {}
var zone_m := {}
var effects: Array = []
var tele: Array = []   # [{ a, node, fill }]

# 바닥 표시 (사거리, 배치 칸)
var range_ring: MeshInstance3D
var range_fill: MeshInstance3D
var aura_ring: MeshInstance3D
var tile_mark: MeshInstance3D
var arena_ring: MeshInstance3D
var duel_group: Node3D

# 카메라
var plan := {}            # { pos, basis, h_off, v_off }
var duel_cam := {}        # { pos, quat, fov }
var cam_blend := 0.0
var shake := 0.0
var boss_height := 1.4
var view_size := Vector2(1280, 720)
var hud_top := 56.0
var hud_bottom := 96.0
var map_model: Node3D
var drum_fx_t := 0.0            # 전투 북 동안 타워 발밑 고리 간격


func setup(p_data: Dictionary, p_assets: TDAssets) -> void:
	data = p_data
	assets = p_assets
	art = TDArt.new()
	models = TDModels.new(art, data, assets)
	camera = Camera3D.new()
	camera.fov = PLAN_FOV
	camera.near = 0.5
	camera.far = 200
	add_child(camera)
	camera.current = true
	board = Node3D.new()
	add_child(board)

	range_ring = art.ground_disc(Color.WHITE, 0.85, 0.96)
	range_fill = art.ground_disc(Color.WHITE, 0.12)
	aura_ring = art.ground_disc(Color("ffca28"), 0.8, 0.94)
	tile_mark = MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(0.94, 0.94)
	tile_mark.mesh = pm
	tile_mark.material_override = art.fx_mat(Color("66ff88"), 0.45)
	for n in [range_ring, range_fill, aura_ring, tile_mark]:
		add_child(n)
	range_ring.position.y = 0.03
	range_fill.position.y = 0.03
	aura_ring.position.y = 0.035
	tile_mark.position.y = 0.04
	range_ring.sorting_offset = 1
	hide_overlay()

	duel_group = Node3D.new()
	add_child(duel_group)
	arena_ring = art.ground_disc(Color("ffca28"), 0.7, 0.97)
	arena_ring.position.y = 0.04
	duel_group.add_child(arena_ring)
	duel_group.visible = false


# ======================================================================
# 맵
# ======================================================================
func build_board(game: TDGame) -> void:
	for c in board.get_children():
		c.queue_free()
	cols = game.cols
	rows = game.rows
	var base := art.part(TDArt.box(cols + 0.6, 0.6, rows + 0.6), 0x6b4f3a, 0)
	base.position = Vector3(cols / 2.0, -0.42, rows / 2.0)
	board.add_child(base)
	board.add_child(_meadow(game.map.id == "canyon"))

	# 블렌더 맵 에셋: 디오라마 모델 > 바닥 그림 > 기본 타일
	var map_id: String = game.map.id
	map_model = null
	if assets != null and assets.scenes.has("map." + map_id):
		map_model = assets.scenes["map." + map_id].instantiate()
		board.add_child(map_model)
		fit()
		return
	var ground: Texture2D = assets.map_texture(map_id, "ground") if assets != null else null
	var canyon := map_id == "canyon"
	if ground != null:
		var gp := MeshInstance3D.new()
		var pmesh := PlaneMesh.new()
		pmesh.size = Vector2(cols, rows)
		gp.mesh = pmesh
		var gm := StandardMaterial3D.new()
		gm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		gm.albedo_texture = ground
		gp.material_override = gm
		gp.position = Vector3(cols / 2.0, 0.001, rows / 2.0)
		board.add_child(gp)
	else:
		# 타일: MultiMesh 한 번에 그림
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.mesh = TDArt.box(0.92, 0.2, 0.92)
		mm.instance_count = cols * rows
		var n := 0
		for x in range(cols):
			for y in range(rows):
				var on_path := game.is_path(x, y)
				var buildable := game.is_build_tile(x, y)
				# 길은 낮게, 지을 수 있는 칸(길 옆 한 줄)은 밝게 솟아 있고, 나머지 풀밭은 낮고 어둡게
				var h := -0.18 if on_path else (-0.1 if buildable else -0.2)
				mm.set_instance_transform(n, Transform3D(Basis(), Vector3(x + 0.5, h, y + 0.5)))
				var c: Color
				if on_path:
					c = (Color("e9c07f") if (x + y) % 2 else Color("e2b673")) if canyon else (Color("f0cf8e") if (x + y) % 2 else Color("e8c380"))
				elif canyon:
					c = (Color("a3b863") if (x + y) % 2 else Color("97ad59")) if buildable else Color("6f7a45")
				else:
					c = (Color("9ee06a") if (x + y) % 2 else Color("8fd45e")) if buildable else Color("4f8a3a")
				if not on_path and not buildable:
					c.a = 0.0  # 셰이더: 못 짓는 풀밭은 밝은 테 없이 평평하게
				mm.set_instance_color(n, c)
				n += 1
		var tiles := MultiMeshInstance3D.new()
		tiles.multimesh = mm
		var tm := ShaderMaterial.new()
		tm.shader = preload("res://shaders/tiles.gdshader")
		tiles.material_override = tm
		board.add_child(tiles)

	# 장애물 (나무 / 바위)
	var i := 0
	for b in game.map.blocked:
		var bx := int(b[0])
		var by := int(b[1])
		var o: Node3D
		var edge := canyon and (by == 0 or by == rows - 1)
		if canyon:
			o = art.part(TDArt.gem(0.55 if edge else 0.42), 0x8d6e63 if edge else 0x9e8b7e, 0.05)
			o.position = Vector3(bx + 0.5, 0.25 if edge else 0.2, by + 0.5)
			o.rotation.y = i * 1.7
			if edge:
				o.scale = Vector3(1, 0.9 + (i % 3) * 0.25, 1)
		else:
			# 동글동글한 카툰 나무 (공 두 개)
			o = Node3D.new()
			var trunk := art.part(TDArt.cyl(0.08, 0.11, 0.32, 6), 0x8d5a3b, 0.1)
			trunk.position.y = 0.16
			var crown := art.part(TDArt.sphere(0.36, 10, 7), 0x43a047, 0.06)
			crown.position.y = 0.58
			var top := art.part(TDArt.sphere(0.24, 10, 6), 0x66bb6a, 0.06)
			top.position = Vector3(0.06, 0.86, 0.04)
			o.add_child(trunk)
			o.add_child(crown)
			o.add_child(top)
			o.position = Vector3(bx + 0.5, 0, by + 0.5)
		o.add_child(art.shadow(0.35))
		o.set_meta("blocker", true)
		board.add_child(o)
		i += 1

	# 시작 포털, 성(끝)
	var p0: Array = game.map.paths[0]
	var end: Array = p0[p0.size() - 1]
	for pt in game.portal_tiles:  # 입구마다 포털 (둘레 칸에는 못 지음)
		var portal := art.part(TDArt.torus(0.42, 0.1, 12), 0x7e57c2, 0.06)
		portal.position = Vector3(pt.x + 0.5, 0.45, pt.y + 0.5)
		portal.rotation.z = PI / 2  # 길을 향해 세움
		board.add_child(portal)
	var castle := Node3D.new()
	var keep := art.part(TDArt.box(0.7, 0.8, 0.7), 0xeceff1, 0.05)
	keep.position.y = 0.4
	var roof := art.part(TDArt.cone(0.55, 0.5, 4), 0x1e88e5, 0.05)
	roof.position.y = 1.05
	roof.rotation.y = PI / 4
	castle.add_child(keep)
	castle.add_child(roof)
	castle.add_child(art.shadow(0.5))
	castle.position = Vector3(minf(cols - 1, end[0]) + 0.5, 0, end[1] + 0.5)
	castle.set_meta("blocker", true)
	board.add_child(castle)
	fit()


## 보드 둘레 넓은 풀밭 (힉스필드 풀밭 그림, 없으면 단색)
func _meadow(canyon: bool) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(cols + 140, rows + 140)
	mi.mesh = pm
	var tex: Texture2D = assets.icon("ground.meadow") if assets != null else null
	if tex != null:
		var sm := ShaderMaterial.new()
		sm.shader = preload("res://shaders/meadow.gdshader")
		sm.set_shader_parameter("tex", tex)
		sm.set_shader_parameter("tiles", Vector2(pm.size.x / 9.0, pm.size.y / 5.0))
		sm.set_shader_parameter("tint", Vector3(0.95, 0.85, 0.7) if canyon else Vector3(0.92, 0.95, 0.9))
		mi.material_override = sm
	else:
		mi.material_override = art.basic(Color("c9b27a") if canyon else Color("86c95a"))
	mi.position = Vector3(cols / 2.0, -0.72, rows / 2.0)
	return mi


# ======================================================================
# 카메라
# ======================================================================
## 보드가 HUD 사이 영역에 꽉 차도록 카메라 거리를 맞춤
func fit(size: Vector2 = Vector2.ZERO, top: float = -1, bottom: float = -1) -> void:
	if size != Vector2.ZERO:
		view_size = size
	if top >= 0:
		hud_top = top
	if bottom >= 0:
		hud_bottom = bottom
	if camera == null or not camera.is_inside_tree():
		return
	var w := view_size.x
	var h := view_size.y
	var center := Vector3(cols / 2.0, 0, rows / 2.0)
	var dir := Vector3(0, sin(PITCH), cos(PITCH))
	var avail_h := maxf(50.0, h - hud_top - hud_bottom)
	var pad := 0.3
	var corners := []
	for p in [Vector2(-pad, -pad), Vector2(cols + pad, -pad), Vector2(-pad, rows + pad), Vector2(cols + pad, rows + pad)]:
		for yy in [-0.7, 1.2]:
			corners.append(Vector3(p.x, yy, p.y))
	camera.fov = PLAN_FOV
	camera.h_offset = 0
	camera.v_offset = 0
	var lo := 3.0
	var hi := 200.0
	for i in range(30):
		var mid := (lo + hi) / 2
		var b := _box(center, dir, mid, corners)
		if b.size.x <= w and b.size.y <= avail_h:
			hi = mid
		else:
			lo = mid
	var bb := _box(center, dir, hi, corners)
	# 보드 중심을 HUD 사이 영역 가운데로 (카메라를 평행 이동)
	var unit := 2.0 * hi * tan(deg_to_rad(PLAN_FOV) / 2.0) / h  # 화면 1픽셀 = 월드 거리 (보드 깊이 기준)
	var dx := bb.get_center().x - w / 2
	var dy := bb.get_center().y - (hud_top + avail_h / 2)
	plan = {"pos": camera.position, "basis": camera.basis, "h_off": dx * unit, "v_off": -dy * unit}
	camera.h_offset = plan.h_off
	camera.v_offset = plan.v_off
	apply_camera()


func _box(center: Vector3, dir: Vector3, dist: float, corners: Array) -> Rect2:
	camera.position = center + dir * dist
	camera.look_at(center, Vector3.UP)
	var r := Rect2()
	var first := true
	for c in corners:
		var p := camera.unproject_position(c)
		if first:
			r = Rect2(p, Vector2.ZERO)
			first = false
		else:
			r = r.expand(p)
	return r


## 고양이 뒤 약간 오른쪽 어깨 위에서 보스를 올려다봄 (등장 연출: 보스 얼굴 클로즈업)
func duel_target(game: TDGame) -> Dictionary:
	var c := game.cat
	var d := game.duel
	var b := d.boss
	var fwd := Vector2(b.x - c.x, b.y - c.y)
	if fwd.length() < 0.001:
		fwd = Vector2(0, -1)
	fwd = fwd.normalized()
	var right := Vector2(-fwd.y, fwd.x)
	var pos: Vector3
	var look: Vector3
	var fov := 58.0
	var rate := 8.0
	var p := 1.0 - d.intro / d.intro_total if d.intro_total > 0 else 1.0
	if p > 0.3 and p < 0.86:
		var dist := Vector2(b.x - c.x, b.y - c.y).length()
		var near := clampf(dist + 0.2, 1.2, 1.9)
		pos = Vector3(b.x - fwd.x * near + right.x * 0.2, boss_height * 0.32, b.y - fwd.y * near + right.y * 0.2)
		look = Vector3(b.x, boss_height * 0.6, b.y)
		fov = 36.0
		rate = 2.6
	else:
		pos = Vector3(c.x - fwd.x * 2.1 + right.x * 0.62, 1.15, c.y - fwd.y * 2.1 + right.y * 0.62)
		look = Vector3(b.x - right.x * 0.1, boss_height * 0.55, b.y - right.y * 0.1)
		rate = 5.0 if p < 1 else 8.0
	var q := Basis.looking_at(look - pos, Vector3.UP).get_rotation_quaternion()
	if duel_cam.is_empty():
		duel_cam = {"pos": pos, "quat": q, "fov": fov}
	return {"pos": pos, "quat": q, "fov": fov, "rate": rate, "p": p}


func update_camera(game: TDGame, rdt: float) -> void:
	var want := game != null and game.duel != null and game.result == null
	var prev := cam_blend
	cam_blend = minf(1.0, prev + rdt / 0.9) if want else maxf(0.0, prev - rdt / 0.7)
	if want:
		var tgt := duel_target(game)
		var k := 1.0 - exp(-rdt * tgt.rate)
		duel_cam.pos = duel_cam.pos.lerp(tgt.pos, k)
		duel_cam.quat = duel_cam.quat.slerp(tgt.quat, k)
		duel_cam.fov += (tgt.fov - duel_cam.fov) * k
		# 클로즈업 중 보스 포효: 한 번 크게 흔들림
		if tgt.p > 0.55 and tgt.p < 1 and not game.duel.view_roared:
			game.duel.view_roared = true
			shake = 1.2
			var bm: TDModels.Model = enemy_m.get(game.duel.boss.uid)
			if bm != null:
				if bm.anim != null:
					if not bm.anim.trigger("skill"):
						bm.anim.trigger("attack")
				else:
					play_act(bm, "slam")
	elif cam_blend == 0:
		duel_cam = {}
	shake = maxf(0.0, shake - rdt * 2.5)
	apply_camera()


func apply_camera() -> void:
	if plan.is_empty():
		return
	var k := cam_blend
	var e := k * k * (3 - 2 * k)
	var pos: Vector3 = plan.pos
	var q: Quaternion = plan.basis.get_rotation_quaternion()
	var fov := PLAN_FOV
	if k > 0 and not duel_cam.is_empty():
		pos = pos.lerp(duel_cam.pos, e)
		q = q.slerp(duel_cam.quat, e)
		fov = PLAN_FOV + (duel_cam.fov - PLAN_FOV) * e
	if shake > 0:
		var s := shake * 0.06
		pos += Vector3(randf() - 0.5, randf() - 0.5, 0) * s
	camera.transform = Transform3D(Basis(q), pos)
	camera.fov = fov
	camera.near = 0.05 if k > 0 else 0.5
	camera.h_offset = plan.h_off * (1 - e)
	camera.v_offset = plan.v_off * (1 - e)


## 화면 방향 기준 이동 → 월드 방향 (보스전 조작용). fx: 오른쪽, fy: 앞(화면 위)
func screen_to_world_dir(fx: float, fy: float) -> Vector2:
	var f := -camera.global_transform.basis.z
	f.y = 0
	if f.length_squared() < 1e-6:
		f = Vector3(0, 0, -1)
	f = f.normalized()
	var r := Vector3(-f.z, 0, f.x)
	return Vector2(f.x * fy + r.x * fx, f.z * fy + r.z * fx)


## 화면 좌표 → 바닥 지점 { x, y, tx, ty } (못 찾으면 {})
func pick(screen: Vector2) -> Dictionary:
	var from := camera.project_ray_origin(screen)
	var dirv := camera.project_ray_normal(screen)
	if absf(dirv.y) < 1e-5:
		return {}
	var t := -from.y / dirv.y
	if t < 0:
		return {}
	var hit := from + dirv * t
	return {"x": hit.x, "y": hit.z, "tx": floori(hit.x), "ty": floori(hit.z)}


## 월드 → 화면 좌표 (떠오르는 글자용)
func to_screen(x: float, y: float, h: float = 0.0) -> Vector2:
	return camera.unproject_position(Vector3(x, h, y))


func is_behind(x: float, y: float, h: float = 0.0) -> bool:
	return camera.is_position_behind(Vector3(x, h, y))


# ======================================================================
# 바닥 표시
# ======================================================================
func show_overlay(x: float, y: float, rng: float, valid: bool, extra: Dictionary = {}, snap_tile: Dictionary = {}) -> void:
	var c := Color.WHITE if valid else Color("ff5252")
	range_ring.visible = rng > 0
	range_fill.visible = rng > 0
	range_ring.position = Vector3(x, 0.03, y)
	range_fill.position = Vector3(x, 0.03, y)
	range_ring.scale = Vector3(rng, 1, rng)
	range_fill.scale = Vector3(rng, 1, rng)
	(range_ring.material_override as ShaderMaterial).set_shader_parameter("color", Color(c, 0.85))
	(range_fill.material_override as ShaderMaterial).set_shader_parameter("color", Color(c, 0.12))
	aura_ring.visible = not extra.is_empty()
	if not extra.is_empty():
		aura_ring.position = Vector3(extra.x, 0.035, extra.y)
		aura_ring.scale = Vector3(extra.r, 1, extra.r)
	tile_mark.visible = not snap_tile.is_empty()
	if not snap_tile.is_empty():
		tile_mark.position = Vector3(snap_tile.tx + 0.5, 0.04, snap_tile.ty + 0.5)
		(tile_mark.material_override as StandardMaterial3D).albedo_color = Color(Color("66ff88") if valid else Color("ff5252"), 0.45)


func hide_overlay() -> void:
	for n in [range_ring, range_fill, aura_ring, tile_mark]:
		n.visible = false


# ======================================================================
# 동작 연출 (도형 모델)
# ======================================================================
## 대기: 숨쉬기 / 걷기: 통통 뛰기 / 공격: 뒤로 젖혔다가 앞으로 쭉 / 피격: 하얗게 번쩍 + 뒤로 밀림
## 스킬: 점프 회전 / 보스 예고: 웅크리며 빨갛게 / 보스 내려찍기: 솟았다가 납작
func play_act(m: TDModels.Model, name: String) -> void:
	if m == null:
		return
	var cur = m.act
	if name == "hit" and cur != null and cur.name != "hit" and cur.t < cur.dur:
		return  # 공격·스킬 중엔 피격 연출이 끊지 않음
	m.act = {"name": name, "t": 0.0, "dur": ACT_DUR.get(name, 0.4)}


static func ease_k(k: float) -> float:
	return k * k * (3 - 2 * k)


## st: { walking, stunned, windup(0~1), facing, time, base_y, scale }
func pose(m: TDModels.Model, dt: float, st: Dictionary) -> void:
	var body := m.body
	var t: float = st.get("time", time) + m.phase
	var px := 0.0
	var py: float = st.get("base_y", 0.0)
	var fwd := 0.0
	var rx := 0.0
	var rz := 0.0
	var spin := 0.0
	var sx := 1.0
	var sy := 1.0
	if st.get("walking", false):
		var hop := absf(sin(t * 11))
		py += hop * 0.09
		rx = 0.12
		sy = 1 + (hop - 0.5) * 0.14
		sx = 1 - (hop - 0.5) * 0.08
	else:
		var br := sin(t * 3)
		sy = 1 + br * 0.035
		sx = 1 - br * 0.02
	if st.get("stunned", false):
		rz = sin(t * 9) * 0.18
	var w: float = st.get("windup", 0.0)
	if w > 0:
		sy *= 1 - 0.28 * w
		sx *= 1 + 0.18 * w
		rx = -0.35 * w
		px = sin(t * 40) * 0.02 * w  # 부들부들
	if m.act != null:
		var act: Dictionary = m.act
		act.t += dt
		var k := minf(1.0, act.t / act.dur)
		match act.name:
			"attack":
				if k < 0.35:
					var a := ease_k(k / 0.35)
					rx = -0.4 * a
					fwd = -0.06 * a
					sy *= 1 - 0.14 * a
					sx *= 1 + 0.1 * a
				elif k < 0.55:
					var b := ease_k((k - 0.35) / 0.2)
					rx = -0.4 + 0.9 * b
					fwd = -0.06 + 0.26 * b
					sy *= 1 + 0.18 * b
					sx *= 1 - 0.1 * b
				else:
					var c := 1 - ease_k((k - 0.55) / 0.45)
					rx = 0.5 * c
					fwd = 0.2 * c
					sy *= 1 + 0.18 * c
					sx *= 1 - 0.1 * c
			"attack2":
				# 2타: 옆으로 휘두르기 (몸을 비틀었다가 반대로)
				var s2 := ease_k(k / 0.4) if k < 0.4 else 1 - ease_k((k - 0.4) / 0.6)
				spin = (-0.7 if k < 0.4 else 0.7) * s2
				fwd = 0.12 * s2
				sx *= 1 + 0.08 * s2
			"smash":
				# 3타 강타: 높이 뛰어 내려찍기
				if k < 0.45:
					var j := ease_k(k / 0.45)
					py += j * 0.32
					rx = -0.5 * j
					sy *= 1 + 0.2 * j
					sx *= 1 - 0.1 * j
				else:
					var dn := 1 - ease_k((k - 0.45) / 0.55)
					py += 0.32 * maxf(0, dn - 0.6) * 2.5
					rx = 0.6 * dn
					fwd = 0.2 * dn
					sy *= 1 - 0.25 * dn
					sx *= 1 + 0.22 * dn
			"hit":
				var h := 1 - k
				fwd = -0.14 * h
				rx = -0.45 * h
				sx *= 1 + 0.25 * h
				sy *= 1 - 0.2 * h
			"skill":
				py += sin(k * PI) * 0.38
				spin = ease_k(k) * TAU
				sy *= 1 + sin(k * PI) * 0.15
			"slam":
				if k < 0.35:
					var u := ease_k(k / 0.35)
					py += u * 0.35
					sy *= 1 + 0.25 * u
					sx *= 1 - 0.12 * u
					rx = -0.2 * u
				else:
					var v := 1 - ease_k((k - 0.35) / 0.65)
					sy *= 1 - 0.35 * v
					sx *= 1 + 0.3 * v
					rx = 0.25 * v
		if k >= 1:
			m.act = null
	var f: float = st.get("facing", 0.0)
	body.position = Vector3(px + sin(f) * fwd, py, cos(f) * fwd)
	# three.js 의 YXZ 순서와 같게: 먼저 방향(Y), 그다음 앞뒤 기울기(X), 옆 흔들림(Z)
	body.basis = Basis(Vector3.UP, f + spin) * Basis(Vector3.RIGHT, rx) * Basis(Vector3.BACK, rz)
	var big: float = st.get("scale", 1.0)
	body.scale = Vector3(sx * big, sy * big, sx * big)


## 피격 번쩍임: 잠깐 하얗게
func flash(m: TDModels.Model, on: bool) -> void:
	if m.flash_on == on:
		return
	m.flash_on = on
	for mi in m.meshes:
		if on:
			mi.set_meta("mat0", mi.material_override)
			mi.material_override = art.white_mat
		elif mi.has_meta("mat0"):
			mi.material_override = mi.get_meta("mat0")


## 체력이 줄었으면 피격 연출 (너무 잦지 않게)
func check_hit(m: TDModels.Model, hp: float, dt: float) -> void:
	m.hit_cd = maxf(0.0, m.hit_cd - dt)
	m.flash_t = maxf(0.0, m.flash_t - dt)
	if m.last_hp >= 0 and hp < m.last_hp - 0.5 and m.hit_cd <= 0:
		m.hit_cd = 0.3
		m.flash_t = 0.09
		if m.anim != null:
			if m.anim.current in ["", "idle", "walk"]:
				m.anim.trigger("hit")
		else:
			play_act(m, "hit")
	m.last_hp = hp
	if m.anim != null:
		if m.flash_t > 0:
			m.anim.set_tint(Color.WHITE, 0.9)
		else:
			m.anim.set_tint(m.tint0, 0.45)
	else:
		flash(m, m.flash_t > 0)


# ======================================================================
# 이펙트
# ======================================================================
func add_fx(node: Node3D, dur: float, upd: Callable) -> void:
	add_child(node)
	effects.append({"node": node, "t": 0.0, "dur": dur, "update": upd})


func ring(x: float, y: float, r: float, c, dur: float = 0.35, h: float = 0.08) -> void:
	var m := art.ground_disc(c, 0.9, 0.75)
	m.position = Vector3(x, h, y)
	var mat: ShaderMaterial = m.material_override
	var color := TDArt.col(c)
	add_fx(m, dur, func(k, _d):
		var s := maxf(0.05, r * (0.3 + 0.7 * k))
		m.scale = Vector3(s, 1, s)
		mat.set_shader_parameter("color", Color(color, 0.9 * (1 - k))))


func disc(x: float, y: float, r: float, c, dur: float, opacity: float = 0.45) -> void:
	var m := art.ground_disc(c, opacity)
	m.position = Vector3(x, 0.05, y)
	m.scale = Vector3(r, 1, r)
	var mat: ShaderMaterial = m.material_override
	var color := TDArt.col(c)
	add_fx(m, dur, func(k, _d):
		mat.set_shader_parameter("color", Color(color, opacity * (1.0 if k < 0.8 else (1 - k) / 0.2))))


func burst(x: float, y: float, c, h: float = 0.3, size: float = 1.0) -> void:
	var m := MeshInstance3D.new()
	m.mesh = TDArt.gem(0.25)
	var mat := art.fx_mat(c, 0.9)
	m.material_override = mat
	m.position = Vector3(x, h, y)
	add_fx(m, 0.3, func(k, _d):
		m.scale = Vector3.ONE * size * (1 + k * 1.5)
		mat.albedo_color.a = 0.9 * (1 - k))


## 두 점을 잇는 빛줄기
func beam(a: Vector3, b: Vector3, c, width: float, dur: float = 0.22) -> void:
	var len := a.distance_to(b)
	if len < 0.01:
		return
	var m := MeshInstance3D.new()
	m.mesh = TDArt.box(1, 1, 1)
	var mat := art.fx_mat(c, 0.95)
	m.material_override = mat
	var node := Node3D.new()
	node.add_child(m)
	add_fx(node, dur, func(k, _d):
		mat.albedo_color.a = 0.95 * (1 - k)
		var w: float = width * (1 - k * 0.5)
		m.scale = Vector3(w, w, len))
	node.position = (a + b) * 0.5
	node.look_at_from_position(node.position, b, Vector3.UP if absf((b - a).normalized().y) < 0.99 else Vector3.RIGHT)


func pillar(x: float, y: float, c, r: float, dur: float) -> void:
	var m := MeshInstance3D.new()
	var cm := TDArt.cyl(r, r, 6, 12)
	cm.cap_top = false
	cm.cap_bottom = false
	m.mesh = cm
	var mat := art.fx_mat(c, 0.6)
	m.material_override = mat
	m.position = Vector3(x, 3, y)
	add_fx(m, dur, func(k, _d):
		mat.albedo_color.a = 0.6 * (1 - k)
		m.scale = Vector3(1 + k * 0.6, 1, 1 + k * 0.6))


func meteor(x: float, y: float) -> void:
	var m := art.part(TDArt.gem(0.4), 0xff5722, 0.08)
	var sx := x + 2.5
	var sy := y - 2.5
	add_fx(m, 0.9, func(k, _d):
		m.position = Vector3(sx + (x - sx) * k, 6 * (1 - k) + 0.3, sy + (y - sy) * k)
		m.rotation.x += 0.2
		m.rotation.y += 0.15)
	var sh := art.shadow(0.5)
	sh.position = Vector3(x, 0.03, y)
	add_fx(sh, 0.9, func(k, _d):
		var s: float = 0.3 + k * 1.2
		sh.scale = Vector3(s, 1, s))


func torrent(pts: Array, c) -> void:
	if pts.size() < 2:
		return
	var g := Node3D.new()
	var mat := art.fx_mat(c, 0.75)
	for i in range(pts.size() - 1):
		var a := Vector3(pts[i].x, 0.25, pts[i].y)
		var b := Vector3(pts[i + 1].x, 0.25, pts[i + 1].y)
		if a.distance_to(b) < 0.01:
			continue
		var seg := MeshInstance3D.new()
		var cm := TDArt.cyl(0.16, 0.16, a.distance_to(b) + 0.05, 6)
		seg.mesh = cm
		seg.material_override = mat
		var holder := Node3D.new()
		holder.add_child(seg)
		seg.rotation.x = PI / 2
		g.add_child(holder)
		holder.position = (a + b) * 0.5
		holder.basis = Basis.looking_at(b - a, Vector3.UP)
	add_fx(g, 0.4, func(k, _d):
		mat.albedo_color.a = 0.75 * (1 - k))


## 스프라이트 시트 이펙트 (data/assets.json 의 effects). 없으면 false → 도형 효과 사용
func sprite_fx(id: String, x: float, y: float, h = null, size: float = 0.0, delay: float = 0.0) -> bool:
	if assets == null or not assets.has_fx(id):
		return false
	var e: Dictionary = assets.m.effects[id]
	var tex: Texture2D = assets.textures[id]
	var cols_n := int(e.cols)
	var rows_n := int(e.rows)
	var frames := int(e.frames)
	var fps := float(e.fps)
	var sz: float = size if size > 0 else float(e.size)
	var ground := bool(e.get("ground", false))
	var mi := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(sz, sz)
	mi.mesh = q
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_texture = tex
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD if e.get("blend") == "add" else BaseMaterial3D.BLEND_MODE_MIX
	mat.uv1_scale = Vector3(1.0 / cols_n, 1.0 / rows_n, 1)
	mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	if not ground:
		mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	mi.material_override = mat
	if ground:
		mi.rotation.x = -PI / 2
		mi.position = Vector3(x, 0.06, y)
	else:
		mi.position = Vector3(x, h if h != null else sz * 0.45, y)
	var dur := frames / fps + delay
	var tt := [-delay]
	mi.visible = delay <= 0
	add_fx(mi, dur, func(_k, d):
		tt[0] += d
		if tt[0] < 0:
			return
		mi.visible = true
		var f := mini(frames - 1, int(tt[0] * fps))
		mat.uv1_offset = Vector3(float(f % cols_n) / cols_n, float(f / cols_n) / rows_n, 0))
	return true


# ======================================================================
# 매 프레임: 게임 상태 → 화면
# ======================================================================
func _act(mm: TDModels.Model, name: String, no_kick: bool = false) -> void:
	if mm == null:
		return
	if mm.anim != null and mm.anim.trigger(name):
		return
	if mm.anim != null or mm.is_tower:
		if not no_kick:
			mm.kick = 1.0
		return
	play_act(mm, "skill" if name == "walk" else name)


func sync(game: TDGame, dt: float, events: Array) -> void:
	time += dt
	var t := time
	for ev in events:
		_on_event(game, ev)
	# 전투 북: 타워마다 금색 고리가 둥둥
	if game.drum_until > game.time:
		drum_fx_t -= dt
		if drum_fx_t <= 0:
			drum_fx_t = 0.5
			for tw in game.towers:
				ring(tw.x, tw.y, 0.8, 0xffca28, 0.45)

	# 타워
	var alive := {}
	for tw in game.towers:
		alive[tw.uid] = true
		var key := "%s%d%s" % [tw.type, tw.level, tw.special]
		var m: TDModels.Model = tower_m.get(tw.uid)
		if m != null and m.key != key:
			m.root.queue_free()
			m = null
		if m == null:
			m = models.tower(tw.type, tw.level, tw.special)
			m.key = key
			m.root.position = Vector3(tw.x, 0, tw.y)
			add_child(m.root)
			tower_m[tw.uid] = m
		m.kick = maxf(0.0, m.kick - dt * 6)
		var head := m.head
		var cur := head.rotation.y
		var diff := atan2(sin(tw.aim - cur), cos(tw.aim - cur))
		head.rotation.y = cur + diff * minf(1.0, dt * 10)
		if m.anim == null:
			m.body.scale.y = m.body.scale.x * (1 - m.kick * 0.05)
		if m.orb != null:
			m.orb.rotation.y += dt * 1.5
			m.orb.position.y += sin(t * 3) * 0.002
		if m.ring != null:
			m.ring.rotate_object_local(Vector3.UP, dt * 2)
		if m.flag != null:
			m.flag.rotation.y = sin(t * 4) * 0.3
		if m.halo != null:
			var hasted: bool = tw.haste_until > game.time
			m.halo.rotation.y += dt * (6.0 if hasted else 1.2)
			m.halo.scale = Vector3.ONE * (1 + sin(t * (12.0 if hasted else 3.0)) * (0.25 if hasted else 0.06))
		# 함정 타워: 길 위의 덫 (장전 중이면 납작)
		if tw.type == "trap":
			var tk := "%s:%d" % [tw.trap_key, tw.traps.size()]
			if m.trap_key != tk:
				if m.trap_group != null:
					m.trap_group.queue_free()
				var tg := Node3D.new()
				for tr in tw.traps:
					var tm := models.trap_mesh(tw.special)
					tm.position = Vector3(tr.x - tw.x, 0.01, tr.y - tw.y)
					tg.add_child(tm)
				m.root.add_child(tg)
				m.trap_group = tg
				m.trap_key = tk
			for i in range(tw.traps.size()):
				if i >= m.trap_group.get_child_count():
					break
				var tm: Node3D = m.trap_group.get_child(i)
				var tr: Dictionary = tw.traps[i]
				var ready: bool = tr.ready_at <= game.time
				var sy := 1.0 if ready else 0.35 + 0.4 * maxf(0.0, 1 - (tr.ready_at - game.time) / 3.0)
				tm.scale = Vector3(1, tm.scale.y + (sy - tm.scale.y) * minf(1.0, dt * 10), 1)
	for k in tower_m.keys():
		if not alive.has(k):
			tower_m[k].root.queue_free()
			tower_m.erase(k)

	# 아군 유닛
	alive = {}
	for u in game.units:
		alive[u.uid] = true
		var m: TDModels.Model = unit_m.get(u.uid)
		if m == null:
			m = models.unit(u)
			add_child(m.root)
			unit_m[u.uid] = m
		m.root.visible = not u.dead
		if u.dead:
			continue
		m.root.position = Vector3(u.x, 0, u.y)
		m.kick = maxf(0.0, m.kick - dt * 6)
		if m.anim != null:
			m.anim.set_state("walk" if u.walking else "idle")
		if u.kind != "rock":
			if m.anim != null:
				m.body.rotation.y = u.facing
				m.body.position = Vector3(sin(u.facing), 0, cos(u.facing)) * m.kick * 0.08
			else:
				pose(m, dt, {"walking": u.walking, "facing": u.facing, "time": t})
			check_hit(m, u.hp, dt)
		models.set_hp(m, u.hp / u.max_hp, u.kind == "rock" or u.kind == "cat")
		if u == game.cat and game.duel != null:  # 보스전: 화면 위 체력바 사용
			m.hp_bg.visible = false
			m.hp_fg.visible = false
	for k in unit_m.keys():
		if not alive.has(k):
			unit_m[k].root.queue_free()
			unit_m.erase(k)

	# 적
	alive = {}
	for e in game.enemies:
		alive[e.uid] = true
		var m: TDModels.Model = enemy_m.get(e.uid)
		if m == null:
			m = models.enemy(e.type)
			add_child(m.root)
			enemy_m[e.uid] = m
		var body := m.body
		var gt := game.time
		m.root.position = Vector3(e.x, 0, e.y)
		var stunned: bool = e.stun_until > gt
		var frozen: bool = e.frozen_until > gt
		var facing := body.rotation.y
		if not stunned:
			facing = atan2(e.dir_x, e.dir_y)
		m.kick = maxf(0.0, m.kick - dt * 6)
		var ph: float = t * 8 * e.speed + m.phase
		var moving := not stunned and e.blocked_by == null
		var duel_boss: bool = game.duel != null and game.duel.boss == e
		if duel_boss:
			facing = atan2(game.cat.x - e.x, game.cat.y - e.y)
		# 보스전: 보스가 커 보이도록 (위압감)
		m.big += ((1.35 if duel_boss else 1.0) - m.big) * minf(1.0, dt * 4)
		var windup := 0.0
		if duel_boss:
			for a in game.duel.attacks:
				windup = maxf(windup, (game.duel.t - a.start) / maxf(0.01, a.at - a.start))
		var base_y := 0.9 + sin(ph * 0.5) * 0.08 if e.flying else 0.0
		if m.anim != null:
			body.rotation.y = facing
			body.position.y = base_y
			body.scale = Vector3.ONE * m.big * (1 + m.kick * 0.12)
		else:
			if not frozen:
				m.frozen_t = 0
			elif m.frozen_t == 0:
				m.frozen_t = t
			pose(m, 0.0 if frozen else dt, {"walking": moving and not e.flying, "stunned": stunned and not frozen,
				"windup": minf(1.0, windup), "facing": facing, "time": m.frozen_t if frozen else t, "base_y": base_y, "scale": m.big})
		if duel_boss:
			boss_height = m.height * m.big
		if m.wing != null:
			m.wing.rotation.z = 0.0 if frozen else sin(ph * 2) * 0.3
		var stag: bool = duel_boss and game.duel.stagger_until > game.duel.t
		m.stun.visible = (stunned and not frozen) or stag
		if m.stun.visible:
			m.stun.rotation.y += dt * 6
		var status = null
		if frozen:
			status = Color("e1f5fe")
		elif e.burn_until > gt:
			status = Color("ff8a65")
		elif e.vuln_until > gt:
			status = Color("ba68c8")
		elif e.expose_until > gt or stag:
			status = Color("fff176")
		elif windup > 0.05:
			status = Color("ff1744")
		elif e.eating_until > gt:
			status = Color("ffe082")
		elif bool(e.def.get("flying", false)) and not e.flying:
			status = Color("80cbc4")
		elif e.mark_until > gt:
			status = Color("fff9c4")
		elif e.slow_until > gt and e.slow_amt >= 0.5:
			status = Color("dce775")
		if m.anim != null:
			m.anim.set_state("walk" if moving else "idle")
			m.tint0 = status
			m.anim.set_speed(0.0 if frozen else 1.0)
		elif m.main_mesh != null:
			var c: Color = status if status != null else m.base_color
			if status == Color("ff1744"):
				c = Color("ff5252") if int(t * 12) % 2 else m.base_color  # 예고: 빨갛게 깜빡
			var mat := art.toon(c)
			if m.flash_on:
				m.main_mesh.set_meta("mat0", mat)
			else:
				m.main_mesh.material_override = mat
		check_hit(m, e.hp, dt)
		models.set_hp(m, e.hp / e.max_hp)
		if duel_boss:
			m.hp_bg.visible = false
			m.hp_fg.visible = false
	for k in enemy_m.keys():
		if not alive.has(k):
			enemy_m[k].root.queue_free()
			enemy_m.erase(k)

	_sync_zones(game, dt, t)
	_sync_projectiles(game, dt)
	_sync_duel(game)

	# 효과
	var keep := []
	for fx in effects:
		fx.t += dt
		var k: float = fx.t / fx.dur
		if k >= 1:
			fx.node.queue_free()
			continue
		fx.update.call(k, dt)
		keep.append(fx)
	effects = keep


func _sync_zones(game: TDGame, dt: float, t: float) -> void:
	var alive := {}
	for z in game.zones:
		alive[z.uid] = true
		var m: Node3D = zone_m.get(z.uid)
		if m == null:
			m = Node3D.new()
			var fx_id := "fx.fireZone" if z.kind == "fire" else ("fx.blackhole" if z.kind == "hole" else "")
			var d := art.ground_disc(0xff7043 if z.kind == "fire" else (0x6d4c41 if z.kind == "spike" else 0x311b92), 0.45)
			d.scale = Vector3(z.r, 1, z.r)
			d.position.y = 0.05
			m.add_child(d)
			if fx_id != "" and assets != null and assets.has_fx(fx_id):
				pass  # 반복 스프라이트 지역 효과는 에셋이 생기면 sprite_fx 로 확장
			if z.kind == "spike":
				for si in range(9):
					var sa := si / 9.0 * TAU
					var sr: float = z.r * (0.15 if si % 3 == 0 else 0.6)
					var spk := art.mesh_basic(TDArt.cone(0.06, 0.3, 4), 0xeceff1)
					spk.position = Vector3(cos(sa) * sr, 0.15, sin(sa) * sr)
					m.add_child(spk)
			elif z.kind == "fire":
				for i in range(7):
					var a := i / 7.0 * TAU
					var rr: float = z.r * (0.25 + (i % 3) * 0.25)
					var f := art.mesh_basic(TDArt.cone(0.1, 0.35, 4), 0xffab00 if i % 2 else 0xff3d00)
					f.position = Vector3(cos(a) * rr, 0.18, sin(a) * rr)
					m.add_child(f)
			else:
				var rg := art.mesh_basic(TDArt.torus(z.r * 0.7, 0.05, 24), 0xce93d8)
				rg.position.y = 0.1
				var core := art.mesh_basic(TDArt.sphere(0.22, 10, 8), 0x000000)
				core.position.y = 0.4
				m.add_child(rg)
				m.add_child(core)
			m.position = Vector3(z.x, 0, z.y)
			zone_m[z.uid] = m
			add_child(m)
		var i := 0
		for c in m.get_children():
			if i > 0 and z.kind == "fire":
				c.scale.y = 0.7 + absf(sin(t * 10 + i)) * 0.6
			if i > 0 and z.kind == "spike":
				c.scale.y = 0.5 + absf(sin(t * 7 + i * 1.7)) * 0.8
			i += 1
		if z.kind == "hole":
			m.rotation.y += dt * 4
	for k in zone_m.keys():
		if not alive.has(k):
			zone_m[k].queue_free()
			zone_m.erase(k)


func _sync_projectiles(game: TDGame, dt: float) -> void:
	var alive := {}
	for p in game.projectiles:
		alive[p.uid] = true
		var m: Node3D = proj_m.get(p.uid)
		if m == null:
			m = models.projectile(p)
			var tm: TDModels.Model = tower_m.get(p.tower_uid)
			m.set_meta("h0", tm.top_y if tm != null else p.h0)
			add_child(m)
			proj_m[p.uid] = m
		var total := maxf(0.01, Vector2(p.tx - p.sx, p.ty - p.sy).length())
		var done := Vector2(p.x - p.sx, p.y - p.sy).length()
		var k := minf(1.0, done / total)
		var target_h := 1.0 if p.target.flying else 0.3
		var h0: float = m.get_meta("h0")
		var h := h0 + (target_h - h0) * k
		if p.kind in ["bomb", "boulder", "fireball"]:
			h += sin(k * PI) * 0.9
		m.position = Vector3(p.x, h, p.y)
		var to := Vector3(p.tx, target_h, p.ty)
		if to.distance_to(m.position) > 0.01 and absf((to - m.position).normalized().y) < 0.999:
			m.look_at(to, Vector3.UP)
		if not (p.kind in ["arrow", "bullet"]):
			m.rotate_object_local(Vector3.BACK, dt * 10)
	for k in proj_m.keys():
		if not alive.has(k):
			proj_m[k].queue_free()
			proj_m.erase(k)


## 보스전: 아레나 경계, 보스 공격 예고 원 (안쪽이 차오르면 피해) + 카메라를 가리는 나무·타워 숨김
func _sync_duel(game: TDGame) -> void:
	var d := game.duel
	duel_group.visible = d != null
	var keep := []
	if d != null:
		arena_ring.position = Vector3(d.arena.x, 0.04, d.arena.y)
		arena_ring.scale = Vector3(d.arena.r, 1, d.arena.r)
		for a in d.attacks:
			var tm = null
			for x in tele:
				if is_same(x.a, a):
					tm = x
			if tm == null:
				var g := Node3D.new()
				var fill := art.ground_disc(Color("ff5252"), 0.35)
				var edge := art.ground_disc(Color("ff1744"), 0.9, 0.92)
				g.add_child(fill)
				g.add_child(edge)
				g.position = Vector3(a.x, 0.05, a.y)
				g.scale = Vector3(a.r, 1, a.r)
				duel_group.add_child(g)
				tm = {"a": a, "node": g, "fill": fill}
				tele.append(tm)
			var k := minf(1.0, (d.t - a.start) / maxf(0.01, a.at - a.start))
			tm.fill.scale = Vector3.ONE * maxf(0.02, k)
			keep.append(tm)
	for x in tele:
		if not (x in keep):
			x.node.queue_free()
	tele = keep

	# 카메라와 고양이 사이를 가리는 나무·건물·타워는 잠깐 숨김
	var cam := camera.global_position
	var on := d != null and cam_blend > 0.3
	var cx := game.cat.x if on else 0.0
	var cz := game.cat.y if on else 0.0
	for o in board.get_children():
		if o.has_meta("blocker"):
			_hide_if_blocking(o, on, cam, cx, cz)
	for k in tower_m:
		_hide_if_blocking(tower_m[k].root, on, cam, cx, cz)


func _hide_if_blocking(o: Node3D, on: bool, cam: Vector3, cx: float, cz: float) -> void:
	if not on:
		if o.get_meta("duel_hidden", false):
			o.visible = true
			o.set_meta("duel_hidden", false)
		return
	var p := o.position
	var vx := cx - cam.x
	var vz := cz - cam.z
	var l2 := vx * vx + vz * vz
	if l2 == 0:
		l2 = 1
	var k := clampf(((p.x - cam.x) * vx + (p.z - cam.z) * vz) / l2, 0, 1)
	var qx := cam.x + vx * k - p.x
	var qz := cam.z + vz * k - p.z
	var block := Vector2(qx, qz).length() < 0.65 and k < 0.97
	if block != o.get_meta("duel_hidden", false):
		o.set_meta("duel_hidden", block)
		o.visible = not block


func _on_event(game: TDGame, ev: Dictionary) -> void:
	var m: TDModels.Model
	match ev.type:
		"kill":
			var e: TDGame.Enemy = ev.enemy
			m = enemy_m.get(e.uid)
			if m != null and m.anim != null and m.anim.has_anim("die"):
				# 죽는 동작이 있는 모델은 잠깐 남겨 두고 재생
				enemy_m.erase(e.uid)
				m.anim.trigger("die")
				m.anim.set_tint(null)
				m.hp_bg.visible = false
				m.hp_fg.visible = false
				m.stun.visible = false
				var root := m.root
				remove_child(root)
				add_fx(root, minf(2.0, m.anim.duration("die") + 0.3), func(_k, _d): pass)
			elif m != null and m.anim == null:
				# 도형 모델: 통 튀어올라 빙글 돌며 작아짐 (뿅)
				enemy_m.erase(e.uid)
				m.hp_bg.visible = false
				m.hp_fg.visible = false
				m.stun.visible = false
				flash(m, false)
				var db := m.body
				var y0 := db.position.y
				var s0 := db.scale.x
				var root2 := m.root
				remove_child(root2)
				add_fx(root2, 0.4, func(k, _d):
					db.position.y = y0 + sin(k * PI) * 0.35
					db.rotation.y += 0.35
					db.rotation.z = k * 1.2
					db.scale = Vector3.ONE * (s0 * (1 + k * 0.5 if k < 0.4 else 1.2 * (1 - (k - 0.4) / 0.6)) + 0.001))
			if not sprite_fx("fx.kill", e.x, e.y, 1.0 if e.flying else 0.35):
				burst(e.x, e.y, TDModels.ENEMY_LOOK.get(e.type, {"color": 0xffffff}).color, 1.0 if e.flying else 0.3)
		"explode":
			var sfx := false
			if ev.get("big", false):
				sfx = sprite_fx("fx.meteor", ev.x, ev.y)
			elif not ev.get("arrows", false):
				sfx = sprite_fx("fx.explode", ev.x, ev.y, null, maxf(1.0, ev.r * 2))
			if not sfx:
				ring(ev.x, ev.y, ev.r, ev.color, 0.6 if ev.get("big", false) else 0.35)
				if ev.get("big", false):
					burst(ev.x, ev.y, 0xff7043, 0.4, 2.2)
		"hit":
			if ev.projectile.kind == "curse":
				burst(ev.projectile.x, ev.projectile.y, 0x8e24aa, 0.4, 0.6)
		"build", "sell":
			ring(ev.tower.x, ev.tower.y, 0.7, 0xffffff, 0.3)
		"upgrade":
			if not sprite_fx("fx.upgrade", ev.tower.x, ev.tower.y):
				ring(ev.tower.x, ev.tower.y, 0.9, 0xffd54f, 0.5)
				if ev.special:
					pillar(ev.tower.x, ev.tower.y, 0xffe082, 0.4, 0.6)
		"shot":
			_act(tower_m.get(ev.tower.uid), "attack")
		"unitAttack":
			if not (game.duel != null and ev.unit == game.cat):
				_act(unit_m.get(ev.unit.uid), "attack")
		"enemyAttack":
			_act(enemy_m.get(ev.enemy.uid), "attack")
		"duelStart":
			boss_height = 1.4
		"duelTelegraph":
			if ev.first:
				m = enemy_m.get(ev.boss.uid)
				if m != null and m.anim != null:
					m.anim.trigger("skill" if ev.attack.id in ["rockrain", "dash"] else "attack")
		"duelImpact":
			_act(enemy_m.get(ev.boss.uid), "slam", true)
			ring(ev.attack.x, ev.attack.y, ev.attack.r, 0xff5252 if ev.hit else 0xffffff, 0.4)
			shake = 1.0 if ev.hit else maxf(shake, 0.35)
		"heroAttack":
			m = unit_m.get(ev.unit.uid)
			if m != null and m.anim != null:
				m.anim.trigger("skill" if ev.last else "attack")
			elif m != null:
				play_act(m, "smash" if ev.last else ("attack2" if ev.combo == 1 else "attack"))
			if ev.hit:
				var hx: float = (ev.unit.x + ev.target.x) / 2
				var hy: float = (ev.unit.y + ev.target.y) / 2
				if not sprite_fx("fx.kill", hx, hy, 0.5, 1.2 if ev.last else 0.7):
					burst(hx, hy, 0xffe082 if ev.last else 0xffffff, 0.5, 1.1 if ev.last else 0.55)
				if ev.last:
					shake = maxf(shake, 0.5)
		"duelSkill":
			_act(unit_m.get(game.cat.uid), "skill", true)
			match ev.id:
				"spin":
					if not sprite_fx("fx.shockwave", ev.x, ev.y, null, ev.r * 2):
						ring(ev.x, ev.y, ev.r, 0xffe082, 0.35, 0.3)
				"dash":
					ring(ev.x, ev.y, 0.45, 0x90caf9, 0.3)
					burst(ev.x, ev.y, 0x90caf9, 0.4, 0.6)
				"charge":
					ring(ev.x, ev.y, 0.5, 0xffe082, 0.3)
					burst(ev.x, ev.y, 0xffffff, 0.3, 0.6)
				_:
					if not sprite_fx("fx.heal", ev.x, ev.y, 0.5, 1.4):
						ring(ev.x, ev.y, ev.r, 0x76ff03, 0.6)
						burst(ev.x, ev.y, 0x76ff03, 0.5, 0.8)
		"trap":
			_act(tower_m.get(ev.tower.uid), "attack")
			var tc = {"spike": 0xeceff1, "sticky": 0xc0ca33, "net": 0x4db6ac, "firework": 0xff7043, "cheese": 0xffd54f}.get(ev.special, 0xbdbdbd)
			burst(ev.x, ev.y, tc, 0.2, 1.0 if ev.special == "firework" else 0.5)
		"rally":
			ring(ev.x, ev.y, 0.5, 0xffffff, 0.45)
			burst(ev.x, ev.y, 0x90caf9, 0.2, 0.5)
		"duelDashHit":
			burst(ev.x, ev.y, 0x90caf9 if ev.kind == "dash" else 0xffe082, 0.5, 0.8)
			shake = maxf(shake, 0.45 if ev.boss else 0.2)
		"duelRoar":
			_act(enemy_m.get(ev.boss.uid), "skill", true)
			ring(ev.boss.x, ev.boss.y, 2.2, 0xff5252, 0.7, 0.2)
			shake = 1.0
		"duelCheese":
			if ev.phase == "start":
				burst(ev.boss.x, ev.boss.y, 0xffd54f, 0.9, 0.9)
			elif ev.phase == "eat":
				if not sprite_fx("fx.heal", ev.boss.x, ev.boss.y, 0.8, 1.6):
					burst(ev.boss.x, ev.boss.y, 0x76ff03, 0.8, 1.2)
		"beam":
			var tw: TDModels.Model = tower_m.get(ev.tower.uid)
			var top := tw.top_y if tw != null else 1.0
			var pts := []
			for i in range(ev.pts.size()):
				var p: Vector2 = ev.pts[i]
				pts.append(Vector3(p.x, top if i == 0 else (1.0 if ev.fly[i - 1] else 0.35), p.y))
			for i in range(pts.size() - 1):
				beam(pts[i], pts[i + 1], ev.color, 0.09 if ev.thick else 0.06, 0.3 if ev.thick else 0.22)
		"torrent":
			torrent(ev.pts, 0x4fc3f7)
			burst(ev.from.x, ev.from.y, 0x81d4fa, 0.3, 1)
		"heal":
			for u in ev.units:
				if not sprite_fx("fx.heal", u.x, u.y, 0.45):
					burst(u.x, u.y, 0x76ff03, 0.45, 0.4)
		"bombardMark":
			# 왕국 포격 예고: 빨간 표시 + 하늘에서 떨어지는 포탄
			disc(ev.x, ev.y, 0.55, 0xef5350, ev.delay, 0.55)
			ring(ev.x, ev.y, 0.55, 0xff1744, ev.delay)
			var sh := art.part(TDArt.sphere(0.16, 10, 8), 0x37474f, 0.05)
			var bx: float = ev.x
			var by: float = ev.y
			add_fx(sh, ev.delay, func(k, _d):
				sh.position = Vector3(bx, 5.0 * (1 - k * k) + 0.2, by))
		"rockBreak":
			burst(ev.unit.x, ev.unit.y, 0x8d6e63, 0.3, 1.6)
		"catMove":
			ring(ev.x, ev.y, 0.45, 0xffb74d, 0.4)
		"ability":
			_on_ability(ev)


func _on_ability(ev: Dictionary) -> void:
	if ev.tower != null:
		var m: TDModels.Model = tower_m.get(ev.tower.uid)
		if m != null and m.anim != null and not m.anim.trigger("skill"):
			m.anim.trigger("attack")
	var fx_id = {"blizzard": "fx.blizzard", "quake": "fx.quake", "shockwave": "fx.shockwave", "judgment": "fx.judgment", "arrowRain": "fx.arrowRain"}.get(ev.id)
	if fx_id != null and sprite_fx(fx_id, ev.x, ev.y, null, 0.0 if fx_id in ["fx.judgment", "fx.arrowRain"] else ev.r * 2):
		return
	var x: float = ev.x
	var y: float = ev.y
	var r: float = ev.r
	match ev.id:
		"meteor":
			meteor(x, y)
		"blizzard":
			disc(x, y, r, 0xe1f5fe, ev.dur, 0.55)
			ring(x, y, r, 0x81d4fa, 0.6)
		"quake":
			ring(x, y, r, 0x8d6e63, 0.7)
			disc(x, y, r, 0x6d4c41, 0.6, 0.35)
		"shockwave":
			ring(x, y, r, 0xffeb3b, 0.6)
		"judgment":
			pillar(x, y, 0xfff59d, 0.35, 0.7)
		"arrowRain":
			disc(x, y, r, 0xd7ccc8, 1.2, 0.3)
		"spikeField", "chainPop":
			ring(x, y, r, 0xff7043, 0.5)
		"stickyBomb":
			disc(x, y, r, 0xc0ca33, 2, 0.4)
			ring(x, y, r, 0xdce775, 0.5)
		"skyNet":
			ring(x, y, r, 0x4db6ac, 0.7, 1.0)
		"cheeseFeast":
			disc(x, y, r, 0xffd54f, 3, 0.3)
			burst(x, y, 0xffd54f, 0.3, 1.4)
		"bigCheer":
			ring(x, y, r, 0xef5350, 0.6, 0.5)
			burst(x, y, 0xffcdd2, 1.0, 1.0)
		"flare":
			pillar(x, y, 0xfff9c4, 0.2, 0.6)
			disc(x, y, r, 0xfff59d, 1.0, 0.25)
		"churu":
			ring(x, y, r, 0x76ff03, 0.6)
		"jackpot":
			burst(x, y, 0xffd700, 1.0, 1.6)
			ring(x, y, r, 0xffd700, 0.8)
		"resonance":
			ring(x, y, r, 0xb39ddb, 0.8, 0.3)
			pillar(x, y, 0xd1c4e9, 0.25, 0.6)
		# 전투 중 상점 아이템
		"item_freeze":
			disc(x, y, r, 0xe1f5fe, ev.dur, 0.55)
			ring(x, y, r, 0x4fc3f7, 0.7)
			burst(x, y, 0xb3e5fc, 0.6, 1.6)
		"item_firebomb":
			ring(x, y, r, 0xff7043, 0.5)
		"item_drum":
			for k in tower_m:
				var tm: TDModels.Model = tower_m[k]
				ring(tm.root.position.x, tm.root.position.z, 0.9, 0xffca28, 0.6)
				pillar(tm.root.position.x, tm.root.position.z, 0xffe082, 0.25, 0.5)
		"item_bombard":
			pass  # 적마다 bombardMark 예고


func clear_units() -> void:
	for dict in [tower_m, unit_m, enemy_m]:
		for k in dict:
			dict[k].root.queue_free()
		dict.clear()
	for dict in [proj_m, zone_m]:
		for k in dict:
			dict[k].queue_free()
		dict.clear()
	for fx in effects:
		fx.node.queue_free()
	effects = []
	for x in tele:
		x.node.queue_free()
	tele = []
	cam_blend = 0
	duel_cam = {}
