// 쿼터뷰 저폴리 3D 렌더러 (Three.js)
// - 고정 쿼터뷰 카메라(약 52도 내려다보기, 좁은 화각 30도): 입체감은 살리고 왜곡은 적게, 화면비에 맞춰 자동 맞춤
// - 툰 셰이딩(3단 그라디언트) + 뒤집은 외곽선, 실시간 그림자 대신 바닥 원형 그림자
// - 모든 모델은 기본 도형 조합(실제 에셋이 나오면 make*Model 함수만 교체)
(function (root) {
  "use strict";
  var THREE = root.THREE;

  var PITCH = 52 * Math.PI / 180;   // 내려다보는 각도
  var ENEMY_LOOK = {
    grunt:   { color: 0xe53935, size: 0.30 },
    runner:  { color: 0xfdd835, size: 0.24 },
    swarm:   { color: 0x8e24aa, size: 0.18 },
    armored: { color: 0x78909c, size: 0.36 },
    flyer:   { color: 0x80deea, size: 0.26 },
    boss:    { color: 0x6d1b1b, size: 0.62 }
  };

  function View(container, data) {
    this.container = container;
    this.data = data;
    this.renderer = new THREE.WebGLRenderer({ antialias: true, powerPreference: "high-performance" });
    this.renderer.setPixelRatio(Math.min(root.devicePixelRatio || 1, 2));
    this.renderer.setClearColor(0x9ccfe8);
    container.appendChild(this.renderer.domElement);

    this.scene = new THREE.Scene();
    this.scene.fog = null;
    this.camera = new THREE.PerspectiveCamera(30, 1, 0.5, 200);

    var hemi = new THREE.HemisphereLight(0xffffff, 0x5d7a4a, 0.75);
    var sun = new THREE.DirectionalLight(0xffffff, 0.75);
    sun.position.set(-4, 10, 6);
    this.scene.add(hemi, sun);

    var grad = new Uint8Array([90, 170, 255]);
    this.gradient = new THREE.DataTexture(grad, 3, 1, THREE.RedFormat);
    this.gradient.minFilter = this.gradient.magFilter = THREE.NearestFilter;
    this.gradient.generateMipmaps = false;
    this.gradient.needsUpdate = true;

    this.matCache = {};
    this.outlineMat = new THREE.MeshBasicMaterial({ color: 0x1f2430, side: THREE.BackSide });
    this.shadowMat = new THREE.MeshBasicMaterial({ color: 0x000000, transparent: true, opacity: 0.22, depthWrite: false });
    this.shadowGeo = new THREE.CircleGeometry(0.5, 16).rotateX(-Math.PI / 2);

    this.towerMeshes = {};  // uid -> group
    this.unitMeshes = {};   // uid -> group
    this.zoneMeshes = {};   // uid -> mesh
    this.enemyMeshes = {};  // uid -> group
    this.projMeshes = {};   // uid -> mesh
    this.effects = [];
    this.hudMargins = { top: 56, bottom: 96 };
    this.time = 0;

    this.boardGroup = new THREE.Group();
    this.scene.add(this.boardGroup);

    // 사거리 원, 배치 하이라이트
    this.rangeRing = new THREE.Mesh(
      new THREE.RingGeometry(0.96, 1, 64).rotateX(-Math.PI / 2),
      new THREE.MeshBasicMaterial({ color: 0xffffff, transparent: true, opacity: 0.85, depthWrite: false }));
    this.rangeFill = new THREE.Mesh(
      new THREE.CircleGeometry(1, 64).rotateX(-Math.PI / 2),
      new THREE.MeshBasicMaterial({ color: 0xffffff, transparent: true, opacity: 0.12, depthWrite: false }));
    this.rangeRing.position.y = this.rangeFill.position.y = 0.03;
    this.rangeRing.renderOrder = this.rangeFill.renderOrder = 2;
    this.auraRing = new THREE.Mesh(
      new THREE.RingGeometry(0.94, 1, 64).rotateX(-Math.PI / 2),
      new THREE.MeshBasicMaterial({ color: 0xffca28, transparent: true, opacity: 0.8, depthWrite: false }));
    this.auraRing.position.y = 0.035;
    this.tileMark = new THREE.Mesh(
      new THREE.PlaneGeometry(0.94, 0.94).rotateX(-Math.PI / 2),
      new THREE.MeshBasicMaterial({ color: 0x66ff88, transparent: true, opacity: 0.45, depthWrite: false }));
    this.tileMark.position.y = 0.04;
    this.scene.add(this.rangeRing, this.rangeFill, this.auraRing, this.tileMark);
    this.hideOverlay();

    this.raycaster = new THREE.Raycaster();
    this.groundPlane = new THREE.Plane(new THREE.Vector3(0, 1, 0), 0);
  }

  View.prototype.mat = function (color) {
    var key = typeof color === "string" ? color : color.toString(16);
    if (!this.matCache[key]) this.matCache[key] = new THREE.MeshToonMaterial({ color: new THREE.Color(color), gradientMap: this.gradient });
    return this.matCache[key];
  };

  // 메시 + 외곽선
  View.prototype.part = function (geo, color, outline) {
    var g = new THREE.Group();
    var m = new THREE.Mesh(geo, this.mat(color));
    g.add(m);
    if (outline !== false) {
      var o = new THREE.Mesh(geo, this.outlineMat);
      o.scale.setScalar(1 + (outline || 0.08));
      g.add(o);
    }
    return g;
  };

  View.prototype.shadow = function (r) {
    var s = new THREE.Mesh(this.shadowGeo, this.shadowMat);
    s.scale.setScalar(r * 2);
    s.position.y = 0.02;
    s.renderOrder = 1;
    return s;
  };

  // ---------- 맵 ----------
  View.prototype.buildBoard = function (game) {
    var g = this.boardGroup;
    while (g.children.length) g.remove(g.children[0]);
    var cols = game.cols, rows = game.rows;
    this.cols = cols; this.rows = rows;

    // 바닥 받침
    var base = new THREE.Mesh(new THREE.BoxGeometry(cols + 0.6, 0.6, rows + 0.6), this.mat(0x6b4f3a));
    base.position.set(cols / 2, -0.42, rows / 2);
    g.add(base);

    // 타일: InstancedMesh 한 번에 그림
    var tileGeo = new THREE.BoxGeometry(0.98, 0.2, 0.98);
    var tiles = new THREE.InstancedMesh(tileGeo, new THREE.MeshToonMaterial({ color: 0xffffff, gradientMap: this.gradient }), cols * rows);
    var m4 = new THREE.Matrix4(), c = new THREE.Color(), n = 0;
    var canyon = game.map.id === "canyon";
    for (var x = 0; x < cols; x++) for (var y = 0; y < rows; y++) {
      var isPath = game.isPath(x, y);
      var h = isPath ? -0.16 : -0.1;
      m4.makeTranslation(x + 0.5, h, y + 0.5);
      tiles.setMatrixAt(n, m4);
      if (isPath) c.set(canyon ? 0xe2c49a : 0xe3c88f);
      else if (canyon) c.set((x + y) % 2 ? 0x95a95a : 0x8a9e51);
      else c.set((x + y) % 2 ? 0x8fd16a : 0x84c95f);
      tiles.setColorAt(n, c);
      n++;
    }
    tiles.instanceMatrix.needsUpdate = true;
    tiles.instanceColor.needsUpdate = true;
    g.add(tiles);

    // 장애물 (나무 / 바위)
    var self = this;
    game.map.blocked.forEach(function (b, i) {
      var o;
      var edge = canyon && (b[1] === 0 || b[1] === rows - 1);
      if (canyon) {
        o = self.part(new THREE.DodecahedronGeometry(edge ? 0.55 : 0.42, 0), edge ? 0x8d6e63 : 0x9e8b7e, 0.05);
        o.position.set(b[0] + 0.5, edge ? 0.25 : 0.2, b[1] + 0.5);
        o.rotation.y = i * 1.7;
        if (edge) o.scale.set(1, 0.9 + (i % 3) * 0.25, 1);
      } else {
        o = new THREE.Group();
        var trunk = self.part(new THREE.CylinderGeometry(0.08, 0.1, 0.3, 6), 0x795548, 0.1);
        trunk.position.y = 0.15;
        var crown = self.part(new THREE.ConeGeometry(0.36, 0.8, 6), 0x2e7d32, 0.06);
        crown.position.y = 0.65;
        o.add(trunk, crown);
        o.position.set(b[0] + 0.5, 0, b[1] + 0.5);
      }
      o.add(self.shadow(0.35));
      g.add(o);
    });

    // 시작 포털, 성(끝)
    var p0 = game.map.paths[0], start = p0[0], end = p0[p0.length - 1];
    var portal = this.part(new THREE.TorusGeometry(0.42, 0.1, 6, 12), 0x7e57c2, 0.06);
    portal.position.set(Math.max(0, start[0]) + 0.5, 0.45, start[1] + 0.5);
    portal.rotation.y = Math.PI / 2;
    g.add(portal);
    var castle = new THREE.Group();
    var keep = this.part(new THREE.BoxGeometry(0.7, 0.8, 0.7), 0xeceff1, 0.05);
    keep.position.y = 0.4;
    var roof = this.part(new THREE.ConeGeometry(0.55, 0.5, 4), 0x1e88e5, 0.05);
    roof.position.y = 1.05; roof.rotation.y = Math.PI / 4;
    castle.add(keep, roof, this.shadow(0.5));
    castle.position.set(Math.min(cols - 1, end[0]) + 0.5, 0, end[1] + 0.5);
    g.add(castle);

    this.fit();
  };

  // ---------- 카메라 맞춤 ----------
  View.prototype.fit = function () {
    var w = this.container.clientWidth, h = this.container.clientHeight;
    if (!w || !h || !this.cols) return;
    this.renderer.setSize(w, h);
    var cam = this.camera;
    cam.aspect = w / h;
    cam.clearViewOffset();
    var cx = this.cols / 2, cz = this.rows / 2;
    var dir = new THREE.Vector3(0, Math.sin(PITCH), Math.cos(PITCH));
    var top = this.hudMargins.top, bottom = this.hudMargins.bottom;
    var availH = Math.max(50, h - top - bottom);
    var pad = 0.3, corners = [];
    [[-pad, -pad], [this.cols + pad, -pad], [-pad, this.rows + pad], [this.cols + pad, this.rows + pad]].forEach(function (p) {
      [-0.7, 1.2].forEach(function (yy) { corners.push(new THREE.Vector3(p[0], yy, p[1])); });
    });
    function box(D) {
      cam.position.set(cx, 0, cz).addScaledVector(dir, D);
      cam.lookAt(cx, 0, cz);
      cam.updateMatrixWorld();
      cam.updateProjectionMatrix();
      var b = { x0: Infinity, x1: -Infinity, y0: Infinity, y1: -Infinity };
      corners.forEach(function (c) {
        var v = c.clone().project(cam);
        var px = (v.x + 1) / 2 * w, py = (1 - v.y) / 2 * h;
        b.x0 = Math.min(b.x0, px); b.x1 = Math.max(b.x1, px);
        b.y0 = Math.min(b.y0, py); b.y1 = Math.max(b.y1, py);
      });
      return b;
    }
    // 보드가 HUD 사이 영역에 꽉 차는 거리를 이분 탐색
    var lo = 3, hi = 200, b;
    for (var i = 0; i < 30; i++) {
      var mid = (lo + hi) / 2;
      b = box(mid);
      if (b.x1 - b.x0 <= w && b.y1 - b.y0 <= availH) hi = mid; else lo = mid;
    }
    b = box(hi);
    // 보드 중심을 HUD 사이 영역 가운데로 이동
    var dx = (b.x0 + b.x1) / 2 - w / 2, dy = (b.y0 + b.y1) / 2 - (top + availH / 2);
    cam.setViewOffset(w, h, dx, dy, w, h);
    cam.updateProjectionMatrix();
  };

  // 화면 좌표 -> 칸
  View.prototype.pickTile = function (clientX, clientY) {
    var rect = this.renderer.domElement.getBoundingClientRect();
    var ndc = new THREE.Vector2((clientX - rect.left) / rect.width * 2 - 1, -((clientY - rect.top) / rect.height) * 2 + 1);
    this.raycaster.setFromCamera(ndc, this.camera);
    var hit = new THREE.Vector3();
    if (!this.raycaster.ray.intersectPlane(this.groundPlane, hit)) return null;
    return { x: hit.x, y: hit.z, tx: Math.floor(hit.x), ty: Math.floor(hit.z) };
  };

  // 월드 -> 화면 좌표 (떠오르는 글자용)
  View.prototype.toScreen = function (x, y, z) {
    var v = new THREE.Vector3(x, z || 0, y).project(this.camera);
    var rect = this.renderer.domElement.getBoundingClientRect();
    return { x: (v.x + 1) / 2 * rect.width + rect.left, y: (1 - v.y) / 2 * rect.height + rect.top };
  };

  // ---------- 타워 모델 ----------
  // 단계가 오를수록 조금씩 커지고, 특화 타워는 고유 색과 장식을 가진다
  View.prototype.makeTowerModel = function (type, level, special) {
    var g = new THREE.Group(), body = new THREE.Group();
    var sp = special ? this.data.specials[special] : null;
    var accent = sp ? sp.color : this.data.towers[type].color;
    var grow = 1 + (special ? 3 : level - 1) * 0.07;
    var base = this.part(new THREE.BoxGeometry(0.82, 0.14, 0.82), 0x9e9e9e, 0.04);
    base.position.y = 0.07;
    g.add(base, this.shadow(0.46));
    var head = new THREE.Group(); // 조준 회전하는 부분
    var topY = 1.0;

    if (type === "arrow") {
      var h = 0.55 + level * 0.08 + (special ? 0.1 : 0);
      var post = this.part(new THREE.CylinderGeometry(0.22, 0.3, h, 6), 0x8d6e63, 0.05);
      post.position.y = 0.14 + h / 2;
      var deck = this.part(new THREE.CylinderGeometry(0.34, 0.3, 0.12, 6), 0x6d4c41, 0.05);
      deck.position.y = 0.14 + h + 0.06;
      var roof = this.part(new THREE.ConeGeometry(0.38, 0.38, 6), sp ? accent : 0xc62828, 0.05);
      roof.position.y = 0.14 + h + 0.36;
      body.add(post, deck, roof);
      var bow = this.part(new THREE.TorusGeometry(0.14, 0.022, 4, 10, Math.PI), 0x4e342e, 0.15);
      bow.rotation.z = Math.PI / 2; bow.position.set(0, 0, 0.28);
      if (special === "musket") {
        var barrel = this.part(new THREE.CylinderGeometry(0.035, 0.035, 0.7, 6), 0x212121, 0.15);
        barrel.rotation.x = Math.PI / 2; barrel.position.z = 0.35;
        head.add(barrel);
      } else head.add(bow);
      if (special === "ranger") {
        var bow2 = bow.clone(); bow2.position.x = 0.12; bow.position.x = -0.12; head.add(bow2);
      }
      head.position.y = 0.14 + h + 0.12;
      topY = 0.14 + h + 0.2;
    } else if (type === "barracks") {
      var house = this.part(new THREE.BoxGeometry(0.62, 0.36 + level * 0.04, 0.5), 0xd7ccc8, 0.05);
      house.position.y = 0.14 + (0.36 + level * 0.04) / 2;
      var r = this.part(new THREE.ConeGeometry(0.5, 0.34, 4), sp ? accent : 0x3949ab, 0.05);
      r.rotation.y = Math.PI / 4; r.scale.z = 0.8;
      r.position.y = 0.14 + 0.36 + level * 0.04 + 0.17;
      var door = new THREE.Mesh(new THREE.BoxGeometry(0.14, 0.2, 0.02), this.mat(0x4e342e));
      door.position.set(0, 0.24, 0.26);
      var pole = this.part(new THREE.CylinderGeometry(0.015, 0.015, 0.5, 4), 0x5d4037, 0.2);
      pole.position.set(0.28, 0.75, -0.1);
      var flag = this.part(new THREE.BoxGeometry(0.2, 0.12, 0.015), accent, 0.1);
      flag.position.set(0.38, 0.93, -0.1);
      body.add(house, r, door, pole, flag);
      g.userData.flag = flag;
      topY = 0.9;
    } else if (type === "cannon") {
      var drum = this.part(new THREE.CylinderGeometry(0.32, 0.36, 0.3 + level * 0.05, 8), 0x78909c, 0.05);
      drum.position.y = 0.14 + (0.3 + level * 0.05) / 2;
      body.add(drum);
      var by = 0.14 + 0.3 + level * 0.05;
      if (special === "mortar") {
        var m = this.part(new THREE.CylinderGeometry(0.17, 0.22, 0.4, 10), 0x37474f, 0.06);
        m.rotation.x = -0.35; m.position.set(0, 0.2, 0);
        head.add(m);
      } else {
        var b = this.part(new THREE.CylinderGeometry(0.09 + level * 0.01, 0.12 + level * 0.01, 0.55, 8), 0x37474f, 0.06);
        b.rotation.x = Math.PI / 2 - 0.35; b.position.set(0, 0.12, 0.12);
        var ball = this.part(new THREE.SphereGeometry(0.16, 8, 6), 0x455a64, 0.05);
        ball.position.y = 0.05;
        head.add(ball, b);
      }
      if (special === "shock") {
        var coil = this.part(new THREE.TorusGeometry(0.3, 0.04, 5, 14), 0xffd600, 0.12);
        coil.rotation.x = Math.PI / 2; coil.position.y = by - 0.05;
        body.add(coil);
      }
      head.position.y = by;
      topY = by + 0.25;
    } else if (type === "magic") {
      var ph = 0.55 + level * 0.1 + (special ? 0.1 : 0);
      var pillar = this.part(new THREE.CylinderGeometry(0.14, 0.27, ph, 6), sp ? 0xeceff1 : 0x9575cd, 0.05);
      pillar.position.y = 0.14 + ph / 2;
      var cup = this.part(new THREE.CylinderGeometry(0.24, 0.12, 0.14, 6), 0x5e35b1, 0.06);
      cup.position.y = 0.14 + ph + 0.05;
      body.add(pillar, cup);
      var orb = new THREE.Mesh(new THREE.IcosahedronGeometry(0.17, 0), new THREE.MeshBasicMaterial({ color: new THREE.Color(sp ? accent : "#b388ff") }));
      orb.position.y = 0.14 + ph + 0.32;
      body.add(orb);
      g.userData.orb = orb;
      if (special) {
        var ring = new THREE.Mesh(new THREE.TorusGeometry(0.28, 0.025, 4, 18), new THREE.MeshBasicMaterial({ color: new THREE.Color(accent) }));
        ring.position.y = orb.position.y; ring.rotation.x = Math.PI / 2.4;
        body.add(ring);
        g.userData.ring = ring;
      }
      topY = orb.position.y;
    }
    body.add(head);
    g.add(body);
    body.scale.setScalar(grow);
    g.userData.head = head;
    g.userData.body = body;
    g.userData.topY = topY * grow;

    // 단계 표시 (별)
    var pips = new THREE.Group(), n = special ? 3 : level;
    for (var i = 0; i < n; i++) {
      var pm = new THREE.Mesh(this.pipGeo || (this.pipGeo = new THREE.OctahedronGeometry(0.05, 0)), this.mat(special ? accent : 0xffd54f));
      pm.position.set((i - (n - 1) / 2) * 0.13, 0, 0.44);
      pips.add(pm);
    }
    pips.position.y = 0.2;
    g.add(pips);
    return g;
  };

  View.prototype.makeGhost = function (type) {
    var g = this.makeTowerModel(type, 1, null), outline = this.outlineMat;
    g.traverse(function (o) {
      if (o.material && o.material !== outline && !o.material.isSpriteMaterial) {
        o.material = o.material.clone(); o.material.transparent = true; o.material.opacity = 0.6;
      }
    });
    this.scene.add(g);
    return g;
  };

  // ---------- 아군 유닛 ----------
  View.prototype.makeUnitModel = function (u) {
    var g = new THREE.Group(), body = new THREE.Group();
    var def = u.def, color = def.color || "#90a4ae";
    if (u.kind === "rock") {
      var rock = this.part(new THREE.DodecahedronGeometry(0.36, 0), 0x5d4037, 0.06);
      rock.position.y = 0.28; rock.scale.y = 0.85;
      var glow = new THREE.Mesh(new THREE.IcosahedronGeometry(0.2, 0), new THREE.MeshBasicMaterial({ color: 0xff7043 }));
      glow.position.y = 0.45;
      body.add(rock, glow);
      g.add(body, this.shadow(0.35));
    } else if (u.kind === "cat") {
      // 영웅 고양이
      var fur = 0xffa726;
      var torso = this.part(new THREE.SphereGeometry(0.2, 10, 8), fur, 0.06);
      torso.scale.set(1, 0.85, 1.25); torso.position.y = 0.2;
      var headM = this.part(new THREE.SphereGeometry(0.17, 10, 8), fur, 0.06);
      headM.position.set(0, 0.42, 0.14);
      var earGeo = new THREE.ConeGeometry(0.06, 0.12, 4);
      var e1 = this.part(earGeo, fur, 0.1); e1.position.set(-0.09, 0.57, 0.12);
      var e2 = this.part(earGeo, fur, 0.1); e2.position.set(0.09, 0.57, 0.12);
      var tail = this.part(new THREE.CylinderGeometry(0.03, 0.04, 0.34, 5), fur, 0.12);
      tail.position.set(0, 0.36, -0.26); tail.rotation.x = -0.6;
      var cape = this.part(new THREE.BoxGeometry(0.3, 0.26, 0.03), 0xc62828, 0.06);
      cape.position.set(0, 0.26, -0.18); cape.rotation.x = 0.25;
      var crown = this.part(new THREE.CylinderGeometry(0.07, 0.08, 0.06, 5), 0xffd600, 0.1);
      crown.position.set(0, 0.6, 0.14);
      var eyeM = new THREE.MeshBasicMaterial({ color: 0x1b1b1b });
      [-0.06, 0.06].forEach(function (x) {
        var ey = new THREE.Mesh(new THREE.SphereGeometry(0.03, 6, 4), eyeM);
        ey.position.set(x, 0.45, 0.29); body.add(ey);
      });
      var sword = this.part(new THREE.BoxGeometry(0.04, 0.04, 0.34), 0xeceff1, 0.12);
      sword.position.set(0.2, 0.25, 0.18);
      body.add(torso, headM, e1, e2, tail, cape, crown, sword);
      g.add(body, this.shadow(0.26));
      g.scale.setScalar(1.25);
    } else {
      // 병영 병사 (머리 + 몸통 + 병종별 무기)
      var torso2 = this.part(new THREE.CylinderGeometry(0.1, 0.14, 0.26, 6), color, 0.08);
      torso2.position.y = 0.17;
      var helm = this.part(new THREE.SphereGeometry(0.1, 8, 6), u.kind === "paladin" ? 0xffd54f : 0xcfd8dc, 0.08);
      helm.position.y = 0.38;
      body.add(torso2, helm);
      var w;
      if (u.kind === "archer") {
        w = this.part(new THREE.TorusGeometry(0.11, 0.015, 4, 8, Math.PI), 0x5d4037, 0.15);
        w.rotation.z = Math.PI / 2; w.position.set(0.14, 0.22, 0.06);
      } else if (u.kind === "berserker") {
        w = this.part(new THREE.BoxGeometry(0.2, 0.12, 0.03), 0xbdbdbd, 0.1);
        w.position.set(0.17, 0.32, 0.05);
        var w2 = w.clone(); w2.position.x = -0.17; body.add(w2);
      } else if (u.kind === "paladin") {
        w = this.part(new THREE.BoxGeometry(0.18, 0.22, 0.03), 0xffd600, 0.08);
        w.position.set(-0.13, 0.2, 0.1); w.rotation.y = 0.5;
        var mace = this.part(new THREE.SphereGeometry(0.05, 6, 4), 0xeceff1, 0.1);
        mace.position.set(0.16, 0.3, 0.08); body.add(mace);
      } else {
        w = this.part(new THREE.BoxGeometry(0.03, 0.03, 0.26), 0xeceff1, 0.12);
        w.position.set(0.15, 0.2, 0.12);
      }
      body.add(w);
      g.add(body, this.shadow(0.16));
      g.scale.setScalar(1.1);
    }
    g.userData.body = body;
    g.userData.phase = Math.random() * 6;
    this.addHpBar(g, u.kind === "cat" ? 0.5 : 0.34, u.kind === "cat" ? 0.62 : 0.55, u.kind === "rock" ? 0xff9800 : 0x42a5f5);
    return g;
  };

  // ---------- 적 모델 ----------
  View.prototype.makeEnemyModel = function (type) {
    var look = ENEMY_LOOK[type] || ENEMY_LOOK.grunt, s = look.size;
    var g = new THREE.Group(), body = new THREE.Group(), geo;
    if (type === "runner") { geo = new THREE.ConeGeometry(s, s * 2.2, 5); geo.rotateX(Math.PI / 2); }
    else if (type === "armored") geo = new THREE.BoxGeometry(s * 1.6, s * 1.5, s * 1.6);
    else if (type === "flyer") geo = new THREE.OctahedronGeometry(s, 0);
    else if (type === "boss") geo = new THREE.DodecahedronGeometry(s, 0);
    else if (type === "swarm") geo = new THREE.SphereGeometry(s, 7, 5);
    else geo = new THREE.IcosahedronGeometry(s, 0);
    var mesh = this.part(geo, look.color, 0.08);
    mesh.position.y = type === "runner" ? s : s * 0.95;
    body.add(mesh);
    if (type === "flyer") {
      var wing = this.part(new THREE.BoxGeometry(s * 2.6, 0.03, s * 0.8), 0xe0f7fa, 0.1);
      wing.position.y = s * 0.95;
      body.add(wing);
      body.userData.wing = wing;
    }
    if (type === "armored" || type === "boss") {
      var horn = this.part(new THREE.ConeGeometry(s * 0.25, s * 0.6, 4), 0xfafafa, 0.1);
      horn.position.set(0, s * (type === "boss" ? 1.85 : 1.95), 0);
      body.add(horn);
    }
    var eye = new THREE.Mesh(new THREE.BoxGeometry(s * 0.9, s * 0.18, 0.02), new THREE.MeshBasicMaterial({ color: 0xffffff }));
    eye.position.set(0, mesh.position.y + s * 0.2, s * 0.98 + (type === "armored" ? s * -0.18 : 0));
    body.add(eye);
    // 기절 표시
    var stun = new THREE.Mesh(this.stunGeo || (this.stunGeo = new THREE.TorusGeometry(0.12, 0.025, 4, 10)), new THREE.MeshBasicMaterial({ color: 0xffeb3b }));
    stun.rotation.x = Math.PI / 2; stun.position.y = s * 2 + 0.05; stun.visible = false;
    body.add(stun);
    g.add(body, this.shadow(s));
    g.userData.body = body;
    g.userData.mesh = mesh.children[0];
    g.userData.stun = stun;
    g.userData.size = s;
    g.userData.phase = Math.random() * 6;
    this.addHpBar(g, Math.max(0.45, s * 1.8), s * 2 + (type === "flyer" ? 1.0 : 0.25), 0x66dd55);
    return g;
  };

  // 체력바 (스프라이트: 항상 카메라를 봄)
  View.prototype.addHpBar = function (g, bw, by, color) {
    var bg = new THREE.Sprite(this.hpBgMat || (this.hpBgMat = new THREE.SpriteMaterial({ color: 0x222222, depthTest: false })));
    var fg = new THREE.Sprite(new THREE.SpriteMaterial({ color: color, depthTest: false }));
    bg.scale.set(bw + 0.04, 0.09, 1);
    fg.scale.set(bw, 0.06, 1);
    fg.center.set(0, 0.5);
    bg.position.set(0, by, 0); fg.position.set(-bw / 2, by, 0);
    bg.renderOrder = 10; fg.renderOrder = 11;
    bg.visible = fg.visible = false;
    g.add(bg, fg);
    g.userData.hp = { bg: bg, fg: fg, w: bw, color: color };
  };

  View.prototype.setHp = function (g, ratio, always) {
    var hp = g.userData.hp;
    hp.bg.visible = hp.fg.visible = always || ratio < 0.999;
    hp.fg.scale.x = hp.w * Math.max(0, ratio);
    if (hp.color === 0x66dd55) hp.fg.material.color.setHex(ratio > 0.5 ? 0x66dd55 : ratio > 0.25 ? 0xffc107 : 0xff5252);
  };

  // ---------- 투사체 / 효과 ----------
  var PROJ_COLORS = { bomb: 0x37474f, boulder: 0x795548, fireball: 0xff5722, curse: 0x8e24aa, orb: 0xb388ff, bullet: 0x212121 };
  View.prototype.makeProjectile = function (p) {
    var key = p.kind, geo;
    this.projGeo = this.projGeo || {
      arrow: new THREE.ConeGeometry(0.045, 0.28, 4).rotateX(Math.PI / 2),
      bomb: new THREE.SphereGeometry(0.11, 8, 6),
      boulder: new THREE.DodecahedronGeometry(0.15, 0),
      fireball: new THREE.IcosahedronGeometry(0.15, 0),
      curse: new THREE.OctahedronGeometry(0.12, 0),
      orb: new THREE.IcosahedronGeometry(0.1, 0),
      bullet: new THREE.BoxGeometry(0.05, 0.05, 0.4)
    };
    geo = this.projGeo[key] || this.projGeo.orb;
    var color = PROJ_COLORS[key] !== undefined ? PROJ_COLORS[key] : new THREE.Color(p.color || "#ffffff");
    if (key === "arrow") color = 0x5d4037;
    var m = new THREE.Mesh(geo, new THREE.MeshBasicMaterial({ color: color }));
    return m;
  };

  View.prototype.addFx = function (mesh, dur, update) {
    this.scene.add(mesh);
    this.effects.push({ mesh: mesh, t: 0, dur: dur, update: update });
  };

  View.prototype.ring = function (x, y, r, color, dur, h) {
    var m = new THREE.Mesh(this.fxRingGeo || (this.fxRingGeo = new THREE.RingGeometry(0.75, 1, 32).rotateX(-Math.PI / 2)),
      new THREE.MeshBasicMaterial({ color: color, transparent: true, opacity: 0.9, depthWrite: false }));
    m.position.set(x, h || 0.08, y);
    this.addFx(m, dur || 0.35, function (k) { m.scale.setScalar(Math.max(0.05, r * (0.3 + 0.7 * k))); m.material.opacity = 0.9 * (1 - k); });
  };

  View.prototype.disc = function (x, y, r, color, dur, opacity) {
    var m = new THREE.Mesh(this.fxDiscGeo || (this.fxDiscGeo = new THREE.CircleGeometry(1, 32).rotateX(-Math.PI / 2)),
      new THREE.MeshBasicMaterial({ color: color, transparent: true, opacity: opacity || 0.45, depthWrite: false }));
    m.position.set(x, 0.05, y);
    m.scale.setScalar(r);
    var o = opacity || 0.45;
    this.addFx(m, dur, function (k) { m.material.opacity = o * (k < 0.8 ? 1 : (1 - k) / 0.2); });
  };

  View.prototype.burst = function (x, y, color, h, size) {
    var m = new THREE.Mesh(this.fxBurstGeo || (this.fxBurstGeo = new THREE.IcosahedronGeometry(0.25, 0)),
      new THREE.MeshBasicMaterial({ color: color, transparent: true, opacity: 0.9 }));
    m.position.set(x, h || 0.3, y);
    var s = size || 1;
    this.addFx(m, 0.3, function (k) { m.scale.setScalar(s * (1 + k * 1.5)); m.material.opacity = 0.9 * (1 - k); });
  };

  // 두 점을 잇는 빛줄기
  View.prototype.beam = function (a, b, color, width, dur) {
    var len = a.distanceTo(b);
    var m = new THREE.Mesh(this.beamGeo || (this.beamGeo = new THREE.BoxGeometry(1, 1, 1)),
      new THREE.MeshBasicMaterial({ color: new THREE.Color(color), transparent: true, opacity: 0.95, depthWrite: false }));
    m.position.copy(a).add(b).multiplyScalar(0.5);
    m.lookAt(b);
    m.scale.set(width, width, len);
    this.addFx(m, dur || 0.22, function (k) { m.material.opacity = 0.95 * (1 - k); m.scale.x = m.scale.y = width * (1 - k * 0.5); });
  };

  View.prototype.pillar = function (x, y, color, r, dur) {
    var m = new THREE.Mesh(new THREE.CylinderGeometry(r, r, 6, 12, 1, true),
      new THREE.MeshBasicMaterial({ color: color, transparent: true, opacity: 0.6, depthWrite: false, side: THREE.DoubleSide }));
    m.position.set(x, 3, y);
    this.addFx(m, dur, function (k) { m.material.opacity = 0.6 * (1 - k); m.scale.x = m.scale.z = 1 + k * 0.6; });
  };

  View.prototype.meteor = function (x, y) {
    var m = this.part(new THREE.DodecahedronGeometry(0.4, 0), 0xff5722, 0.08);
    var sx = x + 2.5, sy = y - 2.5;
    this.addFx(m, 0.9, function (k) {
      m.position.set(sx + (x - sx) * k, 6 * (1 - k) + 0.3, sy + (y - sy) * k);
      m.rotation.x += 0.2; m.rotation.y += 0.15;
    });
    var shadowM = this.shadow(0.5);
    shadowM.position.set(x, 0.03, y);
    this.addFx(shadowM, 0.9, function (k) { shadowM.scale.setScalar(0.3 + k * 1.2); });
  };

  View.prototype.torrent = function (pts, color) {
    if (pts.length < 2) return;
    var curve = new THREE.CatmullRomCurve3(pts.map(function (p) { return new THREE.Vector3(p.x, 0.25, p.y); }));
    var m = new THREE.Mesh(new THREE.TubeGeometry(curve, Math.max(4, pts.length * 2), 0.16, 6, false),
      new THREE.MeshBasicMaterial({ color: color, transparent: true, opacity: 0.75, depthWrite: false }));
    this.addFx(m, 0.55, function (k) { m.material.opacity = 0.75 * (1 - k); });
  };

  // ---------- 오버레이 (사거리, 칸 표시) ----------
  View.prototype.showOverlay = function (x, y, range, valid, extraRange, snapTile) {
    this.rangeRing.visible = this.rangeFill.visible = range > 0;
    this.rangeRing.position.x = this.rangeFill.position.x = x;
    this.rangeRing.position.z = this.rangeFill.position.z = y;
    this.rangeRing.scale.setScalar(Math.max(0.01, range));
    this.rangeFill.scale.setScalar(Math.max(0.01, range));
    var col = valid === false ? 0xff5252 : 0xffffff;
    this.rangeRing.material.color.setHex(col);
    this.rangeFill.material.color.setHex(col);
    this.tileMark.visible = !!snapTile;
    if (snapTile) {
      this.tileMark.position.x = snapTile.tx + 0.5; this.tileMark.position.z = snapTile.ty + 0.5;
      this.tileMark.material.color.setHex(valid ? 0x66ff88 : 0xff5252);
    }
    this.auraRing.visible = !!extraRange;
    if (extraRange) {
      this.auraRing.position.x = extraRange.x; this.auraRing.position.z = extraRange.y;
      this.auraRing.scale.setScalar(extraRange.r);
    }
  };

  View.prototype.hideOverlay = function () {
    this.rangeRing.visible = this.rangeFill.visible = this.tileMark.visible = this.auraRing.visible = false;
  };

  // ---------- 매 프레임 ----------
  View.prototype.sync = function (game, dt, events) {
    this.time += dt;
    var self = this, t = this.time, V = THREE.Vector3;

    events.forEach(function (ev) {
      var tw, m;
      switch (ev.type) {
        case "kill": var look = ENEMY_LOOK[ev.enemy.type]; self.burst(ev.enemy.x, ev.enemy.y, look ? look.color : 0xffffff, ev.enemy.flying ? 1.0 : 0.3); break;
        case "explode": self.ring(ev.x, ev.y, ev.r, ev.color || 0xffab40, ev.big ? 0.6 : 0.35); if (ev.big) self.burst(ev.x, ev.y, 0xff7043, 0.4, 2.2); break;
        case "hit": if (ev.projectile.kind === "curse") self.burst(ev.projectile.x, ev.projectile.y, 0x8e24aa, 0.4, 0.6); break;
        case "build": case "sell": self.ring(ev.tower.x, ev.tower.y, 0.7, 0xffffff, 0.3); break;
        case "upgrade": self.ring(ev.tower.x, ev.tower.y, 0.9, 0xffd54f, 0.5); if (ev.special) self.pillar(ev.tower.x, ev.tower.y, 0xffe082, 0.4, 0.6); break;
        case "shot": m = self.towerMeshes[ev.tower.uid]; if (m) m.userData.kick = 1; break;
        case "unitAttack": m = self.unitMeshes[ev.unit.uid]; if (m) m.userData.kick = 1; break;
        case "enemyAttack": m = self.enemyMeshes[ev.enemy.uid]; if (m) m.userData.kick = 1; break;
        case "zone": break;
        case "beam":
          tw = self.towerMeshes[ev.tower.uid];
          var top = tw ? tw.userData.topY : 1;
          var pts = ev.pts.map(function (p, i) { return new V(p.x, i === 0 ? top : (ev.flyH[i - 1] ? 1.0 : 0.35), p.y); });
          for (var i = 0; i < pts.length - 1; i++) self.beam(pts[i], pts[i + 1], ev.color, ev.thick ? 0.09 : 0.06, ev.thick ? 0.3 : 0.22);
          break;
        case "torrent": self.torrent(ev.pts, 0x4fc3f7); self.burst(ev.from.x, ev.from.y, 0x81d4fa, 0.3, 1); break;
        case "heal": ev.units.forEach(function (u) { self.burst(u.x, u.y, 0x76ff03, 0.45, 0.4); }); break;
        case "rockBreak": self.burst(ev.unit.x, ev.unit.y, 0x8d6e63, 0.3, 1.6); break;
        case "catMove": self.ring(ev.x, ev.y, 0.45, 0xffb74d, 0.4); break;
        case "ability":
          switch (ev.id) {
            case "meteor": self.meteor(ev.x, ev.y); break;
            case "blizzard": self.disc(ev.x, ev.y, ev.r, 0xe1f5fe, ev.dur, 0.55); self.ring(ev.x, ev.y, ev.r, 0x81d4fa, 0.6); break;
            case "quake": self.ring(ev.x, ev.y, ev.r, 0x8d6e63, 0.7); self.disc(ev.x, ev.y, ev.r, 0x6d4c41, 0.6, 0.35); break;
            case "shockwave": self.ring(ev.x, ev.y, ev.r, 0xffeb3b, 0.6); break;
            case "judgment": self.pillar(ev.x, ev.y, 0xfff59d, 0.35, 0.7); break;
            case "arrowRain": self.disc(ev.x, ev.y, ev.r, 0xd7ccc8, 1.2, 0.3); break;
            case "barrage": break;
            case "blackhole": break;
            case "headshot": break;
          }
          break;
      }
    });

    // 타워
    var alive = {};
    game.towers.forEach(function (tw) {
      alive[tw.uid] = true;
      var key = tw.type + tw.level + (tw.special || "");
      var m = self.towerMeshes[tw.uid];
      if (m && m.userData.key !== key) { self.scene.remove(m); m = null; }
      if (!m) {
        m = self.towerMeshes[tw.uid] = self.makeTowerModel(tw.type, tw.level, tw.special);
        m.userData.key = key;
        m.position.set(tw.x, 0, tw.y);
        self.scene.add(m);
      }
      var kick = m.userData.kick || 0;
      m.userData.kick = Math.max(0, kick - dt * 6);
      var head = m.userData.head;
      var cur = head.rotation.y, diff = Math.atan2(Math.sin(tw.aim - cur), Math.cos(tw.aim - cur));
      head.rotation.y = cur + diff * Math.min(1, dt * 10);
      m.userData.body.scale.y = m.userData.body.scale.x * (1 - kick * 0.05);
      if (m.userData.orb) { m.userData.orb.rotation.y += dt * 1.5; m.userData.orb.position.y += Math.sin(t * 3) * 0.002; }
      if (m.userData.ring) m.userData.ring.rotation.z += dt * 2;
      if (m.userData.flag) m.userData.flag.rotation.y = Math.sin(t * 4) * 0.3;
    });
    Object.keys(this.towerMeshes).forEach(function (k) {
      if (!alive[k]) { self.scene.remove(self.towerMeshes[k]); delete self.towerMeshes[k]; }
    });

    // 아군 유닛
    alive = {};
    game.units.forEach(function (u) {
      alive[u.uid] = true;
      var m = self.unitMeshes[u.uid];
      if (!m) { m = self.unitMeshes[u.uid] = self.makeUnitModel(u); self.scene.add(m); }
      m.visible = !u.dead;
      if (u.dead) return;
      m.position.set(u.x, 0, u.y);
      var body = m.userData.body, kick = m.userData.kick || 0;
      m.userData.kick = Math.max(0, kick - dt * 6);
      if (u.kind !== "rock") {
        body.rotation.y = u.facing || 0;
        body.position.y = u.walking ? Math.abs(Math.sin(t * 12 + m.userData.phase)) * 0.06 : 0;
        body.position.z = kick * 0.08 * Math.cos(body.rotation.y);
        body.position.x = kick * 0.08 * Math.sin(body.rotation.y);
      }
      self.setHp(m, u.hp / u.maxHp, u.kind === "rock" || u.kind === "cat");
    });
    Object.keys(this.unitMeshes).forEach(function (k) {
      if (!alive[k]) { self.scene.remove(self.unitMeshes[k]); delete self.unitMeshes[k]; }
    });

    // 적
    alive = {};
    game.enemies.forEach(function (e) {
      alive[e.uid] = true;
      var m = self.enemyMeshes[e.uid];
      if (!m) { m = self.enemyMeshes[e.uid] = self.makeEnemyModel(e.type); self.scene.add(m); }
      var body = m.userData.body, gt = game.time;
      m.position.set(e.x, 0, e.y);
      var stunned = e.stunUntil > gt, frozen = e.frozenUntil > gt;
      if (!stunned) body.rotation.y = Math.atan2(e.dirX, e.dirY);
      var kick = m.userData.kick || 0;
      m.userData.kick = Math.max(0, kick - dt * 6);
      var ph = t * 8 * e.speed + m.userData.phase;
      var moving = !stunned && !e.blockedBy;
      body.position.y = e.flying ? 0.9 + Math.sin(ph * 0.5) * 0.08 : (moving ? Math.abs(Math.sin(ph)) * 0.06 : 0);
      body.scale.setScalar(1 + kick * 0.12);
      if (body.userData.wing) body.userData.wing.rotation.z = frozen ? 0 : Math.sin(ph * 2) * 0.3;
      m.userData.stun.visible = stunned && !frozen;
      if (m.userData.stun.visible) m.userData.stun.rotation.z += dt * 6;
      var col = frozen ? 0xe1f5fe : e.burnUntil > gt ? 0xff8a65 : e.vulnUntil > gt ? 0xba68c8 : e.exposeUntil > gt ? 0xfff176 : (ENEMY_LOOK[e.type] || ENEMY_LOOK.grunt).color;
      m.userData.mesh.material = self.mat(col);
      self.setHp(m, e.hp / e.maxHp);
    });
    Object.keys(this.enemyMeshes).forEach(function (k) {
      if (!alive[k]) { self.scene.remove(self.enemyMeshes[k]); delete self.enemyMeshes[k]; }
    });

    // 지속 지역 (불길, 블랙홀)
    alive = {};
    game.zones.forEach(function (z) {
      alive[z.uid] = true;
      var m = self.zoneMeshes[z.uid];
      if (!m) {
        m = new THREE.Group();
        var disc = new THREE.Mesh(new THREE.CircleGeometry(z.r, 28).rotateX(-Math.PI / 2),
          new THREE.MeshBasicMaterial({ color: z.kind === "fire" ? 0xff7043 : 0x311b92, transparent: true, opacity: 0.45, depthWrite: false }));
        disc.position.y = 0.05;
        m.add(disc);
        if (z.kind === "fire") {
          for (var i = 0; i < 7; i++) {
            var a = i / 7 * Math.PI * 2, rr = z.r * (0.25 + (i % 3) * 0.25);
            var f = new THREE.Mesh(self.flameGeo || (self.flameGeo = new THREE.ConeGeometry(0.1, 0.35, 4)), new THREE.MeshBasicMaterial({ color: i % 2 ? 0xffab00 : 0xff3d00 }));
            f.position.set(Math.cos(a) * rr, 0.18, Math.sin(a) * rr);
            m.add(f);
          }
        } else {
          var ringM = new THREE.Mesh(new THREE.TorusGeometry(z.r * 0.7, 0.05, 4, 24), new THREE.MeshBasicMaterial({ color: 0xce93d8 }));
          ringM.rotation.x = Math.PI / 2; ringM.position.y = 0.1;
          var core = new THREE.Mesh(new THREE.SphereGeometry(0.22, 10, 8), new THREE.MeshBasicMaterial({ color: 0x000000 }));
          core.position.y = 0.4;
          m.add(ringM, core);
        }
        m.position.set(z.x, 0, z.y);
        self.zoneMeshes[z.uid] = m;
        self.scene.add(m);
      }
      m.children.forEach(function (c, i) { if (i > 0 && z.kind === "fire") c.scale.y = 0.7 + Math.abs(Math.sin(t * 10 + i)) * 0.6; });
      if (z.kind === "hole") m.rotation.y += dt * 4;
    });
    Object.keys(this.zoneMeshes).forEach(function (k) {
      if (!alive[k]) { self.scene.remove(self.zoneMeshes[k]); delete self.zoneMeshes[k]; }
    });

    // 투사체
    alive = {};
    game.projectiles.forEach(function (p) {
      alive[p.uid] = true;
      var m = self.projMeshes[p.uid];
      if (!m) {
        m = self.projMeshes[p.uid] = self.makeProjectile(p);
        var tm = p.towerUid && self.towerMeshes[p.towerUid];
        m.userData.h0 = tm ? tm.userData.topY : p.h0;
        self.scene.add(m);
      }
      var total = Math.max(0.01, Math.hypot(p.tx - p.sx, p.ty - p.sy)), done = Math.hypot(p.x - p.sx, p.y - p.sy);
      var k = Math.min(1, done / total);
      var targetH = p.target.flying ? 1.0 : 0.3, h0 = m.userData.h0;
      var h = h0 + (targetH - h0) * k;
      if (p.kind === "bomb" || p.kind === "boulder" || p.kind === "fireball") h += Math.sin(k * Math.PI) * 0.9;
      m.position.set(p.x, h, p.y);
      m.lookAt(p.tx, targetH, p.ty);
      if (p.kind !== "arrow" && p.kind !== "bullet") m.rotation.z += dt * 10;
    });
    Object.keys(this.projMeshes).forEach(function (k) {
      if (!alive[k]) { self.scene.remove(self.projMeshes[k]); delete self.projMeshes[k]; }
    });

    // 효과
    this.effects = this.effects.filter(function (fx) {
      fx.t += dt;
      var k = fx.t / fx.dur;
      if (k >= 1) { self.scene.remove(fx.mesh); return false; }
      fx.update(k);
      return true;
    });
  };

  View.prototype.clearUnits = function () {
    var self = this;
    [this.towerMeshes, this.unitMeshes, this.enemyMeshes, this.projMeshes, this.zoneMeshes].forEach(function (map) {
      Object.keys(map).forEach(function (k) { self.scene.remove(map[k]); delete map[k]; });
    });
    this.effects.forEach(function (fx) { self.scene.remove(fx.mesh); });
    this.effects = [];
  };

  View.prototype.render = function () { this.renderer.render(this.scene, this.camera); };

  root.TDView = View;
})(typeof self !== "undefined" ? self : this);
