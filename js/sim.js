// 게임 규칙 (렌더링과 완전히 분리)
// 브라우저와 Node 양쪽에서 돌아가므로 밸런스 시뮬레이션(tools/simulate.js)에도 그대로 쓴다.
// 좌표 단위는 "칸". 칸 (tx, ty) 의 중심은 (tx + 0.5, ty + 0.5).
(function (root, factory) {
  if (typeof module === "object" && module.exports) module.exports = factory();
  else root.TDSim = factory();
})(typeof self !== "undefined" ? self : this, function () {
  "use strict";

  function dist(ax, ay, bx, by) {
    var dx = ax - bx, dy = ay - by;
    return Math.sqrt(dx * dx + dy * dy);
  }

  function buildPath(points) {
    var pts = points.map(function (p) { return { x: p[0] + 0.5, y: p[1] + 0.5 }; });
    var segs = [], total = 0;
    for (var i = 0; i < pts.length - 1; i++) {
      var len = dist(pts[i].x, pts[i].y, pts[i + 1].x, pts[i + 1].y);
      segs.push(len);
      total += len;
    }
    return { pts: pts, segs: segs, total: total };
  }

  function pointAt(path, d) {
    if (d <= 0) return { x: path.pts[0].x, y: path.pts[0].y, dx: 1, dy: 0 };
    for (var i = 0; i < path.segs.length; i++) {
      var len = path.segs[i];
      if (d <= len || i === path.segs.length - 1) {
        var a = path.pts[i], b = path.pts[i + 1];
        var t = Math.min(1, d / len);
        return { x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t, dx: (b.x - a.x) / len, dy: (b.y - a.y) / len };
      }
      d -= len;
    }
    var last = path.pts[path.pts.length - 1];
    return { x: last.x, y: last.y, dx: 1, dy: 0 };
  }

  function Game(data, mapId) {
    this.data = data;
    this.map = data.maps.filter(function (m) { return m.id === mapId; })[0] || data.maps[0];
    this.cols = data.grid.cols;
    this.rows = data.grid.rows;
    this.paths = this.map.paths.map(buildPath);
    var p0 = this.map.paths[0];
    this.flyPath = buildPath([p0[0], p0[p0.length - 1]]);

    this.pathSet = {};
    var self = this;
    this.map.paths.forEach(function (pts) {
      for (var i = 0; i < pts.length - 1; i++) {
        var a = pts[i], b = pts[i + 1];
        var sx = Math.sign(b[0] - a[0]), sy = Math.sign(b[1] - a[1]);
        var x = a[0], y = a[1];
        while (true) {
          self.pathSet[x + "," + y] = true;
          if (x === b[0] && y === b[1]) break;
          x += sx; y += sy;
        }
      }
    });
    this.blockedSet = {};
    this.map.blocked.forEach(function (b) { self.blockedSet[b[0] + "," + b[1]] = true; });

    this.heroDefs = {};
    data.heroes.forEach(function (h) { self.heroDefs[h.id] = h; });

    this.gold = data.economy.startGold;
    this.lives = data.economy.lives;
    this.waveIndex = 0;          // 시작한 웨이브 수 (1부터 표시)
    this.phase = "prep";         // prep | wave
    this.prepTimer = null;       // null 이면 자동 시작 없음 (첫 웨이브)
    this.heroes = [];
    this.enemies = [];
    this.projectiles = [];
    this.spawnQueue = [];
    this.waveTime = 0;
    this.time = 0;
    this.events = [];
    this.result = null;          // { win, stars }
    this.uid = 1;
    this.moves = 0;
    this.log = [];
    this.curLog = null;
  }

  Game.prototype.totalWaves = function () { return this.data.waves.length; };

  Game.prototype.isPath = function (tx, ty) { return !!this.pathSet[tx + "," + ty]; };
  Game.prototype.isBlocked = function (tx, ty) { return !!this.blockedSet[tx + "," + ty]; };

  Game.prototype.heroAt = function (tx, ty) {
    for (var i = 0; i < this.heroes.length; i++) {
      var h = this.heroes[i];
      if (h.tx === tx && h.ty === ty) return h;
    }
    return null;
  };

  Game.prototype.isBuildable = function (tx, ty, ignoreUid) {
    if (tx < 0 || ty < 0 || tx >= this.cols || ty >= this.rows) return false;
    if (this.isPath(tx, ty) || this.isBlocked(tx, ty)) return false;
    var h = this.heroAt(tx, ty);
    return !h || h.uid === ignoreUid;
  };

  Game.prototype.deployedOf = function (heroId) {
    for (var i = 0; i < this.heroes.length; i++) if (this.heroes[i].id === heroId) return this.heroes[i];
    return null;
  };

  Game.prototype.canDeploy = function (heroId) {
    var def = this.heroDefs[heroId];
    return !!def && !this.deployedOf(heroId) && this.gold >= def.cost && !this.result;
  };

  // 영웅 투입: 영웅마다 한 명씩, 골드로 고용
  Game.prototype.deploy = function (heroId, tx, ty) {
    if (!this.canDeploy(heroId) || !this.isBuildable(tx, ty)) return null;
    var def = this.heroDefs[heroId];
    var h = { uid: this.uid++, id: heroId, tx: tx, ty: ty, level: 1, cd: 0, invested: def.cost, lifted: false, aim: 0 };
    this.gold -= def.cost;
    this.heroes.push(h);
    this.events.push({ type: "deploy", hero: h });
    return h;
  };

  // 재배치: 비용, 쿨타임 없음. 언제든 자유롭게.
  Game.prototype.move = function (uid, tx, ty) {
    var h = this.heroByUid(uid);
    if (!h || this.result) return false;
    if (h.tx === tx && h.ty === ty) { h.lifted = false; return true; }
    if (!this.isBuildable(tx, ty, uid)) return false;
    h.tx = tx; h.ty = ty; h.lifted = false;
    this.moves++;
    if (this.curLog) this.curLog.moves++;
    this.events.push({ type: "move", hero: h });
    return true;
  };

  // 드래그 중인 영웅은 공격하지 않는다
  Game.prototype.setLifted = function (uid, lifted) {
    var h = this.heroByUid(uid);
    if (h) h.lifted = lifted;
  };

  Game.prototype.heroByUid = function (uid) {
    for (var i = 0; i < this.heroes.length; i++) if (this.heroes[i].uid === uid) return this.heroes[i];
    return null;
  };

  Game.prototype.upgradeCost = function (h) {
    var L = this.data.heroLevels;
    if (h.level >= L.maxLevel) return null;
    return Math.round(this.heroDefs[h.id].cost * L.upgradeCostMult[h.level - 1]);
  };

  Game.prototype.upgrade = function (uid) {
    var h = this.heroByUid(uid);
    if (!h || this.result) return false;
    var c = this.upgradeCost(h);
    if (c === null || this.gold < c) return false;
    this.gold -= c;
    h.invested += c;
    h.level++;
    this.events.push({ type: "upgrade", hero: h });
    return true;
  };

  Game.prototype.recallValue = function (h) {
    return Math.floor(h.invested * this.data.economy.recallRefund);
  };

  // 퇴각: 투자액 일부 환급, 다시 고용 가능
  Game.prototype.recall = function (uid) {
    var h = this.heroByUid(uid);
    if (!h || this.result) return false;
    this.gold += this.recallValue(h);
    this.heroes.splice(this.heroes.indexOf(h), 1);
    this.events.push({ type: "recall", hero: h });
    return true;
  };

  Game.prototype.heroStats = function (h) {
    var def = this.heroDefs[h.id], L = this.data.heroLevels;
    var mult = 1 + L.damagePerLevel * (h.level - 1);
    var stats = {
      damage: def.damage * mult,
      interval: def.interval,
      range: def.range + L.rangePerLevel * (h.level - 1),
      buff: h.buff || 0
    };
    if (def.aura) stats.auraRange = def.aura.range + L.rangePerLevel * (h.level - 1);
    if (def.aura) stats.auraBonus = def.aura.damageBonus + def.aura.bonusPerLevel * (h.level - 1);
    stats.dps = stats.damage * (1 + stats.buff) / stats.interval;
    return stats;
  };

  Game.prototype.earlyBonus = function () {
    if (this.phase !== "prep" || this.prepTimer === null) return 0;
    return Math.ceil(this.prepTimer) * this.data.economy.earlyCallGoldPerSec;
  };

  Game.prototype.startWave = function () {
    if (this.phase !== "prep" || this.result || this.waveIndex >= this.totalWaves()) return false;
    var bonus = this.earlyBonus();
    if (bonus > 0) { this.gold += bonus; this.events.push({ type: "earlyBonus", gold: bonus }); }
    var wave = this.data.waves[this.waveIndex];
    this.waveIndex++;
    this.phase = "wave";
    this.prepTimer = null;
    this.waveTime = 0;
    var q = [], pathCount = this.paths.length, n = 0;
    wave.groups.forEach(function (g) {
      for (var i = 0; i < g[1]; i++) q.push({ t: g[3] + i * g[2], enemy: g[0], path: (n++) % pathCount });
    });
    q.sort(function (a, b) { return a.t - b.t; });
    this.spawnQueue = q;
    this.curLog = {
      wave: this.waveIndex, goldStart: this.gold, livesStart: this.lives, livesLost: 0, moves: 0,
      heroes: this.heroes.map(function (h) { return h.id + " Lv" + h.level + " @" + h.tx + "," + h.ty; })
    };
    this.events.push({ type: "waveStart", wave: this.waveIndex });
    return true;
  };

  Game.prototype.spawn = function (s) {
    var def = this.data.enemies[s.enemy];
    var hp = def.hp * Math.pow(this.data.economy.enemyHpGrowthPerWave, this.waveIndex - 1);
    var path = def.flying ? this.flyPath : this.paths[s.path];
    var e = {
      uid: this.uid++, type: s.enemy, hp: hp, maxHp: hp, speed: def.speed, armor: def.armor,
      reward: def.reward, lifeDamage: def.lifeDamage, flying: def.flying,
      path: path, d: 0, x: path.pts[0].x, y: path.pts[0].y, dirX: 1, dirY: 0,
      slowAmt: 0, slowUntil: 0, dead: false
    };
    this.enemies.push(e);
    this.events.push({ type: "spawn", enemy: e });
  };

  Game.prototype.damage = function (e, dmg, opts) {
    if (e.dead) return;
    var eff = opts.pierce ? dmg : Math.max(1, dmg - e.armor);
    e.hp -= eff;
    if (opts.slow) {
      e.slowAmt = Math.max(e.slowUntil > this.time ? e.slowAmt : 0, opts.slow);
      e.slowUntil = this.time + opts.slowDuration;
    }
    if (e.hp <= 0) {
      e.dead = true;
      this.gold += e.reward;
      this.events.push({ type: "kill", enemy: e, gold: e.reward });
    }
  };

  Game.prototype.pickTarget = function (h, def, range) {
    var hx = h.tx + 0.5, hy = h.ty + 0.5, best = null, bestScore = -Infinity;
    for (var i = 0; i < this.enemies.length; i++) {
      var e = this.enemies[i];
      if (e.dead || (e.flying && !def.air)) continue;
      if (dist(hx, hy, e.x, e.y) > range) continue;
      var score = def.target === "strongest" ? e.hp : -(e.path.total - e.d);
      if (score > bestScore) { bestScore = score; best = e; }
    }
    return best;
  };

  Game.prototype.update = function (dt) {
    if (this.result) return;
    this.time += dt;
    var eco = this.data.economy, i, j;

    if (this.phase === "prep" && this.prepTimer !== null) {
      this.prepTimer -= dt;
      if (this.prepTimer <= 0) { this.prepTimer = 0; this.startWave(); }
    }

    if (this.phase === "wave") {
      this.waveTime += dt;
      while (this.spawnQueue.length && this.spawnQueue[0].t <= this.waveTime) this.spawn(this.spawnQueue.shift());
    }

    // 적 이동
    for (i = 0; i < this.enemies.length; i++) {
      var e = this.enemies[i];
      if (e.dead) continue;
      var slow = e.slowUntil > this.time ? e.slowAmt : 0;
      e.d += e.speed * (1 - slow) * dt;
      var p = pointAt(e.path, e.d);
      e.x = p.x; e.y = p.y; e.dirX = p.dx; e.dirY = p.dy;
      if (e.d >= e.path.total) {
        e.dead = true;
        e.leaked = true;
        this.lives = Math.max(0, this.lives - e.lifeDamage);
        if (this.curLog) this.curLog.livesLost += e.lifeDamage;
        this.events.push({ type: "leak", enemy: e });
      }
    }

    // 응원단 버프 계산
    for (i = 0; i < this.heroes.length; i++) this.heroes[i].buff = 0;
    for (i = 0; i < this.heroes.length; i++) {
      var b = this.heroes[i], bdef = this.heroDefs[b.id];
      if (!bdef.aura || b.lifted) continue;
      var bs = this.heroStats(b);
      for (j = 0; j < this.heroes.length; j++) {
        var o = this.heroes[j];
        if (o === b) continue;
        if (dist(b.tx, b.ty, o.tx, o.ty) <= bs.auraRange + 0.01) o.buff = Math.max(o.buff, bs.auraBonus);
      }
    }

    // 영웅 공격
    for (i = 0; i < this.heroes.length; i++) {
      var h = this.heroes[i];
      h.cd -= dt;
      if (h.lifted || h.cd > 0) continue;
      var def = this.heroDefs[h.id], st = this.heroStats(h);
      var t = this.pickTarget(h, def, st.range);
      if (!t) { h.cd = 0; continue; }
      h.cd = st.interval;
      h.aim = Math.atan2(t.x - (h.tx + 0.5), t.y - (h.ty + 0.5));
      var pr = {
        uid: this.uid++, kind: def.projectile, heroId: h.id, target: t,
        x: h.tx + 0.5, y: h.ty + 0.5, sx: h.tx + 0.5, sy: h.ty + 0.5, tx: t.x, ty: t.y,
        speed: def.projectileSpeed, dmg: st.damage * (1 + h.buff),
        splash: def.splash || 0, air: def.air, pierce: !!def.pierce,
        slow: def.slow || 0, slowDuration: def.slowDuration || 0, done: false
      };
      this.projectiles.push(pr);
      this.events.push({ type: "shot", hero: h, projectile: pr });
    }

    // 투사체
    for (i = 0; i < this.projectiles.length; i++) {
      var q = this.projectiles[i];
      if (!q.target.dead) { q.tx = q.target.x; q.ty = q.target.y; }
      var dx = q.tx - q.x, dy = q.ty - q.y, dd = Math.sqrt(dx * dx + dy * dy), step = q.speed * dt;
      if (dd <= step) {
        q.x = q.tx; q.y = q.ty; q.done = true;
        if (q.splash > 0) {
          for (j = 0; j < this.enemies.length; j++) {
            var se = this.enemies[j];
            if (se.dead || (se.flying && !q.air)) continue;
            if (dist(se.x, se.y, q.x, q.y) <= q.splash) this.damage(se, q.dmg, q);
          }
          this.events.push({ type: "explode", x: q.x, y: q.y, r: q.splash });
        } else if (!q.target.dead) {
          this.damage(q.target, q.dmg, q);
          this.events.push({ type: "hit", projectile: q });
        }
      } else {
        q.x += dx / dd * step; q.y += dy / dd * step;
      }
    }
    this.projectiles = this.projectiles.filter(function (q) { return !q.done; });
    this.enemies = this.enemies.filter(function (e) { return !e.dead; });

    if (this.lives <= 0) {
      this.finishLog();
      this.result = { win: false, stars: 0 };
      this.events.push({ type: "end", result: this.result });
      return;
    }

    if (this.phase === "wave" && this.spawnQueue.length === 0 && this.enemies.length === 0) {
      var bonus = eco.clearBonusBase + this.waveIndex * eco.clearBonusPerWave;
      this.gold += bonus;
      this.events.push({ type: "waveClear", wave: this.waveIndex, gold: bonus });
      this.finishLog();
      if (this.waveIndex >= this.totalWaves()) {
        var stars = this.lives >= eco.lives ? 3 : this.lives >= 10 ? 2 : 1;
        this.result = { win: true, stars: stars };
        this.events.push({ type: "end", result: this.result });
      } else {
        this.phase = "prep";
        this.prepTimer = eco.prepTime;
      }
    }
  };

  Game.prototype.finishLog = function () {
    if (!this.curLog) return;
    this.curLog.goldEnd = this.gold;
    this.curLog.livesEnd = this.lives;
    this.log.push(this.curLog);
    this.curLog = null;
  };

  Game.prototype.drainEvents = function () {
    var ev = this.events;
    this.events = [];
    return ev;
  };

  Game.prototype.logText = function () {
    var lines = ["맵: " + this.map.name + " | 결과: " + (this.result ? (this.result.win ? "승리 ★" + this.result.stars : "패배") : "진행 중") +
      " | 총 재배치: " + this.moves];
    lines.push("웨이브\t시작골드\t시작생명\t잃은생명\t재배치\t영웅");
    this.log.forEach(function (l) {
      lines.push([l.wave, l.goldStart, l.livesStart, l.livesLost, l.moves, l.heroes.join(" / ")].join("\t"));
    });
    return lines.join("\n");
  };

  return { Game: Game, pointAt: pointAt, dist: dist };
});
