## 常驻房间外壳：承载 RoomStage/TableFrame(TableViewport→MatchSlot)/LobbyLayer/SessionLayer/PluginSlot；房间内始终显示 16:9 闲置牌桌。
extends Control

## 视图模式枚举（ROOMS=0 分栏房间视图，TABLE=1 整窗牌桌视图）
enum ViewMode { ROOM = 0, TABLE = 1 }
## 视图模式常量（兼容 RoomShell.ROOM / RoomShell.TABLE 引用）
const ROOM: int = ViewMode.ROOM
const TABLE: int = ViewMode.TABLE
## 主菜单场景路径
const MENU_SCENE: String = "res://core/tscn/meum/main_meum.tscn"
## 错误文案可见停留时长（秒）
const ERROR_DISPLAY_SECONDS: float = 1.0
## 闲置牌桌场景（main_game 在 room_shell_hosted 下仅渲染牌桌，不装配 System）
const IDLE_TABLE_SCENE: PackedScene = preload("res://core/tscn/game/main_game.tscn")
## 牌桌逻辑分辨率（16:9 固定子视口与本体尺寸）
const TABLE_SIZE: Vector2 = Vector2(1600, 900)
## 等待房间左侧面板的固定边距/宽度与牌桌区间距
const LOBBY_MARGIN: float = 32.0
const LOBBY_PANEL_WIDTH: float = 480.0
const LOBBY_GAP: float = 32.0
## 牌桌底框相对牌桌缩置矩形的外扩边距
const TABLE_BEZEL_PADDING: float = 8.0
## 房间/牌桌往返缓动时长与大厅侧滑偏移
const TWEEN_TO_TABLE_SECONDS: float = 0.34
const TWEEN_TO_ROOM_SECONDS: float = 0.30
const LOBBY_SLIDE_OFFSET_X: float = -64.0
## 大厅视图模型与行视图脚本（强类型，避免裸 Dictionary）
const LobbyViewModelScript: Script = preload("res://core/tscn/room_shell/lobby_view_model.gd")
## 快照线协议编解码器脚本（预加载常量；无头模式不依赖全局类缓存）
const SnapshotSerializerScript: Script = preload("res://core/Class/Transport/Serializer/SnapshotSerializer.gd")
const LobbySeatViewScript: Script = preload("res://core/tscn/room_shell/lobby_seat_view.gd")
const LobbySpectatorViewScript: Script = preload("res://core/tscn/room_shell/lobby_spectator_view.gd")

## 房间/牌桌视图布局结果结构
class TableLayoutResult extends RefCounted:
	var position: Vector2 = Vector2.ZERO
	var scale: Vector2 = Vector2.ONE
	var panel_rect: Rect2 = Rect2()
	var table_rect: Rect2 = Rect2()

## 房间级错误已显式展示（用户可见文案）
## @emitter
signal room_error_shown(text: String)
## 对局已开始（房主装配内核或客户端切到对局视图）
## @emitter
signal game_started()
## 视图模式已切换（0=ROOM，1=TABLE）
## @emitter
signal view_mode_changed(mode: int)
## 视图往返转场已完成（0=ROOM，1=TABLE）
## @emitter
signal view_transition_finished(mode: int)

