## 全局游戏状态，聚合所有逻辑层数据和子管理器。
extends RefCounted
class_name GameState

## 卡牌管理器
var cardsmanager := CardsManager.new()
## 玩家管理器
var player_manager := PlayersManager.new()
## 游戏计时器
var timer: GameTimer
## 在线用户表：用户 id → 用户
var users: Dictionary[int, User]
## 命令堆栈是否正在处理中
@warning_ignore("unused_private_class_variable")  ## 由 CommandTrigger 与 System 跨类读写，类内不引用
var _process_active := false
## 阶段管理器
var stage_manager: StageManager = StageManager.new()
## 区域注册表统一管理器
var area_registry: AreaManager = AreaManager.new()
## Buff 管理器：唯一持有 Buff 运行时实例
var buff_manager: BuffManager = BuffManager.new()
## 命令上下文堆栈。命令可以在其他命令的执行中途入栈，故尾部仅代表在当前的修饰下，下一轮调用时将被执行的命令。
var command_context_stack: Array[CommandContext] = []
## 公共玩家 id：表示非专有阶段（如主阶段）或公开临时阶段的归属
const PUBLIC_PLAYER_ID: int = 1
## 本局 match_id（由 System 在开局时从会话网关冻结写入，局内不变）
var match_id: int = 0
## 是否已绑定过至少一局 match_id（用于跨局单调约束）
var _match_id_initialized: bool = false
## 当前对局终局结果（null 表示未进入 SETTLING）
var match_result: MatchResult = null
## 本局参战玩家 id → 初始 team_id 名册（含阵亡，用于结算获胜阵营全员）
var participant_team_ids: Dictionary[int, int] = {}
## 当前对局是否处于终局结算态
## @pure
func is_settling() -> bool:
	return match_result != null
## 开局绑定/冻结本局 match_id：局内（阶段未结束）拒绝改写；跨局要求新值严格大于旧值
## @side_effect
func lock_match_id(new_match_id: int) -> bool:
	if stage_manager.get_current_stage_enum() != -1:
		return false
	if _match_id_initialized and new_match_id <= match_id:
		return false
	match_id = new_match_id
	_match_id_initialized = true
	return true
# 命令信号已移至 CommandBus
## 所有命令处理完毕
## @emitter
signal all_commands_completed(game_state: GameState)
## 加载卡牌并将所有牌置入牌堆
func load_cards() -> void:
	var drawing: AreaDrawing = area_registry.get_drawing_area()
	drawing.cards_add(cardsmanager.load_all_cards())
	drawing.shuffle_card_pool()
## 获取当前主阶段名
func get_main_stage_name() -> StringName:
	return stage_manager.current_main_stage_name
## 获取所有临时阶段
func get_temp_stage() -> Array[Stage]:
	var stages: Array[Stage] = []
	for stage in stage_manager.temp_stage_stack:
		stages.append(stage)
	var cur = stage_manager.current_stage
	if cur and cur.is_temporary():
		stages.append(cur)
	return stages
## 获取当前活动阶段名
func get_current_active_stage_name() -> StringName:
	var cur = stage_manager.current_stage
	if cur:
		return cur.stage_name
	return &""
## 通过玩家ID获取玩家实例
func get_player_by_id(player_id: int) -> Player:
	if not player_manager:
		return null
	return player_manager.get_player_by_id(player_id)

## 批量按玩家 id 取玩家实例
func get_players_by_ids(players_ids: PackedInt32Array) -> Array[Player]:
	if not player_manager:
		return []
	return player_manager.get_players_by_ids(players_ids)
## 通过卡牌ID获取卡牌实例
func get_card_by_id(card_id: int) -> Card:
	if not cardsmanager:
		return null
	return cardsmanager.get_card_by_id(card_id)
## 通过座位索引获取玩家实例
func get_player_by_seat(seat_index: int) -> Player:
	if not player_manager:
		return null
	return player_manager.get_player_by_seat(seat_index)
## 通过用户ID获取用户实例
func get_user_by_id(user_id: int) -> User:
	return users.get(user_id)
## 获取指定玩家的手牌区域（委托给 area_registry）
func get_hand_area(player_id: int) -> AreaHand:
	return area_registry.get_hand_area(player_id)
## 获取指定玩家的守区（委托给 area_registry）
func get_defense_area(player_id: int) -> AreaDefence:
	return area_registry.get_defense_area(player_id)
## 获取指定玩家的技能区域（委托给 area_registry）
func get_ability_area(player_id: int) -> AreaAbility:
	return area_registry.get_ability_area(player_id)
## 获取公共中央区（便捷方法）
func get_center_area() -> AreaCenter:
	return area_registry.get_center_area()
## 获取公共牌堆区（便捷方法）
func get_drawing_area() -> AreaDrawing:
	return area_registry.get_drawing_area()
## 获取公共弃牌堆区（便捷方法）
func get_discard_area() -> AreaDiscard:
	return area_registry.get_discard_area()
## 压入命令上下文到堆栈尾部
func push_command_context(context: CommandContext) -> void:
	command_context_stack.push_back(context)
## 弹出命令上下文从堆栈尾部（不做检查）
func pop_command_context() -> void:
	if not command_context_stack.is_empty():
		command_context_stack.pop_back()
