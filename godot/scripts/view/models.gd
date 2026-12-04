class_name TDModels
extends RefCounted
## 타워·유닛·적·덫·투사체 모델. 블렌더 GLB(data/assets.json 에 등록)가 있으면 그것을, 없으면 도형 조합을 쓴다.
## HTML 판 view.js 의 make*Model 과 같은 모양.

const ENEMY_LOOK := {
	"grunt": {"color": 0xe53935, "size": 0.30},
	"runner": {"color": 0xfdd835, "size": 0.24},
	"swarm": {"color": 0x8e24aa, "size": 0.18},
	"armored": {"color": 0x78909c, "size": 0.36},
	"flyer": {"color": 0x80deea, "size": 0.26},
	"boss": {"color": 0x6d1b1b, "size": 0.62},
}
const TRAP_COLOR := {"spike": 0x8d6e63, "sticky": 0xc0ca33, "net": 0x4db6ac, "firework": 0xff7043, "cheese": 0xffd54f}
const PROJ_COLORS := {"bomb": 0x37474f, "boulder": 0x795548, "fireball": 0xff5722, "curse": 0x8e24aa, "orb": 0xb388ff, "bullet": 0x212121, "arrow": 0x5d4037}


## 화면에 놓인 모델 하나 (노드 + 연출 상태)
class Model:
	extends RefCounted
	var root: Node3D
	var body: Node3D
	var head: Node3D
	var top_y := 1.0
	var height := 0.5
	var size := 0.3
	var phase := 0.0
	var is_tower := false
	var key := ""
	var orb: Node3D
	var ring: Node3D
	var flag: Node3D
	var halo: Node3D
	var wing: Node3D
	var stun: Node3D
	var main_mesh: MeshInstance3D   # 상태 색을 바꿀 몸통
	var base_color := Color.WHITE
	var meshes: Array = []          # 피격 번쩍임 대상
	var hp_bg: Sprite3D
	var hp_fg: Sprite3D
	var hp_w := 0.4
	var hp_enemy := false
	var anim: TDAssets.Instance     # 블렌더 모델 (없으면 null)
	# 연출 상태
	var act = null                  # { name, t, dur }
	var kick := 0.0
	var flash_on := false
	var last_hp := -1.0
	var hit_cd := 0.0
	var flash_t := 0.0
	var big := 1.0
	var frozen_t := 0.0
	var trap_group: Node3D
	var trap_key := ""
	var duel_hidden := false
	var tint0 = null


var art: TDArt
var data: Dictionary
var assets: TDAssets
var _white_tex: ImageTexture


func _init(p_art: TDArt, p_data: Dictionary, p_assets: TDAssets) -> void:
	art = p_art
	data = p_data
	assets = p_assets
	var img := Image.create(1, 1, false, Image.FORMAT_RGBA8)
	img.fill(Color.WHITE)
	_white_tex = ImageTexture.create_from_image(img)


func _finish(m: Model) -> Model:
	m.phase = randf() * 6.0
	_collect_meshes(m, m.body)
	return m


func _collect_meshes(m: Model, n: Node) -> void:
	for c in n.get_children():
		if c is MeshInstance3D and c.has_meta("body"):
			m.meshes.append(c)
		_collect_meshes(m, c)


func _asset(ids: Array) -> TDAssets.Instance:
	if assets == null:
		return null
	var id := assets.resolve(ids)
	if id == "":
		return null
	return assets.instance(id)


# ---------------- 단계 표시 ----------------
func add_pips(g: Node3D, n: int, color) -> void:
	var pips := Node3D.new()
	for i in range(n):
		var pm := art.mesh_basic(TDArt.octa(0.05), color)
		pm.position = Vector3((i - (n - 1) / 2.0) * 0.13, 0, 0.44)
		pips.add_child(pm)
	pips.position.y = 0.2
	g.add_child(pips)


