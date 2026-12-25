## 单档主题牌库抽取与精确入选概率计算：固定层序（先全票区、后得票区），无放回加权抽取与分桶精确 DP。
extends RefCounted
class_name TierDraw

const DrawCandidateScript = preload("res://core/Class/Shared/Rules/DrawCandidate.gd")

## 按固定层序（先全票区等权无放回，后得票区按总票数序贯加权无放回）抽取最多 slots 个牌库标识
static func select_candidates(candidates: Array, slots: int, seated_human_count: int, rng: RandomNumberGenerator) -> Array[StringName]:
	var selected: Array[StringName] = []
	if slots <= 0 or candidates.is_empty():
		return selected
	var full_zone: Array[DrawCandidateScript] = []
	var voted_zone: Array[DrawCandidateScript] = []
	_partition_candidates(candidates, seated_human_count, full_zone, voted_zone)
	var active_rng: RandomNumberGenerator = rng
	if active_rng == null:
		active_rng = RandomNumberGenerator.new()
		active_rng.randomize()
	var remaining_slots: int = slots
	if full_zone.size() <= remaining_slots:
		for full_candidate: DrawCandidateScript in full_zone:
			selected.append(full_candidate.deck_id)
		remaining_slots -= full_zone.size()
	if full_zone.size() > slots:
		_pick_uniform_without_replacement(full_zone, slots, active_rng, selected)
		return selected
	if remaining_slots <= 0 or voted_zone.is_empty():
		return selected
	if voted_zone.size() <= remaining_slots:
		for voted_candidate: DrawCandidateScript in voted_zone:
			selected.append(voted_candidate.deck_id)
		return selected
	_pick_weighted_without_replacement(voted_zone, remaining_slots, active_rng, selected)
	return selected
## 计算每个输入牌库在本档恰好入选的精确概率（全票区闭式，得票区按票数分桶精确动态规划）
## @pure
static func compute_probabilities(candidates: Array, slots: int, seated_human_count: int) -> Dictionary[StringName, float]:
	var probs: Dictionary[StringName, float] = {}
	for raw_candidate: Variant in candidates:
		var candidate: DrawCandidateScript = raw_candidate as DrawCandidateScript
		if candidate != null:
			probs[candidate.deck_id] = 0.0
	if slots <= 0 or candidates.is_empty():
		return probs
	var full_zone: Array[DrawCandidateScript] = []
	var voted_zone: Array[DrawCandidateScript] = []
	_partition_candidates(candidates, seated_human_count, full_zone, voted_zone)
	if full_zone.size() >= slots:
		var full_prob: float = float(slots) / float(full_zone.size())
		for full_candidate: DrawCandidateScript in full_zone:
			probs[full_candidate.deck_id] = full_prob
		return probs
	for full_candidate: DrawCandidateScript in full_zone:
		probs[full_candidate.deck_id] = 1.0
	var remaining_slots: int = slots - full_zone.size()
	if remaining_slots <= 0 or voted_zone.is_empty():
		return probs
	if voted_zone.size() <= remaining_slots:
		for voted_candidate: DrawCandidateScript in voted_zone:
			probs[voted_candidate.deck_id] = 1.0
		return probs
	_compute_voted_zone_probabilities(voted_zone, remaining_slots, probs)
	return probs
## 将候选划分为全票区与得票区（0 票且非全票者忽略）
static func _partition_candidates(
	candidates: Array,
	seated_human_count: int,
	full_zone: Array[DrawCandidateScript],
	voted_zone: Array[DrawCandidateScript]
) -> void:
	for raw_candidate: Variant in candidates:
		var candidate: DrawCandidateScript = raw_candidate as DrawCandidateScript
		if candidate == null:
			continue
		if candidate.is_full_vote(seated_human_count):
			full_zone.append(candidate)
			continue
		if candidate.get_total_votes() > 0:
			voted_zone.append(candidate)
## 等权无放回抽取 count 个候选的 deck_id
static func _pick_uniform_without_replacement(
	pool: Array[DrawCandidateScript],
	count: int,
	rng: RandomNumberGenerator,
	selected: Array[StringName]
) -> void:
	var remaining: Array[DrawCandidateScript] = pool.duplicate()
	for _step: int in range(count):
		var pick_idx: int = rng.randi_range(0, remaining.size() - 1)
		selected.append(remaining[pick_idx].deck_id)
		remaining.remove_at(pick_idx)
