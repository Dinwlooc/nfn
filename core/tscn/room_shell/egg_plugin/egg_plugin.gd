## 交互行为轮盘与抛射插件：挂在 RoomShell/PluginSlot，提供总轮盘/投掷物子轮盘、长短按手势、随机落点抛射、蛋碎特效与表情/标点占位框架，不进入 GlobalConsole。
extends CanvasLayer
#==constants==
## 行为枚举：标点
const BEHAVIOR_PING: int = 0
## 行为枚举：表情
const BEHAVIOR_EMOTE: int = 1
## 行为枚举：投掷物
const BEHAVIOR_PROJECTILE: int = 2
## 轮盘开启类型：关闭
const WHEEL_NONE: int = 0
## 轮盘开启类型：总轮盘（标点/表情/投掷物）
const WHEEL_TOTAL: int = 1
## 轮盘开启类型：投掷物子轮盘（蛋/番茄）
const WHEEL_PROJECTILE: int = 2
## 长按判定阈值（毫秒）
const LONG_PRESS_THRESHOLD_MSEC: int = 220
## 轮盘支持的占位道具列表（0=蛋，1=番茄占位）
const WHEEL_ITEM_IDS: Array[int] = [0, 1]
## 总轮盘支持的行为列表（0=标点，1=表情，2=投掷物）
const TOTAL_BEHAVIORS: Array[int] = [0, 1, 2]
## 抛射物飞行时长（秒）
const FLIGHT_DURATION: float = 0.45
## 蛋碎特效生命周期（秒，不超过 0.5 秒）
const SHATTER_DURATION: float = 0.45
## 表情气泡占位停留时长（秒）
const EMOTE_BUBBLE_DURATION: float = 1.0
## 标点涟漪占位停留时长（秒）
const PING_MARKER_DURATION: float = 0.8
## 场景内允许同时存在的活跃抛射物上限
const MAX_ACTIVE_PROJECTILES: int = 40
## 批次连发均摊窗口时长（毫秒）
const SPREAD_WINDOW_MSEC: int = 1000
## 单批允许发射的最大枚数
const MAX_BATCH_COUNT: int = 10
## 投掷物飞行求解器脚本（弹道与落点逻辑件）
const EggFlightSolver = preload("eggFlightSolver.gd")
## 轮盘格式化脚本（配色、道具文案/贴图与样式构建）
const EggWheelFormat = preload("eggWheelFormat.gd")
## 贴图不可加载时的兜底抛射物尺寸
const FALLBACK_SIZE: Vector2 = Vector2(40.0, 40.0)
## 蛋碎特效容器尺寸（像素）
const SHATTER_BOX_SIZE: Vector2 = Vector2(120.0, 120.0)
## 番茄溅射特效生命周期（秒，不超过 0.5 秒）
const TOMATO_SPLASH_DURATION: float = 0.45
## 番茄溅射特效容器尺寸（像素）
const TOMATO_SPLASH_BOX_SIZE: Vector2 = Vector2(128.0, 128.0)
## 抛射物入场初始缩放比例
const PROJECTILE_ENTRY_SCALE: float = 0.8
## 抛射物入场缩放完成时长占总飞行时长的比例
const PROJECTILE_ENTRY_SCALE_RATIO: float = 0.35
## 落地特效类型：蛋碎
const _FX_KIND_EGG: StringName = &"egg_shatter"
## 落地特效类型：番茄溅射
const _FX_KIND_TOMATO: StringName = &"tomato_splash"
## 标点涟漪容器尺寸（像素）
const PING_BOX_SIZE: Vector2 = Vector2(96.0, 96.0)
## 手势状态：无按键按下
const _PRESS_NONE: int = 0
## 手势状态：中键交互按钮按下
const _PRESS_ACTIVATION: int = 1
## 手势状态：G 键投掷快捷键按下
const _PRESS_PROJECTILE: int = 2
#==signals==
## 选中投掷物道具时发出
## @emitter
signal item_selected(item_id: int)
## 选中总轮盘行为时发出
## @emitter
signal behavior_selected(behavior: int)
## 短按释放当前选定行为时发出
## @emitter
signal behavior_released(behavior: int)
## 短按释放当前选定投掷物时发出
## @emitter
signal projectile_released(item_id: int)
## 轮盘开启或关闭状态变更时发出
## @emitter
signal wheel_state_changed(open: bool, wheel_kind: int)
#==types==
## 轮盘槽位强类型描述记录
## @record
class WheelSlotDescriptor extends RefCounted:
	var slot_index: int = 0
	var behavior: int = 0
	var item_id: int = 0
	var label_key: StringName = &""
	var icon_path: String = ""
	var center: Vector2 = Vector2.ZERO
	func _init(next_slot_index: int, next_behavior: int, next_item_id: int, next_label_key: StringName, next_icon_path: String, next_center: Vector2) -> void:
		slot_index = next_slot_index
		behavior = next_behavior
		item_id = next_item_id
		label_key = next_label_key
		icon_path = next_icon_path
		center = next_center
## 待发射抛射物排队记录
## @record
class PendingProjectile extends RefCounted:
	var item_id: int = 0
	var from_screen: Vector2 = Vector2.ZERO
	var to_screen: Vector2 = Vector2.ZERO
	var due_msec: float = 0.0
	func _init(next_item_id: int, next_from: Vector2, next_to: Vector2, next_due_msec: float) -> void:
		item_id = next_item_id
		from_screen = next_from
		to_screen = next_to
		due_msec = next_due_msec
