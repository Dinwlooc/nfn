## 网络管理器，封装 WebSocket 连接生命周期、握手时序、会话身份与令牌重连映射。
extends RefCounted
class_name NetworkManager

#==consts==
## 握手请求超时（毫秒）
const HANDSHAKE_TIMEOUT_MS: int = 5000
## 无错误
const ERROR_NONE: StringName = &""
## 连接失败
const ERROR_CONNECT_FAILED: StringName = &"connect_failed"
## 握手超时
const ERROR_TIMEOUT: StringName = &"timeout"
## 协议版本不一致
const ERROR_VERSION_MISMATCH: StringName = &"version_mismatch"
## 握手被拒绝
const ERROR_REJECTED: StringName = &"rejected"
## 服务器断开
const ERROR_SERVER_DISCONNECTED: StringName = &"server_disconnected"
## 主动关闭
const ERROR_CLOSED: StringName = &"closed"
## 握手数据类脚本（预加载常量；无头模式不依赖全局类缓存）
const HandshakeDataScript: Script = preload("res://core/Class/Shared/RoomRules/HandshakeData.gd")
## 房间协议序列化路由脚本
const RoomProtocolSerializerScript: Script = preload("res://core/Class/Transport/Serializer/RoomProtocolSerializer.gd")
## 会话令牌工具脚本
const SessionTokenStoreScript: Script = preload("res://core/Class/Transport/NetworkManager/SessionTokenStore.gd")

#==enums==
## 连接状态
enum ConnectionState { DISCONNECTED, CONNECTING, HANDSHAKING, CONNECTED }

#==vars==
## 底层 WebSocket 对等体
var peer: WebSocketMultiplayerPeer = WebSocketMultiplayerPeer.new()
## 在线用户表（稳定 user_id → User 实例）
var users: Dictionary[int, User] = {}
## 服务器地址（ws://…）
var url: String = ""
## 当前连接状态
var connection_state: ConnectionState = ConnectionState.DISCONNECTED
## 绑定的 MultiplayerAPI
var multiplayer_api: MultiplayerAPI
## 握手 RPC 宿主节点
var handshake_host: Node
## 待上报/已签发的会话令牌（空串表示首次连接）
var session_token: String = ""
## 最近一次连接失败的错误码
var last_error_code: StringName = ERROR_NONE
## 握手截止时刻（Time.get_ticks_msec()）
var _handshake_deadline_ms: int = 0
## 会话令牌 → 稳定 user_id（服务端映射）
var tokens: Dictionary[String, int] = {}
## 稳定 user_id → User（离线保留身份，供令牌重连恢复）
var _known_users: Dictionary[int, User] = {}
## 当前对等体 id → 稳定 user_id（服务端身份反查）
var _peer_users: Dictionary[int, int] = {}
## 下一个分配的稳定 user_id（主机为 1，客户端从 2 起）
var _next_user_id: int = 2
## 客户端令牌配置文件路径（空串禁用落盘）
var token_store_path: String = SessionTokenStoreScript.DEFAULT_PATH

#==signals==
## 对等体已完成握手并绑定身份
## @emitter
signal peer_connected(peer_id: int)
## 对等体已断开
## @emitter
signal peer_disconnected(peer_id: int)
## 连接与握手均成功
## @emitter
signal connection_succeeded()
## 连接或握手失败，携带错误码
## @emitter
signal connection_failed(error_code: StringName)
## 已建立的连接已关闭或服务器断开
## @emitter
signal connection_closed()
## 会话建立（user_id 为稳定用户 id；is_local 表示本端会话）
## @emitter
signal session_established(user_id: int, is_local: bool)

#==public methods==
## 绑定握手 RPC 宿主节点
## @side_effect
func bind_host(host: Node) -> void:
	handshake_host = host
