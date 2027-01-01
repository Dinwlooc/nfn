## 房间会话层：接管 Listen Server 启停、连接握手、房间态权威与正式开局，是房间外壳唯一的网络权威入口。
extends Node

## 主菜单场景路径
const MENU_SCENE: String = "res://core/tscn/meum/main_meum.tscn"
## 房间协议序列化路由脚本（预加载常量；无头模式不依赖全局类缓存）
const RoomProtocolSerializerScript: Script = preload("res://core/Class/Transport/Serializer/RoomProtocolSerializer.gd")
## 房间规则纯函数脚本
const RoomRulesScript: Script = preload("res://core/Class/Shared/RoomRules/RoomRules.gd")
## 房间请求数据脚本
const RoomRequestDataScript: Script = preload("res://core/Class/Shared/RoomRules/RoomRequestData.gd")
## 房间通知数据脚本
const RoomNoticeDataScript: Script = preload("res://core/Class/Shared/RoomRules/RoomNoticeData.gd")
## 快照线协议编解码器脚本（预加载常量；无头模式不依赖全局类缓存）
const SnapshotSerializerScript: Script = preload("res://core/Class/Transport/Serializer/SnapshotSerializer.gd")
## 席位控制者类型枚举脚本
## 席位控制者类型枚举脚本
const RoomSeatDataScript: Script = preload("res://core/Class/Shared/RoomRules/RoomSeatData.gd")
## 开局命令脚本（预分配 player_id 静态入口）
const GameStartCommandScript: Script = preload("res://core/Class/System/Command/ScheduleCommand/GameStartCommand.gd")
## 用户级属性协议数据脚本
## 终局结果协议数据脚本
const MatchResultDataScript: Script = preload("res://core/Class/Shared/RoomRules/MatchResultData.gd")
## 牌库存储脚本（房主席唯一实例）
const DeckStoreScript: Script = preload("res://core/Class/Shared/Deck/DeckStore.gd")
## 牌库文本临时补发协议数据脚本
const DeckTextDataScript: Script = preload("res://core/Class/Shared/RoomRules/DeckTextData.gd")
## 重建期增量缓冲上限（超出判 gap 并中止重建）
const REBUILD_BUFFER_LIMIT: int = 256
## 单次文本补发请求允许的最大卡键数
const MAX_DECK_TEXT_REQUEST_KEYS: int = 128
## 服务端托管通知类型：原主客户端据此启用本地 AI 并自动取消服务端托管
const NOTICE_KIND_AGENT_HOSTING_STARTED: StringName = &"agent_hosting_started"

## 房间就绪（CREATE 建服成功或 JOIN 握手成功）
## @emitter
signal room_ready(mode: LaunchContext.Mode)
## 房间关闭（离开、解散、断开或失败），reason 为原因码/错误码
## @emitter
signal room_closed(reason: StringName)
## 房间态变化（服务端权威或客户端收到的广播）
## @emitter
signal room_state_changed(state: Variant)
## 操作被拒/房间提示
## @emitter
signal room_notice_shown(error_code: StringName, text: String)
## 正式开局数据已到达（房主装配内核，客户端切对局视图）
## @emitter
signal match_started(data: Variant)
## 对局结束（提前结束回房）：携带被结束的 match_id
## @emitter
signal match_ended(match_id: int)
## 服务器侧收到客户端快照请求（由房间外壳为对应用户抓取并单播全量快照）
## @emitter
signal snapshot_requested(user_id: int)
## 对局中重连/中途加入后请求房主按 user_id 重绑玩家 peer 与操作校验映射
## @emitter
signal player_rebind_requested(user_id: int, peer_id: int)
## 活跃对局中在座成员的连接断开（由房主侧决定是否转服务器 Agent 托管）
## @emitter
signal active_match_seat_disconnected(user_id: int, seat_index: int)
## 活跃对局中在座成员连接恢复（由房主侧判定是否存活且在座后执行重连自动收回）
## @emitter
signal active_match_seat_reconnected(user_id: int, seat_index: int)
## 原子控制权切换完成校验后通知房主系统层切换纪元、映射与响应权
## @emitter
signal control_switch_requested(owner_user_id: int, new_peer_id: int)
## 服务端 Agent 托管切换通知房主在弱耦合挂载空间处理代理（不改写玩家 peer 与 user 映射）
## @emitter
signal agent_hosting_switch_requested(owner_user_id: int)
## 用户级属性包变化（昵称或在线态更新）
## @emitter
signal user_pack_changed(pack: TransPack)
## 收到终局结果（房主本地判定或服务器广播）
## @emitter
signal match_result_received(result: MatchResult)
## 本端用户的观察视角 player_id 发生变化（控制权切换导致私有↔公开视角平移）
## @emitter
signal viewer_player_changed(previous_player_id: int, new_player_id: int)
## 静默重建期结束（快照已应用、缓冲已重放）
## @emitter
signal rebuild_finished()
## 本端收到服务端 AI 托管通知（原主客户端本地响应入口）
## @emitter
signal agent_hosting_notified()
## 服务端已向在线远端原主派发 AI 托管通知（携带真实序列化载荷，供夹具与观测）
## @emitter
signal agent_hosting_notice_sent(user_id: int, payload: PackedByteArray)
## 收到牌库文本临时补发（卡名/描述，纯文本，仅会话内存缓存）
signal deck_text_received(data: Variant)

## 当前进入模式
var _mode: LaunchContext.Mode = LaunchContext.Mode.CREATE
## 是否已进入关闭流程（防重入/重复发信号）
var _closing: bool = false
## 待冲刷的延迟发送队列
var _pending_sends: Array[Callable] = []
## 是否已安排延迟发送冲刷
var _send_flush_scheduled: bool = false
## 最近一次关闭/错误原因码
var last_error_code: StringName = &""
## 最近一次用户可见错误文案（含原因码）
var last_error_text: String = ""
## 最近一次房间操作提示错误码
var last_notice_code: StringName = &""
## 最近一次房间操作提示文案
var last_notice_text: String = ""
## 房间态权威数据（服务端为权威，客户端为最近广播副本）
var room_state: Variant = null
## 本端稳定用户 id
var self_user_id: int = 0
## 最近一次对局 id
var match_id: int = 0
## 最近一次已应用的房间态修订号
var _last_state_revision: int = -1
## 最近一次已应用的开局 id（防重复装配）
var _applied_match_id: int = 0
## 最近一次结束的对局 id（拒绝重复结束包与迟到旧局开局包的水位）
var last_ended_match_id: int = 0
## 当前对局开局数据（房主在开局时写入、客户端在应用开局时写入；对局开始至回房/关闭期间有效，null 表示无进行中对局）
var _active_start_data: Variant = null
## 服务端维护的 peer_id → user_id（断线时反查成员）
var _peer_user_ids: Dictionary[int, int] = {}
## 自然终局结算播报后回房的等待秒数（夹具可调 0）
var settle_display_seconds: float = 1.5
## 重建 MatchSlot 回调：由房间外壳提供，返回新建后的 RenderControl
var rebuild_slot_callback: Callable
## 仅重建渲染根 Control 回调：由房间外壳提供，保留 System/Timer/AgentManager 挂载
var rebuild_render_root_callback: Callable
## 收回资格校验回调：入参 player_id，返回是否存活且在座（由房间外壳注入；未注入或返回假时收回被拒）
var reclaim_eligibility_callback: Callable
## 本端用户最近一次观察视角 player_id（-1 表示尚未同步）
var _self_viewer_player_id: int = -1
## 是否处于控制权切换引发的渲染根重建（快照到达时不再重建 MatchSlot）
var _pending_control_view_switch: bool = false
## 是否处于静默重建期（期间渲染包进入缓冲而不转发）
var _match_rebuild_active: bool = false
## 快照重发请求计数（重建失败或缓冲溢出时递增；供夹具与排查观测）
var snapshot_resend_count: int = 0
## 重建期已应用的全量快照
var _rebuild_snapshot: Variant = null
## 重建期缓存的增量渲染请求
var _rebuild_buffer: Array[RenderRequest] = []
## 重建期已缓存增量的 render_seq 集合（去重）
var _rebuild_buffer_seqs: Dictionary[int, bool] = {}
## 服务端牌库存储（房主席唯一实例）
var _deck_store: Variant = null
## 牌库目录刷新重入保护
var _refreshing_deck_catalog: bool = false
## 会话内卡牌名缓存（按卡键合并，仅内存，不落盘）
var _deck_text_names: Dictionary[StringName, String] = {}
## 会话内卡牌描述缓存（按卡键合并，仅内存，不落盘）
var _deck_text_descriptions: Dictionary[StringName, String] = {}
## 最近一次收到的牌库文本补发包
var last_deck_text: Variant = null
## 服务端已登记卡牌模板键提供者（测试接缝；无效时读 GlobalConfig 资源包 [cards]）
var deck_card_keys_provider: Callable = Callable()

