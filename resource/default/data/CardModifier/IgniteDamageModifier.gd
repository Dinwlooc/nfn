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
func apply(ctx: CommandContext, state: GameState, creator: Item) -> Array[BehaviorCommand]:
	var commands: Array[BehaviorCommand] = []
	if not RuleModifierTiming.is_play(ctx, creator):
		return commands
	if not (creator is Card):
		return commands
	var manager: BuffManager = state.buff_manager
	if not manager.should_execute_effect(creator, ignite_key):
		return commands
	var card: Card = creator as Card
	card.add_damage_tag(high_temp_tag)
	var owner: Player = card.get_player()
	if owner:
		var damage_cmd: DamageCommand = DamageCommand.new(owner, damage_amount, 0, DamageCommand.SourceMechanism.GENERAL, 0, &"no_source")
		damage_cmd.add_source_item(card)
		damage_cmd.add_damage_tag(high_temp_tag)
		damage_cmd.add_damage_tag(no_source_tag)
		commands.append(damage_cmd)
	commands.append(BuffApi.build_dispel_buff(creator, ignite_key))
	return commands
