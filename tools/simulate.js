// 밸런스 자동 시뮬레이션: node tools/simulate.js [-v]
// 단순한 봇이 정해진 건설 순서(빌드 오더)를 골드가 모이는 대로 실행한다.
// 고양이는 움직이지 않으므로, 사람이 고양이와 특수 기술을 잘 쓰면 이보다 쉬워야 정상이다.
"use strict";
var DATA = require("../data/balance.js");
var Sim = require("../js/sim.js");

function coverage(game, tx, ty, range) {
  var n = 0;
  game.pathSamples.forEach(function (s) { if (Sim.dist(tx + 0.5, ty + 0.5, s.x, s.y) <= range) n++; });
  return n;
}

function bestTile(game, type) {
  var range = type === "barracks" ? 1.6 : DATA.towers[type].levels[0].range;
  var best = null, bestN = -1;
  for (var x = 0; x < game.cols; x++) for (var y = 0; y < game.rows; y++) {
    if (!game.canBuildAt(x, y)) continue;
    var n = coverage(game, x, y, range);
    if (n > bestN) { bestN = n; best = [x, y]; }
  }
  return best;
}

// 빌드 오더: ["b", 타입] 건설, ["u", 번호] 업그레이드, ["s", 번호, 특화]
var ORDERS = {
  "화살·병영 중심": [
    ["b", "arrow"], ["b", "barracks"], ["b", "arrow"], ["u", 0], ["u", 1], ["b", "magic"], ["u", 0], ["b", "cannon"],
    ["u", 2], ["u", 2], ["u", 1], ["s", 1, "paladins"], ["s", 0, "ranger"], ["u", 3], ["u", 3], ["s", 3, "fire"],
    ["u", 4], ["u", 4], ["s", 4, "mortar"], ["s", 2, "musket"], ["b", "magic"], ["u", 5], ["u", 5], ["s", 5, "water"]
  ],
  "마법 원소 중심": [
    ["b", "arrow"], ["b", "barracks"], ["b", "magic"], ["u", 2], ["u", 2], ["s", 2, "dark"], ["u", 1], ["b", "magic"],
    ["u", 3], ["u", 3], ["s", 3, "earth"], ["u", 0], ["u", 0], ["s", 0, "ranger"], ["u", 1], ["s", 1, "berserkers"],
    ["b", "magic"], ["u", 4], ["u", 4], ["s", 4, "light"], ["b", "cannon"], ["u", 5], ["u", 5], ["s", 5, "shock"]
  ],
  "함정·지원 섞기": [
    ["b", "arrow"], ["b", "trap"], ["b", "barracks"], ["u", 1], ["b", "support"], ["u", 0], ["u", 1], ["s", 1, "spike"],
    ["b", "magic"], ["u", 4], ["u", 4], ["s", 4, "fire"], ["u", 3], ["u", 3], ["s", 3, "cheer"], ["u", 0], ["s", 0, "ranger"],
    ["b", "trap"], ["u", 5], ["u", 5], ["s", 5, "net"], ["u", 2], ["u", 2], ["s", 2, "paladins"], ["b", "cannon"], ["u", 6], ["u", 6], ["s", 6, "mortar"]
  ]
};

function run(mapId, order, verbose) {
  var g = new Sim.Game(DATA, mapId);
  var built = [], step = 0, guard = 0, dt = 1 / 30;
  function act() {
    while (step < order.length) {
      var o = order[step], ok = false;
      if (o[0] === "b") {
        if (!g.canAfford(o[1])) return;
        var t = bestTile(g, o[1]);
        var tw = t && g.build(o[1], t[0], t[1]);
        if (tw) { built.push(tw.uid); ok = true; } else ok = true; // 자리가 없으면 건너뜀
      } else if (o[0] === "u") {
        var tu = g.towerByUid(built[o[1]]);
        if (!tu) { step++; continue; }
        var info = g.upgradeInfo(tu);
        if (!info || info.kind !== "level") { step++; continue; }
        if (g.gold < info.cost) return;
        ok = g.upgrade(tu.uid);
      } else {
        var ts = g.towerByUid(built[o[1]]);
        if (!ts) { step++; continue; }
        var inf = g.upgradeInfo(ts);
        if (!inf || inf.kind !== "special") return;
        var opt = inf.options.filter(function (x) { return x.id === o[2]; })[0];
        if (g.gold < opt.cost) return;
        ok = g.specialize(ts.uid, o[2]);
      }
      if (!ok) return;
      step++;
    }
  }
  while (!g.result && guard++ < 400000) {
    act();
    if (g.phase === "prep") g.startWave();
    g.update(dt);
    g.drainEvents();
  }
  if (verbose) console.log(g.logText());
  return g;
}

var verbose = process.argv.indexOf("-v") >= 0;
DATA.maps.forEach(function (m) {
  Object.keys(ORDERS).forEach(function (name) {
    var g = run(m.id, ORDERS[name], verbose);
    var r = g.result;
    console.log(m.name + " | " + name + " | " + (r ? (r.win ? "승리 ★" + r.stars : "패배 (웨이브 " + g.waveIndex + ")") : "?") +
      " | 생명 " + g.lives + " | 남은 골드 " + g.gold + " | 타워 " + g.towers.map(function (t) { return t.special || (t.type + t.level); }).join(","));
  });
});
