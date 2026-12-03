// 브라우저 자동 테스트 (Playwright): 에셋 불러오기, 보스전 전환·조작, 화면 저장
// 실행: node tests/e2e.js [스크린샷 폴더]
// GLB 는 file:// 에서 못 불러오므로 테스트용 웹 서버를 잠깐 띄운다.
var http = require("http"), fs = require("fs"), path = require("path");
var { chromium } = require("playwright");
var ROOT = path.join(__dirname, "..");
var OUT = process.argv[2] || path.join(ROOT, "tests", "shots");
fs.mkdirSync(OUT, { recursive: true });
var TYPES = { ".html": "text/html", ".js": "text/javascript", ".css": "text/css", ".glb": "model/gltf-binary", ".png": "image/png", ".jpg": "image/jpeg" };

var pass = 0, fail = 0;
function check(name, ok, info) {
  if (ok) pass++; else fail++;
  console.log((ok ? "  ✓ " : "  ✗ ") + name + (info !== undefined ? "  " + JSON.stringify(info) : ""));
}

var server = http.createServer(function (req, res) {
  var f = path.join(ROOT, decodeURIComponent(req.url.split("?")[0]));
  if (f.endsWith("/")) f += "index.html";
  fs.readFile(f, function (err, buf) {
    if (err) { res.writeHead(404); res.end(); return; }
    res.writeHead(200, { "Content-Type": TYPES[path.extname(f)] || "application/octet-stream" });
    res.end(buf);
  });
});

