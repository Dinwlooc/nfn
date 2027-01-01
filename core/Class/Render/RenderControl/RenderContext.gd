## 渲染上下文：聚合区域/卡牌/状态/操作四个管理器，作为 Face 层与 [RenderControl] 的统一入口。
## 自身不持有渲染状态，只做转发与跨管理器协调（删除区域时联动清拖拽态、回收卡牌）。
extends RefCounted
class_name RenderContext

## 公共视角的玩家 id
const PUBLIC_PLAYER_ID: int = 1
## 公共渲染数据键：角色的渲染色系数据（按玩家 id 分区，值存 CharacterProfile）
const KEY_CHARACTER_COLOR_SCHEME: StringName = &"nfn:character_color_scheme"
## 公共渲染数据键：玩家战意槽中心提供者（按玩家 id 分区，值存玩家状态面板）
const KEY_MORALE_SLOT_ANCHOR: StringName = &"nfn:morale_slot_anchor"
## 区域管理器
var area_manager: RenderAreaManager
## 渲染项管理器
var item_manager: RenderItemManager
## 状态管理器
var state_manager: RenderStateManager
## 操作请求管理器
var operation_manager: OperationManager
## 文本管理器
var text_manager: CenterTextManager
## 静默应用开关：为 true 时渲染区域不再发出渲染/补间事件（快照静默通道用）
var silent_apply: bool = false
## 待冲刷的回收队列
var _pending_recycles: Array[RenderItem] = []
## 是否已安排延迟回收冲刷
var _recycle_scheduled: bool = false

## 公共渲染数据字典：键取命名空间（如 "nfn:character_color_scheme:<玩家 id>"），值为数据类实例
var render_data: Dictionary[StringName, Variant] = {}
## 公共渲染数据变更（参数为被写入或注销的键）
signal render_data_changed(key: StringName)
## 构造：创建三个默认管理器
func _init() -> void:
	area_manager = RenderAreaManager.new()
	item_manager = RenderItemManager.new()
	state_manager = RenderStateManager.new()
	text_manager = CenterTextManager.new()
	text_manager.setup_defaults(self)

# ================= 阶段通知接口 =================
## 通知阶段集合
## @delegates
func notify_stage_set(stage_set: RenderRequest.StageSet) -> void:
	state_manager.notify_stage_set(stage_set)

## 取当前阶段名（优先临时阶段，回退主阶段）
## @delegates
func get_current_stage_name() -> StringName:
	return state_manager.get_current_stage_name()

## 取当前阶段行动玩家 id（临时阶段取归属者，否则取主阶段玩家）
## @delegates
func get_current_stage_player_id() -> int:
	return state_manager.get_current_stage_player_id()

## 取主阶段行动玩家 id
## @delegates
func get_main_stage_player_id() -> int:
	return state_manager.get_main_stage_player_id()

## 取临时阶段归属玩家 id（无临时阶段时为 0）
## @delegates
func get_temp_stage_owner_id() -> int:
	return state_manager.get_temp_stage_owner_id()

# ================= 区域管理委托 =================
## 注册区域回调（回调签名：func(new_area: RenderArea, old_area: RenderArea)）
## @delegates
func connect_renderarea(area_name: StringName, callback: Callable, player_id: int = PUBLIC_PLAYER_ID) -> void:
	area_manager.connect_renderarea(area_name, callback, player_id)

## 移除区域回调
## @delegates
func disconnect_renderarea(area_name: StringName, callback: Callable, player_id: int = PUBLIC_PLAYER_ID) -> void:
	area_manager.disconnect_renderarea(area_name, callback, player_id)

## 注册区域实例（支持替换）
## @delegates
func register_render_area(area: RenderArea, player_id: int = PUBLIC_PLAYER_ID) -> void:
	area_manager.register_render_area(area, player_id)

## 注销区域
## @delegates
func unregister_render_area(area_name: StringName, player_id: int = PUBLIC_PLAYER_ID) -> void:
	area_manager.unregister_render_area(area_name, player_id)

## 取区域实例
func get_render_area(area_name: StringName, player_id: int = PUBLIC_PLAYER_ID) -> RenderArea:
	return area_manager.get_render_area(area_name, player_id)

## 取所有已注册玩家 id
func get_all_player_ids() -> Array[int]:
	return area_manager.get_all_player_ids()

## 取指定玩家的全部区域（字典副本）
func get_player_areas(player_id: int = PUBLIC_PLAYER_ID) -> Dictionary[StringName, RenderArea]:
	return area_manager.get_player_areas(player_id)

## 快照静默应用后的终态刷新：解除静默并广播各区域渲染更新，使区域与卡面恢复可见布局
## @side_effect
func refresh_after_snapshot_apply() -> void:
	silent_apply = false
	for player_id: int in get_all_player_ids():
		var areas: Dictionary = get_player_areas(player_id)
		for raw_area: Variant in areas.values():
			var area: RenderArea = raw_area as RenderArea
			if area != null and is_instance_valid(area):
				area.render_update()
## 创建并注册区域
## @delegates
func create_render_area(area_name: StringName, player_id: int = PUBLIC_PLAYER_ID) -> RenderArea:
	return area_manager.create_render_area(area_name, player_id)

