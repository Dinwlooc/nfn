## Buff 实验室交互沙盒：按步骤发出实际命令并回读 Buff 与命令修饰器效果。
extends RefCounted

## 编排步骤类型
enum StepKind { APPLY_BUFF, DRAW, PLAY_FIRST, DISCARD_FIRST, DISPEL_BUFF }
## 步骤类型显示名
const STEP_NAMES: Array[String] = ["施加玩家 Buff", "抽牌", "出牌（手牌首张）", "弃牌（手牌首张）", "驱散玩家 Buff"]
## 玩家显示名
const PLAYER_NAMES: Array[String] = ["玩家A", "玩家B"]
## 可施加或移除的玩家 Buff 键
const BUFF_KEYS: Array[StringName] = [&"burn"]
## 初始牌堆张数
const INITIAL_DECK_SIZE: int = 6
## 命令栈推进上限
const MAX_COMMAND_STEPS: int = 300

## 单条编排步骤：命令类型与参数
class Step extends RefCounted:
	var kind: int = StepKind.APPLY_BUFF
	var player_index: int = 0
	var buff_key: StringName = &"burn"
	var amount: int = 1
	func _init(p_kind: int = StepKind.APPLY_BUFF, p_player_index: int = 0, p_buff_key: StringName = &"burn", p_amount: int = 1) -> void:
		kind = p_kind
		player_index = p_player_index
		buff_key = p_buff_key
		amount = p_amount

#==状态==
## 对局状态
var state: GameState = null
## 命令总线
var bus: CommandBus = null
## 命令处理器
var processor: CommandProcessor = null
## 修饰器管理器
var modifier_manager: ModifierManager = null
## 沙盒玩家列表
var players: Array[Player] = []
## 沙盒卡牌列表
var cards: Array[Card] = []
## 已编排步骤
var _steps: Array[Step] = []
## 单步实际命令记录
var _command_records: PackedStringArray = PackedStringArray()
## 本轮已记录命令对象，避免多阶段重复记名
var _seen_commands: Dictionary[int, bool] = {}

#==编排==
## 追加一条步骤
## @side_effect
func add_step(kind: int, player_index: int, buff_key: StringName, amount: int) -> void:
	_steps.append(Step.new(kind, clampi(player_index, 0, PLAYER_NAMES.size() - 1), buff_key, maxi(amount, 1)))

## 清空步骤序列
## @side_effect
func clear_steps() -> void:
	_steps.clear()

## 删除指定下标步骤
## @side_effect
func remove_step(index: int) -> void:
	if index < 0 or index >= _steps.size():
		return
	_steps.remove_at(index)

## 移动步骤：delta 为负上移，为正下移
## @side_effect
func move_step(index: int, delta: int) -> void:
	var target: int = index + delta
	if index < 0 or index >= _steps.size() or target < 0 or target >= _steps.size():
		return
	var step: Step = _steps[index]
	_steps[index] = _steps[target]
	_steps[target] = step

## 步骤总数
## @pure
func step_count() -> int:
	return _steps.size()

## 步骤显示标签；越界返回空串
func get_step_label(index: int) -> String:
	if index < 0 or index >= _steps.size():
		return ""
	return step_label(_steps[index])

## 翻译键转显示文本；缺失时返回键本身
static func localized(key: StringName) -> String:
	return GlobalConfig.get_translation(key)

## Buff 键显示名（翻译键 nfn:buff_*）
static func buff_label(buff_key: StringName) -> String:
	return localized(StringName("nfn:buff_%s" % String(buff_key)))
## 重置沙盒状态：新建对局状态、双玩家与牌堆
## @side_effect
func reset() -> void:
	_command_records = PackedStringArray()
	_seen_commands.clear()
	state = GameState.new()
	bus = CommandBus.new()
	processor = CommandProcessor.new(state)
	modifier_manager = ModifierManager.new()
	bus.new_behavior.connect(processor.queue_behavior)
	processor.command_processing.connect(_on_command_processing)
	players = []
	cards = []
	var player_a: Player = state.player_manager.add_player(-1)
	var player_b: Player = state.player_manager.add_player(-1)
	state.area_registry.create_areas_for_player(player_a)
	state.area_registry.create_areas_for_player(player_b)
	players.append(player_a)
	players.append(player_b)
	var card_data: CardData = load("res://resource/default/data/Card/default_ignite_strike.tres") as CardData
	for index: int in range(INITIAL_DECK_SIZE):
		var card: Card = Card.new(card_data)
		card.set_id(index + 1)
		card.set_player(player_a)
		cards.append(card)
	state.get_drawing_area().cards_add(cards)

