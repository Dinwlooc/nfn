## 服务端权威全量快照构造器：只在命令处理原子边界由 System.capture_snapshot 调用。
extends RefCounted

const MatchSnapshotScript: Script = preload("res://core/Class/System/Snapshot/MatchSnapshot.gd")
## 快照线协议编解码器脚本（读取协议版本常量）
const SnapshotSerializerScript: Script = preload("res://core/Class/Transport/Serializer/SnapshotSerializer.gd")

## 构造指定观察者用户视角的完整快照：显式 player_id>=0 时按该视角解析（SessionLayer 经 RoomSeatData.player_id 提供）；未提供时按在线用户当前 peer 解析，未匹配按观战 player id 0 判定
## @pure
static func build(system: Variant, viewer_user_id: int, explicit_viewer_player_id: int = -1) -> Variant:
	var game_state: GameState = system.game_state
	if explicit_viewer_player_id >= 0:
		var explicit_local: int = explicit_viewer_player_id if _is_seated_player_id(game_state, explicit_viewer_player_id) else 0
		return _build_with_viewer(system, explicit_viewer_player_id, explicit_local, viewer_user_id)
	var viewer_player_id: int = 0
	var local_player_id: int = 0
	if viewer_user_id > 0 and game_state.users != null and game_state.users.has(viewer_user_id):
		var viewer_peer_id: int = GlobalTransport.security_manager.get_peer_id_by_user(viewer_user_id)
		for player: Player in game_state.player_manager.players:
			if viewer_peer_id > 0 and player.peer_id == viewer_peer_id:
				viewer_player_id = player.get_id()
				local_player_id = player.get_id()
				break
	return _build_with_viewer(system, viewer_player_id, local_player_id, viewer_user_id)

## 构造显式视角（player id 或 Player 实例）的完整快照：非在座 Player 实例按观战 player id 0 判定并防 id 撞号
## @pure
static func build_for_viewer(system: Variant, viewer: Variant) -> Variant:
	var game_state: GameState = system.game_state
	var viewer_player_id: int = _resolve_viewer_player_id(game_state, viewer)
	var local_player_id: int = viewer_player_id if _is_seated_player_id(game_state, viewer_player_id) else 0
	return _build_with_viewer(system, viewer_player_id, local_player_id, 0)

## 解析显式视角为可见性判定用 player id：Player 实例须与玩家管理器中的在座实例同一才按其 id，否则按观战 0
## @pure
static func _resolve_viewer_player_id(game_state: GameState, viewer: Variant) -> int:
	if viewer is Player:
		var candidate: Player = viewer as Player
		var seated: Player = game_state.player_manager.get_player_by_id(candidate.get_id())
		if seated != null and seated == candidate:
			return candidate.get_id()
		return 0
	if typeof(viewer) == TYPE_INT:
		return viewer as int
	return 0

## 判定 player id 是否为真实在座玩家（排除 0 观战与 1 公共占位）
## @pure
static func _is_seated_player_id(game_state: GameState, viewer_player_id: int) -> bool:
	if viewer_player_id <= GlobalConstants.PUBLIC_PLAYER_ID:
		return false
	return game_state.player_manager.get_player_by_id(viewer_player_id) != null

