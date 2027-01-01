## 房间指针交互控制器：按视图模式解析用户/玩家屏幕锚点，并把砸蛋、标点与表情的轮盘输入转交给交互插件。
extends RefCounted

#==constants==
## 用户锚点无效时的返回哨兵（离线、不可见或无提供者）
const INVALID_USER_ANCHOR: Vector2 = Vector2(-1.0, -1.0)
## 视图布局脚本（取牌桌逻辑分辨率）
const RoomViewLayoutScript: Script = preload("res://core/tscn/room_shell/roomViewLayout.gd")

#==private members==
## 宿主房间外壳（读取其节点、视图模式与对局映射）
var _shell: Variant = null
## 按视图模式登记的用户锚点提供者（ROOM/TABLE -> Callable，返回本层局部坐标）
var _anchor_providers: Dictionary[int, Callable] = {}
## 最近一次有效砸蛋目标用户 id（无悬停目标时回落）
var _last_egg_target_user_id: int = 0
## G 键按下是否已转交插件（松开仅在此标记为真时转交，避免抢走文本输入）
var _egg_projectile_key_forwarded: bool = false
## 中键按下是否已转交插件（松开仅在此标记为真时转交）
var _egg_activation_forwarded: bool = false

#==lifecycle==
## 构造：绑定宿主房间外壳
func _init(shell: Variant) -> void:
	_shell = shell

#==anchor registration==
## 绑定默认锚点提供者（ROOM 取大厅行、TABLE 取牌桌玩家卡面）
## @side_effect
func bind_default_providers() -> void:
	register_anchor_provider(_shell.ROOM, Callable(self, "resolve_lobby_user_anchor_local"))
	register_anchor_provider(_shell.TABLE, Callable(self, "resolve_table_user_anchor_local"))

## 注册某视图模式的用户锚点提供者（提供者返回本层局部坐标；无效返回 (-1,-1)）
## @side_effect
func register_anchor_provider(view_mode: int, provider: Callable) -> void:
	_anchor_providers[view_mode] = provider

#==anchor resolution==
## 解析用户在屏幕（全局画布）坐标系中的锚点；离线、不可见或无提供者返回 INVALID_USER_ANCHOR
## @pure
func resolve_user_anchor(user_id: int) -> Vector2:
	if user_id <= 0:
		return INVALID_USER_ANCHOR
	var view_mode: int = int(_shell._view_mode)
	if not _anchor_providers.has(view_mode):
		return INVALID_USER_ANCHOR
	var provider: Callable = _anchor_providers[view_mode]
	if not provider.is_valid():
		return INVALID_USER_ANCHOR
	var local_anchor: Vector2 = provider.call(user_id)
	if local_anchor.x < 0.0 or local_anchor.y < 0.0:
		return INVALID_USER_ANCHOR
	if view_mode == _shell.TABLE:
		return _shell.table_frame.get_global_transform() * local_anchor
	if view_mode == _shell.ROOM:
		return _shell.lobby_layer.get_global_transform() * local_anchor
	return INVALID_USER_ANCHOR

## 大厅默认锚点提供者：返回用户在席位/观战列表行中心的 LobbyLayer 局部坐标
## @pure
func resolve_lobby_user_anchor_local(user_id: int) -> Vector2:
	if _shell.lobby_layer == null or not _shell.lobby_layer.visible:
		return INVALID_USER_ANCHOR
	if not _shell.lobby_layer.has_method("get_user_anchor_local"):
		return INVALID_USER_ANCHOR
	return _shell.lobby_layer.get_user_anchor_local(user_id)