## 运行当前编排：重置状态后依次发出步骤对应的实际命令并回读
## @side_effect
func run() -> PackedStringArray:
	reset()
	var output: PackedStringArray = PackedStringArray()
	output.append("初始状态")
	output.append(format_state())
	for index: int in _steps.size():
		var step: Step = _steps[index]
		_command_records = PackedStringArray()
		_seen_commands.clear()
		var accepted: bool = _execute_step(step)
		_drain_processor()
		output.append("")
		output.append("步骤 %d：%s" % [index + 1, step_label(step)])
		if not accepted:
			output.append("  命令未发出（前置条件不足）")
		var command_text: String = "无" if _command_records.is_empty() else " → ".join(_command_records)
		output.append("  实际命令：%s" % command_text)
		output.append(format_state())
	return output

## 当前状态回读文本
func format_state() -> String:
	if state == null:
		return "状态未初始化"
	var lines: PackedStringArray = PackedStringArray()
	for index: int in players.size():
		var player: Player = players[index]
		lines.append("%s：生命 %d；状态：%s" % [PLAYER_NAMES[index], player.HP, _format_buffs(player)])
	lines.append("牌堆：%d 张" % state.get_drawing_area().card_count())
	for index: int in players.size():
		var hand: Area = state.get_hand_area(players[index].get_id())
		lines.append("%s手牌：%s" % [PLAYER_NAMES[index], _format_area(hand)])
	for index: int in players.size():
		var defense: Area = state.get_defense_area(players[index].get_id())
		lines.append("%s守区：%s" % [PLAYER_NAMES[index], _format_area(defense)])
	lines.append("弃牌堆：%s" % _format_area(state.get_discard_area()))
	return "\n".join(lines)

#==步骤执行==
## 按步骤类型分发到具体命令
func _execute_step(step: Step) -> bool:
	match step.kind:
		StepKind.APPLY_BUFF:
			return _execute_apply_buff(step)
		StepKind.DRAW:
			return _execute_draw(step)
		StepKind.PLAY_FIRST:
			return _execute_play_first(step)
		StepKind.DISCARD_FIRST:
			return _execute_discard_first(step)
		StepKind.DISPEL_BUFF:
			return _execute_dispel_buff(step)
	return false

## 发起施加 Buff 命令
func _execute_apply_buff(step: Step) -> bool:
	var target: Player = player_at(step.player_index)
	var buff_data: BuffData = GlobalConfig.load_resource(&"buffs", step.buff_key) as BuffData
	if target == null or buff_data == null:
		return false
	var command: BuffCommand = BuffApi.build_apply_buff(target, buff_data, maxi(step.amount, 1), null, players[0])
	bus.queue_behavior(command)
	return true

## 发起抽牌命令
func _execute_draw(step: Step) -> bool:
	var player: Player = player_at(step.player_index)
	if player == null:
		return false
	bus.queue_behavior(DrawCardsCommand.new(player, maxi(step.amount, 1)))
	return true

## 发起出牌命令：取该玩家手牌首张，目标为对方守区
func _execute_play_first(step: Step) -> bool:
	var player: Player = player_at(step.player_index)
	if player == null:
		return false
	var hand_cards: Array[Card] = state.get_hand_area(player.get_id()).get_all_cards()
	if hand_cards.is_empty():
		return false
	var target: Player = player_at(1 - clampi(step.player_index, 0, PLAYER_NAMES.size() - 1))
	if target == null:
		return false
	var card_ids: PackedInt32Array = PackedInt32Array([hand_cards[0].get_id()])
	bus.queue_behavior(PlayCardsCommand.new(player, card_ids, target.get_id(), PlayCardsCommand.Context.TargetAreaType.PLAYER_DEF))
	return true

## 发起弃牌命令：取该玩家手牌首张
func _execute_discard_first(step: Step) -> bool:
	var player: Player = player_at(step.player_index)
	if player == null:
		return false
	var hand_cards: Array[Card] = state.get_hand_area(player.get_id()).get_all_cards()
	if hand_cards.is_empty():
		return false
	var card_ids: PackedInt32Array = PackedInt32Array([hand_cards[0].get_id()])
	bus.queue_behavior(DiscardCardsCommand.new(player, card_ids))
	return true