#==members==
## 全屏抛射覆盖层（场景子节点 Overlay）
var _overlay: Control = null
## 命中特效覆盖层（场景子节点 FxLayer）
var _fx_layer: Control = null
## 表情气泡覆盖层（场景子节点 BubbleLayer）
var _bubble_layer: Control = null
## 标点涟漪覆盖层（场景子节点 PingLayer）
var _ping_layer: Control = null
## 交互轮盘根节点（场景子节点 Wheel）
var _wheel: Variant = null
## 气泡卡片样式
var _bubble_style: StyleBoxFlat = null
## 最近一次批次首枚捕获的两点屏幕全局坐标 [from_screen, to_screen]
var _last_launch_points: PackedVector2Array = PackedVector2Array()
## 尚未到时入场的待发射抛射队列
var _pending_projectiles: Array[PendingProjectile] = []
## 插件自身创建的视觉补间（飞行/特效/气泡/标点），供确定性步进按有效性推进
var _visual_tweens: Array[Tween] = []
## 投掷物飞行求解器（落点散射、飞行控制点与随机源）
var _flight: Variant = EggFlightSolver.new()
## 可注入的毫秒时钟提供者（无效时退回引擎时钟）
var _now_msec_provider: Callable = Callable()
## 最近一次发射抛射物的二次贝塞尔控制点（未发射前为 Vector2.ZERO）
var _last_flight_control_point: Vector2 = Vector2.ZERO
## 成功入场的抛射物累计总数
var _launched_count: int = 0
## 当前轮盘开启类型
var _open_wheel_kind: int = WHEEL_NONE
## 当前悬停的槽位索引
var _hovered_slot: int = -1
## 当前已选中的行为（默认标点）
var _selected_behavior: int = BEHAVIOR_PING
## 当前已选中的道具 id（默认蛋）
var _selected_item_id: int = WHEEL_ITEM_IDS[0]
## 当前已选中的表情 id（预留默认 0）
var _selected_emote_id: int = 0
## 打开轮盘前的选定值（供取消时恢复）
var _selection_before_open: int = BEHAVIOR_PING
## 当前处于按下态的手势类型
var _active_press_kind: int = _PRESS_NONE
## 当前手势按下的时间戳（毫秒）
var _press_start_msec: float = 0.0
## 当前手势按下时的屏幕位置
var _press_screen_pos: Vector2 = Vector2.ZERO
## 当前手势是否已被 cancel_wheel 取消
var _press_cancelled: bool = false
#==public_queries==
## 轮盘当前是否处于打开状态
## @pure
func is_wheel_open() -> bool:
	return _wheel != null and _wheel.visible and _open_wheel_kind != WHEEL_NONE
## 获取当前打开的轮盘类型（WHEEL_NONE / WHEEL_TOTAL / WHEEL_PROJECTILE）
## @pure
func get_open_wheel_kind() -> int:
	if not is_wheel_open():
		return WHEEL_NONE
	return _open_wheel_kind
## 获取当前选中的总轮盘行为
## @pure
func get_selected_behavior() -> int:
	return _selected_behavior
## 获取当前选中的投掷物道具 id
## @pure
func get_selected_item_id() -> int:
	return _selected_item_id
## 获取当前选中的表情 id（预留框架默认 0）
## @pure
func get_selected_emote_id() -> int:
	return _selected_emote_id
## 获取当前打开轮盘的槽位总数；关闭时返回 0
## @pure
func get_wheel_slot_count() -> int:
	if not is_wheel_open():
		return 0
	return _wheel.get_slot_count(_open_wheel_kind)
## 获取当前指针悬停的槽位索引；关闭时返回 -1
## @pure
func get_wheel_hovered_slot() -> int:
	if not is_wheel_open():
		return -1
	return _hovered_slot
## 读取静态扇区中心屏幕坐标；关闭或越界返回 Vector2.ZERO
## @pure
func get_wheel_slot_center(slot_index: int) -> Vector2:
	if not is_wheel_open():
		return Vector2.ZERO
	return _wheel.get_slot_center(_open_wheel_kind, slot_index)
## 构建指定槽位的强类型描述；轮盘关闭或越界返回 null
## @nullable_pure
func get_wheel_slot_descriptor(slot_index: int) -> WheelSlotDescriptor:
	if not is_wheel_open():
		return null
	if slot_index < 0 or slot_index >= get_wheel_slot_count():
		return null
	var center: Vector2 = get_wheel_slot_center(slot_index)
	match _open_wheel_kind:
		WHEEL_TOTAL:
			return _build_total_slot_descriptor(slot_index, center)
		WHEEL_PROJECTILE:
			return _build_projectile_slot_descriptor(slot_index, center)
		_:
			return null
## 当前活跃抛射物数量
## @pure
func get_active_projectile_count() -> int:
	if _overlay == null:
		return 0
	return _overlay.get_child_count()
## 当前活跃特效节点数量
## @pure
func get_active_effect_count() -> int:
	if _fx_layer == null:
		return 0
	return _fx_layer.get_child_count()
## 尚未发射的待入场抛射物数量
## @pure
func get_pending_projectile_count() -> int:
	return _pending_projectiles.size()
## 已成功入场的抛射物累计总数
## @pure
func get_launched_count() -> int:
	return _launched_count
