## M2a-2 全量快照线协议编解码器：MatchSnapshot（服务端 DTO）与 PackedByteArray 互转。
## 协议版本 4：末尾追加终局 winner_player_ids（有界 varint 读取）；is_full_update 恒为 true；BuffPack 本版不携带版本字段。
extends RefCounted
class_name SnapshotSerializer

## 快照线协议版本（不匹配即拒解码）
const PROTOCOL_VERSION: int = 4
## 快照 DTO 脚本（预加载常量；无头模式不依赖全局类缓存）
const MatchSnapshotScript: Script = preload("res://core/Class/System/Snapshot/MatchSnapshot.gd")
## 单数组长度上限（防损坏包造成超大分配）
const MAX_ARRAY_COUNT: int = 100000
## 单个 varint 最大字节数（64 位 zigzag 编码上限）
const MAX_VARINT_BYTES: int = 10

#==public==
## 序列化快照：固定字段按快照协议 `PROTOCOL_VERSION` 顺序写出；空快照或非法快照返回空字节数组
## @pure
static func serialize(snapshot: Variant) -> PackedByteArray:
	if snapshot == null:
		return PackedByteArray()
	var buffer: StreamPeerBuffer = StreamPeerBuffer.new()
	SerializationUtil.write(buffer, PROTOCOL_VERSION)
	SerializationUtil.write(buffer, int(snapshot.is_full_update))
	SerializationUtil.write(buffer, int(snapshot.match_id))
	SerializationUtil.write(buffer, int(snapshot.match_seq))
	SerializationUtil.write(buffer, int(snapshot.render_seq))
	SerializationUtil.write(buffer, int(snapshot.viewer_user_id))
	SerializationUtil.write(buffer, int(snapshot.local_player_id))
	SerializationUtil.write(buffer, snapshot.areas.size())
	for area_snap: Variant in snapshot.areas:
		SerializationUtil.write(buffer, int(area_snap.player_id))
		SerializationUtil.write(buffer, StringName(area_snap.area_name))
		SerializationUtil.write(buffer, int(area_snap.visibility))
		SerializationUtil.write(buffer, int(area_snap.card_count))
		SerializationUtil.write(buffer, area_snap.cards.size())
		for card_pack: ItemPack in area_snap.cards:
			SerializationUtil.write(buffer, ItemSerializer.serialize(card_pack, StreamPeerBuffer.new()))
	SerializationUtil.write(buffer, snapshot.players.size())
	for player_pack: PlayerPack in snapshot.players:
		player_pack.serialize_to_buffer(buffer)
	SerializationUtil.write(buffer, snapshot.buffs.size())
	for buff_snap: Variant in snapshot.buffs:
		SerializationUtil.write(buffer, StringName(buff_snap.host_type))
		SerializationUtil.write(buffer, int(buff_snap.host_id))
		SerializationUtil.write(buffer, buff_snap.packs.size())
		for buff_pack: BuffPack in buff_snap.packs:
			buff_pack.serialize_to_buffer(buffer)
	SerializationUtil.write(buffer, snapshot.stages.size())
	for stage_snap: Variant in snapshot.stages:
		SerializationUtil.write(buffer, int(stage_snap.site))
		if stage_snap.pack == null:
			return PackedByteArray()
		stage_snap.pack.serialize_to_buffer(buffer)
		SerializationUtil.write(buffer, bool(stage_snap.is_current))
		SerializationUtil.write(buffer, bool(stage_snap.is_paused))
		SerializationUtil.write(buffer, float(stage_snap.time_limit))
	SerializationUtil.write(buffer, int(snapshot.main_stage_index))
	SerializationUtil.write(buffer, StringName(snapshot.main_stage_name))
	SerializationUtil.write(buffer, StringName(snapshot.current_stage_name))
	SerializationUtil.write(buffer, int(snapshot.current_player_id))
	SerializationUtil.write(buffer, float(snapshot.timer_remaining))
	SerializationUtil.write(buffer, bool(snapshot.timer_paused))
	SerializationUtil.write(buffer, snapshot.responsive_player_ids)
	SerializationUtil.write(buffer, snapshot.seats.size())
	for seat_snap: Variant in snapshot.seats:
		SerializationUtil.write(buffer, int(seat_snap.player_id))
		SerializationUtil.write(buffer, int(seat_snap.peer_id))
		SerializationUtil.write(buffer, int(seat_snap.seat_index))
		SerializationUtil.write(buffer, int(seat_snap.team_id))
		SerializationUtil.write(buffer, int(seat_snap.control_epoch))
		SerializationUtil.write(buffer, bool(seat_snap.is_ai))
	SerializationUtil.write(buffer, bool(snapshot.is_settling))
	SerializationUtil.write(buffer, snapshot.winner_team_ids)
	SerializationUtil.write(buffer, bool(snapshot.is_draw))
	SerializationUtil.write(buffer, snapshot.winner_player_ids)
	return buffer.data_array

