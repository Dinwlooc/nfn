## 块指示器：管理一组块（Panel）的容量、布局和颜色设置。
## 支持直接设置、渐变（Tween）和闪烁（工具类）三种颜色修改方式，并兼容生命仪井与战意交叉色块条叠加层。
extends Control

#==enums==
## 指示器展示模式：标准 / 生命仪井 / 战意色块条
enum DisplayMode { STANDARD, HP, MORALE }

#==consts==
## 默认战意升级阈值表（4 级及以上沿用最后一项 18）
const DEFAULT_MORALE_THRESHOLDS: Array[int] = [7, 12, 15, 18]
## 战意固定加成翻译键（Lv4 及以上不显示加成行）
const MORALE_LEVEL_BONUS_KEYS: Array[StringName] = [
	&"nfn:ui_morale_bonus_0",
	&"nfn:ui_morale_bonus_1",
	&"nfn:ui_morale_bonus_2",
	&"nfn:ui_morale_bonus_3",
]
## 升级机制翻译键（直陈句，无括号补记）
const MORALE_UPGRADE_RULE_KEY: StringName = &"nfn:ui_morale_upgrade_rule"

#==exports==
## 块相对于格子宽高的缩放系数。
@export var block_scale: float = 0.8
## 默认闪烁时长（秒）。
@export var blink_duration: float = 0.2
## 渐变动画时长（秒）。
@export var gradient_duration: float = 0.067
## 展示模式
@export var display_mode: DisplayMode = DisplayMode.STANDARD
## 是否纵向排列（去除场景旋转）
@export var vertical_layout: bool = false
## 纵向模式下是否自底向上填充
@export var fill_from_bottom: bool = true
## 井区顶部内缩（像素，用于溢出段预留）
@export var top_inset: float = 0.0
## 井区底部内缩（像素，用于负值段预留）
@export var bottom_inset: float = 0.0
## 井区左右内缩（像素）
@export var side_inset: float = 0.0
## 块间最小间距（像素）
@export var block_gap: float = 1.0

#==nodes==
## 承载块的背景容器。
@onready var fill_background: Control = $FillBackground
## 块模板（隐藏）。
@onready var template: Panel = $Template
## 数值标签（保留旧路径兼容）。
@onready var value_label: Label = $ValueLabel
## 生命仪井叠加层（可选）
@onready var hp_overlay: Control = get_node_or_null(^"FillBackground/HPWellOverlay") as Control
## 战意色块条叠加层（可选）
@onready var dna_overlay: Control = get_node_or_null(^"FillBackground/MoraleDnaOverlay") as Control
## 顶部同级等级徽标面板（可选，与 SpeedBadge 同重）
@onready var header_level_badge: Control = get_node_or_null(^"../HeadersBand/LevelBadge") as Control
## 顶部同级等级徽标文字（可选）
@onready var header_level_label: Label = get_node_or_null(^"../HeadersBand/LevelBadge/ValueLabel") as Label

#==vars==
## 当前所有块实例
var blocks: Array[Panel] = []
## 当前容量（块数）
var capacity: int = 0
## 背景样式缓存
var _background_stylebox: StyleBoxFlat = null
## 场景中定义的原色（用于背景透明度微调）
var base_bg_color: Color = Color.WHITE
## 每个块的基础颜色（供外部读取）
var block_base_colors: Array[Color] = []
## 标记每个块是否正在播放动画（渐变/闪烁），避免动画冲突
var block_animating: Array[bool] = []
## 每个块的基础位置（布局计算所得，供外部动画使用）
var block_base_positions: Array[Vector2] = []
## 每个块当前正在播放的 Tween（用于闪烁动画管理）
var _block_tweens: Array[Tween] = []
## 生命值缓存（支持溢出与负值）
var _hp_current: int = 0
## 生命上限缓存
var _hp_max: int = 0
## 是否已通过 set_hp_values 传入精确原始生命值
var _has_explicit_hp: bool = false
## 战意等级缓存
var _morale_level: int = 0
## 攻击战意缓存
var _morale_attack: int = 0
## 无类型战意缓存
var _morale_neutral: int = 0
## 防御战意缓存
var _morale_defense: int = 0
## 战意阈值缓存
var _morale_required: int = 7
## 战意获取顺序序列缓存
var _morale_sequence: PackedInt32Array = PackedInt32Array()

