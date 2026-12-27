## 独立三态可拖动聊天面板：展示聊天消息与轻预览并提交输入文本；文本原样提交，不解析命令、不调用 GlobalConsole。
extends Control

#==signals==
## 提交聊天文本（文本原样，空文本不发射）
## @emitter
signal message_submitted(text: String)
## 聊天面板已打开
## @emitter
signal panel_opened()
## 聊天面板已关闭
## @emitter
signal panel_closed()
## 未读消息计数变化
## @emitter
signal unread_count_changed(count: int)

#==constants==
## 关闭态轻预览停留时长（秒）
const PREVIEW_DURATION_SECONDS: float = 6.0
## 顶部可拖动标题栏高度（像素）
const DRAG_BAR_HEIGHT: float = 32.0
## 关闭态轻预览淡出时长（秒）
const PREVIEW_FADE_SECONDS: float = 0.35
## 关闭态轻预览最大字符数
const PREVIEW_MAX_LENGTH: int = 60
## 判定滚动条位于底部的像素容差
const SCROLL_BOTTOM_EPSILON: float = 4.0
## 面板最多保留的消息条数
const MAX_MESSAGES: int = 50

#==properties==
## 面板背景板
@onready var background: Panel = $Background
## 顶部可拖动标题栏
@onready var header: Panel = $Header
## 标题栏未读数量徽标
@onready var unread_badge: Label = $UnreadBadge
## 消息滚动容器
@onready var messages_scroll: ScrollContainer = $MessagesScroll
## 消息列表容器（按追加顺序排列）
@onready var messages_container: VBoxContainer = $MessagesScroll/MessagesContainer
## 向上翻阅时提示回到底部的新消息按钮
@onready var button_new_message: Button = $ButtonNewMessage
## 聊天输入框
@onready var input_edit: LineEdit = $InputEdit
## 发送按钮
@onready var send_button: Button = $ButtonSend
## 关闭态轻预览面板
@onready var preview_panel: PanelContainer = $PreviewPanel
## 关闭态轻预览文本标签
@onready var preview_label: Label = $PreviewPanel/PreviewLabel
## 面板当前是否处于展开态
var _is_open: bool = false
## 关闭期间累积的未读消息数
var _unread_count: int = 0
## 关闭态收到消息时是否自动显示轻预览
var _auto_preview_enabled: bool = true
## 当前轻预览停留与淡出补间
var _preview_tween: Tween = null
## 外部指定的窗口拖动钳位矩形
var _drag_bounds: Rect2 = Rect2()
## 是否已通过 set_drag_bounds 指定自定义钳位范围
var _has_custom_drag_bounds: bool = false
## 当前是否处于标题栏拖动中
var _dragging: bool = false
## 拖动起始时的全局指针坐标
var _drag_start_global_pos: Vector2 = Vector2.ZERO
## 拖动起始时的面板位置
var _drag_start_panel_pos: Vector2 = Vector2.ZERO
## 展开态追加消息后等待布局完成并滚动到底部的标记
var _pending_scroll_to_bottom: bool = false

#==public_methods==
## 展开聊天窗口：显示主体内容、清空未读并发射信号、延迟聚焦输入框
## @side_effect
func open_panel() -> void:
	if _is_open:
		return
	_is_open = true
	_hide_preview()
	_hide_new_message_button()
	_apply_open_visuals(true)
	_unread_count = 0
	_update_unread_badge()
	unread_count_changed.emit(0)
	panel_opened.emit()
	_pending_scroll_to_bottom = true
	_scroll_to_bottom.call_deferred()
	_focus_input.call_deferred()
## 关闭聊天窗口：隐藏主体内容、释放输入焦点、发射关闭信号
## @side_effect
func close_panel() -> void:
	if not _is_open:
		return
	_is_open = false
	_pending_scroll_to_bottom = false
	if _dragging:
		end_drag()
	if input_edit.has_focus():
		input_edit.release_focus()
	_hide_new_message_button()
	_apply_open_visuals(false)
	panel_closed.emit()
