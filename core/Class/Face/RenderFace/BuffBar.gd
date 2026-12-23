## 通用 Buff 显示条：底部锚定、可折叠/向上展开的固定槽位网格；显示徽章底板、缩略图、层数角标、悬停详情与差量动效。
extends Control
class_name BuffBar

#==consts==
## 单个缩略图槽位边长
@export var icon_size: float = 16.0
## 槽位间距
@export var icon_gap: float = 2.0
## 每行槽位数
@export var columns: int = 4
## 展开状态最多行数（折叠恒 1 行）
@export var max_rows: int = 2
## 槽位角标字号
@export var count_font_size: int = 8

## 槽位默认深黑底色
const SLOT_BG_COLOR: Color = Color(0.06, 0.04, 0.06, 0.90)
## 槽位默认细边框强调色
const DEFAULT_BORDER_COLOR: Color = Color("#6E82A0")
## 按 Buff 键映射的危险态细边框色
const BUFF_BORDER_COLORS: Dictionary[StringName, Color] = {
	&"burn": Color("#E84A18"),
	&"ignite": Color("#FFB82E"),
}
## 槽位圆角半径
const SLOT_CORNER_RADIUS: int = 3
## 槽位边框宽度
const SLOT_BORDER_WIDTH: int = 1
## 槽位暗阴影颜色
const SLOT_SHADOW_COLOR: Color = Color(0.0, 0.0, 0.0, 0.65)
## 槽位暗阴影尺寸
const SLOT_SHADOW_SIZE: int = 2
## 溢出槽位深蓝黑底色
const OVERFLOW_BG_COLOR: Color = Color(0.08, 0.11, 0.17, 0.94)
## 溢出槽位冷青灰边框色
const OVERFLOW_BORDER_COLOR: Color = Color(0.68, 0.78, 0.94, 0.88)
## 溢出槽位键（用于差量快照）
const OVERFLOW_KEY: StringName = &"__overflow__"

## 待机呼吸亮度下限
const IDLE_BRIGHTNESS_MIN: float = 0.90
## 待机呼吸亮度上限
const IDLE_BRIGHTNESS_MAX: float = 1.12
## 待机呼吸角速度
const IDLE_PULSE_SPEED: float = 4.8
## 待机呼吸槽位相位步长
const ICON_PHASE_STEP: float = 1.13
## 点燃高频微闪角速度
const IGNITE_FLICKER_SPEED: float = 19.3
## 点燃高频微闪幅度
const IGNITE_FLICKER_AMPLITUDE: float = 0.04

## 展开动画时长（秒）
const EXPAND_DURATION: float = 0.18
## 展开按列错峰（秒）
const EXPAND_COLUMN_STAGGER: float = 0.025
## 展开起始 Y 偏移
const EXPAND_START_OFFSET_Y: float = 8.0
## 展开起始缩放
const EXPAND_START_SCALE: Vector2 = Vector2(0.78, 0.78)

## 折叠动画时长（秒）
const COLLAPSE_DURATION: float = 0.12
## 折叠下沉 Y 偏移
const COLLAPSE_OFFSET_Y: float = 6.0
## 折叠目标缩放
const COLLAPSE_END_SCALE: Vector2 = Vector2(0.75, 0.75)

## 新增入场缩小渐显时长（秒）
const ENTER_DURATION: float = 0.24
## 新增入场同帧错峰步长（秒）
const ENTER_STAGGER_STEP: float = 0.03
## 新增入场错峰上限（秒）
const ENTER_STAGGER_MAX: float = 0.12
## 新增入场起始缩放（大于 1 缩小式落位）
const ENTER_START_SCALE: Vector2 = Vector2(1.52, 1.52)
## 新增入场起始暖亮透明色
const ENTER_START_MODULATE: Color = Color(1.35, 1.18, 0.92, 0.0)

## 层数增加抬升段时长（秒）
const STACK_UP_PHASE1_DURATION: float = 0.08
## 层数增加回落段时长（秒）
const STACK_UP_PHASE2_DURATION: float = 0.10
## 层数增加槽位弹跳峰值缩放
const STACK_UP_SLOT_PEAK_SCALE: Vector2 = Vector2(1.18, 1.18)
## 层数增加槽位暖闪色
const STACK_UP_FLASH_MODULATE: Color = Color(1.35, 1.15, 0.88, 1.0)
## 层数增加角标弹跳峰值缩放
const STACK_UP_COUNT_PEAK_SCALE: Vector2 = Vector2(1.45, 1.45)

## 层数减少角标回弹时长（秒）
const STACK_DOWN_DURATION: float = 0.12
## 层数减少角标起始缩放
const STACK_DOWN_START_SCALE: Vector2 = Vector2(0.82, 0.82)

## 移除退场时长（秒）
const EXIT_DURATION: float = 0.12
## 移除退场目标缩放
const EXIT_END_SCALE: Vector2 = Vector2(0.65, 0.65)
## 移除退场上飘 Y 偏移
const EXIT_OFFSET_Y: float = -4.0

## 补位滑行时长（秒）
const SLIDE_DURATION: float = 0.15

## 溢出脉冲放大段时长（秒）
const OVERFLOW_PULSE_UP_DURATION: float = 0.09
## 溢出脉冲回落段时长（秒）
const OVERFLOW_PULSE_DOWN_DURATION: float = 0.07
## 溢出脉冲起始缩放
const OVERFLOW_START_SCALE: Vector2 = Vector2(0.85, 0.85)
## 溢出脉冲峰值缩放
const OVERFLOW_PEAK_SCALE: Vector2 = Vector2(1.12, 1.12)

## 悬停进入时长（秒）
const HOVER_ENTER_DURATION: float = 0.09
## 悬停离开时长（秒）
const HOVER_EXIT_DURATION: float = 0.10
## 悬停目标缩放
const HOVER_SCALE: Vector2 = Vector2(1.16, 1.16)
## 悬停层级
const HOVER_Z_INDEX: int = 2
## 悬停边框提亮比例
const HOVER_BORDER_BRIGHTEN: float = 0.40

