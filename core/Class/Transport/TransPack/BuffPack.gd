## Buff 从属更新数据包：描述某个 Buff 从属于某个宿主 Item 的当前展示数据。
extends TransPack
class_name BuffPack
## Buff 键，同时作为渲染键
var buff: StringName = &""
## 层数
var stack_count: int = 1
## 宿主物品类型标识（如 card/player）
var host_item_type: StringName = &""
## 宿主物品 id
var host_item_id: int = 0
## 详情键值映射
var render_values: Dictionary[StringName, Variant] = {}
## 序列化公共字段与 render_values
## @override @side_effect
func serialize_to_buffer(buffer: StreamPeerBuffer) -> void:
	SerializationUtil.write(buffer, buff)
	SerializationUtil.write(buffer, stack_count)
	SerializationUtil.write(buffer, host_item_type)
	SerializationUtil.write(buffer, host_item_id)
	SerializationUtil.write(buffer, render_values)
## 反序列化公共字段与 render_values
## @override
static func deserialize_from_buffer(buffer: StreamPeerBuffer, pack_override: TransPack = BuffPack.new()) -> BuffPack:
	var pack: BuffPack = pack_override as BuffPack
	if not pack:
		pack = BuffPack.new()
	pack.buff = SerializationUtil.read(buffer, TYPE_STRING_NAME)
	pack.stack_count = SerializationUtil.read(buffer, TYPE_INT)
	pack.host_item_type = SerializationUtil.read(buffer, TYPE_STRING_NAME)
	pack.host_item_id = SerializationUtil.read(buffer, TYPE_INT)
	pack.render_values = SerializationUtil.read(buffer, TYPE_DICTIONARY)
	return pack
## 包类名标识
## @override @pure
static func get_class_name_static() -> StringName:
	return &"BuffPack"
