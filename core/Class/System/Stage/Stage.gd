## 阶段基类，所有主阶段与临时阶段继承此类。
extends Entity
class_name Stage

#== Constants ==
## 公共玩家 ID，用于表示非专有阶段（如主阶段）或公开临时阶段
const PUBLIC_PLAYER_ID: int = 1

#== Enums ==
## 阶段启动进入方式：首次进入或自暂停恢复
enum EntryMode { ENTER, RESUME }

#== Signals ==
## 请求重置计时器，新时限通过参数传递
## @requester
signal request_reset_timer(new_time_limit: float)

#== Properties ==
## 阶段名称，用于标识阶段类型
var stage_name: StringName = &"Null"
## 阶段时间限制（秒），0 表示无限制
var time_limit: float = 0.0
## 临时阶段归属玩家 ID（0 表示主阶段，非 0 表示临时阶段并属于该玩家）
var temporary_stage_player_id: int = 0
## 阶段是否已结束
var is_ended: bool = false
## 阶段是否暂停
var is_paused: bool = false
## 最近一次启动该阶段的进入方式（由阶段管理器写入，外部可读）
var entry_mode: EntryMode = EntryMode.ENTER
## 阶段启动序号（阶段管理器每次启动阶段递增写入，外部可据此判定进入代次）
var entry_serial: int = 0
## 阶段自定义数据（一级键值非空约定：默认值等同键不存在）
var custom_params: Dictionary[StringName, Variant] = {}

#== Constructor ==
## 构造函数（无特殊初始化）
func _init() -> void:
	pass

#== 命令能力 ==
## 创建结束当前阶段的调度命令
## @factory
static func build_end_current_command(command_bus: CommandBus) -> StageScheduleCommand:
	return StageScheduleCommand.new(
		command_bus,
		StageScheduleCommand.Operation.END_CURRENT
	)

#== Public Methods ==
## 根据临时阶段归属玩家 ID 判断是否为临时阶段
## @pure
static func is_temporary_by_player_id(p_temporary_stage_player_id: int) -> bool:
	return p_temporary_stage_player_id != 0
## 返回当前阶段是否为临时阶段
## @operation @facade @pure
func is_temporary() -> bool:
	return is_temporary_by_player_id(temporary_stage_player_id)
## 进入阶段（由管理器调用）
## @hook @no_escape @side_effect
func enter(_game_state: GameState, _command_bus: CommandBus) -> void:
	is_ended = false
	GlobalConsole._print(["Stage:进入", stage_name, "阶段"])
## 暂停阶段
## @hook @no_escape @side_effect
func pause(_game_state: GameState, _command_bus: CommandBus) -> void:
	is_paused = true
## 恢复阶段
## @hook @no_escape @side_effect
func resume(_game_state: GameState, _command_bus: CommandBus) -> void:
	is_paused = false
## 阶段结束时的清理效果
## @hook @side_effect
func end_stage_effect(_game_state: GameState, _command_bus: CommandBus) -> void:
	pass
## 超时处理（默认发送结束命令）
## @hook @no_escape @side_effect
func timeout(_game_state: GameState, command_bus: CommandBus) -> void:
	var cmd: StageScheduleCommand = build_end_current_command(command_bus)
	command_bus.queue_behavior(cmd)
## 结束阶段（由管理器调用，仅变更内部状态，不触发信号）
## @facade @no_escape @side_effect
func end_stage(game_state: GameState, command_bus: CommandBus) -> void:
	if is_ended:
		return
	is_ended = true
	is_paused = false
	end_stage_effect(game_state, command_bus)
## 请求结束当前阶段（发送命令）
## @facade @external
func request_end_stage(command_bus: CommandBus) -> void:
	var cmd: StageScheduleCommand = build_end_current_command(command_bus)
	command_bus.queue_behavior(cmd)
## 请求重置计时器（发射信号）。
## 等待响应的阶段，其响应计时建议由 refresh_response 管理。
## @requester
func reset_timer(new_time_limit: float) -> void:
	request_reset_timer.emit(new_time_limit)
## 处理玩家操作请求（由管理器转发，子类按需重写）
## @hook @no_escape
func process_operation_request(_request: OperationRequest, _game_state: GameState, _command_bus: CommandBus) -> void:
	pass
## 刷新响应权：在命令全部完成后由触发器调用一次。
## 阶段进入或恢复后，通常伴随调度命令结束，使该方法被固定调用一次，时机晚于enter与resume。
## @hook @no_escape
func refresh_response(_game_state: GameState, _command_bus: CommandBus) -> void:
	pass

## 取增量数据包：基类缓存，此处收窄返回类型
## @override
func get_pack() -> StagePack:
	return super.get_pack() as StagePack

## 生成完整数据包（不走增量缓存）
## @override
func get_full_pack() -> StagePack:
	return super.get_full_pack() as StagePack

## 按阶段创建数据包
## @override
func _create_pack() -> StagePack:
	return StagePack.init_from_stage(self)

## 把子类的扩展字段写入数据包（子类重写时先调用 super）
## @hook @chain_override
func _fill_pack(_pack: StagePack) -> void:
	pass
