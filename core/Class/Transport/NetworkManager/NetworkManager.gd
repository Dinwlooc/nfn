## 网络管理器：封装 WebSocket 连接生命周期与对等体面，只面向 peer id；用户身份、令牌与 peer 到 user 映射分别归安全管理器与用户管理器。
extends RefCounted
class_name NetworkManager

#==consts==
## 无错误
const ERROR_NONE: StringName = &""
## 连接失败
const ERROR_CONNECT_FAILED: StringName = &"connect_failed"
## 服务器断开
const ERROR_SERVER_DISCONNECTED: StringName = &"server_disconnected"
## 主动关闭
const ERROR_CLOSED: StringName = &"closed"

#==enums==
## 连接状态（CONNECTED 由安全管理器完成安全握手后置位）
enum ConnectionState { DISCONNECTED, CONNECTING, CONNECTED }

#==vars==
## 底层 WebSocket 对等体
var peer: WebSocketMultiplayerPeer = WebSocketMultiplayerPeer.new()
## 服务器地址（ws://… 或 wss://…）
var url: String = ""
## 当前连接状态
var connection_state: ConnectionState = ConnectionState.DISCONNECTED
## 绑定的 MultiplayerAPI
var multiplayer_api: MultiplayerAPI
## 最近一次连接或握手失败的错误码
var last_error_code: StringName = ERROR_NONE
## 是否由本端启动服务器（正常运行时网络管理器为权威）
var _is_server: bool = false
## 底层链路是否已连上（避免 link_connected 重复发射）
var _link_up: bool = false

#==signals==
## 对等体已连接（WebSocket 层事件）
## @emitter
signal peer_connected(peer_id: int)
## 对等体已断开（WebSocket 层事件）
## @emitter
signal peer_disconnected(peer_id: int)
## 底层链路已连接（等待安全管理器开始安全握手）
## @emitter
signal link_connected()
## 连接与安全握手均成功
## @emitter
signal connection_succeeded()
## 连接或安全握手失败，携带错误码
## @emitter
signal connection_failed(error_code: StringName)
## 已建立的连接已关闭或服务器断开
## @emitter
signal connection_closed()

#==public methods==
## 构造：打印初始化完成
func _init() -> void:
	GlobalConsole._print("NetworkManager: 网络管理器初始化完成")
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
## 本端是否为服务器（peer 面权威）
## @pure
func is_server() -> bool:
	return _is_server
## 轮询网络事件：驱动链路连接探测与对等体轮询
## @side_effect
func poll() -> void:
	if connection_state == ConnectionState.DISCONNECTED or peer == null:
		return
	if connection_state == ConnectionState.CONNECTING and not _link_up:
		var status: int = peer.get_connection_status()
		if status == MultiplayerPeer.CONNECTION_CONNECTED:
			_link_up = true
			link_connected.emit()
		if status == MultiplayerPeer.CONNECTION_DISCONNECTED:
			fail_connection(ERROR_CONNECT_FAILED)
			return
	peer.poll()
## 获取当前对等体 ID（若未连接返回 -1）
## @pure
func get_current_id() -> int:
	if peer and peer.get_connection_status() != MultiplayerPeer.CONNECTION_DISCONNECTED:
		return peer.get_unique_id()
	return -1
## 启动服务器；port 为 0 时随机分配；只建立对等体与连接状态，不登记用户身份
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
	url = "ws://localhost:" + str(listen_port)
	_is_server = true
	_link_up = true
	connection_state = ConnectionState.CONNECTED
	last_error_code = ERROR_NONE
	GlobalConsole._print(["NetworkManager: 服务器成功启动:ws://localhost:", listen_port])
	return true
## 客户端连接：立即把 peer 挂到 MultiplayerAPI，进入 CONNECTING
## @side_effect
func url_connect(new_url: String) -> bool:
	if connection_state != ConnectionState.DISCONNECTED:
		close()
	last_error_code = ERROR_NONE
	_is_server = false
	_link_up = false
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
## 关闭当前连接并重置对等体与连接状态
## @side_effect
func close() -> void:
	var was_active: bool = connection_state != ConnectionState.DISCONNECTED
	connection_state = ConnectionState.DISCONNECTED
	_is_server = false
	_link_up = false
	_reset_peer()
	GlobalConsole._print("NetworkManager: 网络连接已关闭")
	if was_active:
		connection_closed.emit()
## 标记连接完成（由安全管理器在安全握手成功后调用）
## @side_effect
func mark_connected() -> void:
	connection_state = ConnectionState.CONNECTED
	last_error_code = ERROR_NONE
	connection_succeeded.emit()
## 以错误码结束当前连接（由安全管理器在握手失败或网络层在链路失败时调用）
## @side_effect
func fail_connection(code: StringName) -> void:
	if connection_state == ConnectionState.DISCONNECTED:
		return
	connection_state = ConnectionState.DISCONNECTED
	last_error_code = code
	_is_server = false
	_link_up = false
	_reset_peer()
	GlobalConsole._print("NetworkManager: 连接失败 (%s)" % String(code))
	connection_failed.emit(code)
## 在尚未建立连接时上报安全策略拒绝等连接失败
## @side_effect
func report_connection_failure(code: StringName) -> void:
	last_error_code = code
	connection_failed.emit(code)
## 获取已绑定对等体数量
## @pure
func get_peer_count() -> int:
	if peer == null:
		return 0
	return peer.get_peers().size()
## 获取底层 WebSocket 对等体实例
## @pure
func get_peer() -> WebSocketMultiplayerPeer:
	return peer

#==private methods==
## 关闭并替换底层对等体，解除 MultiplayerAPI 绑定
## @side_effect
func _reset_peer() -> void:
	if peer != null:
		peer.close()
	if multiplayer_api != null:
		multiplayer_api.multiplayer_peer = null
	peer = WebSocketMultiplayerPeer.new()
## MultiplayerAPI 已连上服务器：判定链路连上并发通知
## @signal_listener
func _on_multiplayer_connected_to_server() -> void:
	if connection_state != ConnectionState.CONNECTING or _link_up:
		return
	_link_up = true
	link_connected.emit()
## 连接失败回调
## @signal_listener
func _on_multiplayer_connection_failed() -> void:
	if connection_state == ConnectionState.CONNECTING:
		fail_connection(ERROR_CONNECT_FAILED)
## 服务器断开回调：已建立连接走关闭通知，未完成走失败通知
## @signal_listener
func _on_multiplayer_server_disconnected() -> void:
	if connection_state == ConnectionState.CONNECTED:
		connection_state = ConnectionState.DISCONNECTED
		_is_server = false
		_link_up = false
		_reset_peer()
		GlobalConsole._print("NetworkManager: 服务器断开连接")
		connection_closed.emit()
		return
	if connection_state == ConnectionState.CONNECTING:
		fail_connection(ERROR_SERVER_DISCONNECTED)
## 新对等体连接：只记录并广播 WebSocket 层事件，等待安全管理器认证
## @signal_listener
func _on_multiplayer_peer_connected(peer_id: int) -> void:
	GlobalConsole._print(["NetworkManager: 对等体已连接，等待握手，ID: ", peer_id])
	peer_connected.emit(peer_id)
## 对等体断开：广播 WebSocket 层事件（身份解绑由安全管理器订阅处理）
## @signal_listener
func _on_multiplayer_peer_disconnected(peer_id: int) -> void:
	GlobalConsole._print(["NetworkManager: 对等体断开连接，ID: ", peer_id])
	peer_disconnected.emit(peer_id)