## 牌桌默认锚点提供者：返回该用户在玩家卡面中心的牌桌子视口局部坐标；观战者回落底部观战锚点，离线返回无效
## @pure
func resolve_table_user_anchor_local(user_id: int) -> Vector2:
	if _shell.plugin_slot == null or not _shell.plugin_slot.is_room_member(user_id):
		return INVALID_USER_ANCHOR
	var player_id: int = int(_shell._match_user_player_ids.get(user_id, 0))
	if player_id <= 0:
		return Vector2(RoomViewLayoutScript.TABLE_SIZE.x * 0.5, RoomViewLayoutScript.TABLE_SIZE.y - 24.0)
	return resolve_table_player_anchor_local(player_id)

## 按玩家 id 返回玩家卡面中心的牌桌子视口局部坐标；玩家卡不存在或不可见返回无效
## @pure
func resolve_table_player_anchor_local(player_id: int) -> Vector2:
	var render_control: RenderControl = resolve_current_render_control()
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
func resolve_egg_target_area_size(target_key: int) -> Vector2:
	if target_key < 0:
		return resolve_match_player_area_size(-target_key)
	if target_key > 0 and _shell._started and _shell._view_mode == _shell.TABLE:
		var player_id: int = int(_shell._match_user_player_ids.get(target_key, 0))
		if player_id > 0:
			return resolve_match_player_area_size(player_id)
	if target_key > 0 and _shell.lobby_layer != null and _shell.lobby_layer.has_method("get_user_area_size_global"):
		return _shell.lobby_layer.get_user_area_size_global(target_key)
	return Vector2.ZERO

## 解析对局玩家在牌桌区的 RenderItem 屏幕尺寸（子视口局部矩形乘以牌桌全局缩放）；找不到返回 ZERO
## @pure
func resolve_match_player_area_size(player_id: int) -> Vector2:
	if player_id <= 0:
		return Vector2.ZERO
	var render_control: RenderControl = resolve_current_render_control()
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
		var table_scale: Vector2 = _shell.table_frame.get_global_transform().get_scale().abs()
		return Vector2(local_rect_size.x * absf(table_scale.x), local_rect_size.y * absf(table_scale.y))
	return Vector2.ZERO

## 取当前 MatchSlot 内的 RenderControl（闲置牌桌或已装配内核）
## @nullable_pure
func resolve_current_render_control() -> RenderControl:
	if _shell.match_slot == null:
		return null
	for child: Node in _shell.match_slot.get_children():
		var render_control: RenderControl = child.get_node_or_null("Control") as RenderControl
		if render_control != null:
			return render_control
	return null

#==input guards==
## 当前是否存在聚焦中的文本输入控件（LineEdit/TextEdit）
## @pure
func is_text_input_focused() -> bool:
	var viewport: Viewport = _shell.get_viewport()
	if viewport == null:
		return false
	var focus_owner: Control = viewport.gui_get_focus_owner()
	return focus_owner is LineEdit or focus_owner is TextEdit

## 本端用户 id（会话层未就绪时回落房主 1）
## @pure
func local_user_id() -> int:
	if _shell.session_layer != null and _shell.session_layer.has_method("get_self_user_id"):
		var self_id: int = int(_shell.session_layer.get_self_user_id())
		if self_id > 0:
			return self_id
	return 1

## 当前是否处于卡牌拖拽中（拖拽期间屏蔽 G/中键 交互快捷键）
## @pure
func is_card_dragging() -> bool:
	var render_control: RenderControl = resolve_current_render_control()
	if render_control == null or render_control.render_context == null:
		return false
	return render_control.render_context.get_dragged_card() != null

## 读取当前视口指针屏幕坐标
## @pure
func mouse_screen_pos() -> Vector2:
	return _shell.get_viewport().get_mouse_position()

