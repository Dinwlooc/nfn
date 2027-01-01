## 牌库存储：官方 decks.cfg 只读加载、自定义 decks.cfg 持久化与编辑校验。纯数据层，无节点与系统/渲染层依赖。
extends RefCounted
class_name DeckStore

const DeckDataScript: Script = preload("res://core/Class/Shared/Rules/DeckData.gd")
const DeckCatalogEntryDataScript: Script = preload("res://core/Class/Shared/RoomRules/DeckCatalogEntryData.gd")
## 官方牌库配置路径（只读）
const OFFICIAL_PATH: String = "res://config/system/decks.cfg"
## 自定义牌库持久化路径
const CUSTOM_PATH: String = "user://config/system/decks.cfg"
## 牌库段名前缀
const DECK_SECTION_PREFIX: String = "deck:"
## 官方基本牌库保留标识前缀
const OFFICIAL_ID_PREFIX: String = "basic_"
## 自定义牌库写入允许的用户协议前缀
const USER_SCHEME_PREFIX: String = "user://"

## 官方牌库文件路径
var _official_path: String = OFFICIAL_PATH
## 自定义牌库文件路径
var _custom_path: String = CUSTOM_PATH
## 官方牌库：牌库标识 → 牌库数据
var _official_decks: Dictionary[StringName, DeckDataScript] = {}
## 自定义牌库：牌库标识 → 牌库数据
var _custom_decks: Dictionary[StringName, DeckDataScript] = {}

func _init(official_path_value: String = OFFICIAL_PATH, custom_path_value: String = CUSTOM_PATH) -> void:
	_official_path = official_path_value
	_custom_path = custom_path_value
## 重新加载官方与自定义牌库文件；官方优先，自定义跳过保留标识、官方同名与非法段
## @side_effect
func load_all() -> void:
	_official_decks = _read_decks(_official_path, true)
	var loaded_custom: Dictionary[StringName, DeckDataScript] = _read_decks(_custom_path, false)
	var accepted_custom: Dictionary[StringName, DeckDataScript] = {}
	for deck_key: StringName in loaded_custom:
		if _is_reserved_id(deck_key):
			continue
		accepted_custom[deck_key] = loaded_custom[deck_key]
	_custom_decks = accepted_custom
## 取牌库副本；不存在时返回 null
## @nullable_pure
func get_deck(deck_id: StringName) -> DeckData:
	if _official_decks.has(deck_id):
		return _build_copy(_official_decks[deck_id])
	if _custom_decks.has(deck_id):
		return _build_copy(_custom_decks[deck_id])
	return null
## 列出全部牌库副本，按牌库标识升序
## @pure
func list_decks() -> Array[DeckDataScript]:
	var deck_ids: Array[String] = []
	for deck_key: StringName in _official_decks:
		deck_ids.append(String(deck_key))
	for deck_key: StringName in _custom_decks:
		deck_ids.append(String(deck_key))
	deck_ids.sort()
	var result: Array[DeckDataScript] = []
	for deck_id_text: String in deck_ids:
		var deck_key: StringName = StringName(deck_id_text)
		if _official_decks.has(deck_key):
			result.append(_build_copy(_official_decks[deck_key]))
			continue
		result.append(_build_copy(_custom_decks[deck_key]))
	return result
## 判断是否为已加载的官方牌库
## @pure
func is_official(deck_id: StringName) -> bool:
	return _official_decks.has(deck_id)
## 生成牌库目录条目：校验卡键均在服务端 [cards] 已登记；合规库按标识升序在前，不通过者驱逐到末尾锁定并附错误
## @pure
func build_catalog_entries(registered_card_keys: PackedStringArray) -> Array[DeckCatalogEntryData]:
	var registered: Dictionary[StringName, bool] = {}
	for key_text: String in registered_card_keys:
		registered[StringName(key_text)] = true
	var valid_entries: Array[DeckCatalogEntryData] = []
	var blocked_entries: Array[DeckCatalogEntryData] = []
	for deck: DeckData in list_decks():
		var entry: DeckCatalogEntryData = _build_catalog_entry(deck, registered)
		if entry.valid:
			valid_entries.append(entry)
			continue
		blocked_entries.append(entry)
	valid_entries.sort_custom(_sort_catalog_entries_by_id)
	blocked_entries.sort_custom(_sort_catalog_entries_by_id)
	var result: Array[DeckCatalogEntryData] = []
	result.append_array(valid_entries)
	result.append_array(blocked_entries)
	return result
