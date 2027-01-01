## 守区拼点胜负冲击表现模块：承载顶/次牌辉光框、扫光、胜者徽记、败者暗化遮罩、速度线粒子与胜负牌位移。
extends Control

#==consts==
## 胜者辉光金色
const WINNER_GLOW_COLOR: Color = Color(1.0, 0.86, 0.42, 1.0)
## 平局辉光白色
const TIE_GLOW_COLOR: Color = Color(0.95, 0.97, 1.0, 1.0)
## 扫光峰值颜色
const SWEEP_COLOR: Color = Color(1.35, 1.15, 0.6, 0.95)
## 败者暗化遮罩基准色（alpha 由补间控制）
const DIM_VEIL_COLOR: Color = Color(0.02, 0.03, 0.06, 0.0)
## 败者暗化峰值透明度
const DIM_VEIL_PEAK_ALPHA: float = 0.45
## 胜者徽记起始缩放
const VICTOR_CREST_START_SCALE: Vector2 = Vector2(0.4, 0.4)
## 辉光淡入时长（秒）
const GLOW_FADE_IN_TIME: float = 0.12
## 胜者徽记延迟出现时间（秒）
const VICTOR_CREST_DELAY: float = 0.16
## 败者暗化渐强时长（秒）
const DIM_VEIL_FADE_IN_TIME: float = 0.25
## 扫光与徽记缩放时长（秒）
const SWEEP_AND_CREST_TIME: float = 0.28
## 整体淡出起始延迟（秒）
const FADE_OUT_DELAY: float = 0.90
## 整体淡出时长（秒，0.90 + 0.40 = 1.30s）
const FADE_OUT_TIME: float = 0.40
## 顶层冲击节点路径
const PATH_TOP_IMPACT: NodePath = ^"TopImpact"
## 次层冲击节点路径
const PATH_SECOND_IMPACT: NodePath = ^"SecondImpact"
## 辉光框节点路径
const PATH_EDGE_GLOW: NodePath = ^"EdgeGlow"
## 扫光多边形节点路径
const PATH_SWEEP: NodePath = ^"Sweep"
## 胜者徽记节点路径
const PATH_VICTOR_CREST: NodePath = ^"VictorCrest"
## 败者暗化遮罩节点路径
const PATH_DIM_VEIL: NodePath = ^"DimVeil"
## 顶层速度线粒子节点路径
const PATH_TOP_SPEED_LINES: NodePath = ^"TopSpeedLines"
## 次层速度线粒子节点路径
const PATH_SECOND_SPEED_LINES: NodePath = ^"SecondSpeedLines"
## 胜者牌上浮距离（像素）
const WINNER_RISE: float = 18.0
## 败者牌下沉距离（像素）
const LOSER_SINK: float = 18.0
## 胜负牌位移时长（秒）
const CARD_MOVE_TIME: float = 0.30
## 单侧速度线粒子数量
const SPEED_LINE_AMOUNT: int = 28
## 速度线粒子寿命（秒）
const SPEED_LINE_LIFETIME: float = 0.45
## 速度线初速度下限（像素/秒）
const SPEED_LINE_SPEED_MIN: float = 70.0
## 速度线初速度上限（像素/秒）
const SPEED_LINE_SPEED_MAX: float = 150.0
## 速度线扩散角（度）
const SPEED_LINE_SPREAD: float = 12.0
## 胜者侧速度线颜色
const SPEED_LINE_WINNER_COLOR: Color = Color(1.0, 0.86, 0.45, 0.9)
## 败者侧速度线颜色
const SPEED_LINE_LOSER_COLOR: Color = Color(0.55, 0.85, 1.0, 0.85)

