## 等待房间信息层：显示房间/连接状态或错误文案，按强类型视图模型渲染席位、观战与房间控制。
extends Control

const LobbyViewModel = preload("res://core/tscn/room_shell/lobby_view_model.gd")
const LobbySeatView = preload("res://core/tscn/room_shell/lobby_seat_view.gd")
const LobbySpectatorView = preload("res://core/tscn/room_shell/lobby_spectator_view.gd")

#==signals==
## 请求离开房间
## @emitter
signal leave_requested()
## 请求房主启动游戏（进入对局）
## @emitter
signal start_requested()
## 切换本地准备状态
## @emitter
signal ready_toggled(ready: bool)
## 请求踢出指定用户
## @emitter
signal kick_requested(user_id: int)
## 请求切换为观战
## @emitter
signal spectate_requested()
## 请求入座空闲席位
## @emitter
signal take_seat_requested()
## 变更房间最大席位数
## @emitter
signal seat_count_changed(count: int)
## 请求添加 AI 席位
## @emitter
signal add_ai_requested()
## 请求移除指定 AI 席位
## @emitter
signal remove_ai_requested(seat_index: int)
## 切换团队模式开关
## @emitter
signal team_mode_changed(enabled: bool)
## 提交启用的队伍 ID 配置
## @emitter
signal team_config_changed(enabled_team_ids: PackedInt32Array)
## 变更指定席位所属队伍
## @emitter
signal team_changed(seat_index: int, team_id: int)
## 变更席位编排模式
## @emitter
signal arrangement_mode_changed(mode: int)
## 提交自选昵称
## @emitter
signal nickname_submitted(nickname: String)
## 点击缩置牌桌预览区
## @emitter
signal table_clicked()

#==properties==
## 左侧大厅面板背景
@onready var lobby_panel: Panel = $LobbyPanel
## 状态/错误文案标签
@onready var status_label: Label = $StatusLabel
## 启动游戏/回到牌桌按钮
@onready var start_button: Button = $ButtonStart
## 退出房间按钮
@onready var leave_button: Button = $ButtonLeave
## 准备/取消准备按钮
@onready var ready_button: Button = $ButtonReady
## 切换观战按钮
@onready var spectate_button: Button = $ButtonSpectate
## 入座按钮
@onready var take_seat_button: Button = $ButtonTakeSeat
## 添加 AI 按钮
@onready var add_ai_button: Button = $ButtonAddAI
## 席位数调节器
@onready var seat_count_spin: SpinBox = $SpinSeatCount
## 团队模式勾选框
@onready var team_mode_check: CheckBox = $CheckTeamMode
## 队伍 ID 编辑框
@onready var team_ids_edit: LineEdit = $TeamIdsEdit
## 应用队伍配置按钮
@onready var apply_teams_button: Button = $ButtonApplyTeams
## 席位编排模式下拉框
@onready var arrangement_option: OptionButton = $OptionArrangement
## 昵称输入框
@onready var nickname_edit: LineEdit = $NicknameEdit
## 提交昵称按钮
@onready var nickname_button: Button = $ButtonNickname
## 席位滚动容器
@onready var seats_scroll: ScrollContainer = $SeatsScroll
## 席位列表容器
@onready var seats_container: VBoxContainer = $SeatsScroll/SeatsContainer
## 观战滚动容器
@onready var spectators_scroll: ScrollContainer = $SpectatorsScroll
## 观战列表容器
@onready var spectators_container: VBoxContainer = $SpectatorsScroll/SpectatorsContainer
## 牌桌缩置区点击热区按钮
@onready var table_hitbox: Button = $TableHitbox
## 牌桌热区提示文本
@onready var hint_label: Label = $TableHitbox/HintPill/HintLabel
## 当前左侧大厅面板矩形范围
var _panel_rect: Rect2 = Rect2(32.0, 32.0, 480.0, 836.0)
## 最近一次渲染的本地准备状态
var _self_ready: bool = false
## 程序同步控件值期间抑制信号回环
var _is_syncing: bool = false
## 对局是否已开始（开启后大厅仅保留回到牌桌/退出与只读成员列表）
var _match_running: bool = false

