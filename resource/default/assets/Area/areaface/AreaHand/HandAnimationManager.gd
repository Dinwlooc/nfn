## 手牌动画：弧线/收起位姿计算与排布/交换/拖拽补间的静态装配。本类不创建 Tween、不持有槽位；浮动相位在 HandFloatPhase。
extends RefCounted

#==consts==
## 常规排布补间时长（秒）
const LAYOUT_TWEEN_TIME: float = 0.2
## 悬停抽出补间时长（秒）
const HOVER_TWEEN_TIME: float = 0.12
## 拖拽补间时长（秒）
const DRAG_TWEEN_TIME: float = 0.1
## 释放过冲时长（秒）
const RELEASE_OVERSHOOT_TIME: float = 0.2
## 复位时长（秒，常规补间的一半）
const RESET_TIME: float = LAYOUT_TWEEN_TIME / 2.0
## 收起态选中卡牌的竖直偏移
const SELECTED_Y_OFFSET: float = -40.0
## 展开态圆弧半径（像素；配合 ARC_APEX_Y_RATIO=0.47 压平弧线以收紧底部外扩，使 n=1..24 非悬停底边 <=896.31 < 900）
const ARC_RADIUS: float = 5000.0
## 展开态弧线最大半角（弧度；面板半宽 537.5/5000≈0.108，保留极端宽面板安全上限）
const MAX_HALF_ANGLE: float = 0.18
## 展开态弧顶中心在面板高度中的比例（expanded 高 478，0.47 对应 y=763.66，最坏悬停+选中卡顶 600.86 与按钮栏底边 588.00 保持 12.86px 间隙）
const ARC_APEX_Y_RATIO: float = 0.47
## 卡牌随弧线法线倾斜的缩放系数（0.90 兼顾对称扇形倾角与旋转角点纵高）
const ROTATION_SCALE: float = 0.90
## 悬停沿弧线外法线抽出的偏移距离（像素）
const HOVER_PULL_OFFSET: float = 32.0
## 选中沿弧线外法线抽出的偏移距离（像素）
const SELECTED_ARC_OFFSET: float = 24.0
## 选中与悬停叠加抽出的最大偏移上限（像素）
const MAX_COMBINED_PULL_OFFSET: float = 44.0
## 悬停卡牌相对原弧线倾角的保留比例
const HOVER_ROTATION_FACTOR: float = 0.25
## 悬停卡牌的放大倍率
const HOVER_SCALE_MULTIPLIER: float = 1.08
## 选中卡牌的渲染层级
const SELECTED_Z_INDEX: int = 5
## 悬停卡牌的渲染层级
const HOVER_Z_INDEX: int = 10
## 拖拽卡牌的渲染层级
const DRAG_Z_INDEX: int = 20
## 中性缩放
const SCALE_NEUTRAL: float = 1.0
## 中性旋转
const ROTATION_NEUTRAL: float = 0.0
## 最大收缩比例
const MAX_SHRINK_FACTOR: float = 0.6
## 影响旋转的最大水平距离
const MAX_DISTANCE: float = 400.0
## 最大旋转角
const MAX_ROTATION: float = -PI * 0.167
## 旋转比例上限
const MAX_ROTATION_RATIO: float = 1.0
## 基准缩放
const BASE_SCALE_FACTOR: float = 1.0
## 正方向符号
const SIGN_POSITIVE: float = 1.0
## 负方向符号
const SIGN_NEGATIVE: float = -1.0

#==record==
## 单张手牌的目标位姿记录（位置、旋转、缩放、层级总是一起消费）。
## @record
class CardPose:
	## 目标局部位置
	var position: Vector2
	## 目标旋转角（弧度）
	var rotation: float
	## 目标缩放
	var scale: Vector2
	## 目标渲染层级
	var z_index: int
	## 构造：记录手牌位姿四要素
	func _init(p_position: Vector2, p_rotation: float, p_scale: Vector2, p_z_index: int) -> void:
		position = p_position
		rotation = p_rotation
		scale = p_scale
		z_index = p_z_index

