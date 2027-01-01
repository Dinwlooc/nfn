## 交流插件常驻宿主：挂在 RoomShell/PluginSlot，承载独立轻量 RPC（PackedByteArray，不走 TransPack、不进 GlobalConsole）、服务端身份反查/限流/目标在线校验、聊天历史补发与砸蛋单播。
extends Node

## 插件消息数据类脚本（预加载常量；无头模式不依赖全局类缓存）
const PluginMessageScript: Script = preload("res://core/Class/Shared/Plugin/PluginMessageData.gd")
## 单用户频率限制窗口（毫秒）
const RATE_LIMIT_WINDOW_MSEC: int = 2000
## 单用户窗口内最多消息条数
const RATE_LIMIT_MAX_MESSAGES: int = 5
## 聊天历史保留条数上限
const CHAT_HISTORY_LIMIT: int = 50
## 砸蛋批次独立限流窗口（毫秒）
const EGG_RATE_LIMIT_WINDOW_MSEC: int = 2000
## 单用户砸蛋窗口内最多批次数（覆盖固定 250ms 发送节拍的 4 批/s 并留抖动余量）
const EGG_RATE_LIMIT_MAX_BATCHES: int = 24
## 本地砸蛋冷却调度器脚本（预加载常量；无头模式不依赖全局类缓存）
const EggThrowSchedulerScript: Script = preload("res://core/tscn/room_shell/egg_throw_scheduler.gd")

## 插件消息已送达本端（服务端本地投递或客户端收到广播/单播）
## @emitter
signal plugin_message_received(message: Variant)
## 服务端已向某用户投递插件消息（每个收件人发射一次，供观测与夹具）
## @emitter
signal plugin_message_relayed(message: Variant, recipient_user_id: int)
## 聊天历史已补发到本端
## @emitter
signal plugin_history_resynced(history: Array)
## 本地砸蛋批次就绪（调度器空闲首击或冷却到期合并后发射）
## @emitter
signal local_egg_batch_ready(target_user_id: int, item_id: int, count: int)

#==private members==
## 本次房间会话内的聊天历史（按时间升序）
var _chat_history: Array = []
## 待冲刷的延迟动作队列
var _pending_deferred_actions: Array[Callable] = []
## 是否已安排延迟动作冲刷
var _deferred_flush_scheduled: bool = false
## 每用户近期消息时间戳窗口
var _rate_windows: Dictionary[int, Array] = {}
## 可注入时钟（返回毫秒；空则使用引擎时钟）
var _now_msec_provider: Callable = Callable()
## 可注入投递通道（签名 (dispatch_kind: StringName, recipient_user_id: int, data: PackedByteArray)；空则走 RPC）
var _delivery_dispatcher: Callable = Callable()
## 已绑定的房间会话层（用于房间关闭时清理历史）
var _session_layer: Node = null
## 每用户近期砸蛋批次时间戳窗口（独立限流桶）
var _egg_rate_windows: Dictionary[int, Array] = {}
## 本地砸蛋冷却与预输入调度器
var _egg_scheduler: Variant = EggThrowSchedulerScript.new()

#==lifecycle==
## 进入场景树：接入会话建立与房间关闭信号
## @signal_listener
func _enter_tree() -> void:
	if _egg_scheduler != null and not _egg_scheduler.batch_ready.is_connected(_on_egg_scheduler_batch_ready):
		_egg_scheduler.batch_ready.connect(_on_egg_scheduler_batch_ready)
	var security: SecurityManager = GlobalTransport.security_manager
	if security != null and not security.session_established.is_connected(_on_session_established):
		security.session_established.connect(_on_session_established)
	var session: Node = GlobalTransport.room_endpoint
	if session != null and session.has_signal("room_closed") and not session.room_closed.is_connected(_on_room_closed):
		session.room_closed.connect(_on_room_closed)
		_session_layer = session
