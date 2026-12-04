class_name TDAssets
extends RefCounted
## 블렌더 에셋 (data/assets.json). 파일이 적힌 항목만 GLB 모델을 쓰고, 나머지는 도형 모델을 쓴다.
## 규격은 docs/ASSET_GUIDE.md (HTML 판과 같은 규격, 같은 ID).
## - 재료는 셀 셰이딩으로 바꾸고 진갈색 외곽선을 자동으로 입힌다.
## - 동작 이름: idle, walk, attack, hit, die, skill (대소문자·접두어 무시, "Armature|Walk" 도 인식)

const TOON := preload("res://shaders/toon.gdshader")
const OUTLINE := preload("res://shaders/outline.gdshader")
const ACTIONS := ["idle", "walk", "attack", "hit", "die", "skill"]

var m: Dictionary
var style: Dictionary
var scenes := {}      # id -> PackedScene
var opts := {}        # id -> 항목 설정
var textures := {}    # id -> Texture2D (이펙트, 맵 바닥·배경)
var errors: Array = []
var loaded: Array = []


## 모델 하나를 화면에 놓은 것
class Instance:
	extends RefCounted
	var root: Node3D
	var player: AnimationPlayer
	var names := {}           # 동작 → 클립 이름
	var materials: Array = [] # 상태 색을 입힐 재료
	var height := 0.5
	var radius := 0.3
	var turret: Node3D
	var state := ""
	var current := ""
	var one_shot := false

	func has_anim(n: String) -> bool:
		return names.has(n)

	func duration(n: String) -> float:
		if not names.has(n):
			return 0.0
		return player.get_animation(names[n]).length

	## 한 번 재생하는 동작 (attack, hit, skill, die). 없으면 false
	func trigger(n: String) -> bool:
		if player == null or not names.has(n):
			return false
		player.stop()
		player.play(names[n], 0.05)
		current = n
		one_shot = n != "die"
		return true

	## 계속 재생하는 동작 (idle, walk). 한 번 재생하는 동작이 끝나면 돌아감
	func set_state(n: String) -> void:
		state = n
		if player == null:
			return
		if one_shot and player.is_playing():
			return
		one_shot = false
		if current == "die":
			return
		var want: String = names.get(n, names.get("idle", ""))
		if want == "":
			return
		if player.current_animation != want or not player.is_playing():
			player.play(want, 0.15)
			current = n

	func set_speed(s: float) -> void:
		if player != null:
			player.speed_scale = s

	## 상태 색 (기절·화상 등) 또는 피격 번쩍임. c == null 이면 원래 색
	func set_tint(c, amount: float = 0.45) -> void:
		for mat in materials:
			mat.set_shader_parameter("tint", Color(c, amount) if c != null else Color(1, 1, 1, 0))


func _init(path: String = "res://data/assets.json") -> void:
	var GD := preload("res://scripts/autoload/game_data.gd")
	m = GD.load_json(path)
	style = m.get("style", {})


func url(f: String) -> String:
	return f if f.begins_with("res://") or f.begins_with("user://") else str(m.get("basePath", "res://assets/")) + f


## 등록된 파일 불러오기. 없거나 실패한 것은 errors 에 적고 도형 모델로 대체
func load_all() -> void:
	var models: Dictionary = m.get("models", {})
	for id in models:
		var o: Dictionary = models[id]
		if not o.get("file"):
			continue
		var res = load(url(o.file)) if ResourceLoader.exists(url(o.file)) else null
		if res is PackedScene:
			scenes[id] = res
			opts[id] = o
			loaded.append(id)
		else:
			errors.append("%s: 불러오기 실패 (%s)" % [id, o.file])
	for id in m.get("effects", {}):
		var e: Dictionary = m.effects[id]
		if e.get("file"):
			_tex(id, e.file)
	for mid in m.get("maps", {}):
		var mp: Dictionary = m.maps[mid]
		for kind in ["ground", "backdrop"]:
			if mp.get(kind):
				_tex("map.%s.%s" % [mid, kind], mp[kind])
		if mp.get("model"):
			var res = load(url(mp.model)) if ResourceLoader.exists(url(mp.model)) else null
			if res is PackedScene:
				scenes["map." + mid] = res
				opts["map." + mid] = mp
			else:
				errors.append("map.%s: 불러오기 실패 (%s)" % [mid, mp.model])


func _tex(id: String, f: String) -> void:
	var t = load(url(f)) if ResourceLoader.exists(url(f)) else null
	if t is Texture2D:
		textures[id] = t
		loaded.append(id)
	else:
		errors.append("%s: 불러오기 실패 (%s)" % [id, f])


