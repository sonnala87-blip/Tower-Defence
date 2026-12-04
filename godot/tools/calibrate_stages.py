#!/usr/bin/env python3
"""스테이지 체력 배율 맞추기: GODOT=godot python3 tools/calibrate_stages.py [--jobs 4] [--stages 1-1,2-3]

1) 숙련 봇(stage_bot.gd 실력 3)이 노멀에서 겨우 이기는 한계 체력 배율을 찾는다.
2) 스테이지 체력 배율 = 한계 × 여유 비율. 여유 비율이 1에 가까울수록 어렵다.
   1장 0.45→0.60 (배우기, 실수해도 이김), 2장 0.62→0.78
3) 3장은 기본 봇(실력 2: 카드·영웅 조작·아이템 없음)의 한계도 찾아, 그보다 높고 숙련 봇 한계보다 낮게 잡는다.
   = 기본 봇 한계 + (숙련 한계 - 기본 한계) × 0.25→0.85. 그래서 3장은 카드·영웅·아이템까지 써야 이긴다.
결과는 tools/stage_hp.json 에 적고, make_stages.py --hp 로 data/stages.json 에 넣는다.
"""
import json, math, os, subprocess, sys
from concurrent.futures import ThreadPoolExecutor

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.join(HERE, "..")
GODOT = os.environ.get("GODOT", "godot")
OUT = os.path.join(HERE, "stage_hp.json")


def factor(sid):
    r, n = [int(x) for x in sid.split("-")]
    t = (n - 1) / 9.0
    return {1: 0.45 + 0.15 * t, 2: 0.62 + 0.16 * t, 3: 0.80 + 0.15 * t}[r]


def run(sid, hp, tier=3):
    out = subprocess.run([GODOT, "--headless", "--path", ROOT, "-s", "res://tools/stage_bot.gd", "--",
                          "--stages", sid, "--tiers", str(tier), "--hp", "%.4f" % hp, "--json"],
                         capture_output=True, text=True, timeout=900).stdout
    for line in out.splitlines():
        if line.startswith("JSON "):
            r = json.loads(line[5:])["t%d" % tier]
            return (r["lives"] / r["start"]) if r["win"] else -1.0 + r["wave"] / r["waves"]
    raise RuntimeError(out[-2000:])


def edge_of(sid, tier):
    lo, hi = math.log(0.4), math.log(6.0)
    edge = 0.4
    for _ in range(7):
        mid = (lo + hi) / 2
        if run(sid, math.exp(mid), tier) > 0:
            edge = math.exp(mid)
            lo = mid
        else:
            hi = mid
    return edge


def calibrate(sid):
    e3 = edge_of(sid, 3)
    if sid.startswith("3-"):
        e2 = edge_of(sid, 2)
        n = int(sid.split("-")[1])
        a = 0.25 + 0.6 * (n - 1) / 9.0
        v = round(e2 + (e3 - e2) * a, 2) if e3 > e2 * 1.03 else round(e3 * 0.95, 2)
        print(sid, "숙련 한계 %.2f" % e3, "기본 한계 %.2f" % e2, "→ 체력 배율", v, flush=True)
        return sid, v, round(e3, 2)
    v = round(e3 * factor(sid), 2)
    print(sid, "한계 %.2f" % e3, "× %.2f" % factor(sid), "= 체력 배율", v, flush=True)
    return sid, v, round(e3, 2)


def main():
    args = sys.argv[1:]
    jobs = int(args[args.index("--jobs") + 1]) if "--jobs" in args else 4
    st = json.load(open(os.path.join(ROOT, "data", "stages.json")))
    ids = [s["id"] for s in st["stages"]]
    if "--stages" in args:
        ids = args[args.index("--stages") + 1].split(",")
    hp = json.load(open(OUT)) if os.path.exists(OUT) else {}
    with ThreadPoolExecutor(jobs) as ex:
        for sid, v, edge in ex.map(calibrate, ids):
            hp[sid] = {"hp": v, "bossHp": v, "edge": edge}
    json.dump(hp, open(OUT, "w"), ensure_ascii=False, indent=1)
    subprocess.run([sys.executable, os.path.join(HERE, "make_stages.py"), "--hp", OUT], check=True)


if __name__ == "__main__":
    main()
