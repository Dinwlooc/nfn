## 传输层服务：序列化、收发与分发请求；不含节点生命周期，多人环境由宿主节点提供。
extends RefCounted
class_name Transport
#==consts==
## 会话网关脚本（预加载常量；无头模式不依赖全局类缓存）
const SessionGatewayScript: Script = preload("res://core/Class/Transport/Session/SessionGateway.gd")
#==signals==
## 本地化后的渲染请求（已反序列化，待渲染层消费） @emitter
signal render_request_received(request: RenderRequest)
## 本地化后的操作请求（已反序列化，待系统层消费） @emitter
signal operation_request_received(op: OperationRequest)
## 对等体变更通知（预留，当前无发射点）
signal peer_update(peer_id: int)
#==vars==
## 网络管理器实例，由宿主节点创建后注入
var network_manager: NetworkManager
## 宿主节点：提供 rpc_id 与 multiplayer
var _host: Node
## 会话网关：对局标识、客户端序号与控制纪元
var session_gateway: Variant = SessionGatewayScript.new()
## 本端客户端请求序号
var _local_render_client_seq: int = 0
## 本端操作请求序号（与渲染通道分开计数）
var _local_op_client_seq: int = 0
#==public methods==
## 绑定宿主节点与网络管理器，并订阅本地会话建立
func _init(host_node: Node, manager: NetworkManager) -> void:
	_host = host_node
	network_manager = manager
	if manager != null and not manager.session_established.is_connected(_on_session_established):
		manager.session_established.connect(_on_session_established)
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
	if network_manager != null:
		sender_user_id = network_manager.get_user_id_by_peer(sender_peer_id)
	var gate_error: StringName = session_gateway.validate_render_packet(sender_user_id, request.match_id, request.client_seq, request.control_epoch, request.target_area_player_id)
	if gate_error != &"":
		GlobalConsole._print(["Transport:丢弃渲染请求：", request.get_class_name(), "。原因：", String(gate_error)])
		return
	call_deferred(&"_emit_render_request_local", request)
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
	call_deferred(&"_emit_operation_request_local", op)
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
	call_deferred(&"_emit_operation_request_local", op)
## 启动本地服务器，port 为 0 时随机；启动失败时在控制台报错并返回 false @delegates(network_manager.create_server)
func start_server(port: int = 0) -> bool:
	if network_manager.create_server(port):
		return true
	GlobalConsole._print("Transport:Error:服务器启动失败，端口 %d 不可用" % port)
	return false
## 连接到指定 URL @delegates(network_manager.url_connect)
func connect_to(new_url: String) -> void:
	network_manager.url_connect(new_url)
## 关闭当前连接 @delegates(network_manager.close)
func close() -> void:
	network_manager.close()
#==private methods==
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
## 会话建立回调：本端会话清空序号，使新连接从 1 重新计数
## @signal_listener
func _on_session_established(_user_id: int, is_local: bool) -> void:
	if is_local:
		reset_local_seq()
## 在本进程内转发渲染请求，call_deferred 的落点 @emitter
func _emit_render_request_local(request: RenderRequest) -> void:
	render_request_received.emit(request)
## 在本进程内转发操作请求，call_deferred 的落点 @emitter
func _emit_operation_request_local(op: OperationRequest) -> void:
	operation_request_received.emit(op)
