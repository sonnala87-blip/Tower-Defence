// 화면(UI), 입력(마우스·터치 공통 Pointer Events), 게임 루프
(function () {
  "use strict";
  var DATA = window.GAME_DATA;
  var $ = function (id) { return document.getElementById(id); };
  var esc = function (s) { return String(s).replace(/[&<>"']/g, function (c) { return { "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]; }); };

  var stage = $("stage");
  var view = new TDView(stage, DATA);
  var game = null;
  var speed = 1, paused = true;
  var armed = null;          // 탭-탭 건설용으로 고른 타워 종류
  var selected = null;       // { kind: "tower", uid } | { kind: "cat" }
  var drag = null;
  var hintShown = true;
  var DRAG_PX = 8;
  var TYPES = Object.keys(DATA.towers);

  // ---------- 타워 카드 + 고양이 버튼 ----------
  var cards = {};
  TYPES.forEach(function (type) {
    var d = DATA.towers[type];
    var el = document.createElement("div");
    el.className = "hero-card";
    el.style.setProperty("--c", d.color);
    el.innerHTML = '<span class="key">' + d.key + '</span><span class="tw tw-' + type + '"></span><span class="txt"><span class="nm">' +
      esc(d.name) + '</span><span class="cost">' + d.levels[0].cost + "G</span></span>";
    el.title = d.desc;
    el.addEventListener("pointerdown", function (ev) { onCardDown(ev, type); });
    $("roster").appendChild(el);
    cards[type] = el;
  });
  var catCard = document.createElement("div");
  catCard.className = "hero-card cat-card";
  catCard.style.setProperty("--c", "#ffa726");
  catCard.innerHTML = '<span class="key">C</span><span class="tw tw-cat"></span><span class="txt"><span class="nm">영웅 고양이</span><span class="cost" id="catState">출전</span></span>';
  catCard.title = "영웅 고양이: 끌어서 또는 선택 후 땅을 눌러 이동 (쿨타임 없음)";
  catCard.addEventListener("pointerdown", function (ev) { onCatDown(ev, true); });
  $("roster").appendChild(catCard);

  function refreshCards() {
    TYPES.forEach(function (type) {
      var el = cards[type];
      el.classList.toggle("poor", !game.canAfford(type));
      el.classList.toggle("armed", armed === type);
    });
    var c = game.cat;
    catCard.classList.toggle("armed", !!(selected && selected.kind === "cat"));
    $("catState").textContent = c.dead ? "부활 " + Math.ceil(c.respawnAt - game.time) + "초" : "체력 " + Math.ceil(c.hp) + "/" + c.maxHp;
    catCard.classList.toggle("poor", c.dead);
  }

  // ---------- 시작 / 재시작 ----------
  var currentMap = DATA.maps[0].id;
  function newGame(mapId) {
    currentMap = mapId || currentMap;
    game = new TDSim.Game(DATA, currentMap);
    view.clearUnits();
    view.buildBoard(game);
    applyDuelOpts();
    setDuelUi(false);
    armed = null; selected = null; drag = null;
    $("waveTotal").textContent = game.totalWaves();
    hidePanel();
    hideOverlay();
    paused = false;
    window.__td.game = game;
    updateHud();
  }

  function showStartScreen(title, text, mode) {
    paused = true;
    $("ovTitle").textContent = title;
    $("ovText").textContent = text;
    var maps = $("ovMaps");
    maps.innerHTML = "";
    DATA.maps.forEach(function (m) {
      var b = document.createElement("button");
      b.innerHTML = esc(m.name) + "<small>" + esc(m.desc) + "</small>";
      b.addEventListener("click", function () { newGame(m.id); });
      maps.appendChild(b);
    });
    $("ovRetry").classList.toggle("hidden", !mode);
    $("ovRetry").textContent = mode === "menu" ? "처음부터" : "다시 하기";
    $("ovCopy").classList.toggle("hidden", !game || !game.log.length);
    $("ovResume").classList.toggle("hidden", !(game && !game.result && mode === "menu"));
    $("overlay").classList.remove("hidden");
  }
  function hideOverlay() { $("overlay").classList.add("hidden"); }

  $("ovRetry").addEventListener("click", function () { newGame(currentMap); });
  $("ovResume").addEventListener("click", function () { hideOverlay(); paused = false; updateHud(); });
  $("ovCopy").addEventListener("click", copyLog);
  $("btnMenu").addEventListener("click", function () { showStartScreen("일시정지", "맵을 고르면 새로 시작해요.", "menu"); });

  // ---------- HUD ----------
  function updateHud() {
    if (!game) return;
    $("gold").textContent = game.gold;
    $("lives").textContent = game.lives;
    $("wave").textContent = game.waveIndex;
    var btn = $("btnStart");
    if (game.result) { btn.disabled = true; btn.textContent = "종료"; }
    else if (game.phase === "prep") {
      btn.disabled = false;
      var bonus = game.earlyBonus();
      btn.textContent = (game.waveIndex === 0 ? "웨이브 시작" : "다음 웨이브") +
        (game.prepTimer !== null ? " " + Math.ceil(game.prepTimer) + "s" : "") + (bonus ? " +" + bonus + "G" : "");
    } else { btn.disabled = true; btn.textContent = "전투 중"; }
    $("btnSpeed").textContent = speed + "x";
    $("btnPause").textContent = paused ? "▶" : "II";
    refreshCards();
    if (selected) refreshPanel();
  }

  $("btnStart").addEventListener("click", startWave);
  $("btnSpeed").addEventListener("click", function () { speed = speed === 1 ? 2 : 1; updateHud(); });
  $("btnPause").addEventListener("click", togglePause);
  function togglePause() { if (game && !game.result) { paused = !paused; updateHud(); } }
  function startWave() { if (game && game.startWave()) { paused = false; hideHint(); updateHud(); } }
  function hideHint() { if (hintShown) { hintShown = false; $("hint").classList.add("hidden"); } }

  var toastTimer = null;
  function toast(text) {
    var t = $("toast");
    t.textContent = text;
    t.classList.add("show");
    clearTimeout(toastTimer);
    toastTimer = setTimeout(function () { t.classList.remove("show"); }, 1200);
  }

  function floater(x, y, h, text, color) {
    var p = view.toScreen(x, y, h);
    var el = document.createElement("div");
    el.className = "floater";
    el.textContent = text;
    if (color) el.style.color = color;
    el.style.left = p.x + "px"; el.style.top = p.y + "px";
    $("floaters").appendChild(el);
    setTimeout(function () { el.remove(); }, 800);
  }

  // ---------- 선택 패널 ----------
  var panelKey = "";
  function select(sel) {
    selected = sel;
    armed = null;
    panelKey = "";
    $("panel").classList.remove("hidden");
    refreshPanel();
    updateHud();
    var st = sel && sel.kind === "tower" && game.towerByUid(sel.uid);
    if (st && st.type === "barracks" && !rallyTipShown) { rallyTipShown = true; toast("땅을 누르면 병사 집결지를 옮겨요"); }
  }
  var rallyTipShown = false;
  function hidePanel() { selected = null; panelKey = ""; $("panel").classList.add("hidden"); view.hideOverlay(); }

  function statLine(label, value) { return label + " <b>" + value + "</b>"; }

  function towerStatsHtml(t) {
    var s = game.towerStats(t), parts = [];
    if (t.type === "barracks") {
      var info = game.barracksUnitInfo(t), u = DATA.units[info.unit];
      parts.push(statLine(u.name, "×" + info.count) + " · " + statLine("체력", u.hp) + " · " + statLine("방어", u.armor) + " · " + statLine("공격", u.damage));
      if (u.range > 1) parts.push("원거리 " + u.range + "칸" + (u.air ? ", 공중 공격" : ""));
      if (u.splash) parts.push("광역 공격");
      if (u.selfHeal) parts.push("체력 50% 아래에서 자가 치유");
      parts.push("병사 1명이 적 1명을 막아요 · 쓰러지면 " + DATA.towers.barracks.respawn + "초 뒤 다시 나옴");
    } else if (t.type === "trap") {
      parts.push(statLine("덫", s.traps + "개") + " · " + statLine("피해", Math.round(s.damage)) + " · " + statLine("장전", s.rearm + "초") + " · " + statLine("사거리", s.range));
      parts.push(s.stop ? "밟은 적 " + s.stop + "초 멈춤" + (s.catchAir ? " · 공중 적도 걸림" : " · 지상만") : (s.catchAir ? "공중 적도 걸림" : "지상 적만 밟음"));
    } else if (t.type === "support") {
      parts.push(statLine("반경", s.range + "칸") + " · 주변 타워 " + statLine("공격 속도", "+" + Math.round(s.atkSpeed * 100) + "%") + " · 병사·영웅 " + statLine("방어", "+" + s.unitArmor));
      parts.push("직접 공격하지 않아요. 같은 강화는 가장 센 것 하나만 적용");
    } else {
      parts.push(statLine("피해", Math.round(s.damage)) + " · " + statLine("간격", s.interval + "s") + " · " + statLine("사거리", s.range));
      parts.push((s.dmgType === "magic" ? "방어력 무시" : "물리 피해") + (s.air ? " · 공중 공격" : " · 지상만"));
      var au = s.aura;
      if (au && (au.atkSpeed || au.dmg || au.star || au.range)) {
        var bits = [];
        if (au.atkSpeed) bits.push("공속 +" + Math.round(au.atkSpeed * 100) + "%");
        if (au.haste) bits.push("큰 함성 2배");
        if (au.dmg + au.star) bits.push("피해 +" + Math.round((au.dmg + au.star) * 100) + "%");
        if (au.range) bits.push("사거리 +" + Math.round(au.range * 100) + "%");
        parts.push('<span class="abil">지원 받는 중</span> ' + bits.join(" · "));
      }
    }
    if (t.special) parts.push(esc(DATA.specials[t.special].desc));
    if (s.ability) {
      var cd = s.ability.perWave ? (t.blessWave === game.waveIndex && game.waveIndex ? " (이번 웨이브 사용함)" : " (준비됨)") : t.abilityCd > 0 ? " (" + Math.ceil(t.abilityCd) + "초)" : " (준비됨)";
      parts.push('<span class="abil">★ ' + esc(s.ability.name) + cd + "</span> " + esc(s.ability.desc) + (s.ability.perWave ? "" : ", " + s.ability.cooldown + "초마다"));
    }
    return parts.join("<br>");
  }

  function refreshPanel() {
    if (!selected) return;
    if (selected.kind === "cat") {
      var c = game.cat, cd = c.def;
      $("pName").textContent = cd.name;
      $("pLevel").textContent = "";
      $("pStats").innerHTML = statLine("체력", Math.ceil(c.hp) + "/" + c.maxHp) + " · " + statLine("방어", cd.armor) + " · " + statLine("공격", cd.damage) +
        "<br>적 " + cd.cap + "명까지 막고 싸움. 쉬는 동안 체력 회복. 쓰러지면 " + cd.respawn + "초 뒤 부활" +
        (c.dead ? '<br><b style="color:#ff5252">부활까지 ' + Math.ceil(c.respawnAt - game.time) + "초</b>" : "");
      if (panelKey !== "cat") {
        panelKey = "cat";
        $("pBtns").innerHTML = "";
        $("pTip").textContent = "땅을 누르거나 고양이를 끌어서 이동 (쿨타임 없음)";
      }
      if (!drag) view.showOverlay(c.homeX, c.homeY, cd.guard, true, null, null);
      return;
    }
    var t = game.towerByUid(selected.uid);
    if (!t) { hidePanel(); return; }
    var s = game.towerStats(t);
    $("pName").textContent = s.name;
    $("pLevel").textContent = t.special ? "특화" : t.level + "단계";
    $("pStats").innerHTML = towerStatsHtml(t);
    var info = game.upgradeInfo(t);
    var key = t.uid + ":" + t.level + ":" + (t.special || "");
    if (panelKey !== key) {
      panelKey = key;
      var html = "";
      if (info && info.kind === "level") {
        html += '<button class="primary" data-act="up">' + (t.level + 1) + "단계 업그레이드 · " + info.cost + "G</button>";
      } else if (info && info.kind === "special") {
        html += '<div class="spec-title">특화 타워로 전직</div>';
        info.options.forEach(function (o) {
          html += '<button class="spec" data-act="spec" data-id="' + o.id + '" style="--c:' + o.color + '"><span class="sp-h"><b>' + esc(o.name) +
            "</b><span>" + o.cost + 'G</span></span><span class="sp-d">' + esc(o.desc) + (o.ability ? "<br>★ " + esc(o.ability.name) + ": " + esc(o.ability.desc) : "") + "</span></button>";
        });
      }
      html += '<button data-act="sell" class="sell">철거 +' + game.sellValue(t) + "G</button>";
      $("pBtns").innerHTML = html;
      $("pTip").textContent = t.type === "barracks" ? "큰 원 안의 땅을 누르면 집결지를 옮겨요. 새 병사는 집결지에 먼저 간 뒤 싸워요" : t.type === "trap" ? "덫은 사거리 안 길 위에 저절로 깔려요" : t.type === "support" ? "반경 안에 타워를 모아 지으면 좋아요" : "";
    }
    // 골드에 따라 버튼 활성화
    Array.prototype.forEach.call($("pBtns").querySelectorAll("button"), function (b) {
      var act = b.getAttribute("data-act");
      if (act === "up") b.disabled = game.gold < info.cost;
      if (act === "spec") {
        var o = info.options.filter(function (x) { return x.id === b.getAttribute("data-id"); })[0];
        b.disabled = game.gold < o.cost;
      }
      if (act === "sell") b.textContent = "철거 +" + game.sellValue(t) + "G";
    });
    if (!drag) {
      if (t.type === "barracks") view.showOverlay(t.rally.x, t.rally.y, 1.0, true, { x: t.x, y: t.y, r: DATA.towers.barracks.rallyRange }, null);
      else view.showOverlay(t.x, t.y, s.range, true, null, null);
    }
  }

  $("pClose").addEventListener("click", hidePanel);
  $("pBtns").addEventListener("click", function (ev) {
    var b = ev.target.closest("button");
    if (!b || !selected || selected.kind !== "tower") return;
    var act = b.getAttribute("data-act");
    if (act === "up") game.upgrade(selected.uid);
    else if (act === "spec") game.specialize(selected.uid, b.getAttribute("data-id"));
    else if (act === "sell") { game.sell(selected.uid); hidePanel(); }
    updateHud();
  });

  // ---------- 입력 ----------
  function buildRange(type) {
    return type === "barracks" ? DATA.towers.barracks.rallyRange : DATA.towers[type].levels[0].range;
  }

  function onCardDown(ev, type) {
    if (!game || game.result || !$("overlay").classList.contains("hidden")) return;
    ev.preventDefault();
    drag = { mode: "build", type: type, sx: ev.clientX, sy: ev.clientY, started: false, pointerId: ev.pointerId };
  }

  function onCatDown(ev, fromCard) {
    if (!game || game.result || !$("overlay").classList.contains("hidden")) return;
    ev.preventDefault();
    drag = { mode: "cat", sx: ev.clientX, sy: ev.clientY, started: false, pointerId: ev.pointerId, fromCard: fromCard };
  }

  function catNear(p) {
    var c = game.cat;
    return !c.dead && Math.hypot(p.x - c.x, p.y - c.y) < 0.55;
  }

  stage.addEventListener("pointerdown", function (ev) {
    if (!game || game.result) return;
    if (game.duel) { ev.preventDefault(); joyDown(ev); return; }
    var p = view.pickTile(ev.clientX, ev.clientY);
    if (!p) return;
    if (catNear(p)) { onCatDown(ev, false); return; }
    var t = game.towerAt(p.tx, p.ty);
    if (t) { drag = { mode: "tower", uid: t.uid, sx: ev.clientX, sy: ev.clientY, started: false, pointerId: ev.pointerId }; return; }
    if (armed) {
      if (game.canBuildAt(p.tx, p.ty) && game.canAfford(armed)) {
        var nt = game.build(armed, p.tx, p.ty);
        armed = null; hideHint();
        if (nt) select({ kind: "tower", uid: nt.uid });
      } else toast(game.canBuildAt(p.tx, p.ty) ? "골드가 부족해요" : "여기엔 지을 수 없어요");
      updateHud();
      return;
    }
    if (selected && selected.kind === "cat") {
      if (game.moveCat(p.x, p.y)) hideHint(); else toast("고양이가 갈 수 없는 곳이에요");
      updateHud();
      return;
    }
    // 병영을 고른 상태에서 땅을 누르면 집결지(웨이 포인트) 옮기기
    var sb = selected && selected.kind === "tower" ? game.towerByUid(selected.uid) : null;
    if (sb && sb.type === "barracks") {
      if (game.setRally(sb.uid, p.x, p.y)) { panelKey = ""; refreshPanel(); updateHud(); return; }
      if (Math.hypot(p.x - sb.x, p.y - sb.y) <= DATA.towers.barracks.rallyRange) { toast("병사가 갈 수 없는 곳이에요"); return; }
    }
    hidePanel();
    updateHud();
  });

  window.addEventListener("pointermove", function (ev) {
    if (!game) return;
    if (joy) { joyMove(ev); return; }
    if (!drag) {
      if (armed && ev.pointerType === "mouse") {
        var hp = view.pickTile(ev.clientX, ev.clientY);
        if (hp) view.showOverlay(hp.tx + 0.5, hp.ty + 0.5, buildRange(armed), game.canBuildAt(hp.tx, hp.ty), null, hp);
      }
      return;
    }
    if (ev.pointerId !== drag.pointerId || drag.mode === "tower") return;
    if (!drag.started) {
      if (Math.hypot(ev.clientX - drag.sx, ev.clientY - drag.sy) < DRAG_PX) return;
      if (drag.mode === "build" && !game.canAfford(drag.type)) { toast("골드가 부족해요"); drag = null; return; }
      if (drag.mode === "cat" && game.cat.dead) { toast("고양이가 부활 중이에요"); drag = null; return; }
      drag.started = true;
      if (drag.mode === "build") drag.ghost = view.makeGhost(drag.type);
      armed = null;
      if (drag.mode === "build") hidePanel();
      hideHint();
    }
    var p = view.pickTile(ev.clientX, ev.clientY);
    if (!p) return;
    drag.tile = p;
    if (drag.mode === "build") {
      drag.ghost.position.set(p.tx + 0.5, 0.1, p.ty + 0.5);
      view.showOverlay(p.tx + 0.5, p.ty + 0.5, buildRange(drag.type), game.canBuildAt(p.tx, p.ty), null, p);
    } else {
      var ok = game.inBounds(p.tx, p.ty) && !game.isBlocked(p.tx, p.ty) && !game.towerAt(p.tx, p.ty);
      view.showOverlay(p.x, p.y, game.cat.def.guard, ok, null, null);
    }
  });

  function endDrag(ev, cancelled) {
    if (!drag || (ev && ev.pointerId !== drag.pointerId)) return;
    var d = drag;
    drag = null;
    if (!d.started) {
      // 탭
      if (d.mode === "tower") select({ kind: "tower", uid: d.uid });
      else if (d.mode === "cat") { if (selected && selected.kind === "cat" && d.fromCard) hidePanel(); else select({ kind: "cat" }); }
      else if (game.canAfford(d.type)) {
        armed = armed === d.type ? null : d.type;
        hidePanel();
        if (armed) toast("지을 칸을 누르세요");
      } else toast("골드가 부족해요");
      updateHud();
      return;
    }
    if (d.ghost) view.scene.remove(d.ghost);
    view.hideOverlay();
    var t = d.tile;
    if (!cancelled && t) {
      if (d.mode === "build") {
        var nt = game.build(d.type, t.tx, t.ty);
        if (nt) select({ kind: "tower", uid: nt.uid }); else toast("여기엔 지을 수 없어요");
      } else if (d.mode === "cat") {
        if (game.moveCat(t.x, t.y)) select({ kind: "cat" }); else toast("고양이가 갈 수 없는 곳이에요");
      }
    }
    updateHud();
  }
  window.addEventListener("pointerup", function (ev) { joyUp(ev); endDrag(ev, false); });
  window.addEventListener("pointercancel", function (ev) { joyUp(ev); endDrag(ev, true); });

  // ---------- 키보드 (PC) ----------
  window.addEventListener("keydown", function (ev) {
    if (!game) return;
    var k = ev.key;
    if (game.duel) {
      var lk = k.toLowerCase();
      keys[lk] = true;
      if (["w", "a", "s", "d", "arrowup", "arrowdown", "arrowleft", "arrowright", " "].indexOf(lk) >= 0) ev.preventDefault();
      if (ev.repeat) return;
      SKILL_IDS.forEach(function (id) { if (DUEL.skills[id].key.toLowerCase() === lk) game.duelSkill(id); });
      if (lk === DUEL.attack.key.toLowerCase() || lk === "j") game.duelAttack();
      if (k === " ") game.duelSkill("dash");
      if (/^[1-4]$/.test(k)) duelTowerByIndex(+k - 1);
      if (k === "p" || k === "P") togglePause();
      return;
    }
    var type = TYPES.filter(function (x) { return DATA.towers[x].key === k; })[0];
    if (type) {
      if (game.canAfford(type)) { armed = armed === type ? null : type; hidePanel(); updateHud(); }
      else toast("골드가 부족해요");
      return;
    }
    if (k === " ") { ev.preventDefault(); startWave(); }
    else if (k === "p" || k === "P") togglePause();
    else if (k === "f" || k === "F") { speed = speed === 1 ? 2 : 1; updateHud(); }
    else if (k === "c" || k === "C") select({ kind: "cat" });
    else if (k === "u" || k === "U") { if (selected && selected.kind === "tower") { game.upgrade(selected.uid); updateHud(); } }
    else if (k === "Escape") { armed = null; hidePanel(); updateHud(); }
  });

  // ---------- 디버그 / 로그 ----------
  $("btnDebug").addEventListener("click", function () { $("debug").classList.toggle("hidden"); });
  $("debug").addEventListener("click", function (ev) {
    var a = ev.target.getAttribute("data-dbg");
    if (!a || !game) return;
    if (a === "gold") game.gold += 500;
    if (a === "lives") game.lives += 10;
    if (a === "skip") {
      game.enemies.forEach(function (e) { e.dead = true; e.blockedBy = null; });
      game.units.forEach(function (u) { u.engaged = []; });
      if (game.phase === "prep") game.startWave();
      game.spawnQueue = [];
    }
    if (a === "log") copyLog();
    if (a === "boss") { if (game.cat.dead) toast("고양이가 부활하면 불러요"); else { game.debugSpawnBoss(); paused = false; hideOverlay(); } }
    updateHud();
  });

  function copyLog() {
    var text = game ? game.logText() : "";
    console.log(text);
    var done = function () { toast("로그를 복사했어요"); };
    function fallback() {
      var ta = document.createElement("textarea");
      ta.value = text; document.body.appendChild(ta); ta.select();
      try { document.execCommand("copy"); done(); } catch (e) { toast("복사 실패: 콘솔 확인"); }
      ta.remove();
    }
    if (navigator.clipboard && navigator.clipboard.writeText) navigator.clipboard.writeText(text).then(done, fallback);
    else fallback();
  }

  // ---------- 보스전 (영웅 고양이 직접 조작) ----------
  // 이동: 화면 아무 곳이나 눌러 끌기(가상 조이스틱) 또는 WASD·방향키. 방향은 카메라 기준.
  // 스킬 (레온의 1편 기술): Q 회전 베기, E 돌진 베기, R 전투의 함성, Space 방패 돌진, 1~4 주변 타워 능력
  var DUEL = DATA.duel;
  var SKILL_IDS = DUEL ? Object.keys(DUEL.skills) : [];
  var keys = {};
  var joy = null; // { id, x, y, vx, vy }
  var JOY_R = 60;
  var duelTowerKey = "";

  // 자동 공격 설정 (보스전): 브라우저에 기억
  try { var saved = JSON.parse(localStorage.getItem("td.duelOpts") || "null"); } catch (e) { saved = null; }
  function applyDuelOpts() {
    if (!game) return;
    if (saved) { game.duelOpts.autoHero = !!saved.autoHero; game.duelOpts.autoTowers = !!saved.autoTowers; }
  }
  function toggleOpt(key) {
    game.duelOpts[key] = !game.duelOpts[key];
    saved = { autoHero: game.duelOpts.autoHero, autoTowers: game.duelOpts.autoTowers };
    try { localStorage.setItem("td.duelOpts", JSON.stringify(saved)); } catch (e) {}
    refreshDuelUi();
  }

  function buildDuelUi() {
    var A = DUEL.attack;
    var html = '<button class="dattack" data-attack="1" title="' + esc(A.desc) + '"><span class="dk">' + esc(A.key) + '·J</span><b>' + esc(A.name) +
      '</b><span class="dcombo"></span><span class="dcd"></span></button>';
    SKILL_IDS.forEach(function (id) {
      var sk = DUEL.skills[id];
      html += '<button class="dskill" data-skill="' + id + '" title="' + esc(sk.desc) + '"><span class="dk">' + esc(sk.key) + "" +
        '</span><b>' + esc(sk.name) + '</b><span class="dcd"></span></button>';
    });
    $("dSkills").innerHTML = html;
    $("dOpts").innerHTML = '<button data-opt="autoHero"></button><button data-opt="autoTowers"></button>';
    $("dBossName").textContent = game.duel ? game.duel.boss.def.name : "보스";
    duelTowerKey = "";
    refreshDuelUi();
  }

  function refreshDuelUi() {
    var d = game && game.duel;
    if (!d) return;
    var b = d.boss, c = game.cat;
    $("dBossHp").style.width = Math.max(0, b.hp / b.maxHp * 100) + "%";
    $("dCatHp").style.width = Math.max(0, c.hp / c.maxHp * 100) + "%";
    $("dTime").textContent = Math.max(0, Math.ceil(d.duration - d.t)) + "초";
    $("dStagger").classList.toggle("hidden", !(d.staggerUntil > d.t));
    $("duelIntro").classList.toggle("show", d.intro > 0);
    document.body.classList.toggle("duel-intro", d.intro > 0);
    if (d.intro > 0) $("diName").textContent = b.def.name;
    var ast = game.duelAttackState(), ab = $("dSkills").querySelector(".dattack");
    if (ab) {
      ab.classList.toggle("cool", !ast.ready);
      ab.querySelector(".dcombo").textContent = ["1타", "2타", "3타 강타"][ast.next] || "";
    }
    Array.prototype.forEach.call($("dOpts").querySelectorAll("button"), function (btn) {
      var key = btn.getAttribute("data-opt"), on = game.duelOpts[key];
      btn.textContent = (key === "autoHero" ? "고양이 자동 평타 " : "타워 능력 자동 ") + (on ? "켬" : "끔");
      btn.classList.toggle("on", on);
    });
    Array.prototype.forEach.call($("dSkills").querySelectorAll("button[data-skill]"), function (btn) {
      var st = game.duelSkillState(btn.getAttribute("data-skill"));
      btn.disabled = !st.ready;
      btn.querySelector(".dcd").textContent = st.ready ? "" : st.left.toFixed(1);
    });
    var list = game.duelTowers();
    var key = list.map(function (x) { return x.uid; }).join(",");
    if (key !== duelTowerKey) {
      duelTowerKey = key;
      $("dTowers").innerHTML = list.length ? list.map(function (x, i) {
        return '<button class="dtower" data-uid="' + x.uid + '" style="--c:' + (x.color || "#ffca28") + '"><span class="dk">' + (i + 1) + "</span><b>" + esc(x.name) +
          '</b><small>' + esc(x.tower) + '</small><span class="dcd"></span></button>';
      }).join("") : '<span class="dnone">보스 근처에 특화 타워가 있으면 여기서 능력을 직접 쓸 수 있어요</span>';
    }
    list.forEach(function (x) {
      var btn = $("dTowers").querySelector('[data-uid="' + x.uid + '"]');
      if (!btn) return;
      btn.disabled = !x.ready;
      btn.querySelector(".dcd").textContent = x.ready ? "" : Math.ceil(x.left) + "초";
    });
  }

  function setDuelUi(on) {
    document.body.classList.toggle("duel", on);
    $("duelTop").classList.toggle("hidden", !on);
    $("duelBar").classList.toggle("hidden", !on);
    if (on) {
      armed = null; hidePanel();
      if (drag && drag.ghost) view.scene.remove(drag.ghost);
      drag = null;
      buildDuelUi();
    } else { joy = null; $("joy").classList.add("hidden"); keys = {}; $("duelIntro").classList.remove("show"); document.body.classList.remove("duel-intro"); }
  }

  $("dSkills").addEventListener("click", function (ev) {
    var b = ev.target.closest("button");
    if (!b || !game || !game.duel) return;
    if (b.getAttribute("data-attack")) return; // pointerdown 에서 처리
    game.duelSkill(b.getAttribute("data-skill"));
    refreshDuelUi();
  });
  // 평타 버튼은 누르는 즉시 (터치 반응 빠르게)
  $("dSkills").addEventListener("pointerdown", function (ev) {
    var b = ev.target.closest("button");
    if (b && b.getAttribute("data-attack") && game && game.duel) { ev.preventDefault(); game.duelAttack(); refreshDuelUi(); }
  });
  $("dOpts").addEventListener("click", function (ev) {
    var b = ev.target.closest("button");
    if (b && game && game.duel) toggleOpt(b.getAttribute("data-opt"));
  });
  $("dTowers").addEventListener("click", function (ev) {
    var b = ev.target.closest("button");
    if (b && game && game.duel) { if (!game.duelTowerSkill(+b.getAttribute("data-uid"))) toast("아직 준비 중이에요"); refreshDuelUi(); }
  });
  function duelTowerByIndex(i) {
    var list = game.duelTowers();
    if (list[i] && !game.duelTowerSkill(list[i].uid)) toast("아직 준비 중이에요");
  }

  // 매 프레임: 입력 → 카메라 기준 방향 → 월드 방향
  function duelInput() {
    if (!game || !game.duel || paused) return;
    var fx = 0, fy = 0;
    if (joy && (joy.vx || joy.vy)) { fx = joy.vx; fy = -joy.vy; }
    else {
      if (keys.a || keys.arrowleft) fx -= 1;
      if (keys.d || keys.arrowright) fx += 1;
      if (keys.w || keys.arrowup) fy += 1;
      if (keys.s || keys.arrowdown) fy -= 1;
    }
    if (!fx && !fy) { game.duelDir(0, 0); return; }
    var w = view.screenToWorldDir(fx, fy), m = Math.min(1, Math.hypot(fx, fy));
    var l = Math.hypot(w.x, w.y) || 1;
    game.duelDir(w.x / l * m, w.y / l * m);
  }

  function joyDown(ev) {
    joy = { id: ev.pointerId, x: ev.clientX, y: ev.clientY, vx: 0, vy: 0 };
    var el = $("joy");
    el.style.left = ev.clientX + "px"; el.style.top = ev.clientY + "px";
    $("joyKnob").style.transform = "translate(-50%, -50%)";
    el.classList.remove("hidden");
  }
  function joyMove(ev) {
    if (!joy || ev.pointerId !== joy.id) return;
    var dx = ev.clientX - joy.x, dy = ev.clientY - joy.y, l = Math.hypot(dx, dy);
    if (l > JOY_R) { dx = dx / l * JOY_R; dy = dy / l * JOY_R; }
    joy.vx = dx / JOY_R; joy.vy = dy / JOY_R;
    if (Math.hypot(joy.vx, joy.vy) < 0.15) joy.vx = joy.vy = 0;
    $("joyKnob").style.transform = "translate(calc(-50% + " + dx + "px), calc(-50% + " + dy + "px))";
  }
  function joyUp(ev) {
    if (!joy || ev.pointerId !== joy.id) return;
    joy = null;
    $("joy").classList.add("hidden");
  }

  window.addEventListener("keyup", function (ev) { keys[ev.key.toLowerCase()] = false; });
  window.addEventListener("blur", function () { keys = {}; });

  // ---------- 이벤트 처리 ----------
  function handleEvents(events) {
    events.forEach(function (ev) {
      if (ev.type === "kill") floater(ev.enemy.x, ev.enemy.y, ev.enemy.flying ? 1.2 : 0.6, "+" + ev.gold);
      else if (ev.type === "leak") floater(ev.enemy.x, ev.enemy.y, 0.6, "-" + ev.enemy.lifeDamage, "#ff5252");
      else if (ev.type === "ability") floater(ev.x, ev.y, 1.4, ev.name, "#ffffff");
      else if (ev.type === "execute") floater(ev.enemy.x, ev.enemy.y, 1.0, "즉사", "#ce93d8");
      else if (ev.type === "unitDeath" && ev.unit.kind === "cat") toast("고양이가 쓰러졌어요");
      else if (ev.type === "waveStart") toast("웨이브 " + ev.wave + (ev.wave === game.totalWaves() ? " · 보스!" : ""));
      else if (ev.type === "waveClear") toast("클리어 +" + ev.gold + "G");
      else if (ev.type === "duelStart") setDuelUi(true);
      else if (ev.type === "heroAttack" && ev.hit && ev.last) floater(ev.target.x, ev.target.y, 1.4, "강타! " + Math.round(ev.damage), "#ffe082");
      else if (ev.type === "duelEnd") {
        setDuelUi(false);
        var msg = { win: "보스를 물리쳤어요!", timeout: "시간 종료! 보스가 다시 움직여요", catDown: "고양이가 쓰러졌어요" }[ev.reason];
        if (msg) toast(msg);
      }
      else if (ev.type === "duelImpact" && ev.hit) floater(game.cat.x, game.cat.y, 0.9, (ev.guard ? "막음 -" : "-") + Math.round(ev.dmg), ev.guard ? "#90caf9" : "#ff5252");
      else if (ev.type === "duelImpact" && ev.stagger) floater(ev.boss.x, ev.boss.y, 1.6, "약점!", "#fff176");
      else if (ev.type === "duelTelegraph" && ev.first) floater(ev.boss.x, ev.boss.y, 1.8, ev.attack.name, "#ff8a80");
      else if (ev.type === "duelRoar") { floater(ev.boss.x, ev.boss.y, 2.0, ev.name + "!", "#ff5252"); toast("구르박이 화났어요! 부하가 몰려와요"); }
      else if (ev.type === "duelCheese") floater(ev.boss.x, ev.boss.y, 1.8, ev.phase === "start" ? ev.name + "…" : ev.phase === "eat" ? "냠냠 회복" : "치즈를 놓쳤어요!", ev.phase === "stopped" ? "#fff176" : "#ffd54f");
      else if (ev.type === "duelSkill") floater(ev.x, ev.y, 1.3, ev.name, "#ffe082");
      else if (ev.type === "fishGold") toast("생선 가게 +" + ev.gold + "G");
      else if (ev.type === "earlyBonus") toast("일찍 부르기 +" + ev.gold + "G");
      else if (ev.type === "end") {
        var r = ev.result;
        setTimeout(function () {
          showStartScreen(r.win ? "승리! " + "★★★".slice(0, r.stars) + "☆☆☆".slice(r.stars) : "패배",
            (r.win ? "남은 생명 " + game.lives : "웨이브 " + game.waveIndex + "에서 무너졌어요") +
            "\n같은 맵을 다시 하거나 다른 맵을 골라요.", "end");
        }, 600);
      }
    });
  }

  // ---------- 루프 ----------
  var last = performance.now(), hudTimer = 0, STEP = 1 / 60, acc = 0;
  function frame(now) {
    var real = Math.min(0.1, (now - last) / 1000);
    last = now;
    var events = [];
    if (game && !paused && !game.result) {
      duelInput();
      acc += real * (game.duel ? 1 : speed); // 보스전은 항상 1배속 (나머지 세계는 sim 에서 느려짐)
      while (acc >= STEP) { game.update(STEP); acc -= STEP; }
    }
    if (game) {
      events = game.drainEvents();
      handleEvents(events);
      view.sync(game, paused ? 0 : real * (game.duel ? 1 : speed), events);
      if (game.duel) refreshDuelUi();
      hudTimer += real;
      if (hudTimer > 0.15 || events.length) { hudTimer = 0; updateHud(); }
    }
    view.updateCamera(game, real);
    view.render();
    requestAnimationFrame(frame);
  }

  function layout() {
    view.hudMargins = { top: $("topbar").offsetHeight, bottom: $("roster").offsetHeight };
    view.fit();
  }
  window.addEventListener("resize", layout);
  window.addEventListener("orientationchange", function () { setTimeout(layout, 200); });
  window.__td = { view: view, newGame: newGame, select: function (x) { select(x); }, get paused() { return paused; } };

  view.hudMargins = { top: $("topbar").offsetHeight, bottom: $("roster").offsetHeight };
  game = new TDSim.Game(DATA, currentMap);
  applyDuelOpts();
  view.buildBoard(game);
  window.__td.game = game;
  updateHud();
  var INTRO = "길 옆 풀밭에 타워를 지어 마을을 지켜요.\n타워는 3단계까지 올린 뒤 특화 타워로 전직해요.\n영웅 고양이는 언제든 끌어서 옮길 수 있어요.\n보스가 고양이와 마주치면 보스전! 고양이를 직접 조작해요.\nPC: 1~6 타워, C 고양이, Space 웨이브 시작";

  // 블렌더 에셋 불러오기 (assets/manifest.js). 없거나 실패한 것은 도형 모델로 대체
  var assets = window.TDAssets && window.ASSET_MANIFEST ? new TDAssets(window.ASSET_MANIFEST) : null;
  window.__td.assets = assets;
  function applyIcons() {
    if (!assets) return;
    TYPES.concat(["cat"]).forEach(function (type) {
      var src = assets.icon(type === "cat" ? "unit.cat" : "tower." + type);
      var el = type === "cat" ? catCard : cards[type];
      var holder = el && el.querySelector(".tw");
      if (!src || !holder) return;
      var img = document.createElement("img");
      img.className = "tw-img"; img.src = src; img.alt = "";
      holder.replaceWith(img);
    });
  }
  if (assets) {
    view.setAssets(assets);
    showStartScreen("타워 디펜스", "3D 모델 불러오는 중…", null);
    $("ovMaps").innerHTML = "";
    assets.load(function (n, total) { $("ovText").textContent = "3D 모델 불러오는 중… " + n + "/" + total; }).then(function () {
      var note = "";
      if (assets.errors.length) {
        console.warn("에셋 불러오기 실패:", assets.errors);
        note = location.protocol === "file:" ? "\n\n(3D 모델 파일은 '게임 실행' 방법으로 열어야 보여요. docs/ASSET_GUIDE.md 참고)" : "\n\n(일부 에셋을 못 불러와 기본 도형으로 표시해요)";
      }
      window.__td.assetsReady = true;
      applyIcons();
      view.buildBoard(game);
      showStartScreen("타워 디펜스", INTRO + note, null);
    });
  } else showStartScreen("타워 디펜스", INTRO, null);
  requestAnimationFrame(frame);
})();
