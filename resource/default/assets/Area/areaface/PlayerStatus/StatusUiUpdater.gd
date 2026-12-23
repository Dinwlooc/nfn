## UI更新器：负责将数据变化应用到具体的指示器节点，并管理动画控制器。
extends RefCounted

#==consts==
## 生命/战意块指示器脚本
const BlockIndicator = preload("block_indicator.gd")
## 法力点指示器脚本
const DotIndicator = preload("dot_indicator.gd")
## 行动点图标指示器脚本
const TextIconIndicator = preload("text_icon_indicator.gd")
## 呼吸动画脚本
const BreathAnimation = preload("BreathAnimation.gd")
## 颤动动画脚本
const TremorAnimation = preload("TremorAnimation.gd")
## 粒子管理器脚本
const ParticleManager = preload("particle_manager.gd")
## 常量配置脚本
const C = preload("StatusConstants.gd")

#==vars==
## 生命块指示器
var hp_indicator: BlockIndicator
## 法力点指示器
var mp_indicator: DotIndicator
## 行动点指示器
var ap_indicator: TextIconIndicator
## 战意条指示器
var morale_indicator: BlockIndicator
## 战意等级标签（兼容旧场景引用，Lv4+ 实际由 morale_indicator.set_morale_details 驱动）
var morale_level_label: Label
## 战意数值标签
var morale_value_label: RichTextLabel
## 粒子管理器
var particle_manager: ParticleManager
## 速度徽标（可选，缺失时安全跳过）
var speed_badge: Control = null
## 当前缓存的总手牌上限（-1 表示尚未同步）
var _hand_limit: int = -1
## 当前缓存的战意获取顺序序列
var _morale_sequence: PackedInt32Array = PackedInt32Array()
## 当前缓存的战意升级所需总值
var _morale_required: int = 0
## 生命呼吸动画控制器
var _breath_anim: BreathAnimation
## 生命低血量颤动动画控制器
var _tremor_anim: TremorAnimation

#==lifecycle==
## 构造：接管各指示器与可选速度徽标，并初始化生命动画控制器
func _init(
	hp_bar: BlockIndicator,
	mp_dots: DotIndicator,
	ap_text: TextIconIndicator,
	morale_bar: BlockIndicator,
	morale_lv_label: Label,
	morale_val_label: RichTextLabel,
	particles: ParticleManager,
	speed_badge_node: Control = null
) -> void:
	hp_indicator = hp_bar
	mp_indicator = mp_dots
	ap_indicator = ap_text
	morale_indicator = morale_bar
	morale_level_label = morale_lv_label
	morale_value_label = morale_val_label
	particle_manager = particles
	speed_badge = speed_badge_node
	_breath_anim = BreathAnimation.new()
	_breath_anim.brightness_updated.connect(_on_hp_brightness_updated)
	_breath_anim.set_block_count(0)
	_tremor_anim = TremorAnimation.new()
	_tremor_anim.offset_updated.connect(_on_hp_offset_updated)
	_tremor_anim.set_block_count(0)
	hp_indicator.set_capacity(0)
	mp_indicator.set_capacity(0)
	_morale_required = C.get_upgrade_requirement(0)
	morale_indicator.set_morale_details(0, 0, 0, 0, _morale_required, PackedInt32Array(), true)

#==signals_in==
## 生命值变化入口（透传原始负值与超额生命）
## @signal_listener
func on_hp_changed(old_hp: int, new_hp: int, old_max: int, new_max: int) -> void:
	_apply_hp_animation(old_max, old_hp, new_max, new_hp)
## 法力值变化入口（同步精神当前值、上限与总手牌上限）
## @signal_listener
func on_mp_changed(old_mp: int, new_mp: int, old_max: int, new_max: int) -> void:
	_apply_mp_animation(old_max, old_mp, new_max, new_mp)