## 最近一次批次首枚捕获的屏幕全局坐标 [from_screen, to_screen]；未发射时为空
## @pure
func get_last_launch_points() -> PackedVector2Array:
	return _last_launch_points.duplicate()
## 最近一次发射抛射物的二次贝塞尔控制点；未发射前返回 Vector2.ZERO
## @pure
func get_last_flight_control_point() -> Vector2:
	return _last_flight_control_point
## 当前活跃表情气泡数量
## @pure
func get_active_bubble_count() -> int:
	if _bubble_layer == null:
		return 0
	return _bubble_layer.get_child_count()
## 当前活跃标点涟漪数量
## @pure
func get_active_ping_count() -> int:
	if _ping_layer == null:
		return 0
	return _ping_layer.get_child_count()
#==public_commands==
## 注入外部毫秒时钟提供者；传入空 Callable 恢复使用引擎时钟
## @side_effect
func set_now_msec_provider(provider: Callable) -> void:
	_now_msec_provider = provider
## 注入内置随机数生成器种子；固定后内置随机序列可复现
## @side_effect
func set_rng_seed(seed_value: int) -> void:
	_flight.set_rng_seed(seed_value)
## 注入随机落点偏移提供者；传入空 Callable 恢复引擎随机源
## @side_effect
func set_landing_random_provider(provider: Callable) -> void:
	_flight.set_landing_random_provider(provider)
## 注入飞行弧线随机系数提供者（无参返回 float）；传入空 Callable 恢复引擎随机源
## @side_effect
func set_flight_random_provider(provider: Callable) -> void:
	_flight.set_flight_random_provider(provider)
## 响应中键交互按钮按下：与 G 键互斥，记录起始时刻
## @side_effect
func handle_activation_button_down(screen_pos: Vector2) -> void:
	if _active_press_kind != _PRESS_NONE:
		return
	_active_press_kind = _PRESS_ACTIVATION
	_press_start_msec = _now_msec()
	_press_screen_pos = screen_pos
	_press_cancelled = false
## 响应中键交互按钮松开：已开总轮盘则提交关闭，未开且短于阈值则短按释放
## @side_effect
func handle_activation_button_up(_screen_pos: Vector2) -> void:
	if _active_press_kind != _PRESS_ACTIVATION:
		return
	var was_cancelled: bool = _press_cancelled
	var elapsed_msec: float = _now_msec() - _press_start_msec
	_reset_press_state()
	if was_cancelled:
		return
	if is_wheel_open() and _open_wheel_kind == WHEEL_TOTAL:
		close_wheel()
		return
	if elapsed_msec >= float(LONG_PRESS_THRESHOLD_MSEC):
		return
	behavior_released.emit(_selected_behavior)
## 响应 G 键投掷快捷键按下：与中键手势互斥，记录起始时刻
## @side_effect
func handle_projectile_key_down(screen_pos: Vector2) -> void:
	if _active_press_kind != _PRESS_NONE:
		return
	_active_press_kind = _PRESS_PROJECTILE
	_press_start_msec = _now_msec()
	_press_screen_pos = screen_pos
	_press_cancelled = false
## 响应 G 键投掷快捷键松开：已开投掷物子轮盘则提交关闭，未开且短于阈值则短按释放
## @side_effect
func handle_projectile_key_up(_screen_pos: Vector2) -> void:
	if _active_press_kind != _PRESS_PROJECTILE:
		return
	var was_cancelled: bool = _press_cancelled
	var elapsed_msec: float = _now_msec() - _press_start_msec
	_reset_press_state()
	if was_cancelled:
		return
	if is_wheel_open() and _open_wheel_kind == WHEEL_PROJECTILE:
		close_wheel()
		return
	if elapsed_msec >= float(LONG_PRESS_THRESHOLD_MSEC):
		return
	projectile_released.emit(_selected_item_id)
## 推进长按手势判定：到达 220ms 阈值时打开对应轮盘
## @delegates(open_total_wheel,open_projectile_wheel)
func tick_press_state() -> void:
	if _active_press_kind == _PRESS_NONE or _press_cancelled or is_wheel_open():
		return
	var elapsed_msec: float = _now_msec() - _press_start_msec
	if elapsed_msec < float(LONG_PRESS_THRESHOLD_MSEC):
		return
	match _active_press_kind:
		_PRESS_ACTIVATION:
			open_total_wheel(_press_screen_pos)
		_PRESS_PROJECTILE:
			open_projectile_wheel(_press_screen_pos)
## 在指定屏幕位置打开总轮盘
## @delegates(_open_wheel)
func open_total_wheel(screen_pos: Vector2) -> void:
	_open_wheel(WHEEL_TOTAL, screen_pos)
## 在指定屏幕位置打开投掷物子轮盘
## @delegates(_open_wheel)
func open_projectile_wheel(screen_pos: Vector2) -> void:
	_open_wheel(WHEEL_PROJECTILE, screen_pos)
## 提交当前悬停项并关闭轮盘
## @side_effect
func close_wheel() -> void:
	if not is_wheel_open():
		return
	var committed_kind: int = _open_wheel_kind
	var committed_slot: int = _hovered_slot
	_open_wheel_kind = WHEEL_NONE
	_hovered_slot = -1
	_wheel.close()
	_commit_wheel_selection(committed_kind, committed_slot)
	_refresh_wheel_visuals()
	wheel_state_changed.emit(false, WHEEL_NONE)
