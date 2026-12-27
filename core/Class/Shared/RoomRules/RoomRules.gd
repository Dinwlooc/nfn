## 房间会话与开局纯规则：无状态静态工具，负责席位管理、观战切换、准备校验、阵营分配及开局排座。
extends RefCounted
class_name RoomRules

#==常量==
const RoomStateDataScript = preload("res://core/Class/Shared/RoomRules/RoomStateData.gd")
const RoomSeatDataScript = preload("res://core/Class/Shared/RoomRules/RoomSeatData.gd")
const MatchStartDataScript = preload("res://core/Class/Shared/RoomRules/MatchStartData.gd")
const TeamAssignRuleScript = preload("res://core/Class/Shared/Rules/TeamAssignRule.gd")
const TeamSeatScript = preload("res://core/Class/Shared/Rules/TeamSeat.gd")
const SeatArrangementScript = preload("res://core/Class/Shared/Rules/SeatArrangement.gd")
const SeatingEntryScript = preload("res://core/Class/Shared/Rules/SeatingEntry.gd")
const MIN_SEAT_COUNT: int = 2
const MAX_SEAT_COUNT: int = 8
const MIN_NICKNAME_LENGTH: int = 1
const MAX_NICKNAME_LENGTH: int = 32

#==纯查询与工厂方法==
## 构建默认房间状态：席位数钳制 2..8，0 号席固定为房主且已准备
## @factory
static func build_default_state(host_user_id: int, host_name: String, max_seat_count: int = 2) -> RoomStateDataScript:
	var state: RoomStateDataScript = RoomStateDataScript.new()
	state.host_user_id = host_user_id
	state.state_revision = 0
	state.max_seat_count = clampi(max_seat_count, MIN_SEAT_COUNT, MAX_SEAT_COUNT)
	state.team_mode = false
	state.enabled_team_ids = PackedInt32Array()
	state.arrangement_mode = 0
	var host_seat: RoomSeatDataScript = _build_human_seat(0, host_user_id, true)
	state.seats = [host_seat]
	state.spectator_user_ids = PackedInt32Array()
	state.member_names = {host_user_id: host_name}
	return state
## 查找指定用户所在席位索引，未入座返回 -1
## @pure
static func find_seat(state: RoomStateDataScript, user_id: int) -> int:
	if state == null or user_id == 0:
		return -1
	for seat: RoomSeatDataScript in state.seats:
		if seat != null and seat.owner_user_id == user_id:
			return seat.seat_index
	return -1
## 查找指定当前控制者所在席位索引，找不到或 user_id <= 0 返回 -1
## @pure
static func find_seat_by_controller(state: RoomStateDataScript, user_id: int) -> int:
	if state == null or user_id <= 0:
		return -1
	for seat: RoomSeatDataScript in state.seats:
		if (
			seat != null
			and seat.controller_kind != RoomSeatDataScript.ControllerKind.SERVER_AGENT
			and seat.controller_user_id == user_id
		):
			return seat.seat_index
	return -1
## 判断房间是否仍有空席
## @pure
static func has_free_seat(state: RoomStateDataScript) -> bool:
	return lowest_free_seat(state) >= 0
## 返回最低可用空席索引，无空席返回 -1
## @pure
static func lowest_free_seat(state: RoomStateDataScript) -> int:
	if state == null:
		return -1
	var occupied: Dictionary[int, bool] = {}
	for seat: RoomSeatDataScript in state.seats:
		if seat != null:
			occupied[seat.seat_index] = true
	for idx: int in range(state.max_seat_count):
		if not occupied.has(idx):
			return idx
	return -1
## 校验当前房间是否满足开局条件，返回错误码（空串表示可开局）
## @pure
static func validate_for_start(state: RoomStateDataScript, host_user_id: int) -> StringName:
	if state == null or host_user_id != state.host_user_id:
		return &"not_host"
	if state.seats.size() < MIN_SEAT_COUNT:
		return &"too_few_seats"
	for seat: RoomSeatDataScript in state.seats:
		if seat == null:
			continue
		var is_non_host_human: bool = (
			seat.owner_user_id != 0
			and seat.owner_user_id != state.host_user_id
			and seat.controller_kind != RoomSeatDataScript.ControllerKind.SERVER_AGENT
		)
		if is_non_host_human and not seat.ready:
			return &"not_ready"
	if state.team_mode:
		var team_seats: Array[TeamSeatScript] = _to_team_seats(state.seats)
		var team_error: StringName = TeamAssignRuleScript.validate_for_start(team_seats, state.enabled_team_ids)
		if team_error != &"":
			return &"team_invalid"
	return &""