func resolve(ids: Array) -> String:
	for id in ids:
		if scenes.has(id):
			return id
	return ""


func has_fx(id: String) -> bool:
	return textures.has(id)


func map_texture(map_id: String, kind: String) -> Texture2D:
	return textures.get("map.%s.%s" % [map_id, kind])


func icon(id: String) -> Texture2D:
	var f = m.get("icons", {}).get(id)
	if not f:
		return null
	return load(url(f)) if ResourceLoader.exists(url(f)) else null


func instance(id: String) -> Instance:
	if not scenes.has(id):
		return null
	var o: Dictionary = opts[id]
	var inst := Instance.new()
	var model: Node3D = scenes[id].instantiate()
	var root := Node3D.new()
	root.add_child(model)
	model.scale = Vector3.ONE * float(o.get("scale", 1.0))
	model.position.y = float(o.get("y", 0.0))
	model.rotation.y = deg_to_rad(float(o.get("rotY", 0.0)))
	inst.root = root
	if style.get("toon", true):
		_toonify(model, inst)
	# 크기 (높이, 바닥 반지름)
	var box := _aabb(root, Transform3D.IDENTITY)
	inst.height = maxf(0.1, box.end.y)
	inst.radius = maxf(0.1, maxf(box.size.x, box.size.z) / 2.0)
	# 동작
	inst.player = _find_player(model)
	if inst.player != null:
		var alias: Dictionary = o.get("anims", {})
		for act in ACTIONS:
			var want := _norm(alias.get(act, act))
			var best := ""
			for clip in inst.player.get_animation_list():
				if _norm(clip) == want:
					best = clip
					break
			if best == "":
				for clip in inst.player.get_animation_list():
					if _norm(clip).contains(want):
						best = clip
						break
			if best != "":
				inst.names[act] = best
				var loop: bool = act == "idle" or act == "walk"
				inst.player.get_animation(best).loop_mode = Animation.LOOP_LINEAR if loop else Animation.LOOP_NONE
		inst.set_state("idle")
	# 회전 부품: 이름에 head 또는 turret
	inst.turret = _find_turret(model)
	return inst


static func _norm(s: String) -> String:
	s = s.to_lower()
	var i := s.rfind("|")
	if i >= 0:
		s = s.substr(i + 1)
	for ch in [" ", "_", "-", "."]:
		s = s.replace(ch, "")
	return s


func _toonify(n: Node, inst: Instance) -> void:
	if n is MeshInstance3D and n.mesh != null:
		var outline := ShaderMaterial.new()
		outline.shader = OUTLINE
		outline.set_shader_parameter("color", Color(str(style.get("outlineColor", "#3e2723"))))
		outline.set_shader_parameter("width", float(style.get("outlineWidth", 0.018)) if style.get("outline", true) else 0.0)
		var steps: Array = style.get("toonSteps", [0.45, 0.75, 1.0])
		for si in range(n.mesh.get_surface_count()):
			var src: Material = n.get_active_material(si)
			var t := ShaderMaterial.new()
			t.shader = TOON
			t.set_shader_parameter("steps", Vector3(steps[0], steps[1], steps[2]))
			if src is BaseMaterial3D:
				t.set_shader_parameter("albedo", src.albedo_color)
				if src.albedo_texture != null:
					t.set_shader_parameter("albedo_tex", src.albedo_texture)
					t.set_shader_parameter("use_tex", true)
				t.set_shader_parameter("use_vertex_color", src.vertex_color_use_as_albedo)
			if style.get("outline", true):
				t.next_pass = outline
			n.set_surface_override_material(si, t)
			inst.materials.append(t)
	for c in n.get_children():
		_toonify(c, inst)


func _aabb(n: Node, xf: Transform3D) -> AABB:
	var box := AABB()
	var first := true
	var t := xf
	if n is Node3D:
		t = xf * n.transform
	if n is VisualInstance3D:
		var b: AABB = t * n.get_aabb()
		box = b
		first = false
	for c in n.get_children():
		var cb := _aabb(c, t)
		if cb.size != Vector3.ZERO:
			box = cb if first else box.merge(cb)
			first = false
	return box


func _find_player(n: Node) -> AnimationPlayer:
	if n is AnimationPlayer:
		return n
	for c in n.get_children():
		var p := _find_player(c)
		if p != null:
			return p
	return null


func _find_turret(n: Node) -> Node3D:
	var nm := String(n.name).to_lower()
	if n is Node3D and (nm.contains("turret") or nm.contains("head")):
		return n
	for c in n.get_children():
		var r := _find_turret(c)
		if r != null:
			return r
	return null
