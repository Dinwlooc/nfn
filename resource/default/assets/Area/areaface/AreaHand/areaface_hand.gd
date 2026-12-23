## 手牌区面板：管理卡牌布局、排序、拖拽及操作按钮。
extends AreaFace

#==vars==
## 面板原始位置
var original_position: Vector2
## 面板原始尺寸
var original_size: Vector2
## 排列目标区域中心
var area_target_position: Vector2
## 排列目标区域尺寸
var area_target_size: Vector2
## 手牌整体缩放系数
var total_scale_factor: float = 1.0
## 卡牌排布补间槽位（同一时刻只保留一条）
var layout_tween: Tween = null
## 拖拽跟随补间槽位（同一时刻只保留一条）
var drag_tween: Tween = null
## 释放收尾中的卡牌（过渡期拦住拖拽跟随）
var _release_card: RenderItem = null
## 面板自身展开/收起补间槽位（同一时刻只保留一条）
var panel_tween: Tween = null
## 排序管理器实例
var _sort_manager: HandSortManager = null
## 拖拽管理器实例
var _drag_manager: HandDragManager = null
## 已提交的面板展开状态（用于差量判定）
var _applied_panel_expanded: bool = false
## 已提交的悬停卡牌快照（用于差量判定与清理层级）
var _applied_hovering_card: RenderItem = null
## 浮动相位实例
var _float_phase: HandFloatPhase = null

#==consts==
## 手牌排序管理器脚本
const HandSortManager = preload("HandSortManager.gd")
## 手牌拖拽管理器脚本
const HandDragManager = preload("HandDragManager.gd")
## 手牌动画管理器脚本
const HandAnimationManager = preload("HandAnimationManager.gd")
## 手牌浮动相位脚本
const HandFloatPhase = preload("HandFloatPhase.gd")
## 卡面脚本（翻转入口的唯一来源）
const CardFace = preload("res://resource/default/assets/Card/cardface/render_card.gd")

#==nodes==
## 操作按钮容器
@onready var ui_container: Control = $UIContainer
## 快捷排序按钮容器
@onready var quick_sort_ui: Control = $UIContainer/QuickSortUI
## 快捷排序按钮
@onready var quick_sort_button: Button = $UIContainer/QuickSortUI/QuickSortButton
## 出牌按钮容器
@onready var play_card_ui: Control = $UIContainer/PlayCardUI
## 出牌按钮
@onready var play_card_button: Button = $UIContainer/PlayCardUI/PlayCardButton
## 弃牌按钮容器
@onready var discard_cards_ui: Control = $UIContainer/DiscardCardsUI
## 弃牌按钮
@onready var discard_button: Button = $UIContainer/DiscardCardsUI/DiscardCardsButton
## 放弃响应按钮容器
@onready var abandon_response_ui: Control = $UIContainer/AbandonResponseUI
## 放弃响应按钮
@onready var abandon_response_button: Button = $UIContainer/AbandonResponseUI/AbandonResponseButton
## 快捷排序按钮文字标签
@onready var quick_sort_label: Label = get_node_or_null(^"UIContainer/QuickSortUI/QuickSortLabel") as Label
## 出牌按钮文字标签
@onready var play_card_label: Label = get_node_or_null(^"UIContainer/PlayCardUI/PlayCardLabel") as Label
## 弃牌按钮文字标签
@onready var discard_cards_label: Label = get_node_or_null(^"UIContainer/DiscardCardsUI/DiscardCardsLabel") as Label
## 放弃响应按钮文字标签
@onready var abandon_response_label: Label = get_node_or_null(^"UIContainer/AbandonResponseUI/AbandonResponseLabel") as Label

