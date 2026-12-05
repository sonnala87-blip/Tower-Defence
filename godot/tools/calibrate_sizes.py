#!/usr/bin/env python3
"""큰 판 체력 보정 맞추기: GODOT=godot python3 tools/calibrate_sizes.py [--jobs 4] [--stages 1-1,2-3] [--diffs hard,hardcore]

하드·하드코어는 판이 크고(data/stages.json difficulties 의 cols/rows) 길이 길어, 같은 체력이면 노멀 판보다 쉬워진다.
그만큼을 스테이지마다 체력 배율 sizeHp 로 되돌린다:
  sizeHp[난이도] = (숙련 봇이 큰 판에서 겨우 이기는 한계 체력) / (같은 난이도, 노멀 크기 판에서의 한계 체력)
그래서 큰 판의 하드·하드코어는 예전 16×9 판의 하드·하드코어와 같은 어려움(체력 +25%/+50%, 골드↓, 생명 절반 그대로)에
길이 길고 적이 많이 몰려오는 판이 된다. 1보다 작게는 안 내린다 (큰 판이 더 쉬워지지는 않게).
무한 디펜스는 3장 스테이지 보정의 가운뎃값을 쓴다.
결과는 tools/stage_hp.json 의 sizeHp 에 적고, make_stages.py --hp 로 data/stages.json 에 넣는다.
"""
import json, math, os, statistics, subprocess, sys
from concurrent.futures import ThreadPoolExecutor

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.join(HERE, "..")
GODOT = os.environ.get("GODOT", "godot")
OUT = os.path.join(HERE, "stage_hp.json")


def run(sid, diff, hp, small):
    cmd = [GODOT, "--headless", "--path", ROOT, "-s", "res://tools/stage_bot.gd", "--",
           "--stages", sid, "--tiers", "3", "--diff", diff, "--hp", "%.4f" % hp, "--json"]
    if small:
        cmd.append("--small")
    out = subprocess.run(cmd, capture_output=True, text=True, timeout=1800).stdout
    for line in out.splitlines():
        if line.startswith("JSON "):
            r = json.loads(line[5:])["t3"]
            return r["win"]
    raise RuntimeError(out[-2000:])


def edge(sid, diff, small, lo, hi, steps):
    """[lo, hi] 안에서 이기는 가장 높은 체력 배율 (로그 이분 탐색)"""
    a, b = math.log(lo), math.log(hi)
    best = lo
    for _ in range(steps):
        mid = (a + b) / 2
        if run(sid, diff, math.exp(mid), small):
            best = math.exp(mid)
            a = mid
        else:
            b = mid
    return best


def calibrate(job):
    sid, diff, guess = job
    e_small = edge(sid, diff, True, guess * 0.35, guess * 1.6, 6)
    e_big = edge(sid, diff, False, e_small * 0.85, e_small * 4.0, 6)
    k = max(1.0, round(e_big / e_small, 2))
    print(sid, diff, "노멀 판 한계 %.2f" % e_small, "큰 판 한계 %.2f" % e_big, "→ sizeHp", k, flush=True)
    return sid, diff, k


def main():
    args = sys.argv[1:]
    jobs = int(args[args.index("--jobs") + 1]) if "--jobs" in args else 4
    st = json.load(open(os.path.join(ROOT, "data", "stages.json")))
    ids = [s["id"] for s in st["stages"]]
    if "--stages" in args:
        ids = args[args.index("--stages") + 1].split(",")
    diffs = args[args.index("--diffs") + 1].split(",") if "--diffs" in args else ["hard", "hardcore"]
    hp = json.load(open(OUT)) if os.path.exists(OUT) else {}
    work = [(sid, d, float(hp.get(sid, {}).get("edge", 2.0))) for sid in ids for d in diffs]
    with ThreadPoolExecutor(jobs) as ex:
        for sid, d, k in ex.map(calibrate, work):
            hp.setdefault(sid, {}).setdefault("sizeHp", {})[d] = k
            json.dump(hp, open(OUT, "w"), ensure_ascii=False, indent=1)
    end = hp.setdefault("endless", {})
    end["sizeHp"] = {}
    for d in diffs:
        vals = [hp[s]["sizeHp"][d] for s in hp if s.startswith("3-") and d in hp[s].get("sizeHp", {})]
        if vals:
            end["sizeHp"][d] = round(statistics.median(vals), 2)
    json.dump(hp, open(OUT, "w"), ensure_ascii=False, indent=1)
    subprocess.run([sys.executable, os.path.join(HERE, "make_stages.py"), "--hp", OUT], check=True)


if __name__ == "__main__":
    main()
