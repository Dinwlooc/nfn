## 命令上下文基类
## 修饰器可以修改上下文内部的一切数据，但不是所有数据组合都被命令接受。
##	- 命令在执行时总是参考context中的部分数据以决定实际效果，且通常会对非法的数据组合做出静默修正。
## 	-有些数据不被命令所参考，但这些数据时可能间接影响其他修饰器的激活判定。
## 伴生源形成了一种链结构，以描述复杂命令。
##	-为了最大化链结构的自由度，Context通常要足够原子化。既是移动又是数据变更的Context，所对应的命令应当伴生一到两个命令去实现组合效果
##	-如果命令自己自己继承于某个原子操作，它可以少伴生一个命令，因为父类会完成相应的工作。
##	GDScript没有多态继承，目前的解决方案就是利用我们的栈结构去形成”链组”。我们会保持对其有效性的观察。
extends RefCounted
class_name CommandContext

## 发起命令的玩家 id
var player_id: int = 0
## 命令名，由 BehaviorCommand 构造时写入
var command_name: StringName
## 命令阶段序号
var phase: int = 0
## 是否已完成
var is_completed: bool = false
## 是否已取消
var is_cancelled: bool = false
## 是否处于虚拟化执行（只跑纯函数）
var is_virtual: bool = false
## 是否允许取消
var can_be_cancelled: bool = true
## 伴生源（弱引用，避免环引用）
var companion_source: WeakRef
## 失败原因文本
var error: String = ""
## 同属本次命令动作源的游戏实体（玩家、卡牌、其他 Item 均可）
var source_items: Array[Item] = []

## @zero_instance
static var NULL_CONTEXT: CommandContext = CommandContext.new()

## 完成上下文，子类可重写以添加额外结束逻辑
## @internal @atomic
func complete() -> void:
	is_completed = true
## @internal @atomic
func cancel() -> void:
	if can_be_cancelled:
		is_cancelled = true
## @internal @atomic
func uncancel() -> void:
	if can_be_cancelled:
		is_cancelled = false
## @internal @atomic
func virtualize() -> void:
	is_virtual = true
## 获取主修饰卡牌列表（第一优先）
## @hook
func get_primary_modifier_cards() -> Array[Card]:
	return []
## 获取主修饰玩家列表（第二优先）
## @hook
func get_primary_modifier_players() -> Array[Player]:
	return []
## @atomic
func set_companion_source(new_companion_source: CommandContext) -> CommandContext:
	companion_source = weakref(new_companion_source)
	return self
## 追加一个命令动作源实体
## @side_effect
func add_source_item(item: Item) -> void:
	if item == null:
		return
	if source_items.has(item):
		return
	source_items.append(item)
## 取全部命令动作源实体
## @pure
func get_source_items() -> Array[Item]:
	return source_items
## @nullable_pure
func get_companion_source() -> CommandContext:
	return companion_source.get_ref()
