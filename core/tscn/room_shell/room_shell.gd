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
## 终局结果播报在中央文本管理器中的生成器身份（不与 GameHintProvider 冲突）
const MATCH_RESULT_PROVIDER_ID: int = -1001
## 托管中状态在中央文本管理器中的生成器身份（不与提示/终局播报冲突）
const HOSTING_PROVIDER_ID: int = -1002
## 牌桌中央托管中提示文案
const HOSTING_CENTER_TEXT: String = "托管中 · 按 Ctrl 取消托管"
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
## 交流插件消息数据脚本（预加载常量；无头模式不依赖全局类缓存）
const PluginMessageScript: Script = preload("res://core/Class/Shared/Plugin/PluginMessageData.gd")
## 房间席位数据脚本（预加载常量；无头模式不依赖全局类缓存）
const RoomSeatDataScript: Script = preload("res://core/Class/Shared/RoomRules/RoomSeatData.gd")
## 聊天面板场景（M6-2 Worker 产出，由房间外壳装配）
const ChatPanelScene: PackedScene = preload("res://core/tscn/room_shell/chat_panel/chat_panel.tscn")
## 抛射砸蛋插件场景（M6-3 Worker 产出，由房间外壳装配）
const EggPluginScene: PackedScene = preload("res://core/tscn/room_shell/egg_plugin/egg_plugin.tscn")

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
## 对局已结束并回到房间（提前结束或正常回房）
## @emitter
signal game_ended()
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
## 常驻插件宿主节点
@onready var plugin_slot: Node = $PluginSlot
## 对局内核装配槽（闲置牌桌与内核共用此装配位）
@onready var match_slot: Node = $TableFrame/TableViewport/MatchSlot

## 最近一次用户可见错误文案（空串表示无错误）
var last_error_text: String = ""
## 是否已开始返回主菜单（防重入）
var _leaving: bool = false
## 待冲刷的延迟动作队列
var _pending_deferred_actions: Array[Callable] = []
## 是否已安排延迟动作冲刷
var _deferred_flush_scheduled: bool = false
## 闲置牌桌实例（main_game 渲染层+内核宿主）
var _idle_table: Node = null
## 是否已启动游戏（防重复装配/重复开局）
var _started: bool = false
## 本局终局结果是否已播报（播报期间托管中提示与收回入口让位）
var _match_result_announced: bool = false
## 客户端托管接管服务端托管的过渡中标记（过渡期间允许两者短暂并存）
var _client_hosting_takeover_pending: bool = false

## 是否存在在途正式开局请求（防连点重复发请求；结束或失败时清除）
var _start_in_flight: bool = false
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
## 本局稳定最终席位索引 -> player_id 映射（含 AI 席，供 AI 席牌桌锚点）
var _match_seat_player_ids: Dictionary[int, int] = {}
## 已装配的聊天面板实例
var _chat_panel: Control = null
## 已装配的抛射砸蛋插件实例
var _egg_plugin: CanvasLayer = null
## 最近一次有效砸蛋目标用户 id（无悬停目标时回落）
var _last_egg_target_user_id: int = 0
## G 键按下是否已转交插件（松开仅在此标记为真时转交，避免抢走文本输入）
var _egg_projectile_key_forwarded: bool = false
## 中键按下是否已转交插件（松开仅在此标记为真时转交）
var _egg_activation_forwarded: bool = false
## 用户锚点无效时的返回哨兵（离线、不可见或无提供者）
const INVALID_USER_ANCHOR: Vector2 = Vector2(-1.0, -1.0)
## 按视图模式登记的用户锚点提供者（ROOM/TABLE -> Callable，返回本层局部坐标）
var _anchor_providers: Dictionary[int, Callable] = {}

## 就绪：切 EXPAND、标记托管、隐藏连接中内容、装闲置牌桌并启动会话
## @side_effect
func _ready() -> void:
	_previous_aspect = get_window().content_scale_aspect
	get_window().content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
	_launch_context = GlobalRegistry.get_launch_context()
	_launch_context.room_shell_hosted = true
	lobby_layer.visible = false
	table_frame.visible = false
	lobby_layer.leave_requested.connect(_on_leave_requested)
	lobby_layer.start_requested.connect(_on_start_requested)
	lobby_layer.table_clicked.connect(_on_table_clicked)
	lobby_layer.ready_toggled.connect(_on_ready_toggled)
	lobby_layer.kick_requested.connect(_on_kick_requested)
	lobby_layer.spectate_requested.connect(_on_spectate_requested)
	lobby_layer.take_seat_requested.connect(_on_take_seat_requested)
	lobby_layer.seat_count_changed.connect(_on_seat_count_changed)
	lobby_layer.add_ai_requested.connect(_on_add_ai_requested)
	lobby_layer.remove_ai_requested.connect(_on_remove_ai_requested)
	lobby_layer.game_mode_changed.connect(_on_game_mode_changed)
	lobby_layer.team_count_changed.connect(_on_team_count_changed)
	lobby_layer.team_changed.connect(_on_team_changed)
	lobby_layer.arrangement_mode_changed.connect(_on_arrangement_mode_changed)
	lobby_layer.nickname_submitted.connect(_on_nickname_submitted)
	lobby_layer.reclaim_requested.connect(_on_reclaim_button_requested)
	session_layer.room_closed.connect(_on_room_closed)
	session_layer.room_ready.connect(_on_room_ready)
	session_layer.room_state_changed.connect(_on_room_state_changed)
	session_layer.user_pack_changed.connect(_on_user_pack_changed)
	session_layer.match_result_received.connect(_on_match_result_received)
	session_layer.room_notice_shown.connect(_on_room_notice_shown)
	session_layer.match_started.connect(_on_match_started)
	session_layer.match_ended.connect(_on_match_ended)
	if not GlobalConsole.c_start.is_connected(_on_click_start_requested):
		GlobalConsole.c_start.connect(_on_click_start_requested)
	if not GlobalConsole.c_reclaim.is_connected(_on_reclaim_control_requested):
		GlobalConsole.c_reclaim.connect(_on_reclaim_control_requested)
	if not GlobalConsole.c_snapshot.is_connected(_on_snapshot_command_requested):
		GlobalConsole.c_snapshot.connect(_on_snapshot_command_requested)
	session_layer.rebuild_slot_callback = rebuild_match_slot
	session_layer.rebuild_render_root_callback = rebuild_render_root
	session_layer.reclaim_eligibility_callback = _is_player_eligible_for_reclaim
	session_layer.snapshot_requested.connect(_on_snapshot_requested)
	session_layer.player_rebind_requested.connect(_on_player_rebind_requested)
	session_layer.control_switch_requested.connect(_on_control_switch_requested)
	session_layer.agent_hosting_switch_requested.connect(_on_agent_hosting_switch_requested)
	session_layer.active_match_seat_disconnected.connect(_on_active_match_seat_disconnected)
	session_layer.active_match_seat_reconnected.connect(_on_active_match_seat_reconnected)
	session_layer.viewer_player_changed.connect(_on_viewer_player_changed)
	session_layer.rebuild_finished.connect(_on_match_rebuild_finished)
	session_layer.agent_hosting_notified.connect(_on_agent_hosting_notified)
	register_user_anchor_provider(ROOM, Callable(self, "_resolve_lobby_user_anchor_local"))
	register_user_anchor_provider(TABLE, Callable(self, "_resolve_table_user_anchor_local"))
	_instantiate_idle_table()
	_bind_hosting_ctrl_input()

	_mount_plugins()
	if not get_viewport().size_changed.is_connected(_on_viewport_size_changed):
		get_viewport().size_changed.connect(_on_viewport_size_changed)
	_sync_table_input_mode()
	_layout_table_frame(get_viewport_rect().size)
	_queue_deferred_action(session_layer.start_from_launch_context)

## 立即冲刷延迟动作队列（FIFO、冲刷内新入队继续处理；默认延迟路径保留）
## @side_effect
func flush_deferred_actions() -> void:
	_deferred_flush_scheduled = false
	while not _pending_deferred_actions.is_empty():
		var action: Callable = _pending_deferred_actions.pop_front()
		action.call()
## 登记延迟动作并保证只安排一次延迟冲刷
## @internal
func _queue_deferred_action(action: Callable) -> void:
	_pending_deferred_actions.append(action)
	if not _deferred_flush_scheduled:
		_deferred_flush_scheduled = true
		flush_deferred_actions.call_deferred()
