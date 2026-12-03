// 에셋 불러오기: 블렌더에서 내보낸 GLB 모델, 스프라이트 시트 이펙트, 맵 배경
// - assets/manifest.js 에 file 이 적힌 것만 불러오고, 실패하거나 없으면 view.js 의 도형 모델로 대체한다.
// - 모델 재질은 세계관 그림체(셀 셰이딩 + 진갈색 외곽선)로 자동 변환할 수 있다 (manifest.style).
(function (root) {
  "use strict";
  var THREE = root.THREE;

  function normName(s) {
    s = String(s || "").toLowerCase();
    var i = s.lastIndexOf("|");
    return (i >= 0 ? s.slice(i + 1) : s).replace(/[\s_\-.]/g, "");
  }

  function Assets(manifest) {
    this.m = manifest || { basePath: "", models: {}, effects: {}, maps: {}, icons: {}, style: {} };
    this.style = this.m.style || {};
    this.models = {};     // id -> { scene, clips, opt }
    this.textures = {};   // id -> THREE.Texture
    this.mapModels = {};  // mapId -> { scene, clips }
    this.loaded = [];
    this.errors = [];
    this.toonCache = {};
    var steps = this.style.toonSteps || [0.45, 0.75, 1.0];
    var data = new Uint8Array(steps.map(function (v) { return Math.round(v * 255); }));
    this.gradient = new THREE.DataTexture(data, steps.length, 1, THREE.RedFormat);
    this.gradient.minFilter = this.gradient.magFilter = THREE.NearestFilter;
    this.gradient.generateMipmaps = false;
    this.gradient.needsUpdate = true;
  }

  Assets.prototype.url = function (f) {
    return /^(data:|blob:|https?:|\/)/.test(f) ? f : (this.m.basePath || "") + f;
  };

  // 목록의 파일을 모두 불러온다. 실패해도 멈추지 않고 errors 에 적는다.
  Assets.prototype.load = function (onProgress) {
    var self = this, jobs = [], done = 0, total = 0;
    var addons = root.THREE_ADDONS;
    var gltf = addons ? new addons.GLTFLoader() : null;
    var tl = new THREE.TextureLoader();
    function tick() { done++; if (onProgress) onProgress(done, total); }
    function loadGltf(key, file, cb) {
      if (!gltf) { self.errors.push(key + ": GLTFLoader 없음"); return; }
      // 파일 더블클릭(file://)으로 열면 브라우저가 GLB 읽기를 막는다 → 시도하지 않고 도형 모델 사용
      if (root.location && root.location.protocol === "file:" && !/^data:/.test(file)) { self.errors.push(key + ": file:// 에서는 GLB 를 읽을 수 없음"); return; }
      total++;
      jobs.push(new Promise(function (res) {
        gltf.load(self.url(file), function (g) { cb(g); self.loaded.push(key); tick(); res(); },
          undefined, function (err) { self.errors.push(key + ": " + (err && err.message || err)); tick(); res(); });
      }));
    }
    function loadTex(key, file, cb) {
      total++;
      jobs.push(new Promise(function (res) {
        tl.load(self.url(file), function (t) { t.encoding = THREE.sRGBEncoding; cb(t); self.loaded.push(key); tick(); res(); },
          undefined, function () { self.errors.push(key + ": 불러오기 실패 (" + file + ")"); tick(); res(); });
      }));
    }
    var models = this.m.models || {};
    Object.keys(models).forEach(function (id) {
      var opt = models[id];
      if (!opt || !opt.file) return;
      loadGltf(id, opt.file, function (g) { self.models[id] = { scene: g.scene, clips: g.animations || [], opt: opt }; });
    });
    var fx = this.m.effects || {};
    Object.keys(fx).forEach(function (id) {
      var opt = fx[id];
      if (!opt || !opt.file) return;
      loadTex(id, opt.file, function (t) { self.textures[id] = t; });
    });
    var maps = this.m.maps || {};
    Object.keys(maps).forEach(function (mid) {
      var mp = maps[mid] || {};
      if (mp.ground) loadTex("map." + mid + ".ground", mp.ground, function (t) { t.anisotropy = 4; self.textures["map." + mid + ".ground"] = t; });
      if (mp.backdrop) loadTex("map." + mid + ".backdrop", mp.backdrop, function (t) { self.textures["map." + mid + ".backdrop"] = t; });
      if (mp.model) loadGltf("map." + mid + ".model", mp.model, function (g) { self.mapModels[mid] = { scene: g.scene, clips: g.animations || [], opt: mp }; });
    });
    return Promise.all(jobs).then(function () { return self; });
  };

  Assets.prototype.has = function (id) { return !!this.models[id]; };
  Assets.prototype.resolve = function (ids) {
    for (var i = 0; i < ids.length; i++) if (ids[i] && this.models[ids[i]]) return ids[i];
    return null;
  };
  Assets.prototype.hasFx = function (id) { return !!this.textures[id]; };
  Assets.prototype.icon = function (id) {
    var f = this.m.icons && this.m.icons[id];
    return f ? this.url(f) : null;
  };
  Assets.prototype.mapTexture = function (mapId, kind) { return this.textures["map." + mapId + "." + kind] || null; };

  // ---------- 그림체 변환 ----------
  Assets.prototype.toonMaterial = function (src) {
    var key = src.uuid;
    if (this.toonCache[key]) return this.toonCache[key];
    var m = new THREE.MeshToonMaterial({
      color: src.color ? src.color.clone() : new THREE.Color(0xffffff),
      map: src.map || null,
      gradientMap: this.gradient,
      transparent: !!src.transparent,
      opacity: src.opacity !== undefined ? src.opacity : 1,
      alphaTest: src.alphaTest || 0,
      side: src.side,
      vertexColors: !!src.vertexColors
    });
    if (src.emissive && src.emissiveMap) { m.emissive = src.emissive.clone(); m.emissiveMap = src.emissiveMap; }
    m.name = src.name;
    this.toonCache[key] = m;
    return m;
  };

  // 외곽선: 법선 방향으로 부풀린 뒷면 (뼈대 애니메이션에도 따라 움직임)
  Assets.prototype.outlineMaterial = function (width) {
    var key = "outline:" + width;
    if (this.toonCache[key]) return this.toonCache[key];
    var m = new THREE.MeshBasicMaterial({ color: new THREE.Color(this.style.outlineColor || "#3e2723"), side: THREE.BackSide });
    m.onBeforeCompile = function (shader) {
      shader.uniforms.uOutline = { value: width };
      shader.vertexShader = "uniform float uOutline;\n" + shader.vertexShader.replace(
        "#include <begin_vertex>", "#include <begin_vertex>\ntransformed += normalize(normal) * uOutline;");
    };
    m.customProgramCacheKey = function () { return key; };
    this.toonCache[key] = m;
    return m;
  };

  function findClip(clips, name, alias) {
    var want = normName(alias || name), best = null;
    clips.forEach(function (c) {
      var n = normName(c.name);
      if (n === want) best = best || c;
    });
    if (!best) clips.forEach(function (c) { if (!best && normName(c.name).indexOf(want) >= 0) best = c; });
    return best;
  }

  // ---------- 모델 인스턴스 ----------
  // opts.uniqueMaterials: 색 변화(빙결 등)를 개별로 주기 위해 재질을 복제
  Assets.prototype.instance = function (id, opts) {
    var entry = this.models[id];
    if (!entry) return null;
    return this.makeInstance(entry, opts || {});
  };

  Assets.prototype.mapInstance = function (mapId) {
    var entry = this.mapModels[mapId];
    return entry ? this.makeInstance({ scene: entry.scene, clips: entry.clips, opt: {} }, {}) : null;
  };

  Assets.prototype.makeInstance = function (entry, opts) {
    var self = this, opt = entry.opt || {}, style = this.style;
    var su = root.THREE_ADDONS && root.THREE_ADDONS.SkeletonUtils;
    var obj = su ? su.clone(entry.scene) : entry.scene.clone(true);
    var wrap = new THREE.Group();
    wrap.add(obj);
    var scale = opt.scale || 1;
    obj.scale.multiplyScalar(scale);
    obj.position.y += opt.y || 0;
    obj.rotation.y += (opt.rotY || 0) * Math.PI / 180;

    var meshes = [];
    obj.traverse(function (o) { if (o.isMesh) meshes.push(o); });
    var mats = [];
    meshes.forEach(function (mesh) {
      var toon = opt.toon !== undefined ? opt.toon : style.toon;
      var conv = function (mm) {
        var r = toon ? self.toonMaterial(mm) : mm;
        if (opts.uniqueMaterials) { r = r.clone(); mats.push(r); }
        return r;
      };
      mesh.material = Array.isArray(mesh.material) ? mesh.material.map(conv) : conv(mesh.material);
      mesh.frustumCulled = !mesh.isSkinnedMesh;
      var outline = opt.outline !== undefined ? opt.outline : style.outline;
      if (outline && mesh.geometry.attributes.normal) {
        var w = (opt.outlineWidth || style.outlineWidth || 0.018) / scale;
        var om = self.outlineMaterial(Math.round(w * 10000) / 10000);
        var o;
        if (mesh.isSkinnedMesh) { o = new THREE.SkinnedMesh(mesh.geometry, om); o.bind(mesh.skeleton, mesh.bindMatrix); }
        else o = new THREE.Mesh(mesh.geometry, om);
        o.frustumCulled = false;
        o.userData.isOutline = true;
        mesh.add(o);
      }
    });

    var box = new THREE.Box3().setFromObject(wrap);
    var inst = {
      root: wrap, object: obj, height: isFinite(box.max.y) ? box.max.y : 1,
      radius: isFinite(box.max.x) ? Math.max(box.max.x - box.min.x, box.max.z - box.min.z) / 2 : 0.3,
      mixer: null, actions: {}, base: null, current: null, materials: mats
    };
    // 조준용 회전 부품: 이름에 head / turret 이 들어간 노드
    obj.traverse(function (o) { if (!inst.turret && /head|turret|포탑/i.test(o.name) && !o.isMesh) inst.turret = o; });
    if (!inst.turret) obj.traverse(function (o) { if (!inst.turret && /head|turret|포탑/i.test(o.name)) inst.turret = o; });

    if (entry.clips && entry.clips.length) {
      inst.mixer = new THREE.AnimationMixer(obj);
      var aliases = opt.anims || {};
      ["idle", "walk", "attack", "hit", "die", "skill"].forEach(function (n) {
        var c = findClip(entry.clips, n, aliases[n]);
        if (c) inst.actions[n] = inst.mixer.clipAction(c);
      });
      inst.mixer.addEventListener("finished", function (e) {
        if (e.action === inst.actions.die) return;
        if (inst.base && e.action !== inst.actions[inst.base]) inst.play(inst.base);
      });
    }

    inst.hasAnim = function (n) { return !!inst.actions[n]; };
    inst.duration = function (n) { return inst.actions[n] ? inst.actions[n].getClip().duration : 0; };
    // 반복 동작 (idle / walk)
    inst.setState = function (n) {
      if (!inst.actions[n]) n = inst.actions.idle ? "idle" : null;
      if (!n || inst.base === n) return;
      inst.base = n;
      if (inst.current && inst.current !== inst.actions.idle && inst.current !== inst.actions.walk && inst.current.isRunning()) return;
      inst.play(n);
    };
    // 한 번 재생 (attack / hit / skill / die) 뒤 반복 동작으로 복귀
    inst.trigger = function (n) {
      if (!inst.actions[n]) return false;
      inst.play(n, true);
      return true;
    };
    inst.play = function (n, once) {
      var a = inst.actions[n];
      if (!a) return;
      a.reset();
      a.setLoop(once ? THREE.LoopOnce : THREE.LoopRepeat, Infinity);
      a.clampWhenFinished = !!once;
      a.enabled = true;
      if (inst.current && inst.current !== a) a.crossFadeFrom(inst.current, 0.12, false);
      a.play();
      inst.current = a;
    };
    inst.update = function (dt) { if (inst.mixer) inst.mixer.update(dt); };
    inst.setTint = function (hex, amount) {
      inst.materials.forEach(function (m) {
        if (!m.emissive) return;
        if (hex === null) m.emissive.setHex(0x000000);
        else m.emissive.setHex(hex).multiplyScalar(amount || 0.45);
      });
    };
    if (inst.actions.idle) inst.setState("idle");
    return inst;
  };

  // ---------- 스프라이트 시트 이펙트 ----------
  Assets.prototype.makeFx = function (id) {
    var tex = this.textures[id];
    if (!tex) return null;
    var opt = this.m.effects[id];
    var t = tex.clone();
    t.needsUpdate = true;
    t.repeat.set(1 / opt.cols, 1 / opt.rows);
    var mat = new THREE.MeshBasicMaterial({
      map: t, transparent: true, depthWrite: false, side: THREE.DoubleSide,
      blending: opt.blend === "add" ? THREE.AdditiveBlending : THREE.NormalBlending
    });
    var obj;
    if (opt.ground) {
      obj = new THREE.Mesh(new THREE.PlaneGeometry(1, 1).rotateX(-Math.PI / 2), mat);
    } else {
      var sm = new THREE.SpriteMaterial({ map: t, transparent: true, depthWrite: false, blending: mat.blending });
      obj = new THREE.Sprite(sm);
    }
    obj.scale.set(opt.size, opt.ground ? 1 : opt.size, opt.size);
    if (opt.ground) obj.scale.set(opt.size, 1, opt.size);
    obj.renderOrder = 5;
    var frames = opt.frames || opt.cols * opt.rows;
    var duration = frames / (opt.fps || 24);
    function setFrame(f) {
      var c = f % opt.cols, r = Math.floor(f / opt.cols);
      t.offset.set(c / opt.cols, 1 - (r + 1) / opt.rows);
    }
    setFrame(0);
    return {
      object: obj, duration: duration, loop: !!opt.loop, ground: !!opt.ground, size: opt.size,
      update: function (time) {
        var f = Math.floor(time * (opt.fps || 24));
        setFrame(opt.loop ? f % frames : Math.min(frames - 1, f));
      },
      dispose: function () { t.dispose(); mat.dispose(); if (obj.material !== mat) obj.material.dispose(); }
    };
  };

  root.TDAssets = Assets;
})(typeof self !== "undefined" ? self : this);