## 注册为房间 RPC 入口
func _enter_tree() -> void:
	GlobalTransport.room_endpoint = self
	if not GlobalTransport.transport.render_request_received.is_connected(_on_render_request_received):
		GlobalTransport.transport.render_request_received.connect(_on_render_request_received)
	if not GlobalTransport.transport.user_pack_received.is_connected(_on_user_pack_received):
		GlobalTransport.transport.user_pack_received.connect(_on_user_pack_received)
	if not GlobalConfig.config_tables_reloaded.is_connected(_on_global_resources_reloaded):
		GlobalConfig.config_tables_reloaded.connect(_on_global_resources_reloaded)
	if not GlobalConfig.resource_packs_reloaded.is_connected(_on_global_resources_reloaded):
		GlobalConfig.resource_packs_reloaded.connect(_on_global_resources_reloaded)
## 兜底清理：节点离树时断开全部网络管理器信号并注销入口
func _exit_tree() -> void:
	_disconnect_network_signals()
	if GlobalConfig.config_tables_reloaded.is_connected(_on_global_resources_reloaded):
		GlobalConfig.config_tables_reloaded.disconnect(_on_global_resources_reloaded)
	if GlobalConfig.resource_packs_reloaded.is_connected(_on_global_resources_reloaded):
		GlobalConfig.resource_packs_reloaded.disconnect(_on_global_resources_reloaded)
	_clear_deck_text_cache()
	if GlobalTransport.transport.render_request_received.is_connected(_on_render_request_received):
		GlobalTransport.transport.render_request_received.disconnect(_on_render_request_received)
	if GlobalTransport.transport.user_pack_received.is_connected(_on_user_pack_received):
		GlobalTransport.transport.user_pack_received.disconnect(_on_user_pack_received)
	if GlobalTransport.room_endpoint == self:
		GlobalTransport.room_endpoint = null
## 当前进入模式（CREATE 房主 / JOIN 客户端）
## @pure
func get_mode() -> LaunchContext.Mode:
	return _mode
## 是否为房主（Listen Server 权威端）
## @pure
func is_host() -> bool:
	return _mode == LaunchContext.Mode.CREATE
## 读取最近一次房间态
## @pure
func get_room_state() -> Variant:
	return room_state
## 读取指定用户的用户级属性包（未命中返回 null）
## @nullable_pure
func get_user_pack(user_id: int) -> Variant:
	if room_state != null and not RoomRulesScript.has_member(room_state, user_id):
		return null
	return GlobalTransport.transport.get_user_pack(user_id)
## 读取指定用户的权威昵称（未命中回落默认名）
## @pure
func get_user_name(user_id: int) -> String:
	var pack: Variant = get_user_pack(user_id)
	if pack != null and not String(pack.user_name).is_empty():
		return String(pack.user_name)
	return "Player%d" % user_id
## 指定用户是否在线（未命中返回 false）
## @pure
func is_user_online(user_id: int) -> bool:
	var pack: Variant = get_user_pack(user_id)
	if pack == null:
		return false
	return bool(pack.is_online)
## 按对局玩家 id 反查 user_id：经权威席位 player_id 映射（先控制者后归属者）
## @pure
func get_user_id_by_player_id(player_id: int) -> int:
	if player_id <= 0 or room_state == null:
		return 0
	for raw_seat: Variant in room_state.seats:
		if raw_seat == null or int(raw_seat.player_id) != player_id:
			continue
		if int(raw_seat.controller_user_id) > 0:
			return int(raw_seat.controller_user_id)
		return int(raw_seat.owner_user_id)
	return 0
## 按对局玩家 id 读取 UserPack 权威昵称（未命中返回空串）
## @pure
func get_user_name_by_player_id(player_id: int) -> String:
	var user_id: int = get_user_id_by_player_id(player_id)
	if user_id <= 0:
		return ""
	return get_user_name(user_id)
## 按对局玩家 id 读取在线态（无绑定人类的 AI 席视为在线）
## @pure
func is_user_online_by_player_id(player_id: int) -> bool:
	var user_id: int = get_user_id_by_player_id(player_id)
	if user_id <= 0:
		return true
	return is_user_online(user_id)
## 本端用户 id
## @pure
func get_self_user_id() -> int:
	return self_user_id
## 房间内当前是否只有房主一名成员（含观战者与成员表）
## @pure
func is_host_only() -> bool:
	if _closing or room_state == null:
		return false
	return RoomRulesScript.is_host_only(room_state, get_self_user_id())
## 读取启动上下文并启动房间会话：失败时显式记录错误并 emit room_closed
## 当前是否存在进行中对局（服务端以当前对局数据判定，房主/客户端均以 match_id > 0 表征已开局）
func is_match_active() -> bool:
	return _active_start_data != null and match_id > 0
## @side_effect
func start_from_launch_context() -> void:
	_closing = false
	last_error_code = &""
	last_error_text = ""
	last_notice_code = &""
	last_notice_text = &""
	room_state = null
	self_user_id = 0
	match_id = 0
	_last_state_revision = -1
	_applied_match_id = 0
	last_ended_match_id = 0
	_active_start_data = null
	_peer_user_ids.clear()
	_self_viewer_player_id = -1
	_pending_control_view_switch = false
	_deck_store = null
	_refreshing_deck_catalog = false
	_clear_deck_text_cache()
	var context: LaunchContext = GlobalRegistry.get_launch_context()
	_mode = context.mode
	var manager: NetworkManager = GlobalTransport.network_manager
	var security: SecurityManager = GlobalTransport.security_manager
	_connect_signal(security.session_established, _on_session_established)
	if _mode == LaunchContext.Mode.CREATE:
		_connect_signal(security.peer_bound, _on_peer_bound)
		_connect_signal(security.peer_unbound, _on_peer_unbound)
		_connect_signal(manager.connection_closed, _on_connection_closed)
		var cards_error: StringName = _precheck_server_cards()
		if cards_error != &"":
			_emit_closed(cards_error)
			return
		if not GlobalTransport.start_server(context.server_port):
			_emit_closed(&"server_start_failed")
			return
		room_ready.emit(_mode)
		return
	_join_room(context.join_url)
## 离开房间：关闭连接并通知房间外壳回主菜单（幂等）
## @side_effect
func leave_room(reason: StringName = &"left") -> void:
	if _closing:
		return
	_closing = true
	_active_start_data = null
	_clear_deck_text_cache()
	_disconnect_network_signals()
	last_error_code = reason
	GlobalTransport.transport.close()
	room_closed.emit(reason)
## 把关闭原因码翻译为用户可见文案（含原因码）
## @pure
static func describe_reason(reason: StringName) -> String:
	match reason:
		&"server_start_failed":
			return "无法创建房间：服务器启动失败（server_start_failed）"
		&"server_cards_missing":
			return "无法创建房间：服务端缺少卡牌模板资源（server_cards_missing）"
		&"connect_failed":
			return "无法连接服务器（connect_failed）"
		&"version_mismatch":
			return "协议版本不一致（version_mismatch）"
		&"timeout":
			return "握手超时（timeout）"
		&"rejected":
			return "服务器拒绝连接（rejected）"
		&"server_disconnected":
			return "服务器断开连接（server_disconnected）"
		&"host_disconnected":
			return "房主已离开，房间已解散（host_disconnected）"
		&"kicked":
			return "你已被房主移出房间（kicked）"
		&"left":
			return "已退出房间（left）"
		_:
			return "房间已关闭（%s）" % String(reason)
## 把房间操作拒绝码翻译为提示文案
## @pure
static func describe_request_error(code: StringName) -> String:
	match code:
		&"not_host":
			return "只有房主可以执行该操作（not_host）"
		&"not_member":
			return "当前用户不在房间成员列表（not_member）"
		&"match_active":
			return "对局进行中不能执行该操作（match_active）"
		&"deck_catalog_loading":
			return "牌库目录正在载入，请稍后再试（deck_catalog_loading）"
		&"deck_catalog_unavailable":
			return "没有可用的牌库（deck_catalog_unavailable）"
		&"server_cards_missing":
			return "服务端缺少卡牌模板资源，无法开局（server_cards_missing）"
		&"not_in_match":
			return "当前不在对局中（not_in_match）"
		&"not_ready":
			return "仍有玩家未准备（not_ready）"
		&"too_few_seats":
			return "席位不足，至少需要 2 席（too_few_seats）"
		&"no_free_seat":
			return "没有空余席位（no_free_seat）"
		&"not_seated":
			return "当前未入座（not_seated）"
		&"not_hosted":
			return "本人席位未处于服务器 Agent 托管（not_hosted）"
		&"controller_offline":
			return "目标控制者不在线（controller_offline）"
		&"duplicate_controller":
			return "该用户已控制其他席位（duplicate_controller）"
		&"not_spectator":
			return "当前不在观战席（not_spectator）"
		&"cannot_remove_host":
			return "不能移除房主（cannot_remove_host）"
		&"cannot_kick_host":
			return "不能踢出房主（cannot_kick_host）"
		&"unknown_user":
			return "目标用户不存在（unknown_user）"
		&"seat_count_invalid":
			return "席位数必须在 2 到 8 之间且不能少于已占席位（seat_count_invalid）"
		&"seat_not_found":
			return "席位不存在（seat_not_found）"
		&"not_ai_seat":
			return "该席位不是 AI 席（not_ai_seat）"
		&"team_mode_disabled":
			return "当前未启用团队战（team_mode_disabled）"
		&"invalid_team":
			return "目标队伍未启用（invalid_team）"
		&"forbidden":
			return "无权执行该操作（forbidden）"
		&"invalid_arrangement":
			return "座位策略无效（invalid_arrangement）"
		&"invalid_game_mode":
			return "游戏模式无效（invalid_game_mode）"
		&"invalid_team_count":
			return "队伍数量必须在 2 到最大席位数之间（invalid_team_count）"
		&"invalid_nickname":
			return "昵称长度必须为 1 到 32 个字符（invalid_nickname）"
		&"team_invalid":
			return "队伍配置不满足开局条件（team_invalid）"
		&"unknown_action":
			return "未知房间操作（unknown_action）"
		_:
			return "操作被拒绝（%s）" % String(code)
