## 等待房间信息层：显示房间/连接状态或错误文案，按强类型视图模型渲染席位、观战与房间控制。
extends Control

const LobbyViewModel = preload("res://core/tscn/room_shell/lobby_view_model.gd")
const LobbySeatView = preload("res://core/tscn/room_shell/lobby_seat_view.gd")
const LobbySpectatorView = preload("res://core/tscn/room_shell/lobby_spectator_view.gd")
## 状态栏托管中后缀
const HOSTING_STATUS_SUFFIX: String = "（托管中）"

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
## 切换游戏模式（0 各自为战 / 1 团队战）
## @emitter
signal game_mode_changed(mode: int)
## 变更启用的队伍数量
## @emitter
signal team_count_changed(count: int)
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
## 请求收回被服务器 Agent 托管的本人席位
## @emitter
signal reclaim_requested()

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
## 游戏模式下拉框
@onready var game_mode_option: OptionButton = $OptionGameMode
## 队伍数量下拉框
@onready var team_count_option: OptionButton = $OptionTeamCount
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
## 收回托管席位按钮
@onready var reclaim_button: Button = $ButtonReclaim
## 当前左侧大厅面板矩形范围
var _panel_rect: Rect2 = Rect2(32.0, 32.0, 480.0, 836.0)
## 最近一次渲染的本地准备状态
var _self_ready: bool = false
## 程序同步控件值期间抑制信号回环
var _is_syncing: bool = false
## 对局是否已开始（开启后大厅仅保留回到牌桌/退出与只读成员列表）
var _match_running: bool = false
## 本地玩家是否为房主（对局中决定退出按钮显示“结束游戏”）
var _self_is_host: bool = false
## 本端用户是否处于托管中（系统层或客户端托管）
var _self_hosted: bool = false
## 本端托管是否可经收回入口取消（仅服务器 Agent 托管为真）
var _self_reclaimable: bool = true
## 队伍数量下拉框当前选项上限（用于范围变化时重建）
var _team_count_max: int = -1
## 当前列表行按用户 id 索引（供用户锚点解析）
var _user_rows: Dictionary[int, Control] = {}
## 按席位索引记录的席位行（含 AI 席，供砸蛋目标锚点）
var _seat_rows: Dictionary[int, Control] = {}

#==public_methods==
## 显示等待房间占位状态；is_host 为真或对局已开始时显示启动/回到牌桌按钮
## @side_effect
func show_lobby(is_host: bool = true) -> void:
	_ensure_nodes()
	_self_is_host = is_host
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
	_apply_hosting_state()

## 显示连接失败/解散错误文案（用户可见）
## @side_effect
func show_error(text_value: String) -> void:
	_ensure_nodes()
	visible = true
	_self_hosted = false
	if status_label != null:
		status_label.text = text_value
	if start_button != null:
		start_button.visible = false
	if leave_button != null:
		leave_button.visible = false
	set_table_hitbox_visible(false)
	_set_extended_controls_visible(false)
	_apply_hosting_state()

## 按强类型视图模型渲染房间席位、观战列表与管理控件
## @side_effect
func render_room(view_model: LobbyViewModel) -> void:
	if view_model == null:
		return
	_ensure_nodes()
	visible = true
	_self_ready = view_model.self_ready
	_self_is_host = view_model.self_is_host
	_is_syncing = true
	_render_status_and_actions(view_model)
	_render_host_controls(view_model)
	_render_seats(view_model)
	_render_spectators(view_model)
	_is_syncing = false
	_apply_hosting_state()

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

## 返回指定用户在当前席位/观战列表行中心的 LobbyLayer 局部坐标；无行或不可见返回 (-1,-1)
## @pure
func get_user_anchor_local(user_id: int) -> Vector2:
	if not _user_rows.has(user_id):
		return Vector2(-1.0, -1.0)
	var row: Control = _user_rows[user_id]
	if row == null or not is_instance_valid(row) or not row.is_visible_in_tree():
		return Vector2(-1.0, -1.0)
	var row_center_global: Vector2 = row.get_global_rect().get_center()
	return get_global_transform().affine_inverse() * row_center_global