#==房间状态变更方法==
## 用户加入房间：优先返回原席位或观战状态，否则按 force_spectator 直接观战或占最低空席并重算团队
static func join_user(state: RoomStateDataScript, user_id: int, display_name: String, force_spectator: bool = false) -> int:
	if state == null:
		return -1
	var existing_seat: int = find_seat(state, user_id)
	if existing_seat >= 0:
		return existing_seat
	if _find_spectator_index(state, user_id) >= 0:
		return -1
	state.member_names[user_id] = display_name
	if force_spectator:
		state.spectator_user_ids.append(user_id)
		return -1
	var free_index: int = lowest_free_seat(state)
	if free_index < 0:
		state.spectator_user_ids.append(user_id)
		return -1
	var seat: RoomSeatDataScript = _build_human_seat(free_index, user_id, false)
	_insert_seat_sorted(state, seat)
	if state.team_mode:
		apply_team_assignment(state)
	return free_index
## 观战者入座最低空席，非观战或无空席时返回错误码
static func take_seat(state: RoomStateDataScript, user_id: int) -> StringName:
	if state == null:
		return &"not_spectator"
	var spectator_idx: int = _find_spectator_index(state, user_id)
	if spectator_idx < 0:
		return &"not_spectator"
	var free_index: int = lowest_free_seat(state)
	if free_index < 0:
		return &"no_free_seat"
	state.spectator_user_ids.remove_at(spectator_idx)
	var seat: RoomSeatDataScript = _build_human_seat(free_index, user_id, false)
	_insert_seat_sorted(state, seat)
	apply_team_assignment(state)
	return &""
## 已就座成员转入观战（房主不可离开席位）
static func spectate(state: RoomStateDataScript, user_id: int) -> StringName:
	if state == null:
		return &""
	if user_id == state.host_user_id:
		return &"host_cannot_leave_seat"
	var seat_array_idx: int = _find_seat_array_index(state, user_id)
	if seat_array_idx < 0:
		return &""
	state.seats.remove_at(seat_array_idx)
	if _find_spectator_index(state, user_id) < 0:
		state.spectator_user_ids.append(user_id)
	apply_team_assignment(state)
	return &""
## 从房间移除指定成员的席位、观战位及昵称记录（房主不可移除）
static func remove_user(state: RoomStateDataScript, user_id: int) -> StringName:
	if state == null:
		return &""
	if user_id == state.host_user_id:
		return &"cannot_remove_host"
	var seat_array_idx: int = _find_seat_array_index(state, user_id)
	if seat_array_idx >= 0:
		state.seats.remove_at(seat_array_idx)
	var spectator_idx: int = _find_spectator_index(state, user_id)
	if spectator_idx >= 0:
		state.spectator_user_ids.remove_at(spectator_idx)
	state.member_names.erase(user_id)
	apply_team_assignment(state)
	return &""
## 设置已就座人类成员的准备状态
static func set_ready(state: RoomStateDataScript, user_id: int, ready: bool) -> StringName:
	if state == null or user_id == 0:
		return &"not_seated"
	var seat_array_idx: int = _find_seat_array_index(state, user_id)
	if seat_array_idx < 0:
		return &"not_seated"
	var seat: RoomSeatDataScript = state.seats[seat_array_idx]
	if seat.controller_kind == RoomSeatDataScript.ControllerKind.SERVER_AGENT:
		return &"not_seated"
	seat.ready = ready
	return &""
## 修改房间成员显示昵称（修剪后须为 1..32 字符）
static func set_nickname(state: RoomStateDataScript, user_id: int, nickname: String) -> StringName:
	var trimmed: String = nickname.strip_edges()
	if trimmed.length() < MIN_NICKNAME_LENGTH or trimmed.length() > MAX_NICKNAME_LENGTH:
		return &"invalid_nickname"
	if state == null or not _has_user(state, user_id):
		return &"unknown_user"
	state.member_names[user_id] = trimmed
	return &""
## 房主踢出指定成员
static func kick_user(state: RoomStateDataScript, host_user_id: int, target_user_id: int) -> StringName:
	if state == null or host_user_id != state.host_user_id:
		return &"not_host"
	if target_user_id == state.host_user_id:
		return &"cannot_kick_host"
	if not _has_user(state, target_user_id):
		return &"unknown_user"
	remove_user(state, target_user_id)
	return &""
