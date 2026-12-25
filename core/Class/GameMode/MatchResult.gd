## 对局结果最小契约：胜方阵营列表与平局标记。
extends RefCounted
class_name MatchResult

## 获胜阵营 team_id 列表（平局为空）
var winner_team_ids: PackedInt32Array = PackedInt32Array()
## 是否平局（0 个存活阵营）
var is_draw: bool = false
