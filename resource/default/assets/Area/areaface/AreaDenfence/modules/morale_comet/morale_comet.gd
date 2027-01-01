## 战意彗星表现模块：斗牌产生战意后自随机初射角飞出彗星粒子，沿二次贝塞尔曲线在约 1.0s 内先慢后快飞抵各自战意槽。
extends Control

#==consts==
## 单颗彗星的总飞行时长（秒）
const DURATION: float = 1.0
## 初射角下限（度，屏幕坐标系，朝上为负）
const LAUNCH_ANGLE_MIN_DEG: float = -165.0
## 初射角上限（度）
const LAUNCH_ANGLE_MAX_DEG: float = -15.0
## 控制点距离相对起终点距离的比例
const CONTROL_DISTANCE_FACTOR: float = 0.35
## 控制点距离下限（像素）
const CONTROL_MIN_DISTANCE: float = 60.0
## 彗星头部半径（像素）
const COMET_HEAD_RADIUS: float = 5.0
## 彗尾覆盖的归一化进度区间长度
const TRAIL_FRACTION: float = 0.30
## 彗尾采样段数（采样点为段数加一）
const TRAIL_SAMPLES: int = 12
## 头部外圈光晕半径相对头部半径的倍数
const HALO_RADIUS_FACTOR: float = 2.2
## 头部外圈光晕的透明度系数
const HALO_ALPHA_FACTOR: float = 0.28

#==inner_classes==
## 单颗彗星的飞行数据：起终点、控制点、颜色与已飞行时长。
class Flight extends RefCounted:
	## 起点全局坐标
	var start_global: Vector2 = Vector2.ZERO
	## 终点全局坐标
	var end_global: Vector2 = Vector2.ZERO
	## 贝塞尔控制点全局坐标
	var control_global: Vector2 = Vector2.ZERO
	## 彗星主色（彗尾与头部共用）
	var color: Color = Color.WHITE
	## 已飞行时长（秒）
	var elapsed: float = 0.0
	## 总飞行时长（秒）
	var duration: float = DURATION

#==vars==
## 当前全部在飞彗星
var flights: Array[Flight] = []

#==operations==
## 缓动进度：将 0..1 的原始进度钳制后平方，得到先慢后快的节奏。
## @pure
static func compute_eased_progress(t: float) -> float:
	var clamped: float = clamp(t, 0.0, 1.0)
	return clamped * clamped

## 控制点：沿初射角方向自起点推出，距离取起终点距离的固定比例且不小于下限。
## @pure
static func compute_control_point(start_global: Vector2, end_global: Vector2, angle_rad: float) -> Vector2:
	var span: float = start_global.distance_to(end_global) * CONTROL_DISTANCE_FACTOR
	var distance: float = maxf(CONTROL_MIN_DISTANCE, span)
	var direction: Vector2 = Vector2(cos(angle_rad), sin(angle_rad))
	return start_global + direction * distance

## 二次贝塞尔曲线上的一点的全局坐标。
## @pure
static func compute_bezier_point(start_global: Vector2, control_global: Vector2, end_global: Vector2, t: float) -> Vector2:
	var remain: float = 1.0 - t
	var weight_start: float = remain * remain
	var weight_control: float = 2.0 * remain * t
	var weight_end: float = t * t
	return start_global * weight_start + control_global * weight_control + end_global * weight_end

## 发起一颗彗星：angle_rad 为 NAN 时在冻结角度区间内随机取初射角。
func spawn_flight(start_global: Vector2, end_global: Vector2, color: Color, angle_rad: float = NAN) -> void:
	var launch_angle: float = angle_rad
	if is_nan(launch_angle):
		launch_angle = randf_range(deg_to_rad(LAUNCH_ANGLE_MIN_DEG), deg_to_rad(LAUNCH_ANGLE_MAX_DEG))
	var flight: Flight = Flight.new()
	flight.start_global = start_global
	flight.end_global = end_global
	flight.color = color
	flight.control_global = compute_control_point(start_global, end_global, launch_angle)
	flight.elapsed = 0.0
	flight.duration = DURATION
	flights.append(flight)
	set_process(true)
	queue_redraw()

## 批量发起彗星：每个目标含 &"pos" 与 &"color"，各自独立取随机初射角。
func spawn_flights(origin_global: Vector2, targets: Array[Dictionary]) -> void:
	for target: Dictionary in targets:
		var target_pos: Vector2 = target[&"pos"]
		var target_color: Color = target[&"color"]
		spawn_flight(origin_global, target_pos, target_color)

