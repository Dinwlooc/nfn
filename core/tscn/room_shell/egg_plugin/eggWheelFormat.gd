## 轮盘格式化：怀表配色、道具文案与贴图解析、扇区样式与 SVG 纹理构建，纯静态无节点依赖。
extends RefCounted

#==color palette==
## 怀表金色强调
const WATCH_GOLD_COLOR: Color = Color(0.8980392, 0.78039217, 0.47843137, 1.0)
## 怀表金色弱化（刻度线）
const WATCH_GOLD_SOFT_COLOR: Color = Color(0.7882353, 0.68235296, 0.43137255, 0.65)
## 怀表深色底
const WATCH_BASE_COLOR: Color = Color(0.0627451, 0.078431375, 0.11764706, 0.94)
## 扇区未选中底色
const SECTOR_IDLE_BG: Color = Color(0.11372549, 0.13725491, 0.2, 0.94)
## 扇区选中底色
const SECTOR_ACTIVE_BG: Color = Color(0.18039216, 0.21568628, 0.30588236, 0.98)
## 扇区未选中边框
const SECTOR_IDLE_BORDER: Color = Color(0.36078432, 0.41568628, 0.53333336, 0.85)
## 选中扇区调制色
const SELECTED_SECTOR_MODULATE: Color = Color(1.0, 1.0, 1.0, 1.0)
## 未选中扇区调制色
const UNSELECTED_SECTOR_MODULATE: Color = Color(0.74, 0.76, 0.82, 0.88)
## 默认内环死区半径
const DEFAULT_DEAD_ZONE_RADIUS: float = 42.0
## 占位道具蛋的兜底颜色
const EGG_FALLBACK_COLOR: Color = Color(0.96, 0.90, 0.78, 1.0)
## 占位道具番茄的兜底颜色
const TOMATO_FALLBACK_COLOR: Color = Color(0.85, 0.28, 0.25, 1.0)

#==behavior ids==
## 行为枚举：标点
const BEHAVIOR_PING: int = 0
## 行为枚举：表情
const BEHAVIOR_EMOTE: int = 1
## 行为枚举：投掷物
const BEHAVIOR_PROJECTILE: int = 2

#==resource paths==
## 蛋道具预置贴图路径
const EGG_TEXTURE_PATH: String = "res://core/tscn/room_shell/egg_plugin/assets/egg_item_0.svg"
## 番茄道具预置贴图路径
const TOMATO_TEXTURE_PATH: String = "res://core/tscn/room_shell/egg_plugin/assets/egg_item_1.svg"
## 标点程序化图标路径
const PING_ICON_PATH: String = "procedural://ping_marker"
## 表情程序化图标路径
const EMOTE_ICON_PATH: String = "procedural://emote_bubble"
## 标点图标内联 SVG
const PING_SVG: String = "<svg xmlns='http://www.w3.org/2000/svg' width='48' height='48'><circle cx='24' cy='24' r='16' fill='none' stroke='#e5c77a' stroke-width='3'/><circle cx='24' cy='24' r='9' fill='none' stroke='#e5c77a' stroke-width='2' opacity='0.8'/><circle cx='24' cy='24' r='4' fill='#f5e6c8'/></svg>"
## 表情图标内联 SVG
const EMOTE_SVG: String = "<svg xmlns='http://www.w3.org/2000/svg' width='48' height='48'><circle cx='24' cy='24' r='17' fill='#1c2334' stroke='#e5c77a' stroke-width='3'/><circle cx='18' cy='20' r='2.5' fill='#f5e6c8'/><circle cx='30' cy='20' r='2.5' fill='#f5e6c8'/><path d='M16 28 Q24 35 32 28' fill='none' stroke='#e5c77a' stroke-width='2.8' stroke-linecap='round'/></svg>"

#==item lookups==
## 占位道具 id 对应的预置贴图路径
## @pure
static func item_texture_path(item_id: int) -> String:
	match item_id:
		0:
			return EGG_TEXTURE_PATH
		_:
			return TOMATO_TEXTURE_PATH

## 占位道具 id 对应的槽位语义键
## @pure
static func item_label_key(item_id: int) -> StringName:
	match item_id:
		0:
			return &"projectile_egg"
		_:
			return &"projectile_tomato"

## 占位道具 id 对应的中文显示名
## @pure
static func item_display_name(item_id: int) -> String:
	match item_id:
		0:
			return "蛋"
		_:
			return "番茄"

## 占位道具 id 对应的兜底颜色
## @pure
static func fallback_color(item_id: int) -> Color:
	return EGG_FALLBACK_COLOR if item_id == 0 else TOMATO_FALLBACK_COLOR

## 读取占位道具预置贴图；资源不存在或不可加载时返回 null
## @nullable_pure
static func load_item_texture(item_id: int) -> Texture2D:
	var texture_path: String = item_texture_path(item_id)
	if not ResourceLoader.exists(texture_path):
		return null
	var resource: Resource = load(texture_path)
	return resource as Texture2D

#==builders==
## 构建扇区/气泡用的怀表风 StyleBoxFlat
## @pure
static func build_sector_style(bg_color: Color, border_color: Color, border_width: int) -> StyleBoxFlat:
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = bg_color
	style.border_color = border_color
	style.set_border_width_all(border_width)
	style.set_corner_radius_all(14)
	style.set_content_margin_all(6.0)
	return style

## 从内联 SVG 字符串构造纹理；失败时返回 null
## @nullable_pure
static func build_svg_texture(svg_markup: String) -> Texture2D:
	var img: Image = Image.new()
	var err: Error = img.load_svg_from_string(svg_markup)
	if err != OK:
		return null
	return ImageTexture.create_from_image(img)

## 按视口尺寸钳位轮盘左上角坐标，使其中心尽量对齐指针且不越界
## @pure
static func clamp_wheel_position(screen_pos: Vector2, wheel_size: Vector2, viewport_size: Vector2) -> Vector2:
	var desired: Vector2 = screen_pos - wheel_size * 0.5
	if viewport_size.x <= 0.0 or viewport_size.y <= 0.0:
		return Vector2(maxf(0.0, desired.x), maxf(0.0, desired.y))
	var max_x: float = maxf(0.0, viewport_size.x - wheel_size.x)
	var max_y: float = maxf(0.0, viewport_size.y - wheel_size.y)
	return Vector2(clampf(desired.x, 0.0, max_x), clampf(desired.y, 0.0, max_y))
