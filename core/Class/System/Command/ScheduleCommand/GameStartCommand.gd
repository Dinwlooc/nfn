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
	for user in game_state.users.values():
		game_state.player_manager.add_player(user.peer_id)
	if not game_state.users:
		game_state.player_manager.add_player(1)
	game_state.player_manager.ensure_min_players(2)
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

## 按权威参战席顺序建 Player：跳过补位，peer 由当前控制者 user_id 解析
## @atomic
static func _do_init_from_members(game_state: GameState, members: Array) -> void:
	var added: int = 0
	for raw_member: Variant in members:
		if raw_member == null:
			continue
		var controller_user_id: int = int(raw_member.controller_user_id)
		var controller_kind: int = int(raw_member.controller_kind)
		var peer_id: int = -1
		if controller_user_id > 0 and controller_kind != 2:
			peer_id = GlobalTransport.network_manager.get_peer_id_by_user(controller_user_id)
			if peer_id <= 0:
				peer_id = -1
		game_state.player_manager.add_player(peer_id, int(raw_member.team_id))
		added += 1
	if added == 0:
		game_state.player_manager.ensure_min_players(2)
	RuleTrans.send_player_delta_updates(game_state.player_manager.get_seated_players())