#==public_methods==
## 显示等待房间占位状态；is_host 为真或对局已开始时显示启动/回到牌桌按钮
## @side_effect
func show_lobby(is_host: bool = true) -> void:
	_ensure_nodes()
	visible = true
	if status_label != null:
		status_label.text = "等待房间（骨架）" if is_host else "等待房主开始游戏"
	if start_button != null:
		start_button.visible = true if _match_running else is_host
		start_button.text = "回到牌桌" if _match_running else "启动游戏"
	if leave_button != null:
		leave_button.visible = true
		leave_button.text = "退出房间"
	_set_extended_controls_visible(false)

## 显示连接失败/解散错误文案（用户可见）
## @side_effect
func show_error(text_value: String) -> void:
	_ensure_nodes()
	visible = true
	if status_label != null:
		status_label.text = text_value
	if start_button != null:
		start_button.visible = false
	if leave_button != null:
		leave_button.visible = false
	set_table_hitbox_visible(false)
	_set_extended_controls_visible(false)

## 按强类型视图模型渲染房间席位、观战列表与管理控件
## @side_effect
func render_room(view_model: LobbyViewModel) -> void:
	if view_model == null:
		return
	_ensure_nodes()
	visible = true
	_self_ready = view_model.self_ready
	_is_syncing = true
	_render_status_and_actions(view_model)
	_render_host_controls(view_model)
	_render_seats(view_model)
	_render_spectators(view_model)
	_is_syncing = false

## 设置左侧大厅面板矩形范围（仅调整面板容器，不改写子控件像素坐标）
## @side_effect
func set_panel_rect(panel_rect: Rect2) -> void:
	_panel_rect = panel_rect
	_ensure_nodes()
	if lobby_panel == null:
		return
	lobby_panel.position = panel_rect.position
	lobby_panel.size = panel_rect.size

## 获取当前左侧大厅面板矩形范围
## @pure
func get_panel_rect() -> Rect2:
	return _panel_rect

## 设置牌桌缩置预览点击热区（RoomShell 根坐标系即本层坐标系）
## @side_effect
func set_table_preview_rect(rect: Rect2) -> void:
	_ensure_nodes()
	if table_hitbox == null:
		return
	table_hitbox.position = rect.position
	table_hitbox.size = rect.size

## 设置牌桌点击热区显隐
## @side_effect
func set_table_hitbox_visible(flag: bool) -> void:
	_ensure_nodes()
	if table_hitbox == null:
		return
	table_hitbox.visible = flag

## 获取当前牌桌点击热区矩形范围（供测试夹具核对）
## @pure
func get_table_hitbox_rect() -> Rect2:
	_ensure_nodes()
	if table_hitbox == null:
		return Rect2()
	return Rect2(table_hitbox.position, table_hitbox.size)

## 切换对局运行中状态（隐藏改配控件、保留只读列表与回到牌桌入口）
## @side_effect
func set_match_running(running: bool) -> void:
	_ensure_nodes()
	_match_running = running
	if hint_label != null:
		hint_label.text = "点击回到牌桌" if running else "点击查看牌桌"
	if not running:
		return
	if start_button != null:
		start_button.visible = true
		start_button.text = "回到牌桌"
	if leave_button != null:
		leave_button.visible = true
		leave_button.text = "退出房间"
	_hide_config_controls()
	_apply_readonly_rows()

#==private_methods==
## 就绪：解析节点并完成交互信号接线
## @side_effect
func _ready() -> void:
	_ensure_nodes()
	set_panel_rect(_panel_rect)
	_connect_static_controls()