## 退出场景树：断开会话信号
## @signal_listener
func _exit_tree() -> void:
	var security: SecurityManager = GlobalTransport.security_manager
	if security != null and security.session_established.is_connected(_on_session_established):
		security.session_established.disconnect(_on_session_established)
	if _session_layer != null and is_instance_valid(_session_layer) and _session_layer.room_closed.is_connected(_on_room_closed):
		_session_layer.room_closed.disconnect(_on_room_closed)
	_session_layer = null

## 每帧推进砸蛋冷却调度器：冷却窗口到期即合并发射预输入批次
## @side_effect
func _process(_delta: float) -> void:
	if _egg_scheduler != null:
		_egg_scheduler.flush_due()

#==configuration seams==
## 注入时钟（返回毫秒），供夹具不靠真实等待验证频率窗口
## @side_effect
func set_now_msec_provider(provider: Callable) -> void:
	_now_msec_provider = provider
	if _egg_scheduler != null:
		_egg_scheduler.set_now_msec_provider(provider)
## 注入投递通道，供夹具捕获广播/单播/历史补发目标
## @side_effect
func set_delivery_dispatcher(dispatcher: Callable) -> void:
	_delivery_dispatcher = dispatcher

#==public methods==
## 客户端/本地发起聊天；本地为房主时直接进入服务端处理
## @side_effect
func request_send_chat(text: String) -> StringName:
	var message: Variant = PluginMessageScript.build_chat(text, _self_user_id())
	if not bool(message.is_valid()):
		return &"invalid_payload"
	return _submit_from_local(message.encode())
## 客户端/本地发起砸蛋（count 为批次枚数，1..MAX_EGG_BATCH_COUNT；target_player_id >0 时目标为对局玩家）
## @side_effect
func request_send_egg(target_user_id: int, item_id: int = 0, count: int = 1, target_player_id: int = 0) -> StringName:
	var message: Variant = PluginMessageScript.build_egg(target_user_id, item_id, _self_user_id(), count, target_player_id)
	if not bool(message.is_valid()):
		return &"invalid_payload"
	return _submit_from_local(message.encode())
## 提交一次本地投掷到冷却调度器（调用方已完成在线与锚点校验）
## @side_effect
func request_local_throw(target_user_id: int, item_id: int) -> bool:
	return bool(_egg_scheduler.submit_throw(target_user_id, item_id))
## 读取本地砸蛋冷却调度器（供夹具注入时钟与观测）
## @pure
func get_egg_scheduler() -> Variant:
	return _egg_scheduler
## 服务端处理远端插件消息：身份由 sender_peer_id 反查，消息自称发送者一律被覆盖
## @side_effect
func handle_remote_plugin_message(data: PackedByteArray, sender_peer_id: int) -> StringName:
	if not _is_local_host():
		return &"not_host"
	var sender_user_id: int = GlobalTransport.security_manager.get_user_id_by_peer(sender_peer_id)
	if sender_user_id <= 0:
		return &"unknown_sender"
	if not is_room_member(sender_user_id):
		return &"not_member"
	var message: Variant = PluginMessageScript.decode(data)
	if message == null:
		return &"invalid_payload"
	if not bool(message.is_valid()):
		return &"invalid_payload"
	message.sender_user_id = sender_user_id
	if int(message.kind) == int(PluginMessageScript.KIND_CHAT):
		if _is_rate_limited(sender_user_id):
			return &"rate_limited"
		return _handle_chat_message(message)
	if _is_egg_rate_limited(sender_user_id):
		return &"rate_limited"
	return _handle_egg_message(message)
## 向指定在线用户补发最近聊天历史（重连补发入口）
## @side_effect
func resend_chat_history_to_user(user_id: int) -> StringName:
	if not _is_local_host():
		return &"not_host"
	if not is_user_online(user_id):
		return &"target_offline"
	if _chat_history.is_empty():
		return &"ok"
	var encoded: PackedByteArray = PluginMessageScript.encode_list(_chat_history)
	_deliver(&"history", user_id, encoded)
	return &"ok"
