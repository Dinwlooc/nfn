## 房间会话层：接管 Listen Server 启停、连接握手与房间解散，是房间外壳唯一的网络权威入口。
extends Node

## 主菜单场景路径
const MENU_SCENE: String = "res://core/tscn/meum/main_meum.tscn"

## 房间就绪（CREATE 建服成功或 JOIN 握手成功）
## @emitter
signal room_ready(mode: LaunchContext.Mode)
## 房间关闭（离开、解散、断开或失败），reason 为原因码/错误码
## @emitter
## 当前进入模式（CREATE 房主 / JOIN 客户端）
## @pure
func get_mode() -> LaunchContext.Mode:
	return _mode
signal room_closed(reason: StringName)

## 进入模式
var _mode: LaunchContext.Mode = LaunchContext.Mode.CREATE
## 是否已进入关闭流程（防重入/重复发信号）
var _closing: bool = false
## 最近一次关闭/错误原因码
var last_error_code: StringName = &""
## 最近一次用户可见错误文案（含原因码）
var last_error_text: String = ""

## 兜底清理：节点离树时断开全部网络管理器信号
func _exit_tree() -> void:
	_disconnect_network_signals()

## 读取启动上下文并启动房间会话：失败时显式记录错误并 emit room_closed
## @side_effect
func start_from_launch_context() -> void:
	_closing = false
	last_error_code = &""
	last_error_text = ""
	var context: LaunchContext = GlobalRegistry.get_launch_context()
	_mode = context.mode
	if _mode == LaunchContext.Mode.CREATE:
		if not GlobalTransport.start_server(context.server_port):
			_emit_closed(&"server_start_failed")
			return
		var host_manager: NetworkManager = GlobalTransport.network_manager
		_connect_signal(host_manager.connection_closed, _on_connection_closed)
		room_ready.emit(_mode)
		return
	_join_room(context.join_url)

## 离开房间：关闭连接并通知房间外壳回主菜单（幂等）
## @side_effect
func leave_room(reason: StringName = &"left") -> void:
	if _closing:
		return
	_closing = true
	_disconnect_network_signals()
	last_error_code = reason
	GlobalTransport.network_manager.close()
	room_closed.emit(reason)

## 把原因码翻译为用户可见文案（含原因码）
## @pure
static func describe_reason(reason: StringName) -> String:
	match reason:
		&"server_start_failed":
			return "无法创建房间：服务器启动失败（server_start_failed）"
		&"connect_failed":
			return "无法连接服务器（connect_failed）"
		&"version_mismatch":
			return "协议版本不一致（version_mismatch）"
		&"timeout":
			return "握手超时（timeout）"
		&"rejected":
			return "服务器拒绝连接（rejected）"
		&"server_disconnected":
			return "服务器断开连接（server_disconnected）"
		&"host_disconnected":
			return "房主已离开，房间已解散（host_disconnected）"
		&"left":
			return "已退出房间（left）"
		_:
			return "房间已关闭（%s）" % String(reason)

## 建立加入连接：先挂信号再发起连接
## @side_effect
func _join_room(url: String) -> void:
	var manager: NetworkManager = GlobalTransport.network_manager
	_connect_signal(manager.connection_succeeded, _on_connection_succeeded)
	_connect_signal(manager.connection_failed, _on_connection_failed)
	_connect_signal(manager.connection_closed, _on_connection_closed)
	if not manager.url_connect(url):
		_emit_closed(&"connect_failed")

## 统一失败/关闭出口：只发一次 room_closed，并记录用户可见错误
## @side_effect
func _emit_closed(reason: StringName) -> void:
	if _closing:
		return
	_closing = true
	_disconnect_network_signals()
	last_error_code = reason
	last_error_text = describe_reason(reason)
	room_closed.emit(reason)

## 加入连接与握手成功
## @signal_listener
func _on_connection_succeeded() -> void:
	if _closing or _mode != LaunchContext.Mode.JOIN:
		return
	room_ready.emit(_mode)

## 加入连接或握手失败
## @signal_listener
func _on_connection_failed(error_code: StringName) -> void:
	_emit_closed(error_code if error_code != &"" else &"connect_failed")

## 服务器断开（房主解散或连接关闭）
## @signal_listener
func _on_connection_closed() -> void:
	if _closing:
		return
	_emit_closed(&"host_disconnected")

## 成对连接网络管理器信号
## @side_effect
func _connect_signal(signal_ref: Signal, callback: Callable) -> void:
	if not signal_ref.is_connected(callback):
		signal_ref.connect(callback)

## 成对断开全部网络管理器信号
## @side_effect
func _disconnect_network_signals() -> void:
	var manager: NetworkManager = GlobalTransport.network_manager
	if manager == null:
		return
	if manager.connection_succeeded.is_connected(_on_connection_succeeded):
		manager.connection_succeeded.disconnect(_on_connection_succeeded)
	if manager.connection_failed.is_connected(_on_connection_failed):
		manager.connection_failed.disconnect(_on_connection_failed)
	if manager.connection_closed.is_connected(_on_connection_closed):
		manager.connection_closed.disconnect(_on_connection_closed)
