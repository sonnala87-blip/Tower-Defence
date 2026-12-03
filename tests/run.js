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

console.log("[병영 · 집결지 · 1:1 막기]");
(function () {
  var g = new Sim.Game(DATA, "plains");
  g.gold += 99999;
  var b = g.build("barracks", 4, 3);
  var counts = [b.units.length];
  g.upgrade(b.uid); counts.push(b.units.length);
  g.upgrade(b.uid); counts.push(b.units.length);
  check("병영 병사 수 = 단계 + 1 (2·3·4명)", counts.join() === "2,3,4", counts);
  g.specialize(b.uid, "paladins");
  check("특화 병영도 4명", b.units.length === 4);
  check("성기사·영웅 고양이만 적 2명, 나머지는 1명만 막음", Object.keys(DATA.units).every(function (k) { return DATA.units[k].cap === (k === "paladin" || k === "cat" ? 2 : 1); }));
  // 집결지 옮기기
  check("병영 사거리 밖은 집결지로 못 고름", !g.setRally(b.uid, 12.5, 7.5));
  check("막힌 칸은 집결지로 못 고름", !g.setRally(b.uid, 0.5, 4.5));
  var rx = 3.5, ry = 1.5;
  check("집결지 옮기기", g.setRally(b.uid, rx, ry) && b.rally.x === rx && b.units.every(function (u) { return u.moving && Math.abs(u.homeX - rx) < 0.4; }));
  run(g, 3);
  check("병사들이 새 집결지에 도착", b.units.every(function (u) { return Sim.dist(u.x, u.y, u.homeX, u.homeY) < 0.2 && !u.moving; }), b.units.map(function (u) { return [u.x, u.y]; }));
  // 새로 나온 병사는 집결지에 먼저 도착한 뒤 싸움 (가는 길에 적이 있어도 붙잡지 않음)
  var u = b.units[0];
  g.killUnit(u, false);
  u.respawnAt = g.time;
  g.update(1 / 60);
  g.spawn({ enemy: "grunt", path: 0 });
  var e = g.enemies[g.enemies.length - 1];
  e.x = (u.x + u.homeX) / 2; e.y = (u.y + u.homeY) / 2; e.speed = 0; e.d = 0;
  var grabbedEarly = false;
  for (var i = 0; i < 60 * 3 && u.moving; i++) { g.update(1 / 60); if (u.engaged.length && u.moving) grabbedEarly = true; }
  check("부활한 병사는 집결지에 먼저 도착", !u.moving && Sim.dist(u.x, u.y, u.homeX, u.homeY) < 0.2);
  check("가는 길에는 적을 붙잡지 않음", !grabbedEarly);
})();
(function () {
  // 1:1: 적이 여럿 몰려와도 병사 1명은 1명만 막음
  var g = new Sim.Game(DATA, "plains");
  g.gold += 99999;
  var b = g.build("barracks", 4, 3); g.upgrade(b.uid); g.upgrade(b.uid);
  run(g, 3);
  g.startWave();
  var over = 0, pal = 0;
  run(g, 40, function (gg) {
    var by = {};
    gg.enemies.forEach(function (e) { if (e.blockedBy && e.blockedBy.kind !== "rock") by[e.blockedBy.uid] = (by[e.blockedBy.uid] || 0) + 1; });
    gg.units.forEach(function (u) {
      if (u.kind === "rock") return;
      var n = Math.max(u.engaged.length, by[u.uid] || 0);
      if (n > u.def.cap) over++;
      if (u.kind === "paladin" && n === 2) pal++;
    });
    if (gg.waveIndex === 1 && gg.time > 25 && !b.special) gg.specialize(b.uid, "paladins");
  });
  check("웨이브 내내 막는 적 수가 한도를 넘지 않음 (병사 1명, 성기사·고양이 2명)", over === 0, over);
})();