## 绑定 MultiplayerAPI，并接入其连接生命周期信号
## @side_effect
func set_multiplayer(multiplayer: MultiplayerAPI) -> void:
	multiplayer_api = multiplayer
	if not multiplayer.connected_to_server.is_connected(_on_multiplayer_connected_to_server):
		multiplayer.connected_to_server.connect(_on_multiplayer_connected_to_server)
	if not multiplayer.connection_failed.is_connected(_on_multiplayer_connection_failed):
		multiplayer.connection_failed.connect(_on_multiplayer_connection_failed)
	if not multiplayer.server_disconnected.is_connected(_on_multiplayer_server_disconnected):
		multiplayer.server_disconnected.connect(_on_multiplayer_server_disconnected)
	if not multiplayer.peer_connected.is_connected(_on_multiplayer_peer_connected):
		multiplayer.peer_connected.connect(_on_multiplayer_peer_connected)
	if not multiplayer.peer_disconnected.is_connected(_on_multiplayer_peer_disconnected):
		multiplayer.peer_disconnected.connect(_on_multiplayer_peer_disconnected)
## 构造：打印初始化完成
func _init() -> void:
	GlobalConsole._print("NetworkManager: 网络管理器初始化完成")
## 轮询网络事件：驱动连接状态迁移与握手超时
## @side_effect
func poll() -> void:
	if connection_state == ConnectionState.DISCONNECTED or peer == null:
		return
	if connection_state == ConnectionState.CONNECTING:
		var status: int = peer.get_connection_status()
		if status == MultiplayerPeer.CONNECTION_CONNECTED:
			_start_handshake()
		elif status == MultiplayerPeer.CONNECTION_DISCONNECTED:
			_fail_connection(ERROR_CONNECT_FAILED)
			return
	elif connection_state == ConnectionState.HANDSHAKING:
		if Time.get_ticks_msec() >= _handshake_deadline_ms:
			_fail_connection(ERROR_TIMEOUT)
			return
		if peer.get_connection_status() == MultiplayerPeer.CONNECTION_DISCONNECTED:
			_fail_connection(ERROR_CONNECT_FAILED)
			return
	peer.poll()
## 获取当前对等体 ID（若未连接返回 -1）
## @pure
func get_current_id() -> int:
	if peer and peer.get_connection_status() != MultiplayerPeer.CONNECTION_DISCONNECTED:
		return peer.get_unique_id()
	return -1
## 启动服务器；port 为 0 时随机分配；主机稳定 user_id 为 1
## @side_effect
func create_server(port: int = 0) -> bool:
	if connection_state != ConnectionState.DISCONNECTED:
		close()
	var listen_port: int = port if port > 0 else randi_range(1024, 65535)
	var server_peer: WebSocketMultiplayerPeer = WebSocketMultiplayerPeer.new()
	if server_peer.create_server(listen_port) != OK:
		server_peer.close()
		return false
	peer = server_peer
	if multiplayer_api != null:
		multiplayer_api.multiplayer_peer = peer
	_clear_session()
	url = "ws://localhost:" + str(listen_port)
	connection_state = ConnectionState.CONNECTED
	last_error_code = ERROR_NONE
	var host_user: User = User.new()
	host_user.id = 1
	host_user.name = "Player1"
	host_user.peer_id = 1
	host_user.is_online = true
	users[1] = host_user
	_known_users[1] = host_user
	_peer_users[1] = 1
	GlobalConsole._print(["NetworkManager: 服务器成功启动:ws://localhost:", listen_port])
	peer_connected.emit(1)
	session_established.emit(1, true)
	connection_succeeded.emit()
	return true
## 客户端连接：立即把 peer 挂到 MultiplayerAPI，进入 CONNECTING；空令牌时先读盘
## @side_effect
func url_connect(new_url: String) -> bool:
	if connection_state != ConnectionState.DISCONNECTED:
		close()
	last_error_code = ERROR_NONE
	load_session_token()
	GlobalConsole._print(["NetworkManager: 尝试连接到: ", new_url])
	var client_peer: WebSocketMultiplayerPeer = WebSocketMultiplayerPeer.new()
	if client_peer.create_client(new_url) != OK:
		client_peer.close()
		return false
	peer = client_peer
	if multiplayer_api != null:
		multiplayer_api.multiplayer_peer = peer
	url = new_url
	connection_state = ConnectionState.CONNECTING
	return true