## 原子切换席位控制者（M2b-1 单入口）：校验三态与在线、写席位、通知系统层并广播房间态
## @side_effect
func switch_seat_controller(seat_index: int, controller_user_id: int, controller_kind: int) -> StringName:
	if _closing or _mode != LaunchContext.Mode.CREATE or room_state == null:
		return &"not_room_ready"
	var new_peer_id: int = -1
	if controller_kind != RoomSeatDataScript.ControllerKind.SERVER_AGENT and controller_user_id > 0:
		new_peer_id = GlobalTransport.security_manager.get_peer_id_by_user(controller_user_id)
		if new_peer_id <= 0:
			return &"controller_offline"
	var error_code: StringName = RoomRulesScript.set_seat_controller(room_state, seat_index, controller_user_id, controller_kind)
	if error_code != &"":
		return error_code
	var owner_user_id: int = 0
	var seat_player_id: int = 0
	for seat: Variant in room_state.seats:
		if int(seat.seat_index) == seat_index:
			owner_user_id = int(seat.owner_user_id)
			seat_player_id = int(seat.player_id)
	if controller_kind == RoomSeatDataScript.ControllerKind.SERVER_AGENT:
		agent_hosting_switch_requested.emit(owner_user_id)
	if controller_kind != RoomSeatDataScript.ControllerKind.SERVER_AGENT:
		control_switch_requested.emit(owner_user_id, new_peer_id)
	_broadcast_state()
	if controller_kind == RoomSeatDataScript.ControllerKind.SERVER_AGENT:
		_try_notify_agent_hosting(owner_user_id, seat_player_id)
	return &""
## 向仍在线的远端原主派发客户端 AI 托管通知（仅活跃对局、远端原主席且已绑定玩家、目标在线时构建并派发）
## @side_effect
func _try_notify_agent_hosting(owner_user_id: int, player_id: int) -> void:
	if not is_match_active() or room_state == null:
		return
	if owner_user_id <= 0 or owner_user_id == int(room_state.host_user_id) or player_id <= 0:
		return
	var peer_id: int = GlobalTransport.security_manager.get_peer_id_by_user(owner_user_id)
	if peer_id <= 0:
		return
	var notice: Variant = RoomNoticeDataScript.new()
	notice.kind = NOTICE_KIND_AGENT_HOSTING_STARTED
	notice.user_id = self_user_id
	notice.target_user_id = owner_user_id
	notice.error_code = &""
	notice.text = ""
	var payload: PackedByteArray = RoomProtocolSerializerScript.serialize(notice)
	if GlobalTransport.multiplayer != null and GlobalTransport.multiplayer.get_peers().has(peer_id):
		GlobalTransport.rpc_id(peer_id, &"receive_room_notice", payload)
	agent_hosting_notice_sent.emit(owner_user_id, payload)
## 按对局玩家 id 将其所在席位转服务器 Agent 托管；席位已是托管席时返回 already_hosted
## @side_effect
func host_seat_by_player_id(player_id: int) -> StringName:
	if _closing or _mode != LaunchContext.Mode.CREATE or room_state == null:
		return &"not_room_ready"
	for raw_seat: Variant in room_state.seats:
		if raw_seat == null or int(raw_seat.player_id) != player_id:
			continue
		if int(raw_seat.controller_kind) == RoomSeatDataScript.ControllerKind.SERVER_AGENT and int(raw_seat.controller_user_id) == 0:
			return &"already_hosted"
		return switch_seat_controller(int(raw_seat.seat_index), 0, RoomSeatDataScript.ControllerKind.SERVER_AGENT)
	return &"seat_not_found"

## 查找指定用户在活跃对局中本人所有且处于服务器 Agent 托管的席位索引；未命中返回 -1
## @pure
func _find_hosted_seat_index(user_id: int) -> int:
	if room_state == null or user_id <= 0:
		return -1
	for raw_seat: Variant in room_state.seats:
		if raw_seat == null:
			continue
		if (
			int(raw_seat.owner_user_id) == user_id
			and int(raw_seat.controller_kind) == RoomSeatDataScript.ControllerKind.SERVER_AGENT
			and int(raw_seat.player_id) > 0
		):
			return int(raw_seat.seat_index)
	return -1
## 判定指定席位是否已由原主本人控制（确认重连自动收回是否已落地）
## @pure
func _is_seat_controlled_by_owner(seat_index: int, user_id: int) -> bool:
	if room_state == null:
		return false
	for raw_seat: Variant in room_state.seats:
		if raw_seat == null or int(raw_seat.seat_index) != seat_index:
			continue
		return int(raw_seat.controller_kind) == RoomSeatDataScript.ControllerKind.OWNER_HUMAN and int(raw_seat.controller_user_id) == user_id
	return false
## 提交房间操作请求：房主本地处理，客户端发往服务器
## @side_effect
func submit_request(request: Variant) -> StringName:
	if _closing:
		return &"closing"
	if room_state == null:
		if request.action != RoomRequestDataScript.REQUEST_SNAPSHOT:
			return &"room_not_ready"
	var manager: NetworkManager = GlobalTransport.network_manager
	if manager.connection_state != NetworkManager.ConnectionState.CONNECTED:
		return &"not_connected"
	if _mode == LaunchContext.Mode.CREATE:
		return _process_request(self_user_id, request)
	var data: PackedByteArray = RoomProtocolSerializerScript.serialize(request)
	GlobalTransport.rpc_id(1, &"receive_room_request", data)
	return &""
## 请求设置自身准备状态
func request_set_ready(ready: bool) -> StringName:
	var request: Variant = RoomRequestDataScript.new()
	request.action = RoomRequestDataScript.SET_READY
	request.enabled = ready
	return submit_request(request)
## 请求房主踢出目标用户
func request_kick(target_user_id: int) -> StringName:
	var request: Variant = RoomRequestDataScript.new()
	request.action = RoomRequestDataScript.KICK
	request.target_user_id = target_user_id
	return submit_request(request)
## 请求房主设置席位数
func request_set_seat_count(count: int) -> StringName:
	var request: Variant = RoomRequestDataScript.new()
	request.action = RoomRequestDataScript.SET_SEAT_COUNT
	request.value_int = count
	return submit_request(request)
## 请求修改自身昵称
func request_set_nickname(nickname: String) -> StringName:
	var request: Variant = RoomRequestDataScript.new()
	request.action = RoomRequestDataScript.SET_NICKNAME
	request.value_text = nickname
	return submit_request(request)
## 解析用户在本局视角用的 player_id：经权威席位 player_id 按控制者 user_id 查找，未绑定/观战返回公共观战 id 1（设计 3.1.4/11.5）
## @pure
func resolve_viewer_player_id(user_id: int) -> int:
	if user_id <= 0 or room_state == null:
		return GlobalConstants.PUBLIC_PLAYER_ID
	for raw_seat: Variant in room_state.seats:
		if raw_seat == null:
			continue
		if int(raw_seat.player_id) <= 0:
			continue
		if int(raw_seat.controller_user_id) == user_id:
			return int(raw_seat.player_id)
		if int(raw_seat.owner_user_id) == user_id and int(raw_seat.controller_kind) == RoomSeatDataScript.ControllerKind.SERVER_AGENT:
			return int(raw_seat.player_id)
	return GlobalConstants.PUBLIC_PLAYER_ID
## 请求房主添加 AI 席
func request_add_ai() -> StringName:
	var request: Variant = RoomRequestDataScript.new()
	request.action = RoomRequestDataScript.ADD_AI
	return submit_request(request)
