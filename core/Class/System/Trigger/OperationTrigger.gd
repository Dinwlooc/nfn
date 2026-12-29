extends SystemTrigger
class_name OperationTrigger

## 构造：接管系统并连接操作请求信号
func _init(system: System) -> void:
	super._init(system)
	_system.transport.operation_request_received.connect(_system.operation_handler.handle_request)
	_system.command_bus.request_set_responsive_players.connect(_system.operation_handler.set_responsive_players)
	_system.operation_handler.operation_validated.connect(_on_operation_validated)
	_system.operation_handler.permissions_updated.connect(_on_permissions_updated)
	_system.operation_handler.is_player_dead = _is_player_dead
	_system.game_state.player_manager.player_added.connect(_on_player_added)
## @signal_listener 玩家添加时更新映射
func _on_player_added(player: Player) -> void:
	_system.operation_handler.update_verification_mapping(player.peer_id, player.get_id())
## @signal_listener 操作验证通过后交由阶段管理器处理
func _on_operation_validated(request: OperationRequest) -> void:
	_system.game_state.stage_manager.handle_validated_request(request, _system.game_state, _system.command_bus)
## @signal_listener 响应权更新后为死亡玩家自动提交放弃响应（死亡实例作为场外玩家留在玩家管理器查表中）
func _on_permissions_updated(responsive_player_ids: PackedInt32Array) -> void:
	for player_id: int in responsive_player_ids:
		if not _is_player_dead(player_id):
			continue
		var abandon_request: OperationRequest = OperationRequest.AbandonResponse.new(player_id).use_npc_peer_id()
		_system.transport.submit_local_operation_request(abandon_request)
## 玩家死亡判定：玩家管理器保留已死亡玩家实例（场外玩家）
## @pure
func _is_player_dead(player_id: int) -> bool:
	var player: Player = _system.game_state.player_manager.get_player_by_id(player_id)
	return player != null and player.is_dead
##
func disconnect_all() -> void:
	_system.transport.operation_request_received.disconnect(_system.operation_handler.handle_request)
	_system.command_bus.request_set_responsive_players.disconnect(_system.operation_handler.set_responsive_players)
	_system.operation_handler.operation_validated.disconnect(_on_operation_validated)
	_system.operation_handler.permissions_updated.disconnect(_on_permissions_updated)
	_system.operation_handler.is_player_dead = Callable()
	_system.game_state.player_manager.player_added.disconnect(_on_player_added)