## 取消轮盘选择：恢复打开前选定项，关闭轮盘且标记当前按键已取消
## @side_effect
func cancel_wheel() -> void:
	if _active_press_kind != _PRESS_NONE:
		_press_cancelled = true
	if not is_wheel_open():
		return
	var previous_kind: int = _open_wheel_kind
	match previous_kind:
		WHEEL_TOTAL:
			_selected_behavior = _selection_before_open
		WHEEL_PROJECTILE:
			_selected_item_id = _selection_before_open
	_open_wheel_kind = WHEEL_NONE
	_hovered_slot = -1
	_wheel.close()
	_refresh_wheel_visuals()
	wheel_state_changed.emit(false, WHEEL_NONE)
## 根据指针屏幕位置更新悬停扇区，内环死区保持当前选定项
## @side_effect
func update_wheel_pointer(screen_pos: Vector2) -> void:
	if not is_wheel_open():
		return
	var dead_zone_center: Vector2 = _wheel.get_dead_zone_center()
	var dead_zone_radius: float = _wheel.get_dead_zone_radius()
	if screen_pos.distance_to(dead_zone_center) <= dead_zone_radius:
		_hovered_slot = _current_selected_slot_for_open_wheel()
		_refresh_wheel_visuals()
		return
	var next_slot: int = _wheel.resolve_slot_by_angle(_open_wheel_kind, screen_pos, dead_zone_center, _current_selected_slot_for_open_wheel())
	if next_slot >= 0:
		_hovered_slot = next_slot
	_refresh_wheel_visuals()
## 直接切换总轮盘选定行为并发射 behavior_selected
## @side_effect
func select_total_behavior(behavior: int) -> bool:
	if not _is_valid_behavior(behavior):
		return false
	_selected_behavior = behavior
	if is_wheel_open() and _open_wheel_kind == WHEEL_TOTAL:
		_hovered_slot = behavior
	_refresh_wheel_visuals()
	behavior_selected.emit(behavior)
	return true
## 直接切换选定投掷物，同步总轮盘投掷物槽描述并发射 item_selected
## @side_effect
func select_projectile(item_id: int) -> bool:
	if not _is_valid_item_id(item_id):
		return false
	_selected_item_id = item_id
	if is_wheel_open() and _open_wheel_kind == WHEEL_PROJECTILE:
		_hovered_slot = item_id
	_refresh_wheel_visuals()
	item_selected.emit(item_id)
	return true
## 发射单枚占位道具（等价 count=1 批次）
## @delegates(launch_egg_batch)
func launch_egg(item_id: int, from_screen: Vector2, to_screen: Vector2) -> bool:
	return launch_egg_batch(item_id, from_screen, to_screen, 1, 0)
## 发射一批占位道具：每枚落点在目标区域矩形内随机取点，按 1000ms 窗口均摊入场（spread_seed 保留兼容，不参与落点）
## @side_effect
func launch_egg_batch(item_id: int, from_screen: Vector2, to_screen: Vector2, count: int, spread_seed: int = 0, scatter_area_size: Vector2 = Vector2.ZERO) -> bool:
	if not _is_valid_item_id(item_id) or not _is_valid_batch_count(count):
		return false
	if not _is_valid_screen_point(from_screen) or not _is_valid_screen_point(to_screen):
		return false
	if _overlay == null:
		return false
	var now_msec: float = _now_msec()
	var interval_msec: float = float(SPREAD_WINDOW_MSEC) / float(count)
	var scatter_area: Vector2 = _resolve_scatter_area_size(scatter_area_size)
	var first_to: Vector2 = _flight.resolve_final_landing_point(to_screen, scatter_area)
	_last_launch_points = PackedVector2Array([from_screen, first_to])
	_try_spawn_projectile(item_id, from_screen, first_to)
	for index: int in range(1, count):
		var target_point: Vector2 = _flight.resolve_final_landing_point(to_screen, scatter_area)
		var due_msec: float = now_msec + float(index) * interval_msec
		_pending_projectiles.append(PendingProjectile.new(item_id, from_screen, target_point, due_msec))
	return true
## 推进待发射队列，将已到时的抛射物逐枚入场
## @side_effect
func tick_projectiles() -> void:
	if _overlay == null or _pending_projectiles.is_empty():
		return
	var now_msec: float = _now_msec()
	var remaining: Array[PendingProjectile] = []
	for entry: PendingProjectile in _pending_projectiles:
		if entry.due_msec <= now_msec:
			_try_spawn_projectile(entry.item_id, entry.from_screen, entry.to_screen)
			continue
		remaining.append(entry)
	_pending_projectiles = remaining
## 立即清空全部活跃抛射物、待发射队列、命中特效、表情气泡与标点涟漪
## @side_effect
func finish_all_projectiles() -> void:
	_pending_projectiles.clear()
	_clear_layer_children(_overlay)
	_clear_layer_children(_fx_layer)
	_clear_layer_children(_bubble_layer)
	_clear_layer_children(_ping_layer)
## 占位框架：在角色锚点旁生成表情气泡并在 EMOTE_BUBBLE_DURATION 后移除
## @side_effect
func show_emote_bubble(emote_id: int, character_anchor: Vector2) -> bool:
	if _bubble_layer == null or emote_id < 0 or not _is_valid_screen_point(character_anchor):
		return false
	var bubble: PanelContainer = _build_emote_bubble(emote_id)
	bubble.position = _resolve_bubble_position(character_anchor)
	_bubble_layer.add_child(bubble)
	var tween: Tween = _track_visual_tween(bubble.create_tween())
	tween.tween_interval(maxf(0.0, EMOTE_BUBBLE_DURATION - 0.15))
	tween.tween_property(bubble, "modulate:a", 0.0, 0.15)
	tween.tween_callback(_clear_layer_child.bind(bubble, _bubble_layer))
	return true