## 退出场景树：复位托管标志与窗口缩放模式，中止 Tween 并断开视口尺寸监听
## @side_effect
func _exit_tree() -> void:
	_kill_view_tween()
	_start_in_flight = false
	if GlobalConsole.c_start.is_connected(_on_click_start_requested):
		GlobalConsole.c_start.disconnect(_on_click_start_requested)
	if GlobalConsole.c_reclaim.is_connected(_on_reclaim_control_requested):
		GlobalConsole.c_reclaim.disconnect(_on_reclaim_control_requested)
	if GlobalConsole.c_snapshot.is_connected(_on_snapshot_command_requested):
		GlobalConsole.c_snapshot.disconnect(_on_snapshot_command_requested)
	if _launch_context != null:
		_launch_context.set_room_shell_click_start(false)
		_launch_context.room_shell_hosted = false
	if is_instance_valid(get_window()):
		get_window().content_scale_aspect = _previous_aspect
	if is_instance_valid(get_viewport()) and get_viewport().size_changed.is_connected(_on_viewport_size_changed):
		get_viewport().size_changed.disconnect(_on_viewport_size_changed)

## 处理交互行为轮盘输入（在 GUI 之前接管中键/G 键与右键/指针，避免牌桌与面板控件吞掉鼠标事件）
## @side_effect
func _input(event: InputEvent) -> void:
	if not _handle_egg_input(event):
		return
	get_viewport().set_input_as_handled()

## 处理全局快捷键：ESC 分级为关轮盘→收起聊天→失焦输入→TABLE 退回 ROOM；T 开关聊天窗口
## @side_effect
func _unhandled_input(event: InputEvent) -> void:
	var key_event: InputEventKey = event as InputEventKey
	if key_event == null:
		return
	if not key_event.pressed or key_event.echo:
		return
	var viewport: Viewport = get_viewport()
	if viewport == null:
		return
	var focus_owner: Control = viewport.gui_get_focus_owner()
	if key_event.keycode == KEY_ESCAPE:
		if _chat_panel != null and _chat_panel.has_method("is_open") and bool(_chat_panel.is_open()):
			_chat_panel.close_panel()
			viewport.set_input_as_handled()
			return
		if focus_owner is LineEdit:
			focus_owner.release_focus()
			viewport.set_input_as_handled()
			return
		if _view_mode == TABLE and not _leaving:
			set_view_mode(ROOM, true)
			viewport.set_input_as_handled()
		return
	if key_event.keycode == KEY_CTRL or key_event.physical_keycode == KEY_CTRL:
		if _leaving or _match_result_announced:
			return
		if _is_text_input_focused():
			return
		if not _started or not session_layer.is_match_active():
			return
		if is_local_seat_hosted():
			request_reclaim_control()
			viewport.set_input_as_handled()
			return
		_toggle_client_hosting()
		viewport.set_input_as_handled()
		return
	if key_event.keycode == KEY_T:
		if _is_text_input_focused():
			return
		if _chat_panel == null or not _chat_panel.has_method("toggle_panel"):
			return
		if bool(_chat_panel.is_open()):
			_chat_panel.close_panel()
			viewport.set_input_as_handled()
			return
		_chat_panel.open_panel()
		viewport.set_input_as_handled()

## 请求离开房间（房主离开即解散房间）
## @side_effect
func request_leave() -> void:
	if _leaving:
		return
	session_layer.leave_room(&"left")
## 大厅离开按钮请求：局中房主改为提前结束对局回房，其余保持离开房间回主菜单
## @signal_listener
func _on_leave_requested() -> void:
	if _leaving:
		return
	if _started and session_layer.is_host() and session_layer.is_match_active():
		_stop_active_system()
		session_layer.request_end_match()
		return
	request_leave()
## 停止当前对局内核处理（幂等）：停命令栈与计时器并断开调试指令，随后由回房卸载
## @side_effect
func _stop_active_system() -> void:
	if _idle_table == null:
		return
	var system: Node = _idle_table.get_node_or_null("System")
	if system != null and system.has_method(&"shutdown_match"):
		if system.has_signal(&"victory_decided") and system.victory_decided.is_connected(_on_system_victory_decided):
			system.victory_decided.disconnect(_on_system_victory_decided)
		if system.has_signal(&"agent_hosting_requested") and system.agent_hosting_requested.is_connected(_on_system_agent_hosting_requested):
			system.agent_hosting_requested.disconnect(_on_system_agent_hosting_requested)
		system.shutdown_match()
## 当前是否满足仅房主牌桌点击启动：未开局、本地房主、房间内仅房主、已连接且无在途启动
func can_click_start() -> bool:
	if _leaving or _started or _start_in_flight:
		return false
	if not session_layer.is_host():
		return false
	if GlobalTransport.network_manager.connection_state != NetworkManager.ConnectionState.CONNECTED:
		return false
	return session_layer.is_host_only()
## 同步 LaunchContext 仅房主点击启动标志（提示文本与启动区启停监听该标志）
## @side_effect
func _sync_room_click_start() -> void:
	if _launch_context == null:
		return
	_launch_context.set_room_shell_click_start(can_click_start())
## 牌桌启动区点击（GlobalConsole.c_start）：仅房主独自在房且未开局时转为正式开局请求
## @signal_listener
func _on_click_start_requested() -> void:
	if not can_click_start():
		return
	start_game()
## 对局结束（房主提前结束或服务器广播）：停机卸载内核、重置牌桌并回到房间
## @signal_listener
func _on_match_ended(_ended_match_id: int) -> void:
	if _leaving or not _started:
		return
	_stop_active_system()
	_started = false
	_match_result_announced = false
	_start_in_flight = false
	_match_user_player_ids.clear()
	_match_seat_player_ids.clear()
	_pending_snapshot_users.clear()
	_kill_view_tween()
	rebuild_match_slot()
	table_frame.visible = true
	lobby_layer.set_match_running(false, session_layer.is_host())
	if session_layer.room_state != null:
		_render_room_state()
	_sync_room_click_start()
	set_view_mode(ROOM, true)
	_sync_table_input_mode()
	game_ended.emit()
	_sync_hosting_status()
## 房主系统判定终局胜负：请求会话层广播结果并安排结算播报后的回房
## @signal_listener
func _on_system_victory_decided(result: MatchResult) -> void:
	if _leaving:
		return
	session_layer.finish_match_victory(result)
## 收到终局结果（房主本地或客户端广播）：中央文本播报胜利/平局
## @signal_listener
func _on_match_result_received(result: MatchResult) -> void:
	_announce_match_result(result)
## 中央文本播报终局结果：获胜玩家 id 经对局映射反查 user_id 后取 UserPack 权威昵称，平局显示平局
## @side_effect
func _announce_match_result(result: MatchResult) -> void:
	if result == null:
		return
	_match_result_announced = true
	_sync_hosting_status()
	var text: String = "平局"
	if not result.is_draw:
		var winner_names: PackedStringArray = PackedStringArray()
		for winner_player_id: int in result.winner_player_ids:
			var winner_user_id: int = 0
			for candidate_user_id: int in _match_user_player_ids.keys():
				if int(_match_user_player_ids[candidate_user_id]) == winner_player_id:
					winner_user_id = candidate_user_id
					break
			winner_names.append(_member_name(session_layer.get_room_state(), winner_user_id) if winner_user_id > 0 else "玩家%d" % winner_player_id)
		text = "%s 获胜" % "、".join(winner_names) if not winner_names.is_empty() else "对局结束"
	var render_control: RenderControl = _resolve_current_render_control()
	if render_control == null or render_control.render_context == null:
		return
	render_control.render_context.text_manager.push_text(RenderArea.DefaultArea.CENTER, RenderContext.PUBLIC_PLAYER_ID, MATCH_RESULT_PROVIDER_ID, text)

