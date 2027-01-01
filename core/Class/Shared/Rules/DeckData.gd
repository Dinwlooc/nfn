## 牌库数据：牌库标识、倍率、基础张数表与档位判定。纯数据类，无节点与系统/渲染层依赖。
extends RefCounted
class_name DeckData

## 牌库标识
var deck_id: StringName = &""
## 牌库显示名
var display_name: String = ""
## 是否官方只读牌库
var is_official: bool = false
## 牌数倍率（兼容按花色数值乘以固定倍率）
var multiplier: int = 1
## 卡牌键 → 基础张数；非空时作为张数与合法性的权威来源
var card_counts: Dictionary[StringName, int] = {}
## 基础张数数组（无卡键纯规则调用保留；card_counts 非空时不计入）
var base_counts: PackedInt32Array = PackedInt32Array()

## 计算牌库实际总张数（multiplier × Σ 基础张数，card_counts 非空时优先取其求和）
## @pure
func get_total_count() -> int:
	var base_sum: int = 0
	if not card_counts.is_empty():
		for count_value: int in card_counts.values():
			base_sum += count_value
		return multiplier * base_sum
	for count_value: int in base_counts:
		base_sum += count_value
	return multiplier * base_sum
## 根据实际张数判定档位：1..15 为 S，16..32 为 M，33..64 为 L，配置非法或其余张数返回空 StringName
## @pure
func get_tier() -> StringName:
	if not _has_valid_config():
		return &""
	var total: int = get_total_count()
	if total <= 0 or total > 64:
		return &""
	if total <= 15:
		return &"S"
	if total <= 32:
		return &"M"
	return &"L"
## 判断牌库配置是否合法且总张数在 1..64 范围内
## @pure
func is_valid() -> bool:
	if not _has_valid_config():
		return false
	var total: int = get_total_count()
	return total >= 1 and total <= 64
## 查询档位对应的配额权值（S=1、M=2、L=4、其余 0）
## @pure
static func get_tier_weight(tier: StringName) -> int:
	match tier:
		&"S":
			return 1
		&"M":
			return 2
		&"L":
			return 4
	return 0
## 叠加多个牌库的实际张数：跳过空值与非法库，每库按 multiplier × 基础张数直接相加（不去重、不取最大）
## @pure
static func combine_actual_counts(decks: Array[DeckData]) -> Dictionary[StringName, int]:
	var combined: Dictionary[StringName, int] = {}
	for deck: DeckData in decks:
		if deck == null:
			continue
		if not deck.is_valid():
			continue
		for card_key: StringName in deck.card_counts:
			var add_count: int = deck.multiplier * deck.card_counts[card_key]
			var current_count: int = combined.get(card_key, 0)
			combined[card_key] = current_count + add_count
	return combined
## 校验倍率与张数配置是否合法（multiplier > 0；base_counts 各项 >= 0；card_counts 键非空且张数 > 0）
## @pure
func _has_valid_config() -> bool:
	if multiplier <= 0:
		return false
	for count_value: int in base_counts:
		if count_value < 0:
			return false
	for card_key: StringName in card_counts:
		if String(card_key).strip_edges().is_empty():
			return false
		if card_counts[card_key] <= 0:
			return false
	return true