## 返回指定用户席位/观战行在屏幕全局坐标下的尺寸；无行或不可见返回 ZERO
## @pure
func get_user_area_size_global(user_id: int) -> Vector2:
	if not _user_rows.has(user_id):
		return Vector2.ZERO
	var row: Control = _user_rows[user_id]
	if row == null or not is_instance_valid(row) or not row.is_visible_in_tree():
		return Vector2.ZERO
	return row.get_global_rect().size
## 返回指定席位行中心的 LobbyLayer 局部坐标（含 AI 席）；无行或不可见返回 (-1,-1)
## @pure
func get_seat_anchor_local(seat_index: int) -> Vector2:
	if not _seat_rows.has(seat_index):
		return Vector2(-1.0, -1.0)
	var row: Control = _seat_rows[seat_index]
	if row == null or not is_instance_valid(row) or not row.is_visible_in_tree():
		return Vector2(-1.0, -1.0)
	var row_center_global: Vector2 = row.get_global_rect().get_center()
	return get_global_transform().affine_inverse() * row_center_global

## 切换对局运行中状态（隐藏改配控件、保留只读列表与回到牌桌入口）
## @side_effect
func set_match_running(running: bool, self_is_host: bool = false) -> void:
	_ensure_nodes()
	_match_running = running
	_self_is_host = self_is_host
	if hint_label != null:
		hint_label.text = "点击回到牌桌" if running else "点击查看牌桌"
	if not running:
		if leave_button != null:
			leave_button.visible = true
			leave_button.text = "退出房间"
		_apply_hosting_state()
		return
	if start_button != null:
		start_button.visible = true
		start_button.text = "回到牌桌"
	if leave_button != null:
		leave_button.visible = true
		leave_button.text = "结束游戏" if _self_is_host else "退出房间"
	_hide_config_controls()
	_apply_readonly_rows()
	_hide_config_controls()
	_apply_readonly_rows()
	_apply_hosting_state()

## 设置本端托管中状态：更新收回入口与状态栏后缀（reclaimable 为真才显示收回按钮）
## @side_effect
func set_hosting_state(hosted: bool, reclaimable: bool = true) -> void:
	_ensure_nodes()
	_self_hosted = hosted
	_self_reclaimable = reclaimable
	_apply_hosting_state()

## 应用托管中状态：收回按钮仅在对局运行且可收回时可见，状态栏后缀幂等增删
## @side_effect
func _apply_hosting_state() -> void:
	if reclaim_button != null:
		reclaim_button.visible = _self_hosted and _self_reclaimable and _match_running
	if status_label == null:
		return
	if _self_hosted:
		if not status_label.text.contains(HOSTING_STATUS_SUFFIX):
			status_label.text = "%s%s" % [status_label.text, HOSTING_STATUS_SUFFIX]
		return
	if status_label.text.contains(HOSTING_STATUS_SUFFIX):
		status_label.text = String(status_label.text).replace(HOSTING_STATUS_SUFFIX, "")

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
	if game_mode_option == null:
		game_mode_option = get_node_or_null(^"OptionGameMode") as OptionButton
	if team_count_option == null:
		team_count_option = get_node_or_null(^"OptionTeamCount") as OptionButton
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
	if reclaim_button == null:
		reclaim_button = get_node_or_null(^"ButtonReclaim") as Button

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
	if game_mode_option != null:
		_ensure_game_mode_items()
		game_mode_option.item_selected.connect(_on_item_selected_game_mode)
	if team_count_option != null:
		team_count_option.item_selected.connect(_on_item_selected_team_count)
	if arrangement_option != null:
		_ensure_arrangement_items()
		arrangement_option.item_selected.connect(_on_item_selected_arrangement)
	if nickname_button != null:
		nickname_button.pressed.connect(_on_pressed_nickname)
	if table_hitbox != null:
		table_hitbox.pressed.connect(_on_pressed_table_hitbox)
	if reclaim_button != null:
		reclaim_button.pressed.connect(_on_pressed_reclaim)

