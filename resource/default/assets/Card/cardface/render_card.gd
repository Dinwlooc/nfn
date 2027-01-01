## 卡牌卡面：把卡牌数据归约为文字/贴图/底色，并把弃牌区闪烁、悬停/选中状态过渡与翻面做成各自独立的补间槽位。
extends ItemFace

#==record==
## 卡面视觉状态快照（类型、悬停、选中总是成组比较）。
## @record
class CardVisualState:
	## 卡牌类型
	var card_type: StringName
	## 是否悬停
	var hovered: bool
	## 是否选中
	var selected: bool
	## 构造：记录状态快照三要素
	func _init(p_card_type: StringName, p_hovered: bool, p_selected: bool) -> void:
		card_type = p_card_type
		hovered = p_hovered
		selected = p_selected
	## 比较两个状态快照是否一致
	## @pure
	func equals(other: CardVisualState) -> bool:
		if other == null:
			return false
		return card_type == other.card_type and hovered == other.hovered and selected == other.selected
## 卡面视觉外观参数（由状态纯函数归约，供瞬时写回或补间装配消费）。
## @record
class StateAppearance:
	## 底板背景色
	var bg_color: Color
	## 边框色
	var border_color: Color
	## 边框线宽
	var border_width: int
	## 阴影半径
	var shadow_size: int
	## 阴影颜色
	var shadow_color: Color
	## 内层色块底色
	var plate_color: Color
	## 背面状态辉光强度
	var state_glow: float
	## 构造：记录外观参数七要素
	func _init(
		p_bg_color: Color,
		p_border_color: Color,
		p_border_width: int,
		p_shadow_size: int,
		p_shadow_color: Color,
		p_plate_color: Color,
		p_state_glow: float
	) -> void:
		bg_color = p_bg_color
		border_color = p_border_color
		border_width = p_border_width
		shadow_size = p_shadow_size
		shadow_color = p_shadow_color
		plate_color = p_plate_color
		state_glow = p_state_glow

#==vars==
## 卡面底板
@onready var background_panel: Panel = $Backgound
## 竖排名称标签
@onready var vertical_name_label: Label = $VerticalName
## 主图标
@onready var texture_rect: TextureRect = $CenterContainer/TextureRect
## 消耗数值标签
@onready var cost_label: Label = $Cost
## 消耗图标节点（行动点同款黄球）
@onready var cost_orb: Panel = $CostOrb
## 消耗修正差值标签
@onready var cost_delta_label: Label = $CostDelta
## 威力数值标签
@onready var damage_label: Label = $Damage
## 威力图标节点（拼点同款雷电徽标）
@onready var power_icon: TextureRect = $PowerIcon
## 威力修正差值标签
@onready var power_delta_label: Label = $PowerDelta
## 描述标签
@onready var description_label: Label = $DescriptionClip/Description
## 卡名标签
@onready var name_label: Label = $Name
## 花色精灵
@onready var suit_sprite: Sprite2D = $Suit
## 颜色块容器
@onready var color_rect_parent: Node = $ColorRectParent
## 描述裁剪容器（描述超出可视区时由此裁掉溢出部分）
@onready var description_clip: Control = $DescriptionClip
## 弃牌区闪烁补间槽位（同一时刻只保留一条）
var blink_tween: Tween = null
## 悬停/选中状态过渡补间槽位（同一时刻只保留一条）
var state_tween: Tween = null
## 科幻覆盖层
@onready var sci_fi_overlay: ColorRect = $SciFiOverlay
## 卡背贴图节点
@onready var card_back: TextureRect = $CardBack
## 卡背自定义贴图（为空时使用内置科幻Shader）
@export var card_back_texture: Texture2D = null
## 当前是否正面朝上
@export var is_face_up: bool = true
## 翻转动画总时长（秒）
@export var flip_duration: float = 0.35
## 描述字号缩放下限（相对场景基准字号的比值）
@export_range(0.2, 1.0, 0.05) var description_min_font_ratio: float = 0.6
## 翻转补间槽位（同一时刻只保留一条）
var flip_tween: Tween = null
## 当前卡面样式
var _stylebox: StyleBoxFlat
## 当前卡牌类型
var _current_type: StringName = &""
## 已提交的竖排名可见性（用于差量判定）
var _applied_vertical_name_visible: bool = false
## 已提交的弃牌闪烁状态（用于差量判定）
var _applied_discard_blink: bool = false
## 已提交的悬停/选中状态快照（用于差量早退）
var _applied_state: CardVisualState = null
## 当前翻面补间的预计结束毫秒时间戳（0 表示未在翻转）
var _flip_end_ms: int = 0
## 预输入窗口内缓存的一次连续翻转请求
var _pending_flip: bool = false
## 描述标签的场景基准字号（编辑器可调，运行时以本值为基线）
var _description_base_font_size: int = 0
## 描述内容是否超出可视区而可滚动
var _description_scrollable: bool = false
## 描述当前滚动距离（卡面空间像素）
var _description_scroll: float = 0.0
## 描述内容高度（卡面空间像素）
var _description_content_height: float = 0.0
## Buff 显示条（由卡面创建并挂在最上层）
var _buff_bar: BuffBar = null