## 占位框架：在目标锚点生成涟漪标点并在 PING_MARKER_DURATION 后移除
## @side_effect
func show_ping_marker(target_anchor: Vector2) -> bool:
	if _ping_layer == null or not _is_valid_screen_point(target_anchor):
		return false
	var marker: Control = Control.new()
	marker.mouse_filter = Control.MOUSE_FILTER_IGNORE
	marker.size = PING_BOX_SIZE
	marker.position = target_anchor - PING_BOX_SIZE * 0.5
	marker.set_meta(&"progress", 0.0)
	_ping_layer.add_child(marker)
	_ping_layer.queue_redraw()
	var tween: Tween = _track_visual_tween(marker.create_tween())
	tween.tween_method(_update_fx_progress.bind(marker), 0.0, 1.0, PING_MARKER_DURATION)
	tween.tween_callback(_clear_layer_child.bind(marker, _ping_layer))
	return true
#==lifecycle==
## 就绪：缓存场景静态节点、初始化表情气泡样式并连接特效绘制与刷新轮盘展示
## @override
func _ready() -> void:
	_flight.randomize_rng()
	_overlay = get_node_or_null("Overlay") as Control
	_fx_layer = get_node_or_null("FxLayer") as Control
	_bubble_layer = get_node_or_null("BubbleLayer") as Control
	_ping_layer = get_node_or_null("PingLayer") as Control
	_wheel = get_node_or_null("Wheel")
	_bubble_style = EggWheelFormat.build_sector_style(EggWheelFormat.WATCH_BASE_COLOR, EggWheelFormat.WATCH_GOLD_COLOR, 2)
	if _fx_layer != null:
		_fx_layer.draw.connect(_on_fx_layer_draw)
	if _ping_layer != null:
		_ping_layer.draw.connect(_on_ping_layer_draw)
	_refresh_wheel_visuals()
## 未注入外部时钟时每帧用引擎时钟推进待发射队列与长按状态
## @override
func _process(_delta: float) -> void:
	if _now_msec_provider.is_valid():
		return
	tick_press_state()
	tick_projectiles()
#==signal_listeners==
## 绘制 FxLayer 上全部活跃程序化落地特效（按道具类型分支绘制蛋碎或番茄溅射）
## @signal_listener
func _on_fx_layer_draw() -> void:
	if _fx_layer == null:
		return
	for child: Node in _fx_layer.get_children():
		var fx_node: Control = child as Control
		if fx_node == null:
			continue
		var progress: float = clampf(float(fx_node.get_meta(&"progress", 0.0)), 0.0, 1.0)
		var center: Vector2 = fx_node.position + fx_node.size * 0.5
		var fx_kind: StringName = StringName(fx_node.get_meta(&"fx_kind", _FX_KIND_EGG))
		match fx_kind:
			_FX_KIND_TOMATO:
				_draw_tomato_splash_fx(center, progress)
			_:
				_draw_egg_shatter_fx(center, progress)
## 绘制 PingLayer 上全部活跃标点金色怀表涟漪
## @signal_listener
func _on_ping_layer_draw() -> void:
	if _ping_layer == null:
		return
	for child: Node in _ping_layer.get_children():
		var marker: Control = child as Control
		if marker == null:
			continue
		var progress: float = clampf(float(marker.get_meta(&"progress", 0.0)), 0.0, 1.0)
		var center: Vector2 = marker.position + marker.size * 0.5
		var fade: float = 1.0 - progress
		var primary_radius: float = lerpf(6.0, 38.0, progress)
		var secondary_radius: float = lerpf(2.0, 24.0, progress)
		_ping_layer.draw_arc(center, primary_radius, 0.0, TAU, 32, Color(EggWheelFormat.WATCH_GOLD_COLOR.r, EggWheelFormat.WATCH_GOLD_COLOR.g, EggWheelFormat.WATCH_GOLD_COLOR.b, fade * 0.92), 2.5, true)
		_ping_layer.draw_arc(center, secondary_radius, 0.0, TAU, 24, Color(0.98, 0.94, 0.84, fade * 0.72), 1.5, true)
		_ping_layer.draw_circle(center, 4.0 * (1.0 - progress * 0.5), Color(EggWheelFormat.WATCH_GOLD_COLOR.r, EggWheelFormat.WATCH_GOLD_COLOR.g, EggWheelFormat.WATCH_GOLD_COLOR.b, fade))
#==internal==
## 打开指定类型轮盘并交由轮盘子场景按视口钳位到指针附近
## @side_effect
func _open_wheel(wheel_kind: int, screen_pos: Vector2) -> void:
	if _wheel == null:
		return
	match wheel_kind:
		WHEEL_TOTAL:
			_selection_before_open = _selected_behavior
		WHEEL_PROJECTILE:
			_selection_before_open = _selected_item_id
		_:
			return
	_open_wheel_kind = wheel_kind
	_hovered_slot = _selection_before_open
	_wheel.open_at(screen_pos)
	_refresh_wheel_visuals()
	wheel_state_changed.emit(true, wheel_kind)
