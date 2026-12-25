## 用户数据类：承载用户 id、玩家名与席位索引。纯数据类型，无网络与节点依赖。
extends RefCounted
class_name User

## 用户唯一 id
var id: int = 0
## 玩家名
var name: String = ""
## 座位索引（-1 表示未分配）
## 当前绑定的对等体 id（-1 表示未连接）
var peer_id: int = -1
var seat: int = -1
