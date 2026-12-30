## 托管判定触发器：依据通用阶段状态（主阶段栈位、首次进入/恢复进入、进入代次）与阶段超时信号，在外部判定主阶段挂机并请求托管。
extends SystemTrigger
class_name AgentHostingTrigger

## 主阶段类型名
const MAIN_STAGE_NAME: StringName = &"Main"
## 已受理人类操作累计次数（玩家 id → 次数）
var _human_action_counts: Dictionary[int, int] = {}
## 主阶段首次进入时的基线（玩家 id → [entry_serial, 人类操作计数]）
var _entry_baselines: Dictionary[int, Array] = {}

## 构造：连接通用阶段进入/超时信号与人类操作受理信号
func _init(system: System) -> void:
	super._init(system)
	var stage_manager: StageManager = system.game_state.stage_manager
	stage_manager.stage_entered.connect(_on_stage_entered)
	stage_manager.stage_timed_out.connect(_on_stage_timed_out)
	system.operation_handler.human_action_accepted.connect(_on_human_action_accepted)
## 阶段首次进入：主阶段栈位的主阶段首次进入时记录当前玩家人类操作计数基线
## @signal_listener
func _on_stage_entered(stage: Stage) -> void:
	if stage.is_temporary() or stage.stage_name != MAIN_STAGE_NAME or stage.entry_mode != Stage.EntryMode.ENTER:
		return
	var player_id: int = _system.game_state.stage_manager.current_player_id
	_entry_baselines[player_id] = [stage.entry_serial, _human_action_counts.get(player_id, 0)]
## 人类操作受理：累计该玩家操作计数（与进入基线对比判本阶段是否已操作）
## @signal_listener
func _on_human_action_accepted(player_id: int, _operation_name: StringName) -> void:
	_human_action_counts[player_id] = _human_action_counts.get(player_id, 0) + 1
## 阶段超时：主阶段栈位、首次进入窗口、基线匹配且本窗口无已受理人类操作时请求转服务器 Agent 托管
## @signal_listener
func _on_stage_timed_out(stage: Stage) -> void:
	if stage.is_temporary() or stage.stage_name != MAIN_STAGE_NAME or stage.entry_mode != Stage.EntryMode.ENTER:
		return
	var player_id: int = _system.game_state.stage_manager.current_player_id
	if not _entry_baselines.has(player_id):
		return
	var baseline: Array = _entry_baselines[player_id]
	if int(baseline[0]) != stage.entry_serial:
		return
	var player: Player = _system.game_state.player_manager.get_player_by_id(player_id)
	if player == null or player.is_dead:
		return
	if _human_action_counts.get(player_id, 0) != int(baseline[1]):
		return
	if _system.has_agent_for_player(player_id):
		return
	_system.request_agent_hosting(player_id, &"idle_timeout")
## 断开本触发器部署的全部连接
func disconnect_all() -> void:
	var stage_manager: StageManager = _system.game_state.stage_manager
	if stage_manager.stage_entered.is_connected(_on_stage_entered):
		stage_manager.stage_entered.disconnect(_on_stage_entered)
	if stage_manager.stage_timed_out.is_connected(_on_stage_timed_out):
		stage_manager.stage_timed_out.disconnect(_on_stage_timed_out)
	if _system.operation_handler.human_action_accepted.is_connected(_on_human_action_accepted):
		_system.operation_handler.human_action_accepted.disconnect(_on_human_action_accepted)