## 按当前开关状态切换展开与关闭
## @delegates(open_panel, close_panel)
func toggle_panel() -> void:
	if _is_open:
		close_panel()
		return
	open_panel()
## 查询面板当前是否处于展开态
## @pure
func is_open() -> bool:
	return _is_open
## 获取当前未读消息数量
## @pure
func get_unread_count() -> int:
	return _unread_count
## 将未读计数清零并刷新徽标
## @side_effect
func mark_read() -> void:
	if _unread_count == 0:
		return
	_unread_count = 0
	_update_unread_badge()
	unread_count_changed.emit(0)
## 设置拖动钳位边界并对当前位置重新钳位
## @side_effect
func set_drag_bounds(bounds: Rect2) -> void:
	_drag_bounds = bounds
	_has_custom_drag_bounds = true
	position = _clamp_position_to_bounds(position)
## 开始拖动窗口（记录全局起始指针与面板起始坐标）
## @side_effect
func begin_drag(global_pos: Vector2) -> void:
	_dragging = true
	_drag_start_global_pos = global_pos
	_drag_start_panel_pos = position
## 更新窗口拖动位置并按当前边界钳位
## @side_effect
func update_drag(global_pos: Vector2) -> void:
	if not _dragging:
		return
	var drag_delta: Vector2 = global_pos - _drag_start_global_pos
	position = _clamp_position_to_bounds(_drag_start_panel_pos + drag_delta)
## 结束窗口拖动
## @side_effect
func end_drag() -> void:
	_dragging = false
## 查询关闭态轻预览当前是否可见
## @pure
func is_preview_visible() -> bool:
	return preview_panel != null and preview_panel.visible and preview_panel.modulate.a > 0.0
## 开关关闭态自动轻预览；关闭时立即隐藏正在展示的预览
## @side_effect
func set_auto_preview_enabled(enabled: bool) -> void:
	_auto_preview_enabled = enabled
	if not enabled:
		_hide_preview()
## 按调用顺序追加一条消息：关闭态累加未读并触发轻预览，展开态按滚动位置决定自动滚底或提示新消息
## @side_effect
func append_message(sender_label: String, text: String) -> void:
	var was_at_bottom: bool = _is_scroll_at_bottom()
	var message_label: Label = Label.new()
	message_label.name = "MessageLabel"
	message_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	message_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	message_label.text = "%s：%s" % [sender_label, text]
	messages_container.add_child(message_label)
	while messages_container.get_child_count() > MAX_MESSAGES:
		var oldest_message: Node = messages_container.get_child(0)
		messages_container.remove_child(oldest_message)
		oldest_message.queue_free()
	if not _is_open:
		_unread_count += 1
		_update_unread_badge()
		unread_count_changed.emit(_unread_count)
		if _auto_preview_enabled:
			_show_preview(_format_preview_text(sender_label, text))
		return
	if was_at_bottom:
		_hide_new_message_button()
		_pending_scroll_to_bottom = true
		_scroll_to_bottom.call_deferred()
		return
	_pending_scroll_to_bottom = false
	_show_new_message_button()
## 清空全部已展示消息并隐藏新消息提示
## @side_effect
func clear_messages() -> void:
	_pending_scroll_to_bottom = false
	_hide_new_message_button()
	for message_node: Node in messages_container.get_children():
		messages_container.remove_child(message_node)
		message_node.queue_free()
## 输入框当前是否持有焦点
## @pure
func is_input_focused() -> bool:
	return input_edit.has_focus()
## 清空输入框文本
## @side_effect
func clear_input() -> void:
	input_edit.text = ""

