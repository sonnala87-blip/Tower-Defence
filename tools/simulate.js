// 밸런스 자동 시뮬레이션: node tools/simulate.js
// 단순한 봇이 영웅을 "경로가 가장 많이 보이는 칸"에 배치하고 남는 골드로 레벨업한다.
// 재배치는 하지 않으므로, 사람이 재배치를 잘 쓰면 이보다 쉬워야 정상이다.
"use strict";
var DATA = require("../data/balance.js");
var Sim = require("../js/sim.js");

function coverage(game, tx, ty, range) {
  var hx = tx + 0.5, hy = ty + 0.5, n = 0;
  game.paths.forEach(function (p) {
    for (var d = 0; d < p.total; d += 0.25) {
      var pt = Sim.pointAt(p, d);
      if (Sim.dist(hx, hy, pt.x, pt.y) <= range) n++;
    }
  });
  return n;
}

function bestTile(game, def) {
  var best = null, bestN = -1;
  for (var x = 0; x < game.cols; x++) for (var y = 0; y < game.rows; y++) {
    if (!game.isBuildable(x, y)) continue;
    var n;
    if (def.aura) {
      n = 0;
      game.heroes.forEach(function (h) { if (Sim.dist(x, y, h.tx, h.ty) <= def.aura.range) n += 1000; });
      n += coverage(game, x, y, def.range);
    } else n = coverage(game, x, y, def.range);
    if (n > bestN) { bestN = n; best = [x, y]; }
  }
  return best;
}

function run(mapId, order, verbose) {
  var g = new Sim.Game(DATA, mapId);
  var dt = 1 / 30, guard = 0;
  function spend() {
    var changed = true;
    while (changed) {
      changed = false;
      for (var i = 0; i < order.length; i++) {
        var id = order[i];
        if (g.canDeploy(id)) {
          var t = bestTile(g, g.heroDefs[id]);
          if (t && g.deploy(id, t[0], t[1])) { changed = true; break; }
        }
      }
      if (changed) continue;
      // 배치 순서상 다음 영웅을 살 돈을 모으는 중이면 레벨업 보류
      var next = order.filter(function (id) { return !g.deployedOf(id); })[0];
      if (next && g.waveIndex >= 3 && g.gold < g.heroDefs[next].cost && g.gold + 40 >= g.heroDefs[next].cost) break;
      var cheapest = null, cc = Infinity;
      g.heroes.forEach(function (h) { var c = g.upgradeCost(h); if (c !== null && c < cc) { cc = c; cheapest = h; } });
      if (cheapest && g.gold >= cc && (!next || g.gold - cc >= 0)) { g.upgrade(cheapest.uid); changed = true; }
    }
  }
  while (!g.result && guard++ < 200000) {
    spend();
    if (g.phase === "prep") g.startWave();
    g.update(dt);
    g.drainEvents();
  }
  if (verbose) console.log(g.logText());
  return g;
}

var orders = {
  "궁수→냉기→포격→저격→응원": ["archer", "frost", "bomber", "sniper", "bard"],
  "궁수→포격→저격→냉기→응원": ["archer", "bomber", "sniper", "frost", "bard"],
  "궁수→저격→응원→포격→냉기": ["archer", "sniper", "bard", "bomber", "frost"]
};

var verbose = process.argv.indexOf("-v") >= 0;
DATA.maps.forEach(function (m) {
  Object.keys(orders).forEach(function (name) {
    var g = run(m.id, orders[name], verbose);
    var r = g.result;
    var income = g.log.reduce(function (s, l) { return s; }, 0);
    console.log(m.name + " | " + name + " | " + (r ? (r.win ? "승리 ★" + r.stars : "패배 (웨이브 " + g.waveIndex + ")") : "?") +
      " | 생명 " + g.lives + " | 영웅 " + g.heroes.map(function (h) { return h.id + "Lv" + h.level; }).join(","));
  });
});