# ---------------- 타워 ----------------
## 단계가 오를수록 조금씩 커지고, 특화 타워는 고유 색과 장식을 가진다
func tower(type: String, level: int, special: String) -> Model:
	var m := Model.new()
	m.is_tower = true
	m.root = Node3D.new()
	var body := Node3D.new()
	var sp: Dictionary = data.specials[special] if special != "" else {}
	var accent = sp.color if special != "" else data.towers[type].color
	var ids := ["tower.special." + special, "tower.%s.3" % type, "tower." + type] if special != "" else ["tower.%s.%d" % [type, level], "tower." + type]
	var inst := _asset(ids)
	if inst != null:
		m.root.add_child(inst.root)
		m.root.add_child(art.shadow(clampf(inst.radius, 0.3, 0.5)))
		m.body = inst.root
		m.head = inst.turret if inst.turret != null else Node3D.new()
		if inst.turret == null:
			m.root.add_child(m.head)
		m.top_y = inst.height
		m.anim = inst
		add_pips(m.root, 3 if special != "" else level, accent if special != "" else 0xffd54f)
		return _finish(m)

	var grow := 1.0 + (3 if special != "" else level - 1) * 0.07
	var base := art.part(TDArt.box(0.82, 0.14, 0.82), 0x9e9e9e, 0.04)
	base.position.y = 0.07
	m.root.add_child(base)
	m.root.add_child(art.shadow(0.46))
	var head := Node3D.new()
	var top_y := 1.0
	var has_sp := special != ""

	match type:
		"arrow":
			var h := 0.55 + level * 0.08 + (0.1 if has_sp else 0.0)
			var post := art.part(TDArt.cyl(0.22, 0.3, h, 6), 0x8d6e63, 0.05)
			post.position.y = 0.14 + h / 2
			var deck := art.part(TDArt.cyl(0.34, 0.3, 0.12, 6), 0x6d4c41, 0.05)
			deck.position.y = 0.14 + h + 0.06
			var roof := art.part(TDArt.cone(0.38, 0.38, 6), accent if has_sp else 0xc62828, 0.05)
			roof.position.y = 0.14 + h + 0.36
			body.add_child(post)
			body.add_child(deck)
			body.add_child(roof)
			if special == "musket":
				var barrel := art.part(TDArt.cyl(0.035, 0.035, 0.7, 6), 0x212121, 0.15)
				barrel.rotation.x = PI / 2
				barrel.position.z = 0.35
				head.add_child(barrel)
			else:
				var bows := [-0.12, 0.12] if special == "ranger" else [0.0]
				for bx in bows:
					var bow := _bow(0x4e342e)
					bow.position = Vector3(bx, 0, 0.28)
					head.add_child(bow)
			head.position.y = 0.14 + h + 0.12
			top_y = 0.14 + h + 0.2
		"barracks":
			var hh := 0.36 + level * 0.04
			var house := art.part(TDArt.box(0.62, hh, 0.5), 0xd7ccc8, 0.05)
			house.position.y = 0.14 + hh / 2
			var r := art.part(TDArt.cone(0.5, 0.34, 4), accent if has_sp else 0x3949ab, 0.05)
			r.rotation.y = PI / 4
			r.scale.z = 0.8
			r.position.y = 0.14 + hh + 0.17
			var door := art.mesh_basic(TDArt.box(0.14, 0.2, 0.02), 0x4e342e)
			door.position = Vector3(0, 0.24, 0.26)
			var pole := art.part(TDArt.cyl(0.015, 0.015, 0.5, 4), 0x5d4037, 0.2)
			pole.position = Vector3(0.28, 0.75, -0.1)
			var flag := art.part(TDArt.box(0.2, 0.12, 0.015), accent, 0.1)
			flag.position = Vector3(0.38, 0.93, -0.1)
			for n in [house, r, door, pole, flag]:
				body.add_child(n)
			m.flag = flag
			top_y = 0.9
		"cannon":
			var dh := 0.3 + level * 0.05
			var drum := art.part(TDArt.cyl(0.32, 0.36, dh, 8), 0x78909c, 0.05)
			drum.position.y = 0.14 + dh / 2
			body.add_child(drum)
			var by := 0.14 + dh
			if special == "mortar":
				var mo := art.part(TDArt.cyl(0.17, 0.22, 0.4, 10), 0x37474f, 0.06)
				mo.rotation.x = -0.35
				mo.position = Vector3(0, 0.2, 0)
				head.add_child(mo)
			else:
				var b := art.part(TDArt.cyl(0.09 + level * 0.01, 0.12 + level * 0.01, 0.55, 8), 0x37474f, 0.06)
				b.rotation.x = PI / 2 - 0.35
				b.position = Vector3(0, 0.12, 0.12)
				var ball := art.part(TDArt.sphere(0.16, 8, 6), 0x455a64, 0.05)
				ball.position.y = 0.05
				head.add_child(ball)
				head.add_child(b)
			if special == "shock":
				var coil := art.part(TDArt.torus(0.3, 0.04, 14), 0xffd600, 0.12)
				coil.position.y = by - 0.05
				body.add_child(coil)
			head.position.y = by
			top_y = by + 0.25
		"magic":
			var ph := 0.55 + level * 0.1 + (0.1 if has_sp else 0.0)
			var pillar := art.part(TDArt.cyl(0.14, 0.27, ph, 6), 0xeceff1 if has_sp else 0x9575cd, 0.05)
			pillar.position.y = 0.14 + ph / 2
			var cup := art.part(TDArt.cyl(0.24, 0.12, 0.14, 6), 0x5e35b1, 0.06)
			cup.position.y = 0.14 + ph + 0.05
			body.add_child(pillar)
			body.add_child(cup)
			var orb := art.mesh_basic(TDArt.gem(0.17), accent if has_sp else "#b388ff")
			orb.position.y = 0.14 + ph + 0.32
			body.add_child(orb)
			m.orb = orb
			if has_sp:
				var ringn := art.mesh_basic(TDArt.torus(0.28, 0.025, 18), accent)
				ringn.position.y = orb.position.y
				ringn.rotation.x = PI / 2 - PI / 2.4
				body.add_child(ringn)
				m.ring = ringn
			top_y = orb.position.y
		"trap":
			# 함정 타워: 낮은 덫 창고 + 덫을 던지는 작은 투석 팔
			var sh := 0.28 + level * 0.04
			var shed := art.part(TDArt.box(0.6, sh, 0.56), 0xbcaaa4, 0.05)
			shed.position.y = 0.14 + sh / 2
			var lid := art.part(TDArt.box(0.66, 0.06, 0.62), accent if has_sp else 0x6d4c41, 0.05)
			lid.position.y = 0.14 + sh + 0.03
			body.add_child(shed)
			body.add_child(lid)
			var ty0 := 0.14 + sh + 0.06
			var arm := art.part(TDArt.box(0.06, 0.06, 0.5), 0x5d4037, 0.12)
			arm.position = Vector3(0, 0.12, -0.05)
			arm.rotation.x = -0.6
			var cup2 := art.part(TDArt.sphere(0.09, 8, 6), accent if has_sp else 0x9e9e9e, 0.08)
			cup2.position = Vector3(0, 0.26, 0.17)
			head.add_child(arm)
			head.add_child(cup2)
			var sample := trap_mesh(special)
			sample.position = Vector3(0.28, 0.14, 0.32)
			sample.scale = Vector3.ONE * 0.6
			body.add_child(sample)
			head.position.y = ty0
			top_y = ty0 + 0.3
		"support":
			# 지원 타워: 둥근 단 + 깃대 + 큰 깃발 + 빛나는 고리
			var dh2 := 0.18 + level * 0.03
			var mh := 0.85 + level * 0.06
			var dais := art.part(TDArt.cyl(0.34, 0.38, dh2, 10), 0xffe0b2, 0.05)
			dais.position.y = 0.14 + dh2 / 2
			var mast := art.part(TDArt.cyl(0.03, 0.035, mh, 6), 0x795548, 0.15)
			mast.position.y = 0.14 + 0.18 + mh / 2
			var banner := art.part(TDArt.box(0.34, 0.24, 0.02), accent if has_sp else 0xffb300, 0.08)
			banner.position = Vector3(0.18, 0.14 + 0.18 + mh - 0.16, 0)
			var knob := art.part(TDArt.sphere(0.06, 8, 6), 0xffd54f, 0.1)
			knob.position.y = 0.14 + 0.18 + mh + 0.03
			for n in [dais, mast, banner, knob]:
				body.add_child(n)
			m.flag = banner
			var halo := MeshInstance3D.new()
			halo.mesh = TDArt.torus(0.42, 0.025, 24)
			halo.material_override = art.basic(accent if has_sp else "#ffd54f", 0.8)
			halo.position.y = 0.2
			body.add_child(halo)
			m.halo = halo
			top_y = knob.position.y
	body.add_child(head)
	m.root.add_child(body)
	body.scale = Vector3.ONE * grow
	m.head = head
	m.body = body
	m.top_y = top_y * grow
	add_pips(m.root, 3 if has_sp else level, accent if has_sp else 0xffd54f)
	return _finish(m)


