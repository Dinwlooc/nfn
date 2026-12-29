## 用户级属性协议数据：承载用户昵称与在线状态，由会话层下发。纯数据类，无节点与系统/渲染层依赖。
extends TransPack
class_name UserPack

#==字段==
## 用户唯一 id
var user_id: int = 0
## 用户显示昵称（昵称唯一权威来源）
var user_name: String = ""
## 是否在线（已连接为 true，断线为 false）
var is_online: bool = true

#==序列化与类型标识==
## 序列化：按固定次序写出全部字段
## @override @side_effect
func serialize_to_buffer(buffer: StreamPeerBuffer) -> void:
	SerializationUtil.write(buffer, user_id)
	SerializationUtil.write(buffer, user_name)
	SerializationUtil.write(buffer, is_online)
## 反序列化：按固定次序读回全部字段，使用 load 构造实例以兼容无全局类缓存环境
## @seam_override
static func deserialize_from_buffer(buffer: StreamPeerBuffer, pack_overriding: TransPack = null) -> TransPack:
	var user_pack: Variant = pack_overriding
	if user_pack == null:
		var user_pack_script: Script = load("res://core/Class/Shared/RoomRules/UserPack.gd")
		user_pack = user_pack_script.new()
	user_pack.user_id = SerializationUtil.read(buffer, TYPE_INT)
	user_pack.user_name = SerializationUtil.read(buffer, TYPE_STRING)
	user_pack.is_online = SerializationUtil.read(buffer, TYPE_BOOL)
	return user_pack as TransPack
## 包类名标识
## @force_override @pure
static func get_class_name_static() -> StringName:
	return &"UserPack"
## 实例类名（显式重写，避免静态方法落回基类）
## @override @pure
func get_class_name() -> StringName:
	return &"UserPack"