(async function () {
  await new Promise(function (r) { server.listen(0, r); });
  var base = "http://127.0.0.1:" + server.address().port + "/";
  var browser = await chromium.launch({ args: ["--use-gl=angle", "--use-angle=swiftshader", "--enable-unsafe-swiftshader"] });
  var errors = [];
  async function open(viewport, opts) {
    var ctx = await browser.newContext(Object.assign({ viewport: viewport }, opts || {}));
    var page = await ctx.newPage();
    page.on("console", function (m) { if (m.type() === "error") errors.push(m.text()); });
    page.on("pageerror", function (e) { errors.push(String(e)); });
    // 뼈대(스킨) 애니메이션 시험: 보스 자리에 시험용 GLB 를 끼워 넣는다
    await page.route("**/assets/manifest.js", async function (route) {
      var body = fs.readFileSync(path.join(ROOT, "assets/manifest.js"), "utf8")
        .replace('"enemy.boss": { file: null }', '"enemy.boss": { file: "../tests/fixtures/skinned_test.glb", scale: 1.2 }');
      await route.fulfill({ body: body, contentType: "text/javascript" });
    });
    await page.goto(base + "index.html");
    await page.waitForFunction(function () { return window.__td && window.__td.assetsReady; }, null, { timeout: 20000 });
    return page;
  }

  console.log("[PC 1280×720]");
  var page = await open({ width: 1280, height: 720 });
  var info = await page.evaluate(function () { var a = __td.assets; return { loaded: a.loaded, errors: a.errors }; });
  check("샘플 고양이 GLB 불러옴", info.loaded.indexOf("unit.cat") >= 0, info);
  check("스킨 시험 GLB 불러옴", info.loaded.indexOf("enemy.boss") >= 0);
  check("불러오기 오류 없음", info.errors.length === 0, info.errors);
  await page.click("#ovMaps button >> nth=0");
  await page.waitForTimeout(400);
  var cat = await page.evaluate(function () {
    var m = __td.view.unitMeshes[__td.game.cat.uid], an = m && m.userData.anim;
    var outlines = 0; if (m) m.traverse(function (o) { if (o.userData.isOutline) outlines++; });
    return { asset: !!an, id: an && an.id, anims: an ? Object.keys(an.actions) : [], outlines: outlines, height: an && +an.height.toFixed(2) };
  });
  check("고양이가 GLB 모델로 표시", cat.asset && cat.id === "unit.cat", cat);
  check("동작 6개 연결 (Armature|Walk 이름도 인식)", cat.anims.length === 6 && cat.anims.indexOf("walk") >= 0, cat.anims);
  check("외곽선 붙음", cat.outlines > 5, cat.outlines);
  await page.screenshot({ path: OUT + "/e01_plan.png" });

  // 고양이 이동 → 걷기 동작
  await page.evaluate(function () { __td.game.moveCat(7.5, 4.5); });
  await page.waitForTimeout(250);
  var walking = await page.evaluate(function () { var an = __td.view.unitMeshes[__td.game.cat.uid].userData.anim; return an.base; });
  check("이동 중 걷기 동작", walking === "walk", walking);
  await page.waitForTimeout(3500);

  // 보스 소환 → 보스전
  await page.evaluate(function () { __td.game.gold += 5000; var g = __td.game; var t = g.build("magic", 8, 4) || g.build("magic", 8, 5); if (t) { g.upgrade(t.uid); g.upgrade(t.uid); g.specialize(t.uid, "fire"); t.abilityCd = 999; } });
  await page.click("#btnDebug");
  await page.click('[data-dbg="boss"]');
  await page.click("#btnDebug");
  await page.waitForFunction(function () { return !!__td.game.duel; }, null, { timeout: 15000 });
  var d0 = await page.evaluate(function () { return { slow: __td.game.duel.slow, skinned: (function () { var s = false; __td.view.enemyMeshes[__td.game.duel.boss.uid].traverse(function (o) { if (o.isSkinnedMesh) s = true; }); return s; })() }; });
  check("보스와 마주치면 보스전 시작", true, d0);
  check("보스 모델이 뼈대(스킨) 모델", d0.skinned);
  await page.evaluate(function () { __td.game.towers.forEach(function (t) { t.abilityCd = 0; }); });
  // 보스 등장 연출: 보스 얼굴 클로즈업
  await page.waitForFunction(function () { var d = __td.game.duel; return d && d.intro < d.introTotal * 0.3; }, null, { timeout: 8000 });
  var close = await page.evaluate(function () {
    var v = __td.view, b = __td.game.duel.boss, c = v.camera.position;
    return { dist: +Math.hypot(c.x - b.x, c.z - b.y).toFixed(2), fov: Math.round(v.camera.fov), intro: document.getElementById("duelIntro").classList.contains("show"), timeFrozen: __td.game.duel.t === 0 };
  });
  check("등장 연출: 보스 얼굴 클로즈업 (가까이·좁은 화각)", close.dist < 1.7 && close.fov < 40 && close.intro && close.timeFrozen, close);
  await page.screenshot({ path: OUT + "/e02a_intro_closeup.png" });
  await page.waitForFunction(function () { return __td.game.duel && __td.game.duel.intro === 0; }, null, { timeout: 8000 });
  await page.waitForTimeout(1300);
  var cam = await page.evaluate(function () { var v = __td.view; return { blend: v.camBlend, fov: Math.round(v.camera.fov), camY: +v.camera.position.y.toFixed(2) }; });
  check("카메라가 어깨 너머 시점으로 전환", cam.blend === 1 && cam.fov > 50 && cam.camY < 2.5, cam);
  var ui = await page.evaluate(function () { return { top: !document.getElementById("duelTop").classList.contains("hidden"), roster: getComputedStyle(document.getElementById("roster")).display, skills: document.querySelectorAll(".dskill").length, attack: document.querySelectorAll(".dattack").length, opts: document.querySelectorAll("#dOpts button").length, towers: document.querySelectorAll(".dtower").length }; });
  check("보스전 화면(체력바·평타·스킬 4개·자동 설정·타워 능력)", ui.top && ui.roster === "none" && ui.skills === 4 && ui.attack === 1 && ui.opts === 2 && ui.towers >= 1, ui);
  await page.screenshot({ path: OUT + "/e02_duel.png" });

  // 키보드 이동 (카메라 기준 오른쪽 = 보스 주위를 돎)
  var p0 = await page.evaluate(function () { return { x: __td.game.cat.x, y: __td.game.cat.y }; });
  await page.keyboard.down("d"); await page.waitForTimeout(600); await page.keyboard.up("d");
  var p1 = await page.evaluate(function () { return { x: __td.game.cat.x, y: __td.game.cat.y }; });
  check("WASD 로 고양이 직접 이동", Math.hypot(p1.x - p0.x, p1.y - p0.y) > 0.3, [p0, p1]);
  var hpBefore = await page.evaluate(function () { return __td.game.duel.boss.hp; });
  await page.keyboard.press("q");
  await page.keyboard.press("1");
  await page.waitForTimeout(200);
  var after = await page.evaluate(function () { var g = __td.game; return { hp: g.duel && g.duel.boss.hp, spin: g.duelSkillState("spin").ready, towerSkills: g.duel && g.duel.stats.towerSkills }; });
  check("Q 회전 베기로 보스 피해", after.hp < hpBefore && after.spin === false, { before: Math.round(hpBefore), after: Math.round(after.hp) });
  check("1 키로 주변 타워 능력 발동", after.towerSkills === 1, after);
  await page.screenshot({ path: OUT + "/e03_duel_skill.png" });

  // 평타: F 키 연타
  var hb = await page.evaluate(function () { return __td.game.duel.boss.hp; });
  var combos = [];
  for (var n = 0; n < 3; n++) {
    await page.waitForFunction(function () { return __td.game.duelAttackState().ready; });
    await page.keyboard.press("f");
    combos.push(await page.evaluate(function () { return __td.game.duel.combo; }));
  }
  var ha = await page.evaluate(function () { return __td.game.duel.boss.hp; });
  check("F 평타 연타 → 1·2·3타 연속기", combos.join() === "0,1,2" && ha < hb, { combos: combos, dmg: Math.round(hb - ha) });
  await page.waitForTimeout(150);
  await page.screenshot({ path: OUT + "/e03b_combo.png" });
  // 자동 설정 버튼
  await page.click('#dOpts [data-opt="autoHero"]');
  var opt = await page.evaluate(function () { return { on: __td.game.duelOpts.autoHero, saved: localStorage.getItem("td.duelOpts") }; });
  check("고양이 자동 평타 켜기 (설정 기억)", opt.on && /"autoHero":true/.test(opt.saved), opt);
  await page.click('#dOpts [data-opt="autoHero"]');

  // 조이스틱 (마우스 끌기)
  var q0 = await page.evaluate(function () { return { x: __td.game.cat.x, y: __td.game.cat.y }; });
  await page.mouse.move(300, 500); await page.mouse.down(); await page.mouse.move(300, 560, { steps: 4 });
  await page.waitForTimeout(150);
  await page.screenshot({ path: OUT + "/e04_joystick.png" });
  await page.waitForTimeout(350);
  await page.mouse.up();
  var q1 = await page.evaluate(function () { return { x: __td.game.cat.x, y: __td.game.cat.y }; });
  check("가상 조이스틱으로 이동", Math.hypot(q1.x - q0.x, q1.y - q0.y) > 0.3, [q0, q1]);

  // 끝 → 원래 시점
  await page.evaluate(function () { var g = __td.game; g.duel.t = g.duel.duration; });
  await page.waitForFunction(function () { return !__td.game.duel && __td.view.camBlend === 0; }, null, { timeout: 5000 });
  var back = await page.evaluate(function () { return { fov: __td.view.camera.fov, roster: getComputedStyle(document.getElementById("roster")).display }; });
  check("시간이 끝나면 원래 시점으로 복귀", back.fov === 30 && back.roster !== "none", back);
  await page.screenshot({ path: OUT + "/e05_back.png" });

  console.log("[함정 · 지원 타워]");
  var tp = await open({ width: 1280, height: 720 });
  await tp.click("#ovMaps button >> nth=0");
  await tp.waitForTimeout(300);
  // 5 키로 함정 타워를 고른 뒤 칸 클릭으로 건설
  await tp.keyboard.press("5");
  var armedOk = await tp.evaluate(function () { return document.querySelectorAll(".hero-card.armed .tw-trap").length === 1; });
  check("5 키로 함정 타워 선택", armedOk);
  var built = await tp.evaluate(function () {
    var g = __td.game; g.gold += 9999;
    var tr = g.build("trap", 4, 3); g.upgrade(tr.uid); g.upgrade(tr.uid); g.specialize(tr.uid, "spike");
    var tr2 = g.build("trap", 6, 5); g.upgrade(tr2.uid); g.upgrade(tr2.uid); g.specialize(tr2.uid, "cheese");
    var sp = g.build("support", 5, 3); g.upgrade(sp.uid); g.upgrade(sp.uid); g.specialize(sp.uid, "cheer");
    var ar = g.build("arrow", 4, 4);
    var st = g.build("support", 8, 3);
    g.startWave();
    return { trap: tr.uid, support: sp.uid, arrow: ar.uid };
  });
  await tp.waitForTimeout(2500);
  var tv = await tp.evaluate(function (u) {
    var g = __td.game, v = __td.view, m = v.towerMeshes[u.trap], t = g.towerByUid(u.trap);
    return { traps: t.traps.length, shown: m && m.userData.trapGroup ? m.userData.trapGroup.children.length : 0, halo: !!(v.towerMeshes[u.support] && v.towerMeshes[u.support].userData.halo),
      buffed: g.towerStats(g.towerByUid(u.arrow)).interval < GAME_DATA.towers.arrow.levels[0].interval, cards: document.querySelectorAll(".hero-card").length };
  }, built);
  check("길 위에 덫 4개가 보임", tv.traps === 4 && tv.shown === 4, tv);
  check("지원 타워 모델(빛 고리) + 주변 타워 강화", tv.halo && tv.buffed, tv);
  check("타워 카드 6종 + 고양이", tv.cards === 7, tv.cards);
  await tp.evaluate(function (u) { __td.select && __td.select({ kind: "tower", uid: u.support }); }, built);
  await tp.screenshot({ path: OUT + "/e07_trap_support.png" });
  // 병영 고르고 땅을 눌러 집결지 옮기기
  var rb = await tp.evaluate(function () {
    var g = __td.game, b = g.build("barracks", 10, 3);
    __td.select({ kind: "tower", uid: b.uid });
    var s = __td.view.toScreen(11.5, 2.5, 0);
    return { uid: b.uid, n: b.units.length, sx: s.x, sy: s.y };
  });
  await tp.mouse.click(rb.sx, rb.sy);
  await tp.waitForTimeout(1500);
  var rr = await tp.evaluate(function (uid) {
    var b = __td.game.towerByUid(uid);
    return { rally: [+b.rally.x.toFixed(1), +b.rally.y.toFixed(1)], manual: !!b.rally.manual, panel: !document.getElementById("panel").classList.contains("hidden"), units: b.units.length };
  }, rb.uid);
  check("병영 고르고 땅을 누르면 집결지가 옮겨짐", rr.manual && Math.abs(rr.rally[0] - 11.5) < 0.5 && Math.abs(rr.rally[1] - 2.5) < 0.5 && rr.panel, rr);
  check("1단계 병영 병사 2명", rb.n === 2, rb.n);
  await tp.screenshot({ path: OUT + "/e09_rally.png" });
  await tp.context().close();

  console.log("[모바일 가로 844×390]");
  var mp = await open({ width: 844, height: 390 }, { hasTouch: true, isMobile: true, deviceScaleFactor: 2 });
  await mp.click("#ovMaps button >> nth=0");
  await mp.evaluate(function () { __td.game.debugSpawnBoss(); });
  await mp.waitForFunction(function () { return !!__td.game.duel && __td.game.duel.intro === 0 && __td.view.camBlend === 1; }, null, { timeout: 20000 });
  await mp.waitForTimeout(800);
  var fits = await mp.evaluate(function () {
    var bad = [];
    document.querySelectorAll("#duelBar button, #duelTop").forEach(function (el) {
      var r = el.getBoundingClientRect();
      if (r.left < 0 || r.right > innerWidth + 1 || r.top < 0 || r.bottom > innerHeight + 1) bad.push(el.id || el.textContent.trim());
      if (el.scrollWidth > el.clientWidth + 2) bad.push("넘침: " + el.textContent.trim());
    });
    return bad;
  });
  check("모바일 보스전 버튼이 화면 안에, 글자 넘침 없음", fits.length === 0, fits);
  await mp.screenshot({ path: OUT + "/e06_mobile_duel.png" });
  await mp.evaluate(function () { var g = __td.game; g.duel.t = g.duel.duration; });
  await mp.waitForFunction(function () { return !__td.game.duel; }, null, { timeout: 5000 });
  await mp.waitForTimeout(600);
  var cardFit = await mp.evaluate(function () {
    var bad = [];
    document.querySelectorAll(".hero-card").forEach(function (el) {
      var r = el.getBoundingClientRect();
      if (r.left < -1 || r.right > innerWidth + 1 || r.bottom > innerHeight + 1) bad.push(el.textContent.trim());
      el.querySelectorAll(".nm, .cost").forEach(function (t) { if (t.scrollWidth > t.clientWidth + 2) bad.push("넘침: " + t.textContent); });
    });
    return bad;
  });
  check("모바일: 타워 카드 7장이 화면 안에, 글자 넘침 없음", cardFit.length === 0, cardFit);
  await mp.screenshot({ path: OUT + "/e08_mobile_cards.png" });

  check("콘솔 오류 없음", errors.length === 0, errors.slice(0, 5));
  await browser.close();
  server.close();
  console.log("e2e: " + pass + " 통과, " + fail + " 실패");
  process.exit(fail ? 1 : 0);
})().catch(function (e) { console.error(e); server.close(); process.exit(1); });