## 关闭当前连接并清理全部会话状态
## @side_effect
func close() -> void:
	var was_active: bool = connection_state != ConnectionState.DISCONNECTED
	connection_state = ConnectionState.DISCONNECTED
	_handshake_deadline_ms = 0
	_clear_session()
	_reset_peer()
	GlobalConsole._print("NetworkManager: 网络连接已关闭")
	if was_active:
		connection_closed.emit()
## 获取当前已连接用户数量
## @pure
func get_user_count() -> int:
	return users.size()
## 获取底层 WebSocket 对等体实例
## @pure
func get_peer() -> WebSocketMultiplayerPeer:
	return peer
## 服务端处理握手请求：仅服务器受理，调用会话身份处理并回发应答
## @side_effect
func handle_handshake_request(data: PackedByteArray, sender_peer_id: int) -> void:
	if multiplayer_api != null and not multiplayer_api.is_server():
		return
	if connection_state == ConnectionState.DISCONNECTED:
		return
	var ack: Variant = process_handshake_request(data, sender_peer_id)
	if ack == null:
		return
	if handshake_host == null:
		return
	var ack_data: PackedByteArray = RoomProtocolSerializerScript.serialize(ack)
	handshake_host.rpc_id(sender_peer_id, &"receive_handshake_ack", ack_data)
## 服务端会话身份处理：格式判定后签发/复用令牌与稳定 user_id，并绑定当前 peer
## @side_effect
func process_handshake_request(data: PackedByteArray, sender_peer_id: int) -> Variant:
	var request_trans: TransPack = RoomProtocolSerializerScript.deserialize(data)
	var request: Variant = request_trans
	if request == null:
		return null
	var ack: Variant = build_handshake_ack(request, sender_peer_id)
	if not ack.accepted:
		return ack
	var token: String = request.session_token
	var user_id: int = 0
	var is_known_token: bool = not token.is_empty() and tokens.has(token)
	if is_known_token:
		user_id = tokens[token]
		if not _known_users.has(user_id):
			var restored: User = User.new()
			restored.id = user_id
			restored.name = "Player%d" % user_id
			_known_users[user_id] = restored
	if not is_known_token:
		token = SessionTokenStoreScript.generate_token()
		user_id = _next_user_id
		_next_user_id += 1
		var created: User = User.new()
		created.id = user_id
		created.name = "Player%d" % user_id
		_known_users[user_id] = created
		tokens[token] = user_id
	ack.session_token = token
	ack.user_id = user_id
	ack.user_name = _known_users[user_id].name
	_bind_peer(sender_peer_id, user_id)
	session_established.emit(user_id, false)
	return ack
## 客户端处理握手应答：仅在 HANDSHAKING 态受理；成功后落盘令牌并建立本端会话
## @side_effect
func handle_handshake_ack(data: PackedByteArray) -> void:
	if connection_state != ConnectionState.HANDSHAKING:
		return
	var ack_trans: TransPack = RoomProtocolSerializerScript.deserialize(data)
	var ack: Variant = ack_trans
	if ack == null:
		_fail_connection(ERROR_REJECTED)
		return
	if not ack.accepted:
		var code: StringName = ack.error_code if ack.error_code != ERROR_NONE else ERROR_REJECTED
		_fail_connection(code)
		return
	_handshake_deadline_ms = 0
	session_token = ack.session_token
	var user: User = User.new()
	user.id = ack.user_id
	user.name = ack.user_name
	var own_peer: int = 0
	if peer != null and peer.get_connection_status() != MultiplayerPeer.CONNECTION_DISCONNECTED:
		own_peer = peer.get_unique_id()
	user.peer_id = own_peer
	user.is_online = true
	users[ack.user_id] = user
	_known_users[ack.user_id] = user
	# 服务器主机固定为 peer 1 / user 1，供渲染请求来源反查稳定 user_id
	_peer_users[1] = 1
	if own_peer > 0:
		_peer_users[own_peer] = ack.user_id
	connection_state = ConnectionState.CONNECTED
	if not token_store_path.is_empty() and not session_token.is_empty():
		SessionTokenStoreScript.save_token(session_token, token_store_path)
	GlobalConsole._print("NetworkManager: 握手成功")
	session_established.emit(ack.user_id, true)
	connection_succeeded.emit()
