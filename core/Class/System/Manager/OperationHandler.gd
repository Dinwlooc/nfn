## 操作请求处理器，负责验证请求、管理请求槽位与响应权。
extends RefCounted
class_name OperationHandler

## 会话网关脚本（预加载常量；无头模式不依赖全局类缓存）
const SessionGatewayScript: Script = preload("res://core/Class/Transport/Session/SessionGateway.gd")

#=== Variables ===
## 对等端 id → 玩家 id 的校验映射
var _peer_player_map: Dictionary[int, int] = {}
## 玩家 id → 当前占用的请求（_null_request 表示空槽）
var _pending_requests: Dictionary[int, OperationRequest] = {}
## 空槽占位请求，用于区分“无请求”与“请求为空”
var _null_request: OperationRequest = OperationRequest.new()
## 会话网关：对局标识、客户端序号与控制纪元校验（非控制权第二权威）
var session_gateway: Variant = SessionGatewayScript.new()
## 由对等体 id 解析稳定 user_id 的回调（由 System 绑定 NetworkManager 反查）
var resolve_user_id: Callable
## 玩家死亡判定回调（玩家 id → bool；由 OperationTrigger 绑定，用于死亡玩家自动放弃响应）
var is_player_dead: Callable

#=== Signals ===
## 操作验证通过信号
## @emitter
signal operation_validated(request: OperationRequest)
## 可响应的玩家 ID 列表更新信号
## @emitter
signal permissions_updated(responsive_player_ids: PackedInt32Array)
## 来自人类且经校验受理的操作信号（用于主阶段挂机判定）
## @emitter
signal human_action_accepted(player_id: int, operation_name: StringName)

#=== Enums ===
## 请求的终态
enum RequestState { CANCELLED, COMPLETED }

#=== Public Methods ===
## 更新对等端到玩家 ID 的映射
## @internal
func update_verification_mapping(peer_id: int, player_id: int) -> void:
	_peer_player_map[peer_id] = player_id
## 重连后重绑玩家校验映射：先删除旧 peer 映射，再把新 peer 指向同一玩家（防旧 peer 在途请求被受理）
## @side_effect
func rebind_player_peer(old_peer_id: int, new_peer_id: int, player_id: int) -> void:
	if old_peer_id > 0 and old_peer_id != new_peer_id:
		_peer_player_map.erase(old_peer_id)
	if new_peer_id > 0:
		_peer_player_map[new_peer_id] = player_id
## 原子控制权切换后的映射与响应权处理：按值清空该玩家旧 peer 映射，绑定新 peer，取消未消费请求并保留响应权
## @side_effect
func apply_control_switch(player_id: int, new_peer_id: int) -> void:
	var peer_keys: Array = _peer_player_map.keys()
	for peer_key: int in peer_keys:
		if _peer_player_map[peer_key] == player_id:
			_peer_player_map.erase(peer_key)
	if new_peer_id > 0:
		_peer_player_map[new_peer_id] = player_id
	if _pending_requests.has(player_id):
		var current: OperationRequest = _pending_requests[player_id]
		if current != _null_request:
			current.suppress_retry = true
			_cleanup_request(player_id)
	permissions_updated.emit(_get_responsive_player_ids())
## 注入会话网关（与传输层共用同一实例）
## @side_effect
func set_session_gateway(gateway: Variant) -> void:
	session_gateway = gateway
## 验证请求来源是否合法
## @pure
func verify_operation(request: OperationRequest) -> bool:
	if request == _null_request:
		return false
	if request.source_peer_id == -1:
		return true
	var source_player_id = _peer_player_map.get(request.source_peer_id, -1)
	return source_player_id == request.source_player_id
## 处理请求（验证并分发）
## @internal @emitter
func handle_request(request: OperationRequest) -> void:
	GlobalConsole._print(["OperationHandler:接受到请求：", request.get_operation_name()])
	if not verify_operation(request):
		GlobalConsole._print(["OperationHandler:取消请求：", request.get_operation_name(), "。原因：访问了不合法的玩家"])
		return
	var gate_error: StringName = _validate_session_packet(request)
	if gate_error != &"":
		GlobalConsole._print(["OperationHandler:取消请求：", request.get_operation_name(), "。原因：", String(gate_error)])
		return
	var player_id: int = request.source_player_id
	if _is_dead_player(player_id) and request.get_operation_name() != &"abandon_response":
		GlobalConsole._print(["OperationHandler:取消请求：", request.get_operation_name(), "。原因：玩家已死亡"])
		request.cancel()
		return
	if not _can_accept_new_request(player_id):
		GlobalConsole._print(["OperationHandler:取消请求：", request.get_operation_name(), "。原因：玩家无响应权"])
		return
	_setup_request_tracking(player_id, request)
	var operation_name: StringName = request.get_operation_name()
	if request.source_peer_id > 0 and (operation_name == &"play_card" or operation_name == &"abandon_response"):
		human_action_accepted.emit(player_id, operation_name)
	operation_validated.emit(request)