#==lifecycle==
## 就绪：初始化背景样式与默认悬浮提示
## @hook
func _ready() -> void:
	_ensure_background_style()
	if display_mode == DisplayMode.MORALE:
		var lv_text: String = _format_morale_level(_morale_level)
		if value_label:
			value_label.text = lv_text
		if header_level_label:
			header_level_label.text = lv_text
	_refresh_mode_tooltip()
	_sync_overlays()
	if GlobalConfig and not GlobalConfig.resource_packs_reloaded.is_connected(_refresh_mode_tooltip):
		GlobalConfig.resource_packs_reloaded.connect(_refresh_mode_tooltip)

#==public_methods==
## 设置容量，调整块数量并重新布局。
func set_capacity(new_max: int) -> void:
	if new_max < 0:
		return
	capacity = new_max
	_adjust_blocks(new_max)
	_layout_blocks()
	while block_base_colors.size() < blocks.size():
		block_base_colors.append(Color.TRANSPARENT)
		block_animating.append(false)
		block_base_positions.append(Vector2.ZERO)
		_block_tweens.append(null)
	while block_base_colors.size() > blocks.size():
		block_base_colors.pop_back()
		block_animating.pop_back()
		block_base_positions.pop_back()
		_block_tweens.pop_back()
	if display_mode == DisplayMode.HP:
		_hp_max = new_max
	if display_mode == DisplayMode.MORALE:
		_morale_required = new_max
	_sync_overlays()
	_refresh_mode_tooltip()

## 直接设置单个块的颜色（无动画）。
func set_block_color(index: int, color: Color) -> void:
	if index < 0 or index >= blocks.size():
		return
	_cancel_block_animation(index)
	block_base_colors[index] = color
	var block: Panel = blocks[index]
	var stylebox: StyleBoxFlat = block.get_theme_stylebox(&"panel") as StyleBoxFlat
	if stylebox:
		stylebox.bg_color = color
	_sync_morale_fallback()

## 渐变设置单个块的颜色（快速 Tween）。
## @signal_once
func set_block_color_gradient(index: int, color: Color, duration: float = gradient_duration) -> void:
	if index < 0 or index >= blocks.size():
		return
	_cancel_block_animation(index)
	block_animating[index] = true
	var block: Panel = blocks[index]
	var stylebox: StyleBoxFlat = block.get_theme_stylebox(&"panel") as StyleBoxFlat
	block_base_colors[index] = color
	_sync_morale_fallback()
	if not stylebox:
		block_animating[index] = false
		return
	var tween: Tween = create_tween()
	tween.tween_property(stylebox, ^"bg_color", color, duration) \
		.set_trans(Tween.TRANS_LINEAR).set_ease(Tween.EASE_IN_OUT)
	tween.finished.connect(_on_color_animation_finished.bind(index), CONNECT_ONE_SHOT)

