## 面板装饰带：一条带一个节点，按 part 绘制该带全部图形，不为每段线建节点。
## 四带合并原两套风格：描边三层取详细风的厚框，内板留白取扁平风的简约。
## 每带只读配色角色表，不自行混色；悬停强调只抬亮度，不改色相。
extends Control

#==enums==
## 装饰带类型：描边 / 角标 / 刻度 / 脊饰。
enum Part { BORDER, BRACKETS, GRID, CREST }

#==vars==
## 本节点承担的装饰带。
@export var part: Part = Part.BORDER
## 配色角色表（由面板背景下发）。
var palette: PanelPaletteResult = null
## 悬停强调系数：0 为常态，1 为强调。
var emphasis: float = 0.0:
	set(value):
		emphasis = clampf(value, 0.0, 1.0)
		queue_redraw()

#==lifecycle==
## 就绪：装饰带不接收输入，尺寸变化后重绘。
## @hook
func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	resized.connect(queue_redraw)

#==hooks==
## 绘制：配色未下发前不画，避免空表画出白块。
## @hook
func _draw() -> void:
	if palette == null:
		return
	match part:
		Part.BORDER:
			_draw_border()
		Part.BRACKETS:
			_draw_brackets()
		Part.GRID:
			_draw_grid()
		Part.CREST:
			_draw_crest()

#==private_methods==
## 悬停强调：只向白色靠，不改色相。
func _bright(color: Color) -> Color:
	if emphasis <= 0.0:
		return color
	var result: Color = color.lerp(Color.WHITE, 0.28 * emphasis)
	result.a = color.a
	return result

## 三层描边：外粗、中细、内压深，对应详细风厚框的层次。
func _draw_border() -> void:
	var border: Color = _bright(palette.border)
	var inner: Color = _bright(palette.border_inner)
	var shadow: Color = palette.shadow
	var width: float = size.x
	var height: float = size.y
	if width <= 12.0 or height <= 12.0:
		return
	draw_rect(Rect2(0.0, 0.0, width, height), border, false, 3.0, true)
	draw_rect(Rect2(3.0, 3.0, width - 6.0, height - 6.0), inner, false, 1.5, true)
	var deep: Color = Color(shadow.r, shadow.g, shadow.b, 0.55)
	draw_rect(Rect2(6.0, 6.0, width - 12.0, height - 12.0), deep, false, 1.0, true)

## 四角括号：每角两臂各断成两段，缺口让角标看起来是「分段构件」。
func _draw_brackets() -> void:
	var color: Color = _bright(palette.border)
	var arm: float = clampf(minf(size.x, size.y) * 0.18, 10.0, 42.0)
	var thick: float = 3.0
	var gap: float = 3.0
	var left: float = 5.0
	var top: float = 5.0
	var right: float = size.x - 5.0
	var bottom: float = size.y - 5.0
	if right - left < arm * 2.0 or bottom - top < arm * 2.0:
		return
	_draw_corner(left, top, 1.0, 1.0, arm, thick, gap, color)
	_draw_corner(right, top, -1.0, 1.0, arm, thick, gap, color)
	_draw_corner(left, bottom, 1.0, -1.0, arm, thick, gap, color)
	_draw_corner(right, bottom, -1.0, -1.0, arm, thick, gap, color)

## 画单个角的两条臂。
func _draw_corner(x: float, y: float, sx: float, sy: float, arm: float, thick: float, gap: float, color: Color) -> void:
	var mid: float = arm * 0.45
	draw_line(Vector2(x, y), Vector2(x + sx * mid, y), color, thick, true)
	draw_line(Vector2(x + sx * (mid + gap), y), Vector2(x + sx * arm, y), color, thick, true)
	draw_line(Vector2(x, y), Vector2(x, y + sy * mid), color, thick, true)
	draw_line(Vector2(x, y + sy * (mid + gap)), Vector2(x, y + sy * arm), color, thick, true)

## 刻度：两条纵向等分线加左右边缘短刻度，每四格加长一格形成主次。
func _draw_grid() -> void:
	var grid: Color = _bright(palette.border_inner)
	grid.a = 0.18 + 0.22 * emphasis
	var major: Color = grid
	major.a = 0.32 + 0.30 * emphasis
	for index: int in [1, 2]:
		var x: float = size.x * (float(index) / 3.0)
		draw_line(Vector2(x, 10.0), Vector2(x, size.y - 10.0), grid, 1.0, true)
	var step: float = 14.0
	var y: float = 14.0
	var tick: int = 0
	while y < size.y - 14.0:
		var is_major: bool = tick % 4 == 0
		var length: float = 7.0 if is_major else 4.0
		var color: Color = major if is_major else grid
		draw_line(Vector2(4.0, y), Vector2(4.0 + length, y), color, 1.0, true)
		draw_line(Vector2(size.x - 4.0 - length, y), Vector2(size.x - 4.0, y), color, 1.0, true)
		y += step
		tick += 1

## 脊饰：顶部一条横脊加两端短钩，中点用光源色或点缀色作标题锚。
func _draw_crest() -> void:
	var accent: Color = _bright(palette.accent)
	var glow: Color = _bright(palette.glow)
	var x0: float = size.x * 0.12
	var x1: float = size.x * 0.88
	var y: float = 9.0
	draw_line(Vector2(x0, y), Vector2(x1, y), accent, 2.0, true)
	draw_line(Vector2(x0, y), Vector2(x0, y + 7.0), accent, 2.0, true)
	draw_line(Vector2(x1, y), Vector2(x1, y + 7.0), accent, 2.0, true)
	for index: int in [-1, 0, 1]:
		var cx: float = (x0 + x1) * 0.5 + float(index) * 10.0
		draw_circle(Vector2(cx, y), 1.8, glow)
