## Buff 槽位视图构建与文本解析：槽位样式工厂、网格几何与 Buff 名称/层数/悬停文本的纯计算，无节点状态。
extends RefCounted

#==constants==
## 槽位默认深黑底色
const SLOT_BG_COLOR: Color = Color(0.06, 0.04, 0.06, 0.90)
## 槽位默认细边框强调色
const DEFAULT_BORDER_COLOR: Color = Color("#6E82A0")
## 按 Buff 键映射的危险态细边框色
const BUFF_BORDER_COLORS: Dictionary[StringName, Color] = {
	&"burn": Color("#E84A18"),
	&"ignite": Color("#FFB82E"),
}
## 槽位圆角半径
const SLOT_CORNER_RADIUS: int = 3
## 槽位边框宽度
const SLOT_BORDER_WIDTH: int = 1
## 槽位暗阴影颜色
const SLOT_SHADOW_COLOR: Color = Color(0.0, 0.0, 0.0, 0.65)
## 槽位暗阴影尺寸
const SLOT_SHADOW_SIZE: int = 2

#==style factory==
## 创建独立的槽位 StyleBoxFlat
## @factory
static func make_slot_style(bg_color: Color, border_color: Color) -> StyleBoxFlat:
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = bg_color
	style.border_color = border_color
	style.set_border_width_all(SLOT_BORDER_WIDTH)
	style.set_corner_radius_all(SLOT_CORNER_RADIUS)
	style.shadow_color = SLOT_SHADOW_COLOR
	style.shadow_size = SLOT_SHADOW_SIZE
	return style

#==geometry==
## 计算槽位在指定容器高度下的局部坐标
## @pure
static func calc_slot_pos_in_height(index: int, container_height: float, columns: int, icon_size: float, icon_gap: float) -> Vector2:
	var cols: int = maxi(columns, 1)
	var col: int = index % cols
	var row_from_bottom: int = index / cols
	return Vector2(
		col * (icon_size + icon_gap),
		container_height - icon_size - row_from_bottom * (icon_size + icon_gap)
	)

## 按行数计算容器高度
## @pure
static func compute_height_for_rows(rows: int, icon_size: float, icon_gap: float) -> float:
	if rows <= 0:
		return 0.0
	return rows * icon_size + maxi(rows - 1, 0) * icon_gap

## 计算容器固定列宽
## @pure
static func compute_width(columns: int, icon_size: float, icon_gap: float) -> float:
	var cols: int = maxi(columns, 1)
	return cols * icon_size + maxi(cols - 1, 0) * icon_gap

#==text and colors==
## 格式化层数角标文本（<=1 隐藏，>=99 显示 "99+"）
## @pure
static func format_stack_text(stack_count: int) -> String:
	if stack_count <= 1:
		return ""
	if stack_count >= 99:
		return "99+"
	return str(stack_count)

## 取 Buff 键对应的细边框强调色
## @pure
static func get_border_color(buff_key: StringName) -> Color:
	return BUFF_BORDER_COLORS.get(buff_key, DEFAULT_BORDER_COLOR)

## 取缺省图标上显示的简短字符
## @pure
static func get_short_label(pack: BuffPack) -> String:
	var display_name: String = get_display_name(pack)
	if display_name.is_empty():
		return "?"
	return display_name.substr(0, 1)

## 取本地化显示名（缺失时回落 Buff 键）
## @pure
static func get_display_name(pack: BuffPack) -> String:
	var raw_name: Variant = pack.render_values.get(BuffRenderKeys.NAME, &"")
	var name_key: StringName = StringName(str(raw_name)) if raw_name != null else &""
	if name_key == &"":
		return String(pack.buff)
	var translated: String = GlobalConfig.get_translation(name_key)
	if translated.is_empty() or translated == String(name_key):
		return String(pack.buff)
	return translated

## 组装单条 Buff 的悬停文本：名称、层数与描述
## @pure
static func build_tooltip(pack: BuffPack) -> String:
	var title: String = get_display_name(pack)
	if pack.stack_count > 1:
		title += " ×" + str(pack.stack_count)
	var raw_desc: Variant = pack.render_values.get(BuffRenderKeys.DESCRIPTION, &"")
	var desc_key: StringName = StringName(str(raw_desc)) if raw_desc != null else &""
	var description: String = ""
	if desc_key != &"":
		description = GlobalConfig.get_translation(desc_key)
		if description == String(desc_key):
			description = ""
	if description.is_empty():
		return title
	return title + "\n" + description