## 请求房主移除指定 AI 席
func request_remove_ai(seat_index: int) -> StringName:
	var request: Variant = RoomRequestDataScript.new()
	request.action = RoomRequestDataScript.REMOVE_AI
	request.seat_index = seat_index
	return submit_request(request)
## 请求房主切换游戏模式（0 各自为战 / 1 团队战）
func request_set_game_mode(mode: int) -> StringName:
	var request: Variant = RoomRequestDataScript.new()
	request.action = RoomRequestDataScript.SET_GAME_MODE
	request.game_mode = mode
	return submit_request(request)
## 请求房主设置启用队伍数量（2..max_seat_count）
func request_set_team_count(count: int) -> StringName:
	var request: Variant = RoomRequestDataScript.new()
	request.action = RoomRequestDataScript.SET_TEAM_COUNT
	request.team_count = count
	return submit_request(request)
## 请求设置指定席位阵营
func request_set_team(seat_index: int, team_id: int) -> StringName:
	var request: Variant = RoomRequestDataScript.new()
	request.action = RoomRequestDataScript.SET_TEAM
	request.seat_index = seat_index
	request.team_id = team_id
	return submit_request(request)
## 请求房主设置排座模式
func request_set_arrangement(mode: int) -> StringName:
	var request: Variant = RoomRequestDataScript.new()
	request.action = RoomRequestDataScript.SET_ARRANGEMENT
	request.arrangement_mode = mode
	return submit_request(request)
## 请求自身进入观战
func request_spectate() -> StringName:
	var request: Variant = RoomRequestDataScript.new()
	request.action = RoomRequestDataScript.SPECTATE
	return submit_request(request)
## 请求自身从观战入座
func request_take_seat() -> StringName:
	var request: Variant = RoomRequestDataScript.new()
	request.action = RoomRequestDataScript.TAKE_SEAT
	return submit_request(request)
## 请求以房间观战者身份接管无主服务器 Agent 席（按目标 player_id 寻址）
func request_take_over_ai_seat(target_player_id: int) -> StringName:
	var request: Variant = RoomRequestDataScript.new()
	request.action = RoomRequestDataScript.TAKE_OVER_AI_SEAT
	request.value_int = target_player_id
	return submit_request(request)
## 请求房主提前结束当前对局并回房（仅 CREATE 房主局中可调用，重复调用返回 not_in_match）
func request_end_match() -> StringName:
	if _closing or _mode != LaunchContext.Mode.CREATE:
		return &"not_room_ready"
	if _active_start_data == null or match_id <= 0:
		return &"not_in_match"
	var ended_id: int = match_id
	_mark_match_ended(ended_id)
	GlobalTransport.rpc_id(0, &"receive_match_end", ended_id)
	RoomRulesScript.reset_ready_for_new_round(room_state)
	_broadcast_state()
	match_ended.emit(ended_id)
	return &""
## 房主处理自然终局：广播终局结果并本地派发，等待结算播报后回房
## @side_effect
func finish_match_victory(result: MatchResult) -> void:
	if _closing or _mode != LaunchContext.Mode.CREATE or result == null:
		return
	var data: Variant = MatchResultDataScript.new()
	data.match_id = match_id
	data.winner_team_ids = result.winner_team_ids.duplicate()
	data.winner_player_ids = result.winner_player_ids.duplicate()
	data.is_draw = result.is_draw
	GlobalTransport.rpc_id(0, &"receive_match_result", RoomProtocolSerializerScript.serialize(data))
	_stop_local_match_timer()
	match_result_received.emit(result)
	_finish_match_after_settling()
## 结算播报等待后结束对局并广播：清局态、回写结束水位、重置准备并通知回房
## @side_effect
func _finish_match_after_settling() -> void:
	if settle_display_seconds > 0.0:
		await get_tree().create_timer(settle_display_seconds).timeout
	if _closing or _mode != LaunchContext.Mode.CREATE or _active_start_data == null or match_id <= 0:
		return
	var ended_id: int = match_id
	_mark_match_ended(ended_id)
	GlobalTransport.rpc_id(0, &"receive_match_end", ended_id)
	RoomRulesScript.reset_ready_for_new_round(room_state)
	_broadcast_state()
	match_ended.emit(ended_id)
## 停止本端渲染计时器并置暂停（幂等；终局结果到达时用，不发同步 RPC，避免双端互触发）
## @side_effect
func _stop_local_match_timer() -> void:
	if not GlobalRegistry.has_singleton(GlobalRegistry.TIMER_TYPE):
		return
	var timer: GameTimer = GlobalRegistry.get_singleton(GlobalRegistry.TIMER_TYPE) as GameTimer
	if timer == null:
		return
	timer.stop()
	timer.paused = true
## 请求房主正式开局（seed_value 为 0 时由服务端随机取种子）
func request_start_match(seed_value: int = 0) -> StringName:
	var request: Variant = RoomRequestDataScript.new()
	request.action = RoomRequestDataScript.START_MATCH
	request.value_int = seed_value
	return submit_request(request)
## 请求服务器为本人下发当前对局的全量快照（静默重建通道入口）
func request_match_snapshot() -> StringName:
	var request: Variant = RoomRequestDataScript.new()
	request.action = RoomRequestDataScript.REQUEST_SNAPSHOT
	request.value_int = match_id
	return submit_request(request)
## 经房间轻量化信息通道请求收回本人席位的服务器 Agent 托管
func request_reclaim_control() -> StringName:
	var request: Variant = RoomRequestDataScript.new()
	request.action = RoomRequestDataScript.RECLAIM_CONTROL
	return submit_request(request)
## 请求服务端重新扫盘刷新牌库目录（仅房主、非对局中）
func request_rescan_deck_catalog() -> StringName:
	var request: Variant = RoomRequestDataScript.new()
	request.action = RoomRequestDataScript.RESCAN_DECK_CATALOG
	return submit_request(request)
## 请求服务端临时补发卡牌文本（卡名/描述纯文本，仅会话内存缓存）
func request_deck_text(card_keys: PackedStringArray) -> StringName:
	var request: Variant = RoomRequestDataScript.new()
	request.action = RoomRequestDataScript.REQUEST_DECK_TEXT
	request.card_keys = card_keys
	return submit_request(request)
## 取本会话缓存的卡牌名（无缓存返回空串）
## @pure
func get_deck_text_name(card_key: StringName) -> String:
	return _deck_text_names.get(card_key, "")
## 取本会话缓存的卡牌描述（无缓存返回空串）
## @pure
func get_deck_text_description(card_key: StringName) -> String:
	return _deck_text_descriptions.get(card_key, "")
## 开始静默重建期：清空缓冲与快照记录，期间渲染包不转发
## @side_effect
func begin_match_rebuild() -> void:
	_clear_match_rebuild_state()
	_match_rebuild_active = true
## 中止静默重建期：丢弃缓冲与快照记录，恢复普通转发
## @side_effect
func abort_match_rebuild() -> void:
	_clear_match_rebuild_state()
## 通过房间外壳重建 MatchSlot，返回新 RenderControl（未注册回调返回 null）
## @nullable_pure
func rebuild_match_slot() -> RenderControl:
	if not rebuild_slot_callback.is_valid():
		return null
	return rebuild_slot_callback.call() as RenderControl
## 准备控制权切换视角重建：进入静默缓冲期并仅重建渲染根 Control（返回新 RenderControl；未注册回调返回 null）
## @nullable_pure
func prepare_control_view_switch() -> RenderControl:
	if not rebuild_render_root_callback.is_valid():
		return null
	begin_match_rebuild()
	_pending_control_view_switch = true
	return rebuild_render_root_callback.call() as RenderControl
## 房主本地应用控制权切换快照到当前 RenderControl
## @side_effect
func apply_control_snapshot(snapshot: Variant) -> bool:
	if not _is_snapshot_current(snapshot):
		return false
	return _apply_decoded_snapshot(snapshot)
## 应用全量快照字节：解码校验后静默写入新 RenderControl；失败不半应用
## @side_effect
func apply_match_snapshot(payload: PackedByteArray) -> bool:
	var snapshot: Variant = SnapshotSerializerScript.deserialize(payload)
	if not _is_snapshot_current(snapshot):
		return false
	return _apply_decoded_snapshot(snapshot)
## 应用已解码快照：静默写入当前 RenderControl 并记录为重建期快照
## @side_effect
func _apply_decoded_snapshot(snapshot: Variant) -> bool:
	var render_control: RenderControl = _resolve_render_control()
	if render_control == null:
		return false
	if not render_control.apply_snapshot_silent(snapshot):
		return false
	_rebuild_snapshot = snapshot
	return true
## 判定快照是否属于当前对局（协议已解码且 match_id 与本地/网关当前局一致）
## @pure
func _is_snapshot_current(snapshot: Variant) -> bool:
	if snapshot == null:
		return false
	return int(snapshot.match_id) == match_id and int(snapshot.match_id) == GlobalTransport.transport.session_gateway.get_current_match_id()