## 静默重建完成后按渲染态恢复终局播报：结算期快照恢复（重连/加入）补中央文本，已播报则跳过
## @side_effect
func _announce_match_result_from_state() -> void:
	if _leaving or _match_result_announced:
		return
	var render_control: RenderControl = _resolve_current_render_control()
	if render_control == null or render_control.render_context == null:
		return
	var state_manager: RenderStateManager = render_control.render_context.state_manager
	if state_manager == null or not state_manager.is_match_settling():
		return
	var result: MatchResult = MatchResult.new()
	result.winner_team_ids = state_manager.get_winner_team_ids()
	result.winner_player_ids = state_manager.get_winner_player_ids()
	result.is_draw = state_manager.is_match_draw()
	_announce_match_result(result)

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

## 注册某视图模式的用户锚点提供者（提供者返回本层局部坐标；无效返回 (-1,-1)）
## @side_effect
func register_user_anchor_provider(view_mode: int, provider: Callable) -> void:
	_anchor_providers[view_mode] = provider
## 解析用户在屏幕（全局画布）坐标系中的锚点；离线、不可见或无提供者返回 INVALID_USER_ANCHOR
## @pure
func resolve_user_anchor(user_id: int) -> Vector2:
	if user_id <= 0:
		return INVALID_USER_ANCHOR
	if not _anchor_providers.has(_view_mode):
		return INVALID_USER_ANCHOR
	var provider: Callable = _anchor_providers[_view_mode]
	if not provider.is_valid():
		return INVALID_USER_ANCHOR
	var local_anchor: Vector2 = provider.call(user_id)
	if local_anchor.x < 0.0 or local_anchor.y < 0.0:
		return INVALID_USER_ANCHOR
	if _view_mode == TABLE:
		return table_frame.get_global_transform() * local_anchor
	if _view_mode == ROOM:
		return lobby_layer.get_global_transform() * local_anchor
	return INVALID_USER_ANCHOR

## 实例化闲置牌桌到 MatchSlot（main_game 托管模式不装配 System）
## @factory
func _instantiate_idle_table() -> void:
	_idle_table = IDLE_TABLE_SCENE.instantiate()
	_idle_table.name = &"IdleTable"
	match_slot.add_child(_idle_table)
## 仅重建渲染根 Control：保留 System/Timer/AgentManager 等兄弟节点挂载，返回新 RenderControl
## @side_effect
func rebuild_render_root() -> RenderControl:
	if _idle_table == null:
		return null
	var old_control: Node = _idle_table.get_node_or_null("Control")
	if old_control != null:
		_idle_table.remove_child(old_control)
		old_control.queue_free()
	var template: Node = IDLE_TABLE_SCENE.instantiate()
	var new_control: Control = template.get_node_or_null("Control") as Control
	if new_control == null:
		template.free()
		return null
	template.remove_child(new_control)
	template.free()
	new_control.name = &"Control"
	_idle_table.add_child(new_control)
	return new_control as RenderControl
## 重建 MatchSlot：卸载旧牌桌并新建同场景实例，返回新 RenderControl（不销毁房间外壳）
## @side_effect
func rebuild_match_slot() -> RenderControl:
	var preserve_render_ai: bool = false
	if _started and _idle_table != null:
		var old_agent_manager: Node = _idle_table.get_node_or_null("AgentManager")
		if old_agent_manager != null and old_agent_manager.render_module != null:
			preserve_render_ai = bool(old_agent_manager.render_module.is_enabled())
	if _idle_table != null:
		if _idle_table.get_parent() == match_slot:
			match_slot.remove_child(_idle_table)
		_idle_table.queue_free()
		_idle_table = null
	_instantiate_idle_table()
	_bind_hosting_ctrl_input()

	if _idle_table == null:
		return null
	if preserve_render_ai:
		var new_agent_manager: Node = _idle_table.get_node_or_null("AgentManager")
		if new_agent_manager != null and new_agent_manager.render_module != null:
			new_agent_manager.render_module.set_enabled(true)
	var rebuilt_control: RenderControl = _idle_table.get_node_or_null("Control") as RenderControl
	if _started:
		_sync_hosting_status()
	return rebuilt_control

## 视口尺寸变化：退出停留期间忽略重排，其余中止进行中缓动并按当前模式瞬时重排
## @signal_listener
func _on_viewport_size_changed() -> void:
	if _leaving:
		return
	var was_transitioning: bool = is_view_transitioning()
	_kill_view_tween()
	_layout_table_frame(get_viewport_rect().size)
	if _chat_panel != null and _chat_panel.has_method("set_drag_bounds"):
		_chat_panel.set_drag_bounds(Rect2(Vector2.ZERO, get_viewport_rect().size))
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
		_sync_hosting_status()
		return
	_apply_final_chrome_state(mode)
	_sync_hosting_status()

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

## 按开局状态与当前视图模式同步牌桌输入拦截规则（TABLE 且可点击启动时允许牌桌接收第二击）
## @side_effect
func _sync_table_input_mode() -> void:
	var allow_table_input: bool = (_started and _view_mode == TABLE) or (_view_mode == TABLE and can_click_start())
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
	lobby_layer.set_match_running(false, session_layer.is_host())
	if session_layer.room_state == null:
		lobby_layer.show_lobby(mode == LaunchContext.Mode.CREATE)
	if session_layer.room_state != null:
		_render_room_state()
	room_stage.play_expand_hook()
	_sync_room_click_start()
	_sync_table_input_mode()
	_layout_table_frame(get_viewport_rect().size)

## 点击缩置牌桌热区回调：从 ROOM 缓动切至 TABLE（仅房主二次点击牌桌中心才启动）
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

## 房主请求正式开局（幂等且单在途）；仅 CREATE 且连接就绪可调用
## @delegates(SessionLayer.request_start_match)
func start_game() -> bool:
	if _leaving or _started or _start_in_flight:
		return false
	if session_layer.get_mode() != LaunchContext.Mode.CREATE:
		return false
	if not session_layer.is_host():
		return false
	if GlobalTransport.network_manager.connection_state != NetworkManager.ConnectionState.CONNECTED:
		return false
	_start_in_flight = true
	_sync_room_click_start()
	var error_code: StringName = session_layer.request_start_match()
	if error_code != &"" or not _started:
		_start_in_flight = false
		_sync_room_click_start()
	return error_code == &"" and _started

## 判断 JOIN 客机收到开局后是否需要请求全量快照：仅中途加入/重连补发的开局（needs_snapshot=true）需要，完整开局直接消费与主机同序的渲染请求流
## @pure
func should_request_snapshot_for_start(data: Variant) -> bool:
	if session_layer == null or session_layer.get_mode() != LaunchContext.Mode.JOIN:
		return false
	return data != null and bool(data.needs_snapshot)
## 收到正式开局数据：房主装配 System 并按权威参战席开局，随后缓动进入 TABLE 视图
## @signal_listener
func _on_match_started(data: Variant) -> void:
	if _leaving or _started:
		return
	_match_result_announced = false
	_started = true
	_start_in_flight = false
	_sync_room_click_start()
	table_frame.visible = true
	lobby_layer.set_match_running(true, session_layer.is_host())
	if session_layer.room_state != null:
		_render_room_state()
	_match_user_player_ids.clear()
	_match_seat_player_ids.clear()
	if data != null and data.members != null:
		for member: Variant in data.members:
			if member == null:
				continue
			var member_player_id: int = int(member.player_id)
			if member_player_id <= 0:
				continue
			_match_seat_player_ids[int(member.seat_index)] = member_player_id
			if int(member.owner_user_id) > 0:
				_match_user_player_ids[int(member.owner_user_id)] = member_player_id
			if int(member.controller_user_id) > 0:
				_match_user_player_ids[int(member.controller_user_id)] = member_player_id
	if session_layer.get_mode() == LaunchContext.Mode.CREATE:
		if _idle_table != null and _idle_table.has_method(&"mount_system"):
			_idle_table.mount_system()
		GlobalTransport.transport.apply_remote_match_start(int(data.match_id))
		var system: Node = _idle_table.get_node_or_null("System") if _idle_table != null else null
		if system != null and system.has_method(&"start_match"):
			if not system.snapshot_captured.is_connected(_on_system_snapshot_captured):
				system.snapshot_captured.connect(_on_system_snapshot_captured)
			if system.has_signal(&"victory_decided"):
				system.victory_decided.connect(_on_system_victory_decided)
			if system.has_signal(&"agent_hosting_requested"):
				system.agent_hosting_requested.connect(_on_system_agent_hosting_requested)
			system.start_match(data.members)
	set_view_mode(TABLE, true)
	if should_request_snapshot_for_start(data):
		session_layer.request_match_snapshot()
	game_started.emit()
	_sync_hosting_status()
