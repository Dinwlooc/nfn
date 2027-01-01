## 投掷物飞行求解器：落点散射、飞行弧线控制点与随机源，从蛋插件拆出的纯逻辑件。
extends RefCounted

#==constants==
## 默认散射区域尺寸（目标卡 RenderItem 设计尺寸，238×236）
const DEFAULT_SCATTER_AREA_SIZE: Vector2 = Vector2(238.0, 236.0)
## 散射区域边缘留白（像素）
const SCATTER_AREA_MARGIN: float = 12.0
## 飞行弧线控制点横向偏移半径（屏幕像素）
const FLIGHT_ARC_OFFSET_RADIUS: float = 72.0

#==private members==
## 内置随机数生成器
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
## 随机落点偏移提供者（空则使用内置随机源）
var _landing_random_provider: Callable = Callable()
## 飞行弧线随机系数提供者（空则使用内置随机源）
var _flight_random_provider: Callable = Callable()

#==configuration seams==
## 重置内置随机源为引擎随机种子
## @side_effect
func randomize_rng() -> void:
	_rng.randomize()
## 注入内置随机数生成器种子；固定后内置随机序列可复现
## @side_effect
func set_rng_seed(seed_value: int) -> void:
	_rng.seed = seed_value
## 注入随机落点偏移提供者；传入空 Callable 恢复引擎随机源
## @side_effect
func set_landing_random_provider(provider: Callable) -> void:
	_landing_random_provider = provider
## 注入飞行弧线随机系数提供者（无参返回 float）；传入空 Callable 恢复引擎随机源
## @side_effect
func set_flight_random_provider(provider: Callable) -> void:
	_flight_random_provider = provider

#==landing==
## 采样区域内的随机散射偏移（在矩形半宽/半高内均匀随机；注入 provider 时返回偏移按矩形边界逐轴钳位）
## @side_effect
func sample_scatter_offset(scatter_area: Vector2) -> Vector2:
	var half_width: float = maxf(0.0, scatter_area.x * 0.5 - SCATTER_AREA_MARGIN)
	var half_height: float = maxf(0.0, scatter_area.y * 0.5 - SCATTER_AREA_MARGIN)
	if _landing_random_provider.is_valid():
		var provided: Variant = _landing_random_provider.call()
		if provided is Vector2:
			var provided_offset: Vector2 = provided as Vector2
			return Vector2(clampf(provided_offset.x, -half_width, half_width), clampf(provided_offset.y, -half_height, half_height))
		return Vector2.ZERO
	return Vector2(_rng.randf_range(-half_width, half_width), _rng.randf_range(-half_height, half_height))
## 计算落点：在目标区域矩形内随机取一点并限定在非负屏幕域内
## @side_effect
func resolve_final_landing_point(to_screen: Vector2, scatter_area: Vector2) -> Vector2:
	var offset_vec: Vector2 = sample_scatter_offset(scatter_area)
	var final_target: Vector2 = to_screen + offset_vec
	return Vector2(maxf(0.0, final_target.x), maxf(0.0, final_target.y))

#==flight==
## 采样飞行弧线偏移系数（钳位在 [-1.0, 1.0]）
## @side_effect
func sample_flight_offset_coeff() -> float:
	if _flight_random_provider.is_valid():
		var provided: Variant = _flight_random_provider.call()
		if provided is float or provided is int:
			return clampf(float(provided), -1.0, 1.0)
		return 0.0
	return _rng.randf_range(-1.0, 1.0)
## 计算抛射物飞行的二次贝塞尔控制点；起终点重合时返回起点坐标（防 NaN）
## @side_effect
func resolve_flight_control_point(from_screen: Vector2, to_screen: Vector2) -> Vector2:
	var delta_vec: Vector2 = to_screen - from_screen
	if delta_vec.length_squared() <= 0.0:
		return from_screen
	var dir: Vector2 = delta_vec.normalized()
	var normal: Vector2 = Vector2(-dir.y, dir.x)
	var midpoint: Vector2 = (from_screen + to_screen) * 0.5
	var coeff: float = sample_flight_offset_coeff()
	return midpoint + normal * coeff * FLIGHT_ARC_OFFSET_RADIUS