#==pure==
## 计算展开态圆弧手牌位姿：水平中心沿用收起态面板等分分布，左右对称上凸圆弧，随法线倾斜，支持选中/悬停外法线抽出与层级提升。
## @pure
static func compute_arc_poses(cards: Array[RenderItem], area_pos: Vector2, area_size: Vector2, scale_factor: float, hovering_card: RenderItem) -> Array[CardPose]:
	var poses: Array[CardPose] = []
	var count: int = cards.size()
	if count == 0:
		return poses
	var center_x: float = area_pos.x + area_size.x * 0.5
	var apex_y: float = area_pos.y + area_size.y * ARC_APEX_Y_RATIO
	for i: int in range(count):
		var card: RenderItem = cards[i]
		var target_x: float = center_x if count == 1 else area_pos.x + (float(i + 1) / float(count + 1)) * area_size.x
		var dx: float = target_x - center_x
		var theta: float = clampf(asin(clampf(dx / ARC_RADIUS, -1.0, 1.0)), -MAX_HALF_ANGLE, MAX_HALF_ANGLE)
		var arc_center: Vector2 = Vector2(
			target_x,
			apex_y + ARC_RADIUS * (1.0 - cos(theta))
		)
		var outward_normal: Vector2 = Vector2(sin(theta), -cos(theta))
		var is_hovered: bool = card == hovering_card and not card.dragged
		var rot: float = theta * ROTATION_SCALE
		if is_hovered:
			rot *= HOVER_ROTATION_FACTOR
		var pull: float = 0.0
		if card.selected:
			pull += SELECTED_ARC_OFFSET
		if is_hovered:
			pull += HOVER_PULL_OFFSET
		pull = minf(pull, MAX_COMBINED_PULL_OFFSET)
		var card_center: Vector2 = arc_center + outward_normal * pull
		var scale_mult: float = HOVER_SCALE_MULTIPLIER if is_hovered else 1.0
		var card_scale: Vector2 = Vector2(scale_factor * scale_mult, scale_factor * scale_mult)
		var card_pos: Vector2 = card_center - (card.size * 0.5 * card_scale).rotated(rot)
		var z_idx: int = _resolve_card_z_index(card, is_hovered)
		poses.append(CardPose.new(card_pos, rot, card_scale, z_idx))
	return poses
## 计算收起态手牌位姿：沿用原有均分坐标、旋转归零、选中 y 偏移、层级归零。
## @pure
static func compute_collapsed_poses(cards: Array[RenderItem], area_pos: Vector2, area_size: Vector2, scale_factor: float, _hovering_card: RenderItem = null) -> Array[CardPose]:
	var poses: Array[CardPose] = []
	var count: int = cards.size()
	if count == 0:
		return poses
	var scaled_card_size: Vector2 = cards[0].size * scale_factor
	var virtual_pos: Vector2 = area_pos - scaled_card_size / 2.0
	var coordinates: PackedVector2Array = UIAnimationUtils.generate_coordinates(virtual_pos, area_size, count)
	var base_scale: Vector2 = Vector2(scale_factor, scale_factor)
	for i: int in range(count):
		var card: RenderItem = cards[i]
		var pos: Vector2 = coordinates[i]
		if card.selected:
			pos.y += SELECTED_Y_OFFSET
		poses.append(CardPose.new(pos, ROTATION_NEUTRAL, base_scale, 0))
	return poses
## 计算单张卡牌的目标渲染层级：拖拽 > 悬停 > 选中 > 常态。
## @pure
static func _resolve_card_z_index(card: RenderItem, is_hovered: bool) -> int:
	if card.dragged:
		return DRAG_Z_INDEX
	if is_hovered:
		return HOVER_Z_INDEX
	if card.selected:
		return SELECTED_Z_INDEX
	return 0
## 根据水平位移差计算卡牌旋转角度
## @pure
static func _compute_rotation_from_dx(dx: float) -> float:
	var abs_dx: float = abs(dx)
	var rotation_ratio: float = min(abs_dx / MAX_DISTANCE, MAX_ROTATION_RATIO)
	var rotation_sign: float = SIGN_POSITIVE if dx < 0 else SIGN_NEGATIVE
	return rotation_sign * rotation_ratio * MAX_ROTATION
## 根据水平位移差计算卡牌水平缩放系数
## @pure
static func _compute_scale_from_dx(dx: float) -> float:
	var abs_dx: float = abs(dx)
	var rotation_ratio: float = min(abs_dx / MAX_DISTANCE, MAX_ROTATION_RATIO)
	return BASE_SCALE_FACTOR - rotation_ratio * MAX_SHRINK_FACTOR