## 缓存各控件引用，兼容未入树调用与完整大厅场景
## @side_effect
func _ensure_nodes() -> void:
	if lobby_panel == null:
		lobby_panel = get_node_or_null(^"LobbyPanel") as Panel
	if status_label == null:
		status_label = get_node_or_null(^"StatusLabel") as Label
	if start_button == null:
		start_button = get_node_or_null(^"ButtonStart") as Button
	if leave_button == null:
		leave_button = get_node_or_null(^"ButtonLeave") as Button
	if ready_button == null:
		ready_button = get_node_or_null(^"ButtonReady") as Button
	if spectate_button == null:
		spectate_button = get_node_or_null(^"ButtonSpectate") as Button
	if take_seat_button == null:
		take_seat_button = get_node_or_null(^"ButtonTakeSeat") as Button
	if add_ai_button == null:
		add_ai_button = get_node_or_null(^"ButtonAddAI") as Button
	if seat_count_spin == null:
		seat_count_spin = get_node_or_null(^"SpinSeatCount") as SpinBox
	if team_mode_check == null:
		team_mode_check = get_node_or_null(^"CheckTeamMode") as CheckBox
	if team_ids_edit == null:
		team_ids_edit = get_node_or_null(^"TeamIdsEdit") as LineEdit
	if apply_teams_button == null:
		apply_teams_button = get_node_or_null(^"ButtonApplyTeams") as Button
	if arrangement_option == null:
		arrangement_option = get_node_or_null(^"OptionArrangement") as OptionButton
	if nickname_edit == null:
		nickname_edit = get_node_or_null(^"NicknameEdit") as LineEdit
	if nickname_button == null:
		nickname_button = get_node_or_null(^"ButtonNickname") as Button
	if seats_scroll == null:
		seats_scroll = get_node_or_null(^"SeatsScroll") as ScrollContainer
	if seats_container == null:
		seats_container = get_node_or_null(^"SeatsScroll/SeatsContainer") as VBoxContainer
	if spectators_scroll == null:
		spectators_scroll = get_node_or_null(^"SpectatorsScroll") as ScrollContainer
	if spectators_container == null:
		spectators_container = get_node_or_null(^"SpectatorsScroll/SpectatorsContainer") as VBoxContainer
	if table_hitbox == null:
		table_hitbox = get_node_or_null(^"TableHitbox") as Button
	if hint_label == null:
		hint_label = get_node_or_null(^"TableHitbox/HintPill/HintLabel") as Label

## 连接静态控件信号
## @signal_listener
func _connect_static_controls() -> void:
	if start_button != null:
		start_button.pressed.connect(_on_pressed_start)
	if leave_button != null:
		leave_button.pressed.connect(_on_pressed_leave)
	if ready_button != null:
		ready_button.pressed.connect(_on_pressed_ready)
	if spectate_button != null:
		spectate_button.pressed.connect(_on_pressed_spectate)
	if take_seat_button != null:
		take_seat_button.pressed.connect(_on_pressed_take_seat)
	if add_ai_button != null:
		add_ai_button.pressed.connect(_on_pressed_add_ai)
	if seat_count_spin != null:
		seat_count_spin.value_changed.connect(_on_value_changed_seat_count)
	if team_mode_check != null:
		team_mode_check.toggled.connect(_on_toggled_team_mode)
	if apply_teams_button != null:
		apply_teams_button.pressed.connect(_on_pressed_apply_teams)
	if arrangement_option != null:
		_ensure_arrangement_items()
		arrangement_option.item_selected.connect(_on_item_selected_arrangement)
	if nickname_button != null:
		nickname_button.pressed.connect(_on_pressed_nickname)
	if table_hitbox != null:
		table_hitbox.pressed.connect(_on_pressed_table_hitbox)

## 隐藏改配交互控件（保留列表与主操作按钮）
## @side_effect
func _hide_config_controls() -> void:
	var config_controls: Array[Control] = [
		ready_button,
		spectate_button,
		take_seat_button,
		add_ai_button,
		seat_count_spin,
		team_mode_check,
		team_ids_edit,
		apply_teams_button,
		arrangement_option,
		nickname_edit,
		nickname_button,
	]
	for item: Control in config_controls:
		if item == null:
			continue
		item.visible = false

## 将既有动态行上的操作按钮设为不可见（只读保留）
## @side_effect
func _apply_readonly_rows() -> void:
	if seats_container != null:
		for row: Node in seats_container.get_children():
			for child_name: StringName in [&"OptionTeam", &"ButtonKick", &"ButtonRemoveAI"]:
				var ctrl: Control = row.get_node_or_null(NodePath(child_name)) as Control
				if ctrl != null:
					ctrl.visible = false
	if spectators_container != null:
		for row: Node in spectators_container.get_children():
			var kick_btn: Control = row.get_node_or_null(^"ButtonKick") as Control
			if kick_btn != null:
				kick_btn.visible = false