#==lifecycle==
## 就绪：初始化管理器、请求区域、连接按钮并恢复初始布局。
## @override
func _ready() -> void:
	_sort_manager = HandSortManager.new()
	_drag_manager = HandDragManager.new()
	_float_phase = HandFloatPhase.new()
	request_area(RenderArea.DefaultArea.HAND)
	original_position = global_position
	original_size = size
	area_target_position = original_position
	area_target_size = original_size
	quick_sort_button.pressed.connect(_on_quick_sort_button_pressed)
	play_card_button.pressed.connect(_on_play_card_button_pressed)
	discard_button.pressed.connect(_on_discard_button_pressed)
	abandon_response_button.pressed.connect(_on_abandon_response_button_pressed)
	ui_container.hide()
	_update_total_scale_factor()
	play_card_ui.visible = false
	discard_cards_ui.visible = false
	_refresh_button_texts()
	if GlobalConfig and not GlobalConfig.resource_packs_reloaded.is_connected(_refresh_button_texts):
		GlobalConfig.resource_packs_reloaded.connect(_refresh_button_texts)
	if area and area.items_pool.size() > 0:
		_request_sort()
## 物理帧：仅收起态隔帧驱动微幅浮动；展开态不逐帧写位置，始终处理延迟交换检测。
## @override
func _physics_process(_delta: float) -> void:
	if not _applied_panel_expanded and not in_area and area and Engine.get_process_frames() % 2 == 0:
		_float_phase.card_move_expand(area.items_pool)
	if _drag_manager.pending_swap and _drag_manager.can_swap_immediately(Time.get_ticks_msec()):
		try_dragging_move()
		_drag_manager.clear_pending()
## 未被卡面滚动等控件消费的输入：鼠标位于手牌区内且存在选中手牌时，滚轮翻转选中手牌。
## @override
func _unhandled_input(event: InputEvent) -> void:
	if not in_area or not area:
		return
	var wheel: InputEventMouseButton = event as InputEventMouseButton
	if not wheel or not wheel.pressed:
		return
	if wheel.button_index != MOUSE_BUTTON_WHEEL_UP and wheel.button_index != MOUSE_BUTTON_WHEEL_DOWN:
		return
	var selected_items: Array[RenderItem] = area.get_selected_items()
	if selected_items.is_empty():
		return
	for card: RenderItem in selected_items:
		var face: CardFace = get_card_face(card)
		if face:
			face.toggle_flip()
	get_viewport().set_input_as_handled()

#==hooks==
## 渲染更新：归约卡牌数量与事件类型，重算排列坐标后提交补间。
## @override
func render_update(render_event: RenderEvent = RenderEvent.NULL_EVENT) -> void:
	var event_type: StringName = render_event.get_type()
	if event_type == RenderEvent.DefaultType.CARD_ADD:
		_sort_manager.increment_counter()
		_update_total_scale_factor()
		if _sort_manager.should_auto_sort():
			_request_sort()
	elif event_type == RenderEvent.DefaultType.CARD_REMOVE:
		_update_total_scale_factor()
	if area and not area.items_pool.is_empty():
		var poses: Array[HandAnimationManager.CardPose] = _compute_poses()
		target_position = _extract_positions(poses)
	tween_update(render_event)
## 补间更新：处理交换计数与选择 UI，再提交卡牌排布。
## @override
func tween_update(render_event: RenderEvent = RenderEvent.NULL_EVENT) -> void:
	var event_type: StringName = render_event.get_type()
	if event_type == RenderEvent.DefaultType.SWAP_CARD:
		_sort_manager.increment_counter()
	if event_type == RenderEvent.DefaultType.CARD_SELECTION_CHANGED:
		_update_selection_ui()
	card_move(render_event)
## 进入区域：显示操作 UI 并提交面板展开态。
## @override
func on_into_area() -> void:
	ui_container.show()
	_submit_panel_expanded(true)
	if area:
		area.render_requested.emit(RenderEvent.new(RenderEvent.DefaultType.INTO_AREA))
## 离开区域：隐藏操作 UI、清除悬停快照与层级并提交面板收起态。
## @override
func on_outto_area() -> void:
	ui_container.hide()
	_submit_panel_expanded(false)
	_clear_hover_state()
	if area:
		area.render_requested.emit(RenderEvent.new(RenderEvent.DefaultType.OUTTO_AREA))
