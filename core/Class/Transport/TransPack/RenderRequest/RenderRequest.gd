extends TransPack
class_name RenderRequest

## 公共区域玩家 id（非专有归属）
const PUBLIC_AREA_PLAYER_ID: int = 1
## 目标区域名
var target_area: StringName
## 目标区域的所属玩家 id
var target_area_player_id: int = PUBLIC_AREA_PLAYER_ID
## 对局标识（0 表示尚未开局）
var match_id: int = 0
## 客户端请求序号（同一发送者单调递增）
var client_seq: int = 0
## 控制纪元（随包携带的纪元字段）
var control_epoch: int = 0
## 服务端渲染包序号（服务端发送前盖章；客户端重放游标）
var render_seq: int = 0
## 自定义参数字典（所有子类通用）
var custom_params: Dictionary[StringName,Variant]
@warning_ignore("assert_always_true")
## 把本请求发送给指定对等体
## @side_effect
func send_to_player(peer_id: int) -> void:
	GlobalTransport.send_render_request(peer_id, self)
## 设置自定义参数字典（基类默认实现，不限制事件类型）
func set_custom_params(params: Dictionary[StringName,Variant]) -> void:
	custom_params = params

## 序列化：区域名、掩码与自定义参数
## @override @side_effect
func serialize_to_buffer(buffer: StreamPeerBuffer) -> void:
	SerializationUtil.write(buffer, target_area)
	var mask: int = 0
	if target_area_player_id != PUBLIC_AREA_PLAYER_ID:
		mask |= 1
	SerializationUtil.write(buffer, mask)
	if mask & 1:
		SerializationUtil.write(buffer, target_area_player_id)
	SerializationUtil.write(buffer, custom_params)

## 反序列化：区域名、掩码与自定义参数
## @override
static func deserialize_from_buffer(buffer: StreamPeerBuffer, pack: TransPack = RenderRequest.new()) -> RenderRequest:
	pack.target_area = SerializationUtil.read(buffer, TYPE_STRING_NAME)
	var mask: int = SerializationUtil.read(buffer, TYPE_INT)
	pack.target_area_player_id = PUBLIC_AREA_PLAYER_ID
	if mask & 1:
		pack.target_area_player_id = SerializationUtil.read(buffer, TYPE_INT)
	var dict:Dictionary[StringName,Variant] = SerializationUtil.read(buffer,TYPE_DICTIONARY)
	pack.custom_params = dict
	return pack


# ========== ItemSet ==========
## 一组物品的整包更新请求
class ItemSet extends RenderRequest:
	## 物品事件类型
	enum EventType {
		CUSTOM, DRAW, ACQUIRE, GENERATE, DISCARD, DEATH, HIDE, UPDATE, STRIKE, ATTACK, TRANSFER
	}
	## 事件类型
	var event_type: EventType
	## 事件来源玩家 id
	var event_source_player_id: int = PUBLIC_AREA_PLAYER_ID
	## 随请求下发的物品数据包
	var items: Array[ItemPack] = []
	## 来源区域名
	var source_area_name: StringName
	## 来源区域的所属玩家 id
	var source_area_player_id: int
	## 本次序列化的来源字段掩码
	var _mask: int = 0
	## 来源字段掩码位
	enum SourceMask {
		NONE = 0,
		AREA_NAME = 1 << 0,
		PLAYER_ID = 1 << 1,
	}

	## 构造：绑定目标区域、事件与物品列表
	func _init(
		target_area_name: StringName = &"",
		event_type_val: EventType = EventType.CUSTOM,
		items_array: Array[ItemPack] = [],
		area_player_id: int = PUBLIC_AREA_PLAYER_ID,
		override_source_area_name: StringName = target_area_name,
		override_source_area_player_id: int = area_player_id,
	) -> void:
		target_area = target_area_name
		event_type = event_type_val
		event_source_player_id = source_area_player_id
		items = items_array
		target_area_player_id = area_player_id
		source_area_name = override_source_area_name
		source_area_player_id = override_source_area_player_id

	## 序列化：先写基类字段，再写事件、物品与来源掩码
	## @override @side_effect
	func serialize_to_buffer(buffer: StreamPeerBuffer) -> void:
		super.serialize_to_buffer(buffer)
		SerializationUtil.write(buffer, event_type)
		SerializationUtil.write(buffer, event_source_player_id)
		ItemSerializer.serialize_array(items, buffer)
		_mask = SourceMask.NONE
		if source_area_name != target_area:
			_mask |= SourceMask.AREA_NAME
		if source_area_player_id != target_area_player_id:
			_mask |= SourceMask.PLAYER_ID
		SerializationUtil.write(buffer, _mask)
		if _mask & SourceMask.AREA_NAME:
			SerializationUtil.write(buffer, source_area_name)
		if _mask & SourceMask.PLAYER_ID:
			SerializationUtil.write(buffer, source_area_player_id)

	## 反序列化：读回事件、物品与来源掩码
	## @override
	static func deserialize_from_buffer(buffer: StreamPeerBuffer, pack: TransPack = ItemSet.new()) -> RenderRequest:
		super.deserialize_from_buffer(buffer, pack)
		var item_set = pack as ItemSet
		if item_set:
			item_set.event_type = SerializationUtil.read(buffer, TYPE_INT)
			item_set.event_source_player_id = SerializationUtil.read(buffer, TYPE_INT)
			item_set.items = ItemSerializer.deserialize_array(buffer)
			var mask: int = SerializationUtil.read(buffer, TYPE_INT)
			item_set.source_area_name = item_set.target_area
			if mask & SourceMask.AREA_NAME:
				item_set.source_area_name = SerializationUtil.read(buffer, TYPE_STRING_NAME)
			item_set.source_area_player_id = item_set.target_area_player_id
			if mask & SourceMask.PLAYER_ID:
				item_set.source_area_player_id = SerializationUtil.read(buffer, TYPE_INT)
		return pack

	## 包类名标识
	## @override
	static func get_class_name_static() -> StringName:
		return &"ItemSet"


