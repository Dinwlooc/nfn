## 管理命令修饰器的类型化句柄容器，支持共享挂载、按句柄卸载与逐轮处理。
extends RefCounted
class_name CommandModifiers

## 修饰器句柄：内聚管理一对 ModifierContext 与 Modifier。
class ModifierHandler extends RefCounted:
	## 修饰器实例
	var modifier: Modifier
	## 与修饰器固定配对的上下文
	var context: ModifierContext = ModifierContext.new()
	## 共享引用计数
	var ref_count: int = 0
	## 是否允许被共享挂载命中
	var shareable: bool = true

	## 处理：前处理（开启时）→ 调用修饰器委托函数 → 把上下文缓存命令送入总线
	## @side_effect
	func process(command_ctx: CommandContext, state: GameState, command_bus: CommandBus, creator: Item, sequence: int) -> void:
		if context.preprocess and context.locked_sequence == sequence:
			return
		modifier.handle(command_ctx, state, context, creator)
		_flush(command_bus, sequence)

	## 发送上下文缓存命令并清空队列；前处理开启时每动作链仅成功发送一次（状态锁）
	## @side_effect
	func _flush(command_bus: CommandBus, sequence: int) -> void:
		var commands: Array[BehaviorCommand] = context.take_commands()
		if commands.is_empty():
			return
		if context.preprocess:
			context.locked_sequence = sequence
		for command: BehaviorCommand in commands:
			command_bus.queue_behavior(command)

## 已挂载的修饰器句柄列表
var _handlers: Array[ModifierHandler] = []

## 挂载修饰器；可共享且已有同资源句柄时累加引用计数，否则新建句柄追加到末尾
## @side_effect
func mount(modifier: Modifier, shareable: bool = true) -> ModifierHandler:
	if modifier == null:
		return null
	for handler: ModifierHandler in _handlers:
		if shareable and handler.shareable and handler.modifier == modifier:
			handler.ref_count += 1
			return handler
	var new_handler: ModifierHandler = ModifierHandler.new()
	new_handler.modifier = modifier
	new_handler.ref_count = 1
	new_handler.shareable = shareable
	_handlers.append(new_handler)
	return new_handler

## 卸载句柄；引用计数归零时从句柄列表移除
## @side_effect
func unmount(handler: ModifierHandler) -> void:
	if handler == null:
		return
	if not _handlers.has(handler):
		return
	handler.ref_count -= 1
	if handler.ref_count <= 0:
		_handlers.erase(handler)

## 添加一个命令修饰器（共享挂载兼容入口）
## @side_effect
func add_modifier(modifier: Modifier) -> void:
	mount(modifier, true)

## 移除首个同资源句柄一次（兼容入口）
## @side_effect
func remove_modifier(modifier: Modifier) -> void:
	if modifier == null:
		return
	for handler: ModifierHandler in _handlers:
		if handler.modifier == modifier:
			unmount(handler)
			return

## 取当前全部命令修饰器，按句柄顺序返回
func get_modifiers() -> Array[Modifier]:
	var modifiers: Array[Modifier] = []
	for handler: ModifierHandler in _handlers:
		modifiers.append(handler.modifier)
	return modifiers

## 清空全部句柄
## @side_effect
func reset() -> void:
	_handlers.clear()

## 处理修饰器：按挂载序快照逐个委派句柄
## @side_effect
func process_modifiers(context: CommandContext, state: GameState, command_bus: CommandBus, creator: Item, sequence: int) -> void:
	if _handlers.is_empty():
		return
	for handler: ModifierHandler in _handlers.duplicate():
		handler.process(context, state, command_bus, creator, sequence)
