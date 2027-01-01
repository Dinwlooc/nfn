## 房间牌库服务：服务端牌库目录的初始化/重扫与卡牌文本补发缓存，从房间会话层拆出的逻辑件。
extends RefCounted

#==preloads==
## 牌库存储脚本（房主席唯一实例）
const DeckStoreScript: Script = preload("res://core/Class/Shared/Deck/DeckStore.gd")
## 牌库文本临时补发协议数据脚本
const DeckTextDataScript: Script = preload("res://core/Class/Shared/RoomRules/DeckTextData.gd")
## 房间规则纯函数脚本
const RoomRulesScript: Script = preload("res://core/Class/Shared/RoomRules/RoomRules.gd")
## 房间协议序列化路由脚本
const RoomProtocolSerializerScript: Script = preload("res://core/Class/Transport/Serializer/RoomProtocolSerializer.gd")

#==constants==
## 单次文本补发请求允许的最大卡键数
const MAX_DECK_TEXT_REQUEST_KEYS: int = 128

#==private members==
## 宿主房间会话层（读取房间态、模式与会话信号）
var _session: Variant = null
## 服务端牌库存储（房主席唯一实例）
var _deck_store: Variant = null
## 牌库目录刷新重入保护
var _refreshing_deck_catalog: bool = false
## 会话内卡牌名缓存（按卡键合并，仅内存，不落盘）
var _deck_text_names: Dictionary[StringName, String] = {}
## 会话内卡牌描述缓存（按卡键合并，仅内存，不落盘）
var _deck_text_descriptions: Dictionary[StringName, String] = {}

#==lifecycle==
## 构造：绑定宿主房间会话层
func _init(session: Variant) -> void:
	_session = session

## 复位牌库存储、刷新标记与文本缓存（会话重新开始或退出时调用）
## @side_effect
func reset() -> void:
	_deck_store = null
	_refreshing_deck_catalog = false
	clear_deck_text_cache()

#==catalog==
## 房主建房前预检服务端卡牌模板资源是否齐备
## @pure
func precheck_server_cards() -> StringName:
	if get_registered_card_keys().is_empty():
		return &"server_cards_missing"
	return &""

## 取服务端已登记卡牌模板键（优先测试接缝，否则读 GlobalConfig 资源包 [cards]）
## @pure
func get_registered_card_keys() -> PackedStringArray:
	if _session.deck_card_keys_provider.is_valid():
		return _session.deck_card_keys_provider.call() as PackedStringArray
	return GlobalConfig.get_existing_resource_keys(&"cards")

## 初始化房间牌库目录（建房时调用，不做载入中广播）
## @side_effect
func initialize_deck_catalog() -> void:
	if _session._mode != LaunchContext.Mode.CREATE:
		return
	var room_state: Variant = _session.room_state
	if room_state == null:
		return
	if _deck_store == null:
		_deck_store = DeckStoreScript.new()
		_deck_store.load_all()
	room_state.deck_catalog_entries = _deck_store.build_catalog_entries(get_registered_card_keys())
	room_state.deck_catalog_revision = int(room_state.deck_catalog_revision) + 1
	room_state.deck_catalog_loading = false

## 重新扫盘刷新牌库目录；先广播载入中，完成后复位并广播
## @side_effect
func reload_deck_catalog(announce_loading: bool, reload_global_config: bool = false) -> void:
	if _refreshing_deck_catalog:
		return
	if _session._mode != LaunchContext.Mode.CREATE:
		return
	var room_state: Variant = _session.room_state
	if room_state == null:
		return
	_refreshing_deck_catalog = true
	if announce_loading:
		room_state.deck_catalog_loading = true
		_session._broadcast_state()
	if reload_global_config:
		GlobalConfig.reload_resource_packs()
		GlobalConfig.reload_config_tables()
	if _deck_store == null:
		_deck_store = DeckStoreScript.new()
		_deck_store.load_all()
	room_state.deck_catalog_entries = _deck_store.build_catalog_entries(get_registered_card_keys())
	room_state.deck_catalog_revision = int(room_state.deck_catalog_revision) + 1
	if not _session.is_match_active():
		RoomRulesScript.clear_non_host_ready(room_state)
	room_state.deck_catalog_loading = false
	_refreshing_deck_catalog = false
	if announce_loading:
		_session._broadcast_state()

## 资源热重载信号回调：对局进行中不改动在局状态，否则刷新目录
## @side_effect
func on_global_resources_reloaded() -> void:
	if _session._mode != LaunchContext.Mode.CREATE:
		return
	if _session.room_state == null:
		return
	if _refreshing_deck_catalog:
		return
	if _session.is_match_active():
		return
	reload_deck_catalog(true, false)