#==consts==
## 背景颜色定义（带透明度）
const TYPE_COLORS: Dictionary[StringName, Dictionary] = {
	GlobalConstants.DefaultCard.ATTACK: {
		&"normal": Color(0.18, 0.05, 0.06, 1.0),
		&"hover":  Color(0.28, 0.08, 0.09, 1.0),
		&"select": Color(0.38, 0.10, 0.12, 1.0),
		&"border": Color(1.0, 0.28, 0.24, 1.0)
	},
	GlobalConstants.DefaultCard.DEFENCE: {
		&"normal": Color(0.05, 0.12, 0.22, 1.0),
		&"hover":  Color(0.08, 0.18, 0.32, 1.0),
		&"select": Color(0.10, 0.25, 0.42, 1.0),
		&"border": Color(0.20, 0.78, 1.0, 1.0)
	},
	GlobalConstants.DefaultCard.SPELL: {
		&"normal": Color(0.04, 0.16, 0.10, 1.0),
		&"hover":  Color(0.07, 0.24, 0.15, 1.0),
		&"select": Color(0.10, 0.32, 0.20, 1.0),
		&"border": Color(0.22, 0.95, 0.52, 1.0)
	}
}
## 默认底色（不透明深色底板）
const DEFAULT_COLOR: Color = Color(0.06, 0.09, 0.14, 1.0)
## 默认边框色
const DEFAULT_BORDER_COLOR: Color = Color(0.15, 0.85, 1.0, 1.0)
## 弃牌区闪烁单程时长（秒）
const DISCARD_BLINK_HALF_TIME: float = 0.3
## 悬停/选中状态过渡时长（秒）
const STATE_TWEEN_TIME: float = 0.14
## 拒绝翻转的最小横向缩放比
const REJECT_FLIP_MIN_SCALE_X: float = 0.5
## 拒绝翻转单程时长占正常翻面总时长的比例（前向与返向各 1/4）
const REJECT_FLIP_LEG_RATIO: float = 0.25
## 连续翻转预输入窗口时长（秒，结束前该时间内的滚轮输入会缓存一次）
const FLIP_BUFFER_WINDOW: float = 0.2
## 描述字号逐档缩小的步长
const DESCRIPTION_FONT_STEP: int = 4
## 描述滚轮单格的滚动距离（卡面空间像素）
const DESCRIPTION_SCROLL_STEP: float = 6.0
## 属性可用态数值色
const VALUE_TEXT_COLOR: Color = Color(0.95, 0.98, 1.0, 1.0)
## 属性不可用态数值色
const DISABLED_TEXT_COLOR: Color = Color(0.62, 0.7, 0.8, 0.55)
## 属性不可用态图标透明度
const DISABLED_ICON_ALPHA: float = 0.32
## 修正增益差值色（沿用拼点天平增益绿）
const DELTA_GAIN_COLOR: Color = Color(0.45, 1.35, 0.55, 1.0)
## 修正减益差值色（沿用拼点天平减益红）
const DELTA_LOSS_COLOR: Color = Color(1.35, 0.45, 0.45, 1.0)

