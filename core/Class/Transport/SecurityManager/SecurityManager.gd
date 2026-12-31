## 安全管理器：负责安全握手、断线重连身份恢复、非法防御、p2p 方评估与服务器域名校验入口；
## 是 peer 与 user 映射的唯一权威，并据绑定表向用户管理器通知在线快照。
extends RefCounted
class_name SecurityManager

#==consts==
## 握手请求超时（毫秒）
const HANDSHAKE_TIMEOUT_MS: int = 5000
## 无错误
const ERROR_NONE: StringName = &""
## 握手超时
const ERROR_TIMEOUT: StringName = &"timeout"
## 协议版本不一致
const ERROR_VERSION_MISMATCH: StringName = &"version_mismatch"
## 握手被拒绝
const ERROR_REJECTED: StringName = &"rejected"
## 未认证对等体
const ERROR_UNAUTHENTICATED: StringName = &"unauthenticated_peer"
## 来源身份与认证身份不一致
const ERROR_SOURCE_MISMATCH: StringName = &"sender_identity_mismatch"
## 安全策略拒绝（服务器端点/域名/证书固定）
const ERROR_INSECURE_ENDPOINT: StringName = &"insecure_endpoint"
## 握手数据类脚本（预加载常量；无头模式不依赖全局类缓存）
const HandshakeDataScript: Script = preload("res://core/Class/Shared/RoomRules/HandshakeData.gd")
## 房间协议序列化路由脚本
const RoomProtocolSerializerScript: Script = preload("res://core/Class/Transport/Serializer/RoomProtocolSerializer.gd")
## 会话令牌工具脚本
const SessionTokenStoreScript: Script = preload("res://core/Class/Transport/NetworkManager/SessionTokenStore.gd")
## 本地开发服务器允许的主机名（非 wss 仅允许这些主机）
const LOCAL_DEV_HOSTS: Array[String] = ["localhost", "127.0.0.1", "::1"]
## 非法防御：同一对等体累计违规达到阈值即断开
const ILLEGAL_DISCONNECT_THRESHOLD: int = 3

#==signals==
## 会话建立（user_id 为稳定用户 id；is_local 表示本端会话）
## @emitter
signal session_established(user_id: int, is_local: bool)
## 对等体完成认证绑定
## @emitter
signal peer_bound(peer_id: int, user_id: int)
## 对等体解除认证绑定（断线或重连替换）
## @emitter
signal peer_unbound(peer_id: int, user_id: int)

#==vars==
## 网络管理器（只面向 peer id 的连接层）
var network_manager: NetworkManager = null
## 用户管理器（向本管理器提供用户数据）
var user_manager: UserManager = null
## 握手 RPC 宿主节点
var handshake_host: Node = null
## 是否处于握手进行中
var handshaking: bool = false
## 本端当前会话令牌（客户端；服务端令牌注册表在用户管理器）
var session_token: String = ""
## 客户端令牌配置文件路径（空串禁用落盘）
var token_store_path: String = SessionTokenStoreScript.DEFAULT_PATH
## 握手截止时刻（Time.get_ticks_msec()）
var _handshake_deadline_ms: int = 0
## peer_id 到稳定 user_id 映射（唯一映射权威）
var _peer_users: Dictionary[int, int] = {}
## user_id 到 peer_id 映射（唯一映射权威，供重建反查）
var _user_peers: Dictionary[int, int] = {}
## 服务器端点域名策略：非空时只允许这些主机
var trusted_server_hosts: Array[String] = []
## 期望的服务器证书 SHA-256 指纹（空串表示未固定；证书校验入口见 verify_server_certificate）
var pinned_server_certificate_sha256: String = ""
## peer_id 到违规累计次数（非法防御）
var _illegal_counts: Dictionary[int, int] = {}

#==lifecycle==
## 构造：绑定网络管理器与用户管理器并接入连接层信号
func _init(network: NetworkManager = null, users: UserManager = null) -> void:
	bind_dependencies(network, users)
