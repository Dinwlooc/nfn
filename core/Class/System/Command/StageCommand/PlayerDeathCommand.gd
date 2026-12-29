extends BehaviorCommand
class_name PlayerDeathCommand

## @context
class Context extends CommandContext:
	## 玩家死亡命令的阶段状态
	enum Phase {
		TRANSFER_CARDS,
		SETTLE_DEFENCES,
		REMOVE_PLAYER,
		DONE
	}
	## 待处理死亡的玩家
	var dying_player: Player

## @seam_override
func _init(
	dying_player: Player,
	name_overriding: StringName = &"PlayerDeath",
	context_overriding: Context = Context.new()
) -> void:
	context_overriding.dying_player = dying_player
	super._init(dying_player.get_id(), name_overriding, context_overriding)

## @template
func execute(game_state: GameState) -> void:
	if _context.is_cancelled:
		complete()
		return
	var ctx: Context = _context
	match ctx.phase:
		Context.Phase.TRANSFER_CARDS:
			ctx.phase = Context.Phase.SETTLE_DEFENCES
			_on_transfer_phase(game_state, ctx)
		Context.Phase.SETTLE_DEFENCES:
			if _on_settle_defences_phase(game_state, ctx):
				return
			ctx.phase = Context.Phase.REMOVE_PLAYER
		Context.Phase.REMOVE_PLAYER:
			ctx.phase = Context.Phase.DONE
			_on_remove_phase(game_state, ctx)
		Context.Phase.DONE:
			_on_done_phase(game_state, ctx)

## 静态转移手牌：创建 CardTransferCommand 将所有手牌移至弃牌堆
## @atomic
static func do_transfer(context: Context, game_state: GameState, command_owner: PlayerDeathCommand) -> void:
	if context.is_virtual:
		context.phase = Context.Phase.DONE
		return
	var hand_area: AreaHand = game_state.area_registry.get_hand_area(context.dying_player.get_id())
	if hand_area and hand_area.card_count() > 0:
		var transfer_cmd := CardTransferCommand.new(
			context.dying_player,
			hand_area,
			game_state.get_discard_area(),
			CardMoveCommand.Context.MoveOutMode.TOP,
			hand_area.card_count()
		)
		command_owner.append_companion_command(transfer_cmd)

## 静态移除玩家：从玩家管理器移除并发送更新
## @atomic
static func do_remove(context: Context, game_state: GameState) -> void:
	if context.is_virtual:
		context.phase = Context.Phase.DONE
		return
	context.dying_player.is_dead = true
	var removed: Player = game_state.player_manager.remove_player_by_id(context.dying_player.get_id())
	if removed:
		RuleTrans.send_player_delta_updates([removed], RenderRequest.ItemSet.EventType.DEATH)

## @hook
func _on_transfer_phase(game_state: GameState, context_overriding: CommandContext = _context as Context) -> void:
	do_transfer(context_overriding as Context, game_state, self)

## @hook
func _on_remove_phase(game_state: GameState, context_overriding: CommandContext = _context as Context) -> void:
	do_remove(context_overriding as Context, game_state)
## 死亡守区处理（每次执行一个动作，伴生命令完成后再回到本阶段）：守区处于守区攻防阶段、非死者本人守区且顶部是死者牌时，移走顶部连续属于死者的牌；不触发结算、不清空无攻防阶段的守区
## @hook
func _on_settle_defences_phase(game_state: GameState, context_overriding: CommandContext = _context as Context) -> bool:
	var ctx: Context = context_overriding as Context
	if ctx.is_virtual:
		return false
	for area: Area in game_state.area_registry.get_all_areas():
		if not (area is AreaDefence):
			continue
		var defence: AreaDefence = area as AreaDefence
		if defence.player == ctx.dying_player:
			continue
		if not _has_active_defense_stage(game_state, defence):
			continue
		if defence.card_count() == 0:
			continue
		var top: Card = defence.get_top_card()
		if top == null or top.player != ctx.dying_player:
			continue
		var top_count: int = _count_top_cards_owned_by(defence, ctx.dying_player)
		var transfer_cmd: CardTransferCommand = CardTransferCommand.new(ctx.dying_player, defence, game_state.get_discard_area(), CardMoveCommand.Context.MoveOutMode.TOP, top_count)
		append_companion_command(transfer_cmd)
		return true
	return false
## 判定守区是否处于守区攻防临时阶段（攻防存在性权威标识）
## @pure
static func _has_active_defense_stage(game_state: GameState, defence: AreaDefence) -> bool:
	for stage: Stage in game_state.stage_manager.temp_stage_stack:
		if stage is StageDefense and (stage as StageDefense).defense_area == defence:
			return true
	return false
## 统计守区顶部连续属于指定玩家的牌数（一次性移走）
## @pure
static func _count_top_cards_owned_by(defence: AreaDefence, owner_player: Player) -> int:
	var count: int = 0
	var cards: Array[Card] = defence.get_all_cards()
	for index: int in range(cards.size() - 1, -1, -1):
		var card: Card = cards[index]
		if card == null or card.player != owner_player:
			break
		count += 1
	return count

## @hook
func _on_done_phase(_game_state: GameState, _context_overriding: CommandContext = _context as Context) -> void:
	complete()
