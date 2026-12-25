## 同档投票抽取候选条目：记录牌库标识、真人票数与系统补票数。
extends RefCounted
class_name DrawCandidate

## 牌库标识
var deck_id: StringName = &""
## 真人投票数
var human_votes: int = 0
## 系统补票数
var system_votes: int = 0

## 获取总票数（真人票 + 系统票）
## @pure
func get_total_votes() -> int:
	return human_votes + system_votes
## 判断是否达成全票保护（仅 seated_human_count > 0 且真人票数等于在座真人数时为真）
## @pure
func is_full_vote(seated_human_count: int) -> bool:
	return seated_human_count > 0 and human_votes == seated_human_count
