extends GameStateTrigger
class_name PlayerTrigger

## 构造：连接玩家添加与回合结束信号
func _init(game_state: GameState, command_bus: CommandBus) -> void:
	super._init(game_state, command_bus)
	_game_state.player_manager.player_added.connect(_on_player_added)
	_game_state.stage_manager.round_ended.connect(_on_round_ended)
	_game_state.all_commands_completed.connect(_on_all_commands_completed)
	_setup_mediator_connections()
## 部署中介连接：player_added → area_registry.create_areas_for_player
## @signal_mediator
func _setup_mediator_connections() -> void:
	_game_state.player_manager.player_added.connect(
		_game_state.area_registry.create_areas_for_player,
		CONNECT_REFERENCE_COUNTED
	)
## 玩家添加时连接三侧战意增长信号
## @signal_listener
func _on_player_added(player: Player) -> void:
	GlobalConsole._print(["System: 新玩家加入,id:", player.get_id(), "，peer_id:", player.peer_id])
	player.morale_attack_increased.connect(_on_morale_attack_increased)
	player.morale_defense_increased.connect(_on_morale_defense_increased)
	player.morale_neutral_increased.connect(_on_morale_neutral_increased)
## 回合结束时尝试升级所有玩家
## @signal_listener
func _on_round_ended() -> void:
	for player: Player in _game_state.player_manager.players:
		_try_upgrade_player(player)
## 尝试对单个玩家执行战意升级：总战意 = 攻 + 无类型 + 防，无等级上限（>=4 沿用阈值 18）。
## @internal
func _try_upgrade_player(player: Player) -> void:
	var total_morale: int = player.morale_attack + player.morale_neutral + player.morale_defense
	var current_level: int = player.morale_level
	var required: int = Player.get_morale_upgrade_requirement(current_level)
	if required <= 0 or total_morale < required:
		return
	var new_level: int = current_level + 1
	player.set_morale_level(new_level)
	player.clear_morale()
	_apply_morale_bonus(player, new_level)
	_draw_one_card(player)
	_handle_ability_selection(player, new_level)
	RuleTrans.send_player_delta_updates([player])
## 应用升级固定加成（仅 1/2/3 级有属性加成，4 级及以上为空）。
## @internal
func _apply_morale_bonus(player: Player, level: int) -> void:
	match level:
		1:
			player.attributeModifiers.add_modifier(&"init_AP", AttributeModifiers.TYPE_BASE_ADD, &"morale_ap_bonus", 1.0)
		2:
			player.attributeModifiers.add_modifier(&"hand_limit", AttributeModifiers.TYPE_FINAL_ADD, &"morale_hand_limit_bonus", 1.0)
		3:
			player.attributeModifiers.add_modifier(&"draw_cards_count", AttributeModifiers.TYPE_BASE_ADD, &"morale_draw_bonus", 1.0)
		_:
			pass
## 升级抽一张牌。
## @internal
func _draw_one_card(player: Player) -> void:
	var draw_cmd: DrawCardsCommand = DrawCardsCommand.new(player, 1)
	_command_bus.queue_behavior(draw_cmd)
## 能力选择钩子（预留）。
## @hook
func _handle_ability_selection(_player: Player, _new_level: int) -> void:
	pass
## 攻击战意增长回调。
## @signal_listener
func _on_morale_attack_increased(amount: int, player: Player) -> void:
	_charge_special_cards(player, &"attack", amount)
## 防御战意增长回调。
## @signal_listener
func _on_morale_defense_increased(amount: int, player: Player) -> void:
	_charge_special_cards(player, &"defense", amount)
## 无类型战意增长回调。
## @signal_listener
func _on_morale_neutral_increased(amount: int, player: Player) -> void:
	_charge_special_cards(player, &"neutral", amount)
## 特殊牌充能入口。
## @internal
func _charge_special_cards(player: Player, _morale_type: StringName, base_amount: int) -> void:
	var _charge_amount: int = player.get_charge_amount(base_amount)
	# TODO: 获取玩家拥有的特殊牌列表，筛选类型匹配的牌，调用其充能方法。
## 所有命令完成，检查濒死。
## @signal_listener
func _on_all_commands_completed(game_state: GameState) -> void:
	if game_state.match_result != null:
		return
	if _is_in_dying_stage(game_state):
		return
	var start_seat: int = _get_current_player_seat_index(game_state)
	if start_seat == -1:
		return
	var players: Array[Player] = game_state.player_manager.get_seated_players()
	var n: int = players.size()
	if n == 0:
		return
	for i in range(n):
		var idx: int = (start_seat + i) % n
		var player: Player = players[idx]
		if player.HP <= 0:
			_enter_dying_stage(game_state, player)
			return
## 当前是否处于濒死阶段。
## @pure
func _is_in_dying_stage(game_state: GameState) -> bool:
	var stage: Stage = game_state.stage_manager.current_stage
	return stage != null and stage.stage_name == &"Dying"
## 取当前行动玩家座位索引。
## @pure
func _get_current_player_seat_index(game_state: GameState) -> int:
	var cur_player_id: int = game_state.stage_manager.current_player_id
	if cur_player_id == 0:
		return -1
	var player: Player = game_state.player_manager.get_player_by_id(cur_player_id)
	return player.seat_index if player else -1
## 排队进入濒死阶段命令。
## @internal
func _enter_dying_stage(_game_state_overriding: GameState, dying_player: Player) -> void:
	var request_cmd: DyingStageRequestCommand = DyingStageRequestCommand.new(dying_player)
	_command_bus.queue_behavior(request_cmd)
## 断开全部信号连接。
## @signal_listener
func disconnect_all() -> void:
	_game_state.player_manager.player_added.disconnect(_on_player_added)
	_game_state.stage_manager.round_ended.disconnect(_on_round_ended)
	_game_state.all_commands_completed.disconnect(_on_all_commands_completed)
	_game_state.player_manager.player_added.disconnect(_game_state.area_registry.create_areas_for_player)
	for player: Player in _game_state.player_manager.players:
		player.morale_attack_increased.disconnect(_on_morale_attack_increased)
		player.morale_defense_increased.disconnect(_on_morale_defense_increased)
		player.morale_neutral_increased.disconnect(_on_morale_neutral_increased)