# ========== ItemCountSet ==========
## 物品数量更新请求（不携带物品数据包）
class ItemCountSet extends RenderRequest:
	## 区域当前物品总数
	var total_count: int = 0
	## 物品事件类型
	var event_type: ItemSet.EventType = ItemSet.EventType.CUSTOM
	## 事件来源玩家 id
	var event_source_player_id: int = PUBLIC_AREA_PLAYER_ID
	## 来源区域名
	var source_area_name: StringName
	## 来源区域的所属玩家 id
	var source_area_player_id: int
	## 本次序列化的来源字段掩码
	var _mask: int = 0
	## 来源字段掩码位
	enum SourceMask {
		NONE = 0,
		AREA_NAME = 1 << 0,
		PLAYER_ID = 1 << 1,
	}

	## 构造：绑定目标区域、数量与事件
	func _init(
		target_area_name: StringName = &"",
		count: int = 0,
		event_type_val: ItemSet.EventType = ItemSet.EventType.CUSTOM,
		area_player_id: int = PUBLIC_AREA_PLAYER_ID,
		override_source_area_name: StringName = target_area_name,
		override_source_area_player_id: int = area_player_id,
	) -> void:
		target_area = target_area_name
		total_count = count
		event_type = event_type_val
		event_source_player_id = source_area_player_id
		target_area_player_id = area_player_id
		source_area_name = override_source_area_name
		source_area_player_id = override_source_area_player_id

	## 序列化：先写基类字段，再写数量、事件与来源掩码
	## @override @side_effect
	func serialize_to_buffer(buffer: StreamPeerBuffer) -> void:
		super.serialize_to_buffer(buffer)
		SerializationUtil.write(buffer, total_count)
		SerializationUtil.write(buffer, event_type)
		SerializationUtil.write(buffer, event_source_player_id)
		# 删除了原来的 JSON.stringify(custom_params)，基类已处理
		_mask = SourceMask.NONE
		if source_area_name != target_area:
			_mask |= SourceMask.AREA_NAME
		if source_area_player_id != target_area_player_id:
			_mask |= SourceMask.PLAYER_ID
		SerializationUtil.write(buffer, _mask)
		if _mask & SourceMask.AREA_NAME:
			SerializationUtil.write(buffer, source_area_name)
		if _mask & SourceMask.PLAYER_ID:
			SerializationUtil.write(buffer, source_area_player_id)

	## 反序列化：读回数量、事件与来源掩码
	## @override
	static func deserialize_from_buffer(buffer: StreamPeerBuffer, pack: TransPack = ItemCountSet.new()) -> RenderRequest:
		super.deserialize_from_buffer(buffer, pack)
		var count_set = pack as ItemCountSet
		if count_set:
			count_set.total_count = SerializationUtil.read(buffer, TYPE_INT)
			count_set.event_type = SerializationUtil.read(buffer, TYPE_INT)
			count_set.event_source_player_id = SerializationUtil.read(buffer, TYPE_INT)
			var mask: int = SerializationUtil.read(buffer, TYPE_INT)
			count_set.source_area_name = count_set.target_area
			if mask & SourceMask.AREA_NAME:
				count_set.source_area_name = SerializationUtil.read(buffer, TYPE_STRING_NAME)
			count_set.source_area_player_id = count_set.target_area_player_id
			if mask & SourceMask.PLAYER_ID:
				count_set.source_area_player_id = SerializationUtil.read(buffer, TYPE_INT)
		return pack

	## 包类名标识
	## @override
	static func get_class_name_static() -> StringName:
		return &"ItemCountSet"