#==vars==
## 当前是否展开（false 时仅显示底部一行）
var expanded: bool = true
## 当前绑定的宿主渲染项
var _item: RenderItem = null
## 缩略图贴图缓存
var _texture_cache: Dictionary[StringName, Texture2D] = {}
## 当前槽位节点列表（只增不删、不重建）
var _slots: Array[Control] = []
## 每个槽位独立的底板样式
var _slot_styles: Array[StyleBoxFlat] = []
## 每个槽位当前基础边框色
var _slot_base_borders: Array[Color] = []
## 每个槽位当前 Buff 键（溢出槽为 OVERFLOW_KEY）
var _slot_buff_keys: Array[StringName] = []
## 每个槽位是否为溢出槽
var _slot_is_overflow: Array[bool] = []
## 上次应用的 Buff 快照（buff 键 + 层数 + 兜底短字）
var _last_packs: Array[Dictionary] = []
## 上次可见槽位的键列表
var _last_slot_keys: Array[StringName] = []
## 上次可见槽位数
var _last_slots_count: int = 0
## 上次溢出数量
var _last_overflow_count: int = 0
## 上次展开状态
var _last_expanded: bool = true
## 上次容器高度
var _last_height: float = 0.0
## 展开/折叠布局补间槽位
var _layout_tween: Tween = null
## 槽位事件补间表（按槽位索引）
var _slot_tweens: Dictionary[int, Tween] = {}
## 槽位悬停补间表（按槽位索引）
var _hover_tweens: Dictionary[int, Tween] = {}
## 当前处于悬停态的槽位索引表
var _hovered_slots: Dictionary[int, bool] = {}
## 当前正在退场的槽位索引表
var _exiting_slots: Dictionary[int, bool] = {}
## 底边锚点（节点局部坐标 y，向上生长时保持底边不动）
var _bottom_y: float = 0.0
## 是否已捕获底边锚点
var _anchor_ready: bool = false
## 动画相位
var _time: float = 0.0
## 当前可见的可动画图标槽位数
var _animated_slot_count: int = 0

#==lifecycle==
## 就绪：自身鼠标透传、捕获底边锚点并瞬时刷新
## @override
func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_PASS
	if not _anchor_ready:
		_capture_bottom_anchor()
	_refresh_internal(false, false)

## 通知：处理可见性切换与退出树时的补间/动画清理
## @override
func _notification(what: int) -> void:
	if what == NOTIFICATION_VISIBILITY_CHANGED:
		_on_visibility_changed()
		return
	if what == NOTIFICATION_EXIT_TREE:
		set_process(false)
		_kill_all_tweens()
		_clear_hover_states()

## 逐帧驱动边框与图标亮度微动效；不改 slot.scale
## @override
func _process(delta: float) -> void:
	_time += delta
	var limit: int = mini(_animated_slot_count, _slots.size())
	var mid: float = (IDLE_BRIGHTNESS_MIN + IDLE_BRIGHTNESS_MAX) * 0.5
	var amp: float = (IDLE_BRIGHTNESS_MAX - IDLE_BRIGHTNESS_MIN) * 0.5
	for i: int in range(limit):
		var slot: Control = _slots[i]
		if not slot.visible or _exiting_slots.has(i) or _slot_is_overflow[i]:
			continue
		var phase: float = _time * IDLE_PULSE_SPEED + float(i) * ICON_PHASE_STEP
		var wave: float = sin(phase)
		var brightness: float = mid + amp * wave
		if _slot_buff_keys[i] == &"ignite":
			brightness += IGNITE_FLICKER_AMPLITUDE * sin(_time * IGNITE_FLICKER_SPEED + float(i) * ICON_PHASE_STEP)
		brightness = clampf(brightness, IDLE_BRIGHTNESS_MIN, IDLE_BRIGHTNESS_MAX)
		var icon: TextureRect = slot.get_node(^"Icon") as TextureRect
		if icon.visible:
			icon.self_modulate = Color(brightness, brightness, brightness, 1.0)
		var base_border: Color = _slot_base_borders[i]
		if _hovered_slots.has(i):
			base_border = base_border.lerp(Color.WHITE, HOVER_BORDER_BRIGHTEN)
		var border_alpha: float = clampf(0.84 + 0.16 * (0.5 + 0.5 * wave), 0.78, 1.0)
		_slot_styles[i].border_color = Color(
			clampf(base_border.r * brightness, 0.0, 1.2),
			clampf(base_border.g * brightness, 0.0, 1.2),
			clampf(base_border.b * brightness, 0.0, 1.2),
			border_alpha
		)

#==public_api==
## 绑定宿主渲染项：切换宿主时瞬时态刷新并清理旧补间
## @side_effect
func bind_item(render_item: RenderItem) -> void:
	if _item == render_item:
		refresh()
		return
	if _item and _item.buff_data_changed.is_connected(_on_buff_data_changed):
		_item.buff_data_changed.disconnect(_on_buff_data_changed)
	_item = render_item
	if _item and not _item.buff_data_changed.is_connected(_on_buff_data_changed):
		_item.buff_data_changed.connect(_on_buff_data_changed)
	_kill_all_tweens()
	_clear_hover_states()
	_reset_snapshot()
	_refresh_internal(false, false)

## 设置展开状态；同值直接返回不打断现有布局补间
## @side_effect
func set_expanded(value: bool, animated: bool = true) -> void:
	if expanded == value:
		return
	expanded = value
	_refresh_internal(animated, true)

## 解绑宿主并瞬时清空全部槽位与补间
## @side_effect
func clear() -> void:
	if _item and _item.buff_data_changed.is_connected(_on_buff_data_changed):
		_item.buff_data_changed.disconnect(_on_buff_data_changed)
	_item = null
	_kill_all_tweens()
	_clear_hover_states()
	_reset_snapshot()
	_refresh_internal(false, false)

