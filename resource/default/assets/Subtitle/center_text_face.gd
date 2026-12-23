## 中央文本表现：只对接 CenterTextManager，显示当前条目文本；未开局一律闪烁，开局即停闪。
## 显隐淡入淡出（visibility_tween）与呼吸闪烁（blink_tween）为两条正交通道，由差量快照避免重复刷新打断演出。
extends Control

#==consts==
## 闪烁的单程时长（秒）
const BLINK_HALF_TIME: float = 0.6
## 闪烁透明度下限（不低于 0.3）
const BLINK_MIN_ALPHA: float = 0.3
## 淡入时长（秒）
const FADE_IN_DURATION: float = 0.18
## 淡出时长（秒）
const FADE_OUT_DURATION: float = 0.18
## 自适应字号最小像素
const MIN_FONT_SIZE: int = 16
## 自适应字号逐档递减步长
const FONT_SIZE_STEP: int = 2

#==nodes==
## 背板节点
@onready var backdrop_panel: Panel = $BackdropPanel
## 文本节点
@onready var label: Label = $Label

#==vars==
## 关联渲染根
@export var render_control: RenderControl = null
## 显隐淡入淡出补间槽位（写根节点透明度）
var visibility_tween: Tween = null
## 呼吸闪烁补间槽位（写文本节点透明度）
var blink_tween: Tween = null
## 文本管理器缓存
var _text_manager: CenterTextManager = null
## 渲染状态管理器
var _state: RenderStateManager = null
## 文本初始基准字号
var _base_font_size: int = 0
## 已提交的显示文本快照
var _applied_text: String = ""
## 已提交的显隐态快照
var _applied_visible: bool = false
## 已提交的闪烁态快照
var _applied_blinking: bool = false

#==lifecycle==
## 就绪：忽略鼠标、初始化样式并接入文本管理器。
## @override
func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	if backdrop_panel:
		backdrop_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_base_font_size = label.get_theme_font_size(&"font_size")
	visible = false
	modulate.a = 0.0
	_applied_visible = false
	_setup_label()
	_bind_text_manager()
## 退出场景树：清理双补间槽位并断开全部监听连接。
## @override
func _exit_tree() -> void:
	visibility_tween = UIAnimationUtils.clear_tween(visibility_tween)
	blink_tween = UIAnimationUtils.clear_tween(blink_tween)
	_unbind_text_manager()

#==binding==
## 接入文本管理器与开局标志。
## @signal_listener
func _bind_text_manager() -> void:
	if not render_control or not render_control.render_context:
		return
	var context: RenderContext = render_control.render_context
	_text_manager = context.text_manager
	_state = context.state_manager
	if _text_manager:
		_text_manager.entries_changed.connect(_on_entries_changed)
	if _state:
		_state.game_started_notified.connect(_on_game_started_notified, CONNECT_ONE_SHOT)
	_refresh_text()
## 断开文本管理器与开局标志监听。
## @signal_listener
func _unbind_text_manager() -> void:
	if _text_manager and _text_manager.entries_changed.is_connected(_on_entries_changed):
		_text_manager.entries_changed.disconnect(_on_entries_changed)
	if _state and _state.game_started_notified.is_connected(_on_game_started_notified):
		_state.game_started_notified.disconnect(_on_game_started_notified)
	_text_manager = null
	_state = null

#==text==
## 隐藏文本并停止闪烁（提交淡出，终态回调再隐藏节点）。
## @side_effect
func hide_text() -> void:
	_submit_blink(false)
	_submit_visibility(false)

#==assembly==
## 淡入淡出装配：把目标 CanvasItem 的透明度补间到目标值。
## @atomic @seam
static func do_fade(
	tween: Tween,
	target: CanvasItem,
	target_alpha: float,
	duration_overriding: float = FADE_IN_DURATION
) -> void:
	tween.tween_property(target, ^"modulate:a", target_alpha, duration_overriding) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
## 呼吸闪烁装配：让目标 CanvasItem 的透明度在 1.0 与下限之间循环往复。
## @atomic @seam
static func do_blink(
	tween: Tween,
	target: CanvasItem,
	min_alpha_overriding: float = BLINK_MIN_ALPHA,
	half_duration_overriding: float = BLINK_HALF_TIME
) -> void:
	tween.set_loops()
	tween.tween_property(target, ^"modulate:a", min_alpha_overriding, half_duration_overriding) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tween.tween_property(target, ^"modulate:a", 1.0, half_duration_overriding) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)

