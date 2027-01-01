## 箭头评估器：负责从区域获取选中卡片，更新箭头位置与方向，并解析守区顶牌目标与预览落点。
extends RefCounted
# ==================== 常量 ====================
## 箭头节点脚本
const ArrowNode = preload("ArrowNode.gd")
## 出牌与指向策略脚本
const ArrowPlayPolicy = preload("res://resource/default/assets/Area/areaface/RenderArrow/ArrowPlayPolicy.gd")
## 守区动画管理器脚本
const DefenceAnimationManager = preload("res://resource/default/assets/Area/areaface/AreaDenfence/DefenceAnimationManager.gd")
## 守区预览状态键
const PREVIEW_MODE_KEY: StringName = &"nfn:preview_mode"
# ==================== 状态 ====================
## 手牌箭头控件
var _hand_arrow: ArrowNode
## 玩家箭头控件
var _player_arrow: ArrowNode
## 渲染上下文
var _render_context: RenderContext
## 缓存的手牌箭头目标位置
var _cached_hand_target: Vector2 = Vector2.INF
## 缓存的手牌箭头方向
var _cached_hand_dir: Vector2 = Vector2.DOWN
## 缓存的玩家箭头目标位置
var _cached_player_target: Vector2 = Vector2.INF
## 缓存的玩家箭头方向
var _cached_player_dir: Vector2 = Vector2.UP
## 当前选中的玩家（用于建线判定）
var target_player: RenderItem = null
## 当前箭头指向的目标卡牌（用于建线判定）
var target_item: RenderItem = null
## 最近一次选中的手牌（指向守区顶牌的可出牌判定依据）
var _selected_hand_card: RenderItem = null
# ==================== 公开方法 ====================
## 初始化评估器
func init(hand_arrow: ArrowNode, player_arrow: ArrowNode, context: RenderContext) -> void:
	_hand_arrow = hand_arrow
	_player_arrow = player_arrow
	_render_context = context
## 评估手牌箭头，返回是否发生了变化
func apply_hand_arrow(hand_selected: Array[RenderItem]) -> bool:
	if hand_selected.size() == 0:
		_selected_hand_card = null
		_hide_hand_arrow()
		return false
	_selected_hand_card = hand_selected[-1]
	return _point_hand_arrow_to(hand_selected[-1])
## 评估玩家箭头，返回是否发生了变化
func apply_player_arrow(player_selected: Array[RenderItem], players_area: RenderArea) -> bool:
	if player_selected.size() == 0:
		_hide_player_arrow()
		return false
	var player: RenderItem = player_selected[-1]
	target_item = _resolve_target(player)
	target_player = player
	if not target_item:
		_hide_player_arrow()
		return false
	var is_local: bool = false
	if players_area is RenderAreaPlayers:
		is_local = (player == (players_area as RenderAreaPlayers).local_player)
	var is_player: bool = target_item == player
	var target_pos: Vector2 = ArrowNode.get_card_bottom_center_global(target_item)
	var direction: Vector2 = Vector2.UP
	if is_player and is_local:
		target_pos = ArrowNode.get_card_top_center_global(player)
		direction = Vector2.DOWN
	if not is_player:
		var preview_pos: Vector2 = _compute_preview_target_pos(player, target_item)
		if preview_pos != Vector2.INF:
			target_pos = preview_pos
	if _cached_player_target == target_pos and _cached_player_dir == direction:
		return false
	_player_arrow.point_to_target(target_pos, direction)
	_cached_player_target = target_pos
	_cached_player_dir = direction
	return true
## 判断当前是否应建立主指示线
func should_build_main_line(hand_selected: Array[RenderItem], player_selected: Array[RenderItem]) -> bool:
	return ArrowPlayPolicy.should_build_main_line(_render_context, hand_selected, player_selected, target_player, target_item)
## 清除所有缓存坐标
func clear_cache() -> void:
	_cached_hand_target = Vector2.INF
	_cached_player_target = Vector2.INF
# ==================== 私有方法 ====================
## 将手牌箭头指向指定卡片
func _point_hand_arrow_to(card: RenderItem) -> bool:
	var target_pos: Vector2 = ArrowNode.get_card_top_center_global(card)
	var dir: Vector2 = Vector2.DOWN
	if _cached_hand_target == target_pos and _cached_hand_dir == dir and _hand_arrow.state != ArrowNode.State.HIDDEN:
		return false
	_hand_arrow.point_to_target(target_pos, dir)
	_cached_hand_target = target_pos
	_cached_hand_dir = dir
	return true
## 隐藏手牌箭头并清除缓存
func _hide_hand_arrow() -> void:
	_hand_arrow.hide_arrow()
	_cached_hand_target = Vector2.INF
## 隐藏玩家箭头并清除缓存和引用
func _hide_player_arrow() -> void:
	_player_arrow.hide_arrow()
	_cached_player_target = Vector2.INF
	_cached_player_dir = Vector2.UP
	target_player = null
	target_item = null
## 解析玩家应指向的目标：顶层守区牌可被指向时指向该顶牌，否则指向玩家自身（绝不回退次层牌）
func _resolve_target(player: RenderItem) -> RenderItem:
	if not _render_context:
		return player
	var pid: int = 0
	if player.data:
		pid = player.data.get_id()
	if pid <= 0:
		return player
	var defence_area: ItemRenderArea = _render_context.get_defense_area(pid)
	if defence_area != null and not defence_area.items_pool.is_empty():
		var top_item: RenderItem = defence_area.items_pool[-1]
		if top_item != null and ArrowPlayPolicy.can_point_to_guard_card(_render_context, pid, top_item, _selected_hand_card):
			return top_item
	return player
## 计算守区顶牌在预览模式下的最终落点（底部中心全局坐标）；不适用时返回 Vector2.INF
func _compute_preview_target_pos(player: RenderItem, guard_card: RenderItem) -> Vector2:
	if not _render_context or guard_card == null:
		return Vector2.INF
	var pid: int = 0
	if player.data:
		pid = player.data.get_id()
	if pid <= 0:
		return Vector2.INF
	var defence_area: ItemRenderArea = _render_context.get_defense_area(pid)
	if defence_area == null:
		return Vector2.INF
	var preview_mode: Variant = defence_area.get_face_cache(PREVIEW_MODE_KEY)
	if preview_mode != true:
		return Vector2.INF
	var local_id: int = _render_context.get_local_player_id()
	var preview: DefenceAnimationManager.PreviewParams = DefenceAnimationManager.compute_preview_params(
		defence_area.items_pool,
		local_id,
		_player_arrow.get_viewport(),
		true
	)
	if not preview.active:
		return Vector2.INF
	var card_size: Vector2 = guard_card.size
	var final_pos: Vector2 = preview.top_global + guard_card.get_centered_offset(Vector2.ONE * preview.top_scale)
	return final_pos + Vector2(card_size.x * preview.top_scale / 2.0, card_size.y * preview.top_scale)
