## 砸蛋交互轮盘子场景：怀表盘面、总轮盘/投掷物轮盘扇区与中心盘的静态节点、展示刷新、角度几何与金环绘制。
extends Control

#==preloads==
## 轮盘格式化脚本（配色、道具文案/贴图与样式构建）
const EggWheelFormat = preload("eggWheelFormat.gd")

#==constants==
## 轮盘类型：无（与插件协议一致）
const KIND_NONE: int = 0
## 轮盘类型：总轮盘
const KIND_TOTAL: int = 1
## 轮盘类型：投掷物子轮盘
const KIND_PROJECTILE: int = 2

#==private members==
## 金环绘制层
var _ring_overlay: Control = null
## 总轮盘扇区根
var _total_sectors_root: Control = null
## 投掷物子轮盘扇区根
var _projectile_sectors_root: Control = null
## 中心盘
var _center_dial: PanelContainer = null
## 中心盘图标
var _center_icon: TextureRect = null
## 中心盘文本
var _center_label: Label = null
## 总轮盘扇区节点表
var _total_sectors: Array[PanelContainer] = []
## 总轮盘投掷物槽图标
var _total_projectile_icon: TextureRect = null
## 总轮盘投掷物槽文本
var _total_projectile_label: Label = null
## 投掷物子轮盘扇区节点表
var _projectile_sectors: Array[PanelContainer] = []
## 扇区未选中样式
var _sector_idle_style: StyleBoxFlat = null
## 扇区选中样式
var _sector_active_style: StyleBoxFlat = null
## 标点程序化图标
var _ping_icon_texture: Texture2D = null
## 表情程序化图标
var _emote_icon_texture: Texture2D = null
## 最近一次刷新的展示状态：当前轮盘类型（0 关闭/1 总轮盘/2 投掷物轮盘）
var _kind: int = KIND_NONE
## 最近一次刷新的展示状态：悬停槽位
var _hovered_slot: int = -1
## 最近一次刷新的展示状态：选中的总轮盘行为
var _selected_behavior: int = EggWheelFormat.BEHAVIOR_PING
## 最近一次刷新的展示状态：选中的投掷物道具 id
var _selected_item_id: int = 0

#==lifecycle==
## 就绪：缓存扇区节点、初始化样式与程序化图标、隐藏自身并连接金环重绘
## @override
func _ready() -> void:
	_ring_overlay = get_node_or_null("RingOverlay") as Control
	_total_sectors_root = get_node_or_null("TotalSectors") as Control
	_projectile_sectors_root = get_node_or_null("ProjectileSectors") as Control
	_center_dial = get_node_or_null("CenterDial") as PanelContainer
	_center_icon = get_node_or_null("CenterDial/CenterContent/CenterIcon") as TextureRect
	_center_label = get_node_or_null("CenterDial/CenterContent/CenterLabel") as Label
	_total_projectile_icon = get_node_or_null("TotalSectors/ProjectileSector/ProjectileContent/ProjectileIcon") as TextureRect
	_total_projectile_label = get_node_or_null("TotalSectors/ProjectileSector/ProjectileContent/ProjectileLabel") as Label
	_cache_static_sectors()
	_sector_idle_style = EggWheelFormat.build_sector_style(EggWheelFormat.SECTOR_IDLE_BG, EggWheelFormat.SECTOR_IDLE_BORDER, 1)
	_sector_active_style = EggWheelFormat.build_sector_style(EggWheelFormat.SECTOR_ACTIVE_BG, EggWheelFormat.WATCH_GOLD_COLOR, 2)
	_init_procedural_icons()
	visible = false
	if _ring_overlay != null:
		_ring_overlay.draw.connect(_on_ring_overlay_draw)

#==public api==
## 在指针附近打开轮盘：按视口钳位位置并显示
## @side_effect
func open_at(screen_pos: Vector2) -> void:
	var viewport: Viewport = get_viewport()
	var viewport_size: Vector2 = viewport.get_visible_rect().size if viewport != null else Vector2.ZERO
	position = EggWheelFormat.clamp_wheel_position(screen_pos, size, viewport_size)
	visible = true

## 隐藏轮盘（不清除展示状态，下一次刷新维持高亮）
## @side_effect
func close() -> void:
	visible = false

## 刷新轮盘展示：显隐扇区组、同步总轮盘投掷物槽、应用高亮与中心盘内容并请求金环重绘
## @side_effect
func refresh(wheel_kind: int, hovered_slot: int, selected_behavior: int, selected_item_id: int) -> void:
	_kind = wheel_kind
	_hovered_slot = hovered_slot
	_selected_behavior = selected_behavior
	_selected_item_id = selected_item_id
	_sync_total_projectile_slot_visuals()
	if _total_sectors_root != null:
		_total_sectors_root.visible = _kind != KIND_PROJECTILE
	if _projectile_sectors_root != null:
		_projectile_sectors_root.visible = _kind == KIND_PROJECTILE
	_apply_sector_highlights()
	_refresh_center_dial()
	if _ring_overlay != null:
		_ring_overlay.queue_redraw()

