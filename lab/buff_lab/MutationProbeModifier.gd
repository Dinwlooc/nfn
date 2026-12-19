## 实验室探针修饰器：用于验证 CommandModifiers 遍历快照在挂载/卸载时的稳定性。
extends Modifier
## 被调用次数
var calls: int = 0
## 目标槽位容器
var container: CommandModifiers = null
## 本轮要卸载的槽位
var slot_to_unmount: CommandModifiers.ModifierSlot = null
## 本轮要追加的修饰器
var modifier_to_mount: Modifier = null
## 是否在下次调用时执行增删
var mutate_on_call: bool = false

## 主处理：记录调用并在首次调用时改变容器槽位
func process(_context: CommandContext, _state: GameState, modifier_ctx: ModifierContext, _creator: Item) -> ModifierContext:
	calls += 1
	if not mutate_on_call:
		return modifier_ctx
	mutate_on_call = false
	if container == null:
		return modifier_ctx
	if slot_to_unmount != null:
		container.unmount(slot_to_unmount)
	if modifier_to_mount != null:
		container.mount(modifier_to_mount, false)
	return modifier_ctx

