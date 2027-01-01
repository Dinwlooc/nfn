## Buff 槽位控件：底板、缩略图、兜底字符与层数角标的固定结构及尺寸/样式装配（节点结构见 buff_slot.tscn）。
extends Control

#==assembly==
## 按导出尺寸配置内部节点的位置、尺寸与字号
## @side_effect
func apply_layout(icon_size: float, count_font_size: int) -> void:
	custom_minimum_size = Vector2(icon_size, icon_size)
	size = Vector2(icon_size, icon_size)
	pivot_offset = Vector2(icon_size, icon_size) * 0.5
	var bg: Panel = get_node(^"Bg") as Panel
	bg.position = Vector2.ZERO
	bg.size = Vector2(icon_size, icon_size)
	var icon: TextureRect = get_node(^"Icon") as TextureRect
	var inner_size: float = maxf(icon_size - 2.0, 1.0)
	icon.position = Vector2(1.0, 1.0)
	icon.size = Vector2(inner_size, inner_size)
	var fallback: Label = get_node(^"Fallback") as Label
	fallback.position = Vector2.ZERO
	fallback.size = Vector2(icon_size, icon_size)
	fallback.add_theme_font_size_override(&"font_size", count_font_size)
	var count_label: Label = get_node(^"Count") as Label
	count_label.position = Vector2(0.0, icon_size * 0.25)
	count_label.size = Vector2(icon_size + 2.0, icon_size * 0.75 + 2.0)
	count_label.pivot_offset = count_label.size * 0.75
	count_label.add_theme_font_size_override(&"font_size", count_font_size)

## 给底板装配新的 StyleBoxFlat
## @side_effect
func apply_style(style: StyleBoxFlat) -> void:
	var bg: Panel = get_node(^"Bg") as Panel
	bg.add_theme_stylebox_override(&"panel", style)