console.log("[함정 타워 · 지원 타워]");
function spawnAt(g, type, tr) {
  // 덫 바로 앞 길 위에 적을 놓음
  g.spawn({ enemy: type, path: 0 });
  var e = g.enemies[g.enemies.length - 1], best = null, bd = Infinity;
  g.pathSamples.forEach(function (s) { if (s.path !== 0) return; var d = Sim.dist(s.x, s.y, tr.x, tr.y); if (d < bd) { bd = d; best = s; } });
  e.d = best.d; var p = Sim.pointAt(e.path, e.d); e.x = p.x; e.y = p.y;
  return e;
}
function trapTower(special) {
  var g = new Sim.Game(DATA, "plains");
  g.gold += 99999;
  g.cat.x = g.cat.homeX = 0.5; g.cat.y = g.cat.homeY = 8.5; // 고양이는 멀리
  var t = g.build("trap", 4, 3);
  if (special) { g.upgrade(t.uid); g.upgrade(t.uid); g.specialize(t.uid, special); }
  g.update(1 / 60);
  return { g: g, t: t };
}
(function () {
  var r = trapTower(null), g = r.g, t = r.t;
  check("함정 타워 건설 (90G)", !!t && DATA.towers.trap.levels[0].cost === 90);
  check("사거리 안 길 위에 덫 2개", t.traps.length === 2 && t.traps.every(function (tr) { return g.isPath(Math.floor(tr.x), Math.floor(tr.y)) && Sim.dist(t.x, t.y, tr.x, tr.y) <= 2.5; }), t.traps);
  var e = spawnAt(g, "grunt", t.traps[0]), hp = e.hp;
  g.update(1 / 60);
  check("덫을 밟으면 피해 + 멈춤", e.hp < hp && e.stunUntil > g.time, { hp: e.hp, stun: e.stunUntil - g.time });
  check("밟은 덫은 다시 장전될 때까지 쉼", t.traps[0].readyAt > g.time);
  var f = spawnAt(g, "flyer", t.traps[1]), fh = f.hp;
  g.update(1 / 60);
  check("공중 적은 덫을 밟지 않음", f.hp === fh);
  g.upgrade(t.uid); g.upgrade(t.uid); g.update(1 / 60);
  check("3단계 덫 4개", t.traps.length === 4);
  check("특화 5종", DATA.towers.trap.specials.length === 5 && g.upgradeInfo(t).options.length === 5);
})();
(function () {
  var r = trapTower("spike"), g = r.g, t = r.t;
  var a = spawnAt(g, "armored", t.traps[0]), b = spawnAt(g, "armored", t.traps[0]);
  g.update(1 / 60);
  check("가시 덫: 여러 마리를 한 번에 + 방어력 감소", a.hp < a.maxHp && b.hp < b.maxHp && g.effArmor(a) < a.armor);
  t.abilityCd = 0; g.update(1 / 60);
  check("가시 밭: 길 위에 가시 지역", g.zones.filter(function (z) { return z.kind === "spike"; }).length === 3);

  r = trapTower("sticky"); g = r.g; t = r.t;
  var e = spawnAt(g, "runner", r.t.traps[0]);
  g.update(1 / 60);
  check("끈끈이 덫: 이동 -60%", e.slowAmt === 0.6 && e.slowUntil > g.time);
  var m = spawnAt(g, "grunt", r.t.traps[1]); g.update(1 / 60);
  check("끈끈이 덫: 생쥐는 제자리", m.stunUntil - g.time > 1);

  r = trapTower("net"); g = r.g; t = r.t;
  var f = spawnAt(g, "flyer", t.traps[0]);
  g.update(1 / 60);
  check("그물 덫: 공중 적이 땅으로 떨어짐", !f.flying && f.groundedUntil > g.time);
  t.traps = []; t.abilityCd = 999;
  run(g, 3.5);
  check("그물에서 풀리면 다시 날아오름", f.dead || f.flying);

  r = trapTower("firework"); g = r.g; t = r.t;
  var s1 = spawnAt(g, "swarm", t.traps[0]), d0 = s1.d;
  g.update(1 / 60);
  check("폭죽 덫: 터지며 피해 + 작은 적을 뒤로", s1.dead || s1.d < d0);

  r = trapTower("cheese"); g = r.g; t = r.t;
  var rat = spawnAt(g, "grunt", t.traps[0]), run1 = spawnAt(g, "runner", t.traps[1]);
  g.update(1 / 60);
  check("치즈 미끼 덫: 쥐는 2초간 멈춤", rat.dead || rat.stunUntil - g.time > 1.8);
  check("치즈 미끼 덫: 쥐가 아니면 약한 피해만", run1.stunUntil <= g.time && run1.maxHp - run1.hp <= 10 + 1e-6);
  var ab = DATA.specials.cheese.ability;
  check("함정 ★ 기술 이름은 타워 고유 이름", ["spike", "sticky", "net", "firework", "cheese"].map(function (k) { return DATA.specials[k].ability.name; }).join(",") === "가시 밭,끈끈이 폭탄,하늘 그물,연쇄 폭죽,치즈 잔치");
})();
(function () {
  var g = new Sim.Game(DATA, "plains");
  g.gold += 99999;
  var arrow = g.build("arrow", 4, 3), base = g.towerStats(arrow).interval;
  var sup = g.build("support", 5, 3);
  check("지원 타워 건설 (120G)", !!sup && DATA.towers.support.levels[0].cost === 120);
  check("지원: 주변 타워 공격 속도 +8%", Math.abs(g.towerStats(arrow).interval - base / 1.08) < 0.002, [base, g.towerStats(arrow).interval]);
  var far = g.build("arrow", 10, 4);
  check("지원: 반경 밖 타워는 그대로", g.towerStats(far).interval === base);
  var bar = g.build("barracks", 5, 4);
  var u = bar.units[0];
  check("지원: 주변 병사 방어력 +1", g.unitArmor(u) === u.def.armor + 1);
  var sup2 = g.build("support", 4, 4);
  g.upgrade(sup2.uid); g.upgrade(sup2.uid);
  check("같은 강화는 가장 센 것 하나만 (+16%)", Math.abs(g.towerStats(arrow).interval - base / 1.16) < 0.002);
  check("지원 특화 5종", g.upgradeInfo(sup2).options.length === 5);
  g.specialize(sup2.uid, "cheer");
  var dmg0 = DATA.towers.arrow.levels[0].damage;
  check("응원단: 주변 타워 피해 +20%", Math.abs(g.towerStats(arrow).damage - dmg0 * 1.2) < 1e-6);
  sup2.hasteUntil = g.time + 5;
  check("큰 함성: 공격 속도 2배", Math.abs(g.towerStats(arrow).interval - base / 1.16 / 2) < 0.002);
  check("지원 ★ 기술 이름은 타워 고유 이름", ["cheer", "watch", "clinic", "fish", "starlight"].map(function (k) { return DATA.specials[k].ability.name; }).join(",") === "큰 함성,조명탄,츄르 나눔,대박 한 판,별빛 공명");
})();
(function () {
  var g = new Sim.Game(DATA, "plains");
  g.gold += 99999;
  var sup = g.build("support", 5, 3); g.upgrade(sup.uid); g.upgrade(sup.uid); g.specialize(sup.uid, "fish");
  var gold0 = g.gold;
  g.startWave();
  check("생선 가게: 웨이브 시작 골드 +15", g.gold === gold0 + 15);
  var e = spawnAt(g, "grunt", { x: 5.5, y: 3.5 });
  var gb = g.gold; g.damage(e, 9999, "magic");
  check("생선 가게: 반경 안 처치 골드 +25%", g.gold - gb === Math.round(DATA.enemies.grunt.reward * 1.25), g.gold - gb);
  sup.blessUntil = g.time + 10;
  var e2 = spawnAt(g, "grunt", { x: 5.5, y: 3.5 }); gb = g.gold; g.damage(e2, 9999, "magic");
  check("대박 한 판: 처치 골드 2배", g.gold - gb === Math.round(DATA.enemies.grunt.reward * 1.25 * 2), g.gold - gb);

  var g2 = new Sim.Game(DATA, "plains");
  g2.gold += 99999;
  var cl = g2.build("support", 5, 3); g2.upgrade(cl.uid); g2.upgrade(cl.uid); g2.specialize(cl.uid, "clinic");
  var bar = g2.build("barracks", 5, 4), u = bar.units[0];
  u.x = u.homeX = 5.5; u.y = u.homeY = 4.5; u.hp = 10;
  g2.updateUnit(u, 1);
  check("치료소: 주변 병사 초당 8 회복", u.hp >= 18 - 1e-6, u.hp);
  g2.killUnit(u, false);
  check("치료소: 병영 부활 시간 -50%", Math.abs(u.respawnAt - g2.time - DATA.towers.barracks.respawn * 0.5) < 1e-6);

  var g3 = new Sim.Game(DATA, "plains");
  g3.gold += 99999;
  var st = g3.build("support", 5, 3); g3.upgrade(st.uid); g3.upgrade(st.uid); g3.specialize(st.uid, "starlight");
  var m = g3.build("magic", 4, 3); g3.upgrade(m.uid); g3.upgrade(m.uid); g3.specialize(m.uid, "fire");
  g3.build("arrow", 6, 3);
  check("별빛 나눔탑: 타워 수만큼 피해 +5%", Math.abs(g3.towerStats(m).damage - DATA.specials.fire.damage * 1.1) < 1e-6, g3.towerStats(m).damage);
  check("별빛 나눔탑: 마법 타워 ★ 재사용 -25%", g3.towerStats(m).ability.cooldown === Math.round(DATA.specials.fire.ability.cooldown * 0.75));
  check("원본 데이터는 바뀌지 않음", DATA.specials.fire.ability.cooldown === 14);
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
  // 예고 공격: 맞으면 피해, 옆으로 피하면 보스 빈틈
  var r = duelGame(), g = r.g, d = g.duel, c = g.cat;
  var hit = 0;
  c.hp = c.maxHp;
  run(g, 3.5, function () { events(g).forEach(function (e) { if (e.type === "duelImpact" && e.hit) hit++; }); });
  check("가만히 있으면 몽둥이 휘두르기에 맞음", hit >= 1 && c.hp < c.maxHp, { hit: hit, hp: c.hp });
  // 예고 원이 뜨면 옆으로 걸어서 피함
  var dodged = false, stag = false;
  for (var i = 0; i < 60 * 25 && g.duel && !stag; i++) {
    var a = d.attacks[0];
    if (a && !a.weak && a.at - d.t < 0.6) {
      var ox = c.x - a.x, oy = c.y - a.y, ol = Math.hypot(ox, oy);
      if (ol < 0.05) { ox = -(d.boss.y - c.y); oy = d.boss.x - c.x; ol = Math.hypot(ox, oy) || 1; }
      g.duelDir(ox / ol, oy / ol);
    } else g.duelDir(0, 0);
    c.hp = c.maxHp;
    g.update(1 / 60);
    events(g).forEach(function (e) { if (e.type === "duelImpact" && !e.hit && !e.attack.weak) { dodged = true; if (e.stagger) stag = true; } });
  }
  g.duelDir(0, 0);
  check("예고 원 밖으로 피하면 공격 회피", dodged);
  check("가까이서 피하면 보스 약점 (받는 피해 2배)", stag && g.dmgMult(r.boss) >= 1.99, { stag: stag, mult: g.dmgMult(r.boss) });
})();
(function () {
  // 1편 보스 패턴: 대지 강타 뒤 약점, 바위 비 여러 곳, 박치기 돌진 한 줄
  var names = DATA.duel.pattern.map(function (p) { return p.name; });
  check("구르박 패턴 이름이 1편 그대로", ["몽둥이 휘두르기", "대지 강타", "바위 비", "박치기 돌진"].every(function (n) { return names.indexOf(n) >= 0; }), names);
  check("보스 이름: 오소리 족장 구르박", DATA.enemies.boss.name === "오소리 족장 구르박");
  var r = duelGame(), g = r.g, d = g.duel, c = g.cat, seen = {}, weakAfter = false, rocks = 0, line = 0;
  run(g, 16, function (gg) {
    if (!gg.duel) return;
    c.hp = c.maxHp;
    events(gg).forEach(function (e) {
      if (e.type === "duelTelegraph") { seen[e.attack.id] = 1; if (e.attack.id === "rockrain") rocks++; if (e.attack.id === "dash") line++; }
      if (e.type === "duelImpact" && e.attack.weak && e.attack.last && gg.duel && gg.duel.staggerUntil > gg.duel.t) weakAfter = true;
    });
  });
  check("패턴이 차례로 나옴", seen.club && seen.slam && seen.rockrain && seen.dash, seen);
  check("바위 비는 여러 곳에 떨어짐", rocks >= DATA.duel.pattern[2].count, rocks);
  check("박치기 돌진은 한 줄로 예고", line >= 3, line);
  check("대지 강타·박치기 돌진 뒤 약점 노출", weakAfter);
  // 분노의 포효 / 치즈 먹기
  var r2 = duelGame(), g2 = r2.g, n0 = g2.enemies.length, roar = false, cheese = [];
  r2.boss.hp = r2.boss.maxHp * 0.49;
  g2.update(1 / 60);
  events(g2).forEach(function (e) { if (e.type === "duelRoar") roar = true; });
  check("체력 절반 아래에서 분노의 포효 + 부하 소환", roar && g2.enemies.length === n0 + DATA.duel.roar.count && r2.boss.rage > 0);
  r2.boss.hp = r2.boss.maxHp * 0.1;
  var before = r2.boss.hp;
  g2.duel.staggerUntil = 0;
  run(g2, 2, function (gg) { gg.cat.hp = gg.cat.maxHp; events(gg).forEach(function (e) { if (e.type === "duelCheese") cheese.push(e.phase); }); });
  check("체력이 아주 낮으면 치즈 먹기로 회복", cheese[0] === "start" && cheese.indexOf("eat") >= 0 && r2.boss.hp > before, { cheese: cheese, hp: r2.boss.hp, before: before });
})();
(function () {
  // 레온(돼냥)의 1편 기술
  var sk = DATA.duel.skills;
  check("레온 기술 이름이 1편 그대로", sk.spin.name === "회전 베기" && sk.charge.name === "돌진 베기" && sk.roar.name === "전투의 함성" && sk.dash.name === "방패 돌진");
  var r = duelGame(), g = r.g, d = g.duel, c = g.cat, b = r.boss;
  // 돌진 베기: 보스 쪽으로 파고들며 피해
  var away = Sim.dist(c.x, c.y, b.x, b.y), hp = b.hp;
  g.duelDir(0, 0);
  check("돌진 베기 사용", g.duelSkill("charge"));
  run(g, 0.4);
  check("돌진 베기: 보스에게 피해", b.hp < hp, { hp: b.hp, was: hp, away: away });
  // 전투의 함성: 회복 + 공격 증가
  c.hp = c.maxHp * 0.5;
  check("전투의 함성: 체력 회복", g.duelSkill("roar") && c.hp > c.maxHp * 0.5);
  check("전투의 함성: 공격 +30%", Math.abs(g.heroAtkMult() - 1.3) < 1e-9);
  // 방패 돌진: 받는 피해 80% 감소
  var r2 = duelGame(), g2 = r2.g, d2 = g2.duel, c2 = g2.cat;
  var base = 0, guarded = 0;
  for (var j = 0; j < 60 * 4 && !base; j++) { var h0 = c2.hp; g2.update(1 / 60); if (c2.hp < h0) base = h0 - c2.hp; }
  c2.hp = c2.maxHp;
  for (var i = 0; i < 60 * 6 && g2.duel && !guarded; i++) {
    var a = d2.attacks[0];
    if (a && a.at - d2.t < 0.05 && g2.duelSkillState("dash").ready) { g2.duelDir(0, 0); g2.duelSkill("dash"); }
    var hp0 = c2.hp;
    g2.update(1 / 60);
    if (c2.hp < hp0 && d2.guardUntil > d2.t) guarded = hp0 - c2.hp;
  }
  check("방패 돌진 중 받는 피해 80% 감소", base > 0 && guarded > 0 && guarded < base * 0.5, { base: base, guarded: guarded });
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
        if (i % 50 === 0) gg.duelSkill(["spin", "dash", "roar", "charge"][i % 4]);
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
