// 자동 테스트 (Node, 브라우저 없이): 게임 규칙 + 보스전 + 에셋 목록 검사
// 실행: node tests/run.js
"use strict";
var fs = require("fs"), path = require("path");
var DATA = require("../data/balance.js");
var Sim = require("../js/sim.js");
var M = require("../assets/manifest.js");
var ROOT = path.join(__dirname, "..");

var pass = 0, fail = 0;
function check(name, ok, info) {
  if (ok) pass++; else fail++;
  console.log((ok ? "  ✓ " : "  ✗ ") + name + (!ok && info !== undefined ? "  " + JSON.stringify(info) : ""));
}
function run(g, sec, each) { for (var i = 0; i < sec * 60 && !g.result; i++) { if (each) each(g, i); g.update(1 / 60); } }
function events(g) { return g.drainEvents(); }

console.log("[기본 규칙]");
(function () {
  var g = new Sim.Game(DATA, "plains");
  check("시작 골드", g.gold === DATA.economy.startGold);
  var t = g.build("arrow", 4, 3);
  check("타워 건설", !!t && g.gold === DATA.economy.startGold - 70);
  check("길 위에는 못 지음", !g.build("arrow", 0, 1));
  g.gold += 9999;
  g.upgrade(t.uid); g.upgrade(t.uid);
  check("3단계까지 업그레이드", t.level === 3);
  check("3단계에서 특화 선택지", g.upgradeInfo(t).kind === "special");
  g.specialize(t.uid, "ranger");
  check("특화 전직", t.special === "ranger");
  var b = g.build("barracks", 4, 5);
  check("병영 병사 생성", b.units.length === DATA.towers.barracks.levels[0].count);
  g.startWave();
  run(g, 60);
  check("웨이브 진행", g.waveIndex >= 1 && !g.result);
})();

