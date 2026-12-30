## 阶段管理器：管理主阶段与临时阶段的生命周期
extends RefCounted
class_name StageManager

#=== Signals ===
## 阶段完成信号
## @emitter
signal stage_completed(stage: Stage)
## 阶段回滚信号
## @emitter
signal stage_rolled_back(old_stage: Stage, new_stage: Stage)
## 临时阶段清空信号
## @emitter
signal temp_stages_cleared()
## 回合结束信号
## @emitter
signal round_ended()
## 阶段变更信号
## @emitter
signal stage_changed(old_stage: Stage, new_stage: Stage)
## 临时阶段启动信号
## @emitter
signal temp_stage_started(temp_stage: Stage)
## 回合完成信号
## @emitter
signal round_completed()
## 阶段进入信号
## @emitter
signal stage_entered(stage: Stage)
## 请求开始新一轮信号
## @requester
signal request_new_round(player_id: int)
## 阶段以恢复方式启动（自暂停恢复）
## @emitter
signal stage_resumed(stage: Stage)
## 阶段计时器到达时限并已执行阶段 timeout 钩子（timeout 通常只入队结束/调度命令，emit 时命令未必已执行；外部应据阶段已有状态与入队命令判定，不得假定 timeout 已生效）
## @emitter
signal stage_timed_out(stage: Stage)

#=== Constants & Static ===
## 主阶段名称列表（顺序循环）
static var MAIN_STAGE_NAMES: PackedStringArray = [
	&"Start",
	&"Draw",
	&"Main",
	&"Discard",
	&"End"
]
## 主阶段脚本类列表（与名称一一对应）
static var MAIN_STAGES_SCRIPTS: Array[Script] = [
	StageStart,
	StageDraw,
	StageMain,
	StageDiscard,
	StageEnd
]

#=== Variables ===
## 主阶段列表（按顺序循环）
var main_stages: Array[Stage] = []
## 临时阶段栈：栈底为最早被中断的阶段，栈顶为当前正在执行的临时阶段（若有），也可能包含未启动的请求阶段
var temp_stage_stack: Array[Stage] = []
## 游戏计时器引用
var timer: GameTimer
## 当前主阶段索引
var current_main_stage_index: int = -1
## 当前正在执行的阶段（主阶段或临时阶段）
var current_stage: Stage = null
## 当前主阶段名称
var current_main_stage_name: StringName = &""
## 阶段启动序号（每次启动阶段递增）
var _stage_entry_serial: int = 0
## 当前玩家 ID
var current_player_id: int = 0
## 阶段位点 → 最近一次发送该位点数据包的阶段（位点换主时改发全量包）
var stage_site_owners: Dictionary[int, Stage] = {}

#=== Constructor ===
## 构造方法：初始化主阶段列表，并永久连接主阶段的 reset_timer 信号
## @side_effect
func _init() -> void:
	main_stages.resize(MAIN_STAGES_SCRIPTS.size())
	for i in MAIN_STAGES_SCRIPTS.size():
		main_stages[i] = MAIN_STAGES_SCRIPTS[i].new()
		_connect_request_reset_timer(main_stages[i])

#=== Public Methods ===
## 设置游戏计时器
## @internal
func set_timer(_timer: GameTimer) -> void:
	timer = _timer
## 处理已验证的操作请求
## @no_escape @internal
func handle_validated_request(request: OperationRequest, game_state: GameState, command_bus: CommandBus) -> void:
	if not current_stage:
		push_error("StageManager: 当前阶段为空，无法处理操作请求")
		return
	current_stage.process_operation_request(request, game_state, command_bus)
## 结束当前阶段（发送命令方式）
## @no_escape @internal
func complete_current_stage(game_state: GameState, command_bus: CommandBus) -> void:
	end_current_stage(game_state, command_bus)
## 清空所有临时阶段（结束并清空栈）
## @no_escape @internal @emitter
func complete_all_temp_stages(game_state: GameState, command_bus: CommandBus) -> void:
	if temp_stage_stack.is_empty():
		return
	while not temp_stage_stack.is_empty():
		var stage: Stage = temp_stage_stack.pop_back()
		_disconnect_request_reset_timer(stage)
		if not stage.is_ended:
			stage.end_stage(game_state, command_bus)
	temp_stages_cleared.emit()