## 获取指定轮盘类型的槽位总数；未知类型返回 0
## @pure
func get_slot_count(wheel_kind: int) -> int:
	match wheel_kind:
		KIND_TOTAL:
			return _total_sectors.size()
		KIND_PROJECTILE:
			return _projectile_sectors.size()
		_:
			return 0

## 读取指定轮盘类型某槽位中心的屏幕坐标；越界返回 Vector2.ZERO
## @pure
func get_slot_center(wheel_kind: int, slot_index: int) -> Vector2:
	var sector: Control = _get_sector_node(wheel_kind, slot_index)
	if sector == null:
		return Vector2.ZERO
	return _compute_sector_screen_center(sector)

## 解析轮盘内环死区中心（屏幕坐标）
## @pure
func get_dead_zone_center() -> Vector2:
	return position + _resolve_local_wheel_center()

## 解析轮盘内环死区半径（读取静态中心盘尺寸）
## @pure
func get_dead_zone_radius() -> float:
	if _center_dial == null:
		return EggWheelFormat.DEFAULT_DEAD_ZONE_RADIUS
	return maxf(8.0, minf(_center_dial.size.x, _center_dial.size.y) * 0.5)

## 按指针相对内环中心的角度与扇区坐标匹配最近角扇区；指针方向无效时返回 fallback_slot
## @pure
func resolve_slot_by_angle(wheel_kind: int, screen_pos: Vector2, dead_zone_center: Vector2, fallback_slot: int) -> int:
	var pointer_dir: Vector2 = (screen_pos - dead_zone_center).normalized()
	if pointer_dir.length_squared() <= 0.0:
		return fallback_slot
	var slot_count: int = get_slot_count(wheel_kind)
	var best_slot: int = -1
	var best_dot: float = -2.0
	for slot_index: int in range(slot_count):
		var slot_dir: Vector2 = (get_slot_center(wheel_kind, slot_index) - dead_zone_center).normalized()
		var dot_val: float = pointer_dir.dot(slot_dir)
		if dot_val > best_dot:
			best_dot = dot_val
			best_slot = slot_index
	return best_slot

#==ring draw==
## 绘制怀表金环刻度与当前悬停扇区金弧高亮
## @signal_listener
func _on_ring_overlay_draw() -> void:
	if _ring_overlay == null or _kind == KIND_NONE:
		return
	var center: Vector2 = _resolve_local_wheel_center()
	var outer_radius: float = minf(_ring_overlay.size.x, _ring_overlay.size.y) * 0.5 - 6.0
	for tick_index: int in range(12):
		var angle: float = float(tick_index) * (TAU / 12.0) - PI * 0.5
		var inner_len: float = outer_radius - (10.0 if tick_index % 3 == 0 else 6.0)
		var from_pt: Vector2 = center + Vector2(cos(angle), sin(angle)) * inner_len
		var to_pt: Vector2 = center + Vector2(cos(angle), sin(angle)) * outer_radius
		_ring_overlay.draw_line(from_pt, to_pt, EggWheelFormat.WATCH_GOLD_SOFT_COLOR, 1.5, true)
	var slot_count: int = get_slot_count(_kind)
	if _hovered_slot < 0 or _hovered_slot >= slot_count:
		return
	var sector_center: Vector2 = get_slot_center(_kind, _hovered_slot) - position
	var dir: Vector2 = sector_center - center
	if dir.length_squared() <= 1.0:
		return
	var mid_angle: float = dir.angle()
	var half_span: float = (TAU / float(slot_count)) * 0.42
	_ring_overlay.draw_arc(center, outer_radius - 2.0, mid_angle - half_span, mid_angle + half_span, 32, EggWheelFormat.WATCH_GOLD_COLOR, 3.5, true)

#==internal==
## 缓存静态扇区节点引用
## @side_effect
func _cache_static_sectors() -> void:
	_total_sectors.clear()
	_projectile_sectors.clear()
	var total_paths: Array[String] = ["TotalSectors/PingSector", "TotalSectors/EmoteSector", "TotalSectors/ProjectileSector"]
	for node_path: String in total_paths:
		var node: PanelContainer = get_node_or_null(node_path) as PanelContainer
		if node != null:
			_total_sectors.append(node)
	var proj_paths: Array[String] = ["ProjectileSectors/EggSector", "ProjectileSectors/TomatoSector"]
	for proj_path: String in proj_paths:
		var proj_node: PanelContainer = get_node_or_null(proj_path) as PanelContainer
		if proj_node != null:
			_projectile_sectors.append(proj_node)

