extends Control

## 垂直布局容器，用于显示命令建议
@onready var vbox_container: VBoxContainer = $VBoxContainer
## 日志面板（TextEdit）
@onready var panel: TextEdit = $Panel
## 命令输入行
@onready var input_line_edit: LineEdit = $Input
## 建议列表底板
@onready var suggestion_backdrop: Panel = $SuggestionBackdrop
## 建议说明标签
@onready var hint_label: Label = $HintLabel
## 结算节点引用（外部赋值）
var settlement: Node = null
## 选择节点引用
var selection: Node = null
## 玩家面板引用
var players_panel: Node = null
## 面板显示状态
var panel_display: bool = false
## 主面板收起时的左缩进基线
var _panel_base_left: float = 0.0
## 主面板收起时的右缩进基线
var _panel_base_right: float = 0.0
## 开始节点引用
var start: Node = null
## 命令建议标签数组
var labels: Array[Node] = []
## 建议标签焦点回调的缓存，连接与断开使用同一 Callable
var _suggestion_focus_handlers: Array[Callable] = []
## 建议标签悬停回调的缓存
var _suggestion_hover_handlers: Array[Callable] = []
## 命令历史记录
var command_history: PackedStringArray = []
## 当前历史导航索引，-1 表示空输入；0 表示最新命令，1 表示前一个，依此类推
var current_history_index: int = -1
## 是否启用历史上下浏览
var history_navigation_enabled: bool = false
## 控制台原始位置
var original_position: Vector2
## 控制台展开后位置
var display_position: Vector2
## 建议列表当前页码
var current_page: int = 0
## 当前高亮建议索引
var current_selection: int = -1
## 过滤后的建议列表
var filtered: PackedStringArray = []
## 所有可用命令名的缓存
var command_suggestions: Array
## 面板位置动画 Tween 引用
var panel_tween: Tween
## 文本变化事件标记，防止递归更新
var _ignore_text_changed: bool = false
## 命令历史最大容量
const MAX_HISTORY: int = 20
## 每页显示的建议数量
const page_size: int = 9
## 左侧候选竖条宽度（像素），展开时主面板右压同等宽度
const STRIP_WIDTH: float = 150.0

# ---------- 日志优化相关 ----------
## 日志追加缓冲区
var _log_buffer: PackedStringArray = PackedStringArray()
## 当前是否正在执行刷新协程
var _is_flushing: bool = false
## 定时器，定期触发刷新
var _flush_timer: Timer = null
## 单帧最多追加行数，避免 UI 处理过重
const FLUSH_CHUNK_SIZE: int = 5
## 日志最大保留行数
const MAX_LINES: int = 100
## 定时刷新间隔（秒）
const FLUSH_INTERVAL: float = 1.0
## 缓冲区立即刷新阈值
const BATCH_FLUSH_THRESHOLD: int = 20

## 就绪：加载命令/输入/建议标签并隐藏面板
func _ready():
	_panel_base_left = panel.offset_left
	_panel_base_right = panel.offset_right
	command_load()
	input_load()
	suggestion_labels_load()
	command_suggestions = GlobalConsole.command_list.keys()
	GlobalRegistry.register_singleton(GlobalRegistry.CONSOLE_TYPE, self)
	_setup_log_optimization()
## 初始化日志优化组件：禁用编辑、启动定时刷新
func _setup_log_optimization():
	panel.editable = false
	_flush_timer = Timer.new()
	_flush_timer.wait_time = FLUSH_INTERVAL
	_flush_timer.one_shot = false
	_flush_timer.timeout.connect(_on_flush_timer_timeout)
	add_child(_flush_timer)
	_flush_timer.start()
## 定时器回调，触发分帧刷新
func _on_flush_timer_timeout():
	_flush_chunked()
## 向日志缓冲区追加文本，超过阈值立即触发刷新
func append_text(text: String):
	_log_buffer.append(text)
	if _log_buffer.size() >= BATCH_FLUSH_THRESHOLD:
		_flush_chunked()
## 启动协程分帧刷新（若未在刷新且缓冲区非空）
func _flush_chunked():
	if _is_flushing or _log_buffer.is_empty():
		return
	_is_flushing = true
	_flush_async()
## 异步协程：分帧将缓冲区内容写入面板，并自动滚动到底部
func _flush_async() -> void:
	while true:
		if _log_buffer.is_empty():
			break
		var chunk_size: int = mini(_log_buffer.size(), FLUSH_CHUNK_SIZE)
		var chunk: PackedStringArray = _log_buffer.slice(0, chunk_size)
		_log_buffer = _log_buffer.slice(chunk_size)
		panel.text = "\n".join(chunk) if panel.text.is_empty() else panel.text + "\n" + "\n".join(chunk)
		# 滚动到最后一行
		panel.set_caret_line(panel.get_line_count() - 1)
		await get_tree().process_frame
		if not is_inside_tree():
			break
	_trim_log_lines()
	# 修剪后再次滚动到底部（如果行数变化）
	panel.set_caret_line(panel.get_line_count() - 1)
	_is_flushing = false
