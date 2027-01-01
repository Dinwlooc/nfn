## 渲染层根节点：接收 [Transport] 的渲染请求并节流处理，托管 [RenderContext]、[FaceManager] 与 [OperationManager]。
extends Control
class_name RenderControl
## 渲染请求队列处理器（先进先出，每帧处理一个）
class RenderRequestQueue:
	extends RefCounted
	## 待处理的渲染请求队列
	var _queue: Array[RenderRequest] = []
	## 所属渲染控制器
	var _owner: RenderControl
	## 构造：绑定所属控制器
	func _init(owner: RenderControl) -> void:
		_owner = owner
	## 入队请求
	func enqueue(request: RenderRequest) -> void:
		_queue.append(request)
	## 每调用处理一个请求
	func process_one() -> void:
		if _queue.is_empty():
			return
		var request = _queue.pop_front()
		_owner._handle_request_immediate(request)

## 渲染上下文
var render_context: RenderContext = RenderContext.new()
## 卡面管理器
var face_manager: FaceManager = FaceManager.new()
## 传输层引用
var transport: Transport = GlobalTransport.transport
## 操作请求管理器
var operation_manager: OperationManager = OperationManager.new(transport, render_context)
## 渲染请求队列
var _request_queue: RenderRequestQueue

## 就绪：接线区域创建与传输层信号
func _ready() -> void:
	GlobalRegistry.register_singleton(GlobalRegistry.RENDER_CONTROL_TYPE, self)
	render_context.set_operation_manager(operation_manager)
	_request_queue = RenderRequestQueue.new(self)
	if not GlobalRegistry.get_launch_context().room_shell_hosted:
		transport.render_request_received.connect(_request_queue.enqueue)
	for child in get_children():
		if child is RenderArea:
			render_context.register_render_area(child)
			_initialize_render_area(child)
	GlobalConsole.c_select_hand_card.connect(_on_select_hand_card)
	GlobalConsole.c_select_target.connect(_on_select_target)
	GlobalConsole.c_play_selected_card.connect(_on_play_a_card)
	GlobalConsole.c_discard_cards.connect(_on_discard_cards)
	GlobalConsole.c_abandon_response.connect(_on_abandon_response)
	render_context.item_manager.item_created.connect(face_manager.connect_to_item)
	render_context.area_manager.area_created.connect(_on_render_context_area_created)
	# 部署渲染层 Agent 模块（渲染层无触发器概念，由本节点直接部署）
	GlobalRegistry.connect_singleton(GlobalRegistry.AGENT_MANAGER_TYPE, _on_agent_manager_registered)

## AgentManager 注册回调：初始化渲染层快照构建模块
## @signal_listener
func _on_agent_manager_registered(instance: Node) -> void:
	if instance is AgentManager:
		instance.initialize_render(self)

## 每帧：消费渲染请求队列
func _process(_delta: float) -> void:
	if not Engine.get_process_frames() % 10 == 0:
		return
	_request_queue.process_one()

## 同步消费一条渲染请求队列（供确定性夹具驱动；不依赖 10 帧节流）
## @side_effect
func step_request_queue_once() -> void:
	_request_queue.process_one()
## 初始化新创建的区域：绑定上下文并接入信号
func _initialize_render_area(area: RenderArea) -> void:
	area.set_render_context(render_context)
	_initialize_preset_items(area)
	area.context_ready.emit()
	area.render_update()

## 初始化区域内的预置渲染项
func _initialize_preset_items(area: RenderArea) -> void:
	var item_index := 0
	for child in area.get_children():
		if child is RenderItem:
			_init_preset_item(child, area, item_index)
			item_index += 1
		if child is AreaFace:
			child.set_render_context(render_context)

## 初始化单个预置渲染项并挂入区域
func _init_preset_item(item: RenderItem, area: RenderArea, pool_index: int) -> void:
	item.area_name = area.get_area_name()
	item.render_context = render_context
	area._connect_item_to_area(item)
	area.add_item(item, pool_index)
	if item.data:
		var item_type = item.data.get_class_name()
		var item_id = item.data.get_id()
		render_context.register_render_item(item_type, item_id, item)
	if not item.data_requested.is_connected(face_manager.create_item_face):
		item.data_requested.connect(face_manager.create_item_face)
	for face in item.get_children():
		if face is ItemFace:
			face_manager._init_preset_item_face(item, face)
	if item.get_child_count() == 0 and item.data != null:
		item.data_requested.emit(item)

## 控制台指令：追加选择渲染位次对应的手牌。
## @delegates(on_select)
func _on_select_hand_card(card_index: int) -> void:
	var hand_area: ItemRenderArea = render_context.get_render_area(RenderArea.DefaultArea.HAND) as ItemRenderArea
	if not hand_area:
		print_request_error(&"c_select_hand_card", OperationManager.RequestError.HAND_AREA_MISSING)
		return
	var card_item: RenderItem = hand_area.get_item_by_index(card_index)
	if not card_item:
		print_request_error(&"c_select_hand_card", OperationManager.RequestError.INVALID_CARD_INDEX)
		return
	hand_area.on_select(card_item)
