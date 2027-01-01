## 守区伤害预测模块：以红/蓝剑与数字展示生命及精神结算伤害，承载原生 tooltip 与脉冲动画装配。
extends Control

#==consts==
## 生命伤害剑高亮色（对齐状态常量生命红）
const COLOR_HEALTH_SWORD: Color = Color(1.0, 0.22, 0.18, 1.0)
## 精神伤害剑高亮色（对齐精神/法力青蓝族）
const COLOR_MENTAL_SWORD: Color = Color(0.18, 0.88, 1.0, 1.0)
## 零伤害或单类为 0 时的剑置灰色
const COLOR_SWORD_DISABLED: Color = Color(0.62, 0.64, 0.70, 0.35)
## 伤害更新强调脉冲缩放峰值
const PULSE_SCALE: Vector2 = Vector2(1.12, 1.12)
## 伤害更新强调脉冲暖色提亮色
const PULSE_COLOR: Color = Color(1.35, 1.25, 0.9, 1.0)
## 强调脉冲放大阶段时长（秒）
const PULSE_UP_TIME: float = 0.15
## 强调脉冲回落阶段时长（秒，总计 0.45s）
const PULSE_DOWN_TIME: float = 0.30

#==nodes==
## 生命伤害剑图标
@onready var health_sword: TextureRect = get_node_or_null(^"HealthSword") as TextureRect
## 生命伤害数字标签
@onready var health_number: Label = get_node_or_null(^"HealthNumber") as Label
## 精神伤害剑图标
@onready var mental_sword: TextureRect = get_node_or_null(^"MentalSword") as TextureRect
## 精神伤害数字标签
@onready var mental_number: Label = get_node_or_null(^"MentalNumber") as Label

#==lifecycle==
## 就绪：配置鼠标穿透以承载悬浮提示，并校准中心枢轴。
## @override
func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_PASS
	pivot_offset = size * 0.5
	_ensure_nodes()

#==public==
## 写入生命/精神伤害数字、剑图标着色与悬浮提示文本；单类为 0 或零伤害时对应剑置灰。
## @side_effect
func apply_state(health_damage: int, mental_damage: int, is_zero_damage: bool, tip_text: String) -> void:
	_ensure_nodes()
	var health_val: int = 0 if is_zero_damage else maxi(0, health_damage)
	var mental_val: int = 0 if is_zero_damage else maxi(0, mental_damage)
	if health_number != null:
		health_number.text = "%d" % health_val
	if mental_number != null:
		mental_number.text = "%d" % mental_val
	if health_sword != null:
		health_sword.modulate = COLOR_SWORD_DISABLED if (is_zero_damage or health_val <= 0) else COLOR_HEALTH_SWORD
	if mental_sword != null:
		mental_sword.modulate = COLOR_SWORD_DISABLED if (is_zero_damage or mental_val <= 0) else COLOR_MENTAL_SWORD
	tooltip_text = tip_text
	visible = true
## 立即复位脉动缩放与色调到基准态。
## @atomic
func reset_pulse() -> void:
	pivot_offset = size * 0.5
	scale = Vector2.ONE
	modulate = Color.WHITE
## 清空悬浮提示、隐藏模块、复位脉动并清空数值与剑图标着色。
## @side_effect
func clear() -> void:
	_ensure_nodes()
	tooltip_text = ""
	visible = false
	reset_pulse()
	if health_number != null:
		health_number.text = ""
	if mental_number != null:
		mental_number.text = ""
	if health_sword != null:
		health_sword.modulate = Color.WHITE
	if mental_sword != null:
		mental_sword.modulate = Color.WHITE

#==assembly==
## 伤害强调脉冲装配：0.45s 内从中心缩放至 1.12 并提亮至暖色后回落白色与原尺寸。
## @atomic
static func do_damage_pulse(tween: Tween, rig: Control) -> void:
	rig.pivot_offset = rig.size * 0.5
	rig.scale = Vector2.ONE
	rig.modulate = Color.WHITE
	tween.tween_property(rig, ^"scale", PULSE_SCALE, PULSE_UP_TIME) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.parallel().tween_property(rig, ^"modulate", PULSE_COLOR, PULSE_UP_TIME) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.chain().tween_property(rig, ^"scale", Vector2.ONE, PULSE_DOWN_TIME) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN_OUT)
	tween.parallel().tween_property(rig, ^"modulate", Color.WHITE, PULSE_DOWN_TIME) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN_OUT)

#==internal==
## 确保子节点引用就绪（兼容实例化后未入树直接刷新）。
## @internal
func _ensure_nodes() -> void:
	if health_sword == null:
		health_sword = get_node_or_null(^"HealthSword") as TextureRect
	if health_number == null:
		health_number = get_node_or_null(^"HealthNumber") as Label
	if mental_sword == null:
		mental_sword = get_node_or_null(^"MentalSword") as TextureRect
	if mental_number == null:
		mental_number = get_node_or_null(^"MentalNumber") as Label