## 提交关闭时的悬停槽位变更并触发对应选定信号
## @side_effect
func _commit_wheel_selection(committed_kind: int, committed_slot: int) -> void:
	match committed_kind:
		WHEEL_TOTAL:
			if not _is_valid_behavior(committed_slot):
				return
			var behavior_changed: bool = committed_slot != _selected_behavior
			_selected_behavior = committed_slot
			if behavior_changed:
				behavior_selected.emit(_selected_behavior)
		WHEEL_PROJECTILE:
			if not _is_valid_item_id(committed_slot):
				return
			var item_changed: bool = committed_slot != _selected_item_id
			_selected_item_id = committed_slot
			if item_changed:
				item_selected.emit(_selected_item_id)
## 重置手势按下态记录
## @side_effect
func _reset_press_state() -> void:
	_active_press_kind = _PRESS_NONE
	_press_start_msec = 0.0
	_press_screen_pos = Vector2.ZERO
	_press_cancelled = false
## 刷新轮盘可见分区、总轮盘投掷物同步、中心盘图标名称与高亮态（转交轮盘子场景展示）
## @side_effect
func _refresh_wheel_visuals() -> void:
	if _wheel == null:
		return
	_wheel.refresh(_open_wheel_kind, _hovered_slot, _selected_behavior, _selected_item_id)
## 获取当前毫秒时间戳（优先外部注入提供者，否则使用引擎时钟）
## @pure
func _now_msec() -> float:
	if _now_msec_provider.is_valid():
		return float(_now_msec_provider.call())
	return float(Time.get_ticks_msec())
## 返回当前打开轮盘对应的已选定槽位（用于内环死区保持当前项）
## @pure
func _current_selected_slot_for_open_wheel() -> int:
	if _open_wheel_kind == WHEEL_PROJECTILE:
		return _selected_item_id
	return _selected_behavior
## 构造总轮盘槽位强类型描述
## @pure
func _build_total_slot_descriptor(slot_index: int, center: Vector2) -> WheelSlotDescriptor:
	match slot_index:
		BEHAVIOR_PING:
			return WheelSlotDescriptor.new(slot_index, BEHAVIOR_PING, 0, &"ping", EggWheelFormat.PING_ICON_PATH, center)
		BEHAVIOR_EMOTE:
			return WheelSlotDescriptor.new(slot_index, BEHAVIOR_EMOTE, 0, &"emote", EggWheelFormat.EMOTE_ICON_PATH, center)
		_:
			return WheelSlotDescriptor.new(slot_index, BEHAVIOR_PROJECTILE, _selected_item_id, EggWheelFormat.item_label_key(_selected_item_id), EggWheelFormat.item_texture_path(_selected_item_id), center)
## 构造投掷物子轮盘槽位强类型描述
## @pure
func _build_projectile_slot_descriptor(slot_index: int, center: Vector2) -> WheelSlotDescriptor:
	return WheelSlotDescriptor.new(slot_index, BEHAVIOR_PROJECTILE, slot_index, EggWheelFormat.item_label_key(slot_index), EggWheelFormat.item_texture_path(slot_index), center)
## 登记插件视觉补间并剔除已失效引用
## @internal
func _track_visual_tween(tween: Tween) -> Tween:
	var active: Array[Tween] = []
	for entry: Variant in _visual_tweens:
		if entry is Tween and (entry as Tween).is_valid():
			active.append(entry as Tween)
	active.append(tween)
	_visual_tweens = active
	return tween

## 尝试在 Overlay 上入场单个抛射物；达到活跃上限时丢弃
## @side_effect
func _try_spawn_projectile(item_id: int, from_screen: Vector2, to_screen: Vector2) -> bool:
	if _overlay == null:
		return false
	if get_active_projectile_count() >= MAX_ACTIVE_PROJECTILES:
		return false
	_launch_projectile(item_id, from_screen, to_screen)
	_launched_count += 1
	return true
## 在 Overlay 上创建单个抛射物并启动二次贝塞尔飞行、自适应自旋与入场缩放动画
## @side_effect
func _launch_projectile(item_id: int, from_screen: Vector2, to_screen: Vector2) -> void:
	var projectile: Control = _build_projectile(item_id)
	var half_size: Vector2 = projectile.size * 0.5
	projectile.pivot_offset = half_size
	projectile.position = from_screen - half_size
	projectile.scale = Vector2.ONE * PROJECTILE_ENTRY_SCALE
	_overlay.add_child(projectile)
	var control_point: Vector2 = _flight.resolve_flight_control_point(from_screen, to_screen)
	_last_flight_control_point = control_point
	var spin_target: float = TAU if to_screen.x >= from_screen.x else -TAU
	var entry_scale_duration: float = FLIGHT_DURATION * PROJECTILE_ENTRY_SCALE_RATIO
	var tween: Tween = _track_visual_tween(projectile.create_tween())
	tween.tween_method(_update_projectile_bezier_position.bind(projectile, from_screen, control_point, to_screen), 0.0, 1.0, FLIGHT_DURATION).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.parallel().tween_property(projectile, "rotation", spin_target, FLIGHT_DURATION)
	tween.parallel().tween_property(projectile, "scale", Vector2.ONE, entry_scale_duration).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_callback(_handle_projectile_landed.bind(projectile, item_id, to_screen))
