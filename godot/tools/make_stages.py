#!/usr/bin/env python3
"""캠페인 스테이지 초안 만들기: python3 tools/make_stages.py [--hp tools/stage_hp.json]

data/stages.json 을 처음 만들 때 쓰는 도구 (지역 3개 × 10스테이지, 새 맵, 웨이브).
- 웨이브는 "그 스테이지까지 배운 적"만 써서 규칙대로 만든다. 새 적은 처음 나오는 스테이지에서 주인공.
- 스테이지 체력 배율(hp)은 밸런스 봇으로 맞춘 값(tools/stage_hp.json)이 있으면 그것을 쓴다.
- 손으로 data/stages.json 을 고친 뒤에는 이 도구를 다시 돌리면 덮어쓰므로 주의.
"""
import json, os, re, sys

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "..", "data", "stages.json")

# ---------------- 새 맵 (16×9, 길은 왼쪽 x=-1 에서 오른쪽 x=16 성으로) ----------------
MAPS = [
    {"id": "orchard", "name": "과수원 오솔길", "desc": "아주 긴 뱀길. 처음 배우기 좋은 곳.",
     "paths": [[[-1, 1], [13, 1], [13, 4], [2, 4], [2, 7], [16, 7]]],
     "blocked": [[0, 3], [6, 0], [10, 6], [15, 2], [5, 8], [12, 8]]},
    {"id": "meadow", "name": "들판 굽이길", "desc": "크게 두 번 굽는 길.",
     "paths": [[[-1, 4], [4, 4], [4, 1], [10, 1], [10, 7], [16, 7]]],
     "blocked": [[1, 1], [7, 4], [13, 3], [2, 7], [14, 0], [7, 8]]},
    {"id": "ford", "name": "여울목", "desc": "위아래 두 입구가 가운데서 합쳐짐.",
     "paths": [[[-1, 1], [6, 1], [6, 4], [16, 4]], [[-1, 7], [6, 7], [6, 4], [16, 4]]],
     "blocked": [[3, 4], [2, 3], [2, 5], [10, 2], [10, 6], [14, 1], [14, 7], [0, 4]]},
    {"id": "forest", "name": "숲속 지그재그", "desc": "짧게 꺾이는 길. 건설 칸 보통.",
     "paths": [[[-1, 2], [5, 2], [5, 6], [11, 6], [11, 2], [16, 2]]],
     "blocked": [[0, 0], [1, 5], [8, 1], [8, 8], [14, 5], [3, 8], [13, 8], [15, 0]]},
    {"id": "bridge", "name": "성문 앞 다리", "desc": "짧고 곧은 길. 건설 칸 적음.",
     "paths": [[[-1, 4], [5, 4], [5, 2], [11, 2], [11, 4], [16, 4]]],
     "blocked": [[x, 0] for x in range(16)] + [[x, 8] for x in range(16)]
     + [[0, 1], [1, 1], [0, 7], [1, 7], [2, 7], [14, 7], [15, 7], [14, 1], [15, 1], [8, 6], [8, 7], [3, 6]]},
    {"id": "twin", "name": "쌍둥이 성벽길", "desc": "따로 오는 두 길이 성문 앞에서 만남.",
     "paths": [[[-1, 1], [12, 1], [12, 4], [16, 4]], [[-1, 7], [12, 7], [12, 4], [16, 4]]],
     "blocked": [[0, 4], [1, 4], [5, 4], [9, 4], [3, 0], [7, 8], [10, 0], [15, 7], [15, 1]]},
    {"id": "citadel", "name": "왕성 외곽", "desc": "두 입구가 굽이치다 끝에서 합쳐짐.",
     "paths": [[[-1, 1], [4, 1], [4, 3], [8, 3], [8, 1], [13, 1], [13, 4], [16, 4]],
               [[-1, 7], [4, 7], [4, 5], [8, 5], [8, 7], [13, 7], [13, 4], [16, 4]]],
     "blocked": [[0, 4], [1, 4], [2, 4], [6, 4], [10, 4], [15, 0], [15, 8], [11, 0], [11, 8], [6, 0], [6, 8]]},
]