## 两步渐变：先快速过渡到闪色，再渐变到目标色
## @signal_once
func set_block_color_two_step(index: int, flash_color: Color, target_color: Color, flash_duration: float = 0.05, gradient_duration_overriding: float = gradient_duration) -> void:
	if index < 0 or index >= blocks.size():
		return
	_cancel_block_animation(index)
	block_animating[index] = true
	var block: Panel = blocks[index]
	var stylebox: StyleBoxFlat = block.get_theme_stylebox(&"panel") as StyleBoxFlat
	block_base_colors[index] = target_color
	_sync_morale_fallback()
	if not stylebox:
		block_animating[index] = false
		return
	var tween: Tween = create_tween()
	tween.tween_property(stylebox, ^"bg_color", flash_color, flash_duration) \
		.set_trans(Tween.TRANS_LINEAR).set_ease(Tween.EASE_IN_OUT)
	tween.tween_property(stylebox, ^"bg_color", target_color, gradient_duration_overriding) \
		.set_trans(Tween.TRANS_LINEAR).set_ease(Tween.EASE_IN_OUT)
	tween.finished.connect(_on_color_animation_finished.bind(index), CONNECT_ONE_SHOT)
	_block_tweens[index] = tween

## 闪烁设置单个块的颜色（使用工具类，返回 Tween 并自动管理）。
## @signal_once
func blink_block(index: int, from_color: Color, to_color: Color, duration: float = blink_duration) -> void:
	if index < 0 or index >= blocks.size():
		return
	_cancel_block_animation(index)
	block_animating[index] = true
	var block: Panel = blocks[index]
	var stylebox: StyleBoxFlat = block.get_theme_stylebox(&"panel") as StyleBoxFlat
	if stylebox:
		stylebox.bg_color = from_color
	block_base_colors[index] = to_color
	_sync_morale_fallback()
	var tween: Tween = UIAnimationUtils.blink_stylebox_bg_color(block, from_color, to_color, duration)
	_block_tweens[index] = tween
	if tween:
		tween.finished.connect(_on_blink_finished.bind(index), CONNECT_ONE_SHOT)
		return
	block_animating[index] = false

## 批量设置块颜色（直接）。
func set_blocks_colors(colors: PackedColorArray) -> void:
	var count: int = mini(colors.size(), blocks.size())
	for i in range(count):
		set_block_color(i, colors[i])

## 清除所有块。
func clear_blocks() -> void:
	for block in blocks:
		block.queue_free()
	blocks.clear()
	block_base_colors.clear()
	block_animating.clear()
	block_base_positions.clear()
	_block_tweens.clear()
	capacity = 0
	_has_explicit_hp = false
	_hp_current = 0
	_hp_max = 0
	_morale_attack = 0
	_morale_neutral = 0
	_morale_defense = 0
	_morale_sequence = PackedInt32Array()
	if dna_overlay and dna_overlay.has_method(&"clear_state"):
		dna_overlay.call(&"clear_state")
	_sync_overlays()
	_refresh_mode_tooltip()

## 更新数值标签；生命模式下同步刷新叠加层与悬停提示。
func update_label_text(current: int, max_overriding: int) -> void:
	if value_label and display_mode != DisplayMode.MORALE:
		value_label.text = "%d / %d" % [current, max_overriding]
	if display_mode != DisplayMode.HP or _has_explicit_hp:
		return
	_hp_current = current
	_hp_max = maxi(0, max_overriding)
	_sync_overlays()
	_refresh_mode_tooltip()

## 传入原始生命当前值与上限（支持溢出与负值）。
## @internal
func set_hp_values(current: int, max_value: int) -> void:
	_has_explicit_hp = true
	_hp_current = current
	_hp_max = maxi(0, max_value)
	if value_label and display_mode == DisplayMode.HP:
		value_label.text = "%d / %d" % [_hp_current, _hp_max]
	_sync_overlays()
	_refresh_mode_tooltip()

## 传入战意获取顺序序列与阈值，驱动交叉色块条按序绘制。
## @internal
func set_morale_sequence(sequence: PackedInt32Array, required: int = -1, initial: bool = false) -> void:
	_morale_sequence = sequence.duplicate()
	if required >= 0:
		_morale_required = required
	if required < 0 and _morale_required <= 0:
		_morale_required = _resolve_morale_required(_morale_level)
	if dna_overlay and dna_overlay.has_method(&"set_morale_sequence"):
		dna_overlay.call(&"set_morale_sequence", _morale_sequence, _morale_required, initial)
	_refresh_mode_tooltip()

