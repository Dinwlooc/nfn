## 启动区：背景图中心的透明点击区域。未开局时鼠标悬停显示手形光标；左键点击发出开始游戏请求并停用本区域。
## 房间外壳托管时改为随仅房主点击启动标志启停，且在开局前可重复点击。
extends Control

#==vars==
## 房间外壳托管模式：是否已开始游戏，开局后不再响应启停标志
var _game_started: bool = false
## 房间外壳托管模式：由 _ready 记录，决定点击是否停用本区域
var _room_shell_hosted: bool = false

#==lifecycle==
## 就绪：接线点击、显示手形光标并接入开局标志；房间外壳托管时改为响应仅房主点击启动标志
## @side_effect
func _ready() -> void:
	var launch_context: LaunchContext = GlobalRegistry.get_launch_context()
	if launch_context != null and launch_context.room_shell_hosted:
		_room_shell_hosted = true
		if not launch_context.room_shell_click_start_changed.is_connected(_on_room_shell_click_start_changed):
			launch_context.room_shell_click_start_changed.connect(_on_room_shell_click_start_changed)
		_apply_click_start_enabled(launch_context.room_shell_click_start)
		_bind_game_start()
		return
	gui_input.connect(_on_gui_input)
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_bind_game_start()

#==hooks==
## 左键点击：非托管时停止接收鼠标并发出开始游戏请求；托管时只发出请求，由房间外壳维护启停
## @side_effect @emitter
func _on_gui_input(event: InputEvent) -> void:
	var mouse_event: InputEventMouseButton = event as InputEventMouseButton
	if not mouse_event or not mouse_event.pressed or mouse_event.button_index != MOUSE_BUTTON_LEFT:
		return
	if _room_shell_hosted:
		GlobalConsole.c_start.emit()
		return
	_stop_input()
	GlobalConsole.c_start.emit()

#==internal==
## 仅房主点击启动标志变化：按新状态启停本区域
## @signal_listener
func _on_room_shell_click_start_changed(enabled: bool) -> void:
	_apply_click_start_enabled(enabled)
## 应用仅房主点击启动状态：启用且未开局时恢复点击并显示手形光标，否则停用
## @side_effect
func _apply_click_start_enabled(enabled: bool) -> void:
	if not enabled or _game_started:
		_stop_input()
		return
	if not gui_input.is_connected(_on_gui_input):
		gui_input.connect(_on_gui_input)
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
## 停止接收鼠标：本区域此后对点击透明，光标恢复箭头
## @side_effect
func _stop_input() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	mouse_default_cursor_shape = Control.CURSOR_ARROW
## 接入开局标志：已注册则立即读取，否则等注册信号
## @signal_listener
func _bind_game_start() -> void:
	if GlobalRegistry.has_singleton(GlobalRegistry.RENDER_CONTROL_TYPE):
		_on_render_control_registered(GlobalRegistry.get_singleton(GlobalRegistry.RENDER_CONTROL_TYPE))
		return
	if not GlobalRegistry.singleton_registered.is_connected(_on_singleton_registered):
		GlobalRegistry.singleton_registered.connect(_on_singleton_registered)
## 单例注册：只处理渲染根
## @signal_listener
func _on_singleton_registered(type: String, instance: Node) -> void:
	if type != String(GlobalRegistry.RENDER_CONTROL_TYPE):
		return
	_on_render_control_registered(instance)
## 渲染根就绪：已开局则记录并停用本区域，否则等开局通知
## @signal_listener
func _on_render_control_registered(instance: Node) -> void:
	var render_control: RenderControl = instance as RenderControl
	if not render_control:
		return
	var state: RenderStateManager = render_control.render_context.state_manager
	if state.game_started:
		_on_game_started()
		return
	state.game_started_notified.connect(_on_game_started, CONNECT_ONE_SHOT)
## 开局通知：记录已开局并停用本区域，此后即使再收到启用信号也不再启用
## @signal_listener
## @side_effect
func _on_game_started() -> void:
	_game_started = true
	_stop_input()
