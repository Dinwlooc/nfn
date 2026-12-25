## 主题牌库数据：牌库标识、倍率、基础张数表与档位判定。纯数据类，无节点与系统/渲染层依赖。
extends RefCounted
class_name ThemeDeckData

## 牌库标识
var deck_id: StringName = &""
## 牌数倍率（兼容按花色数值乘以固定倍率）
var multiplier: int = 1
## 基础张数数组
var base_counts: PackedInt32Array = PackedInt32Array()

## 计算牌库实际总张数（multiplier × Σ base_counts）
## @pure
func get_total_count() -> int:
	var base_sum: int = 0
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
## 校验倍率与基础张数配置是否合法（multiplier > 0 且每一项基础张数 >= 0）
## @pure
func _has_valid_config() -> bool:
	if multiplier <= 0:
		return false
	for count_value: int in base_counts:
		if count_value < 0:
			return false
	return true