# 난이도별 판 크기 (칸). 맵은 16×9 로 그리고, 하드·하드코어는 게임이 이 크기로 늘린다 (scripts/sim/map_scale.gd).
# 큰 판은 길이 길고 지을 칸이 많아 쉬워지므로, 스테이지마다 sizeHp(체력 보정)를 tools/calibrate_sizes.py 로 맞춘다.
SIZES = {"normal": (16, 9), "hard": (20, 11), "hardcore": (25, 14)}

REGIONS = [
    {"id": "r1", "name": "1장 · 펠리시아 외곽 들판", "desc": "타워와 적을 하나씩 배워요.", "lives": 20, "growth": 1.10},
    {"id": "r2", "name": "2장 · 안개 협곡", "desc": "골드 아이템과 갈림길. 배운 것을 섞어 써요.", "lives": 15, "growth": 1.11},
    {"id": "r3", "name": "3장 · 펠리시아 성벽", "desc": "모든 타워·영웅·카드·아이템을 써야 버티는 최종 장.", "lives": 10, "growth": 1.11},
]

ALL4 = ["arrow", "barracks", "cannon", "magic"]
ALL6 = ALL4 + ["trap", "support"]
ITEMS_ALL = ["freeze", "firebomb", "drum", "bombard"]

# id, 이름, 맵, 타워, 특화, 카드, 아이템, 새 적(주인공), 웨이브 수, 보스 수, 시작 골드, 안내
STAGES = [
    # ---- 1장: 배우기 ----
    ("1-1", "첫 방어선", "orchard", ["arrow"], False, False, False, "grunt", 5, 0, 200,
     "화살 타워 카드를 길 옆 풀밭에 끌어다 놓아요. 웨이브 시작을 일찍 누르면 골드를 더 받아요."),
    ("1-2", "날쌘 너구리", "orchard", ["arrow", "barracks"], False, False, False, "runner", 6, 0, 220,
     "병영 병사가 길을 막아요. 병영을 누르고 집결지를 길목에 찍어 보세요."),
    ("1-3", "바퀴벌레 떼", "meadow", ["arrow", "barracks", "cannon"], False, False, False, "swarm", 7, 0, 240,
     "한꺼번에 몰려오는 떼는 대포의 범위 공격이 정답이에요."),
    ("1-4", "쥐 방패병", "meadow", ALL4, False, False, False, "armored", 8, 0, 260,
     "방패병은 방어력이 높아요. 방어를 무시하는 마법 타워로 녹여요."),
    ("1-5", "밤하늘 박쥐", "plains", ALL4, False, False, False, "flyer", 8, 0, 260,
     "박쥐는 날아서 병영을 넘고 대포에 안 맞아요. 화살과 마법만 공중을 쳐요."),
    ("1-6", "전직의 날", "plains", ALL4, True, False, False, None, 10, 0, 280,
     "3단계 타워는 특화 타워로 전직할 수 있어요. 적에 맞는 특화를 골라 보세요."),
    ("1-7", "고양이 출전", "meadow", ALL4, True, False, False, "runner", 10, 0, 280,
     "영웅 고양이를 끌어 적이 새는 길목에 세워요. 쿨타임 없이 언제든 옮겨요."),
    ("1-8", "덫 놓기", "orchard", ALL4 + ["trap"], True, False, False, "grunt", 10, 0, 280,
     "함정 타워는 길 위에 덫을 깔아요. 쥐는 치즈 덫에 특히 약해요."),
    ("1-9", "응원단", "plains", ALL6, True, True, False, None, 12, 0, 300,
     "지원 타워는 주변 타워를 강하게 해요. 5·10웨이브를 막으면 전장 카드를 골라요."),
    ("1-10", "구르박의 습격", "plains", ALL6, True, True, False, "boss", 12, 1, 320,
     "보스가 고양이와 마주치면 보스전! 고양이를 직접 움직여 공격을 피하고 약점을 노려요."),
    # ---- 2장: 응용 (골드 아이템을 하나씩) ----
    ("2-1", "얼음 주머니", "canyon", ALL6, True, True, ["freeze"], None, 12, 0, 320,
     "골드 아이템: 얼음 주머니로 적 무리를 얼려요. 위급할 때 한 번 쓰는 비상금이에요."),
    ("2-2", "여울목 화염병", "ford", ALL6, True, True, ["freeze", "firebomb"], "swarm", 12, 0, 320,
     "두 입구에서 와요. 화염병은 뭉친 적에게 던져요."),
    ("2-3", "갈림길 방패진", "canyon", ALL6, True, True, ["freeze", "firebomb"], "armored", 13, 0, 330,
     "길이 갈려 화력이 나뉘어요. 합쳐지는 곳에 화력을 모아요."),
    ("2-4", "전쟁 북소리", "forest", ALL6, True, True, ["freeze", "firebomb", "drum"], "runner", 13, 0, 330,
     "전쟁 북은 모든 타워 공격 속도를 잠깐 두 배로. 큰 웨이브 시작에 맞춰 울려요."),
    ("2-5", "협곡의 족장", "canyon", ALL6, True, True, ["freeze", "firebomb", "drum"], "boss", 14, 1, 340,
     "족장이 부하를 데려와요. 보스전 동안 주변 타워 능력을 직접 써 보세요."),
    ("2-6", "하늘에서 포격", "ford", ALL6, True, True, ITEMS_ALL, "flyer", 14, 0, 340,
     "일제 포격은 맵 위 모든 적을 때려요. 떼가 가장 많이 모였을 때 써요."),
    ("2-7", "박쥐 구름", "forest", ALL6, True, True, ITEMS_ALL, "flyer", 14, 0, 340,
     "공중이 많아요. 병영·대포만 쌓으면 뚫려요."),
    ("2-8", "철갑 행군", "ford", ALL6, True, True, ITEMS_ALL, "armored", 15, 0, 350,
     "방패병 대행진. 마법과 지원 타워로 방어를 깎아요."),
    ("2-9", "쉴 틈 없는 습격", "canyon", ALL6, True, True, ITEMS_ALL, "runner", 15, 0, 350,
     "빠른 적이 쉬지 않고 와요. 감속과 막기를 같이 써요."),
    ("2-10", "협곡 수문장", "forest", ALL6, True, True, ITEMS_ALL, "boss", 15, 1, 360,
     "지역 보스. 카드·아이템·보스전을 모두 써서 막아요."),
    # ---- 3장: 숙달 ----
    ("3-1", "성문 앞 다리", "bridge", ALL6, True, True, ITEMS_ALL, None, 15, 0, 380,
     "길이 짧고 건설 칸이 적어요. 칸 하나하나가 귀해요."),
    ("3-2", "쌍둥이 성벽길", "twin", ALL6, True, True, ITEMS_ALL, None, 15, 0, 380,
     "두 길이 끝에서야 만나요. 양쪽을 따로 막거나 끝에서 한 번에 막아요."),
    ("3-3", "왕성 외곽", "citadel", ALL6, True, True, ITEMS_ALL, "armored", 16, 0, 390,
     "굽이진 두 길. 길이 가까이 지나는 곳이 명당이에요."),
    ("3-4", "공중 기습", "twin", ALL6, True, True, ITEMS_ALL, "flyer", 16, 0, 390,
     "박쥐 대군. 공중을 못 치는 타워만 있으면 무너져요."),
    ("3-5", "두 족장", "bridge", ALL6, True, True, ITEMS_ALL, "boss", 16, 2, 400,
     "보스가 둘. 고양이는 한 번에 하나만 상대해요. 다른 하나는 타워와 아이템으로."),
    ("3-6", "강행군", "citadel", ALL6, True, True, ITEMS_ALL, "runner", 17, 0, 400,
     "빠른 적과 떼가 겹쳐 와요. 얼음 주머니 타이밍이 승부예요."),
    ("3-7", "혼돈의 밤", "twin", ALL6, True, True, ITEMS_ALL, None, 17, 0, 410,
     "모든 적이 섞여 와요. 한 가지 타워로는 못 버텨요."),
    ("3-8", "다리 위 결전", "bridge", ALL6, True, True, ITEMS_ALL, "armored", 18, 1, 410,
     "짧은 길, 단단한 적, 보스까지. 골드 아이템 아끼지 마세요."),
    ("3-9", "마지막 성벽", "citadel", ALL6, True, True, ITEMS_ALL, None, 18, 1, 420,
     "무너지면 왕성. 모든 걸 쏟아부어요."),
    ("3-10", "쥐 군단 총공격", "citadel", ALL6, True, True, ITEMS_ALL, "boss", 20, 3, 450,
     "최종 결전. 보스 셋이 차례로 와요. 타워·영웅·카드·아이템을 모두 전략적으로 써야 이겨요."),
]