## 按总票数序贯加权无放回抽取 count 个候选的 deck_id
static func _pick_weighted_without_replacement(
	pool: Array[DrawCandidateScript],
	count: int,
	rng: RandomNumberGenerator,
	selected: Array[StringName]
) -> void:
	var remaining: Array[DrawCandidateScript] = pool.duplicate()
	for _step: int in range(count):
		var total_weight: int = 0
		for candidate: DrawCandidateScript in remaining:
			total_weight += candidate.get_total_votes()
		var roll: int = rng.randi_range(1, total_weight)
		var cumulative: int = 0
		for idx: int in range(remaining.size()):
			cumulative += remaining[idx].get_total_votes()
			if cumulative >= roll:
				selected.append(remaining[idx].deck_id)
				remaining.remove_at(idx)
				break
## 按票数分桶执行精确动态规划，计算得票区各候选的边际入选概率
static func _compute_voted_zone_probabilities(
	voted_zone: Array[DrawCandidateScript],
	slots_to_pick: int,
	probs: Dictionary[StringName, float]
) -> void:
	var bucket_weights: PackedInt32Array = PackedInt32Array()
	var bucket_counts: PackedInt32Array = PackedInt32Array()
	var weight_to_bucket: Dictionary = {}
	for candidate: DrawCandidateScript in voted_zone:
		var vote_weight: int = candidate.get_total_votes()
		if weight_to_bucket.has(vote_weight):
			var existing_idx: int = int(weight_to_bucket[vote_weight])
			bucket_counts[existing_idx] = bucket_counts[existing_idx] + 1
			continue
		weight_to_bucket[vote_weight] = bucket_weights.size()
		bucket_weights.append(vote_weight)
		bucket_counts.append(1)
	var bucket_num: int = bucket_weights.size()
	var strides: Array[int] = []
	var max_prod: int = 1
	var use_int_key: bool = true
	for b: int in range(bucket_num):
		strides.append(max_prod)
		var radix: int = bucket_counts[b] + 1
		if max_prod > 4611686018427387903 / radix:
			use_int_key = false
			break
		max_prod *= radix
	var initial_state: PackedInt32Array = PackedInt32Array()
	initial_state.resize(bucket_num)
	initial_state.fill(0)
	var cur_states: Array[PackedInt32Array] = [initial_state]
	var cur_probs: PackedFloat64Array = PackedFloat64Array([1.0])
	for _step: int in range(slots_to_pick):
		var next_states: Array[PackedInt32Array] = []
		var next_probs: Array[float] = []
		var next_index: Dictionary = {}
		for s_idx: int in range(cur_states.size()):
			var state: PackedInt32Array = cur_states[s_idx]
			var state_prob: float = cur_probs[s_idx]
			var total_rem_weight: int = 0
			for b: int in range(bucket_num):
				total_rem_weight += (bucket_counts[b] - state[b]) * bucket_weights[b]
			if total_rem_weight <= 0:
				continue
			for b: int in range(bucket_num):
				var rem_in_bucket: int = bucket_counts[b] - state[b]
				if rem_in_bucket <= 0:
					continue
				var trans_prob: float = state_prob * float(rem_in_bucket * bucket_weights[b]) / float(total_rem_weight)
				var child_state: PackedInt32Array = state.duplicate()
				child_state[b] = state[b] + 1
				var key: Variant = _encode_dp_state(child_state, strides, use_int_key)
				if next_index.has(key):
					var target_idx: int = int(next_index[key])
					next_probs[target_idx] += trans_prob
					continue
				next_index[key] = next_states.size()
				next_states.append(child_state)
				next_probs.append(trans_prob)
		cur_states = next_states
		cur_probs = PackedFloat64Array(next_probs)
	var bucket_probs: PackedFloat64Array = PackedFloat64Array()
	bucket_probs.resize(bucket_num)
	bucket_probs.fill(0.0)
	for s_idx: int in range(cur_states.size()):
		var final_state: PackedInt32Array = cur_states[s_idx]
		var final_prob: float = cur_probs[s_idx]
		for b: int in range(bucket_num):
			if final_state[b] > 0:
				bucket_probs[b] += final_prob * float(final_state[b]) / float(bucket_counts[b])
	for candidate: DrawCandidateScript in voted_zone:
		var bucket_idx: int = int(weight_to_bucket[candidate.get_total_votes()])
		probs[candidate.deck_id] = bucket_probs[bucket_idx]
## 将桶计数向量编码为字典查重键（优先 64 位整数，超限时回落字符串键）
## @pure
static func _encode_dp_state(counts: PackedInt32Array, strides: Array[int], use_int_key: bool) -> Variant:
	if use_int_key:
		var encoded: int = 0
		for b: int in range(counts.size()):
			encoded += counts[b] * strides[b]
		return encoded
	var parts: PackedStringArray = PackedStringArray()
	for value: int in counts:
		parts.append(str(value))
	return ",".join(parts)