## 发起驱散 Buff 命令
func _execute_dispel_buff(step: Step) -> bool:
	var target: Player = player_at(step.player_index)
	if target == null:
		return false
	bus.queue_behavior(BuffApi.build_dispel_buff(target, step.buff_key))
	return true

## 推进命令栈直到清空
func _drain_processor() -> void:
	var guard: int = 0
	while not processor.behavior_stack.is_empty() and guard < MAX_COMMAND_STEPS:
		processor.process()
		guard += 1
	if guard >= MAX_COMMAND_STEPS:
		_command_records.append("命令栈推进超过 %d 步" % MAX_COMMAND_STEPS)

## 命令处理信号回调：先让修饰器处理，再登记首次见到的命令
## @signal_listener
func _on_command_processing(command: BehaviorCommand, sequence: int) -> void:
	if command is DrawCardsCommand:
		var draw_ctx: DrawCardsCommand.Context = command._context as DrawCardsCommand.Context
		if draw_ctx.phase == CardMoveCommand.Context.Phase.MOVE_IN:
			for drawn_card: Card in draw_ctx.get_moved_cards():
				drawn_card.set_player(draw_ctx.get_source_player())
	modifier_manager.process_modifiers(command._context, state, bus, sequence)
	var command_id: int = command.get_instance_id()
	if _seen_commands.has(command_id):
		return
	_seen_commands[command_id] = true
	_command_records.append(_describe_command(command))

#==回读格式==
## 步骤显示标签
static func step_label(step: Step) -> String:
	var player_index: int = clampi(step.player_index, 0, PLAYER_NAMES.size() - 1)
	match step.kind:
		StepKind.APPLY_BUFF:
			return "施加 %s ×%d → %s" % [buff_label(step.buff_key), maxi(step.amount, 1), PLAYER_NAMES[player_index]]
		StepKind.DRAW:
			return "抽牌 %d 张 → %s" % [maxi(step.amount, 1), PLAYER_NAMES[player_index]]
		StepKind.PLAY_FIRST:
			return "出牌手牌首张 → %s" % PLAYER_NAMES[player_index]
		StepKind.DISCARD_FIRST:
			return "弃牌手牌首张 → %s" % PLAYER_NAMES[player_index]
		StepKind.DISPEL_BUFF:
			return "驱散 %s（%s）" % [buff_label(step.buff_key), PLAYER_NAMES[player_index]]
	return "未知步骤"

## 玩家下标解析
## @nullable_pure
func player_at(index: int) -> Player:
	if index < 0 or index >= players.size():
		return null
	return players[index]

## 命令显示文本
func _describe_command(command: BehaviorCommand) -> String:
	if command is BuffCommand:
		return _describe_buff_command(command as BuffCommand)
	if command is DamageCommand:
		return _describe_damage_command(command as DamageCommand)
	if command is DrawCardsCommand:
		var draw_ctx: DrawCardsCommand.Context = command._context as DrawCardsCommand.Context
		return "抽牌：%s 抽 %d 张" % [_target_text(draw_ctx.get_source_player()), draw_ctx.draw_count]
	if command is PlayCardsCommand:
		var play_ctx: PlayCardsCommand.Context = command._context as PlayCardsCommand.Context
		var play_target: Player = state.player_manager.get_player_by_id(play_ctx.target_player_id)
		return "出牌：%s → %s守区，打出 %s" % [_target_text(play_ctx.get_source_player()), _target_text(play_target), _card_ids_text(play_ctx.card_ids)]
	if command is DiscardCardsCommand:
		var discard_ctx: DiscardCardsCommand.Context = command._context as DiscardCardsCommand.Context
		return "弃牌：%s 弃置 %s" % [_target_text(discard_ctx.get_source_player()), _card_ids_text(discard_ctx.card_ids)]
	return _script_name(command)

## BuffCommand 显示文本
func _describe_buff_command(command: BuffCommand) -> String:
	var ctx: BuffCommand.Context = command._context as BuffCommand.Context
	var buff_key: StringName = ctx.buff_key
	if ctx.buff_data != null:
		buff_key = ctx.buff_data.buff_name
	var buff_name: String = buff_label(buff_key)
	if ctx.buff_data != null:
		buff_name = _buff_display_name(ctx.buff_data)
	var target_text: String = _target_text(ctx.target_item)
	match ctx.mode:
		BuffCommand.Context.BuffMode.APPLY:
			return "施加状态：%s 获得 %s ×%d" % [target_text, buff_name, ctx.stack_count]
		BuffCommand.Context.BuffMode.OVERRIDE:
			return "覆盖状态：%s 变为 %s ×%d" % [target_text, buff_name, ctx.stack_count]
		BuffCommand.Context.BuffMode.REMOVE:
			return "扣除状态：%s 的 %s -%d" % [target_text, buff_name, ctx.stack_count]
		BuffCommand.Context.BuffMode.DISPEL:
			return "驱散状态：%s 的 %s" % [target_text, buff_name]
	return "状态操作：%s" % target_text

