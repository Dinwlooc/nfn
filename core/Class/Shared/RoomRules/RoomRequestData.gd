## 房间操作请求协议数据：封装客户端向房主服务端提交的房间管理与状态变更动作。纯数据类，无节点与系统/渲染层依赖。
extends TransPack
class_name RoomRequestData

#==动作常量==
const SET_READY: StringName = &"set_ready"
const KICK: StringName = &"kick"
const SET_SEAT_COUNT: StringName = &"set_seat_count"
const SET_NICKNAME: StringName = &"set_nickname"
const ADD_AI: StringName = &"add_ai"
const REMOVE_AI: StringName = &"remove_ai"
const SET_TEAM_MODE: StringName = &"set_team_mode"
const SET_TEAM_CONFIG: StringName = &"set_team_config"
const SET_TEAM: StringName = &"set_team"
const SET_ARRANGEMENT: StringName = &"set_arrangement"
const SPECTATE: StringName = &"spectate"
const TAKE_SEAT: StringName = &"take_seat"
const START_MATCH: StringName = &"start_match"
## 请求服务器为本人下发全量快照（静默重建通道入口）
const REQUEST_SNAPSHOT: StringName = &"request_snapshot"

#==字段==
## 请求动作名
var action: StringName = &""
## 目标用户 id
var target_user_id: int = 0
## 目标席位索引
var seat_index: int = -1
## 目标阵营 id
var team_id: int = 0
## 文本参数（如昵称）
var value_text: String = ""
## 整数参数（如席位数量）
var value_int: int = 0
## 布尔开关参数（如准备状态）
var enabled: bool = false
## 团队模式开关
var team_mode: bool = false
## 排座模式
var arrangement_mode: int = 0
## 启用阵营列表
var enabled_team_ids: PackedInt32Array = PackedInt32Array()

#==序列化与类型标识==
## 序列化：手写全部字段写出到缓冲区
## @override @side_effect
func serialize_to_buffer(buffer: StreamPeerBuffer) -> void:
	SerializationUtil.write(buffer, action)
	SerializationUtil.write(buffer, target_user_id)
	SerializationUtil.write(buffer, seat_index)
	SerializationUtil.write(buffer, team_id)
	SerializationUtil.write(buffer, value_text)
	SerializationUtil.write(buffer, value_int)
	SerializationUtil.write(buffer, enabled)
	SerializationUtil.write(buffer, team_mode)
	SerializationUtil.write(buffer, arrangement_mode)
	SerializationUtil.write(buffer, enabled_team_ids.size())
	for item_team_id: int in enabled_team_ids:
		SerializationUtil.write(buffer, item_team_id)
## 反序列化：按固定次序读回全部字段，使用 load 构造实例以兼容无全局类缓存环境
## @seam_override
static func deserialize_from_buffer(buffer: StreamPeerBuffer, pack_overriding: TransPack = null) -> TransPack:
	var request: Variant = pack_overriding
	if request == null:
		var request_script: Script = load("res://core/Class/Shared/RoomRules/RoomRequestData.gd")
		request = request_script.new()
	request.action = SerializationUtil.read(buffer, TYPE_STRING_NAME)
	request.target_user_id = SerializationUtil.read(buffer, TYPE_INT)
	request.seat_index = SerializationUtil.read(buffer, TYPE_INT)
	request.team_id = SerializationUtil.read(buffer, TYPE_INT)
	request.value_text = SerializationUtil.read(buffer, TYPE_STRING)
	request.value_int = SerializationUtil.read(buffer, TYPE_INT)
	request.enabled = SerializationUtil.read(buffer, TYPE_BOOL)
	request.team_mode = SerializationUtil.read(buffer, TYPE_BOOL)
	request.arrangement_mode = SerializationUtil.read(buffer, TYPE_INT)
	var team_count: int = SerializationUtil.read(buffer, TYPE_INT)
	var loaded_teams: PackedInt32Array = PackedInt32Array()
	for _i: int in range(team_count):
		loaded_teams.append(SerializationUtil.read(buffer, TYPE_INT))
	request.enabled_team_ids = loaded_teams
	return request as TransPack
## 包类名标识
## @force_override @pure
static func get_class_name_static() -> StringName:
	return &"RoomRequestData"
## 实例类名（显式重写，避免静态方法落回基类）
## @override @pure
func get_class_name() -> StringName:
	return &"RoomRequestData"