## 飞行补间回调：按二次贝塞尔曲线更新抛射物屏幕位置
## @external
func _update_projectile_bezier_position(t: float, projectile: Control, from_screen: Vector2, control_point: Vector2, to_screen: Vector2) -> void:
	if not is_instance_valid(projectile):
		return
	var clamped_t: float = clampf(t, 0.0, 1.0)
	var inv_t: float = 1.0 - clamped_t
	var center_pos: Vector2 = inv_t * inv_t * from_screen + 2.0 * inv_t * clamped_t * control_point + clamped_t * clamped_t * to_screen
	projectile.position = center_pos - projectile.size * 0.5
## 抛射物落地回调：移除抛射物并按道具类型播放对应落地特效
## @external
func _handle_projectile_landed(projectile: Control, item_id: int, landing_pos: Vector2) -> void:
	_clear_layer_child(projectile, _overlay)
	match item_id:
		0:
			_spawn_landing_fx(landing_pos, _FX_KIND_EGG, SHATTER_BOX_SIZE, SHATTER_DURATION)
		1:
			_spawn_landing_fx(landing_pos, _FX_KIND_TOMATO, TOMATO_SPLASH_BOX_SIZE, TOMATO_SPLASH_DURATION)
		_:
			return
## 在 FxLayer 落点创建指定类型的程序化落地特效并在生命周期结束后自动清理
## @external
func _spawn_landing_fx(landing_pos: Vector2, fx_kind: StringName, box_size: Vector2, duration: float) -> void:
	if _fx_layer == null:
		return
	var fx_node: Control = Control.new()
	fx_node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fx_node.size = box_size
	fx_node.position = landing_pos - box_size * 0.5
	fx_node.set_meta(&"fx_kind", fx_kind)
	fx_node.set_meta(&"progress", 0.0)
	_fx_layer.add_child(fx_node)
	_fx_layer.queue_redraw()
	var tween: Tween = _track_visual_tween(fx_node.create_tween())
	tween.tween_method(_update_fx_progress.bind(fx_node), 0.0, 1.0, duration)
	tween.tween_callback(_clear_layer_child.bind(fx_node, _fx_layer))
## 绘制蛋碎程序化特效：奶白冲击环、蛋黄浆液与蛋壳/蛋液碎片下坠淡出
## @external
func _draw_egg_shatter_fx(center: Vector2, progress: float) -> void:
	var fade: float = 1.0 - progress
	var ring_radius: float = lerpf(8.0, 38.0, progress)
	var ring_color: Color = Color(0.98, 0.95, 0.86, fade * 0.9)
	_fx_layer.draw_arc(center, ring_radius, 0.0, TAU, 32, ring_color, lerpf(5.0, 1.5, progress), true)
	var yolk_splat_color: Color = Color(0.96, 0.78, 0.24, fade * 0.82)
	_fx_layer.draw_circle(center + Vector2(0.0, progress * 6.0), lerpf(10.0, 16.0, progress), yolk_splat_color)
	for shard_index: int in range(8):
		var angle: float = float(shard_index) * (TAU / 8.0) + 0.35
		var speed: float = 28.0 if shard_index % 2 == 0 else 42.0
		var pos: Vector2 = center + Vector2(cos(angle), sin(angle)) * (speed * progress) + Vector2(0.0, 36.0 * progress * progress)
		if shard_index % 2 == 0:
			var shell_size: float = lerpf(5.5, 2.5, progress)
			var shell_color: Color = Color(0.97, 0.94, 0.88, fade)
			_draw_fx_diamond(pos, angle + progress * 1.4, shell_size, shell_size * 0.68, shell_color)
			continue
		var yolk_drop_color: Color = Color(0.98, 0.80, 0.26, fade)
		_fx_layer.draw_circle(pos, lerpf(4.2, 1.8, progress), yolk_drop_color)
## 绘制番茄溅射程序化特效：红润冲击环、汁液飞溅、果肉块与金黄番茄籽
## @external
func _draw_tomato_splash_fx(center: Vector2, progress: float) -> void:
	var fade: float = 1.0 - progress
	var ring_radius: float = lerpf(8.0, 44.0, progress)
	var ring_color: Color = Color(0.96, 0.30, 0.24, fade * 0.88)
	_fx_layer.draw_arc(center, ring_radius, 0.0, TAU, 32, ring_color, lerpf(5.5, 1.5, progress), true)
	var juice_pool_color: Color = Color(0.86, 0.16, 0.14, fade * 0.82)
	_fx_layer.draw_circle(center + Vector2(0.0, progress * 5.0), lerpf(11.0, 20.0, progress), juice_pool_color)
	for drop_index: int in range(8):
		var drop_angle: float = float(drop_index) * (TAU / 8.0) + 0.22
		var drop_speed: float = 48.0 if drop_index % 2 == 0 else 36.0
		var drop_pos: Vector2 = center + Vector2(cos(drop_angle), sin(drop_angle)) * (drop_speed * progress) + Vector2(0.0, 28.0 * progress * progress)
		var drop_color: Color = Color(0.94, 0.22, 0.18, fade * 0.9)
		_fx_layer.draw_circle(drop_pos, lerpf(4.0, 1.5, progress), drop_color)
	for pulp_index: int in range(6):
		var pulp_angle: float = float(pulp_index) * (TAU / 6.0) + 0.55
		var pulp_pos: Vector2 = center + Vector2(cos(pulp_angle), sin(pulp_angle)) * (26.0 * progress) + Vector2(0.0, 40.0 * progress * progress)
		var pulp_half: float = lerpf(6.5, 3.2, progress)
		var pulp_color: Color = Color(0.76, 0.11, 0.11, fade * 0.95)
		_draw_fx_diamond(pulp_pos, pulp_angle + progress * 1.8, pulp_half, pulp_half * 0.72, pulp_color)
	for seed_index: int in range(6):
		var seed_angle: float = float(seed_index) * (TAU / 6.0) + 0.12
		var seed_pos: Vector2 = center + Vector2(cos(seed_angle), sin(seed_angle)) * (32.0 * progress) + Vector2(0.0, 24.0 * progress * progress)
		var seed_color: Color = Color(0.98, 0.84, 0.42, fade * 0.95)
		_draw_fx_diamond(seed_pos, seed_angle, lerpf(3.6, 2.2, progress), lerpf(1.9, 1.1, progress), seed_color)