## 활 (반원 대신 세 토막)
func _bow(c) -> Node3D:
	var g := Node3D.new()
	for i in range(3):
		var a := (i - 1) * 0.75
		var seg := art.part(TDArt.box(0.03, 0.11, 0.03), c, 0.15)
		seg.position = Vector3(0, sin(a) * 0.12, cos(a) * 0.05 - 0.03)
		seg.rotation.x = -a
		g.add_child(seg)
	return g


## 길 위의 덫 하나 (특화마다 모양이 다름)
func trap_mesh(special: String) -> Node3D:
	var g := Node3D.new()
	var c = TRAP_COLOR.get(special, 0x9e9e9e)
	match special:
		"spike":
			var pad := art.part(TDArt.cyl(0.22, 0.24, 0.04, 8), 0x6d4c41, 0.04)
			pad.position.y = 0.02
			g.add_child(pad)
			for i in range(5):
				var s := art.part(TDArt.cone(0.045, 0.16, 4), 0xeceff1, 0.1)
				var a := i / 5.0 * TAU
				s.position = Vector3(cos(a) * 0.11, 0.1, sin(a) * 0.11)
				g.add_child(s)
		"sticky":
			var blob := art.part(TDArt.sphere(0.22, 10, 6), c, 0.05)
			blob.scale.y = 0.25
			blob.position.y = 0.03
			g.add_child(blob)
			var drop := art.part(TDArt.sphere(0.06, 8, 6), 0xf0f4c3, 0.08)
			drop.position = Vector3(0.06, 0.07, -0.04)
			g.add_child(drop)
		"net":
			var ringn := art.part(TDArt.torus(0.2, 0.025, 14), 0x00897b, 0.12)
			ringn.position.y = 0.03
			g.add_child(ringn)
			for j in range(-1, 2):
				var bar := art.mesh_basic(TDArt.box(0.38, 0.012, 0.015), c)
				bar.position = Vector3(0, 0.035, j * 0.1)
				g.add_child(bar)
				var bar2 := art.mesh_basic(TDArt.box(0.015, 0.012, 0.38), c)
				bar2.position = Vector3(j * 0.1, 0.035, 0)
				g.add_child(bar2)
		"firework":
			for k in range(3):
				var tube := art.part(TDArt.cyl(0.05, 0.05, 0.2, 8), 0xffeb3b if k == 1 else c, 0.08)
				var ka := k / 3.0 * TAU
				tube.position = Vector3(cos(ka) * 0.07, 0.1, sin(ka) * 0.07)
				g.add_child(tube)
			var fuse := art.part(TDArt.cyl(0.01, 0.01, 0.12, 4), 0x212121, 0.2)
			fuse.position.y = 0.25
			fuse.rotation.z = 0.4
			g.add_child(fuse)
		"cheese":
			var wedge := art.part(TDArt.cyl(0.2, 0.2, 0.14, 3), c, 0.06)
			wedge.position.y = 0.07
			g.add_child(wedge)
			for h in [Vector3(0.05, 0.12, 0.02), Vector3(-0.06, 0.1, -0.05)]:
				var hole := art.mesh_basic(TDArt.sphere(0.03, 6, 4), 0xf9a825)
				hole.position = h
				g.add_child(hole)
		_:
			# 기본 덫: 톱니 달린 집게
			var jaw := art.part(TDArt.torus(0.17, 0.03, 12), 0x9e9e9e, 0.12)
			jaw.position.y = 0.03
			g.add_child(jaw)
			for n in range(6):
				var tooth := art.part(TDArt.cone(0.03, 0.08, 3), 0xcfd8dc, 0.1)
				var na := n / 6.0 * TAU
				tooth.position = Vector3(cos(na) * 0.17, 0.07, sin(na) * 0.17)
				g.add_child(tooth)
			var plate := art.mesh_basic(TDArt.cyl(0.08, 0.08, 0.02, 8), 0xffca28)
			plate.position.y = 0.03
			g.add_child(plate)
	return g