## 构造服务端握手应答：仅做协议版本与会话令牌格式校验（身份字段由 process_handshake_request 覆盖）
## @pure
func build_handshake_ack(request: Variant, sender_peer_id: int) -> Variant:
	var ack: Variant = HandshakeDataScript.new()
	ack.session_token = request.session_token
	if request.protocol_version != HandshakeDataScript.CURRENT_PROTOCOL_VERSION:
		ack.accepted = false
		ack.error_code = ERROR_VERSION_MISMATCH
		return ack
	if not is_valid_session_token(request.session_token):
		ack.accepted = false
		ack.error_code = ERROR_REJECTED
		return ack
	ack.accepted = true
	ack.error_code = ERROR_NONE
	ack.user_id = sender_peer_id
	ack.user_name = "Player%d" % sender_peer_id
	return ack
## 令牌格式校验：空串或 UTF-8 字节数不超过上限
## @pure
static func is_valid_session_token(token: String) -> bool:
	if token.is_empty():
		return true
	return token.to_utf8_buffer().size() <= HandshakeDataScript.MAX_SESSION_TOKEN_BYTES
## 读取已保存令牌（仅在内存令牌为空时读盘）
## @side_effect
func load_session_token() -> String:
	if session_token.is_empty() and not token_store_path.is_empty():
		session_token = SessionTokenStoreScript.load_token(token_store_path)
	return session_token
## 按令牌取稳定 user_id（未命中返回 0）
## @pure
func get_user_id_by_token(token: String) -> int:
	return tokens.get(token, 0)
## 按对等体 id 反查稳定 user_id（本机回环 0/1 归主机 1；未知返回 0）
## @pure
func get_user_id_by_peer(peer_id: int) -> int:
	if _peer_users.has(peer_id):
		return _peer_users[peer_id]
	if peer_id <= 1 and users.has(1):
		return 1
	return 0
## 按稳定 user_id 取当前对等体 id（未连接返回 -1）
## @pure
func get_peer_id_by_user(user_id: int) -> int:
	if users.has(user_id):
		return users[user_id].peer_id
	if _known_users.has(user_id):
		return _known_users[user_id].peer_id
	return -1
## 更新用户显示名（同步在线表与已知用户表，供昵称权威同步回写）
## @side_effect
func set_user_name(user_id: int, user_name: String) -> void:
	if users.has(user_id):
		users[user_id].name = user_name
	if _known_users.has(user_id):
		_known_users[user_id].name = user_name

#==private methods==
## 清空全部会话身份与在线表，重置 user_id 分配器
## @side_effect
func _clear_session() -> void:
	users.clear()
	_known_users.clear()
	_peer_users.clear()
	tokens.clear()
	_next_user_id = 2
## 进入握手态并发送握手请求（仅 CONNECTING 态触发一次）
## @side_effect
func _start_handshake() -> void:
	if connection_state != ConnectionState.CONNECTING:
		return
	connection_state = ConnectionState.HANDSHAKING
	_handshake_deadline_ms = Time.get_ticks_msec() + HANDSHAKE_TIMEOUT_MS
	last_error_code = ERROR_NONE
	if handshake_host == null:
		_fail_connection(ERROR_CONNECT_FAILED)
		return
	var request: Variant = HandshakeDataScript.new()
	request.protocol_version = HandshakeDataScript.CURRENT_PROTOCOL_VERSION
	request.session_token = session_token
	var data: PackedByteArray = RoomProtocolSerializerScript.serialize(request)
	handshake_host.rpc_id(1, &"receive_handshake_request", data)