#==lifecycle==
## 就绪：缓存样式并接线按钮。
## @override
func _ready() -> void:
	_stylebox = background_panel.get_theme_stylebox(&"panel") as StyleBoxFlat
	_stylebox.bg_color = DEFAULT_COLOR
	_description_base_font_size = description_label.get_theme_font_size(&"font_size")
	# 竖排名默认隐藏：场景里该节点默认可见，已提交状态若也写成 false，差量判定会跳过「隐藏」而让它一直显示
	vertical_name_label.visible = false
	_applied_vertical_name_visible = false
	var button: Button = get_node(^"Button")
	button.keep_pressed_outside = true
	button.button_down.connect(_on_button_down_selecting)
	button.button_down.connect(_on_button_down_dragging)
	button.button_up.connect(_on_button_up_releasing_dragging)
	button.gui_input.connect(_on_button_gui_input)
	if card_back and card_back_texture:
		card_back.texture = card_back_texture
	if card_back and not card_back.texture:
		card_back.texture = build_transparent_texture()
	if item and not has_render_key():
		is_face_up = false
	_apply_face_visibility(is_face_up)
	_ensure_buff_bar()

#==query==
## 查询当前卡牌名是否在资源表 card_main_icon 中有登记（无渲染键的卡牌只能背面朝上）。
## @pure
func has_render_key() -> bool:
	if not item or not item.data:
		return false
	var card_name: StringName = item.data.name
	if card_name == &"":
		return false
	return not GlobalConfig.get_resource_path(&"card_main_icon", card_name).is_empty()

#==hooks==
## 数据更新：绑定新卡牌并重绘静态表现。
## @override
func data_update(new_item: RenderItem, _render_event: RenderEvent = RenderEvent.NULL_EVENT) -> void:
	_sync_buff_bar(new_item)
	item = new_item
	item.set_item_size(size)
	if is_node_ready():
		_refresh_ui()
		return
	call_deferred(&"_refresh_ui")
## 渲染更新：只做数据归约与静态表现，并委派状态与闪烁补间判定。
## @override @delegates(tween_update)
func render_update(render_event: RenderEvent = RenderEvent.NULL_EVENT) -> void:
	if not item:
		return
	if _buff_bar:
		_buff_bar.set_expanded(item.selected, true)
	if item.area_name != RenderArea.DefaultArea.HAND:
		_normalize_face_outside_hand()
	_update_vertical_name_visibility()
	tween_update(render_event)
## 补间更新：按状态快照差量提交悬停/选中过渡，并按事件类型判定弃牌闪烁。
## @override
func tween_update(render_event: RenderEvent = RenderEvent.NULL_EVENT) -> void:
	if not item:
		return
	_submit_state_transition()
	if render_event.get_type() != RenderEvent.DefaultType.CARD_ADD:
		return
	var active: bool = item.area_name == RenderArea.DefaultArea.DISCARD
	if active == _applied_discard_blink:
		return
	tween_discard_blink(active)
	if not active and _applied_state:
		_apply_appearance_immediate(_compute_state_appearance(_applied_state))
## 重置卡面到初始状态（用于回收复用）：清空槽位与已提交状态。
## @override
func reset() -> void:
	tween_discard_blink(false)
	state_tween = UIAnimationUtils.clear_tween(state_tween)
	_cancel_flip_tween()
	if _buff_bar:
		_buff_bar.clear()
	item = null
	_current_type = &""
	texture_rect.texture = null
	cost_label.text = ""
	damage_label.text = ""
	cost_delta_label.text = ""
	power_delta_label.text = ""
	cost_label.remove_theme_color_override(&"font_color")
	damage_label.remove_theme_color_override(&"font_color")
	cost_orb.modulate = Color.WHITE
	power_icon.modulate = Color.WHITE
	description_label.text = ""
	_description_scrollable = false
	_description_scroll = 0.0
	_description_content_height = 0.0
	description_label.add_theme_font_size_override(&"font_size", _description_base_font_size)
	description_label.size.y = description_clip.size.y / maxf(description_label.scale.y, 0.001)
	_apply_description_scroll()
	name_label.text = ""
	vertical_name_label.text = ""
	suit_sprite.frame = 0
	_applied_state = null
	_applied_vertical_name_visible = false
	_applied_discard_blink = false
	vertical_name_label.visible = false
	_apply_appearance_immediate(_compute_state_appearance(CardVisualState.new(&"", false, false)))
	scale.x = 1.0
	is_face_up = true
	_apply_face_visibility(true)