## 房间场景层（待机底板/外框/底框）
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
## 是否已启动游戏（防重复装配/重复开局）
var _started: bool = false
## 当前视图模式（ROOM=0，TABLE=1）
var _view_mode: int = ROOM
## 当前视图切换 Tween（空或失效表示无进行中转场）
var _view_tween: Tween = null
## 非 ROOM 态或视图转场期间累积的房间态待补渲染脏标记
var _room_state_dirty: bool = false
## 进入房间前的窗口缩放模式（退出时恢复）
var _previous_aspect: int = Window.CONTENT_SCALE_ASPECT_KEEP
## 进入房间时的启动上下文（退出复位托管标志）
var _launch_context: LaunchContext = null
## 已收到快照请求但尚未抓到原子边界的用户集合
var _pending_snapshot_users: Dictionary[int, bool] = {}
## 本局稳定 user_id -> 不可变 player_id 映射（开局按参战席顺序建立，不随死亡漂移）
var _match_user_player_ids: Dictionary[int, int] = {}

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
	lobby_layer.table_clicked.connect(_on_table_clicked)
	lobby_layer.ready_toggled.connect(_on_ready_toggled)
	lobby_layer.kick_requested.connect(_on_kick_requested)
	lobby_layer.spectate_requested.connect(_on_spectate_requested)
	lobby_layer.take_seat_requested.connect(_on_take_seat_requested)
	lobby_layer.seat_count_changed.connect(_on_seat_count_changed)
	lobby_layer.add_ai_requested.connect(_on_add_ai_requested)
	lobby_layer.remove_ai_requested.connect(_on_remove_ai_requested)
	lobby_layer.team_mode_changed.connect(_on_team_mode_changed)
	lobby_layer.team_config_changed.connect(_on_team_config_changed)
	lobby_layer.team_changed.connect(_on_team_changed)
	lobby_layer.arrangement_mode_changed.connect(_on_arrangement_mode_changed)
	lobby_layer.nickname_submitted.connect(_on_nickname_submitted)
	session_layer.room_closed.connect(_on_room_closed)
	session_layer.room_ready.connect(_on_room_ready)
	session_layer.room_state_changed.connect(_on_room_state_changed)
	session_layer.room_notice_shown.connect(_on_room_notice_shown)
	session_layer.match_started.connect(_on_match_started)
	session_layer.rebuild_slot_callback = rebuild_match_slot
	session_layer.snapshot_requested.connect(_on_snapshot_requested)
	session_layer.player_rebind_requested.connect(_on_player_rebind_requested)
	session_layer.control_switch_requested.connect(_on_control_switch_requested)
	_instantiate_idle_table()
	if not get_viewport().size_changed.is_connected(_on_viewport_size_changed):
		get_viewport().size_changed.connect(_on_viewport_size_changed)
	_sync_table_input_mode()
	_layout_table_frame(get_viewport_rect().size)
	session_layer.start_from_launch_context.call_deferred()

## 退出场景树：复位托管标志与窗口缩放模式，中止 Tween 并断开视口尺寸监听
## @side_effect
func _exit_tree() -> void:
	_kill_view_tween()
	if _launch_context != null:
		_launch_context.room_shell_hosted = false
	if is_instance_valid(get_window()):
		get_window().content_scale_aspect = _previous_aspect
	if is_instance_valid(get_viewport()) and get_viewport().size_changed.is_connected(_on_viewport_size_changed):
		get_viewport().size_changed.disconnect(_on_viewport_size_changed)

## 处理 ESC 键：LineEdit 聚焦时仅失焦；TABLE 模式下退回 ROOM；ROOM 模式下不处理
## @side_effect
func _unhandled_input(event: InputEvent) -> void:
	var key_event: InputEventKey = event as InputEventKey
	if key_event == null:
		return
	if key_event.keycode != KEY_ESCAPE or not key_event.pressed or key_event.echo:
		return
	var viewport: Viewport = get_viewport()
	if viewport == null:
		return
	var focus_owner: Control = viewport.gui_get_focus_owner()
	if focus_owner is LineEdit:
		focus_owner.release_focus()
		viewport.set_input_as_handled()
		return
	if _view_mode == TABLE and not _leaving:
		set_view_mode(ROOM, true)
		viewport.set_input_as_handled()

## 请求离开房间（房主离开即解散房间）
## @side_effect
func request_leave() -> void:
	if _leaving:
		return
	session_layer.leave_room(&"left")

## 切换 ROOM/TABLE 视图模式（支持缓动与重入打断继续）
## @side_effect
func set_view_mode(mode: int, animate: bool = true) -> void:
	if mode != ROOM and mode != TABLE:
		return
	var was_transitioning: bool = is_view_transitioning()
	var mode_changed: bool = _view_mode != mode
	if not mode_changed and not was_transitioning:
		_sync_table_input_mode()
		_apply_final_view_state(mode)
		return
	_kill_view_tween()
	_view_mode = mode
	_sync_table_input_mode()
	if mode_changed:
		view_mode_changed.emit(mode)
	if not animate:
		_apply_final_view_state(mode)
		view_transition_finished.emit(mode)
		return
	_start_view_tween(mode)

## 获取当前视图模式（0=ROOM，1=TABLE）
## @pure
func get_view_mode() -> int:
	return _view_mode