## 服务器侧收到快照请求：登记待发并请求在原子边界抓取快照
## @signal_listener
func _on_snapshot_requested(user_id: int) -> void:
	if session_layer.get_mode() != LaunchContext.Mode.CREATE or _idle_table == null:
		return
	var system: Node = _idle_table.get_node_or_null("System")
	if system == null or not system.has_method(&"request_snapshot"):
		return
	_pending_snapshot_users[user_id] = true
	system.request_snapshot(user_id, session_layer.resolve_viewer_player_id(user_id))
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
	var player_id: int = _resolve_match_player_id_for_user(owner_user_id)
	if player_id > 0:
		_match_user_player_ids[owner_user_id] = player_id
		system.apply_control_switch(player_id, new_peer_id)
## 服务端 Agent 托管切换：由挂载空间挂载/保留代理，不改写玩家 peer 与 user 映射
## @signal_listener
func _on_agent_hosting_switch_requested(owner_user_id: int) -> void:
	if _leaving or session_layer.get_mode() != LaunchContext.Mode.CREATE or _idle_table == null:
		return
	var player_id: int = _resolve_match_player_id_for_user(owner_user_id)
	if player_id <= 0:
		return
	_match_user_player_ids[owner_user_id] = player_id
	_attach_hosting_agent(player_id)
## 为托管席挂载系统层 Agent：保留 Player.peer_id 与 peer 校验映射，仅清理待处理请求并刷新响应权
## @side_effect
func _attach_hosting_agent(player_id: int) -> bool:
	if _idle_table == null:
		return false
	var system: Node = _idle_table.get_node_or_null("System")
	if system == null:
		return false
	var player: Player = system.game_state.player_manager.get_player_by_id(player_id)
	if player == null or player.is_dead:
		return false
	var agent_manager: Node = _idle_table.get_node_or_null("AgentManager")
	if agent_manager == null or agent_manager.system_module == null:
		return false
	agent_manager.system_module.attach_agent(player_id)
	system.operation_handler.apply_control_switch(player_id, player.peer_id)
	return agent_manager.system_module.has_agent(player_id)
## 解析用户在权威席位/对局映射中的 player_id：优先按 controller_user_id，其次 owner_user_id，最后回落开局映射
## @pure
func _resolve_match_player_id_for_user(user_id: int) -> int:
	if user_id <= 0:
		return 0
	if session_layer != null and session_layer.room_state != null:
		for raw_controller_seat: Variant in session_layer.room_state.seats:
			if raw_controller_seat != null and int(raw_controller_seat.player_id) > 0 and int(raw_controller_seat.controller_user_id) == user_id:
				return int(raw_controller_seat.player_id)
		for raw_owner_seat: Variant in session_layer.room_state.seats:
			if raw_owner_seat != null and int(raw_owner_seat.player_id) > 0 and int(raw_owner_seat.owner_user_id) == user_id:
				return int(raw_owner_seat.player_id)
	return int(_match_user_player_ids.get(user_id, 0))
## 按权威席位表同步玩家/控制者到 player_id 映射（接管与归属变化时双端一致）
## @side_effect
func _sync_match_user_player_ids_from_room_state() -> void:
	if session_layer == null or session_layer.room_state == null:
		return
	for raw_seat: Variant in session_layer.room_state.seats:
		if raw_seat == null or int(raw_seat.player_id) <= 0:
			continue
		var mapped_player_id: int = int(raw_seat.player_id)
		if int(raw_seat.owner_user_id) > 0:
			_match_user_player_ids[int(raw_seat.owner_user_id)] = mapped_player_id
		if int(raw_seat.controller_user_id) > 0:
			_match_user_player_ids[int(raw_seat.controller_user_id)] = mapped_player_id
## 活跃对局中在座成员断线：存活玩家立即转服务器 Agent 托管（阵亡场外玩家不托管）
## @signal_listener
func _on_active_match_seat_disconnected(user_id: int, _seat_index: int) -> void:
	if _leaving or session_layer.get_mode() != LaunchContext.Mode.CREATE or _idle_table == null:
		return
	var player_id: int = int(_match_user_player_ids.get(user_id, 0))
	if player_id <= 0:
		return
	_ensure_player_hosted(player_id)
## 活跃对局中在座成员重连：原主重连且席位仍处于服务器 Agent 托管时自动收回为原主本人（阵亡场外玩家不收回）
## @signal_listener
func _on_active_match_seat_reconnected(user_id: int, seat_index: int) -> void:
	if _leaving or session_layer.get_mode() != LaunchContext.Mode.CREATE or _idle_table == null:
		return
	var system: Node = _idle_table.get_node_or_null("System")
	if system == null or not system.has_method(&"apply_control_switch"):
		return
	var player_id: int = int(_match_user_player_ids.get(user_id, 0))
	if player_id <= 0:
		return
	var player: Player = system.game_state.player_manager.get_player_by_id(player_id)
	if player == null or player.is_dead or player.seat_index < 0:
		return
	session_layer.switch_seat_controller(seat_index, user_id, RoomSeatDataScript.ControllerKind.OWNER_HUMAN)
## 系统层请求挂机托管：存活玩家转服务器 Agent 托管
## @signal_listener
func _on_system_agent_hosting_requested(player_id: int, _reason: StringName) -> void:
	if _leaving or session_layer.get_mode() != LaunchContext.Mode.CREATE or _idle_table == null:
		return
	_ensure_player_hosted(player_id)
## 确保玩家席位由服务器 Agent 托管：房间席非托管则切换席位，已是托管席则补齐系统层挂载
## @side_effect
func _ensure_player_hosted(player_id: int) -> void:
	var system: Node = _idle_table.get_node_or_null("System")
	if system == null or not system.has_method(&"apply_control_switch"):
		return
	var player: Player = system.game_state.player_manager.get_player_by_id(player_id)
	if player == null or player.is_dead:
		return
	var seat: Variant = _find_room_seat_by_player_id(player_id)
	if seat == null:
		return
	if int(seat.controller_kind) == RoomSeatDataScript.ControllerKind.SERVER_AGENT and int(seat.controller_user_id) == 0:
		if system.has_agent_for_player(player_id):
			return
		_attach_hosting_agent(player_id)
		return
	session_layer.host_seat_by_player_id(player_id)
## 按对局玩家 id 查找房间席位数据；未找到返回 null
## @nullable_pure
func _find_room_seat_by_player_id(player_id: int) -> Variant:
	if session_layer.room_state == null:
		return null
	for raw_seat: Variant in session_layer.room_state.seats:
		if raw_seat != null and int(raw_seat.player_id) == player_id:
			return raw_seat
	return null
## 系统快照抓取回调：对仍待发的用户单播 SnapshotApply 渲染请求
## @signal_listener
func _on_system_snapshot_captured(viewer_user_id: int, snapshot: Variant) -> void:
	if session_layer.get_mode() == LaunchContext.Mode.CREATE and viewer_user_id == session_layer.get_self_user_id():
		if session_layer.apply_control_snapshot(snapshot):
			session_layer.finish_match_rebuild()
			return
		session_layer.abort_match_rebuild()
		return
	if not _pending_snapshot_users.has(viewer_user_id):
		return
	_pending_snapshot_users.erase(viewer_user_id)
	_send_match_snapshot(viewer_user_id, snapshot)
## 本端观察视角随控制权切换发生变化：重建渲染根 Control 并按新视角重授全量快照（旧控制端切公开视角，新控制端收私有快照）
## @signal_listener
func _on_viewer_player_changed(_previous_player_id: int, _new_player_id: int) -> void:
	if _leaving or not _started or not session_layer.is_match_active() or _idle_table == null:
		return
	_switch_control_view()
## 控制权切换视角流水线：静默缓冲 + 仅重建渲染根 Control + 按当前视角取全量快照（房主本地直通）
## @side_effect
func _switch_control_view() -> void:
	if session_layer.get_mode() == LaunchContext.Mode.CREATE:
		session_layer.begin_match_rebuild()
		if rebuild_render_root() == null:
			session_layer.abort_match_rebuild()
			return
		_sync_hosting_status()
		var system: Node = _idle_table.get_node_or_null("System")
		if system == null or not system.has_method(&"request_snapshot"):
			session_layer.abort_match_rebuild()
			return
		var self_user_id: int = session_layer.get_self_user_id()
		system.request_snapshot(self_user_id, session_layer.resolve_viewer_player_id(self_user_id))
		return
	var render_control: RenderControl = session_layer.prepare_control_view_switch()
	if render_control == null:
		session_layer.abort_match_rebuild()
		return
	_sync_hosting_status()
	session_layer.request_match_snapshot()