#==vars==
## 顶层牌冲击容器
@onready var _top_impact: Control = get_node_or_null(PATH_TOP_IMPACT) as Control
## 次层牌冲击容器
@onready var _second_impact: Control = get_node_or_null(PATH_SECOND_IMPACT) as Control
## 顶层速度线粒子
@onready var _top_speed_lines: GPUParticles2D = get_node_or_null(PATH_TOP_SPEED_LINES) as GPUParticles2D
## 次层速度线粒子
@onready var _second_speed_lines: GPUParticles2D = get_node_or_null(PATH_SECOND_SPEED_LINES) as GPUParticles2D
## 顶层牌节点（速度线发射中心与位移对象）
var _top_card: Control = null
## 次层牌节点（速度线发射中心与位移对象）
var _second_card: Control = null
## 顶层牌基准全局位置
var _top_card_base: Vector2 = Vector2.ZERO
## 次层牌基准全局位置
var _second_card_base: Vector2 = Vector2.ZERO
## 胜负牌位移是否生效中
var _card_motion_active: bool = false
## 速度线共享纹理（惰性生成）
var _speed_line_texture: ImageTexture = null

#==lifecycle==
## 就绪：复位全部冲击状态并保持默认隐藏。
## @override @delegates(reset_impact)
func _ready() -> void:
	reset_impact()

#==public==
## 设置顶层与次层牌冲击容器的屏幕矩形（贴合对应牌面），并同步速度线发射器位置与发射盒范围。
## @delegates(_ensure_nodes)
func set_card_rects(top_rect: Rect2, second_rect: Rect2) -> void:
	_ensure_nodes()
	if _top_impact != null:
		_top_impact.position = top_rect.position
		_top_impact.size = top_rect.size
	if _second_impact != null:
		_second_impact.position = second_rect.position
		_second_impact.size = second_rect.size
	_place_speed_lines(_top_speed_lines, top_rect)
	_place_speed_lines(_second_speed_lines, second_rect)
## 绑定顶层与次层真实牌节点并快照各自基准 global_position（同节点重复调用保留基准，换节点先恢复旧基准）。
## @delegates(_rebind_card)
func set_card_targets(top_card: Control, second_card: Control) -> void:
	_top_card_base = _rebind_card(_top_card, _top_card_base, top_card)
	_top_card = top_card if is_instance_valid(top_card) else null
	_second_card_base = _rebind_card(_second_card, _second_card_base, second_card)
	_second_card = second_card if is_instance_valid(second_card) else null
## 胜负牌位移是否生效中。
func is_card_motion_active() -> bool:
	return _card_motion_active
## 复位全部冲击属性与可见性（不改动卡片矩形），停止粒子并把已绑定的牌恢复到基准位置。
## @delegates(_ensure_nodes)
func reset_impact() -> void:
	_ensure_nodes()
	visible = false
	scale = Vector2.ONE
	rotation = 0.0
	modulate = Color.WHITE
	_stop_speed_lines()
	_reset_side_impact(_top_impact)
	_reset_side_impact(_second_impact)
	_restore_bound_cards()
	_card_motion_active = false
## 清空冲击状态：可选恢复牌位（布局接管时传 false 只解绑不回写），再复位牌矩形、牌基准与全部冲击属性。
## @delegates(reset_impact)
func clear(restore_cards: bool = true) -> void:
	_ensure_nodes()
	if restore_cards:
		_restore_bound_cards()
	_top_card = null
	_second_card = null
	_top_card_base = Vector2.ZERO
	_second_card_base = Vector2.ZERO
	if _top_impact != null:
		_top_impact.position = Vector2.ZERO
		_top_impact.size = Vector2.ZERO
	if _second_impact != null:
		_second_impact.position = Vector2.ZERO
		_second_impact.size = Vector2.ZERO
	reset_impact()