## 查询是否正在执行 ROOM/TABLE 视图转场缓动
## @pure
func is_view_transitioning() -> bool:
	return _view_tween != null and _view_tween.is_valid() and _view_tween.is_running()

## 立即结束当前视图转场，落到目标终态并发射完成信号
## @side_effect
func finish_view_transition() -> void:
	if not is_view_transitioning():
		return
	_kill_view_tween()
	_apply_final_view_state(_view_mode)
	view_transition_finished.emit(_view_mode)

## 实例化闲置牌桌到 MatchSlot（main_game 托管模式不装配 System）
## @factory
func _instantiate_idle_table() -> void:
	_idle_table = IDLE_TABLE_SCENE.instantiate()
	_idle_table.name = &"IdleTable"
	match_slot.add_child(_idle_table)
## 重建 MatchSlot：卸载旧牌桌并新建同场景实例，返回新 RenderControl（不销毁房间外壳）
## @side_effect
func rebuild_match_slot() -> RenderControl:
	if _idle_table != null:
		if _idle_table.get_parent() == match_slot:
			match_slot.remove_child(_idle_table)
		_idle_table.queue_free()
		_idle_table = null
	_instantiate_idle_table()
	if _idle_table == null:
		return null
	return _idle_table.get_node_or_null("Control") as RenderControl

## 视口尺寸变化：退出停留期间忽略重排，其余中止进行中缓动并按当前模式瞬时重排
## @signal_listener
func _on_viewport_size_changed() -> void:
	if _leaving:
		return
	var was_transitioning: bool = is_view_transitioning()
	_kill_view_tween()
	_layout_table_frame(get_viewport_rect().size)
	if was_transitioning:
		view_transition_finished.emit(_view_mode)

## 按 16:9 居中适配牌桌：本体固定 1600×900 并以 scale 缩放，子视口保持 1600×900
## @side_effect
func _layout_table_frame(viewport_size: Vector2) -> void:
	if viewport_size.x <= 0.0 or viewport_size.y <= 0.0:
		return
	var room_layout: TableLayoutResult = _compute_room_layout(viewport_size)
	lobby_layer.set_panel_rect(room_layout.panel_rect)
	lobby_layer.set_table_preview_rect(room_layout.table_rect)
	if room_stage != null and room_stage.has_method(&"set_table_bezel_rect"):
		room_stage.set_table_bezel_rect(room_layout.table_rect.grow(TABLE_BEZEL_PADDING))
	table_frame.size = TABLE_SIZE
	table_viewport.size = Vector2i(int(TABLE_SIZE.x), int(TABLE_SIZE.y))
	if _view_mode == TABLE:
		var full_layout: TableLayoutResult = _compute_table_layout(viewport_size)
		table_frame.scale = full_layout.scale
		table_frame.position = full_layout.position
		_apply_final_chrome_state(TABLE)
		return
	table_frame.scale = room_layout.scale
	table_frame.position = room_layout.position
	_apply_final_chrome_state(ROOM)

## 计算 ROOM 分栏模式下左面板与右侧缩置牌桌目标位置/缩放
## @pure
func _compute_room_layout(viewport_size: Vector2) -> TableLayoutResult:
	var result: TableLayoutResult = TableLayoutResult.new()
	var panel_width: float = minf(LOBBY_PANEL_WIDTH, maxf(0.0, viewport_size.x - LOBBY_MARGIN * 2.0))
	var panel_height: float = maxf(0.0, viewport_size.y - LOBBY_MARGIN * 2.0)
	result.panel_rect = Rect2(LOBBY_MARGIN, LOBBY_MARGIN, panel_width, panel_height)
	var table_left: float = result.panel_rect.end.x + LOBBY_GAP
	var area_width: float = maxf(0.0, viewport_size.x - table_left - LOBBY_MARGIN)
	var area_height: float = maxf(0.0, viewport_size.y - LOBBY_MARGIN * 2.0)
	var scale_factor: float = 0.0
	if area_width > 0.0 and area_height > 0.0:
		scale_factor = minf(area_width / TABLE_SIZE.x, area_height / TABLE_SIZE.y)
	var area_position: Vector2 = Vector2(table_left, LOBBY_MARGIN)
	var area_size: Vector2 = Vector2(area_width, area_height)
	result.scale = Vector2(scale_factor, scale_factor)
	result.position = area_position + (area_size - TABLE_SIZE * scale_factor) * 0.5
	result.table_rect = Rect2(result.position, TABLE_SIZE * scale_factor)
	return result