#==tween==
## 弃牌区闪烁：按目标状态开启循环闪烁，或关闭并清槽位（单槽位提交）。
## @atomic
func tween_discard_blink(active: bool) -> void:
	_applied_discard_blink = active
	if not active:
		blink_tween = UIAnimationUtils.clear_tween(blink_tween)
		return
	var tween: Tween = create_tween()
	do_discard_blink(tween, _stylebox, _stylebox.bg_color)
	blink_tween = UIAnimationUtils.replace_tween(blink_tween, tween)
## 闪烁装配：让底板在白色与给定底色之间循环往复。
## @atomic
static func do_discard_blink(tween: Tween, stylebox: StyleBoxFlat, base_color: Color) -> void:
	tween.set_loops()
	tween.tween_property(stylebox, ^"bg_color", Color.WHITE, DISCARD_BLINK_HALF_TIME).set_ease(Tween.EASE_IN_OUT).set_trans(Tween.TRANS_LINEAR)
	tween.tween_property(stylebox, ^"bg_color", base_color, DISCARD_BLINK_HALF_TIME).set_ease(Tween.EASE_IN_OUT).set_trans(Tween.TRANS_LINEAR)
## 状态过渡装配：平滑补间底色、边框、阴影与内板颜色。
## @atomic @seam
static func do_state_transition(
	tween: Tween,
	stylebox: StyleBoxFlat,
	plates: Array[ColorRect],
	appearance: StateAppearance,
	tween_bg: bool = true,
	duration_overriding: float = STATE_TWEEN_TIME
) -> void:
	tween.set_parallel(true)
	if tween_bg:
		tween.tween_property(stylebox, ^"bg_color", appearance.bg_color, duration_overriding) \
			.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.tween_property(stylebox, ^"border_color", appearance.border_color, duration_overriding) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.tween_property(stylebox, ^"shadow_color", appearance.shadow_color, duration_overriding) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.tween_property(stylebox, ^"shadow_size", appearance.shadow_size, duration_overriding) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	for plate: ColorRect in plates:
		tween.tween_property(plate, ^"color", appearance.plate_color, duration_overriding) \
			.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
## 翻面装配：水平缩放到 0 后切换正反可见性，再展开回 1。
## @atomic
static func do_flip(tween: Tween, target: Control, on_midpoint: Callable, duration: float) -> void:
	var half_time: float = duration * 0.5
	tween.tween_property(target, ^"scale:x", 0.0, half_time).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	tween.tween_callback(on_midpoint)
	tween.tween_property(target, ^"scale:x", 1.0, half_time).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
## 拒绝翻转装配：无渲染键卡牌缩至约 0.5 后回弹到 1，前向与返向各占正常翻面时长的 1/4。
## @atomic
static func do_reject_flip(tween: Tween, target: Control, min_scale_x: float, leg_duration: float) -> void:
	tween.tween_property(target, ^"scale:x", min_scale_x, leg_duration).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	tween.tween_property(target, ^"scale:x", 1.0, leg_duration).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
## 翻转卡面：控制正反面切换与水平缩放翻转动画（无渲染键卡牌仅允许背面朝上，请求翻正面且带动画时播 1/4 拒绝演出）。
## @atomic
func flip_card(face_up: bool, animated: bool = true) -> void:
	_pending_flip = false
	if not has_render_key():
		is_face_up = false
		_apply_face_visibility(false)
		if not face_up or not animated or flip_duration <= 0.0:
			_cancel_flip_tween()
			scale.x = 1.0
			return
		var leg_time: float = flip_duration * REJECT_FLIP_LEG_RATIO
		var reject_tween: Tween = create_tween()
		do_reject_flip(reject_tween, self, REJECT_FLIP_MIN_SCALE_X, leg_time)
		_flip_end_ms = Time.get_ticks_msec() + roundi(leg_time * 2.0 * 1000.0)
		reject_tween.finished.connect(_on_flip_finished, CONNECT_ONE_SHOT)
		flip_tween = UIAnimationUtils.replace_tween(flip_tween, reject_tween)
		return
	is_face_up = face_up
	if not animated or flip_duration <= 0.0:
		_cancel_flip_tween()
		scale.x = 1.0
		_apply_face_visibility(face_up)
		return
	var next_flip_tween: Tween = create_tween()
	do_flip(next_flip_tween, self, _apply_face_visibility.bind(face_up), flip_duration)
	_flip_end_ms = Time.get_ticks_msec() + roundi(flip_duration * 1000.0)
	next_flip_tween.finished.connect(_on_flip_finished, CONNECT_ONE_SHOT)
	flip_tween = UIAnimationUtils.replace_tween(flip_tween, next_flip_tween)