## 结束静默重建期：按 render_seq 升序重放大于快照游标的缓冲增量，返回重放条数（失败返回 -1）
## @side_effect
func finish_match_rebuild() -> int:
	if _rebuild_snapshot == null:
		_clear_match_rebuild_state()
		return -1
	var render_control: RenderControl = _resolve_render_control()
	if render_control == null:
		_clear_match_rebuild_state()
		return -1
	var snapshot_render_seq: int = int(_rebuild_snapshot.render_seq)
	var sorted_requests: Array[RenderRequest] = _rebuild_buffer.duplicate()
	sorted_requests.sort_custom(func(first: RenderRequest, second: RenderRequest) -> bool: return first.render_seq < second.render_seq)
	var applied_count: int = 0
	for request: RenderRequest in sorted_requests:
		if request.render_seq <= snapshot_render_seq:
			continue
		render_control.play_delta_silent(request)
		applied_count += 1
	if applied_count > 0:
		render_control.render_context.refresh_after_snapshot_apply()
	_clear_match_rebuild_state()
	rebuild_finished.emit()
	return applied_count
## 服务器处理远端房间请求（由 GlobalTransport RPC 调用）
## @side_effect
func handle_remote_room_request(data: PackedByteArray, sender_peer_id: int) -> void:
	if _closing or _mode != LaunchContext.Mode.CREATE or room_state == null:
		return
	var sender_user_id: int = GlobalTransport.security_manager.get_user_id_by_peer(sender_peer_id)
	if sender_user_id <= 0:
		return
	var request: Variant = RoomProtocolSerializerScript.deserialize(data)
	if request == null:
		return
	if request.get_class_name() != &"RoomRequestData":
		return
	_process_request(sender_user_id, request)
## 客户端/房主收到房间态广播
## @side_effect
func handle_room_state(data: PackedByteArray) -> void:
	var state: Variant = RoomProtocolSerializerScript.deserialize(data)
	if state == null:
		return
	if state.get_class_name() != &"RoomStateData":
		return
	var revision: int = int(state.state_revision)
	if revision <= _last_state_revision:
		return
	room_state = state
	_last_state_revision = revision
	room_state_changed.emit(room_state)
	_sync_viewer_player_id()
## 收到房间通知（错误/踢出）
## @side_effect
func handle_room_notice(data: PackedByteArray) -> void:
	var notice: Variant = RoomProtocolSerializerScript.deserialize(data)
	if notice == null:
		return
	if notice.get_class_name() != &"RoomNoticeData":
		return
	_deliver_notice(notice)
## 收到服务器单播的牌库文本临时补发
## @side_effect
func handle_deck_text(data: PackedByteArray) -> void:
	var deck_text: Variant = RoomProtocolSerializerScript.deserialize(data)
	if deck_text == null:
		return
	if deck_text.get_class_name() != &"DeckTextData":
		return
	_deliver_deck_text(deck_text)
## 客户端/房主收到服务器广播的终局结果：转为 MatchResult 并派发
## @side_effect
func handle_match_result(data: PackedByteArray) -> void:
	if _closing:
		return
	var pack: Variant = RoomProtocolSerializerScript.deserialize(data)
	if pack == null or pack.get_class_name() != &"MatchResultData":
		return
	var result: MatchResult = MatchResult.new()
	result.winner_team_ids = pack.winner_team_ids.duplicate()
	result.winner_player_ids = pack.winner_player_ids.duplicate()
	result.is_draw = bool(pack.is_draw)
	_stop_local_match_timer()
	match_result_received.emit(result)
## 收到正式开局数据
## @side_effect
func handle_match_start(data: PackedByteArray) -> void:
	var start_data: Variant = RoomProtocolSerializerScript.deserialize(data)
	if start_data == null:
		return
	if start_data.get_class_name() != &"MatchStartData":
		return
	_apply_match_start(start_data)
## 建立加入连接：先挂信号再发起连接
## @side_effect
func _join_room(url: String) -> void:
	var manager: NetworkManager = GlobalTransport.network_manager
	_connect_signal(manager.connection_succeeded, _on_connection_succeeded)
	_connect_signal(manager.connection_failed, _on_connection_failed)
	_connect_signal(manager.connection_closed, _on_connection_closed)
	if not GlobalTransport.transport.connect_to(url):
		_emit_closed(&"connect_failed")
## 统一失败/关闭出口：只发一次 room_closed，并记录用户可见错误
## @side_effect
func _emit_closed(reason: StringName) -> void:
	if _closing:
		return
	_closing = true
	_active_start_data = null
	_clear_deck_text_cache()
	_clear_match_rebuild_state()
	_disconnect_network_signals()
	last_error_code = reason
	last_error_text = describe_reason(reason)
	room_closed.emit(reason)
## 会话建立：记录本端身份、房主建默认房间态、新客户端入房并广播
## @signal_listener
func _on_session_established(user_id: int, is_local: bool) -> void:
	if is_local:
		self_user_id = user_id
		if _mode == LaunchContext.Mode.CREATE:
			var host_name: String = GlobalTransport.transport.get_user_name(user_id)
			if host_name.is_empty():
				host_name = "Player%d" % user_id
			if room_state == null:
				room_state = RoomRulesScript.build_default_state(user_id, host_name, 2)
				_last_state_revision = int(room_state.state_revision)
			_initialize_deck_catalog()
			var host_pack: Variant = GlobalTransport.transport.get_user_pack(user_id)
			if host_pack != null:
				user_pack_changed.emit(host_pack)
		return
	if _mode != LaunchContext.Mode.CREATE or room_state == null:
		return
	var user_manager: UserManager = GlobalTransport.user_manager
	var user_name: String = user_manager.get_user_name(user_id)
	if user_name.is_empty():
		user_name = "Player%d" % user_id
	var active_match: bool = _active_start_data != null and match_id > 0
	RoomRulesScript.join_user(room_state, user_id, user_name, active_match)
	var state_broadcasted: bool = false
	if active_match:
		var hosted_seat_index: int = _find_hosted_seat_index(user_id)
		if hosted_seat_index >= 0:
			active_match_seat_reconnected.emit(user_id, hosted_seat_index)
			state_broadcasted = _is_seat_controlled_by_owner(hosted_seat_index, user_id)
		if hosted_seat_index < 0:
			player_rebind_requested.emit(user_id, GlobalTransport.security_manager.get_peer_id_by_user(user_id))
		_queue_deferred_send(_send_match_start_to_user.bind(user_id))
	if not state_broadcasted:
		_broadcast_state()
	var existing_pack: Variant = GlobalTransport.transport.get_user_pack(user_id)
	var authoritative_name: String = user_name
	if existing_pack != null and not String(existing_pack.user_name).is_empty():
		authoritative_name = String(existing_pack.user_name)
	user_manager.ensure_known_user(user_id)
	user_manager.set_user_name(user_id, authoritative_name)
	var pack: Variant = GlobalTransport.transport.get_user_pack(user_id)
	_broadcast_user_pack(pack)
	_queue_deferred_send(_send_user_packs_to_user.bind(user_id))

## 立即冲刷待发送队列（FIFO、冲刷内新入队继续处理；默认延迟路径保留）
## @side_effect
func flush_deferred_sends() -> void:
	_send_flush_scheduled = false
	while not _pending_sends.is_empty():
		var action: Callable = _pending_sends.pop_front()
		action.call()
## 登记延迟发送并保证只安排一次延迟冲刷
## @internal
func _queue_deferred_send(action: Callable) -> void:
	_pending_sends.append(action)
	if not _send_flush_scheduled:
		_send_flush_scheduled = true
		flush_deferred_sends.call_deferred()
## 向对局中重连/中途加入的用户补发当前 MatchStartData（在 ack 与 room_state 之后延迟执行）
## @side_effect
func _send_match_start_to_user(user_id: int) -> void:
	if _closing or _mode != LaunchContext.Mode.CREATE or _active_start_data == null:
		return
	var peer_id: int = GlobalTransport.security_manager.get_peer_id_by_user(user_id)
	if peer_id <= 1:
		return
	_active_start_data.needs_snapshot = true
	var data: PackedByteArray = RoomProtocolSerializerScript.serialize(_active_start_data)
	GlobalTransport.rpc_id(peer_id, &"receive_match_start", data)
## 对等体完成认证绑定：记录服务端 peer → user 映射
## @signal_listener
func _on_peer_bound(peer_id: int, user_id: int) -> void:
	if user_id <= 0:
		return
	_peer_user_ids[peer_id] = user_id
