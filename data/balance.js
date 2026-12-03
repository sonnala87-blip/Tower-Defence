// 밸런스 데이터 (모든 수치는 여기서만 수정)
// 아래 객체는 순수 JSON 형식이라 Unity 이식 때 그대로 .json 으로 옮길 수 있다.
// (file:// 로 열어도 동작하도록 fetch 대신 스크립트로 불러온다)
//
// 피해 종류: physical = 방어력만큼 차감(최소 1), magic = 방어력 무시
(function (root) {
  var GAME_DATA = {
    "grid": { "cols": 16, "rows": 9 },

    "economy": {
      "startGold": 220,
      "lives": 20,
      "clearBonusBase": 20,
      "clearBonusPerWave": 5,
      "earlyCallGoldPerSec": 2,
      "prepTime": 20,
      "sellRefund": 0.7,
      "enemyHpGrowthPerWave": 1.13
    },

    // 타워: 1~3단계 업그레이드 후 3단계에서 특화 타워로 전직
    "towers": {
      "arrow": {
        "name": "화살 타워", "color": "#8d6e63", "key": "1",
        "desc": "싸고 빠른 기본 타워. 방어력 낮은 적에 강하고 공중 공격 가능.",
        "air": true, "dmgType": "physical", "projectile": "arrow", "projectileSpeed": 14, "target": "first",
        "levels": [
          { "cost": 70, "damage": 8,  "interval": 0.6, "range": 3.0 },
          { "cost": 50, "damage": 12, "interval": 0.6, "range": 3.3 },
          { "cost": 80, "damage": 17, "interval": 0.55, "range": 3.6 }
        ],
        "specials": ["ranger", "musket"]
      },
      "barracks": {
        "name": "병영", "color": "#5c6bc0", "key": "2",
        "desc": "병사를 내보내 길을 막고 직접 싸움. 적은 병사를 공격함.",
        "rallyRange": 2.3, "respawn": 10,
        "levels": [
          { "cost": 80, "unit": "soldier1", "count": 1 },
          { "cost": 60, "unit": "soldier2", "count": 2 },
          { "cost": 90, "unit": "soldier3", "count": 3 }
        ],
        "specials": ["archers", "berserkers", "paladins"]
      },
      "cannon": {
        "name": "포탄 타워", "color": "#607d8b", "key": "3",
        "desc": "지상만 조준. 방어력 높은 적, 뭉친 적에 강함. 폭발은 공중 적도 맞힘.",
        "air": false, "splashHitsAir": true, "dmgType": "physical", "projectile": "bomb", "projectileSpeed": 6, "target": "first",
        "levels": [
          { "cost": 110, "damage": 22, "interval": 2.0, "range": 2.5, "splash": 0.9 },
          { "cost": 70,  "damage": 34, "interval": 2.0, "range": 2.7, "splash": 1.0 },
          { "cost": 110, "damage": 50, "interval": 1.9, "range": 2.9, "splash": 1.1 }
        ],
        "specials": ["mortar", "shock"]
      },
      "magic": {
        "name": "마법 타워", "color": "#7e57c2", "key": "4",
        "desc": "지상·공중 모두 공격, 방어력 무시. 화살보다 느림. 3단계에서 원소 타워로 전직.",
        "air": true, "dmgType": "magic", "projectile": "orb", "projectileSpeed": 9, "target": "first",
        "levels": [
          { "cost": 100, "damage": 15, "interval": 1.4, "range": 2.8 },
          { "cost": 70,  "damage": 24, "interval": 1.4, "range": 3.0 },
          { "cost": 110, "damage": 36, "interval": 1.35, "range": 3.2 }
        ],
        "specials": ["fire", "water", "earth", "light", "dark"]
      }
    },

    // 특화 타워 (3단계 → 전직). ability 는 주기적으로 자동 시전되는 특수 기술
    "specials": {
      "ranger": { "base": "arrow", "name": "레인저 탑", "cost": 180, "color": "#2e7d32",
        "desc": "화살 2발을 서로 다른 적에게 동시 발사.",
        "damage": 18, "interval": 0.45, "range": 3.8, "multishot": 2,
        "ability": { "id": "arrowRain", "name": "화살비", "cooldown": 10, "radius": 1.2, "damage": 25, "ticks": 3,
          "desc": "적이 가장 많은 곳에 화살비 3회 (회당 25)" } },
      "musket": { "base": "arrow", "name": "저격 탑", "cost": 180, "color": "#37474f",
        "desc": "사거리 5.5, 방어력 무시, 체력 높은 적부터 노림.",
        "damage": 70, "interval": 2.2, "range": 5.5, "dmgType": "magic", "target": "strongest", "projectile": "bullet", "projectileSpeed": 30,
        "ability": { "id": "headshot", "name": "헤드샷", "cooldown": 14, "damage": 350,
          "desc": "체력이 가장 높은 적에게 350 피해" } },

      "mortar": { "base": "cannon", "name": "대형 박격포", "cost": 230, "color": "#455a64",
        "desc": "더 멀리, 더 넓게 폭발.",
        "damage": 80, "interval": 2.6, "range": 3.6, "splash": 1.4,
        "ability": { "id": "barrage", "name": "융단 폭격", "cooldown": 15, "shells": 5, "damage": 80, "radius": 1.0,
          "desc": "사거리 안 길에 포탄 5발 (각 80, 범위 1칸)" } },
      "shock": { "base": "cannon", "name": "충격 포대", "cost": 230, "color": "#f9a825",
        "desc": "포탄에 맞은 적 0.8초 기절.",
        "damage": 60, "interval": 1.8, "range": 3.0, "splash": 1.1, "stun": 0.8,
        "ability": { "id": "shockwave", "name": "충격파", "cooldown": 12, "damage": 40, "stun": 1.5,
          "desc": "사거리 안 지상 적 전체 40 피해 + 1.5초 기절" } },

      "archers": { "base": "barracks", "name": "궁수 병영", "cost": 200, "color": "#43a047", "unit": "archer", "count": 3,
        "desc": "체력·방어력 낮지만 공격력 높은 원거리 병사. 공중 공격 가능." },
      "berserkers": { "base": "barracks", "name": "광전사 병영", "cost": 200, "color": "#e53935", "unit": "berserker", "count": 3,
        "desc": "보통 체력·방어력, 높은 공격력, 빠른 공격 속도, 광역 공격." },
      "paladins": { "base": "barracks", "name": "성기사 병영", "cost": 200, "color": "#fdd835", "unit": "paladin", "count": 3,
        "desc": "높은 체력·방어력, 낮은 공격력. 체력이 절반 아래면 자신을 치유." },

      "fire": { "base": "magic", "name": "불의 원소 탑", "cost": 250, "color": "#ff5722",
        "desc": "화염구가 떨어진 곳 지름 3칸에 3초간 불길(초당 12). 불길에 닿은 적은 화상: 5초간 최대 체력의 10%.",
        "damage": 30, "interval": 1.6, "range": 3.2, "projectile": "fireball",
        "zone": { "radius": 1.5, "duration": 3, "dps": 12 }, "burn": { "pct": 0.10, "duration": 5 },
        "ability": { "id": "meteor", "name": "메테오", "cooldown": 14, "damage": 220, "radius": 1.2, "rockHits": 10,
          "desc": "적이 많은 곳에 메테오 220 피해. 운석이 길을 막고 10회 맞으면 파괴" } },
      "water": { "base": "magic", "name": "물의 원소 탑", "cost": 250, "color": "#039be5",
        "desc": "폭포 물줄기로 적을 길 뒤로 3칸 밀침. 물줄기가 지나는 길의 모든 적도 함께 밀려남.",
        "damage": 25, "interval": 2.6, "range": 3.2, "projectile": "torrent", "push": 3, "pushWidth": 0.6,
        "ability": { "id": "blizzard", "name": "블리자드", "cooldown": 15, "radius": 2.0, "damage": 40, "freeze": 3,
          "desc": "반경 2칸 눈보라: 40 피해 + 3초 빙결" } },
      "earth": { "base": "magic", "name": "대지의 원소 탑", "cost": 250, "color": "#8d6e63",
        "desc": "바위를 던져 주변까지 피해, 맞은 적 방어력 5초간 -4.",
        "damage": 45, "interval": 1.8, "range": 3.0, "projectile": "boulder", "splash": 0.8, "armorShred": 4, "shredDuration": 5,
        "ability": { "id": "quake", "name": "대지진", "cooldown": 14, "damage": 60, "stun": 1.5,
          "desc": "사거리 안 지상 적 전체 60 피해 + 1.5초 기절" } },
      "light": { "base": "magic", "name": "빛의 원소 탑", "cost": 250, "color": "#fff176",
        "desc": "빛줄기가 적 3명에게 연쇄. 사거리 안 아군 병사·고양이를 2초마다 15 회복.",
        "damage": 35, "interval": 1.5, "range": 3.4, "projectile": "beam", "chain": 3, "chainFalloff": 0.8,
        "heal": { "amount": 15, "interval": 2 },
        "ability": { "id": "judgment", "name": "심판", "cooldown": 16, "damage": 250, "expose": 0.3, "exposeDuration": 6,
          "desc": "체력 높은 적에게 빛기둥 250 피해 + 6초간 받는 피해 +30%" } },
      "dark": { "base": "magic", "name": "어둠의 원소 탑", "cost": 250, "color": "#6a1b9a",
        "desc": "저주: 3초간 이동 -25%, 받는 피해 +20%. 체력 12% 이하 적(보스 제외) 즉사.",
        "damage": 28, "interval": 1.5, "range": 3.2, "projectile": "curse", "curse": { "slow": 0.25, "vuln": 0.2, "duration": 3 }, "execute": 0.12,
        "ability": { "id": "blackhole", "name": "블랙홀", "cooldown": 18, "radius": 1.5, "duration": 2.5, "dps": 30,
          "desc": "반경 1.5칸 적을 빨아들여 2.5초간 붙잡고 초당 30 피해" } }
    },

    // 아군 유닛 (적이 공격할 수 있는 대상). cap = 동시에 막는 적 수
    "units": {
      "soldier1":  { "name": "병사",   "hp": 60,  "armor": 2, "damage": 6,  "interval": 1.0, "range": 0.45, "cap": 1, "speed": 2.0, "color": "#90a4ae" },
      "soldier2":  { "name": "병사",   "hp": 90,  "armor": 3, "damage": 9,  "interval": 1.0, "range": 0.45, "cap": 1, "speed": 2.0, "color": "#78909c" },
      "soldier3":  { "name": "정예병", "hp": 130, "armor": 4, "damage": 12, "interval": 1.0, "range": 0.45, "cap": 1, "speed": 2.0, "color": "#546e7a" },
      "archer":    { "name": "궁수",   "hp": 80,  "armor": 1, "damage": 22, "interval": 1.0, "range": 2.5,  "cap": 1, "speed": 2.0, "air": true, "color": "#43a047" },
      "berserker": { "name": "광전사", "hp": 160, "armor": 4, "damage": 26, "interval": 0.6, "range": 0.5,  "cap": 1, "speed": 2.2, "splash": 0.8, "color": "#e53935" },
      "paladin":   { "name": "성기사", "hp": 300, "armor": 9, "damage": 10, "interval": 1.0, "range": 0.45, "cap": 2, "speed": 1.8,
        "selfHeal": { "threshold": 0.5, "pct": 0.35, "cooldown": 7 }, "color": "#fdd835" },
      "cat":       { "name": "영웅 고양이", "hp": 320, "armor": 4, "damage": 20, "interval": 0.8, "range": 0.5, "cap": 2, "speed": 2.6,
        "regen": 8, "respawn": 12, "guard": 1.2, "color": "#ffb74d" }
    },

    // 보스전: 보스가 영웅 고양이와 마주치면 영웅 시점으로 바뀌고 직접 조작
    // slow = 나머지 세계의 시간 배율, duration = 보스전 길이(초), heroDamageMult = 보스전 중 고양이 평타 배율, intro = 보스 등장 연출 시간(초, 이 동안 세계 정지)
    "duel": {
      "triggerRange": 1.3, "intro": 2.8, "duration": 30, "slow": 0.35, "arenaRadius": 3.2, "bossBody": 0.55,
      "heroSpeedMult": 1.1, "heroDamageMult": 2,
      "firstAttack": 2.2, "staggerTime": 2.5, "staggerBonus": 0.5, "staggerRange": 2.4, "retriggerDelay": 12,
      "pattern": [
        { "id": "slam", "name": "내려찍기", "target": "hero", "radius": 0.9, "warn": 1.1, "damage": 90, "interval": 2.4 },
        { "id": "slam", "name": "내려찍기", "target": "hero", "radius": 0.9, "warn": 0.9, "damage": 90, "interval": 2.6 },
        { "id": "wave", "name": "충격파",   "target": "self", "radius": 1.9, "warn": 1.4, "damage": 70, "interval": 3.2 }
      ],
      "attack": { "name": "평타", "key": "F", "cooldown": 0.32, "comboWindow": 0.75, "combo": [1, 1, 1.8], "reach": 1.1, "lunge": 0.4,
        "desc": "누를 때마다 1타·2타·3타(강타) 연속 베기" },
      "skills": {
        "spin": { "name": "회전 베기",   "key": "Q", "cooldown": 5,   "radius": 1.3, "damage": 150, "desc": "주변 적 모두에게 150 피해" },
        "dash": { "name": "구르기",      "key": "E", "cooldown": 2.5, "distance": 2.2, "time": 0.25, "invuln": 0.4, "desc": "이동 방향으로 굴러 공격을 피함 (잠깐 무적)" },
        "roar": { "name": "용기의 함성", "key": "R", "cooldown": 14,  "radius": 2.5, "healPct": 0.35, "desc": "고양이와 주변 병사 체력 35% 회복" }
      }
    },

    "enemies": {
      "grunt":   { "name": "졸개",   "hp": 40,   "speed": 1.0, "armor": 0, "reward": 5,   "lifeDamage": 1,  "flying": false, "attack": 5,  "attackInterval": 1.0 },
      "runner":  { "name": "질주자", "hp": 25,   "speed": 2.0, "armor": 0, "reward": 6,   "lifeDamage": 1,  "flying": false, "attack": 3,  "attackInterval": 0.8 },
      "swarm":   { "name": "떼거지", "hp": 15,   "speed": 1.2, "armor": 0, "reward": 2,   "lifeDamage": 1,  "flying": false, "attack": 2,  "attackInterval": 0.8 },
      "armored": { "name": "중갑병", "hp": 200,  "speed": 0.6, "armor": 5, "reward": 15,  "lifeDamage": 2,  "flying": false, "attack": 12, "attackInterval": 1.2 },
      "flyer":   { "name": "비행체", "hp": 60,   "speed": 1.4, "armor": 0, "reward": 10,  "lifeDamage": 1,  "flying": true,  "attack": 0,  "attackInterval": 1.0 },
      "boss":    { "name": "보스",   "hp": 1500, "speed": 0.5, "armor": 3, "reward": 100, "lifeDamage": 10, "flying": false, "attack": 40, "attackInterval": 1.5, "boss": true }
    },

    "waves": [
      { "groups": [["grunt", 8, 1.0, 0]] },
      { "groups": [["grunt", 12, 0.9, 0]] },
      { "groups": [["grunt", 15, 0.8, 0]] },
      { "groups": [["grunt", 10, 0.9, 0], ["runner", 6, 0.7, 4]] },
      { "groups": [["swarm", 16, 0.35, 0], ["grunt", 6, 1.0, 3]] },
      { "groups": [["swarm", 24, 0.3, 0], ["runner", 6, 0.6, 5]] },
      { "groups": [["armored", 4, 2.5, 0], ["grunt", 10, 0.8, 2]] },
      { "groups": [["flyer", 6, 1.2, 0], ["grunt", 12, 0.7, 1]] },
      { "groups": [["flyer", 8, 1.0, 0], ["swarm", 16, 0.3, 3], ["runner", 6, 0.6, 8]] },
      { "groups": [["grunt", 15, 0.6, 0], ["armored", 6, 2.0, 3], ["runner", 10, 0.5, 6], ["flyer", 6, 1.0, 10], ["swarm", 16, 0.3, 14]] },
      { "groups": [["armored", 8, 1.6, 0], ["swarm", 24, 0.25, 4]] },
      { "groups": [["runner", 20, 0.4, 0], ["flyer", 10, 0.8, 5]] },
      { "groups": [["armored", 10, 1.4, 0], ["flyer", 10, 0.8, 3], ["swarm", 24, 0.25, 8]] },
      { "groups": [["grunt", 25, 0.4, 0], ["runner", 15, 0.4, 4], ["armored", 10, 1.2, 8], ["flyer", 12, 0.7, 10]] },
      { "groups": [["boss", 1, 1.0, 0], ["armored", 6, 1.5, 2], ["runner", 10, 0.5, 5], ["flyer", 8, 0.8, 8], ["swarm", 24, 0.25, 10]] }
    ],

    "maps": [
      { "id": "plains", "name": "맵 1 · 평원",
        "desc": "길고 굽은 길 하나. 건설 칸 넉넉.",
        "paths": [
          [[-1, 1], [3, 1], [3, 6], [7, 6], [7, 2], [12, 2], [12, 7], [16, 7]]
        ],
        "blocked": [[0, 4], [1, 7], [5, 0], [9, 4], [9, 8], [14, 0], [15, 4], [10, 5]] },
      { "id": "canyon", "name": "맵 2 · 협곡",
        "desc": "길이 두 갈래로 갈렸다 합쳐짐. 건설 칸 적음.",
        "paths": [
          [[-1, 4], [2, 4], [2, 1], [8, 1], [8, 4], [16, 4]],
          [[-1, 4], [2, 4], [2, 7], [8, 7], [8, 4], [16, 4]]
        ],
        "blocked": [
          [0, 0], [1, 0], [2, 0], [3, 0], [4, 0], [5, 0], [6, 0], [7, 0], [8, 0], [9, 0], [10, 0], [11, 0], [12, 0], [13, 0], [14, 0], [15, 0],
          [0, 8], [1, 8], [2, 8], [3, 8], [4, 8], [5, 8], [6, 8], [7, 8], [8, 8], [9, 8], [10, 8], [11, 8], [12, 8], [13, 8], [14, 8], [15, 8],
          [4, 3], [6, 3], [5, 4], [4, 5], [6, 5], [10, 2], [14, 2], [11, 6], [13, 6], [0, 1], [0, 7]
        ] }
    ]
  };

  if (typeof module === "object" && module.exports) module.exports = GAME_DATA;
  else root.GAME_DATA = GAME_DATA;
})(typeof self !== "undefined" ? self : this);
