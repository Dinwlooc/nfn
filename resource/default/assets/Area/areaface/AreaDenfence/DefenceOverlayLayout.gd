## 守区预览覆盖层的布局求解：障碍避让、徽标/面板候选矩形扫描与牌矩形换算，全部为无节点依赖的纯计算。
extends RefCounted

#==preloads==
## 守区动画装配类（取其浮动振幅常量）
const DefenceAnimationManager = preload("DefenceAnimationManager.gd")

#==constants==
## 预览牌参考尺寸（节点尺寸未初始化时回落，真实牌 145×220）
const PREVIEW_CARD_SIZE_FALLBACK: Vector2 = Vector2(145.0, 220.0)
## 顶部禁区比例（相对视口高度）
const PREVIEW_TOP_BAND_RATIO: float = 0.15
## 底部禁区比例（相对视口高度）
const PREVIEW_BOTTOM_BAND_RATIO: float = 0.25
## 预览徽标与牌面之间的水平间距（像素）
const PREVIEW_BADGE_GAP_X: float = 16.0
## 预览面板相对视口边缘与禁区线的留白（像素）
const PREVIEW_EDGE_MARGIN: float = 8.0
## 面板之间的最小安全间距（像素）
const PREVIEW_BLOCK_GAP: float = 8.0
## 布局搜索步长（像素）
const PREVIEW_LAYOUT_STEP: float = 8.0
## 布局候选每轴扫描步数
const PREVIEW_LAYOUT_SCAN: int = 48

#==pure geometry==
## 把顶/次牌矩形换算为布局障碍并返回合并副本。
## @pure
static func merge_obstacles(base: Array[Rect2], extra: Array[Rect2]) -> Array[Rect2]:
	var out: Array[Rect2] = []
	for rect: Rect2 in base:
		out.append(rect)
	for rect: Rect2 in extra:
		out.append(rect)
	return out
## 判断矩形 inner 是否完全落在 outer 内（x/y 双轴）。
## @pure
static func is_rect_inside(inner: Rect2, outer: Rect2) -> bool:
	return inner.position.x >= outer.position.x and inner.end.x <= outer.end.x and inner.position.y >= outer.position.y and inner.end.y <= outer.end.y
## 判断候选矩形是否与任意障碍矩形相交（可附加间距膨胀，间距等于 padding 的贴合不算相交）。
## @pure
static func rect_hits_any(candidate: Rect2, obstacles: Array[Rect2], padding: float) -> bool:
	for rect: Rect2 in obstacles:
		if padding > 0.0 and rect.grow(padding).intersects(candidate):
			return true
		if padding <= 0.0 and rect.intersects(candidate):
			return true
	return false
## 扫描步长偏移：index=0→0，1→+step，2→-step，3→+2step，4→-2step，依此类推。
## @pure
static func scan_offset(index: int) -> float:
	if index == 0:
		return 0.0
	var half_index: float = floorf(float(index + 1) * 0.5)
	if index % 2 == 1:
		return half_index * PREVIEW_LAYOUT_STEP
	return -half_index * PREVIEW_LAYOUT_STEP
## 将顶牌矩形上下各扩展浮动振幅，构成避让用浮动包络。
## @pure
static func expand_float_envelope(card_rect: Rect2) -> Rect2:
	var amp: float = DefenceAnimationManager.FLOAT_AMPLITUDE
	return Rect2(card_rect.position - Vector2(0.0, amp), card_rect.size + Vector2(0.0, amp * 2.0))
## 解析卡牌参考尺寸（未初始化时回落默认 145×220）。
## @pure
static func resolve_card_size(item: RenderItem) -> Vector2:
	if item != null and item.size.x > 0.0 and item.size.y > 0.0:
		return item.size
	return PREVIEW_CARD_SIZE_FALLBACK
## 由牌心坐标、原始尺寸与预览缩放计算屏幕空间牌矩形。
## @pure
static func compute_card_rect(center_global: Vector2, card_size: Vector2, scale_val: float) -> Rect2:
	var scaled_size: Vector2 = card_size * scale_val
	return Rect2(center_global - scaled_size * 0.5, scaled_size)
## 计算避开顶部 15% 与底部 25% 禁区后的安全矩形（底边 H×0.75-8）。
## @pure
static func safe_vertical_bounds(view_size: Vector2) -> Rect2:
	var top_y: float = view_size.y * PREVIEW_TOP_BAND_RATIO + PREVIEW_EDGE_MARGIN
	var bottom_y: float = view_size.y * (1.0 - PREVIEW_BOTTOM_BAND_RATIO) - PREVIEW_EDGE_MARGIN
	return Rect2(PREVIEW_EDGE_MARGIN, top_y, maxf(1.0, view_size.x - PREVIEW_EDGE_MARGIN * 2.0), maxf(1.0, bottom_y - top_y))