## 读取当前聊天历史副本
## @pure
func get_chat_history() -> Array:
	return _chat_history.duplicate()
## 清空聊天历史
## @side_effect
func clear_chat_history() -> void:
	_chat_history.clear()
## 清空频率窗口（聊天与砸蛋两桶及本地冷却调度）
## @side_effect
func clear_rate_windows() -> void:
	_rate_windows.clear()
	_egg_rate_windows.clear()
	if _egg_scheduler != null:
		_egg_scheduler.reset()
## 目标用户是否为当前房间成员（含观战者，AI 席不计）
## @pure
func is_room_member(user_id: int) -> bool:
	if user_id <= 0:
		return false
	var session: Node = GlobalTransport.room_endpoint
	if session == null or not session.has_method("get_room_state"):
		return GlobalTransport.user_manager.is_user_online(user_id)
	var state: Variant = session.get_room_state()
	if state == null:
		return user_id == 1
	if int(state.host_user_id) == user_id:
		return true
	for raw_seat: Variant in state.seats:
		if int(raw_seat.owner_user_id) == user_id:
			return true
		if int(raw_seat.controller_user_id) == user_id:
			return true
	return state.spectator_user_ids.has(user_id)
## 目标用户是否为已连接且在本房间内的成员
## @pure
func is_user_online(user_id: int) -> bool:
	if user_id <= 0:
		return false
	if not is_room_member(user_id):
		return false
	if user_id == 1:
		return true
	return GlobalTransport.security_manager.get_peer_id_by_user(user_id) > 0

## 读取当前房间全部成员用户 id 副本（含观战者，供外壳解析砸蛋目标）
## @pure
func get_room_member_ids() -> Array[int]:
	return _collect_room_member_ids()

## 读取当前房间内可投掷的人类成员 user_id 列表（对局玩家目标由外壳按 player_id 生成）
## @pure
func get_room_target_keys() -> Array[int]:
	return _collect_room_member_ids()

#==rpc endpoints==
## RPC 入口：客户端发送插件消息（仅服务端处理，身份经 get_remote_sender_id 反查）
## @signal_listener
@rpc("any_peer", "call_remote", "reliable")
func receive_plugin_message(data: PackedByteArray) -> void:
	handle_remote_plugin_message(data, multiplayer.get_remote_sender_id())
## RPC 入口：客户端收到服务端广播或单播的插件消息
## @signal_listener
@rpc("authority", "call_remote", "reliable")
func receive_plugin_broadcast(data: PackedByteArray) -> void:
	var message: Variant = PluginMessageScript.decode(data)
	if message == null:
		return
	plugin_message_received.emit(message)
## RPC 入口：客户端收到聊天历史补发
## @signal_listener
@rpc("authority", "call_remote", "reliable")
func receive_plugin_history(data: PackedByteArray) -> void:
	var history: Variant = PluginMessageScript.decode_list(data)
	if history == null:
		return
	plugin_history_resynced.emit(history)

#==private methods==
## 本地提交：房主直接进入服务端处理，客户端经 RPC 上传
## @side_effect
func _submit_from_local(data: PackedByteArray) -> StringName:
	if _is_local_host():
		return handle_remote_plugin_message(data, 1)
	rpc_id(1, &"receive_plugin_message", data)
	return &"sent"
## 服务端处理聊天：写入历史并广播给所有在线成员
## @side_effect
func _handle_chat_message(message: Variant) -> StringName:
	_chat_history.append(message)
	if _chat_history.size() > CHAT_HISTORY_LIMIT:
		_chat_history = _chat_history.slice(_chat_history.size() - CHAT_HISTORY_LIMIT)
	var data: PackedByteArray = message.encode()
	for recipient_user_id: int in _collect_online_member_ids():
		_deliver(&"message", recipient_user_id, data)
	return &"ok"