#==assembly==
## 向传入补间追加拼点胜负/平局冲击动画（含速度线粒子与胜负牌位移），并在 1.30s 终态隐藏视觉与粒子但不恢复牌位。
static func do_duel_effect(tween: Tween, impact: Control, duel_result: int) -> void:
	var top_impact: Control = impact.get_node_or_null(PATH_TOP_IMPACT) as Control
	var second_impact: Control = impact.get_node_or_null(PATH_SECOND_IMPACT) as Control
	impact.visible = true
	impact.scale = Vector2.ONE
	impact.rotation = 0.0
	impact.modulate = Color.WHITE
	tween.set_parallel(true)
	match duel_result:
		DuelCommand.Context.Result.A_WIN:
			_assemble_winner_impact(tween, top_impact)
			_assemble_loser_impact(tween, second_impact)
		DuelCommand.Context.Result.B_WIN:
			_assemble_winner_impact(tween, second_impact)
			_assemble_loser_impact(tween, top_impact)
		_:
			_assemble_tie_impact(tween, top_impact)
			_assemble_tie_impact(tween, second_impact)
	impact.call(&"_start_duel_motion", tween, duel_result)
	tween.chain().tween_callback(Callable(impact, &"_complete_duel_effect"))

#==internal==
## 确保顶/次牌冲击容器与速度线粒子引用就绪（兼容入树前立即调用）。
## @internal
func _ensure_nodes() -> void:
	if _top_impact == null:
		_top_impact = get_node_or_null(PATH_TOP_IMPACT) as Control
	if _second_impact == null:
		_second_impact = get_node_or_null(PATH_SECOND_IMPACT) as Control
	if _top_speed_lines == null:
		_top_speed_lines = get_node_or_null(PATH_TOP_SPEED_LINES) as GPUParticles2D
	if _second_speed_lines == null:
		_second_speed_lines = get_node_or_null(PATH_SECOND_SPEED_LINES) as GPUParticles2D
## 重新绑定单张牌并返回其基准位置（同节点保留基准；换节点先恢复旧基准再快照；空节点清理）。
## @internal
func _rebind_card(current_card: Control, current_base: Vector2, next_card: Control) -> Vector2:
	var keep_base: bool = is_instance_valid(next_card) and is_instance_valid(current_card) and next_card == current_card
	if keep_base:
		return current_base
	_restore_card(current_card, current_base)
	if not is_instance_valid(next_card):
		return Vector2.ZERO
	return next_card.global_position
## 把已绑定牌恢复到基准位置（牌有效且仍在树内才写）。
## @internal
func _restore_bound_cards() -> void:
	_restore_card(_top_card, _top_card_base)
	_restore_card(_second_card, _second_card_base)
## 恢复单张牌到基准位置（牌有效且仍在树内才写）。
## @internal
func _restore_card(card: Control, base: Vector2) -> void:
	if not is_instance_valid(card):
		return
	if not card.is_inside_tree():
		return
	card.global_position = base
## 同步单个速度线发射器位置与发射盒半范围（矩形为空则发射盒归零）。
## @internal
func _place_speed_lines(speed_lines: GPUParticles2D, rect: Rect2) -> void:
	if speed_lines == null:
		return
	speed_lines.global_position = rect.get_center()
	var material: ParticleProcessMaterial = _ensure_process_material(speed_lines)
	if material == null:
		return
	var has_area: bool = rect.size.x > 0.0 and rect.size.y > 0.0
	if not has_area:
		material.emission_box_extents = Vector3.ZERO
		return
	material.emission_box_extents = Vector3(rect.size.x * 0.5, rect.size.y * 0.5, 0.0)
## 确保发射器的粒子处理材质就绪（惰性创建）。
## @internal
func _ensure_process_material(speed_lines: GPUParticles2D) -> ParticleProcessMaterial:
	if speed_lines == null:
		return null
	var material: ParticleProcessMaterial = speed_lines.process_material as ParticleProcessMaterial
	if material == null:
		material = ParticleProcessMaterial.new()
		speed_lines.process_material = material
	return material
