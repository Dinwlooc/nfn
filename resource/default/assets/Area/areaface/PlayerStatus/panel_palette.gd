## 面板配色解算：把「颜色 + 配色类型」的任意组合收敛成一组固定角色。
## 颜色数超过角色容量时按时序处理：先合并近重复，再按角色分级，余量在尾角色上混合。
## 不弃置（会丢角色信息），不循环（会让装饰随时间跳色而分散注意力）。
## 输入为空、单色、任意组合均可解算；消费方只按角色取值，不自行混色。
extends RefCounted

#==consts==
## 近重复判定半径（sRGB 三通道欧氏距离）；落在半径内的颜色合并为一个。
const DUPLICATE_RADIUS: float = 0.045
## 无配色数据时的黑白基调：无彩色、无光源，不把设计色当成角色色。
const MONO_BORDER: Color = Color(0.86, 0.86, 0.86)
const MONO_PLATE: Color = Color(0.06, 0.06, 0.06, 0.90)
const MONO_TEXT: Color = Color(0.96, 0.96, 0.96)
## 描边色的最低饱和度与明度：低于此值在深色内板上会消失。
const BORDER_MIN_SATURATION: float = 0.72
const BORDER_MIN_VALUE: float = 0.58
## 明度低于此值的配色不参与描边，改作压深与投影（黑色配色即走此路）。
const SHADOW_MAX_VALUE: float = 0.22
## 内板与文字的最低明度比（WCAG 近似）；不足时自动压深内板。
const MIN_TEXT_CONTRAST: float = 4.5

#==classes==
## 配色角色解析结果：描边、点缀、压深与超容量混合色。
class AccentRoles:
	## 主描边
	var border: Color = Color.WHITE
	## 点缀色
	var accent: Color = Color.WHITE
	## 压深色
	var shadow: Color = Color.BLACK
	## 超容量配色混合后的颜色
	var overflow: Color = Color(0.0, 0.0, 0.0, 0.0)

#==public_methods==
## @pure
## 解算入口：entries 为 PanelColorEntry 数组，允许为空或任意组合。
static func resolve(entries: Array[PanelColorEntry]) -> PanelPaletteResult:
	var mains: Array[Color] = _merge_close(_collect(entries, PanelColorEntry.Slot.MAIN))
	var accents: Array[Color] = _merge_close(_collect(entries, PanelColorEntry.Slot.ACCENT))
	var lights: Array[Color] = _merge_close(_collect(entries, PanelColorEntry.Slot.LIGHT))
	if mains.is_empty() and accents.is_empty() and lights.is_empty():
		return _monochrome()
	var main: Color = _resolve_main(mains, accents)
	var roles: AccentRoles = _resolve_accent_roles(accents, main)
	var border: Color = roles.border
	var accent: Color = roles.accent
	var shadow: Color = roles.shadow
	var has_light: bool = not lights.is_empty()
	var light: Color = border.lightened(0.25)
	if has_light:
		light = _blend(lights)
	var fill: Color = _tone(main, 0.85, 0.14, 0.86)
	var plate: Color = _tone(main, 0.55, 0.09, 0.86)
	var text: Color = _tone(main, 0.18, 0.98, 1.00)
	var text_dim: Color = _tone(main, 0.22, 0.68, 0.86)
	plate = _ensure_contrast(plate, text, MIN_TEXT_CONTRAST)
	var palette: PanelPaletteResult = PanelPaletteResult.new()
	palette.fill = fill
	palette.plate = plate
	palette.border = border
	palette.border_inner = border.lerp(Color.WHITE, 0.35)
	palette.accent = accent
	palette.glow = light
	palette.text = text
	palette.text_dim = text_dim
	palette.shadow = shadow
	palette.wash_main = Color(main.r, main.g, main.b, 0.16)
	palette.wash_accent = Color(accent.r, accent.g, accent.b, 0.10)
	palette.wash_light = Color(light.r, light.g, light.b, 0.22 if has_light else 0.0)
	palette.has_main = not mains.is_empty()
	palette.has_accent = not accents.is_empty()
	palette.has_light = has_light
	palette.accent_overflow = roles.overflow
	return palette

#==private_methods==
## 按配色类型取一组颜色；未设置（透明）的条目跳过。
static func _collect(entries: Array[PanelColorEntry], slot: PanelColorEntry.Slot) -> Array[Color]:
	var colors: Array[Color] = []
	for entry: PanelColorEntry in entries:
		if entry == null or not entry.is_set():
			continue
		if entry.slot != slot:
			continue
		colors.append(entry.color)
	return colors

## 无数据时的黑白解算：黑内板、白描边、白字，无彩色与光源。
static func _monochrome() -> PanelPaletteResult:
	var palette: PanelPaletteResult = PanelPaletteResult.new()
	palette.fill = Color(0.10, 0.10, 0.10, 0.80)
	palette.plate = MONO_PLATE
	palette.border = MONO_BORDER
	palette.border_inner = MONO_TEXT
	palette.accent = MONO_TEXT
	palette.glow = MONO_BORDER
	palette.text = MONO_TEXT
	palette.text_dim = Color(0.68, 0.68, 0.68, 0.86)
	palette.shadow = Color(0.0, 0.0, 0.0, 1.0)
	palette.wash_main = Color(1.0, 1.0, 1.0, 0.05)
	palette.wash_accent = Color(0.0, 0.0, 0.0, 0.0)
	palette.wash_light = Color(0.0, 0.0, 0.0, 0.0)
	palette.has_main = false
	palette.has_accent = false
	palette.has_light = false
	palette.accent_overflow = Color(0.0, 0.0, 0.0, 0.0)
	return palette

