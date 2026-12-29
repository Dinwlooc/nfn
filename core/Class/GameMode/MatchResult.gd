## 对局结果最小契约：胜方阵营列表与平局标记。
extends RefCounted
class_name MatchResult

## 获胜阵营 team_id 列表（平局为空）
var winner_team_ids: PackedInt32Array = PackedInt32Array()
## 获胜方玩家 id 列表（团队战与各自为战均为获胜阵营全员，含阵亡；平局为空）
var winner_player_ids: PackedInt32Array = PackedInt32Array()
## 是否平局（0 个存活阵营）
var is_draw: bool = false
