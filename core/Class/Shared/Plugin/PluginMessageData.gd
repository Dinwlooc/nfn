## 交流插件消息数据：聊天与砸蛋统一的轻量载荷，经 PackedByteArray 编解码，不经过 TransPack 路由。
extends RefCounted
class_name PluginMessageData

## 协议版本
const PROTOCOL_VERSION: int = 1
## 消息类型：聊天
const KIND_CHAT: int = 0
## 消息类型：抛射砸蛋
const KIND_EGG: int = 1
## 文本最大字符数
const MAX_TEXT_LENGTH: int = 200
## 文本最大 UTF-8 字节数（按每字符 4 字节折算上限）
const MAX_TEXT_BYTES: int = MAX_TEXT_LENGTH * 4
## 编码后最大字节数
const MAX_ENCODED_BYTES: int = 1024
## 单次砸蛋批次上限
const MAX_EGG_BATCH_COUNT: int = 10

#==properties==
## 消息类型（KIND_CHAT / KIND_EGG）
var kind: int = KIND_CHAT
## 发送者用户 id（服务端转发前以反查身份覆盖）
var sender_user_id: int = 0
## 目标用户 id（仅砸蛋使用）
var target_user_id: int = 0
## 目标玩家 id（仅砸蛋使用；0 表示目标为人类用户 user_id）
var target_player_id: int = 0
## 文本内容（仅聊天使用）
var text: String = ""
## 道具 id（仅砸蛋使用）
var item_id: int = 0
## 砸蛋批次枚数（1..MAX_EGG_BATCH_COUNT；仅砸蛋使用）
var count: int = 1

#==factories==
## 构造聊天消息
## @factory @pure
static func build_chat(text_value: String, sender_user_id_value: int = 0) -> PluginMessageData:
	var message: PluginMessageData = PluginMessageData.new()
	message.kind = KIND_CHAT
	message.sender_user_id = sender_user_id_value
	message.text = text_value
	return message
## 构造砸蛋消息（target_user_id 与 target_player_id 二选一：人类用户目标用 user_id，对局玩家目标用 player_id）
## @factory @pure
static func build_egg(target_user_id_value: int, item_id_value: int = 0, sender_user_id_value: int = 0, count_value: int = 1, target_player_id_value: int = 0) -> PluginMessageData:
	var message: PluginMessageData = PluginMessageData.new()
	message.kind = KIND_EGG
	message.sender_user_id = sender_user_id_value
	message.target_user_id = target_user_id_value
	message.item_id = item_id_value
	message.count = maxi(1, mini(count_value, MAX_EGG_BATCH_COUNT))
	message.target_player_id = target_player_id_value
	return message

#==public methods==
## 校验消息字段是否合法
## @pure
func is_valid() -> bool:
	if kind != KIND_CHAT and kind != KIND_EGG:
		return false
	if text.length() > MAX_TEXT_LENGTH:
		return false
	if text.to_utf8_buffer().size() > MAX_TEXT_BYTES:
		return false
	if kind == KIND_CHAT and (target_user_id != 0 or target_player_id != 0 or count != 1):
		return false
	if kind == KIND_EGG:
		if item_id < 0 or count < 1 or count > MAX_EGG_BATCH_COUNT:
			return false
		var has_user_target: bool = target_user_id > 0
		var has_player_target: bool = target_player_id > 0
		if has_user_target == has_player_target:
			return false
	return true
## 编码为字节数组
## @pure
func encode() -> PackedByteArray:
	var buffer: StreamPeerBuffer = StreamPeerBuffer.new()
	buffer.put_u8(PROTOCOL_VERSION)
	buffer.put_u8(kind)
	buffer.put_32(sender_user_id)
	buffer.put_32(target_user_id)
	buffer.put_32(item_id)
	buffer.put_32(count)
	buffer.put_32(target_player_id)
	var text_bytes: PackedByteArray = text.to_utf8_buffer()
	buffer.put_32(text_bytes.size())
	buffer.put_data(text_bytes)
	return buffer.data_array
## 从字节数组解码；越界、版本不符或字段非法返回 null
## @nullable_pure
static func decode(data: PackedByteArray) -> Variant:
	if data.size() < 26 or data.size() > MAX_ENCODED_BYTES:
		return null
	var buffer: StreamPeerBuffer = StreamPeerBuffer.new()
	buffer.data_array = data
	var version_value: int = buffer.get_u8()
	if version_value != PROTOCOL_VERSION:
		return null
	var kind_value: int = buffer.get_u8()
	var sender_value: int = buffer.get_32()
	var target_value: int = buffer.get_32()
	var item_value: int = buffer.get_32()
	var count_value: int = buffer.get_32()
	var target_player_id_value: int = buffer.get_32()
	var text_byte_count: int = buffer.get_32()
	if text_byte_count < 0 or text_byte_count > MAX_TEXT_BYTES:
		return null
	if buffer.get_available_bytes() != text_byte_count:
		return null
	var text_result: Array = buffer.get_data(text_byte_count)
	if int(text_result[0]) != OK:
		return null
	var text_value: String = (text_result[1] as PackedByteArray).get_string_from_utf8()
	var message: PluginMessageData = PluginMessageData.new()
	message.kind = kind_value
	message.sender_user_id = sender_value
	message.target_user_id = target_value
	message.target_player_id = target_player_id_value
	message.item_id = item_value
	message.count = count_value
	message.text = text_value
	if not message.is_valid():
		return null
	return message
## 编码聊天历史列表
## @pure
static func encode_list(messages: Array) -> PackedByteArray:
	var buffer: StreamPeerBuffer = StreamPeerBuffer.new()
	buffer.put_u8(PROTOCOL_VERSION)
	buffer.put_32(messages.size())
	for raw_message: Variant in messages:
		var encoded: PackedByteArray = raw_message.encode()
		buffer.put_32(encoded.size())
		buffer.put_data(encoded)
	return buffer.data_array
## 解码聊天历史列表；越界或版本不符返回 null
## @nullable_pure
static func decode_list(data: PackedByteArray) -> Variant:
	if data.size() < 5 or data.size() > MAX_ENCODED_BYTES:
		return null
	var buffer: StreamPeerBuffer = StreamPeerBuffer.new()
	buffer.data_array = data
	var version_value: int = buffer.get_u8()
	if version_value != PROTOCOL_VERSION:
		return null
	var count: int = buffer.get_32()
	if count < 0 or count > 256:
		return null
	var messages: Array[PluginMessageData] = []
	for _index: int in range(count):
		if buffer.get_available_bytes() < 4:
			return null
		var message_size: int = buffer.get_32()
		if message_size <= 0 or message_size > MAX_ENCODED_BYTES:
			return null
		if buffer.get_available_bytes() < message_size:
			return null
		var payload_result: Array = buffer.get_data(message_size)
		if int(payload_result[0]) != OK:
			return null
		var decoded: Variant = decode(payload_result[1] as PackedByteArray)
		if decoded == null:
			return null
		messages.append(decoded as PluginMessageData)
	return messages
