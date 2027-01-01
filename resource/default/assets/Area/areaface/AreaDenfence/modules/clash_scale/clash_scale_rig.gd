## 守区拼点天平模块：显示左右对抗威力与倾角，并演出“淡入—示数抖动变色—重力下砸—杠杆平衡”。
extends Control

#==consts==
## 本地玩家威力图标高亮色（金）
const COLOR_LOCAL_PLAYER: Color = Color(1.0, 0.84, 0.42, 1.0)
## 其他玩家威力图标高亮色（青）
const COLOR_OTHER_PLAYER: Color = Color(0.55, 0.85, 1.0, 1.0)
## 拼点期威力相对卡面值增加时的示数色（绿）
const COLOR_POWER_GAIN: Color = Color(0.45, 1.35, 0.55, 1.0)
## 拼点期威力相对卡面值减少时的示数色（红）
const COLOR_POWER_LOSS: Color = Color(1.35, 0.45, 0.45, 1.0)
## 非平局天平最小倾角（度）
const TILT_MIN_DEG: float = 30.0
## 天平最大倾角（度）
const TILT_MAX_DEG: float = 60.0
## 达到最大倾角所需的威力差
const TILT_MAX_DIFF: int = 6
## 天平倾斜补间参考时长（秒）
const TILT_DURATION: float = 0.45
## 演出淡入时长（秒）
const FADE_IN_TIME: float = 0.25
## 示数抖动换值时长时间（秒）
const SHAKE_TIME: float = 0.30
## 威压球下砸时长（秒）
const DROP_TIME: float = 0.35
## 杠杆缓动到平衡时长（秒）
const SETTLE_TIME: float = 0.55
## 两球悬停在托盘上方的垂直偏移（像素）
const BALL_HOVER_OFFSET_Y: float = -18.0
## 示数抖动水平振幅（像素）
const SHAKE_AMPLITUDE: float = 2.0
## 杠杆阻尼衰减系数
const LEVER_DAMPING: float = 3.2
## 杠杆阻尼角频率（3π/2，使 f(1)=1 且约 12% 过冲）
const LEVER_FREQ: float = 1.5 * PI
## 节点基准位置元数据键
const META_BASE_POS: StringName = &"base_pos"

#==record==
## 单侧威力球条目：图标、示数及其基准坐标（仅演出装配阶段内部传递）。
## @record
class _BallSide:
	var icon: TextureRect
	var label: Label
	var rest_icon: Vector2
	var rest_label: Vector2
	func _init(p_icon: TextureRect, p_label: Label, p_rest_icon: Vector2, p_rest_label: Vector2) -> void:
		icon = p_icon
		label = p_label
		rest_icon = p_rest_icon
		rest_label = p_rest_label

#==vars==
var _pivot: Polygon2D = null
var _beam: Control = null
var _left_power_icon: TextureRect = null
var _left_power_number: Label = null
var _right_power_icon: TextureRect = null
var _right_power_number: Label = null
var _animating: bool = false
var _revealed: bool = false

#==lifecycle==
## 就绪：缓存节点引用并记录球体基准位置。
## @override
func _ready() -> void:
	_ensure_nodes()

#==pure==
## 根据拼点胜负、威力差与左盘归属计算横梁目标倾角（弧度，重侧下沉：右重为正、左重为负，平局为 0）。
## @pure
static func compute_balance_tilt(duel_result: int, duel_diff: int, left_is_top: bool) -> float:
	if duel_diff <= 0:
		return 0.0
	var ratio: float = float(duel_diff - 1) / float(TILT_MAX_DIFF - 1)
	var deg: float = clampf(lerpf(TILT_MIN_DEG, TILT_MAX_DEG, ratio), TILT_MIN_DEG, TILT_MAX_DEG)
	var rad: float = deg_to_rad(deg)
	match duel_result:
		DuelCommand.Context.Result.A_WIN:
			return -rad if left_is_top else rad
		DuelCommand.Context.Result.B_WIN:
			return rad if left_is_top else -rad
	return 0.0
## 计算整段天平演出的总时长（秒）。
## @pure
static func compute_show_duration(has_power_delta: bool) -> float:
	return FADE_IN_TIME + (SHAKE_TIME if has_power_delta else 0.0) + DROP_TIME + SETTLE_TIME
## 获取当前横梁倾角（弧度）。
func get_beam_angle() -> float:
	_ensure_nodes()
	if _beam == null:
		return 0.0
	return _beam.rotation
## 当前是否正在播放天平演出。
func is_animating() -> bool:
	return _animating