## 惰性配置速度线发射器（一次性爆发、条纹纹理、方形发射盒、上下方向与胜负配色）。
## @internal
func _ensure_particles(speed_lines: GPUParticles2D, is_winner: bool) -> void:
	if speed_lines == null:
		return
	var material: ParticleProcessMaterial = _ensure_process_material(speed_lines)
	if material == null:
		return
	speed_lines.one_shot = true
	speed_lines.explosiveness = 1.0
	speed_lines.amount = SPEED_LINE_AMOUNT
	speed_lines.lifetime = SPEED_LINE_LIFETIME
	speed_lines.texture = _ensure_speed_line_texture()
	material.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	material.gravity = Vector3.ZERO
	material.spread = SPEED_LINE_SPREAD
	material.initial_velocity_min = SPEED_LINE_SPEED_MIN
	material.initial_velocity_max = SPEED_LINE_SPEED_MAX
	material.scale_min = 0.6
	material.scale_max = 1.2
	material.direction = Vector3(0.0, -1.0, 0.0) if is_winner else Vector3(0.0, 1.0, 0.0)
	speed_lines.modulate = SPEED_LINE_WINNER_COLOR if is_winner else SPEED_LINE_LOSER_COLOR
## 惰性获取速度线共享纹理。
## @internal
func _ensure_speed_line_texture() -> ImageTexture:
	if _speed_line_texture == null:
		_speed_line_texture = _build_speed_line_texture()
	return _speed_line_texture
## 闪现单个速度线发射器（胜者向上、败者向下）。
## @internal
func _fire_speed_lines(speed_lines: GPUParticles2D, is_winner: bool) -> void:
	if speed_lines == null:
		return
	_ensure_particles(speed_lines, is_winner)
	speed_lines.visible = true
	speed_lines.emitting = true
	speed_lines.restart()
## 停止并隐藏两侧速度线发射器。
## @internal
func _stop_speed_lines() -> void:
	_stop_speed_line_emitter(_top_speed_lines)
	_stop_speed_line_emitter(_second_speed_lines)
## 停止并隐藏单个速度线发射器。
## @internal
func _stop_speed_line_emitter(speed_lines: GPUParticles2D) -> void:
	if speed_lines == null:
		return
	speed_lines.emitting = false
	speed_lines.visible = false
## 启动速度线粒子与胜负牌位移，并安排 0.90s 停止粒子（不恢复牌位）。
## @internal
func _start_duel_motion(tween: Tween, duel_result: int) -> void:
	_ensure_nodes()
	_restore_bound_cards()
	_card_motion_active = false
	var is_a_win: bool = duel_result == DuelCommand.Context.Result.A_WIN
	var is_b_win: bool = duel_result == DuelCommand.Context.Result.B_WIN
	var is_decision: bool = is_a_win or is_b_win
	if not is_decision:
		_stop_speed_lines()
		return
	var top_is_winner: bool = is_a_win
	_fire_speed_lines(_top_speed_lines, top_is_winner)
	_fire_speed_lines(_second_speed_lines, not top_is_winner)
	_card_motion_active = true
	_tween_card(_top_card, _top_card_base, -WINNER_RISE if top_is_winner else LOSER_SINK, tween)
	_tween_card(_second_card, _second_card_base, LOSER_SINK if top_is_winner else -WINNER_RISE, tween)
	tween.tween_callback(Callable(self, &"_stop_speed_lines")).set_delay(FADE_OUT_DELAY)
## 把单张牌从基准位置补间到基准±位移（到位后持续保持）。
## @internal
func _tween_card(card: Control, base: Vector2, offset_y: float, tween: Tween) -> void:
	if not is_instance_valid(card):
		return
	if not card.is_inside_tree():
		return
	card.global_position = base
	tween.tween_property(card, ^"global_position:y", base.y + offset_y, CARD_MOVE_TIME) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
## 拼点效果终态：复位/隐藏视觉与粒子，保留胜负牌位移与运动标记。
## @internal
func _complete_duel_effect() -> void:
	_ensure_nodes()
	_stop_speed_lines()
	visible = false
	scale = Vector2.ONE
	rotation = 0.0
	modulate = Color.WHITE
	_reset_side_impact(_top_impact)
	_reset_side_impact(_second_impact)