## 反序列化快照：版本不符、非全量、尾部余字节或字段缺失均返回 null（不半应用）
## @pure
static func deserialize(bytes: PackedByteArray) -> Variant:
	if bytes.is_empty():
		return null
	var buffer: StreamPeerBuffer = StreamPeerBuffer.new()
	buffer.data_array = bytes
	if buffer.get_available_bytes() < 4:
		return null
	var version: int = SerializationUtil.read(buffer, TYPE_INT)
	if version != PROTOCOL_VERSION:
		return null
	if buffer.get_available_bytes() <= 0:
		return null
	var full_flag: int = SerializationUtil.read(buffer, TYPE_INT)
	if full_flag != 1:
		return null
	if buffer.get_available_bytes() < 20:
		return null
	var snapshot: Variant = MatchSnapshotScript.new()
	snapshot.protocol_version = version
	snapshot.is_full_update = true
	snapshot.match_id = SerializationUtil.read(buffer, TYPE_INT)
	snapshot.match_seq = SerializationUtil.read(buffer, TYPE_INT)
	snapshot.render_seq = SerializationUtil.read(buffer, TYPE_INT)
	snapshot.viewer_user_id = SerializationUtil.read(buffer, TYPE_INT)
	snapshot.local_player_id = SerializationUtil.read(buffer, TYPE_INT)
	var area_count: int = SerializationUtil.read(buffer, TYPE_INT)
	if area_count < 0 or area_count > MAX_ARRAY_COUNT:
		return null
	for _i: int in range(area_count):
		if buffer.get_available_bytes() <= 0:
			return null
		var area_snap: Variant = MatchSnapshotScript.AreaSnapshot.new()
		area_snap.player_id = SerializationUtil.read(buffer, TYPE_INT)
		area_snap.area_name = SerializationUtil.read(buffer, TYPE_STRING_NAME)
		area_snap.visibility = SerializationUtil.read(buffer, TYPE_INT)
		area_snap.card_count = SerializationUtil.read(buffer, TYPE_INT)
		var card_count: int = SerializationUtil.read(buffer, TYPE_INT)
		if card_count < 0 or card_count > MAX_ARRAY_COUNT:
			return null
		for _j: int in range(card_count):
			var card_bytes: PackedByteArray = SerializationUtil.read(buffer, TYPE_PACKED_BYTE_ARRAY)
			var card_pack: ItemPack = _deserialize_item(card_bytes)
			if card_pack == null:
				return null
			area_snap.cards.append(card_pack)
		snapshot.areas.append(area_snap)
	var player_count: int = SerializationUtil.read(buffer, TYPE_INT)
	if player_count < 0 or player_count > MAX_ARRAY_COUNT:
		return null
	for _i: int in range(player_count):
		var player_pack: PlayerPack = PlayerPack.deserialize_from_buffer(buffer)
		if player_pack == null:
			return null
		snapshot.players.append(player_pack)
	var buff_count: int = SerializationUtil.read(buffer, TYPE_INT)
	if buff_count < 0 or buff_count > MAX_ARRAY_COUNT:
		return null
	for _i: int in range(buff_count):
		var buff_snap: Variant = MatchSnapshotScript.BuffSnapshot.new()
		buff_snap.host_type = SerializationUtil.read(buffer, TYPE_STRING_NAME)
		buff_snap.host_id = SerializationUtil.read(buffer, TYPE_INT)
		var pack_count: int = SerializationUtil.read(buffer, TYPE_INT)
		if pack_count < 0 or pack_count > MAX_ARRAY_COUNT:
			return null
		for _j: int in range(pack_count):
			var buff_pack: BuffPack = BuffPack.deserialize_from_buffer(buffer)
			if buff_pack == null:
				return null
			buff_snap.packs.append(buff_pack)
		snapshot.buffs.append(buff_snap)
	var stage_count: int = SerializationUtil.read(buffer, TYPE_INT)
	if stage_count < 0 or stage_count > MAX_ARRAY_COUNT:
		return null
	for _i: int in range(stage_count):
		var stage_snap: Variant = MatchSnapshotScript.StageSnapshot.new()
		stage_snap.site = SerializationUtil.read(buffer, TYPE_INT)
		stage_snap.pack = StagePack.deserialize_from_buffer(buffer)
		if stage_snap.pack == null:
			return null
		stage_snap.is_current = SerializationUtil.read(buffer, TYPE_BOOL)
		stage_snap.is_paused = SerializationUtil.read(buffer, TYPE_BOOL)
		stage_snap.time_limit = SerializationUtil.read(buffer, TYPE_FLOAT)
		snapshot.stages.append(stage_snap)
	snapshot.main_stage_index = SerializationUtil.read(buffer, TYPE_INT)
	snapshot.main_stage_name = SerializationUtil.read(buffer, TYPE_STRING_NAME)
	snapshot.current_stage_name = SerializationUtil.read(buffer, TYPE_STRING_NAME)
	snapshot.current_player_id = SerializationUtil.read(buffer, TYPE_INT)
	snapshot.timer_remaining = SerializationUtil.read(buffer, TYPE_FLOAT)
	snapshot.timer_paused = SerializationUtil.read(buffer, TYPE_BOOL)
	snapshot.responsive_player_ids = SerializationUtil.read(buffer, TYPE_PACKED_INT32_ARRAY)
	var seat_count: int = SerializationUtil.read(buffer, TYPE_INT)
	if seat_count < 0 or seat_count > MAX_ARRAY_COUNT:
		return null
	for _i: int in range(seat_count):
		var seat_snap: Variant = MatchSnapshotScript.SeatSnapshot.new()
		seat_snap.player_id = SerializationUtil.read(buffer, TYPE_INT)
		seat_snap.peer_id = SerializationUtil.read(buffer, TYPE_INT)
		seat_snap.seat_index = SerializationUtil.read(buffer, TYPE_INT)
		seat_snap.team_id = SerializationUtil.read(buffer, TYPE_INT)
		seat_snap.control_epoch = SerializationUtil.read(buffer, TYPE_INT)
		seat_snap.is_ai = SerializationUtil.read(buffer, TYPE_BOOL)
		snapshot.seats.append(seat_snap)
	snapshot.is_settling = SerializationUtil.read(buffer, TYPE_BOOL)
	snapshot.winner_team_ids = SerializationUtil.read(buffer, TYPE_PACKED_INT32_ARRAY)
	snapshot.is_draw = SerializationUtil.read(buffer, TYPE_BOOL)
	var winner_player_ids: Variant = _read_bounded_int32_array(buffer)
	if winner_player_ids == null:
		return null
	snapshot.winner_player_ids = winner_player_ids
	if buffer.get_available_bytes() != 0:
		return null
	return snapshot