## 统一失败出口：清空状态与会话表后广播错误码
## @side_effect
func _fail_connection(code: StringName) -> void:
	if connection_state == ConnectionState.DISCONNECTED:
		return
	connection_state = ConnectionState.DISCONNECTED
	last_error_code = code
	_handshake_deadline_ms = 0
	_clear_session()
	_reset_peer()
	GlobalConsole._print("NetworkManager: 连接失败 (%s)" % String(code))
	connection_failed.emit(code)
## 关闭并替换底层对等体，解除 MultiplayerAPI 绑定
## @side_effect
func _reset_peer() -> void:
	if peer != null:
		peer.close()
	if multiplayer_api != null:
		multiplayer_api.multiplayer_peer = null
	peer = WebSocketMultiplayerPeer.new()
## 绑定 peer 与稳定 user_id：同 token 并发时后到取代旧 peer 并断开旧连接
## @side_effect
func _bind_peer(peer_id: int, user_id: int) -> void:
	var known: User = _known_users[user_id]
	var previous_peer: int = known.peer_id
	if previous_peer == peer_id and users.has(user_id):
		_peer_users[peer_id] = user_id
		return
	if previous_peer > 0 and previous_peer != peer_id:
		if _peer_users.get(previous_peer) == user_id:
			_peer_users.erase(previous_peer)
		if users.has(user_id):
			users.erase(user_id)
		if peer != null and peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED:
			peer.disconnect_peer(previous_peer, true)
		peer_disconnected.emit(previous_peer)
	known.peer_id = peer_id
	known.is_online = true
	_peer_users[peer_id] = user_id
	users[user_id] = known
	if previous_peer != peer_id:
		peer_connected.emit(peer_id)
## MultiplayerAPI 已连上服务器：进入握手
## @side_effect
func _on_multiplayer_connected_to_server() -> void:
	if connection_state == ConnectionState.CONNECTING:
		_start_handshake()
## 连接失败回调
## @side_effect
func _on_multiplayer_connection_failed() -> void:
	if connection_state == ConnectionState.CONNECTING or connection_state == ConnectionState.HANDSHAKING:
		_fail_connection(ERROR_CONNECT_FAILED)
## 服务器断开回调：已连接走关闭通知，未完成握手走失败通知
## @side_effect
func _on_multiplayer_server_disconnected() -> void:
	if connection_state == ConnectionState.CONNECTED:
		connection_state = ConnectionState.DISCONNECTED
		_handshake_deadline_ms = 0
		_clear_session()
		_reset_peer()
		GlobalConsole._print("NetworkManager: 服务器断开连接")
		connection_closed.emit()
		return
	if connection_state == ConnectionState.CONNECTING or connection_state == ConnectionState.HANDSHAKING:
		_fail_connection(ERROR_SERVER_DISCONNECTED)
## 新对等体连接：只记录，不登记用户，等待握手
## @side_effect
func _on_multiplayer_peer_connected(peer_id: int) -> void:
	GlobalConsole._print(["NetworkManager: 对等体已连接，等待握手，ID: ", peer_id])
## 对等体断开：移除在线与 peer 映射并广播；身份记录留待令牌重连
## @side_effect
func _on_multiplayer_peer_disconnected(peer_id: int) -> void:
	var user_id: int = _peer_users.get(peer_id, 0)
	if user_id == 0:
		return
	_peer_users.erase(peer_id)
	var user: User = users.get(user_id)
	if user != null:
		user.peer_id = -1
		user.is_online = false
		users.erase(user_id)
		_known_users[user_id] = user
	GlobalConsole._print(["NetworkManager: 对等体断开连接，ID: ", peer_id])
	peer_disconnected.emit(peer_id)
