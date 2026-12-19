extends BehaviorCommand
class_name BuffCommand
## @context
class Context extends CommandContext:
	## Buff 命令的三阶段状态
	enum Phase {
		INIT,
		APPLY,
		DONE
	}
	## Buff 操作模式
	enum BuffMode {
		APPLY, OVERRIDE, REMOVE, DISPEL
	}
	## 目标 Item（卡牌或玩家）
	var target_item: Item = null
	## 要施加的 Buff 定义（APPLY/OVERRIDE 时使用）
	var buff_data: BuffData = null
	## 要移除/驱散的 Buff 键（REMOVE/DISPEL 时使用）
	var buff_key: StringName = &""
	## 操作模式
	var mode: BuffMode = BuffMode.APPLY
	## 层数：叠加/移除时的本次增减量，覆盖时为目标层数
	var stack_count: int = 1
	## 来源卡牌
	var source_card: Card = null
	## 来源玩家
	var source_player: Player = null
	## 是否越过锁定
	var forced: bool = false
	## 链式设置目标 Item
	func set_target_item(p_item: Item) -> Context:
		target_item = p_item
		return self
	## 链式设置 Buff 定义
	func set_buff_data(p_data: BuffData) -> Context:
		buff_data = p_data
		return self
	## 链式设置 Buff 键
	func set_buff_key(p_key: StringName) -> Context:
		buff_key = p_key
		return self
	## 链式设置操作模式
	func set_mode(p_mode: BuffMode) -> Context:
		mode = p_mode
		return self
	## 链式设置层数
	func set_stack_count(p_count: int) -> Context:
		stack_count = p_count
		return self
	## 链式设置来源卡牌
	func set_source_card(p_card: Card) -> Context:
		source_card = p_card
		return self
	## 链式设置来源玩家
	func set_source_player(p_player: Player) -> Context:
		source_player = p_player
		return self
	## 链式设置是否越过锁定
	func set_forced(p_forced: bool) -> Context:
		forced = p_forced
		return self
## @internal @seam_override
func _init(
	target_item: Item = null,
	buff_data: BuffData = null,
	mode: Context.BuffMode = Context.BuffMode.APPLY,
	stack_count: int = 1,
	source_card: Card = null,
	source_player: Player = null,
	buff_key: StringName = &"",
	forced: bool = false,
	name_overriding: StringName = &"Buff",
	context_overriding: Context = Context.new()
) -> void:
	var init_player_id: int = source_player.get_id() if source_player else 0
	context_overriding.set_target_item(target_item).set_buff_data(buff_data).set_buff_key(buff_key).set_mode(mode).set_stack_count(stack_count).set_source_card(source_card).set_source_player(source_player).set_forced(forced)
	super._init(init_player_id, name_overriding, context_overriding)
## @facade @template
func execute(game_state: GameState) -> void:
	var ctx: Context = _context
	match ctx.phase:
		Context.Phase.INIT:
			ctx.phase = Context.Phase.APPLY
			_on_init_phase(game_state, ctx)
		Context.Phase.APPLY:
			ctx.phase = Context.Phase.DONE
			_on_apply_phase(game_state, ctx)
		Context.Phase.DONE:
			_on_done_phase(game_state, ctx)
## 静态应用：经 BuffManager 执行 Buff 增删改逻辑
## @side_effect
static func do_apply(context: Context, game_state: GameState) -> void:
	if context.is_virtual:
		return
	if not context.target_item or not game_state:
		return
	var manager: BuffManager = game_state.buff_manager
	if not manager:
		return
	var key: StringName = context.buff_key
	if context.buff_data:
		key = context.buff_data.buff_name
	var source: BuffSource = BuffSource.new(context.source_player, context.source_card)
	match context.mode:
		Context.BuffMode.APPLY:
			manager.apply_buff(context.target_item, context.buff_data, context.stack_count, source)
		Context.BuffMode.OVERRIDE:
			manager.override_buff(context.target_item, context.buff_data, context.stack_count, source)
		Context.BuffMode.REMOVE:
			manager.remove_buff_by_key(context.target_item, key, context.stack_count, context.forced)
		Context.BuffMode.DISPEL:
			manager.dispel_buff(context.target_item, key, context.forced)
## 静态发送更新：调用 BuffManager 组装 BuffPack 后走统一发送入口
## @side_effect
static func do_send_update(context: Context, game_state: GameState) -> void:
	if context.is_virtual:
		return
	if not context.target_item or not game_state:
		return
	RuleTrans.send_buff_update(game_state, context.target_item)
## @hook
func _on_init_phase(_game_state: GameState, _context_overriding: Context) -> void:
	pass
## @hook @operation(do_apply)
func _on_apply_phase(game_state: GameState, context_overriding: CommandContext = _context as Context) -> void:
	BuffCommand.do_apply(context_overriding as Context, game_state)
## @hook @operation(do_send_update) @delegates(complete)
func _on_done_phase(game_state: GameState, context_overriding: CommandContext = _context as Context) -> void:
	BuffCommand.do_send_update(context_overriding as Context, game_state)
	complete()
