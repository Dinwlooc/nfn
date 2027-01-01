## 物品基类，所有可交互实体（卡牌、玩家等）的基础。
extends Entity
class_name Item
## 物品蓝图数据
var data: ItemData
## 属性修饰器集合
var attributeModifiers: AttributeModifiers = AttributeModifiers.new()
## 命令修饰器集合
var command_modifiers: CommandModifiers
## 声明的 Buff 引擎实例 id 列表（不引用 BuffManager）
var buff_ids: PackedInt64Array = PackedInt64Array()
## 物品自身的规则覆盖
var rule_overrides: Dictionary[StringName,Variant] = {}
## 构造函数，接收一个 ItemData 蓝图
func _init(item_data: ItemData,is_virtual:bool = false) -> void:
	data = item_data
	if is_virtual:
		return
	command_modifiers = CommandModifiers.new()
	_reset_to_data()
## 设置物品 ID（由管理器调用）
## @override
func set_id(new_id: int) -> Item:
	id = new_id
	return self
## 重置物品到蓝本状态（清除所有运行时修改与 Buff 声明）
func reset_item() -> void:
	_reset_to_data()
	clear_buff_ids()
## 内部方法：根据 data 重置属性基础值、修饰器和规则覆盖
func _reset_to_data() -> void:
	attributeModifiers.clear()
	for attr_data: AttributeData in data.attribute_defaults:
		attributeModifiers.add_modifier(
			attr_data.attribute,
			attr_data.arithmetic_type,
			attr_data.modifier_name,
			attr_data.value
		)
	command_modifiers.reset()
	for modifier_script: Modifier in data.modifiers:
		add_modifier(modifier_script)
	rule_overrides = data.rule_overrides.duplicate(true)
## 添加运行时修饰器，仅新建句柄时初始化一次
func add_modifier(modifier_script: Modifier) -> void:
	var handler: CommandModifiers.ModifierHandler = command_modifiers.mount(modifier_script, true)
	if not handler:
		return
	if handler.ref_count == 1:
		modifier_script.init(self)
## 移除运行时修饰器，按共享槽位引用计数卸挂一次
func remove_modifier(modifier_script: Modifier) -> void:
	command_modifiers.remove_modifier(modifier_script)
## 获取最终属性值（基础值 + 所有加成）
func get_attribute(attribute: StringName) -> int:
	return attributeModifiers.get_final_value(attribute)
## 获取规则覆盖字典
func get_rule_overrides() -> Dictionary[StringName,Variant]:
	return rule_overrides
## 设置规则覆盖字典（运行时临时覆盖）
func set_rule_overrides(overrides: Dictionary[StringName,Variant]) -> void:
	rule_overrides = overrides
## 声明挂载一个 Buff 引擎实例 id
## @side_effect
func add_buff_id(buff_id: int) -> void:
	if buff_ids.has(buff_id):
		return
	buff_ids.append(buff_id)
## 移除一个 Buff 引擎实例 id 声明
## @side_effect
func remove_buff_id(buff_id: int) -> void:
	var index: int = buff_ids.find(buff_id)
	if index == -1:
		return
	buff_ids.remove_at(index)
## 是否声明持有指定 Buff 引擎实例 id
## @pure
func has_buff_id(buff_id: int) -> bool:
	return buff_ids.has(buff_id)
## 清空全部 Buff 引擎实例 id 声明
## @side_effect
func clear_buff_ids() -> void:
	buff_ids.clear()
## 返回所有者类型字符串。
## @force_override
static func get_item_type() -> StringName:
	return &"item"
## 取增量数据包：基类缓存，此处收窄返回类型
## @override
func get_pack() -> ItemPack:
	return super.get_pack() as ItemPack
## 生成完整数据包（不走增量缓存）
## @override
func get_full_pack() -> ItemPack:
	return super.get_full_pack() as ItemPack
## 按蓝图创建数据包
## @delegates(data.pack_class.init_from_item)
func _create_pack() -> ItemPack:
	return data.pack_class.init_from_item(self)