console.log("[보스전]");
function duelGame(keepIntro) {
  var g = new Sim.Game(DATA, "plains");
  g.moveCat(7.5, 4.5);
  run(g, 4);
  var boss = g.debugSpawnBoss();
  var started = false;
  for (var i = 0; i < 60 * 15 && !g.duel; i++) g.update(1 / 60);
  events(g).forEach(function (e) { if (e.type === "duelStart") started = true; });
  if (!keepIntro) while (g.duel && g.duel.intro > 0) g.update(1 / 60);
  events(g);
  return { g: g, boss: boss, started: started };
}
(function () {
  var r = duelGame(true), g = r.g, d = g.duel;
  check("보스 등장 연출 중에는 세계가 멈춤", d.intro > 0 && (function () { var t0 = g.time; g.update(1 / 60); return g.time === t0; })());
  check("연출 중에는 스킬·평타 불가", !g.duelSkill("spin") && !g.duelAttack());
  while (g.duel && g.duel.intro > 0) g.update(1 / 60);
  check("연출이 끝나면 보스전 시작", !!g.duel && d.t === 0);
  events(g);
})();
(function () {
  var r = duelGame(), g = r.g, d = g.duel;
  check("보스가 고양이와 마주치면 보스전 시작", r.started && !!d);
  check("보스는 고양이에게 붙잡힘", r.boss.blockedBy === g.cat);
  var t0 = g.time, dt0 = d.t;
  g.update(1 / 60);
  check("나머지 세계는 느리게 (slow 배율)", Math.abs((g.time - t0) - DATA.duel.slow / 60) < 1e-9 && Math.abs((d.t - dt0) - 1 / 60) < 1e-9);
  var hp = r.boss.hp;
  check("회전 베기 사용", g.duelSkill("spin") && r.boss.hp < hp, { d: Sim.dist(g.cat.x, g.cat.y, r.boss.x, r.boss.y) });
  check("쿨타임 중 재사용 불가", !g.duelSkill("spin") && g.duelSkillState("spin").left > 0);
  // 평타 연속기
  g.duelDir(0, 0);
  d.cds = {}; var hits = [];
  for (var n = 0; n < 3; n++) {
    while (!g.duelAttackState().ready) g.update(1 / 60);
    var hb = r.boss.hp; g.duelAttack();
    events(g).forEach(function (e) { if (e.type === "heroAttack") hits.push({ combo: e.combo, hit: e.hit, dmg: Math.round(hb - r.boss.hp) }); });
  }
  check("평타 1타→2타→3타 연속기, 3타가 가장 셈", hits.length === 3 && hits[0].combo === 0 && hits[2].combo === 2 && hits.every(function (h) { return h.hit; }) && hits[2].dmg > hits[0].dmg, hits);
  check("평타 연타 간격 (바로 다시 못 누름)", !g.duelAttack());
  for (var w = 0; w < 60; w++) g.update(1 / 60);
  check("한동안 안 누르면 1타부터 다시", g.duelAttackState().next === 0);
  var x0 = g.cat.x;
  g.duelDir(1, 0); run(g, 0.3); g.duelDir(0, 0);
  check("방향 입력으로 고양이 이동", g.cat.x !== x0);
  // 아레나 밖으로 못 나감
  g.duelDir(-1, 0); run(g, 4); g.duelDir(0, 0);
  check("아레나 안으로 제한", Sim.dist(g.cat.x, g.cat.y, d.arena.x, d.arena.y) <= d.arena.r + 1e-6);
})();
(function () {
  // 예고 공격: 맞으면 피해, 구르기(무적)로 피하면 보스 빈틈
  var r = duelGame(), g = r.g, d = g.duel, c = g.cat;
  var hit = 0, dodge = 0;
  g.cat.hp = g.cat.maxHp;
  run(g, 3.5, function () { events(g).forEach(function (e) { if (e.type === "duelImpact") { if (e.hit) hit++; else dodge++; } }); });
  check("가만히 있으면 내려찍기에 맞음", hit >= 1 && c.hp < c.maxHp, { hit: hit, hp: c.hp });
  // 다음 공격 직전에 구르기
  var dodged = false, stag = false;
  for (var i = 0; i < 60 * 8 && g.duel; i++) {
    var a = d.attacks[0];
    if (a && a.at - d.t < 0.1 && g.duelSkillState("dash").ready) g.duelSkill("dash");
    g.update(1 / 60);
    events(g).forEach(function (e) { if (e.type === "duelImpact" && !e.hit) { dodged = true; if (e.stagger) stag = true; } });
    if (stag) break;
  }
  check("구르기 무적으로 공격 회피", dodged);
  check("가까이서 피하면 보스 빈틈 (받는 피해 증가)", stag && g.dmgMult(r.boss) > 1.4, { stag: stag, mult: g.dmgMult(r.boss) });
})();
(function () {
  var r = duelGame(), g = r.g, d = g.duel;
  g.gold += 9999;
  var t = g.build("magic", 8, 4) || g.build("magic", 8, 5);
  g.upgrade(t.uid); g.upgrade(t.uid); g.specialize(t.uid, "fire");
  t.abilityCd = 0;
  g.update(1 / 60);
  check("보스 근처 타워는 능력을 아껴 둠", t.abilityCd <= 0);
  var list = g.duelTowers();
  check("보스전 타워 능력 목록", list.length === 1 && list[0].ready && list[0].name === "메테오", list);
  check("타워 능력 직접 발동", g.duelTowerSkill(t.uid) && t.abilityCd > 0 && d.stats.towerSkills === 1);
  t.abilityCd = 0;
  g.duelOpts.autoTowers = true;
  g.update(1 / 60);
  check("타워 능력 자동 설정: 준비되면 보스에게 자동 발동", t.abilityCd > 0 && d.stats.towerSkills === 2);
  g.duelOpts.autoTowers = false;
  // 시간 종료
  d.t = d.duration;
  g.update(1 / 60);
  var ev = events(g).filter(function (e) { return e.type === "duelEnd"; });
  check("시간이 끝나면 보스전 종료", !g.duel && ev.length === 1 && ev[0].reason === "timeout");
  check("보스가 다시 길을 따라감", r.boss.blockedBy !== g.cat);
  g.update(1 / 60);
  check("바로 다시 시작되지 않음 (재시작 대기)", !g.duel);
})();
(function () {
  var r = duelGame(), g = r.g, n = 0;
  g.duelOpts.autoHero = true;
  run(g, 2, function () { events(g).forEach(function (e) { if (e.type === "heroAttack") n++; }); });
  check("고양이 자동 평타 설정", n >= 3, n);
  var r0 = duelGame(), g0 = r0.g, n0 = 0;
  run(g0, 2, function () { events(g0).forEach(function (e) { if (e.type === "heroAttack") n0++; }); });
  check("자동 평타 끄면 누를 때만 공격", n0 === 0, n0);
})();
(function () {
  var r = duelGame(), g = r.g;
  r.boss.hp = 1;
  g.duelSkill("spin");
  g.update(1 / 60);
  var ev = events(g).filter(function (e) { return e.type === "duelEnd"; });
  check("보스를 쓰러뜨리면 승리로 종료", !g.duel && ev.length === 1 && ev[0].reason === "win");
  var r2 = duelGame(), g2 = r2.g;
  g2.cat.hp = 1;
  run(g2, 4);
  var e2 = events(g2).filter(function (e) { return e.type === "duelEnd"; });
  check("고양이가 쓰러지면 종료", g2.cat.dead && e2.length === 1 && e2[0].reason === "catDown");
})();
(function () {
  // 무작위 조작 봇으로 오래 돌려도 오류 없이 끝나는지
  var ok = true;
  try {
    for (var n = 0; n < 5; n++) {
      var r = duelGame(), g = r.g;
      run(g, 40, function (gg, i) {
        if (!gg.duel) return;
        if (i % 20 === 0) gg.duelDir(Math.cos(i), Math.sin(i * 1.3));
        if (i % 50 === 0) gg.duelSkill(["spin", "dash", "roar"][i % 3]);
      });
      if (g.duel) ok = false;
    }
  } catch (e) { ok = false; console.log(e); }
  check("무작위 조작 5판: 오류 없이 보스전이 끝남", ok);
})();

