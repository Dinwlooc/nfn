## 对局开局通知协议数据：包含服务端分配的 match_id、确定性随机种子及最终排座成员列表。纯数据类，无节点与系统/渲染层依赖。
extends TransPack
class_name MatchStartData

#==字段==
## 对局唯一标识
var match_id: int = 0
## 开局确定性随机种子
var seed_value: int = 0
## 按最终位置 0..n-1 排列的参战席位列表
var members: Array[RoomSeatData] = []
## 是否需要客户端以全量快照重建初始化（仅开局后中途加入/重连补发开局为 true；完整开局广播为 false）
var needs_snapshot: bool = false
## 非序列化临时映射：最终位置 i 对应的排座前原席位索引（仅服务端开局预分配回写用）
var source_seat_indices: PackedInt32Array = PackedInt32Array()

#==序列化与类型标识==
## 序列化：手写 match_id、seed_value 及成员数量与 RoomSeatData 逐项
## @override @side_effect
func serialize_to_buffer(buffer: StreamPeerBuffer) -> void:
	SerializationUtil.write(buffer, match_id)
	SerializationUtil.write(buffer, seed_value)
	SerializationUtil.write(buffer, members.size())
	var fallback_seat_script: Script = load("res://core/Class/Shared/RoomRules/RoomSeatData.gd")
	for member: RoomSeatData in members:
		var target_member: RoomSeatData = member
		if target_member == null:
			target_member = fallback_seat_script.new() as RoomSeatData
		target_member.serialize_to_buffer(buffer)
	SerializationUtil.write(buffer, needs_snapshot)
## 反序列化：按固定次序读回全部字段，使用 load 构造实例以兼容无全局类缓存环境
## @seam_override
static func deserialize_from_buffer(buffer: StreamPeerBuffer, pack_overriding: TransPack = null) -> TransPack:
	var start_data: Variant = pack_overriding
	if start_data == null:
		var start_script: Script = load("res://core/Class/Shared/RoomRules/MatchStartData.gd")
		start_data = start_script.new()
	start_data.match_id = SerializationUtil.read(buffer, TYPE_INT)
	start_data.seed_value = SerializationUtil.read(buffer, TYPE_INT)
	var member_count: int = SerializationUtil.read(buffer, TYPE_INT)
	var seat_script: Script = load("res://core/Class/Shared/RoomRules/RoomSeatData.gd")
	var loaded_members: Array[RoomSeatData] = []
	for _i: int in range(member_count):
		var seat_instance: RoomSeatData = seat_script.new() as RoomSeatData
		var seat_pack: TransPack = seat_script.call(&"deserialize_from_buffer", buffer, seat_instance) as TransPack
		var seat: RoomSeatData = seat_pack as RoomSeatData
		if seat != null:
			loaded_members.append(seat)
	start_data.members = loaded_members
	start_data.needs_snapshot = SerializationUtil.read(buffer, TYPE_BOOL)
	return start_data as TransPack
## 包类名标识
## @force_override @pure
static func get_class_name_static() -> StringName:
	return &"MatchStartData"
## 实例类名（显式重写，避免静态方法落回基类）
## @override @pure
func get_class_name() -> StringName:
	return &"MatchStartData"
