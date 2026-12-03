## 面板背景：把角色色系解算成面板配色，驱动混色层与四段装饰带。
## 合并原详细风与扁平风两套场景：外框与角标取详细风的层次，内板取扁平风的留白。
## 色系入口为 apply_color_scheme（颜色 + 配色类型的数组），空数组即回落既有橙红基调。
extends Control

#==consts==
## 配色解算件
const PanelPalette = preload("panel_palette.gd")
## 混色层节点名
const N_WASH: StringName = &"TintWash_三色混合定基调"
## 扁平内板节点名
const N_PLATE: StringName = &"InnerPlateFlat_纯色留白托数值"
## 描边带节点名
const N_BORDER: StringName = &"BorderRich_三层描边立层次"
## 角标带节点名
const N_BRACKETS: StringName = &"CornerBrackets_四角括号锁视区"
## 刻度带节点名
const N_GRID: StringName = &"GridTicks_等距刻度给仪表语义"
## 脊饰带节点名
const N_CREST: StringName = &"CrestHeader_顶脊作标题锚"
## 底盘纹样节点名
const N_PATTERN: StringName = &"PlatePattern_虎皮纹"
## 随动深度：底板与描边取同一档，整块背景作为一个单位随指针移动；刻度与角标再逐档加深。
const BAND_DEPTHS: Dictionary = {
	&"InnerPlateFlat_纯色留白托数值": 0.34,
	&"PlatePattern_虎皮纹": 0.34,
	&"TintWash_三色混合定基调": 0.34,
	&"BorderRich_三层描边立层次": 0.34,
	&"GridTicks_等距刻度给仪表语义": 0.48,
	&"CornerBrackets_四角括号锁视区": 0.68,
	&"CrestHeader_顶脊作标题锚": 0.80,
}
## 悬停强调时长（秒）
const HOVER_TIME: float = 0.18

#==vars==
## 当前配色角色表
var _palette: PanelPaletteResult = null
## 当前底盘纹样模式（0 关闭，与角色配置同枚举）
var _pattern_mode: int = 0
## 内板样式（只复制一次，之后改色不反复创建）
var _plate_style: StyleBoxFlat = null
## 悬停补间槽位：再次进出时接管旧补间，不叠加
var _hover_tween: Tween = null

#==lifecycle==
## 就绪：先落默认配色，再接尺寸、悬停与内板样式。
## @hook
func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_PASS
	_capture_plate_style()
	clear_color_scheme()
	mouse_entered.connect(_on_mouse_entered)
	mouse_exited.connect(_on_mouse_exited)

#==public_methods==
## 应用色系：entries 为 PanelColorEntry 数组，允许为空或任意组合。
## @facade
func apply_color_scheme(entries: Array[PanelColorEntry]) -> void:
	_apply_entries(entries)

## 清空色系：无任何颜色数据时回到黑白无光的默认观感。
## @facade
func clear_color_scheme() -> void:
	var entries: Array[PanelColorEntry] = []
	_pattern_mode = 0
	_apply_entries(entries)

## 应用角色配置：主色、配色与光源色转成色系；白色为「未配置」哨兵，不参与混色。
## @facade
func apply_profile(profile: CharacterProfile) -> void:
	if profile == null:
		return
	var entries: Array[PanelColorEntry] = []
	if profile.primary_color != Color.WHITE:
		entries.append(PanelColorEntry.of(profile.primary_color, PanelColorEntry.Slot.MAIN))
	for accent: Color in profile.accent_colors:
		if accent != Color.WHITE:
			entries.append(PanelColorEntry.of(accent, PanelColorEntry.Slot.ACCENT))
	if profile.light_color != Color.WHITE:
		entries.append(PanelColorEntry.of(profile.light_color, PanelColorEntry.Slot.LIGHT))
	_pattern_mode = int(profile.surface_pattern)
	_apply_entries(entries)

## 把四条装饰带登记进层视差运行时，与面板既有层共用同一套指针随动。
## @facade
func bind_parallax(runtime: RefCounted) -> void:
	if runtime == null or not runtime.has_method(&"add"):
		return
	for band_name: StringName in BAND_DEPTHS.keys():
		var band: Node = _find(band_name)
		if band == null:
			continue
		runtime.call(&"add", band, BAND_DEPTHS[band_name])

