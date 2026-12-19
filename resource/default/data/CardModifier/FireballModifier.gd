## 火球术修饰器：技能阶段对目标玩家施加5层燃烧。
extends Modifier

## 燃烧 Buff 键
@export var burn_key: StringName = &"burn"
## 施加的燃烧层数
@export var burn_stacks: int = 5

## 技能阶段：对技能目标玩家施加燃烧
## @side_effect
func process(ctx: CommandContext, _state: GameState, modifier_ctx: ModifierContext, creator: Item) -> ModifierContext:
	if RuleModifierRuntime.should_skip(modifier_ctx):
		return modifier_ctx
	if not (creator is Card):
		return modifier_ctx.set_error(ModifierContext.ERR_INVALID_TARGET)
	if not RuleModifierTiming.is_skill_phase(ctx, creator):
		return modifier_ctx
	var skill_ctx: SkillCommand.Context = ctx as SkillCommand.Context
	if skill_ctx.target_players.is_empty():
		return modifier_ctx
	var burn_data: BuffData = GlobalConfig.load_resource(&"buffs", burn_key) as BuffData
	if not burn_data:
		return modifier_ctx
	var source_card: Card = creator as Card
	var source_player: Player = source_card.get_player()
	for target_player: Player in skill_ctx.target_players:
		if not target_player:
			continue
		_send_command(BuffApi.build_apply_buff(target_player, burn_data, burn_stacks, source_card, source_player), modifier_ctx)
	return modifier_ctx

