## 系统权威节点：接线网络，驱动命令堆栈，并承接调试指令。
extends Node
class_name System

## 快照构造器脚本（preload 规避新建脚本未进全局类缓存）
const SnapshotBuilderScript: Script = preload("res://core/Class/System/Snapshot/SnapshotBuilder.gd")
## 标准对局模式脚本（胜负评估接口 IGameMode 的默认实现）
const StandardGameModeScript: Script = preload("res://core/Class/GameMode/StandardGameMode.gd")
## 快照抓取完成（原子边界或立即抓取；携带观察者 id 与快照对象）
## @emitter
signal snapshot_captured(viewer_user_id: int, snapshot: Variant)
## 系统判定终局胜负（进入 SETTLING；由房间外壳广播并安排回房）
## @emitter
signal victory_decided(result: MatchResult)
## 请求房间层将玩家席位转服务器 Agent 托管（挂机超时；断线由房间层直接切换）
## @emitter
signal agent_hosting_requested(player_id: int, reason: StringName)

## 全局游戏状态，聚合所有逻辑层数据与子管理器
var game_state := GameState.new()
## 命令堆栈处理器，按帧节流驱动
var command_processor := CommandProcessor.new(game_state)
## 命令总线：命令入队与响应权切换
var command_bus := CommandBus.new()
## 操作请求处理器
var operation_handler := OperationHandler.new()
## 触发器管理器，_ready 时统一接线
var trigger_manager := TriggerManager.new()
## 传输层（全局 autoload）
var transport: Transport = GlobalTransport.transport
## 修饰器管理器
var modifier_manager := ModifierManager.new()
## 等待原子边界抓取快照的观察者队列
## 等待原子边界抓取快照的观察者队列
var _pending_snapshot_viewers: Array[int] = []
## 等待队列对应的显式视角 player_id（-1 表示沿用按 peer 解析的旧路径）
var _pending_snapshot_viewer_players: Dictionary[int, int] = {}
## 各观察者最近一次生成的快照
var _last_snapshots: Dictionary[int, Variant] = {}
## 当前对局模式实现（胜负评估入口）
var game_mode: IGameMode = null

## 初始化触发器与调试指令接入，加载卡牌后延迟启动服务器
## 计时器由 TimerTimeoutTrigger 从注册表取得并注入；Agent 由 AgentTrigger 部署
func _ready() -> void:
	game_mode = StandardGameModeScript.new()
	game_state.all_commands_completed.connect(_on_all_commands_completed_victory)
	trigger_manager.initialize(self)
	signal_connect_test()
	game_state.load_cards()
	if not GlobalConsole.c_close.is_connected(signal_disconnect_test):
		GlobalConsole.c_close.connect(signal_disconnect_test)
	game_state.users = transport.user_manager.users
	transport.session_gateway = operation_handler.session_gateway
	operation_handler.resolve_user_id = transport.security_manager.get_user_id_by_peer
	if not transport.security_manager.session_established.is_connected(_on_session_established):
		transport.security_manager.session_established.connect(_on_session_established)
	if not game_state.all_commands_completed.is_connected(_on_all_commands_completed_snapshots):
		game_state.all_commands_completed.connect(_on_all_commands_completed_snapshots)
## 会话建立回调：清除该用户的客户端序号记录，允许重连/新会话从 1 重新计数
## @signal_listener
func _on_session_established(user_id: int, _is_local: bool) -> void:
	operation_handler.session_gateway.reset_client_seq(user_id)
## 退出场景树：释放触发器并与控制台/会话信号成对断开，避免重入残留
func _exit_tree() -> void:
	trigger_manager.clear()
	signal_disconnect_test()
	if transport.security_manager.session_established.is_connected(_on_session_established):
		transport.security_manager.session_established.disconnect(_on_session_established)
	if game_state.all_commands_completed.is_connected(_on_all_commands_completed_snapshots):
		game_state.all_commands_completed.disconnect(_on_all_commands_completed_snapshots)
	if game_state.all_commands_completed.is_connected(_on_all_commands_completed_victory):
		game_state.all_commands_completed.disconnect(_on_all_commands_completed_victory)

## 按 2 帧节流驱动命令堆栈（帧控制节奏由架构裁定保留）
func _process(_delta: float) -> void:
	if Engine.get_process_frames() % 2 != 0:
		return
	if not game_state._process_active:
		return
	command_processor.process()

## 同步推进命令栈一步（供确定性夹具驱动；不依赖帧节流，保留 _process_active 门控）
## @side_effect
func step_command_processor_once() -> void:
	if not game_state._process_active:
		return
	command_processor.process()
## 在命令处理原子边界抓取快照；非边界返回 null 且不改动任何状态
## @side_effect
func capture_snapshot(viewer_user_id: int, viewer_player_id: int = -1) -> Variant:
	if game_state._process_active or not command_processor.is_empty:
		return null
	var snapshot: Variant = SnapshotBuilderScript.build(self, viewer_user_id, viewer_player_id)
	_last_snapshots[viewer_user_id] = snapshot
	snapshot_captured.emit(viewer_user_id, snapshot)
	return snapshot

