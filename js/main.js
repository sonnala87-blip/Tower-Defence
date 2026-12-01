// 화면(UI), 입력(마우스·터치 공통 Pointer Events), 게임 루프
(function () {
  "use strict";
  var DATA = window.GAME_DATA;
  var $ = function (id) { return document.getElementById(id); };

  var stage = $("stage");
  var view = new TDView(stage, DATA);
  var game = null;
  var speed = 1, paused = true;
  var armed = null;          // 탭-탭 배치용으로 고른 영웅 id
  var selected = null;       // 선택한 배치 영웅 uid
  var drag = null;           // 드래그 상태
  var hover = null;          // PC 마우스 위치의 칸
  var hintShown = true;
  var DRAG_PX = 8;

  // ---------- 영웅 카드 ----------
  var cards = {};
  DATA.heroes.forEach(function (h) {
    var el = document.createElement("div");
    el.className = "hero-card";
    el.style.setProperty("--c", h.color);
    el.innerHTML = '<span class="key">' + h.key + '</span><span class="tri"></span><span class="txt"><span class="nm">' + h.name +
      '</span><span class="cost">' + h.cost + "G</span></span>";
    el.title = h.role + " · " + h.desc;
    el.addEventListener("pointerdown", function (ev) { onCardDown(ev, h.id); });
    $("roster").appendChild(el);
    cards[h.id] = el;
  });

  function refreshCards() {
    DATA.heroes.forEach(function (h) {
      var el = cards[h.id], dep = game.deployedOf(h.id);
      el.classList.toggle("deployed", !!dep);
      el.classList.toggle("poor", !dep && game.gold < h.cost);
      el.classList.toggle("armed", armed === h.id);
      el.querySelector(".cost").textContent = dep ? "Lv" + dep.level + " 출전" : h.cost + "G";
    });
  }

  // ---------- 시작 / 재시작 ----------
  var currentMap = DATA.maps[0].id;
  function newGame(mapId) {
    currentMap = mapId || currentMap;
    game = new TDSim.Game(DATA, currentMap);
    view.clearUnits();
    view.buildBoard(game);
    armed = null; selected = null; drag = null;
    $("waveTotal").textContent = game.totalWaves();
    hidePanel();
    hideOverlay();
    paused = false;
    window.__td.game = game;
    updateHud();
  }

  function showStartScreen(title, text, showRetry) {
    paused = true;
    $("ovTitle").textContent = title;
    $("ovText").textContent = text;
    var maps = $("ovMaps");
    maps.innerHTML = "";
    DATA.maps.forEach(function (m) {
      var b = document.createElement("button");
      b.innerHTML = m.name + "<small>" + m.desc + "</small>";
      b.addEventListener("click", function () { newGame(m.id); });
      maps.appendChild(b);
    });
    $("ovRetry").classList.toggle("hidden", !showRetry);
    $("ovCopy").classList.toggle("hidden", !game || !game.log.length);
    $("ovResume").classList.toggle("hidden", !(game && !game.result && showRetry === "menu"));
    $("overlay").classList.remove("hidden");
  }
  function hideOverlay() { $("overlay").classList.add("hidden"); }

  $("ovRetry").addEventListener("click", function () { newGame(currentMap); });
  $("ovResume").addEventListener("click", function () { hideOverlay(); paused = false; updateHud(); });
  $("ovCopy").addEventListener("click", copyLog);
  $("btnMenu").addEventListener("click", function () {
    showStartScreen("일시정지", "맵을 고르면 새로 시작해요.", "menu");
    $("ovRetry").classList.remove("hidden");
    $("ovRetry").textContent = "처음부터";
  });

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
  function startWave() {
    if (game && game.startWave()) { paused = false; hideHint(); updateHud(); }
  }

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
  function selectHero(uid) {
    selected = uid;
    armed = null;
    refreshPanel();
    $("panel").classList.remove("hidden");
    updateHud();
  }
  function hidePanel() { selected = null; $("panel").classList.add("hidden"); }

  function refreshPanel() {
    var h = game.heroByUid(selected);
    if (!h) { hidePanel(); return; }
    var def = game.heroDefs[h.id], st = game.heroStats(h), cost = game.upgradeCost(h);
    $("pName").textContent = def.name;
    $("pLevel").textContent = "Lv " + h.level + "/" + DATA.heroLevels.maxLevel;
    var s = "<b>" + def.role + "</b> · " + def.desc + "<br>피해 <b>" + Math.round(st.damage * 10) / 10 + "</b>" +
      (st.buff ? ' <span style="color:#ffca28">(+' + Math.round(st.buff * 100) + "%)</span>" : "") +
      " · 간격 <b>" + st.interval + "s</b> · 사거리 <b>" + st.range.toFixed(1) + "</b>";
    if (st.auraBonus) s += "<br>응원 범위 <b>" + st.auraRange.toFixed(1) + "</b> · 공격력 <b>+" + Math.round(st.auraBonus * 100) + "%</b>";
    $("pStats").innerHTML = s;
    var up = $("pUpgrade");
    if (cost === null) { up.textContent = "최대 레벨"; up.disabled = true; }
    else { up.textContent = "레벨업 " + cost + "G"; up.disabled = game.gold < cost || !!game.result; }
    $("pRecall").textContent = "퇴각 +" + game.recallValue(h) + "G";
    if (!drag) view.showOverlay(h.tx, h.ty, st.range, null, st.auraRange);
  }
  $("pClose").addEventListener("click", function () { hidePanel(); view.hideOverlay(); });
  $("pUpgrade").addEventListener("click", function () { if (selected && game.upgrade(selected)) updateHud(); });
  $("pRecall").addEventListener("click", function () {
    if (selected && game.recall(selected)) { hidePanel(); view.hideOverlay(); updateHud(); }
  });

  // ---------- 입력: 드래그로 투입 / 재배치 ----------
  function heroRange(heroId, level) {
    var def = game.heroDefs[heroId];
    return def.range + DATA.heroLevels.rangePerLevel * ((level || 1) - 1);
  }

  function onCardDown(ev, heroId) {
    if (!game || game.result || !$("overlay").classList.contains("hidden")) return;
    ev.preventDefault();
    var dep = game.deployedOf(heroId);
    drag = { mode: dep ? "move" : "new", heroId: heroId, uid: dep ? dep.uid : null, sx: ev.clientX, sy: ev.clientY,
      started: false, fromCard: true, pointerId: ev.pointerId };
  }

  stage.addEventListener("pointerdown", function (ev) {
    if (!game || game.result) return;
    var p = view.pickTile(ev.clientX, ev.clientY);
    if (!p) return;
    var h = game.heroAt(p.tx, p.ty);
    if (h) {
      drag = { mode: "move", heroId: h.id, uid: h.uid, sx: ev.clientX, sy: ev.clientY, started: false, fromCard: false, pointerId: ev.pointerId };
      return;
    }
    if (armed) {
      if (game.isBuildable(p.tx, p.ty) && game.canDeploy(armed)) {
        var nh = game.deploy(armed, p.tx, p.ty);
        armed = null;
        hideHint();
        if (nh) selectHero(nh.uid);
      } else if (!game.isBuildable(p.tx, p.ty)) toast("여기엔 놓을 수 없어요");
      updateHud();
      return;
    }
    hidePanel();
    view.hideOverlay();
    updateHud();
  });

  window.addEventListener("pointermove", function (ev) {
    if (!game) return;
    if (!drag) {
      if (armed && ev.pointerType === "mouse") {
        var hp = view.pickTile(ev.clientX, ev.clientY);
        if (hp) { hover = hp; view.showOverlay(hp.tx, hp.ty, heroRange(armed), game.isBuildable(hp.tx, hp.ty), game.heroDefs[armed].aura && game.heroDefs[armed].aura.range); }
      }
      return;
    }
    if (ev.pointerId !== drag.pointerId) return;
    if (!drag.started) {
      if (Math.hypot(ev.clientX - drag.sx, ev.clientY - drag.sy) < DRAG_PX) return;
      if (drag.mode === "new" && !game.canDeploy(drag.heroId)) {
        toast(game.gold < game.heroDefs[drag.heroId].cost ? "골드가 부족해요" : "투입할 수 없어요");
        drag = null;
        return;
      }
      drag.started = true;
      drag.ghost = view.makeGhost(drag.heroId);
      if (drag.mode === "move") game.setLifted(drag.uid, true);
      armed = null;
      hidePanel();
      hideHint();
    }
    var p = view.pickTile(ev.clientX, ev.clientY);
    if (!p) return;
    drag.tile = p;
    drag.ghost.position.set(p.x, 0.25, p.y);
    var lvl = drag.uid ? game.heroByUid(drag.uid).level : 1;
    var def = game.heroDefs[drag.heroId];
    var valid = game.isBuildable(p.tx, p.ty, drag.uid);
    view.showOverlay(p.tx, p.ty, heroRange(drag.heroId, lvl), valid,
      def.aura ? def.aura.range + DATA.heroLevels.rangePerLevel * (lvl - 1) : 0);
  });

  function endDrag(ev, cancelled) {
    if (!drag || (ev && ev.pointerId !== drag.pointerId)) return;
    var d = drag;
    drag = null;
    if (!d.started) {
      // 탭
      if (d.mode === "move") selectHero(d.uid);
      else if (game.canDeploy(d.heroId)) {
        armed = armed === d.heroId ? null : d.heroId;
        hidePanel();
        if (armed) toast("놓을 칸을 누르세요");
        view.hideOverlay();
      } else toast("골드가 부족해요");
      updateHud();
      return;
    }
    view.scene.remove(d.ghost);
    view.hideOverlay();
    var t = d.tile, ok = false;
    if (!cancelled && t) {
      if (d.mode === "new") { var nh = game.deploy(d.heroId, t.tx, t.ty); ok = !!nh; if (nh) selectHero(nh.uid); }
      else { ok = game.move(d.uid, t.tx, t.ty); if (ok) selectHero(d.uid); }
    }
    if (!ok && d.mode === "move") game.setLifted(d.uid, false);
    if (!ok && !cancelled && t) toast("여기엔 놓을 수 없어요");
    updateHud();
  }
  window.addEventListener("pointerup", function (ev) { endDrag(ev, false); });
  window.addEventListener("pointercancel", function (ev) { endDrag(ev, true); });

  // ---------- 키보드 (PC) ----------
  window.addEventListener("keydown", function (ev) {
    if (!game) return;
    var k = ev.key;
    var h = DATA.heroes.filter(function (x) { return x.key === k; })[0];
    if (h) {
      var dep = game.deployedOf(h.id);
      if (dep) selectHero(dep.uid);
      else if (game.canDeploy(h.id)) { armed = armed === h.id ? null : h.id; hidePanel(); updateHud(); }
      return;
    }
    if (k === " ") { ev.preventDefault(); startWave(); }
    else if (k === "p" || k === "P") togglePause();
    else if (k === "f" || k === "F") { speed = speed === 1 ? 2 : 1; updateHud(); }
    else if (k === "u" || k === "U") { if (selected && game.upgrade(selected)) updateHud(); }
    else if (k === "Escape") { armed = null; hidePanel(); view.hideOverlay(); updateHud(); }
  });

  // ---------- 디버그 / 로그 ----------
  $("btnDebug").addEventListener("click", function () { $("debug").classList.toggle("hidden"); });
  $("debug").addEventListener("click", function (ev) {
    var a = ev.target.getAttribute("data-dbg");
    if (!a || !game) return;
    if (a === "gold") game.gold += 500;
    if (a === "lives") game.lives += 10;
    if (a === "skip") {
      game.enemies.forEach(function (e) { e.dead = true; });
      game.spawnQueue = [];
      if (game.phase === "prep") game.startWave(), game.spawnQueue = [];
    }
    if (a === "log") copyLog();
    updateHud();
  });

  function copyLog() {
    var text = game ? game.logText() : "";
    console.log(text);
    var done = function () { toast("로그를 복사했어요"); };
    if (navigator.clipboard && navigator.clipboard.writeText) navigator.clipboard.writeText(text).then(done, fallback);
    else fallback();
    function fallback() {
      var ta = document.createElement("textarea");
      ta.value = text; document.body.appendChild(ta); ta.select();
      try { document.execCommand("copy"); done(); } catch (e) { toast("복사 실패: 콘솔 확인"); }
      ta.remove();
    }
  }

  // ---------- 이벤트 처리 ----------
  function handleEvents(events) {
    events.forEach(function (ev) {
      if (ev.type === "kill") floater(ev.enemy.x, ev.enemy.y, ev.enemy.flying ? 1.2 : 0.6, "+" + ev.gold);
      else if (ev.type === "leak") floater(ev.enemy.x, ev.enemy.y, 0.6, "-" + ev.enemy.lifeDamage, "#ff5252");
      else if (ev.type === "waveStart") toast("웨이브 " + ev.wave + (ev.wave === game.totalWaves() ? " · 보스!" : ""));
      else if (ev.type === "waveClear") toast("클리어 +" + ev.gold + "G");
      else if (ev.type === "earlyBonus") toast("일찍 부르기 +" + ev.gold + "G");
      else if (ev.type === "end") {
        var r = ev.result;
        setTimeout(function () {
          showStartScreen(r.win ? "승리! " + "★★★".slice(0, r.stars) + "☆☆☆".slice(r.stars) : "패배",
            (r.win ? "남은 생명 " + game.lives + " · " : "웨이브 " + game.waveIndex + "에서 무너졌어요 · ") +
            "재배치 " + game.moves + "회\n같은 맵을 다시 하거나 다른 맵을 골라요.", true);
          $("ovRetry").textContent = "다시 하기";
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
      acc += real * speed;
      while (acc >= STEP) { game.update(STEP); acc -= STEP; }
      events = game.drainEvents();
    } else if (game) events = game.drainEvents();
    if (game) {
      handleEvents(events);
      view.sync(game, real, events);
      hudTimer += real;
      if (hudTimer > 0.1 || events.length) { hudTimer = 0; updateHud(); }
    }
    view.render();
    requestAnimationFrame(frame);
  }

  function layout() {
    view.hudMargins = { top: $("topbar").offsetHeight, bottom: $("roster").offsetHeight };
    view.fit();
  }
  window.addEventListener("resize", layout);
  window.addEventListener("orientationchange", function () { setTimeout(layout, 200); });
  window.__td = { view: view, newGame: newGame, get paused() { return paused; } };

  // 첫 화면: 맵 1을 미리 깔고 맵 선택 표시
  view.hudMargins = { top: $("topbar").offsetHeight, bottom: $("roster").offsetHeight };
  game = new TDSim.Game(DATA, currentMap);
  view.buildBoard(game);
  window.__td.game = game;
  updateHud();
  showStartScreen("세모귀 디펜스", "세모귀 영웅을 원하는 칸에 투입해 마을을 지켜요.\n투입한 영웅은 언제든 끌어서 자유롭게 옮길 수 있어요(비용·대기 없음).\nPC: 드래그 또는 숫자키 1~5 · Space 웨이브 시작", false);
  requestAnimationFrame(frame);
})();
