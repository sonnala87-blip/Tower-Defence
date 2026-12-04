class_name TDArt
extends RefCounted
## 도형 모델용 재료와 부품 (툰 셰이딩 + 뒤집은 외곽선). HTML 판 view.js 의 mat/part/shadow 와 같다.

const TOON := preload("res://shaders/toon.gdshader")
const RING := preload("res://shaders/ring.gdshader")
const OUTLINE_COLOR := Color("1f2430")

var _toon := {}
var _basic := {}
var outline_mat: StandardMaterial3D
var white_mat: ShaderMaterial
var _plane: PlaneMesh


func _init() -> void:
	outline_mat = StandardMaterial3D.new()
	outline_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	outline_mat.cull_mode = BaseMaterial3D.CULL_FRONT
	outline_mat.albedo_color = OUTLINE_COLOR
	white_mat = toon(Color.WHITE).duplicate()
	white_mat.set_shader_parameter("tint", Color(1, 1, 1, 1))
	_plane = PlaneMesh.new()
	_plane.size = Vector2(2, 2)


static func col(c) -> Color:
	if c is Color:
		return c
	if c is String:
		return Color(c)
	return Color.hex(int(c) << 8 | 0xff)


## 툰 재료 (색마다 하나씩 공유)
func toon(c) -> ShaderMaterial:
	var color := col(c)
	var key := color.to_html()
	if not _toon.has(key):
		var m := ShaderMaterial.new()
		m.shader = TOON
		m.set_shader_parameter("albedo", color)
		_toon[key] = m
	return _toon[key]


## 빛을 받지 않는 단색 재료 (눈, 빛나는 구슬, 이펙트)
func basic(c, alpha: float = 1.0, no_depth: bool = false) -> StandardMaterial3D:
	var color := col(c)
	var key := "%s:%.2f:%s" % [color.to_html(), alpha, no_depth]
	if not _basic.has(key):
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.albedo_color = Color(color, alpha)
		if alpha < 1.0:
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			m.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
		if no_depth:
			m.no_depth_test = true
			m.render_priority = 10
		_basic[key] = m
	return _basic[key]


## 이펙트용: 매번 새 재료 (투명도를 따로 움직이므로)
func fx_mat(c, alpha: float = 0.9) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = Color(col(c), alpha)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


## 메시 + 외곽선 (외곽선 = 같은 메시를 조금 키워 뒷면만 칠함)
func part(mesh: Mesh, c, outline: float = 0.08) -> Node3D:
	var g := Node3D.new()
	var m := MeshInstance3D.new()
	m.mesh = mesh
	m.material_override = toon(c)
	m.set_meta("body", true)
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	g.add_child(m)
	if outline > 0:
		var o := MeshInstance3D.new()
		o.mesh = mesh
		o.material_override = outline_mat
		o.scale = Vector3.ONE * (1.0 + outline)
		o.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		o.set_meta("outline", true)
		g.add_child(o)
	return g


func mesh_basic(mesh: Mesh, c, alpha: float = 1.0) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	m.mesh = mesh
	m.material_override = basic(c, alpha)
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return m


## 바닥 원 / 고리 (반지름 1 기준, scale 로 크기 조절). inner > 0 이면 고리
func ground_disc(c, alpha: float, inner: float = 0.0, soft: float = 0.0) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	m.mesh = _plane
	var mat := ShaderMaterial.new()
	mat.shader = RING
	mat.set_shader_parameter("color", Color(col(c), alpha))
	mat.set_shader_parameter("inner", inner)
	mat.set_shader_parameter("soft", soft)
	m.material_override = mat
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return m


## 바닥 원형 그림자
func shadow(r: float) -> MeshInstance3D:
	var s := ground_disc(Color.BLACK, 0.22, 0.0, 0.6)
	s.scale = Vector3(r, 1, r)
	s.position.y = 0.02
	return s


# ---------------- 도형 ----------------
static func box(x: float, y: float, z: float) -> BoxMesh:
	var b := BoxMesh.new()
	b.size = Vector3(x, y, z)
	return b


static func cyl(top: float, bottom: float, h: float, seg: int = 8) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.top_radius = top
	c.bottom_radius = bottom
	c.height = h
	c.radial_segments = seg
	c.rings = 1
	return c


static func cone(r: float, h: float, seg: int = 6) -> CylinderMesh:
	return cyl(0.0, r, h, seg)


static func sphere(r: float, seg: int = 10, rings: int = 6) -> SphereMesh:
	var s := SphereMesh.new()
	s.radius = r
	s.height = r * 2
	s.radial_segments = seg
	s.rings = rings
	return s


## 각진 돌·보석 모양 (정이십면체 비슷한 낮은 폴리곤 구)
static func gem(r: float) -> SphereMesh:
	return sphere(r, 5, 3)


static func octa(r: float) -> SphereMesh:
	return sphere(r, 4, 2)


## 고리 (바닥과 평행, 축 = Y)
static func torus(r: float, tube: float, seg: int = 12) -> TorusMesh:
	var t := TorusMesh.new()
	t.inner_radius = r - tube
	t.outer_radius = r + tube
	t.rings = seg
	t.ring_segments = 5
	return t