#==public==
## 填充左右盘威力数值、归属图标着色与悬浮提示文本（不触发动画；动画中不改示数与球位）。
## @side_effect
func apply_state(primary_power: int, secondary_power: int, _duel_result: int, _duel_diff: int, left_is_top: bool, left_is_local: bool, right_is_local: bool, tip_text: String, primary_face_power: int = -1, secondary_face_power: int = -1) -> void:
	_ensure_nodes()
	tooltip_text = tip_text
	if _left_power_icon != null:
		_left_power_icon.modulate = COLOR_LOCAL_PLAYER if left_is_local else COLOR_OTHER_PLAYER
	if _right_power_icon != null:
		_right_power_icon.modulate = COLOR_LOCAL_PLAYER if right_is_local else COLOR_OTHER_PLAYER
	if _animating:
		return
	var left_power: int = primary_power if left_is_top else secondary_power
	var right_power: int = secondary_power if left_is_top else primary_power
	var left_face: int = primary_face_power if left_is_top else secondary_face_power
	var right_face: int = secondary_face_power if left_is_top else primary_face_power
	_apply_power_value(_left_power_number, left_power, left_face)
	_apply_power_value(_right_power_number, right_power, right_face)
	_reset_ball_positions()
## 直接设置横梁倾角（弧度，用于静默写入或重置）；可见时标记天平已显露。
func set_beam_angle(angle: float) -> void:
	_ensure_nodes()
	if _beam != null:
		_apply_tilt(_beam, angle)
	if visible:
		_revealed = true
## 中止演出：清动画标记并把两球复位到基准位置、示数复位白色（不隐藏）。
## @side_effect
func cancel_animation() -> void:
	_ensure_nodes()
	_animating = false
	modulate = Color.WHITE
	_reset_ball_positions()
	if _left_power_number != null:
		_left_power_number.modulate = Color.WHITE
	if _right_power_number != null:
		_right_power_number.modulate = Color.WHITE
## 隐藏天平、归零横梁倾角、重置显露状态、清空数字与悬浮提示并中止演出。
## @side_effect
func clear() -> void:
	_ensure_nodes()
	visible = false
	_revealed = false
	tooltip_text = ""
	set_beam_angle(0.0)
	if _left_power_number != null:
		_left_power_number.text = ""
		_left_power_number.modulate = Color.WHITE
	if _right_power_number != null:
		_right_power_number.text = ""
		_right_power_number.modulate = Color.WHITE
	if _left_power_icon != null:
		_left_power_icon.modulate = Color.WHITE
	if _right_power_icon != null:
		_right_power_icon.modulate = Color.WHITE
	cancel_animation()

#==assembly==
## 装配整段天平演出：首现淡入/后续弹起回正→示数抖动变色→无阻尼重力下砸→杠杆阻尼平衡。
## @atomic
static func do_duel_show(tween: Tween, rig: Control, left_face_power: int, right_face_power: int, left_duel_power: int, right_duel_power: int, target_angle: float) -> void:
	var beam: Control = rig.get_node_or_null(^"Beam") as Control
	var left_side: _BallSide = _resolve_ball_side(rig, "Left")
	var right_side: _BallSide = _resolve_ball_side(rig, "Right")
	if beam == null or left_side == null or right_side == null:
		return
	var was_revealed: bool = bool(rig.call(&"_begin_show"))
	if not was_revealed:
		_apply_tilt(beam, 0.0)
	var left_face_value: int = left_duel_power if left_face_power < 0 else left_face_power
	var right_face_value: int = right_duel_power if right_face_power < 0 else right_face_power
	_place_ball(left_side, left_face_value, not was_revealed)
	_place_ball(right_side, right_face_value, not was_revealed)
	_append_intro_phase(tween, rig, beam, left_side, right_side, was_revealed)
	var left_delta: int = _compute_delta(left_face_value, left_duel_power)
	var right_delta: int = _compute_delta(right_face_value, right_duel_power)
	if left_delta != 0 or right_delta != 0:
		tween.set_parallel(true)
		tween.chain()
		if left_delta != 0:
			tween.tween_method(_shake_step.bind(left_side, left_duel_power, _power_delta_color(left_delta)), 0.0, 1.0, SHAKE_TIME)
		if right_delta != 0:
			tween.tween_method(_shake_step.bind(right_side, right_duel_power, _power_delta_color(right_delta)), 0.0, 1.0, SHAKE_TIME)
		tween.set_parallel(false)
		tween.tween_callback(_snap_balls_x.bind(left_side, right_side))
	tween.set_parallel(true)
	tween.chain()
	tween.tween_method(_drop_step.bind(left_side), 0.0, 1.0, DROP_TIME)
	tween.tween_method(_drop_step.bind(right_side), 0.0, 1.0, DROP_TIME)
	tween.set_parallel(false)
	tween.chain()
	tween.tween_method(_lever_step.bind(beam, target_angle), 0.0, 1.0, SETTLE_TIME)
	tween.tween_callback(Callable(rig, &"_on_duel_show_finished"))