## 按宿主当前 Buff 数据刷新槽位显示（执行差量动效）
## @side_effect
func refresh() -> void:
	_refresh_internal(true, false)

## 宿主 Buff 数据变化回调：只刷新本显示条
## @signal_listener
func _on_buff_data_changed(_item_changed: RenderItem) -> void:
	refresh()

#==tween_assembly==
## 展开槽位装配：第 2 行从下方透明缩小状态按列错峰弹入
## @atomic
static func do_expand_slot(
	tween: Tween,
	slot: Control,
	target_pos: Vector2,
	delay: float
) -> void:
	slot.position = target_pos + Vector2(0.0, EXPAND_START_OFFSET_Y)
	slot.scale = EXPAND_START_SCALE
	slot.modulate = Color(1.0, 1.0, 1.0, 0.0)
	var p: PropertyTweener = tween.parallel().tween_property(slot, ^"position", target_pos, EXPAND_DURATION)
	p.set_delay(delay).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	var s: PropertyTweener = tween.parallel().tween_property(slot, ^"scale", Vector2.ONE, EXPAND_DURATION)
	s.set_delay(delay).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	var a: PropertyTweener = tween.parallel().tween_property(slot, ^"modulate:a", 1.0, EXPAND_DURATION)
	a.set_delay(delay).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)

## 折叠槽位装配：第 2 行下沉缩小淡出
## @atomic
static func do_collapse_slot(tween: Tween, slot: Control, start_pos: Vector2) -> void:
	var target_pos: Vector2 = start_pos + Vector2(0.0, COLLAPSE_OFFSET_Y)
	tween.parallel().tween_property(slot, ^"position", target_pos, COLLAPSE_DURATION).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tween.parallel().tween_property(slot, ^"scale", COLLAPSE_END_SCALE, COLLAPSE_DURATION).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tween.parallel().tween_property(slot, ^"modulate:a", 0.0, COLLAPSE_DURATION).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)

## 新增入场装配：暖亮放大透明状态按 EASE_OUT 缩小渐显落位至 1.0
## @atomic
static func do_slot_enter(
	tween: Tween,
	slot: Control,
	target_pos: Vector2,
	delay: float
) -> void:
	slot.position = target_pos
	slot.scale = ENTER_START_SCALE
	slot.modulate = ENTER_START_MODULATE
	if delay > 0.0:
		tween.tween_interval(delay)
	tween.tween_property(slot, ^"scale", Vector2.ONE, ENTER_DURATION).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.parallel().tween_property(slot, ^"modulate", Color.WHITE, ENTER_DURATION).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)

## 层数增加装配：槽位弹跳+暖闪与角标缩放同步
## @atomic
static func do_stack_increase(tween: Tween, slot: Control, count_label: Label) -> void:
	tween.tween_property(slot, ^"scale", STACK_UP_SLOT_PEAK_SCALE, STACK_UP_PHASE1_DURATION).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.parallel().tween_property(slot, ^"modulate", STACK_UP_FLASH_MODULATE, STACK_UP_PHASE1_DURATION).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.parallel().tween_property(count_label, ^"scale", STACK_UP_COUNT_PEAK_SCALE, STACK_UP_PHASE1_DURATION).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.tween_property(slot, ^"scale", Vector2.ONE, STACK_UP_PHASE2_DURATION).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.parallel().tween_property(slot, ^"modulate", Color.WHITE, STACK_UP_PHASE2_DURATION).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.parallel().tween_property(count_label, ^"scale", Vector2.ONE, STACK_UP_PHASE2_DURATION).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)

## 层数减少装配：仅角标从 0.82 回弹至 1.0
## @atomic
static func do_stack_decrease(tween: Tween, count_label: Label) -> void:
	count_label.scale = STACK_DOWN_START_SCALE
	tween.tween_property(count_label, ^"scale", Vector2.ONE, STACK_DOWN_DURATION).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)

## 移除退场装配：缩小上飘淡出
## @atomic
static func do_slot_exit(tween: Tween, slot: Control, start_pos: Vector2) -> void:
	slot.position = start_pos
	var target_pos: Vector2 = start_pos + Vector2(0.0, EXIT_OFFSET_Y)
	tween.parallel().tween_property(slot, ^"position", target_pos, EXIT_DURATION).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tween.parallel().tween_property(slot, ^"scale", EXIT_END_SCALE, EXIT_DURATION).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tween.parallel().tween_property(slot, ^"modulate:a", 0.0, EXIT_DURATION).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)

## 补位滑行装配：从旧格位置滑向新格位置
## @atomic
static func do_slot_slide(tween: Tween, slot: Control, from_pos: Vector2, to_pos: Vector2) -> void:
	slot.position = from_pos
	tween.tween_property(slot, ^"position", to_pos, SLIDE_DURATION).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)

## 溢出脉冲装配：缩放脉冲并短亮边框
## @atomic
static func do_overflow_pulse(tween: Tween, slot: Control, stylebox: StyleBoxFlat, base_border: Color) -> void:
	var flash_border: Color = base_border.lerp(Color.WHITE, 0.65)
	slot.scale = OVERFLOW_START_SCALE
	stylebox.border_color = flash_border
	tween.tween_property(slot, ^"scale", OVERFLOW_PEAK_SCALE, OVERFLOW_PULSE_UP_DURATION).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.tween_property(slot, ^"scale", Vector2.ONE, OVERFLOW_PULSE_DOWN_DURATION).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.parallel().tween_property(stylebox, ^"border_color", base_border, OVERFLOW_PULSE_DOWN_DURATION).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)

## 悬停缩放装配：仅改缩放，绝不修改 position
## @atomic
static func do_hover_scale(tween: Tween, slot: Control, target_scale: Vector2, duration: float) -> void:
	tween.tween_property(slot, ^"scale", target_scale, duration).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)

