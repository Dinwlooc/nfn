## 确定性配额取代求解器：在总单位守恒与单向流动约束下穷举最优生效配额。
extends RefCounted
class_name QuotaSolver

const QuotaDataScript = preload("res://core/Class/Shared/Rules/QuotaData.gd")
const QuotaSolutionScript = preload("res://core/Class/Shared/Rules/QuotaSolution.gd")

## 求解最优生效配额；按 gap_units 最小 → change_units 最小 → (q'_M, q'_L, q'_S) 字典序最大择优
## @pure
static func solve(preset: QuotaDataScript, candidates: QuotaDataScript) -> QuotaSolutionScript:
	var result: QuotaSolutionScript = QuotaSolutionScript.new()
	if preset == null or candidates == null:
		return result
	var target_units: int = preset.get_total_units()
	var min_l: int = mini(preset.q_L, candidates.q_L)
	var max_l: int = maxi(preset.q_L, candidates.q_L)
	var min_m: int = mini(preset.q_M, candidates.q_M)
	var max_m: int = maxi(preset.q_M, candidates.q_M)
	var min_s: int = mini(preset.q_S, candidates.q_S)
	var max_s: int = maxi(preset.q_S, candidates.q_S)
	var best_l: int = 0
	var best_m: int = 0
	var best_s: int = 0
	var best_gap: int = 0
	var best_change: int = 0
	var l_hi: int = mini(max_l, floori(float(target_units - 2 * min_m - min_s) / 4.0))
	for cand_l: int in range(min_l, l_hi + 1):
		var m_hi: int = mini(max_m, floori(float(target_units - 4 * cand_l - min_s) / 2.0))
		for cand_m: int in range(min_m, m_hi + 1):
			var cand_s: int = target_units - 4 * cand_l - 2 * cand_m
			if cand_s < min_s or cand_s > max_s:
				continue
			var cand_gap: int = _compute_gap_units(cand_l, cand_m, cand_s, candidates)
			var cand_change: int = _compute_change_units(cand_l, cand_m, cand_s, preset)
			if _is_better(result.found, best_gap, best_change, best_l, best_m, best_s, cand_gap, cand_change, cand_l, cand_m, cand_s):
				result.found = true
				best_l = cand_l
				best_m = cand_m
				best_s = cand_s
				best_gap = cand_gap
				best_change = cand_change
	if not result.found:
		return result
	result.effective.q_L = best_l
	result.effective.q_M = best_m
	result.effective.q_S = best_s
	result.gap_units = best_gap
	result.change_units = best_change
	return result
## 计算候选配额的剩余缺口单位
## @pure
static func _compute_gap_units(cand_l: int, cand_m: int, cand_s: int, candidates: QuotaDataScript) -> int:
	var gap_l: int = maxi(0, cand_l - candidates.q_L) * 4
	var gap_m: int = maxi(0, cand_m - candidates.q_M) * 2
	var gap_s: int = maxi(0, cand_s - candidates.q_S)
	return gap_l + gap_m + gap_s
## 计算候选配额相对预设配额的改动单位
## @pure
static func _compute_change_units(cand_l: int, cand_m: int, cand_s: int, preset: QuotaDataScript) -> int:
	var change_l: int = absi(cand_l - preset.q_L) * 4
	var change_m: int = absi(cand_m - preset.q_M) * 2
	var change_s: int = absi(cand_s - preset.q_S)
	return change_l + change_m + change_s
## 比较新解是否严格优于当前最优解
## @pure
static func _is_better(
	has_best: bool,
	best_gap: int,
	best_change: int,
	best_l: int,
	best_m: int,
	best_s: int,
	cand_gap: int,
	cand_change: int,
	cand_l: int,
	cand_m: int,
	cand_s: int
) -> bool:
	if not has_best:
		return true
	if cand_gap != best_gap:
		return cand_gap < best_gap
	if cand_change != best_change:
		return cand_change < best_change
	if cand_m != best_m:
		return cand_m > best_m
	if cand_l != best_l:
		return cand_l > best_l
	return cand_s > best_s
