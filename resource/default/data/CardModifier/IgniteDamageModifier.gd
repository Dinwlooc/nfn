## 点燃修饰器：出牌时对卡牌持有者造成高温无来源伤害并解除点燃。
extends Modifier

## 点燃 Buff 键
@export var ignite_key: StringName = &"ignite"
## 点燃伤害数值
@export var damage_amount: int = 2
## 高温伤害标签
@export var high_temp_tag: StringName = &"high_temp"
## 无来源伤害标签
@export var no_source_tag: StringName = &"no_source"

## 出牌阶段：造成点燃伤害并驱散点燃
## @side_effect
func process(ctx: CommandContext, state: GameState, modifier_ctx: ModifierContext, creator: Item) -> ModifierContext:
	if RuleModifierRuntime.should_skip(modifier_ctx):
		return modifier_ctx
	if not RuleModifierTiming.is_play(ctx, creator):
		return modifier_ctx
	if not (creator is Card):
		return modifier_ctx.set_error(ModifierContext.ERR_INVALID_TARGET)
	var manager: BuffManager = state.buff_manager
	if not manager.should_execute_effect(creator, ignite_key):
		return modifier_ctx
	var card: Card = creator as Card
	card.add_damage_tag(high_temp_tag)
	var owner: Player = card.get_player()
	if owner:
		var damage_cmd: DamageCommand = DamageCommand.new(owner, damage_amount, 0, DamageCommand.SourceMechanism.GENERAL, 0, &"no_source")
		damage_cmd.add_source_item(card)
		damage_cmd.add_damage_tag(high_temp_tag)
		damage_cmd.add_damage_tag(no_source_tag)
		_send_command(damage_cmd, modifier_ctx)
	_send_command(BuffApi.build_dispel_buff(creator, ignite_key), modifier_ctx)
	return modifier_ctx