## 건설 미리보기 (반투명)
func ghost(type: String) -> Model:
	var m := tower(type, 1, "")
	_ghostify(m.root)
	return m


func _ghostify(n: Node) -> void:
	for c in n.get_children():
		if c is MeshInstance3D:
			if c.has_meta("outline"):
				c.visible = false
			else:
				var src = c.material_override
				var gm := StandardMaterial3D.new()
				gm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
				var cc := Color(0.8, 0.8, 0.8)
				if src is ShaderMaterial and src.get_shader_parameter("albedo") != null:
					cc = src.get_shader_parameter("albedo")
				elif src is StandardMaterial3D:
					cc = src.albedo_color
				gm.albedo_color = Color(cc, 0.6)
				gm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
				c.material_override = gm
		_ghostify(c)


# ---------------- 아군 유닛 ----------------
func unit(u: TDGame.Unit) -> Model:
	var m := Model.new()
	m.root = Node3D.new()
	var body := Node3D.new()
	var def := u.def
	var color = def.get("color", "#90a4ae")
	var ids := ["unit." + u.kind, "unit.soldier"] if u.kind.begins_with("soldier") else ["unit." + u.kind]
	var inst := _asset(ids)
	if inst != null:
		body.add_child(inst.root)
		m.root.add_child(body)
		m.root.add_child(art.shadow(clampf(inst.radius, 0.14, 0.4)))
		m.body = body
		m.anim = inst
		m.height = inst.height
		add_hp_bar(m, 0.5 if u.kind == "cat" else 0.34, inst.height + 0.14, 0xff9800 if u.kind == "rock" else 0x42a5f5)
		return _finish(m)
	if u.kind == "rock":
		var rock := art.part(TDArt.gem(0.36), 0x5d4037, 0.06)
		rock.position.y = 0.28
		rock.scale.y = 0.85
		var glow := art.mesh_basic(TDArt.gem(0.2), 0xff7043)
		glow.position.y = 0.45
		body.add_child(rock)
		body.add_child(glow)
		m.root.add_child(body)
		m.root.add_child(art.shadow(0.35))
	elif u.kind == "cat":
		# 영웅 고양이
		var fur := 0xffa726
		var torso := art.part(TDArt.sphere(0.2, 10, 8), fur, 0.06)
		torso.scale = Vector3(1, 0.85, 1.25)
		torso.position.y = 0.2
		var headm := art.part(TDArt.sphere(0.17, 10, 8), fur, 0.06)
		headm.position = Vector3(0, 0.42, 0.14)
		var e1 := art.part(TDArt.cone(0.06, 0.12, 4), fur, 0.1)
		e1.position = Vector3(-0.09, 0.57, 0.12)
		var e2 := art.part(TDArt.cone(0.06, 0.12, 4), fur, 0.1)
		e2.position = Vector3(0.09, 0.57, 0.12)
		var tail := art.part(TDArt.cyl(0.03, 0.04, 0.34, 5), fur, 0.12)
		tail.position = Vector3(0, 0.36, -0.26)
		tail.rotation.x = -0.6
		var cape := art.part(TDArt.box(0.3, 0.26, 0.03), 0xc62828, 0.06)
		cape.position = Vector3(0, 0.26, -0.18)
		cape.rotation.x = 0.25
		var crown := art.part(TDArt.cyl(0.07, 0.08, 0.06, 5), 0xffd600, 0.1)
		crown.position = Vector3(0, 0.6, 0.14)
		for x in [-0.06, 0.06]:
			var ey := art.mesh_basic(TDArt.sphere(0.03, 6, 4), 0x1b1b1b)
			ey.position = Vector3(x, 0.45, 0.29)
			body.add_child(ey)
		var sword := art.part(TDArt.box(0.04, 0.04, 0.34), 0xeceff1, 0.12)
		sword.position = Vector3(0.2, 0.25, 0.18)
		for n in [torso, headm, e1, e2, tail, cape, crown, sword]:
			body.add_child(n)
		m.root.add_child(body)
		m.root.add_child(art.shadow(0.26))
		m.root.scale = Vector3.ONE * 1.25
	else:
		# 병영 병사 (머리 + 몸통 + 병종별 무기)
		var torso2 := art.part(TDArt.cyl(0.1, 0.14, 0.26, 6), color, 0.08)
		torso2.position.y = 0.17
		var helm := art.part(TDArt.sphere(0.1, 8, 6), 0xffd54f if u.kind == "paladin" else 0xcfd8dc, 0.08)
		helm.position.y = 0.38
		body.add_child(torso2)
		body.add_child(helm)
		match u.kind:
			"archer":
				var w := _bow(0x5d4037)
				w.position = Vector3(0.14, 0.22, 0.06)
				w.scale = Vector3.ONE * 0.8
				body.add_child(w)
			"berserker":
				for sx in [0.17, -0.17]:
					var ax := art.part(TDArt.box(0.2, 0.12, 0.03), 0xbdbdbd, 0.1)
					ax.position = Vector3(sx, 0.32, 0.05)
					body.add_child(ax)
			"paladin":
				var shield := art.part(TDArt.box(0.18, 0.22, 0.03), 0xffd600, 0.08)
				shield.position = Vector3(-0.13, 0.2, 0.1)
				shield.rotation.y = 0.5
				var mace := art.part(TDArt.sphere(0.05, 6, 4), 0xeceff1, 0.1)
				mace.position = Vector3(0.16, 0.3, 0.08)
				body.add_child(shield)
				body.add_child(mace)
			_:
				var spear := art.part(TDArt.box(0.03, 0.03, 0.26), 0xeceff1, 0.12)
				spear.position = Vector3(0.15, 0.2, 0.12)
				body.add_child(spear)
		m.root.add_child(body)
		m.root.add_child(art.shadow(0.16))
		m.root.scale = Vector3.ONE * 1.1
	m.body = body
	m.height = 0.8 if u.kind == "cat" else 0.5
	add_hp_bar(m, 0.5 if u.kind == "cat" else 0.34, 0.62 if u.kind == "cat" else 0.55, 0xff9800 if u.kind == "rock" else 0x42a5f5)
	return _finish(m)


