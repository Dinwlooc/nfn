## MP 点指示器，以同构 45° 菱形单元盒按每 4 点一组自底向上竖排显示，组内顺序为下、右、左、上。
## 非 4 倍数上限遇到额外精神时，先以金色溢出点填满顶部残缺组空位，再向上开启新的金色溢出盒。
extends Control

#==consts==
## 法力单位脚本
const DotUnit = preload("dot_unit.gd")
## 每个单位的点数（固定为 4，与 DotUnit 保持一致）。
const DOTS_PER_UNIT: int = 4
## 常规晶格点亮色
const COLOR_MP_LIT: Color = Color(0.0, 0.96, 1.0, 0.92)
## 常规晶格未点亮色
const COLOR_MP_EMPTY: Color = Color(0.14, 0.20, 0.24, 0.72)
## 溢出晶格点亮色（金）
const COLOR_MP_OVERFLOW_LIT: Color = Color(1.0, 0.88, 0.42, 0.98)
## 溢出晶格未点亮色
const COLOR_MP_OVERFLOW_EMPTY: Color = Color(0.16, 0.14, 0.10, 0.65)
## 常规单元盒间竖向间隔
const UNIT_SEPARATION: int = 3

#==exports==
## 是否自底向上堆叠单元盒
@export var stack_from_bottom: bool = true

#==nodes==
## 承载 DotUnit 的容器（支持 VBoxContainer 或 HBoxContainer）。
@onready var container: BoxContainer = $Container
## 单位模板（隐藏），类型应为 DotUnit。
@onready var template: Control = $Template
## 数值标签（可选，保留路径兼容）。
@onready var value_label: Label = $ValueLabel
## 溢出单元盒容器（可选，位于上标尺之上）
@onready var overflow_container: BoxContainer = get_node_or_null(^"OverflowContainer") as BoxContainer
## 井区底板（可选，挂载 tooltip_text）
@onready var well_plate: Control = get_node_or_null(^"MPWellPlate") as Control
## 井区叠加引导层（可选）
@onready var well_overlay: Control = get_node_or_null(^"MPWellPlate/MPWellOverlay") as Control

#==vars==
## 所有常规 DotUnit 实例
var _units: Array[DotUnit] = []
## 所有溢出 DotUnit 实例
var _overflow_units: Array[DotUnit] = []
## 总点数容量
var _capacity: int = 0
## 每点逻辑点亮态（0/1），避免闪烁动画中途误判外框点亮状态
var _dot_lit_flags: PackedByteArray = PackedByteArray()
## 闪烁时长（秒）
var _blink_duration: float = 0.2
## 当前精神值（供悬停与手牌上限换算）
var _mp_current: int = 0
## 精神上限
var _mp_max: int = 0
## 顶部残缺单位当前已填入的金色溢出点数
var _top_unit_overflow_count: int = 0
## 预留总手牌上限（-1 表示尚未由 StatusData 接入）
var _total_hand_limit: int = -1

#==lifecycle==
## 就绪：初始化默认悬浮说明与标尺引导
## @hook
func _ready() -> void:
	_refresh_group_states()
	_refresh_tooltip()
	if GlobalConfig and not GlobalConfig.resource_packs_reloaded.is_connected(_refresh_tooltip):
		GlobalConfig.resource_packs_reloaded.connect(_refresh_tooltip)

#==public_methods==
## 设置总点数容量，调整单位数量。
func set_capacity(new_max: int) -> void:
	if new_max < 0:
		return
	_capacity = new_max
	_mp_max = new_max
	_dot_lit_flags.resize(new_max)
	_adjust_units(new_max)
	_update_units_visibility()
	_layout_units()
	_apply_overflow_distribution()
	_refresh_group_states()
	_refresh_tooltip()

## 设置单个全局点的颜色（可选动画）。
func set_dot_color(global_index: int, color: Color, animate: bool = false) -> void:
	var dot: ColorRect = _get_dot(global_index)
	if not dot:
		return
	_record_dot_lit_flag(global_index, _is_lit_color(color))
	if not animate:
		dot.color = color
		_refresh_group_states()
		return
	UIAnimationUtils.blink_color(dot, dot.color, color, _blink_duration)
	_refresh_group_states()

## 对全局点执行闪烁。
func blink_dot(global_index: int, from_color: Color, to_color: Color, duration: float) -> void:
	var dot: ColorRect = _get_dot(global_index)
	if not dot:
		return
	_record_dot_lit_flag(global_index, _is_lit_color(to_color))
	dot.color = from_color
	UIAnimationUtils.blink_color(dot, from_color, to_color, duration)
	_refresh_group_states()

## 淡出全局点，完成后自动隐藏所在单位（若该单位无可见点）。
func fade_out_dot(global_index: int, duration: float) -> void:
	var unit_index: int = global_index / DOTS_PER_UNIT
	var local_index: int = global_index % DOTS_PER_UNIT
	if unit_index < 0 or unit_index >= _units.size():
		return
	_record_dot_lit_flag(global_index, false)
	var unit: DotUnit = _units[unit_index]
	unit.fade_out_dot(local_index, duration)
	_refresh_group_states()