#==internal==
## 进入演出首帧：置动画标记、按首现状态初始化透明度并标记已显露；返回此前是否已显露。
## @internal
func _begin_show() -> bool:
	var was_revealed: bool = _revealed
	_revealed = true
	_animating = true
	if not was_revealed:
		modulate = Color(1.0, 1.0, 1.0, 0.0)
		return false
	modulate = Color.WHITE
	return true
## 演出结束回调：清除动画标记。
## @internal
func _on_duel_show_finished() -> void:
	_animating = false
## 解析并缓存节点引用，首次记录球体基准位置。
## @internal
func _ensure_nodes() -> void:
	if _pivot == null:
		_pivot = get_node_or_null(^"Pivot") as Polygon2D
	if _beam == null:
		_beam = get_node_or_null(^"Beam") as Control
	if _left_power_icon == null:
		_left_power_icon = get_node_or_null(^"Beam/LeftPan/LeftPowerIcon") as TextureRect
		if _left_power_icon != null:
			_get_base_pos(_left_power_icon)
	if _left_power_number == null:
		_left_power_number = get_node_or_null(^"Beam/LeftPan/LeftPowerNumber") as Label
		if _left_power_number != null:
			_get_base_pos(_left_power_number)
	if _right_power_icon == null:
		_right_power_icon = get_node_or_null(^"Beam/RightPan/RightPowerIcon") as TextureRect
		if _right_power_icon != null:
			_get_base_pos(_right_power_icon)
	if _right_power_number == null:
		_right_power_number = get_node_or_null(^"Beam/RightPan/RightPowerNumber") as Label
		if _right_power_number != null:
			_get_base_pos(_right_power_number)
## 写入单侧示数文本与增减色（face 为负视为无增减）。
## @internal
func _apply_power_value(label: Label, power: int, face_power: int) -> void:
	if label == null:
		return
	label.text = str(power)
	label.modulate = _resolve_power_color(power, face_power)
## 把两球复位到基准位置。
## @internal
func _reset_ball_positions() -> void:
	if _left_power_icon != null:
		_left_power_icon.position = _get_base_pos(_left_power_icon)
	if _left_power_number != null:
		_left_power_number.position = _get_base_pos(_left_power_number)
	if _right_power_icon != null:
		_right_power_icon.position = _get_base_pos(_right_power_icon)
	if _right_power_number != null:
		_right_power_number.position = _get_base_pos(_right_power_number)
## 读取并首次记录节点基准位置。
## @internal
static func _get_base_pos(node: Control) -> Vector2:
	if node.has_meta(META_BASE_POS):
		var stored: Vector2 = node.get_meta(META_BASE_POS)
		return stored
	node.set_meta(META_BASE_POS, node.position)
	return node.position
## 解析单侧威力球节点与基准坐标。
## @internal
static func _resolve_ball_side(rig: Control, prefix: String) -> _BallSide:
	if rig == null:
		return null
	var pan_path: String = "Beam/%sPan/" % prefix
	var icon: TextureRect = rig.get_node_or_null(NodePath(pan_path + prefix + "PowerIcon")) as TextureRect
	var label: Label = rig.get_node_or_null(NodePath(pan_path + prefix + "PowerNumber")) as Label
	if icon == null or label == null:
		return null
	return _BallSide.new(icon, label, _get_base_pos(icon), _get_base_pos(label))
## 装配首段演出：首现淡入；已显露则两球从静置弹起同时横梁回正。
## @internal
static func _append_intro_phase(tween: Tween, rig: Control, beam: Control, left_side: _BallSide, right_side: _BallSide, was_revealed: bool) -> void:
	if not was_revealed:
		tween.set_parallel(false)
		tween.tween_property(rig, ^"modulate:a", 1.0, FADE_IN_TIME)
		return
	tween.set_parallel(true)
	tween.tween_property(left_side.icon, ^"position:y", left_side.rest_icon.y + BALL_HOVER_OFFSET_Y, FADE_IN_TIME).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(left_side.label, ^"position:y", left_side.rest_label.y + BALL_HOVER_OFFSET_Y, FADE_IN_TIME).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(right_side.icon, ^"position:y", right_side.rest_icon.y + BALL_HOVER_OFFSET_Y, FADE_IN_TIME).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(right_side.label, ^"position:y", right_side.rest_label.y + BALL_HOVER_OFFSET_Y, FADE_IN_TIME).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_method(_level_step.bind(beam, beam.rotation), 0.0, 1.0, FADE_IN_TIME)
