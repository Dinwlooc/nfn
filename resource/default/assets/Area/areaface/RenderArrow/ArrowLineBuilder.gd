## 箭头线构建器：生成主线的曲线点集，并启动电光动画。
extends RefCounted
## 箭头节点脚本
const ArrowNode = preload("ArrowNode.gd")
## 箭头线脚本
const ArrowLine = preload("ArrowLine.gd")
## 曲线细分精度
const CURVE_TESSELLATE_PRECISION: int = 5
## 构建主线，返回是否成功
func build_main_line(
	hand_arrow: ArrowNode,
	player_arrow: ArrowNode,
	line: ArrowLine,
	parent_control: Control,
	global_offset: Vector2
) -> bool:
	line.kill_animation()
	var start: Vector2 = hand_arrow.get_tail_global()
	var end: Vector2 = player_arrow.get_tail_global()
	if start == end:
		return false
	var start_tangent_up: bool = not hand_arrow.direction.is_equal_approx(Vector2.UP)
	var end_tangent_up: bool = not player_arrow.direction.is_equal_approx(Vector2.UP)
	var curve: Curve2D = MathUtils.create_smooth_curve(start, end, start_tangent_up, end_tangent_up)
	line.points = curve.tessellate(CURVE_TESSELLATE_PRECISION)
	var offset: Vector2 = global_offset
	for i: int in line.points.size():
		line.points[i] -= offset
	line.start_animation(parent_control)
	return true