# ---------------- 적 ----------------
func enemy(type: String) -> Model:
	var look: Dictionary = ENEMY_LOOK.get(type, ENEMY_LOOK.grunt)
	var s: float = look.size
	var m := Model.new()
	m.root = Node3D.new()
	var body := Node3D.new()
	var flying := bool(data.enemies.get(type, {}).get("flying", false))
	m.base_color = TDArt.col(look.color)
	var inst := _asset(["enemy." + type])
	if inst != null:
		body.add_child(inst.root)
		var st := art.mesh_basic(TDArt.torus(0.12, 0.025, 10), 0xffeb3b)
		st.position.y = inst.height + 0.08
		st.visible = false
		body.add_child(st)
		m.root.add_child(body)
		m.root.add_child(art.shadow(clampf(inst.radius, 0.15, 0.7)))
		m.body = body
		m.stun = st
		m.size = maxf(0.15, inst.radius)
		m.height = inst.height
		m.anim = inst
		add_hp_bar(m, maxf(0.45, inst.radius * 1.8), inst.height + (1.0 if flying else 0.18), 0x66dd55)
		m.hp_enemy = true
		return _finish(m)
	var mesh: Mesh
	match type:
		"runner":
			mesh = TDArt.cone(s, s * 2.2, 5)
		"armored":
			mesh = TDArt.box(s * 1.6, s * 1.5, s * 1.6)
		"flyer":
			mesh = TDArt.octa(s)
		"boss":
			mesh = TDArt.sphere(s, 14, 10)
		"swarm":
			mesh = TDArt.sphere(s, 7, 5)
		_:
			mesh = TDArt.gem(s)
	var main := art.part(mesh, look.color, 0.08)
	main.position.y = s if type == "runner" else s * 0.95
	if type == "runner":
		main.rotation.x = PI / 2  # 뾰족한 쪽이 앞으로
	body.add_child(main)
	m.main_mesh = main.get_child(0)
	if type == "flyer":
		var wing := art.part(TDArt.box(s * 2.6, 0.03, s * 0.8), 0xe0f7fa, 0.1)
		wing.position.y = s * 0.95
		body.add_child(wing)
		m.wing = wing
	if type == "armored" or type == "boss":
		var horn := art.part(TDArt.cone(s * 0.25, s * 0.6, 4), 0xfafafa, 0.1)
		horn.position = Vector3(0, s * (1.85 if type == "boss" else 1.95), 0)
		body.add_child(horn)
	# 귀여운 얼굴: 큰 동그란 눈 + 하이라이트, 쥐 군단은 둥근 귀
	var fz := s * 0.8 if type == "armored" else s * 0.9
	var ey: float = main.position.y + s * 0.18
	var eye := TDArt.sphere(1.0, 10, 8)
	for sd in [-1, 1]:
		var w := art.mesh_basic(eye, 0xffffff)
		w.scale = Vector3.ONE * s * 0.3
		w.position = Vector3(sd * s * 0.36, ey, fz)
		var pu := art.mesh_basic(eye, 0x2b1d16)
		pu.scale = Vector3.ONE * s * 0.19
		pu.position = Vector3(sd * s * 0.36, ey, fz + s * 0.15)
		var hl := art.mesh_basic(eye, 0xffffff)
		hl.scale = Vector3.ONE * s * 0.07
		hl.position = Vector3(sd * s * 0.36 + s * 0.06, ey + s * 0.07, fz + s * 0.3)
		body.add_child(w)
		body.add_child(pu)
		body.add_child(hl)
		if type == "boss":
			# 보스: 화난 눈썹 (귀엽지만 무섭게)
			var brow := art.mesh_basic(TDArt.box(1, 0.22, 0.2), 0x2b1d16)
			brow.scale = Vector3.ONE * s * 0.42
			brow.position = Vector3(sd * s * 0.34, ey + s * 0.33, fz + s * 0.12)
			brow.rotation.z = sd * 0.45
			body.add_child(brow)
		if type != "flyer" and type != "swarm":
			var ear := art.part(TDArt.sphere(1.0, 10, 8), look.color, 0.1)
			ear.scale = Vector3(s * 0.36, s * 0.36, s * 0.12)
			ear.position = Vector3(sd * s * 0.62, main.position.y + s * 0.85, 0)
			body.add_child(ear)
	# 기절 표시
	var stun := art.mesh_basic(TDArt.torus(0.12, 0.025, 10), 0xffeb3b)
	stun.position.y = s * 2 + 0.05
	stun.visible = false
	body.add_child(stun)
	m.root.add_child(body)
	m.root.add_child(art.shadow(s))
	m.body = body
	m.stun = stun
	m.size = s
	m.height = s * 2
	add_hp_bar(m, maxf(0.45, s * 1.8), s * 2 + (1.0 if type == "flyer" else 0.25), 0x66dd55)
	m.hp_enemy = true
	return _finish(m)