## 隐藏改配交互控件（保留列表与主操作按钮）
## @side_effect
func _hide_config_controls() -> void:
	var config_controls: Array[Control] = [
		ready_button,
		spectate_button,
		take_seat_button,
		add_ai_button,
		seat_count_spin,
		game_mode_option,
		team_count_option,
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
		game_mode_option,
		team_count_option,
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
		leave_button.text = "结束游戏" if _match_running and _self_is_host else "退出房间"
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
	var is_team_mode: bool = view_model.game_mode == 1
	if game_mode_option != null:
		game_mode_option.visible = show_host_controls
		_ensure_game_mode_items()
		var game_mode_index: int = game_mode_option.get_item_index(view_model.game_mode)
		if game_mode_index >= 0:
			game_mode_option.select(game_mode_index)
	if team_count_option != null:
		team_count_option.visible = show_host_controls and is_team_mode
		_ensure_team_count_items(view_model)
		var team_count: int = clampi(view_model.enabled_team_ids.size(), 2, maxi(2, _team_count_max))
		var team_count_index: int = team_count_option.get_item_index(team_count)
		if team_count_index >= 0:
			team_count_option.select(team_count_index)
	if arrangement_option != null:
		arrangement_option.visible = show_host_controls and is_team_mode
		_ensure_arrangement_items()
		var mode_index: int = arrangement_option.get_item_index(view_model.arrangement_mode)
		if mode_index < 0 and arrangement_option.item_count > 0:
			mode_index = 0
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
	_user_rows.clear()
	_seat_rows.clear()
	for seat_view: LobbySeatView in view_model.seats:
		if seat_view == null:
			continue
		var row: HBoxContainer = _build_seat_row(seat_view, view_model)
		seats_container.add_child(row)
		_seat_rows[seat_view.seat_index] = row
		if seat_view.owner_user_id > 0:
			_user_rows[seat_view.owner_user_id] = row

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
		_user_rows[spectator_view.user_id] = row

## 确保游戏模式下拉框具有固定选项
## @side_effect
func _ensure_game_mode_items() -> void:
	if game_mode_option == null:
		return
	if game_mode_option.item_count > 0:
		return
	game_mode_option.add_item("各自为战", 0)
	game_mode_option.add_item("团队战", 1)

## 按可用席位数重建队伍数量下拉框选项（范围变化时重建，不重复添加）
## @side_effect
func _ensure_team_count_items(view_model: LobbyViewModel) -> void:
	if team_count_option == null:
		return
	var max_team_count: int = maxi(2, mini(8, view_model.max_seat_count))
	if team_count_option.item_count > 0 and _team_count_max == max_team_count:
		return
	team_count_option.clear()
	_team_count_max = max_team_count
	for count: int in range(2, max_team_count + 1):
		team_count_option.add_item("%d 支队伍" % count, count)

## 确保编排模式下拉框具有固定选项（各自为战不含编排策略）
## @side_effect
func _ensure_arrangement_items() -> void:
	if arrangement_option == null:
		return
	if arrangement_option.item_count > 0:
		return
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
	var can_change_team: bool = (not _match_running) and view_model.game_mode == 1 and (view_model.self_is_host or seat_view.is_self)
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

## 下拉回调：切换游戏模式
## @signal_listener
func _on_item_selected_game_mode(index: int) -> void:
	if _is_syncing:
		return
	if game_mode_option == null:
		return
	game_mode_changed.emit(game_mode_option.get_item_id(index))

## 下拉回调：变更启用队伍数量
## @signal_listener
func _on_item_selected_team_count(index: int) -> void:
	if _is_syncing:
		return
	if team_count_option == null:
		return
	team_count_changed.emit(team_count_option.get_item_id(index))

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

## 按钮回调：请求收回托管席位
## @signal_listener
func _on_pressed_reclaim() -> void:
	reclaim_requested.emit()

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