## 悬停变化：展开态下用差量快照提交悬停抽出补间，无差量或收起态直接早退。
## @override
func on_hover_changed(_previous: RenderItem, _current: RenderItem) -> void:
	if not _applied_panel_expanded:
		_applied_hovering_card = null
		return
	if hovering_card == _applied_hovering_card:
		return
	_commit_layout(HandAnimationManager.HOVER_TWEEN_TIME, false)

#==tween==
## 卡牌排布：按常规排布时长提交排布补间；全拖或空池由卫语句拦住，不建补间。
## @atomic
func card_move(render_event: RenderEvent = RenderEvent.NULL_EVENT) -> void:
	var is_swap: bool = render_event.get_type() == RenderEvent.DefaultType.SWAP_CARD
	_commit_layout(HandAnimationManager.LAYOUT_TWEEN_TIME, is_swap)
## 拖拽跟随：提交跟随补间、提升拖拽层级并触发交换检测（单槽位提交）。
## @side_effect
func dragging_move(card: RenderItem) -> void:
	if _release_card:
		if card == _release_card:
			return
		_release_card = null
	card.z_index = HandAnimationManager.DRAG_Z_INDEX
	var mouse_pos: Vector2 = get_global_mouse_position()
	var next_drag_tween: Tween = create_tween()
	HandAnimationManager.do_drag_follow(next_drag_tween, card, mouse_pos, total_scale_factor)
	drag_tween = UIAnimationUtils.replace_tween(drag_tween, next_drag_tween)
	swap_cards(card)
## 面板展开：按目标展开状态提交面板几何补间（单槽位提交）。
## @atomic
func tween_panel(expanded: bool) -> void:
	area_target_position = original_position - Vector2(0, 180.0) if expanded else original_position
	area_target_size = original_size + Vector2(0, 180.0) if expanded else original_size
	var tween: Tween = create_tween()
	UIAnimationUtils.do_rect(tween, self, area_target_position, area_target_size)
	panel_tween = UIAnimationUtils.replace_tween(panel_tween, tween)

#==query==
## 取卡牌的卡面节点（无卡面时返回 null）
## @nullable_pure
func get_card_face(card: RenderItem) -> CardFace:
	for child: Node in card.get_children():
		if child is CardFace:
			return child as CardFace
	return null

#==internal==
## 提交手牌排布补间与目标层级（常规排布与悬停变化共用单一槽位入口）。
## @internal @seam
func _commit_layout(duration_overriding: float, is_swap: bool) -> void:
	if not area or area.items_pool.is_empty():
		return
	if count_draggable_cards() == 0:
		return
	# 外部取消已接管该卡：终止释放收尾，位置交回排布补间
	if _release_card and not _release_card.dragged:
		drag_tween = UIAnimationUtils.clear_tween(drag_tween)
		_release_card = null
	var poses: Array[HandAnimationManager.CardPose] = _compute_poses()
	if poses.is_empty():
		return
	target_position = _extract_positions(poses)
	_applied_hovering_card = hovering_card if _applied_panel_expanded else null
	for i: int in range(area.items_pool.size()):
		var card: RenderItem = area.items_pool[i]
		if card.dragged:
			continue
		card.z_index = poses[i].z_index
	if not is_swap and not _has_pose_diff(area.items_pool, poses):
		return
	var master_tween: Tween = create_tween()
	HandAnimationManager.do_card_layout(master_tween, area.items_pool, poses, duration_overriding)
	if is_swap:
		HandAnimationManager.do_swap_effect(master_tween, area.items_pool, poses, total_scale_factor)
		master_tween.chain()
		HandAnimationManager.do_layout_reset(master_tween, area.items_pool, poses)
	layout_tween = UIAnimationUtils.replace_tween(layout_tween, master_tween)
## 计算当前面板态对应的手牌位姿列表（展开态走弧线，收起态走均分）。
## @pure
func _compute_poses() -> Array[HandAnimationManager.CardPose]:
	if not area or area.items_pool.is_empty():
		return []
	if _applied_panel_expanded:
		return HandAnimationManager.compute_arc_poses(
			area.items_pool,
			area_target_position,
			area_target_size,
			total_scale_factor,
			hovering_card
		)
	return HandAnimationManager.compute_collapsed_poses(
		area.items_pool,
		area_target_position,
		area_target_size,
		total_scale_factor
	)