## 删除区域：注销并联动清理拖拽态与卡牌
## @delegates
func delete_render_area(area: RenderArea) -> void:
	var dragged_state := state_manager.card_on_drag
	if dragged_state and dragged_state.area == area:
		state_manager.remove_card_on_drag()
	if dragged_state and dragged_state.area != area and dragged_state.card and dragged_state.card.get_parent() == area:
		state_manager.remove_card_on_drag()
	for child in area.get_children():
		if child is not RenderItem:
			continue
		var item: RenderItem = child
		area.remove_child(item)
		if item.data:
			item_manager.unregister_render_item(item.data.get_class_name(), item.data.get_id())
		area._disconnect_item_from_area(item)
		item_manager.recycle_item_immediate(item)
	area.queue_free()

## 按名称注销区域
## @delegates
func remove_render_area(area_name: StringName, player_id: int = PUBLIC_PLAYER_ID) -> void:
	var area: RenderArea = get_render_area(area_name, player_id)
	if not area:
		push_warning("Attempted to remove non-existent render area: ", area_name, " for player ", player_id)
		return
	unregister_render_area(area_name, player_id)
	delete_render_area(area)

# ================= RenderItem 管理委托 =================
## 取或创建渲染项
## @delegates
func get_or_create_item(item_pack: ItemPack) -> RenderItem:
	return item_manager.get_or_create_item(item_pack, self)

## 取已存在的渲染项
func get_item(item_pack: ItemPack) -> RenderItem:
	return item_manager.get_item(item_pack)

## 请求回收渲染项（延迟到帧末执行）
## @delegates
func request_recycle_item(item: RenderItem) -> void:
	_schedule_recycle(item)

## 立即冲刷待回收队列（FIFO、冲刷内新入队继续处理；默认延迟路径保留）
## @side_effect
func flush_deferred_recycles() -> void:
	_recycle_scheduled = false
	while not _pending_recycles.is_empty():
		var pending_item: RenderItem = _pending_recycles.pop_front()
		_recycle_item_deferred(pending_item)
## 登记待回收项并保证只安排一次延迟冲刷
## @internal
func _schedule_recycle(item: RenderItem) -> void:
	_pending_recycles.append(item)
	if not _recycle_scheduled:
		_recycle_scheduled = true
		flush_deferred_recycles.call_deferred()
## 延迟回收：注销登记并释放渲染项
## @delegates
func _recycle_item_deferred(item: RenderItem) -> void:
	if item.data:
		var item_type: StringName = item.data.get_class_name()
		var item_id: int = item.data.get_id()
		item_manager.unregister_render_item(item_type, item_id)
	if item.area_name:
		for player_id: int in area_manager.render_areas:
			var areas: Dictionary = area_manager.render_areas[player_id]
			if areas.has(item.area_name):
				var current_area: RenderArea = areas[item.area_name]
				if current_area:
					current_area._disconnect_item_from_area(item)
				break
	item_manager.recycle_item_to_pool(item)

## 按类型与 id 登记渲染项
## @delegates
func register_render_item(item_type: StringName, item_id: int, render_item: RenderItem) -> void:
	item_manager.register_render_item(item_type, item_id, render_item)

## 注销渲染项登记
## @delegates
func unregister_render_item(item_type: StringName, item_id: int) -> void:
	item_manager.unregister_render_item(item_type, item_id)

## 按类型与 id 取渲染项
func get_render_item_by_id(item_type: StringName, item_id: int) -> RenderItem:
	return item_manager.get_render_item_by_id(item_type, item_id)

# ================= 拖拽与状态管理委托 =================
## 记录拖拽态
## @delegates
func set_card_on_drag(area: RenderArea, realcard: RenderItem) -> void:
	state_manager.set_card_on_drag(area, realcard)

## 清除拖拽态
## @delegates
func remove_card_on_drag() -> void:
	state_manager.remove_card_on_drag()

## 取拖拽起点区域
func get_dragged_area() -> RenderArea:
	return state_manager.get_dragged_area()

## 取被拖拽卡牌
func get_dragged_card() -> RenderItem:
	return state_manager.get_dragged_card()

# ================= 决策快照门面 =================
## 取本地玩家 id
## @pure
func get_local_player_id() -> int:
	return area_manager.local_player_id

## 取指定玩家的手牌渲染区（缺失或类型不符返回 null）
## @nullable_pure
func get_hand_area(player_id: int = PUBLIC_PLAYER_ID) -> ItemRenderArea:
	return get_render_area(GlobalConstants.DefaultArea.HAND, player_id) as ItemRenderArea

## 取指定玩家的守区渲染区（缺失或类型不符返回 null）
## @nullable_pure
func get_defense_area(player_id: int = PUBLIC_PLAYER_ID) -> ItemRenderArea:
	return get_render_area(GlobalConstants.DefaultArea.DEFENCE, player_id) as ItemRenderArea

## 取玩家列表渲染区（缺失或类型不符返回 null）
## @nullable_pure
func get_players_area() -> ItemRenderArea:
	return get_render_area(GlobalConstants.DefaultArea.PLAYERS) as ItemRenderArea

