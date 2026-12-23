## 单个 MP 单位盒，包含 4 个按 +135° 与镜像变换排布的菱形晶格点（local0 下、local1 右、local2 左、local3 上）。
## 外框为同构 45° 菱形细框：0 格暗框、1~3 格亮青框表示贡献 1 点手牌上限、4 格冰白青加亮微辉。
extends Control

#==consts==
## 每个单位的点数量（固定为 4）。
const DOTS_PER_UNIT: int = 4
## 同构菱形外框旋转角（45°）
const DIAMOND_ROTATION: float = PI * 0.25
## 内部 2×2 晶格旋转角（+135°，保持 local0 下、local1 右、local2 左、local3 上）
const GRID_ROTATION: float = 2.35619
## 内部 2×2 晶格缩放幅度（水平取负实现镜像）
const GRID_SCALE_MAGNITUDE: float = 0.68
## 未点亮外盒底色（半透明深底）
const BOX_BG_EMPTY: Color = Color(0.04, 0.06, 0.09, 0.36)
## 未点亮外盒边框色
const BOX_BORDER_EMPTY: Color = Color(0.28, 0.42, 0.50, 0.72)
## 点亮外盒底色（1~3 格，贡献 1 点手牌上限）
const BOX_BG_LIT: Color = Color(0.05, 0.18, 0.22, 0.48)
## 点亮外盒边框色（1~3 格）
const BOX_BORDER_LIT: Color = Color(0.20, 0.94, 0.98, 0.96)
## 满组外盒底色（4 格）
const BOX_BG_FULL: Color = Color(0.08, 0.24, 0.28, 0.56)
## 满组外盒边框色（4 格冰白青）
const BOX_BORDER_FULL: Color = Color(0.76, 1.0, 1.0, 1.0)
## 溢出外盒底色
const BOX_BG_OVERFLOW: Color = Color(0.18, 0.14, 0.05, 0.50)
## 溢出外盒边框色（金）
const BOX_BORDER_OVERFLOW: Color = Color(1.0, 0.82, 0.30, 0.96)
## 满组溢出外盒底色
const BOX_BG_OVERFLOW_FULL: Color = Color(0.24, 0.20, 0.06, 0.58)
## 满组溢出外盒边框色
const BOX_BORDER_OVERFLOW_FULL: Color = Color(1.0, 0.94, 0.62, 1.0)
## 亮青外框微辉色
const SHADOW_COLOR_LIT: Color = Color(0.16, 0.92, 0.96, 0.50)
## 满组冰白青微辉色
const SHADOW_COLOR_FULL: Color = Color(0.56, 1.0, 1.0, 0.72)
## 溢出金色微辉色
const SHADOW_COLOR_OVERFLOW: Color = Color(1.0, 0.80, 0.24, 0.52)
## 满组溢出微辉色
const SHADOW_COLOR_OVERFLOW_FULL: Color = Color(1.0, 0.88, 0.38, 0.72)

#==nodes==
## 点的容器（2×2 GridContainer）。
@onready var dot_container: GridContainer = $DotContainer
## 同构菱形外框面板（旋转 45° 居中）。
@onready var frame_panel: Panel = get_node_or_null(^"FramePanel") as Panel

#==vars==
## 当前单位内的所有点。
var _dots: Array[ColorRect] = []
## 本单元独立菱形外框样式
var _frame_style: StyleBoxFlat = null

#==lifecycle==
## 就绪：收集点节点并隔离外框样式，应用默认暗框态
## @hook
func _ready() -> void:
	for child in dot_container.get_children():
		if child is ColorRect:
			_dots.append(child as ColorRect)
	assert(_dots.size() == DOTS_PER_UNIT, "DotUnit must have exactly %d ColorRect children." % DOTS_PER_UNIT)
	_isolate_frame_style()
	update_group_state(0, false)

#==public_methods==
## 设置单位内指定索引点的颜色（可选动画）。
func set_dot_color(local_index: int, color: Color, animate: bool = false) -> void:
	if local_index < 0 or local_index >= _dots.size():
		return
	var dot: ColorRect = _dots[local_index]
	if not animate:
		dot.color = color
		return
	UIAnimationUtils.blink_color(dot, dot.color, color, 0.2)

## 对指定点执行从起始颜色到目标颜色的闪烁。
func blink_dot(local_index: int, from_color: Color, to_color: Color, duration: float) -> void:
	if local_index < 0 or local_index >= _dots.size():
		return
	var dot: ColorRect = _dots[local_index]
	dot.color = from_color
	UIAnimationUtils.blink_color(dot, from_color, to_color, duration)

## 淡出指定点（透明度过渡到 0），完成后检查是否所有点均不可见，若是则隐藏整个单位。
## @signal_once
func fade_out_dot(local_index: int, duration: float) -> void:
	if local_index < 0 or local_index >= _dots.size():
		return
	var dot: ColorRect = _dots[local_index]
	var tween: Tween = create_tween()
	tween.tween_property(dot, ^"color", Color.TRANSPARENT, duration)
	tween.finished.connect(_on_dot_fade_out_finished.bind(dot), CONNECT_ONE_SHOT)