## 行动点变化入口（显示 n / ↻m）
## @signal_listener
func on_ap_changed(_old_ap: int, new_ap: int, _old_init: int, new_init: int) -> void:
	ap_indicator.update_text(new_ap, new_init)
## 战意原子变化入口（单入口透传最新序列与首次静默标志，避免先传旧序列再传新序列）
## @signal_listener
func on_morale_state_changed(
	_old_level: int,
	new_level: int,
	_old_attack: int,
	new_attack: int,
	_old_neutral: int,
	new_neutral: int,
	_old_defense: int,
	new_defense: int,
	_old_required: int,
	new_required: int,
	new_sequence: PackedInt32Array = PackedInt32Array(),
	initial: bool = false
) -> void:
	_morale_required = new_required
	_morale_sequence = new_sequence.duplicate()
	morale_indicator.set_morale_details(new_level, new_attack, new_neutral, new_defense, new_required, _morale_sequence, initial)
	_update_morale_value_text(new_attack, new_neutral, new_defense, new_required)
## 战意变化兼容入口（转发至原子入口，无类型侧取 0）
## @signal_listener
func on_morale_changed(old_level: int, new_level: int, old_attack: int, new_attack: int, old_defense: int, new_defense: int, old_required: int, new_required: int) -> void:
	on_morale_state_changed(old_level, new_level, old_attack, new_attack, 0, 0, old_defense, new_defense, old_required, new_required, _morale_sequence, false)
## 手牌上限变化入口（透传总手牌上限至精神指示器）
## @signal_listener
func on_hand_limit_changed(_old_limit: int, new_limit: int) -> void:
	_hand_limit = new_limit
	if mp_indicator:
		mp_indicator.set_hand_limit(new_limit)
## 速度变化入口（写入顶部速度徽标；节点缺失时安全跳过）
## @signal_listener
func on_speed_changed(_old_speed: int, new_speed: int) -> void:
	if speed_badge and speed_badge.has_method(&"set_speed"):
		speed_badge.call(&"set_speed", new_speed)

#==public==
## 保留兼容方法：设置战意获取顺序序列并转发给战意指示器。
## @side_effect
func set_morale_sequence(sequence: PackedInt32Array) -> void:
	_morale_sequence = sequence.duplicate()
	if morale_indicator and morale_indicator.has_method(&"set_morale_sequence"):
		morale_indicator.call(&"set_morale_sequence", _morale_sequence, _morale_required, false)
## 清空全部显示
## @side_effect
func on_clear_display() -> void:
	_hand_limit = -1
	_morale_sequence = PackedInt32Array()
	_morale_required = C.get_upgrade_requirement(0)
	hp_indicator.set_hp_values(0, 0)
	hp_indicator.clear_blocks()
	hp_indicator.set_background_ratio(1.0, false)
	mp_indicator.clear_dots()
	ap_indicator.update_text(0, 0)
	morale_indicator.clear_blocks()
	morale_indicator.set_morale_details(0, 0, 0, 0, _morale_required, PackedInt32Array(), true)
	_update_morale_value_text(0, 0, 0, _morale_required)
	if speed_badge and speed_badge.has_method(&"clear_speed"):
		speed_badge.call(&"clear_speed")
	_breath_anim.set_active(false)
	_breath_anim.set_block_count(0)
	_tremor_anim.set_active(false)
	_tremor_anim.set_block_count(0)
	_tremor_anim.update_amplitude_by_hp(0, 1)
## 播放升级粒子特效（不直读 blocks，优先调用指示器锚点接口，否则回退到根节点全局中心）
## @internal
func play_level_up_effect() -> void:
	if not morale_indicator or not particle_manager:
		return
	var pos: Vector2 = _resolve_morale_anchor_pos()
	particle_manager.emit_level_up(pos)
## 每帧更新（由外部调用，驱动生命呼吸与低血颤动控制器）
## @internal
func process(_delta: float) -> void:
	_breath_anim.update()
	_tremor_anim.update()