#==candidate search==
## 在压制箭头四周按 上→下→左→右 锚定归属徽标；均不可行返回零矩形由近中心扫描退化。
## @pure
static func solve_owner_badge_near_arrow(badge_size: Vector2, arrow_rect: Rect2, obstacles: Array[Rect2], safe: Rect2) -> Rect2:
	var arrow_center: Vector2 = arrow_rect.get_center()
	var anchors: Array[Vector2] = [
		Vector2(arrow_center.x - badge_size.x * 0.5, arrow_rect.position.y - PREVIEW_BLOCK_GAP - badge_size.y),
		Vector2(arrow_center.x - badge_size.x * 0.5, arrow_rect.end.y + PREVIEW_BLOCK_GAP),
		Vector2(arrow_rect.position.x - PREVIEW_BLOCK_GAP - badge_size.x, arrow_center.y - badge_size.y * 0.5),
		Vector2(arrow_rect.end.x + PREVIEW_BLOCK_GAP, arrow_center.y - badge_size.y * 0.5),
	]
	for anchor_pos: Vector2 in anchors:
		var candidate: Rect2 = Rect2(anchor_pos, badge_size)
		if not is_rect_inside(candidate, safe):
			continue
		if rect_hits_any(candidate, obstacles, PREVIEW_BLOCK_GAP):
			continue
		return candidate
	return Rect2()
## 徽标外侧候选求解：左右两侧各按「竖向步进 × 横向步进」扫描安全区内的无冲突矩形。
## @pure
static func solve_badge_rect(rect_size: Vector2, card_rect: Rect2, prefer_right: bool, obstacles: Array[Rect2], safe: Rect2) -> Rect2:
	var min_center_y: float = safe.position.y + rect_size.y * 0.5
	var max_center_y: float = safe.end.y - rect_size.y * 0.5
	if max_center_y < min_center_y:
		return Rect2()
	var center_y: float = clampf(card_rect.get_center().y, min_center_y, max_center_y)
	var base_y: float = center_y - rect_size.y * 0.5
	var side_options: Array[bool] = [prefer_right, not prefer_right]
	for on_right: bool in side_options:
		var base_x: float = (card_rect.end.x + PREVIEW_BADGE_GAP_X) if on_right else (card_rect.position.x - PREVIEW_BADGE_GAP_X - rect_size.x)
		for yi in PREVIEW_LAYOUT_SCAN:
			var y_val: float = base_y + scan_offset(yi)
			if y_val < safe.position.y or y_val > safe.end.y - rect_size.y:
				continue
			for xi in PREVIEW_LAYOUT_SCAN:
				var x_step: float = scan_offset(xi)
				var x_val: float = base_x + x_step if on_right else base_x - x_step
				var candidate: Rect2 = Rect2(Vector2(x_val, y_val), rect_size)
				if not is_rect_inside(candidate, safe):
					continue
				if rect_hits_any(candidate, obstacles, PREVIEW_BLOCK_GAP):
					continue
				return candidate
	return Rect2()
## 以首选中心为起点、按 ±步长扫描求解不越安全区且不碰障碍的矩形（先纵向再横向）。
## @pure
static func solve_near_rect(rect_size: Vector2, preferred_center: Vector2, obstacles: Array[Rect2], safe: Rect2) -> Rect2:
	var min_center_x: float = safe.position.x + rect_size.x * 0.5
	var max_center_x: float = safe.end.x - rect_size.x * 0.5
	var min_center_y: float = safe.position.y + rect_size.y * 0.5
	var max_center_y: float = safe.end.y - rect_size.y * 0.5
	if max_center_x < min_center_x or max_center_y < min_center_y:
		return Rect2()
	var center_x: float = clampf(preferred_center.x, min_center_x, max_center_x)
	var center_y: float = clampf(preferred_center.y, min_center_y, max_center_y)
	for xi in PREVIEW_LAYOUT_SCAN:
		var x_val: float = center_x + scan_offset(xi)
		if x_val < min_center_x or x_val > max_center_x:
			continue
		for yi in PREVIEW_LAYOUT_SCAN:
			var y_val: float = center_y + scan_offset(yi)
			if y_val < min_center_y or y_val > max_center_y:
				continue
			var candidate: Rect2 = Rect2(Vector2(x_val - rect_size.x * 0.5, y_val - rect_size.y * 0.5), rect_size)
			if rect_hits_any(candidate, obstacles, PREVIEW_BLOCK_GAP):
				continue
			return candidate
	return Rect2()