## 构建竖向白色速度线纹理（宽4高28，中间亮两端透明）。
## @internal @pure
static func _build_speed_line_texture() -> ImageTexture:
	var width: int = 4
	var height: int = 28
	var image: Image = Image.create(width, height, false, Image.FORMAT_RGBA8)
	var half_width: float = float(width - 1) * 0.5
	var half_height: float = float(height - 1) * 0.5
	for y: int in range(height):
		var vertical_alpha: float = 1.0 - absf(float(y) - half_height) / half_height
		for x: int in range(width):
			var horizontal_alpha: float = 0.35 + 0.65 * (1.0 - absf(float(x) - half_width) / half_width)
			image.set_pixel(x, y, Color(1.0, 1.0, 1.0, clampf(vertical_alpha * horizontal_alpha, 0.0, 1.0)))
	return ImageTexture.create_from_image(image)
## 装配胜者侧冲击：金色辉光淡入→扫光掠过→延迟弹出胜者徽记→0.90s 起整体淡出。
## @internal
static func _assemble_winner_impact(tween: Tween, side_impact: Control) -> void:
	if side_impact == null:
		return
	_reset_side_impact(side_impact)
	side_impact.visible = true
	var edge_glow: NinePatchRect = side_impact.get_node_or_null(PATH_EDGE_GLOW) as NinePatchRect
	var sweep: Polygon2D = side_impact.get_node_or_null(PATH_SWEEP) as Polygon2D
	var victor_crest: TextureRect = side_impact.get_node_or_null(PATH_VICTOR_CREST) as TextureRect
	if edge_glow != null:
		edge_glow.visible = true
		edge_glow.modulate = Color(WINNER_GLOW_COLOR.r, WINNER_GLOW_COLOR.g, WINNER_GLOW_COLOR.b, 0.0)
		tween.tween_property(edge_glow, ^"modulate:a", 1.0, GLOW_FADE_IN_TIME)
		tween.tween_property(edge_glow, ^"modulate:a", 0.0, FADE_OUT_TIME).set_delay(FADE_OUT_DELAY)
	if sweep != null:
		var x_bounds: Vector2 = _compute_sweep_x_bounds(sweep)
		var start_x: float = -x_bounds.y
		var end_x: float = side_impact.size.x - x_bounds.x
		sweep.visible = true
		sweep.modulate = SWEEP_COLOR
		sweep.position = Vector2(start_x, 0.0)
		tween.tween_property(sweep, ^"position:x", end_x, SWEEP_AND_CREST_TIME) \
			.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tween.tween_property(sweep, ^"modulate:a", 0.0, FADE_OUT_TIME).set_delay(FADE_OUT_DELAY)
	if victor_crest != null:
		victor_crest.visible = true
		victor_crest.pivot_offset = victor_crest.size * 0.5
		victor_crest.scale = VICTOR_CREST_START_SCALE
		victor_crest.modulate = Color(WINNER_GLOW_COLOR.r, WINNER_GLOW_COLOR.g, WINNER_GLOW_COLOR.b, 0.0)
		tween.tween_property(victor_crest, ^"modulate:a", 1.0, GLOW_FADE_IN_TIME).set_delay(VICTOR_CREST_DELAY)
		tween.tween_property(victor_crest, ^"scale", Vector2.ONE, SWEEP_AND_CREST_TIME) \
			.set_delay(VICTOR_CREST_DELAY).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tween.tween_property(victor_crest, ^"modulate:a", 0.0, FADE_OUT_TIME).set_delay(FADE_OUT_DELAY)