## 清除所有点（释放单位与溢出单位）。
func clear_dots() -> void:
	for unit in _units:
		unit.queue_free()
	_units.clear()
	_clear_overflow_units()
	_dot_lit_flags.clear()
	_capacity = 0
	_mp_current = 0
	_mp_max = 0
	_top_unit_overflow_count = 0
	_total_hand_limit = -1
	_refresh_group_states()
	_refresh_tooltip()

## 更新数值标签（如果存在），并同步当前精神值与溢出分配。
func update_label_text(current: int, max_overriding: int) -> void:
	if value_label:
		value_label.text = "%d / %d" % [current, max_overriding]
	_mp_current = maxi(0, current)
	_mp_max = maxi(0, max_overriding)
	_apply_overflow_distribution()
	_refresh_group_states()
	_refresh_tooltip()

## 同步精神当前值、上限与总手牌上限，按规则处理残缺组补满与溢出盒。
## @internal
func set_mp_values(current: int, max_value: int, total_hand_limit: int = -1) -> void:
	_mp_current = maxi(0, current)
	_mp_max = maxi(0, max_value)
	if total_hand_limit >= 0:
		_total_hand_limit = total_hand_limit
	if value_label:
		value_label.text = "%d / %d" % [_mp_current, _mp_max]
	if _capacity != _mp_max:
		set_capacity(_mp_max)
	for i in range(_capacity):
		var color: Color = COLOR_MP_LIT if i < _mp_current else COLOR_MP_EMPTY
		var dot: ColorRect = _get_dot(i)
		if dot:
			dot.visible = true
			dot.color = color
		_record_dot_lit_flag(i, i < _mp_current)
	_apply_overflow_distribution()
	_refresh_group_states()
	_refresh_tooltip()

## 单独设置总手牌上限以供悬停内容同步。
## @internal
func set_hand_limit(total_hand_limit: int) -> void:
	_total_hand_limit = maxi(0, total_hand_limit)
	_refresh_tooltip()

## 计算当前精神值贡献的手牌上限（与总亮框数一致）。
## @pure
func get_hand_limit_bonus() -> int:
	return ceili(float(maxi(0, _mp_current)) / float(DOTS_PER_UNIT))

#==private_methods==
## 调整常规单位盒数量。
func _adjust_units(target_dots: int) -> void:
	var needed_units: int = ceili(float(target_dots) / float(DOTS_PER_UNIT))
	while _units.size() < needed_units:
		var unit: DotUnit = template.duplicate() as DotUnit
		unit.visible = true
		unit.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		container.add_child(unit)
		if stack_from_bottom:
			container.move_child(unit, 0)
		_units.append(unit)
	while _units.size() > needed_units:
		var unit: DotUnit = _units.pop_back()
		unit.queue_free()

## 根据上限容量隐藏顶部残缺单位中不存在的点；残缺组本身保留完整菱形外框。
func _update_units_visibility() -> void:
	var dot_index: int = 0
	for unit in _units:
		var any_visible: bool = false
		for i in range(DOTS_PER_UNIT):
			var dot: ColorRect = unit.get_dot(i)
			var exists: bool = dot_index < _capacity
			if dot:
				dot.visible = exists
			if exists:
				any_visible = true
			dot_index += 1
		unit.visible = any_visible

## 按容器尺寸自适应计算常规菱形单元盒边长（默认 20 上限 → 5 盒清晰竖排）
func _layout_units() -> void:
	if _units.is_empty() or not container:
		return
	var avail_w: float = maxf(16.0, container.size.x - 4.0)
	var avail_h: float = maxf(20.0, container.size.y - 4.0)
	var count: int = _units.size()
	var max_side_by_h: float = (avail_h - float(UNIT_SEPARATION * maxi(0, count - 1))) / float(count)
	var box_side: float = clampf(minf(avail_w, max_side_by_h), 12.0, 24.0)
	container.add_theme_constant_override(&"separation", UNIT_SEPARATION)
	for unit in _units:
		unit.set_box_size(box_side)

## 按 Owner 裁定分配额外精神：先填满顶部残缺组的 4-rem 空位，再向上开金色溢出盒。
func _apply_overflow_distribution() -> void:
	var exceed: int = maxi(0, _mp_current - _mp_max)
	var rem: int = _mp_max % DOTS_PER_UNIT
	var top_free: int = (DOTS_PER_UNIT - rem) if (rem != 0 and _capacity > 0 and not _units.is_empty()) else 0
	var top_fill: int = mini(exceed, top_free)
	_top_unit_overflow_count = top_fill
	if rem != 0 and not _units.is_empty():
		var top_unit: DotUnit = _units[_units.size() - 1]
		top_unit.visible = true
		for local_idx in range(rem, DOTS_PER_UNIT):
			var dot: ColorRect = top_unit.get_dot(local_idx)
			if not dot:
				continue
			var slot_offset: int = local_idx - rem
			var is_filled: bool = slot_offset < top_fill
			dot.visible = is_filled
			dot.color = COLOR_MP_OVERFLOW_LIT if is_filled else Color.TRANSPARENT
	var box_overflow: int = maxi(0, exceed - top_fill)
	_update_overflow_units(box_overflow)