## 保存或更新自定义牌库；非法牌库与保留标识拒绝且不写盘
## @side_effect
func save_custom_deck(deck_id: StringName, display_name_value: String, multiplier_value: int, card_counts_value: Dictionary[StringName, int]) -> bool:
	if not _is_valid_deck_id(String(deck_id)):
		return false
	if _is_reserved_id(deck_id):
		return false
	var deck: DeckData = DeckDataScript.new()
	deck.deck_id = deck_id
	deck.display_name = display_name_value.strip_edges()
	deck.display_name = deck.display_name if not deck.display_name.is_empty() else String(deck_id)
	deck.multiplier = multiplier_value
	var copied_counts: Dictionary[StringName, int] = {}
	for card_key: StringName in card_counts_value:
		copied_counts[card_key] = card_counts_value[card_key]
	deck.card_counts = copied_counts
	deck.is_official = false
	if not deck.is_valid():
		return false
	var next_decks: Dictionary[StringName, DeckDataScript] = {}
	for deck_key: StringName in _custom_decks:
		next_decks[deck_key] = _custom_decks[deck_key]
	next_decks[deck_id] = deck
	if not _write_decks(_custom_path, next_decks):
		return false
	_custom_decks = next_decks
	return true
## 删除自定义牌库；官方标识与不存在的标识返回 false，删空后仍覆写自定义文件
## @side_effect
func remove_custom_deck(deck_id: StringName) -> bool:
	if _is_reserved_id(deck_id):
		return false
	if not _custom_decks.has(deck_id):
		return false
	var next_decks: Dictionary[StringName, DeckDataScript] = {}
	for deck_key: StringName in _custom_decks:
		if deck_key == deck_id:
			continue
		next_decks[deck_key] = _custom_decks[deck_key]
	if not _write_decks(_custom_path, next_decks):
		return false
	_custom_decks = next_decks
	return true
#=== Private Methods ===
## 由牌库构造目录条目并校验服务端卡牌模板登记
## @pure
func _build_catalog_entry(deck: DeckData, registered: Dictionary[StringName, bool]) -> DeckCatalogEntryData:
	var entry: DeckCatalogEntryData = DeckCatalogEntryDataScript.new()
	entry.deck_id = deck.deck_id
	entry.display_name = deck.display_name
	entry.tier = deck.get_tier()
	entry.multiplier = deck.multiplier
	entry.is_official = deck.is_official
	var sorted_keys: Array[String] = []
	for card_key: StringName in deck.card_counts:
		sorted_keys.append(String(card_key))
	sorted_keys.sort()
	var missing_keys: Array[String] = []
	for key_text: String in sorted_keys:
		var key_name: StringName = StringName(key_text)
		entry.card_keys.append(key_text)
		entry.card_counts.append(deck.card_counts[key_name])
		if not registered.has(key_name):
			missing_keys.append(key_text)
	if missing_keys.is_empty():
		return entry
	entry.valid = false
	entry.locked = true
	entry.error_code = &"missing_card_resource"
	entry.error_text = "缺失卡牌资源：" + ", ".join(missing_keys)
	return entry
## 目录条目按牌库标识升序比较
## @pure
static func _sort_catalog_entries_by_id(left: DeckCatalogEntryData, right: DeckCatalogEntryData) -> bool:
	return String(left.deck_id) < String(right.deck_id)
## 读取牌库文件为牌库字典；文件缺失或解析失败返回空字典，非法段与非法牌库跳过
## @external
func _read_decks(path: String, is_official_value: bool) -> Dictionary[StringName, DeckDataScript]:
	var decks: Dictionary[StringName, DeckDataScript] = {}
	if path.is_empty():
		return decks
	if not FileAccess.file_exists(path):
		return decks
	var config: ConfigFile = ConfigFile.new()
	if config.load(path) != OK:
		return decks
	for section_name: String in config.get_sections():
		if not section_name.begins_with(DECK_SECTION_PREFIX):
			continue
		var deck_id_text: String = section_name.substr(DECK_SECTION_PREFIX.length())
		var rows: Dictionary = {}
		for key_name: String in config.get_section_keys(section_name):
			rows[key_name] = config.get_value(section_name, key_name)
		var deck: DeckData = _parse_deck(deck_id_text, rows, is_official_value)
		if not deck.is_valid():
			continue
		decks[deck.deck_id] = deck
	return decks
