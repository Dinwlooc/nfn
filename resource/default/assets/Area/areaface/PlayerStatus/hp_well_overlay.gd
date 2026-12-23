## 生命仪井叠加绘制层：负责整数槽对齐的每 5 格分组刻度/翼线、50% 阈值线、顶部溢出段（珊瑚白+金框）与底部负值警示段。
## 只负责数据驱动的几何绘制，不创建额外节点、不处理输入事件。
extends Control

#==consts==
## 分组刻度步长（每 5 格一组）
const GROUP_STEP: int = 5
## 主刻度色
const COLOR_TICK_MAJOR: Color = Color(0.92, 0.78, 0.74, 0.76)
## 翼线色
const COLOR_WING_LINE: Color = Color(0.94, 0.60, 0.52, 0.36)
## 50% 阈值线色
const COLOR_HALF_LINE: Color = Color(1.0, 0.76, 0.28, 0.84)
## 顶部/底部标尺基线色
const COLOR_RULER_LINE: Color = Color(0.84, 0.48, 0.44, 0.64)
## 溢出块填充色（珊瑚白）
const COLOR_OVERFLOW_FILL: Color = Color(1.0, 0.89, 0.84, 1.0)
## 溢出块边框色（亮金）
const COLOR_OVERFLOW_BORDER: Color = Color(1.0, 0.78, 0.24, 1.0)
## 负值块填充色（暗绯紫）
const COLOR_NEG_FILL: Color = Color(0.32, 0.05, 0.19, 0.96)
## 负值块斜警纹色
const COLOR_NEG_STRIPE: Color = Color(0.94, 0.22, 0.44, 0.92)
## 负值块边框色
const COLOR_NEG_BORDER: Color = Color(0.86, 0.18, 0.38, 0.90)
## 槽位引导标色（无溢出/无负值时）
const COLOR_GUIDE_MARK: Color = Color(0.68, 0.56, 0.58, 0.46)
## 区块间隔（像素）
const SEGMENT_GAP: float = 1.0

#==vars==
## 生命上限
var _hp_max: int = 0
## 当前生命（可为负、可超出上限）
var _hp_current: int = 0
## 顶部溢出区高度（像素）
var _top_inset: float = 12.0
## 底部负值区高度（像素）
var _bottom_inset: float = 13.0
## 左右内缩（像素）
var _side_inset: float = 5.0

#==lifecycle==
## 就绪：忽略鼠标输入并在尺寸变更时重绘
## @hook
func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	resized.connect(queue_redraw)

#==public_methods==
## 更新绘制所需的生命数值与井区边距并重绘
## @internal
func set_hp_state(current: int, max_value: int, top_inset: float, bottom_inset: float, side_inset: float) -> void:
	_hp_current = current
	_hp_max = maxi(0, max_value)
	_top_inset = maxf(0.0, top_inset)
	_bottom_inset = maxf(0.0, bottom_inset)
	_side_inset = maxf(0.0, side_inset)
	queue_redraw()

#==hooks==
## 绘制整数槽对齐的标尺、每 5 格刻度翼线、50% 阈值线、溢出段与负值警示段
## @hook
func _draw() -> void:
	var width: float = size.x
	var height: float = size.y
	if width <= 4.0 or height <= 4.0:
		return
	var avail_h: float = maxf(0.0, height - _top_inset - _bottom_inset)
	var main_bottom: float = height - _bottom_inset
	var slot_step: float = _resolve_slot_step(avail_h)
	var main_height: float = slot_step * float(_hp_max) if _hp_max > 0 else avail_h
	var main_top: float = main_bottom - main_height
	_draw_rulers(width, main_top, main_bottom)
	if _hp_max > 0 and main_height > 0.0:
		_draw_group_ticks(width, main_bottom, slot_step)
		_draw_half_threshold(width, main_top, main_height)
	var overflow: int = maxi(0, _hp_current - _hp_max)
	if overflow > 0:
		_draw_overflow_blocks(width, main_top, overflow)
	var negative: int = maxi(0, -_hp_current)
	if negative > 0:
		_draw_negative_blocks(width, main_bottom, height, negative)
	if overflow == 0:
		_draw_plus_guide(width * 0.5, main_top * 0.5)
	if negative == 0:
		_draw_zero_guide(width * 0.5, main_bottom + (height - main_bottom) * 0.5)

#==private_methods==
## 与 block_indicator 保持一致的整数槽高算法
func _resolve_slot_step(avail_h: float) -> float:
	if _hp_max <= 0:
		return 0.0
	var raw_step: float = avail_h / float(_hp_max)
	if raw_step >= 2.0:
		return floorf(raw_step)
	return raw_step

## 绘制上下边界标尺线（上限顶线与 0 底线）
func _draw_rulers(width: float, main_top: float, main_bottom: float) -> void:
	draw_line(Vector2(2.0, main_top), Vector2(width - 2.0, main_top), COLOR_RULER_LINE, 1.0, false)
	draw_line(Vector2(2.0, main_bottom), Vector2(width - 2.0, main_bottom), COLOR_RULER_LINE, 1.0, false)

