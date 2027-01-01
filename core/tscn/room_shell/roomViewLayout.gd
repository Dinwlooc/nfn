## 房间外壳视图布局计算：ROOM 分栏与 TABLE 整窗两种模式的纯几何计算与结果数据，无节点依赖。
extends RefCounted

#==constants==
## 牌桌逻辑分辨率（16:9 固定子视口与本体尺寸）
const TABLE_SIZE: Vector2 = Vector2(1600, 900)
## 等待房间左侧面板的固定边距
const LOBBY_MARGIN: float = 32.0
## 等待房间左侧面板宽度
const LOBBY_PANEL_WIDTH: float = 480.0
## 面板与牌桌区间距
const LOBBY_GAP: float = 32.0

#==data==
## 房间/牌桌视图布局结果结构
class TableLayoutResult extends RefCounted:
	## 左侧大厅面板矩形
	var panel_rect: Rect2 = Rect2()
	## 缩置牌桌矩形
	var table_rect: Rect2 = Rect2()
	## 牌桌缩放
	var scale: Vector2 = Vector2.ONE
	## 牌桌位置
	var position: Vector2 = Vector2.ZERO

#==pure==
## 计算 ROOM 分栏模式下左面板与右侧缩置牌桌目标位置/缩放
## @pure
static func compute_room_layout(viewport_size: Vector2) -> TableLayoutResult:
	var result: TableLayoutResult = TableLayoutResult.new()
	var panel_width: float = minf(LOBBY_PANEL_WIDTH, maxf(0.0, viewport_size.x - LOBBY_MARGIN * 2.0))
	var panel_height: float = maxf(0.0, viewport_size.y - LOBBY_MARGIN * 2.0)
	result.panel_rect = Rect2(LOBBY_MARGIN, LOBBY_MARGIN, panel_width, panel_height)
	var table_left: float = result.panel_rect.end.x + LOBBY_GAP
	var area_width: float = maxf(0.0, viewport_size.x - table_left - LOBBY_MARGIN)
	var area_height: float = maxf(0.0, viewport_size.y - LOBBY_MARGIN * 2.0)
	var scale_factor: float = 0.0
	if area_width > 0.0 and area_height > 0.0:
		scale_factor = minf(area_width / TABLE_SIZE.x, area_height / TABLE_SIZE.y)
	var area_position: Vector2 = Vector2(table_left, LOBBY_MARGIN)
	var area_size: Vector2 = Vector2(area_width, area_height)
	result.scale = Vector2(scale_factor, scale_factor)
	result.position = area_position + (area_size - TABLE_SIZE * scale_factor) * 0.5
	result.table_rect = Rect2(result.position, TABLE_SIZE * scale_factor)
	return result

## 计算 TABLE 整窗居中铺满模式下牌桌目标位置/缩放
## @pure
static func compute_table_layout(viewport_size: Vector2) -> TableLayoutResult:
	var result: TableLayoutResult = TableLayoutResult.new()
	var scale_factor: float = minf(viewport_size.x / TABLE_SIZE.x, viewport_size.y / TABLE_SIZE.y)
	result.scale = Vector2(scale_factor, scale_factor)
	result.position = (viewport_size - TABLE_SIZE * scale_factor) * 0.5
	result.table_rect = Rect2(result.position, TABLE_SIZE * scale_factor)
	return result