## 在命令处理原子边界按显式视角（player id 或 Player 实例）抓取快照；独立于用户键空间且不发射广播信号
## @side_effect
func capture_snapshot_for_viewer(viewer: Variant) -> Variant:
	if game_state._process_active or not command_processor.is_empty:
		return null
	return SnapshotBuilderScript.build_for_viewer(self, viewer)

## 重连或断线后按不变 player_id 刷新当前 peer，同步重绑操作校验映射并清除旧 peer 映射（new_peer_id<=0 表示断线清空）
## @side_effect
func rebind_player_peer(player_id: int, new_peer_id: int) -> int:
	if player_id <= 0:
		return 0
	var player: Player = game_state.player_manager.get_player_by_id(player_id)
	if player == null:
		return 0
	var old_peer_id: int = player.peer_id
	player.peer_id = new_peer_id
	operation_handler.rebind_player_peer(old_peer_id, new_peer_id, player.get_id())
	return player.get_id()

## 对指定玩家应用原子控制权切换（不触碰已入队 CommandBus 命令）：新控制者为服务器 Agent 且玩家非阵亡时挂载代理，为人控时卸载代理
## @side_effect
func apply_control_switch(player_id: int, new_peer_id: int) -> int:
	var player: Player = game_state.player_manager.get_player_by_id(player_id)
	if player == null:
		return -1
	player.peer_id = new_peer_id
	var new_epoch: int = operation_handler.session_gateway.bump_control_epoch(player_id)
	var system_module: AgentSystemModule = _resolve_agent_system_module()
	if system_module != null:
		system_module.invalidate_player_decisions(player_id)
		if new_peer_id > 0:
			system_module.detach_agent(player_id)
		if new_peer_id <= 0 and not player.is_dead:
			system_module.attach_agent(player_id)
	operation_handler.apply_control_switch(player_id, new_peer_id)
	return new_epoch
## 指定玩家当前是否已挂载系统层 Agent（AI 席或托管席）
## @pure
func has_agent_for_player(player_id: int) -> bool:
	var system_module: AgentSystemModule = _resolve_agent_system_module()
	if system_module == null:
		return false
	return system_module.has_agent(player_id)
## 请求房间层将玩家席位转服务器 Agent 托管（由托管判定触发器调用）
## @emitter
func request_agent_hosting(player_id: int, reason: StringName) -> void:
	agent_hosting_requested.emit(player_id, reason)
## 取注册表中 AgentManager 的系统层模块；未注册返回 null
## @nullable_pure
func _resolve_agent_system_module() -> AgentSystemModule:
	if not GlobalRegistry.has_singleton(GlobalRegistry.AGENT_MANAGER_TYPE):
		return null
	var agent_manager: AgentManager = GlobalRegistry.get_singleton(GlobalRegistry.AGENT_MANAGER_TYPE) as AgentManager
	if agent_manager == null:
		return null
	return agent_manager.system_module

## 请求快照：边界立即抓取，否则排队等下一次命令批次完成
## @side_effect
func request_snapshot(viewer_user_id: int, viewer_player_id: int = -1) -> Variant:
	var snapshot: Variant = capture_snapshot(viewer_user_id, viewer_player_id)
	if snapshot != null:
		return snapshot
	if not _pending_snapshot_viewers.has(viewer_user_id):
		_pending_snapshot_viewers.append(viewer_user_id)
	_pending_snapshot_viewer_players[viewer_user_id] = viewer_player_id
	return null

## 取某观察者最近一次成功生成的快照
## @nullable_pure
func get_last_snapshot(viewer_user_id: int) -> Variant:
	return _last_snapshots.get(viewer_user_id, null)

## 全部命令完成（原子边界）：清空待抓取队列
## @signal_listener
func _on_all_commands_completed_snapshots(_state: GameState) -> void:
	if _pending_snapshot_viewers.is_empty():
		return
	var viewers: Array[int] = _pending_snapshot_viewers.duplicate()
	_pending_snapshot_viewers.clear()
	for viewer_user_id: int in viewers:
		var explicit_player_id: int = int(_pending_snapshot_viewer_players.get(viewer_user_id, -1))
		_pending_snapshot_viewer_players.erase(viewer_user_id)
		capture_snapshot(viewer_user_id, explicit_player_id)
## 全部命令完成（原子边界）：先于阶段推进评估胜负，产生终局结果即停机进入 SETTLING
## @signal_listener
func _on_all_commands_completed_victory(game_state: GameState) -> void:
	if game_state.match_result != null:
		return
	if game_state.stage_manager.get_current_stage_enum() == -1:
		return
	if game_mode == null:
		return
	var result: MatchResult = game_mode.evaluate_victory(game_state)
	if result == null:
		return
	game_state.match_result = result
	game_state._process_active = false
	set_process(false)
	if game_state.timer != null:
		game_state.timer.stop()
		game_state.timer.paused = true
	operation_handler.set_responsive_players(PackedInt32Array())
	victory_decided.emit(result)