## 读取当前房间态（无会话层时返回 null）
## @nullable_pure
func _current_room_state() -> Variant:
	var session: Node = GlobalTransport.room_endpoint
	if session == null or not session.has_method("get_room_state"):
		return null
	return session.get_room_state()
## 判断玩家 id 是否属于当前房间态席位已分配的 player_id（局前/回房后集合为空时回退 2..<2+max_seat_count 范围校验）
## @pure
func _is_valid_player_id(player_id: int) -> bool:
	if player_id <= 0:
		return false
	var state: Variant = _current_room_state()
	if state == null:
		return player_id >= 2 and player_id <= 17
	var assigned: Dictionary[int, bool] = {}
	for raw_seat: Variant in state.seats:
		if raw_seat != null and int(raw_seat.player_id) > 0:
			assigned[int(raw_seat.player_id)] = true
	if assigned.is_empty():
		return player_id >= 2 and player_id < 2 + int(state.max_seat_count)
	return assigned.has(player_id)
## 服务端处理砸蛋：目标为人类成员（非发送者）或 AI 席；通过后全房广播（含投掷者，供其本地渲染）
## @side_effect
func _handle_egg_message(message: Variant) -> StringName:
	var target_user_id: int = int(message.target_user_id)
	if target_user_id > 0:
		if target_user_id == int(message.sender_user_id):
			return &"invalid_target"
		if not is_room_member(target_user_id):
			return &"invalid_target"
	if int(message.target_player_id) > 0 and not _is_valid_player_id(int(message.target_player_id)):
		return &"invalid_target"
	var data: PackedByteArray = message.encode()
	for recipient_user_id: int in _collect_online_member_ids():
		_deliver(&"message", recipient_user_id, data)
	return &"ok"
## 收集房间内全部成员（含观战者，AI 席不计）用户 id，不受在线状态过滤
## @pure
func _collect_room_member_ids() -> Array[int]:
	var result: Array[int] = []
	var session: Node = GlobalTransport.room_endpoint
	if session == null or not session.has_method("get_room_state"):
		return result
	var state: Variant = session.get_room_state()
	if state == null:
		return result
	var candidates: Array[int] = [int(state.host_user_id)]
	for raw_seat: Variant in state.seats:
		candidates.append(int(raw_seat.owner_user_id))
		candidates.append(int(raw_seat.controller_user_id))
	for raw_spectator: Variant in state.spectator_user_ids:
		candidates.append(int(raw_spectator))
	for candidate_user_id: int in candidates:
		if candidate_user_id <= 0 or result.has(candidate_user_id):
			continue
		result.append(candidate_user_id)
	return result
## 收集房间内在线成员（含观战者）用户 id，用于广播投递
## @pure
func _collect_online_member_ids() -> Array[int]:
	var result: Array[int] = []
	for candidate_user_id: int in _collect_room_member_ids():
		if is_user_online(candidate_user_id):
			result.append(candidate_user_id)
	return result
## 投递插件载荷：优先走注入通道，否则按目标 peer 本地投递或 RPC 单播
## @side_effect
func _deliver(dispatch_kind: StringName, recipient_user_id: int, data: PackedByteArray) -> void:
	if _delivery_dispatcher.is_valid():
		_delivery_dispatcher.call(dispatch_kind, recipient_user_id, data)
		return
	var peer_id: int = GlobalTransport.security_manager.get_peer_id_by_user(recipient_user_id)
	if peer_id <= 1:
		if dispatch_kind == &"message":
			var local_message: Variant = PluginMessageScript.decode(data)
			if local_message != null:
				plugin_message_relayed.emit(local_message, recipient_user_id)
				plugin_message_received.emit(local_message)
		return
	if dispatch_kind == &"history":
		rpc_id(peer_id, &"receive_plugin_history", data)
		return
	var message: Variant = PluginMessageScript.decode(data)
	if message != null:
		plugin_message_relayed.emit(message, recipient_user_id)
	rpc_id(peer_id, &"receive_plugin_broadcast", data)