## 对等体解除认证绑定：移除成员并广播房间态
## @signal_listener
func _on_peer_unbound(peer_id: int, user_id: int) -> void:
	_peer_user_ids.erase(peer_id)
	if user_id <= 0 or _mode != LaunchContext.Mode.CREATE or room_state == null or _closing:
		return
	if not RoomRulesScript.has_member(room_state, user_id):
		return
	if user_id == int(room_state.host_user_id):
		return
	var seat_index: int = RoomRulesScript.find_seat(room_state, user_id)
	if _active_start_data == null or seat_index < 0:
		var error_code: StringName = RoomRulesScript.remove_user(room_state, user_id)
		if error_code != &"":
			return
		_broadcast_state()
		return
	player_rebind_requested.emit(user_id, -1)
	active_match_seat_disconnected.emit(user_id, seat_index)
	var offline_pack: Variant = GlobalTransport.transport.get_user_pack(user_id)
	_broadcast_user_pack(offline_pack)
## 加入连接与握手成功
## @signal_listener
func _on_connection_succeeded() -> void:
	if _closing or _mode != LaunchContext.Mode.JOIN:
		return
	room_ready.emit(_mode)
## 加入连接或握手失败
## @signal_listener
func _on_connection_failed(error_code: StringName) -> void:
	_emit_closed(error_code if error_code != &"" else &"connect_failed")
## 服务器断开（房主解散或连接关闭）
## @signal_listener
func _on_connection_closed() -> void:
	if _closing:
		return
	_emit_closed(&"host_disconnected")
## 房主/服务端处理房间请求
## @side_effect
func _process_request(sender_user_id: int, request: Variant) -> StringName:
	if _closing or room_state == null:
		return &"closing"
	if request.action == RoomRequestDataScript.REQUEST_SNAPSHOT:
		snapshot_requested.emit(sender_user_id)
		return &""
	if request.action == RoomRequestDataScript.RESCAN_DECK_CATALOG:
		var rescan_error: StringName = _process_rescan_deck_catalog(sender_user_id)
		if rescan_error != &"":
			_send_notice(sender_user_id, &"request_result", rescan_error, &"")
		return rescan_error
	if request.action == RoomRequestDataScript.REQUEST_DECK_TEXT:
		var text_error: StringName = _process_request_deck_text(sender_user_id, request)
		if text_error != &"":
			_send_notice(sender_user_id, &"request_result", text_error, &"")
		return text_error
	if request.action == RoomRequestDataScript.START_MATCH:
		return _process_start_match(sender_user_id, request)
	if request.action == RoomRequestDataScript.RECLAIM_CONTROL:
		var reclaim_error: StringName = _process_reclaim_control(sender_user_id)
		if reclaim_error != &"":
			_send_notice(sender_user_id, &"request_result", reclaim_error, "")
		return reclaim_error
	if request.action == RoomRequestDataScript.TAKE_OVER_AI_SEAT:
		var takeover_error: StringName = _process_take_over_ai_seat(sender_user_id, int(request.value_int))
		if takeover_error != &"":
			_send_notice(sender_user_id, &"request_result", takeover_error, "")
		return takeover_error
	var error_code: StringName = _apply_action(sender_user_id, request)
	if error_code != &"":
		_send_notice(sender_user_id, &"request_result", error_code, "")
		return error_code
	_broadcast_state()
	if request.action == RoomRequestDataScript.SET_NICKNAME:
		_broadcast_user_pack(GlobalTransport.transport.get_user_pack(sender_user_id))
	return &""
## 应用单条房间操作（除开局外）
## @side_effect
func _apply_action(sender_user_id: int, request: Variant) -> StringName:
	match request.action:
		RoomRequestDataScript.SET_READY:
			return RoomRulesScript.set_ready(room_state, sender_user_id, request.enabled)
		RoomRequestDataScript.KICK:
			var kick_error: StringName = RoomRulesScript.kick_user(room_state, sender_user_id, request.target_user_id)
			if kick_error == &"":
				_send_notice(request.target_user_id, &"kicked", &"kicked", "")
			return kick_error
		RoomRequestDataScript.SET_SEAT_COUNT:
			return RoomRulesScript.set_seat_count(room_state, sender_user_id, request.value_int)
		RoomRequestDataScript.SET_NICKNAME:
			var nickname_error: StringName = RoomRulesScript.set_nickname(room_state, sender_user_id, request.value_text)
			if nickname_error == &"":
				_apply_nickname(sender_user_id, request.value_text)
			return nickname_error
		RoomRequestDataScript.ADD_AI:
			return RoomRulesScript.add_ai_seat(room_state, sender_user_id)
		RoomRequestDataScript.REMOVE_AI:
			return RoomRulesScript.remove_ai_seat(room_state, sender_user_id, request.seat_index)
		RoomRequestDataScript.SET_GAME_MODE:
			return RoomRulesScript.set_game_mode(room_state, sender_user_id, request.game_mode)
		RoomRequestDataScript.SET_TEAM_COUNT:
			return RoomRulesScript.set_team_count(room_state, sender_user_id, request.team_count)
		RoomRequestDataScript.SET_TEAM:
			return RoomRulesScript.set_seat_team(room_state, sender_user_id, int(room_state.host_user_id), request.seat_index, request.team_id)
		RoomRequestDataScript.SET_ARRANGEMENT:
			return RoomRulesScript.set_arrangement_mode(room_state, sender_user_id, request.arrangement_mode)
		RoomRequestDataScript.SPECTATE:
			return RoomRulesScript.spectate(room_state, sender_user_id)
		RoomRequestDataScript.TAKE_SEAT:
			return RoomRulesScript.take_seat(room_state, sender_user_id)
		_:
			return &"unknown_action"
## 处理观战者接管无主 AI 席请求：先只读校验观战身份/目标 AI 席/存活在座，再校验在线 peer，最后原子改写并切换控制权
## @side_effect
func _process_take_over_ai_seat(sender_user_id: int, target_player_id: int) -> StringName:
	if not is_match_active() or room_state == null:
		return &"not_in_match"
	if _mode != LaunchContext.Mode.CREATE:
		return &"not_host"
	var precheck_error: StringName = RoomRulesScript.validate_take_over_ai_seat(room_state, sender_user_id, target_player_id)
	if precheck_error != &"":
		return precheck_error
	if not reclaim_eligibility_callback.is_valid():
		return &"not_seated"
	if not bool(reclaim_eligibility_callback.call(target_player_id)):
		return &"not_seated"
	var new_peer_id: int = GlobalTransport.security_manager.get_peer_id_by_user(sender_user_id)
	if new_peer_id <= 0:
		return &"controller_offline"
	var takeover_error: StringName = RoomRulesScript.take_over_ai_seat(room_state, sender_user_id, target_player_id)
	if takeover_error != &"":
		return takeover_error
	control_switch_requested.emit(sender_user_id, new_peer_id)
	_broadcast_state()
	return &""
## 处理收回本人席位托管请求：仅活跃对局中席位归属者且席位处于服务器 Agent 托管时可收回为原主本人
## @side_effect
func _process_reclaim_control(sender_user_id: int) -> StringName:
	if _active_start_data == null or match_id <= 0:
		return &"not_in_match"
	if room_state == null:
		return &"not_room_ready"
	for raw_seat: Variant in room_state.seats:
		if raw_seat == null or int(raw_seat.owner_user_id) != sender_user_id:
			continue
		if int(raw_seat.controller_kind) != RoomSeatDataScript.ControllerKind.SERVER_AGENT:
			return &"not_hosted"
		if int(raw_seat.player_id) <= 0:
			return &"not_seated"
		if not reclaim_eligibility_callback.is_valid():
			return &"not_seated"
		if not bool(reclaim_eligibility_callback.call(int(raw_seat.player_id))):
			return &"not_seated"
		return switch_seat_controller(int(raw_seat.seat_index), sender_user_id, RoomSeatDataScript.ControllerKind.OWNER_HUMAN)
	return &"not_seated"
## 同步本端观察视角 player_id：发生变化时发射 viewer_player_changed（首次仅记录基线）
## @side_effect
func _sync_viewer_player_id() -> void:
	if room_state == null or self_user_id <= 0:
		return
	var viewer: int = resolve_viewer_player_id(self_user_id)
	var has_player_binding: bool = false
	for raw_seat: Variant in room_state.seats:
		if raw_seat != null and int(raw_seat.player_id) > 0:
			has_player_binding = true
			break
	if not has_player_binding:
		_self_viewer_player_id = viewer
		return
	if _self_viewer_player_id < 0:
		_self_viewer_player_id = viewer
		return
	if viewer == _self_viewer_player_id:
		return
	var previous_viewer: int = _self_viewer_player_id
	_self_viewer_player_id = viewer
	viewer_player_changed.emit(previous_viewer, viewer)