# ========== SettleSet ==========
## 守区结算摘要请求：结算计数与本次结算牌 / 对抗牌 id（未来可能扩展）
class SettleSet extends RenderRequest:
	## 守区当前结算次数
	var settle_count: int = 0
	## 本次结算牌 id（无则 -1）
	var settle_card_id: int = -1
	## 本次对抗牌 id（无则 -1）
	var oppose_card_id: int = -1

	## 构造：绑定守区归属玩家与结算摘要
	func _init(
		count: int = 0,
		settle_id: int = -1,
		oppose_id: int = -1,
		area_player_id: int = PUBLIC_AREA_PLAYER_ID,
	) -> void:
		target_area = GlobalConstants.DefaultArea.DEFENCE
		target_area_player_id = area_player_id
		settle_count = count
		settle_card_id = settle_id
		oppose_card_id = oppose_id

	## 序列化：先写基类字段，再写结算摘要
	## @override @side_effect
	func serialize_to_buffer(buffer: StreamPeerBuffer) -> void:
		super.serialize_to_buffer(buffer)
		SerializationUtil.write(buffer, settle_count)
		SerializationUtil.write(buffer, settle_card_id)
		SerializationUtil.write(buffer, oppose_card_id)

	## 反序列化：读回结算摘要
	## @override
	static func deserialize_from_buffer(buffer: StreamPeerBuffer, pack: TransPack = SettleSet.new()) -> RenderRequest:
		super.deserialize_from_buffer(buffer, pack)
		var settle_set = pack as SettleSet
		if settle_set:
			settle_set.settle_count = SerializationUtil.read(buffer, TYPE_INT)
			settle_set.settle_card_id = SerializationUtil.read(buffer, TYPE_INT)
			settle_set.oppose_card_id = SerializationUtil.read(buffer, TYPE_INT)
		return pack
	## 包类名标识
	## @override
	static func get_class_name_static() -> StringName:
		return &"SettleSet"
# ========== StageSet ==========
## 阶段集合请求：对指定嵌套位点上的一个阶段发送增量数据包
class StageSet extends RenderRequest:
	## 阶段嵌套位点：0 表示主阶段栈位；n>=1 表示临时阶段栈索引 n-1
	var stage_site: int = 0
	## 该位点的阶段增量包
	var pack: StagePack = StagePack.new()

	## 构造：绑定嵌套位点与阶段包
	func _init(site: int = 0, stage_pack: StagePack = StagePack.new()) -> void:
		target_area = GlobalConstants.DefaultArea.CENTER
		target_area_player_id = PUBLIC_AREA_PLAYER_ID
		stage_site = site
		pack = stage_pack

	## 序列化：先写基类字段，再写位点与阶段包
	## @override @side_effect
	func serialize_to_buffer(buffer: StreamPeerBuffer) -> void:
		super.serialize_to_buffer(buffer)
		SerializationUtil.write(buffer, stage_site)
		pack.serialize_to_buffer(buffer)

	## 反序列化：读回位点与阶段包
	## @override
	static func deserialize_from_buffer(buffer: StreamPeerBuffer, pack_overriding: TransPack = StageSet.new()) -> RenderRequest:
		super.deserialize_from_buffer(buffer, pack_overriding)
		var stage_set := pack_overriding as StageSet
		stage_set.stage_site = SerializationUtil.read(buffer, TYPE_INT)
		stage_set.pack = StagePack.deserialize_from_buffer(buffer)
		return stage_set

	## 包类名标识
	## @override
	static func get_class_name_static() -> StringName:
		return &"StageSet"

	## 判断位点是否为主阶段栈位
	## @pure
	static func is_main_site(site: int) -> bool:
		return site == 0

	## 由临时阶段栈索引换算嵌套位点
	## @pure
	static func site_from_temp_index(index: int) -> int:
		return index + 1

	## 由嵌套位点换算临时阶段栈索引（主阶段位点返回 -1）
	## @pure
	static func temp_index_from_site(site: int) -> int:
		return site - 1

