## 速度值徽标：与顶部等级徽标同等重量，居中紧排显示速度标识与数值，悬停通过原生 tooltip_text 显示速度。
extends Control

#==consts==
## 未接入数据时的占位文本
const PLACEHOLDER_TEXT: String = "--"

#==nodes==
## 速度数值标签（兼容居中容器与直属子节点两种层级）
@onready var value_label: Label = get_node_or_null(^"CenterRow/ValueLabel") as Label
## 速度标识图标标签
@onready var glyph_label: Label = get_node_or_null(^"CenterRow/GlyphLabel") as Label
## 徽标底板
@onready var badge_plate: Control = get_node_or_null(^"BadgePlate") as Control

#==vars==
## 当前缓存的速度值
var _speed: int = 0
## 是否已注入有效速度值
var _has_speed: bool = false

#==lifecycle==
## 就绪：兜底查找子节点并初始化占位显示与悬浮提示
## @hook
func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_PASS
	if not value_label:
		value_label = get_node_or_null(^"ValueLabel") as Label
	if not glyph_label:
		glyph_label = get_node_or_null(^"GlyphLabel") as Label
	_refresh_display()
	if GlobalConfig and not GlobalConfig.resource_packs_reloaded.is_connected(_refresh_display):
		GlobalConfig.resource_packs_reloaded.connect(_refresh_display)

#==public_methods==
## 设置速度值
## @internal
func set_speed(value: int) -> void:
	_speed = value
	_has_speed = true
	_refresh_display()
	if GlobalConfig and not GlobalConfig.resource_packs_reloaded.is_connected(_refresh_display):
		GlobalConfig.resource_packs_reloaded.connect(_refresh_display)

## 清空速度值并恢复占位显示
## @internal
func clear_speed() -> void:
	_speed = 0
	_has_speed = false
	_refresh_display()
	if GlobalConfig and not GlobalConfig.resource_packs_reloaded.is_connected(_refresh_display):
		GlobalConfig.resource_packs_reloaded.connect(_refresh_display)

## 读取当前缓存的速度值
## @pure
func get_speed() -> int:
	return _speed

#==private_methods==
## 同步徽标文本与原生 tooltip_text
func _refresh_display() -> void:
	var tip: String = GlobalConfig.get_text(&"nfn:ui_speed_tooltip", [_speed]) if _has_speed else GlobalConfig.get_text(&"nfn:ui_speed_tooltip_empty")
	tooltip_text = tip
	if badge_plate:
		badge_plate.tooltip_text = tip
	if value_label:
		value_label.text = "%d" % _speed if _has_speed else PLACEHOLDER_TEXT
		value_label.tooltip_text = tip
	if glyph_label:
		glyph_label.tooltip_text = tip
