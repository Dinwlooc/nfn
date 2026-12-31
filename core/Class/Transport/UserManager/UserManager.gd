## 用户管理器：传输层用户数据权威，持有用户表（id/昵称/在线快照）、会话令牌到 user_id 注册表与 UserPack 唯一权威存储；
## 只向安全管理器与传输层查询面提供数据，不读取 peer 与 NetworkManager；在线快照只由安全管理器通知写入。
extends RefCounted
class_name UserManager

## 用户级属性包脚本（预加载常量；无头模式不依赖全局类缓存）
const UserPackScript: Script = preload("res://core/Class/Shared/RoomRules/UserPack.gd")

## 已知用户表（user_id 到 User；含离线保留身份）
var users: Dictionary[int, User] = {}
## 会话令牌到稳定 user_id 注册表（服务端数据，由安全管理器消费与写入）
var tokens: Dictionary[String, int] = {}
## 下一个分配的稳定 user_id（主机为 1，客户端从 2 起）
var _next_user_id: int = 2

#==public methods==
## 按 user_id 取用户（未命中返回 null）
## @pure
func get_user(user_id: int) -> User:
	return users.get(user_id, null)
## 用户在已知用户表中是否存在（含离线保留）
## @pure
func has_user(user_id: int) -> bool:
	return users.has(user_id)
## 用户在线快照是否为在线
## @pure
func is_user_online(user_id: int) -> bool:
	var user: User = users.get(user_id, null)
	return user != null and user.is_online
## 在线用户数量（按在线快照计数）
## @pure
func get_online_user_count() -> int:
	var count: int = 0
	for user: User in users.values():
		if user != null and user.is_online:
			count += 1
	return count
## 取用户昵称（未命中返回空串）
## @pure
func get_user_name(user_id: int) -> String:
	var user: User = users.get(user_id, null)
	if user == null:
		return ""
	return user.name
## 按令牌查稳定 user_id（未命中返回 0）
## @pure
func get_user_id_by_token(token: String) -> int:
	return tokens.get(token, 0)
## 确保已知用户记录存在（令牌重连恢复身份用）
## @side_effect
func ensure_known_user(user_id: int) -> User:
	if users.has(user_id):
		return users[user_id]
	var restored: User = User.new()
	restored.id = user_id
	restored.name = "Player%d" % user_id
	restored.is_online = false
	users[user_id] = restored
	return restored
## 为新令牌分配稳定 user_id 并登记用户记录与令牌注册表
## @side_effect
func create_user_for_token(token: String) -> User:
	var user_id: int = _next_user_id
	_next_user_id += 1
	var created: User = User.new()
	created.id = user_id
	created.name = "Player%d" % user_id
	created.is_online = false
	users[user_id] = created
	if not token.is_empty():
		tokens[token] = user_id
	return created
## 更新用户昵称（昵称唯一权威在此）
## @side_effect
func set_user_name(user_id: int, user_name: String) -> void:
	var user: User = ensure_known_user(user_id)
	user.name = user_name
## 写入在线快照（仅由安全管理器按绑定表通知调用）
## @side_effect
func set_user_online(user_id: int, is_online: bool) -> void:
	var user: User = ensure_known_user(user_id)
	user.is_online = is_online
## 按用户数据构造 UserPack 发送快照（无此用户返回 null）
## @pure
func get_user_pack(user_id: int) -> Variant:
	var user: User = users.get(user_id, null)
	if user == null:
		return null
	var pack: Variant = UserPackScript.new()
	pack.user_id = user.id
	pack.user_name = user.name
	pack.is_online = user.is_online
	return pack
## 接收并写入 UserPack 快照（传输层 user-pack 通道入口；UserManager 为 UserPack 唯一权威存储）
## @side_effect
func apply_user_pack(pack: Variant) -> void:
	if pack == null or int(pack.user_id) <= 0:
		return
	var user: User = ensure_known_user(int(pack.user_id))
	if not String(pack.user_name).is_empty():
		user.name = String(pack.user_name)
	user.is_online = bool(pack.is_online)
## 清空全部用户数据与令牌注册表（会话关闭/失败或新会话开始前由传输层统一调用）
## @side_effect
func clear() -> void:
	users.clear()
	tokens.clear()
	_next_user_id = 2
