## 传输层服务：序列化、收发与分发请求；持有网络管理器、用户管理器与安全管理器，并提供独立的 UserPack 通道；不含节点生命周期，多人环境由宿主节点提供。
extends RefCounted
class_name Transport
#==consts==
## 会话网关脚本（预加载常量；无头模式不依赖全局类缓存）
const SessionGatewayScript: Script = preload("res://core/Class/Transport/Session/SessionGateway.gd")
## 房间协议序列化路由脚本（UserPack 编解码入口）
const RoomProtocolSerializerScript: Script = preload("res://core/Class/Transport/Serializer/RoomProtocolSerializer.gd")
#==signals==
## 本地化后的渲染请求（已反序列化，待渲染层消费） @emitter
signal render_request_received(request: RenderRequest)
## 本地化后的操作请求（已反序列化，待系统层消费） @emitter
signal operation_request_received(op: OperationRequest)
## 收到的用户级属性包（独立传输层通道，已写入用户管理器） @emitter
signal user_pack_received(pack: TransPack)
## 对等体变更通知（预留，当前无发射点）
signal peer_update(peer_id: int)
#==vars==
## 网络管理器实例（只面向 peer id）
var network_manager: NetworkManager
## 用户管理器实例（用户数据与 UserPack 权威存储）
var user_manager: UserManager
## 安全管理器实例（握手、重连映射与非法防御）
var security_manager: SecurityManager
## 宿主节点：提供 rpc_id 与 multiplayer
var _host: Node
## 会话网关：对局标识、客户端序号与控制纪元
var session_gateway: Variant = SessionGatewayScript.new()
## 本端客户端请求序号
var _local_render_client_seq: int = 0
## 本端操作请求序号（与渲染通道分开计数）
var _local_op_client_seq: int = 0
## 待冲刷的本地 emit 动作队列（默认由延迟调度自动冲刷，夹具可同步冲刷）
var _pending_local_emits: Array[Callable] = []
## 是否已安排延迟冲刷
var _local_emit_scheduled: bool = false
#==public methods==
## 绑定宿主节点与三管理器，并订阅连接终止事件统一清理会话状态
func _init(host_node: Node, manager: NetworkManager, users: UserManager = null, security: SecurityManager = null) -> void:
	_host = host_node
	network_manager = manager
	user_manager = users if users != null else UserManager.new()
	security_manager = security if security != null else SecurityManager.new(manager, user_manager)
	if manager != null:
		if not manager.connection_failed.is_connected(_on_connection_terminated):
			manager.connection_failed.connect(_on_connection_terminated)
		if not manager.connection_closed.is_connected(_on_connection_terminated):
			manager.connection_closed.connect(_on_connection_terminated)
## 重置本端请求序号
## @side_effect
func reset_local_seq() -> void:
	_local_render_client_seq = 0
	_local_op_client_seq = 0
## 应用远端对局开始：同步对局标识并重置本端序号（客户端会话下发入口）
## @side_effect
func apply_remote_match_start(match_id: int) -> void:
	session_gateway.set_current_match_id(match_id)
	reset_local_seq()
## 发送渲染请求；负 peer 通道已禁用并直接丢弃，0 广播，正 peer 单播给属主 @side_effect
func send_render_request(peer_id: int, request: RenderRequest) -> void:
	if peer_id < 0:
		return
	request.match_id = session_gateway.get_current_match_id()
	request.client_seq = _next_render_client_seq()
	request.render_seq = session_gateway.next_render_seq()
	request.control_epoch = session_gateway.get_control_epoch(request.target_area_player_id)
	var data: PackedByteArray = RenderRequestSerializer.serialize(request)
	if peer_id == MultiplayerPeer.TARGET_PEER_BROADCAST:
		_host.rpc_id(0, &"receive_render_request", data)
		return
	_host.rpc_id(peer_id, &"receive_render_request", data)
## 处理收到的渲染请求：反序列化后交由渲染层消费。
func handle_render_request(serialized_request: PackedByteArray, sender_peer_id: int = 0) -> void:
	var request: RenderRequest = RenderRequestSerializer.deserialize(serialized_request)
	if not request:
		push_error("Failed to deserialize render request")
		return
	var sender_user_id: int = 0
	if security_manager != null:
		sender_user_id = security_manager.get_user_id_by_peer(sender_peer_id)
	var gate_error: StringName = session_gateway.validate_render_packet(sender_user_id, request.match_id, request.client_seq, request.control_epoch, request.target_area_player_id)
	if gate_error != &"":
		GlobalConsole._print(["Transport:丢弃渲染请求：", request.get_class_name(), "。原因：", String(gate_error)])
		return
	_schedule_local_emit(_emit_render_request_local.bind(request))
## 发送用户级属性包：只允许服务器下发；peer_id 为 0 广播，正 peer 定向投递；本端同步写入用户管理器并广播变化
## @side_effect
func send_user_pack(peer_id: int, pack: Variant) -> void:
	if pack == null or peer_id < 0:
		return
	if network_manager == null or not network_manager.is_server():
		return
	if user_manager != null:
		user_manager.apply_user_pack(pack)
		user_pack_received.emit(pack)
	if _host == null:
		return
	var data: PackedByteArray = RoomProtocolSerializerScript.serialize(pack)
	if peer_id == 0:
		_host.rpc_id(0, &"receive_user_pack", data)
		return
	_host.rpc_id(peer_id, &"receive_user_pack", data)
