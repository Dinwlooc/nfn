extends RefCounted
class_name Buff

## Buff 静态数据
var data: BuffData = null
## 宿主物品
var host_item: Item = null
## 当前层数
var stack_count: int = 1
## 施加来源
var source: BuffSource = null
## 稳定施加序号
var apply_seq: int = 0
## 锁定外部修改，但层数归零时无论如何都会被移除
var locked: bool = false
## 本 Buff 管理的属性修饰键记录
var managed_attribute_keys: Array[AttributeModifierKey] = []
## 本 Buff 已挂载的命令修饰器槽位
var mounted_handlers: Array[CommandModifiers.ModifierHandler] = []

## 构造：绑定 Buff 数据
func _init(p_data: BuffData = null) -> void:
	data = p_data

## 取 Buff 唯一名；无数据时返回空
func get_buff_name() -> StringName:
	if data == null:
		return &""
	return data.buff_name

## 应用时挂载命令修饰器并初始化首次挂载的修饰器
## @hook @side_effect
func on_apply() -> void:
	if host_item == null or data == null:
		return
	if host_item.command_modifiers == null:
		return
	for modifier: Modifier in data.command_modifiers:
		if modifier == null:
			continue
		var handler: CommandModifiers.ModifierHandler = host_item.command_modifiers.mount(modifier, true)
		if handler == null:
			continue
		mounted_handlers.append(handler)
		if handler.ref_count == 1:
			modifier.init(host_item)

## 移除时卸载全部命令修饰器句柄并撤销本 Buff 管理的属性修饰键
## @hook @side_effect
func on_remove() -> void:
	var handlers_to_unmount: Array[CommandModifiers.ModifierHandler] = []
	handlers_to_unmount.assign(mounted_handlers)
	mounted_handlers.clear()
	if host_item != null and host_item.command_modifiers != null:
		for handler: CommandModifiers.ModifierHandler in handlers_to_unmount:
			host_item.command_modifiers.unmount(handler)
	if host_item != null:
		for key: AttributeModifierKey in managed_attribute_keys:
			host_item.attributeModifiers.remove_modifier(key.attribute, key.modifier_type, key.modifier_name)
	managed_attribute_keys.clear()

## 层数变化时的效果，子类重写
## @hook
func on_stack_changed(_old_stack: int, _new_stack: int) -> void:
	pass

## 是否允许被外部移除（受 locked 约束）
func can_remove() -> bool:
	return not locked

## 设置锁定状态
func set_locked(value: bool) -> void:
	locked = value

## 写入并记录一个由本 Buff 管理的属性修饰键
## @side_effect
func add_managed_attribute_key(attribute: StringName, modifier_type: int, modifier_name: StringName, value: float) -> void:
	if host_item == null:
		return
	host_item.attributeModifiers.add_modifier(attribute, modifier_type, modifier_name, value)
	var key: AttributeModifierKey = AttributeModifierKey.new(attribute, modifier_type, modifier_name)
	managed_attribute_keys.append(key)
