## [点燃]专属卡面火焰粒子表现：沿宿主四周发射短时漂浮火苗与火星余烬，正反面均可见且在移动/翻转时自然滞后拖尾，不拦截鼠标输入。
extends Control

#==consts==
## 沿边发射点采样间距（像素）
const EDGE_SAMPLE_STEP: float = 10.0
## 火焰纹理宽（像素）
const FLAME_TEX_W: int = 32
## 火焰纹理高（像素）
const FLAME_TEX_H: int = 48
## 火星纹理边长（像素）
const EMBER_TEX_SIZE: int = 12
## 脉冲角速度
const PULSE_SPEED: float = 7.5
## 共享程序化火苗纹理（全实例复用）
static var _shared_flame_texture: ImageTexture = null
## 共享程序化火星纹理（全实例复用）
static var _shared_ember_texture: ImageTexture = null
## 共享加色混合材质（全实例复用）
static var _shared_add_material: CanvasItemMaterial = null
## 共享外焰颜色渐变（暗红→橙→黄→透明）
static var _shared_flame_gradient: Gradient = null
## 共享火星颜色渐变（暗红→橙→亮黄→透明）
static var _shared_ember_gradient: Gradient = null
## 共享火苗缩放曲线
static var _shared_flame_curve: Curve = null
## 共享火星缩放曲线
static var _shared_ember_curve: Curve = null

#==vars==
## 外层漂浮火苗粒子
@onready var outer_flames: CPUParticles2D = $OuterFlames
## 内层炽热火舌粒子
@onready var core_flames: CPUParticles2D = $CoreFlames
## 四散火星余烬粒子
@onready var embers: CPUParticles2D = $Embers
## 闪烁脉冲相位
var _time: float = 0.0
## 上次生成发射点时的尺寸缓存
var _last_layout_size: Vector2 = Vector2.ZERO

#==lifecycle==
## 就绪：配置共享程序化粒子资源、沿边发射点与鼠标穿透
## @override
func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ensure_shared_resources()
	_configure_emitters()
	if not resized.is_connected(_on_resized):
		resized.connect(_on_resized)
	_update_emission_layout(true)
	_start_emitters()
	set_process(true)

## 重新入树（对象池复用）：恢复发射并刷新沿边发射点
## @override
func _enter_tree() -> void:
	if not is_node_ready():
		return
	visible = true
	_update_emission_layout(true)
	_start_emitters()
	set_process(true)

## 逐帧轻微脉冲调制，增强危险闪动感
## @override
func _process(delta: float) -> void:
	_time += delta
	var flicker: float = 0.9 + 0.1 * sin(_time * PULSE_SPEED) + 0.05 * sin(_time * 19.3)
	modulate = Color(1.0, clampf(flicker, 0.84, 1.0), clampf(flicker * 0.95, 0.8, 1.0), clampf(flicker, 0.82, 1.0))

## 重置到初始状态（回池前清空活跃粒子并停止发射）
func reset() -> void:
	_time = 0.0
	modulate = Color.WHITE
	visible = true
	for emitter: CPUParticles2D in _get_emitters():
		emitter.emitting = false
		emitter.restart()
		emitter.emitting = false

#==internal==
## 尺寸变化回调：重新计算四边发射点
## @signal_listener
func _on_resized() -> void:
	_update_emission_layout(false)

## 返回全部粒子发射器
## @pure
func _get_emitters() -> Array[CPUParticles2D]:
	var result: Array[CPUParticles2D] = []
	if outer_flames:
		result.append(outer_flames)
	if core_flames:
		result.append(core_flames)
	if embers:
		result.append(embers)
	return result

