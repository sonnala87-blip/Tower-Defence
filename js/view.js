// 쿼터뷰 저폴리 3D 렌더러 (Three.js)
// - 고정 쿼터뷰 카메라(약 52도 내려다보기, 좁은 화각 30도): 입체감은 살리고 왜곡은 적게, 화면비에 맞춰 자동 맞춤
// - 툰 셰이딩(3단 그라디언트) + 뒤집은 외곽선, 실시간 그림자 대신 바닥 원형 그림자
// - 모든 모델은 기본 도형 조합. assets/manifest.js 에 블렌더 GLB·이펙트·배경이 등록되면 그것을 우선 사용
// - 보스전: 보스와 영웅 고양이가 마주치면 카메라가 고양이 어깨 너머 시점으로 부드럽게 이동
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

    this.assets = null;         // TDAssets (블렌더 에셋), 없으면 도형 모델
    this.mapAnim = null;
    // 카메라: plan(평소 쿼터뷰) ↔ duel(보스전 어깨 너머)
    this.camBlend = 0;
    this.plan = null;
    this.duelCam = null;
    this.shake = 0;
    this.duelGroup = new THREE.Group();
    this.scene.add(this.duelGroup);
    this.teleMeshes = [];
    var arena = new THREE.Mesh(new THREE.RingGeometry(0.97, 1, 64).rotateX(-Math.PI / 2),
      new THREE.MeshBasicMaterial({ color: 0xffca28, transparent: true, opacity: 0.7, depthWrite: false }));
    arena.position.y = 0.04;
    this.arenaRing = arena;
    this.duelGroup.add(arena);
    this.duelGroup.visible = false;
  }

  View.prototype.setAssets = function (assets) { this.assets = assets; };

  // 에셋 모델이 있으면 인스턴스, 없으면 null (도형 모델 사용)
  View.prototype.assetInstance = function (ids, opts) {
    if (!this.assets) return null;
    var id = this.assets.resolve(ids);
    if (!id) return null;
    var inst = this.assets.instance(id, opts);
    if (inst) inst.id = id;
    return inst;
  };

  // 스프라이트 시트 이펙트. 에셋이 없으면 false → 도형 효과 사용
  View.prototype.spriteFx = function (id, x, y, h, size, delay) {
    if (!this.assets || !this.assets.hasFx(id)) return false;
    var fx = this.assets.makeFx(id), o = fx.object;
    if (size) o.scale.set(size, fx.ground ? 1 : size, size);
    var sz = size || fx.size;
    o.position.set(x, fx.ground ? 0.06 : (h !== undefined && h !== null ? h : sz * 0.45), y);
    var t = -(delay || 0);
    o.visible = !delay;
    this.addFx(o, fx.duration + (delay || 0), function (k, dt) {
      t += dt;
      if (t < 0) return;
      o.visible = true;
      fx.update(t);
    }, fx.dispose);
    return true;
  };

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

    // 블렌더 맵 에셋: model(디오라마 전체) > ground(바닥 그림) > 기본 타일
    var A = this.assets, mapId = game.map.id;
    var back = A && A.mapTexture(mapId, "backdrop");
    this.scene.background = back || null;
    this.mapAnim = null;
    var mapModel = A && A.mapInstance(mapId);
    if (mapModel) {
      g.add(mapModel.root);
      this.mapAnim = mapModel;
      this.fit();
      return;
    }
    var groundTex = A && A.mapTexture(mapId, "ground");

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
    if (groundTex) {
      // 위에서 찍은 바닥 그림: 그림 왼쪽 위 = 칸 (0,0), 가로 16칸 × 세로 9칸
      var gp = new THREE.Mesh(new THREE.PlaneGeometry(cols, rows).rotateX(-Math.PI / 2), new THREE.MeshBasicMaterial({ map: groundTex }));
      gp.position.set(cols / 2, 0.001, rows / 2);
      g.add(gp);
    } else g.add(tiles);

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
    cam.fov = 30; cam.near = 0.5;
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
    this.plan = { pos: cam.position.clone(), quat: cam.quaternion.clone(), fov: cam.fov, dx: dx, dy: dy, w: w, h: h };
    this.applyCamera();
  };

  // ---------- 보스전 카메라 ----------
  // 고양이 뒤 약간 오른쪽 어깨 위에서 보스를 올려다봄 (보스가 크게 보이도록 낮고 넓은 화각)
  View.prototype.duelTarget = function (game) {
    var c = game.cat, b = game.duel.boss;
    var bx = b.x - c.x, bz = b.y - c.y, l = Math.hypot(bx, bz) || 1;
    bx /= l; bz /= l;
    var rx = -bz, rz = bx; // 오른쪽
    var bossH = this.bossHeight || 1.4;
    var pos, look, fov = 58, rate = 8, d = game.duel;
    // 보스 등장 연출: 어깨 너머 → 보스 얼굴로 천천히 밀고 들어가 클로즈업(아래에서 올려다봄) → 어깨 너머로 복귀
    var p = d.introTotal > 0 ? 1 - d.intro / d.introTotal : 1;
    if (p > 0.3 && p < 0.86) {
      var dist = Math.hypot(b.x - c.x, b.y - c.y);
      var near = Math.max(1.2, Math.min(1.9, dist + 0.2));
      pos = new THREE.Vector3(b.x - bx * near + rx * 0.2, bossH * 0.32, b.y - bz * near + rz * 0.2);
      look = new THREE.Vector3(b.x, bossH * 0.6, b.y);
      fov = 36; rate = 2.6;
    } else {
      pos = new THREE.Vector3(c.x - bx * 2.1 + rx * 0.62, 1.15, c.y - bz * 2.1 + rz * 0.62);
      look = new THREE.Vector3(b.x - rx * 0.1, bossH * 0.55, b.y - rz * 0.1);
      rate = p < 1 ? 5 : 8;
    }
    var m = new THREE.Matrix4().lookAt(pos, look, new THREE.Vector3(0, 1, 0));
    var q = new THREE.Quaternion().setFromRotationMatrix(m);
    if (!this.duelCam) this.duelCam = { pos: pos.clone(), quat: q.clone(), fov: fov };
    return { pos: pos, quat: q, fov: fov, rate: rate, p: p };
  };

  View.prototype.updateCamera = function (game, rdt) {
    var want = game && game.duel && !game.result ? 1 : 0;
    var prev = this.camBlend;
    this.camBlend = want ? Math.min(1, prev + rdt / 0.9) : Math.max(0, prev - rdt / 0.7);
    if (want) {
      var tgt = this.duelTarget(game), k = 1 - Math.exp(-rdt * tgt.rate);
      this.duelCam.pos.lerp(tgt.pos, k);
      this.duelCam.quat.slerp(tgt.quat, k);
      this.duelCam.fov += (tgt.fov - this.duelCam.fov) * k;
      // 클로즈업 중 보스 포효: 한 번 크게 흔들림
      if (tgt.p > 0.55 && tgt.p < 1 && !game.duel.roared) {
        game.duel.roared = true;
        this.shake = 1.2;
        var bm = this.enemyMeshes[game.duel.boss.uid];
        if (bm) { if (bm.userData.anim) { if (!bm.userData.anim.trigger("skill")) bm.userData.anim.trigger("attack"); } else this.playAct(bm, "slam"); }
      }
    } else if (this.camBlend === 0) this.duelCam = null;
    this.shake = Math.max(0, this.shake - rdt * 2.5);
    if (prev !== this.camBlend || this.camBlend > 0 || this.shake > 0) this.applyCamera();
  };

  View.prototype.applyCamera = function () {
    var cam = this.camera, P = this.plan;
    if (!P) return;
    var k = this.camBlend, e = k * k * (3 - 2 * k); // 부드러운 전환
    if (k > 0 && this.duelCam) {
      cam.position.copy(P.pos).lerp(this.duelCam.pos, e);
      cam.quaternion.copy(P.quat).slerp(this.duelCam.quat, e);
      cam.fov = P.fov + ((this.duelCam.fov || 58) - P.fov) * e;
    } else {
      cam.position.copy(P.pos);
      cam.quaternion.copy(P.quat);
      cam.fov = P.fov;
    }
    if (this.shake > 0) {
      var s = this.shake * 0.06;
      cam.position.x += (Math.random() - 0.5) * s; cam.position.y += (Math.random() - 0.5) * s;
    }
    cam.near = k > 0 ? 0.05 : 0.5;
    cam.setViewOffset(P.w, P.h, P.dx * (1 - e), P.dy * (1 - e), P.w, P.h);
    cam.updateMatrixWorld();
    cam.updateProjectionMatrix();
  };

  // 화면 방향 기준 이동 → 월드 방향 (보스전 조작용). fx: 오른쪽, fy: 앞(화면 위)
  View.prototype.screenToWorldDir = function (fx, fy) {
    var f = new THREE.Vector3();
    this.camera.getWorldDirection(f);
    f.y = 0;
    if (f.lengthSq() < 1e-6) f.set(0, 0, -1);
    f.normalize();
    var r = new THREE.Vector3(-f.z, 0, f.x);
    return { x: f.x * fy + r.x * fx, y: f.z * fy + r.z * fx };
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
  View.prototype.addPips = function (g, n, color) {
    var pips = new THREE.Group();
    for (var i = 0; i < n; i++) {
      var pm = new THREE.Mesh(this.pipGeo || (this.pipGeo = new THREE.OctahedronGeometry(0.05, 0)), this.mat(color));
      pm.position.set((i - (n - 1) / 2) * 0.13, 0, 0.44);
      pips.add(pm);
    }
    pips.position.y = 0.2;
    g.add(pips);
  };

  View.prototype.makeTowerModel = function (type, level, special) {
    var g = new THREE.Group(), body = new THREE.Group();
    var sp = special ? this.data.specials[special] : null;
    var accent = sp ? sp.color : this.data.towers[type].color;
    // 블렌더 모델: tower.special.<특화> → tower.<종류>.<단계> → tower.<종류>
    var inst = this.assetInstance(special ? ["tower.special." + special, "tower." + type + ".3", "tower." + type] : ["tower." + type + "." + level, "tower." + type]);
    if (inst) {
      g.add(inst.root, this.shadow(Math.min(0.5, Math.max(0.3, inst.radius))));
      g.userData.body = inst.root;
      g.userData.head = inst.turret || new THREE.Group();
      g.userData.topY = inst.height;
      g.userData.anim = inst;
      g.userData.isTower = true;
      this.addPips(g, special ? 3 : level, special ? accent : 0xffd54f);
      return g;
    }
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
    } else if (type === "trap") {
      // 함정 타워: 낮은 덫 창고 + 덫을 던지는 작은 투석 팔
      var shed = this.part(new THREE.BoxGeometry(0.6, 0.28 + level * 0.04, 0.56), 0xbcaaa4, 0.05);
      shed.position.y = 0.14 + (0.28 + level * 0.04) / 2;
      var lid = this.part(new THREE.BoxGeometry(0.66, 0.06, 0.62), sp ? accent : 0x6d4c41, 0.05);
      lid.position.y = 0.14 + 0.28 + level * 0.04 + 0.03;
      body.add(shed, lid);
      var ty0 = 0.14 + 0.28 + level * 0.04 + 0.06;
      var arm = this.part(new THREE.BoxGeometry(0.06, 0.06, 0.5), 0x5d4037, 0.12);
      arm.position.set(0, 0.12, -0.05); arm.rotation.x = -0.6;
      var cup2 = this.part(new THREE.SphereGeometry(0.09, 8, 6), sp ? accent : 0x9e9e9e, 0.08);
      cup2.position.set(0, 0.26, 0.17);
      head.add(arm, cup2);
      // 앞쪽에 덫 견본 (특화마다 다른 모양)
      var sample = this.makeTrapMesh(special, true);
      sample.position.set(0.28, 0.14, 0.32); sample.scale.setScalar(0.6);
      body.add(sample);
      head.position.y = ty0;
      topY = ty0 + 0.3;
    } else if (type === "support") {
      // 지원 타워: 둥근 단 + 깃대 + 큰 깃발 + 빛나는 고리
      var dais = this.part(new THREE.CylinderGeometry(0.34, 0.38, 0.18 + level * 0.03, 10), 0xffe0b2, 0.05);
      dais.position.y = 0.14 + (0.18 + level * 0.03) / 2;
      var mast = this.part(new THREE.CylinderGeometry(0.03, 0.035, 0.85 + level * 0.06, 6), 0x795548, 0.15);
      mast.position.y = 0.14 + 0.18 + (0.85 + level * 0.06) / 2;
      var banner = this.part(new THREE.BoxGeometry(0.34, 0.24, 0.02), sp ? accent : 0xffb300, 0.08);
      banner.position.set(0.18, 0.14 + 0.18 + 0.85 + level * 0.06 - 0.16, 0);
      var knob = this.part(new THREE.SphereGeometry(0.06, 8, 6), 0xffd54f, 0.1);
      knob.position.y = 0.14 + 0.18 + 0.85 + level * 0.06 + 0.03;
      body.add(dais, mast, banner, knob);
      g.userData.flag = banner;
      var halo = new THREE.Mesh(new THREE.TorusGeometry(0.42, 0.025, 4, 24), new THREE.MeshBasicMaterial({ color: new THREE.Color(sp ? accent : "#ffd54f"), transparent: true, opacity: 0.8 }));
      halo.rotation.x = Math.PI / 2; halo.position.y = 0.2;
      body.add(halo);
      g.userData.halo = halo;
      topY = knob.position.y;
    }
    body.add(head);
    g.add(body);
    body.scale.setScalar(grow);
    g.userData.head = head;
    g.userData.body = body;
    g.userData.topY = topY * grow;

    // 단계 표시 (별)
    this.addPips(g, special ? 3 : level, special ? accent : 0xffd54f);
    g.userData.isTower = true;
    return g;
  };

  // 길 위의 덫 하나 (특화마다 모양이 다름). preview = 타워 앞 견본
  var TRAP_COLOR = { spike: 0x8d6e63, sticky: 0xc0ca33, net: 0x4db6ac, firework: 0xff7043, cheese: 0xffd54f };
  View.prototype.makeTrapMesh = function (special, preview) {
    var g = new THREE.Group(), c = TRAP_COLOR[special] || 0x9e9e9e;
    if (special === "spike") {
      var pad = this.part(new THREE.CylinderGeometry(0.22, 0.24, 0.04, 8), 0x6d4c41, 0.04); pad.position.y = 0.02; g.add(pad);
      for (var i = 0; i < 5; i++) {
        var sp = this.part(new THREE.ConeGeometry(0.045, 0.16, 4), 0xeceff1, 0.1), a = i / 5 * Math.PI * 2;
        sp.position.set(Math.cos(a) * 0.11, 0.1, Math.sin(a) * 0.11); g.add(sp);
      }
    } else if (special === "sticky") {
      var blob = this.part(new THREE.SphereGeometry(0.22, 10, 6), c, 0.05); blob.scale.y = 0.25; blob.position.y = 0.03; g.add(blob);
      var drop = this.part(new THREE.SphereGeometry(0.06, 8, 6), 0xf0f4c3, 0.08); drop.position.set(0.06, 0.07, -0.04); g.add(drop);
    } else if (special === "net") {
      var ring = this.part(new THREE.TorusGeometry(0.2, 0.025, 4, 14), 0x00897b, 0.12); ring.rotation.x = Math.PI / 2; ring.position.y = 0.03; g.add(ring);
      for (var j = -1; j <= 1; j++) {
        var bar = new THREE.Mesh(new THREE.BoxGeometry(0.38, 0.012, 0.015), this.mat(c)); bar.position.set(0, 0.035, j * 0.1); g.add(bar);
        var bar2 = bar.clone(); bar2.rotation.y = Math.PI / 2; bar2.position.set(j * 0.1, 0.035, 0); g.add(bar2);
      }
    } else if (special === "firework") {
      for (var k = 0; k < 3; k++) {
        var tube = this.part(new THREE.CylinderGeometry(0.05, 0.05, 0.2, 8), k === 1 ? 0xffeb3b : c, 0.08), ka = k / 3 * Math.PI * 2;
        tube.position.set(Math.cos(ka) * 0.07, 0.1, Math.sin(ka) * 0.07); g.add(tube);
      }
      var fuse = this.part(new THREE.CylinderGeometry(0.01, 0.01, 0.12, 4), 0x212121, 0.2); fuse.position.y = 0.25; fuse.rotation.z = 0.4; g.add(fuse);
    } else if (special === "cheese") {
      var wedge = this.part(new THREE.CylinderGeometry(0.2, 0.2, 0.14, 3), c, 0.06); wedge.position.y = 0.07; g.add(wedge);
      [[0.05, 0.12, 0.02], [-0.06, 0.1, -0.05]].forEach(function (h) {
        var hole = new THREE.Mesh(new THREE.SphereGeometry(0.03, 6, 4), new THREE.MeshBasicMaterial({ color: 0xf9a825 })); hole.position.set(h[0], h[1], h[2]); g.add(hole);
      });
    } else {
      // 기본 덫: 톱니 달린 집게
      var jaw = this.part(new THREE.TorusGeometry(0.17, 0.03, 4, 12), 0x9e9e9e, 0.12); jaw.rotation.x = Math.PI / 2; jaw.position.y = 0.03; g.add(jaw);
      for (var n = 0; n < 6; n++) {
        var tooth = this.part(new THREE.ConeGeometry(0.03, 0.08, 3), 0xcfd8dc, 0.1), na = n / 6 * Math.PI * 2;
        tooth.position.set(Math.cos(na) * 0.17, 0.07, Math.sin(na) * 0.17); g.add(tooth);
      }
      var plate = new THREE.Mesh(new THREE.CylinderGeometry(0.08, 0.08, 0.02, 8), this.mat(0xffca28)); plate.position.y = 0.03; g.add(plate);
    }
    return g;
  };

  View.prototype.makeGhost = function (type) {
    var g = this.makeTowerModel(type, 1, null), outline = this.outlineMat;
    g.traverse(function (o) {
      if (o.userData.isOutline) { o.visible = false; return; }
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
    var inst = this.assetInstance(/^soldier/.test(u.kind) ? ["unit." + u.kind, "unit.soldier"] : ["unit." + u.kind]);
    if (inst) {
      body.add(inst.root);
      g.add(body, this.shadow(Math.min(0.4, Math.max(0.14, inst.radius))));
      g.userData.body = body;
      g.userData.phase = Math.random() * 6;
      g.userData.anim = inst;
      g.userData.height = inst.height;
      this.addHpBar(g, u.kind === "cat" ? 0.5 : 0.34, inst.height + 0.14, u.kind === "rock" ? 0xff9800 : 0x42a5f5);
      return g;
    }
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
    body.rotation.order = "YXZ";
    g.userData.phase = Math.random() * 6;
    g.userData.height = u.kind === "cat" ? 0.8 : 0.5;
    this.addHpBar(g, u.kind === "cat" ? 0.5 : 0.34, u.kind === "cat" ? 0.62 : 0.55, u.kind === "rock" ? 0xff9800 : 0x42a5f5);
    return g;
  };

  // ---------- 적 모델 ----------
  View.prototype.makeEnemyModel = function (type) {
    var look = ENEMY_LOOK[type] || ENEMY_LOOK.grunt, s = look.size;
    var g = new THREE.Group(), body = new THREE.Group(), geo;
    var flying = !!(this.data.enemies[type] && this.data.enemies[type].flying);
    var inst = this.assetInstance(["enemy." + type], { uniqueMaterials: true });
    if (inst) {
      body.add(inst.root);
      var st = new THREE.Mesh(this.stunGeo || (this.stunGeo = new THREE.TorusGeometry(0.12, 0.025, 4, 10)), new THREE.MeshBasicMaterial({ color: 0xffeb3b }));
      st.rotation.x = Math.PI / 2; st.position.y = inst.height + 0.08; st.visible = false;
      body.add(st);
      g.add(body, this.shadow(Math.min(0.7, Math.max(0.15, inst.radius))));
      g.userData.body = body;
      g.userData.mesh = null;
      g.userData.stun = st;
      g.userData.size = Math.max(0.15, inst.radius);
      g.userData.height = inst.height;
      g.userData.phase = Math.random() * 6;
      g.userData.anim = inst;
      this.addHpBar(g, Math.max(0.45, inst.radius * 1.8), inst.height + (flying ? 1.0 : 0.18), 0x66dd55);
      return g;
    }
    if (type === "runner") { geo = new THREE.ConeGeometry(s, s * 2.2, 5); geo.rotateX(Math.PI / 2); }
    else if (type === "armored") geo = new THREE.BoxGeometry(s * 1.6, s * 1.5, s * 1.6);
    else if (type === "flyer") geo = new THREE.OctahedronGeometry(s, 0);
    else if (type === "boss") geo = new THREE.SphereGeometry(s, 14, 10);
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
    // 귀여운 얼굴: 큰 동그란 눈 + 하이라이트, 쥐 군단은 둥근 귀
    this.eyeGeo = this.eyeGeo || new THREE.SphereGeometry(1, 10, 8);
    this.eyeW = this.eyeW || new THREE.MeshBasicMaterial({ color: 0xffffff });
    this.eyeB = this.eyeB || new THREE.MeshBasicMaterial({ color: 0x2b1d16 });
    var fz = type === "armored" ? s * 0.8 : type === "runner" ? s * 0.9 : s * 0.9, ey = mesh.position.y + s * 0.18;
    [-1, 1].forEach(function (sd) {
      var w = new THREE.Mesh(this.eyeGeo, this.eyeW); w.scale.setScalar(s * 0.3); w.position.set(sd * s * 0.36, ey, fz);
      var pu = new THREE.Mesh(this.eyeGeo, this.eyeB); pu.scale.setScalar(s * 0.19); pu.position.set(sd * s * 0.36, ey, fz + s * 0.15);
      var hl = new THREE.Mesh(this.eyeGeo, this.eyeW); hl.scale.setScalar(s * 0.07); hl.position.set(sd * s * 0.36 + s * 0.06, ey + s * 0.07, fz + s * 0.3);
      body.add(w, pu, hl);
      if (type === "boss") {
        // 보스: 화난 눈썹 (귀엽지만 무섭게)
        var brow = new THREE.Mesh(this.browGeo || (this.browGeo = new THREE.BoxGeometry(1, 0.22, 0.2)), this.eyeB);
        brow.scale.setScalar(s * 0.42); brow.position.set(sd * s * 0.34, ey + s * 0.33, fz + s * 0.12); brow.rotation.z = sd * 0.45;
        body.add(brow);
      }
      if (type !== "flyer" && type !== "swarm") {
        var ear = this.part(this.earGeo || (this.earGeo = new THREE.SphereGeometry(1, 10, 8)), look.color, 0.1);
        ear.scale.set(s * 0.36, s * 0.36, s * 0.12);
        ear.position.set(sd * s * 0.62, mesh.position.y + s * 0.85, 0);
        body.add(ear);
      }
    }, this);
    // 기절 표시
    var stun = new THREE.Mesh(this.stunGeo || (this.stunGeo = new THREE.TorusGeometry(0.12, 0.025, 4, 10)), new THREE.MeshBasicMaterial({ color: 0xffeb3b }));
    stun.rotation.x = Math.PI / 2; stun.position.y = s * 2 + 0.05; stun.visible = false;
    body.add(stun);
    g.add(body, this.shadow(s));
    g.userData.body = body;
    g.userData.mesh = mesh.children[0];
    g.userData.stun = stun;
    body.rotation.order = "YXZ";
    g.userData.size = s;
    g.userData.height = s * 2;
    g.userData.phase = Math.random() * 6;
    this.addHpBar(g, Math.max(0.45, s * 1.8), s * 2 + (type === "flyer" ? 1.0 : 0.25), 0x66dd55);
    return g;
  };

  // ---------- 동작 연출 (도형 모델용) ----------
  // 에셋 모델은 블렌더 동작 클립을 쓰고, 도형 모델은 아래 연출로 동작마다 실루엣이 확실히 다르게 보이게 한다.
  // 대기: 숨쉬기 / 걷기: 통통 뛰기 / 공격: 뒤로 젖혔다가 앞으로 쭉 / 피격: 하얗게 번쩍 + 뒤로 밀림
  // 스킬: 점프 회전 / 보스 예고: 웅크리며 빨갛게 / 보스 내려찍기: 솟았다가 납작
  var ACT_DUR = { attack: 0.42, attack2: 0.34, smash: 0.5, hit: 0.26, skill: 0.55, slam: 0.4 };
  View.prototype.playAct = function (m, name) {
    if (!m) return;
    var cur = m.userData.act;
    if (name === "hit" && cur && cur.name !== "hit" && cur.t < cur.dur) return; // 공격·스킬 중엔 피격 연출이 끊지 않음
    m.userData.act = { name: name, t: 0, dur: ACT_DUR[name] || 0.4 };
  };
  function ease(k) { return k * k * (3 - 2 * k); }
  // st: { walking, stunned, windup(0~1), facing, time, phase, flying, baseY }
  View.prototype.pose = function (m, dt, st) {
    var body = m.userData.body, act = m.userData.act, t = st.time + (m.userData.phase || 0);
    var px = 0, py = st.baseY || 0, fwd = 0, rx = 0, rz = 0, spin = 0, sx = 1, sy = 1;
    if (st.walking) {
      var hop = Math.abs(Math.sin(t * 11));
      py += hop * 0.09; rx = 0.12;
      sy = 1 + (hop - 0.5) * 0.14; sx = 1 - (hop - 0.5) * 0.08;
    } else {
      var br = Math.sin(t * 3);
      sy = 1 + br * 0.035; sx = 1 - br * 0.02;
    }
    if (st.stunned) rz = Math.sin(t * 9) * 0.18;
    if (st.windup) {
      var w = st.windup;
      sy *= 1 - 0.28 * w; sx *= 1 + 0.18 * w; rx = -0.35 * w;
      px = Math.sin(t * 40) * 0.02 * w; // 부들부들
    }
    if (act) {
      act.t += dt;
      var k = Math.min(1, act.t / act.dur);
      if (act.name === "attack") {
        if (k < 0.35) { var a = ease(k / 0.35); rx = -0.4 * a; fwd = -0.06 * a; sy *= 1 - 0.14 * a; sx *= 1 + 0.1 * a; }
        else if (k < 0.55) { var b = ease((k - 0.35) / 0.2); rx = -0.4 + 0.9 * b; fwd = -0.06 + 0.26 * b; sy *= 1 + 0.18 * b; sx *= 1 - 0.1 * b; }
        else { var c = 1 - ease((k - 0.55) / 0.45); rx = 0.5 * c; fwd = 0.2 * c; sy *= 1 + 0.18 * c; sx *= 1 - 0.1 * c; }
      } else if (act.name === "attack2") {
        // 2타: 옆으로 휘두르기 (몸을 비틀었다가 반대로)
        var s2 = k < 0.4 ? ease(k / 0.4) : 1 - ease((k - 0.4) / 0.6);
        spin = (k < 0.4 ? -0.7 : 0.7) * s2; fwd = 0.12 * s2; sx *= 1 + 0.08 * s2;
      } else if (act.name === "smash") {
        // 3타 강타: 높이 뛰어 내려찍기
        if (k < 0.45) { var j = ease(k / 0.45); py += j * 0.32; rx = -0.5 * j; sy *= 1 + 0.2 * j; sx *= 1 - 0.1 * j; }
        else { var dn = 1 - ease((k - 0.45) / 0.55); py += 0.32 * Math.max(0, dn - 0.6) * 2.5; rx = 0.6 * dn; fwd = 0.2 * dn; sy *= 1 - 0.25 * dn; sx *= 1 + 0.22 * dn; }
      } else if (act.name === "hit") {
        var h = 1 - k;
        fwd = -0.14 * h; rx = -0.45 * h; sx *= 1 + 0.25 * h; sy *= 1 - 0.2 * h;
      } else if (act.name === "skill") {
        py += Math.sin(k * Math.PI) * 0.38; spin = ease(k) * Math.PI * 2;
        sy *= 1 + Math.sin(k * Math.PI) * 0.15;
      } else if (act.name === "slam") {
        if (k < 0.35) { var u = ease(k / 0.35); py += u * 0.35; sy *= 1 + 0.25 * u; sx *= 1 - 0.12 * u; rx = -0.2 * u; }
        else { var v = 1 - ease((k - 0.35) / 0.65); py += 0; sy *= 1 - 0.35 * v; sx *= 1 + 0.3 * v; rx = 0.25 * v; }
      }
      if (k >= 1) m.userData.act = null;
    }
    var f = st.facing || 0;
    body.position.set(px + Math.sin(f) * fwd, py, Math.cos(f) * fwd);
    body.rotation.set(rx, f + spin, rz);
    var big = st.scale || 1;
    body.scale.set(sx * big, sy * big, sx * big);
  };

  // 피격 번쩍임: 잠깐 하얗게
  View.prototype.flash = function (m, on) {
    if (!!m.userData.flashOn === on) return;
    m.userData.flashOn = on;
    var white = this.flashMat || (this.flashMat = new THREE.MeshBasicMaterial({ color: 0xffffff }));
    var outline = this.outlineMat;
    m.userData.body.traverse(function (o) {
      if (!o.isMesh || o.material === outline || o.userData.isOutline) return;
      if (on) { o.userData.mat0 = o.material; o.material = white; }
      else if (o.userData.mat0) { o.material = o.userData.mat0; o.userData.mat0 = null; }
    });
  };

  // 체력이 줄었으면 피격 연출 (너무 잦지 않게)
  View.prototype.checkHit = function (m, hp, dt) {
    var ud = m.userData;
    ud.hitCd = Math.max(0, (ud.hitCd || 0) - dt);
    ud.flashT = Math.max(0, (ud.flashT || 0) - dt);
    if (ud.lastHp !== undefined && hp < ud.lastHp - 0.5 && ud.hitCd <= 0) {
      ud.hitCd = 0.3; ud.flashT = 0.09;
      if (ud.anim) { if (!ud.anim.current || ud.anim.current === ud.anim.actions.idle || ud.anim.current === ud.anim.actions.walk) ud.anim.trigger("hit"); }
      else this.playAct(m, "hit");
    }
    ud.lastHp = hp;
    if (ud.anim) { if (ud.anim.materials.length) ud.anim.setTint(ud.flashT > 0 ? 0xffffff : ud.tint0 === undefined ? null : ud.tint0, ud.flashT > 0 ? 0.9 : 0.45); }
    else this.flash(m, ud.flashT > 0);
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
    var inst = this.assetInstance(["proj." + key]);
    if (inst) { inst.root.userData.anim = inst; return inst.root; }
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

  View.prototype.addFx = function (mesh, dur, update, dispose) {
    this.scene.add(mesh);
    this.effects.push({ mesh: mesh, t: 0, dur: dur, update: update, dispose: dispose });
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

    // 동작 재생: 모델에 동작이 있으면 그것을, 없으면 살짝 튀는 연출
    function act(mm, name, noKick) {
      if (!mm) return;
      if (mm.userData.anim && mm.userData.anim.trigger(name)) return;
      if (mm.userData.anim) { if (!noKick) mm.userData.kick = 1; return; }
      if (mm.userData.isTower) { mm.userData.kick = 1; return; }
      self.playAct(mm, name === "walk" ? "skill" : name);
    }
    events.forEach(function (ev) {
      var tw, m;
      switch (ev.type) {
        case "kill":
          m = self.enemyMeshes[ev.enemy.uid];
          // 죽는 동작이 있는 모델은 잠깐 남겨 두고 재생
          if (m && m.userData.anim && m.userData.anim.hasAnim("die")) {
            delete self.enemyMeshes[ev.enemy.uid];
            var an = m.userData.anim;
            an.trigger("die"); an.setTint(null);
            m.userData.hp.bg.visible = m.userData.hp.fg.visible = false;
            m.userData.stun.visible = false;
            self.effects.push({ mesh: m, t: 0, dur: Math.min(2, an.duration("die") + 0.3), update: function (k, d) { an.update(d); } });
          }
          else if (m && !m.userData.anim) {
            // 도형 모델: 통 튀어올라 빙글 돌며 작아짐 (뿅)
            delete self.enemyMeshes[ev.enemy.uid];
            m.userData.hp.bg.visible = m.userData.hp.fg.visible = false;
            m.userData.stun.visible = false;
            self.flash(m, false);
            var db = m.userData.body, y0 = db.position.y, s0 = db.scale.x;
            self.effects.push({ mesh: m, t: 0, dur: 0.4, update: function (k) {
              db.position.y = y0 + Math.sin(k * Math.PI) * 0.35; db.rotation.y += 0.35; db.rotation.z = k * 1.2;
              db.scale.setScalar(s0 * (k < 0.4 ? 1 + k * 0.5 : 1.2 * (1 - (k - 0.4) / 0.6)) + 0.001);
            } });
          }
          if (!self.spriteFx("fx.kill", ev.enemy.x, ev.enemy.y, ev.enemy.flying ? 1.0 : 0.35)) {
            var look = ENEMY_LOOK[ev.enemy.type]; self.burst(ev.enemy.x, ev.enemy.y, look ? look.color : 0xffffff, ev.enemy.flying ? 1.0 : 0.3);
          }
          break;
        case "explode":
          var sfx = ev.big ? self.spriteFx("fx.meteor", ev.x, ev.y) : ev.color !== 0xd7ccc8 && self.spriteFx("fx.explode", ev.x, ev.y, null, Math.max(1, ev.r * 2));
          if (!sfx) { self.ring(ev.x, ev.y, ev.r, ev.color || 0xffab40, ev.big ? 0.6 : 0.35); if (ev.big) self.burst(ev.x, ev.y, 0xff7043, 0.4, 2.2); }
          break;
        case "hit": if (ev.projectile.kind === "curse") self.burst(ev.projectile.x, ev.projectile.y, 0x8e24aa, 0.4, 0.6); break;
        case "build": case "sell": self.ring(ev.tower.x, ev.tower.y, 0.7, 0xffffff, 0.3); break;
        case "upgrade":
          if (!self.spriteFx("fx.upgrade", ev.tower.x, ev.tower.y)) { self.ring(ev.tower.x, ev.tower.y, 0.9, 0xffd54f, 0.5); if (ev.special) self.pillar(ev.tower.x, ev.tower.y, 0xffe082, 0.4, 0.6); }
          break;
        case "shot": act(self.towerMeshes[ev.tower.uid], "attack"); break;
        case "unitAttack": if (!(game.duel && ev.unit === game.cat)) act(self.unitMeshes[ev.unit.uid], "attack"); break;
        case "enemyAttack": act(self.enemyMeshes[ev.enemy.uid], "attack"); break;
        case "duelStart": self.bossHeight = null; break;
        case "duelTelegraph":
          if (!ev.first) break;
          m = self.enemyMeshes[ev.boss.uid];
          if (m && m.userData.anim) m.userData.anim.trigger(ev.attack.id === "rockrain" || ev.attack.id === "dash" ? "skill" : "attack");
          break;
        case "duelImpact":
          act(self.enemyMeshes[ev.boss.uid], "slam", true);
          self.ring(ev.attack.x, ev.attack.y, ev.attack.r, ev.hit ? 0xff5252 : 0xffffff, 0.4);
          if (ev.attack.id === "wave") self.spriteFx("fx.shockwave", ev.attack.x, ev.attack.y, null, ev.attack.r * 2);
          if (ev.hit) self.shake = 1; else self.shake = Math.max(self.shake, 0.35);
          break;
        case "heroAttack":
          m = self.unitMeshes[ev.unit.uid];
          if (m && m.userData.anim) m.userData.anim.trigger(ev.last ? "skill" : "attack");
          else if (m) { self.playAct(m, ev.last ? "smash" : ev.combo === 1 ? "attack2" : "attack"); }
          if (ev.hit) {
            var hx = (ev.unit.x + ev.target.x) / 2, hy = (ev.unit.y + ev.target.y) / 2;
            if (!self.spriteFx("fx.kill", hx, hy, 0.5, ev.last ? 1.2 : 0.7)) self.burst(hx, hy, ev.last ? 0xffe082 : 0xffffff, 0.5, ev.last ? 1.1 : 0.55);
            if (ev.last) self.shake = Math.max(self.shake, 0.5);
          }
          break;
        case "duelSkill":
          act(self.unitMeshes[game.cat.uid], "skill", true);
          if (ev.id === "spin") { if (!self.spriteFx("fx.shockwave", ev.x, ev.y, null, ev.r * 2)) self.ring(ev.x, ev.y, ev.r, 0xffe082, 0.35, 0.3); }
          else if (ev.id === "dash") { self.ring(ev.x, ev.y, 0.45, 0x90caf9, 0.3); self.burst(ev.x, ev.y, 0x90caf9, 0.4, 0.6); }
          else if (ev.id === "charge") { self.ring(ev.x, ev.y, 0.5, 0xffe082, 0.3); self.burst(ev.x, ev.y, 0xffffff, 0.3, 0.6); }
          else if (!self.spriteFx("fx.heal", ev.x, ev.y, 0.5, 1.4)) { self.ring(ev.x, ev.y, ev.r, 0x76ff03, 0.6); self.burst(ev.x, ev.y, 0x76ff03, 0.5, 0.8); }
          break;
        case "zone": break;
        case "trap":
          act(self.towerMeshes[ev.tower.uid], "attack");
          var TC = { spike: 0xeceff1, sticky: 0xc0ca33, net: 0x4db6ac, firework: 0xff7043, cheese: 0xffd54f }[ev.special] || 0xbdbdbd;
          self.burst(ev.x, ev.y, TC, 0.2, ev.special === "firework" ? 1.0 : 0.5);
          break;
        case "traps": break;
        case "rally": self.ring(ev.x, ev.y, 0.5, 0xffffff, 0.45); self.burst(ev.x, ev.y, 0x90caf9, 0.2, 0.5); break;
        case "duelDashHit":
          self.burst(ev.x, ev.y, ev.kind === "dash" ? 0x90caf9 : 0xffe082, 0.5, 0.8);
          self.shake = Math.max(self.shake, ev.boss ? 0.45 : 0.2);
          break;
        case "duelRoar":
          m = self.enemyMeshes[ev.boss.uid]; act(m, "skill", true);
          self.ring(ev.boss.x, ev.boss.y, 2.2, 0xff5252, 0.7, 0.2); self.shake = 1;
          break;
        case "duelCheese":
          if (ev.phase === "start") self.burst(ev.boss.x, ev.boss.y, 0xffd54f, 0.9, 0.9);
          else if (ev.phase === "eat") { if (!self.spriteFx("fx.heal", ev.boss.x, ev.boss.y, 0.8, 1.6)) self.burst(ev.boss.x, ev.boss.y, 0x76ff03, 0.8, 1.2); }
          break;
        case "beam":
          tw = self.towerMeshes[ev.tower.uid];
          var top = tw ? tw.userData.topY : 1;
          var pts = ev.pts.map(function (p, i) { return new V(p.x, i === 0 ? top : (ev.flyH[i - 1] ? 1.0 : 0.35), p.y); });
          for (var i = 0; i < pts.length - 1; i++) self.beam(pts[i], pts[i + 1], ev.color, ev.thick ? 0.09 : 0.06, ev.thick ? 0.3 : 0.22);
          break;
        case "torrent": self.torrent(ev.pts, 0x4fc3f7); self.burst(ev.from.x, ev.from.y, 0x81d4fa, 0.3, 1); break;
        case "heal": ev.units.forEach(function (u) { if (!self.spriteFx("fx.heal", u.x, u.y, 0.45)) self.burst(u.x, u.y, 0x76ff03, 0.45, 0.4); }); break;
        case "rockBreak": self.burst(ev.unit.x, ev.unit.y, 0x8d6e63, 0.3, 1.6); break;
        case "catMove": self.ring(ev.x, ev.y, 0.45, 0xffb74d, 0.4); break;
        case "ability":
          if (ev.tower) { m = self.towerMeshes[ev.tower.uid]; if (m && m.userData.anim && !m.userData.anim.trigger("skill")) m.userData.anim.trigger("attack"); }
          var FXID = { blizzard: "fx.blizzard", quake: "fx.quake", shockwave: "fx.shockwave", judgment: "fx.judgment", arrowRain: "fx.arrowRain" }[ev.id];
          if (FXID && self.spriteFx(FXID, ev.x, ev.y, null, FXID === "fx.judgment" || FXID === "fx.arrowRain" ? null : ev.r * 2)) break;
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
            case "spikeField": case "chainPop": self.ring(ev.x, ev.y, ev.r, 0xff7043, 0.5); break;
            case "stickyBomb": self.disc(ev.x, ev.y, ev.r, 0xc0ca33, 2, 0.4); self.ring(ev.x, ev.y, ev.r, 0xdce775, 0.5); break;
            case "skyNet": self.ring(ev.x, ev.y, ev.r, 0x4db6ac, 0.7, 1.0); break;
            case "cheeseFeast": self.disc(ev.x, ev.y, ev.r, 0xffd54f, 3, 0.3); self.burst(ev.x, ev.y, 0xffd54f, 0.3, 1.4); break;
            case "bigCheer": self.ring(ev.x, ev.y, ev.r, 0xef5350, 0.6, 0.5); self.burst(ev.x, ev.y, 0xffcdd2, 1.0, 1.0); break;
            case "flare": self.pillar(ev.x, ev.y, 0xfff9c4, 0.2, 0.6); self.disc(ev.x, ev.y, ev.r, 0xfff59d, 1.0, 0.25); break;
            case "churu": self.ring(ev.x, ev.y, ev.r, 0x76ff03, 0.6); break;
            case "jackpot": self.burst(ev.x, ev.y, 0xffd700, 1.0, 1.6); self.ring(ev.x, ev.y, ev.r, 0xffd700, 0.8); break;
            case "resonance": self.ring(ev.x, ev.y, ev.r, 0xb39ddb, 0.8, 0.3); self.pillar(ev.x, ev.y, 0xd1c4e9, 0.25, 0.6); break;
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
      if (m.userData.anim) m.userData.anim.update(dt);
      if (m.userData.orb) { m.userData.orb.rotation.y += dt * 1.5; m.userData.orb.position.y += Math.sin(t * 3) * 0.002; }
      if (m.userData.ring) m.userData.ring.rotation.z += dt * 2;
      if (m.userData.flag) m.userData.flag.rotation.y = Math.sin(t * 4) * 0.3;
      if (m.userData.halo) {
        var hasted = tw.hasteUntil > game.time;
        m.userData.halo.rotation.z += dt * (hasted ? 6 : 1.2);
        m.userData.halo.scale.setScalar(1 + Math.sin(t * (hasted ? 12 : 3)) * (hasted ? 0.25 : 0.06));
      }
      // 함정 타워: 길 위의 덫 (장전 중이면 납작하고 흐리게)
      if (tw.type === "trap") {
        var tk = tw.trapKey + ":" + tw.traps.length;
        if (m.userData.trapKey !== tk) {
          if (m.userData.trapGroup) m.remove(m.userData.trapGroup);
          var tg = new THREE.Group();
          tw.traps.forEach(function (tr) { var tm = self.makeTrapMesh(tw.special, false); tm.position.set(tr.x - tw.x, 0.01, tr.y - tw.y); tg.add(tm); });
          m.add(tg);
          m.userData.trapGroup = tg; m.userData.trapKey = tk;
        }
        tw.traps.forEach(function (tr, i) {
          var tm = m.userData.trapGroup.children[i];
          if (!tm) return;
          var ready = tr.readyAt <= game.time;
          var sy = ready ? 1 : 0.35 + 0.4 * Math.max(0, 1 - (tr.readyAt - game.time) / 3);
          tm.scale.set(1, tm.scale.y + (sy - tm.scale.y) * Math.min(1, dt * 10), 1);
        });
      }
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
      var an = m.userData.anim;
      if (an) { an.setState(u.walking ? "walk" : "idle"); an.update(dt); }
      if (u.kind !== "rock") {
        if (an) {
          body.rotation.y = u.facing || 0;
          body.position.y = 0;
          body.position.z = kick * 0.08 * Math.cos(body.rotation.y);
          body.position.x = kick * 0.08 * Math.sin(body.rotation.y);
        } else self.pose(m, dt, { walking: u.walking, facing: u.facing || 0, time: t });
        self.checkHit(m, u.hp, dt);
      }
      body.visible = true;
      self.setHp(m, u.hp / u.maxHp, u.kind === "rock" || u.kind === "cat");
      if (u === game.cat && game.duel) m.userData.hp.bg.visible = m.userData.hp.fg.visible = false; // 보스전: 화면 위 체력바 사용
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
      var an = m.userData.anim, duelBoss = !!(game.duel && game.duel.boss === e);
      var walkAnim = an && an.hasAnim("walk");
      if (duelBoss) body.rotation.y = Math.atan2(game.cat.x - e.x, game.cat.y - e.y);
      // 보스전: 보스가 커 보이도록 (위압감)
      var big = m.userData.big = (m.userData.big || 1) + ((duelBoss ? 1.35 : 1) - (m.userData.big || 1)) * Math.min(1, dt * 4);
      var windup = 0;
      if (duelBoss) game.duel.attacks.forEach(function (a) { windup = Math.max(windup, (game.duel.t - a.start) / Math.max(0.01, a.at - a.start)); });
      if (an) {
        body.position.y = e.flying ? 0.9 + Math.sin(ph * 0.5) * 0.08 : 0;
        body.scale.setScalar(big * (1 + kick * 0.12));
      } else {
        self.pose(m, frozen ? 0 : dt, { walking: moving && !e.flying, stunned: stunned && !frozen, windup: Math.min(1, windup), facing: body.rotation.y,
          time: frozen ? m.userData.frozenT || (m.userData.frozenT = t) : t, baseY: e.flying ? 0.9 + Math.sin(ph * 0.5) * 0.08 : 0, scale: big });
        if (!frozen) m.userData.frozenT = 0;
      }
      if (duelBoss) self.bossHeight = (m.userData.height || 1.2) * big;
      if (body.userData.wing) body.userData.wing.rotation.z = frozen ? 0 : Math.sin(ph * 2) * 0.3;
      var stag = !!(duelBoss && game.duel.staggerUntil > game.duel.t);
      m.userData.stun.visible = (stunned && !frozen) || stag;
      if (m.userData.stun.visible) m.userData.stun.rotation.z += dt * 6;
      var status = frozen ? 0xe1f5fe : e.burnUntil > gt ? 0xff8a65 : e.vulnUntil > gt ? 0xba68c8 : e.exposeUntil > gt || stag ? 0xfff176 : windup > 0.05 ? 0xff1744 :
        e.eatingUntil > gt ? 0xffe082 : e.def.flying && !e.flying ? 0x80cbc4 : e.markUntil > gt ? 0xfff9c4 : e.slowUntil > gt && e.slowAmt >= 0.5 ? 0xdce775 : null;
      if (an) {
        an.setState(moving ? "walk" : "idle");
        m.userData.tint0 = status;
        an.setTint(status);
        if (an.mixer) an.mixer.timeScale = frozen ? 0 : 1;
        an.update(dt);
      } else {
        var mm0 = m.userData.mesh;
        var col = status !== null ? status : (ENEMY_LOOK[e.type] || ENEMY_LOOK.grunt).color;
        if (status === 0xff1744) col = Math.floor(t * 12) % 2 ? 0xff5252 : (ENEMY_LOOK[e.type] || ENEMY_LOOK.grunt).color; // 예고: 빨갛게 깜빡
        if (m.userData.flashOn) mm0.userData.mat0 = self.mat(col); else mm0.material = self.mat(col);
      }
      self.checkHit(m, e.hp, dt);
      self.setHp(m, e.hp / e.maxHp);
      if (duelBoss) m.userData.hp.bg.visible = m.userData.hp.fg.visible = false; // 보스전에선 화면 위 큰 체력바 사용
    });
    Object.keys(this.enemyMeshes).forEach(function (k) {
      if (!alive[k]) { self.scene.remove(self.enemyMeshes[k]); delete self.enemyMeshes[k]; }
    });

    // 지속 지역 (불길, 블랙홀)
    alive = {};
    game.zones.forEach(function (z) {
      alive[z.uid] = true;
      var m = self.zoneMeshes[z.uid];
      if (!m && (z.kind === "fire" || z.kind === "hole") && self.assets && self.assets.hasFx(z.kind === "fire" ? "fx.fireZone" : "fx.blackhole")) {
        var zf = self.assets.makeFx(z.kind === "fire" ? "fx.fireZone" : "fx.blackhole");
        m = new THREE.Group();
        zf.object.scale.set(z.r * 2, zf.ground ? 1 : z.r * 2, z.r * 2);
        zf.object.position.y = zf.ground ? 0.06 : z.r;
        m.add(zf.object);
        m.userData.fx = zf;
        m.userData.born = t;
        m.position.set(z.x, 0, z.y);
        self.zoneMeshes[z.uid] = m;
        self.scene.add(m);
      }
      if (m && m.userData.fx) { m.userData.fx.update(t - m.userData.born); return; }
      if (!m) {
        m = new THREE.Group();
        var disc = new THREE.Mesh(new THREE.CircleGeometry(z.r, 28).rotateX(-Math.PI / 2),
          new THREE.MeshBasicMaterial({ color: z.kind === "fire" ? 0xff7043 : z.kind === "spike" ? 0x6d4c41 : 0x311b92, transparent: true, opacity: 0.45, depthWrite: false }));
        disc.position.y = 0.05;
        m.add(disc);
        if (z.kind === "spike") {
          for (var si = 0; si < 9; si++) {
            var sa = si / 9 * Math.PI * 2, sr = z.r * (si % 3 === 0 ? 0.15 : 0.6);
            var spk = new THREE.Mesh(self.spikeGeo || (self.spikeGeo = new THREE.ConeGeometry(0.06, 0.3, 4)), new THREE.MeshBasicMaterial({ color: 0xeceff1 }));
            spk.position.set(Math.cos(sa) * sr, 0.15, Math.sin(sa) * sr);
            m.add(spk);
          }
        } else if (z.kind === "fire") {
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
      m.children.forEach(function (c, i) {
        if (i > 0 && z.kind === "fire") c.scale.y = 0.7 + Math.abs(Math.sin(t * 10 + i)) * 0.6;
        if (i > 0 && z.kind === "spike") c.scale.y = 0.5 + Math.abs(Math.sin(t * 7 + i * 1.7)) * 0.8;
      });
      if (z.kind === "hole") m.rotation.y += dt * 4;
    });
    Object.keys(this.zoneMeshes).forEach(function (k) {
      if (!alive[k]) { var zm = self.zoneMeshes[k]; self.scene.remove(zm); if (zm.userData.fx) zm.userData.fx.dispose(); delete self.zoneMeshes[k]; }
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
      if (m.userData.anim) m.userData.anim.update(dt);
      if (p.kind !== "arrow" && p.kind !== "bullet") m.rotation.z += dt * 10;
    });
    Object.keys(this.projMeshes).forEach(function (k) {
      if (!alive[k]) { self.scene.remove(self.projMeshes[k]); delete self.projMeshes[k]; }
    });

    if (this.mapAnim) this.mapAnim.update(dt);
    this.syncDuel(game);

    // 효과
    this.effects = this.effects.filter(function (fx) {
      fx.t += dt;
      var k = fx.t / fx.dur;
      if (k >= 1) { self.scene.remove(fx.mesh); if (fx.dispose) fx.dispose(); return false; }
      fx.update(k, dt);
      return true;
    });
  };

  // 보스전: 아레나 경계, 보스 공격 예고 원 (안쪽이 차오르면 피해)
  View.prototype.syncDuel = function (game) {
    var d = game.duel, self = this;
    this.duelGroup.visible = !!d;
    var keep = [];
    if (d) {
      this.arenaRing.position.x = d.arena.x; this.arenaRing.position.z = d.arena.y;
      this.arenaRing.scale.setScalar(d.arena.r);
      d.attacks.forEach(function (a) {
        var tm = null;
        self.teleMeshes.forEach(function (x) { if (x.a === a) tm = x; });
        if (!tm) {
          var g = new THREE.Group();
          var edge = new THREE.Mesh(self.fxRingGeo2 || (self.fxRingGeo2 = new THREE.RingGeometry(0.92, 1, 40).rotateX(-Math.PI / 2)),
            new THREE.MeshBasicMaterial({ color: 0xff1744, transparent: true, opacity: 0.9, depthWrite: false }));
          var fill = new THREE.Mesh(self.fxDiscGeo || (self.fxDiscGeo = new THREE.CircleGeometry(1, 32).rotateX(-Math.PI / 2)),
            new THREE.MeshBasicMaterial({ color: 0xff5252, transparent: true, opacity: 0.35, depthWrite: false }));
          edge.renderOrder = fill.renderOrder = 3;
          g.add(fill, edge);
          g.position.set(a.x, 0.05, a.y);
          g.scale.setScalar(a.r);
          tm = { a: a, mesh: g, fill: fill };
          self.duelGroup.add(g);
          self.teleMeshes.push(tm);
        }
        var k = Math.min(1, (d.t - a.start) / Math.max(0.01, a.at - a.start));
        tm.fill.scale.setScalar(Math.max(0.02, k));
        keep.push(tm);
      });
    }
    this.teleMeshes.forEach(function (x) { if (keep.indexOf(x) < 0) self.duelGroup.remove(x.mesh); });
    this.teleMeshes = keep;

    // 카메라와 고양이 사이를 가리는 나무·건물·타워는 잠깐 숨김
    var cam = this.camera.position, on = !!d && this.camBlend > 0.3;
    var cx = on ? game.cat.x : 0, cz = on ? game.cat.y : 0;
    function hideIfBlocking(o) {
      if (!on) { if (o.userData.duelHidden) { o.visible = true; o.userData.duelHidden = false; } return; }
      var p = o.position, vx = cx - cam.x, vz = cz - cam.z, l2 = vx * vx + vz * vz || 1;
      var k = Math.max(0, Math.min(1, ((p.x - cam.x) * vx + (p.z - cam.z) * vz) / l2));
      var qx = cam.x + vx * k - p.x, qz = cam.z + vz * k - p.z;
      var block = Math.hypot(qx, qz) < 0.65 && k < 0.97;
      if (block !== !!o.userData.duelHidden) { o.userData.duelHidden = block; o.visible = !block; }
    }
    var mapRoot = this.mapAnim && this.mapAnim.root;
    this.boardGroup.children.forEach(function (o) { if (o.isGroup && o !== mapRoot) hideIfBlocking(o); });
    Object.keys(this.towerMeshes).forEach(function (k) { hideIfBlocking(self.towerMeshes[k]); });
  };

  View.prototype.clearUnits = function () {
    var self = this;
    [this.towerMeshes, this.unitMeshes, this.enemyMeshes, this.projMeshes, this.zoneMeshes].forEach(function (map) {
      Object.keys(map).forEach(function (k) { self.scene.remove(map[k]); delete map[k]; });
    });
    this.effects.forEach(function (fx) { self.scene.remove(fx.mesh); if (fx.dispose) fx.dispose(); });
    this.effects = [];
    this.teleMeshes.forEach(function (t) { self.duelGroup.remove(t.mesh); });
    this.teleMeshes = [];
  };

  View.prototype.render = function () { this.renderer.render(this.scene, this.camera); };

  root.TDView = View;
})(typeof self !== "undefined" ? self : this);