#==wheel input forwarding==
## 处理交互行为轮盘输入（中键长按开总轮盘/短按释放行为，G 长按开投掷物子轮盘/短按释放投掷物，ESC/右键取消）；返回是否已消费事件
## @side_effect
func handle_input(event: InputEvent) -> bool:
	var egg_plugin: Variant = _shell._egg_plugin
	if egg_plugin == null or not egg_plugin.has_method("is_wheel_open"):
		return false
	var wheel_open: bool = bool(egg_plugin.is_wheel_open())
	var key_event: InputEventKey = event as InputEventKey
	if key_event != null:
		if key_event.keycode == KEY_ESCAPE and key_event.pressed and not key_event.echo and wheel_open:
			if egg_plugin.has_method("cancel_wheel"):
				egg_plugin.cancel_wheel()
			_shell.get_viewport().set_input_as_handled()
			return true
		if key_event.keycode == KEY_G and not key_event.echo:
			return on_egg_projectile_key(key_event.pressed)
	var motion_event: InputEventMouseMotion = event as InputEventMouseMotion
	if motion_event != null:
		if wheel_open and egg_plugin.has_method("update_wheel_pointer"):
			egg_plugin.update_wheel_pointer(mouse_screen_pos())
		return false
	var button_event: InputEventMouseButton = event as InputEventMouseButton
	if button_event != null:
		if button_event.button_index == MOUSE_BUTTON_RIGHT and button_event.pressed and wheel_open:
			if egg_plugin.has_method("cancel_wheel"):
				egg_plugin.cancel_wheel()
			_shell.get_viewport().set_input_as_handled()
			return true
		if button_event.button_index == MOUSE_BUTTON_MIDDLE:
			return on_egg_activation_button(button_event.pressed)
	return false

## 处理 G 键按下/松开：按下过滤文本输入与卡牌拖拽后转交插件，松开仅在按下已转交时消费并转交
## @side_effect
func on_egg_projectile_key(pressed: bool) -> bool:
	if pressed:
		if is_text_input_focused() or is_card_dragging():
			return false
		if not _shell._egg_plugin.has_method("handle_projectile_key_down"):
			return false
		_egg_projectile_key_forwarded = true
		_shell._egg_plugin.handle_projectile_key_down(mouse_screen_pos())
		_shell.get_viewport().set_input_as_handled()
		return true
	if not _egg_projectile_key_forwarded:
		return false
	_egg_projectile_key_forwarded = false
	if _shell._egg_plugin.has_method("handle_projectile_key_up"):
		_shell._egg_plugin.handle_projectile_key_up(mouse_screen_pos())
	_shell.get_viewport().set_input_as_handled()
	return true

## 处理鼠标中键按下/松开：按下过滤文本输入与卡牌拖拽后转交插件，松开仅在按下已转交时消费并转交
## @side_effect
func on_egg_activation_button(pressed: bool) -> bool:
	if pressed:
		if is_text_input_focused() or is_card_dragging():
			return false
		if not _shell._egg_plugin.has_method("handle_activation_button_down"):
			return false
		_egg_activation_forwarded = true
		_shell._egg_plugin.handle_activation_button_down(mouse_screen_pos())
		_shell.get_viewport().set_input_as_handled()
		return true
	if not _egg_activation_forwarded:
		return false
	_egg_activation_forwarded = false
	if _shell._egg_plugin.has_method("handle_activation_button_up"):
		_shell._egg_plugin.handle_activation_button_up(mouse_screen_pos())
	_shell.get_viewport().set_input_as_handled()
	return true

#==behavior release==
## 插件行为释放回调：标点、表情走占位框架，投掷物复用投掷提交
## @signal_listener
func on_egg_behavior_released(behavior: int) -> void:
	if _shell._egg_plugin == null:
		return
	match behavior:
		0:
			release_ping_behavior()
		1:
			release_emote_behavior()
		2:
			handle_projectile_release(int(_shell._egg_plugin.get_selected_item_id()))
		_:
			pass

## 插件投掷物释放回调：按当前选中道具提交投掷
## @signal_listener
func on_egg_projectile_released(item_id: int) -> void:
	handle_projectile_release(item_id)

