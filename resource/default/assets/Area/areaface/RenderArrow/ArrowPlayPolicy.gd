## 出牌与指向策略：以渲染上下文门面为唯一数据源，纯函数静态判定“守区可出牌”“可指向守区顶牌”“是否建立主线”。
## 纯静态工具类：不持状态、不接触游戏状态，静态方法天然外生，不标副作用范式。
extends RefCounted
# ==================== 常量 ====================
## 守区可出牌阶段：主阶段
const STAGE_MAIN: StringName = &"Main"
## 守区可出牌阶段：守区攻防
const STAGE_DEFENSE_BATTLE: StringName = &"DefenseBattle"
## 攻击牌类型名
const CARD_TYPE_ATTACK: StringName = GlobalConstants.DefaultCard.ATTACK
## 防御牌类型名
const CARD_TYPE_DEFENCE: StringName = GlobalConstants.DefaultCard.DEFENCE
## 攻击距离默认值（手牌数据包不携带覆盖）
const DEFAULT_ATTACK_RANGE: int = 1
# ==================== 公开静态方法 ====================
## 当前阶段是否允许向守区出牌（仅主阶段与守区攻防阶段）
## @pure
static func is_guard_zone_play_stage(context: RenderContext) -> bool:
	if context == null:
		return false
	var stage_name: StringName = context.get_current_stage_name()
	return stage_name == STAGE_MAIN or stage_name == STAGE_DEFENSE_BATTLE
## 判断本地玩家的手牌能否合法打向目标玩家（阶段、响应权、目标许可、距离、行动点、叠放与速度）
## @pure
static func can_play_card_to_target(context: RenderContext, hand_card: RenderItem, target_player: RenderItem) -> bool:
	if context == null or hand_card == null or target_player == null:
		return false
	if hand_card.data == null or target_player.data == null:
		return false
	var card_pack: CardPack = hand_card.data as CardPack
	var target_player_pack: PlayerPack = target_player.data as PlayerPack
	if card_pack == null or target_player_pack == null:
		return false
	var card_type: StringName = card_pack.get_card_type()
	if card_type != CARD_TYPE_ATTACK and card_type != CARD_TYPE_DEFENCE:
		return true
	if not is_guard_zone_play_stage(context):
		return false
	var local_id: int = context.get_local_player_id()
	if local_id <= 0:
		return false
	var stage_name: StringName = context.get_current_stage_name()
	if not RenderDecisionBuilder.is_responsive(context, local_id, stage_name):
		return false
	var target_id: int = target_player_pack.get_id()
	if target_id <= 0:
		return false
	if stage_name == STAGE_DEFENSE_BATTLE and target_id != context.get_temp_stage_owner_id():
		return false
	var is_attack: bool = card_type == CARD_TYPE_ATTACK
	if is_attack and target_id == local_id:
		return false
	if not is_attack and target_id != local_id:
		return false
	var players_area: ItemRenderArea = context.get_players_area()
	if players_area == null:
		return false
	var local_pack: PlayerPack = _find_player_pack(players_area, local_id)
	var target_pack: PlayerPack = _find_player_pack(players_area, target_id)
	if local_pack == null or target_pack == null:
		return false
	if local_pack.seat_index < 0 or target_pack.seat_index < 0:
		return false
	if context.get_defense_top_card_owner(target_id) == local_id:
		return false
	if is_attack:
		var attack_range: int = DEFAULT_ATTACK_RANGE
		if attack_range <= 1:
			attack_range = DEFAULT_ATTACK_RANGE
		if target_id != local_id:
			var distance: int = _compute_seat_distance(players_area, local_pack.seat_index, target_pack.seat_index)
			if distance > attack_range:
				return false
		var cost: int = 0
		if hand_card.data is HandCardPack:
			cost = (hand_card.data as HandCardPack).modified_cost
		if cost > local_pack.AP:
			return false
		if context.get_settle_count(target_id) >= context.get_player_speed(local_id):
			return false
	return true