## 处理手动重新扫盘请求（仅房主、非对局中）
## @side_effect
func process_rescan_deck_catalog(sender_user_id: int) -> StringName:
	var room_state: Variant = _session.room_state
	if room_state == null:
		return &"room_not_ready"
	if sender_user_id != int(room_state.host_user_id):
		return &"not_host"
	if _session.is_match_active():
		return &"match_active"
	reload_deck_catalog(true, true)
	return &""

## 开局前复核服务端系统资源；[player_data] 角色能力校验入口预留给 M5-1
## @pure
func self_check_server_resources_for_start() -> StringName:
	if get_registered_card_keys().is_empty():
		return &"server_cards_missing"
	for entry: DeckCatalogEntryData in _session.room_state.deck_catalog_entries:
		if entry != null and bool(entry.valid):
			return &""
	return &"deck_catalog_unavailable"

#==deck text==
## 处理牌库文本临时补发请求（仅房间成员可发，仅取权威目录存在的卡键）
## @side_effect
func process_request_deck_text(sender_user_id: int, request: Variant) -> StringName:
	var room_state: Variant = _session.room_state
	if room_state == null:
		return &"room_not_ready"
	if not RoomRulesScript.has_member(room_state, sender_user_id):
		return &"not_member"
	var payload: Variant = build_deck_text_payload(request.card_keys)
	send_deck_text(sender_user_id, payload)
	return &""

## 按请求卡键构造纯文本补发包：去重、限上限、仅目录内卡键；缺译文时卡名回落键名、描述回落空串
## @pure
func build_deck_text_payload(requested_keys: PackedStringArray) -> Variant:
	var payload: Variant = DeckTextDataScript.new()
	var seen: Dictionary[StringName, bool] = {}
	var catalog_keys: Dictionary[StringName, bool] = {}
	for entry: DeckCatalogEntryData in _session.room_state.deck_catalog_entries:
		if entry == null:
			continue
		for raw_key: String in entry.card_keys:
			catalog_keys[StringName(raw_key)] = true
	for raw_key: String in requested_keys:
		if payload.card_keys.size() >= MAX_DECK_TEXT_REQUEST_KEYS:
			break
		var key_name: StringName = StringName(raw_key)
		if seen.has(key_name):
			continue
		if not catalog_keys.has(key_name):
			continue
		seen[key_name] = true
		var card_key_text: String = String(key_name)
		var name_text: String = String(GlobalConfig.get_translation(key_name))
		if name_text.is_empty() or name_text == card_key_text:
			name_text = card_key_text
		var description_key_text: String = card_key_text + "_DES"
		var description_text: String = String(GlobalConfig.get_translation(StringName(description_key_text)))
		if description_text == description_key_text:
			description_text = ""
		payload.card_keys.append(card_key_text)
		payload.names.append(name_text)
		payload.descriptions.append(description_text)
	return payload

## 向目标用户发送牌库文本补发包（本机直通、远端单播）
## @side_effect
func send_deck_text(target_user_id: int, payload: Variant) -> void:
	if target_user_id == int(_session.self_user_id):
		deliver_deck_text(payload)
		return
	var peer_id: int = GlobalTransport.security_manager.get_peer_id_by_user(target_user_id)
	if peer_id <= 0:
		return
	var data: PackedByteArray = RoomProtocolSerializerScript.serialize(payload)
	GlobalTransport.rpc_id(peer_id, &"receive_deck_text", data)

## 交付牌库文本补发包：按卡键合并缓存（仅内存）并发出信号
## @side_effect
func deliver_deck_text(deck_text: Variant) -> void:
	_session.last_deck_text = deck_text
	var item_count: int = mini(int(deck_text.card_keys.size()), mini(int(deck_text.names.size()), int(deck_text.descriptions.size())))
	for index: int in range(item_count):
		var key_name: StringName = StringName(String(deck_text.card_keys[index]))
		_deck_text_names[key_name] = String(deck_text.names[index])
		_deck_text_descriptions[key_name] = String(deck_text.descriptions[index])
	_session.deck_text_received.emit(deck_text)

## 清空会话内牌库文本缓存
## @side_effect
func clear_deck_text_cache() -> void:
	_deck_text_names.clear()
	_deck_text_descriptions.clear()
	if _session != null:
		_session.last_deck_text = null

## 取本会话缓存的卡牌名（无缓存返回空串）
## @pure
func get_deck_text_name(card_key: StringName) -> String:
	return _deck_text_names.get(card_key, "")

## 取本会话缓存的卡牌描述（无缓存返回空串）
## @pure
func get_deck_text_description(card_key: StringName) -> String:
	return _deck_text_descriptions.get(card_key, "")