## 按选中道具提交投掷到解析出的目标
## @side_effect
func handle_projectile_release(item_id: int) -> void:
	var target_key: int = resolve_egg_target()
	if target_key == 0:
		return
	submit_egg_throw(target_key, item_id)

## 标点行为占位：在公开目标锚点或当前指针位置落点标点
## @side_effect
func release_ping_behavior() -> void:
	if _shell._egg_plugin == null or not _shell._egg_plugin.has_method("show_ping_marker"):
		return
	var anchor: Vector2 = resolve_ping_anchor(mouse_screen_pos())
	if anchor == INVALID_USER_ANCHOR:
		return
	_shell._egg_plugin.show_ping_marker(anchor)

## 表情行为占位：在本地发送者锚点旁发出气泡
## @side_effect
func release_emote_behavior() -> void:
	if _shell._egg_plugin == null or not _shell._egg_plugin.has_method("show_emote_bubble"):
		return
	var anchor: Vector2 = resolve_user_anchor(local_user_id())
	if anchor == INVALID_USER_ANCHOR:
		return
	_shell._egg_plugin.show_emote_bubble(int(_shell._egg_plugin.get_selected_emote_id()), anchor)

#==target resolution==
## 读取当前砸蛋目标键：未开局为房间内人类成员 user_id（正）；对局中为除投掷者自身外的全部玩家 player_id（负编码 -player_id）
## @pure
func get_egg_target_keys() -> Array[int]:
	if _shell.plugin_slot == null:
		return []
	if not _shell._started or _shell._match_seat_player_ids.is_empty():
		if _shell.plugin_slot.has_method("get_room_target_keys"):
			return _shell.plugin_slot.get_room_target_keys()
		return []
	var result: Array[int] = []
	var self_player_id: int = int(_shell._match_user_player_ids.get(local_user_id(), 0))
	for raw_player_id: Variant in _shell._match_seat_player_ids.values():
		var player_id: int = int(raw_player_id)
		if player_id > 0 and player_id != self_player_id:
			result.append(-player_id)
	return result

## 解析目标键对应的屏幕全局锚点：正数为人类用户 user_id，负数为对局玩家 player_id
## @pure
func resolve_egg_anchor(target_key: int) -> Vector2:
	if target_key > 0:
		return resolve_user_anchor(target_key)
	if target_key < 0:
		return resolve_match_player_anchor(-target_key)
	return INVALID_USER_ANCHOR

## 解析对局玩家 player_id 的屏幕全局锚点：牌桌取玩家卡面中心；房间视图按 user 映射回退到大厅行
## @pure
func resolve_match_player_anchor(player_id: int) -> Vector2:
	if player_id <= 0:
		return INVALID_USER_ANCHOR
	if _shell._view_mode == _shell.TABLE:
		var table_local: Vector2 = resolve_table_player_anchor_local(player_id)
		if table_local.x < 0.0 or table_local.y < 0.0:
			return INVALID_USER_ANCHOR
		return _shell.table_frame.get_global_transform() * table_local
	if _shell._view_mode == _shell.ROOM:
		for raw_user_id: Variant in _shell._match_user_player_ids.keys():
			if int(_shell._match_user_player_ids[raw_user_id]) == player_id:
				return resolve_user_anchor(int(raw_user_id))
	return INVALID_USER_ANCHOR

