## 服务端会话网关前置接口（非纯规则；无节点/System/Render 依赖）：match_id、客户端序号与纪元校验缓存。
## 控制权归属仍以 OperationHandler 的 peer→player 映射与后续席位控制权为权威，本类不构成第二权威。
extends RefCounted
class_name SessionGateway

## 无错误
const ERROR_NONE: StringName = &""
## 对局标识过期
const ERROR_STALE_MATCH: StringName = &"stale_match"
## 控制纪元过期
const ERROR_STALE_EPOCH: StringName = &"stale_epoch"
## 客户端序号重复或回退
const ERROR_DUPLICATE_SEQ: StringName = &"duplicate_seq"

## 当前对局标识（0 表示尚未开局）
var current_match_id: int = 0
## 玩家 id → 控制纪元（仅作操作请求纪元校验缓存）
var control_epochs: Dictionary[int, int] = {}
## 稳定用户 id（或 NPC 负键）→ 已受理的最大客户端序号
var last_client_seq: Dictionary[int, int] = {}

## 开始新对局：对局标识从 1 单调递增，清空客户端序号记录，不清空控制纪元
## @side_effect
func begin_match() -> int:
	current_match_id += 1
	last_client_seq.clear()
	return current_match_id
## 取当前对局标识
## @pure
func get_current_match_id() -> int:
	return current_match_id
## 同步对局标识（客户端会话同步/快照入口）
## @side_effect
func set_current_match_id(match_id: int) -> void:
	current_match_id = match_id
## 递增玩家控制纪元（最小为 1）
## @side_effect
func bump_control_epoch(player_id: int) -> int:
	var next_epoch: int = control_epochs.get(player_id, 0) + 1
	control_epochs[player_id] = next_epoch
	return next_epoch
## 取玩家当前控制纪元（未设置视为 0）
## @pure
func get_control_epoch(player_id: int) -> int:
	return control_epochs.get(player_id, 0)
## 清除某发送者的序号记录（握手/重连受理后调用，使新会话序号可从 1 重新开始）
## @side_effect
func reset_client_seq(sender_id: int) -> void:
	last_client_seq.erase(sender_id)
## 取某发送者已受理的最大客户端序号（未记录视为 0）
## @pure
func get_last_client_seq(sender_id: int) -> int:
	return last_client_seq.get(sender_id, 0)
## 校验操作请求包：先查对局标识，再查控制纪元，最后查客户端序号；仅全部通过才推进序号
## @side_effect
func validate_packet(sender_id: int, match_id: int, client_seq: int, control_epoch: int, player_id: int) -> StringName:
	if match_id != current_match_id:
		return ERROR_STALE_MATCH
	if control_epoch != get_control_epoch(player_id):
		return ERROR_STALE_EPOCH
	if client_seq <= get_last_client_seq(sender_id):
		return ERROR_DUPLICATE_SEQ
	last_client_seq[sender_id] = client_seq
	return ERROR_NONE
## 校验渲染请求包：只查对局标识与客户端序号；通过才推进序号
## @side_effect
func validate_render_packet(sender_id: int, match_id: int, client_seq: int) -> StringName:
	if match_id != current_match_id:
		return ERROR_STALE_MATCH
	if client_seq <= get_last_client_seq(sender_id):
		return ERROR_DUPLICATE_SEQ
	last_client_seq[sender_id] = client_seq
	return ERROR_NONE