## 统一设置扩展控件显隐
## @side_effect
func _set_extended_controls_visible(is_visible: bool) -> void:
	var controls: Array[Control] = [
		ready_button,
		spectate_button,
		take_seat_button,
		add_ai_button,
		seat_count_spin,
		team_mode_check,
		team_ids_edit,
		apply_teams_button,
		arrangement_option,
		nickname_edit,
		nickname_button,
		seats_scroll,
		seats_container,
		spectators_scroll,
		spectators_container,
	]
	for item: Control in controls:
		if item == null:
			continue
		item.visible = is_visible

## 渲染状态文案、启停按钮与本地玩家自身操作按钮
## @side_effect
func _render_status_and_actions(view_model: LobbyViewModel) -> void:
	if status_label != null:
		var prefix: String = "等待房间" if view_model.self_is_host else "等待房主开始游戏"
		if _match_running:
			prefix = "对局进行中"
		status_label.text = "%s（席位 %d/%d，观战 %d）" % [
			prefix,
			view_model.seats.size(),
			view_model.max_seat_count,
			view_model.spectators.size(),
		]
	if start_button != null:
		start_button.visible = true if _match_running else view_model.self_is_host
		start_button.text = "回到牌桌" if _match_running else "启动游戏"
	if leave_button != null:
		leave_button.visible = true
		leave_button.text = "退出房间"
	if _match_running:
		_hide_config_controls()
		return
	if ready_button != null:
		ready_button.visible = view_model.self_is_seated
		ready_button.text = "取消准备" if view_model.self_ready else "准备"
	if spectate_button != null:
		spectate_button.visible = view_model.self_is_seated
		spectate_button.text = "观战"
	if take_seat_button != null:
		take_seat_button.visible = view_model.self_is_spectator
		take_seat_button.text = "入座"
	if nickname_edit != null:
		nickname_edit.visible = true
	if nickname_button != null:
		nickname_button.visible = true
		nickname_button.text = "修改昵称"

## 渲染房主专属管理控件（非房主或对局运行中全部隐藏）
## @side_effect
func _render_host_controls(view_model: LobbyViewModel) -> void:
	var show_host_controls: bool = view_model.self_is_host and not _match_running
	if seat_count_spin != null:
		seat_count_spin.visible = show_host_controls
		seat_count_spin.min_value = 2.0
		seat_count_spin.max_value = 8.0
		seat_count_spin.value = float(clampi(view_model.max_seat_count, 2, 8))
	if add_ai_button != null:
		add_ai_button.visible = show_host_controls
		add_ai_button.text = "添加 AI"
	if team_mode_check != null:
		team_mode_check.visible = show_host_controls
		team_mode_check.set_pressed_no_signal(view_model.team_mode)
	if team_ids_edit != null:
		team_ids_edit.visible = show_host_controls
		if not team_ids_edit.has_focus():
			team_ids_edit.text = _format_team_ids(view_model.enabled_team_ids)
	if apply_teams_button != null:
		apply_teams_button.visible = show_host_controls
		apply_teams_button.text = "应用队伍"
	if arrangement_option != null:
		arrangement_option.visible = show_host_controls
		_ensure_arrangement_items()
		var mode_index: int = arrangement_option.get_item_index(view_model.arrangement_mode)
		if mode_index >= 0:
			arrangement_option.select(mode_index)

## 渲染动态席位行到 SeatsContainer
## @side_effect
func _render_seats(view_model: LobbyViewModel) -> void:
	if seats_scroll != null:
		seats_scroll.visible = true
	if seats_container == null:
		return
	seats_container.visible = true
	_clear_container(seats_container)
	for seat_view: LobbySeatView in view_model.seats:
		if seat_view == null:
			continue
		var row: HBoxContainer = _build_seat_row(seat_view, view_model)
		seats_container.add_child(row)

