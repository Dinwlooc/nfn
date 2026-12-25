## 最小扰动自动分队与开局队伍校验规则：保留合法既有归属，按人数均衡与 team_id 升序补分其余席位。
extends RefCounted
class_name TeamAssignRule

const TeamSeatScript = preload("res://core/Class/Shared/Rules/TeamSeat.gd")

## 对席位列表执行最小扰动自动分队，返回新 TeamSeat 实例数组（保持原 seats 顺序，不修改入参）
## @pure
static func assign(seats: Array, enabled_teams: PackedInt32Array) -> Array:
	var result: Array = []
	var sorted_teams: PackedInt32Array = _unique_sorted_teams(enabled_teams)
	var team_counts: Dictionary = {}
	for team_id: int in sorted_teams:
		team_counts[team_id] = 0
	var unassigned_indices: Array[int] = []
	for idx: int in range(seats.size()):
		var src: TeamSeatScript = seats[idx] as TeamSeatScript
		var cloned: TeamSeatScript = TeamSeatScript.new()
		if src == null:
			result.append(cloned)
			continue
		cloned.seat_index = src.seat_index
		cloned.team_id = src.team_id
		result.append(cloned)
		if team_counts.has(src.team_id):
			team_counts[src.team_id] = int(team_counts[src.team_id]) + 1
			continue
		unassigned_indices.append(idx)
	if sorted_teams.is_empty() or unassigned_indices.is_empty():
		return result
	unassigned_indices.sort_custom(func(a_idx: int, b_idx: int) -> bool:
		var a_seat: TeamSeatScript = result[a_idx] as TeamSeatScript
		var b_seat: TeamSeatScript = result[b_idx] as TeamSeatScript
		if a_seat.seat_index != b_seat.seat_index:
			return a_seat.seat_index < b_seat.seat_index
		return a_idx < b_idx
	)
	for target_idx: int in unassigned_indices:
		var chosen_team: int = _pick_smallest_team(sorted_teams, team_counts)
		var seat_copy: TeamSeatScript = result[target_idx] as TeamSeatScript
		seat_copy.team_id = chosen_team
		team_counts[chosen_team] = int(team_counts[chosen_team]) + 1
	return result
## 开局前按序校验启用队伍数、各启用队伍是否有席位以及是否存在未归属席位
## @pure
static func validate_for_start(seats: Array, enabled_teams: PackedInt32Array) -> StringName:
	var sorted_teams: PackedInt32Array = _unique_sorted_teams(enabled_teams)
	if sorted_teams.size() < 2:
		return &"too_few_teams"
	var team_counts: Dictionary = {}
	for team_id: int in sorted_teams:
		team_counts[team_id] = 0
	var ordered_seats: Array[TeamSeatScript] = []
	for raw_seat: Variant in seats:
		var seat: TeamSeatScript = raw_seat as TeamSeatScript
		if seat == null:
			continue
		ordered_seats.append(seat)
		if team_counts.has(seat.team_id):
			team_counts[seat.team_id] = int(team_counts[seat.team_id]) + 1
	for team_id: int in sorted_teams:
		if int(team_counts[team_id]) == 0:
			return &"empty_team"
	ordered_seats.sort_custom(func(a_seat: TeamSeatScript, b_seat: TeamSeatScript) -> bool:
		return a_seat.seat_index < b_seat.seat_index
	)
	for seat: TeamSeatScript in ordered_seats:
		if not team_counts.has(seat.team_id):
			return &"unassigned_seat"
	return &""
## 去重并按 team_id 升序排列启用队伍列表
## @pure
static func _unique_sorted_teams(enabled_teams: PackedInt32Array) -> PackedInt32Array:
	var seen: Dictionary = {}
	var unique: PackedInt32Array = PackedInt32Array()
	for team_id: int in enabled_teams:
		if seen.has(team_id):
			continue
		seen[team_id] = true
		unique.append(team_id)
	unique.sort()
	return unique
## 在已按 team_id 升序排列的队伍中选出当前人数最少者（平局自动取较小 team_id）
## @pure
static func _pick_smallest_team(sorted_teams: PackedInt32Array, team_counts: Dictionary) -> int:
	var best_team: int = sorted_teams[0]
	var best_count: int = int(team_counts[best_team])
	for idx: int in range(1, sorted_teams.size()):
		var team_id: int = sorted_teams[idx]
		var count: int = int(team_counts[team_id])
		if count < best_count:
			best_team = team_id
			best_count = count
	return best_team