## DamageCommand 显示文本
func _describe_damage_command(command: DamageCommand) -> String:
	var ctx: DamageCommand.Context = command._context as DamageCommand.Context
	var details: PackedStringArray = PackedStringArray()
	if ctx.health_damage != 0:
		details.append("生命伤害 %d" % ctx.health_damage)
	if ctx.mental_damage != 0:
		details.append("精神伤害 %d" % ctx.mental_damage)
	if not ctx.damage_tags.is_empty():
		var tags: PackedStringArray = PackedStringArray()
		for tag: StringName in ctx.damage_tags:
			tags.append(_tag_name(tag))
		details.append("标签：%s" % "、".join(tags))
	var detail_text: String = "无附加效果" if details.is_empty() else "，".join(details)
	return "造成伤害：%s 受到 %s" % [_target_text(ctx.target_player), detail_text]

## 对象显示文本
func _target_text(item: Object) -> String:
	if item == null:
		return "无目标"
	if item is Player:
		var player: Player = item as Player
		var index: int = players.find(player)
		if index >= 0:
			return PLAYER_NAMES[index]
		return "玩家#%d" % player.get_id()
	if item is Card:
		var card: Card = item as Card
		return "「%s」#%d" % [_card_name(card), card.get_id()]
	if item is Item:
		return "物品#%d" % (item as Item).get_id()
	return str(item)

## 卡牌 id 列表显示文本
func _card_ids_text(ids: PackedInt32Array) -> String:
	var parts: PackedStringArray = PackedStringArray()
	for card_id: int in ids:
		var card: Card = _card_by_id(card_id)
		if card == null:
			parts.append("牌#%d" % card_id)
			continue
		parts.append("「%s」#%d" % [_card_name(card), card_id])
	if parts.is_empty():
		return "无牌"
	return "、".join(parts)

## 按 id 查沙盒卡牌
func _card_by_id(card_id: int) -> Card:
	for card: Card in cards:
		if card.get_id() == card_id:
			return card
	return null

## 未知命令取脚本文件名
static func _script_name(command: BehaviorCommand) -> String:
	var script: Script = command.get_script() as Script
	if script == null or script.resource_path.is_empty():
		return "命令"
	return script.resource_path.get_file().get_basename()

## 宿主 Buff 摘要
func _format_buffs(host: Item) -> String:
	if state == null or state.buff_manager == null or host == null:
		return "无"
	var parts: PackedStringArray = PackedStringArray()
	for buff: Buff in state.buff_manager.get_buffs(host):
		if buff.data == null:
			continue
		parts.append("%s×%d" % [_buff_display_name(buff.data), buff.stack_count])
	if parts.is_empty():
		return "无"
	return "、".join(parts)

## 区域卡牌摘要
func _format_area(area: Area) -> String:
	if area == null:
		return "无区域"
	var parts: PackedStringArray = PackedStringArray()
	for card: Card in area.get_all_cards():
		parts.append(_format_card(card))
	if parts.is_empty():
		return "空"
	return "、".join(parts)

## 单卡摘要
func _format_card(card: Card) -> String:
	var detail: String = "「%s」#%d" % [_card_name(card), card.get_id()]
	var buffs: String = _format_buffs(card)
	if buffs != "无":
		detail += "，状态：%s" % buffs
	if not card.damage_tags.is_empty():
		var tags: PackedStringArray = PackedStringArray()
		for tag: StringName in card.damage_tags:
			tags.append(_tag_name(tag))
		detail += "，标签：%s" % "、".join(tags)
	return detail

## Buff 数据翻译后的名称
func _buff_display_name(data: BuffData) -> String:
	if data == null:
		return "未知状态"
	var raw_name: String = str(data.render_values.get(&"name", data.buff_name))
	return localized(StringName(raw_name))

## 卡牌翻译后的名称
func _card_name(card: Card) -> String:
	return localized(card.get_name())

## 标签翻译后的名称
func _tag_name(tag: StringName) -> String:
	return localized(StringName("nfn:tag_%s" % String(tag)))
