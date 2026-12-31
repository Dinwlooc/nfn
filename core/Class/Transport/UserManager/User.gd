## 用户数据类：承载用户 id、昵称与在线快照。纯数据类型，无网络、节点与对等体映射依赖。
extends RefCounted
class_name User

## 用户唯一 id
var id: int = 0
## 玩家名（UserPack 昵称快照的唯一来源）
var name: String = ""
## 在线快照（在线权威在安全管理器的绑定表，由安全管理器通知用户管理器写入）
var is_online: bool = true