## 以已解析视角构建快照：快照与增量共用 Area.is_visible_to(viewer_player_id) 统一可见性谓词
## @pure
static func _build_with_viewer(system: Variant, viewer_player_id: int, local_player_id: int, viewer_user_id: int) -> Variant:
	var snapshot: Variant = MatchSnapshotScript.new()
	var game_state: GameState = system.game_state
	snapshot.match_id = game_state.match_id
	snapshot.match_seq = system.command_processor.get_action_sequence()
	snapshot.render_seq = system.transport.session_gateway.get_render_seq() if system.transport != null and system.transport.session_gateway != null else 0
	snapshot.protocol_version = SnapshotSerializerScript.PROTOCOL_VERSION
	snapshot.is_full_update = true
	snapshot.viewer_user_id = viewer_user_id
	snapshot.local_player_id = local_player_id
	var visible_card_ids: Dictionary[int, bool] = {}
	for area: Area in game_state.area_registry.get_all_areas():
		var area_snap: Variant = MatchSnapshotScript.AreaSnapshot.new()
		area_snap.player_id = area.player.get_id() if area.player != null else 0
		area_snap.area_name = area.area_name
		area_snap.visibility = int(area.visibility)
		area_snap.card_count = area.card_count()
		if area.is_visible_to(viewer_player_id):
			for card: Card in area.get_all_cards():
				if card == null:
					continue
				var card_pack: ItemPack = card.get_full_pack()
				_stamp_pack(card, card_pack)
				area_snap.cards.append(card_pack)
				visible_card_ids[card.get_id()] = true
		snapshot.areas.append(area_snap)
	for player: Player in game_state.player_manager.players:
		var player_pack: PlayerPack = player.get_full_pack() as PlayerPack
		if player_pack != null:
			_stamp_pack(player, player_pack)
			snapshot.players.append(player_pack)
		var seat_snap: Variant = MatchSnapshotScript.SeatSnapshot.new()
		seat_snap.player_id = player.get_id()
		seat_snap.peer_id = player.peer_id
		seat_snap.seat_index = player.seat_index
		seat_snap.team_id = player.team_id
		seat_snap.control_epoch = system.operation_handler.session_gateway.get_control_epoch(player.get_id())
		seat_snap.is_ai = player.peer_id == PlayersManager.ai_peer_id
		snapshot.seats.append(seat_snap)
	if game_state.buff_manager != null and not game_state.buff_manager.instances.is_empty():
		var host_map: Dictionary[int, Item] = {}
		for buff: Buff in game_state.buff_manager.instances.values():
			if buff != null and buff.host_item != null:
				host_map[buff.host_item.get_instance_id()] = buff.host_item
		for host: Item in host_map.values():
			var host_visible: bool = false
			if host is Player:
				host_visible = true
			elif host is Card:
				host_visible = visible_card_ids.has(host.get_id())
			if not host_visible:
				continue
			var packs: Array[BuffPack] = game_state.buff_manager.build_buff_packs(host)
			if packs.is_empty():
				continue
			var buff_snap: Variant = MatchSnapshotScript.BuffSnapshot.new()
			buff_snap.host_type = host.data.pack_class.get_class_name_static() if host.data != null and host.data.pack_class != null else &""
			buff_snap.host_id = host.get_id()
			for pack: BuffPack in packs:
				buff_snap.packs.append(pack)
			snapshot.buffs.append(buff_snap)
	var stage_manager: StageManager = game_state.stage_manager
	snapshot.main_stage_index = stage_manager.current_main_stage_index
	snapshot.main_stage_name = stage_manager.current_main_stage_name
	snapshot.current_stage_name = stage_manager.current_stage.stage_name if stage_manager.current_stage != null else &""
	snapshot.current_player_id = stage_manager.current_player_id
	var added_stage_ids: Dictionary[int, bool] = {}
	for temp_stage: Stage in stage_manager.temp_stage_stack:
		if temp_stage == null:
			continue
		var temp_snap: Variant = _build_stage_snapshot(temp_stage, stage_manager.get_stage_site(temp_stage), temp_stage == stage_manager.current_stage)
		snapshot.stages.append(temp_snap)
		added_stage_ids[temp_stage.get_instance_id()] = true
	if stage_manager.current_stage != null and not added_stage_ids.has(stage_manager.current_stage.get_instance_id()):
		var current_snap: Variant = _build_stage_snapshot(stage_manager.current_stage, stage_manager.get_stage_site(stage_manager.current_stage), true)
		snapshot.stages.append(current_snap)
	if game_state.timer != null:
		snapshot.timer_remaining = maxf(0.0, game_state.timer.time_left)
		snapshot.timer_paused = game_state.timer.paused
	snapshot.responsive_player_ids = system.operation_handler.get_responsive_player_ids()
	snapshot.is_settling = game_state.is_settling()
	if game_state.match_result != null:
		snapshot.winner_team_ids = game_state.match_result.winner_team_ids.duplicate()
		snapshot.is_draw = game_state.match_result.is_draw
		snapshot.winner_player_ids = game_state.match_result.winner_player_ids.duplicate()
	return snapshot

static func _build_stage_snapshot(stage: Stage, site: int, is_current: bool) -> Variant:
	var stage_snap: Variant = MatchSnapshotScript.StageSnapshot.new()
	stage_snap.site = site
	stage_snap.is_current = is_current
	stage_snap.is_paused = stage.is_paused
	stage_snap.time_limit = stage.time_limit
	var stage_pack: StagePack = stage.get_full_pack() as StagePack
	_stamp_pack(stage, stage_pack)
	stage_snap.pack = stage_pack
	return stage_snap

## 全量包写入权威 last_pack.version 并标记 full_update；不修改实体 last_pack 本身
static func _stamp_pack(entity: Entity, pack: TransPack) -> void:
	if pack == null:
		return
	pack.version = entity.last_pack.version if entity.last_pack != null else 0
	if pack is ItemPack:
		var item_pack: ItemPack = pack as ItemPack
		item_pack.is_full_update = true
		item_pack.update_merge_mask()
	elif pack is StagePack:
		var stage_pack: StagePack = pack as StagePack
		stage_pack.is_full_update = true
		stage_pack.merge_mask = -1