#==private_methods==
## 初始化：保持根节点透传鼠标、连接滚动条与视口尺寸信号、落入默认关闭态
## @side_effect
func _ready() -> void:
	visible = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.custom_minimum_size.y = DRAG_BAR_HEIGHT
	var v_scroll_bar: VScrollBar = messages_scroll.get_v_scroll_bar()
	if v_scroll_bar != null:
		v_scroll_bar.changed.connect(_on_v_scroll_bar_changed)
		v_scroll_bar.value_changed.connect(_on_v_scroll_bar_value_changed)
	var viewport: Viewport = get_viewport()
	if viewport != null and not viewport.size_changed.is_connected(_on_viewport_size_changed):
		viewport.size_changed.connect(_on_viewport_size_changed)
	_hide_preview()
	_hide_new_message_button()
	_update_unread_badge()
	_apply_open_visuals(false)
## 退出场景树：中止预览补间并断开视口尺寸监听
## @side_effect
func _exit_tree() -> void:
	_kill_preview_tween()
	var viewport: Viewport = get_viewport()
	if is_instance_valid(viewport) and viewport.size_changed.is_connected(_on_viewport_size_changed):
		viewport.size_changed.disconnect(_on_viewport_size_changed)
## 发送按钮按下时提交当前输入
## @signal_listener
func _on_button_send_pressed() -> void:
	_submit_input()
## 输入框回车时提交当前输入
## @signal_listener
func _on_input_edit_text_submitted(_text: String) -> void:
	if input_edit.text.strip_edges().is_empty():
		close_panel()
		return
	_submit_input()
## 新消息按钮点击时滚动到底部并隐藏提示
## @signal_listener
func _on_button_new_message_pressed() -> void:
	_pending_scroll_to_bottom = false
	_scroll_to_bottom()
	_hide_new_message_button()
## 标题栏输入处理：左键按下/移动/松开驱动窗口拖动
## @signal_listener
func _on_header_gui_input(event: InputEvent) -> void:
	if not _is_open:
		return
	var mouse_button: InputEventMouseButton = event as InputEventMouseButton
	if mouse_button != null and mouse_button.button_index == MOUSE_BUTTON_LEFT:
		if mouse_button.pressed:
			begin_drag(mouse_button.global_position)
			header.accept_event()
			return
		if _dragging:
			end_drag()
			header.accept_event()
		return
	var mouse_motion: InputEventMouseMotion = event as InputEventMouseMotion
	if mouse_motion != null and _dragging:
		update_drag(mouse_motion.global_position)
		header.accept_event()
## 视口尺寸变化时按当前钳位边界重新约束窗口位置
## @signal_listener
func _on_viewport_size_changed() -> void:
	position = _clamp_position_to_bounds(position)
## 滚动条范围变化：若待自动滚底则在布局更新后落到底部
## @signal_listener
func _on_v_scroll_bar_changed() -> void:
	if not _is_open or not _pending_scroll_to_bottom:
		return
	_pending_scroll_to_bottom = false
	_scroll_to_bottom()
## 滚动条数值变化：回到底部时自动隐藏新消息提示，否则取消待滚底标记
## @signal_listener
func _on_v_scroll_bar_value_changed(_value: float) -> void:
	if _is_scroll_at_bottom():
		_hide_new_message_button()
		return
	_pending_scroll_to_bottom = false
## 轻预览补间结束：隐藏预览节点
## @signal_listener
func _on_preview_tween_finished() -> void:
	_hide_preview()
## 提交当前输入文本：空文本不发射，发射后清空输入框
## @delegates(clear_input)
func _submit_input() -> void:
	var submitted_text: String = input_edit.text
	if submitted_text.is_empty():
		return
	message_submitted.emit(submitted_text)
	clear_input()
## 延迟为输入框请求焦点（仅展开态且在树内生效）
## @side_effect
func _focus_input() -> void:
	if not _is_open or not is_inside_tree():
		return
	input_edit.grab_focus()
## 同步展开/关闭态的子节点可见性与鼠标过滤模式
## @side_effect
func _apply_open_visuals(opened: bool) -> void:
	var target_filter: Control.MouseFilter = Control.MOUSE_FILTER_STOP if opened else Control.MOUSE_FILTER_IGNORE
	background.visible = opened
	background.mouse_filter = target_filter
	header.visible = opened
	header.mouse_filter = target_filter
	messages_scroll.visible = opened
	messages_scroll.mouse_filter = target_filter
	input_edit.visible = opened
	input_edit.mouse_filter = target_filter
	send_button.visible = opened
	send_button.mouse_filter = target_filter
