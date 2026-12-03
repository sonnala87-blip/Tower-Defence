// 샘플 3D 모델(GLB) 만들기: 블렌더 모델이 오기 전, 불러오기·동작·외곽선이 제대로 되는지 시험하는 용도
// 실행: node tools/make-samples.js  (Playwright 필요)
// 결과: assets/models/sample/cat_sample.glb (영웅 고양이 샘플, 동작 6개)
//       tests/fixtures/skinned_test.glb (뼈대 애니메이션 시험용)
var fs = require("fs"), path = require("path");
var { chromium } = require("playwright");
var ROOT = path.join(__dirname, "..");

function builder() {
  var T = window.THREE;
  function mat(c) { return new T.MeshStandardMaterial({ color: c, roughness: 0.8 }); }
  function mesh(name, geo, c, x, y, z) { var m = new T.Mesh(geo, mat(c)); m.name = name; m.position.set(x || 0, y || 0, z || 0); return m; }
  function q(x, y, z) { return new T.Quaternion().setFromEuler(new T.Euler(x, y, z)).toArray(); }
  function qt(node, times, eulers) {
    var v = []; eulers.forEach(function (e) { v = v.concat(q(e[0], e[1], e[2])); });
    return new T.QuaternionKeyframeTrack(node + ".quaternion", times, v);
  }
  function pt(node, times, vals) { return new T.VectorKeyframeTrack(node + ".position", times, [].concat.apply([], vals)); }

  // ---- 영웅 고양이 (정면 +Z, 발바닥 = 원점, 키 약 0.75) ----
  var fur = 0xffa726, root = new T.Group(); root.name = "cat";
  var body = new T.Group(); body.name = "body"; body.position.y = 0.0; root.add(body);
  var torso = mesh("torso", new T.SphereGeometry(0.2, 16, 12), fur, 0, 0.26, 0); torso.scale.set(1, 0.85, 1.2); body.add(torso);
  var head = new T.Group(); head.name = "headbone"; head.position.set(0, 0.48, 0.12); body.add(head);
  head.add(mesh("headball", new T.SphereGeometry(0.18, 16, 12), fur));
  head.add(mesh("earL", new T.ConeGeometry(0.06, 0.13, 4), fur, -0.09, 0.16, -0.01));
  head.add(mesh("earR", new T.ConeGeometry(0.06, 0.13, 4), fur, 0.09, 0.16, -0.01));
  head.add(mesh("eyeL", new T.SphereGeometry(0.03, 8, 6), 0x1b1b1b, -0.06, 0.03, 0.16));
  head.add(mesh("eyeR", new T.SphereGeometry(0.03, 8, 6), 0x1b1b1b, 0.06, 0.03, 0.16));
  head.add(mesh("crown", new T.CylinderGeometry(0.07, 0.08, 0.06, 5), 0xffd600, 0, 0.19, 0));
  var cape = mesh("cape", new T.BoxGeometry(0.32, 0.28, 0.03), 0xc62828, 0, 0.3, -0.2); cape.rotation.x = 0.25; body.add(cape);
  var tail = mesh("tail", new T.CylinderGeometry(0.03, 0.04, 0.34, 6), fur, 0, 0.38, -0.27); tail.rotation.x = -0.6; body.add(tail);
  var arm = new T.Group(); arm.name = "arm"; arm.position.set(0.2, 0.3, 0.05); body.add(arm);
  arm.add(mesh("sword", new T.BoxGeometry(0.04, 0.04, 0.38), 0xeceff1, 0, 0, 0.18));
  [["legFL", -0.1, 0.1], ["legFR", 0.1, 0.1], ["legBL", -0.1, -0.1], ["legBR", 0.1, -0.1]].forEach(function (l) {
    var g = new T.Group(); g.name = l[0]; g.position.set(l[1], 0.13, l[2]); body.add(g);
    g.add(mesh(l[0] + "_m", new T.CylinderGeometry(0.04, 0.045, 0.13, 6), fur, 0, -0.065, 0));
  });

  var clips = [
    new T.AnimationClip("Idle", 1.2, [pt("body", [0, 0.6, 1.2], [[0, 0, 0], [0, 0.02, 0], [0, 0, 0]]),
      qt("tail", [0, 0.6, 1.2], [[-0.6, 0, -0.2], [-0.6, 0, 0.2], [-0.6, 0, -0.2]])]),
    new T.AnimationClip("Armature|Walk", 0.5, [
      qt("legFL", [0, 0.25, 0.5], [[0.6, 0, 0], [-0.6, 0, 0], [0.6, 0, 0]]), qt("legBR", [0, 0.25, 0.5], [[0.6, 0, 0], [-0.6, 0, 0], [0.6, 0, 0]]),
      qt("legFR", [0, 0.25, 0.5], [[-0.6, 0, 0], [0.6, 0, 0], [-0.6, 0, 0]]), qt("legBL", [0, 0.25, 0.5], [[-0.6, 0, 0], [0.6, 0, 0], [-0.6, 0, 0]]),
      pt("body", [0, 0.125, 0.25, 0.375, 0.5], [[0, 0, 0], [0, 0.04, 0], [0, 0, 0], [0, 0.04, 0], [0, 0, 0]])]),
    new T.AnimationClip("Attack", 0.45, [qt("arm", [0, 0.12, 0.25, 0.45], [[0, 0, 0], [-1.4, 0, 0], [0.9, 0, 0], [0, 0, 0]])]),
    new T.AnimationClip("Hit", 0.3, [qt("body", [0, 0.1, 0.3], [[0, 0, 0], [-0.35, 0, 0], [0, 0, 0]])]),
    new T.AnimationClip("Die", 0.8, [qt("body", [0, 0.8], [[0, 0, 0], [0, 0, 1.5]]), pt("body", [0, 0.8], [[0, 0, 0], [0.15, 0.05, 0]])]),
    new T.AnimationClip("Skill", 0.5, [qt("body", [0, 0.17, 0.34, 0.5], [[0, 0, 0], [0, 2.1, 0], [0, 4.2, 0], [0, 6.283, 0]]),
      qt("arm", [0, 0.5], [[0, -1.57, 0], [0, -1.57, 0]])])
  ];

  // ---- 뼈대(스킨) 시험용: 기둥 하나를 뼈 2개로 구부림 ----
  var geo = new T.CylinderGeometry(0.15, 0.15, 1, 8, 8);
  geo.translate(0, 0.5, 0);
  var pos = geo.attributes.position, idx = [], wts = [];
  for (var i = 0; i < pos.count; i++) { var yy = pos.getY(i); var w = Math.min(1, Math.max(0, (yy - 0.3) / 0.4)); idx.push(0, 1, 0, 0); wts.push(1 - w, w, 0, 0); }
  geo.setAttribute("skinIndex", new T.Uint16BufferAttribute(idx, 4));
  geo.setAttribute("skinWeight", new T.Float32BufferAttribute(wts, 4));
  var b0 = new T.Bone(); b0.name = "root_bone";
  var b1 = new T.Bone(); b1.name = "tip_bone"; b1.position.y = 0.5; b0.add(b1);
  var sk = new T.SkinnedMesh(geo, mat(0x6d1b1b)); sk.name = "pillar";
  var arm2 = new T.Group(); arm2.name = "Armature"; arm2.add(b0); arm2.add(sk);
  sk.bind(new T.Skeleton([b0, b1]));
  var skClips = [new T.AnimationClip("Armature|Idle", 1, [qt("tip_bone", [0, 0.5, 1], [[0, 0, 0.8], [0, 0, -0.8], [0, 0, 0.8]])])];

  var ex = new window.THREE_EXPORTER.GLTFExporter();
  function exp(obj, anims) {
    return new Promise(function (res, rej) {
      ex.parse(obj, function (buf) {
        var u = new Uint8Array(buf), s = "";
        for (var i = 0; i < u.length; i += 0x8000) s += String.fromCharCode.apply(null, u.subarray(i, i + 0x8000));
        res(btoa(s));
      }, rej, { binary: true, animations: anims });
    });
  }
  return Promise.all([exp(root, clips), exp(arm2, skClips)]);
}

(async function () {
  var browser = await chromium.launch();
  var page = await browser.newPage();
  await page.setContent("<html><body></body></html>");
  await page.addScriptTag({ path: path.join(ROOT, "vendor/three.min.js") });
  await page.addScriptTag({ path: path.join(ROOT, "tools/vendor/three-exporter.min.js") });
  var out = await page.evaluate(builder);
  fs.writeFileSync(path.join(ROOT, "assets/models/sample/cat_sample.glb"), Buffer.from(out[0], "base64"));
  fs.writeFileSync(path.join(ROOT, "tests/fixtures/skinned_test.glb"), Buffer.from(out[1], "base64"));
  console.log("cat_sample.glb", Buffer.from(out[0], "base64").length, "bytes / skinned_test.glb", Buffer.from(out[1], "base64").length, "bytes");
  await browser.close();
})().catch(function (e) { console.error(e); process.exit(1); });