## 从位姿列表中抽取位置数组以同步 AreaFace.target_position。
## @pure
static func _extract_positions(poses: Array[HandAnimationManager.CardPose]) -> PackedVector2Array:
	var positions: PackedVector2Array = PackedVector2Array()
	for pose: HandAnimationManager.CardPose in poses:
		positions.append(pose.position)
	return positions
## 检查非拖拽卡牌是否与目标位姿存在差量（避免创建空补间）。
## @pure
static func _has_pose_diff(cards: Array[RenderItem], poses: Array[HandAnimationManager.CardPose]) -> bool:
	for i: int in range(cards.size()):
		var card: RenderItem = cards[i]
		if card.dragged:
			continue
		var pose: HandAnimationManager.CardPose = poses[i]
		if not card.position.is_equal_approx(pose.position):
			return true
		if not is_equal_approx(card.rotation, pose.rotation):
			return true
		if not card.scale.is_equal_approx(pose.scale):
			return true
	return false
## 清除悬停快照与悬停卡牌的层级（归 0）。
## @internal
func _clear_hover_state() -> void:
	if _applied_hovering_card and is_instance_valid(_applied_hovering_card):
		_applied_hovering_card.z_index = 0
	_applied_hovering_card = null
	if not hovering_card:
		return
	var previous: RenderItem = hovering_card
	previous.z_index = 0
	previous.set_hovering(false)
	hovering_card = null
	on_hover_changed(previous, null)
## 根据卡牌数量更新总缩放因子。
## @internal
func _update_total_scale_factor() -> void:
	if not area:
		return
	var count: int = area.items_pool.size()
	total_scale_factor = UIAnimationUtils.compute_scale_factor(count, 8, 24, 0.75, 1.0)
## 面板展开态差量提交：状态未变则早退。
## @internal
func _submit_panel_expanded(expanded: bool) -> void:
	if expanded == _applied_panel_expanded:
		return
	_applied_panel_expanded = expanded
	tween_panel(expanded)
## 根据当前选中卡牌更新操作按钮的可见性。
## @internal
func _update_selection_ui() -> void:
	if not area:
		return
	var has_selection: bool = not area.get_selected_items().is_empty()
	play_card_ui.visible = has_selection
	discard_cards_ui.visible = has_selection
## 释放收尾结束：清掉引用并结束拖拽，排布补间随后从过冲点接管回位。
## 同一时刻只有一个释放收尾，故回调不携带参数绑定，避免用 bind 绑数据对象。
## @internal @signal_once
func _on_release_finished() -> void:
	var card: RenderItem = _release_card
	_release_card = null
	if not is_instance_valid(card):
		return
	card.request_cancel_dragging()
## 尝试将拖拽卡牌与当前悬停卡牌交换。
## @side_effect
func swap_cards(drag_card: RenderItem) -> void:
	var current_time_ms: int = Time.get_ticks_msec()
	var success: bool = _drag_manager.try_swap(drag_card, hovering_card, area, current_time_ms)
	if success:
		_applied_hovering_card = null
		hovering_card = null
## 发起排序请求，并统一在排序完成后将可翻正面的背面手牌翻回正面。
## @internal
func _request_sort() -> void:
	_sort_manager.request_sort(area, _on_sort_started, _on_sort_finished)
## 排序开始回调：禁用快速排序按钮。
## @internal
func _on_sort_started() -> void:
	quick_sort_button.disabled = true
## 排序结束回调：恢复按钮并将可翻正面的背面手牌翻回正面。
## @internal
func _on_sort_finished() -> void:
	quick_sort_button.disabled = false
	_flip_sortable_cards_face_up()
## 将可翻到正面的背面手牌翻回正面（无渲染键卡牌保持背面且不播拒绝演出）。
## @internal
func _flip_sortable_cards_face_up() -> void:
	if not area:
		return
	for card: RenderItem in area.items_pool:
		var face: CardFace = get_card_face(card)
		if not face:
			continue
		if face.has_render_key() and not face.is_face_up:
			face.flip_card(true, true)