## 渲染动态观战行到 SpectatorsContainer
## @side_effect
func _render_spectators(view_model: LobbyViewModel) -> void:
	if spectators_scroll != null:
		spectators_scroll.visible = true
	if spectators_container == null:
		return
	spectators_container.visible = true
	_clear_container(spectators_container)
	for spectator_view: LobbySpectatorView in view_model.spectators:
		if spectator_view == null:
			continue
		var row: HBoxContainer = _build_spectator_row(spectator_view)
		spectators_container.add_child(row)

## 确保编排模式下拉框具有默认选项
## @side_effect
func _ensure_arrangement_items() -> void:
	if arrangement_option == null:
		return
	if arrangement_option.item_count > 0:
		return
	arrangement_option.add_item("各自为战", 0)
	arrangement_option.add_item("交叉", 1)
	arrangement_option.add_item("并肩", 2)

## 释放容器内既有动态行
## @internal
func _clear_container(container: Container) -> void:
	for child: Node in container.get_children():
		container.remove_child(child)
		child.queue_free()

## 构建单个席位行节点
## @side_effect
func _build_seat_row(seat_view: LobbySeatView, view_model: LobbyViewModel) -> HBoxContainer:
	var row: HBoxContainer = HBoxContainer.new()
	row.name = "SeatRow%d" % seat_view.seat_index
	var info_label: Label = Label.new()
	info_label.name = "InfoLabel"
	info_label.text = _format_seat_text(seat_view)
	row.add_child(info_label)
	var option_team: OptionButton = OptionButton.new()
	option_team.name = "OptionTeam"
	var can_change_team: bool = (not _match_running) and view_model.team_mode and (view_model.self_is_host or seat_view.is_self)
	option_team.visible = can_change_team
	_populate_team_options(option_team, view_model.enabled_team_ids, seat_view.team_id)
	option_team.item_selected.connect(func(index: int) -> void: _on_item_selected_seat_team(index, seat_view.seat_index, option_team))
	row.add_child(option_team)
	var kick_button: Button = Button.new()
	kick_button.name = "ButtonKick"
	kick_button.text = "踢出"
	kick_button.visible = (not _match_running) and seat_view.can_kick
	kick_button.pressed.connect(func() -> void: _on_pressed_kick(seat_view.owner_user_id))
	row.add_child(kick_button)
	var remove_ai_button: Button = Button.new()
	remove_ai_button.name = "ButtonRemoveAI"
	remove_ai_button.text = "移除 AI"
	remove_ai_button.visible = (not _match_running) and seat_view.can_remove_ai
	remove_ai_button.pressed.connect(func() -> void: _on_pressed_remove_ai(seat_view.seat_index))
	row.add_child(remove_ai_button)
	return row

## 构建单个观战行节点
## @side_effect
func _build_spectator_row(spectator_view: LobbySpectatorView) -> HBoxContainer:
	var row: HBoxContainer = HBoxContainer.new()
	row.name = "SpectatorRow%d" % spectator_view.user_id
	var info_label: Label = Label.new()
	info_label.name = "InfoLabel"
	info_label.text = _format_spectator_text(spectator_view)
	row.add_child(info_label)
	var kick_button: Button = Button.new()
	kick_button.name = "ButtonKick"
	kick_button.text = "踢出"
	kick_button.visible = (not _match_running) and spectator_view.can_kick
	kick_button.pressed.connect(func() -> void: _on_pressed_kick(spectator_view.user_id))
	row.add_child(kick_button)
	return row

## 填充席位队伍下拉选项并选中当前队伍
## @internal
func _populate_team_options(option_team: OptionButton, team_ids: PackedInt32Array, current_team_id: int) -> void:
	for team_id: int in team_ids:
		option_team.add_item("队伍 %d" % team_id, team_id)
	var selected_index: int = option_team.get_item_index(current_team_id)
	if selected_index >= 0:
		option_team.select(selected_index)

## 按钮回调：请求启动游戏或回到牌桌
## @signal_listener
func _on_pressed_start() -> void:
	start_requested.emit()

## 按钮回调：请求离开房间
## @signal_listener
func _on_pressed_leave() -> void:
	leave_requested.emit()

## 按钮回调：切换准备状态
## @signal_listener
func _on_pressed_ready() -> void:
	ready_toggled.emit(not _self_ready)

