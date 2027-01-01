## 传输层单例节点：管理网络生命周期（建管理器、轮询、控制台接线），传输语义委托给 Transport 服务与三管理器。
extends Node
#==consts==
## 网络轮询间隔（帧）
const POLL_FRAME_INTERVAL: int = 6
#==vars==
## 网络管理器实例（只面向 peer id），实例化时创建
var network_manager: NetworkManager
## 用户管理器实例（用户数据与 UserPack 权威存储），实例化时创建
var user_manager: UserManager
## 安全管理器实例（握手、重连映射与非法防御），实例化时创建
var security_manager: SecurityManager
## 传输服务，实例化时创建；对外类型为 Transport
var transport: Transport
## 房间会话 RPC 入口（由 RoomShell/SessionLayer 注册）
var room_endpoint: Node = null
#==public methods==
## 实例化时就建好三管理器与服务，场景在 _ready 前读到的不是空引用
func _init() -> void:
	network_manager = NetworkManager.new()
	user_manager = UserManager.new()
	security_manager = SecurityManager.new(network_manager, user_manager)
	transport = Transport.new(self, network_manager, user_manager, security_manager)
## 接线多人环境、握手宿主与控制台命令
func _ready() -> void:
	security_manager.bind_host(self)
	network_manager.set_multiplayer(multiplayer)
	GlobalConsole.c_connect_to.connect(_on_c_connect_to)
	GlobalConsole.c_close.connect(_on_c_close)
## 按 POLL_FRAME_INTERVAL 节流轮询网络与握手超时 @delegates(network_manager.poll)
func _process(_delta: float) -> void:
	if not network_manager:
		return
	if Engine.get_process_frames() % POLL_FRAME_INTERVAL != 0:
		return
	network_manager.poll()
	security_manager.poll()
## 发送渲染请求，转发到传输服务 @delegates(transport.send_render_request)
func send_render_request(peer_id: int, request: RenderRequest) -> void:
	transport.send_render_request(peer_id, request)
## 上传操作请求，转发到传输服务 @delegates(transport.upload_operation_request)
func upload_operation_request(op: OperationRequest) -> void:
	transport.upload_operation_request(op)
## 启动本地服务器，转发到传输服务并返回建服成败 @delegates(transport.start_server)
func start_server(port: int = 0) -> bool:
	return transport.start_server(port)
## RPC 入口：远端渲染请求交给传输服务分发（附发送者 id，供会话网关校验） @delegates(transport.handle_render_request)
@rpc("authority", "call_local", "reliable")
func receive_render_request(serialized_request: PackedByteArray) -> void:
	var sender_peer_id: int = _remote_sender_peer_id()
	if not _guard_authority_peer(sender_peer_id, &"render_request"):
		return
	transport.handle_render_request(serialized_request, sender_peer_id)
## RPC 入口：远端操作请求交给传输服务分发 @delegates(transport.handle_operation_request)
@rpc("any_peer", "call_local", "reliable")
func receive_operation_request(data: PackedByteArray) -> void:
	var sender_peer_id: int = _remote_sender_peer_id()
	if not _guard_peer(sender_peer_id, &"operation_request"):
		return
	transport.handle_operation_request(data)
## RPC 入口：远端握手请求交给安全管理器处理（本机回环发送者按 peer 1 处理）
@rpc("any_peer", "call_local", "reliable")
func receive_handshake_request(data: PackedByteArray) -> void:
	var sender_peer_id: int = multiplayer.get_remote_sender_id()
	if sender_peer_id == 0:
		sender_peer_id = 1
	security_manager.handle_handshake_request(data, sender_peer_id)
## RPC 入口：服务器握手应答交给安全管理器处理
@rpc("authority", "call_local", "reliable")
func receive_handshake_ack(data: PackedByteArray) -> void:
	security_manager.handle_handshake_ack(data)
## RPC 入口：客户端房间操作请求交给房间会话层（仅服务器处理；未认证 peer 拒绝）
@rpc("any_peer", "call_remote", "reliable")
func receive_room_request(data: PackedByteArray) -> void:
	var sender_peer_id: int = multiplayer.get_remote_sender_id()
	if sender_peer_id == 0:
		sender_peer_id = 1
	if not _guard_peer(sender_peer_id, &"room_request"):
		return
	if room_endpoint != null and room_endpoint.has_method(&"handle_remote_room_request"):
		room_endpoint.handle_remote_room_request(data, sender_peer_id)