## 判断当前用户是否处于频率限制内并在通过时登记本次时间戳
## @pure
func _is_rate_limited(user_id: int) -> bool:
	var now_msec: int = _now_msec()
	var kept: Array[int] = []
	if _rate_windows.has(user_id):
		for stamp: Variant in _rate_windows[user_id]:
			if now_msec - int(stamp) < RATE_LIMIT_WINDOW_MSEC:
				kept.append(int(stamp))
	if kept.size() >= RATE_LIMIT_MAX_MESSAGES:
		_rate_windows[user_id] = kept
		return true
	kept.append(now_msec)
	_rate_windows[user_id] = kept
	return false
## 判断砸蛋批次是否超出独立限流桶并在通过时登记时间戳
## @pure
func _is_egg_rate_limited(user_id: int) -> bool:
	var now_msec: int = _now_msec()
	var kept: Array[int] = []
	if _egg_rate_windows.has(user_id):
		for stamp: Variant in _egg_rate_windows[user_id]:
			if now_msec - int(stamp) < EGG_RATE_LIMIT_WINDOW_MSEC:
				kept.append(int(stamp))
	if kept.size() >= EGG_RATE_LIMIT_MAX_BATCHES:
		_egg_rate_windows[user_id] = kept
		return true
	kept.append(now_msec)
	_egg_rate_windows[user_id] = kept
	return false
## 当前毫秒读数（可注入时钟优先）
## @pure
func _now_msec() -> int:
	if _now_msec_provider.is_valid():
		return int(_now_msec_provider.call())
	return Time.get_ticks_msec()
## 本端是否为房间服务器（房主）
## @pure
func _is_local_host() -> bool:
	var session: Node = GlobalTransport.room_endpoint
	if session == null or not session.has_method("is_host"):
		return false
	return bool(session.is_host())
## 本端用户 id
## @pure
func _self_user_id() -> int:
	var session: Node = GlobalTransport.room_endpoint
	if session == null or not session.has_method("get_self_user_id"):
		return 0
	return int(session.get_self_user_id())
## 会话建立回调：远端用户入房或重连后补发最近聊天历史
## @signal_listener
func _on_session_established(user_id: int, is_local: bool) -> void:
	if is_local:
		return
	if not _is_local_host():
		return
	_queue_deferred_action(_resend_chat_history_for_user.bind(user_id))
## 立即冲刷延迟动作队列（FIFO、冲刷内新入队继续处理；默认延迟路径保留）
## @side_effect
func flush_deferred_actions() -> void:
	_deferred_flush_scheduled = false
	while not _pending_deferred_actions.is_empty():
		var action: Callable = _pending_deferred_actions.pop_front()
		action.call()
## 登记延迟动作并保证只安排一次延迟冲刷
## @internal
func _queue_deferred_action(action: Callable) -> void:
	_pending_deferred_actions.append(action)
	if not _deferred_flush_scheduled:
		_deferred_flush_scheduled = true
		flush_deferred_actions.call_deferred()
## 延迟补发聊天历史：等待房间会话层完成成员入房后再校验在线并投递
## @side_effect
func _resend_chat_history_for_user(user_id: int) -> void:
	resend_chat_history_to_user(user_id)
## 房间关闭回调：清空本次房间会话的聊天历史与频率窗口
## @signal_listener
func _on_room_closed(_reason: StringName) -> void:
	clear_chat_history()
	clear_rate_windows()
## 调度器批次就绪转发：交给外壳做在线/锚点校验并发起砸蛋
## @signal_listener
func _on_egg_scheduler_batch_ready(target_user_id: int, item_id: int, count: int) -> void:
	local_egg_batch_ready.emit(target_user_id, item_id, count)