## 绘制每 5 格分组刻度与短翼线（与整数槽边界完全对齐）
func _draw_group_ticks(width: float, main_bottom: float, slot_step: float) -> void:
	var tick_idx: int = GROUP_STEP
	while tick_idx < _hp_max:
		var y: float = main_bottom - float(tick_idx) * slot_step
		draw_line(Vector2(1.0, y), Vector2(_side_inset - 1.0, y), COLOR_TICK_MAJOR, 1.0, false)
		draw_line(Vector2(width - _side_inset + 1.0, y), Vector2(width - 1.0, y), COLOR_TICK_MAJOR, 1.0, false)
		draw_line(Vector2(_side_inset, y), Vector2(width - _side_inset, y), COLOR_WING_LINE, 1.0, false)
		tick_idx += GROUP_STEP

## 绘制 50% 阈值线（虚线 + 双侧棱标）
func _draw_half_threshold(width: float, main_top: float, main_height: float) -> void:
	var half_y: float = roundf(main_top + main_height * 0.5)
	var x: float = 2.0
	var end_x: float = width - 2.0
	while x < end_x:
		var seg_end: float = minf(x + 3.0, end_x)
		draw_line(Vector2(x, half_y), Vector2(seg_end, half_y), COLOR_HALF_LINE, 1.0, false)
		x += 5.0
	draw_colored_polygon(PackedVector2Array([Vector2(0.5, half_y), Vector2(2.5, half_y - 2.0), Vector2(4.0, half_y), Vector2(2.5, half_y + 2.0)]), COLOR_HALF_LINE)
	draw_colored_polygon(PackedVector2Array([Vector2(width - 0.5, half_y), Vector2(width - 2.5, half_y - 2.0), Vector2(width - 4.0, half_y), Vector2(width - 2.5, half_y + 2.0)]), COLOR_HALF_LINE)

## 绘制顶部额外生命溢出块（珊瑚白 + 金框，自上限标尺向上逐格叠加）
func _draw_overflow_blocks(width: float, main_top: float, count: int) -> void:
	var avail_h: float = maxf(0.0, main_top - 3.0)
	if avail_h <= 1.0:
		return
	var block_w: float = maxf(4.0, width - _side_inset * 2.0)
	var gap: float = SEGMENT_GAP if count <= 5 else 0.5
	var raw_h: float = (avail_h - gap * float(count - 1)) / float(count)
	var block_h: float = clampf(raw_h, 1.5, 4.0)
	var actual_gap: float = maxf(0.5, gap)
	for i in range(count):
		var y: float = main_top - 2.0 - float(i + 1) * block_h - float(i) * actual_gap
		if y < 1.0:
			break
		var rect: Rect2 = Rect2(_side_inset, y, block_w, block_h)
		draw_rect(rect, COLOR_OVERFLOW_FILL, true)
		draw_rect(rect, COLOR_OVERFLOW_BORDER, false, 1.0, false)

## 绘制底部负值警示块（暗绯紫底 + 斜警纹，自 0 基线向下逐格叠加）
func _draw_negative_blocks(width: float, main_bottom: float, height: float, count: int) -> void:
	var avail_h: float = maxf(0.0, height - main_bottom - 3.0)
	if avail_h <= 1.0:
		return
	var block_w: float = maxf(4.0, width - _side_inset * 2.0)
	var gap: float = SEGMENT_GAP if count <= 4 else 0.5
	var raw_h: float = (avail_h - gap * float(count - 1)) / float(count)
	var block_h: float = clampf(raw_h, 2.0, 4.5)
	var actual_gap: float = maxf(0.5, gap)
	for i in range(count):
		var y: float = main_bottom + 2.0 + float(i) * (block_h + actual_gap)
		if y + block_h > height - 1.0:
			break
		var rect: Rect2 = Rect2(_side_inset, y, block_w, block_h)
		draw_rect(rect, COLOR_NEG_FILL, true)
		_draw_hazard_stripes(rect)
		draw_rect(rect, COLOR_NEG_BORDER, false, 1.0, false)

## 绘制单块负值警示斜纹
func _draw_hazard_stripes(rect: Rect2) -> void:
	var step: float = 4.0
	var x: float = rect.position.x - rect.size.y
	var end_x: float = rect.end.x
	while x < end_x:
		var p0: Vector2 = Vector2(maxf(x, rect.position.x), rect.end.y)
		var p1: Vector2 = Vector2(minf(x + rect.size.y, rect.end.x), rect.position.y)
		if p0.x < rect.end.x and p1.x > rect.position.x:
			var t0: float = (p0.x - x) / maxf(rect.size.y, 0.001)
			var t1: float = (p1.x - x) / maxf(rect.size.y, 0.001)
			var y0: float = rect.end.y - t0 * rect.size.y
			var y1: float = rect.end.y - t1 * rect.size.y
			draw_line(Vector2(p0.x, clampf(y0, rect.position.y, rect.end.y)), Vector2(p1.x, clampf(y1, rect.position.y, rect.end.y)), COLOR_NEG_STRIPE, 1.0, false)
		x += step

## 绘制顶部预留溢出位的弱引导十字
func _draw_plus_guide(cx: float, cy: float) -> void:
	draw_line(Vector2(cx - 2.5, cy), Vector2(cx + 2.5, cy), COLOR_GUIDE_MARK, 1.0, false)
	draw_line(Vector2(cx, cy - 2.5), Vector2(cx, cy + 2.5), COLOR_GUIDE_MARK, 1.0, false)

## 绘制底部负值槽的弱引导短横线
func _draw_zero_guide(cx: float, cy: float) -> void:
	draw_line(Vector2(cx - 3.0, cy), Vector2(cx + 3.0, cy), COLOR_GUIDE_MARK, 1.0, false)
