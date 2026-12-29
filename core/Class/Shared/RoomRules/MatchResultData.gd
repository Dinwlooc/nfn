## 终局结果协议数据：承载 match_id、获胜阵营/玩家与平局标记，由会话层广播给全员。纯数据类，无节点与系统/渲染层依赖。
extends TransPack
class_name MatchResultData

#==字段==
## 对局 id
var match_id: int = 0
## 获胜阵营 team_id 列表（平局为空）
var winner_team_ids: PackedInt32Array = PackedInt32Array()
## 获胜方玩家 id 列表（含阵亡；平局为空）
var winner_player_ids: PackedInt32Array = PackedInt32Array()
## 是否平局
var is_draw: bool = false

#==序列化与类型标识==
## 序列化：按固定次序写出全部字段
## @override @side_effect
func serialize_to_buffer(buffer: StreamPeerBuffer) -> void:
	SerializationUtil.write(buffer, match_id)
	SerializationUtil.write(buffer, winner_team_ids)
	SerializationUtil.write(buffer, winner_player_ids)
	SerializationUtil.write(buffer, is_draw)
## 反序列化：按固定次序读回全部字段，使用 load 构造实例以兼容无全局类缓存环境
## @seam_override
static func deserialize_from_buffer(buffer: StreamPeerBuffer, pack_overriding: TransPack = null) -> TransPack:
	var result_data: Variant = pack_overriding
	if result_data == null:
		var result_script: Script = load("res://core/Class/Shared/RoomRules/MatchResultData.gd")
		result_data = result_script.new()
	result_data.match_id = SerializationUtil.read(buffer, TYPE_INT)
	result_data.winner_team_ids = SerializationUtil.read(buffer, TYPE_PACKED_INT32_ARRAY)
	result_data.winner_player_ids = SerializationUtil.read(buffer, TYPE_PACKED_INT32_ARRAY)
	result_data.is_draw = SerializationUtil.read(buffer, TYPE_BOOL)
	return result_data as TransPack
## 包类名标识
## @force_override @pure
static func get_class_name_static() -> StringName:
	return &"MatchResultData"
## 实例类名（显式重写，避免静态方法落回基类）
## @override @pure
func get_class_name() -> StringName:
	return &"MatchResultData"
