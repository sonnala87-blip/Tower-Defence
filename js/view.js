// 쿼터뷰 저폴리 3D 렌더러 (Three.js)
// - 고정 쿼터뷰 카메라(약 52도 내려다보기, 좁은 화각 30도): 입체감은 살리고 왜곡은 적게, 화면비에 맞춰 자동 맞춤
// - 툰 셰이딩(3단 그라디언트) + 뒤집은 외곽선, 실시간 그림자 대신 바닥 원형 그림자
// - 모든 모델은 기본 도형 조합(세모귀 실제 모델이 나오면 makeHeroModel 만 교체)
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

    this.heroMeshes = {};   // uid -> group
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

  // ---------- 영웅 모델 (세모귀 자리) ----------
  View.prototype.makeHeroModel = function (heroId, color) {
    var g = new THREE.Group();
    var body = new THREE.Group();
    // 몸통: 세모(삼각뿔)
    var cone = this.part(new THREE.ConeGeometry(0.34, 0.72, 3), color, 0.07);
    cone.position.y = 0.38;
    cone.rotation.y = Math.PI; // 한 면이 카메라 쪽을 보게
    body.add(cone);
    // 눈
    var eyeWhite = new THREE.MeshBasicMaterial({ color: 0xffffff });
    var eyeBlack = new THREE.MeshBasicMaterial({ color: 0x111111 });
    var eyeGeo = new THREE.SphereGeometry(0.075, 8, 6), pupilGeo = new THREE.SphereGeometry(0.04, 6, 4);
    [-0.09, 0.09].forEach(function (ex) {
      var e = new THREE.Mesh(eyeGeo, eyeWhite);
      e.position.set(ex, 0.4, 0.16);
      var p = new THREE.Mesh(pupilGeo, eyeBlack);
      p.position.set(0, 0, 0.05);
      e.add(p);
      body.add(e);
    });
    // 역할별 소품
    var prop;
    if (heroId === "archer") {
      prop = this.part(new THREE.TorusGeometry(0.2, 0.025, 4, 10, Math.PI), 0x6d4c41, 0.15);
      prop.position.set(0.3, 0.38, 0.05); prop.rotation.z = -Math.PI / 2;
    } else if (heroId === "bomber") {
      prop = this.part(new THREE.CylinderGeometry(0.09, 0.11, 0.38, 8), 0x37474f, 0.1);
      prop.position.set(0, 0.55, -0.05); prop.rotation.x = -0.9;
    } else if (heroId === "frost") {
      prop = this.part(new THREE.OctahedronGeometry(0.13, 0), 0xb3e5fc, 0.1);
      prop.position.set(0, 0.95, 0);
      prop.userData.spin = true;
    } else if (heroId === "sniper") {
      prop = this.part(new THREE.CylinderGeometry(0.035, 0.035, 0.6, 6), 0x263238, 0.2);
      prop.position.set(0.24, 0.35, 0.12); prop.rotation.x = Math.PI / 2;
    } else if (heroId === "bard") {
      prop = new THREE.Group();
      var pole = this.part(new THREE.CylinderGeometry(0.02, 0.02, 0.6, 5), 0x6d4c41, 0.2);
      pole.position.y = 0.3;
      var flag = this.part(new THREE.BoxGeometry(0.22, 0.14, 0.02), 0xff5252, 0.1);
      flag.position.set(0.11, 0.53, 0);
      prop.add(pole, flag);
      prop.position.set(-0.3, 0.2, 0);
    }
    if (prop) body.add(prop);
    g.add(body, this.shadow(0.3));
    g.userData.body = body;
    g.userData.prop = prop;
    g.userData.phase = Math.random() * 6;
    // 레벨 표시 점
    var pips = new THREE.Group();
    pips.position.y = 0.95;
    g.add(pips);
    g.userData.pips = pips;
    g.scale.setScalar(1.15);
    return g;
  };

  View.prototype.setPips = function (group, level) {
    var pips = group.userData.pips;
    if (pips.userData.level === level) return;
    while (pips.children.length) pips.remove(pips.children[0]);
    var geo = this.pipGeo || (this.pipGeo = new THREE.OctahedronGeometry(0.05, 0));
    for (var i = 0; i < level - 1; i++) {
      var m = new THREE.Mesh(geo, this.mat(0xffd54f));
      m.position.x = (i - (level - 2) / 2) * 0.12;
      pips.add(m);
    }
    pips.userData.level = level;
  };

  View.prototype.makeGhost = function (heroId) {
    var def = this.data.heroes.filter(function (h) { return h.id === heroId; })[0];
    var g = this.makeHeroModel(heroId, def.color);
    g.traverse(function (o) { if (o.material && o.material.isMeshToonMaterial) { o.material = o.material.clone(); o.material.transparent = true; o.material.opacity = 0.75; } });
    this.scene.add(g);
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
      var wingGeo = new THREE.BoxGeometry(s * 2.6, 0.03, s * 0.8);
      var wing = this.part(wingGeo, 0xe0f7fa, 0.1);
      wing.position.y = s * 0.95;
      body.add(wing);
      body.userData.wing = wing;
    }
    if (type === "armored" || type === "boss") {
      var horn = this.part(new THREE.ConeGeometry(s * 0.25, s * 0.6, 4), 0xfafafa, 0.1);
      horn.position.set(0, s * (type === "boss" ? 1.85 : 1.95), 0);
      body.add(horn);
    }
    // 눈 (진행 방향)
    var eye = new THREE.Mesh(new THREE.BoxGeometry(s * 0.9, s * 0.18, 0.02), new THREE.MeshBasicMaterial({ color: 0xffffff }));
    eye.position.set(0, mesh.position.y + s * 0.2, s * 0.98 + (type === "armored" ? s * -0.18 : 0));
    body.add(eye);
    g.add(body, this.shadow(s));
    g.userData.body = body;
    g.userData.size = s;
    g.userData.phase = Math.random() * 6;

    // 체력바 (스프라이트: 항상 카메라를 봄)
    var bg = new THREE.Sprite(this.hpBgMat || (this.hpBgMat = new THREE.SpriteMaterial({ color: 0x222222, depthTest: false })));
    var fg = new THREE.Sprite(new THREE.SpriteMaterial({ color: 0x66dd55, depthTest: false }));
    var bw = Math.max(0.45, s * 1.8);
    bg.scale.set(bw + 0.04, 0.09, 1);
    fg.scale.set(bw, 0.06, 1);
    fg.center.set(0, 0.5);
    var by = s * 2 + (type === "flyer" ? 1.0 : 0.25);
    bg.position.set(0, by, 0); fg.position.set(-bw / 2, by, 0);
    bg.renderOrder = 10; fg.renderOrder = 11;
    bg.visible = fg.visible = false;
    g.add(bg, fg);
    g.userData.hp = { bg: bg, fg: fg, w: bw };
    return g;
  };

  // ---------- 투사체 / 효과 ----------
  View.prototype.makeProjectile = function (kind, heroId) {
    var def = this.data.heroes.filter(function (h) { return h.id === heroId; })[0];
    var geo, color = def ? def.color : "#ffffff";
    if (kind === "arrow") geo = this.arrowGeo || (this.arrowGeo = new THREE.ConeGeometry(0.05, 0.3, 4).rotateX(Math.PI / 2));
    else if (kind === "bomb") { geo = this.bombGeo || (this.bombGeo = new THREE.SphereGeometry(0.11, 8, 6)); color = "#37474f"; }
    else if (kind === "shard") geo = this.shardGeo || (this.shardGeo = new THREE.OctahedronGeometry(0.09, 0));
    else if (kind === "bullet") geo = this.bulletGeo || (this.bulletGeo = new THREE.BoxGeometry(0.06, 0.06, 0.45));
    else geo = this.noteGeo || (this.noteGeo = new THREE.TetrahedronGeometry(0.1, 0));
    var m = new THREE.Mesh(geo, new THREE.MeshBasicMaterial({ color: new THREE.Color(color) }));
    m.userData.kind = kind;
    return m;
  };

  View.prototype.ring = function (x, y, r, color, dur) {
    var m = new THREE.Mesh(this.fxRingGeo || (this.fxRingGeo = new THREE.RingGeometry(0.75, 1, 32).rotateX(-Math.PI / 2)),
      new THREE.MeshBasicMaterial({ color: color, transparent: true, opacity: 0.9, depthWrite: false }));
    m.position.set(x, 0.08, y);
    m.scale.setScalar(0.1);
    this.scene.add(m);
    this.effects.push({ mesh: m, t: 0, dur: dur || 0.35, r: r });
  };

  View.prototype.burst = function (x, y, color, h) {
    var m = new THREE.Mesh(this.fxBurstGeo || (this.fxBurstGeo = new THREE.IcosahedronGeometry(0.25, 0)),
      new THREE.MeshBasicMaterial({ color: color, transparent: true, opacity: 0.9 }));
    m.position.set(x, h || 0.3, y);
    this.scene.add(m);
    this.effects.push({ mesh: m, t: 0, dur: 0.3, burst: true });
  };

  // ---------- 오버레이 (사거리, 칸 표시) ----------
  View.prototype.showOverlay = function (tx, ty, range, valid, auraRange) {
    var x = tx + 0.5, z = ty + 0.5;
    this.rangeRing.visible = this.rangeFill.visible = true;
    this.rangeRing.position.x = this.rangeFill.position.x = x;
    this.rangeRing.position.z = this.rangeFill.position.z = z;
    this.rangeRing.scale.setScalar(range);
    this.rangeFill.scale.setScalar(range);
    var col = valid === false ? 0xff5252 : 0xffffff;
    this.rangeRing.material.color.setHex(col);
    this.rangeFill.material.color.setHex(col);
    this.tileMark.visible = valid !== null && valid !== undefined;
    this.tileMark.position.x = x; this.tileMark.position.z = z;
    this.tileMark.material.color.setHex(valid ? 0x66ff88 : 0xff5252);
    this.auraRing.visible = !!auraRange;
    if (auraRange) { this.auraRing.position.x = x; this.auraRing.position.z = z; this.auraRing.scale.setScalar(auraRange); }
  };

  View.prototype.hideOverlay = function () {
    this.rangeRing.visible = this.rangeFill.visible = this.tileMark.visible = this.auraRing.visible = false;
  };

  // ---------- 매 프레임 ----------
  View.prototype.sync = function (game, dt, events) {
    this.time += dt;
    var self = this, t = this.time;

    events.forEach(function (ev) {
      if (ev.type === "kill") { var look = ENEMY_LOOK[ev.enemy.type]; self.burst(ev.enemy.x, ev.enemy.y, look ? look.color : 0xffffff, ev.enemy.flying ? 1.0 : 0.3); }
      else if (ev.type === "explode") self.ring(ev.x, ev.y, ev.r, 0xffab40, 0.35);
      else if (ev.type === "hit" && ev.projectile.kind === "shard") self.ring(ev.projectile.x, ev.projectile.y, 0.35, 0x81d4fa, 0.25);
      else if (ev.type === "deploy" || ev.type === "move") self.ring(ev.hero.tx + 0.5, ev.hero.ty + 0.5, 0.6, 0xffffff, 0.3);
      else if (ev.type === "upgrade") self.ring(ev.hero.tx + 0.5, ev.hero.ty + 0.5, 0.8, 0xffd54f, 0.45);
      else if (ev.type === "shot") { var hm = self.heroMeshes[ev.hero.uid]; if (hm) hm.userData.kick = 1; }
    });

    // 영웅
    var alive = {};
    game.heroes.forEach(function (h) {
      alive[h.uid] = true;
      var m = self.heroMeshes[h.uid];
      if (!m) {
        var def = game.heroDefs[h.id];
        m = self.heroMeshes[h.uid] = self.makeHeroModel(h.id, def.color);
        self.scene.add(m);
      }
      m.visible = !h.lifted;
      m.position.set(h.tx + 0.5, 0, h.ty + 0.5);
      var body = m.userData.body;
      var kick = m.userData.kick || 0;
      m.userData.kick = Math.max(0, kick - dt * 6);
      body.position.y = Math.abs(Math.sin(t * 3 + m.userData.phase)) * 0.05;
      body.scale.set(1 + kick * 0.12, 1 - kick * 0.12, 1 + kick * 0.12);
      var cur = body.rotation.y, target = h.aim || 0;
      var diff = Math.atan2(Math.sin(target - cur), Math.cos(target - cur));
      body.rotation.y = cur + diff * Math.min(1, dt * 10);
      if (m.userData.prop && m.userData.prop.userData.spin) m.userData.prop.rotation.y += dt * 2;
      self.setPips(m, h.level);
    });
    Object.keys(this.heroMeshes).forEach(function (k) {
      if (!alive[k]) { self.scene.remove(self.heroMeshes[k]); delete self.heroMeshes[k]; }
    });

    // 적
    alive = {};
    game.enemies.forEach(function (e) {
      alive[e.uid] = true;
      var m = self.enemyMeshes[e.uid];
      if (!m) { m = self.enemyMeshes[e.uid] = self.makeEnemyModel(e.type); self.scene.add(m); }
      var body = m.userData.body;
      m.position.set(e.x, 0, e.y);
      body.rotation.y = Math.atan2(e.dirX, e.dirY);
      var ph = t * 8 * e.speed + m.userData.phase;
      body.position.y = (e.flying ? 0.9 + Math.sin(ph * 0.5) * 0.08 : Math.abs(Math.sin(ph)) * 0.06);
      if (body.userData.wing) body.userData.wing.rotation.z = Math.sin(ph * 2) * 0.3;
      var slowed = e.slowUntil > game.time;
      body.children[0].children[0].material = slowed ? self.mat(0x81d4fa) : self.mat((ENEMY_LOOK[e.type] || ENEMY_LOOK.grunt).color);
      var hp = m.userData.hp, ratio = Math.max(0, e.hp / e.maxHp);
      hp.bg.visible = hp.fg.visible = ratio < 0.999;
      hp.fg.scale.x = hp.w * ratio;
      hp.fg.material.color.setHex(ratio > 0.5 ? 0x66dd55 : ratio > 0.25 ? 0xffc107 : 0xff5252);
    });
    Object.keys(this.enemyMeshes).forEach(function (k) {
      if (!alive[k]) { self.scene.remove(self.enemyMeshes[k]); delete self.enemyMeshes[k]; }
    });

    // 투사체
    alive = {};
    game.projectiles.forEach(function (p) {
      alive[p.uid] = true;
      var m = self.projMeshes[p.uid];
      if (!m) { m = self.projMeshes[p.uid] = self.makeProjectile(p.kind, p.heroId); self.scene.add(m); }
      var total = Math.max(0.01, Math.hypot(p.tx - p.sx, p.ty - p.sy)), done = Math.hypot(p.x - p.sx, p.y - p.sy);
      var k = Math.min(1, done / total);
      var targetH = p.target.flying ? 1.0 : 0.3;
      var h = 0.55 + (targetH - 0.55) * k;
      if (p.kind === "bomb") h += Math.sin(k * Math.PI) * 0.9;
      m.position.set(p.x, h, p.y);
      m.lookAt(p.tx, targetH, p.ty);
      if (p.kind === "shard" || p.kind === "note") m.rotation.z += dt * 10;
    });
    Object.keys(this.projMeshes).forEach(function (k) {
      if (!alive[k]) { self.scene.remove(self.projMeshes[k]); delete self.projMeshes[k]; }
    });

    // 효과
    this.effects = this.effects.filter(function (fx) {
      fx.t += dt;
      var k = fx.t / fx.dur;
      if (k >= 1) { self.scene.remove(fx.mesh); fx.mesh.material.dispose(); return false; }
      if (fx.burst) { fx.mesh.scale.setScalar(1 + k * 1.5); fx.mesh.material.opacity = 0.9 * (1 - k); }
      else { fx.mesh.scale.setScalar(Math.max(0.1, fx.r * (0.3 + 0.7 * k))); fx.mesh.material.opacity = 0.9 * (1 - k); }
      return true;
    });
  };

  View.prototype.clearUnits = function () {
    var self = this;
    [this.heroMeshes, this.enemyMeshes, this.projMeshes].forEach(function (map) {
      Object.keys(map).forEach(function (k) { self.scene.remove(map[k]); delete map[k]; });
    });
    this.effects.forEach(function (fx) { self.scene.remove(fx.mesh); });
    this.effects = [];
  };

  View.prototype.render = function () { this.renderer.render(this.scene, this.camera); };

  root.TDView = View;
})(typeof self !== "undefined" ? self : this);