## 计算 TABLE 整窗居中铺满模式下牌桌目标位置/缩放
## @pure
func _compute_table_layout(viewport_size: Vector2) -> TableLayoutResult:
	var result: TableLayoutResult = TableLayoutResult.new()
	var scale_factor: float = minf(viewport_size.x / TABLE_SIZE.x, viewport_size.y / TABLE_SIZE.y)
	result.scale = Vector2(scale_factor, scale_factor)
	result.position = (viewport_size - TABLE_SIZE * scale_factor) * 0.5
	result.table_rect = Rect2(result.position, TABLE_SIZE * scale_factor)
	return result

## 启动 ROOM/TABLE 并行补间动效
## @side_effect
func _start_view_tween(target_mode: int) -> void:
	var viewport_size: Vector2 = get_viewport_rect().size
	var room_layout: TableLayoutResult = _compute_room_layout(viewport_size)
	lobby_layer.set_panel_rect(room_layout.panel_rect)
	lobby_layer.set_table_preview_rect(room_layout.table_rect)
	if room_stage != null and room_stage.has_method(&"set_table_bezel_rect"):
		room_stage.set_table_bezel_rect(room_layout.table_rect.grow(TABLE_BEZEL_PADDING))
	table_frame.size = TABLE_SIZE
	table_viewport.size = Vector2i(int(TABLE_SIZE.x), int(TABLE_SIZE.y))
	var target_layout: TableLayoutResult = _compute_table_layout(viewport_size) if target_mode == TABLE else room_layout
	var duration: float = TWEEN_TO_TABLE_SECONDS if target_mode == TABLE else TWEEN_TO_ROOM_SECONDS
	var target_alpha: float = 0.0 if target_mode == TABLE else 1.0
	var target_lobby_x: float = LOBBY_SLIDE_OFFSET_X if target_mode == TABLE else 0.0
	if target_mode == TABLE:
		lobby_layer.set_table_hitbox_visible(false)
	if target_mode == ROOM:
		lobby_layer.set_table_hitbox_visible(false)
		if not lobby_layer.visible:
			lobby_layer.visible = true
			lobby_layer.position.x = LOBBY_SLIDE_OFFSET_X
			lobby_layer.modulate.a = 0.0
	var tween: Tween = create_tween()
	_view_tween = tween
	tween.set_parallel(true)
	tween.set_trans(Tween.TRANS_CUBIC)
	tween.set_ease(Tween.EASE_OUT)
	tween.tween_property(table_frame, ^"position", target_layout.position, duration)
	tween.tween_property(table_frame, ^"scale", target_layout.scale, duration)
	tween.tween_property(lobby_layer, ^"position:x", target_lobby_x, duration)
	tween.tween_property(lobby_layer, ^"modulate:a", target_alpha, duration)
	var bezel: Panel = room_stage.get_bezel_panel() if room_stage != null and room_stage.has_method(&"get_bezel_panel") else null
	if bezel != null:
		tween.tween_property(bezel, ^"modulate:a", target_alpha, duration)
	if room_stage != null and room_stage.has_method(&"get_outer_frames"):
		for frame: Control in room_stage.get_outer_frames():
			if frame == null:
				continue
			tween.tween_property(frame, ^"modulate:a", target_alpha, duration)
	tween.finished.connect(_on_view_tween_finished)

## 补间完成回调：清理引用、应用终态并发射完成信号
## @signal_listener
func _on_view_tween_finished() -> void:
	_view_tween = null
	_apply_final_view_state(_view_mode)
	view_transition_finished.emit(_view_mode)

## 中止并清空进行中的视图补间
## @side_effect
func _kill_view_tween() -> void:
	if _view_tween == null:
		return
	if _view_tween.is_valid():
		_view_tween.kill()
	_view_tween = null

## 将牌桌几何与装饰/大厅状态瞬时落到指定视图模式终态
## @side_effect
func _apply_final_view_state(mode: int) -> void:
	var viewport_size: Vector2 = get_viewport_rect().size
	if viewport_size.x > 0.0 and viewport_size.y > 0.0:
		_layout_table_frame(viewport_size)
		return
	_apply_final_chrome_state(mode)