## 处理正式开局请求：校验、补足首发 AI、排座、广播并本地应用
## @side_effect
func _process_start_match(sender_user_id: int, request: Variant) -> StringName:
	if sender_user_id != int(room_state.host_user_id):
		_send_notice(sender_user_id, &"request_result", &"not_host", "")
		return &"not_host"
	if bool(room_state.deck_catalog_loading):
		_send_notice(sender_user_id, &"request_result", &"deck_catalog_loading", "")
		return &"deck_catalog_loading"
	var resource_error: StringName = _self_check_server_resources_for_start()
	if resource_error != &"":
		_send_notice(sender_user_id, &"request_result", resource_error, "")
		return resource_error
	var candidate: Variant = RoomProtocolSerializerScript.deserialize(RoomProtocolSerializerScript.serialize(room_state))
	if candidate == null:
		_send_notice(sender_user_id, &"request_result", &"state_clone_failed", "")
		return &"state_clone_failed"
	RoomRulesScript.ensure_min_start_seats(candidate)
	var validation: StringName = RoomRulesScript.validate_for_start(candidate, sender_user_id)
	if validation != &"":
		_send_notice(sender_user_id, &"request_result", validation, "")
		return validation
	var next_match_id: int = match_id + 1
	var seed_value: int = int(request.value_int)
	if seed_value == 0:
		seed_value = randi()
	var start_data: Variant = RoomRulesScript.build_start_data(candidate, sender_user_id, seed_value, next_match_id)
	var preallocate_error: StringName = GameStartCommandScript.preallocate_player_ids(candidate, start_data)
	if preallocate_error != &"":
		_send_notice(sender_user_id, &"request_result", preallocate_error, "")
		return preallocate_error
	_active_start_data = start_data
	room_state = candidate
	match_id = next_match_id
	_broadcast_state()
	var data: PackedByteArray = RoomProtocolSerializerScript.serialize(start_data)
	GlobalTransport.rpc_id(0, &"receive_match_start", data)
	_apply_match_start(start_data)
	return &""
## 应用开局数据（幂等）：同步网关对局标识并通知房间外壳
## @side_effect
func _apply_match_start(start_data: Variant) -> void:
	var start_id: int = int(start_data.match_id)
	if start_id <= _applied_match_id or start_id <= last_ended_match_id:
		return
	_applied_match_id = start_id
	match_id = start_id
	_active_start_data = start_data
	_clear_match_rebuild_state()
	GlobalTransport.transport.apply_remote_match_start(start_id)
	match_started.emit(start_data)
## 标记对局结束（两端共用）：清局态与重建缓存、记录结束水位并把网关当前对局归零
func _mark_match_ended(ended_match_id: int) -> void:
	_active_start_data = null
	_clear_match_rebuild_state()
	RoomRulesScript.clear_seat_player_ids(room_state)
	last_ended_match_id = maxi(last_ended_match_id, ended_match_id)
	GlobalTransport.transport.apply_remote_match_start(0)
## 客户端处理服务器广播的提前结束对局：校验当前对局与结束水位，重复或过期包忽略
## @signal_listener
func handle_match_end(ended_match_id: int) -> void:
	if _closing or _mode != LaunchContext.Mode.JOIN:
		return
	if match_id <= 0 or ended_match_id != match_id or int(_applied_match_id) != ended_match_id or ended_match_id <= last_ended_match_id:
		return
		return
	_mark_match_ended(ended_match_id)
	match_ended.emit(ended_match_id)
## 渲染请求唯一入口：快照触发静默重建，重建期增量入缓冲，平时交给当前 RenderControl
## @signal_listener
func _on_render_request_received(request: RenderRequest) -> void:
	if request == null:
		return
	if request is RenderRequest.SnapshotApply:
		if _mode == LaunchContext.Mode.CREATE:
			return
		_apply_snapshot_request(request as RenderRequest.SnapshotApply)
		return
	if _match_rebuild_active:
		_buffer_rebuild_request(request)
		return
	var render_control: RenderControl = _resolve_render_control()
	if render_control != null:
		render_control.enqueue_render_request(request)
## 处理快照应用请求：重建 MatchSlot → 静默应用快照 → 重放缓冲；任一步失败则中止并请求重发
## @side_effect
func _apply_snapshot_request(snapshot_request: RenderRequest.SnapshotApply) -> void:
	var snapshot: Variant = SnapshotSerializerScript.deserialize(snapshot_request.payload)
	if not _is_snapshot_current(snapshot):
		return
	var control_view_switch: bool = _pending_control_view_switch
	if control_view_switch:
		_pending_control_view_switch = false
		if _resolve_render_control() == null:
			abort_match_rebuild()
			_request_snapshot_resend()
			return
	if not control_view_switch:
		begin_match_rebuild()
		if rebuild_match_slot() == null:
			abort_match_rebuild()
			_request_snapshot_resend()
			return
	if not _apply_decoded_snapshot(snapshot):
		abort_match_rebuild()
		_request_snapshot_resend()
		return
	finish_match_rebuild()
## 缓存重建期增量：丢弃已被快照覆盖或重复的包，超上限中止重建并请求重发快照（snapshot_resend_count 计数）
## @side_effect
func _buffer_rebuild_request(request: RenderRequest) -> void:
	if _rebuild_snapshot != null and request.render_seq <= int(_rebuild_snapshot.render_seq):
		return
	if _rebuild_buffer_seqs.has(request.render_seq):
		return
	if _rebuild_buffer.size() >= REBUILD_BUFFER_LIMIT:
		abort_match_rebuild()
		_request_snapshot_resend()
		return
	_rebuild_buffer.append(request)
	_rebuild_buffer_seqs[request.render_seq] = true
## 请求重发快照并计数（重建失败或缓冲溢出出口）
## @side_effect
func _request_snapshot_resend() -> void:
	snapshot_resend_count += 1
	request_match_snapshot()
## 取当前注册的 RenderControl（新建槽就绪后为最新实例）
## @nullable_pure
func _resolve_render_control() -> RenderControl:
	return GlobalRegistry.get_singleton(GlobalRegistry.RENDER_CONTROL_TYPE) as RenderControl
## 清空重建期状态（缓冲、去重集合与快照记录）
## @side_effect
func _clear_match_rebuild_state() -> void:
	_match_rebuild_active = false
	_pending_control_view_switch = false
	_rebuild_snapshot = null
	_rebuild_buffer.clear()
	_rebuild_buffer_seqs.clear()
## 收到传输层 user-pack 通道的本地变化通知：转发给房间外壳
## @signal_listener
func _on_user_pack_received(pack: TransPack) -> void:
	user_pack_changed.emit(pack)
## 广播单个用户级属性包（经传输层 UserPack 通道；只允许服务器下发）
## @side_effect
func _broadcast_user_pack(pack: Variant) -> void:
	if pack == null or room_state == null:
		return
	GlobalTransport.transport.send_user_pack(0, pack)
## 向指定用户补发当前全部房间成员的用户级属性包（握手应答后的延迟入口）
## @side_effect
func _send_user_packs_to_user(user_id: int) -> void:
	if _closing or _mode != LaunchContext.Mode.CREATE or room_state == null:
		return
	if not RoomRulesScript.has_member(room_state, user_id):
		return
	var peer_id: int = GlobalTransport.security_manager.get_peer_id_by_user(user_id)
	if peer_id <= 1:
		return
	var member_ids: Array[int] = []
	for raw_user_id: int in GlobalTransport.user_manager.users.keys():
		if RoomRulesScript.has_member(room_state, raw_user_id):
			member_ids.append(raw_user_id)
	for member_id: int in member_ids:
		var pack: Variant = GlobalTransport.transport.get_user_pack(member_id)
		if pack != null:
			GlobalTransport.transport.send_user_pack(peer_id, pack)
## 同步昵称到用户管理器（昵称唯一权威；不广播房间态）
## @side_effect
func _apply_nickname(user_id: int, nickname: String) -> void:
	GlobalTransport.user_manager.set_user_name(user_id, nickname.strip_edges())
## 广播房间态：修订号递增，先登记本地已见修订避免重复派发
## @side_effect
func _broadcast_state() -> void:
	if room_state == null:
		return
	room_state.state_revision = int(room_state.state_revision) + 1
	_last_state_revision = int(room_state.state_revision)
	var data: PackedByteArray = RoomProtocolSerializerScript.serialize(room_state)
	GlobalTransport.rpc_id(0, &"receive_room_state", data)
	room_state_changed.emit(room_state)
	_sync_viewer_player_id()
## 房主建房前预检服务端卡牌模板资源是否齐备
## @pure
func _precheck_server_cards() -> StringName:
	if _get_registered_card_keys().is_empty():
		return &"server_cards_missing"
	return &""
## 取服务端已登记卡牌模板键（优先测试接缝，否则读 GlobalConfig 资源包 [cards]）
## @pure
func _get_registered_card_keys() -> PackedStringArray:
	if deck_card_keys_provider.is_valid():
		return deck_card_keys_provider.call() as PackedStringArray
	return GlobalConfig.get_existing_resource_keys(&"cards")