# ========== BuffUpdate ==========
## Buff 从属更新请求：携带某宿主物品当前 Buff 展示数据的变化
class BuffUpdate extends RenderRequest:
	## Buff 更新事件类型
	enum EventType {
		ADD, UPDATE, REMOVE, CLEAR
	}
	## 事件类型
	var event_type: EventType = EventType.UPDATE
	## 随请求下发的 Buff 数据包
	var buff_packs: Array[BuffPack] = []

	## 构造：绑定目标区域、事件与数据包
	func _init(
		target_area_name: StringName = &"",
		event_type_val: EventType = EventType.UPDATE,
		packs: Array[BuffPack] = [],
		area_player_id: int = PUBLIC_AREA_PLAYER_ID,
	) -> void:
		target_area = target_area_name
		event_type = event_type_val
		buff_packs = packs
		target_area_player_id = area_player_id

	## 序列化：先写基类字段，再写事件类型与 Buff 数据包数组
	## @override @side_effect
	func serialize_to_buffer(buffer: StreamPeerBuffer) -> void:
		super.serialize_to_buffer(buffer)
		SerializationUtil.write(buffer, event_type)
		SerializationUtil.write(buffer, buff_packs.size())
		for pack: BuffPack in buff_packs:
			pack.serialize_to_buffer(buffer)

	## 反序列化：读回事件类型与 Buff 数据包数组
	## @override
	static func deserialize_from_buffer(buffer: StreamPeerBuffer, pack_overriding: TransPack = BuffUpdate.new()) -> RenderRequest:
		super.deserialize_from_buffer(buffer, pack_overriding)
		var buff_update := pack_overriding as BuffUpdate
		if buff_update:
			buff_update.event_type = SerializationUtil.read(buffer, TYPE_INT)
			var count: int = SerializationUtil.read(buffer, TYPE_INT)
			var packs: Array[BuffPack] = []
			for i: int in range(count):
				packs.append(BuffPack.deserialize_from_buffer(buffer))
			buff_update.buff_packs = packs
		return pack_overriding

	## 包类名标识
	## @override
	static func get_class_name_static() -> StringName:
		return &"BuffUpdate"
# ========== SnapshotApply ==========
## 全量快照应用请求：携带 M2a-2 快照线协议字节，客户端走静默重建通道
class SnapshotApply extends RenderRequest:
	## 快照线协议负载（SnapshotSerializer 编码）
	var payload: PackedByteArray = PackedByteArray()
	## 构造：绑定快照负载
	func _init(payload_bytes: PackedByteArray = PackedByteArray()) -> void:
		payload = payload_bytes
		custom_params = {}
	## 序列化：先写基类字段，再写快照负载
	## @override @side_effect
	func serialize_to_buffer(buffer: StreamPeerBuffer) -> void:
		super.serialize_to_buffer(buffer)
		SerializationUtil.write(buffer, payload)
	## 反序列化：读回快照负载
	## @override
	static func deserialize_from_buffer(buffer: StreamPeerBuffer, pack_overriding: TransPack = SnapshotApply.new()) -> RenderRequest:
		super.deserialize_from_buffer(buffer, pack_overriding)
		var snapshot_apply := pack_overriding as SnapshotApply
		if snapshot_apply:
			snapshot_apply.payload = SerializationUtil.read(buffer, TYPE_PACKED_BYTE_ARRAY)
		return pack_overriding
	## 包类名标识
	## @override
	static func get_class_name_static() -> StringName:
		return &"SnapshotApply"
