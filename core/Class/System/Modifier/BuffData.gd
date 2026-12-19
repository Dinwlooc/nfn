## Buff 定义资源：提供 Buff 的静态数据、命令修饰器引用与渲染键。
extends Resource
class_name BuffData
## 同名 Buff 的叠加策略
enum StackPolicy {
	STACK,
	REFRESH,
	REPLACE,
	INDEPENDENT,
}
## Buff 唯一名，同时作为渲染键
@export var buff_name: StringName = &""
## Buff 标签列表
@export var tags: Array[StringName] = []
## 叠加策略
@export var stack_policy: StackPolicy = StackPolicy.STACK
## 层数上限，0 表示不限制
@export var max_stack: int = 0
## 固有层数，重置时恢复到该层数；为 0 时移除
@export var inborn_stack: int = 0
## 引用的命令修饰器资源
@export var command_modifiers: Array[Modifier] = []
## 静态渲染键值，组装 BuffPack 时复制到 render_values
@export var render_values: Dictionary[StringName, Variant] = {}