## RPC 入口：服务器广播房间态（未认证来源拒绝）
@rpc("authority", "call_remote", "reliable")
func receive_room_state(data: PackedByteArray) -> void:
	if not _guard_authority_peer(_remote_sender_peer_id(), &"room_state"):
		return
	if room_endpoint != null and room_endpoint.has_method(&"handle_room_state"):
		room_endpoint.handle_room_state(data)
## RPC 入口：服务器定向通知（错误/踢出；未认证来源拒绝）
@rpc("authority", "call_remote", "reliable")
func receive_room_notice(data: PackedByteArray) -> void:
	if not _guard_authority_peer(_remote_sender_peer_id(), &"room_notice"):
		return
	if room_endpoint != null and room_endpoint.has_method(&"handle_room_notice"):
		room_endpoint.handle_room_notice(data)
## RPC 入口：服务器单播牌库文本临时补发（未认证来源拒绝）
@rpc("authority", "call_remote", "reliable")
func receive_deck_text(data: PackedByteArray) -> void:
	if not _guard_authority_peer(_remote_sender_peer_id(), &"deck_text"):
		return
	if room_endpoint != null and room_endpoint.has_method(&"handle_deck_text"):
		room_endpoint.handle_deck_text(data)
## RPC 入口：服务器下发用户级属性包（昵称/在线态），走独立 UserPack 通道并由用户管理器承载
@rpc("authority", "call_remote", "reliable")
func receive_user_pack(data: PackedByteArray) -> void:
	if not _guard_authority_peer(_remote_sender_peer_id(), &"user_pack"):
		return
	transport.handle_user_pack(data)
## RPC 入口：服务器广播终局结果（获胜阵营/玩家与平局标记；未认证来源拒绝）
@rpc("authority", "call_remote", "reliable")
func receive_match_result(data: PackedByteArray) -> void:
	if not _guard_authority_peer(_remote_sender_peer_id(), &"match_result"):
		return
	if room_endpoint != null and room_endpoint.has_method(&"handle_match_result"):
		room_endpoint.handle_match_result(data)
## RPC 入口：服务器广播正式开局数据（未认证来源拒绝）
@rpc("authority", "call_remote", "reliable")
func receive_match_start(data: PackedByteArray) -> void:
	if not _guard_authority_peer(_remote_sender_peer_id(), &"match_start"):
		return
	if room_endpoint != null and room_endpoint.has_method(&"handle_match_start"):
		room_endpoint.handle_match_start(data)
## RPC 入口：服务器广播提前结束对局（携带被结束的 match_id；未认证来源拒绝）
@rpc("authority", "call_remote", "reliable")
func receive_match_end(ended_match_id: int) -> void:
	if not _guard_authority_peer(_remote_sender_peer_id(), &"match_end"):
		return
	if room_endpoint != null and room_endpoint.has_method(&"handle_match_end"):
		room_endpoint.handle_match_end(ended_match_id)
#==private methods==
## 取本机接收上下文中的远端发送者 peer id（本机回环为 0）
## @pure
func _remote_sender_peer_id() -> int:
	return multiplayer.get_remote_sender_id()
## 入口统一非法防御：未认证或来源不一致的对等体拒绝并记录错误码
## @side_effect
func _guard_peer(sender_peer_id: int, channel: StringName) -> bool:
	var error_code: StringName = security_manager.guard_channel(sender_peer_id, channel)
	if error_code == &"":
		return true
	GlobalConsole._print(["Transport:拒绝", channel, "，原因：", String(error_code), "，peer:", sender_peer_id])
	return false
## 入口统一非法防御（服务器权威通道）：拒绝非服务器来源并记录错误码
## @side_effect
func _guard_authority_peer(sender_peer_id: int, channel: StringName) -> bool:
	var error_code: StringName = security_manager.guard_authority_channel(sender_peer_id, channel)
	if error_code == &"":
		return true
	GlobalConsole._print(["Transport:拒绝", channel, "，原因：", String(error_code), "，peer:", sender_peer_id])
	return false
## 控制台命令：连接到指定 URL @delegates(transport.connect_to)
func _on_c_connect_to(new_url: String) -> void:
	transport.connect_to(new_url)
## 控制台命令：关闭连接 @delegates(transport.close)
func _on_c_close() -> void:
	transport.close()
