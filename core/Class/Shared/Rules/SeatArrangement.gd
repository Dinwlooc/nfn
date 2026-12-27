## 确定性开局排座规则：支持全随机（Fisher-Yates 洗牌）、交叉（块大小 1）与并肩（块大小 2）构造算法。
extends RefCounted
class_name SeatArrangement

const SeatingEntryScript = preload("res://core/Class/Shared/Rules/SeatingEntry.gd")

## 排座模式：全随机、交叉轮转、并肩成块
enum ArrangementMode {
	ALL_RANDOM = 0,
	CROSS = 1,
	SIDE_BY_SIDE = 2
}

## 按指定模式构造排座序列，返回按 seat_index 顺序排列的 seat_id
## @pure
static func arrange(entries: Array, mode: ArrangementMode, seed_value: int) -> PackedInt32Array:
	if entries.is_empty():
		return PackedInt32Array()
	var sorted_teams: PackedInt32Array = PackedInt32Array()
	var team_buckets: Dictionary = {}
	_group_by_team(entries, sorted_teams, team_buckets)
	if mode == ArrangementMode.ALL_RANDOM:
		return _arrange_all_random(sorted_teams, team_buckets, seed_value)
	var block_size: int = 1 if mode == ArrangementMode.CROSS else 2
	return _arrange_blocked(sorted_teams, team_buckets, block_size)
## 按 team_id 升序分组并保持各队内部输入顺序
static func _group_by_team(
	entries: Array,
	sorted_teams: PackedInt32Array,
	team_buckets: Dictionary
) -> void:
	for raw_entry: Variant in entries:
		var entry: SeatingEntryScript = raw_entry as SeatingEntryScript
		if entry == null:
			continue
		if not team_buckets.has(entry.team_id):
			sorted_teams.append(entry.team_id)
			team_buckets[entry.team_id] = PackedInt32Array()
		var bucket: PackedInt32Array = team_buckets[entry.team_id]
		bucket.append(entry.seat_id)
		team_buckets[entry.team_id] = bucket
	sorted_teams.sort()
## 全随机排座：对席位列表执行确定性 Fisher-Yates 洗牌
## @pure
static func _arrange_all_random(
	sorted_teams: PackedInt32Array,
	team_buckets: Dictionary,
	seed_value: int
) -> PackedInt32Array:
	var ordered: PackedInt32Array = PackedInt32Array()
	for team_id: int in sorted_teams:
		ordered.append_array(team_buckets[team_id])
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed_value
	var count: int = ordered.size()
	for i: int in range(count - 1, 0, -1):
		var j: int = rng.randi_range(0, i)
		var swap_value: int = ordered[i]
		ordered[i] = ordered[j]
		ordered[j] = swap_value
	return ordered
## 块轮转排座：按最大块数在队尾补齐虚拟槽，按块号与队伍升序输出后去除虚拟槽
## @pure
static func _arrange_blocked(
	sorted_teams: PackedInt32Array,
	team_buckets: Dictionary,
	block_size: int
) -> PackedInt32Array:
	var block_count: int = 0
	for team_id: int in sorted_teams:
		var bucket: PackedInt32Array = team_buckets[team_id]
		var team_blocks: int = (bucket.size() + block_size - 1) / block_size
		if team_blocks > block_count:
			block_count = team_blocks
	var result: PackedInt32Array = PackedInt32Array()
	for block_idx: int in range(block_count):
		for team_id: int in sorted_teams:
			var bucket: PackedInt32Array = team_buckets[team_id]
			for offset: int in range(block_size):
				var item_idx: int = block_idx * block_size + offset
				if item_idx < bucket.size():
					result.append(bucket[item_idx])
	return result
