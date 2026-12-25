## 常驻房间外壳：承载 RoomStage/TableFrame(TableViewport→MatchSlot)/LobbyLayer/SessionLayer/PluginSlot；房间内始终显示 16:9 闲置牌桌。
extends Control

## 主菜单场景路径
const MENU_SCENE: String = "res://core/tscn/meum/main_meum.tscn"
## 错误文案可见停留时长（秒）
const ERROR_DISPLAY_SECONDS: float = 1.0
## 闲置牌桌场景（main_game 在 room_shell_hosted 下仅渲染牌桌，不装配 System）
const IDLE_TABLE_SCENE: PackedScene = preload("res://core/tscn/game/main_game.tscn")
## 牌桌逻辑分辨率（16:9 固定子视口与本体尺寸）
const TABLE_SIZE: Vector2 = Vector2(1600, 900)

## 房间级错误已显式展示（用户可见文案）
## @emitter
signal room_error_shown(text: String)
## 房主启动游戏并已装配内核
## @emitter
signal game_started()

## 房间场景层（待机底板/展开钩子）
@onready var room_stage: Control = $RoomStage
## 牌桌视口容器（固定 1600×900 本体，以 scale 居中适配窗口）
@onready var table_frame: SubViewportContainer = $TableFrame
## 牌桌子视口（始终 1600×900，隔离牌桌坐标系）
@onready var table_viewport: SubViewport = $TableFrame/TableViewport
## 等待房间信息层
@onready var lobby_layer: Control = $LobbyLayer
## 房间会话层
@onready var session_layer: Node = $SessionLayer
## 对局内核装配槽（闲置牌桌与内核共用此装配位）
@onready var match_slot: Node = $TableFrame/TableViewport/MatchSlot

## 最近一次用户可见错误文案（空串表示无错误）
var last_error_text: String = ""
## 是否已开始返回主菜单（防重入）
var _leaving: bool = false
## 闲置牌桌实例（main_game 渲染层+内核宿主）
var _idle_table: Node = null
## 是否已启动游戏（防重复装配/重复 c_start）
var _started: bool = false
## 进入房间前的窗口缩放模式（退出时恢复）
var _previous_aspect: int = Window.CONTENT_SCALE_ASPECT_KEEP
## 进入房间时的启动上下文（退出复位托管标志）
var _launch_context: LaunchContext = null

## 就绪：切 EXPAND、标记托管、隐藏连接中内容、装闲置牌桌并启动会话
## @side_effect
func _ready() -> void:
	_previous_aspect = get_window().content_scale_aspect
	get_window().content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
	_launch_context = GlobalRegistry.get_launch_context()
	_launch_context.room_shell_hosted = true
	lobby_layer.visible = false
	table_frame.visible = false
	lobby_layer.leave_requested.connect(request_leave)
	lobby_layer.start_requested.connect(_on_start_requested)
	session_layer.room_closed.connect(_on_room_closed)
	session_layer.room_ready.connect(_on_room_ready)
	_instantiate_idle_table()
	if not get_viewport().size_changed.is_connected(_on_viewport_size_changed):
		get_viewport().size_changed.connect(_on_viewport_size_changed)
	_layout_table_frame(get_viewport_rect().size)
	session_layer.start_from_launch_context.call_deferred()

## 退出场景树：复位托管标志与窗口缩放模式，断开视口尺寸监听
## @side_effect
func _exit_tree() -> void:
	if _launch_context != null:
		_launch_context.room_shell_hosted = false
	if is_instance_valid(get_window()):
		get_window().content_scale_aspect = _previous_aspect
	if is_instance_valid(get_viewport()) and get_viewport().size_changed.is_connected(_on_viewport_size_changed):
		get_viewport().size_changed.disconnect(_on_viewport_size_changed)

## 请求离开房间（房主离开即解散房间）
## @side_effect
func request_leave() -> void:
	if _leaving:
		return
	session_layer.leave_room(&"left")

## 实例化闲置牌桌到 MatchSlot（main_game 托管模式不装配 System）
## @factory
func _instantiate_idle_table() -> void:
	_idle_table = IDLE_TABLE_SCENE.instantiate()
	_idle_table.name = &"IdleTable"
	match_slot.add_child(_idle_table)

## 视口尺寸变化：重排牌桌居中适配
## @signal_listener
func _on_viewport_size_changed() -> void:
	_layout_table_frame(get_viewport_rect().size)

## 按 16:9 居中适配牌桌：本体固定 1600×900 并以 scale 缩放，子视口保持 1600×900
## @side_effect
func _layout_table_frame(viewport_size: Vector2) -> void:
	if viewport_size.x <= 0.0 or viewport_size.y <= 0.0:
		return
	var scale_factor: float = minf(viewport_size.x / TABLE_SIZE.x, viewport_size.y / TABLE_SIZE.y)
	table_frame.size = TABLE_SIZE
	table_frame.scale = Vector2(scale_factor, scale_factor)
	table_frame.position = (viewport_size - TABLE_SIZE * scale_factor) * 0.5
	table_viewport.size = Vector2i(int(TABLE_SIZE.x), int(TABLE_SIZE.y))

## 房间就绪：显示牌桌与等待房间占位（仅房主显示启动游戏按钮）
## @signal_listener
func _on_room_ready(mode: LaunchContext.Mode) -> void:
	table_frame.visible = true
	lobby_layer.show_lobby(mode == LaunchContext.Mode.CREATE)
	room_stage.play_expand_hook()
	_layout_table_frame(get_viewport_rect().size)

## 启动请求回调：房主启动游戏
## @signal_listener
func _on_start_requested() -> void:
	start_game()

## 房主启动游戏：恢复牌桌输入、装配 System 内核并发出 c_start（幂等）；仅 CREATE 就绪后可启动
func start_game() -> bool:
	if _leaving or _started:
		return false
	if session_layer.get_mode() != LaunchContext.Mode.CREATE:
		return false
	if GlobalTransport.network_manager.connection_state != NetworkManager.ConnectionState.CONNECTED:
		return false
	_started = true
	table_frame.mouse_filter = Control.MOUSE_FILTER_STOP
	table_viewport.handle_input_locally = true
	if _idle_table != null and _idle_table.has_method(&"mount_system"):
		_idle_table.mount_system()
	lobby_layer.visible = false
	GlobalConsole.command("c_start", [])
	game_started.emit()
	return true

## 房间关闭/失败：错误文案用户可见并停留后切回主菜单；正常离开直接回菜单
## @signal_listener
func _on_room_closed(reason: StringName) -> void:
	if _leaving:
		return
	_leaving = true
	if reason == &"left":
		lobby_layer.visible = false
		table_frame.visible = false
		GlobalConsole._print("RoomShell:已退出房间")
		await _return_to_menu()
		return
	table_frame.visible = false
	last_error_text = session_layer.last_error_text
	lobby_layer.show_error(last_error_text)
	GlobalConsole._print("RoomShell:房间关闭：%s" % last_error_text)
	room_error_shown.emit(last_error_text)
	await get_tree().create_timer(ERROR_DISPLAY_SECONDS).timeout
	await _return_to_menu()

## 等待转场空闲后切回主菜单（避免进入/离开动画期间切场被忽略）
## @delegates(GlobalTransition.change_scene_with_transition)
func _return_to_menu() -> void:
	while GlobalTransition._is_fading():
		await get_tree().process_frame
	GlobalTransition.change_scene_with_transition(MENU_SCENE)