## 按钮回调：请求转为观战
## @signal_listener
func _on_pressed_spectate() -> void:
	spectate_requested.emit()

## 按钮回调：请求入座
## @signal_listener
func _on_pressed_take_seat() -> void:
	take_seat_requested.emit()

## 按钮回调：请求添加 AI
## @signal_listener
func _on_pressed_add_ai() -> void:
	add_ai_requested.emit()

## 数值回调：变更席位数
## @signal_listener
func _on_value_changed_seat_count(value: float) -> void:
	if _is_syncing:
		return
	seat_count_changed.emit(int(value))

## 开关回调：切换团队模式
## @signal_listener
func _on_toggled_team_mode(enabled: bool) -> void:
	if _is_syncing:
		return
	team_mode_changed.emit(enabled)

## 按钮回调：解析并提交队伍配置
## @signal_listener
func _on_pressed_apply_teams() -> void:
	if team_ids_edit == null:
		return
	team_config_changed.emit(_parse_team_ids(team_ids_edit.text))

## 下拉回调：变更席位编排模式
## @signal_listener
func _on_item_selected_arrangement(index: int) -> void:
	if _is_syncing:
		return
	if arrangement_option == null:
		return
	arrangement_mode_changed.emit(arrangement_option.get_item_id(index))

## 按钮回调：提交昵称
## @signal_listener
func _on_pressed_nickname() -> void:
	if nickname_edit == null:
		return
	nickname_submitted.emit(nickname_edit.text)

## 按钮回调：点击缩置牌桌预览热区
## @signal_listener
func _on_pressed_table_hitbox() -> void:
	table_clicked.emit()

## 按钮回调：请求踢出用户
## @signal_listener
func _on_pressed_kick(user_id: int) -> void:
	kick_requested.emit(user_id)

## 按钮回调：请求移除 AI 席位
## @signal_listener
func _on_pressed_remove_ai(seat_index: int) -> void:
	remove_ai_requested.emit(seat_index)

## 下拉回调：变更席位所属队伍
## @signal_listener
func _on_item_selected_seat_team(index: int, seat_index: int, option_team: OptionButton) -> void:
	if _is_syncing:
		return
	team_changed.emit(seat_index, option_team.get_item_id(index))

## 格式化席位显示文案
## @pure
static func _format_seat_text(seat_view: LobbySeatView) -> String:
	var name_part: String = seat_view.display_name
	if seat_view.is_ai and name_part.is_empty():
		name_part = "AI"
	if seat_view.is_ai and not name_part.contains("AI"):
		name_part = "AI %s" % name_part
	if not seat_view.is_ai and name_part.is_empty():
		name_part = "空席"
	if seat_view.is_self:
		name_part = "%s (我)" % name_part
	var ready_text: String = "已准备" if seat_view.ready else "未准备"
	return "席位 %d | %s | %s | 队伍 %d" % [
		seat_view.seat_index,
		name_part,
		ready_text,
		seat_view.team_id,
	]

## 格式化观战者显示文案
## @pure
static func _format_spectator_text(spectator_view: LobbySpectatorView) -> String:
	var name_part: String = spectator_view.display_name
	if name_part.is_empty():
		name_part = "观战者 %d" % spectator_view.user_id
	if spectator_view.is_self:
		return "%s (我)" % name_part
	return name_part

## 格式化队伍 ID 列表为逗号分隔文本
## @pure
static func _format_team_ids(team_ids: PackedInt32Array) -> String:
	var parts: PackedStringArray = PackedStringArray()
	for team_id: int in team_ids:
		parts.append(str(team_id))
	return ",".join(parts)

## 解析逗号分隔队伍 ID 文本为整数数组
## @pure
static func _parse_team_ids(raw_text: String) -> PackedInt32Array:
	var result: PackedInt32Array = PackedInt32Array()
	var normalized: String = raw_text.replace("，", ",")
	var tokens: PackedStringArray = normalized.split(",")
	for token: String in tokens:
		var trimmed: String = token.strip_edges()
		if trimmed.is_empty():
			continue
		if not trimmed.is_valid_int():
			continue
		result.append(trimmed.to_int())
	return result