## 传入战意等级与攻/无/防三色明细，可选传入获取顺序序列与首次静默标志。
## @internal
func set_morale_details(
	level: int,
	attack: int,
	neutral: int,
	defense: int,
	required: int = -1,
	sequence: PackedInt32Array = PackedInt32Array(),
	initial: bool = false
) -> void:
	_morale_level = maxi(0, level)
	_morale_attack = maxi(0, attack)
	_morale_neutral = maxi(0, neutral)
	_morale_defense = maxi(0, defense)
	_morale_required = _resolve_morale_required(_morale_level) if required < 0 else maxi(0, required)
	if not sequence.is_empty() or (_morale_attack + _morale_neutral + _morale_defense) == 0:
		_morale_sequence = sequence.duplicate()
	var lv_text: String = _format_morale_level(_morale_level)
	if display_mode == DisplayMode.MORALE:
		if value_label:
			value_label.text = lv_text
		if header_level_label:
			header_level_label.text = lv_text
	if dna_overlay and dna_overlay.has_method(&"set_morale_counts"):
		dna_overlay.call(&"set_morale_counts", _morale_attack, _morale_neutral, _morale_defense, _morale_required, _morale_sequence, initial)
	_refresh_mode_tooltip()

## 返回升级粒子发射锚点全局坐标（战意井区顶中）。
## @pure
func get_level_up_anchor_global_pos() -> Vector2:
	if fill_background:
		var rect: Rect2 = fill_background.get_global_rect()
		return Vector2(rect.position.x + rect.size.x * 0.5, rect.position.y + top_inset)
	return get_global_rect().get_center()

## 直接设置背景颜色（可选动画，保留半透明通道不强锁不透明）。
func set_background_color(color: Color, animate: bool = false) -> void:
	_ensure_background_style()
	var resolved_color: Color = color
	if not animate:
		_background_stylebox.bg_color = resolved_color
		return
	var tween: Tween = create_tween()
	tween.tween_property(_background_stylebox, ^"bg_color", resolved_color, blink_duration)

## 根据比例（0~1）微调背景透明度在 0.24~0.42 之间，不拉成纯黑。
func set_background_ratio(ratio: float, animate: bool = false) -> void:
	var clamped: float = clampf(ratio, 0.0, 1.0)
	var target_color: Color = base_bg_color.darkened(0.35 * (1.0 - clamped))
	target_color.a = lerpf(0.24, 0.42, clamped)
	set_background_color(target_color, animate)

#==private_methods==
## 颜色动画完成回调
## @signal_once
func _on_color_animation_finished(index: int) -> void:
	if index >= 0 and index < block_animating.size():
		block_animating[index] = false

## 闪烁完成回调
## @signal_once
func _on_blink_finished(index: int) -> void:
	if index >= 0 and index < block_animating.size():
		block_animating[index] = false
		_block_tweens[index] = null

## 取消指定块的动画（如果正在运行）
func _cancel_block_animation(index: int) -> void:
	if index < 0 or index >= _block_tweens.size():
		return
	var tween: Tween = _block_tweens[index]
	if tween and tween.is_running():
		tween.kill()
	_block_tweens[index] = null
	block_animating[index] = false