## 配置三层粒子的外观、运动与加色混合参数
## @side_effect
func _configure_emitters() -> void:
	if outer_flames:
		outer_flames.texture = _shared_flame_texture
		outer_flames.material = _shared_add_material
		outer_flames.color_ramp = _shared_flame_gradient
		outer_flames.scale_amount_curve = _shared_flame_curve
		outer_flames.local_coords = false
		outer_flames.preprocess = 0.2
		outer_flames.emission_shape = CPUParticles2D.EMISSION_SHAPE_DIRECTED_POINTS
		outer_flames.spread = 38.0
		outer_flames.gravity = Vector2(0.0, -140.0)
		outer_flames.initial_velocity_min = 18.0
		outer_flames.initial_velocity_max = 52.0
		outer_flames.radial_accel_min = 12.0
		outer_flames.radial_accel_max = 30.0
		outer_flames.tangential_accel_min = -26.0
		outer_flames.tangential_accel_max = 26.0
		outer_flames.scale_amount_min = 0.42
		outer_flames.scale_amount_max = 0.78
		outer_flames.angle_min = -18.0
		outer_flames.angle_max = 18.0
	if core_flames:
		core_flames.texture = _shared_flame_texture
		core_flames.material = _shared_add_material
		core_flames.color_ramp = _shared_flame_gradient
		core_flames.scale_amount_curve = _shared_flame_curve
		core_flames.local_coords = false
		core_flames.preprocess = 0.12
		core_flames.emission_shape = CPUParticles2D.EMISSION_SHAPE_DIRECTED_POINTS
		core_flames.spread = 28.0
		core_flames.gravity = Vector2(0.0, -110.0)
		core_flames.initial_velocity_min = 10.0
		core_flames.initial_velocity_max = 32.0
		core_flames.radial_accel_min = 8.0
		core_flames.radial_accel_max = 20.0
		core_flames.tangential_accel_min = -18.0
		core_flames.tangential_accel_max = 18.0
		core_flames.scale_amount_min = 0.28
		core_flames.scale_amount_max = 0.52
		core_flames.angle_min = -12.0
		core_flames.angle_max = 12.0
	if embers:
		embers.texture = _shared_ember_texture
		embers.material = _shared_add_material
		embers.color_ramp = _shared_ember_gradient
		embers.scale_amount_curve = _shared_ember_curve
		embers.local_coords = false
		embers.preprocess = 0.2
		embers.emission_shape = CPUParticles2D.EMISSION_SHAPE_DIRECTED_POINTS
		embers.spread = 65.0
		embers.gravity = Vector2(0.0, -78.0)
		embers.initial_velocity_min = 28.0
		embers.initial_velocity_max = 88.0
		embers.radial_accel_min = 18.0
		embers.radial_accel_max = 42.0
		embers.tangential_accel_min = -45.0
		embers.tangential_accel_max = 45.0
		embers.damping_min = 22.0
		embers.damping_max = 52.0
		embers.scale_amount_min = 0.35
		embers.scale_amount_max = 0.85

## 重启并开启全部发射器
## @side_effect
func _start_emitters() -> void:
	for emitter: CPUParticles2D in _get_emitters():
		emitter.restart()
		emitter.emitting = true

## 按当前控件尺寸更新发射器中心与四边定向发射点
## @side_effect
func _update_emission_layout(force: bool) -> void:
	if size.x <= 0.0 or size.y <= 0.0:
		return
	if not force and size.is_equal_approx(_last_layout_size):
		return
	_last_layout_size = size
	var center: Vector2 = size * 0.5
	var points: PackedVector2Array = PackedVector2Array()
	var normals: PackedVector2Array = PackedVector2Array()
	var half_w: float = size.x * 0.5
	var half_h: float = size.y * 0.5
	_append_edge_samples(points, normals, Vector2(-half_w, -half_h), Vector2(half_w, -half_h), Vector2(0.0, -1.0))
	_append_edge_samples(points, normals, Vector2(-half_w, half_h), Vector2(half_w, half_h), Vector2(0.0, -0.45))
	_append_edge_samples(points, normals, Vector2(-half_w, -half_h), Vector2(-half_w, half_h), Vector2(-0.55, -0.84).normalized())
	_append_edge_samples(points, normals, Vector2(half_w, -half_h), Vector2(half_w, half_h), Vector2(0.55, -0.84).normalized())
	for emitter: CPUParticles2D in _get_emitters():
		emitter.position = center
		emitter.emission_points = points
		emitter.emission_normals = normals

## 沿一条线段按固定间距追加发射点与朝向法线
## @internal
func _append_edge_samples(points: PackedVector2Array, normals: PackedVector2Array, start: Vector2, finish: Vector2, normal: Vector2) -> void:
	var seg_len: float = start.distance_to(finish)
	var steps: int = maxi(2, int(round(seg_len / EDGE_SAMPLE_STEP)))
	for i: int in range(steps + 1):
		var t: float = float(i) / float(steps)
		points.append(start.lerp(finish, t))
		normals.append(normal)

