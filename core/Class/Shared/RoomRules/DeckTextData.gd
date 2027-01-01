## 牌库文本临时补发协议数据：按卡牌键携带卡名与描述纯文本，仅本局/会话内存使用。纯数据类，无节点与系统/渲染层依赖。
extends TransPack
class_name DeckTextData

## 请求的卡牌键表
var card_keys: PackedStringArray = PackedStringArray()
## 卡名表（与 card_keys 等长）
var names: PackedStringArray = PackedStringArray()
## 描述表（与 card_keys 等长）
var descriptions: PackedStringArray = PackedStringArray()

## 序列化：按固定次序写出三组字符串表
## @override @side_effect
func serialize_to_buffer(buffer: StreamPeerBuffer) -> void:
	SerializationUtil.write(buffer, card_keys.size())
	for card_key: String in card_keys:
		SerializationUtil.write(buffer, card_key)
	SerializationUtil.write(buffer, names.size())
	for name_text: String in names:
		SerializationUtil.write(buffer, name_text)
	SerializationUtil.write(buffer, descriptions.size())
	for description_text: String in descriptions:
		SerializationUtil.write(buffer, description_text)
## 反序列化：按固定次序读回三组字符串表；未传入实例时按脚本路径构造
## @seam_override
static func deserialize_from_buffer(buffer: StreamPeerBuffer, pack_overriding: TransPack = null) -> TransPack:
	var deck_text: Variant = pack_overriding
	if deck_text == null:
		var deck_text_script: Script = load("res://core/Class/Shared/RoomRules/DeckTextData.gd")
		deck_text = deck_text_script.new()
	deck_text.card_keys = _read_string_array(buffer)
	deck_text.names = _read_string_array(buffer)
	deck_text.descriptions = _read_string_array(buffer)
	return deck_text as TransPack
## 读取长度前缀字符串表
## @pure
static func _read_string_array(buffer: StreamPeerBuffer) -> PackedStringArray:
	var count: int = SerializationUtil.read(buffer, TYPE_INT)
	var values: PackedStringArray = PackedStringArray()
	for _i: int in range(count):
		values.append(String(SerializationUtil.read(buffer, TYPE_STRING)))
	return values
## 包类名标识
## @force_override @pure
static func get_class_name_static() -> StringName:
	return &"DeckTextData"
## 实例类名（显式重写，避免静态方法落回基类）
## @override @pure
func get_class_name() -> StringName:
	return &"DeckTextData"

