## 用户数据类：承载用户 id、玩家名、在线状态与对等体绑定。纯数据类型，无网络与节点依赖。
extends RefCounted
class_name User

## 用户唯一 id
var id: int = 0
## 玩家名（与 UserPack 权威昵称同步）
var name: String = ""
## 当前绑定的对等体 id（-1 表示未连接）
var peer_id: int = -1
## 在线状态（已连接为 true，断线迁入已知用户表后为 false）
var is_online: bool = true
