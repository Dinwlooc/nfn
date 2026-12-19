## Buff 规则查询：通过 Item 规则覆盖判定免疫与无效化。
@abstract
extends Object
class_name RuleBuff
## 免疫规则键：值为 bool、StringName/String 或名称数组，匹配 Buff 名或标签
const IMMUNE_KEY: StringName = &"buff_immune"
## 无效化规则键：值为 bool、StringName/String 或名称数组，匹配 Buff 名或标签
const INVALIDATED_KEY: StringName = &"buff_invalidated"
## 查询目标 Item 是否免疫该 BuffData
## @pure
static func is_immune(host_item: Item, buff_data: BuffData) -> bool:
	if not host_item or not buff_data:
		return false
	return _matches_rule(host_item, IMMUNE_KEY, buff_data.buff_name, buff_data.tags)
## 查询目标 Item 是否无效化指定 Buff 键与标签
## @pure
static func is_invalidated(host_item: Item, buff_key: StringName, tags: Array[StringName]) -> bool:
	if not host_item:
		return false
	return _matches_rule(host_item, INVALIDATED_KEY, buff_key, tags)
## 读取规则覆盖值并与 Buff 键/标签匹配
## @pure
static func _matches_rule(host_item: Item, rule_key: StringName, buff_key: StringName, tags: Array[StringName]) -> bool:
	var base_rules: Dictionary[StringName, Variant] = {}
	var extra_rules: Dictionary[StringName, Variant] = {}
	var overrides: Dictionary[StringName, Variant] = host_item.get_rule_overrides()
	var value: Variant = Rule.get_rule_value(base_rules, overrides, extra_rules, rule_key, null)
	if value == null:
		return false
	if value is bool:
		return value
	if value is StringName:
		return _matches_name(value as StringName, buff_key, tags)
	if value is String:
		return _matches_name(StringName(value), buff_key, tags)
	if value is Array:
		for entry: Variant in value:
			if entry is StringName and _matches_name(entry as StringName, buff_key, tags):
				return true
			if entry is String and _matches_name(StringName(entry), buff_key, tags):
				return true
	return false
## 判断单个名称是否命中 Buff 键或标签
## @pure
static func _matches_name(value: StringName, buff_key: StringName, tags: Array[StringName]) -> bool:
	if value == buff_key:
		return true
	return tags.has(value)