## 处理操作管理器返回的事件，检查状态并打印失败信息。
## @internal
func _handle_operation_event(event: RenderEvent) -> void:
	var status: int = event.config.get(&"status", -1)
	if status == OperationManager.RequestError.OK:
		return
	print("操作失败，状态码: ", status)

#==signals_in==
## 卡牌接入：在基类鼠标信号之外再接管释放与拖拽开始请求。
## @chain_override @signal_listener
func connect_cards_signals(card: RenderItem) -> void:
	super.connect_cards_signals(card)
	card.request_release.connect(_on_card_released)
	card.request_drag.connect(_on_card_drag_requested)
## 卡牌断开：本区不再持有该卡时，先清除悬停快照与层级、终止跟随补间并结束拖拽态，再交给基类清理。
## @chain_override @signal_listener
func disconnect_card_signals(card: RenderItem) -> void:
	if _applied_hovering_card == card:
		_applied_hovering_card = null
	card.z_index = 0
	if _release_card == card:
		_release_card = null
		drag_tween = UIAnimationUtils.clear_tween(drag_tween)
	# 卡牌已换区：残余补间会把全局鼠标值写进新区域的局部坐标，拖拽态也不会再被收尾回调结束
	if render_context and render_context.get_dragged_card() == card:
		render_context.remove_card_on_drag()
		card.request_cancel_dragging()
	super.disconnect_card_signals(card)
	card.request_release.disconnect(_on_card_released)
	card.request_drag.disconnect(_on_card_drag_requested)
## 卡牌开始拖拽：清除悬停快照与层级（归 0）。
## @signal_listener
func _on_card_drag_requested(card: RenderItem) -> void:
	_clear_hover_state()
	if card:
		card.z_index = 0
## 卡牌请求释放：仍在拖拽的卡先演过冲收尾，结束后再结束拖拽。
## @signal_listener
func _on_card_released(card: RenderItem) -> void:
	if not card:
		return
	if not card.dragged:
		card.request_cancel_dragging()
		return
	_release_card = card
	var release_tween: Tween = create_tween()
	HandAnimationManager.do_release_overshoot(release_tween, card, get_global_mouse_position(), total_scale_factor)
	drag_tween = UIAnimationUtils.replace_tween(drag_tween, release_tween)
	release_tween.finished.connect(_on_release_finished, CONNECT_ONE_SHOT)
## 快速排序按钮点击
## @signal_listener
func _on_quick_sort_button_pressed() -> void:
	if not _sort_manager.can_manual_sort():
		return
	_request_sort()
## 出牌按钮点击
## @signal_listener
func _on_play_card_button_pressed() -> void:
	var op_manager: OperationManager = render_context.get_operation_manager()
	if not op_manager:
		return
	var event: RenderEvent = op_manager.upload_play_card()
	_handle_operation_event(event)
## 弃牌按钮点击
## @signal_listener
func _on_discard_button_pressed() -> void:
	if not render_context:
		return
	var op_manager: OperationManager = render_context.get_operation_manager()
	if not op_manager:
		return
	var event: RenderEvent = op_manager.upload_discard_cards()
	_handle_operation_event(event)
## 放弃响应按钮点击
## @signal_listener
func _on_abandon_response_button_pressed() -> void:
	if not render_context:
		return
	var op_manager: OperationManager = render_context.get_operation_manager()
	if not op_manager:
		return
	var event: RenderEvent = op_manager.upload_abandon_response()
	_handle_operation_event(event)
## 从文本处理器刷新手牌区操作按钮文字
## @internal
func _refresh_button_texts() -> void:
	if quick_sort_label:
		quick_sort_label.text = GlobalConfig.get_text(&"nfn:ui_hand_quick_sort")
	if play_card_label:
		play_card_label.text = GlobalConfig.get_text(&"nfn:ui_hand_play_card")
	if discard_cards_label:
		discard_cards_label.text = GlobalConfig.get_text(&"nfn:ui_hand_discard")
	if abandon_response_label:
		abandon_response_label.text = GlobalConfig.get_text(&"nfn:ui_hand_abandon_response")