#==internal==
## 按条目差量刷新文本、显隐与闪烁通道；重复刷新不打断进行中的闪烁。
## @internal
func _refresh_text() -> void:
	var next_text: String = _text_manager.get_first_text() if _text_manager else ""
	var next_visible: bool = not next_text.is_empty()
	var next_blinking: bool = next_visible and _state != null and not _state.game_started
	if next_visible and next_text != _applied_text:
		_applied_text = next_text
		label.text = next_text
		_fit_font_size()
	_submit_visibility(next_visible)
	_submit_blink(next_blinking)
## 显隐通道差量提交：状态未变即早退，淡出在终态回调中隐藏节点。
## @internal
func _submit_visibility(next_visible: bool) -> void:
	if next_visible == _applied_visible:
		return
	_applied_visible = next_visible
	if next_visible:
		visible = true
		var fade_in_tween: Tween = create_tween()
		do_fade(fade_in_tween, self, 1.0, FADE_IN_DURATION)
		visibility_tween = UIAnimationUtils.replace_tween(visibility_tween, fade_in_tween)
		return
	var fade_out_tween: Tween = create_tween()
	do_fade(fade_out_tween, self, 0.0, FADE_OUT_DURATION)
	fade_out_tween.finished.connect(_on_fade_out_finished, CONNECT_ONE_SHOT)
	visibility_tween = UIAnimationUtils.replace_tween(visibility_tween, fade_out_tween)
## 呼吸通道差量提交：状态未变即早退，避免重复刷新重置透明度。
## @internal
func _submit_blink(next_blinking: bool) -> void:
	if next_blinking == _applied_blinking:
		return
	_applied_blinking = next_blinking
	if not next_blinking:
		blink_tween = UIAnimationUtils.clear_tween(blink_tween)
		label.modulate.a = 1.0
		return
	label.modulate.a = 1.0
	var next_blink_tween: Tween = create_tween()
	do_blink(next_blink_tween, label, BLINK_MIN_ALPHA, BLINK_HALF_TIME)
	blink_tween = UIAnimationUtils.replace_tween(blink_tween, next_blink_tween)
## 按文本矩形宽高使用 Font.get_multiline_string_size 自适应字号，最小降到 MIN_FONT_SIZE。
## @internal
func _fit_font_size() -> void:
	var font: Font = label.get_theme_font(&"font")
	if not font:
		return
	var base_size: int = _base_font_size if _base_font_size > 0 else label.get_theme_font_size(&"font_size")
	var available_size: Vector2 = label.size
	if available_size.x <= 0.0 or available_size.y <= 0.0:
		return
	var brk_flags: int = TextServer.BREAK_MANDATORY | TextServer.BREAK_WORD_BOUND | TextServer.BREAK_GRAPHEME_BOUND
	var font_size: int = base_size
	var measured: Vector2 = font.get_multiline_string_size(
		label.text,
		label.horizontal_alignment,
		available_size.x,
		font_size,
		-1,
		brk_flags
	)
	while (measured.y > available_size.y or measured.x > available_size.x) and font_size > MIN_FONT_SIZE:
		font_size = maxi(font_size - FONT_SIZE_STEP, MIN_FONT_SIZE)
		measured = font.get_multiline_string_size(
			label.text,
			label.horizontal_alignment,
			available_size.x,
			font_size,
			-1,
			brk_flags
		)
	label.add_theme_font_size_override(&"font_size", font_size)
## 文本样式：居中、换行裁剪并忽略鼠标。
## @internal
func _setup_label() -> void:
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.clip_contents = true
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE

#==signals_in==
## 文本条目变更回调。
## @signal_listener
func _on_entries_changed() -> void:
	_refresh_text()
## 开局通知回调。
## @signal_once
func _on_game_started_notified() -> void:
	_refresh_text()
## 淡出完成回调：仅当目标仍为隐藏态时隐藏节点并清空显示文本。
## @signal_once
func _on_fade_out_finished() -> void:
	if _applied_visible:
		return
	visible = false
	_applied_text = ""
	label.text = ""