#==private_methods==
## 解算并下发配色到各带。
func _apply_entries(entries: Array[PanelColorEntry]) -> void:
	_palette = PanelPalette.resolve(entries)
	_apply_wash()
	_apply_plate()
	_apply_ornaments()
	_apply_pattern(_pattern_mode)

## 复制一次内板样式，后续只改颜色。
func _capture_plate_style() -> void:
	var plate: Panel = _find(N_PLATE) as Panel
	if plate == null:
		return
	var style: StyleBoxFlat = plate.get_theme_stylebox(&"panel") as StyleBoxFlat
	if style == null:
		return
	_plate_style = style.duplicate() as StyleBoxFlat
	plate.add_theme_stylebox_override(&"panel", _plate_style)
## 混色层：主色平铺常亮，光源通道按悬停强调「开灯」，常态熄灭。
func _apply_wash() -> void:
	var wash: ColorRect = _find(N_WASH) as ColorRect
	if wash == null or not wash.material is ShaderMaterial:
		return
	var material: ShaderMaterial = wash.material as ShaderMaterial
	var light: Color = _palette.wash_light
	material.set_shader_parameter(&"wash_main", _palette.wash_main)
	material.set_shader_parameter(&"wash_light", Color(light.r, light.g, light.b, light.a * _current_emphasis()))

## 扁平内板：只换底色与压深描边，不加纹理，让数值最清楚。
func _apply_plate() -> void:
	if _plate_style == null:
		return
	_plate_style.bg_color = _palette.plate
	var shadow: Color = _palette.shadow
	_plate_style.border_color = Color(shadow.r, shadow.g, shadow.b, 0.55)

## 四条装饰带只收角色表，绘制细节留在各自的 part 里。
func _apply_ornaments() -> void:
	for node_name: StringName in [N_BORDER, N_BRACKETS, N_GRID, N_CREST]:
		var ornament: Control = _find(node_name) as Control
		if ornament == null:
			continue
		ornament.set(&"palette", _palette)
		ornament.queue_redraw()
## 指针移入：装饰带抬亮，接替原「切详细风」的提示作用。
## @hook
func _on_mouse_entered() -> void:
	_tween_emphasis(1.0)

## 指针移出：回落常态。
## @hook
func _on_mouse_exited() -> void:
	_tween_emphasis(0.0)

## 强调系数补间：接管旧补间，不叠加。
func _tween_emphasis(target: float) -> void:
	if _hover_tween != null and _hover_tween.is_valid():
		_hover_tween.kill()
	_hover_tween = create_tween()
	_hover_tween.tween_method(_set_emphasis, _current_emphasis(), target, HOVER_TIME)

## 当前强调系数（取描边带作为代表）。
func _current_emphasis() -> float:
	var border: Control = _find(N_BORDER) as Control
	if border == null:
		return 0.0
	return float(border.get(&"emphasis"))

## 强调系数下发到四条装饰带。
func _set_emphasis(value: float) -> void:
	for node_name: StringName in [N_BORDER, N_BRACKETS, N_GRID, N_CREST]:
		var ornament: Control = _find(node_name) as Control
		if ornament == null:
			continue
		ornament.set(&"emphasis", value)
	_apply_wash()

#==private_helpers==
## 应用底盘纹样：0 关闭，1 虎皮纹；纹样色取当前点缀色，供后续扩展更多混合模式。
func _apply_pattern(mode: int) -> void:
	_pattern_mode = mode
	var pattern: ColorRect = _find(N_PATTERN) as ColorRect
	if pattern == null or not pattern.material is ShaderMaterial:
		return
	var material: ShaderMaterial = pattern.material as ShaderMaterial
	pattern.visible = mode != 0
	var stripe: Color = Color.WHITE if _palette == null else _palette.accent
	material.set_shader_parameter(&"pattern_mode", mode)
	material.set_shader_parameter(&"stripe_color", stripe)

## 按节点名取子节点：StringName 不能直接传给 get_node_or_null，统一在此转 NodePath。
func _find(node_name: StringName) -> Node:
	return get_node_or_null(NodePath(node_name))