#==refresh==
## 内部刷新：按当前宿主 Buff 列表更新槽位与差量动画
## @internal
func _refresh_internal(animated: bool, layout_changed: bool) -> void:
	if not _anchor_ready:
		_capture_bottom_anchor()
	var can_animate: bool = animated and is_inside_tree() and _is_effectively_visible()
	var packs: Array[BuffPack] = []
	if _item:
		packs = _item.buffs
	var total: int = packs.size()
	var cols: int = maxi(columns, 1)
	var capacity: int = cols * maxi(max_rows if expanded else 1, 1)
	var slots_count: int = 0
	var icon_count: int = 0
	var has_overflow: bool = false
	var overflow_count: int = 0
	if total > 0:
		has_overflow = total > capacity
		if has_overflow:
			slots_count = capacity
			icon_count = maxi(capacity - 1, 0)
			overflow_count = total - icon_count
		if not has_overflow:
			slots_count = total
			icon_count = total

	var prev_packs: Array[Dictionary] = _last_packs.duplicate(true)
	var prev_slot_keys: Array[StringName] = _last_slot_keys.duplicate()
	var prev_slots_count: int = _last_slots_count
	var prev_overflow_count: int = _last_overflow_count
	var prev_expanded: bool = _last_expanded
	var prev_height: float = _last_height

	if not can_animate:
		_kill_all_tweens()
		_clear_hover_states()
		_ensure_slot_count(slots_count)
		_update_size(slots_count)
		_exiting_slots.clear()
		for i: int in range(_slots.size()):
			var slot: Control = _slots[i]
			_reset_slot_transform(slot)
			if i >= slots_count:
				slot.visible = false
				continue
			slot.visible = true
			_place_slot(slot, i)
			if has_overflow and i == slots_count - 1:
				_apply_overflow_slot(i, slot, packs, overflow_count)
				continue
			_apply_buff_slot(i, slot, packs[i])
		_commit_snapshot(packs, slots_count, icon_count, has_overflow, overflow_count)
		_sync_idle_process(icon_count)
		return

	# 动画路径：记录旧键位置映射（换算到新容器坐标系下保证屏幕底边稳定）
	var prev_stack_by_key: Dictionary[StringName, int] = {}
	var prev_pack_by_key: Dictionary[StringName, Dictionary] = {}
	for entry: Dictionary in prev_packs:
		var k: StringName = entry[&"buff"]
		prev_stack_by_key[k] = int(entry[&"stack"])
		prev_pack_by_key[k] = entry

	var prev_rows: int = int(ceil(float(prev_slots_count) / float(cols))) if prev_slots_count > 0 else 0
	var new_rows: int = int(ceil(float(slots_count) / float(cols))) if slots_count > 0 else 0
	var new_height: float = _compute_height_for_rows(new_rows)
	var is_collapsing: bool = layout_changed and prev_expanded and not expanded and prev_rows > new_rows
	var is_expanding: bool = layout_changed and not prev_expanded and expanded and new_rows > prev_rows

	_ensure_slot_count(maxi(slots_count, prev_slots_count if is_collapsing else slots_count))
	_kill_slot_tweens()
	_exiting_slots.clear()

	# 计算容器在动画期间的尺寸（折叠时暂留旧高度让第 2 行平滑下沉）
	var active_height: float = prev_height if is_collapsing else new_height
	if is_collapsing:
		var width_now: float = _compute_width()
		size = Vector2(width_now, active_height)
		position.y = _bottom_y - active_height
	if not is_collapsing:
		_update_size(slots_count)
		active_height = size.y

	var prev_pos_y: float = _bottom_y - prev_height
	var active_pos_y: float = _bottom_y - active_height
	var prev_to_active_dy: float = prev_pos_y - active_pos_y

	var prev_key_pos: Dictionary[StringName, Vector2] = {}
	for old_i: int in range(prev_slot_keys.size()):
		var old_k: StringName = prev_slot_keys[old_i]
		if old_k == &"" or old_k == OVERFLOW_KEY:
			continue
		prev_key_pos[old_k] = _calc_slot_pos_in_height(old_i, prev_height) + Vector2(0.0, prev_to_active_dy)

	# 预先收集新键集合以找出被移除的旧槽位
	var new_visible_keys: Dictionary[StringName, bool] = {}
	for i: int in range(icon_count):
		new_visible_keys[packs[i].buff] = true
	var removed_entries: Array[Dictionary] = []
	if not is_collapsing:
		for old_i: int in range(prev_slot_keys.size()):
			var old_k: StringName = prev_slot_keys[old_i]
			if old_k == &"" or old_k == OVERFLOW_KEY:
				continue
			if not new_visible_keys.has(old_k) and prev_pack_by_key.has(old_k):
				removed_entries.append({
					&"entry": prev_pack_by_key[old_k],
					&"old_pos": prev_key_pos[old_k],
				})

	var enter_order: int = 0
	var layout_tween: Tween = null
	if is_expanding or is_collapsing:
		layout_tween = create_tween()

	for i: int in range(slots_count):
		var slot: Control = _slots[i]
		var target_pos: Vector2 = _calc_slot_pos_in_height(i, active_height)
		_reset_slot_transform(slot)
		slot.visible = true
		slot.position = target_pos
		var row_from_bottom: int = i / cols
		var col: int = i % cols
		if has_overflow and i == slots_count - 1:
			_apply_overflow_slot(i, slot, packs, overflow_count)
			var overflow_changed: bool = (prev_overflow_count <= 0) or (overflow_count != prev_overflow_count)
			if overflow_changed:
				var ot: Tween = create_tween()
				do_overflow_pulse(ot, slot, _slot_styles[i], OVERFLOW_BORDER_COLOR)
				_slot_tweens[i] = ot
			continue
		var pack: BuffPack = packs[i]
		_apply_buff_slot(i, slot, pack)
		var key: StringName = pack.buff
		var was_visible: bool = prev_key_pos.has(key)
		if is_expanding and row_from_bottom >= 1 and layout_tween:
			do_expand_slot(layout_tween, slot, target_pos, float(col) * EXPAND_COLUMN_STAGGER)
			continue
		if not was_visible:
			var delay: float = minf(float(enter_order) * ENTER_STAGGER_STEP, ENTER_STAGGER_MAX)
			enter_order += 1
			var et: Tween = create_tween()
			do_slot_enter(et, slot, target_pos, delay)
			_slot_tweens[i] = et
			continue
		var old_pos: Vector2 = prev_key_pos[key]
		if old_pos.distance_to(target_pos) > 0.5:
			var st: Tween = create_tween()
			do_slot_slide(st, slot, old_pos, target_pos)
			_slot_tweens[i] = st
			continue
		var old_stack: int = prev_stack_by_key.get(key, pack.stack_count)
		if pack.stack_count > old_stack:
			var count_label: Label = slot.get_node(^"Count") as Label
			var upt: Tween = create_tween()
			do_stack_increase(upt, slot, count_label)
			_slot_tweens[i] = upt
			continue
		if pack.stack_count < old_stack:
			var count_label_down: Label = slot.get_node(^"Count") as Label
			var dnt: Tween = create_tween()
			do_stack_decrease(dnt, count_label_down)
			_slot_tweens[i] = dnt

	# 折叠退场：第 2 行平滑下沉淡出后隐藏并收紧尺寸
	if is_collapsing and layout_tween:
		var collapse_indices: Array[int] = []
		for i: int in range(slots_count, _slots.size()):
			var slot_c: Control = _slots[i]
			if i >= prev_slots_count:
				_reset_slot_transform(slot_c)
				slot_c.visible = false
				continue
			_reset_slot_hover(i)
			_exiting_slots[i] = true
			collapse_indices.append(i)
			var start_pos: Vector2 = _calc_slot_pos_in_height(i, active_height)
			slot_c.visible = true
			slot_c.position = start_pos
			slot_c.scale = Vector2.ONE
			slot_c.modulate = Color.WHITE
			do_collapse_slot(layout_tween, slot_c, start_pos)
		layout_tween.chain().tween_callback(func() -> void:
			_finish_collapse(slots_count, collapse_indices)
		)
		_layout_tween = UIAnimationUtils.replace_tween(_layout_tween, layout_tween)

	if is_expanding and layout_tween:
		for i: int in range(slots_count, _slots.size()):
			_reset_slot_transform(_slots[i])
			_slots[i].visible = false
		_layout_tween = UIAnimationUtils.replace_tween(_layout_tween, layout_tween)

	if not is_expanding and not is_collapsing:
		_layout_tween = UIAnimationUtils.clear_tween(_layout_tween)
		var exit_cursor: int = 0
		for i: int in range(slots_count, _slots.size()):
			var spare: Control = _slots[i]
			_reset_slot_hover(i)
			if exit_cursor < removed_entries.size():
				var info: Dictionary = removed_entries[exit_cursor]
				exit_cursor += 1
				_apply_exit_snapshot(i, spare, info[&"entry"])
				_reset_slot_transform(spare)
				spare.visible = true
				_exiting_slots[i] = true
				var xt: Tween = create_tween()
				do_slot_exit(xt, spare, info[&"old_pos"])
				var exit_index: int = i
				xt.tween_callback(func() -> void:
					_finish_slot_exit(exit_index)
				)
				_slot_tweens[i] = xt
				continue
			_reset_slot_transform(spare)
			spare.visible = false

	_commit_snapshot(packs, slots_count, icon_count, has_overflow, overflow_count)
	_sync_idle_process(icon_count)

