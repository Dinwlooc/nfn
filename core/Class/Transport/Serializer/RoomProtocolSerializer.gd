## 房间协议序列化路由：按类型标识经 PackedByteArray 编解码，新类型只追加、不插队。
extends TransPackSerializer
class_name RoomProtocolSerializer

## 房间协议数据类脚本（预加载常量；新建类名在无头模式不依赖全局类缓存）
const RoomSeatDataScript: Script = preload("res://core/Class/Shared/RoomRules/RoomSeatData.gd")
const HandshakeDataScript: Script = preload("res://core/Class/Shared/RoomRules/HandshakeData.gd")
const RoomStateDataScript: Script = preload("res://core/Class/Shared/RoomRules/RoomStateData.gd")
const RoomRequestDataScript: Script = preload("res://core/Class/Shared/RoomRules/RoomRequestData.gd")
const MatchStartDataScript: Script = preload("res://core/Class/Shared/RoomRules/MatchStartData.gd")
const RoomNoticeDataScript: Script = preload("res://core/Class/Shared/RoomRules/RoomNoticeData.gd")
const UserPackScript: Script = preload("res://core/Class/Shared/RoomRules/UserPack.gd")
const MatchResultDataScript: Script = preload("res://core/Class/Shared/RoomRules/MatchResultData.gd")
const DeckTextDataScript: Script = preload("res://core/Class/Shared/RoomRules/DeckTextData.gd")

## 支持序列化的房间协议类型表（下标即序列化标识；只追加、不插队）
static var room_classes: Array[Script] = [RoomSeatDataScript, HandshakeDataScript, RoomStateDataScript, RoomRequestDataScript, MatchStartDataScript, RoomNoticeDataScript, UserPackScript, MatchResultDataScript, DeckTextDataScript]
## 类名 → 索引 的正向注册表
static var _registry: Dictionary[StringName, int] = build_registry(room_classes)

## 序列化房间协议对象：先写类型标识，再写包体
static func serialize(obj: TransPack) -> PackedByteArray:
	var buffer: StreamPeerBuffer = StreamPeerBuffer.new()
	serialize_with_registry(buffer, obj, _registry)
	return buffer.data_array
## 反序列化房间协议对象：空缓冲或未知/越界标识返回 null
static func deserialize(serialized_data: PackedByteArray) -> TransPack:
	var buffer: StreamPeerBuffer = StreamPeerBuffer.new()
	buffer.data_array = serialized_data
	var result: TransPack = deserialize_with_registry(buffer, room_classes) as TransPack
	return result