## 设置玩家响应状态（启用/禁用）
## @internal @emitter
func set_player_responsive(player_id: int, can_respond: bool) -> void:
	if can_respond:
		_enable_player_response(player_id)
	if not can_respond:
		_disable_player_response(player_id)
	permissions_updated.emit(_get_responsive_player_ids())
## 批量设置响应玩家
## @internal @emitter
func set_responsive_players(player_ids: PackedInt32Array) -> void:
	var current_players = _pending_requests.keys().duplicate()
	for pid in current_players:
		_disable_player_response(pid)
	for pid in player_ids:
		_enable_player_response(pid)
	permissions_updated.emit(_get_responsive_player_ids())
## 检查玩家是否有待处理请求
## @pure
func has_pending_request(player_id: int) -> bool:
	var req = _pending_requests.get(player_id, _null_request)
	return req != _null_request
## 检查玩家是否当前可以响应（即槽位为 _null_request）
## @pure
func is_player_responsive(player_id: int) -> bool:
	return _pending_requests.get(player_id, null) == _null_request
## 获取玩家的当前请求（若槽位是 _null_request 则返回 null）
## @pure
func get_player_request(player_id: int) -> OperationRequest:
	var request = _pending_requests.get(player_id, null)
	if request == _null_request:
		return null
	return request

#=== Private Methods ===
## 检查玩家是否可以接受新请求
## @pure
func _can_accept_new_request(player_id: int) -> bool:
	return _pending_requests.get(player_id) == _null_request
## 设置请求跟踪（连接信号）
## @internal @signal_listener
func _setup_request_tracking(player_id: int, request: OperationRequest) -> void:
	_pending_requests[player_id] = request
	request.cancelled.connect(_on_request_cancelled)
	request.completed.connect(_on_request_completed)
## 请求取消回调
## @internal @signal_listener
func _on_request_cancelled(request: OperationRequest) -> void:
	_cleanup_request(request.source_player_id)
	GlobalConsole._print(["请求取消，玩家ID：%d" % request.source_player_id])
## 请求完成回调
## @signal_listener
func _on_request_completed(request: OperationRequest) -> void:
	GlobalConsole._print(["请求处理完成，玩家ID：%d，等待响应权重新授予" % request.source_player_id])
## 清理请求槽位（重置为 _null_request）
## @internal
func _cleanup_request(player_id: int) -> void:
	if not _pending_requests.has(player_id):
		return
	var request: OperationRequest = _pending_requests[player_id]
	if request == _null_request:
		return
	_pending_requests[player_id] = _null_request
	_disconnect_request_signals(request)
	if request.state == OperationRequest.State.PROCESS:
		request.cancel()
## 断开请求信号连接
## @signal_listener
func _disconnect_request_signals(request: OperationRequest) -> void:
	request.cancelled.disconnect(_on_request_cancelled)
	request.completed.disconnect(_on_request_completed)
## 启用玩家响应权
## @internal
func _enable_player_response(player_id: int) -> void:
	if not _pending_requests.has(player_id):
		_pending_requests[player_id] = _null_request
		return
	var current = _pending_requests[player_id]
	if current != _null_request:
		_cleanup_request(player_id)
## 禁用玩家响应权
## @internal
func _disable_player_response(player_id: int) -> void:
	if not _pending_requests.has(player_id):
		return
	var request = _pending_requests[player_id]
	if request != _null_request:
		_cleanup_request(player_id)
	_pending_requests.erase(player_id)
## 获取当前可响应的玩家 ID 列表（公开只读访问器，供快照等服务端读取）
## @pure
func get_responsive_player_ids() -> PackedInt32Array:
	return _get_responsive_player_ids()

## 获取当前可响应的玩家 ID 列表
## @pure
func _get_responsive_player_ids() -> PackedInt32Array:
	var ids: PackedInt32Array = []
	for player_id in _pending_requests:
		if _pending_requests[player_id] == _null_request:
			ids.append(player_id)
	return ids


## 死亡玩家判定（由 OperationTrigger 绑定玩家管理器查询；未绑定时视为无死亡玩家）
## @pure
func _is_dead_player(player_id: int) -> bool:
	if not is_player_dead.is_valid():
		return false
	return bool(is_player_dead.call(player_id))
## 校验会话包：对局标识、控制纪元与客户端序号；错误码为空串表示通过
## @delegates(session_gateway.validate_packet)
func _validate_session_packet(request: OperationRequest) -> StringName:
	var sender_key: int = _resolve_sender_key(request)
	if sender_key == 0:
		return SessionGatewayScript.ERROR_UNKNOWN_SENDER
	return session_gateway.validate_packet(sender_key, request.match_id, request.client_seq, request.control_epoch, request.source_player_id)
## 解析发送者稳定键：远端优先经 user_id 反查；NPC 用负玩家 id；回环/未知回落 peer id
## @pure
func _resolve_sender_key(request: OperationRequest) -> int:
	if request.source_peer_id < 0:
		return -request.source_player_id
	if request.source_peer_id <= 1:
		return 1
	if resolve_user_id.is_valid():
		var resolved_user_id: int = resolve_user_id.call(request.source_peer_id)
		if resolved_user_id > 0:
			return resolved_user_id
	return 0