## 应用大厅层、热区与外框/底框的终态显隐和透明度（不改变连接中隐藏状态）
## @side_effect
func _apply_final_chrome_state(mode: int) -> void:
	var is_room: bool = mode == ROOM
	var target_alpha: float = 1.0 if is_room else 0.0
	if table_frame.visible:
		lobby_layer.visible = is_room
		lobby_layer.set_table_hitbox_visible(is_room)
	lobby_layer.position.x = 0.0
	lobby_layer.modulate.a = target_alpha
	var bezel: Panel = room_stage.get_bezel_panel() if room_stage != null and room_stage.has_method(&"get_bezel_panel") else null
	if bezel != null:
		bezel.modulate.a = target_alpha
	if room_stage != null and room_stage.has_method(&"get_outer_frames"):
		for frame: Control in room_stage.get_outer_frames():
			if frame == null:
				continue
			frame.modulate.a = target_alpha
	if is_room and table_frame.visible and not _leaving and _room_state_dirty:
		_room_state_dirty = false
		_render_room_state()

## 按开局状态与当前视图模式同步牌桌输入拦截规则
## @side_effect
func _sync_table_input_mode() -> void:
	var allow_table_input: bool = _started and _view_mode == TABLE
	table_frame.mouse_filter = Control.MOUSE_FILTER_STOP if allow_table_input else Control.MOUSE_FILTER_IGNORE
	table_viewport.handle_input_locally = allow_table_input

## 房间就绪：显示牌桌与房间信息层，默认停留在 ROOM 视图（无入场缓动）
## @signal_listener
func _on_room_ready(mode: LaunchContext.Mode) -> void:
	if _started:
		return
	_kill_view_tween()
	_view_mode = ROOM
	_room_state_dirty = false
	table_frame.visible = true
	lobby_layer.set_match_running(false)
	if session_layer.room_state == null:
		lobby_layer.show_lobby(mode == LaunchContext.Mode.CREATE)
	if session_layer.room_state != null:
		_render_room_state()
	room_stage.play_expand_hook()
	_sync_table_input_mode()
	_layout_table_frame(get_viewport_rect().size)

## 点击缩置牌桌热区回调：从 ROOM 缓动切至 TABLE
## @signal_listener
func _on_table_clicked() -> void:
	if _leaving:
		return
	if _view_mode == ROOM:
		set_view_mode(TABLE, true)

## 启动/回到牌桌按钮请求回调
## @signal_listener
func _on_start_requested() -> void:
	if _started:
		if _view_mode == ROOM:
			set_view_mode(TABLE, true)
		return
	start_game()

## 房主请求正式开局（幂等）；仅 CREATE 且连接就绪可调用
## @delegates(SessionLayer.request_start_match)
func start_game() -> bool:
	if _leaving or _started:
		return false
	if session_layer.get_mode() != LaunchContext.Mode.CREATE:
		return false
	if not session_layer.is_host():
		return false
	if GlobalTransport.network_manager.connection_state != NetworkManager.ConnectionState.CONNECTED:
		return false
	var error_code: StringName = session_layer.request_start_match()
	return error_code == &"" and _started

## 收到正式开局数据：房主装配 System 并按权威参战席开局，随后缓动进入 TABLE 视图
## @signal_listener
func _on_match_started(data: Variant) -> void:
	if _leaving or _started:
		return
	_started = true
	table_frame.visible = true
	lobby_layer.set_match_running(true)
	if session_layer.get_mode() == LaunchContext.Mode.CREATE:
		_match_user_player_ids.clear()
		for member_index: int in range(data.members.size()):
			var member: Variant = data.members[member_index]
			if member != null and int(member.owner_user_id) > 0:
				_match_user_player_ids[int(member.owner_user_id)] = 2 + member_index
		if _idle_table != null and _idle_table.has_method(&"mount_system"):
			_idle_table.mount_system()
		GlobalTransport.transport.apply_remote_match_start(int(data.match_id))
		var system: Node = _idle_table.get_node_or_null("System") if _idle_table != null else null
		if system != null and system.has_method(&"start_match"):
			if not system.snapshot_captured.is_connected(_on_system_snapshot_captured):
				system.snapshot_captured.connect(_on_system_snapshot_captured)
			system.start_match(data.members)
	set_view_mode(TABLE, true)
	if session_layer.get_mode() == LaunchContext.Mode.JOIN:
		session_layer.request_match_snapshot()
	game_started.emit()