## 计算单侧威力差（卡面值未提供时为 0）。
## @internal
static func _compute_delta(face_power: int, duel_power: int) -> int:
	if face_power < 0:
		return 0
	return duel_power - face_power
## 差量对应示数颜色（增绿减红，零/无差量白）。
## @internal
static func _power_delta_color(delta: int) -> Color:
	if delta > 0:
		return COLOR_POWER_GAIN
	if delta < 0:
		return COLOR_POWER_LOSS
	return Color.WHITE
## 非动画态示数颜色解析。
## @internal
static func _resolve_power_color(power: int, face_power: int) -> Color:
	if face_power < 0:
		return Color.WHITE
	return _power_delta_color(power - face_power)
## 设置单侧威力球位置（基准 x 加水平偏移，垂直取基准或悬停位）。
## @internal
static func _set_ball_pos(side: _BallSide, offset_x: float, hover: bool) -> void:
	var shift_y: float = BALL_HOVER_OFFSET_Y if hover else 0.0
	side.icon.position = Vector2(side.rest_icon.x + offset_x, side.rest_icon.y + shift_y)
	side.label.position = Vector2(side.rest_label.x + offset_x, side.rest_label.y + shift_y)
## 将单侧威力球置于指定高度并写初始卡面示数（白色）。
## @internal
static func _place_ball(side: _BallSide, power: int, hover: bool) -> void:
	_set_ball_pos(side, 0.0, hover)
	side.label.text = str(power)
	side.label.modulate = Color.WHITE
## 抖动步进：按进度做水平振荡，中点后把示数换为拼点值并着色。
## @internal
static func _shake_step(t: float, side: _BallSide, duel_power: int, delta_color: Color) -> void:
	var offset_x: float = 0.0
	if t < 1.0:
		var wave: float = sin(t * TAU * 2.0)
		offset_x = wave * SHAKE_AMPLITUDE
	_set_ball_pos(side, offset_x, true)
	if t >= 0.5:
		side.label.text = str(duel_power)
		side.label.modulate = delta_color
## 无阻尼重力下砸步进：y = rest + (-18) * (1 - p²)。
## @internal
static func _drop_step(p: float, side: _BallSide) -> void:
	var offset_y: float = BALL_HOVER_OFFSET_Y * (1.0 - p * p)
	side.icon.position.y = side.rest_icon.y + offset_y
	side.label.position.y = side.rest_label.y + offset_y
## 杠杆阻尼再平衡步进：f(p) = 1 - e^{-3.2p} * cos((3π/2)p)。
## @internal
static func _lever_step(p: float, beam: Control, target_angle: float) -> void:
	var factor: float = 1.0 - exp(-LEVER_DAMPING * p) * cos(LEVER_FREQ * p)
	_apply_tilt(beam, target_angle * factor)
## 写入横梁倾角并反向补偿左右盘旋转，使托盘底部保持水平。
## @internal
static func _apply_tilt(beam: Control, angle: float) -> void:
	if beam == null:
		return
	beam.rotation = angle
	var left_pan: Control = beam.get_node_or_null(^"LeftPan") as Control
	if left_pan != null:
		left_pan.rotation = -angle
	var right_pan: Control = beam.get_node_or_null(^"RightPan") as Control
	if right_pan != null:
		right_pan.rotation = -angle
## 回正段步进：按三次缓出从起始角回到 0，并同步补偿托盘水平。
## @internal
static func _level_step(p: float, beam: Control, start_angle: float) -> void:
	var eased: float = 1.0 - pow(1.0 - p, 3.0)
	_apply_tilt(beam, start_angle * (1.0 - eased))
## 抖动结束后把两球水平对回基准 x。
## @internal
static func _snap_balls_x(side_a: _BallSide, side_b: _BallSide) -> void:
	side_a.icon.position.x = side_a.rest_icon.x
	side_a.label.position.x = side_a.rest_label.x
	side_b.icon.position.x = side_b.rest_icon.x
	side_b.label.position.x = side_b.rest_label.x
