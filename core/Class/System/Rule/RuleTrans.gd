## 规则传输工具类，负责根据区域可见性将卡牌、玩家等数据打包并发送给客户端。
## 所有方法均为静态纯函数，不持有状态。
@abstract
extends Object
class_name RuleTrans
## 按收件人投递计划：ItemSet 收件人、是否广播计数与显式阻断标记
class DeliveryPlan:
	extends RefCounted
	## 可见性组合是否有定义
	var valid: bool = false
	## 是否为显式阻断（PRIVATE->PRIVATE）
	var blocked: bool = false
	## ItemSet 收件人（-1 不发送，0 广播，>0 单播 peer）
	var item_recipient_peer: int = -1
	## 是否向全部收件人广播 ItemCountSet
	var broadcast_count: bool = false
## 构造可见性投递计划（纯函数；隐藏区计数按公开处理，不分视角）
## @pure
static func build_delivery_plan(src_vis: Area.Visibility, tgt_vis: Area.Visibility, owner_peer_id: int) -> DeliveryPlan:
	var plan: DeliveryPlan = DeliveryPlan.new()
	match [src_vis, tgt_vis]:
		[Area.Visibility.PUBLIC, Area.Visibility.PUBLIC]:
			plan.valid = true
			plan.item_recipient_peer = 0
		[Area.Visibility.PUBLIC, Area.Visibility.PRIVATE]:
			plan.valid = true
			plan.item_recipient_peer = owner_peer_id if owner_peer_id > 0 else -1
			plan.broadcast_count = true
		[Area.Visibility.PUBLIC, Area.Visibility.INVISIBLE]:
			plan.valid = true
			plan.item_recipient_peer = 0
		[Area.Visibility.PRIVATE, Area.Visibility.PUBLIC]:
			plan.valid = true
			plan.item_recipient_peer = 0
		[Area.Visibility.PRIVATE, Area.Visibility.PRIVATE]:
			plan.valid = true
			plan.blocked = true
		[Area.Visibility.PRIVATE, Area.Visibility.INVISIBLE]:
			plan.valid = true
			plan.item_recipient_peer = owner_peer_id if owner_peer_id > 0 else -1
			plan.broadcast_count = true
		[Area.Visibility.INVISIBLE, Area.Visibility.PUBLIC]:
			plan.valid = true
			plan.item_recipient_peer = 0
		[Area.Visibility.INVISIBLE, Area.Visibility.PRIVATE]:
			plan.valid = true
			plan.item_recipient_peer = owner_peer_id if owner_peer_id > 0 else -1
			plan.broadcast_count = true
		[Area.Visibility.INVISIBLE, Area.Visibility.INVISIBLE]:
			plan.valid = true
			plan.broadcast_count = true
		_:
			plan.valid = false
	return plan
## 解析玩家当前收件 peer：连网时仅接受在线 peer，单机未连网调试回落 player.peer_id
## @pure
static func resolve_owner_peer_id(player: Player) -> int:
	if player == null:
		return -1
	if player.peer_id <= 0:
		return -1
	var manager: NetworkManager = GlobalTransport.network_manager
	if manager == null or manager.connection_state != NetworkManager.ConnectionState.CONNECTED:
		return player.peer_id
	var security: SecurityManager = GlobalTransport.security_manager
	if security != null and security.get_user_id_by_peer(player.peer_id) > 0:
		return player.peer_id
	return -1

## 解析增量视角身份为 player id：Player 实例传 player_manager 时须与在座实例同一，否则按观战 0；整数按原 player id
## @pure
static func resolve_viewer_player_id(viewer: Variant, player_manager: PlayersManager = null) -> int:
	if viewer is Player:
		var candidate: Player = viewer as Player
		if player_manager != null:
			var seated: Player = player_manager.get_player_by_id(candidate.get_id())
			if seated == null or seated != candidate:
				return 0
		return candidate.get_id()
	if typeof(viewer) == TYPE_INT:
		return viewer as int
	return 0

## 判断区域对指定视角是否可见（增量与快照共用 Area.is_visible_to 统一 PUBLIC/PRIVATE/INVISIBLE 规则）
## @pure
static func is_area_visible_to(area: Area, viewer: Variant, player_manager: PlayersManager = null) -> bool:
	if area == null:
		return false
	return area.is_visible_to(resolve_viewer_player_id(viewer, player_manager))

