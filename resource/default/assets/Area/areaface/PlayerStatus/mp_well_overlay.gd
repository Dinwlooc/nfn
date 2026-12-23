## 精神仪井叠加绘制层：负责顶部溢出标尺、底部基线、以及每 4 点精神=1 手牌上限的组刻度引导。
## 单元盒本身由 dot_indicator.gd 以 DotUnit 节点管理，本层只画静态参考标尺与状态引导。
extends Control

#==consts==
## 标尺线颜色（上标尺区分正常与额外精神溢出）
const COLOR_RULER_LINE: Color = Color(0.24, 0.72, 0.78, 0.62)
## 溢出现象标尺高亮色
const COLOR_OVERFLOW_RULER: Color = Color(1.0, 0.82, 0.30, 0.88)
## 弱引导标记色
const COLOR_GUIDE_MARK: Color = Color(0.32, 0.56, 0.62, 0.45)
## 组侧标亮色（该单元已点亮并贡献 +1 手牌上限）
const COLOR_GROUP_LIT: Color = Color(0.22, 0.94, 0.98, 0.85)
## 组侧标暗色
const COLOR_GROUP_DIM: Color = Color(0.20, 0.34, 0.38, 0.40)

#==vars==
## 上标尺 y 坐标（局部坐标）
var _top_ruler_y: float = 28.0
## 下标尺 y 坐标（局部坐标）
var _bottom_ruler_y: float = 160.0
## 是否存在溢出精神
var _has_overflow: bool = false
## 常规单元盒总数
var _unit_count: int = 5
## 已点亮的常规单元盒数量（按自底向上）
var _lit_units: int = 0

#==lifecycle==
## 就绪：忽略鼠标输入并在尺寸变更时重绘
## @hook
func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	resized.connect(queue_redraw)

#==public_methods==
## 更新标尺位置与组点亮计数
## @internal
func set_guide_state(top_ruler_y: float, bottom_ruler_y: float, unit_count: int, lit_units: int, has_overflow: bool) -> void:
	_top_ruler_y = top_ruler_y
	_bottom_ruler_y = bottom_ruler_y
	_unit_count = maxi(0, unit_count)
	_lit_units = clampi(lit_units, 0, _unit_count)
	_has_overflow = has_overflow
	queue_redraw()

#==hooks==
## 绘制上/下标尺与每组（4 点=1 手牌上限）侧标刻度
## @hook
func _draw() -> void:
	var width: float = size.x
	if width <= 4.0:
		return
	var top_color: Color = COLOR_OVERFLOW_RULER if _has_overflow else COLOR_RULER_LINE
	draw_line(Vector2(2.0, _top_ruler_y), Vector2(width - 2.0, _top_ruler_y), top_color, 1.0, false)
	draw_line(Vector2(2.0, _bottom_ruler_y), Vector2(width - 2.0, _bottom_ruler_y), COLOR_RULER_LINE, 1.0, false)
	if not _has_overflow:
		var cx: float = width * 0.5
		var cy: float = _top_ruler_y * 0.5
		draw_line(Vector2(cx - 2.5, cy), Vector2(cx + 2.5, cy), COLOR_GUIDE_MARK, 1.0, false)
		draw_line(Vector2(cx, cy - 2.5), Vector2(cx, cy + 2.5), COLOR_GUIDE_MARK, 1.0, false)
	if _unit_count <= 0:
		return
	var span: float = maxf(0.0, _bottom_ruler_y - _top_ruler_y - 4.0)
	if span <= 4.0:
		return
	var slot_h: float = span / float(_unit_count)
	for i in range(_unit_count):
		var cy: float = _bottom_ruler_y - 2.0 - (float(i) + 0.5) * slot_h
		var is_lit: bool = i < _lit_units
		var tick_color: Color = COLOR_GROUP_LIT if is_lit else COLOR_GROUP_DIM
		var half_len: float = minf(slot_h * 0.30, 6.0)
		draw_line(Vector2(2.0, cy - half_len), Vector2(2.0, cy + half_len), tick_color, 1.5, false)
		draw_line(Vector2(width - 2.0, cy - half_len), Vector2(width - 2.0, cy + half_len), tick_color, 1.5, false)