## 切换卡面正反状态：翻转进行中仅接受结束前 FLIP_BUFFER_WINDOW 秒内的预输入并缓存一次，窗口外丢弃。
## @atomic
func toggle_flip(animated: bool = true) -> void:
	if animated and _is_flip_running():
		if _is_in_flip_buffer_window():
			_pending_flip = true
		return
	flip_card(not is_face_up, animated)
## 按正反状态切换前后端节点可见性。
## @internal
func _apply_face_visibility(face_up: bool) -> void:
	var front_nodes: Array[CanvasItem] = [
		color_rect_parent as CanvasItem,
		$CenterContainer as CanvasItem,
		suit_sprite,
		name_label,
		description_label,
		cost_label,
		cost_orb,
		cost_delta_label,
		damage_label,
		power_icon,
		power_delta_label,
	]
	for node: CanvasItem in front_nodes:
		if node:
			node.visible = face_up
	vertical_name_label.visible = face_up and _applied_vertical_name_visible
	if _buff_bar:
		_buff_bar.visible = face_up
	if card_back:
		card_back.visible = not face_up

#==internal==
## 刷新界面（根据当前 item 的数据重绘静态表现，终止旧状态过渡并瞬时写回真实类型外观）
## @internal
func _refresh_ui() -> void:
	if not item:
		return
	state_tween = UIAnimationUtils.clear_tween(state_tween)
	var data: HandCardPack = item.data
	_current_type = data.get_card_type()
	var can_show_front: bool = has_render_key()
	texture_rect.texture = get_item_main_icon(data.name) if can_show_front else null
	_refresh_attribute_badges(data)
	description_label.text = get_description(data.name)
	_fit_description()
	name_label.text = get_real_name(data.name)
	vertical_name_label.text = get_real_name(data.name)
	suit_sprite.frame = get_suit(data.suit)
	if not can_show_front:
		_cancel_flip_tween()
		is_face_up = false
		scale.x = 1.0
		_apply_face_visibility(false)
	var initial_state: CardVisualState = _collect_visual_state()
	_applied_state = initial_state
	_apply_appearance_immediate(_compute_state_appearance(initial_state))
	render_update()
## 刷新属性徽章：按卡牌类型写入消耗与威力的数值、图标明暗和修正差值。
## @delegates(_apply_badge)
func _refresh_attribute_badges(data: HandCardPack) -> void:
	var is_defence: bool = _current_type == GlobalConstants.DefaultCard.DEFENCE
	var is_spell: bool = _current_type == GlobalConstants.DefaultCard.SPELL
	_apply_badge(cost_orb, cost_label, cost_delta_label, data.modified_cost, data.cost, not is_defence, false)
	_apply_badge(power_icon, damage_label, power_delta_label, data.modified_power, data.power, not is_spell, true)
## 写入单枚属性徽章：可用态显示数值与修正差值，不可用态置灰并显示破折号。
## @internal
func _apply_badge(
	icon_node: CanvasItem,
	value_label: Label,
	delta_label: Label,
	modified_value: int,
	base_value: int,
	available: bool,
	higher_is_better: bool
) -> void:
	if not available:
		icon_node.modulate = Color(1.0, 1.0, 1.0, DISABLED_ICON_ALPHA)
		value_label.text = "—"
		value_label.add_theme_color_override(&"font_color", DISABLED_TEXT_COLOR)
		delta_label.text = ""
		return
	icon_node.modulate = Color.WHITE
	value_label.text = str(modified_value)
	value_label.add_theme_color_override(&"font_color", VALUE_TEXT_COLOR)
	var delta: int = modified_value - base_value
	delta_label.text = ""
	if delta == 0:
		return
	var is_gain: bool = (delta > 0) == higher_is_better
	delta_label.add_theme_color_override(&"font_color", DELTA_GAIN_COLOR if is_gain else DELTA_LOSS_COLOR)
	delta_label.text = ("+%d" % delta) if delta > 0 else str(delta)