## 解析当前砸蛋目标键：优先鼠标附近锚点的其他房间玩家，其次上次目标，最后首个其他房间玩家
## 目标键：人类成员为正 user_id，AI 席为 -(seat_index + 1)
## @pure
func resolve_egg_target() -> int:
	if _shell.plugin_slot == null:
		return 0
	var self_id: int = local_user_id()
	var mouse_pos: Vector2 = _shell.get_viewport().get_mouse_position()
	var best_target_key: int = 0
	var best_distance: float = 120.0
	var fallback_target_key: int = 0
	var target_keys: Array[int] = get_egg_target_keys()
	for member_target_key: int in target_keys:
		if member_target_key == self_id:
			continue
		if fallback_target_key == 0:
			fallback_target_key = member_target_key
		var anchor: Vector2 = resolve_egg_anchor(member_target_key)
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
	if _shell.plugin_slot == null:
		return mouse_pos
	var self_id: int = local_user_id()
	var best_anchor: Vector2 = INVALID_USER_ANCHOR
	var best_distance: float = 120.0
	for member_target_key: int in get_egg_target_keys():
		if member_target_key == self_id:
			continue
		var anchor: Vector2 = resolve_egg_anchor(member_target_key)
		if anchor == INVALID_USER_ANCHOR:
			continue
		var distance: float = anchor.distance_to(mouse_pos)
		if distance < best_distance:
			best_distance = distance
			best_anchor = anchor
	if best_anchor != INVALID_USER_ANCHOR:
		return best_anchor
	return mouse_pos

#==throw submission==
## 提交一次界面砸蛋投掷：校验目标为其他房间玩家（含 AI 席）且双方锚点有效后进入本地冷却调度
## @side_effect
func submit_egg_throw(target_key: int, item_id: int) -> bool:
	if _shell.plugin_slot == null or not _shell.plugin_slot.has_method("request_local_throw"):
		return false
	if target_key == 0 or target_key == local_user_id():
		return false
	if not get_egg_target_keys().has(target_key):
		return false
	var sender_anchor: Vector2 = resolve_user_anchor(local_user_id())
	var target_anchor: Vector2 = resolve_egg_anchor(target_key)
	if sender_anchor == INVALID_USER_ANCHOR or target_anchor == INVALID_USER_ANCHOR:
		return false
	_last_egg_target_user_id = target_key
	return bool(_shell.plugin_slot.request_local_throw(target_key, item_id))

## 本地砸蛋批次就绪：复检自砸与双方锚点后提交协议消息；服务端全房广播，投掷者经广播回包本地渲染
## @signal_listener
func on_local_egg_batch_ready(target_key: int, item_id: int, count: int) -> void:
	if _shell.plugin_slot == null:
		return
	if target_key == 0 or target_key == local_user_id():
		return
	var sender_anchor: Vector2 = resolve_user_anchor(local_user_id())
	var target_anchor: Vector2 = resolve_egg_anchor(target_key)
	if sender_anchor == INVALID_USER_ANCHOR or target_anchor == INVALID_USER_ANCHOR:
		return
	var target_user_id: int = target_key if target_key > 0 else 0
	var target_player_id: int = -target_key if target_key < 0 else 0
	_shell.plugin_slot.request_send_egg(target_user_id, item_id, count, target_player_id)

#==remote launch==
## 启动砸蛋抛射：发送者走用户锚点，目标按目标键（user_id 或 AI 席）解析锚点；任一方无效则跳过；批次按 count 均摊
## @side_effect
func launch_egg_message(message: Variant) -> void:
	if _shell._egg_plugin == null:
		return
	var sender_anchor: Vector2 = resolve_user_anchor(int(message.sender_user_id))
	var target_key: int = int(message.target_user_id)
	if target_key <= 0 and int(message.target_player_id) > 0:
		target_key = -int(message.target_player_id)
	var target_anchor: Vector2 = resolve_egg_anchor(target_key)
	if sender_anchor == INVALID_USER_ANCHOR or target_anchor == INVALID_USER_ANCHOR:
		return
	var count: int = clampi(int(message.count), 1, 10)
	if _shell._egg_plugin.has_method("launch_egg_batch"):
		var target_area_size: Vector2 = resolve_egg_target_area_size(target_key)
		_shell._egg_plugin.launch_egg_batch(int(message.item_id), sender_anchor, target_anchor, count, hash(int(message.sender_user_id)) & 0x7fffffff, target_area_size)
		return
	_shell._egg_plugin.launch_egg(int(message.item_id), sender_anchor, target_anchor)