## 将临时阶段压入栈（不启动），若阶段已存在则忽略（由调用方保证）
## @internal
func push_temp_stage(stage: Stage) -> void:
	if not stage.is_temporary():
		stage.temporary_stage_player_id = Stage.PUBLIC_PLAYER_ID
	temp_stage_stack.push_back(stage)
	# 新入栈的位点清除旧主，避免同一阶段对象复用位点时沿用旧增量基线
	stage_site_owners.erase(temp_stage_stack.size())
	_connect_request_reset_timer(stage)
## 启动栈尾的临时阶段（若尚未启动）
## @internal
func start_pending_temp_stage(game_state: GameState, command_bus: CommandBus) -> void:
	if temp_stage_stack.is_empty():
		return
	var top_stage: Stage = temp_stage_stack[-1]
	if current_stage == top_stage:
		return
	# 临时阶段中断当前阶段：暂停以便回滚时经 resume 恢复（主阶段据此重计时为恢复时限）
	if current_stage and not current_stage.is_ended and not current_stage.is_paused:
		current_stage.pause(game_state, command_bus)
	_transition_to(top_stage, game_state, command_bus)
## 结束当前回合
## @no_escape @internal @emitter
func end_round(game_state: GameState, command_bus: CommandBus) -> void:
	end_current_stage(game_state, command_bus)
	for stage in temp_stage_stack:
		_disconnect_request_reset_timer(stage)
	temp_stage_stack.clear()
	stage_site_owners.clear()
	current_main_stage_name = &""
	current_player_id = 0
	current_stage = null
	current_main_stage_index = -1
	round_ended.emit()
	round_completed.emit()
## 回滚到上一个阶段（弹出栈顶临时阶段，恢复上一阶段）
## @no_escape @internal @emitter
func rollback_stage(game_state: GameState, command_bus: CommandBus) -> void:
	end_current_stage(game_state, command_bus)
	if temp_stage_stack.is_empty():
		push_error("回滚失败：临时阶段栈为空")
		return
	var ended_stage: Stage = temp_stage_stack.pop_back()
	_disconnect_request_reset_timer(ended_stage)
	if not ended_stage:
		push_error("回滚的阶段无效")
		return
	var roll_stage: Stage = main_stages[current_main_stage_index] if temp_stage_stack.is_empty() else temp_stage_stack[-1]
	_transition_to(roll_stage, game_state, command_bus)
	stage_rolled_back.emit(ended_stage, current_stage)
## 切换到下一个主阶段，可额外跳过若干阶段
## @internal
func switch_to_main_stage(game_state: GameState, skip_count: int = 0, disallowed_stages: Array[StringName] = [], command_bus: CommandBus = null) -> void:
	end_current_stage(game_state, command_bus)
	var current_player: Player = game_state.player_manager.get_player_by_id(current_player_id)
	if current_player == null or current_player.is_dead:
		request_new_round.emit(current_player_id)
		return
	var actual_skip: int = skip_count
	if not disallowed_stages.is_empty():
		var current_name: StringName = current_stage.stage_name if current_stage else StringName(MAIN_STAGE_NAMES[0])
		var idx: int = MAIN_STAGE_NAMES.find(current_name)
		if idx == -1:
			idx = current_main_stage_index
		var target_idx: int = (idx + 1) % MAIN_STAGE_NAMES.size()
		var steps: int = 0
		while disallowed_stages.has(MAIN_STAGE_NAMES[target_idx]) and steps < MAIN_STAGE_NAMES.size():
			target_idx = (target_idx + 1) % MAIN_STAGE_NAMES.size()
			steps += 1
		actual_skip = steps
	current_main_stage_index += actual_skip
	_advance_to_next_main_stage(game_state, command_bus)
## 开始新回合
## @internal @emitter
func start_round(player_id: int, game_state: GameState, command_bus: CommandBus) -> void:
	if current_stage:
		end_round(game_state, command_bus)
	current_main_stage_index = 0
	current_player_id = player_id
	temp_stage_stack.clear()
	# 主阶段实例跨回合复用：上回合遗留的暂停标记会错误地让新回合以恢复时限进入
	for stage: Stage in main_stages:
		stage.is_paused = false
	_transition_to(main_stages[current_main_stage_index], game_state, command_bus)
## 获取当前主阶段索引（枚举值）
## @pure
func get_current_stage_enum() -> int:
	return current_main_stage_index