#==assembly==
## 排布补间：为每个非拖拽卡牌并行追加位置、旋转与缩放（已在目标位姿的属性不追加）。
## @atomic @seam
static func do_card_layout(master_tween: Tween, cards: Array[RenderItem], poses: Array[CardPose], duration_overriding: float = LAYOUT_TWEEN_TIME) -> void:
	master_tween.set_parallel(true)
	for i: int in range(cards.size()):
		var card: RenderItem = cards[i]
		if card.dragged:
			continue
		var pose: CardPose = poses[i]
		if not card.position.is_equal_approx(pose.position):
			master_tween.tween_property(card, ^"position", pose.position, duration_overriding) \
				.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		if not is_equal_approx(card.rotation, pose.rotation):
			master_tween.tween_property(card, ^"rotation", pose.rotation, duration_overriding) \
				.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		if not card.scale.is_equal_approx(pose.scale):
			master_tween.tween_property(card, ^"scale", pose.scale, duration_overriding) \
				.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
## 交换特效补间：按水平位移追加旋转与横向缩放。
## @atomic
static func do_swap_effect(master_tween: Tween, cards: Array[RenderItem], poses: Array[CardPose], total_scale_factor: float) -> void:
	for i: int in range(cards.size()):
		var card: RenderItem = cards[i]
		if card.dragged:
			continue
		var dx: float = card.position.x - poses[i].position.x
		if is_zero_approx(dx):
			continue
		var target_rot: float = _compute_rotation_from_dx(dx)
		var target_scale_x: float = total_scale_factor * _compute_scale_from_dx(dx)
		master_tween.tween_property(card, ^"rotation", target_rot, LAYOUT_TWEEN_TIME) \
			.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
		master_tween.tween_property(card, ^"scale:x", target_scale_x, LAYOUT_TWEEN_TIME) \
			.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
## 复位补间：交换特效后将旋转与缩放复位到各自目标位姿。
## @atomic
static func do_layout_reset(master_tween: Tween, cards: Array[RenderItem], poses: Array[CardPose]) -> void:
	for i: int in range(cards.size()):
		var card: RenderItem = cards[i]
		if card.dragged:
			continue
		var pose: CardPose = poses[i]
		master_tween.tween_property(card, ^"rotation", pose.rotation, RESET_TIME) \
			.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		master_tween.tween_property(card, ^"scale", pose.scale, RESET_TIME) \
			.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
## 拖拽跟随补间：跟鼠标走，随后回正旋转与缩放。
## @atomic
static func do_drag_follow(drag_tween: Tween, card: RenderItem, mouse_pos: Vector2, _total_scale_factor: float) -> void:
	# 水平差取卡面视觉中心与鼠标之差：中心与鼠标重合时随动参数归中
	var dx: float = card.get_global_rect().get_center().x - mouse_pos.x
	var target_rot: float = _compute_rotation_from_dx(dx)
	var target_scale_x: float = _compute_scale_from_dx(dx)
	drag_tween.set_parallel(true)
	drag_tween.tween_property(card, ^"center_position", mouse_pos, DRAG_TWEEN_TIME) \
		.set_trans(Tween.TRANS_LINEAR).set_ease(Tween.EASE_OUT_IN)
	drag_tween.tween_property(card, ^"rotation", target_rot, DRAG_TWEEN_TIME) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	drag_tween.tween_property(card, ^"scale:x", target_scale_x, DRAG_TWEEN_TIME) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	drag_tween.tween_property(card, ^"scale:y", SCALE_NEUTRAL, DRAG_TWEEN_TIME) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	drag_tween.chain()
	drag_tween.tween_property(card, ^"rotation", ROTATION_NEUTRAL, RESET_TIME) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	drag_tween.tween_property(card, ^"scale:x", SCALE_NEUTRAL, RESET_TIME) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
## 释放过冲装配：沿释放瞬间鼠标与卡面中心的位移外延一步，制造伪惯性收尾。
## @atomic
static func do_release_overshoot(tween: Tween, card: RenderItem, mouse_pos: Vector2, _total_scale_factor: float) -> void:
	var offset: Vector2 = mouse_pos - card.center_position
	tween.set_parallel(true)
	tween.tween_property(card, ^"center_position", mouse_pos + offset, RELEASE_OVERSHOOT_TIME) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