## 合并近重复颜色：同一色系的细微差异视为一色，避免角色位被同色挤占。
static func _merge_close(colors: Array[Color]) -> Array[Color]:
	var merged: Array[Color] = []
	for color: Color in colors:
		var hit: int = -1
		for index: int in range(merged.size()):
			if _distance(merged[index], color) <= DUPLICATE_RADIUS:
				hit = index
				break
		if hit == -1:
			merged.append(color)
			continue
		var pair: Array[Color] = [merged[hit], color]
		merged[hit] = _blend(pair)
	return merged

## 主色解算：多个主色按透明度加权混合；无主色时取最艳的配色作基调。
static func _resolve_main(mains: Array[Color], accents: Array[Color]) -> Color:
	if not mains.is_empty():
		return _blend(mains)
	if not accents.is_empty():
		var base: Color = accents[0]
		for color: Color in accents:
			if color.s > base.s:
				base = color
		var hsv: Vector3 = Vector3(base.h, base.s, base.v)
		return Color.from_hsv(hsv.x, clampf(hsv.y, 0.25, 0.90), clampf(hsv.z, 0.55, 0.95), 1.0)
	return MONO_BORDER

## 配色角色解算：描边取主色，配色只作点缀，低明度配色并入压深。
static func _resolve_accent_roles(accents: Array[Color], main: Color) -> AccentRoles:
	var colorful: Array[Color] = []
	var shadows: Array[Color] = []
	for color: Color in accents:
		if color.v < SHADOW_MAX_VALUE:
			shadows.append(color)
			continue
		colorful.append(color)
	colorful.sort_custom(func(a: Color, b: Color) -> bool: return a.s > b.s)
	var overflow: Color = Color(0.0, 0.0, 0.0, 0.0)
	if colorful.size() > 2:
		var tail: Array[Color] = colorful.slice(2)
		colorful = colorful.slice(0, 2)
		overflow = _blend(tail)
	var border: Color = _to_border(main)
	var accent: Color = _to_border(colorful[0] if not colorful.is_empty() else _derive_accent(main))
	if colorful.size() > 1:
		accent = accent.lerp(_to_border(colorful[1]), 0.35)
	if overflow.a > 0.0:
		accent = accent.lerp(overflow, 0.40)
	var shadow: Color = border.darkened(0.70)
	if not shadows.is_empty():
		shadows.sort_custom(func(a: Color, b: Color) -> bool: return a.v < b.v)
		shadow = shadows[0]
		if shadows.size() > 1:
			var tail_shadow: Array[Color] = shadows.slice(1)
			shadow = shadow.lerp(_blend(tail_shadow), 0.40)
	var roles: AccentRoles = AccentRoles.new()
	roles.border = border
	roles.accent = accent
	roles.shadow = shadow
	roles.overflow = overflow
	return roles

## 由主色派生点缀色：色相偏转约 22 度，保证无配色时仍有第二色可用。
static func _derive_accent(main: Color) -> Color:
	var hsv: Vector3 = Vector3(main.h, main.s, main.v)
	return Color.from_hsv(fposmod(hsv.x + 0.06, 1.0), 0.78, 0.82, 1.0)

## 把任意颜色抬到可作描边的饱和度与明度；描边在深色内板上不会消失。
static func _to_border(base: Color) -> Color:
	var hsv: Vector3 = Vector3(base.h, base.s, base.v)
	return Color.from_hsv(hsv.x, maxf(hsv.y, BORDER_MIN_SATURATION), maxf(hsv.z, BORDER_MIN_VALUE), 1.0)

## 按主色色相生成大面积用色：大面积压暗、小面积提亮，保持角色色调而非纯灰。
static func _tone(base: Color, saturation_scale: float, value: float, alpha: float) -> Color:
	var hsv: Vector3 = Vector3(base.h, base.s, base.v)
	return Color.from_hsv(hsv.x, clampf(hsv.y * saturation_scale, 0.0, 1.0), clampf(value, 0.0, 1.0), clampf(alpha, 0.0, 1.0))

## 对比度闸：内板与文字明度比不足时逐级压深内板。
static func _ensure_contrast(fill: Color, text: Color, min_ratio: float) -> Color:
	var result: Color = fill
	var guard: int = 0
	while _contrast(result, text) < min_ratio and guard < 24:
		result = result.darkened(0.08)
		guard += 1
	return result

## 近似 WCAG 明度比。
static func _contrast(a: Color, b: Color) -> float:
	var la: float = a.get_luminance() + 0.05
	var lb: float = b.get_luminance() + 0.05
	return maxf(la, lb) / minf(la, lb)

## 多色混合：在线性空间按透明度加权，避免 sRGB 直接平均后发灰发浑。
static func _blend(colors: Array[Color]) -> Color:
	if colors.is_empty():
		return Color(0.0, 0.0, 0.0, 0.0)
	var sum: Vector3 = Vector3.ZERO
	var alpha: float = 0.0
	var weight: float = 0.0
	for color: Color in colors:
		var w: float = maxf(color.a, 0.05)
		var linear: Color = color.srgb_to_linear()
		sum += Vector3(linear.r, linear.g, linear.b) * w
		alpha += color.a * w
		weight += w
	var mixed: Color = Color(sum.x / weight, sum.y / weight, sum.z / weight).linear_to_srgb()
	mixed.a = clampf(alpha / weight, 0.0, 1.0)
	return mixed

## sRGB 三通道距离。
static func _distance(a: Color, b: Color) -> float:
	return Vector3(a.r - b.r, a.g - b.g, a.b - b.b).length()