# ========== ItemRemoveSet ==========
## 公开区移入私有区的手牌交接请求：仅携带被移交物品的类型与 id，用于非属主观察者将公开源区卡牌交接至属主手牌表现区并由手牌挂件播放移动后回收（不携带私有区域数据）
class ItemRemoveSet extends RenderRequest:
	## 被移除物品的数据包列表（消费方只读取类名与 id）
	var items: Array[ItemPack] = []
	## 构造：绑定被移除的公开源区域、区域属主与物品列表
	func _init(target_area_name: StringName = &"", items_array: Array[ItemPack] = [], area_player_id: int = PUBLIC_AREA_PLAYER_ID) -> void:
		target_area = target_area_name
		target_area_player_id = area_player_id
		items = items_array
		custom_params = {}
	## 序列化：先写基类字段，再逐个写出物品包字节
	## @override @side_effect
	func serialize_to_buffer(buffer: StreamPeerBuffer) -> void:
		super.serialize_to_buffer(buffer)
		SerializationUtil.write(buffer, items.size())
		for item_pack: ItemPack in items:
			SerializationUtil.write(buffer, ItemSerializer.serialize(item_pack, StreamPeerBuffer.new()))
	## 反序列化：读回物品包列表
	## @override
	static func deserialize_from_buffer(buffer: StreamPeerBuffer, pack_overriding: TransPack = ItemRemoveSet.new()) -> RenderRequest:
		super.deserialize_from_buffer(buffer, pack_overriding)
		var remove_set := pack_overriding as ItemRemoveSet
		if remove_set:
			var item_count: int = SerializationUtil.read(buffer, TYPE_INT)
			var loaded_items: Array[ItemPack] = []
			for _i: int in range(item_count):
				var item_bytes: PackedByteArray = SerializationUtil.read(buffer, TYPE_PACKED_BYTE_ARRAY)
				var item_buffer: StreamPeerBuffer = StreamPeerBuffer.new()
				item_buffer.data_array = item_bytes
				var item_pack: ItemPack = ItemSerializer.deserialize(item_buffer) as ItemPack
				if item_pack != null:
					loaded_items.append(item_pack)
			remove_set.items = loaded_items
		return pack_overriding
	## 包类名标识
	## @override
	static func get_class_name_static() -> StringName:
		return &"ItemRemoveSet"
# ========== CardInteraction ==========
## 卡牌交互事件包：描述主-次两张牌之间发生的事件，固定字段只有主次牌 id、事件名与事件状态码，其余信息由 custom_params 携带
class CardInteraction extends RenderRequest:
	## 主牌 id
	var primary_card_id: int = -1
	## 次牌 id
	var secondary_card_id: int = -1
	## 交互事件名（由事件声明者定义）
	var event_name: StringName = &""
	## 事件状态码（含义由该事件名的声明者定义）
	var event_status_code: int = 0
	## 构造：绑定主次牌 id、交互事件、状态码与自定义参数
	func _init(
		primary_card_id_val: int = -1,
		secondary_card_id_val: int = -1,
		event_name_val: StringName = &"",
		event_status_code_val: int = 0,
		params: Dictionary[StringName, Variant] = {},
		target_area_name: StringName = &"",
		area_player_id: int = PUBLIC_AREA_PLAYER_ID,
	) -> void:
		primary_card_id = primary_card_id_val
		secondary_card_id = secondary_card_id_val
		event_name = event_name_val
		event_status_code = event_status_code_val
		custom_params = params
		target_area = target_area_name
		target_area_player_id = area_player_id
	## 序列化：先写基类字段，再写主次牌 id、事件名与事件状态码
	## @override @side_effect
	func serialize_to_buffer(buffer: StreamPeerBuffer) -> void:
		super.serialize_to_buffer(buffer)
		SerializationUtil.write(buffer, primary_card_id)
		SerializationUtil.write(buffer, secondary_card_id)
		SerializationUtil.write(buffer, event_name)
		SerializationUtil.write(buffer, event_status_code)
	## 反序列化：读回主次牌 id、事件名与事件状态码
	## @override
	static func deserialize_from_buffer(buffer: StreamPeerBuffer, pack_overriding: TransPack = CardInteraction.new()) -> RenderRequest:
		super.deserialize_from_buffer(buffer, pack_overriding)
		var interaction := pack_overriding as CardInteraction
		if interaction:
			interaction.primary_card_id = SerializationUtil.read(buffer, TYPE_INT)
			interaction.secondary_card_id = SerializationUtil.read(buffer, TYPE_INT)
			interaction.event_name = SerializationUtil.read(buffer, TYPE_STRING_NAME)
			interaction.event_status_code = SerializationUtil.read(buffer, TYPE_INT)
		return pack_overriding
	## 包类名标识
	## @override
	static func get_class_name_static() -> StringName:
		return &"CardInteraction"
