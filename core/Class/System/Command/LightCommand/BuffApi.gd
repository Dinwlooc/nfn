## BuffApi 静态工厂：为卡牌、技能与修饰器构造统一的 BuffCommand。
extends Object
class_name BuffApi
## 构造施加指令
## @factory
static func build_apply_buff(target_item: Item, buff_data: BuffData, stacks: int = 1, source_card: Card = null, source_player: Player = null) -> BuffCommand:
	return BuffCommand.new(target_item, buff_data, BuffCommand.Context.BuffMode.APPLY, stacks, source_card, source_player)
## 构造覆盖指令
## @factory
static func build_override_buff(target_item: Item, buff_data: BuffData, stacks: int = 1, source_card: Card = null, source_player: Player = null) -> BuffCommand:
	return BuffCommand.new(target_item, buff_data, BuffCommand.Context.BuffMode.OVERRIDE, stacks, source_card, source_player)
## 构造扣层/移除指令
## @factory
static func build_remove_buff(target_item: Item, buff_key: StringName, stacks: int = 1, forced: bool = false) -> BuffCommand:
	return BuffCommand.new(target_item, null, BuffCommand.Context.BuffMode.REMOVE, stacks, null, null, buff_key, forced)
## 构造驱散指令
## @factory
static func build_dispel_buff(target_item: Item, buff_key: StringName, forced: bool = false) -> BuffCommand:
	return BuffCommand.new(target_item, null, BuffCommand.Context.BuffMode.DISPEL, 1, null, null, buff_key, forced)
