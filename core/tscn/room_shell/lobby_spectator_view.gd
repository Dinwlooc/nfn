## 大厅观战者视图数据模型（纯数据，无节点依赖）
extends RefCounted

#==properties==
## 观战用户 ID
var user_id: int = 0
## 显示名称
var display_name: String = ""
## 是否为当前本地玩家
var is_self: bool = false
## 当前本地玩家是否可踢出该观战者
var can_kick: bool = false
