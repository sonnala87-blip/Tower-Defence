// 밸런스 데이터 (모든 수치는 여기서만 수정)
// 아래 객체는 순수 JSON 형식이라 Unity 이식 때 그대로 .json 으로 옮길 수 있다.
// (file:// 로 열어도 동작하도록 fetch 대신 스크립트로 불러온다)
(function (root) {
  var GAME_DATA = {
    "grid": { "cols": 16, "rows": 9 },

    "economy": {
      "startGold": 150,
      "lives": 20,
      "clearBonusBase": 20,
      "clearBonusPerWave": 5,
      "earlyCallGoldPerSec": 2,
      "prepTime": 20,
      "recallRefund": 0.7,
      "enemyHpGrowthPerWave": 1.08
    },

    "heroLevels": {
      "maxLevel": 5,
      "upgradeCostMult": [1.0, 1.5, 2.0, 3.0],
      "damagePerLevel": 0.5,
      "rangePerLevel": 0.15
    },

    "heroes": [
      { "id": "archer", "name": "세모 궁수",   "role": "단일 원거리", "color": "#4caf50", "key": "1",
        "cost": 50,  "damage": 10, "interval": 0.6, "range": 3.0, "air": true,
        "projectile": "arrow", "projectileSpeed": 12, "target": "first",
        "desc": "빠르게 연사하는 기본 딜러. 공중 공격 가능." },
      { "id": "bomber", "name": "세모 포격수", "role": "범위 피해",   "color": "#ff7043", "key": "2",
        "cost": 100, "damage": 25, "interval": 1.8, "range": 2.5, "air": false, "splash": 1.0,
        "projectile": "bomb", "projectileSpeed": 6, "target": "first",
        "desc": "떼로 오는 적을 한 번에. 공중은 못 맞힘." },
      { "id": "frost",  "name": "세모 냉기술사", "role": "감속 지원", "color": "#4fc3f7", "key": "3",
        "cost": 75,  "damage": 4,  "interval": 1.0, "range": 2.5, "air": true,
        "slow": 0.4, "slowDuration": 2.0,
        "projectile": "shard", "projectileSpeed": 10, "target": "first",
        "desc": "맞은 적의 이동속도를 2초간 40% 늦춤." },
      { "id": "sniper", "name": "세모 저격수", "role": "강적 처치",   "color": "#ab47bc", "key": "4",
        "cost": 150, "damage": 80, "interval": 3.0, "range": 6.0, "air": true, "pierce": true,
        "projectile": "bullet", "projectileSpeed": 30, "target": "strongest",
        "desc": "방어력 무시. 체력이 가장 높은 적부터 노림." },
      { "id": "bard",   "name": "세모 응원단", "role": "주변 강화",   "color": "#ffca28", "key": "5",
        "cost": 120, "damage": 5,  "interval": 1.0, "range": 2.0, "air": true,
        "aura": { "range": 2.0, "damageBonus": 0.3, "bonusPerLevel": 0.1 },
        "projectile": "note", "projectileSpeed": 9, "target": "first",
        "desc": "주변 2칸 안 영웅의 공격력을 30% 올림. 위치 선정이 핵심." }
    ],

    "enemies": {
      "grunt":   { "name": "졸개",   "hp": 40,   "speed": 1.0, "armor": 0, "reward": 5,   "lifeDamage": 1,  "flying": false },
      "runner":  { "name": "질주자", "hp": 25,   "speed": 2.0, "armor": 0, "reward": 6,   "lifeDamage": 1,  "flying": false },
      "swarm":   { "name": "떼거지", "hp": 15,   "speed": 1.2, "armor": 0, "reward": 2,   "lifeDamage": 1,  "flying": false },
      "armored": { "name": "중갑병", "hp": 200,  "speed": 0.6, "armor": 5, "reward": 15,  "lifeDamage": 2,  "flying": false },
      "flyer":   { "name": "비행체", "hp": 60,   "speed": 1.4, "armor": 0, "reward": 10,  "lifeDamage": 1,  "flying": true },
      "boss":    { "name": "보스",   "hp": 1500, "speed": 0.5, "armor": 3, "reward": 100, "lifeDamage": 10, "flying": false }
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
        "desc": "길고 굽은 길 하나. 배치 칸 넉넉.",
        "paths": [
          [[-1, 1], [3, 1], [3, 6], [7, 6], [7, 2], [12, 2], [12, 7], [16, 7]]
        ],
        "blocked": [[0, 4], [1, 7], [5, 0], [9, 4], [9, 8], [14, 0], [15, 4], [10, 5]] },
      { "id": "canyon", "name": "맵 2 · 협곡",
        "desc": "길이 두 갈래로 갈렸다 합쳐짐. 배치 칸 적음.",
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
