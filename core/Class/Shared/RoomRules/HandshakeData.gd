## 握手协议数据：协议版本、会话令牌、受理结果与用户标识。纯数据类，无节点与系统/渲染层依赖。
extends TransPack
class_name HandshakeData

## 当前协议版本
const CURRENT_PROTOCOL_VERSION: int = 1
## 会话令牌最大 UTF-8 字节长度
const MAX_SESSION_TOKEN_BYTES: int = 128

## 协议版本
var protocol_version: int = CURRENT_PROTOCOL_VERSION
## 会话令牌（空串表示首次连接；UTF-8，0~128 字节）
var session_token: String = ""
## 是否受理握手
var accepted: bool = false
## 拒绝/失败错误码（空串表示无错误）
var error_code: StringName = &""
## 服务端分配的用户 id
var user_id: int = 0
## 用户名
var user_name: String = ""

## 序列化：按固定次序写出全部字段
## @override @side_effect
func serialize_to_buffer(buffer: StreamPeerBuffer) -> void:
	SerializationUtil.write(buffer, protocol_version)
	SerializationUtil.write(buffer, session_token)
	SerializationUtil.write(buffer, accepted)
	SerializationUtil.write(buffer, error_code)
	SerializationUtil.write(buffer, user_id)
	SerializationUtil.write(buffer, user_name)
## 反序列化：按固定次序读回全部字段；未传入实例时按脚本路径构造（无头模式不依赖全局类缓存）
## @seam_override
static func deserialize_from_buffer(buffer: StreamPeerBuffer, pack_overriding: TransPack = null) -> TransPack:
	var handshake: Variant = pack_overriding
	if handshake == null:
		var handshake_script: Script = load("res://core/Class/Shared/RoomRules/HandshakeData.gd")
		handshake = handshake_script.new()
	handshake.protocol_version = SerializationUtil.read(buffer, TYPE_INT)
	handshake.session_token = SerializationUtil.read(buffer, TYPE_STRING)
	handshake.accepted = SerializationUtil.read(buffer, TYPE_BOOL)
	handshake.error_code = SerializationUtil.read(buffer, TYPE_STRING_NAME)
	handshake.user_id = SerializationUtil.read(buffer, TYPE_INT)
	handshake.user_name = SerializationUtil.read(buffer, TYPE_STRING)
	return handshake as TransPack
## 包类名标识
## @force_override @pure
static func get_class_name_static() -> StringName:
	return &"HandshakeData"
## 实例类名（显式重写，避免静态方法落回基类）
## @override @pure
func get_class_name() -> StringName:
	return &"HandshakeData"