## 发送区域卡牌数量变化通知（不传输具体卡牌包）
## @atomic
static func send_count_change(
	source_area: Area,
	target_area: Area,
	new_total_count: int,
	event_type: RenderRequest.ItemSet.EventType = RenderRequest.ItemSet.EventType.UPDATE,
	custom_params: Dictionary[StringName, Variant] = {}
) -> void:
	var source_player_id: int = source_area.player.get_id() if source_area else RenderRequest.PUBLIC_AREA_PLAYER_ID
	var request: RenderRequest.ItemCountSet = RenderRequest.ItemCountSet.new(
		target_area.area_name,
		new_total_count,
		event_type,
		target_area.player.get_id(),
		source_area.area_name if source_area else target_area.area_name,
		source_player_id
	)
	request.set_custom_params(custom_params)
	request.send_to_player(MultiplayerPeer.TARGET_PEER_BROADCAST)

## 发送一组物品包（ItemPack）到客户端
## @delegates
static func send_items(
	source_area: Area,
	target_area: Area,
	new_items: Array[ItemPack],
	event_type: RenderRequest.ItemSet.EventType = RenderRequest.ItemSet.EventType.DRAW,
	custom_params: Dictionary[StringName, Variant] = {}
) -> void:
	_distribute_item_request(
		source_area, target_area, new_items,
		target_area.area_name, event_type,
		target_area.player.get_id(),
		custom_params,
		source_area.area_name if source_area else target_area.area_name,
		source_area.player.get_id() if source_area else target_area.player.get_id()
	)

## 发送卡牌列表到客户端，根据区域可见性决定使用的包类型。
## 移动到不可见区域后清除缓存；不可见区域间移动不获取包。
## @delegates
static func send_cards(
	source_area: Area,
	target_area: Area,
	new_cards: Array[Card],
	event_type: RenderRequest.ItemSet.EventType = RenderRequest.ItemSet.EventType.DRAW,
	custom_params: Dictionary[StringName, Variant] = {}
) -> void:
	var target_vis: Area.Visibility = target_area.visibility
	var source_vis: Area.Visibility = source_area.visibility if source_area else Area.Visibility.PUBLIC

	# 不可见区域间移动：仅发送计数，不获取卡牌包
	if source_area != null and target_vis == Area.Visibility.INVISIBLE and source_vis == Area.Visibility.INVISIBLE:
		var req: RenderRequest.ItemCountSet = RenderRequest.ItemCountSet.new(
			target_area.area_name,
			target_area.card_count(),
			event_type,
			target_area.player.get_id(),
			source_area.area_name,
			source_area.player.get_id()
		)
		req.set_custom_params(custom_params)
		req.send_to_player(MultiplayerPeer.TARGET_PEER_BROADCAST)
		return

	# 判断是否使用完整包
	var use_full_pack: bool = false
	if target_vis == Area.Visibility.PUBLIC and (source_area == null or source_vis != Area.Visibility.PUBLIC):
		use_full_pack = true

	var item_packs: Array[ItemPack] = []
	item_packs.resize(new_cards.size())
	var i: int = 0
	for card: Card in new_cards:
		item_packs[i] = card.get_full_pack() if use_full_pack else card.get_pack()
		i += 1

	# 若移入不可见区域，立即清除卡牌包缓存，避免下次获取增量包时使用过期的版本号
	if target_vis == Area.Visibility.INVISIBLE:
		for card: Card in new_cards:
			card.clear_pack_cache()

	send_items(source_area, target_area, item_packs, event_type, custom_params)

## 发送玩家增量更新
## @delegates
static func send_player_delta_updates(
	players: Array[Player],
	event_type: RenderRequest.ItemSet.EventType = RenderRequest.ItemSet.EventType.UPDATE,
	source_player_id: int = RenderRequest.PUBLIC_AREA_PLAYER_ID,
	custom_params: Dictionary[StringName, Variant] = {}
) -> void:
	if players.is_empty():
		return
	var delta_packs: Array[ItemPack] = []
	for player: Player in players:
		if player == null:
			continue
		if player.is_dead and event_type != RenderRequest.ItemSet.EventType.DEATH:
			continue
		var pack: PlayerPack = player.get_pack()
		if pack:
			delta_packs.append(pack)
	if delta_packs.is_empty():
		return
	send_player_delta_packs(delta_packs, event_type, source_player_id, custom_params)