## 完成折叠收尾：隐藏第 2 行槽位、复位变换并收紧容器高度
## @internal
func _finish_collapse(slots_count: int, collapse_indices: Array[int]) -> void:
	for idx: int in collapse_indices:
		_exiting_slots.erase(idx)
		if idx < _slots.size():
			_reset_slot_transform(_slots[idx])
			_slots[idx].visible = false
	_update_size(slots_count)
	for i: int in range(mini(slots_count, _slots.size())):
		_place_slot(_slots[i], i)
	_layout_tween = null

## 完成单个槽位退场：移除退场标记、复位并隐藏
## @internal
func _finish_slot_exit(slot_index: int) -> void:
	_exiting_slots.erase(slot_index)
	_slot_tweens.erase(slot_index)
	if slot_index >= 0 and slot_index < _slots.size():
		_reset_slot_transform(_slots[slot_index])
		_slots[slot_index].visible = false

## 写入差量快照
## @internal
func _commit_snapshot(
	packs: Array[BuffPack],
	slots_count: int,
	icon_count: int,
	has_overflow: bool,
	overflow_count: int
) -> void:
	_last_packs.clear()
	for pack: BuffPack in packs:
		_last_packs.append({
			&"buff": pack.buff,
			&"stack": pack.stack_count,
			&"label": _get_short_label(pack),
		})
	_last_slot_keys.clear()
	for i: int in range(slots_count):
		if has_overflow and i == slots_count - 1:
			_last_slot_keys.append(OVERFLOW_KEY)
			continue
		_last_slot_keys.append(packs[i].buff)
	_last_slots_count = slots_count
	_last_overflow_count = overflow_count if has_overflow else 0
	_last_expanded = expanded
	_last_height = _compute_height_for_rows(int(ceil(float(slots_count) / float(maxi(columns, 1)))) if slots_count > 0 else 0)
	_animated_slot_count = icon_count

## 清空差量快照
## @internal
func _reset_snapshot() -> void:
	_last_packs.clear()
	_last_slot_keys.clear()
	_last_slots_count = 0
	_last_overflow_count = 0
	_last_expanded = expanded
	_last_height = size.y