## 取指定彗星当前所在全局坐标；越界返回 Vector2.INF。
func get_flight_position(flight_index: int) -> Vector2:
	if flight_index < 0 or flight_index >= flights.size():
		return Vector2.INF
	var flight: Flight = flights[flight_index]
	var progress: float = _compute_progress(flight)
	return compute_bezier_point(flight.start_global, flight.control_global, flight.end_global, progress)

## 当前在飞彗星数量。
func get_flight_count() -> int:
	return flights.size()

## 是否有彗星在飞。
func is_flying() -> bool:
	return not flights.is_empty()

## 清空全部彗星并停止逐帧推进。
func clear() -> void:
	flights.clear()
	set_process(false)
	queue_redraw()

#==lifecycle==
## 逐帧推进所有彗星，抵达终点者移除；无彗星时自动停帧。
## @override @delegates(_remove_arrived)
func _process(delta: float) -> void:
	if flights.is_empty():
		set_process(false)
		return
	_advance_flights(delta)
	_remove_arrived()
	queue_redraw()
	if flights.is_empty():
		set_process(false)

## 绘制全部彗星的彗尾与头部。
## @override @delegates(_draw_trail, _draw_head)
func _draw() -> void:
	var to_local: Transform2D = get_global_transform().affine_inverse()
	for flight: Flight in flights:
		var progress: float = _compute_progress(flight)
		_draw_trail(flight, progress, to_local)
		_draw_head(flight, progress, to_local)

#==atomics==
## 归一化飞行进度：原始时间比钳制后经缓动函数换算。
## @pure
func _compute_progress(flight: Flight) -> float:
	var raw: float = clamp(flight.elapsed / flight.duration, 0.0, 1.0)
	return compute_eased_progress(raw)

## 为所有彗星累加已飞行时长。
func _advance_flights(delta: float) -> void:
	for flight: Flight in flights:
		flight.elapsed += delta

## 移除已抵达终点的彗星。
func _remove_arrived() -> void:
	for flight_index in range(flights.size() - 1, -1, -1):
		if flights[flight_index].elapsed < flights[flight_index].duration:
			continue
		flights.remove_at(flight_index)

## 取指定彗星在给定钳制原始进度处的曲线全局坐标。
## @pure
func _sample_curve(flight: Flight, raw_progress: float) -> Vector2:
	var eased: float = compute_eased_progress(raw_progress)
	return compute_bezier_point(flight.start_global, flight.control_global, flight.end_global, eased)

## 绘制单颗彗星的彗尾：在进度区间内等分采样，越近头部越亮越粗。
func _draw_trail(flight: Flight, progress: float, to_local: Transform2D) -> void:
	var trail_begin: float = maxf(0.0, progress - TRAIL_FRACTION)
	for sample_index in range(TRAIL_SAMPLES):
		var ratio_from: float = float(sample_index) / float(TRAIL_SAMPLES)
		var ratio_to: float = float(sample_index + 1) / float(TRAIL_SAMPLES)
		var raw_from: float = lerpf(trail_begin, progress, ratio_from)
		var raw_to: float = lerpf(trail_begin, progress, ratio_to)
		var local_from: Vector2 = to_local * _sample_curve(flight, raw_from)
		var local_to: Vector2 = to_local * _sample_curve(flight, raw_to)
		var segment_color: Color = Color(flight.color.r, flight.color.g, flight.color.b, flight.color.a * ratio_to)
		var segment_width: float = maxf(1.0, COMET_HEAD_RADIUS * 2.0 * ratio_to)
		draw_line(local_from, local_to, segment_color, segment_width, true)

## 绘制单颗彗星的头部：外圈低透明光晕加主色圆点。
func _draw_head(flight: Flight, progress: float, to_local: Transform2D) -> void:
	var local_head: Vector2 = to_local * _sample_curve(flight, progress)
	var halo_color: Color = Color(flight.color.r, flight.color.g, flight.color.b, flight.color.a * HALO_ALPHA_FACTOR)
	draw_circle(local_head, COMET_HEAD_RADIUS * HALO_RADIUS_FACTOR, halo_color)
	draw_circle(local_head, COMET_HEAD_RADIUS, flight.color)