## 装配败者侧冲击：暗化遮罩 0.25s 升至 0.45，0.90s 起淡出至 0。
## @internal
static func _assemble_loser_impact(tween: Tween, side_impact: Control) -> void:
	if side_impact == null:
		return
	_reset_side_impact(side_impact)
	side_impact.visible = true
	var dim_veil: ColorRect = side_impact.get_node_or_null(PATH_DIM_VEIL) as ColorRect
	if dim_veil != null:
		dim_veil.visible = true
		dim_veil.modulate = Color.WHITE
		dim_veil.color = Color(DIM_VEIL_COLOR.r, DIM_VEIL_COLOR.g, DIM_VEIL_COLOR.b, 0.0)
		tween.tween_property(dim_veil, ^"color:a", DIM_VEIL_PEAK_ALPHA, DIM_VEIL_FADE_IN_TIME)
		tween.tween_property(dim_veil, ^"color:a", 0.0, FADE_OUT_TIME).set_delay(FADE_OUT_DELAY)
## 装配平局侧冲击：仅白金辉光 0.12s 淡入，0.90s 起淡出。
## @internal
static func _assemble_tie_impact(tween: Tween, side_impact: Control) -> void:
	if side_impact == null:
		return
	_reset_side_impact(side_impact)
	side_impact.visible = true
	var edge_glow: NinePatchRect = side_impact.get_node_or_null(PATH_EDGE_GLOW) as NinePatchRect
	if edge_glow != null:
		edge_glow.visible = true
		edge_glow.modulate = Color(TIE_GLOW_COLOR.r, TIE_GLOW_COLOR.g, TIE_GLOW_COLOR.b, 0.0)
		tween.tween_property(edge_glow, ^"modulate:a", 1.0, GLOW_FADE_IN_TIME)
		tween.tween_property(edge_glow, ^"modulate:a", 0.0, FADE_OUT_TIME).set_delay(FADE_OUT_DELAY)
## 复位单侧冲击容器及其全部子节点属性。
## @internal
static func _reset_side_impact(side_impact: Control) -> void:
	if side_impact == null:
		return
	side_impact.visible = false
	side_impact.scale = Vector2.ONE
	side_impact.rotation = 0.0
	side_impact.modulate = Color.WHITE
	var edge_glow: NinePatchRect = side_impact.get_node_or_null(PATH_EDGE_GLOW) as NinePatchRect
	if edge_glow != null:
		edge_glow.visible = false
		edge_glow.scale = Vector2.ONE
		edge_glow.rotation = 0.0
		edge_glow.modulate = Color(1.0, 1.0, 1.0, 0.0)
	var sweep: Polygon2D = side_impact.get_node_or_null(PATH_SWEEP) as Polygon2D
	if sweep != null:
		sweep.visible = false
		sweep.scale = Vector2.ONE
		sweep.rotation = 0.0
		sweep.position = Vector2.ZERO
		sweep.modulate = Color(1.0, 1.0, 1.0, 0.0)
	var victor_crest: TextureRect = side_impact.get_node_or_null(PATH_VICTOR_CREST) as TextureRect
	if victor_crest != null:
		victor_crest.visible = false
		victor_crest.scale = Vector2.ONE
		victor_crest.rotation = 0.0
		victor_crest.modulate = Color(1.0, 1.0, 1.0, 0.0)
	var dim_veil: ColorRect = side_impact.get_node_or_null(PATH_DIM_VEIL) as ColorRect
	if dim_veil != null:
		dim_veil.visible = false
		dim_veil.scale = Vector2.ONE
		dim_veil.rotation = 0.0
		dim_veil.modulate = Color.WHITE
		dim_veil.color = Color(DIM_VEIL_COLOR.r, DIM_VEIL_COLOR.g, DIM_VEIL_COLOR.b, 0.0)
## 计算扫光多边形局部 X 轴包围区间（x=最小 X，y=最大 X）。
## @pure
static func _compute_sweep_x_bounds(sweep: Polygon2D) -> Vector2:
	var poly: PackedVector2Array = sweep.polygon
	if poly.is_empty():
		return Vector2.ZERO
	var min_x: float = poly[0].x
	var max_x: float = poly[0].x
	for pt: Vector2 in poly:
		min_x = minf(min_x, pt.x)
		max_x = maxf(max_x, pt.x)
	return Vector2(min_x, max_x)
