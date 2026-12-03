// 에셋 목록 (블렌더에서 만든 3D 모델, 이펙트, 배경, 아이콘)
// - file 에 경로를 적으면 그 에셋을 쓰고, null 이면 지금의 도형 모델을 그대로 쓴다.
// - 경로는 assets/ 폴더 기준. 규격은 docs/ASSET_GUIDE.md 참고.
// - 항목 ID 는 게임 데이터의 ID 와 같다. ID 는 바꾸지 말 것.
(function (root) {
  var M = {
    basePath: "assets/",

    // 공통 그림체: 세계관 바이블 기준(굵은 진갈색 외곽선 + 셀 셰이딩)
    style: {
      toon: true,              // 모델 재질을 3단 셀 셰이딩으로 바꿈 (false 면 블렌더 재질 그대로)
      toonSteps: [0.45, 0.75, 1.0],
      outline: true,
      outlineColor: "#3e2723", // 진갈색
      outlineWidth: 0.018      // 칸 단위 (1칸 = 1m)
    },

    // ---------------- 3D 모델 (GLB) ----------------
    // 공통 옵션: scale(배율), y(높이 보정), rotY(도 단위 회전), anims(동작 이름 바꿔 부르기)
    // 동작 이름 규칙: idle, walk, attack, hit, die, skill (대소문자·접두어 무시, "Armature|Walk" 도 인식)
    models: {
      // 타워: tower.<종류>.<단계> → 없으면 tower.<종류> 를 모든 단계에 사용
      "tower.arrow": { file: null },
      "tower.arrow.2": { file: null },
      "tower.arrow.3": { file: null },
      "tower.barracks": { file: null },
      "tower.barracks.2": { file: null },
      "tower.barracks.3": { file: null },
      "tower.cannon": { file: null },
      "tower.cannon.2": { file: null },
      "tower.cannon.3": { file: null },
      "tower.magic": { file: null },
      "tower.magic.2": { file: null },
      "tower.magic.3": { file: null },
      "tower.trap": { file: null },
      "tower.trap.2": { file: null },
      "tower.trap.3": { file: null },
      "tower.support": { file: null },
      "tower.support.2": { file: null },
      "tower.support.3": { file: null },
      // 특화 타워: tower.special.<특화 ID>
      "tower.special.ranger": { file: null },
      "tower.special.musket": { file: null },
      "tower.special.mortar": { file: null },
      "tower.special.shock": { file: null },
      "tower.special.archers": { file: null },
      "tower.special.berserkers": { file: null },
      "tower.special.paladins": { file: null },
      "tower.special.fire": { file: null },
      "tower.special.water": { file: null },
      "tower.special.earth": { file: null },
      "tower.special.light": { file: null },
      "tower.special.dark": { file: null },
      "tower.special.spike": { file: null },
      "tower.special.sticky": { file: null },
      "tower.special.net": { file: null },
      "tower.special.firework": { file: null },
      "tower.special.cheese": { file: null },
      "tower.special.cheer": { file: null },
      "tower.special.watch": { file: null },
      "tower.special.clinic": { file: null },
      "tower.special.fish": { file: null },
      "tower.special.starlight": { file: null },

      // 아군 유닛: unit.<종류> (병사 1~3단계는 없으면 unit.soldier 사용)
      "unit.cat": { file: "models/sample/cat_sample.glb", scale: 1.0 },   // 샘플 (블렌더 모델로 교체)
      "unit.soldier": { file: null },
      "unit.soldier1": { file: null },
      "unit.soldier2": { file: null },
      "unit.soldier3": { file: null },
      "unit.archer": { file: null },
      "unit.berserker": { file: null },
      "unit.paladin": { file: null },
      "unit.rock": { file: null },        // 메테오 운석

      // 적: enemy.<ID>
      "enemy.grunt": { file: null },
      "enemy.runner": { file: null },
      "enemy.swarm": { file: null },
      "enemy.armored": { file: null },
      "enemy.flyer": { file: null },
      "enemy.boss": { file: null },

      // 투사체: proj.<종류>
      "proj.arrow": { file: null },
      "proj.bomb": { file: null },
      "proj.orb": { file: null },
      "proj.bullet": { file: null },
      "proj.fireball": { file: null },
      "proj.boulder": { file: null },
      "proj.curse": { file: null }
    },

    // ---------------- 스킬 이펙트 (스프라이트 시트 PNG) ----------------
    // 한 장에 같은 크기 칸으로 프레임을 왼쪽 위부터 오른쪽으로 배치.
    // cols×rows 칸, frames 장, fps 재생 속도, size 지름(칸), blend: "normal" | "add"(빛나는 효과)
    // loop: true 면 지역이 남아 있는 동안 반복 (불길, 블랙홀)
    // ground: true 면 바닥에 눕혀 깔고(위에서 본 그림), 아니면 항상 카메라를 보는 그림(옆에서 본 그림)
    // 바닥 효과의 크기는 스킬 반경에 맞춰 자동 조절된다
    effects: {
      "fx.explode": { file: null, cols: 4, rows: 4, frames: 16, fps: 30, size: 2.0, blend: "add" },
      "fx.meteor": { file: null, cols: 4, rows: 4, frames: 16, fps: 24, size: 3.0, blend: "add" },
      "fx.kill": { file: null, cols: 4, rows: 2, frames: 8, fps: 24, size: 1.0, blend: "normal" },
      "fx.blizzard": { file: null, cols: 4, rows: 4, frames: 16, fps: 16, size: 4.0, blend: "add", ground: true },
      "fx.quake": { file: null, cols: 4, rows: 4, frames: 16, fps: 20, size: 5.0, blend: "normal", ground: true },
      "fx.shockwave": { file: null, cols: 4, rows: 4, frames: 16, fps: 24, size: 5.0, blend: "add", ground: true },
      "fx.judgment": { file: null, cols: 4, rows: 4, frames: 16, fps: 20, size: 1.6, blend: "add" },
      "fx.arrowRain": { file: null, cols: 4, rows: 4, frames: 16, fps: 16, size: 2.4, blend: "normal" },
      "fx.heal": { file: null, cols: 4, rows: 2, frames: 8, fps: 16, size: 0.8, blend: "add" },
      "fx.upgrade": { file: null, cols: 4, rows: 4, frames: 16, fps: 24, size: 1.6, blend: "add" },
      "fx.fireZone": { file: null, cols: 4, rows: 4, frames: 16, fps: 16, size: 3.0, blend: "add", loop: true, ground: true },
      "fx.blackhole": { file: null, cols: 4, rows: 4, frames: 16, fps: 16, size: 3.0, blend: "normal", loop: true, ground: true }
    },

    // ---------------- 맵 배경 ----------------
    // ground: 위에서 내려다본 바닥 그림 PNG (16×9칸, 권장 2048×1152) → 타일 색 대신 사용
    // model: 맵 전체 디오라마 GLB (길·장식 포함) → 바닥 타일과 장식 대신 사용
    // backdrop: 하늘·먼 배경 그림 PNG/JPG (화면 뒤에 깔림)
    maps: {
      plains: { ground: null, model: null, backdrop: null },
      canyon: { ground: null, model: null, backdrop: null }
    },

    // ---------------- UI 아이콘 (PNG, 정사각형 128px 권장) ----------------
    icons: {
      "tower.arrow": null,
      "tower.barracks": null,
      "tower.cannon": null,
      "tower.magic": null,
      "tower.trap": null,
      "tower.support": null,
      "unit.cat": null
    }
  };

  if (typeof module === "object" && module.exports) module.exports = M;
  else root.ASSET_MANIFEST = M;
})(typeof self !== "undefined" ? self : this);