## 同步待机呼吸 _process 状态
## @internal
func _sync_idle_process(icon_count: int) -> void:
	var should_animate: bool = _is_effectively_visible() and is_inside_tree() and icon_count > 0
	set_process(should_animate)
	if not should_animate:
		_reset_idle_visuals()

## 可见性变化响应：隐藏时停动画并清理悬停与补间，恢复可见且有图标时重启
## @internal
func _on_visibility_changed() -> void:
	if not _is_effectively_visible():
		set_process(false)
		_kill_all_tweens()
		_clear_hover_states()
		_exiting_slots.clear()
		_snap_resting_layout()
		return
	if is_inside_tree() and _animated_slot_count > 0:
		set_process(true)

## 将进行中的展开/折叠等瞬态收回到稳态布局
## @internal
func _snap_resting_layout() -> void:
	var cols: int = maxi(columns, 1)
	var total: int = _last_packs.size()
	var capacity: int = cols * maxi(max_rows if expanded else 1, 1)
	var slots_count: int = mini(total, capacity) if total > 0 else 0
	_update_size(slots_count)
	for i: int in range(_slots.size()):
		var slot: Control = _slots[i]
		_reset_slot_transform(slot)
		if i >= slots_count:
			slot.visible = false
			continue
		slot.visible = true
		_place_slot(slot, i)
	_reset_idle_visuals()

## 判定节点当前是否实际可见（在树内时包含祖先可见性）
## @pure
func _is_effectively_visible() -> bool:
	if is_inside_tree():
		return is_visible_in_tree()
	return visible

#==slot_pool==
## 捕获节点初始底边作为向上生长锚点
## @internal
func _capture_bottom_anchor() -> void:
	_bottom_y = position.y + size.y
	_last_height = size.y
	_anchor_ready = true

## 保证槽位节点数量足够（只增不删、不重建）
## @internal
func _ensure_slot_count(slots_count: int) -> void:
	while _slots.size() < slots_count:
		_make_slot()

## 创建单个槽位（Panel 底板、内缩线性过滤图标、角标与兜底字符）
## @factory
func _make_slot() -> Control:
	var slot_index: int = _slots.size()
	var slot: Control = Control.new()
	slot.custom_minimum_size = Vector2(icon_size, icon_size)
	slot.size = Vector2(icon_size, icon_size)
	slot.pivot_offset = Vector2(icon_size, icon_size) * 0.5
	slot.mouse_filter = Control.MOUSE_FILTER_PASS
	slot.clip_contents = false

	var bg: Panel = Panel.new()
	bg.name = "Bg"
	bg.position = Vector2.ZERO
	bg.size = Vector2(icon_size, icon_size)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style: StyleBoxFlat = _make_slot_style(SLOT_BG_COLOR, DEFAULT_BORDER_COLOR)
	bg.add_theme_stylebox_override(&"panel", style)
	slot.add_child(bg)

	var icon: TextureRect = TextureRect.new()
	icon.name = "Icon"
	var inner_size: float = maxf(icon_size - 2.0, 1.0)
	icon.position = Vector2(1.0, 1.0)
	icon.size = Vector2(inner_size, inner_size)
	icon.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	slot.add_child(icon)

	var fallback_label: Label = Label.new()
	fallback_label.name = "Fallback"
	fallback_label.position = Vector2.ZERO
	fallback_label.size = Vector2(icon_size, icon_size)
	fallback_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	fallback_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	fallback_label.add_theme_font_size_override(&"font_size", count_font_size)
	fallback_label.add_theme_color_override(&"font_color", Color(1.0, 0.96, 0.86, 1.0))
	fallback_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	slot.add_child(fallback_label)

	var count_label: Label = Label.new()
	count_label.name = "Count"
	count_label.position = Vector2(0.0, icon_size * 0.25)
	count_label.size = Vector2(icon_size + 2.0, icon_size * 0.75 + 2.0)
	count_label.pivot_offset = count_label.size * 0.75
	count_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	count_label.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	count_label.add_theme_font_size_override(&"font_size", count_font_size)
	count_label.add_theme_color_override(&"font_color", Color(1.0, 1.0, 1.0, 1.0))
	count_label.add_theme_color_override(&"font_outline_color", Color(0.0, 0.0, 0.0, 0.95))
	count_label.add_theme_constant_override(&"outline_size", 2)
	count_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	slot.add_child(count_label)

	slot.mouse_entered.connect(func() -> void: _on_slot_mouse_entered(slot_index))
	slot.mouse_exited.connect(func() -> void: _on_slot_mouse_exited(slot_index))

	add_child(slot)
	_slots.append(slot)
	_slot_styles.append(style)
	_slot_base_borders.append(DEFAULT_BORDER_COLOR)
	_slot_buff_keys.append(&"")
	_slot_is_overflow.append(false)
	return slot

## 创建独立的槽位 StyleBoxFlat
## @factory
func _make_slot_style(bg_color: Color, border_color: Color) -> StyleBoxFlat:
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = bg_color
	style.border_color = border_color
	style.set_border_width_all(SLOT_BORDER_WIDTH)
	style.set_corner_radius_all(SLOT_CORNER_RADIUS)
	style.shadow_color = SLOT_SHADOW_COLOR
	style.shadow_size = SLOT_SHADOW_SIZE
	return style

## 按底行起始、向上生长的网格放置槽位
## @internal
func _place_slot(slot: Control, index: int) -> void:
	slot.size = Vector2(icon_size, icon_size)
	slot.position = _calc_slot_pos_in_height(index, size.y)

## 计算槽位在指定容器高度下的局部坐标
## @pure
func _calc_slot_pos_in_height(index: int, container_height: float) -> Vector2:
	var cols: int = maxi(columns, 1)
	var col: int = index % cols
	var row_from_bottom: int = index / cols
	return Vector2(
		col * (icon_size + icon_gap),
		container_height - icon_size - row_from_bottom * (icon_size + icon_gap)
	)

## 按行数计算容器高度
## @pure
func _compute_height_for_rows(rows: int) -> float:
	if rows <= 0:
		return 0.0
	return rows * icon_size + maxi(rows - 1, 0) * icon_gap

