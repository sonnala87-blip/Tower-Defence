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
  function assign(a) {
    for (var i = 1; i < arguments.length; i++) {
      var b = arguments[i];
      if (b) for (var k in b) if (Object.prototype.hasOwnProperty.call(b, k)) a[k] = b[k];
    }
    return a;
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
    if (d <= 0) {
      var a0 = path.pts[0], b0 = path.pts[1], l0 = path.segs[0] || 1;
      return { x: a0.x, y: a0.y, dx: (b0.x - a0.x) / l0, dy: (b0.y - a0.y) / l0 };
    }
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

  // ======================================================================
  function Game(data, mapId) {
    var self = this;
    this.data = data;
    this.map = data.maps.filter(function (m) { return m.id === mapId; })[0] || data.maps[0];
    this.cols = data.grid.cols;
    this.rows = data.grid.rows;
    this.paths = this.map.paths.map(buildPath);

    this.pathSet = {};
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

    // 길 위 표본점 (집결지, 메테오 운석 위치 등에 사용). 보드 밖은 제외
    this.pathSamples = [];
    this.paths.forEach(function (p, pi) {
      for (var d = 0; d <= p.total; d += 0.25) {
        var pt = pointAt(p, d);
        if (pt.x > 0 && pt.y > 0 && pt.x < self.cols && pt.y < self.rows) self.pathSamples.push({ x: pt.x, y: pt.y, path: pi, d: d });
      }
    });

    var eco = data.economy;
    this.gold = eco.startGold;
    this.lives = eco.lives;
    this.waveIndex = 0;
    this.phase = "prep";
    this.prepTimer = null;
    this.towers = [];
    this.units = [];
    this.enemies = [];
    this.projectiles = [];
    this.zones = [];
    this.pending = [];
    this.spawnQueue = [];
    this.waveTime = 0;
    this.time = 0;
    this.events = [];
    this.result = null;
    this.uid = 1;
    this.log = [];
    this.curLog = null;

    // 영웅 고양이: 성 앞 길에서 시작
    var last = this.pathSamples.filter(function (s) { return s.path === 0; });
    var start = last[Math.max(0, last.length - 8)];
    this.duelOpts = { autoHero: false, autoTowers: false }; // 보스전 자동 공격 설정 (고양이 평타, 타워 능력)
    this.cat = this.makeUnit("cat", null, start.x, start.y);
    this.cat.homeX = start.x; this.cat.homeY = start.y;
    this.units.push(this.cat);
  }

  var G = Game.prototype;

  G.totalWaves = function () { return this.data.waves.length; };
  G.isPath = function (tx, ty) { return !!this.pathSet[tx + "," + ty]; };
  G.isBlocked = function (tx, ty) { return !!this.blockedSet[tx + "," + ty]; };
  G.inBounds = function (tx, ty) { return tx >= 0 && ty >= 0 && tx < this.cols && ty < this.rows; };

  G.towerAt = function (tx, ty) {
    for (var i = 0; i < this.towers.length; i++) if (this.towers[i].tx === tx && this.towers[i].ty === ty) return this.towers[i];
    return null;
  };
  G.towerByUid = function (uid) {
    for (var i = 0; i < this.towers.length; i++) if (this.towers[i].uid === uid) return this.towers[i];
    return null;
  };
  G.canBuildAt = function (tx, ty) {
    return this.inBounds(tx, ty) && !this.isPath(tx, ty) && !this.isBlocked(tx, ty) && !this.towerAt(tx, ty);
  };
  G.buildCost = function (type) { return this.data.towers[type].levels[0].cost; };
  G.canAfford = function (type) { return this.gold >= this.buildCost(type); };

  // ---------------- 타워 스탯 ----------------
  G.rawStats = function (t) {
    var base = this.data.towers[t.type];
    var s = assign({}, base);
    delete s.levels; delete s.specials;
    if (t.special) assign(s, this.data.specials[t.special]);
    else assign(s, base.levels[t.level - 1]);
    s.name = t.special ? this.data.specials[t.special].name : base.name;
    return s;
  };

  // 지원 타워 강화: (x, y) 를 반경 안에 둔 지원 타워들의 효과. 같은 종류는 가장 높은 것 하나만
  G.auraAt = function (x, y, selfUid) {
    var a = { atkSpeed: 0, unitArmor: 0, dmg: 0, range: 0, star: 0, magicCdr: 0, regen: 0, respawnCut: 0, gold: 0, haste: false }, self = this;
    for (var i = 0; i < this.towers.length; i++) {
      var sp = this.towers[i];
      if (sp.type !== "support" || sp.uid === selfUid) continue;
      var s = this.rawStats(sp);
      if (dist(sp.x, sp.y, x, y) > s.range + 0.01) continue;
      a.atkSpeed = Math.max(a.atkSpeed, s.atkSpeed || 0);
      a.unitArmor = Math.max(a.unitArmor, s.unitArmor || 0);
      a.dmg = Math.max(a.dmg, s.dmgBonus || 0);
      a.range = Math.max(a.range, s.rangeBonus || 0);
      a.magicCdr = Math.max(a.magicCdr, s.magicCdr || 0);
      a.regen = Math.max(a.regen, s.unitRegen || 0);
      a.respawnCut = Math.max(a.respawnCut, s.respawnCut || 0);
      a.gold = Math.max(a.gold, s.goldBonus || 0);
      if (sp.hasteUntil > this.time) a.haste = true;
      if (s.starDmg) {
        var n = this.towers.filter(function (o) { return o.type !== "support" && dist(sp.x, sp.y, o.x, o.y) <= s.range + 0.01; }).length;
        a.star = Math.max(a.star, Math.min(s.starMax, n * s.starDmg));
      }
    }
    return a;
  };

  G.towerStats = function (t) {
    var s = this.rawStats(t);
    if (t.type === "support" || t.type === "barracks") return s;
    var a = this.auraAt(t.x, t.y, t.uid);
    s.aura = a;
    if (s.interval) s.interval = +(s.interval / (1 + a.atkSpeed) / (a.haste ? 2 : 1)).toFixed(3);
    if (s.damage) s.damage = s.damage * (1 + a.dmg + a.star);
    if (s.range && a.range) s.range = +(s.range * (1 + a.range)).toFixed(2);
    if (s.ability && t.type === "magic" && a.magicCdr) { s.ability = assign({}, s.ability); s.ability.cooldown = Math.round(s.ability.cooldown * (1 - a.magicCdr)); }
    return s;
  };

  // 다음 업그레이드: 1→2→3 단계, 3단계에서 특화 선택
  G.upgradeInfo = function (t) {
    if (t.special) return null;
    var base = this.data.towers[t.type];
    if (t.level < 3) return { kind: "level", cost: base.levels[t.level].cost };
    var self = this;
    return {
      kind: "special",
      options: base.specials.map(function (id) {
        var sp = self.data.specials[id];
        return { id: id, name: sp.name, cost: sp.cost, desc: sp.desc, ability: sp.ability || null, color: sp.color };
      })
    };
  };

  G.build = function (type, tx, ty) {
    if (this.result || !this.canBuildAt(tx, ty) || !this.canAfford(type)) return null;
    var cost = this.buildCost(type);
    var t = {
      uid: this.uid++, type: type, tx: tx, ty: ty, x: tx + 0.5, y: ty + 0.5, level: 1, special: null,
      cd: 0, abilityCd: 3, healCd: 0, invested: cost, aim: 0, units: [], traps: [], trapKey: "", hasteUntil: 0, blessWave: 0
    };
    this.gold -= cost;
    this.towers.push(t);
    if (type === "barracks") { t.rally = this.findRally(t); this.syncBarracks(t, false); }
    this.events.push({ type: "build", tower: t });
    return t;
  };

  G.upgrade = function (uid) {
    var t = this.towerByUid(uid);
    if (!t || this.result) return false;
    var info = this.upgradeInfo(t);
    if (!info || info.kind !== "level" || this.gold < info.cost) return false;
    this.gold -= info.cost;
    t.invested += info.cost;
    t.level++;
    if (t.type === "barracks") this.syncBarracks(t, true);
    this.events.push({ type: "upgrade", tower: t });
    return true;
  };

  G.specialize = function (uid, specialId) {
    var t = this.towerByUid(uid);
    if (!t || this.result) return false;
    var info = this.upgradeInfo(t);
    if (!info || info.kind !== "special") return false;
    var opt = info.options.filter(function (o) { return o.id === specialId; })[0];
    if (!opt || this.gold < opt.cost) return false;
    this.gold -= opt.cost;
    t.invested += opt.cost;
    t.special = specialId;
    t.abilityCd = 2;
    if (t.type === "barracks") this.syncBarracks(t, true);
    this.events.push({ type: "upgrade", tower: t, special: true });
    return true;
  };

  G.sellValue = function (t) { return Math.floor(t.invested * this.data.economy.sellRefund); };

  G.sell = function (uid) {
    var t = this.towerByUid(uid);
    if (!t || this.result) return false;
    this.gold += this.sellValue(t);
    var self = this;
    t.units.forEach(function (u) { self.killUnit(u, true); });
    this.towers.splice(this.towers.indexOf(t), 1);
    this.events.push({ type: "sell", tower: t });
    return true;
  };

  // ---------------- 병영 / 유닛 ----------------
  G.findRally = function (t) {
    var range = this.data.towers.barracks.rallyRange, best = null, bd = Infinity;
    this.pathSamples.forEach(function (s) {
      var d = dist(t.x, t.y, s.x, s.y);
      if (d < bd) { bd = d; best = s; }
    });
    return { x: best.x, y: best.y, inRange: bd <= range };
  };

  G.barracksUnitInfo = function (t) {
    if (t.special) { var sp = this.data.specials[t.special]; return { unit: sp.unit, count: sp.count }; }
    var lv = this.data.towers.barracks.levels[t.level - 1];
    return { unit: lv.unit, count: lv.count };
  };

  var FORMATION = [[0, 0], [-0.28, 0.22], [0.28, 0.22], [0, -0.3]];

  G.syncBarracks = function (t, upgraded) {
    var info = this.barracksUnitInfo(t), self = this;
    // 기존 유닛은 새 병종으로 교체 (현재 위치 유지, 체력 회복)
    var old = t.units.slice();
    t.units = [];
    for (var i = 0; i < info.count; i++) {
      var prev = old[i];
      var sx = prev && !prev.dead ? prev.x : t.x, sy = prev && !prev.dead ? prev.y : t.y;
      var u = this.makeUnit(info.unit, t.uid, sx, sy);
      u.slot = i;
      u.moving = !prev || prev.dead || prev.moving; // 새로 나온 병사는 집결지에 먼저 도착한 뒤 싸움
      u.homeX = t.rally.x + FORMATION[i][0];
      u.homeY = t.rally.y + FORMATION[i][1];
      if (prev && prev.dead) { u.dead = true; u.respawnAt = prev.respawnAt; }
      t.units.push(u);
      this.units.push(u);
    }
    old.forEach(function (u) { self.killUnit(u, true); });
  };

  // 집결지(웨이 포인트) 옮기기: 병영 사거리 안, 걸을 수 있는 땅
  G.canRallyAt = function (t, x, y) {
    var tx = Math.floor(x), ty = Math.floor(y);
    return !!t && t.type === "barracks" && this.inBounds(tx, ty) && !this.isBlocked(tx, ty) && !this.towerAt(tx, ty) &&
      dist(t.x, t.y, x, y) <= this.data.towers.barracks.rallyRange;
  };
  G.setRally = function (uid, x, y) {
    var t = this.towerByUid(uid);
    if (this.result || !this.canRallyAt(t, x, y)) return false;
    t.rally = { x: x, y: y, inRange: true, manual: true };
    t.units.forEach(function (u) {
      u.homeX = x + FORMATION[u.slot][0]; u.homeY = y + FORMATION[u.slot][1];
      u.engaged.forEach(function (e) { if (e.blockedBy === u) e.blockedBy = null; });
      u.engaged = [];
      u.moving = true; // 새 집결지에 먼저 도착
    });
    this.events.push({ type: "rally", tower: t, x: x, y: y });
    return true;
  };

  G.makeUnit = function (kind, ownerUid, x, y) {
    var def = this.data.units[kind];
    return {
      uid: this.uid++, kind: kind, def: def, owner: ownerUid, x: x, y: y, homeX: x, homeY: y,
      hp: def.hp, maxHp: def.hp, cd: 0, engaged: [], dead: false, respawnAt: 0, healCd: 0, facing: 0, removed: false
    };
  };

  G.killUnit = function (u, remove) {
    var self = this;
    u.engaged.forEach(function (e) { if (e.blockedBy === u) e.blockedBy = null; });
    u.engaged = [];
    if (remove) {
      u.removed = true;
      var i = this.units.indexOf(u);
      if (i >= 0) this.units.splice(i, 1);
      return;
    }
    u.dead = true;
    u.hp = 0;
    var respawn = u.kind === "cat" ? u.def.respawn : this.data.towers.barracks.respawn;
    var owner = u.owner != null ? this.towerByUid(u.owner) : null;
    if (owner) respawn *= 1 - this.auraAt(owner.x, owner.y).respawnCut; // 치료소: 부활 시간 단축
    u.respawnAt = this.time + respawn;
    self.events.push({ type: "unitDeath", unit: u });
  };

  // 영웅 고양이 이동: 언제든, 쿨타임 없음
  G.moveCat = function (x, y) {
    if (this.result) return false;
    var tx = Math.floor(x), ty = Math.floor(y);
    if (!this.inBounds(tx, ty) || this.isBlocked(tx, ty) || this.towerAt(tx, ty)) return false;
    var c = this.cat;
    c.homeX = x; c.homeY = y;
    c.engaged.forEach(function (e) { if (e.blockedBy === c) e.blockedBy = null; });
    c.engaged = [];
    c.moving = true;
    this.events.push({ type: "catMove", x: x, y: y });
    return true;
  };

  // ---------------- 웨이브 ----------------
  G.earlyBonus = function () {
    if (this.phase !== "prep" || this.prepTimer === null) return 0;
    return Math.ceil(this.prepTimer) * this.data.economy.earlyCallGoldPerSec;
  };

  G.startWave = function () {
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
    var self = this;
    this.curLog = {
      wave: this.waveIndex, goldStart: this.gold, livesStart: this.lives, livesLost: 0,
      towers: this.towers.map(function (t) { return (t.special || t.type) + (t.special ? "" : " Lv" + t.level); }),
      catDeaths: 0
    };
    this.events.push({ type: "waveStart", wave: this.waveIndex });
    // 생선 가게: 웨이브 시작마다 골드
    var fishGold = 0;
    this.towers.forEach(function (t) { if (t.special === "fish") fishGold += self.data.specials.fish.waveGold; });
    if (fishGold) { this.gold += fishGold; this.events.push({ type: "fishGold", gold: fishGold }); }
    return true;
  };

  G.spawn = function (s) {
    var def = this.data.enemies[s.enemy];
    var hp = def.hp * Math.pow(this.data.economy.enemyHpGrowthPerWave, this.waveIndex - 1);
    var path = this.paths[s.path]; // 공중 유닛도 정해진 길을 따라 이동 (길막기만 무시)
    var e = {
      uid: this.uid++, type: s.enemy, def: def, hp: hp, maxHp: hp, speed: def.speed, armor: def.armor,
      reward: def.reward, lifeDamage: def.lifeDamage, flying: def.flying, boss: !!def.boss,
      path: path, d: 0, x: path.pts[0].x, y: path.pts[0].y, dirX: 1, dirY: 0,
      blockedBy: null, atkCd: 0.5, dead: false,
      slowAmt: 0, slowUntil: 0, stunUntil: 0, frozenUntil: 0,
      burnUntil: 0, burnRate: 0, vuln: 0, vulnUntil: 0, expose: 0, exposeUntil: 0,
      shred: 0, shredUntil: 0, heldUntil: 0, holdX: 0, holdY: 0
    };
    this.enemies.push(e);
    this.events.push({ type: "spawn", enemy: e });
  };

  // ---------------- 피해 ----------------
  G.effArmor = function (e) { return Math.max(0, e.armor - (e.shredUntil > this.time ? e.shred : 0)); };
  G.dmgMult = function (e) {
    var d = this.duel, stag = d && d.boss === e && d.staggerUntil > d.t ? this.data.duel.staggerBonus : 0;
    return 1 + (e.vulnUntil > this.time ? e.vuln : 0) + (e.exposeUntil > this.time ? e.expose : 0) + (e.markUntil > this.time ? e.mark : 0) + stag;
  };

  G.damage = function (e, amount, type, opts) {
    if (e.dead) return 0;
    var amt = type === "physical" ? Math.max(1, amount - this.effArmor(e)) : amount;
    amt *= this.dmgMult(e);
    e.hp -= amt;
    if (opts && opts.execute && !e.boss && e.hp > 0 && e.hp <= e.maxHp * opts.execute) {
      e.hp = 0;
      this.events.push({ type: "execute", enemy: e });
    }
    if (e.hp <= 0) this.killEnemy(e);
    return amt;
  };

  G.killEnemy = function (e) {
    if (e.dead) return;
    e.dead = true;
    var gold = e.reward, mult = 1 + this.auraAt(e.x, e.y).gold, self = this;
    // 생선 가게 ★ 축복: 반경 안 처치 골드 2배
    this.towers.forEach(function (t) {
      if (t.special !== "fish" || !(t.blessUntil > self.time)) return;
      var s = self.rawStats(t);
      if (dist(t.x, t.y, e.x, e.y) <= s.range + 0.01) mult = Math.max(mult, (1 + s.goldBonus) * s.ability.goldMult);
    });
    gold = Math.round(gold * mult);
    this.gold += gold;
    if (e.blockedBy) this.release(e);
    this.events.push({ type: "kill", enemy: e, gold: gold });
  };

  // 아군 유닛이 피해를 받음: 지원 타워 방어력 + 보호막 먼저 깎임
  G.unitArmor = function (u) { return (u.def.armor || 0) + this.auraAt(u.x, u.y).unitArmor; };
  G.hurtUnit = function (u, amount) {
    if (u.shield > 0 && u.shieldUntil > this.time) {
      var take = Math.min(u.shield, amount);
      u.shield -= take; amount -= take;
    }
    u.hp -= amount;
    return amount;
  };

  G.release = function (e) {
    var u = e.blockedBy;
    if (u) { var i = u.engaged.indexOf(e); if (i >= 0) u.engaged.splice(i, 1); }
    e.blockedBy = null;
  };

  G.stun = function (e, dur, frozen) {
    e.stunUntil = Math.max(e.stunUntil, this.time + dur);
    if (frozen) e.frozenUntil = Math.max(e.frozenUntil, this.time + dur);
  };

  G.enemiesNear = function (x, y, r, air) {
    var out = [];
    for (var i = 0; i < this.enemies.length; i++) {
      var e = this.enemies[i];
      if (e.dead || (e.flying && !air)) continue;
      if (dist(x, y, e.x, e.y) <= r) out.push(e);
    }
    return out;
  };

  G.areaDamage = function (x, y, r, amount, type, air, extra) {
    var list = this.enemiesNear(x, y, r, air), self = this;
    list.forEach(function (e) { self.applyHit(e, amount, type, extra); });
    return list;
  };

  // 피해 + 부가 효과
  G.applyHit = function (e, amount, type, fx) {
    fx = fx || {};
    if (fx.stun) this.stun(e, fx.stun);
    if (fx.armorShred) { e.shred = Math.max(e.shredUntil > this.time ? e.shred : 0, fx.armorShred); e.shredUntil = this.time + fx.shredDuration; }
    if (fx.curse) {
      e.slowAmt = Math.max(e.slowUntil > this.time ? e.slowAmt : 0, fx.curse.slow); e.slowUntil = this.time + fx.curse.duration;
      e.vuln = fx.curse.vuln; e.vulnUntil = this.time + fx.curse.duration;
    }
    this.damage(e, amount, type, fx);
  };

  // 적이 가장 많이 모인 지점 (사거리 안)
  G.densest = function (cx, cy, range, r, air) {
    var list = this.enemiesNear(cx, cy, range, air);
    var best = null, bn = 0, self = this;
    list.forEach(function (e) {
      var n = self.enemiesNear(e.x, e.y, r, air).length;
      if (n > bn) { bn = n; best = e; }
    });
    return best ? { x: best.x, y: best.y, n: bn } : null;
  };

  G.pickTargets = function (x, y, range, air, mode, count) {
    var list = this.enemiesNear(x, y, range, air);
    if (!list.length) return [];
    list.sort(mode === "strongest"
      ? function (a, b) { return b.hp - a.hp; }
      : function (a, b) { return (a.path.total - a.d) - (b.path.total - b.d); });
    return list.slice(0, count || 1);
  };

  // ---------------- 타워 동작 ----------------
  G.updateTower = function (t, dt) {
    var s = this.towerStats(t);
    if (t.type === "barracks") return this.updateBarracks(t, s, dt);
    if (t.type === "trap") { this.updateTraps(t, s, dt); this.tickAbility(t, s, dt); return; }
    if (t.type === "support") { this.tickAbility(t, s, dt); return; }

    t.cd -= dt;
    if (t.cd <= 0) {
      var targets = this.pickTargets(t.x, t.y, s.range, s.air, s.target, s.multishot || 1);
      if (targets.length) {
        t.cd = s.interval;
        t.aim = Math.atan2(targets[0].x - t.x, targets[0].y - t.y);
        var self = this;
        if (s.projectile === "beam") this.fireBeam(t, s, targets[0]);
        else if (s.projectile === "torrent") this.fireTorrent(t, s, targets[0]);
        else targets.forEach(function (target) { self.fireProjectile(t, s, target); });
      } else t.cd = 0;
    }

    if (s.heal) {
      t.healCd -= dt;
      if (t.healCd <= 0) {
        t.healCd = s.heal.interval;
        var healed = [];
        this.units.forEach(function (u) {
          if (!u.dead && u.kind !== "rock" && u.hp < u.maxHp && dist(t.x, t.y, u.x, u.y) <= s.range) {
            u.hp = Math.min(u.maxHp, u.hp + s.heal.amount);
            healed.push(u);
          }
        });
        if (healed.length) this.events.push({ type: "heal", tower: t, units: healed });
      }
    }

    this.tickAbility(t, s, dt);
  };

  G.tickAbility = function (t, s, dt) {
    if (!s.ability) return;
    t.abilityCd -= dt;
    // 보스전 중 보스 근처 타워는 능력을 아껴 둔다 (플레이어가 직접 발동)
    var held = this.duel && dist(t.x, t.y, this.duel.boss.x, this.duel.boss.y) <= s.range + 0.3;
    if (t.abilityCd <= 0 && !held && this.castAbility(t, s, s.ability)) t.abilityCd = s.ability.cooldown;
    else if (t.abilityCd < 0) t.abilityCd = 0;
  };

  // ---------------- 함정 타워 ----------------
  // 사거리 안 길 위에 덫을 고르게 깐다 (서로 0.8칸 이상 떨어지게, 타워에 가까운 곳부터)
  G.layTraps = function (t, s) {
    var cand = this.pathSamples.filter(function (p) { return dist(t.x, t.y, p.x, p.y) <= s.range; });
    cand.sort(function (a, b) { return a.path - b.path || a.d - b.d; });
    var picked = [], n = s.traps, gap = 0.8;
    // 길을 따라 고르게: 후보 목록을 n 등분해서 각 구간 가운데부터 고름
    for (var k = 0; k < n && cand.length; k++) {
      var idx = Math.floor((k + 0.5) / n * cand.length);
      for (var j = 0; j < cand.length; j++) {
        var c = cand[(idx + j) % cand.length];
        if (picked.every(function (p) { return dist(p.x, p.y, c.x, c.y) >= gap; })) { picked.push(c); break; }
      }
    }
    var old = t.traps || [];
    t.traps = picked.map(function (p, i) { return { id: i, x: p.x, y: p.y, readyAt: old[i] ? old[i].readyAt : 0 }; });
    t.trapKey = t.level + ":" + (t.special || "");
    this.events.push({ type: "traps", tower: t });
  };

  G.updateTraps = function (t, s, dt) {
    if (t.trapKey !== t.level + ":" + (t.special || "")) this.layTraps(t, s);
    var self = this, r = s.trapRadius || 0.4;
    t.traps.forEach(function (tr) {
      if (tr.readyAt > self.time) return;
      var list = self.enemiesNear(tr.x, tr.y, r, !!s.catchAir);
      if (!list.length) return;
      self.springTrap(t, s, tr, s.multi ? list : [list[0]]);
    });
  };

  G.isRat = function (e) { return !!e.def.rat; };

  // 덫 발동
  G.springTrap = function (t, s, tr, list) {
    var self = this;
    tr.readyAt = this.time + s.rearm;
    t.aim = Math.atan2(tr.x - t.x, tr.y - t.y);
    if (s.splash) {
      list = this.enemiesNear(tr.x, tr.y, s.splash, false);
      this.events.push({ type: "explode", x: tr.x, y: tr.y, r: s.splash, color: 0xff7043 });
    }
    list.forEach(function (e) {
      var dmg = s.damage, stop = s.stop || 0;
      if (s.ratStop) { if (self.isRat(e)) { stop = s.ratStop; dmg = s.ratDamage; e.eatingUntil = self.time + s.ratStop; } }
      if (stop && !e.boss) self.stun(e, stop);
      else if (stop && e.boss) self.stun(e, stop * 0.4);
      if (s.slow) { e.slowAmt = Math.max(e.slowUntil > self.time ? e.slowAmt : 0, s.slow.amount); e.slowUntil = self.time + s.slow.duration; }
      if (s.root && s.root.types.indexOf(e.type) >= 0) self.stun(e, s.root.duration);
      if (s.catchAir && e.flying) self.groundEnemy(e, s.ground);
      if (s.knock && !e.boss && !e.def.armor && !e.flying) {
        if (e.blockedBy) self.release(e);
        e.d = Math.max(0, e.d - s.knock);
      }
      self.applyHit(e, dmg, s.dmgType || "physical", { armorShred: s.armorShred, shredDuration: s.shredDuration });
    });
    this.events.push({ type: "trap", tower: t, trap: tr, special: t.special, x: tr.x, y: tr.y });
  };

  // 공중 적을 잠시 땅으로 떨어뜨림 (그물): 그동안 지상 적처럼 맞고 막힘
  G.groundEnemy = function (e, dur) {
    if (!e.def.flying) return;
    e.flying = false;
    e.groundedUntil = Math.max(e.groundedUntil || 0, this.time + dur);
    this.stun(e, Math.min(1, dur));
  };

  G.fireProjectile = function (t, s, target) {
    var p = {
      uid: this.uid++, kind: s.projectile, color: s.color, towerUid: t.uid, target: target,
      x: t.x, y: t.y, sx: t.x, sy: t.y, tx: target.x, ty: target.y, h0: 1.1,
      speed: s.projectileSpeed || 9, dmg: s.damage, dmgType: s.dmgType, splash: s.splash || 0,
      splashHitsAir: !!s.splashHitsAir || !!s.air, stats: s, done: false
    };
    this.projectiles.push(p);
    this.events.push({ type: "shot", tower: t, projectile: p });
  };

  G.fireBeam = function (t, s, first) {
    var hit = [first], pts = [{ x: t.x, y: t.y }, { x: first.x, y: first.y }];
    var cur = first;
    while (hit.length < s.chain) {
      var next = null, nd = 1.6;
      for (var i = 0; i < this.enemies.length; i++) {
        var e = this.enemies[i];
        if (e.dead || hit.indexOf(e) >= 0) continue;
        var d = dist(cur.x, cur.y, e.x, e.y);
        if (d < nd) { nd = d; next = e; }
      }
      if (!next) break;
      hit.push(next); pts.push({ x: next.x, y: next.y });
      cur = next;
    }
    var self = this;
    this.events.push({ type: "beam", tower: t, pts: pts, color: s.color, flyH: hit.map(function (e) { return e.flying; }) });
    hit.forEach(function (e, i) { self.damage(e, s.damage * Math.pow(s.chainFalloff, i), "magic"); });
  };

  // 물줄기: 대상과, 대상 뒤쪽 길(밀려나는 구간)에 있는 적 모두 3칸 밀침
  G.fireTorrent = function (t, s, target) {
    var path = target.path, d0 = target.d, d1 = Math.max(0, d0 - s.push);
    var sweep = [];
    for (var d = d1; d <= d0 + 0.3; d += 0.25) sweep.push(pointAt(path, d));
    var self = this, pushed = [];
    this.enemies.forEach(function (e) {
      if (e.dead || e.boss && e !== target) return;
      if (e.flying !== target.flying) return;
      var near = e === target || sweep.some(function (p) { return dist(p.x, p.y, e.x, e.y) <= s.pushWidth; });
      if (!near) return;
      pushed.push(e);
    });
    pushed.forEach(function (e) {
      if (e.blockedBy) self.release(e);
      e.d = Math.max(0, e.d - (e.boss ? s.push * 0.4 : s.push));
      var p = pointAt(e.path, e.d);
      e.x = p.x; e.y = p.y;
    });
    this.events.push({ type: "torrent", tower: t, from: { x: target.x, y: target.y }, pts: sweep, count: pushed.length });
    pushed.forEach(function (e) { self.damage(e, e === target ? s.damage : s.damage * 0.5, "magic"); });
  };

  G.impact = function (p) {
    var s = p.stats;
    var fx = { stun: s.stun, armorShred: s.armorShred, shredDuration: s.shredDuration, curse: s.curse, execute: s.execute };
    if (p.kind === "fireball") {
      this.zones.push({ uid: this.uid++, kind: "fire", x: p.x, y: p.y, r: s.zone.radius, dps: s.zone.dps, until: this.time + s.zone.duration, burn: s.burn });
      this.events.push({ type: "zone", kind: "fire", x: p.x, y: p.y, r: s.zone.radius, dur: s.zone.duration });
      if (!p.target.dead) this.damage(p.target, p.dmg, "magic");
      return;
    }
    if (p.splash > 0) {
      this.areaDamage(p.x, p.y, p.splash, p.dmg, p.dmgType, p.splashHitsAir, fx);
      this.events.push({ type: "explode", x: p.x, y: p.y, r: p.splash, color: p.kind === "boulder" ? 0xa1887f : 0xffab40 });
    } else if (!p.target.dead) {
      this.applyHit(p.target, p.dmg, p.dmgType, fx);
      this.events.push({ type: "hit", projectile: p });
    }
  };

  // ---------------- 특수 기술 ----------------
  // focus: 보스전에서 플레이어가 지정한 대상 (없으면 자동으로 가장 효과적인 곳)
  G.castAbility = function (t, s, a, focus) {
    var self = this, spot, list;
    var F = focus ? { x: focus.x, y: focus.y, n: 1 } : null;
    switch (a.id) {
      case "arrowRain":
        spot = F || this.densest(t.x, t.y, s.range, a.radius, true);
        if (!spot) return false;
        for (var i = 0; i < a.ticks; i++) this.pending.push({ at: this.time + 0.3 + i * 0.35, kind: "area", x: spot.x, y: spot.y, r: a.radius, dmg: a.damage, dmgType: "physical", air: true, fx: {}, vis: "arrows" });
        break;
      case "headshot":
        list = focus ? [focus] : this.pickTargets(t.x, t.y, s.range, true, "strongest", 1);
        if (!list.length) return false;
        spot = { x: list[0].x, y: list[0].y };
        this.events.push({ type: "beam", tower: t, pts: [{ x: t.x, y: t.y }, spot], color: "#ffffff", flyH: [list[0].flying], thick: true });
        this.damage(list[0], a.damage, "magic");
        break;
      case "barrage":
        var cand = this.pathSamples.filter(function (p) { return dist(t.x, t.y, p.x, p.y) <= s.range; });
        if (!cand.length || !this.enemiesNear(t.x, t.y, s.range, false).length) return false;
        var fc = F || this.densest(t.x, t.y, s.range, 1.5, false);
        cand.sort(function (p, q) { return dist(p.x, p.y, fc.x, fc.y) - dist(q.x, q.y, fc.x, fc.y); });
        cand = cand.slice(0, Math.max(a.shells * 2, 8));
        for (var k = 0; k < a.shells; k++) {
          var c = cand[Math.floor(Math.random() * cand.length)];
          this.pending.push({ at: this.time + 0.7 + k * 0.18, kind: "area", x: c.x, y: c.y, r: a.radius, dmg: a.damage, dmgType: "physical", air: true, fx: {}, vis: "shell" });
        }
        spot = fc;
        break;
      case "shockwave":
      case "quake":
        list = this.enemiesNear(t.x, t.y, s.range, false);
        if (!list.length) return false;
        list.forEach(function (e) { self.stun(e, a.stun); self.damage(e, a.damage, a.id === "quake" ? "magic" : "physical"); });
        spot = { x: t.x, y: t.y, r: s.range };
        break;
      case "meteor":
        spot = F || this.densest(t.x, t.y, s.range, a.radius, false);
        if (!spot) return false;
        this.pending.push({ at: this.time + 0.9, kind: "meteor", x: spot.x, y: spot.y, r: a.radius, dmg: a.damage, hits: a.rockHits });
        break;
      case "blizzard":
        spot = F || this.densest(t.x, t.y, s.range, a.radius, true);
        if (!spot) return false;
        this.enemiesNear(spot.x, spot.y, a.radius, true).forEach(function (e) { self.stun(e, a.freeze, true); self.damage(e, a.damage, "magic"); });
        break;
      case "judgment":
        list = focus ? [focus] : this.pickTargets(t.x, t.y, s.range, true, "strongest", 1);
        if (!list.length) return false;
        list[0].expose = a.expose; list[0].exposeUntil = this.time + a.exposeDuration;
        spot = { x: list[0].x, y: list[0].y };
        this.damage(list[0], a.damage, "magic");
        break;
      case "blackhole":
        spot = F || this.densest(t.x, t.y, s.range, a.radius, true);
        if (!spot) return false;
        this.zones.push({ uid: this.uid++, kind: "hole", x: spot.x, y: spot.y, r: a.radius, dps: a.dps, until: this.time + a.duration });
        this.enemiesNear(spot.x, spot.y, a.radius, true).forEach(function (e) {
          if (e.boss) return;
          if (e.blockedBy) self.release(e);
          e.heldUntil = self.time + a.duration; e.holdX = spot.x; e.holdY = spot.y;
        });
        break;
      // ---- 함정 타워 ★ ----
      case "spikeField":
        var spots = (t.traps || []).slice();
        if (!this.enemiesNear(t.x, t.y, s.range + 0.5, false).length || !spots.length) return false;
        if (F) spots.sort(function (p, q) { return dist(p.x, p.y, F.x, F.y) - dist(q.x, q.y, F.x, F.y); });
        spots.slice(0, a.spots).forEach(function (p) {
          self.zones.push({ uid: self.uid++, kind: "spike", x: p.x, y: p.y, r: a.radius, dps: a.dps, until: self.time + a.duration });
          self.events.push({ type: "zone", kind: "spike", x: p.x, y: p.y, r: a.radius, dur: a.duration });
        });
        spot = F || { x: t.x, y: t.y, r: s.range };
        break;
      case "stickyBomb":
        spot = F || this.densest(t.x, t.y, s.range, a.radius, false);
        if (!spot) return false;
        this.enemiesNear(spot.x, spot.y, a.radius, false).forEach(function (e) { self.stun(e, a.stun); });
        break;
      case "skyNet":
        list = this.enemiesNear(t.x, t.y, s.range, true).filter(function (e) { return e.flying; });
        if (!list.length) return false;
        list.forEach(function (e) { self.groundEnemy(e, a.ground); });
        spot = { x: t.x, y: t.y, r: s.range };
        break;
      case "chainPop":
        var armed = (t.traps || []).filter(function (tr) { return self.enemiesNear(tr.x, tr.y, 1.0, false).length; });
        if (!armed.length) return false;
        (t.traps || []).forEach(function (tr) {
          self.springTrap(t, s, tr, self.enemiesNear(tr.x, tr.y, s.splash || 1, false));
          tr.readyAt = self.time; // 터진 자리는 즉시 장전
        });
        spot = { x: t.x, y: t.y, r: s.range };
        break;
      case "cheeseFeast":
        // 큰 치즈: 반경 안 쥐를 모아 붙잡음 (보스는 짧게)
        var rats = this.enemiesNear(t.x, t.y, s.range + a.radius, false).filter(function (e) { return self.isRat(e) || e.boss; });
        if (!rats.length) return false;
        spot = F || this.densest(t.x, t.y, s.range, a.radius, false) || { x: rats[0].x, y: rats[0].y };
        var held = 0;
        this.enemiesNear(spot.x, spot.y, a.radius, false).forEach(function (e) {
          if (e.boss) { self.stun(e, a.bossHold); held++; return; }
          if (!self.isRat(e)) return;
          if (e.blockedBy) self.release(e);
          e.heldUntil = self.time + a.hold; e.holdX = spot.x; e.holdY = spot.y; e.eatingUntil = self.time + a.hold;
          held++;
        });
        if (!held) return false;
        break;
      // ---- 지원 타워 ★ ----
      case "bigCheer":
        if (!this.enemiesNear(t.x, t.y, s.range + 3, true).length) return false;
        t.hasteUntil = this.time + a.duration;
        spot = { x: t.x, y: t.y, r: s.range };
        break;
      case "flare":
        var sr = s.sight || s.range;
        list = this.enemiesNear(t.x, t.y, sr, true);
        if (!list.length) return false;
        list.forEach(function (e) { e.mark = a.vuln; e.markUntil = self.time + a.duration; });
        spot = { x: t.x, y: t.y, r: sr };
        break;
      case "churu":
      case "resonance":
        var allies = this.units.filter(function (u) { return !u.dead && u.kind !== "rock" && dist(t.x, t.y, u.x, u.y) <= s.range + 0.01; });
        var hurt = allies.some(function (u) { return u.hp < u.maxHp * 0.7; });
        var charge = a.id === "resonance" && this.towers.some(function (o) { return o !== t && o.abilityCd > 3 && o.type !== "support" && dist(t.x, t.y, o.x, o.y) <= s.range + 0.01; });
        if (!hurt && !charge) return false;
        if (a.id === "resonance" && !charge) return false;
        if (a.id === "churu") allies.forEach(function (u) {
          u.hp = u.maxHp;
          u.shield = Math.max(u.shieldUntil > self.time ? u.shield : 0, a.shield); u.shieldUntil = self.time + a.shieldTime;
        });
        if (a.id === "resonance") this.towers.forEach(function (o) { if (o !== t && o.type !== "support" && dist(t.x, t.y, o.x, o.y) <= s.range + 0.01) o.abilityCd = 0; });
        if (a.id === "churu" && allies.length) this.events.push({ type: "heal", tower: t, units: allies });
        spot = { x: t.x, y: t.y, r: s.range };
        break;
      case "jackpot":
        if (this.phase !== "wave" || t.blessWave === this.waveIndex || this.enemies.length < 4) return false;
        t.blessWave = this.waveIndex;
        t.blessUntil = this.time + a.duration;
        spot = { x: t.x, y: t.y, r: s.range };
        break;
      default:
        return false;
    }
    this.events.push({ type: "ability", tower: t, id: a.id, name: a.name, x: spot.x, y: spot.y, r: a.radius || spot.r || 1, dur: a.duration || a.freeze || 0 });
    return true;
  };

  G.runPending = function () {
    var self = this, now = this.time;
    var due = this.pending.filter(function (p) { return p.at <= now; });
    if (!due.length) return;
    this.pending = this.pending.filter(function (p) { return p.at > now; });
    due.forEach(function (p) {
      if (p.kind === "area") {
        self.areaDamage(p.x, p.y, p.r, p.dmg, p.dmgType, p.air, p.fx);
        self.events.push({ type: "explode", x: p.x, y: p.y, r: p.r, color: p.vis === "arrows" ? 0xd7ccc8 : 0xffab40 });
      } else if (p.kind === "meteor") {
        self.areaDamage(p.x, p.y, p.r, p.dmg, "magic", false, {});
        self.events.push({ type: "explode", x: p.x, y: p.y, r: p.r, color: 0xff5722, big: true });
        // 운석이 길을 막는다
        var best = null, bd = Infinity;
        self.pathSamples.forEach(function (s) { var d = dist(s.x, s.y, p.x, p.y); if (d < bd) { bd = d; best = s; } });
        var rock = {
          uid: self.uid++, kind: "rock", def: { cap: 99, armor: 0 }, owner: null, x: best.x, y: best.y, homeX: best.x, homeY: best.y,
          hp: p.hits, maxHp: p.hits, cd: 0, engaged: [], dead: false, removed: false
        };
        self.units.push(rock);
        self.events.push({ type: "rock", unit: rock });
      }
    });
  };

  // ---------------- 병영 유닛 / 고양이 ----------------
  G.updateBarracks = function (t, s, dt) {
    var self = this;
    t.units.forEach(function (u) {
      if (u.dead && self.time >= u.respawnAt) {
        u.dead = false; u.hp = u.maxHp; u.x = t.x; u.y = t.y; u.cd = 0; u.moving = true; // 집결지로 먼저
        self.events.push({ type: "respawn", unit: u });
      }
    });
  };

  G.updateUnit = function (u, dt) {
    var self = this, def = u.def;
    if (u.kind === "cat" && u.dead && this.time >= u.respawnAt) {
      u.dead = false; u.hp = u.maxHp; u.x = u.homeX; u.y = u.homeY;
      this.events.push({ type: "respawn", unit: u });
    }
    if (u.dead || u.removed) return;
    if (this.duel && u === this.cat) return; // 보스전 중에는 플레이어가 직접 조작

    // 막고 있던 적 정리
    u.engaged = u.engaged.filter(function (e) { return !e.dead && e.blockedBy === u; });

    if (u.kind === "rock") {
      this.enemiesNear(u.x, u.y, 0.45, false).forEach(function (e) {
        if (!e.blockedBy && e.heldUntil <= self.time) { e.blockedBy = u; u.engaged.push(e); }
      });
      return;
    }

    var guard = def.guard || 1.0;
    var gx = u.homeX, gy = u.homeY;
    // 이동 중인 고양이는 도착할 때까지 새 적을 잡지 않음
    var arrived = dist(u.x, u.y, u.homeX, u.homeY) < 0.15;
    if (u.moving && arrived) u.moving = false;
    if (!u.moving && u.engaged.length < def.cap) {
      var cand = null, cd = Infinity;
      for (var i = 0; i < this.enemies.length; i++) {
        var e = this.enemies[i];
        if (e.dead || e.flying || e.blockedBy || e.heldUntil > this.time) continue;
        var d = dist(gx, gy, e.x, e.y);
        if (d <= guard && d < cd) { cd = d; cand = e; }
      }
      if (cand) { cand.blockedBy = u; u.engaged.push(cand); }
    }

    // 목표: 막고 있는 적 → 없으면 근처에서 다른 병사가 막은 적 지원 → 없으면 집결지
    var target = u.engaged[0] || null;
    if (!target && !u.moving) {
      var bd = guard;
      this.enemies.forEach(function (e) {
        if (e.dead || e.flying) return;
        var d = dist(gx, gy, e.x, e.y);
        if (d <= bd) { bd = d; target = e; }
      });
    }
    var ranged = def.range > 1;
    var mx, my;
    if (target && !ranged) { mx = target.x; my = target.y; }
    else if (target && ranged && target.blockedBy === u) { mx = target.x; my = target.y; }
    else { mx = u.homeX; my = u.homeY; }
    var stopAt = target && (!ranged || target.blockedBy === u) ? 0.32 : 0.02;
    var dd = dist(u.x, u.y, mx, my);
    if (dd > stopAt) {
      var step = Math.min(dd - stopAt, def.speed * dt);
      u.x += (mx - u.x) / dd * step; u.y += (my - u.y) / dd * step;
      u.facing = Math.atan2(mx - u.x, my - u.y);
      u.walking = true;
    } else u.walking = false;

    // 공격
    u.cd -= dt;
    var atk = null;
    if (ranged) {
      atk = target && dist(u.x, u.y, target.x, target.y) <= def.range ? target : null;
      if (!atk) {
        var near = this.enemiesNear(u.x, u.y, def.range, !!def.air);
        atk = near.sort(function (a, b) { return (a.path.total - a.d) - (b.path.total - b.d); })[0] || null;
      }
    } else if (target && dist(u.x, u.y, target.x, target.y) <= def.range + 0.12) atk = target;
    if (atk && u.cd <= 0) {
      u.cd = def.interval;
      u.facing = Math.atan2(atk.x - u.x, atk.y - u.y);
      if (ranged) {
        this.projectiles.push({
          uid: this.uid++, kind: "arrow", color: def.color, target: atk, x: u.x, y: u.y, sx: u.x, sy: u.y, tx: atk.x, ty: atk.y, h0: 0.35,
          speed: 12, dmg: def.damage, dmgType: "physical", splash: 0, stats: {}, done: false
        });
      } else if (def.splash) {
        this.areaDamage(atk.x, atk.y, def.splash, def.damage, "physical", false, {});
      } else this.damage(atk, def.damage, "physical");
      this.events.push({ type: "unitAttack", unit: u, target: atk });
    }
    if (u.cd < 0) u.cd = 0;

    // 성기사 자가 치유, 고양이 회복
    if (def.selfHeal) {
      u.healCd -= dt;
      if (u.healCd <= 0 && u.hp < u.maxHp * def.selfHeal.threshold) {
        u.healCd = def.selfHeal.cooldown;
        u.hp = Math.min(u.maxHp, u.hp + u.maxHp * def.selfHeal.pct);
        this.events.push({ type: "heal", units: [u] });
      }
    }
    if (def.regen && !u.engaged.length && !target) u.hp = Math.min(u.maxHp, u.hp + def.regen * dt);
    var ar = this.auraAt(u.x, u.y).regen; // 치료소
    if (ar && u.hp < u.maxHp) u.hp = Math.min(u.maxHp, u.hp + ar * dt);
  };

  // ---------------- 보스전 (영웅 직접 조작) ----------------
  // 보스가 영웅 고양이와 마주치면 시작. 영웅·보스는 실제 시간, 나머지는 느리게(slow).
  // 끝: 보스 처치(win) / 시간 종료(timeout) / 고양이 쓰러짐(catDown) / 게임 종료(end)
  G.checkDuel = function () {
    var cfg = this.data.duel;
    if (!cfg || this.duel || this.result) return;
    var c = this.cat;
    if (c.dead) return;
    for (var i = 0; i < this.enemies.length; i++) {
      var e = this.enemies[i];
      if (e.boss && !e.dead && !e.flying && (e.duelReadyAt || 0) <= this.time && dist(c.x, c.y, e.x, e.y) <= cfg.triggerRange) {
        this.startDuel(e);
        return;
      }
    }
  };

  G.startDuel = function (boss) {
    var cfg = this.data.duel, c = this.cat;
    c.engaged.forEach(function (e) { if (e !== boss && e.blockedBy === c) e.blockedBy = null; });
    if (boss.blockedBy && boss.blockedBy !== c) this.release(boss);
    boss.blockedBy = c;
    c.engaged = [boss];
    c.moving = false;
    this.duel = {
      boss: boss, t: 0, duration: cfg.duration, slow: cfg.slow, intro: cfg.intro || 0, introTotal: cfg.intro || 0,
      combo: 0, lastAtk: -9, atkReadyAt: 0,
      arena: { x: boss.x, y: boss.y, r: cfg.arenaRadius },
      attacks: [], nextAttack: cfg.firstAttack, attackN: 0, cds: {},
      dir: { x: 0, y: 0 }, moveTo: null, dashUntil: 0, dashX: 0, dashY: 0, dashSpd: 0, dashKind: null, dashHit: [], guardUntil: 0, invulnUntil: 0,
      atkUpUntil: 0, roared: !!boss.roared, cheeseDone: !!boss.cheeseDone, eat: null,
      staggerUntil: 0, catCd: 0, stats: { heroDamage: 0, hits: 0, dodges: 0, towerSkills: 0 }
    };
    this.events.push({ type: "duelStart", boss: boss });
  };

  G.endDuel = function (reason) {
    var d = this.duel;
    if (!d) return;
    var b = d.boss, c = this.cat, cfg = this.data.duel;
    if (!b.dead) {
      if (b.blockedBy === c) b.blockedBy = null;
      b.duelReadyAt = this.time + cfg.retriggerDelay;
    }
    c.engaged = c.engaged.filter(function (e) { return e !== b; });
    c.homeX = c.x; c.homeY = c.y; c.walking = false;
    this.duel = null;
    this.events.push({ type: "duelEnd", reason: reason, boss: b, stats: d.stats });
  };

  // 이동 입력: 방향(키보드·조이스틱, 월드 좌표) 또는 목표 지점(탭)
  G.duelDir = function (dx, dy) {
    var d = this.duel;
    if (!d) return;
    var l = Math.hypot(dx, dy);
    d.dir = l > 1 ? { x: dx / l, y: dy / l } : { x: dx, y: dy };
    if (l > 0.01) d.moveTo = null;
  };
  G.duelMoveTo = function (x, y) {
    if (this.duel) { this.duel.moveTo = { x: x, y: y }; this.duel.dir = { x: 0, y: 0 }; }
  };

  // 평타: 누를 때마다 1타 → 2타 → 3타(강타) 연속기. 보스 쪽으로 살짝 파고들며 벤다
  G.duelAttackState = function () {
    var d = this.duel;
    if (!d) return null;
    var a = this.data.duel.attack;
    return { ready: d.intro <= 0 && d.atkReadyAt <= d.t && !this.cat.dead, next: d.t - d.lastAtk <= a.comboWindow ? (d.combo + 1) % a.combo.length : 0 };
  };
  G.duelAttack = function () {
    var st = this.duelAttackState();
    if (!st || !st.ready) return false;
    var d = this.duel, a = this.data.duel.attack, cfg = this.data.duel, c = this.cat, b = d.boss;
    d.combo = st.next;
    d.lastAtk = d.t;
    d.atkReadyAt = d.t + a.cooldown * (d.combo === a.combo.length - 1 ? 1.6 : 1);
    var dx = b.x - c.x, dy = b.y - c.y, l = Math.hypot(dx, dy) || 1;
    var step = Math.max(0, Math.min(a.lunge, l - cfg.bossBody));
    c.x += dx / l * step; c.y += dy / l * step;
    c.facing = Math.atan2(dx, dy);
    var hit = dist(c.x, c.y, b.x, b.y) <= a.reach, dmg = 0;
    if (hit) {
      dmg = this.damage(b, c.def.damage * cfg.heroDamageMult * a.combo[d.combo] * this.heroAtkMult(), "physical");
      d.stats.heroDamage += dmg;
    }
    this.events.push({ type: "heroAttack", unit: c, target: b, combo: d.combo, last: d.combo === a.combo.length - 1, hit: hit, damage: dmg });
    this.events.push({ type: "unitAttack", unit: c, target: b });
    return true;
  };

  G.duelSkillState = function (id) {
    var d = this.duel, sk = this.data.duel.skills[id];
    if (!d || !sk) return null;
    var left = Math.max(0, (d.cds[id] || 0) - d.t);
    return { id: id, name: sk.name, key: sk.key, cooldown: sk.cooldown, left: left, ready: left <= 0 && !this.cat.dead && d.intro <= 0 };
  };

  // 전투의 함성: 공격 +30%
  G.heroAtkMult = function () {
    var d = this.duel;
    return d && d.atkUpUntil > d.t ? 1 + this.data.duel.skills.roar.attackUp : 1;
  };

  // 돌진(돌진 베기·방패 돌진) 방향: 이동 입력 → 탭 지점 → 보스 쪽
  G.duelAimDir = function (towardBoss) {
    var d = this.duel, c = this.cat, dx = d.dir.x, dy = d.dir.y;
    if (!dx && !dy && d.moveTo) { dx = d.moveTo.x - c.x; dy = d.moveTo.y - c.y; }
    if (!dx && !dy) { dx = towardBoss ? d.boss.x - c.x : c.x - d.boss.x; dy = towardBoss ? d.boss.y - c.y : c.y - d.boss.y; }
    var l = Math.hypot(dx, dy) || 1;
    return { x: dx / l, y: dy / l };
  };

  G.duelSkill = function (id) {
    var d = this.duel, cfg = this.data.duel, sk = cfg.skills[id], c = this.cat, self = this;
    var st = this.duelSkillState(id);
    if (!st || !st.ready) return false;
    d.cds[id] = d.t + sk.cooldown;
    if (id === "spin") {
      var mult = this.heroAtkMult();
      this.enemiesNear(c.x, c.y, sk.radius, false).forEach(function (e) { d.stats.heroDamage += self.damage(e, sk.damage * mult, "physical"); });
    } else if (id === "charge" || id === "dash") {
      // 돌진 베기: 보스 쪽으로 파고들며 벰 / 방패 돌진: 입력 방향(없으면 보스 쪽)으로 방패를 앞세워 돌진
      var dir = this.duelAimDir(true);
      d.dashX = dir.x; d.dashY = dir.y;
      d.dashUntil = d.t + sk.time;
      d.dashSpd = sk.distance / sk.time;
      d.dashKind = id;
      d.dashHit = [];
      if (id === "dash") d.guardUntil = d.t + sk.guard;
      d.moveTo = null;
      c.facing = Math.atan2(dir.x, dir.y);
    } else if (id === "roar") {
      c.hp = Math.min(c.maxHp, c.hp + c.maxHp * sk.healPct);
      d.atkUpUntil = d.t + sk.buffTime;
      this.units.forEach(function (u) {
        if (u !== c && !u.dead && u.kind !== "rock" && dist(u.x, u.y, c.x, c.y) <= sk.radius) u.hp = Math.min(u.maxHp, u.hp + u.maxHp * sk.healPct);
      });
    }
    this.events.push({ type: "duelSkill", id: id, name: sk.name, x: c.x, y: c.y, r: sk.radius || 0 });
    return true;
  };

  // 보스를 사거리 안에 둔 특수 능력 타워 목록 (보스전 중 직접 발동)
  G.duelTowers = function () {
    var d = this.duel, self = this;
    if (!d) return [];
    var out = [];
    this.towers.forEach(function (t) {
      var s = self.towerStats(t);
      if (!s.ability) return;
      var inRange = dist(t.x, t.y, d.boss.x, d.boss.y) <= s.range + 0.3;
      if (!inRange) return;
      out.push({ uid: t.uid, name: s.ability.name, tower: s.name, ready: t.abilityCd <= 0, left: Math.max(0, t.abilityCd), color: s.color });
    });
    return out;
  };

  G.duelTowerSkill = function (uid) {
    var d = this.duel, t = this.towerByUid(uid);
    if (!d || !t || d.intro > 0) return false;
    var s = this.towerStats(t);
    if (!s.ability || t.abilityCd > 0 || dist(t.x, t.y, d.boss.x, d.boss.y) > s.range + 0.3) return false;
    if (!this.castAbility(t, s, s.ability, d.boss)) return false;
    t.abilityCd = s.ability.cooldown;
    d.stats.towerSkills++;
    return true;
  };

  G.updateDuel = function (dt) {
    var d = this.duel, cfg = this.data.duel, c = this.cat, b = d.boss, self = this;
    if (d.intro > 0) { d.intro = Math.max(0, d.intro - dt); c.walking = false; c.facing = Math.atan2(b.x - c.x, b.y - c.y); return; }
    d.t += dt;
    if (b.dead) return this.endDuel("win");
    if (c.dead) return this.endDuel("catDown");
    if (d.t >= d.duration) return this.endDuel("timeout");

    // 이동 (아레나 안, 보스 몸 안으로는 못 들어감)
    var spd = c.def.speed * cfg.heroSpeedMult, mx = 0, my = 0;
    var dashing = d.dashUntil > d.t;
    if (dashing) { mx = d.dashX; my = d.dashY; spd = d.dashSpd; }
    else if (d.dir.x || d.dir.y) { mx = d.dir.x; my = d.dir.y; }
    else if (d.moveTo) {
      var tx = d.moveTo.x - c.x, ty = d.moveTo.y - c.y, tl = Math.hypot(tx, ty);
      if (tl < 0.06) d.moveTo = null; else { mx = tx / tl; my = ty / tl; spd = Math.min(spd, tl / dt); }
    }
    if (mx || my) {
      var nx = c.x + mx * spd * dt, ny = c.y + my * spd * dt;
      var ax = nx - d.arena.x, ay = ny - d.arena.y, al = Math.hypot(ax, ay);
      if (al > d.arena.r) { nx = d.arena.x + ax / al * d.arena.r; ny = d.arena.y + ay / al * d.arena.r; }
      var bx = nx - b.x, by = ny - b.y, bl = Math.hypot(bx, by), core = cfg.bossBody;
      if (bl < core) { bl = bl || 0.001; nx = b.x + bx / bl * core; ny = b.y + by / bl * core; }
      nx = Math.max(0.2, Math.min(this.cols - 0.2, nx)); ny = Math.max(0.2, Math.min(this.rows - 0.2, ny));
      c.x = nx; c.y = ny;
      c.walking = true;
    } else c.walking = false;
    if (!dashing) c.facing = Math.atan2(b.x - c.x, b.y - c.y);
    c.homeX = c.x; c.homeY = c.y;

    // 돌진 중 부딪힘: 돌진 베기는 지나가는 적을 벰, 방패 돌진은 보스를 밀치고 멈춤
    if (dashing) {
      var sk = cfg.skills[d.dashKind], reach = d.dashKind === "charge" ? sk.width : cfg.bossBody + 0.25;
      this.enemiesNear(c.x, c.y, reach, false).forEach(function (e) {
        if (d.dashHit.indexOf(e) >= 0) return;
        d.dashHit.push(e);
        var dealt = self.damage(e, sk.damage * self.heroAtkMult(), "physical");
        d.stats.heroDamage += dealt;
        self.events.push({ type: "duelDashHit", kind: d.dashKind, x: e.x, y: e.y, boss: e === b });
        if (d.dashKind === "dash" && e === b) {
          var px = b.x - c.x, py = b.y - c.y, pl = Math.hypot(px, py) || 1, nbx = b.x + px / pl * sk.push, nby = b.y + py / pl * sk.push;
          var ox = nbx - d.arena.x, oy = nby - d.arena.y, ol = Math.hypot(ox, oy), lim = d.arena.r - 0.6;
          if (ol > lim) { nbx = d.arena.x + ox / ol * lim; nby = d.arena.y + oy / ol * lim; }
          b.x = nbx; b.y = nby;
          d.dashUntil = d.t;
        }
      });
    }
    // 자동 공격 설정: 고양이 평타 / 주변 타워 능력
    if (this.duelOpts.autoHero && d.atkReadyAt <= d.t && dist(c.x, c.y, b.x, b.y) <= cfg.attack.reach + cfg.attack.lunge) this.duelAttack();
    if (this.duelOpts.autoTowers) this.duelTowers().forEach(function (x) { if (x.ready) self.duelTowerSkill(x.uid); });

    // 보스 공격: 예고 원 → 잠시 뒤 피해. 피하면 보스가 비틀거려 받는 피해 증가
    // 분노의 포효: 체력 절반 아래로 처음 내려가면 공격 +30% + 부하 생쥐 소환
    if (!d.roared && cfg.roar && b.hp <= b.maxHp * cfg.roar.hpPct) {
      d.roared = b.roared = true;
      b.rage = cfg.roar.attackUp;
      for (var ri = 0; ri < cfg.roar.count; ri++) this.summonNear(b, cfg.roar.summon, ri);
      d.nextAttack = Math.max(d.nextAttack, cfg.roar.warn);
      this.events.push({ type: "duelRoar", boss: b, name: cfg.roar.name });
    }
    // 치즈 먹기: 체력이 아주 낮으면 한 번, 잠시 뒤 회복 (그 사이 약점이 되면 못 먹음)
    if (!d.cheeseDone && cfg.cheese && b.hp <= b.maxHp * cfg.cheese.hpPct && !d.eat) {
      d.cheeseDone = b.cheeseDone = true;
      d.eat = { at: d.t + cfg.cheese.warn };
      d.nextAttack = Math.max(d.nextAttack, cfg.cheese.warn + 0.4);
      this.events.push({ type: "duelCheese", boss: b, name: cfg.cheese.name, phase: "start" });
    }
    if (d.eat && d.eat.at <= d.t) {
      var ok = d.staggerUntil <= d.t;
      if (ok) b.hp = Math.min(b.maxHp, b.hp + b.maxHp * cfg.cheese.healPct);
      d.eat = null;
      this.events.push({ type: "duelCheese", boss: b, name: cfg.cheese.name, phase: ok ? "eat" : "stopped" });
    }

    // 보스 공격: 예고 원 → 잠시 뒤 피해. 피하면 보스가 비틀거림. 대지 강타·박치기 돌진은 치고 나면 약점 노출
    if (d.staggerUntil <= d.t && !d.eat) d.nextAttack -= dt;
    if (d.nextAttack <= 0) {
      var p = cfg.pattern[d.attackN % cfg.pattern.length];
      d.attackN++;
      var spots = [];
      if (p.target === "self") spots.push({ x: b.x, y: b.y });
      else if (p.target === "scatter") {
        spots.push({ x: c.x, y: c.y });
        for (var si = 1; si < p.count; si++) {
          var ang = si / (p.count - 1) * Math.PI * 2 + d.t, rr = p.spread * (0.6 + 0.4 * ((si * 37) % 10) / 10);
          spots.push({ x: c.x + Math.cos(ang) * rr, y: c.y + Math.sin(ang) * rr });
        }
      } else if (p.target === "line") {
        // 보스 → 고양이 방향으로 아레나 끝까지 한 줄
        var lx = c.x - b.x, ly = c.y - b.y, ll = Math.hypot(lx, ly) || 1, len = Math.min(d.arena.r * 1.6, ll + 1.2);
        for (var li = 1; li * p.radius * 1.4 <= len; li++) spots.push({ x: b.x + lx / ll * li * p.radius * 1.4, y: b.y + ly / ll * li * p.radius * 1.4 });
      } else spots.push({ x: c.x, y: c.y });
      var group = { hit: false };
      spots.forEach(function (sp, k) {
        var a = { id: p.id, name: p.name, x: sp.x, y: sp.y, r: p.radius, start: d.t, at: d.t + p.warn + (p.target === "scatter" ? k * 0.12 : 0),
          damage: p.damage, weak: !!p.weak, group: group, first: k === 0, last: k === spots.length - 1, line: p.target === "line" ? spots : null };
        d.attacks.push(a);
        self.events.push({ type: "duelTelegraph", attack: a, boss: b, first: k === 0 });
      });
      d.nextAttack = p.interval;
    }
    d.attacks = d.attacks.filter(function (a) {
      if (a.at > d.t) return true;
      var hit = !c.dead && !a.group.hit && dist(c.x, c.y, a.x, a.y) <= a.r && d.invulnUntil <= d.t, taken = 0;
      if (hit) {
        a.group.hit = true;
        var raw = a.damage * (1 + (b.rage || 0)) - self.unitArmor(c);
        if (d.guardUntil > d.t) raw *= 1 - cfg.skills.dash.guardCut; // 방패 돌진 중엔 피해 80% 감소
        taken = Math.max(1, raw);
        self.hurtUnit(c, taken);
        d.stats.hits++;
        if (c.hp <= 0) self.killUnit(c, false);
      }
      if (a.last && a.line) { // 박치기 돌진: 줄 끝까지 달려감 (아레나 안)
        var ex = a.x - d.arena.x, ey = a.y - d.arena.y, el = Math.hypot(ex, ey), lim = d.arena.r - 0.6;
        b.x = el > lim ? d.arena.x + ex / el * lim : a.x; b.y = el > lim ? d.arena.y + ey / el * lim : a.y;
      }
      if (a.last) {
        if (a.weak) d.staggerUntil = d.t + cfg.staggerTime; // 치고 나면 헐떡이며 약점 노출
        else if (!a.group.hit && dist(c.x, c.y, b.x, b.y) <= cfg.staggerRange) { d.stats.dodges++; d.staggerUntil = d.t + cfg.staggerTime; }
        if (!a.group.hit) d.stats.dodges += a.weak ? 1 : 0;
      }
      self.events.push({ type: "duelImpact", attack: a, hit: hit, dmg: taken, guard: hit && d.guardUntil > d.t, stagger: a.last && d.staggerUntil > d.t, boss: b });
      return false;
    });
  };

  // 보스 곁에 부하 소환 (분노의 포효)
  G.summonNear = function (b, type, i) {
    var path = b.path;
    this.spawn({ enemy: type, path: this.paths.indexOf(path) });
    var e = this.enemies[this.enemies.length - 1];
    e.d = Math.max(0, b.d - 0.4 - i * 0.35);
    var p = pointAt(e.path, e.d);
    e.x = p.x; e.y = p.y;
    return e;
  };

  // 디버그: 고양이 바로 앞 길에 보스 소환
  G.debugSpawnBoss = function () {
    var c = this.cat, best = null, bd = Infinity;
    this.pathSamples.forEach(function (s) { var dd = dist(s.x, s.y, c.x, c.y); if (dd < bd) { bd = dd; best = s; } });
    if (!best) return null;
    this.spawn({ enemy: "boss", path: best.path });
    var e = this.enemies[this.enemies.length - 1];
    e.d = Math.max(0, best.d - 2.2);
    var p = pointAt(e.path, e.d);
    e.x = p.x; e.y = p.y;
    e.duelReadyAt = 0;
    return e;
  };

  // ---------------- 메인 업데이트 ----------------
  G.update = function (dt) {
    if (this.result) return;
    // 보스전: 영웅·보스는 실제 시간, 나머지 세계는 느리게
    // 보스 등장 연출(intro) 동안은 세계가 멈춤
    if (this.duel) { this.updateDuel(dt); if (this.duel) dt *= this.duel.intro > 0 ? 0 : this.duel.slow; }
    this.time += dt;
    var eco = this.data.economy, self = this, i;

    if (this.phase === "prep" && this.prepTimer !== null) {
      this.prepTimer -= dt;
      if (this.prepTimer <= 0) { this.prepTimer = 0; this.startWave(); }
    }
    if (this.phase === "wave") {
      this.waveTime += dt;
      while (this.spawnQueue.length && this.spawnQueue[0].t <= this.waveTime) this.spawn(this.spawnQueue.shift());
    }

    // 적 이동 / 공격
    for (i = 0; i < this.enemies.length; i++) {
      var e = this.enemies[i];
      if (e.dead) continue;
      if (e.blockedBy && (e.blockedBy.dead || e.blockedBy.removed)) e.blockedBy = null;
      if (e.def.flying && !e.flying && e.groundedUntil <= this.time) { e.flying = true; if (e.blockedBy) this.release(e); } // 그물에서 풀려 다시 날아오름
      var stunned = e.stunUntil > this.time, held = e.heldUntil > this.time;
      if (held) {
        var k = Math.min(1, dt * 4);
        e.x += (e.holdX - e.x) * k; e.y += (e.holdY - e.y) * k;
      } else if (!stunned && !e.blockedBy) {
        var slow = e.slowUntil > this.time ? e.slowAmt : 0;
        e.d += e.speed * (1 - slow) * dt;
        var p = pointAt(e.path, e.d);
        // 블랙홀에서 풀린 적은 길로 부드럽게 복귀
        var kk = Math.min(1, dt * 8);
        e.x += (p.x - e.x) * kk; e.y += (p.y - e.y) * kk;
        if (dist(e.x, e.y, p.x, p.y) < 0.05) { e.x = p.x; e.y = p.y; }
        e.dirX = p.dx; e.dirY = p.dy;
      }
      if (e.blockedBy && !stunned) {
        var b = e.blockedBy;
        e.dirX = b.x - e.x; e.dirY = b.y - e.y;
        e.atkCd -= dt;
        var inDuel = this.duel && this.duel.boss === e;
        if (!inDuel && e.atkCd <= 0 && dist(e.x, e.y, b.x, b.y) <= 0.75 && e.def.attack > 0) {
          e.atkCd = e.def.attackInterval;
          if (b.kind === "rock") b.hp -= 1;
          else this.hurtUnit(b, Math.max(1, e.def.attack - this.unitArmor(b)));
          this.events.push({ type: "enemyAttack", enemy: e, unit: b });
          if (b.hp <= 0) {
            if (b.kind === "rock") { this.killUnit(b, true); this.events.push({ type: "rockBreak", unit: b }); }
            else { if (b.kind === "cat" && this.curLog) this.curLog.catDeaths++; this.killUnit(b, false); }
          }
        }
      }
      // 화상
      if (e.burnUntil > this.time) this.damage(e, e.burnRate * dt, "magic");
      if (!e.dead && e.d >= e.path.total) {
        e.dead = true; e.leaked = true;
        if (e.blockedBy) this.release(e);
        this.lives = Math.max(0, this.lives - e.lifeDamage);
        if (this.curLog) this.curLog.livesLost += e.lifeDamage;
        this.events.push({ type: "leak", enemy: e });
      }
    }

    // 지속 지역 (불길, 블랙홀)
    this.zones = this.zones.filter(function (z) { return z.until > self.time; });
    this.zones.forEach(function (z) {
      self.enemiesNear(z.x, z.y, z.r, z.kind === "hole").forEach(function (en) {
        self.damage(en, z.dps * dt, z.kind === "spike" ? "physical" : "magic");
        if (z.kind === "fire" && z.burn && en.burnUntil <= self.time && !en.dead) {
          en.burnUntil = self.time + z.burn.duration;
          en.burnRate = en.maxHp * z.burn.pct / z.burn.duration;
        }
      });
    });

    this.towers.forEach(function (t) { self.updateTower(t, dt); });
    this.units.slice().forEach(function (u) { self.updateUnit(u, dt); });
    this.runPending();
    this.checkDuel();

    // 투사체
    for (i = 0; i < this.projectiles.length; i++) {
      var q = this.projectiles[i];
      if (!q.target.dead) { q.tx = q.target.x; q.ty = q.target.y; }
      var dx = q.tx - q.x, dy = q.ty - q.y, ddd = Math.sqrt(dx * dx + dy * dy), step = q.speed * dt;
      if (ddd <= step) { q.x = q.tx; q.y = q.ty; q.done = true; this.impact(q); }
      else { q.x += dx / ddd * step; q.y += dy / ddd * step; }
    }
    this.projectiles = this.projectiles.filter(function (q) { return !q.done; });
    this.enemies = this.enemies.filter(function (en) { return !en.dead; });

    if (this.lives <= 0) {
      this.finishLog();
      if (this.duel) this.endDuel("end");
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
        if (this.duel) this.endDuel("win");
        this.result = { win: true, stars: stars };
        this.events.push({ type: "end", result: this.result });
      } else {
        this.phase = "prep";
        this.prepTimer = eco.prepTime;
      }
    }
  };

  G.finishLog = function () {
    if (!this.curLog) return;
    this.curLog.goldEnd = this.gold;
    this.log.push(this.curLog);
    this.curLog = null;
  };

  G.drainEvents = function () { var ev = this.events; this.events = []; return ev; };

  G.logText = function () {
    var lines = ["맵: " + this.map.name + " | 결과: " + (this.result ? (this.result.win ? "승리 ★" + this.result.stars : "패배") : "진행 중")];
    lines.push("웨이브\t시작골드\t시작생명\t잃은생명\t고양이사망\t타워");
    this.log.forEach(function (l) {
      lines.push([l.wave, l.goldStart, l.livesStart, l.livesLost, l.catDeaths, l.towers.join(" / ")].join("\t"));
    });
    return lines.join("\n");
  };

  return { Game: Game, pointAt: pointAt, dist: dist };
});
