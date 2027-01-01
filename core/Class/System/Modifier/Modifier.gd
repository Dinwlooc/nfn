## 具体修饰器基类
## 修饰器有多种来源，一种在官方以内部资源形式挂载在ItemData上，另一种被buff动态加载到Item实例上。
## 修饰器通常复用同一个资源。这包括使用同一份ItemData的Item或同一Buff附加修饰器。
## 因此，修饰器资源本身不保存运行时状态。可通过委托函数的上下文参数或主处理方法返回值上传运行时信息。
extends Resource
class_name Modifier

## 初始化，在 Card 或 Player 加载新修饰器时调用一次。
func init(_source: Item) -> void:
	pass

## 委托函数：由 ModifierHandler 调用；默认把主处理方法的返回值写入上下文命令缓存。
## 高级开发者可覆写本函数以使用完整自定义控制（直接使用 ModifierContext、自管可执行状态机）。
## @side_effect
func handle(command_ctx: CommandContext, state: GameState, context: ModifierContext, creator: Item) -> void:
	var commands: Array[BehaviorCommand] = apply(command_ctx, state, creator)
	for command: BehaviorCommand in commands:
		context.add_command(command)
	if not commands.is_empty():
		context.set_work_flag(ModifierContext.COMMAND_SENT)

## 主处理方法：对 mod 隐藏 ModifierContext；返回本次要发送的命令列表。
## @pure
func apply(_command_ctx: CommandContext, _state: GameState, _creator: Item) -> Array[BehaviorCommand]:
	return []

## 辅助方法：检查时机并执行前置检查（挂载者是否为 Card，以及时机是否匹配）
## @param timing 时机枚举（来自 RuleModifierTiming.Timing）
## @param ctx 命令上下文
## @param creator 挂载者（Item）
## @return 若检查通过则返回 true，否则 false
func _check_timing(timing: int, ctx: CommandContext, creator: Item) -> bool:
	return RuleModifierTiming.check(ctx, creator, timing)