## 在 FxLayer 上绘制指定朝向的菱形碎片/籽粒
## @external
func _draw_fx_diamond(center: Vector2, angle: float, half_len: float, half_width: float, color: Color) -> void:
	var dir: Vector2 = Vector2(cos(angle), sin(angle))
	var normal: Vector2 = Vector2(-dir.y, dir.x)
	var points: PackedVector2Array = PackedVector2Array([
		center + dir * half_len,
		center + normal * half_width,
		center - dir * half_len,
		center - normal * half_width
	])
	_fx_layer.draw_colored_polygon(points, color)
## 更新程序化自绘特效的动画进度并触发所属层重绘
## @external
func _update_fx_progress(progress_value: float, fx_node: Control) -> void:
	if not is_instance_valid(fx_node):
		return
	fx_node.set_meta(&"progress", progress_value)
	var parent_layer: Control = fx_node.get_parent() as Control
	if parent_layer != null:
		parent_layer.queue_redraw()
## 构建抛射物节点：优先使用预置 svg 贴图，资源不可加载时回退为程序化色块
## @side_effect
func _build_projectile(item_id: int) -> Control:
	var texture: Texture2D = EggWheelFormat.load_item_texture(item_id)
	if texture == null:
		return _build_fallback_projectile(item_id)
	var sprite: TextureRect = TextureRect.new()
	sprite.texture = texture
	sprite.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	sprite.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	sprite.size = texture.get_size()
	sprite.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return sprite
## 兜底抛射物：贴图不可加载时以程序化色块表示占位道具
## @side_effect
func _build_fallback_projectile(item_id: int) -> Control:
	var rect: ColorRect = ColorRect.new()
	rect.color = EggWheelFormat.fallback_color(item_id)
	rect.size = FALLBACK_SIZE
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return rect
## 构建表情气泡占位节点
## @side_effect
func _build_emote_bubble(emote_id: int) -> PanelContainer:
	var bubble: PanelContainer = PanelContainer.new()
	bubble.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if _bubble_style != null:
		bubble.add_theme_stylebox_override(&"panel", _bubble_style)
	var label: Label = Label.new()
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.text = "✦ 表情" if emote_id == 0 else "✦ #%d" % emote_id
	bubble.add_child(label)
	return bubble
## 计算表情气泡放置在角色锚点旁的屏幕位置
## @pure
func _resolve_bubble_position(character_anchor: Vector2) -> Vector2:
	var desired: Vector2 = character_anchor + Vector2(18.0, -52.0)
	return Vector2(maxf(0.0, desired.x), maxf(0.0, desired.y))
#==static_helpers==
## 行为枚举值是否合法
## @pure
static func _is_valid_behavior(behavior: int) -> bool:
	return behavior == BEHAVIOR_PING or behavior == BEHAVIOR_EMOTE or behavior == BEHAVIOR_PROJECTILE
## 道具 id 是否为已支持的占位道具（0 蛋 / 1 番茄占位）
## @pure
static func _is_valid_item_id(item_id: int) -> bool:
	return item_id == 0 or item_id == 1
## 批次数量是否在合法范围内 [1, 10]
## @pure
static func _is_valid_batch_count(count: int) -> bool:
	return count >= 1 and count <= MAX_BATCH_COUNT
## 屏幕点是否为有效锚点（任一分量为负视为离线或无效锚点）
## @pure
static func _is_valid_screen_point(point: Vector2) -> bool:
	return point.x >= 0.0 and point.y >= 0.0
## 立即清空指定层下的全部子节点
static func _clear_layer_children(layer_node: Control) -> void:
	if layer_node == null:
		return
	var children: Array[Node] = layer_node.get_children()
	for child: Node in children:
		layer_node.remove_child(child)
		child.queue_free()
	layer_node.queue_redraw()
## 从指定父层摘除并释放单个子节点
static func _clear_layer_child(child: Node, layer_node: Control) -> void:
	if not is_instance_valid(child):
		return
	if layer_node != null and child.get_parent() == layer_node:
		layer_node.remove_child(child)
		layer_node.queue_redraw()
	child.queue_free()
## 解析散射区域尺寸：调用方给出正尺寸时采用，否则回落玩家目标卡 RenderItem 设计尺寸
## @pure
static func _resolve_scatter_area_size(scatter_area_size: Vector2) -> Vector2:
	if scatter_area_size.x > 0.0 and scatter_area_size.y > 0.0:
		return scatter_area_size
	return EggFlightSolver.DEFAULT_SCATTER_AREA_SIZE