## 处理收到的用户级属性包：反序列化后写入用户管理器并派发变化信号
## @side_effect
func handle_user_pack(data: PackedByteArray) -> void:
	var pack_trans: TransPack = RoomProtocolSerializerScript.deserialize(data)
	var pack: Variant = pack_trans
	if pack == null or pack.get_class_name() != &"UserPack":
		return
	if user_manager != null:
		user_manager.apply_user_pack(pack)
	user_pack_received.emit(pack)
## 取指定用户的 UserPack 快照（唯一权威存储为用户管理器）
## @pure
func get_user_pack(user_id: int) -> Variant:
	if user_manager == null:
		return null
	return user_manager.get_user_pack(user_id)
## 取指定用户昵称（未命中返回空串）
## @pure
func get_user_name(user_id: int) -> String:
	if user_manager == null:
		return ""
	return user_manager.get_user_name(user_id)
## 取指定用户在线快照
## @pure
func is_user_online(user_id: int) -> bool:
	if user_manager == null:
		return false
	return user_manager.is_user_online(user_id)
## 提交本机 NPC 操作请求：强制 NPC 通道，按当前对局/序号/纪元盖章后延迟本地分发
## @side_effect
func submit_local_operation_request(op: OperationRequest) -> void:
	if op == null:
		return
	if op.source_peer_id >= 0:
		return
	op.use_npc_peer_id()
	op.match_id = session_gateway.get_current_match_id()
	op.client_seq = _next_op_client_seq()
	op.control_epoch = session_gateway.get_control_epoch(op.source_player_id)
	_schedule_local_emit(_emit_operation_request_local.bind(op))
## 上传操作请求：盖章对局标识/客户端序号/控制纪元后发送给服务器（本机为服务器时自动本地调用）
## @side_effect
func upload_operation_request(op: OperationRequest) -> void:
	op.match_id = session_gateway.get_current_match_id()
	op.client_seq = _next_op_client_seq()
	op.control_epoch = session_gateway.get_control_epoch(op.source_player_id)
	var data: PackedByteArray = OperationRequestSerializer.serialize(op)
	_host.rpc_id(1, &"receive_operation_request", data)
## 反序列化远端操作请求，记录来源 peer_id 后延迟转发 @delegates(_emit_operation_request_local)
func handle_operation_request(data: PackedByteArray) -> void:
	var op: OperationRequest = OperationRequestSerializer.deserialize(data)
	if not op:
		push_error("Failed to deserialize operation request")
		return
	op.source_peer_id = _host.multiplayer.get_remote_sender_id()
	_schedule_local_emit(_emit_operation_request_local.bind(op))
## 启动本地服务器：先清空会话态，建服后由安全管理器完成身份初始化；启动失败时在控制台报错并返回 false
## @side_effect
func start_server(port: int = 0) -> bool:
	_reset_layer_managers()
	if network_manager.create_server(port):
		security_manager.on_server_started()
		return true
	GlobalConsole._print("Transport:Error:服务器启动失败，端口 %d 不可用" % port)
	return false
## 连接到指定 URL：先做安全端点校验与令牌读取，再交给网络管理器连接
## @side_effect
func connect_to(new_url: String) -> bool:
	if network_manager.connection_state != NetworkManager.ConnectionState.DISCONNECTED:
		network_manager.close()
	_reset_layer_managers()
	var endpoint_error: StringName = security_manager.verify_server_endpoint(new_url)
	if endpoint_error != &"":
		GlobalConsole._print(["Transport:拒绝连接：", new_url, "。原因：", String(endpoint_error)])
		network_manager.report_connection_failure(endpoint_error)
		return false
	security_manager.prepare_client_handshake()
	return network_manager.url_connect(new_url)
## 关闭当前连接并清空安全管理器与用户管理器会话态
## @side_effect
func close() -> void:
	network_manager.close()
	_reset_layer_managers()
#==private methods==
## 会话终止（失败或关闭）后清空两管理器，避免残留身份与令牌
## @side_effect
func _reset_layer_managers() -> void:
	if security_manager != null:
		security_manager.reset_security_state()
	if user_manager != null:
		user_manager.clear()
## 连接失败或关闭信号回调：统一清理会话态
## @signal_listener
func _on_connection_terminated(_error_code: StringName = &"") -> void:
	_reset_layer_managers()
## 递增并返回本端渲染请求客户端序号
## @side_effect
func _next_render_client_seq() -> int:
	_local_render_client_seq += 1
	return _local_render_client_seq
## 递增并返回本端操作请求客户端序号
## @side_effect
func _next_op_client_seq() -> int:
	_local_op_client_seq += 1
	return _local_op_client_seq
## 立即冲刷待处理的本地 emit 队列（FIFO、冲刷内新入队继续处理；默认延迟路径保留）
## @side_effect
func flush_deferred_emits() -> void:
	_local_emit_scheduled = false
	while not _pending_local_emits.is_empty():
		var action: Callable = _pending_local_emits.pop_front()
		action.call()
## 登记本地 emit 并保证只安排一次延迟冲刷
## @internal
func _schedule_local_emit(action: Callable) -> void:
	_pending_local_emits.append(action)
	if not _local_emit_scheduled:
		_local_emit_scheduled = true
		flush_deferred_emits.call_deferred()
## 本进程内转发渲染请求，call_deferred 的落点 @emitter
func _emit_render_request_local(request: RenderRequest) -> void:
	render_request_received.emit(request)
## 本进程内转发操作请求，call_deferred 的落点 @emitter
func _emit_operation_request_local(op: OperationRequest) -> void:
	operation_request_received.emit(op)
