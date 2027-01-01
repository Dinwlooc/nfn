## 牌库目录条目数据：内嵌于房间态广播的牌库元数据与资源可用性标记。纯数据类，无节点与系统/渲染层依赖。
extends RefCounted
class_name DeckCatalogEntryData

## 牌库标识
var deck_id: StringName = &""
## 牌库显示名
var display_name: String = ""
## 档位（S/M/L）
var tier: StringName = &""
## 牌数倍率
var multiplier: int = 1
## 是否官方只读牌库
var is_official: bool = false
## 卡牌键表（与 card_counts 等长）
var card_keys: PackedStringArray = PackedStringArray()
## 各卡基础张数表（与 card_keys 等长）
var card_counts: PackedInt32Array = PackedInt32Array()
## 服务端系统资源自检是否通过
var valid: bool = true
## 是否在选型列表锁定（自检不通过被驱逐的条目在末尾锁定显示）
var locked: bool = false
## 错误码（空串表示无错误）
var error_code: StringName = &""
## 错误文案（展示给使用者）
var error_text: String = ""

#==序列化与类型标识==
## 序列化：按固定次序写出全部字段，卡键与张数分别写出数量与逐项值
## @side_effect
func serialize_to_buffer(buffer: StreamPeerBuffer) -> void:
	SerializationUtil.write(buffer, deck_id)
	SerializationUtil.write(buffer, display_name)
	SerializationUtil.write(buffer, tier)
	SerializationUtil.write(buffer, multiplier)
	SerializationUtil.write(buffer, is_official)
	SerializationUtil.write(buffer, card_keys.size())
	for card_key: String in card_keys:
		SerializationUtil.write(buffer, card_key)
	SerializationUtil.write(buffer, card_counts.size())
	for count_value: int in card_counts:
		SerializationUtil.write(buffer, count_value)
	SerializationUtil.write(buffer, valid)
	SerializationUtil.write(buffer, locked)
	SerializationUtil.write(buffer, error_code)
	SerializationUtil.write(buffer, error_text)
## 反序列化：按固定次序读回全部字段；卡键与张数数量不一致时清空两表并标记为锁定错误
## @seam
static func deserialize_from_buffer(buffer: StreamPeerBuffer, entry_overriding: RefCounted = null) -> RefCounted:
	var entry: DeckCatalogEntryData = entry_overriding as DeckCatalogEntryData
	if entry == null:
		var entry_script: Script = load("res://core/Class/Shared/RoomRules/DeckCatalogEntryData.gd")
		entry = entry_script.new() as DeckCatalogEntryData
	entry.deck_id = SerializationUtil.read(buffer, TYPE_STRING_NAME)
	entry.display_name = SerializationUtil.read(buffer, TYPE_STRING)
	entry.tier = SerializationUtil.read(buffer, TYPE_STRING_NAME)
	entry.multiplier = SerializationUtil.read(buffer, TYPE_INT)
	entry.is_official = SerializationUtil.read(buffer, TYPE_BOOL)
	var key_count: int = SerializationUtil.read(buffer, TYPE_INT)
	var loaded_keys: PackedStringArray = PackedStringArray()
	for _i: int in range(key_count):
		loaded_keys.append(String(SerializationUtil.read(buffer, TYPE_STRING)))
	var count_count: int = SerializationUtil.read(buffer, TYPE_INT)
	var loaded_counts: PackedInt32Array = PackedInt32Array()
	for _i: int in range(count_count):
		loaded_counts.append(int(SerializationUtil.read(buffer, TYPE_INT)))
	entry.valid = SerializationUtil.read(buffer, TYPE_BOOL)
	entry.locked = SerializationUtil.read(buffer, TYPE_BOOL)
	entry.error_code = SerializationUtil.read(buffer, TYPE_STRING_NAME)
	entry.error_text = SerializationUtil.read(buffer, TYPE_STRING)
	if key_count != count_count:
		entry.card_keys = PackedStringArray()
		entry.card_counts = PackedInt32Array()
		entry.valid = false
		entry.locked = true
		entry.error_code = &"malformed_catalog_entry"
		entry.error_text = "牌库目录条目卡键与张数数量不一致"
		return entry
	entry.card_keys = loaded_keys
	entry.card_counts = loaded_counts
	return entry