## 房主调整房间最大席位数（2..8 且不得小于等于任何已占席索引）
static func set_seat_count(state: RoomStateDataScript, host_user_id: int, count: int) -> StringName:
	if state == null or host_user_id != state.host_user_id:
		return &"not_host"
	if count < MIN_SEAT_COUNT or count > MAX_SEAT_COUNT:
		return &"seat_count_invalid"
	for seat: RoomSeatDataScript in state.seats:
		if seat != null and seat.seat_index >= count:
			return &"seat_count_invalid"
	state.max_seat_count = count
	return &""
## 房主在最低空席添加 AI 席位
static func add_ai_seat(state: RoomStateDataScript, host_user_id: int) -> StringName:
	if state == null or host_user_id != state.host_user_id:
		return &"not_host"
	var free_index: int = lowest_free_seat(state)
	if free_index < 0:
		return &"no_free_seat"
	var ai_seat: RoomSeatDataScript = _build_ai_seat(free_index)
	_insert_seat_sorted(state, ai_seat)
	apply_team_assignment(state)
	return &""
## 房主移除指定索引的 AI 席位
static func remove_ai_seat(state: RoomStateDataScript, host_user_id: int, seat_index: int) -> StringName:
	if state == null or host_user_id != state.host_user_id:
		return &"not_host"
	var seat_array_idx: int = _find_seat_array_index_by_seat_index(state, seat_index)
	if seat_array_idx < 0:
		return &"seat_not_found"
	var seat: RoomSeatDataScript = state.seats[seat_array_idx]
	if seat.owner_user_id != 0:
		return &"not_ai_seat"
	state.seats.remove_at(seat_array_idx)
	apply_team_assignment(state)
	return &""
## 房主切换团队模式开关，并在需要时初始化默认阵营 [1, 2] 后重算分队
static func set_team_mode(state: RoomStateDataScript, host_user_id: int, team_mode: bool) -> StringName:
	if state == null or host_user_id != state.host_user_id:
		return &"not_host"
	state.team_mode = team_mode
	if team_mode:
		var unique_teams: PackedInt32Array = _unique_sorted_teams(state.enabled_team_ids)
		if unique_teams.size() < 2:
			state.enabled_team_ids = PackedInt32Array([1, 2])
	apply_team_assignment(state)
	return &""
## 房主更新启用阵营列表（去重升序）并重算分队
static func set_team_config(state: RoomStateDataScript, host_user_id: int, enabled_team_ids: PackedInt32Array) -> StringName:
	if state == null or host_user_id != state.host_user_id:
		return &"not_host"
	for raw_team_id: int in enabled_team_ids:
		if raw_team_id <= 0:
			return &"invalid_teams"
	var sorted_teams: PackedInt32Array = _unique_sorted_teams(enabled_team_ids)
	if state.team_mode and sorted_teams.size() < 2:
		return &"invalid_teams"
	state.enabled_team_ids = sorted_teams
	apply_team_assignment(state)
	return &""
## 房主或席位归属者修改指定席位阵营并执行分队校验写回
static func set_seat_team(
	state: RoomStateDataScript,
	actor_user_id: int,
	host_user_id: int,
	seat_index: int,
	team_id: int
) -> StringName:
	if state == null or not state.team_mode:
		return &"team_mode_disabled"
	var seat_array_idx: int = _find_seat_array_index_by_seat_index(state, seat_index)
	if seat_array_idx < 0:
		return &"seat_not_found"
	var seat: RoomSeatDataScript = state.seats[seat_array_idx]
	var is_host: bool = actor_user_id == state.host_user_id and host_user_id == state.host_user_id
	var is_owner: bool = seat.owner_user_id != 0 and actor_user_id == seat.owner_user_id
	if not is_host and not is_owner:
		return &"forbidden"
	if not _has_team(state.enabled_team_ids, team_id):
		return &"invalid_team"
	seat.team_id = team_id
	apply_team_assignment(state)
	return &""
## 房主修改开局排座模式（0..2）
static func set_arrangement_mode(state: RoomStateDataScript, host_user_id: int, mode: int) -> StringName:
	if state == null or host_user_id != state.host_user_id:
		return &"not_host"
	if mode < 0 or mode > 2:
		return &"invalid_arrangement"
	state.arrangement_mode = mode
	return &""
## 设置指定席位的当前控制者与控制类型，校验三态不变量并防双控制者
static func set_seat_controller(
	state: RoomStateDataScript,
	seat_index: int,
	controller_user_id: int,
	controller_kind: int
) -> StringName:
	if state == null:
		return &"seat_not_found"
	var seat_array_idx: int = _find_seat_array_index_by_seat_index(state, seat_index)
	if seat_array_idx < 0:
		return &"seat_not_found"
	var seat: RoomSeatDataScript = state.seats[seat_array_idx]
	var validation_error: StringName = _validate_seat_controller(state, seat, controller_user_id, controller_kind)
	if validation_error != &"":
		return validation_error
	seat.controller_user_id = controller_user_id
	seat.controller_kind = controller_kind as RoomSeatDataScript.ControllerKind
	return &""
