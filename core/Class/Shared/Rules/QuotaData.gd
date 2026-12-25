## 主题牌库阶梯配额数据：记录大、中、小三档的配额槽位数或可用候选数。
extends RefCounted
class_name QuotaData

## 大型档配额或候选数
var q_L: int = 1
## 中型档配额或候选数
var q_M: int = 0
## 小型档配额或候选数
var q_S: int = 0

## 计算总配额单位（4*q_L + 2*q_M + q_S）
## @pure
func get_total_units() -> int:
	return 4 * q_L + 2 * q_M + q_S
