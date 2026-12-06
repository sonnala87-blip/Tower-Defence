class_name Endless
extends RefCounted
## 무한 디펜스: 최종 장(3-10)을 깬 난이도에서 열린다. 화면과 무관한 규칙 (테스트 대상)
##
## - 웨이브(단계)는 끝없이 만들어진다. 단계가 오를수록 적 수·체력이 늘고, 10단계마다 보스가 하나씩 더 온다.
## - 모든 타워·특화·전장 카드(5단계마다)·골드 아이템을 쓸 수 있다.
## - 준비 시간이 짧고, "다음 단계"를 일찍 누르면 남은 시간만큼 골드를 더 받는다 (지체 없이 누르는 게 핵심 수입).
## - 기록: 난이도별 최고 단계. 10단계마다 처음 넘으면 왕국 골드.
## 수치는 data/stages.json 의 "endless" 에 있다.

var cfg: Dictionary
var seed := 1


func _init(p_cfg: Dictionary, p_seed := 1) -> void:
	cfg = p_cfg
	seed = p_seed


const KINDS := ["grunt", "runner", "swarm", "armored", "flyer"]
const COST := {"grunt": 1.0, "runner": 1.0, "swarm": 0.45, "armored": 4.0, "flyer": 2.0}
const INTERVAL := {"grunt": 0.75, "runner": 0.55, "swarm": 0.28, "armored": 1.6, "flyer": 0.9}


## k 번째 단계 (1부터). 같은 seed 면 언제나 같은 웨이브
func wave(k: int) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed * 7919 + k * 104729
	var budget := float(cfg.get("budgetBase", 12.0)) + float(cfg.get("budgetPerWave", 3.0)) * (k - 1)
	if k % 5 == 0:
		budget *= 1.3
	var n_kinds := 1 if k <= 2 else (2 if k <= 6 else 3)
	var pool := KINDS.duplicate()
	# 앞 단계는 쉬운 적부터
	if k <= 3:
		pool = ["grunt", "runner", "swarm"]
	var kinds := []
	for i in range(n_kinds):
		var e: String = pool[rng.randi() % pool.size()]
		pool.erase(e)
		kinds.append(e)
	var groups := []
	var bosses := int(k / 10) if k % 10 == 0 else 0
	if bosses > 0:
		groups.append(["boss", bosses, 6.0, 0.0])
	var delay := 0.0
	var share := budget / kinds.size()
	for e in kinds:
		var cnt := maxi(2, roundi(share / COST[e]))
		var itv := maxf(0.2, INTERVAL[e] * (1.0 - minf(0.4, 0.008 * k)))
		groups.append([e, cnt, snappedf(itv, 0.01), snappedf(delay, 0.1)])
		delay += minf(cnt * itv * 0.5, 6.0)
	return {"groups": groups}


## TDGame 에 무한 웨이브를 연결
func setup(g: TDGame, diff: Dictionary) -> void:
	# sizeHp: 난이도가 높으면 판이 커서(길이 길어) 쉬워지는 만큼 보정 (tools/calibrate_sizes.py)
	var hp := float(cfg.get("hp", 1.0)) * float(diff.get("hp", 1.0)) * float(cfg.get("sizeHp", {}).get(str(diff.get("id", "")), 1.0))
	g.setup_run({
		"waves": [],
		"hp_mult": hp,
		"boss_hp_mult": hp,
		"hp_growth": float(cfg.get("growth", 1.08)),
		"cards_on": true,
		"start_gold": int(round(float(cfg.get("gold", 400)) * float(diff.get("gold", 1.0)))),
		"start_lives": maxi(1, int(round(float(cfg.get("lives", 20)) * float(diff.get("lives", 1.0))))),
		"seed": seed,
	})
	g.wave_maker = self
	g.wave_source = wave
	g.prep_override = float(cfg.get("prepTime", 12.0))
	g.card_every = int(cfg.get("cardEvery", 10))
	g.early_gold = float(cfg.get("earlyGoldPerSec", 5))
