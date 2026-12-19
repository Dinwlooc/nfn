## 摧毁-x 修饰器组件：返回命令实例而非直接执行。
extends RefCounted

## 返回组件名称（同时用作属性修饰器名）
static func get_component_name() -> StringName:
	return &"DestroyX"
## 「摧毁 x」施加的减益 Buff 名
const  buff_name: StringName = &"DestroyX_Debuff"
## 生成「摧毁 x」效果的命令。
## 若 x >= 目标牌威力，返回一个 DestroyCardsCommand；否则返回一个 BuffCommand。
## @return 命令数组（每次只有一条命令，便于统一处理）
static func generate_command(
	source_player: Player,
	source_card: Card,
	target_card: Card,
	target_area: AreaDefence,
	x: int,
	_game_state: GameState
) -> BehaviorCommand:
	if x < target_card.get_attribute(&"power"):
		var stack_count: int = source_card.attributeModifiers.compute_with_temporary_bonus(buff_name, x)
		var modifier_value: float = -float(x) * float(stack_count)
		var modifier_key: StringName = StringName("%s_%s" % [buff_name, str(source_card.get_id())])
		return AttributeModifierCommand.new(
			target_card,
			&"power",
			AttributeModifiers.TYPE_BASE_ADD,
			modifier_key,
			modifier_value
		)
	return DestroyCardsCommand.new(
		target_area,
		target_card.get_id(),
		source_player,
		source_card
	)