## 本端用户是否存在处于服务器 Agent 托管且已绑定 player_id 的在座席位（仅活跃对局内有效）
## @pure
func is_local_seat_hosted() -> bool:
	if _leaving or session_layer == null or not session_layer.is_match_active():
		return false
	var self_user_id: int = session_layer.get_self_user_id()
	if self_user_id <= 0 or session_layer.room_state == null:
		return false
	for raw_seat: Variant in session_layer.room_state.seats:
		if raw_seat == null:
			continue
		if (
			int(raw_seat.owner_user_id) == self_user_id
			and int(raw_seat.controller_kind) == RoomSeatDataScript.ControllerKind.SERVER_AGENT
			and int(raw_seat.player_id) > 0
		):
			return true
	return false
## 同步托管中状态到大厅（状态后缀与收回按钮）与牌桌中央文本；系统层托管生效时抑制客户端托管以保持互斥
## @side_effect
func _sync_hosting_status() -> void:
	if _leaving:
		return
	var server_hosted: bool = is_local_seat_hosted()
	if not server_hosted:
		_client_hosting_takeover_pending = false
	if server_hosted and _is_client_hosted() and not _client_hosting_takeover_pending:
		_disable_client_hosting()
	var hosted: bool = (server_hosted or _is_client_hosted()) and _started and session_layer.is_match_active() and not _match_result_announced
	if lobby_layer != null and lobby_layer.has_method(&"set_hosting_state"):
		lobby_layer.set_hosting_state(hosted, server_hosted)
	_apply_hosting_center_text(hosted)
## 本端是否处于客户端托管（渲染层本地 AI 托管开关开启）
## @pure
func _is_client_hosted() -> bool:
	if _idle_table == null:
		return false
	var agent_manager: Node = _idle_table.get_node_or_null("AgentManager")
	if agent_manager == null or agent_manager.render_module == null:
		return false
	return bool(agent_manager.render_module.is_enabled())
## 关闭客户端托管
## @side_effect
func _disable_client_hosting() -> void:
	if _idle_table == null:
		return
	var agent_manager: Node = _idle_table.get_node_or_null("AgentManager")
	if agent_manager == null or agent_manager.render_module == null:
		return
	agent_manager.render_module.set_enabled(false)
## 绑定闲置牌桌 AgentManager：由房间外壳统一接管 CTRL 托管输入并转发客户端托管状态变化
## @side_effect
func _bind_hosting_ctrl_input() -> void:
	if _idle_table == null:
		return
	var agent_manager: Node = _idle_table.get_node_or_null("AgentManager")
	if agent_manager == null or agent_manager.render_module == null:
		return
	if agent_manager.has_method(&"set_hosting_input_external"):
		agent_manager.set_hosting_input_external(true)
	if not agent_manager.render_module.hosting_state_changed.is_connected(_on_client_hosting_state_changed):
		agent_manager.render_module.hosting_state_changed.connect(_on_client_hosting_state_changed)
## 切换客户端托管开关（CTRL 在未处于系统层托管时调用）
## @side_effect
func _toggle_client_hosting() -> void:
	if _idle_table == null:
		return
	var agent_manager: Node = _idle_table.get_node_or_null("AgentManager")
	if agent_manager == null or agent_manager.render_module == null:
		return
	agent_manager.render_module.toggle()
## 客户端托管开关变化：刷新托管中显示
## @signal_listener
func _on_client_hosting_state_changed(_enabled: bool) -> void:
	_sync_hosting_status()
## 按托管中状态推送或清除牌桌中央文本（仅 TABLE 视图显示）
## @side_effect
func _apply_hosting_center_text(hosted: bool) -> void:
	var render_control: RenderControl = _resolve_current_render_control()
	if render_control == null or render_control.render_context == null:
		return
	var text_manager: CenterTextManager = render_control.render_context.text_manager
	if text_manager == null:
		return
	if hosted and _view_mode == TABLE:
		text_manager.push_text(RenderArea.DefaultArea.CENTER, RenderContext.PUBLIC_PLAYER_ID, HOSTING_PROVIDER_ID, HOSTING_CENTER_TEXT)
		return
	text_manager.clear_text(RenderArea.DefaultArea.CENTER, RenderContext.PUBLIC_PLAYER_ID, HOSTING_PROVIDER_ID)
## 托管收回资格校验：玩家存活且在座（供会话层收回通道使用）
## @pure
func _is_player_eligible_for_reclaim(player_id: int) -> bool:
	if _idle_table == null:
		return false
	var system: Node = _idle_table.get_node_or_null("System")
	if system == null:
		return false
	var game_state: Variant = system.game_state
	if game_state == null or game_state.player_manager == null:
		return false
	var player: Player = game_state.player_manager.get_player_by_id(player_id)
	return player != null and not player.is_dead and player.seat_index >= 0
## 大厅收回按钮入口
## @signal_listener
func _on_reclaim_button_requested() -> void:
	if _leaving or _match_result_announced:
		return
	if not is_local_seat_hosted():
		return
	request_reclaim_control()
## 静默重建期结束：新渲染根重新同步托管中状态
## @signal_listener
func _on_match_rebuild_finished() -> void:
	_sync_hosting_status()
	_announce_match_result_from_state()
## 收到服务端 AI 托管通知：仅 JOIN 客机在活跃对局且本端席位处于托管时响应
## @signal_listener
func _on_agent_hosting_notified() -> void:
	if _leaving or not _started or _match_result_announced:
		return
	if _idle_table == null or session_layer == null:
		return
	if session_layer.get_mode() != LaunchContext.Mode.JOIN:
		return
	if not session_layer.is_match_active() or not is_local_seat_hosted():
		return
	_apply_client_agent_hosting_response()

## 客户端 AI 托管过渡响应：启用渲染层本地 AI 并自动取消服务端 AI 托管；失败回滚本地 AI
## @side_effect
func _apply_client_agent_hosting_response() -> bool:
	if _leaving or _match_result_announced or _idle_table == null:
		return false
	if not is_local_seat_hosted():
		return false
	var agent_manager: Node = _idle_table.get_node_or_null("AgentManager")
	if agent_manager == null or agent_manager.render_module == null:
		return false
	if not agent_manager.is_processing():
		agent_manager.initialize_render(_resolve_current_render_control())
	if not agent_manager.is_processing():
		return false
	var was_enabled: bool = bool(agent_manager.render_module.is_enabled())
	_client_hosting_takeover_pending = true
	agent_manager.render_module.set_enabled(true)
	var reclaim_error: StringName = request_reclaim_control()
	if reclaim_error != &"":
		_client_hosting_takeover_pending = false
		agent_manager.render_module.set_enabled(was_enabled)
		return false
	return true
## 请求收回被服务器 Agent 托管的本人席位控制权（经房间轻量化信息通道）
func request_reclaim_control() -> StringName:
	if _leaving:
		return &"closing"
	return session_layer.request_reclaim_control()
## 控制台收回托管指令入口
## @signal_listener
func _on_reclaim_control_requested() -> void:
	request_reclaim_control()
## 控制台指令：强制请求服务端发送全量快照并启动渲染层全量重建（测试用）
## @side_effect
func _on_snapshot_command_requested() -> void:
	if _leaving or not _started or not session_layer.is_match_active():
		GlobalConsole._print("c_snapshot：当前不在活跃对局中")
		return
	if session_layer.get_mode() == LaunchContext.Mode.JOIN:
		var join_error: StringName = session_layer.request_match_snapshot()
		if join_error != &"":
			GlobalConsole._print("c_snapshot：请求全量快照失败（%s）" % String(join_error))
		return
	session_layer.begin_match_rebuild()
	if rebuild_render_root() == null:
		session_layer.abort_match_rebuild()
		GlobalConsole._print("c_snapshot：重建渲染根失败")
		return
	var system: Node = _idle_table.get_node_or_null("System") if _idle_table != null else null
	if system == null or not system.has_method(&"request_snapshot"):
		session_layer.abort_match_rebuild()
		GlobalConsole._print("c_snapshot：系统未就绪")
		return
	var host_error: StringName = session_layer.request_match_snapshot()
	if host_error != &"":
		session_layer.abort_match_rebuild()
		GlobalConsole._print("c_snapshot：请求全量快照失败（%s）" % String(host_error))
		return
