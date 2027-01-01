## Agent 系统层快照构建模块：为 AI 玩家构造系统层决策快照，调度 [Agent] 决策并转发操作请求。
## 原 NPCPeerManager 本体；由 [AgentManager] 实例化持有，经 [AgentTrigger] 接线到系统层。
extends RefCounted
class_name AgentSystemModule

#=== Constants ===
## 单次请求的最大重试次数
const MAX_RETRIES: int = 5

#=== Variables ===
## 关联的游戏状态
var _game_state: GameState
## 玩家 id → Agent
var _agents: Dictionary[int, Agent] = {}
## 玩家 id → 已重试次数
var _retry_counts: Dictionary[int, int] = {}
## 玩家 id → 决策序列号（用于忽略过期回调）
var _decision_serial: Dictionary[int, int] = {}
## 是否已初始化过（用于区分未接线单测与卸管后的取消拦截）
var _has_been_initialized: bool = false
## 玩家当前是否持有响应权（由 AgentTrigger 绑定 OperationHandler；未绑定时不复查）
var is_player_responsive: Callable
## 待冲刷的延迟动作队列（默认由延迟调度自动冲刷，夹具可同步冲刷）
var _pending_deferred_actions: Array[Callable] = []
## 是否已安排延迟动作冲刷
var _deferred_flush_scheduled: bool = false

#=== Signals ===
## 操作请求信号（期望监听者处理）
## @requester
signal operation_requested(request: OperationRequest)

#=== Public Methods ===
## 初始化模块：订阅玩家添加信号并补齐既有 AI 玩家
## @signal_listener @side_effect
func initialize(game_state: GameState) -> void:
	if _game_state == game_state:
		return
	_game_state = game_state
	_has_been_initialized = true
	# 补齐接线前已存在的 AI 玩家（防早期事件丢失）
	for player in game_state.player_manager.players:
		_ensure_agent(player)
	game_state.player_manager.player_added.connect(_on_player_added)

## 当权限更新时，尝试为相关玩家发送 NPC 请求
## @internal
func on_permissions_updated(player_ids: PackedInt32Array) -> void:
	for player_id in player_ids:
		_try_send_npc_request(player_id)

## 清理所有 Agent 与请求状态
## @internal
func clear() -> void:
	_agents.clear()
	_retry_counts.clear()
	_decision_serial.clear()

## 发射操作请求信号（供外部监听）
## @emitter
func emit_operation_requested(request: OperationRequest) -> void:
	operation_requested.emit(request)
## 运行时动态挂载代理：玩家存在、未阵亡且尚无代理时创建并返回 true
## @side_effect
func attach_agent(player_id: int) -> bool:
	if _game_state == null:
		return false
	var player: Player = _game_state.player_manager.get_player_by_id(player_id)
	if player == null or player.is_dead:
		return false
	if _agents.has(player_id):
		return false
	_agents[player_id] = AutoAgent.new()
	return true
## 运行时动态卸载代理并作废在途决策
## @side_effect
func detach_agent(player_id: int) -> void:
	if not _agents.erase(player_id):
		return
	invalidate_player_decisions(player_id)
## 指定玩家当前是否挂载代理
## @pure
func has_agent(player_id: int) -> bool:
	return _agents.has(player_id)

#=== Private Methods ===
## 玩家添加回调（仅当为 AI 玩家时创建 Agent）
## @signal_listener
func _on_player_added(player: Player) -> void:
	_ensure_agent(player)

## 确保该 AI 玩家持有 Agent（重复调用安全）
## @internal
func _ensure_agent(player: Player) -> void:
	if player.peer_id != PlayersManager.ai_peer_id:
		return
	var player_id: int = player.get_id()
	if _agents.has(player_id):
		return
	_agents[player_id] = AutoAgent.new()

## 请求取消时的重试逻辑（取消信号携带请求自身）
## @signal_listener
func _on_request_cancelled(request: OperationRequest) -> void:
	var player_id: int = request.source_player_id
	if request.suppress_retry:
		_retry_counts.erase(player_id)
		return
	if request.get_operation_name() == &"abandon_response":
		_retry_counts.erase(player_id)
		return
	if _has_been_initialized and not _agents.has(player_id):
		return
	var count: int = _retry_counts.get(player_id, 0)
	if count < MAX_RETRIES:
		_retry_counts[player_id] = count + 1
		_queue_deferred_action(_retry_request.bind(player_id))
		return
	var abandon_req: OperationRequest = OperationRequest.AbandonResponse.new(player_id).use_npc_peer_id()
	_retry_counts.erase(player_id)
	_queue_deferred_action(emit_operation_requested.bind(abandon_req))

## 重试请求
## @internal
func _retry_request(player_id: int) -> void:
	if not _agents.has(player_id):
		return
	_request_decision_async(player_id)