## 服务器侧收到快照请求：登记待发并请求在原子边界抓取快照
## @signal_listener
func _on_snapshot_requested(user_id: int) -> void:
	if session_layer.get_mode() != LaunchContext.Mode.CREATE or _idle_table == null:
		return
	var system: Node = _idle_table.get_node_or_null("System")
	if system == null or not system.has_method(&"request_snapshot"):
		return
	_pending_snapshot_users[user_id] = true
	system.request_snapshot(user_id)
## 对局中重连/中途加入：通知系统按稳定 user_id 重绑 Player.peer_id 与操作校验映射
## @signal_listener
func _on_player_rebind_requested(user_id: int, peer_id: int) -> void:
	if _leaving or session_layer.get_mode() != LaunchContext.Mode.CREATE or _idle_table == null:
		return
	var system: Node = _idle_table.get_node_or_null("System")
	if system == null or not system.has_method(&"rebind_player_peer"):
		return
	var player_id: int = int(_match_user_player_ids.get(user_id, 0))
	if player_id <= 0:
		return
	system.rebind_player_peer(player_id, peer_id)
## 原子控制权切换：通知系统层按席位应用纪元/映射/响应权切换
## @signal_listener
func _on_control_switch_requested(owner_user_id: int, new_peer_id: int) -> void:
	if _leaving or session_layer.get_mode() != LaunchContext.Mode.CREATE or _idle_table == null:
		return
	var system: Node = _idle_table.get_node_or_null("System")
	if system == null or not system.has_method(&"apply_control_switch"):
		return
	var player_id: int = int(_match_user_player_ids.get(owner_user_id, 0))
	if player_id > 0:
		system.apply_control_switch(player_id, new_peer_id)
## 系统快照抓取回调：对仍待发的用户单播 SnapshotApply 渲染请求
## @signal_listener
func _on_system_snapshot_captured(viewer_user_id: int, snapshot: Variant) -> void:
	if not _pending_snapshot_users.has(viewer_user_id):
		return
	_pending_snapshot_users.erase(viewer_user_id)
	_send_match_snapshot(viewer_user_id, snapshot)
## 序列化快照并单播给目标用户所在 peer（协议负载编码失败则放弃）
## @side_effect
func _send_match_snapshot(user_id: int, snapshot: Variant) -> void:
	var peer_id: int = GlobalTransport.network_manager.get_peer_id_by_user(user_id)
	if peer_id <= 1:
		return
	var payload: PackedByteArray = SnapshotSerializerScript.serialize(snapshot)
	if payload.is_empty():
		return
	GlobalTransport.send_render_request(peer_id, RenderRequest.SnapshotApply.new(payload))

## 房间态变化：离开或牌桌未就绪时跳过；非 ROOM 态或转场中仅记脏，落回 ROOM 终态时补渲染
## @signal_listener
func _on_room_state_changed(_state: Variant) -> void:
	if _leaving or not table_frame.visible:
		return
	if _view_mode != ROOM or is_view_transitioning():
		_room_state_dirty = true
		return
	_room_state_dirty = false
	_render_room_state()

## 房间操作被拒提示：写入大厅状态文案
## @signal_listener
func _on_room_notice_shown(_error_code: StringName, text: String) -> void:
	if not lobby_layer.visible:
		return
	var status_label: Label = lobby_layer.get_node_or_null("StatusLabel") as Label
	if status_label != null:
		status_label.text = text