## 检查单位是否还有可见点（透明度 > 0.01）。
func has_visible_dots() -> bool:
	for dot in _dots:
		if dot.color.a > 0.01:
			return true
	return false

## 获取指定点的引用。
func get_dot(local_index: int) -> ColorRect:
	if local_index < 0 or local_index >= _dots.size():
		return null
	return _dots[local_index]

## 更新同构菱形外框状态：0 格暗框、1~3 格亮青框、4 格冰白青加亮微辉。
## @internal
func update_group_state(lit_count: int, is_overflow: bool = false) -> void:
	_isolate_frame_style()
	if not _frame_style:
		return
	var clamped_lit: int = clampi(lit_count, 0, DOTS_PER_UNIT)
	if is_overflow:
		_apply_overflow_frame_style(clamped_lit)
		return
	if clamped_lit <= 0:
		_frame_style.bg_color = BOX_BG_EMPTY
		_frame_style.border_color = BOX_BORDER_EMPTY
		_frame_style.shadow_size = 0
		return
	if clamped_lit >= DOTS_PER_UNIT:
		_frame_style.bg_color = BOX_BG_FULL
		_frame_style.border_color = BOX_BORDER_FULL
		_frame_style.shadow_color = SHADOW_COLOR_FULL
		_frame_style.shadow_size = 3
		return
	_frame_style.bg_color = BOX_BG_LIT
	_frame_style.border_color = BOX_BORDER_LIT
	_frame_style.shadow_color = SHADOW_COLOR_LIT
	_frame_style.shadow_size = 2

## 按目标边长动态调整菱形外框与内部 +135° 镜像晶格，保证旋转后角尖不戳出外框。
## @internal
func set_box_size(target_side: float) -> void:
	var side: float = maxf(10.0, target_side)
	custom_minimum_size = Vector2(side, side)
	size = Vector2(side, side)
	var frame_side: float = maxf(6.0, (side - 1.6) / sqrt(2.0))
	if frame_panel:
		frame_panel.size = Vector2(frame_side, frame_side)
		frame_panel.position = Vector2((side - frame_side) * 0.5, (side - frame_side) * 0.5)
		frame_panel.pivot_offset = Vector2(frame_side * 0.5, frame_side * 0.5)
		frame_panel.rotation = DIAMOND_ROTATION
	var inner_margin: float = clampf(frame_side * 0.12, 1.3, 1.8)
	var effective_grid: float = maxf(4.0, frame_side - inner_margin * 2.0)
	var inner_side: float = effective_grid / GRID_SCALE_MAGNITUDE
	var sep: float = 2.0 if side >= 18.0 else 1.0
	var cell: float = maxf(2.5, (inner_side - sep) * 0.5)
	var actual_inner: float = cell * 2.0 + sep
	if dot_container:
		dot_container.size = Vector2(actual_inner, actual_inner)
		dot_container.position = Vector2((side - actual_inner) * 0.5, (side - actual_inner) * 0.5)
		dot_container.pivot_offset = Vector2(actual_inner * 0.5, actual_inner * 0.5)
		dot_container.rotation = GRID_ROTATION
		dot_container.scale = Vector2(-GRID_SCALE_MAGNITUDE, GRID_SCALE_MAGNITUDE)
		dot_container.add_theme_constant_override(&"h_separation", int(sep))
		dot_container.add_theme_constant_override(&"v_separation", int(sep))
	for dot in _dots:
		dot.custom_minimum_size = Vector2(cell, cell)

#==private_methods==
## 应用溢出组金色菱形外框状态
func _apply_overflow_frame_style(lit_count: int) -> void:
	if lit_count <= 0:
		_frame_style.bg_color = BOX_BG_EMPTY
		_frame_style.border_color = BOX_BORDER_EMPTY
		_frame_style.shadow_size = 0
		return
	if lit_count >= DOTS_PER_UNIT:
		_frame_style.bg_color = BOX_BG_OVERFLOW_FULL
		_frame_style.border_color = BOX_BORDER_OVERFLOW_FULL
		_frame_style.shadow_color = SHADOW_COLOR_OVERFLOW_FULL
		_frame_style.shadow_size = 3
		return
	_frame_style.bg_color = BOX_BG_OVERFLOW
	_frame_style.border_color = BOX_BORDER_OVERFLOW
	_frame_style.shadow_color = SHADOW_COLOR_OVERFLOW
	_frame_style.shadow_size = 2

## 复制外框样式以防多实例串色
func _isolate_frame_style() -> void:
	if _frame_style or not frame_panel:
		return
	var base_style: StyleBoxFlat = frame_panel.get_theme_stylebox(&"panel") as StyleBoxFlat
	_frame_style = base_style.duplicate() as StyleBoxFlat if base_style else StyleBoxFlat.new()
	_frame_style.resource_local_to_scene = true
	frame_panel.add_theme_stylebox_override(&"panel", _frame_style)

## 淡出完成回调：如果单位无可见点则隐藏自身。
## @signal_once
func _on_dot_fade_out_finished(_dot: ColorRect) -> void:
	if not has_visible_dots():
		visible = false