## 绑定依赖：只连接网络管理器的连接层信号（不读取用户字段）
## @side_effect
func bind_dependencies(network: NetworkManager, users: UserManager) -> void:
	network_manager = network
	user_manager = users
	if network_manager == null:
		return
	if not network_manager.link_connected.is_connected(_on_link_connected):
		network_manager.link_connected.connect(_on_link_connected)
	if not network_manager.peer_disconnected.is_connected(_on_raw_peer_disconnected):
		network_manager.peer_disconnected.connect(_on_raw_peer_disconnected)
## 绑定握手 RPC 宿主节点
## @side_effect
func bind_host(host: Node) -> void:
	handshake_host = host
## 握手态轮询：仅在握手中检查超时；由 GlobalTransport 显式按序调用
## @side_effect
func poll() -> void:
	if not handshaking:
		return
	if Time.get_ticks_msec() < _handshake_deadline_ms:
		return
	handshaking = false
	_handshake_deadline_ms = 0
	if network_manager != null:
		network_manager.fail_connection(ERROR_TIMEOUT)

#==token==
## 令牌格式校验：空串或 UTF-8 字节数不超过上限
## @pure
static func is_valid_session_token(token: String) -> bool:
	if token.is_empty():
		return true
	return token.to_utf8_buffer().size() <= HandshakeDataScript.MAX_SESSION_TOKEN_BYTES
## 读取已保存的本端令牌（仅在内存令牌为空时读盘）
## @side_effect
func load_session_token() -> String:
	if session_token.is_empty() and not token_store_path.is_empty():
		session_token = SessionTokenStoreScript.load_token(token_store_path)
	return session_token
## 生成高熵会话令牌
## @pure
static func generate_token() -> String:
	return SessionTokenStoreScript.generate_token()

#==handshake==
## 本端会话开始：刷新握手态并读取本端令牌（由 Transport.connect_to 调用）
## @side_effect
func prepare_client_handshake() -> void:
	handshaking = false
	_handshake_deadline_ms = 0
	session_token = ""
	load_session_token()
## 客户端握手开始：记录握手态与截止时刻并发送握手请求（连接层 link_connected 触发）
## @signal_listener
func _on_link_connected() -> void:
	if network_manager == null:
		return
	begin_client_handshake()
## 客户端握手开始：记录握手态、截止时刻并发送握手请求（夹具可直接调用）
## @side_effect
func begin_client_handshake() -> void:
	if network_manager == null or handshake_host == null:
		return
	handshaking = true
	_handshake_deadline_ms = Time.get_ticks_msec() + HANDSHAKE_TIMEOUT_MS
	var request: Variant = HandshakeDataScript.new()
	request.protocol_version = HandshakeDataScript.CURRENT_PROTOCOL_VERSION
	request.session_token = session_token
	var data: PackedByteArray = RoomProtocolSerializerScript.serialize(request)
	handshake_host.rpc_id(1, &"receive_handshake_request", data)
## 服务端处理握手请求：仅服务器受理，先做对等体评估（协议版本与令牌）再回发应答
## @side_effect
func handle_handshake_request(data: PackedByteArray, sender_peer_id: int) -> void:
	if network_manager != null:
		if not network_manager.is_server():
			return
		if network_manager.connection_state != NetworkManager.ConnectionState.CONNECTED:
			return
	var ack: Variant = process_handshake_request(data, sender_peer_id)
	if ack == null:
		return
	if handshake_host == null:
		return
	var ack_data: PackedByteArray = RoomProtocolSerializerScript.serialize(ack)
	handshake_host.rpc_id(sender_peer_id, &"receive_handshake_ack", ack_data)
