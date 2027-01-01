extends BehaviorCommand
class_name BattleCommand

## @context
class Context extends CommandContext:
	## 斗牌命令的五阶段状态
	enum Phase {
		INIT,
		PRE_DUEL,
		CREATE_DUEL,
		PROCESS_RESULT,
		DONE
	}
	## 参与斗牌的守区
	var defensive_area: AreaDefence
	## 守区顶部卡牌
	var top_card: Card
	## 守区第二张卡牌
	var second_card: Card
	## 拼点结果（DuelCommand.Context.Result）
	var duel_result: int = DuelCommand.Context.Result.TIE
	## 双方点数差
	var duel_diff: int = 0
	## 本次斗牌创建的拼点命令（同属主不创建时为 null）
	var duel_command: DuelCommand = null

	## 设置斗牌参数（守区与两张卡）
	func set_battle_params(area: AreaDefence, top: Card, second: Card) -> Context:
		defensive_area = area
		top_card = top
		second_card = second
		return self

	## 两张斗牌参与修饰
	## @hook @override
	func get_primary_modifier_cards() -> Array[Card]:
		return [top_card, second_card]

## 斗牌交互事件状态码（含义由斗牌命令声明）
enum EventStatus {
	## 正常完成拼点
	COMPLETED,
	## 被压制牌（次牌）消失导致提前返回
	SUPPRESSED_CARD_GONE,
	## 主牌消失导致提前返回
	PRIMARY_CARD_GONE,
	## 命令取消导致提前返回
	CANCELLED,
}

## 基础战意获得量
const BASE_MORALE_GAIN: int = 1
## 拼点获胜的额外战意
const MORALE_BONUS_WIN: int = 1
## 是否已发送斗牌交互事件（单次发送幂等守卫）
var _event_sent: bool = false

## @seam_override
func _init(
	area: AreaDefence,
	top: Card,
	second: Card,
	name_overriding: StringName = &"Battle",
	context_overriding: Context = Context.new()
) -> void:
	context_overriding.set_battle_params(area, top, second)
	super._init(top.get_owner_id(), name_overriding, context_overriding)

## @template
func execute(game_state: GameState) -> void:
	if _context.is_cancelled:
		var cancelled_ctx: Context = _context as Context
		if not cancelled_ctx.is_virtual:
			_send_event(cancelled_ctx, resolve_cancel_status(cancelled_ctx))
		complete()
		return
	var ctx: Context = _context
	match ctx.phase:
		Context.Phase.INIT:
			ctx.phase = Context.Phase.PRE_DUEL
			_on_init_phase(game_state, ctx)
		Context.Phase.PRE_DUEL:
			ctx.phase = Context.Phase.CREATE_DUEL
			_on_pre_duel_phase(game_state, ctx)
		Context.Phase.CREATE_DUEL:
			ctx.phase = Context.Phase.PROCESS_RESULT
			_on_create_duel_phase(game_state, ctx)
		Context.Phase.PROCESS_RESULT:
			ctx.phase = Context.Phase.DONE
			_on_process_result_phase(game_state, ctx)
		Context.Phase.DONE:
			_on_done_phase(game_state, ctx)

## 静态初始化：检查双方是否同属一个玩家，若相同则直接完成
## @atomic
static func do_init(context: Context, _game_state: GameState) -> void:
	if context.is_virtual:
		context.phase = Context.Phase.DONE
		return
	if context.second_card.player == context.top_card.player:
		context.phase = Context.Phase.DONE

## 静态预拼点阶段（专供修饰器触发）
## @atomic
static func do_pre_duel(_context_overriding: Context, _game_state: GameState) -> void:
	# 无操作，仅为修饰器预留
	pass

## 静态创建拼点命令并连接信号
## @atomic
static func do_create_duel(context: Context, _game_state: GameState, command_owner: BattleCommand) -> void:
	if context.is_virtual:
		context.phase = Context.Phase.DONE
		return
	var duel_command := DuelCommand.new(context.top_card, context.second_card, &"BattleCommand")
	context.duel_command = duel_command
	duel_command.duel_completed.connect(command_owner._on_duel_completed)
	command_owner.append_companion_command(duel_command)