#==private==
## 有界读取 zigzag varint：可用字节不足、超过最大字节数或未终止即返回 null
static func _read_bounded_varint(buffer: StreamPeerBuffer) -> Variant:
	var result: int = 0
	var shift: int = 0
	var byte_count: int = 0
	while byte_count < MAX_VARINT_BYTES:
		if buffer.get_available_bytes() <= 0:
			return null
		var current: int = buffer.get_u8()
		byte_count += 1
		result |= (current & 0x7F) << shift
		if (current & 0x80) == 0:
			return (result >> 1) ^ -(result & 1)
		shift += 7
	return null
## 有界读取 int32 数组：数量越界或任一元素截断即返回 null
static func _read_bounded_int32_array(buffer: StreamPeerBuffer) -> Variant:
	var count_value: Variant = _read_bounded_varint(buffer)
	if count_value == null:
		return null
	var count: int = int(count_value)
	if count < 0 or count > MAX_ARRAY_COUNT:
		return null
	var result: PackedInt32Array = PackedInt32Array()
	for _i: int in range(count):
		var element_value: Variant = _read_bounded_varint(buffer)
		if element_value == null:
			return null
		result.append(int(element_value))
	return result
## 反序列化单个物品包字节：失败返回 null
## @pure
static func _deserialize_item(item_bytes: PackedByteArray) -> ItemPack:
	if item_bytes.is_empty():
		return null
	var item_buffer: StreamPeerBuffer = StreamPeerBuffer.new()
	item_buffer.data_array = item_bytes
	return ItemSerializer.deserialize(item_buffer) as ItemPack
