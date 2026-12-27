## 砸蛋本地投掷调度器：固定 250ms 发送节拍的累积式冷却；节拍空闲时点击立即以 count=1 发送，节拍内的点击累计为待发计数并在节拍到点时合并成一批发送，点击越快单批枚数越大而网络发送频率有界。
extends RefCounted
#==constants==
## 发送节拍间隔（毫秒；每用户每 250ms 至多发送 1 批）
const SEND_INTERVAL_MSEC: int = 250
## 单批最大枚数
const MAX_BATCH_COUNT: int = 10
#==signals==
## 批次就绪（节拍空闲首击或节拍到点时合并发射）
## @emitter
signal batch_ready(target_user_id: int, item_id: int, count: int)
#==members==
## 可注入时钟（返回毫秒；空则使用引擎时钟）
var _now_msec_provider: Callable = Callable()
## 下一次允许发送的时刻（毫秒；-1 表示节拍空闲）
var _next_send_msec: int = -1
## 节拍窗口内累计的待发投掷计数
var _pending_count: int = 0
## 待发批次目标用户（窗口内以最新一次为准）
var _pending_target_user_id: int = 0
## 待发批次道具 id（窗口内以最新一次为准）
var _pending_item_id: int = 0
## 最近一次发送批次的枚数
var _last_emitted_count: int = 0
#==methods==
## 注入时钟（返回毫秒），供夹具不靠真实等待验证发送节拍
## @side_effect
func set_now_msec_provider(provider: Callable) -> void:
	_now_msec_provider = provider

## 提交一次玩家投掷（调用方已完成在线与锚点校验）：空闲时立即成批发送，节拍内累加待发计数
## @side_effect
func submit_throw(target_user_id: int, item_id: int) -> bool:
	if target_user_id == 0 or item_id < 0:
		return false
	var now_msec: int = _now_msec()
	_pending_count = mini(_pending_count + 1, MAX_BATCH_COUNT)
	_pending_target_user_id = target_user_id
	_pending_item_id = item_id
	if _next_send_msec >= 0 and now_msec < _next_send_msec:
		return true
	_emit_pending(now_msec)
	return true

## 节拍到期检查：把累计待发计数合并为一个批次发射；无待发且节拍到点时回到空闲
## @side_effect
func flush_due() -> int:
	var now_msec: int = _now_msec()
	if _pending_count <= 0:
		if _next_send_msec >= 0 and now_msec >= _next_send_msec:
			_next_send_msec = -1
		return 0
	if _next_send_msec >= 0 and now_msec < _next_send_msec:
		return 0
	_emit_pending(now_msec)
	return _last_emitted_count

## 当前待发计数
## @pure
func get_pending_count() -> int:
	return _pending_count

## 最近一次发送批次的枚数
## @pure
func get_last_emitted_count() -> int:
	return _last_emitted_count

## 是否处于发送节拍冷却中
## @pure
func is_in_cooldown() -> bool:
	if _next_send_msec < 0:
		return false
	return _now_msec() < _next_send_msec

## 当前发送节拍间隔（毫秒）
## @pure
func get_current_cooldown_msec() -> int:
	return SEND_INTERVAL_MSEC

## 清空节拍、待发计数与最近发送记录
## @side_effect
func reset() -> void:
	_next_send_msec = -1
	_pending_count = 0
	_pending_target_user_id = 0
	_pending_item_id = 0
	_last_emitted_count = 0
#==private methods==
## 发射累计待发批次并开启下一个发送节拍
## @side_effect
func _emit_pending(now_msec: int) -> void:
	var emitted: int = _pending_count
	var target_user_id: int = _pending_target_user_id
	var item_id: int = _pending_item_id
	_pending_count = 0
	_pending_target_user_id = 0
	_pending_item_id = 0
	_last_emitted_count = emitted
	_next_send_msec = now_msec + SEND_INTERVAL_MSEC
	batch_ready.emit(target_user_id, item_id, emitted)

## 当前毫秒读数（可注入时钟优先）
## @pure
func _now_msec() -> int:
	if _now_msec_provider.is_valid():
		return int(_now_msec_provider.call())
	return Time.get_ticks_msec()