## 静态处理结果：计算双方战意并创建 MoraleCommand
## @atomic
static func do_process_result(context: Context, _game_state: GameState, command_owner: BattleCommand) -> void:
	if context.is_virtual:
		context.phase = Context.Phase.DONE
		return
	var player_top: Player = context.top_card.player
	var player_second: Player = context.second_card.player
	if not player_top or not player_second:
		context.phase = Context.Phase.DONE
		return

	var attack_delta_top: int = 0
	var defense_delta_top: int = 0
	var attack_delta_second: int = 0
	var defense_delta_second: int = 0

	if context.top_card.type == GlobalConstants.DefaultCard.ATTACK:
		attack_delta_top = BASE_MORALE_GAIN
	if context.top_card.type != GlobalConstants.DefaultCard.ATTACK:
		defense_delta_top = BASE_MORALE_GAIN

	if context.second_card.type == GlobalConstants.DefaultCard.ATTACK:
		attack_delta_second = BASE_MORALE_GAIN
	if context.second_card.type != GlobalConstants.DefaultCard.ATTACK:
		defense_delta_second = BASE_MORALE_GAIN

	match context.duel_result:
		DuelCommand.Context.Result.A_WIN:
			if context.top_card.type == GlobalConstants.DefaultCard.ATTACK:
				attack_delta_top += MORALE_BONUS_WIN
			if context.top_card.type != GlobalConstants.DefaultCard.ATTACK:
				defense_delta_top += MORALE_BONUS_WIN
		DuelCommand.Context.Result.B_WIN:
			if context.second_card.type == GlobalConstants.DefaultCard.ATTACK:
				attack_delta_second += MORALE_BONUS_WIN
			if context.second_card.type != GlobalConstants.DefaultCard.ATTACK:
				defense_delta_second += MORALE_BONUS_WIN
		_:
			pass

	if player_top != null and not player_top.is_dead and (attack_delta_top != 0 or defense_delta_top != 0):
		var morale_cmd := MoraleCommand.new(player_top, attack_delta_top, defense_delta_top, player_top.get_id(), &"BattleCommand")
		command_owner.append_companion_command(morale_cmd)
	if player_second != null and not player_second.is_dead and (attack_delta_second != 0 or defense_delta_second != 0):
		var morale_cmd := MoraleCommand.new(player_second, attack_delta_second, defense_delta_second, player_second.get_id(), &"BattleCommand")
		command_owner.append_companion_command(morale_cmd)

	GlobalConsole._print([
		"斗牌结束，玩家", player_top.get_id(), "战意：攻击", player_top.morale_attack, "防御", player_top.morale_defense,
		"，玩家", player_second.get_id(), "战意：攻击", player_second.morale_attack, "防御", player_second.morale_defense
	])

## @hook
func _on_init_phase(game_state: GameState, context_overriding: CommandContext = _context as Context) -> void:
	do_init(context_overriding as Context, game_state)

## @hook
func _on_pre_duel_phase(game_state: GameState, context_overriding: CommandContext = _context as Context) -> void:
	do_pre_duel(context_overriding as Context, game_state)

## @hook
func _on_create_duel_phase(game_state: GameState, context_overriding: CommandContext = _context as Context) -> void:
	do_create_duel(context_overriding as Context, game_state, self)

## @hook
func _on_process_result_phase(game_state: GameState, context_overriding: CommandContext = _context as Context) -> void:
	do_process_result(context_overriding as Context, game_state, self)

## @hook @delegates(_send_event, complete)
func _on_done_phase(_game_state: GameState, context_overriding: CommandContext = _context as Context) -> void:
	var ctx: Context = context_overriding as Context
	if not ctx.is_virtual and ctx.duel_command != null:
		_send_event(ctx, EventStatus.COMPLETED)
	complete()

## @signal_listener
func _on_duel_completed(result: int, diff: int) -> void:
	var ctx := _context as Context
	if not ctx:
		return
	ctx.duel_result = result
	ctx.duel_diff = diff

## 取消命令：先按守区离区状态发送斗牌交互事件再完成
## @override @delegates(_send_event, complete)
func cancel() -> void:
	if _is_completed:
		return
	if _context == null:
		return
	if not _context.can_be_cancelled:
		return
	_context.cancel()
	var ctx: Context = _context as Context
	if not ctx.is_virtual:
		_send_event(ctx, resolve_cancel_status(ctx))
	complete()

## 发送斗牌卡牌交互事件（事件名 Battle，状态码含义由斗牌命令声明）
## @external
func _send_event(context: Context, status: int) -> void:
	if _event_sent:
		return
	_event_sent = true
	var primary_id: int = -1
	if context.top_card != null:
		primary_id = context.top_card.get_id()
	var secondary_id: int = -1
	if context.second_card != null:
		secondary_id = context.second_card.get_id()
	var has_result: bool = status == EventStatus.COMPLETED
	var primary_power: int = 0
	var secondary_power: int = 0
	if has_result and context.duel_command != null:
		var duel_ctx: DuelCommand.Context = context.duel_command._context as DuelCommand.Context
		primary_power = int(round(duel_ctx.cached_power1))
		secondary_power = int(round(duel_ctx.cached_power2))
	var params: Dictionary[StringName, Variant] = {}
	params[&"result"] = context.duel_result if has_result else -1
	params[&"point_difference"] = context.duel_diff if has_result else 0
	params[&"primary_power"] = primary_power
	params[&"secondary_power"] = secondary_power
	var area_player_id: int = RenderRequest.PUBLIC_AREA_PLAYER_ID
	if context.defensive_area != null and context.defensive_area.player != null:
		area_player_id = context.defensive_area.player.get_id()
	var request: RenderRequest.CardInteraction = RenderRequest.CardInteraction.new(
		primary_id,
		secondary_id,
		&"Battle",
		status,
		params,
		GlobalConstants.DefaultArea.DEFENCE,
		area_player_id
	)
	request.send_to_player(MultiplayerPeer.TARGET_PEER_BROADCAST)

## 判定取消时应发送的状态码：牌离区优先于泛化取消，次牌（被压制牌）优先于主牌
## @pure
static func resolve_cancel_status(context: Context) -> int:
	if context.defensive_area == null or context.defensive_area.player == null:
		return EventStatus.CANCELLED
	var defence_player_id: int = context.defensive_area.player.get_id()
	if context.second_card == null or context.second_card.area_name != GlobalConstants.DefaultArea.DEFENCE or context.second_card.area_player_id != defence_player_id:
		return EventStatus.SUPPRESSED_CARD_GONE
	if context.top_card == null or context.top_card.area_name != GlobalConstants.DefaultArea.DEFENCE or context.top_card.area_player_id != defence_player_id:
		return EventStatus.PRIMARY_CARD_GONE
	return EventStatus.CANCELLED