# 적 점수 (웨이브 예산 계산용). 체력·속도·방어를 대충 합친 위협도
COST = {"grunt": 1.0, "runner": 1.0, "swarm": 0.45, "armored": 4.0, "flyer": 2.0}
INTERVAL = {"grunt": 0.8, "runner": 0.6, "swarm": 0.3, "armored": 1.8, "flyer": 1.0}
INTRO_ORDER = ["grunt", "runner", "swarm", "armored", "flyer"]


def pool_at(index):
    """index 번째 스테이지까지 등장한 적 (보스 제외)"""
    seen = []
    for st in STAGES[: index + 1]:
        f = st[7]
        if f and f != "boss" and f not in seen:
            seen.append(f)
    # 등장 순서대로 정렬
    return [e for e in INTRO_ORDER if e in seen]


def make_waves(index, n, featured, bosses, region):
    pool = pool_at(index)
    waves = []
    # 지역이 오를수록 같은 웨이브라도 더 많이
    base = [7.0, 10.0, 12.0][region]
    step = [1.6, 2.2, 2.6][region]
    for k in range(1, n + 1):
        budget = base + step * (k - 1)
        if k % 5 == 0:
            budget *= 1.3  # 5웨이브마다 고비
        groups = []
        # 이번 웨이브에 쓸 적: 주인공 + 돌아가며 1~2종
        kinds = []
        if featured and featured != "boss" and (k >= 2 or len(pool) == 1):
            kinds.append(featured)
        rot = [e for e in pool if e not in kinds]
        if rot:
            kinds.append(rot[(k + index) % len(rot)])
            if k >= 4 and len(rot) > 1:
                kinds.append(rot[(k + index + 2) % len(rot)])
        if k == 1:
            kinds = [pool[0]] if not featured or featured == "boss" else [featured if featured == pool[0] else pool[0]]
        kinds = list(dict.fromkeys(kinds))
        share = budget / len(kinds)
        delay = 0.0
        for e in kinds:
            cnt = max(2, round(share / COST[e]))
            itv = round(max(0.22, INTERVAL[e] * (1.0 - 0.012 * k)), 2)
            groups.append([e, cnt, itv, round(delay, 1)])
            delay += min(cnt * itv * 0.5, 6.0)
        waves.append({"groups": groups})
    # 보스: 마지막 웨이브(보스가 여럿이면 마지막 웨이브들)에 호위와 함께
    for b in range(bosses):
        w = waves[n - 1 - (bosses - 1 - b) * 2] if bosses > 1 else waves[-1]
        w["groups"].insert(0, ["boss", 1, 1, 0])
    return waves


