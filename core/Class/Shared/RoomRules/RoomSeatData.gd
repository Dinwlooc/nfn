## 房间席位协议数据：席位绑定、控制权、阵营与角色。纯数据类，无节点与系统/渲染层依赖。
extends TransPack
class_name RoomSeatData

## 席位控制者类型：原绑定者本人、人类替打、服务器 Agent
enum ControllerKind {
	OWNER_HUMAN,
	STANDIN_HUMAN,
	SERVER_AGENT
}

## 席位索引（-1 表示未分配）
var seat_index: int = -1
## 席位绑定归属用户 id（0 表示无主 AI 席）
var owner_user_id: int = 0
## 当前控制者用户 id（0 表示服务器 Agent）
var controller_user_id: int = 0
## 当前控制者类型
var controller_kind: ControllerKind = ControllerKind.SERVER_AGENT
## 阵营 id（0 表示各自为战/无阵营）
var team_id: int = 0
## 角色标识
var character_id: StringName = &""
## 准备状态
var ready: bool = false
## 当前对局玩家 id（开局预分配并回写，0 表示未分配/已回房清零）
var player_id: int = 0

## 序列化：按固定次序写出全部字段
## @override @side_effect
func serialize_to_buffer(buffer: StreamPeerBuffer) -> void:
	SerializationUtil.write(buffer, seat_index)
	SerializationUtil.write(buffer, owner_user_id)
	SerializationUtil.write(buffer, controller_user_id)
	SerializationUtil.write(buffer, controller_kind)
	SerializationUtil.write(buffer, team_id)
	SerializationUtil.write(buffer, character_id)
	SerializationUtil.write(buffer, ready)
	SerializationUtil.write(buffer, player_id)
## 反序列化：按固定次序读回全部字段；未传入实例时按脚本路径构造（无头模式不依赖全局类缓存）
## @seam_override
static func deserialize_from_buffer(buffer: StreamPeerBuffer, pack_overriding: TransPack = null) -> TransPack:
	var seat: Variant = pack_overriding
	if seat == null:
		var seat_script: Script = load("res://core/Class/Shared/RoomRules/RoomSeatData.gd")
		seat = seat_script.new()
	seat.seat_index = SerializationUtil.read(buffer, TYPE_INT)
	seat.owner_user_id = SerializationUtil.read(buffer, TYPE_INT)
	seat.controller_user_id = SerializationUtil.read(buffer, TYPE_INT)
	seat.controller_kind = SerializationUtil.read(buffer, TYPE_INT)
	seat.team_id = SerializationUtil.read(buffer, TYPE_INT)
	seat.character_id = SerializationUtil.read(buffer, TYPE_STRING_NAME)
	seat.ready = SerializationUtil.read(buffer, TYPE_BOOL)
	seat.player_id = SerializationUtil.read(buffer, TYPE_INT)
	return seat as TransPack
## 包类名标识
## @force_override @pure
static func get_class_name_static() -> StringName:
	return &"RoomSeatData"
## 实例类名（显式重写，避免静态方法落回基类）
## @override @pure
func get_class_name() -> StringName:
	return &"RoomSeatData"