## 尝试发送 NPC 请求：先走出牌前互动/思考窗口，再请求决策
## @internal
func _try_send_npc_request(player_id: int) -> void:
	if not _agents.has(player_id):
		return
	var start_serial: int = _decision_serial.get(player_id, 0)
	await _play_interaction_pause()
	if not _agents.has(player_id) or _decision_serial.get(player_id, 0) != start_serial:
		return
	if is_player_responsive.is_valid() and not bool(is_player_responsive.call(player_id)):
		return
	_retry_counts.erase(player_id)
	_request_decision_async(player_id)

## 立即冲刷待处理的延迟动作队列（FIFO、冲刷内新入队继续处理；默认延迟路径保留）
## @side_effect
func flush_deferred_actions() -> void:
	_deferred_flush_scheduled = false
	while not _pending_deferred_actions.is_empty():
		var action: Callable = _pending_deferred_actions.pop_front()
		action.call()
## 登记延迟动作并保证只安排一次延迟冲刷
## @internal
func _queue_deferred_action(action: Callable) -> void:
	_pending_deferred_actions.append(action)
	if not _deferred_flush_scheduled:
		_deferred_flush_scheduled = true
		flush_deferred_actions.call_deferred()
## 出牌前互动/思考窗口：当前以延时模拟思考，未来可在此挂其它互动；不是「等待就绪」
## @internal
func _play_interaction_pause() -> void:
	var scene_tree: SceneTree = Engine.get_main_loop() as SceneTree
	if scene_tree:
		await scene_tree.create_timer(1.0).timeout

## 异步请求决策
## @internal
func _request_decision_async(player_id: int) -> void:
	var serial: int = _decision_serial.get(player_id, 0) + 1
	_decision_serial[player_id] = serial
	var data: NPCDecisionData = _build_decision_data(player_id)
	data.is_npc = true
	_agents[player_id].request_decision_async(data, func(request: OperationRequest):
		_on_npc_decision(player_id, serial, request)
	)

## NPC 决策回调
## @internal
func _on_npc_decision(player_id: int, serial: int, request: OperationRequest) -> void:
	if _decision_serial.get(player_id) != serial:
		return
	if request == null:
		request = OperationRequest.AbandonResponse.new(player_id).use_npc_peer_id()
	_listen_request_cancelled(request)
	emit_operation_requested(request)

## 控制权切换时作废玩家在途异步决策：递增决策序号并清重试计数，回调按旧序号丢弃
## @side_effect
func invalidate_player_decisions(player_id: int) -> int:
	var next_serial: int = _decision_serial.get(player_id, 0) + 1
	_decision_serial[player_id] = next_serial
	_retry_counts.erase(player_id)
	return next_serial

## 部署请求取消的一次性监听
## @signal_once
func _listen_request_cancelled(request: OperationRequest) -> void:
	request.cancelled.connect(_on_request_cancelled, CONNECT_ONE_SHOT)

## 构造系统层决策快照（主线程调用，纯数据）
## @external
func _build_decision_data(player_id: int) -> NPCDecisionData:
	var data: NPCDecisionData = NPCDecisionData.new()
	data.player_id = player_id
	# 系统侧回合重置尚未接线，攻击标记按现状恒为 false
	data.has_attacked_in_main = false
	data.current_stage_name = _game_state.get_current_active_stage_name()
	data.defense_area_empty = true
	data.self_speed = 0
	data.is_responsive = true
	var self_player: Player = _game_state.player_manager.get_player_by_id(player_id)
	if self_player:
		var hand_area: AreaHand = _game_state.get_hand_area(player_id)
		if hand_area:
			for card in hand_area.get_all_cards():
				data.hand_cards.append({&"id": card.id, &"type": card.type})
		var defense_area: AreaDefence = _game_state.get_defense_area(player_id)
		data.defense_area_empty = (defense_area == null or defense_area.is_empty())
		data.self_speed = self_player.get_attribute(&"speed")
	if data.current_stage_name == &"DefenseBattle":
		data.is_responsive = false
		var defense_stage: StageDefense = _get_defense_stage()
		if defense_stage:
			data.defense_stage_owner_id = defense_stage.defender.get_id()
			data.is_responsive = (defense_stage.current_responsive_player_id == player_id)
	var others: PackedInt32Array = PackedInt32Array()
	for p in _game_state.player_manager.players:
		if p.get_id() != player_id:
			others.append(p.get_id())
			var settle_count: int = 0
			var def_area: AreaDefence = _game_state.get_defense_area(p.get_id())
			if def_area:
				settle_count = def_area.settle_count
			data.other_players_settle_counts[p.get_id()] = settle_count
	data.other_player_ids = others
	return data

## 获取当前守区攻防阶段实例
## @nullable_pure
func _get_defense_stage() -> StageDefense:
	if not _game_state.stage_manager:
		return null
	var cur_stage: Stage = _game_state.stage_manager.current_stage
	return cur_stage as StageDefense if cur_stage is StageDefense else null