## 初始化标点与表情的程序化 SVG 图标纹理并装入总轮盘对应槽位
## @side_effect
func _init_procedural_icons() -> void:
	_ping_icon_texture = EggWheelFormat.build_svg_texture(EggWheelFormat.PING_SVG)
	_emote_icon_texture = EggWheelFormat.build_svg_texture(EggWheelFormat.EMOTE_SVG)
	var ping_icon_rect: TextureRect = get_node_or_null("TotalSectors/PingSector/PingContent/PingIcon") as TextureRect
	if ping_icon_rect != null and _ping_icon_texture != null:
		ping_icon_rect.texture = _ping_icon_texture
	var emote_icon_rect: TextureRect = get_node_or_null("TotalSectors/EmoteSector/EmoteContent/EmoteIcon") as TextureRect
	if emote_icon_rect != null and _emote_icon_texture != null:
		emote_icon_rect.texture = _emote_icon_texture

## 同步总轮盘投掷物扇区的当前道具图标与名称
## @side_effect
func _sync_total_projectile_slot_visuals() -> void:
	if _total_projectile_icon != null:
		_total_projectile_icon.texture = EggWheelFormat.load_item_texture(_selected_item_id)
	if _total_projectile_label != null:
		_total_projectile_label.text = EggWheelFormat.item_display_name(_selected_item_id)

## 按当前展示状态刷新扇区高亮（打开时取悬停槽位，关闭时取选中行为）
## @side_effect
func _apply_sector_highlights() -> void:
	var active_index: int = _hovered_slot if _kind != KIND_NONE else _selected_behavior
	if _kind == KIND_PROJECTILE:
		_apply_group_highlights(_projectile_sectors, active_index)
		return
	_apply_group_highlights(_total_sectors, active_index)

## 为一组扇区节点应用选中金边与未选中降调样式
## @side_effect
func _apply_group_highlights(sectors: Array[PanelContainer], active_index: int) -> void:
	for index: int in range(sectors.size()):
		var sector: PanelContainer = sectors[index]
		var is_active: bool = index == active_index
		sector.modulate = EggWheelFormat.SELECTED_SECTOR_MODULATE if is_active else EggWheelFormat.UNSELECTED_SECTOR_MODULATE
		var next_style: StyleBoxFlat = _sector_active_style if is_active else _sector_idle_style
		if next_style != null:
			sector.add_theme_stylebox_override(&"panel", next_style)

## 刷新中心盘显示的当前项图标与名称
## @side_effect
func _refresh_center_dial() -> void:
	if _center_label == null and _center_icon == null:
		return
	if _kind == KIND_PROJECTILE:
		var item_idx: int = _hovered_slot if (_hovered_slot >= 0 and _hovered_slot < _projectile_sectors.size()) else _selected_item_id
		_set_center_dial_content(EggWheelFormat.load_item_texture(item_idx), EggWheelFormat.item_display_name(item_idx))
		return
	var hovered_valid: bool = _kind != KIND_NONE and _hovered_slot >= 0 and _hovered_slot < _total_sectors.size()
	var behavior_idx: int = _hovered_slot if hovered_valid else _selected_behavior
	match behavior_idx:
		EggWheelFormat.BEHAVIOR_PING:
			_set_center_dial_content(_ping_icon_texture, "标点")
		EggWheelFormat.BEHAVIOR_EMOTE:
			_set_center_dial_content(_emote_icon_texture, "表情")
		_:
			_set_center_dial_content(EggWheelFormat.load_item_texture(_selected_item_id), EggWheelFormat.item_display_name(_selected_item_id))

## 更新中心盘图标与文本
## @side_effect
func _set_center_dial_content(icon_tex: Texture2D, title_text: String) -> void:
	if _center_icon != null:
		_center_icon.texture = icon_tex
	if _center_label != null:
		_center_label.text = title_text

## 获取静态扇区节点；越界返回 null
## @nullable_pure
func _get_sector_node(wheel_kind: int, slot_index: int) -> Control:
	if slot_index < 0:
		return null
	match wheel_kind:
		KIND_TOTAL:
			if slot_index >= _total_sectors.size():
				return null
			return _total_sectors[slot_index]
		KIND_PROJECTILE:
			if slot_index >= _projectile_sectors.size():
				return null
			return _projectile_sectors[slot_index]
		_:
			return null

## 计算静态扇区节点的屏幕中心坐标
## @pure
func _compute_sector_screen_center(sector: Control) -> Vector2:
	var accum: Vector2 = sector.size * 0.5
	var cursor: Node = sector
	while cursor != null and cursor != self:
		var ctrl: Control = cursor as Control
		if ctrl != null:
			accum += ctrl.position
		cursor = cursor.get_parent()
	accum += position
	return accum

## 解析轮盘内环中心（轮盘本地坐标）
## @pure
func _resolve_local_wheel_center() -> Vector2:
	if _center_dial != null:
		return _center_dial.position + _center_dial.size * 0.5
	return size * 0.5
