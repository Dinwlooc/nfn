## 会话令牌工具：高熵令牌生成与客户端磁盘存取。非节点静态工具，无 System/Render 依赖。
extends RefCounted
class_name SessionTokenStore

## 客户端令牌配置文件默认路径
const DEFAULT_PATH: String = "user://config/system/session_token.cfg"
## 令牌随机字节数（十六进制编码后 64 字符）
const TOKEN_BYTES: int = 32

## 生成高熵会话令牌：32 随机字节的小写十六进制串（64 字符）
## @pure
static func generate_token() -> String:
	var crypto: Crypto = Crypto.new()
	return crypto.generate_random_bytes(TOKEN_BYTES).hex_encode()
## 保存令牌：自动创建父目录，成功后返回 true
## @side_effect
static func save_token(token: String, path: String = DEFAULT_PATH) -> bool:
	if path.is_empty():
		return false
	var dir_path: String = path.get_base_dir()
	if not DirAccess.dir_exists_absolute(dir_path):
		var mkdir_error: int = DirAccess.make_dir_recursive_absolute(dir_path)
		if mkdir_error != OK:
			return false
	var config: ConfigFile = ConfigFile.new()
	config.set_value("session", "token", token)
	return config.save(path) == OK
## 读取令牌：文件缺失或内容非法时返回空串
## @pure
static func load_token(path: String = DEFAULT_PATH) -> String:
	if path.is_empty() or not FileAccess.file_exists(path):
		return ""
	var config: ConfigFile = ConfigFile.new()
	if config.load(path) != OK:
		return ""
	var token: Variant = config.get_value("session", "token", "")
	if typeof(token) != TYPE_STRING:
		return ""
	return token
## 删除令牌文件；文件本不存在视为成功
## @side_effect
static func clear_token(path: String = DEFAULT_PATH) -> bool:
	if path.is_empty():
		return false
	if not FileAccess.file_exists(path):
		return true
	return DirAccess.remove_absolute(ProjectSettings.globalize_path(path)) == OK