## 序列化快照并单播给目标用户所在 peer（协议负载编码失败则放弃）
## @side_effect
func _send_match_snapshot(user_id: int, snapshot: Variant) -> void:
	var peer_id: int = GlobalTransport.security_manager.get_peer_id_by_user(user_id)
	if peer_id <= 1:
		return
	var payload: PackedByteArray = SnapshotSerializerScript.serialize(snapshot)
	if payload.is_empty():
		return
	GlobalTransport.send_render_request(peer_id, RenderRequest.SnapshotApply.new(payload))

## 房间态变化：离开或牌桌未就绪时跳过；非 ROOM 态或转场中仅记脏，落回 ROOM 终态时补渲染
## @signal_listener
func _on_room_state_changed(_state: Variant) -> void:
	_sync_hosting_status()
	if _started:
		_sync_match_user_player_ids_from_room_state()
		if _view_mode == TABLE:
			_refresh_table_identity_labels()
	_sync_room_click_start()
	if _leaving or not table_frame.visible:
		return
	if _view_mode != ROOM or is_view_transitioning():
		_room_state_dirty = true
		return
	_room_state_dirty = false
	_render_room_state()
## 用户级属性包变化：离开或牌桌未就绪时跳过；非 ROOM 态或转场中仅记脏，落回 ROOM 终态时补渲染
## @signal_listener
func _on_user_pack_changed(_pack: Variant) -> void:
	if _leaving or not table_frame.visible:
		return
	if _view_mode == TABLE:
		_refresh_table_identity_labels()
	if _view_mode != ROOM or is_view_transitioning():
		_room_state_dirty = true
		return
	_room_state_dirty = false
	_render_room_state()
## 刷新牌桌玩家卡身份标识：向玩家区渲染项重发数据请求，由卡面重读 UserPack 昵称与在线态
## @side_effect
func _refresh_table_identity_labels() -> void:
	var render_control: RenderControl = _resolve_current_render_control()
	if render_control == null or render_control.render_context == null:
		return
	var players_area: ItemRenderArea = render_control.render_context.get_players_area()
	if players_area == null:
		return
	for raw_item: RenderItem in players_area.items_pool:
		if raw_item == null or not is_instance_valid(raw_item) or raw_item.data == null:
			continue
		raw_item.data_requested.emit(raw_item, RenderEvent.NULL_EVENT)

## 房间操作被拒提示：写入大厅状态文案
## @signal_listener
func _on_room_notice_shown(error_code: StringName, text: String) -> void:
	if error_code != &"" and _client_hosting_takeover_pending:
		_client_hosting_takeover_pending = false
		_sync_hosting_status()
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
	vm.game_mode = int(state.game_mode)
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
	if session_layer != null and session_layer.has_method("get_user_pack"):
		var pack: Variant = session_layer.get_user_pack(user_id)
		if pack != null and not String(pack.user_name).is_empty():
			return String(pack.user_name)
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
## 游戏模式切换请求
## @signal_listener
func _on_game_mode_changed(mode: int) -> void:
	session_layer.request_set_game_mode(mode)
## 队伍数量变更请求
## @signal_listener
func _on_team_count_changed(count: int) -> void:
	session_layer.request_set_team_count(count)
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
	if _chat_panel != null:
		_chat_panel.clear_messages()
		if _chat_panel.has_method("close_panel"):
			_chat_panel.close_panel()
	if _egg_plugin != null:
		if _egg_plugin.has_method("cancel_wheel"):
			_egg_plugin.cancel_wheel()
		if _egg_plugin.has_method("finish_all_projectiles"):
			_egg_plugin.finish_all_projectiles()
	_start_in_flight = false
	_sync_room_click_start()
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

## 大厅默认锚点提供者：返回用户在席位/观战列表行中心的 LobbyLayer 局部坐标
## @pure
func _resolve_lobby_user_anchor_local(user_id: int) -> Vector2:
	if lobby_layer == null or not lobby_layer.visible:
		return INVALID_USER_ANCHOR
	if not lobby_layer.has_method("get_user_anchor_local"):
		return INVALID_USER_ANCHOR
	return lobby_layer.get_user_anchor_local(user_id)
## 牌桌默认锚点提供者：返回该用户在玩家卡面中心的牌桌子视口局部坐标；观战者回落底部观战锚点，离线返回无效
## @pure
func _resolve_table_user_anchor_local(user_id: int) -> Vector2:
	if plugin_slot == null or not plugin_slot.is_room_member(user_id):
		return INVALID_USER_ANCHOR
	var player_id: int = int(_match_user_player_ids.get(user_id, 0))
	if player_id <= 0:
		return Vector2(TABLE_SIZE.x * 0.5, TABLE_SIZE.y - 24.0)
	return _resolve_table_player_anchor_local(player_id)
## 按玩家 id 返回玩家卡面中心的牌桌子视口局部坐标；玩家卡不存在或不可见返回无效
## @pure
func _resolve_table_player_anchor_local(player_id: int) -> Vector2:
	var render_control: RenderControl = _resolve_current_render_control()
	if render_control == null or render_control.render_context == null:
		return INVALID_USER_ANCHOR
	var players_area: ItemRenderArea = render_control.render_context.get_players_area()
	if players_area == null or not players_area.is_visible_in_tree():
		return INVALID_USER_ANCHOR
	for raw_item: RenderItem in players_area.items_pool:
		if raw_item == null or not is_instance_valid(raw_item):
			continue
		if raw_item.data == null or int(raw_item.data.get_id()) != player_id:
			continue
		if not raw_item.is_visible_in_tree():
			continue
		return raw_item.get_global_rect().get_center()
	return INVALID_USER_ANCHOR
## 解析砸蛋目标玩家的 RenderItem/大厅行区域屏幕尺寸；解析不到返回 ZERO（插件使用兜底尺寸）
## @pure
func _resolve_egg_target_area_size(target_key: int) -> Vector2:
	if target_key < 0:
		return _resolve_match_player_area_size(-target_key)
	if target_key > 0 and _started and _view_mode == TABLE:
		var player_id: int = int(_match_user_player_ids.get(target_key, 0))
		if player_id > 0:
			return _resolve_match_player_area_size(player_id)
	if target_key > 0 and lobby_layer != null and lobby_layer.has_method("get_user_area_size_global"):
		return lobby_layer.get_user_area_size_global(target_key)
	return Vector2.ZERO
## 解析对局玩家在牌桌区的 RenderItem 屏幕尺寸（子视口局部矩形乘以牌桌全局缩放）；找不到返回 ZERO
## @pure
func _resolve_match_player_area_size(player_id: int) -> Vector2:
	if player_id <= 0:
		return Vector2.ZERO
	var render_control: RenderControl = _resolve_current_render_control()
	if render_control == null or render_control.render_context == null:
		return Vector2.ZERO
	var players_area: ItemRenderArea = render_control.render_context.get_players_area()
	if players_area == null or not players_area.is_visible_in_tree():
		return Vector2.ZERO
	for raw_item: RenderItem in players_area.items_pool:
		if raw_item == null or not is_instance_valid(raw_item):
			continue
		if raw_item.data == null or int(raw_item.data.get_id()) != player_id:
			continue
		if not raw_item.is_visible_in_tree():
			continue
		var local_rect_size: Vector2 = raw_item.get_global_rect().size
		var table_scale: Vector2 = table_frame.get_global_transform().get_scale().abs()
		return Vector2(local_rect_size.x * absf(table_scale.x), local_rect_size.y * absf(table_scale.y))
	return Vector2.ZERO
## 取当前 MatchSlot 内的 RenderControl（闲置牌桌或已装配内核）
## @nullable_pure
func _resolve_current_render_control() -> RenderControl:
	if match_slot == null:
		return null
	for child: Node in match_slot.get_children():
		var render_control: RenderControl = child.get_node_or_null("Control") as RenderControl
		if render_control != null:
			return render_control
	return null