#==internal==
## 应用生命侧动画（原始溢出/负值交由 set_hp_values 绘制，常规块保留受击闪烁与呼吸颤动）
## @internal
func _apply_hp_animation(old_max: int, old_cur: int, new_max: int, new_cur: int) -> void:
	var safe_new_max: int = maxi(0, new_max)
	var safe_old_max: int = maxi(0, old_max)
	var clamped_new_cur: int = clampi(new_cur, 0, safe_new_max)
	var clamped_old_cur: int = clampi(old_cur, 0, safe_old_max)
	if hp_indicator.capacity != safe_new_max:
		hp_indicator.set_capacity(safe_new_max)
	hp_indicator.set_hp_values(new_cur, safe_new_max)
	var block_count: int = hp_indicator.blocks.size()
	_breath_anim.set_block_count(block_count)
	_tremor_anim.set_block_count(block_count)
	var ratio: float = 1.0 if safe_new_max == 0 else clampf(float(clamped_new_cur) / float(safe_new_max), 0.0, 1.0)
	var use_gradient: bool = ratio > 0.5
	var blink_duration: float = C.HP_BLINK_DURATION
	if not use_gradient:
		var t: float = (0.5 - ratio) / 0.5
		blink_duration = lerp(C.MIN_BLINK_DURATION, C.HP_BLINK_DURATION, t)
	if safe_new_max > safe_old_max:
		for i: int in range(safe_old_max, mini(safe_new_max, block_count)):
			hp_indicator.set_block_color(i, C.COLOR_HP_LOST)
	var start: int = mini(clamped_old_cur, clamped_new_cur)
	var end: int = maxi(clamped_old_cur, clamped_new_cur) - 1
	for i: int in range(start, end + 1):
		if i < 0 or i >= block_count:
			break
		var old_color: Color = C.COLOR_HP_CURRENT if i < clamped_old_cur else C.COLOR_HP_LOST
		var new_color: Color = C.COLOR_HP_CURRENT if i < clamped_new_cur else C.COLOR_HP_LOST
		if old_color == new_color:
			continue
		if not use_gradient:
			hp_indicator.blink_block(i, old_color, new_color, blink_duration)
			continue
		var flash_color: Color = Color.WHITE if new_cur > old_cur else Color.BLACK
		hp_indicator.set_block_color_two_step(i, flash_color, new_color, C.HP_TWO_STEP_FLASH_DURATION, C.HP_TWO_STEP_GRADIENT_DURATION)
	hp_indicator.set_background_ratio(ratio, true)
	var is_high: bool = ratio > 0.5
	_breath_anim.set_active(is_high and block_count > 0)
	_tremor_anim.set_active(not is_high and clamped_new_cur > 0 and block_count > 0)
	if not is_high:
		_tremor_anim.update_amplitude_by_hp(clamped_new_cur, safe_new_max)
	var hp_loss: int = old_cur - new_cur
	if hp_loss <= 0 or hp_indicator.blocks.is_empty():
		return
	if new_cur <= 0:
		var first_block: Panel = hp_indicator.blocks[0]
		var gush_pos: Vector2 = first_block.global_position + Vector2(first_block.size.x * 0.5, first_block.size.y)
		particle_manager.emit_blood_gush(gush_pos)
		return
	var idx: int = clampi(clamped_new_cur, 0, hp_indicator.blocks.size() - 1)
	var block: Panel = hp_indicator.blocks[idx]
	var hit_pos: Vector2 = block.global_position + Vector2(block.size.x, block.size.y * 0.5)
	particle_manager.emit_blood_hit(hit_pos, hp_loss, ratio)