## 控制台指令：追加选择玩家 id 对应的目标。
## @delegates(on_select)
func _on_select_target(target_player_id: int) -> void:
	var players_area: ItemRenderArea = render_context.get_render_area(RenderArea.DefaultArea.PLAYERS) as ItemRenderArea
	if not players_area:
		print_request_error(&"c_select_target", OperationManager.RequestError.PLAYERS_AREA_MISSING)
		return
	var target_item: RenderItem = render_context.get_render_item_by_id(PlayerPack.get_class_name_static(), target_player_id)
	if not target_item:
		print_request_error(&"c_select_target", OperationManager.RequestError.INVALID_TARGET_ID)
		return
	players_area.on_select(target_item)
## 控制台指令：打出卡牌。不传参走已选牌与已选目标，传索引时交给业务方法按索引出牌。
## @delegates(play_card_by_index)
func _on_play_a_card(card_index: int = -1, target_player_id: int = 0) -> void:
	if card_index < 0:
		operation_manager.upload_play_card()
		return
	var error:OperationManager.RequestError = operation_manager.play_card_by_index(card_index, target_player_id)
	print_request_error(&"c_play_a_card", error)
## 控制台指令：弃牌。不传参走已选手牌，传索引时交给业务方法按索引弃置。
## @delegates(discard_card_by_index)
func _on_discard_cards(card_index: int = -1) -> void:
	if card_index < 0:
		operation_manager.upload_discard_cards()
		return
	var error:OperationManager.RequestError = operation_manager.discard_card_by_index(card_index)
	print_request_error(&"c_discard_cards", error)
## 控制台指令：放弃响应。
## @delegates(upload_abandon_response)
func _on_abandon_response() -> void:
	operation_manager.upload_abandon_response()
## 向游戏内控制台播报请求错误。
## @operation
func print_request_error(source: StringName, error: OperationManager.RequestError) -> void:
	GlobalConsole._print("%s：%s" % [source, OperationManager.ERROR_MESSAGES.get(error, "未知错误")])
## 入队渲染请求：房间托管模式下由 SessionLayer 转发，仍走 10 帧队列
## @side_effect
func enqueue_render_request(request: RenderRequest) -> void:
	if _request_queue != null and request != null:
		_request_queue.enqueue(request)
## 静默应用全量快照：绕过 10 帧队列与入场/移动动画，同步直写渲染上下文
## @side_effect
func apply_snapshot_silent(snapshot: Variant) -> bool:
	if snapshot == null:
		return false
	render_context.silent_apply = true
	render_context.area_manager.local_player_id = int(snapshot.local_player_id)
	if not snapshot.players.is_empty():
		var player_packs: Array[ItemPack] = []
		for player_pack: ItemPack in snapshot.players:
			player_packs.append(player_pack)
		var players_area: StringName = GlobalConstants.AREA_TYPES[GlobalConstants.AreaType.PLAYERS]
		var players_set: RenderRequest.ItemSet = RenderRequest.ItemSet.new(
			players_area, RenderRequest.ItemSet.EventType.UPDATE, player_packs,
			RenderRequest.PUBLIC_AREA_PLAYER_ID, players_area, RenderRequest.PUBLIC_AREA_PLAYER_ID)
		_handle_request_immediate(players_set)
	for area_snap: Variant in snapshot.areas:
		if area_snap.cards.is_empty():
			if area_snap.card_count > 0:
				var count_set: RenderRequest.ItemCountSet = RenderRequest.ItemCountSet.new(
					area_snap.area_name, area_snap.card_count, RenderRequest.ItemSet.EventType.UPDATE,
					area_snap.player_id, area_snap.area_name, area_snap.player_id)
				_handle_request_immediate(count_set)
			continue
		var card_packs: Array[ItemPack] = []
		for card_pack: ItemPack in area_snap.cards:
			card_packs.append(card_pack)
		var item_set: RenderRequest.ItemSet = RenderRequest.ItemSet.new(
			area_snap.area_name, RenderRequest.ItemSet.EventType.UPDATE, card_packs,
			area_snap.player_id, area_snap.area_name, area_snap.player_id)
		_handle_request_immediate(item_set)
	for buff_snap: Variant in snapshot.buffs:
		var buff_update: RenderRequest.BuffUpdate = RenderRequest.BuffUpdate.new(
			RenderArea.DefaultArea.CENTER, RenderRequest.BuffUpdate.EventType.UPDATE,
			buff_snap.packs, RenderRequest.PUBLIC_AREA_PLAYER_ID)
		_handle_request_immediate(buff_update)
	var has_main_stage_entry: bool = false
	for stage_snap: Variant in snapshot.stages:
		if int(stage_snap.site) == 0:
			has_main_stage_entry = true
	if not has_main_stage_entry and snapshot.main_stage_name != &"":
		var main_stage_pack: StagePack = StagePack.new()
		main_stage_pack.stage_name = snapshot.main_stage_name
		main_stage_pack.current_player_id = snapshot.current_player_id
		main_stage_pack.temporary_stage_player_id = 0
		main_stage_pack.is_full_update = true
		main_stage_pack.merge_mask = -1
		var main_stage_set: RenderRequest.StageSet = RenderRequest.StageSet.new(0, main_stage_pack)
		_handle_request_immediate(main_stage_set)
	var ordered_stages: Array = snapshot.stages.duplicate()
	ordered_stages.sort_custom(func(first: Variant, second: Variant) -> bool: return int(first.site) < int(second.site))
	for stage_snap: Variant in ordered_stages:
		if stage_snap.pack == null:
			continue
		var stage_set: RenderRequest.StageSet = RenderRequest.StageSet.new(int(stage_snap.site), stage_snap.pack)
		_handle_request_immediate(stage_set)
	if GlobalRegistry.has_singleton(GlobalRegistry.TIMER_TYPE):
		var timer: GameTimer = GlobalRegistry.get_singleton(GlobalRegistry.TIMER_TYPE) as GameTimer
		if timer != null:
			timer.apply_snapshot_state(float(snapshot.timer_remaining), bool(snapshot.timer_paused), bool(snapshot.is_settling))
	render_context.state_manager.apply_snapshot_meta(snapshot.responsive_player_ids, bool(snapshot.is_settling), snapshot.winner_team_ids, snapshot.winner_player_ids, bool(snapshot.is_draw), int(snapshot.main_stage_index), StringName(snapshot.main_stage_name), int(snapshot.current_player_id))
	var snapshot_transport: Transport = GlobalTransport.transport
	if snapshot_transport != null and snapshot_transport.session_gateway != null and snapshot_transport.session_gateway.has_method(&"set_control_epoch"):
		for seat_snap: Variant in snapshot.seats:
			snapshot_transport.session_gateway.set_control_epoch(int(seat_snap.player_id), int(seat_snap.control_epoch))
	render_context.refresh_after_snapshot_apply()
	return true
