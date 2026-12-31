## 游戏开始命令。目前并不支持虚拟化，而且在大部分时候调用都会造成未知影响。
## 目前，需要自定义游戏开始行为时，应该在其发生前的修饰点内取消这个默认命令。
## 其静态能力均不依赖于CommandContext，复用起来很方便。
extends ScheduleCommand
class_name GameStartCommand

## @context
class Context extends CommandContext:
	## 游戏开始的阶段推进状态
	enum Phase {
		INIT_SETUP,
		START_DRAW,
		DONE
	}
	## 正式开局时由房间会话层传入的权威参战席列表（空表示调试直达，按在线用户兜底）
	var match_members: Array = []

## @seam_override
func _init(
	command_bus: CommandBus,
	name_overriding: StringName = &"GameStart",
	context_overriding: Context = Context.new(),
	members_overriding: Array = []
) -> void:
	context_overriding.match_members = members_overriding.duplicate()
	super._init(command_bus, name_overriding, context_overriding)

## @template
func execute(game_state: GameState) -> void:
	if _context.is_cancelled or _context.is_virtual:
		complete()
		return
	var ctx: Context = _context
	match ctx.phase:
		Context.Phase.INIT_SETUP:
			ctx.phase = Context.Phase.START_DRAW
			_on_init_setup_phase(game_state, ctx)
		Context.Phase.START_DRAW:
			ctx.phase = Context.Phase.DONE
			_on_start_draw_phase(game_state, ctx)
		Context.Phase.DONE:
			_on_done_phase(game_state, ctx)

## 静态初始化设置：显式传参战席时按席建 Player，否则按在线用户兜底
## @atomic
static func do_init_setup(game_state: GameState, members_overriding: Array = []) -> void:
	if not members_overriding.is_empty():
		_do_init_from_members(game_state, members_overriding)
		return
	var online_peers: Array[int] = GlobalTransport.security_manager.get_authenticated_peer_ids()
	for peer_id: int in online_peers:
		game_state.player_manager.add_player(peer_id)
	if online_peers.is_empty():
		game_state.player_manager.add_player(1)
	game_state.player_manager.ensure_min_players(2)
	record_participant_team_ids(game_state)
	RuleTrans.send_player_delta_updates(game_state.player_manager.get_seated_players())

## 静态开始抽牌：创建新回合命令与抽牌命令
## @atomic
static func do_start_draw(game_state: GameState, command_bus: CommandBus) -> Array[BehaviorCommand]:
	var commands: Array[BehaviorCommand] = []
	var new_round_cmd := NewRoundCommand.new(command_bus, 2)
	commands.append(new_round_cmd)
	for player in game_state.player_manager.players:
		var draw_cmd := DrawCardsCommand.new(player, 4)
		commands.append(draw_cmd)
	return commands

## @hook
func _on_init_setup_phase(game_state: GameState, context_overriding: Context) -> void:
	do_init_setup(game_state, context_overriding.match_members)

## @hook
func _on_start_draw_phase(game_state: GameState, _context_overriding: Context) -> void:
	var cmds := do_start_draw(game_state, _command_bus)
	for cmd in cmds:
		append_companion_command(cmd)
	GlobalConsole._print("GameStartCommand:游戏初始化完成")

## @hook
func _on_done_phase(_game_state: GameState, _context_overriding: Context) -> void:
	complete()

## 开局按最终参战席顺序预分配 player_id 并回写权威房间席位（设计 9.8/11.5；由 SessionLayer 在广播 MatchStartData 前调用）
## @side_effect
static func preallocate_player_ids(state: Variant, start_data: Variant) -> StringName:
	if state == null or start_data == null:
		return &"preallocate_failed"
	var seat_by_index: Dictionary[int, Variant] = {}
	for raw_seat: Variant in state.seats:
		if raw_seat == null:
			continue
		var seat_index_value: int = int(raw_seat.seat_index)
		if seat_by_index.has(seat_index_value):
			return &"preallocate_failed"
		seat_by_index[seat_index_value] = raw_seat
	var members: Array = start_data.members
	var source_indices: PackedInt32Array = start_data.source_seat_indices
	if members.is_empty() or source_indices.size() != members.size() or members.size() != seat_by_index.size():
		return &"preallocate_failed"
	var used: Dictionary[int, bool] = {}
	var planned_orig: Dictionary[int, bool] = {}
	for member_index: int in range(members.size()):
		var member: Variant = members[member_index]
		if member == null:
			return &"preallocate_failed"
		var player_id: int = 2 + member_index
		if player_id <= 0 or used.has(player_id):
			return &"preallocate_failed"
		var orig_index: int = source_indices[member_index]
		if not seat_by_index.has(orig_index) or planned_orig.has(orig_index):
			return &"preallocate_failed"
		used[player_id] = true
		planned_orig[orig_index] = true
	for raw_seat2: Variant in state.seats:
		if raw_seat2 != null:
			raw_seat2.player_id = 0
	for member_index2: int in range(members.size()):
		var member2: Variant = members[member_index2]
		var player_id2: int = 2 + member_index2
		member2.player_id = player_id2
		seat_by_index[source_indices[member_index2]].player_id = player_id2
	return &""

## 按权威参战席顺序建 Player：跳过补位，peer 由当前控制者 user_id 解析
## @atomic
## 记录参战名册：把当前玩家及其 team_id 快照到 game_state（供结算获胜阵营全员含阵亡）
## @side_effect
static func record_participant_team_ids(game_state: GameState) -> void:
	game_state.participant_team_ids.clear()
	for player: Player in game_state.player_manager.players:
		game_state.participant_team_ids[player.get_id()] = int(player.team_id)
static func _do_init_from_members(game_state: GameState, members: Array) -> void:
	var added: int = 0
	for raw_member: Variant in members:
		if raw_member == null:
			continue
		var controller_user_id: int = int(raw_member.controller_user_id)
		var controller_kind: int = int(raw_member.controller_kind)
		var peer_id: int = -1
		if controller_user_id > 0 and controller_kind != 2:
			peer_id = GlobalTransport.security_manager.get_peer_id_by_user(controller_user_id)
			if peer_id <= 0:
				peer_id = -1
		var member_player_id: int = int(raw_member.player_id)
		if member_player_id > 0:
			var created: Player = game_state.player_manager.add_player_with_id(peer_id, member_player_id, int(raw_member.team_id))
			if created == null:
				continue
			added += 1
			continue
		game_state.player_manager.add_player(peer_id, int(raw_member.team_id))
		added += 1
	if added == 0:
		game_state.player_manager.ensure_min_players(2)
	record_participant_team_ids(game_state)
	RuleTrans.send_player_delta_updates(game_state.player_manager.get_seated_players())