## 更新上标尺之上的额外精神金色溢出单元盒（只显示存在的溢出点）
func _update_overflow_units(overflow_dots: int) -> void:
	if not overflow_container:
		return
	var needed_units: int = ceili(float(overflow_dots) / float(DOTS_PER_UNIT))
	while _overflow_units.size() < needed_units:
		var unit: DotUnit = template.duplicate() as DotUnit
		unit.visible = true
		unit.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		overflow_container.add_child(unit)
		if stack_from_bottom:
			overflow_container.move_child(unit, 0)
		_overflow_units.append(unit)
	while _overflow_units.size() > needed_units:
		var unit: DotUnit = _overflow_units.pop_back()
		unit.queue_free()
	if _overflow_units.is_empty():
		return
	var avail_w: float = maxf(14.0, overflow_container.size.x - 4.0)
	var avail_h: float = maxf(14.0, overflow_container.size.y - 2.0)
	var max_h: float = (avail_h - float(maxi(0, needed_units - 1) * 2)) / float(needed_units)
	var side: float = clampf(minf(avail_w, max_h), 10.0, 22.0)
	overflow_container.add_theme_constant_override(&"separation", 2)
	var remaining: int = overflow_dots
	for unit in _overflow_units:
		unit.set_box_size(side)
		var lit_in_unit: int = clampi(remaining, 0, DOTS_PER_UNIT)
		remaining -= lit_in_unit
		for local_idx in range(DOTS_PER_UNIT):
			var dot: ColorRect = unit.get_dot(local_idx)
			if not dot:
				continue
			var exists: bool = local_idx < lit_in_unit
			dot.visible = exists
			dot.color = COLOR_MP_OVERFLOW_LIT if exists else COLOR_MP_OVERFLOW_EMPTY
		unit.update_group_state(lit_in_unit, true)

## 清空全部溢出单元盒
func _clear_overflow_units() -> void:
	for unit in _overflow_units:
		unit.queue_free()
	_overflow_units.clear()

## 同步所有常规菱形单元盒的外框点亮状态（包含顶部残缺组内的金色溢出点）
func _refresh_group_states() -> void:
	var lit_units: int = 0
	var last_unit_idx: int = _units.size() - 1
	for unit_idx in range(_units.size()):
		var unit: DotUnit = _units[unit_idx]
		var lit_count: int = 0
		for local_idx in range(DOTS_PER_UNIT):
			var global_idx: int = unit_idx * DOTS_PER_UNIT + local_idx
			if global_idx < _capacity:
				if global_idx < _dot_lit_flags.size() and _dot_lit_flags[global_idx] == 1:
					lit_count += 1
				continue
			if unit_idx == last_unit_idx:
				var extra_idx: int = global_idx - _capacity
				if extra_idx < _top_unit_overflow_count:
					lit_count += 1
		if lit_count > 0:
			lit_units += 1
		unit.update_group_state(lit_count, false)
	if well_overlay and well_overlay.has_method(&"set_guide_state"):
		var top_ruler_y: float = container.position.y - well_plate.position.y if well_plate and container else 28.0
		var bottom_ruler_y: float = top_ruler_y + container.size.y if container else 160.0
		well_overlay.call(&"set_guide_state", top_ruler_y, bottom_ruler_y, _units.size(), lit_units, not _overflow_units.is_empty())

## 更新原生 tooltip_text（保持简洁直陈版本）
func _refresh_tooltip() -> void:
	var hand_bonus: int = get_hand_limit_bonus()
	var tip: String = GlobalConfig.get_text(&"nfn:ui_mp_tooltip", [_mp_current, _mp_max, _mp_current, _mp_max, hand_bonus])
	tooltip_text = tip
	if well_plate:
		well_plate.tooltip_text = tip
	if container:
		container.tooltip_text = tip

## 记录指定全局索引点的逻辑点亮状态
func _record_dot_lit_flag(global_index: int, is_lit: bool) -> void:
	if global_index < 0 or global_index >= _dot_lit_flags.size():
		return
	_dot_lit_flags[global_index] = 1 if is_lit else 0

## 按颜色亮度与透明度判定是否视为点亮态（兼容旧 blink_dot 调用）
func _is_lit_color(color: Color) -> bool:
	return color.a > 0.15 and (color.g > 0.45 or color.b > 0.45 or color.v > 0.45)

## 获取全局点索引对应的点。
func _get_dot(global_index: int) -> ColorRect:
	if global_index < 0 or global_index >= _capacity:
		return null
	var unit_index: int = global_index / DOTS_PER_UNIT
	var local_index: int = global_index % DOTS_PER_UNIT
	if unit_index >= _units.size():
		return null
	return _units[unit_index].get_dot(local_index)