## 初始化全实例共享的程序化纹理、材质、渐变与曲线
## @internal
static func _ensure_shared_resources() -> void:
	if _shared_flame_texture == null:
		_shared_flame_texture = _build_flame_texture()
	if _shared_ember_texture == null:
		_shared_ember_texture = _build_ember_texture()
	if _shared_add_material == null:
		_shared_add_material = CanvasItemMaterial.new()
		_shared_add_material.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	if _shared_flame_gradient == null:
		_shared_flame_gradient = Gradient.new()
		_shared_flame_gradient.offsets = PackedFloat32Array([0.0, 0.25, 0.58, 0.85, 1.0])
		_shared_flame_gradient.colors = PackedColorArray([
			Color(0.55, 0.04, 0.01, 0.85),
			Color(1.0, 0.34, 0.03, 0.96),
			Color(1.0, 0.86, 0.22, 0.92),
			Color(1.0, 0.52, 0.08, 0.38),
			Color(0.35, 0.03, 0.0, 0.0)
		])
	if _shared_ember_gradient == null:
		_shared_ember_gradient = Gradient.new()
		_shared_ember_gradient.offsets = PackedFloat32Array([0.0, 0.22, 0.55, 1.0])
		_shared_ember_gradient.colors = PackedColorArray([
			Color(0.75, 0.08, 0.02, 0.95),
			Color(1.0, 0.45, 0.06, 1.0),
			Color(1.0, 0.92, 0.38, 0.92),
			Color(0.6, 0.08, 0.0, 0.0)
		])
	if _shared_flame_curve == null:
		_shared_flame_curve = Curve.new()
		_shared_flame_curve.add_point(Vector2(0.0, 0.52))
		_shared_flame_curve.add_point(Vector2(0.2, 1.12))
		_shared_flame_curve.add_point(Vector2(0.62, 0.72))
		_shared_flame_curve.add_point(Vector2(1.0, 0.0))
	if _shared_ember_curve == null:
		_shared_ember_curve = Curve.new()
		_shared_ember_curve.add_point(Vector2(0.0, 0.95))
		_shared_ember_curve.add_point(Vector2(0.5, 0.78))
		_shared_ember_curve.add_point(Vector2(1.0, 0.0))

## 生成程序化水滴火舌纹理（上尖下圆，带柔和外晕与亮核）
## @factory
static func _build_flame_texture() -> ImageTexture:
	var image: Image = Image.create(FLAME_TEX_W, FLAME_TEX_H, false, Image.FORMAT_RGBA8)
	for y: int in range(FLAME_TEX_H):
		var v: float = (float(y) + 0.5) / float(FLAME_TEX_H)
		var half_w: float = sin(pow(clampf(v, 0.0, 1.0), 0.62) * PI) * 0.92
		var sway: float = sin(v * PI * 2.0) * 0.08 * (1.0 - v)
		for x: int in range(FLAME_TEX_W):
			var u: float = (float(x) + 0.5) / float(FLAME_TEX_W) * 2.0 - 1.0 - sway
			var edge_dist: float = absf(u) / maxf(half_w, 0.001)
			var body: float = clampf(1.0 - edge_dist, 0.0, 1.0)
			var alpha: float = pow(body, 1.65) * clampf(sin(v * PI), 0.0, 1.0)
			var core: float = pow(body, 3.2) * pow(v, 0.5)
			var brightness: float = clampf(0.75 + 0.25 * core, 0.0, 1.0)
			image.set_pixel(x, y, Color(brightness, brightness, brightness, clampf(alpha, 0.0, 1.0)))
	return ImageTexture.create_from_image(image)

## 生成程序化火星余烬纹理（亮核径向衰减）
## @factory
static func _build_ember_texture() -> ImageTexture:
	var image: Image = Image.create(EMBER_TEX_SIZE, EMBER_TEX_SIZE, false, Image.FORMAT_RGBA8)
	for y: int in range(EMBER_TEX_SIZE):
		var vy: float = (float(y) + 0.5) / float(EMBER_TEX_SIZE) * 2.0 - 1.0
		for x: int in range(EMBER_TEX_SIZE):
			var vx: float = (float(x) + 0.5) / float(EMBER_TEX_SIZE) * 2.0 - 1.0
			var dist: float = sqrt(vx * vx + vy * vy)
			var alpha: float = pow(clampf(1.0 - dist, 0.0, 1.0), 2.2)
			image.set_pixel(x, y, Color(1.0, 1.0, 1.0, alpha))
	return ImageTexture.create_from_image(image)
