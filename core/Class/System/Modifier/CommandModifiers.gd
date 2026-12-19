## 管理命令修饰器的类型化槽位容器，支持共享挂载、按槽卸载与逐轮处理
extends RefCounted
class_name CommandModifiers

## 修饰器槽位：记录修饰器实例、共享引用计数与可共享标记
class ModifierSlot extends RefCounted:
	## 修饰器实例
	var modifier: Modifier
	## 共享引用计数
	var ref_count: int = 0
	## 是否允许被共享挂载命中
	var shareable: bool = true

## 已挂载的修饰器槽位列表
var _slots: Array[ModifierSlot] = []

## 挂载修饰器；可共享且已有同资源槽时累加引用计数，否则新建槽追加到末尾
## @side_effect
func mount(modifier: Modifier, shareable: bool = true) -> ModifierSlot:
	if modifier == null:
		return null
	for slot: ModifierSlot in _slots:
		if shareable and slot.shareable and slot.modifier == modifier:
			slot.ref_count += 1
			return slot
	var new_slot: ModifierSlot = ModifierSlot.new()
	new_slot.modifier = modifier
	new_slot.ref_count = 1
	new_slot.shareable = shareable
	_slots.append(new_slot)
	return new_slot

## 卸载槽位；引用计数归零时从槽位列表移除
## @side_effect
func unmount(slot: ModifierSlot) -> void:
	if slot == null:
		return
	if not _slots.has(slot):
		return
	slot.ref_count -= 1
	if slot.ref_count <= 0:
		_slots.erase(slot)

## 添加一个命令修饰器（共享挂载兼容入口）
## @side_effect
func add_modifier(modifier: Modifier) -> void:
	mount(modifier, true)

## 移除首个同资源槽位一次（兼容入口）
## @side_effect
func remove_modifier(modifier: Modifier) -> void:
	if modifier == null:
		return
	for slot: ModifierSlot in _slots:
		if slot.modifier == modifier:
			unmount(slot)
			return

## 取当前全部命令修饰器，按槽位顺序返回
func get_modifiers() -> Array[Modifier]:
	var modifiers: Array[Modifier] = []
	for slot: ModifierSlot in _slots:
		modifiers.append(slot.modifier)
	return modifiers

## 清空全部槽位
## @side_effect
func reset() -> void:
	_slots.clear()

## 处理修饰器，传入上下文、游戏状态、命令总线、创建者和当前动作序数
## @side_effect
func process_modifiers(context: CommandContext, state: GameState, command_bus: CommandBus, creator: Item, _sequence: int) -> void:
	if _slots.is_empty():
		return
	for slot: ModifierSlot in _slots.duplicate():
		var input_ctx: ModifierContext = ModifierContext.new()
		var result: ModifierContext = slot.modifier.process(context, state, input_ctx, creator)
		if result == null:
			continue
		var commands: Array[BehaviorCommand] = result.take_commands()
		for cmd: BehaviorCommand in commands:
			command_bus.queue_behavior(cmd)