## 服务端会话身份处理：对等体评估（版本/令牌格式）通过后签发或复用令牌与稳定 user_id，并绑定当前 peer
## @side_effect
func process_handshake_request(data: PackedByteArray, sender_peer_id: int) -> Variant:
	if user_manager == null:
		return null
	var request_trans: TransPack = RoomProtocolSerializerScript.deserialize(data)
	var request: Variant = request_trans
	if request == null:
		return null
	var ack: Variant = build_handshake_ack(request, sender_peer_id)
	if not ack.accepted:
		register_violation(sender_peer_id, &"handshake_rejected")
		return ack
	var token: String = request.session_token
	var user_id: int = 0
	var known_user_id: int = user_manager.get_user_id_by_token(token) if not token.is_empty() else 0
	if known_user_id > 0:
		user_id = known_user_id
		user_manager.ensure_known_user(user_id)
	if known_user_id <= 0:
		token = generate_token()
		var created: User = user_manager.create_user_for_token(token)
		user_id = created.id
	ack.session_token = token
	ack.user_id = user_id
	ack.user_name = user_manager.get_user_name(user_id)
	bind_peer(sender_peer_id, user_id)
	session_established.emit(user_id, false)
	return ack
## 构造服务端握手应答：做协议版本与会话令牌格式校验（身份字段由 process_handshake_request 覆盖）
## @pure
func build_handshake_ack(request: Variant, sender_peer_id: int) -> Variant:
	var ack: Variant = HandshakeDataScript.new()
	ack.session_token = request.session_token
	var version_error: StringName = verify_protocol_version(int(request.protocol_version))
	if version_error != ERROR_NONE:
		ack.accepted = false
		ack.error_code = version_error
		return ack
	var token_error: StringName = verify_session_token(String(request.session_token))
	if token_error != ERROR_NONE:
		ack.accepted = false
		ack.error_code = token_error
		return ack
	ack.accepted = true
	ack.error_code = ERROR_NONE
	ack.user_id = sender_peer_id
	ack.user_name = "Player%d" % sender_peer_id
	return ack
## 客户端处理握手应答：仅在握手中受理；成功后登记用户数据、绑定映射、保存令牌并标记连接完成
## @side_effect
func handle_handshake_ack(data: PackedByteArray) -> void:
	if not handshaking or network_manager == null:
		return
	if network_manager.connection_state == NetworkManager.ConnectionState.DISCONNECTED:
		return
	var ack_trans: TransPack = RoomProtocolSerializerScript.deserialize(data)
	var ack: Variant = ack_trans
	if ack == null:
		handshaking = false
		_handshake_deadline_ms = 0
		network_manager.fail_connection(ERROR_REJECTED)
		return
	if not ack.accepted:
		var code: StringName = ack.error_code if ack.error_code != ERROR_NONE else ERROR_REJECTED
		handshaking = false
		_handshake_deadline_ms = 0
		network_manager.fail_connection(code)
		return
	handshaking = false
	_handshake_deadline_ms = 0
	session_token = ack.session_token
	if not token_store_path.is_empty() and not session_token.is_empty():
		SessionTokenStoreScript.save_token(session_token, token_store_path)
	if user_manager != null:
		var user: User = user_manager.ensure_known_user(int(ack.user_id))
		user.name = ack.user_name
		user_manager.set_user_online(int(ack.user_id), true)
	var own_peer: int = network_manager.get_current_id()
	if own_peer < 0:
		own_peer = 0
	_peer_users[1] = 1
	_user_peers[1] = 1
	_user_peers[int(ack.user_id)] = own_peer
	if own_peer > 0:
		_peer_users[own_peer] = int(ack.user_id)
	GlobalConsole._print("SecurityManager: 握手成功")
	network_manager.mark_connected()
	session_established.emit(int(ack.user_id), true)
## 服务器启动后的身份初始化：登记房主用户、绑定 peer 1 并广播会话建立与连接成功
## @side_effect
func on_server_started() -> void:
	if user_manager == null or network_manager == null:
		return
	var host_user: User = user_manager.ensure_known_user(1)
	host_user.name = "Player1"
	user_manager.set_user_online(1, true)
	_peer_users[1] = 1
	_user_peers[1] = 1
	peer_bound.emit(1, 1)
	network_manager.mark_connected()
	session_established.emit(1, true)