## 修剪面板文本行数不超上限
func _trim_log_lines():
	var lines: PackedStringArray = panel.text.split("\n")
	if lines.size() > MAX_LINES:
		lines = lines.slice(lines.size() - MAX_LINES)
		panel.text = "\n".join(lines)
# ---------- 面板交互逻辑 ----------
## 动画移动面板到目标位置
func animate_panel_position(target_position: Vector2, duration: float = 0.3):
	if panel_tween and panel_tween.is_running():
		panel_tween.stop()
	panel_tween = create_tween()
	panel_tween.set_trans(Tween.TRANS_QUINT)
	panel_tween.set_ease(Tween.EASE_OUT)
	panel_tween.tween_property(self, ^"position", target_position, duration)
## 切换面板显示/隐藏
func toggle_panel_display():
	panel_display = !panel_display
	if panel_display:
		show_panel()
		return
	hide_panel()

## 显示控制台面板并聚焦输入框
func show_panel():
	animate_panel_position(display_position)
	input_line_edit.call_deferred(&"grab_focus")

## 隐藏控制台面板
func hide_panel():
	toggle_suggestions(false)
	animate_panel_position(original_position)
	get_parent().call_deferred(&"grab_focus")

## 加载可用命令列表
func command_load():
	original_position = Vector2(0, 900) - size
	display_position = Vector2(0, 900) - Vector2(0, size.y)

## 连接输入框的提交与焦点信号
func input_load():
	input_line_edit.text_submitted.connect(_on_command_submitted)
	input_line_edit.focus_entered.connect(_on_focus_entered)
	input_line_edit.focus_exited.connect(_on_focus_exited)
	input_line_edit.text_changed.connect(_on_text_changed)

## 创建建议标签节点池
func suggestion_labels_load():
	labels = vbox_container.get_children()
	_suggestion_focus_handlers.clear()
	_suggestion_hover_handlers.clear()
	vbox_container.visible = false
	for i in range(vbox_container.get_child_count()):
		labels[i].mouse_filter = Control.MOUSE_FILTER_STOP
		labels[i].focus_mode = Control.FOCUS_ALL
		labels[i].visible = false
		var focus_handler: Callable = _on_suggestion_focused.bind(i)
		_suggestion_focus_handlers.append(focus_handler)
		labels[i].connect(&"focus_entered", focus_handler)
		labels[i].connect(&"text_submitted", _suggestion_submitted)
		var click_handler: Callable = _on_suggestion_clicked.bind(i)
		labels[i].connect(&"gui_input", click_handler)
		var hover_handler: Callable = labels[i].call_deferred.bind(&"grab_focus")
		_suggestion_hover_handlers.append(hover_handler)
		labels[i].mouse_entered.connect(hover_handler)

## 输入框获得焦点：展开建议
func _on_focus_entered():
	history_navigation_enabled = true
	current_history_index = -1

## 输入框失去焦点：收起建议
func _on_focus_exited():
	history_navigation_enabled = false

## 文本变化：按前缀刷新建议列表
func _on_text_changed(new_text: String):
	if _ignore_text_changed:
		return
	# 任何文本变化都重置历史导航索引，保证下次按上键从最新命令开始
	current_history_index = -1
	if not new_text.to_lower().begins_with("c"):
		toggle_suggestions(false)
		return
	filtered = []
	filtered = command_suggestions.duplicate()
	if new_text.length() > 2:
		filtered = command_suggestions.filter(func(s): return s.to_lower().begins_with(new_text.to_lower()))
	toggle_suggestions(not filtered.is_empty())
	filtered.append("...")

## 建议被提交：填入输入框并执行
func _suggestion_submitted(suggestion: String):
	input_line_edit.text = suggestion + "()"
	input_line_edit.call_deferred(&"grab_focus")
	input_line_edit.caret_column = suggestion.length() + 1
	current_page = 0
	input_line_edit.text_changed.emit(input_line_edit.text)

## 建议被点击
func _on_suggestion_clicked(event: InputEvent, index: int):
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var suggestion = labels[index].text
		if suggestion == "...":
			toggle_suggestions(false)
			input_line_edit.call_deferred(&"grab_focus")
			current_page = 0
			return
		_suggestion_submitted(suggestion)