## 离开手牌区时归一化正反朝向：有渲染键则翻回正面，无渲染键则直接保持背面与 scale.x=1。
## @internal
func _normalize_face_outside_hand() -> void:
	if not has_render_key():
		flip_card(false, false)
		return
	if not is_face_up:
		flip_card(true)
## 当前翻面补间是否正在运行。
## @pure
func _is_flip_running() -> bool:
	return flip_tween != null and flip_tween.is_valid() and flip_tween.is_running()
## 当前时刻是否处于翻面结束前 FLIP_BUFFER_WINDOW 秒内的预输入窗口。
## @pure
func _is_in_flip_buffer_window() -> bool:
	var remaining_ms: int = _flip_end_ms - Time.get_ticks_msec()
	return remaining_ms <= roundi(FLIP_BUFFER_WINDOW * 1000.0)
## 清空翻面补间槽位及预输入状态。
## @internal
func _cancel_flip_tween() -> void:
	flip_tween = UIAnimationUtils.clear_tween(flip_tween)
	_flip_end_ms = 0
	_pending_flip = false
## 采集当前悬停/选中视觉状态快照。
## @pure
func _collect_visual_state() -> CardVisualState:
	var is_hovered: bool = item != null and item.hovering
	var is_selected: bool = item != null and item.selected
	return CardVisualState.new(_current_type, is_hovered, is_selected)
## 状态通道差量提交：数据未归约前不启动，有差量才提交 state_tween。
## @internal
func _submit_state_transition() -> void:
	if not _stylebox or _current_type == &"":
		return
	var next_state: CardVisualState = _collect_visual_state()
	if next_state.equals(_applied_state):
		return
	_applied_state = next_state
	var appearance: StateAppearance = _compute_state_appearance(next_state)
	_apply_discrete_state_params(appearance)
	var plates: Array[ColorRect] = _collect_plate_rects()
	var tween: Tween = create_tween()
	do_state_transition(tween, _stylebox, plates, appearance, not _applied_discard_blink, STATE_TWEEN_TIME)
	state_tween = UIAnimationUtils.replace_tween(state_tween, tween)
## 根据状态快照纯计算卡面外观参数。
## @pure
func _compute_state_appearance(state: CardVisualState) -> StateAppearance:
	var color_map: Dictionary = TYPE_COLORS.get(state.card_type, {})
	var border_col: Color = DEFAULT_BORDER_COLOR
	var bg_col: Color = DEFAULT_COLOR
	var border_w: int = 3
	var shadow_s: int = 6
	var shadow_a: float = 0.45
	var state_glow: float = 0.0
	if not color_map.is_empty():
		border_col = color_map.get(&"border", DEFAULT_BORDER_COLOR)
		bg_col = color_map[&"normal"]
		if state.hovered:
			bg_col = color_map[&"hover"]
			border_col = border_col.lerp(Color.WHITE, 0.25)
			shadow_s = 8
			shadow_a = 0.6
			state_glow = 0.3
		if state.selected:
			bg_col = color_map[&"select"]
			border_col = border_col.lerp(Color.WHITE, 0.55)
			border_w = 4
			shadow_s = 12
			shadow_a = 0.85
			state_glow = 0.7
	var shadow_col: Color = Color(border_col.r, border_col.g, border_col.b, shadow_a)
	var plate_col: Color = bg_col.lerp(Color(0.06, 0.08, 0.12, 1.0), 0.45)
	return StateAppearance.new(bg_col, border_col, border_w, shadow_s, shadow_col, plate_col, state_glow)