## 应用法力侧动画（同步总手牌上限与溢出盒，保留点闪烁与淡出）
## @internal
func _apply_mp_animation(old_max: int, old_cur: int, new_max: int, new_cur: int) -> void:
	var safe_new_max: int = maxi(0, new_max)
	var safe_old_max: int = maxi(0, old_max)
	var clamped_new_cur: int = clampi(new_cur, 0, safe_new_max)
	var clamped_old_cur: int = clampi(old_cur, 0, safe_old_max)
	mp_indicator.set_mp_values(new_cur, safe_new_max, _hand_limit)
	if safe_new_max > safe_old_max:
		for i: int in range(safe_old_max, safe_new_max):
			var target: Color = DotIndicator.COLOR_MP_LIT if i < clamped_new_cur else DotIndicator.COLOR_MP_EMPTY
			mp_indicator.blink_dot(i, Color.TRANSPARENT, target, C.MP_BLINK_DURATION)
	if safe_new_max < safe_old_max:
		for i: int in range(safe_new_max, safe_old_max):
			mp_indicator.fade_out_dot(i, C.MP_DOT_FADE_OUT_DURATION)
	if clamped_old_cur != clamped_new_cur:
		var start: int = mini(clamped_old_cur, clamped_new_cur)
		var end: int = maxi(clamped_old_cur, clamped_new_cur) - 1
		var is_decrease: bool = clamped_new_cur < clamped_old_cur
		for i: int in range(start, end + 1):
			if i >= safe_new_max:
				continue
			var from_color: Color = DotIndicator.COLOR_MP_LIT if is_decrease else DotIndicator.COLOR_MP_EMPTY
			var to_color: Color = DotIndicator.COLOR_MP_EMPTY if is_decrease else DotIndicator.COLOR_MP_LIT
			mp_indicator.blink_dot(i, from_color, to_color, C.MP_BLINK_DURATION)
## 更新战意数值备用文本（攻/无类型/防/所需）
## @internal
func _update_morale_value_text(attack: int, neutral: int, defense: int, required: int) -> void:
	if not morale_value_label:
		return
	var total: int = attack + neutral + defense
	var text: String = "[color=#CC33CC]%d[/color]+[color=#A890B8]%d[/color]+[color=#3366CC]%d[/color]=[color=#AA66FF]%d[/color]/[color=#AA66FF]%d[/color]" % [attack, neutral, defense, total, required]
	morale_value_label.text = text
	morale_value_label.bbcode_enabled = true
## 解析升级粒子发射锚点全局坐标（兼容 DNA 指示器接口或回退到根节点中心）。
## @pure
func _resolve_morale_anchor_pos() -> Vector2:
	if morale_indicator.has_method(&"get_level_up_anchor_global_pos"):
		return morale_indicator.call(&"get_level_up_anchor_global_pos")
	return morale_indicator.get_global_rect().get_center()
## 生命块亮度更新回调
## @signal_listener
func _on_hp_brightness_updated(index: int, brightness: float) -> void:
	if index < 0 or index >= hp_indicator.blocks.size():
		return
	if index >= hp_indicator.block_animating.size() or hp_indicator.block_animating[index]:
		return
	var base_color: Color = hp_indicator.block_base_colors[index]
	var new_color: Color = Color(
		clampf(base_color.r * brightness, 0.0, 1.0),
		clampf(base_color.g * brightness, 0.0, 1.0),
		clampf(base_color.b * brightness, 0.0, 1.0),
		base_color.a
	)
	var block: Panel = hp_indicator.blocks[index]
	var stylebox: StyleBoxFlat = block.get_theme_stylebox(&"panel") as StyleBoxFlat
	if stylebox:
		stylebox.bg_color = new_color
## 生命块偏移更新回调（颤动）
## @signal_listener
func _on_hp_offset_updated(index: int, offset: Vector2) -> void:
	if index < 0 or index >= hp_indicator.blocks.size():
		return
	if index >= hp_indicator.block_animating.size() or hp_indicator.block_animating[index]:
		return
	hp_indicator.blocks[index].position = hp_indicator.block_base_positions[index] + offset