## 发送玩家增量包列表
static func send_player_delta_packs(
	delta_packs: Array[ItemPack],
	event_type: RenderRequest.ItemSet.EventType = RenderRequest.ItemSet.EventType.UPDATE,
	source_player_id: int = RenderRequest.PUBLIC_AREA_PLAYER_ID,
	custom_params: Dictionary[StringName, Variant] = {}
) -> void:
	if delta_packs.is_empty():
		return
	var request: RenderRequest.ItemSet = RenderRequest.ItemSet.new(
		GlobalConstants.AREA_TYPES[GlobalConstants.AreaType.PLAYERS],
		event_type,
		delta_packs,
		RenderRequest.PUBLIC_AREA_PLAYER_ID,
		GlobalConstants.AREA_TYPES[GlobalConstants.AreaType.PLAYERS],
		source_player_id
	)
	request.set_custom_params(custom_params)
	request.send_to_player(MultiplayerPeer.TARGET_PEER_BROADCAST)

## 向指定客户端发送玩家全量数据
## @atomic
static func send_players_full_updates(players: Array[Player], peer_id: int) -> void:
	var full_packs: Array[ItemPack] = []
	for player: Player in players:
		full_packs.append(player.get_full_pack())
	if full_packs.is_empty():
		return
	var request: RenderRequest.ItemSet = RenderRequest.ItemSet.new(
		GlobalConstants.AREA_TYPES[GlobalConstants.AreaType.PLAYERS],
		RenderRequest.ItemSet.EventType.UPDATE,
		full_packs,
		RenderRequest.PUBLIC_AREA_PLAYER_ID,
		GlobalConstants.AREA_TYPES[GlobalConstants.AreaType.PLAYERS],
		RenderRequest.PUBLIC_AREA_PLAYER_ID
	)
	GlobalTransport.send_render_request(peer_id, request)

## 通过玩家管理器向指定客户端发送全量玩家数据
## @delegates
static func send_all_players_full_updates_from_manager(manager: PlayersManager, peer_id: int) -> void:
	send_players_full_updates(manager.players, peer_id)

# --- 内部辅助 ---

## 根据源区域与目标区域的可见性组合，决定发送 ItemSet 或 ItemCountSet 到哪些玩家
## @atomic
static func _distribute_item_request(
	source_area: Area,
	target_area: Area,
	new_items: Array[ItemPack],
	target_area_name: StringName,
	event_type: RenderRequest.ItemSet.EventType,
	target_area_player_id: int,
	custom_params: Dictionary[StringName, Variant],
	source_area_name: StringName,
	source_area_player_id: int
) -> void:
	var src_vis: Area.Visibility = source_area.visibility if source_area else Area.Visibility.PUBLIC
	var tgt_vis: Area.Visibility = target_area.visibility
	var private_owner_peer: int = 0
	if tgt_vis == Area.Visibility.PRIVATE:
		private_owner_peer = resolve_owner_peer_id(target_area.player)
	elif src_vis == Area.Visibility.PRIVATE:
		private_owner_peer = resolve_owner_peer_id(source_area.player)
	var plan: DeliveryPlan = build_delivery_plan(src_vis, tgt_vis, private_owner_peer)
	if not plan.valid:
		push_error("RuleTrans: unknown visibility combination")
		return
	if plan.blocked:
		push_error("RuleTrans: PRIVATE->PRIVATE not implemented, please handle manually")
		return
	var make_item_set: Callable = func() -> RenderRequest.ItemSet:
		var req: RenderRequest.ItemSet = RenderRequest.ItemSet.new(
			target_area_name, event_type, new_items,
			target_area_player_id, source_area_name, source_area_player_id
		)
		req.set_custom_params(custom_params)
		return req
	var make_item_count_set: Callable = func() -> RenderRequest.ItemCountSet:
		var req: RenderRequest.ItemCountSet = RenderRequest.ItemCountSet.new(
			target_area_name, target_area.card_count(), event_type,
			target_area_player_id, source_area_name, source_area_player_id
		)
		req.set_custom_params(custom_params)
		return req
	if plan.item_recipient_peer != -1:
		make_item_set.call().send_to_player(plan.item_recipient_peer)
	if plan.broadcast_count:
		make_item_count_set.call().send_to_player(MultiplayerPeer.TARGET_PEER_BROADCAST)
	if source_area != null and src_vis == Area.Visibility.PUBLIC and tgt_vis == Area.Visibility.PRIVATE:
		_send_public_leave_handoffs(target_area_name, target_area_player_id, new_items, private_owner_peer)