## 计算容器固定列宽
## @pure
func _compute_width() -> float:
	var cols: int = maxi(columns, 1)
	return cols * icon_size + maxi(cols - 1, 0) * icon_gap

## 按槽位数更新尺寸并保持底边不动
## @internal
func _update_size(slots_count: int) -> void:
	if slots_count <= 0:
		size = Vector2.ZERO
		position.y = _bottom_y
		return
	var cols: int = maxi(columns, 1)
	var rows: int = int(ceil(float(slots_count) / float(cols)))
	var new_height: float = _compute_height_for_rows(rows)
	size = Vector2(_compute_width(), new_height)
	position.y = _bottom_y - new_height

## 写入单个 Buff 槽位的底板、图标、层数与悬停文本
## @internal
func _apply_buff_slot(index: int, slot: Control, pack: BuffPack) -> void:
	var style: StyleBoxFlat = _slot_styles[index]
	var icon: TextureRect = slot.get_node(^"Icon") as TextureRect
	var fallback: Label = slot.get_node(^"Fallback") as Label
	var count_label: Label = slot.get_node(^"Count") as Label
	var border_color: Color = _get_border_color(pack.buff)
	style.bg_color = SLOT_BG_COLOR
	style.border_color = border_color.lerp(Color.WHITE, HOVER_BORDER_BRIGHTEN) if _hovered_slots.has(index) else border_color
	_slot_base_borders[index] = border_color
	_slot_buff_keys[index] = pack.buff
	_slot_is_overflow[index] = false
	var texture: Texture2D = _get_icon_texture(pack.buff)
	if texture:
		icon.texture = texture
		icon.visible = true
		icon.self_modulate = Color.WHITE
		fallback.visible = false
	if not texture:
		icon.texture = null
		icon.visible = false
		fallback.text = _get_short_label(pack)
		fallback.visible = true
	count_label.text = _format_stack_text(pack.stack_count)
	slot.tooltip_text = _build_tooltip(pack)

## 写入溢出槽位（显示「+N」，冷青灰边框，悬停列出全部 Buff）
## @internal
func _apply_overflow_slot(index: int, slot: Control, packs: Array[BuffPack], overflow_count: int) -> void:
	var style: StyleBoxFlat = _slot_styles[index]
	var icon: TextureRect = slot.get_node(^"Icon") as TextureRect
	var fallback: Label = slot.get_node(^"Fallback") as Label
	var count_label: Label = slot.get_node(^"Count") as Label
	style.bg_color = OVERFLOW_BG_COLOR
	style.border_color = OVERFLOW_BORDER_COLOR.lerp(Color.WHITE, HOVER_BORDER_BRIGHTEN) if _hovered_slots.has(index) else OVERFLOW_BORDER_COLOR
	_slot_base_borders[index] = OVERFLOW_BORDER_COLOR
	_slot_buff_keys[index] = OVERFLOW_KEY
	_slot_is_overflow[index] = true
	icon.texture = null
	icon.visible = false
	fallback.text = "+" + str(overflow_count)
	fallback.visible = true
	count_label.text = ""
	var lines: Array[String] = []
	for pack: BuffPack in packs:
		lines.append(_build_tooltip(pack))
	slot.tooltip_text = "\n".join(lines)

## 将被移除 Buff 的快照写入空闲槽位以播放退场动画
## @internal
func _apply_exit_snapshot(index: int, slot: Control, entry: Dictionary) -> void:
	var buff_key: StringName = entry[&"buff"]
	var stack_count: int = int(entry[&"stack"])
	var style: StyleBoxFlat = _slot_styles[index]
	var icon: TextureRect = slot.get_node(^"Icon") as TextureRect
	var fallback: Label = slot.get_node(^"Fallback") as Label
	var count_label: Label = slot.get_node(^"Count") as Label
	var border_color: Color = _get_border_color(buff_key)
	style.bg_color = SLOT_BG_COLOR
	style.border_color = border_color
	_slot_base_borders[index] = border_color
	_slot_buff_keys[index] = buff_key
	_slot_is_overflow[index] = false
	var texture: Texture2D = _get_icon_texture(buff_key)
	if texture:
		icon.texture = texture
		icon.visible = true
		icon.self_modulate = Color.WHITE
		fallback.visible = false
	if not texture:
		icon.texture = null
		icon.visible = false
		fallback.text = String(entry.get(&"label", "?"))
		fallback.visible = true
	count_label.text = _format_stack_text(stack_count)
	slot.tooltip_text = ""

#==hover==
## 槽位悬停进入：放大 1.16、置顶 z_index=2 并提亮边框
## @signal_listener
func _on_slot_mouse_entered(slot_index: int) -> void:
	if not _is_effectively_visible() or not is_inside_tree():
		return
	if slot_index < 0 or slot_index >= _slots.size():
		return
	var slot: Control = _slots[slot_index]
	if not slot.visible or _exiting_slots.has(slot_index):
		return
	_hovered_slots[slot_index] = true
	slot.z_index = HOVER_Z_INDEX
	_slot_styles[slot_index].border_color = _slot_base_borders[slot_index].lerp(Color.WHITE, HOVER_BORDER_BRIGHTEN)
	var tween: Tween = create_tween()
	do_hover_scale(tween, slot, HOVER_SCALE, HOVER_ENTER_DURATION)
	_hover_tweens[slot_index] = UIAnimationUtils.replace_tween(_hover_tweens.get(slot_index, null), tween)

