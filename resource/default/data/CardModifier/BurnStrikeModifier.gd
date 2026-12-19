## 燃烧打击修饰器：结算伤害附加高温标签，结算效果阶段对守方施加燃烧。
extends Modifier

## 燃烧 Buff 键
@export var burn_key: StringName = &"burn"
## 施加的燃烧层数
@export var burn_stacks: int = 7
## 高温伤害标签
@export var high_temp_tag: StringName = &"high_temp"

## 结算阶段：伤害阶段附加高温标签，效果阶段对守方施加燃烧
## @side_effect
func process(ctx: CommandContext, state: GameState, modifier_ctx: ModifierContext, creator: Item) -> ModifierContext:
	if RuleModifierRuntime.should_skip(modifier_ctx):
		return modifier_ctx
	if not (creator is Card):
		return modifier_ctx.set_error(ModifierContext.ERR_INVALID_TARGET)
	if RuleModifierTiming.is_settle_damage(ctx, creator):
		var damage_ctx: SettleCommand.Context = ctx as SettleCommand.Context
		damage_ctx.add_damage_tag(high_temp_tag)
		return modifier_ctx
	if not RuleModifierTiming.is_settle_effect(ctx, creator):
		return modifier_ctx
	var effect_ctx: SettleCommand.Context = ctx as SettleCommand.Context
	var defender: Player = effect_ctx.defensive_area.get_player()
	var burn_data: BuffData = GlobalConfig.load_resource(&"buffs", burn_key) as BuffData
	if not burn_data:
		return modifier_ctx
	var owner_player: Player = (creator as Card).get_player()
	_send_command(BuffApi.build_apply_buff(defender, burn_data, burn_stacks, creator as Card, owner_player), modifier_ctx)
	return modifier_ctx