## 装配常驻交流插件：聊天面板默认隐藏可拖动、抛射砸蛋插件挂在 PluginSlot，并接线到插件消息宿主与本地批次调度
## @side_effect
func _mount_plugins() -> void:
	if plugin_slot == null:
		return
	_chat_panel = ChatPanelScene.instantiate() as Control
	if _chat_panel != null:
		plugin_slot.add_child(_chat_panel)
		_chat_panel.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
		var viewport_size: Vector2 = get_viewport_rect().size
		_chat_panel.size = Vector2(420.0, 260.0)
		_chat_panel.position = Vector2(24.0, maxf(16.0, viewport_size.y - 300.0))
		if _chat_panel.has_method("set_drag_bounds"):
			_chat_panel.set_drag_bounds(Rect2(Vector2.ZERO, viewport_size))
		_chat_panel.message_submitted.connect(_on_chat_message_submitted)
	_egg_plugin = EggPluginScene.instantiate() as CanvasLayer
	if _egg_plugin != null:
		plugin_slot.add_child(_egg_plugin)
		if _egg_plugin.has_signal("behavior_released"):
			_egg_plugin.behavior_released.connect(_on_egg_behavior_released)
		if _egg_plugin.has_signal("projectile_released"):
			_egg_plugin.projectile_released.connect(_on_egg_projectile_released)
	if plugin_slot.has_signal("plugin_message_received"):
		plugin_slot.plugin_message_received.connect(_on_plugin_message_received)
	if plugin_slot.has_signal("plugin_history_resynced"):
		plugin_slot.plugin_history_resynced.connect(_on_plugin_history_resynced)
	if plugin_slot.has_signal("local_egg_batch_ready"):
		plugin_slot.local_egg_batch_ready.connect(_on_local_egg_batch_ready)
## 聊天面板提交回调：把文本交给插件宿主发送
## @signal_listener
func _on_chat_message_submitted(text: String) -> void:
	if plugin_slot == null:
		return
	plugin_slot.request_send_chat(text)
## 插件消息到达本端：聊天追加到面板，砸蛋按双方锚点启动抛射
## @signal_listener
func _on_plugin_message_received(message: Variant) -> void:
	if message == null:
		return
	if int(message.kind) == int(PluginMessageScript.KIND_CHAT):
		_append_chat_message(message)
		return
	_launch_egg_message(message)
## 聊天历史补发回调：按顺序追加到聊天面板
## @signal_listener
func _on_plugin_history_resynced(history: Array) -> void:
	for raw_message: Variant in history:
		if raw_message == null:
			continue
		if int(raw_message.kind) == int(PluginMessageScript.KIND_CHAT):
			_append_chat_message(raw_message)
## 把一条聊天消息消息追加到面板（发送者标签取权威成员名，缺失回落 PlayerN）
## @side_effect
func _append_chat_message(message: Variant) -> void:
	if _chat_panel == null:
		return
	_chat_panel.append_message(_plugin_sender_label(int(message.sender_user_id)), String(message.text))
## 启动砸蛋抛射：发送者走用户锚点，目标按目标键（user_id 或 AI 席）解析锚点；任一方无效则跳过；批次按 count 均摊
## @side_effect
func _launch_egg_message(message: Variant) -> void:
	if _egg_plugin == null:
		return
	var sender_anchor: Vector2 = resolve_user_anchor(int(message.sender_user_id))
	var target_key: int = int(message.target_user_id)
	if target_key <= 0 and int(message.target_player_id) > 0:
		target_key = -int(message.target_player_id)
	var target_anchor: Vector2 = _resolve_egg_anchor(target_key)
	if sender_anchor == INVALID_USER_ANCHOR or target_anchor == INVALID_USER_ANCHOR:
		return
	var count: int = clampi(int(message.count), 1, 10)
	if _egg_plugin.has_method("launch_egg_batch"):
		var target_area_size: Vector2 = _resolve_egg_target_area_size(target_key)
		_egg_plugin.launch_egg_batch(int(message.item_id), sender_anchor, target_anchor, count, hash(int(message.sender_user_id)) & 0x7fffffff, target_area_size)
		return
	_egg_plugin.launch_egg(int(message.item_id), sender_anchor, target_anchor)
## 读取插件消息发送者的展示名
## @pure
func _plugin_sender_label(user_id: int) -> String:
	var state: Variant = session_layer.get_room_state() if session_layer != null else null
	return _member_name(state, user_id)
## 当前是否存在聚焦中的文本输入控件（LineEdit/TextEdit）
## @pure
func _is_text_input_focused() -> bool:
	var viewport: Viewport = get_viewport()
	if viewport == null:
		return false
	var focus_owner: Control = viewport.gui_get_focus_owner()
	return focus_owner is LineEdit or focus_owner is TextEdit

## 本端用户 id（会话层未就绪时回落房主 1）
## @pure
func _local_user_id() -> int:
	if session_layer != null and session_layer.has_method("get_self_user_id"):
		var self_id: int = int(session_layer.get_self_user_id())
		if self_id > 0:
			return self_id
	return 1

## 当前是否处于卡牌拖拽中（拖拽期间屏蔽 G/中键 交互快捷键）
## @pure
func _is_card_dragging() -> bool:
	var render_control: RenderControl = _resolve_current_render_control()
	if render_control == null or render_control.render_context == null:
		return false
	return render_control.render_context.get_dragged_card() != null

## 处理交互行为轮盘输入（中键长按开总轮盘/短按释放行为，G 长按开投掷物子轮盘/短按释放投掷物，ESC/右键取消）；返回是否已消费事件
## @side_effect
func _handle_egg_input(event: InputEvent) -> bool:
	if _egg_plugin == null or not _egg_plugin.has_method("is_wheel_open"):
		return false
	var wheel_open: bool = bool(_egg_plugin.is_wheel_open())
	var key_event: InputEventKey = event as InputEventKey
	if key_event != null:
		if key_event.keycode == KEY_ESCAPE and key_event.pressed and not key_event.echo and wheel_open:
			if _egg_plugin.has_method("cancel_wheel"):
				_egg_plugin.cancel_wheel()
			get_viewport().set_input_as_handled()
			return true
		if key_event.keycode == KEY_G and not key_event.echo:
			return _handle_egg_projectile_key(key_event.pressed)
	var motion_event: InputEventMouseMotion = event as InputEventMouseMotion
	if motion_event != null:
		if wheel_open and _egg_plugin.has_method("update_wheel_pointer"):
			_egg_plugin.update_wheel_pointer(_mouse_screen_pos())
		return false
	var button_event: InputEventMouseButton = event as InputEventMouseButton
	if button_event != null:
		if button_event.button_index == MOUSE_BUTTON_RIGHT and button_event.pressed and wheel_open:
			if _egg_plugin.has_method("cancel_wheel"):
				_egg_plugin.cancel_wheel()
			get_viewport().set_input_as_handled()
			return true
		if button_event.button_index == MOUSE_BUTTON_MIDDLE:
			return _handle_egg_activation_button(button_event.pressed)
	return false

## 处理 G 键按下/松开：按下过滤文本输入与卡牌拖拽后转交插件，松开仅在按下已转交时消费并转交
## @side_effect
func _handle_egg_projectile_key(pressed: bool) -> bool:
	if pressed:
		if _is_text_input_focused() or _is_card_dragging():
			return false
		if not _egg_plugin.has_method("handle_projectile_key_down"):
			return false
		_egg_projectile_key_forwarded = true
		_egg_plugin.handle_projectile_key_down(_mouse_screen_pos())
		get_viewport().set_input_as_handled()
		return true
	if not _egg_projectile_key_forwarded:
		return false
	_egg_projectile_key_forwarded = false
	if _egg_plugin.has_method("handle_projectile_key_up"):
		_egg_plugin.handle_projectile_key_up(_mouse_screen_pos())
	get_viewport().set_input_as_handled()
	return true