#==mapping==
## 按对等体 id 解析稳定 user_id（唯一查询入口；未知返回 0；本机回环 0/1 归主机 1）
## @pure
func get_user_id_by_peer(peer_id: int) -> int:
	if _peer_users.has(peer_id):
		return _peer_users[peer_id]
	if peer_id <= 1:
		return _peer_users.get(1, 0)
	return 0
## 按稳定 user_id 取当前对等体 id（未绑定返回 -1）
## @pure
func get_peer_id_by_user(user_id: int) -> int:
	return _user_peers.get(user_id, -1)
## 对等体是否已通过认证绑定
## @pure
func is_authenticated(peer_id: int) -> bool:
	if peer_id == 0:
		return _peer_users.get(1, 0) > 0
	return _peer_users.has(peer_id) and _peer_users[peer_id] > 0
## 对等体身份查询（未认证返回 0）
## @pure
func user_of(peer_id: int) -> int:
	if not is_authenticated(peer_id):
		return 0
	return get_user_id_by_peer(peer_id)
## 当前已认证绑定的在线对等体 id 列表（副本）
## @pure
func get_authenticated_peer_ids() -> Array[int]:
	var result: Array[int] = []
	for peer_id: int in _peer_users.keys():
		if is_authenticated(peer_id):
			result.append(peer_id)
	return result
## 绑定 peer 与 user：重连替换旧 peer 映射并断开旧连接；向用户管理器写入在线快照
## @side_effect
func bind_peer(peer_id: int, user_id: int) -> void:
	if peer_id <= 0 or user_id <= 0:
		return
	var previous_peer: int = _user_peers.get(user_id, -1)
	if previous_peer == peer_id and _peer_users.get(peer_id, 0) == user_id:
		return
	if previous_peer > 0 and previous_peer != peer_id:
		_erase_mapping(previous_peer, user_id)
		if network_manager != null and network_manager.peer != null and network_manager.peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED:
			network_manager.peer.disconnect_peer(previous_peer, true)
	var old_user: int = _peer_users.get(peer_id, 0)
	if old_user > 0 and old_user != user_id:
		_erase_mapping(peer_id, old_user)
	_peer_users[peer_id] = user_id
	_user_peers[user_id] = peer_id
	if user_manager != null:
		user_manager.set_user_online(user_id, true)
	peer_bound.emit(peer_id, user_id)
## 解除对等体的认证绑定（保留用户数据与令牌，仅通知用户管理器离线快照）
## @side_effect
func unbind_peer(peer_id: int) -> void:
	var user_id: int = _peer_users.get(peer_id, 0)
	if user_id <= 0:
		return
	if user_manager != null:
		user_manager.set_user_online(user_id, false)
	_erase_mapping(peer_id, user_id)
## 网络层对等体断开事件：解除绑定并通知离线
## @signal_listener
func _on_raw_peer_disconnected(peer_id: int) -> void:
	unbind_peer(peer_id)
## 擦除双向映射并广播解绑
## @internal
func _erase_mapping(peer_id: int, user_id: int) -> void:
	_peer_users.erase(peer_id)
	if _user_peers.get(user_id, -1) == peer_id:
		_user_peers.erase(user_id)
	peer_unbound.emit(peer_id, user_id)

#==defense==
## 对等体评估：已认证且映射到有效用户
## @pure
func evaluate_peer(peer_id: int) -> bool:
	return is_authenticated(peer_id) and get_user_id_by_peer(peer_id) > 0
## 协议版本校验
## @pure
func verify_protocol_version(version: int) -> StringName:
	if version != HandshakeDataScript.CURRENT_PROTOCOL_VERSION:
		return ERROR_VERSION_MISMATCH
	return ERROR_NONE
