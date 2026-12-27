## 房间事件与错误通知协议数据：承载请求拒绝、踢出、系统提示等轻量通知信息。纯数据类，无节点与系统/渲染层依赖。
extends TransPack
class_name RoomNoticeData

#==字段==
## 通知类型标识
var kind: StringName = &""
## 关联发起用户 id
var user_id: int = 0
## 关联目标用户 id
var target_user_id: int = 0
## 错误码（空表示无错误）
var error_code: StringName = &""
## 提示文本
var text: String = ""

#==序列化与类型标识==
## 序列化：按固定次序写出全部字段
## @override @side_effect
func serialize_to_buffer(buffer: StreamPeerBuffer) -> void:
	SerializationUtil.write(buffer, kind)
	SerializationUtil.write(buffer, user_id)
	SerializationUtil.write(buffer, target_user_id)
	SerializationUtil.write(buffer, error_code)
	SerializationUtil.write(buffer, text)
## 反序列化：按固定次序读回全部字段，使用 load 构造实例以兼容无全局类缓存环境
## @seam_override
static func deserialize_from_buffer(buffer: StreamPeerBuffer, pack_overriding: TransPack = null) -> TransPack:
	var notice: Variant = pack_overriding
	if notice == null:
		var notice_script: Script = load("res://core/Class/Shared/RoomRules/RoomNoticeData.gd")
		notice = notice_script.new()
	notice.kind = SerializationUtil.read(buffer, TYPE_STRING_NAME)
	notice.user_id = SerializationUtil.read(buffer, TYPE_INT)
	notice.target_user_id = SerializationUtil.read(buffer, TYPE_INT)
	notice.error_code = SerializationUtil.read(buffer, TYPE_STRING_NAME)
	notice.text = SerializationUtil.read(buffer, TYPE_STRING)
	return notice as TransPack
## 包类名标识
## @force_override @pure
static func get_class_name_static() -> StringName:
	return &"RoomNoticeData"
## 实例类名（显式重写，避免静态方法落回基类）
## @override @pure
func get_class_name() -> StringName:
	return &"RoomNoticeData"