console.log("[에셋 목록 (assets/manifest.js)]");
(function () {
  var ids = {};
  Object.keys(DATA.towers).forEach(function (t) { ids["tower." + t] = 1; [2, 3].forEach(function (l) { ids["tower." + t + "." + l] = 1; }); });
  Object.keys(DATA.specials).forEach(function (s) { ids["tower.special." + s] = 1; });
  Object.keys(DATA.units).forEach(function (u) { ids["unit." + u] = 1; });
  ids["unit.soldier"] = 1; ids["unit.rock"] = 1;
  Object.keys(DATA.enemies).forEach(function (e) { ids["enemy." + e] = 1; });
  ["arrow", "bomb", "orb", "bullet", "fireball", "boulder", "curse"].forEach(function (p) { ids["proj." + p] = 1; });
  var unknown = Object.keys(M.models).filter(function (k) { return !ids[k]; });
  var missing = Object.keys(ids).filter(function (k) { return !M.models[k]; });
  check("모델 ID 가 게임 ID 와 일치", unknown.length === 0, unknown);
  check("모든 게임 ID 에 모델 칸이 있음", missing.length === 0, missing);
  var badFx = Object.keys(M.effects).filter(function (k) { var e = M.effects[k]; return !(e.cols > 0 && e.rows > 0 && e.frames <= e.cols * e.rows && e.fps > 0 && e.size > 0); });
  check("이펙트 칸 수·프레임 설정이 올바름", badFx.length === 0, badFx);
  check("맵 배경 칸이 모든 맵에 있음", DATA.maps.every(function (m) { return !!M.maps[m.id]; }));
  var files = [];
  Object.keys(M.models).forEach(function (k) { if (M.models[k].file) files.push(M.models[k].file); });
  Object.keys(M.effects).forEach(function (k) { if (M.effects[k].file) files.push(M.effects[k].file); });
  Object.keys(M.maps).forEach(function (k) { ["ground", "model", "backdrop"].forEach(function (f) { if (M.maps[k][f]) files.push(M.maps[k][f]); }); });
  Object.keys(M.icons).forEach(function (k) { if (M.icons[k]) files.push(M.icons[k]); });
  var absent = files.filter(function (f) { return !fs.existsSync(path.join(ROOT, M.basePath, f)); });
  check("목록에 적힌 파일이 모두 있음 (" + files.length + "개)", absent.length === 0, absent);
  var big = files.filter(function (f) { var p = path.join(ROOT, M.basePath, f); return fs.existsSync(p) && /\.glb$/.test(f) && fs.statSync(p).size > 3 * 1024 * 1024; });
  check("GLB 하나당 3MB 이하 (모바일 용량)", big.length === 0, big);
})();

console.log("테스트: " + pass + " 통과, " + fail + " 실패");
process.exit(fail ? 1 : 0);