## 处理鼠标中键按下/松开：按下过滤文本输入与卡牌拖拽后转交插件，松开仅在按下已转交时消费并转交
## @side_effect
func _handle_egg_activation_button(pressed: bool) -> bool:
	if pressed:
		if _is_text_input_focused() or _is_card_dragging():
			return false
		if not _egg_plugin.has_method("handle_activation_button_down"):
			return false
		_egg_activation_forwarded = true
		_egg_plugin.handle_activation_button_down(_mouse_screen_pos())
		get_viewport().set_input_as_handled()
		return true
	if not _egg_activation_forwarded:
		return false
	_egg_activation_forwarded = false
	if _egg_plugin.has_method("handle_activation_button_up"):
		_egg_plugin.handle_activation_button_up(_mouse_screen_pos())
	get_viewport().set_input_as_handled()
	return true

## 插件行为释放回调：标点、表情走占位框架，投掷物复用投掷提交
## @signal_listener
func _on_egg_behavior_released(behavior: int) -> void:
	if _egg_plugin == null:
		return
	match behavior:
		0:
			_release_ping_behavior()
		1:
			_release_emote_behavior()
		2:
			_handle_projectile_release(int(_egg_plugin.get_selected_item_id()))
		_:
			pass

## 插件投掷物释放回调：按当前选中道具提交投掷
## @signal_listener
func _on_egg_projectile_released(item_id: int) -> void:
	_handle_projectile_release(item_id)

## 按选中道具提交投掷到解析出的目标
## @side_effect
func _handle_projectile_release(item_id: int) -> void:
	var target_key: int = resolve_egg_target()
	if target_key == 0:
		return
	submit_egg_throw(target_key, item_id)

## 标点行为占位：在公开目标锚点或当前指针位置落点标点
## @side_effect
func _release_ping_behavior() -> void:
	if _egg_plugin == null or not _egg_plugin.has_method("show_ping_marker"):
		return
	var anchor: Vector2 = resolve_ping_anchor(_mouse_screen_pos())
	if anchor == INVALID_USER_ANCHOR:
		return
	_egg_plugin.show_ping_marker(anchor)

## 表情行为占位：在本地发送者锚点旁发出气泡
## @side_effect
func _release_emote_behavior() -> void:
	if _egg_plugin == null or not _egg_plugin.has_method("show_emote_bubble"):
		return
	var anchor: Vector2 = resolve_user_anchor(_local_user_id())
	if anchor == INVALID_USER_ANCHOR:
		return
	_egg_plugin.show_emote_bubble(int(_egg_plugin.get_selected_emote_id()), anchor)

## 读取当前视口指针屏幕坐标
## @pure
func _mouse_screen_pos() -> Vector2:
	return get_viewport().get_mouse_position()

## 读取当前砸蛋目标键：未开局为房间内人类成员 user_id（正）；对局中为除投掷者自身外的全部玩家 player_id（负编码 -player_id）
## @pure
func get_egg_target_keys() -> Array[int]:
	if plugin_slot == null:
		return []
	if not _started or _match_seat_player_ids.is_empty():
		if plugin_slot.has_method("get_room_target_keys"):
			return plugin_slot.get_room_target_keys()
		return []
	var result: Array[int] = []
	var self_player_id: int = int(_match_user_player_ids.get(_local_user_id(), 0))
	for raw_player_id: Variant in _match_seat_player_ids.values():
		var player_id: int = int(raw_player_id)
		if player_id > 0 and player_id != self_player_id:
			result.append(-player_id)
	return result

## 解析目标键对应的屏幕全局锚点：正数为人类用户 user_id，负数为对局玩家 player_id
## @pure
func _resolve_egg_anchor(target_key: int) -> Vector2:
	if target_key > 0:
		return resolve_user_anchor(target_key)
	if target_key < 0:
		return _resolve_match_player_anchor(-target_key)
	return INVALID_USER_ANCHOR

## 解析对局玩家 player_id 的屏幕全局锚点：牌桌取玩家卡面中心；房间视图按 user 映射回退到大厅行
## @pure
func _resolve_match_player_anchor(player_id: int) -> Vector2:
	if player_id <= 0:
		return INVALID_USER_ANCHOR
	if _view_mode == TABLE:
		var table_local: Vector2 = _resolve_table_player_anchor_local(player_id)
		if table_local.x < 0.0 or table_local.y < 0.0:
			return INVALID_USER_ANCHOR
		return table_frame.get_global_transform() * table_local
	if _view_mode == ROOM:
		for raw_user_id: Variant in _match_user_player_ids.keys():
			if int(_match_user_player_ids[raw_user_id]) == player_id:
				return resolve_user_anchor(int(raw_user_id))
	return INVALID_USER_ANCHOR

## 解析当前砸蛋目标键：优先鼠标附近锚点的其他房间玩家，其次上次目标，最后首个其他房间玩家
## 目标键：人类成员为正 user_id，AI 席为 -(seat_index + 1)
## @pure
func resolve_egg_target() -> int:
	if plugin_slot == null:
		return 0
	var self_id: int = _local_user_id()
	var mouse_pos: Vector2 = get_viewport().get_mouse_position()
	var best_target_key: int = 0
	var best_distance: float = 120.0
	var fallback_target_key: int = 0
	var target_keys: Array[int] = get_egg_target_keys()
	for member_target_key: int in target_keys:
		if member_target_key == self_id:
			continue
		if fallback_target_key == 0:
			fallback_target_key = member_target_key
		var anchor: Vector2 = _resolve_egg_anchor(member_target_key)
		if anchor == INVALID_USER_ANCHOR:
			continue
		var distance: float = anchor.distance_to(mouse_pos)
		if distance < best_distance:
			best_distance = distance
			best_target_key = member_target_key
	if best_target_key != 0:
		return best_target_key
	if _last_egg_target_user_id != 0 and target_keys.has(_last_egg_target_user_id):
		return _last_egg_target_user_id
	return fallback_target_key

## 解析标点公开目标锚点：仅取鼠标 120px 内最近的公开目标（其他玩家与 AI 席）锚点，未命中直接返回当前指针位置
## @pure
func resolve_ping_anchor(mouse_pos: Vector2) -> Vector2:
	if mouse_pos.x < 0.0 or mouse_pos.y < 0.0:
		return INVALID_USER_ANCHOR
	if plugin_slot == null:
		return mouse_pos
	var self_id: int = _local_user_id()
	var best_anchor: Vector2 = INVALID_USER_ANCHOR
	var best_distance: float = 120.0
	for member_target_key: int in get_egg_target_keys():
		if member_target_key == self_id:
			continue
		var anchor: Vector2 = _resolve_egg_anchor(member_target_key)
		if anchor == INVALID_USER_ANCHOR:
			continue
		var distance: float = anchor.distance_to(mouse_pos)
		if distance < best_distance:
			best_distance = distance
			best_anchor = anchor
	if best_anchor != INVALID_USER_ANCHOR:
		return best_anchor
	return mouse_pos

## 提交一次界面砸蛋投掷：校验目标为其他房间玩家（含 AI 席）且双方锚点有效后进入本地冷却调度
## @side_effect
func submit_egg_throw(target_key: int, item_id: int) -> bool:
	if plugin_slot == null or not plugin_slot.has_method("request_local_throw"):
		return false
	if target_key == 0 or target_key == _local_user_id():
		return false
	if not get_egg_target_keys().has(target_key):
		return false
	var sender_anchor: Vector2 = resolve_user_anchor(_local_user_id())
	var target_anchor: Vector2 = _resolve_egg_anchor(target_key)
	if sender_anchor == INVALID_USER_ANCHOR or target_anchor == INVALID_USER_ANCHOR:
		return false
	_last_egg_target_user_id = target_key
	return bool(plugin_slot.request_local_throw(target_key, item_id))

## 本地砸蛋批次就绪：复检自砸与双方锚点后提交协议消息；服务端全房广播，投掷者经广播回包本地渲染
## @signal_listener
func _on_local_egg_batch_ready(target_key: int, item_id: int, count: int) -> void:
	if plugin_slot == null:
		return
	if target_key == 0 or target_key == _local_user_id():
		return
	var sender_anchor: Vector2 = resolve_user_anchor(_local_user_id())
	var target_anchor: Vector2 = _resolve_egg_anchor(target_key)
	if sender_anchor == INVALID_USER_ANCHOR or target_anchor == INVALID_USER_ANCHOR:
		return
	var target_user_id: int = target_key if target_key > 0 else 0
	var target_player_id: int = -target_key if target_key < 0 else 0
	plugin_slot.request_send_egg(target_user_id, item_id, count, target_player_id)