## 检查是否存在指定名称的阶段（包括当前阶段、临时阶段栈）
## @pure
func has_stage_with_name(stage_name: StringName) -> bool:
	if current_stage and current_stage.stage_name == stage_name:
		return true
	for stage in temp_stage_stack:
		if stage.stage_name == stage_name:
			return true
	return false
## 取阶段的嵌套位点：0 表示主阶段栈位，n>=1 表示临时阶段栈索引 n-1
## @pure
func get_stage_site(stage: Stage) -> int:
	var temp_index: int = temp_stage_stack.find(stage)
	if temp_index != -1:
		return RenderRequest.StageSet.site_from_temp_index(temp_index)
	return 0
## 为阶段构建阶段集合请求（写入嵌套位点与当前行动玩家）
## 位点换主时改发全量包：不同阶段的增量版本序列互不相干，旧位点的增量基线不再适用
## @factory
func build_stage_set(stage: Stage) -> RenderRequest.StageSet:
	var site: int = get_stage_site(stage)
	var pack: StagePack = stage.get_pack()
	if stage_site_owners.get(site) != stage:
		pack.is_full_update = true
		stage_site_owners[site] = stage
	pack.current_player_id = current_player_id
	pack.merge_mask |= 1 << StagePack.Field.CURRENT_PLAYER_ID
	return RenderRequest.StageSet.new(site, pack)
## 结束当前阶段（执行清理，发射 stage_completed）
## @no_escape @internal @emitter
func end_current_stage(game_state: GameState, command_bus: CommandBus) -> void:
	if not current_stage or current_stage.is_ended:
		return
	if timer:
		timer.stop()
	current_stage.end_stage(game_state, command_bus)
	stage_completed.emit(current_stage)
## 计时器超时回调（由外部定时器信号触发）
## @no_escape @signal_listener @internal
func on_timer_timeout(game_state: GameState, command_bus: CommandBus) -> void:
	if not current_stage or current_stage.is_ended:
		return
	var timed_stage: Stage = current_stage
	timed_stage.timeout(game_state, command_bus)
	stage_timed_out.emit(timed_stage)

#=== Private Methods ===
## 连接 request_reset_timer 信号
## @signal_listener
func _connect_request_reset_timer(stage: Stage) -> void:
	stage.request_reset_timer.connect(_on_stage_reset_timer_requested)
## 断开 request_reset_timer 信号
## @signal_listener
func _disconnect_request_reset_timer(stage: Stage) -> void:
	stage.request_reset_timer.disconnect(_on_stage_reset_timer_requested)
## 启动阶段：启动计时器，调用 enter/resume，发出 stage_entered 信号
## @no_escape @side_effect @emitter
func _start_stage(stage: Stage, game_state: GameState, command_bus: CommandBus) -> void:
	timer.stop()
	_stage_entry_serial += 1
	stage.entry_serial = _stage_entry_serial
	if stage.time_limit > 0.0:
		timer.start(stage.time_limit)
	if stage.is_paused:
		stage.entry_mode = Stage.EntryMode.RESUME
		stage.resume(game_state, command_bus)
		stage_resumed.emit(stage)
		return
	stage.entry_mode = Stage.EntryMode.ENTER
	stage.enter(game_state, command_bus)
	stage_entered.emit(stage)
## 切换到新阶段（不负责信号连接/断开，由外部栈操作管理）
## @side_effect @emitter
func _transition_to(new_stage: Stage, game_state: GameState, command_bus: CommandBus) -> void:
	if not new_stage:
		return
	var old_stage: Stage = current_stage
	current_stage = new_stage
	if not new_stage.is_temporary():
		current_main_stage_name = new_stage.stage_name
		complete_all_temp_stages(game_state, command_bus)
	stage_changed.emit(old_stage, new_stage)
	_start_stage(new_stage, game_state, command_bus)
## 前进到下一个主阶段（内部使用，自动 +1）
## @internal @emitter
func _advance_to_next_main_stage(game_state: GameState, command_bus: CommandBus) -> void:
	current_main_stage_index += 1
	if current_main_stage_index >= main_stages.size():
		request_new_round.emit(current_player_id)
		return
	_transition_to(main_stages[current_main_stage_index], game_state, command_bus)
## 重置计时器请求信号处理
## @signal_listener @internal @no_escape
func _on_stage_reset_timer_requested(new_time_limit: float) -> void:
	if not timer or not current_stage or current_stage.is_ended:
		return
	if new_time_limit <= 0.0:
		timer.stop()
		return
	timer.timer_create(new_time_limit)