## 由单个牌库段构建牌库；字段类型或取值非法时返回 is_valid() 为 false 的牌库
## @pure
func _parse_deck(deck_id_text: String, rows: Dictionary, is_official_value: bool) -> DeckData:
	var deck: DeckData = DeckDataScript.new()
	if not _is_valid_deck_id(deck_id_text):
		return deck
	deck.deck_id = StringName(deck_id_text)
	deck.is_official = is_official_value
	var name_value: Variant = rows.get("name", "")
	if typeof(name_value) == TYPE_STRING:
		deck.display_name = String(name_value).strip_edges()
	if deck.display_name.is_empty():
		deck.display_name = deck_id_text
	var multiplier_value: Variant = rows.get("multiplier", null)
	if typeof(multiplier_value) != TYPE_INT:
		return deck
	deck.multiplier = int(multiplier_value)
	var cards_value: Variant = rows.get("cards", null)
	if typeof(cards_value) != TYPE_DICTIONARY:
		return deck
	var parsed_cards: Dictionary[StringName, int] = {}
	var raw_cards: Dictionary = cards_value
	for raw_key: Variant in raw_cards:
		if typeof(raw_key) != TYPE_STRING and typeof(raw_key) != TYPE_STRING_NAME:
			return deck
		var key_text: String = String(raw_key).strip_edges()
		if key_text.is_empty():
			return deck
		var count_value: Variant = raw_cards[raw_key]
		if typeof(count_value) != TYPE_INT:
			return deck
		if int(count_value) <= 0:
			return deck
		parsed_cards[StringName(key_text)] = int(count_value)
	deck.card_counts = parsed_cards
	return deck
## 将自定义牌库字典写入自定义路径；仅允许 user:// 且不得与官方路径相同，按标识与卡键排序输出
## @external
func _write_decks(path: String, decks: Dictionary[StringName, DeckDataScript]) -> bool:
	if path.is_empty():
		return false
	if not path.begins_with(USER_SCHEME_PREFIX):
		return false
	if path == _official_path:
		return false
	var dir_path: String = path.get_base_dir()
	if not DirAccess.dir_exists_absolute(dir_path):
		var mkdir_error: int = DirAccess.make_dir_recursive_absolute(dir_path)
		if mkdir_error != OK:
			return false
	var config: ConfigFile = ConfigFile.new()
	var deck_id_texts: Array[String] = []
	for deck_key: StringName in decks:
		deck_id_texts.append(String(deck_key))
	deck_id_texts.sort()
	for deck_id_text: String in deck_id_texts:
		var deck: DeckData = decks[StringName(deck_id_text)]
		var section_name: String = DECK_SECTION_PREFIX + deck_id_text
		config.set_value(section_name, "name", deck.display_name)
		config.set_value(section_name, "multiplier", deck.multiplier)
		config.set_value(section_name, "cards", _build_plain_counts(deck.card_counts))
	return config.save(path) == OK
## 将卡牌张数转为按卡键排序的普通字典，供 ConfigFile 稳定序列化
## @pure
func _build_plain_counts(card_counts: Dictionary[StringName, int]) -> Dictionary:
	var card_keys: Array[String] = []
	for card_key: StringName in card_counts:
		card_keys.append(String(card_key))
	card_keys.sort()
	var plain: Dictionary = {}
	for card_key_text: String in card_keys:
		plain[card_key_text] = card_counts[StringName(card_key_text)]
	return plain
## 复制牌库数据以隔离内部缓存
## @pure
func _build_copy(source: DeckData) -> DeckData:
	var copied: DeckData = DeckDataScript.new()
	copied.deck_id = source.deck_id
	copied.display_name = source.display_name
	copied.is_official = source.is_official
	copied.multiplier = source.multiplier
	copied.base_counts = source.base_counts.duplicate()
	var copied_cards: Dictionary[StringName, int] = {}
	for card_key: StringName in source.card_counts:
		copied_cards[card_key] = source.card_counts[card_key]
	copied.card_counts = copied_cards
	return copied
## 校验牌库标识仅含字母、数字与 _ : . -，拒绝空串、空白与配置段头注入字符
## @pure
static func _is_valid_deck_id(deck_id_text: String) -> bool:
	if deck_id_text.is_empty():
		return false
	for character: String in deck_id_text:
		if not _is_valid_id_character(character.unicode_at(0)):
			return false
	return true
## 判断单个字符是否属于牌库标识允许字符集
## @pure
static func _is_valid_id_character(code_point: int) -> bool:
	if code_point >= 48 and code_point <= 57:
		return true
	if code_point >= 65 and code_point <= 90:
		return true
	if code_point >= 97 and code_point <= 122:
		return true
	return code_point == 95 or code_point == 58 or code_point == 46 or code_point == 45
## 判断标识是否保留给官方牌库
## @pure
func _is_reserved_id(deck_id: StringName) -> bool:
	if String(deck_id).begins_with(OFFICIAL_ID_PREFIX):
		return true
	return _official_decks.has(deck_id)