## 判断能否把箭头指向指定守区的顶层牌（自身守区仅攻击牌、敌方守区仅防御牌，且手牌可合法出牌）
## @pure
static func can_point_to_guard_card(context: RenderContext, target_player_id: int, top_card: RenderItem, hand_card: RenderItem) -> bool:
	if context == null or top_card == null or hand_card == null:
		return false
	if top_card.data == null or not (top_card.data is CardPack) or hand_card.data == null:
		return false
	if target_player_id <= 0:
		return false
	var local_id: int = context.get_local_player_id()
	if local_id <= 0:
		return false
	var top_type: StringName = (top_card.data as CardPack).get_card_type()
	var hand_type: StringName = (hand_card.data as CardPack).get_card_type()
	var player_item: RenderItem = _find_player_item(context, target_player_id)
	if player_item == null:
		return false
	if target_player_id == local_id:
		if top_type != CARD_TYPE_ATTACK or hand_type != CARD_TYPE_DEFENCE:
			return false
		return can_play_card_to_target(context, hand_card, player_item)
	if top_type != CARD_TYPE_DEFENCE or hand_type != CARD_TYPE_ATTACK:
		return false
	return can_play_card_to_target(context, hand_card, player_item)
## 判断是否应建立主指示线（指向自身时仅指向守区内可响应的牌才建线，指向他人时按可出牌预测）
## @pure
static func should_build_main_line(context: RenderContext, hand_selected: Array[RenderItem], player_selected: Array[RenderItem], target_player: RenderItem, target_item: RenderItem) -> bool:
	if context == null or hand_selected == null or player_selected == null:
		return false
	if hand_selected.is_empty() or player_selected.is_empty():
		return false
	if target_player == null or target_item == null:
		return false
	var local_id: int = context.get_local_player_id()
	var target_player_id: int = 0
	if target_player.data != null:
		target_player_id = target_player.data.get_id()
	if local_id > 0 and target_player_id == local_id:
		return target_item != target_player
	return can_play_card_to_target(context, hand_selected[-1], target_player)
# ==================== 私有静态方法 ====================
## 在玩家区中按玩家 id 查找玩家数据包（忽略空项）
## @pure
static func _find_player_pack(players_area: ItemRenderArea, player_id: int) -> PlayerPack:
	if players_area == null or player_id <= 0:
		return null
	for item: RenderItem in players_area.items_pool:
		if item == null or item.data == null:
			continue
		var player_pack: PlayerPack = item.data as PlayerPack
		if player_pack == null or player_pack.get_id() != player_id:
			continue
		return player_pack
	return null
## 在玩家区中按玩家 id 查找玩家渲染项
## @pure
static func _find_player_item(context: RenderContext, player_id: int) -> RenderItem:
	var players_area: ItemRenderArea = context.get_players_area()
	if players_area == null:
		return null
	for item: RenderItem in players_area.items_pool:
		if item == null or item.data == null:
			continue
		var player_pack: PlayerPack = item.data as PlayerPack
		if player_pack == null or player_pack.get_id() != player_id:
			continue
		return item
	return null
## 计算两位玩家在环形座位上的最短距离（就座玩家总数为环长）
## @pure
static func _compute_seat_distance(players_area: ItemRenderArea, seat_a: int, seat_b: int) -> int:
	var seat_total: int = _count_seated_players(players_area)
	if seat_total <= 0:
		return 0
	var diff: int = absi(seat_a - seat_b)
	return mini(diff, seat_total - diff)
## 统计玩家区中已就座（座位号非负）的玩家数量
## @pure
static func _count_seated_players(players_area: ItemRenderArea) -> int:
	if players_area == null:
		return 0
	var count: int = 0
	for item: RenderItem in players_area.items_pool:
		if item == null or item.data == null:
			continue
		var player_pack: PlayerPack = item.data as PlayerPack
		if player_pack == null or player_pack.seat_index < 0:
			continue
		count += 1
	return count