## 调整块数量（增删）并维持叠加层置顶。
func _adjust_blocks(target_max: int) -> void:
	var current: int = blocks.size()
	if target_max > current:
		for _i in range(current, target_max):
			var block: Panel = template.duplicate() as Panel
			block.visible = true
			if display_mode == DisplayMode.MORALE:
				block.self_modulate = Color(1.0, 1.0, 1.0, 0.0)
			var base_style: StyleBoxFlat = block.get_theme_stylebox(&"panel") as StyleBoxFlat
			var stylebox: StyleBoxFlat = base_style.duplicate() as StyleBoxFlat if base_style else StyleBoxFlat.new()
			stylebox.resource_local_to_scene = true
			stylebox.bg_color = Color.TRANSPARENT
			block.add_theme_stylebox_override(&"panel", stylebox)
			fill_background.add_child(block)
			blocks.append(block)
			block_base_colors.append(Color.TRANSPARENT)
			block_animating.append(false)
			block_base_positions.append(Vector2.ZERO)
			_block_tweens.append(null)
	if target_max < current:
		for _i in range(target_max, current):
			var block: Panel = blocks.pop_back()
			var idx: int = blocks.size()
			_cancel_block_animation(idx)
			block.queue_free()
			block_base_colors.pop_back()
			block_animating.pop_back()
			block_base_positions.pop_back()
			_block_tweens.pop_back()
	_keep_overlays_on_top()

## 确保叠加绘制层位于块节点之上
func _keep_overlays_on_top() -> void:
	if not fill_background:
		return
	var last_index: int = fill_background.get_child_count() - 1
	if hp_overlay and hp_overlay.get_parent() == fill_background:
		fill_background.move_child(hp_overlay, last_index)
	if dna_overlay and dna_overlay.get_parent() == fill_background:
		fill_background.move_child(dna_overlay, last_index)

## 重新布局所有块，存储基础位置。
func _layout_blocks() -> void:
	if capacity <= 0 or not fill_background:
		return
	var total_width: float = fill_background.size.x
	var total_height: float = fill_background.size.y
	if total_width <= 0.0 or total_height <= 0.0:
		call_deferred(&"_layout_blocks")
		return
	if vertical_layout:
		_layout_blocks_vertical(total_width, total_height)
		return
	var block_width: float = total_width / float(capacity)
	var block_height: float = total_height * block_scale
	var y_offset: float = (total_height - block_height) * 0.5
	for i in range(blocks.size()):
		var block: Panel = blocks[i]
		var pos: Vector2 = Vector2(float(i) * block_width, y_offset)
		block.size = Vector2(block_width * block_scale, block_height)
		block.position = pos
		block_base_positions[i] = pos

## 纵向布局块（生命模式下对齐整数槽高，保证刻度零错位）
func _layout_blocks_vertical(total_width: float, total_height: float) -> void:
	var usable_w: float = maxf(2.0, total_width - side_inset * 2.0)
	var usable_h: float = maxf(2.0, total_height - top_inset - bottom_inset)
	var raw_slot_h: float = usable_h / float(capacity)
	var slot_h: float = raw_slot_h
	if display_mode == DisplayMode.HP and raw_slot_h >= 2.0:
		slot_h = floorf(raw_slot_h)
	var block_h: float = maxf(1.0, slot_h - block_gap)
	var x_pos: float = side_inset
	var block_w: float = usable_w
	for i in range(blocks.size()):
		var block: Panel = blocks[i]
		var y_pos: float = (total_height - bottom_inset - float(i + 1) * slot_h + block_gap * 0.5) if fill_from_bottom else (top_inset + float(i) * slot_h + block_gap * 0.5)
		if display_mode == DisplayMode.HP:
			y_pos = roundf(y_pos)
		var pos: Vector2 = Vector2(x_pos, y_pos)
		block.size = Vector2(block_w, block_h)
		block.position = pos
		block_base_positions[i] = pos

## 同步叠加层数据
func _sync_overlays() -> void:
	if display_mode == DisplayMode.HP and hp_overlay and hp_overlay.has_method(&"set_hp_state"):
		hp_overlay.call(&"set_hp_state", _hp_current, _hp_max, top_inset, bottom_inset, side_inset)
	_sync_morale_fallback()