# ---------------- 체력바 (항상 카메라를 보는 막대) ----------------
func add_hp_bar(m: Model, bw: float, by: float, color) -> void:
	var bg := _bar(Color("222222"), 0)
	bg.scale = Vector3(bw + 0.04, 0.09, 1)
	bg.position = Vector3(0, by, 0)
	var fg := _bar(TDArt.col(color), 1)
	fg.scale = Vector3(bw, 0.06, 1)
	fg.position = Vector3(0, by, 0)
	fg.offset = Vector2(0, -0.5)
	fg.centered = false
	fg.set_meta("x0", -bw / 2)
	bg.visible = false
	fg.visible = false
	m.root.add_child(bg)
	m.root.add_child(fg)
	m.hp_bg = bg
	m.hp_fg = fg
	m.hp_w = bw


func _bar(c: Color, pri: int) -> Sprite3D:
	var s := Sprite3D.new()
	s.texture = _white_tex
	s.pixel_size = 1.0
	s.modulate = c
	s.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	s.no_depth_test = true
	s.shaded = false
	s.render_priority = 20 + pri
	s.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	return s


func set_hp(m: Model, ratio: float, always: bool = false) -> void:
	var show := always or ratio < 0.999
	m.hp_bg.visible = show
	m.hp_fg.visible = show
	var w := m.hp_w * maxf(0.0, ratio)
	m.hp_fg.scale.x = maxf(0.0001, w)
	# 왼쪽 끝 고정: 막대는 화면 기준이라 부모 크기로 나눠 보정
	m.hp_fg.offset.x = -0.5 * m.hp_w / maxf(0.0001, w)
	if m.hp_enemy:
		m.hp_fg.modulate = Color("66dd55") if ratio > 0.5 else (Color("ffc107") if ratio > 0.25 else Color("ff5252"))


# ---------------- 투사체 ----------------
func projectile(p: TDGame.Projectile) -> Node3D:
	var inst := _asset(["proj." + p.kind])
	if inst != null:
		inst.root.set_meta("anim", inst)
		return inst.root
	var mesh: Mesh
	match p.kind:
		"arrow":
			mesh = TDArt.cone(0.045, 0.28, 4)
		"bomb":
			mesh = TDArt.sphere(0.11, 8, 6)
		"boulder":
			mesh = TDArt.gem(0.15)
		"fireball":
			mesh = TDArt.gem(0.15)
		"curse":
			mesh = TDArt.octa(0.12)
		"bullet":
			mesh = TDArt.box(0.05, 0.05, 0.4)
		_:
			mesh = TDArt.gem(0.1)
	var c = PROJ_COLORS.get(p.kind, p.color if p.color != "" else "#ffffff")
	var mi := art.mesh_basic(mesh, c)
	if p.kind == "arrow":
		mi.rotation.x = -PI / 2  # 끝이 앞(-Z = look_at 방향)으로
	var g := Node3D.new()
	g.add_child(mi)
	return g
