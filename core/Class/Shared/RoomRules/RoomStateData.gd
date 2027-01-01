## 房间同步状态协议数据：房主、席位、观战列表、游戏模式、阵营配置与成员昵称表。纯数据类，无节点与系统/渲染层依赖。
extends TransPack
class_name RoomStateData

#==字段==
## 房主用户 id
var host_user_id: int = 0
## 状态修订号
var state_revision: int = 0
## 最大席位数（2..8）
var max_seat_count: int = 2
## 游戏模式（与座位策略互斥，数值即线上编码）
enum GameMode {
	FREE_FOR_ALL = 0,
	TEAM = 1,
}
## 当前游戏模式：各自为战或团队战
var game_mode: int = GameMode.FREE_FOR_ALL
## 已启用的阵营 id 列表（各自为战下保留配置但忽略）
var enabled_team_ids: PackedInt32Array = PackedInt32Array()
## 座位策略（对应 SeatArrangement.ArrangementMode：0 全随机 / 1 交叉 / 2 并肩）
var arrangement_mode: int = 0
## 已占用的房间席位列表
var seats: Array[RoomSeatData] = []
## 观战用户 id 列表
var spectator_user_ids: PackedInt32Array = PackedInt32Array()
## 成员用户 id 到显示昵称的映射
var member_names: Dictionary[int, String] = {}
## 牌库目录版本（每次刷新递增）
var deck_catalog_revision: int = 0
## 牌库目录是否处于载入中状态（热重载/扫盘期间为 true）
var deck_catalog_loading: bool = false
## 牌库目录条目：合规牌库在前，自检不通过被驱逐的锁定条目在末尾（各自按 deck_id 排序）
var deck_catalog_entries: Array[DeckCatalogEntryData] = []

#==序列化与类型标识==
## 序列化：手写全部字段、seats（数量+逐项）与 member_names（数量+键值对）
## @override @side_effect
func serialize_to_buffer(buffer: StreamPeerBuffer) -> void:
	SerializationUtil.write(buffer, host_user_id)
	SerializationUtil.write(buffer, state_revision)
	SerializationUtil.write(buffer, max_seat_count)
	SerializationUtil.write(buffer, game_mode)
	SerializationUtil.write(buffer, enabled_team_ids.size())
	for team_id: int in enabled_team_ids:
		SerializationUtil.write(buffer, team_id)
	SerializationUtil.write(buffer, arrangement_mode)
	SerializationUtil.write(buffer, seats.size())
	var fallback_seat_script: Script = load("res://core/Class/Shared/RoomRules/RoomSeatData.gd")
	for seat: RoomSeatData in seats:
		var target_seat: RoomSeatData = seat
		if target_seat == null:
			target_seat = fallback_seat_script.new() as RoomSeatData
		target_seat.serialize_to_buffer(buffer)
	SerializationUtil.write(buffer, spectator_user_ids.size())
	for spectator_id: int in spectator_user_ids:
		SerializationUtil.write(buffer, spectator_id)
	var name_keys: Array[int] = []
	for user_id: int in member_names.keys():
		name_keys.append(user_id)
	name_keys.sort()
	SerializationUtil.write(buffer, name_keys.size())
	for user_id: int in name_keys:
		SerializationUtil.write(buffer, user_id)
		SerializationUtil.write(buffer, member_names[user_id])
	SerializationUtil.write(buffer, deck_catalog_revision)
	SerializationUtil.write(buffer, deck_catalog_loading)
	SerializationUtil.write(buffer, deck_catalog_entries.size())
	var entry_script: Script = load("res://core/Class/Shared/RoomRules/DeckCatalogEntryData.gd")
	for catalog_entry: DeckCatalogEntryData in deck_catalog_entries:
		var target_entry: RefCounted = catalog_entry
		if target_entry == null:
			target_entry = entry_script.new() as RefCounted
		target_entry.call(&"serialize_to_buffer", buffer)
## 反序列化：按固定次序读回全部字段，使用 load 构造实例以兼容无全局类缓存环境
## @seam_override
static func deserialize_from_buffer(buffer: StreamPeerBuffer, pack_overriding: TransPack = null) -> TransPack:
	var state: Variant = pack_overriding
	if state == null:
		var state_script: Script = load("res://core/Class/Shared/RoomRules/RoomStateData.gd")
		state = state_script.new()
	state.host_user_id = SerializationUtil.read(buffer, TYPE_INT)
	state.state_revision = SerializationUtil.read(buffer, TYPE_INT)
	state.max_seat_count = SerializationUtil.read(buffer, TYPE_INT)
	state.game_mode = SerializationUtil.read(buffer, TYPE_INT)
	var enabled_team_count: int = SerializationUtil.read(buffer, TYPE_INT)
	var loaded_teams: PackedInt32Array = PackedInt32Array()
	for _i: int in range(enabled_team_count):
		loaded_teams.append(SerializationUtil.read(buffer, TYPE_INT))
	state.enabled_team_ids = loaded_teams
	state.arrangement_mode = SerializationUtil.read(buffer, TYPE_INT)
	var seat_count: int = SerializationUtil.read(buffer, TYPE_INT)
	var seat_script: Script = load("res://core/Class/Shared/RoomRules/RoomSeatData.gd")
	var loaded_seats: Array[RoomSeatData] = []
	for _i: int in range(seat_count):
		var seat_instance: RoomSeatData = seat_script.new() as RoomSeatData
		var seat_pack: TransPack = seat_script.call(&"deserialize_from_buffer", buffer, seat_instance) as TransPack
		var seat: RoomSeatData = seat_pack as RoomSeatData
		if seat != null:
			loaded_seats.append(seat)
	state.seats = loaded_seats
	var spectator_count: int = SerializationUtil.read(buffer, TYPE_INT)
	var loaded_spectators: PackedInt32Array = PackedInt32Array()
	for _i: int in range(spectator_count):
		loaded_spectators.append(SerializationUtil.read(buffer, TYPE_INT))
	state.spectator_user_ids = loaded_spectators
	var member_count: int = SerializationUtil.read(buffer, TYPE_INT)
	var loaded_names: Dictionary[int, String] = {}
	for _i: int in range(member_count):
		var user_id: int = SerializationUtil.read(buffer, TYPE_INT)
		var display_name: String = SerializationUtil.read(buffer, TYPE_STRING)
		loaded_names[user_id] = display_name
	state.member_names = loaded_names
	state.deck_catalog_revision = SerializationUtil.read(buffer, TYPE_INT)
	state.deck_catalog_loading = SerializationUtil.read(buffer, TYPE_BOOL)
	var catalog_count: int = SerializationUtil.read(buffer, TYPE_INT)
	var catalog_entry_script: Script = load("res://core/Class/Shared/RoomRules/DeckCatalogEntryData.gd")
	var loaded_entries: Array[DeckCatalogEntryData] = []
	for _i: int in range(catalog_count):
		var entry_instance: RefCounted = catalog_entry_script.new() as RefCounted
		var entry_result: RefCounted = catalog_entry_script.call(&"deserialize_from_buffer", buffer, entry_instance) as RefCounted
		if entry_result == null:
			continue
		var loaded_entry: DeckCatalogEntryData = entry_result as DeckCatalogEntryData
		if loaded_entry != null:
			loaded_entries.append(loaded_entry)
	state.deck_catalog_entries = loaded_entries
	return state as TransPack
## 包类名标识
## @force_override @pure
static func get_class_name_static() -> StringName:
	return &"RoomStateData"
## 实例类名（显式重写，避免静态方法落回基类）
## @override @pure
func get_class_name() -> StringName:
	return &"RoomStateData"