## 初始化房间牌库目录（建房时调用，不做载入中广播）
## @side_effect
func _initialize_deck_catalog() -> void:
	if _mode != LaunchContext.Mode.CREATE:
		return
	if room_state == null:
		return
	if _deck_store == null:
		_deck_store = DeckStoreScript.new()
	_deck_store.load_all()
	room_state.deck_catalog_entries = _deck_store.build_catalog_entries(_get_registered_card_keys())
	room_state.deck_catalog_revision = int(room_state.deck_catalog_revision) + 1
	room_state.deck_catalog_loading = false
## 重新扫盘刷新牌库目录；先广播载入中，完成后复位并广播
## @side_effect
func _reload_deck_catalog(announce_loading: bool, reload_global_config: bool = false) -> void:
	if _refreshing_deck_catalog:
		return
	if _mode != LaunchContext.Mode.CREATE:
		return
	if room_state == null:
		return
	_refreshing_deck_catalog = true
	if announce_loading:
		room_state.deck_catalog_loading = true
		_broadcast_state()
	if reload_global_config:
		GlobalConfig.reload_resource_packs()
		GlobalConfig.reload_config_tables()
	if _deck_store == null:
		_deck_store = DeckStoreScript.new()
	_deck_store.load_all()
	room_state.deck_catalog_entries = _deck_store.build_catalog_entries(_get_registered_card_keys())
	room_state.deck_catalog_revision = int(room_state.deck_catalog_revision) + 1
	if not is_match_active():
		RoomRulesScript.clear_non_host_ready(room_state)
	room_state.deck_catalog_loading = false
	_refreshing_deck_catalog = false
	if announce_loading:
		_broadcast_state()
## 资源热重载信号回调：对局进行中不改动在局状态，否则刷新目录
## @side_effect
func _on_global_resources_reloaded() -> void:
	if _mode != LaunchContext.Mode.CREATE:
		return
	if room_state == null:
		return
	if _refreshing_deck_catalog:
		return
	if is_match_active():
		return
	_reload_deck_catalog(true, false)
## 处理手动重新扫盘请求（仅房主、非对局中）
## @side_effect
func _process_rescan_deck_catalog(sender_user_id: int) -> StringName:
	if room_state == null:
		return &"room_not_ready"
	if sender_user_id != int(room_state.host_user_id):
		return &"not_host"
	if is_match_active():
		return &"match_active"
	_reload_deck_catalog(true, true)
	return &""
## 开局前复核服务端系统资源；[player_data] 角色能力校验入口预留给 M5-1
## @pure
func _self_check_server_resources_for_start() -> StringName:
	if _get_registered_card_keys().is_empty():
		return &"server_cards_missing"
	for entry: DeckCatalogEntryData in room_state.deck_catalog_entries:
		if entry != null and bool(entry.valid):
			return &""
	return &"deck_catalog_unavailable"
## 处理牌库文本临时补发请求（仅房间成员可发，仅取权威目录存在的卡键）
## @side_effect
func _process_request_deck_text(sender_user_id: int, request: Variant) -> StringName:
	if room_state == null:
		return &"room_not_ready"
	if not RoomRulesScript.has_member(room_state, sender_user_id):
		return &"not_member"
	var payload: Variant = _build_deck_text_payload(request.card_keys)
	_send_deck_text(sender_user_id, payload)
	return &""
## 按请求卡键构造纯文本补发包：去重、限上限、仅目录内卡键；缺译文时卡名回落键名、描述回落空串
## @pure
func _build_deck_text_payload(requested_keys: PackedStringArray) -> Variant:
	var payload: Variant = DeckTextDataScript.new()
	var seen: Dictionary[StringName, bool] = {}
	var catalog_keys: Dictionary[StringName, bool] = {}
	for entry: DeckCatalogEntryData in room_state.deck_catalog_entries:
		if entry == null:
			continue
		for raw_key: String in entry.card_keys:
			catalog_keys[StringName(raw_key)] = true
	for raw_key: String in requested_keys:
		if payload.card_keys.size() >= MAX_DECK_TEXT_REQUEST_KEYS:
			break
		var key_name: StringName = StringName(raw_key)
		if seen.has(key_name):
			continue
		if not catalog_keys.has(key_name):
			continue
		seen[key_name] = true
		var card_key_text: String = String(key_name)
		var name_text: String = String(GlobalConfig.get_translation(key_name))
		if name_text.is_empty() or name_text == card_key_text:
			name_text = card_key_text
		var description_key_text: String = card_key_text + "_DES"
		var description_text: String = String(GlobalConfig.get_translation(StringName(description_key_text)))
		if description_text == description_key_text:
			description_text = ""
		payload.card_keys.append(card_key_text)
		payload.names.append(name_text)
		payload.descriptions.append(description_text)
	return payload
## 向目标用户发送牌库文本补发包（本机直通、远端单播）
## @side_effect
func _send_deck_text(target_user_id: int, payload: Variant) -> void:
	if target_user_id == self_user_id:
		_deliver_deck_text(payload)
		return
	var peer_id: int = GlobalTransport.security_manager.get_peer_id_by_user(target_user_id)
	if peer_id <= 0:
		return
	var data: PackedByteArray = RoomProtocolSerializerScript.serialize(payload)
	GlobalTransport.rpc_id(peer_id, &"receive_deck_text", data)
## 交付牌库文本补发包：按卡键合并缓存（仅内存）并发出信号
## @side_effect
func _deliver_deck_text(deck_text: Variant) -> void:
	last_deck_text = deck_text
	var item_count: int = mini(int(deck_text.card_keys.size()), mini(int(deck_text.names.size()), int(deck_text.descriptions.size())))
	for index: int in range(item_count):
		var key_name: StringName = StringName(String(deck_text.card_keys[index]))
		_deck_text_names[key_name] = String(deck_text.names[index])
		_deck_text_descriptions[key_name] = String(deck_text.descriptions[index])
	deck_text_received.emit(deck_text)
## 清空会话内牌库文本缓存
## @side_effect
func _clear_deck_text_cache() -> void:
	_deck_text_names.clear()
	_deck_text_descriptions.clear()
	last_deck_text = null

## 向指定用户发送通知（本端直接派发，远端经 RPC）
## @side_effect
func _send_notice(target_user_id: int, kind: StringName, error_code: StringName, text: String) -> void:
	var notice: Variant = RoomNoticeDataScript.new()
	notice.kind = kind
	notice.user_id = self_user_id
	notice.target_user_id = target_user_id
	notice.error_code = error_code
	notice.text = text
	if target_user_id == self_user_id:
		_deliver_notice(notice)
		return
	var peer_id: int = GlobalTransport.security_manager.get_peer_id_by_user(target_user_id)
	if peer_id <= 0:
		return
	var data: PackedByteArray = RoomProtocolSerializerScript.serialize(notice)
	GlobalTransport.rpc_id(peer_id, &"receive_room_notice", data)
## 派发通知：踢出则关闭回菜单，其余作为操作提示
## @side_effect
func _deliver_notice(notice: Variant) -> void:
	var target_id: int = int(notice.target_user_id)
	if target_id != 0 and target_id != self_user_id:
		return
	if notice.kind == NOTICE_KIND_AGENT_HOSTING_STARTED:
		agent_hosting_notified.emit()
		return
	last_notice_code = notice.error_code
	last_notice_text = notice.text if not notice.text.is_empty() else describe_request_error(notice.error_code)
	if notice.kind == &"kicked":
		_close_by_kick()
		return
	room_notice_shown.emit(last_notice_code, last_notice_text)
## 被房主踢出：关闭连接并回主菜单
## @side_effect
func _close_by_kick() -> void:
	if _closing:
		return
	_closing = true
	_clear_deck_text_cache()
	_disconnect_network_signals()
	last_error_code = &"kicked"
	last_error_text = describe_reason(&"kicked")
	GlobalTransport.transport.close()
	room_closed.emit(&"kicked")
## 成对连接网络管理器信号
## @side_effect
func _connect_signal(signal_ref: Signal, callback: Callable) -> void:
	if not signal_ref.is_connected(callback):
		signal_ref.connect(callback)
## 成对断开全部网络管理器信号
## @side_effect
func _disconnect_network_signals() -> void:
	var manager: NetworkManager = GlobalTransport.network_manager
	var security: SecurityManager = GlobalTransport.security_manager
	if security != null:
		if security.session_established.is_connected(_on_session_established):
			security.session_established.disconnect(_on_session_established)
		if security.peer_bound.is_connected(_on_peer_bound):
			security.peer_bound.disconnect(_on_peer_bound)
		if security.peer_unbound.is_connected(_on_peer_unbound):
			security.peer_unbound.disconnect(_on_peer_unbound)
	if manager == null:
		return
	if manager.connection_succeeded.is_connected(_on_connection_succeeded):
		manager.connection_succeeded.disconnect(_on_connection_succeeded)
	if manager.connection_failed.is_connected(_on_connection_failed):
		manager.connection_failed.disconnect(_on_connection_failed)
	if manager.connection_closed.is_connected(_on_connection_closed):
		manager.connection_closed.disconnect(_on_connection_closed)