## 瞬时写回全部外观参数（用于首次加载与 reset 回收路径）。
## @internal
func _apply_appearance_immediate(appearance: StateAppearance) -> void:
	_apply_discrete_state_params(appearance)
	if not _stylebox:
		return
	_stylebox.bg_color = appearance.bg_color
	_stylebox.border_color = appearance.border_color
	_stylebox.shadow_size = appearance.shadow_size
	_stylebox.shadow_color = appearance.shadow_color
	for plate: ColorRect in _collect_plate_rects():
		plate.color = appearance.plate_color
## 写入不可补间的离散/着色器状态参数。
## @internal
func _apply_discrete_state_params(appearance: StateAppearance) -> void:
	if _stylebox:
		_stylebox.set_border_width_all(appearance.border_width)
	_apply_card_back_frame(appearance.border_width)
	if sci_fi_overlay:
		sci_fi_overlay.set_instance_shader_parameter(&"accent_color", appearance.border_color)
	if card_back:
		card_back.set_instance_shader_parameter(&"primary_color", appearance.bg_color)
		card_back.set_instance_shader_parameter(&"glow_color", appearance.border_color)
		card_back.set_instance_shader_parameter(&"state_glow", appearance.state_glow)
## 收集内层色块节点列表。
## @pure
func _collect_plate_rects() -> Array[ColorRect]:
	var plates: Array[ColorRect] = []
	if not color_rect_parent:
		return plates
	for child: Node in color_rect_parent.get_children():
		if child is ColorRect:
			plates.append(child as ColorRect)
	return plates
## 手牌区现算竖排名可见性（数据驱动，非动画）。
## @internal
func _update_vertical_name_visibility() -> void:
	if not item or item.area_name != RenderArea.DefaultArea.HAND or not item.render_context:
		return
	var hand_area: RenderArea = item.render_context.get_render_area(item.area_name)
	var show_vertical: bool = hand_area and hand_area.items_pool.size() > 12 and vertical_name_label.text.length() <= 4
	_set_vertical_name_visible(show_vertical)
## 按差量设置竖排名可见性。
## @internal
func _set_vertical_name_visible(visible_flag: bool) -> void:
	if visible_flag == _applied_vertical_name_visible:
		return
	_applied_vertical_name_visible = visible_flag
	vertical_name_label.visible = visible_flag
## 确保 Buff 显示条存在（嵌于卡面顶部状态檐，底边 y=19，向上生长，槽位尺寸固定不撑开卡面）
## @internal
func _ensure_buff_bar() -> void:
	_buff_bar = get_node_or_null(^"Button/BuffBar") as BuffBar
## 把宿主渲染项绑定到 Buff 显示条
## @internal
func _sync_buff_bar(render_item: RenderItem) -> void:
	_ensure_buff_bar()
	if _buff_bar:
		_buff_bar.bind_item(render_item)
		_buff_bar.set_expanded(render_item != null and render_item.selected, false)
## 卡背内缩到正面边框内侧，并把内框尺寸同步给卡背着色器
## @internal
func _apply_card_back_frame(border_width: int) -> void:
	if not card_back or not background_panel:
		return
	var panel_scale: Vector2 = background_panel.scale
	var frame: float = float(border_width) * panel_scale.x
	var inner: Vector2 = background_panel.size * panel_scale - Vector2(frame, frame) * 2.0
	card_back.position = Vector2(frame, frame)
	card_back.size = inner
	var material: ShaderMaterial = card_back.material as ShaderMaterial
	if material:
		material.set_shader_parameter(&"card_size", inner)
## 生成 1×1 透明占位贴图：TextureRect 无贴图时不发出绘制调用，卡背 Shader 不会执行
## @factory
static func build_transparent_texture() -> ImageTexture:
	var image: Image = Image.create(1, 1, false, Image.FORMAT_RGBA8)
	image.fill(Color(0.0, 0.0, 0.0, 0.0))
	return ImageTexture.create_from_image(image)
## 量取自动换行后的文本高度（标签空间像素）
## @pure
static func measure_description_height(font: Font, text: String, wrap_width: float, font_size: int, line_spacing: float) -> float:
	if text.is_empty() or wrap_width <= 0.0 or font_size <= 0:
		return 0.0
	var brk_flags: int = TextServer.BREAK_MANDATORY | TextServer.BREAK_GRAPHEME_BOUND
	var measured: Vector2 = font.get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, wrap_width, font_size, -1, brk_flags)
	var line_height: float = font.get_height(font_size)
	var line_count: int = 1
	if line_height > 0.0:
		line_count = maxi(1, roundi(measured.y / line_height))
	return measured.y + float(line_count - 1) * line_spacing