## 会话令牌格式校验
## @pure
func verify_session_token(token: String) -> StringName:
	if not is_valid_session_token(token):
		return ERROR_REJECTED
	return ERROR_NONE
## 来源一致性校验：发送对等体必须已认证，且声明的 user_id 与绑定表一致
## @pure
func verify_source_consistency(sender_peer_id: int, claimed_user_id: int) -> StringName:
	if not evaluate_peer(sender_peer_id):
		return ERROR_UNAUTHENTICATED
	if claimed_user_id > 0 and get_user_id_by_peer(sender_peer_id) != claimed_user_id:
		return ERROR_SOURCE_MISMATCH
	return ERROR_NONE
## 通道入口守卫：未认证对等体拒绝并计入非法防御；返回空串表示放行
## @side_effect
func guard_channel(sender_peer_id: int, channel: StringName, claimed_user_id: int = 0) -> StringName:
	var consistency: StringName = verify_source_consistency(sender_peer_id, claimed_user_id)
	if consistency == ERROR_NONE:
		return ERROR_NONE
	register_violation(sender_peer_id, channel)
	return consistency
## 服务器权威通道守卫：仅服务器对等体（环回 0 / 服务器 1）可下发，其余来源计入非法防御并拒绝
## @side_effect
func guard_authority_channel(sender_peer_id: int, channel: StringName) -> StringName:
	if sender_peer_id <= 1:
		return ERROR_NONE
	register_violation(sender_peer_id, channel)
	return ERROR_UNAUTHENTICATED
## 登记非法尝试：累计达到阈值时断开该对等体
## @side_effect
func register_violation(peer_id: int, _reason: StringName) -> void:
	var count: int = int(_illegal_counts.get(peer_id, 0)) + 1
	_illegal_counts[peer_id] = count
	if count < ILLEGAL_DISCONNECT_THRESHOLD:
		return
	if peer_id <= 1 or network_manager == null or network_manager.peer == null:
		return
	if network_manager.peer.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED:
		return
	network_manager.peer.disconnect_peer(peer_id, true)
## 服务器端点安全校验：非 wss 仅允许本地开发主机；配置域名白名单时只允许名单主机；固定证书时要求 wss
## @pure
func verify_server_endpoint(url: String) -> StringName:
	if url.begins_with("wss://"):
		var secure_host: String = url.substr(6).get_slice("/", 0).get_slice(":", 0)
		if trusted_server_hosts.is_empty() or trusted_server_hosts.has(secure_host):
			return ERROR_NONE
		return ERROR_INSECURE_ENDPOINT
	if not url.begins_with("ws://"):
		return ERROR_INSECURE_ENDPOINT
	if not pinned_server_certificate_sha256.is_empty():
		return ERROR_INSECURE_ENDPOINT
	var host: String = url.substr(5).get_slice("/", 0).get_slice(":", 0)
	if not LOCAL_DEV_HOSTS.has(host):
		return ERROR_INSECURE_ENDPOINT
	if trusted_server_hosts.is_empty() or trusted_server_hosts.has(host):
		return ERROR_NONE
	return ERROR_INSECURE_ENDPOINT
## 服务器证书校验：按固定 SHA-256 指纹比对（挂点要求见交付说明；WebSocketMultiplayerPeer 当前无证书回调入口）
## @pure
func verify_server_certificate(_host: String, certificate_sha256: String) -> StringName:
	if pinned_server_certificate_sha256.is_empty():
		return ERROR_NONE
	if certificate_sha256.to_lower() != pinned_server_certificate_sha256.to_lower():
		return ERROR_INSECURE_ENDPOINT
	return ERROR_NONE
## 清空安全管理器会话态（映射、握手态、本端令牌与违规计数；用户数据清空由传输层统一调用用户管理器）
## @side_effect
func reset_security_state() -> void:
	handshaking = false
	_handshake_deadline_ms = 0
	session_token = ""
	_peer_users.clear()
	_user_peers.clear()
	_illegal_counts.clear()