## 公开区移入私有区时，向除属主外的在线 peer 投递手牌交接请求：仅带物品类型与 id，目标为属主手牌表现区，由敌方手牌区表现播放向属主位置移动后回收动画
## @side_effect
static func _send_public_leave_handoffs(target_area_name: StringName, target_area_player_id: int, new_items: Array[ItemPack], owner_peer_id: int) -> void:
	if new_items.is_empty():
		return
	var manager: NetworkManager = GlobalTransport.network_manager
	if manager == null:
		return
	var security: SecurityManager = GlobalTransport.security_manager
	if security == null:
		return
	var stripped_items: Array[ItemPack] = []
	for item_pack: ItemPack in new_items:
		if item_pack == null:
			continue
		var stripped: ItemPack = item_pack.get_script().new() as ItemPack
		if stripped == null:
			continue
		stripped.id = item_pack.get_id()
		stripped.version = 0
		stripped.merge_mask = 0
		stripped.is_full_update = false
		stripped_items.append(stripped)
	if stripped_items.is_empty():
		return
	var sent_peers: Dictionary[int, bool] = {}
	for peer_id: int in security.get_authenticated_peer_ids():
		if peer_id <= 0 or peer_id == owner_peer_id:
			continue
		if sent_peers.has(peer_id):
			continue
		sent_peers[peer_id] = true
		var handoff_request: RenderRequest.ItemRemoveSet = RenderRequest.ItemRemoveSet.new(target_area_name, stripped_items, target_area_player_id)
		GlobalTransport.send_render_request(peer_id, handoff_request)

## 发送宿主 Buff 从属更新：按宿主所在区域可见性三档路由（PUBLIC 广播、PRIVATE 单播属主、INVISIBLE 仅 CLEAR 广播）
static func send_buff_update(game_state: GameState, host_item: Item) -> void:
	if not game_state or not host_item or not game_state.buff_manager:
		return
	var packs: Array[BuffPack] = game_state.buff_manager.build_buff_packs(host_item)
	var event_type: RenderRequest.BuffUpdate.EventType = RenderRequest.BuffUpdate.EventType.UPDATE
	if packs.is_empty():
		event_type = RenderRequest.BuffUpdate.EventType.CLEAR
		var host_pack: BuffPack = BuffPack.new()
		host_pack.host_item_type = host_item.data.pack_class.get_class_name_static()
		host_pack.host_item_id = host_item.get_id()
		packs.append(host_pack)
	var target_area_name: StringName = RenderArea.DefaultArea.DISCARD
	var target_player_id: int = RenderRequest.PUBLIC_AREA_PLAYER_ID
	var host_area: Area = null
	if host_item is Player:
		target_area_name = RenderArea.DefaultArea.PLAYERS
	elif host_item is Card:
		var card: Card = host_item as Card
		if card == null or card.area_name == &"":
			return
		host_area = game_state.area_registry.get_area(card.area_player_id, card.area_name)
		if host_area == null:
			return
		target_area_name = host_area.area_name
		target_player_id = host_area.player.get_id() if host_area.player != null else RenderRequest.PUBLIC_AREA_PLAYER_ID
	var request: RenderRequest.BuffUpdate = RenderRequest.BuffUpdate.new(
		target_area_name, event_type, packs, target_player_id
	)
	if host_area == null or is_area_visible_to(host_area, 0):
		request.send_to_player(MultiplayerPeer.TARGET_PEER_BROADCAST)
		return
	if is_area_visible_to(host_area, host_area.player):
		var owner_peer_id: int = resolve_owner_peer_id(host_area.player)
		if owner_peer_id > 0:
			request.send_to_player(owner_peer_id)
		return
	if host_area.visibility == Area.Visibility.INVISIBLE and event_type == RenderRequest.BuffUpdate.EventType.CLEAR:
		request.send_to_player(MultiplayerPeer.TARGET_PEER_BROADCAST)

## 发送阶段集合请求（对指定嵌套位点上的一个阶段发送增量包）
## @atomic
static func send_stage_set(game_state: GameState, stage: Stage) -> void:
	if not stage:
		return
	var stage_set: RenderRequest.StageSet = game_state.stage_manager.build_stage_set(stage)
	stage_set.send_to_player(MultiplayerPeer.TARGET_PEER_BROADCAST)

## 发送守区结算摘要（结算计数与本次结算牌 / 对抗牌 id）
## @atomic
static func send_settle_summary(defensive_area: AreaDefence, settle_card: Card, oppose_card: Card) -> void:
	if not defensive_area:
		return
	var settle_card_id: int = settle_card.get_id() if settle_card else -1
	var oppose_card_id: int = oppose_card.get_id() if oppose_card else -1
	var request: RenderRequest.SettleSet = RenderRequest.SettleSet.new(
		defensive_area.settle_count,
		settle_card_id,
		oppose_card_id,
		defensive_area.player.get_id()
	)
	request.send_to_player(MultiplayerPeer.TARGET_PEER_BROADCAST)