## 刷新标题栏未读徽标显示
## @side_effect
func _update_unread_badge() -> void:
	unread_badge.text = str(_unread_count)
	unread_badge.visible = _unread_count > 0
## 显示新消息回底按钮
## @side_effect
func _show_new_message_button() -> void:
	button_new_message.visible = true
	button_new_message.mouse_filter = Control.MOUSE_FILTER_STOP
## 隐藏新消息回底按钮
## @side_effect
func _hide_new_message_button() -> void:
	button_new_message.visible = false
	button_new_message.mouse_filter = Control.MOUSE_FILTER_IGNORE
## 展示关闭态轻预览并在停留后自动淡出
## @side_effect
func _show_preview(preview_text: String) -> void:
	_kill_preview_tween()
	preview_label.text = preview_text
	preview_panel.visible = true
	preview_panel.modulate.a = 1.0
	if not is_inside_tree():
		return
	var tween: Tween = create_tween()
	_preview_tween = tween
	tween.tween_interval(PREVIEW_DURATION_SECONDS)
	tween.tween_property(preview_panel, ^"modulate:a", 0.0, PREVIEW_FADE_SECONDS)
	tween.finished.connect(_on_preview_tween_finished)
## 立即隐藏关闭态轻预览并中止补间
## @side_effect
func _hide_preview() -> void:
	_kill_preview_tween()
	if preview_panel != null:
		preview_panel.visible = false
		preview_panel.modulate.a = 0.0
## 中止并清理轻预览补间引用
## @side_effect
func _kill_preview_tween() -> void:
	if _preview_tween == null:
		return
	if _preview_tween.is_valid():
		_preview_tween.kill()
	_preview_tween = null
## 滚动消息列表到底部
## @side_effect
func _scroll_to_bottom() -> void:
	if not is_inside_tree():
		return
	var v_scroll_bar: VScrollBar = messages_scroll.get_v_scroll_bar()
	if v_scroll_bar == null:
		return
	messages_scroll.scroll_vertical = int(ceilf(v_scroll_bar.max_value))
## 判定消息滚动条当前是否处于底部
## @pure
func _is_scroll_at_bottom() -> bool:
	var v_scroll_bar: VScrollBar = messages_scroll.get_v_scroll_bar()
	if v_scroll_bar == null:
		return true
	if v_scroll_bar.max_value <= v_scroll_bar.page + SCROLL_BOTTOM_EPSILON:
		return true
	return v_scroll_bar.value + v_scroll_bar.page >= v_scroll_bar.max_value - SCROLL_BOTTOM_EPSILON
## 格式化并截断关闭态轻预览文案到最大长度
## @pure
func _format_preview_text(sender_label: String, text: String) -> String:
	var raw_text: String = "%s: %s" % [sender_label, text]
	if raw_text.length() <= PREVIEW_MAX_LENGTH:
		return raw_text
	return raw_text.left(PREVIEW_MAX_LENGTH - 1) + "…"
## 按当前有效拖动边界钳位面板坐标
## @pure
func _clamp_position_to_bounds(target_pos: Vector2) -> Vector2:
	var bounds: Rect2 = _get_effective_drag_bounds()
	if bounds.size.x <= 0.0 and bounds.size.y <= 0.0:
		return target_pos
	var max_x: float = maxf(bounds.position.x, bounds.end.x - size.x)
	var max_y: float = maxf(bounds.position.y, bounds.end.y - size.y)
	return Vector2(clampf(target_pos.x, bounds.position.x, max_x), clampf(target_pos.y, bounds.position.y, max_y))
## 获取当前有效拖动边界（自定义优先，否则当前视口矩形）
## @pure
func _get_effective_drag_bounds() -> Rect2:
	if _has_custom_drag_bounds:
		return _drag_bounds
	if is_inside_tree() and get_viewport() != null:
		return get_viewport_rect()
	return Rect2()
