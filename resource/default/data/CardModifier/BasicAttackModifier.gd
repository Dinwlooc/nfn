extends Modifier

## 结算效果阶段：把该牌从守区移回手牌
## @side_effect
func apply(context: CommandContext, state: GameState, creator: Item) -> Array[BehaviorCommand]:
	var commands: Array[BehaviorCommand] = []
	if not RuleModifierTiming.is_settle_effect(context, creator):
		return commands
	if not (creator is Card):
		return commands
	var card: Card = creator as Card
	var player: Player = state.get_player_by_id(card.get_owner_id())
	var sctx: SettleCommand.Context = context as SettleCommand.Context
	var transfer_cmd := CardTransferCommand.new(
		player,
		sctx.defensive_area,
		state.get_hand_area(card.get_owner_id()),
		CardTransferCommand.Context.MoveOutMode.BY_ID,
		PackedInt32Array([card.id])
	)
	commands.append(transfer_cmd)
	return commands