## 控制台：开始一局游戏；已开始时拒绝
## @delegates
func _start_game() -> void:
	if game_state.stage_manager.get_current_stage_enum() != -1:
		GlobalConsole._print("System:Error:c_start未生效。游戏已开始。")
		return
	game_state.match_result = null
	if not game_state.lock_match_id(transport.session_gateway.get_current_match_id()):
		GlobalConsole._print("System:Error:c_start未生效。match_id 绑定失败。")
		return
	var start_event = GameStartCommand.new(command_bus)
	command_bus.queue_behavior(start_event)
	GlobalConsole._print("System:游戏开始事件已创建")
## 正式开局：按房间会话层下发的权威参战席列表建 Player；已开始时拒绝
## @delegates(GameStartCommand.new)
func start_match(members: Array) -> bool:
	if game_state.stage_manager.get_current_stage_enum() != -1:
		GlobalConsole._print("System:Error:start_match未生效。游戏已开始。")
		return false
	game_state.match_result = null
	if not game_state.lock_match_id(transport.session_gateway.get_current_match_id()):
		GlobalConsole._print("System:Error:start_match未生效。match_id 已冻结。")
		return false
	var start_event: GameStartCommand = GameStartCommand.new(command_bus, &"GameStart", GameStartCommand.Context.new(), members)
	command_bus.queue_behavior(start_event)
	GlobalConsole._print("System:正式开局事件已创建")
	return true
## 提前结束对局：停止命令栈处理、停止本地计时器并断开调试指令（内核随后由房间外壳卸载）
## @side_effect
func shutdown_match() -> void:
	game_state._process_active = false
	set_process(false)
	if game_state.timer != null:
		game_state.timer.stop()
		game_state.timer.paused = true
	signal_disconnect_test()

## 控制台：为当前玩家调试抽牌；处理中或未开局时拒绝
## @delegates
func _draw_cards_test() -> void:
	if game_state._process_active:
		GlobalConsole._print("System:Error:c_draw未生效。无法插入事件至处理中的堆栈。")
		return
	if game_state.stage_manager.get_current_stage_enum() == -1:
		GlobalConsole._print("System:Error:c_draw未生效。游戏未开始。")
		return
	if game_state.player_manager.players.is_empty():
		GlobalConsole._print("System:Error:c_draw未生效。无存活玩家。")
		return
	var draw_event = DrawCardsCommand.new(
		game_state.get_player_by_id(game_state.stage_manager.current_player_id),
		2
	)
	command_bus.queue_behavior(draw_event)
	GlobalConsole._print("System:调试抽卡，（玩家 %s）" % game_state.stage_manager.current_player_id)

## 控制台：对指定玩家造成生命/法力伤害；处理中或未开局时拒绝
## @delegates
func _damage(hp_damage: int = 1, mp_damage: int = 1, player_id: int = 2) -> void:
	if game_state._process_active:
		GlobalConsole._print("System:Error:c_damage未生效。无法插入事件至处理中的堆栈。")
		return
	if game_state.stage_manager.get_current_stage_enum() == -1:
		GlobalConsole._print("System:Error:c_damage未生效。游戏未开始。")
		return
	if game_state.player_manager.players.is_empty():
		GlobalConsole._print("System:Error:c_damage未生效。无存活玩家。")
		return
	command_bus.queue_behavior(DamageCommand.new(game_state.player_manager.get_player_by_id(player_id), hp_damage, mp_damage))

## 接入控制台调试指令
func signal_connect_test():
	if not GlobalConsole.c_start.is_connected(_start_game):
		GlobalConsole.c_start.connect(_start_game)
	if not GlobalConsole.c_draw.is_connected(_draw_cards_test):
		GlobalConsole.c_draw.connect(_draw_cards_test)
	if not GlobalConsole.c_damage.is_connected(_damage):
		GlobalConsole.c_damage.connect(_damage)
	GlobalConsole._print("System:调试模式已接入系统")
## 断开控制台调试指令
func signal_disconnect_test():
	if GlobalConsole.c_start.is_connected(_start_game):
		GlobalConsole.c_start.disconnect(_start_game)
	if GlobalConsole.c_draw.is_connected(_draw_cards_test):
		GlobalConsole.c_draw.disconnect(_draw_cards_test)
	if GlobalConsole.c_damage.is_connected(_damage):
		GlobalConsole.c_damage.disconnect(_damage)
	if GlobalConsole.c_close.is_connected(signal_disconnect_test):
		GlobalConsole.c_close.disconnect(signal_disconnect_test)
	GlobalConsole._print("System:调试模式已断离系统")
