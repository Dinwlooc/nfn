## 大厅席位视图数据模型（纯数据，无节点依赖）
extends RefCounted

#==properties==
## 席位索引
var seat_index: int = 0
## 席位归属用户 ID
var owner_user_id: int = 0
## 当前控制者用户 ID
var controller_user_id: int = 0
## 控制者类型标识
var controller_kind: int = 0
## 所属队伍 ID
var team_id: int = 0
## 是否已准备
var ready: bool = false
## 显示名称
var display_name: String = ""
## 是否为 AI 席位
var is_ai: bool = false
## 是否为当前本地玩家席位
var is_self: bool = false
## 当前本地玩家是否可踢出该席位玩家
var can_kick: bool = false
## 当前本地玩家是否可移除该 AI 席位
var can_remove_ai: bool = false