## 根据当前团队模式配置刷新全部已占席位的 team_id
static func apply_team_assignment(state: RoomStateDataScript) -> void:
	if state == null:
		return
	if not state.team_mode:
		for seat: RoomSeatDataScript in state.seats:
			if seat != null:
				seat.team_id = 0
		return
	var team_seats: Array[TeamSeatScript] = _to_team_seats(state.seats)
	var assigned: Array[TeamSeatScript] = []
	assigned.assign(TeamAssignRuleScript.assign(team_seats, state.enabled_team_ids))
	var team_by_seat: Dictionary[int, int] = {}
	for item: TeamSeatScript in assigned:
		if item != null:
			team_by_seat[item.seat_index] = item.team_id
	for seat: RoomSeatDataScript in state.seats:
		if seat != null and team_by_seat.has(seat.seat_index):
			seat.team_id = team_by_seat[seat.seat_index]
## 当已占席位不足 2 个时，用最低空席自动补齐 AI 席位直至 2 个或无空席
static func ensure_min_start_seats(state: RoomStateDataScript) -> void:
	if state == null:
		return
	while state.seats.size() < MIN_SEAT_COUNT:
		var free_index: int = lowest_free_seat(state)
		if free_index < 0:
			break
		var ai_seat: RoomSeatDataScript = _build_ai_seat(free_index)
		_insert_seat_sorted(state, ai_seat)
	apply_team_assignment(state)
## 按既定排座算法生成开局数据包，重映射各成员 seat_index 为最终位置 0..n-1
static func build_start_data(
	state: RoomStateDataScript,
	host_user_id: int,
	seed_value: int,
	match_id: int
) -> MatchStartDataScript:
	if state == null or host_user_id != state.host_user_id:
		return null
	if state.team_mode:
		apply_team_assignment(state)
	var entries: Array[SeatingEntryScript] = []
	var seat_by_id: Dictionary[int, RoomSeatDataScript] = {}
	for seat: RoomSeatDataScript in state.seats:
		if seat == null:
			continue
		var entry: SeatingEntryScript = SeatingEntryScript.new()
		entry.seat_id = seat.seat_index
		entry.team_id = seat.team_id
		entries.append(entry)
		seat_by_id[seat.seat_index] = seat
	var mode: SeatArrangementScript.ArrangementMode = _resolve_arrangement_mode(state)
	var arranged_ids: PackedInt32Array = SeatArrangementScript.arrange(entries, mode, seed_value)
	var members: Array[RoomSeatDataScript] = []
	for final_idx: int in range(arranged_ids.size()):
		var orig_seat_id: int = arranged_ids[final_idx]
		var src_seat: RoomSeatDataScript = seat_by_id.get(orig_seat_id, null) as RoomSeatDataScript
		if src_seat == null:
			continue
		var cloned_seat: RoomSeatDataScript = _clone_seat(src_seat)
		cloned_seat.seat_index = final_idx
		members.append(cloned_seat)
	var start_data: MatchStartDataScript = MatchStartDataScript.new()
	start_data.match_id = match_id
	start_data.seed_value = seed_value
	start_data.members = members
	return start_data

#==私有辅助方法==
static func _build_human_seat(seat_index: int, user_id: int, is_ready: bool) -> RoomSeatDataScript:
	var seat: RoomSeatDataScript = RoomSeatDataScript.new()
	seat.seat_index = seat_index
	seat.owner_user_id = user_id
	seat.controller_user_id = user_id
	seat.controller_kind = RoomSeatDataScript.ControllerKind.OWNER_HUMAN
	seat.team_id = 0
	seat.ready = is_ready
	return seat
static func _build_ai_seat(seat_index: int) -> RoomSeatDataScript:
	var seat: RoomSeatDataScript = RoomSeatDataScript.new()
	seat.seat_index = seat_index
	seat.owner_user_id = 0
	seat.controller_user_id = 0
	seat.controller_kind = RoomSeatDataScript.ControllerKind.SERVER_AGENT
	seat.team_id = 0
	seat.ready = true
	return seat
static func _clone_seat(src: RoomSeatDataScript) -> RoomSeatDataScript:
	var cloned: RoomSeatDataScript = RoomSeatDataScript.new()
	cloned.seat_index = src.seat_index
	cloned.owner_user_id = src.owner_user_id
	cloned.controller_user_id = src.controller_user_id
	cloned.controller_kind = src.controller_kind
	cloned.team_id = src.team_id
	cloned.character_id = src.character_id
	cloned.ready = src.ready
	return cloned