## 获取当前类型对应的颜色映射
## @pure
func _get_color_map() -> Dictionary:
	return TYPE_COLORS.get(_current_type, {})
## 描述自适应：字号逐档下探到可视区内；仍放不下则开启滚动并复位滚动量。
## @internal
func _fit_description() -> void:
	var font: Font = description_label.get_theme_font(&"font")
	if not font:
		return
	if _description_base_font_size <= 0:
		_description_base_font_size = description_label.get_theme_font_size(&"font_size")
	var text: String = description_label.text
	var wrap_width: float = description_label.size.x
	var view_height: float = description_clip.size.y / maxf(description_label.scale.y, 0.001)
	var line_spacing: float = float(description_label.get_theme_constant(&"line_spacing"))
	var min_font_size: int = _get_description_min_font_size()
	var font_size: int = _description_base_font_size
	var content_height: float = measure_description_height(font, text, wrap_width, font_size, line_spacing)
	while content_height > view_height and font_size > min_font_size:
		font_size = maxi(font_size - DESCRIPTION_FONT_STEP, min_font_size)
		content_height = measure_description_height(font, text, wrap_width, font_size, line_spacing)
	description_label.add_theme_font_size_override(&"font_size", font_size)
	_description_scrollable = content_height > view_height
	_description_content_height = content_height * description_label.scale.y
	_description_scroll = 0.0
	description_label.size.y = maxf(content_height, view_height)
	_apply_description_scroll()
## 描述滚动：按卡面空间像素累加滚动量并提交位置。
## @internal
func _scroll_description(scroll_delta: float) -> void:
	_description_scroll += scroll_delta
	_apply_description_scroll()
## 把已存滚动量提交到标签位置：夹在内容范围后换算回标签空间。
## @internal
func _apply_description_scroll() -> void:
	var max_scroll: float = maxf(_description_content_height - description_clip.size.y, 0.0)
	_description_scroll = clampf(_description_scroll, 0.0, max_scroll)
	description_label.position.y = -_description_scroll / maxf(description_label.scale.y, 0.001)
## 取描述字号缩放下限
## @pure
func _get_description_min_font_size() -> int:
	return maxi(1, roundi(float(_description_base_font_size) * description_min_font_ratio))

#==signals_in==
## 翻面结束回调：清理结束时间戳，若预输入窗口内缓存了请求则无缝续播下一次翻转。
## @signal_once
func _on_flip_finished() -> void:
	_flip_end_ms = 0
	flip_tween = null
	if not _pending_flip:
		return
	_pending_flip = false
	toggle_flip(true)
## 按钮按下：请求选择
## @signal_listener
func _on_button_down_selecting() -> void:
	if item:
		item.request_selecting()
## 按钮按下：请求拖动
## @signal_listener
func _on_button_down_dragging() -> void:
	if item:
		item.request_dragging()
## 按钮抬起：请求释放拖动（收尾演出由面板接管后再结束拖拽）
## @signal_listener
func _on_button_up_releasing_dragging() -> void:
	if item:
		item.request_releasing()
## 按钮滚轮：卡牌被选中且描述溢出可视区时滚动描述。
## @signal_listener
func _on_button_gui_input(event: InputEvent) -> void:
	var wheel: InputEventMouseButton = event as InputEventMouseButton
	if not wheel or not wheel.pressed:
		return
	if wheel.button_index != MOUSE_BUTTON_WHEEL_UP and wheel.button_index != MOUSE_BUTTON_WHEEL_DOWN:
		return
	if not _description_scrollable or not item or not item.selected:
		return
	var scroll_delta: float = -DESCRIPTION_SCROLL_STEP if wheel.button_index == MOUSE_BUTTON_WHEEL_UP else DESCRIPTION_SCROLL_STEP
	_scroll_description(scroll_delta)
	get_viewport().set_input_as_handled()