def main():
    hp = {}
    args = sys.argv[1:]
    if "--hp" in args:
        hp = json.load(open(args[args.index("--hp") + 1]))
    stages = []
    for i, st in enumerate(STAGES):
        sid, name, mp, towers, specials, cards, items, featured, n, bosses, gold, tip = st
        region = int(sid.split("-")[0]) - 1
        rg = REGIONS[region]
        h = hp.get(sid, {})
        st_out = {
            "id": sid, "region": region, "name": name, "map": mp, "tip": tip,
            "towers": towers, "specials": specials, "cards": cards, "items": items,
            "gold": gold, "lives": rg["lives"], "growth": rg["growth"],
            "hp": h.get("hp", 1.0), "bossHp": h.get("bossHp", 1.0),
            "waves": make_waves(i, n, featured, bosses, region),
        }
        if h.get("sizeHp"):
            st_out["sizeHp"] = h["sizeHp"]
        stages.append(st_out)
    out = {
        "_doc": "캠페인 스테이지. 처음 초안은 tools/make_stages.py, 체력 배율은 밸런스 봇으로 맞춤 (tools/stage_bot.gd).",
        "difficulties": [
            {"id": "normal", "name": "노멀", "desc": "스테이지 기본 난이도 (16×9 판)", "hp": 1.0, "gold": 1.0, "lives": 1.0, "reward": 30,
             "cols": SIZES["normal"][0], "rows": SIZES["normal"][1]},
            {"id": "hard", "name": "하드", "desc": "더 큰 %d×%d 판, 더 긴 길. 적 체력 +25%%, 시작 골드 -10%%" % SIZES["hard"], "hp": 1.25, "gold": 0.9, "lives": 1.0, "reward": 60,
             "cols": SIZES["hard"][0], "rows": SIZES["hard"][1]},
            {"id": "hardcore", "name": "하드코어", "desc": "가장 큰 %d×%d 판. 적 체력 +50%%, 시작 골드 -15%%, 생명 절반" % SIZES["hardcore"], "hp": 1.5, "gold": 0.85, "lives": 0.5, "reward": 120,
             "cols": SIZES["hardcore"][0], "rows": SIZES["hardcore"][1]},
        ],
        "endless": {
            "_doc": "무한 디펜스. hp 는 밸런스 봇으로 맞춤 (tools/endless_bot 결과).",
            "maps": ["citadel", "twin", "bridge", "canyon", "plains"],
            "gold": 400, "lives": 20, "prepTime": 12, "earlyGoldPerSec": 5, "cardEvery": 10,
            "hp": hp.get("endless", {}).get("hp", 1.0), "growth": hp.get("endless", {}).get("growth", 1.11),
            "sizeHp": hp.get("endless", {}).get("sizeHp", {}),
            "budgetBase": 12, "budgetPerWave": 3.0,
            "milestone": 10,
        },
        "regions": [{k: v for k, v in r.items() if k not in ("lives", "growth")} for r in REGIONS],
        "maps": MAPS,
        "stages": stages,
    }
    text = json.dumps(out, ensure_ascii=False, indent=1)
    # 숫자·글자만 든 짧은 배열은 한 줄로 (웨이브 그룹, 좌표)
    text = re.sub(r"\[\s*([^\[\]{}]*?)\s*\]", lambda m: "[" + ", ".join(x.strip() for x in m.group(1).split(",")) + "]" if m.group(1).strip() else "[]", text)
    with open(OUT, "w", encoding="utf-8") as f:
        f.write(text + "\n")
    # 확인용 그림
    if "--draw" in args:
        for m in MAPS:
            grid = [["." for _ in range(16)] for _ in range(9)]
            for b in m["blocked"]:
                grid[b[1]][b[0]] = "#"
            for p in m["paths"]:
                for a, c in zip(p, p[1:]):
                    x, y = a
                    while True:
                        if 0 <= x < 16 and 0 <= y < 9:
                            if grid[y][x] == "#":
                                print("!! 길 위 막힌 칸", m["id"], x, y)
                            grid[y][x] = "o"
                        if [x, y] == c:
                            break
                        x += (c[0] > x) - (c[0] < x)
                        y += (c[1] > y) - (c[1] < y)
            free = sum(r.count(".") for r in grid)
            print(m["id"], "건설 칸", free)
            print("\n".join("".join(r) for r in grid))
    print("stages:", len(stages), "waves:", sum(len(s["waves"]) for s in stages))


if __name__ == "__main__":
    main()