## 把权威房间态转成强类型大厅视图模型并交给面板
## @factory
func _build_lobby_view_model(state: Variant) -> Variant:
	var vm: Variant = LobbyViewModelScript.new()
	var self_id: int = session_layer.get_self_user_id()
	var host_id: int = int(state.host_user_id)
	var self_is_host: bool = self_id == host_id
	vm.host_user_id = host_id
	vm.self_user_id = self_id
	vm.self_is_host = self_is_host
	vm.max_seat_count = int(state.max_seat_count)
	vm.team_mode = bool(state.team_mode)
	vm.enabled_team_ids = state.enabled_team_ids
	vm.arrangement_mode = int(state.arrangement_mode)
	vm.self_ready = false
	vm.self_is_seated = false
	for raw_seat: Variant in state.seats:
		var seat: Variant = raw_seat
		var owner_id: int = int(seat.owner_user_id)
		var is_ai: bool = owner_id == 0
		var is_self: bool = (not is_ai) and owner_id == self_id
		var view: Variant = LobbySeatViewScript.new()
		view.seat_index = int(seat.seat_index)
		view.owner_user_id = owner_id
		view.controller_user_id = int(seat.controller_user_id)
		view.controller_kind = int(seat.controller_kind)
		view.team_id = int(seat.team_id)
		view.ready = bool(seat.ready)
		view.display_name = "AI" if is_ai else _member_name(state, owner_id)
		view.is_ai = is_ai
		view.is_self = is_self
		view.can_kick = self_is_host and (not is_ai) and owner_id != host_id and owner_id != self_id
		view.can_remove_ai = self_is_host and is_ai
		vm.seats.append(view)
		if is_self or int(seat.controller_user_id) == self_id:
			vm.self_is_seated = true
			vm.self_ready = bool(seat.ready)
	for raw_user_id: int in state.spectator_user_ids:
		var view: Variant = LobbySpectatorViewScript.new()
		view.user_id = raw_user_id
		view.display_name = _member_name(state, raw_user_id)
		view.is_self = raw_user_id == self_id
		view.can_kick = self_is_host and raw_user_id != host_id and raw_user_id != self_id
		vm.spectators.append(view)
	vm.self_is_spectator = state.spectator_user_ids.has(self_id)
	vm.has_free_seat = state.seats.size() < int(state.max_seat_count)
	return vm

## 读取成员显示名，缺失时回落默认名
## @pure
func _member_name(state: Variant, user_id: int) -> String:
	if state.member_names.has(user_id):
		return str(state.member_names[user_id])
	return "Player%d" % user_id

## 渲染当前房间态
## @side_effect
func _render_room_state() -> void:
	var state: Variant = session_layer.get_room_state()
	if state == null:
		return
	lobby_layer.render_room(_build_lobby_view_model(state))

## 准备状态请求
## @signal_listener
func _on_ready_toggled(ready: bool) -> void:
	session_layer.request_set_ready(ready)
## 踢出请求
## @signal_listener
func _on_kick_requested(user_id: int) -> void:
	session_layer.request_kick(user_id)
## 进入观战请求
## @signal_listener
func _on_spectate_requested() -> void:
	session_layer.request_spectate()
## 观战入座请求
## @signal_listener
func _on_take_seat_requested() -> void:
	session_layer.request_take_seat()
## 席位数变更请求
## @signal_listener
func _on_seat_count_changed(count: int) -> void:
	session_layer.request_set_seat_count(count)
## 添加 AI 席请求
## @signal_listener
func _on_add_ai_requested() -> void:
	session_layer.request_add_ai()
## 移除 AI 席请求
## @signal_listener
func _on_remove_ai_requested(seat_index: int) -> void:
	session_layer.request_remove_ai(seat_index)
## 团队战开关请求
## @signal_listener
func _on_team_mode_changed(enabled: bool) -> void:
	session_layer.request_set_team_mode(enabled)
## 启用队伍列表请求
## @signal_listener
func _on_team_config_changed(enabled_team_ids: PackedInt32Array) -> void:
	session_layer.request_set_team_config(enabled_team_ids)
## 席位阵营变更请求
## @signal_listener
func _on_team_changed(seat_index: int, team_id: int) -> void:
	session_layer.request_set_team(seat_index, team_id)
## 排座模式变更请求
## @signal_listener
func _on_arrangement_mode_changed(mode: int) -> void:
	session_layer.request_set_arrangement(mode)
## 昵称提交请求
## @signal_listener
func _on_nickname_submitted(nickname: String) -> void:
	session_layer.request_set_nickname(nickname)

## 房间关闭/失败：错误文案用户可见并停留后切回主菜单；正常离开直接回菜单
## @signal_listener
func _on_room_closed(reason: StringName) -> void:
	if _leaving:
		return
	_leaving = true
	_kill_view_tween()
	if reason == &"left":
		lobby_layer.visible = false
		table_frame.visible = false
		GlobalConsole._print("RoomShell:已退出房间")
		await _return_to_menu()
		return
	table_frame.visible = false
	_apply_final_chrome_state(ROOM)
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