## 同步战意兼容模式色表到叠加层
func _sync_morale_fallback() -> void:
	if display_mode != DisplayMode.MORALE or not dna_overlay:
		return
	if not dna_overlay.has_method(&"set_fallback_colors"):
		return
	var colors: PackedColorArray = PackedColorArray()
	colors.resize(block_base_colors.size())
	for i in range(block_base_colors.size()):
		colors[i] = block_base_colors[i]
	dna_overlay.call(&"set_fallback_colors", colors, capacity)

## 刷新当前模式的原生 tooltip_text
func _refresh_mode_tooltip() -> void:
	var tip: String = ""
	match display_mode:
		DisplayMode.HP:
			tip = _build_hp_tooltip()
		DisplayMode.MORALE:
			tip = _build_morale_tooltip()
		_:
			return
	tooltip_text = tip
	if fill_background:
		fill_background.tooltip_text = tip
	if display_mode == DisplayMode.MORALE:
		if value_label:
			value_label.tooltip_text = tip
		if header_level_badge:
			header_level_badge.tooltip_text = tip
		if header_level_label:
			header_level_label.tooltip_text = tip

## 组装生命悬浮详情文本（直陈句，无括号补记）
func _build_hp_tooltip() -> String:
	return GlobalConfig.get_text(&"nfn:ui_hp_tooltip", [_hp_current, _hp_max, _hp_current, _hp_max])

## 组装战意悬浮详情文本（直陈句，Lv4 及以上不包含任何加成行）
func _build_morale_tooltip() -> String:
	var total: int = _morale_attack + _morale_neutral + _morale_defense
	var lv_text: String = _format_morale_level(_morale_level)
	var lines: PackedStringArray = PackedStringArray([
		GlobalConfig.get_text(&"nfn:ui_morale_tooltip_level", [lv_text]),
		GlobalConfig.get_text(&"nfn:ui_morale_tooltip_value", [total, _morale_required]),
		GlobalConfig.get_text(&"nfn:ui_morale_tooltip_breakdown", [_morale_attack, _morale_neutral, _morale_defense]),
	])
	if _morale_level < MORALE_LEVEL_BONUS_KEYS.size():
		var bonus_text: String = GlobalConfig.get_text(MORALE_LEVEL_BONUS_KEYS[_morale_level])
		lines.append(GlobalConfig.get_text(&"nfn:ui_morale_tooltip_bonus", [bonus_text]))
	lines.append(GlobalConfig.get_text(MORALE_UPGRADE_RULE_KEY))
	return "\n".join(lines)

## 按当前战意等级格式化等级文本
func _format_morale_level(level: int) -> String:
	if level >= 4:
		return GlobalConfig.get_text(&"nfn:ui_morale_level_max")
	return GlobalConfig.get_text(&"nfn:ui_morale_level_fmt", [level])

## 读取指定等级对应的默认战意阈值（4 级及以上沿用 18）
func _resolve_morale_required(level: int) -> int:
	if DEFAULT_MORALE_THRESHOLDS.is_empty():
		return 0
	if level <= 0:
		return DEFAULT_MORALE_THRESHOLDS[0]
	if level < DEFAULT_MORALE_THRESHOLDS.size():
		return DEFAULT_MORALE_THRESHOLDS[level]
	return DEFAULT_MORALE_THRESHOLDS[DEFAULT_MORALE_THRESHOLDS.size() - 1]

## 确保背景样式存在并缓存原色。
func _ensure_background_style() -> void:
	if _background_stylebox:
		return
	var style: StyleBoxFlat = fill_background.get_theme_stylebox(&"panel") as StyleBoxFlat
	if not style:
		style = StyleBoxFlat.new()
		style.bg_color = Color(0.05, 0.04, 0.05, 0.25)
		fill_background.add_theme_stylebox_override(&"panel", style)
	_background_stylebox = style.duplicate() as StyleBoxFlat
	_background_stylebox.resource_local_to_scene = true
	fill_background.add_theme_stylebox_override(&"panel", _background_stylebox)
	if base_bg_color == Color.WHITE:
		base_bg_color = _background_stylebox.bg_color