## 建议获得焦点：高亮该项
func _on_suggestion_focused(index: int):
	labels[index].select_all()
	if labels[index].text == "...":
		toggle_suggestions(false)
		input_line_edit.call_deferred(&"grab_focus")
		current_page = 0
		return
	if not labels[index].visible:
		input_line_edit.call_deferred(&"grab_focus")
		current_page = 0
		return
	if current_selection == 0 and index == 8 and current_page:
		current_page -= 1
	if current_selection == 8 and index == 0:
		current_page += 1
	current_selection = index
	update_page_display(current_page)
	var suggestion_text: String = labels[index].text
	var entry: Dictionary = GlobalConsole.command_list.get(StringName(suggestion_text), {}) as Dictionary
	hint_label.text = str(entry.get(&"mes", ""))

## 命令提交：执行命令并清空输入
func _on_command_submitted(new_text: String):
	var command_with_args = new_text.strip_edges().to_lower()
	if command_with_args.is_empty():
		return
	command_history.append(command_with_args)
	if command_history.size() > MAX_HISTORY:
		command_history.remove_at(0)
	# 提交后文本会被清空，同时 _on_text_changed 会将 current_history_index 重置为 -1
	var parts = command_with_args.split("(", false, 1)
	var command = parts[0].to_lower()
	var args_str = parts[1] if parts.size() > 1 else ""
	args_str = args_str.trim_suffix(")").strip_edges()
	var args: Array = []
	if args_str:
		args = args_str.split(",", false)
		for i in range(args.size()):
			args[i] = args[i].strip_edges()
	GlobalConsole.command(command, args)
	input_line_edit.text = ""
	toggle_suggestions(false)

## 更新建议列表显示指定页
func update_page_display(page: int):
	hint_label.text = ""
	var page_start = page * page_size
	var end = min(page_start + page_size, filtered.size())
	for i in range(labels.size()):
		var has_item: bool = i < end - page_start
		labels[i].text = filtered[page_start + i] if has_item else ""
		labels[i].visible = has_item

## 展开/收起建议列表
func toggle_suggestions(_show: bool):
	vbox_container.visible = _show
	suggestion_backdrop.visible = _show
	hint_label.visible = _show
	_apply_panel_compression(_show)
	if _show:
		current_selection = -1
		update_page_display(0)
		return
	hint_label.text = ""

## 候选展开时右压主面板，空出左侧竖条；收起时回到基线
## @external
func _apply_panel_compression(expanded: bool) -> void:
	var right_edge: float = _panel_base_left + (_panel_base_right - _panel_base_left) * panel.scale.x
	var left_edge: float = STRIP_WIDTH if expanded else _panel_base_left
	panel.offset_left = left_edge
	panel.offset_right = left_edge + (right_edge - left_edge) / panel.scale.x

## 历史导航：is_up = true 表示向上（更早命令），false 表示向下（更近命令）
func navigate_history(is_up: bool):
	if command_history.is_empty():
		return
	current_history_index = min(current_history_index + 1, command_history.size() - 1) if is_up else max(current_history_index - 1, -1)
	if current_history_index == -1:
		input_line_edit.text = ""
		return
	var actual_index = command_history.size() - 1 - current_history_index
	input_line_edit.text = command_history[actual_index]

## 全局输入：处理控制台开关快捷键
func _input(event):
	if not event.is_pressed():
		return
	if Input.is_action_just_pressed(&"ui_get_panel"):
		toggle_panel_display()
	if event is InputEventKey:
		if input_line_edit.has_focus():
			match event.keycode:
				KEY_TAB:
					if not vbox_container.visible:
						if input_line_edit.text != "":
							_ignore_text_changed = true
							input_line_edit.text = ""
							_ignore_text_changed = false
						input_line_edit.text_changed.emit("c")
					for label: Node in labels:
						var candidate: LineEdit = label as LineEdit
						if candidate != null and candidate.visible:
							candidate.grab_focus()
							break
					get_viewport().set_input_as_handled()
					return
				KEY_UP:
					navigate_history(true)
				KEY_DOWN:
					navigate_history(false)
		return
	if event is InputEventMouseButton:
		var local_pos = vbox_container.get_local_mouse_position()
		if Rect2(Vector2(), vbox_container.size).has_point(local_pos):
			match event.button_index:
				MOUSE_BUTTON_WHEEL_UP:
					current_page = max(current_page - 1, 0)
					update_page_display(current_page)
				MOUSE_BUTTON_WHEEL_DOWN:
					var max_page = int(ceil(float(filtered.size()) / page_size)) - 1
					current_page = min(current_page + 1, max_page)
					update_page_display(current_page)
		return