## 取指定玩家手牌区当前卡牌数
## @pure
func get_hand_card_count(player_id: int = PUBLIC_PLAYER_ID) -> int:
	var hand_area: ItemRenderArea = get_hand_area(player_id)
	if hand_area == null:
		return 0
	return hand_area.get_item_count()

## 取指定玩家守区当前卡牌数
## @pure
func get_defense_card_count(player_id: int = PUBLIC_PLAYER_ID) -> int:
	var defense_area: ItemRenderArea = get_defense_area(player_id)
	if defense_area == null:
		return 0
	return defense_area.get_item_count()

## 估算指定玩家手牌上限（基础值；临时加成不在同步范围）
## @pure
func get_hand_limit(player_id: int = PUBLIC_PLAYER_ID) -> int:
	var mp: int = PlayerPack.STANDARD_MP
	var players_area: ItemRenderArea = get_players_area()
	if players_area != null:
		for item: RenderItem in players_area.items_pool:
			if item == null or item.data == null:
				continue
			var player_pack: PlayerPack = item.data as PlayerPack
			if player_pack == null or player_pack.get_id() != player_id:
				continue
			mp = player_pack.MP
			break
	return ceili(float(mp) / 4.0)

## 取指定玩家守区顶层牌的归属玩家 id（空守区按项目约定返回 0）
## @pure
func get_defense_top_card_owner(player_id: int = PUBLIC_PLAYER_ID) -> int:
	var defense_area: ItemRenderArea = get_defense_area(player_id)
	if defense_area == null:
		return 0
	for index: int in range(defense_area.items_pool.size() - 1, -1, -1):
		var item: RenderItem = defense_area.items_pool[index]
		if item == null or item.data == null:
			continue
		var card_pack: CardPack = item.data as CardPack
		if card_pack == null:
			continue
		return card_pack.player_id
	return 0

## 取指定玩家守区结算次数（同步自守区渲染区）
## @pure
func get_settle_count(player_id: int = PUBLIC_PLAYER_ID) -> int:
	var defense_area: RenderArea = get_render_area(GlobalConstants.DefaultArea.DEFENCE, player_id)
	if not (defense_area is RenderAreaDefence):
		return 0
	return (defense_area as RenderAreaDefence).settle_count

## 取指定玩家速度（同步自玩家数据包）
## @pure
func get_player_speed(player_id: int = PUBLIC_PLAYER_ID) -> int:
	var players_area: ItemRenderArea = get_players_area()
	if players_area == null:
		return PlayerPack.STANDARD_SPEED
	for item: RenderItem in players_area.items_pool:
		if item == null or item.data == null:
			continue
		var player_pack: PlayerPack = item.data as PlayerPack
		if player_pack == null or player_pack.get_id() != player_id:
			continue
		return player_pack.speed
	return PlayerPack.STANDARD_SPEED

## 取指定玩家手牌 id 序列（按区域顺序，用于局势指纹）
## @pure
func get_hand_card_ids(player_id: int = PUBLIC_PLAYER_ID) -> PackedInt32Array:
	var ids: PackedInt32Array = []
	var hand_area: ItemRenderArea = get_hand_area(player_id)
	if hand_area == null:
		return ids
	for item: RenderItem in hand_area.items_pool:
		if item == null or item.data == null:
			continue
		ids.append(item.data.get_id())
	return ids

# ================= 操作管理 =================
## 注入操作请求管理器
## @side_effect
func set_operation_manager(manager: OperationManager) -> void:
	operation_manager = manager

## 取操作请求管理器
func get_operation_manager() -> OperationManager:
	return operation_manager

# ================= 公共渲染数据 =================
## 写入公共渲染数据（同键覆盖并广播；每个键只放一个数据类实例）
## @side_effect
func register_render_data(key: StringName, value: Variant) -> void:
	render_data[key] = value
	render_data_changed.emit(key)

## 注销公共渲染数据（缺失时忽略，注销成功时广播）
## @side_effect
func unregister_render_data(key: StringName) -> void:
	if not render_data.has(key):
		return
	render_data.erase(key)
	render_data_changed.emit(key)

## 取公共渲染数据（缺失时返回 null）
## @nullable_pure
func get_render_data(key: StringName) -> Variant:
	return render_data.get(key, null)

## 清空公共渲染数据
## @side_effect
func clear_render_data() -> void:
	var keys: Array[StringName] = []
	for key: StringName in render_data:
		keys.append(key)
	render_data.clear()
	for key: StringName in keys:
		render_data_changed.emit(key)

## 组合角色渲染色系数据的键：命名空间加玩家 id
## @pure
static func character_color_scheme_key(player_id: int) -> StringName:
	return StringName("%s:%d" % [KEY_CHARACTER_COLOR_SCHEME, player_id])
## 组合战意槽锚点数据的键：命名空间加玩家 id（值存提供槽中心的玩家状态面板）
## @pure
static func morale_slot_anchor_key(player_id: int) -> StringName:
	return StringName("%s:%d" % [KEY_MORALE_SLOT_ANCHOR, player_id])
