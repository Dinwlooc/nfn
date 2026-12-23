## 行动点图文指示器：放大直接显示 n 与 / ↻m，m 为每回合初始行动点而非上限。
## 自绘小环形箭头避免缩放发糊；当 n > m 时高亮 n 为青金色；悬停通过原生 tooltip_text 说明规则。
extends Control

#==consts==
## 常规行动点主色（亮黄）
const COLOR_AP_NORMAL: Color = Color(1.0, 0.92, 0.28, 1.0)
## 超出每回合初始行动点时的高亮色（青金）
const COLOR_AP_OVER: Color = Color(0.46, 1.0, 0.86, 1.0)
## 次级文本色（/ 与 ↻m）
const COLOR_INIT_SECONDARY: Color = Color(0.84, 0.86, 0.90, 0.94)
## 图标常规色
const COLOR_ICON_NORMAL: Color = Color(0.96, 0.88, 0.22, 1.0)
## 图标超额色
const COLOR_ICON_OVER: Color = Color(0.42, 1.0, 0.84, 1.0)
## 自绘环形箭头中心（相对本节点左上角）
const CYCLE_CENTER: Vector2 = Vector2(72.5, 18.0)
## 自绘环形箭头半径
const CYCLE_RADIUS: float = 4.6

#==nodes==
## 数值标签（显示当前行动点 n）。
@onready var label: Label = $Label
## 图标控件（可选，若不存在则忽略）。
@onready var icon: Control = $Icon
## 斜杠分隔标签（可选）。
@onready var slash_label: Label = get_node_or_null(^"SlashLabel") as Label
## 初始行动点副标签（显示 m 或 / ↻m，可选）。
@onready var init_label: Label = get_node_or_null(^"InitLabel") as Label
## 底部仓板（可选，挂载 tooltip_text）。
@onready var bay_plate: Control = get_node_or_null(^"APBayPlate") as Control

#==vars==
## 当前行动点缓存
var _ap_current: int = 0
## 每回合初始行动点缓存
var _ap_init: int = 0
## 隔离后的图标样式
var _icon_style: StyleBoxFlat = null

#==lifecycle==
## 就绪：隔离图标样式并刷新默认悬浮提示与环形箭头
## @hook
func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_PASS
	_isolate_icon_style()
	_refresh_tooltip()
	queue_redraw()
	if GlobalConfig and not GlobalConfig.resource_packs_reloaded.is_connected(_refresh_tooltip):
		GlobalConfig.resource_packs_reloaded.connect(_refresh_tooltip)

#==hooks==
## 自绘每回合循环箭头，保证在 0.8× 与 1.5× 下均锐利可读
## @hook
func _draw() -> void:
	if not slash_label or not init_label:
		return
	var shadow_color: Color = Color(0.04, 0.03, 0.05, 0.88)
	_draw_cycle_arrow(CYCLE_CENTER + Vector2(0.0, 0.6), CYCLE_RADIUS, shadow_color, 2.6)
	_draw_cycle_arrow(CYCLE_CENTER, CYCLE_RADIUS, COLOR_INIT_SECONDARY, 1.45)

#==public_methods==
## 更新标签文本与视觉状态（兼容现有 StatusUiUpdater 调用）。
func update_text(current: int, max_overriding: int) -> void:
	_ap_current = maxi(0, current)
	_ap_init = maxi(0, max_overriding)
	var is_over: bool = _ap_current > _ap_init
	var primary_color: Color = COLOR_AP_OVER if is_over else COLOR_AP_NORMAL
	if label:
		if init_label and slash_label:
			label.text = "%d" % _ap_current
			slash_label.text = "/"
			slash_label.add_theme_color_override(&"font_color", COLOR_INIT_SECONDARY)
			init_label.text = "%d" % _ap_init
			init_label.add_theme_color_override(&"font_color", COLOR_INIT_SECONDARY)
		if init_label and not slash_label:
			label.text = "%d" % _ap_current
			init_label.text = "/ %d" % _ap_init
			init_label.add_theme_color_override(&"font_color", COLOR_INIT_SECONDARY)
		if not init_label:
			label.text = "%d / %d" % [_ap_current, _ap_init]
		label.add_theme_color_override(&"font_color", primary_color)
	_apply_icon_state(is_over)
	_refresh_tooltip()
	queue_redraw()

## 更新图标（例如改变纹理或颜色），保持既有接口兼容。
func update_icon(new_texture: Texture2D = null, new_color: Color = Color.WHITE) -> void:
	if not icon:
		return
	if icon is TextureRect:
		if new_texture:
			(icon as TextureRect).texture = new_texture
		(icon as TextureRect).modulate = new_color
		return
	_isolate_icon_style()
	if _icon_style:
		_icon_style.bg_color = new_color

#==private_methods==
## 绘制带箭头的缺口圆弧循环标
func _draw_cycle_arrow(center: Vector2, radius: float, color: Color, width: float) -> void:
	var start_angle: float = -PI * 0.18
	var end_angle: float = PI * 1.48
	draw_arc(center, radius, start_angle, end_angle, 20, color, width, true)
	var tip: Vector2 = center + Vector2(cos(start_angle), sin(start_angle)) * radius
	var tangent: Vector2 = Vector2(sin(start_angle), -cos(start_angle))
	var normal: Vector2 = Vector2(cos(start_angle), sin(start_angle))
	var back: Vector2 = tip - tangent * 3.1
	var tri: PackedVector2Array = PackedVector2Array([
		tip + tangent * 0.8,
		back + normal * 2.2,
		back - normal * 2.0,
	])
	draw_colored_polygon(tri, color)

## 隔离图标面板样式避免多实例共享修改
func _isolate_icon_style() -> void:
	if _icon_style or not icon or not (icon is Panel):
		return
	var panel: Panel = icon as Panel
	var base_style: StyleBoxFlat = panel.get_theme_stylebox(&"panel") as StyleBoxFlat
	_icon_style = base_style.duplicate() as StyleBoxFlat if base_style else StyleBoxFlat.new()
	_icon_style.resource_local_to_scene = true
	panel.add_theme_stylebox_override(&"panel", _icon_style)

## 依据是否高于每回合初始值切换图标高亮
func _apply_icon_state(is_over: bool) -> void:
	if not icon or not (icon is Panel):
		return
	_isolate_icon_style()
	if not _icon_style:
		return
	var c: Color = COLOR_ICON_OVER if is_over else COLOR_ICON_NORMAL
	_icon_style.bg_color = c
	_icon_style.shadow_color = Color(c.r, c.g, c.b, 0.72)

## 刷新原生 tooltip_text（直陈句，无括号补记）
func _refresh_tooltip() -> void:
	var tip: String = GlobalConfig.get_text(&"nfn:ui_ap_tooltip", [_ap_current, _ap_init])
	tooltip_text = tip
	if bay_plate:
		bay_plate.tooltip_text = tip
	if label:
		label.tooltip_text = tip
	if slash_label:
		slash_label.tooltip_text = tip
	if init_label:
		init_label.tooltip_text = tip