## 槽位悬停离开：回落至 1.0、恢复 z_index 与基础边框
## @signal_listener
func _on_slot_mouse_exited(slot_index: int) -> void:
	_hovered_slots.erase(slot_index)
	if slot_index < 0 or slot_index >= _slots.size():
		return
	var slot: Control = _slots[slot_index]
	if slot_index < _slot_styles.size() and slot_index < _slot_base_borders.size():
		_slot_styles[slot_index].border_color = _slot_base_borders[slot_index]
	if not _is_effectively_visible() or not is_inside_tree():
		_reset_slot_hover(slot_index)
		return
	var tween: Tween = create_tween()
	do_hover_scale(tween, slot, Vector2.ONE, HOVER_EXIT_DURATION)
	var target_index: int = slot_index
	tween.tween_callback(func() -> void:
		if not _hovered_slots.has(target_index) and target_index < _slots.size():
			_slots[target_index].z_index = 0
		_hover_tweens.erase(target_index)
	)
	_hover_tweens[slot_index] = UIAnimationUtils.replace_tween(_hover_tweens.get(slot_index, null), tween)

## 重置单个槽位的悬停状态与层级
## @internal
func _reset_slot_hover(slot_index: int) -> void:
	_hovered_slots.erase(slot_index)
	var prev: Tween = _hover_tweens.get(slot_index, null)
	if prev:
		UIAnimationUtils.clear_tween(prev)
		_hover_tweens.erase(slot_index)
	if slot_index >= 0 and slot_index < _slots.size():
		_slots[slot_index].z_index = 0
		_slots[slot_index].scale = Vector2.ONE
		if slot_index < _slot_styles.size() and slot_index < _slot_base_borders.size():
			_slot_styles[slot_index].border_color = _slot_base_borders[slot_index]

## 清理全部悬停状态与悬停补间
## @internal
func _clear_hover_states() -> void:
	for key: int in _hover_tweens.keys():
		UIAnimationUtils.clear_tween(_hover_tweens[key])
	_hover_tweens.clear()
	_hovered_slots.clear()
	for i: int in range(_slots.size()):
		_slots[i].z_index = 0
		if i < _slot_styles.size() and i < _slot_base_borders.size():
			_slot_styles[i].border_color = _slot_base_borders[i]

#==cleanup==
## 停止并清空全部补间槽位
## @internal
func _kill_all_tweens() -> void:
	_layout_tween = UIAnimationUtils.clear_tween(_layout_tween)
	_kill_slot_tweens()
	for key: int in _hover_tweens.keys():
		UIAnimationUtils.clear_tween(_hover_tweens[key])
	_hover_tweens.clear()

## 停止并清空全部槽位事件补间
## @internal
func _kill_slot_tweens() -> void:
	for key: int in _slot_tweens.keys():
		UIAnimationUtils.clear_tween(_slot_tweens[key])
	_slot_tweens.clear()

## 复位单个槽位的缩放、透明/染色、层级与角标缩放
## @internal
func _reset_slot_transform(slot: Control) -> void:
	slot.scale = Vector2.ONE
	slot.modulate = Color.WHITE
	slot.z_index = 0
	var count_label: Label = slot.get_node(^"Count") as Label
	count_label.scale = Vector2.ONE

## 复位待机呼吸驱动的边框色与图标亮度
## @internal
func _reset_idle_visuals() -> void:
	for i: int in range(_slots.size()):
		var icon: TextureRect = _slots[i].get_node(^"Icon") as TextureRect
		icon.self_modulate = Color.WHITE
		if i < _slot_styles.size() and i < _slot_base_borders.size():
			var base_border: Color = _slot_base_borders[i]
			if _hovered_slots.has(i):
				base_border = base_border.lerp(Color.WHITE, HOVER_BORDER_BRIGHTEN)
			_slot_styles[i].border_color = base_border

#==helpers==
## 格式化层数角标文本（<=1 隐藏，>=99 显示 "99+"）
## @pure
func _format_stack_text(stack_count: int) -> String:
	if stack_count <= 1:
		return ""
	if stack_count >= 99:
		return "99+"
	return str(stack_count)

## 取 Buff 键对应的细边框强调色
## @pure
func _get_border_color(buff_key: StringName) -> Color:
	return BUFF_BORDER_COLORS.get(buff_key, DEFAULT_BORDER_COLOR)

## 取 Buff 键对应的缩略图贴图（未配置或加载失败返回 null）
## @nullable_pure
func _get_icon_texture(buff_key: StringName) -> Texture2D:
	if _texture_cache.has(buff_key):
		return _texture_cache[buff_key]
	var path: String = GlobalConfig.get_resource_path(&"buff_icon", buff_key)
	var texture: Texture2D = null
	if not path.is_empty() and ResourceLoader.exists(path):
		texture = load(path) as Texture2D
	_texture_cache[buff_key] = texture
	return texture

## 取缺省图标上显示的简短字符
## @pure
func _get_short_label(pack: BuffPack) -> String:
	var display_name: String = _get_display_name(pack)
	if display_name.is_empty():
		return "?"
	return display_name.substr(0, 1)

## 取本地化显示名（缺失时回落 Buff 键）
## @pure
func _get_display_name(pack: BuffPack) -> String:
	var raw_name: Variant = pack.render_values.get(BuffRenderKeys.NAME, &"")
	var name_key: StringName = StringName(str(raw_name)) if raw_name != null else &""
	if name_key == &"":
		return String(pack.buff)
	var translated: String = GlobalConfig.get_translation(name_key)
	if translated.is_empty() or translated == String(name_key):
		return String(pack.buff)
	return translated

## 组装单条 Buff 的悬停文本：名称、层数与描述
## @pure
func _build_tooltip(pack: BuffPack) -> String:
	var title: String = _get_display_name(pack)
	if pack.stack_count > 1:
		title += " ×" + str(pack.stack_count)
	var raw_desc: Variant = pack.render_values.get(BuffRenderKeys.DESCRIPTION, &"")
	var desc_key: StringName = StringName(str(raw_desc)) if raw_desc != null else &""
	var description: String = ""
	if desc_key != &"":
		description = GlobalConfig.get_translation(desc_key)
		if description == String(desc_key):
			description = ""
	if description.is_empty():
		return title
	return title + "\n" + description