static func _insert_seat_sorted(state: RoomStateDataScript, seat: RoomSeatDataScript) -> void:
	state.seats.append(seat)
	state.seats.sort_custom(func(a_seat: RoomSeatDataScript, b_seat: RoomSeatDataScript) -> bool:
		return a_seat.seat_index < b_seat.seat_index
	)
static func _find_seat_array_index(state: RoomStateDataScript, user_id: int) -> int:
	if user_id == 0:
		return -1
	for idx: int in range(state.seats.size()):
		var seat: RoomSeatDataScript = state.seats[idx]
		if seat != null and seat.owner_user_id == user_id:
			return idx
	return -1
static func _find_seat_array_index_by_seat_index(state: RoomStateDataScript, seat_index: int) -> int:
	for idx: int in range(state.seats.size()):
		var seat: RoomSeatDataScript = state.seats[idx]
		if seat != null and seat.seat_index == seat_index:
			return idx
	return -1
static func _find_spectator_index(state: RoomStateDataScript, user_id: int) -> int:
	for idx: int in range(state.spectator_user_ids.size()):
		if state.spectator_user_ids[idx] == user_id:
			return idx
	return -1
static func _has_user(state: RoomStateDataScript, user_id: int) -> bool:
	if state.member_names.has(user_id):
		return true
	if find_seat(state, user_id) >= 0:
		return true
	return _find_spectator_index(state, user_id) >= 0
static func _has_team(enabled_team_ids: PackedInt32Array, team_id: int) -> bool:
	for item_team_id: int in enabled_team_ids:
		if item_team_id == team_id:
			return true
	return false
static func _unique_sorted_teams(enabled_team_ids: PackedInt32Array) -> PackedInt32Array:
	var seen: Dictionary[int, bool] = {}
	var unique: PackedInt32Array = PackedInt32Array()
	for team_id: int in enabled_team_ids:
		if seen.has(team_id):
			continue
		seen[team_id] = true
		unique.append(team_id)
	unique.sort()
	return unique
static func _to_team_seats(seats: Array[RoomSeatDataScript]) -> Array[TeamSeatScript]:
	var result: Array[TeamSeatScript] = []
	for seat: RoomSeatDataScript in seats:
		if seat == null:
			continue
		var team_seat: TeamSeatScript = TeamSeatScript.new()
		team_seat.seat_index = seat.seat_index
		team_seat.team_id = seat.team_id
		result.append(team_seat)
	return result
static func _resolve_arrangement_mode(state: RoomStateDataScript) -> SeatArrangementScript.ArrangementMode:
	if not state.team_mode:
		return SeatArrangementScript.ArrangementMode.FREE_FOR_ALL
	match state.arrangement_mode:
		1:
			return SeatArrangementScript.ArrangementMode.CROSS
		2:
			return SeatArrangementScript.ArrangementMode.SIDE_BY_SIDE
		_:
			return SeatArrangementScript.ArrangementMode.FREE_FOR_ALL
static func _validate_seat_controller(
	state: RoomStateDataScript,
	seat: RoomSeatDataScript,
	controller_user_id: int,
	controller_kind: int
) -> StringName:
	match controller_kind:
		RoomSeatDataScript.ControllerKind.SERVER_AGENT:
			if controller_user_id != 0:
				return &"invalid_controller"
			return &""
		RoomSeatDataScript.ControllerKind.OWNER_HUMAN:
			if seat.owner_user_id <= 0 or controller_user_id != seat.owner_user_id:
				return &"invalid_controller"
			if _is_other_seat_controller(state, seat.seat_index, controller_user_id):
				return &"duplicate_controller"
			return &""
		RoomSeatDataScript.ControllerKind.STANDIN_HUMAN:
			if controller_user_id <= 0 or controller_user_id == seat.owner_user_id:
				return &"invalid_controller"
			if _is_other_seat_controller(state, seat.seat_index, controller_user_id):
				return &"duplicate_controller"
			return &""
		_:
			return &"invalid_controller"
static func _is_other_seat_controller(state: RoomStateDataScript, seat_index: int, user_id: int) -> bool:
	if user_id <= 0:
		return false
	for other_seat: RoomSeatDataScript in state.seats:
		if other_seat == null or other_seat.seat_index == seat_index:
			continue
		if (
			other_seat.controller_kind != RoomSeatDataScript.ControllerKind.SERVER_AGENT
			and other_seat.controller_user_id == user_id
		):
			return true
	return false