## 静默重放单条增量：绕过 10 帧队列与入场/移动动画
## @side_effect
func play_delta_silent(request: RenderRequest) -> void:
	if request == null:
		return
	render_context.silent_apply = true
	_handle_request_immediate(request)
	render_context.silent_apply = false

## 立即处理渲染请求（由队列调用，不对外暴露）
func _handle_request_immediate(request: RenderRequest) -> void:
	var target_area: StringName = request.target_area
	var target_area_player_id: int = request.target_area_player_id
	if target_area == RenderArea.DefaultArea.PLAYERS:
		target_area_player_id = RenderContext.PUBLIC_PLAYER_ID
	var render_area: RenderArea = render_context.get_render_area(target_area, target_area_player_id)
	GlobalConsole._print(["接收到RenderRequest：", request.get_class_name(), ",目标：", request.target_area, ",属于：玩家", request.target_area_player_id])
	if not render_area:
		if not render_context.area_manager.render_areas.has(target_area_player_id):
			return
		push_error("RenderArea not found for target: " + str(target_area) + ",player:" + str(request.target_area_player_id))
		render_context.get_render_area(RenderArea.DefaultArea.DISCARD).process_request(request)
		return
	render_area.process_request(request)

## 区域创建回调：初始化该区域
func _on_render_context_area_created(area: RenderArea, _player_id: int) -> void:
	_initialize_render_area(area)
## 退出场景树：注销单例并断开本地与全局订阅，避免重入残留信号
func _exit_tree() -> void:
	if transport != null and _request_queue != null and transport.render_request_received.is_connected(_request_queue.enqueue):
		transport.render_request_received.disconnect(_request_queue.enqueue)
	_disconnect_console_signals()
	GlobalRegistry.disconnect_singleton(GlobalRegistry.AGENT_MANAGER_TYPE, _on_agent_manager_registered)
	GlobalRegistry.unregister_singleton(GlobalRegistry.RENDER_CONTROL_TYPE, self)
## 成对断开控制台信号
func _disconnect_console_signals() -> void:
	if GlobalConsole.c_select_hand_card.is_connected(_on_select_hand_card):
		GlobalConsole.c_select_hand_card.disconnect(_on_select_hand_card)
	if GlobalConsole.c_select_target.is_connected(_on_select_target):
		GlobalConsole.c_select_target.disconnect(_on_select_target)
	if GlobalConsole.c_play_selected_card.is_connected(_on_play_a_card):
		GlobalConsole.c_play_selected_card.disconnect(_on_play_a_card)
	if GlobalConsole.c_discard_cards.is_connected(_on_discard_cards):
		GlobalConsole.c_discard_cards.disconnect(_on_discard_cards)
	if GlobalConsole.c_abandon_response.is_connected(_on_abandon_response):
		GlobalConsole.c_abandon_response.disconnect(_on_abandon_response)
