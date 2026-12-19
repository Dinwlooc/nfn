## 燃烧转化修饰器：抽牌时按每若干层燃烧转化为新抽牌的点燃层数。
extends Modifier

## 燃烧 Buff 键
@export var burn_key: StringName = &"burn"
## 点燃 Buff 键
@export var ignite_key: StringName = &"ignite"
## 每次转化消耗的燃烧层数
@export var stacks_per_trigger: int = 5

## 抽牌阶段：消耗燃烧层数为新抽牌施加点燃
## @side_effect
func process(ctx: CommandContext, state: GameState, modifier_ctx: ModifierContext, creator: Item) -> ModifierContext:
	if RuleModifierRuntime.should_skip(modifier_ctx):
		return modifier_ctx
	if not RuleModifierTiming.is_draw(ctx, creator):
		return modifier_ctx
	if not (creator is Player):
		return modifier_ctx.set_error(ModifierContext.ERR_INVALID_TARGET)
	var player: Player = creator as Player
	var manager: BuffManager = state.buff_manager
	var source_buff: Buff = _resolve_source_buff(manager, player)
	if not source_buff:
		return modifier_ctx
	var source_key: StringName = source_buff.data.buff_name
	var ignite_data: BuffData = GlobalConfig.load_resource(&"buffs", ignite_key) as BuffData
	if not ignite_data:
		return modifier_ctx
	var draw_ctx: DrawCardsCommand.Context = ctx as DrawCardsCommand.Context
	var remaining: int = source_buff.stack_count
	var used: int = 0
	for moved_card: Card in draw_ctx.get_moved_cards():
		if remaining < stacks_per_trigger:
			break
		_send_command(BuffApi.build_apply_buff(moved_card, ignite_data, 1, null, player), modifier_ctx)
		remaining -= stacks_per_trigger
		used += stacks_per_trigger
	if used > 0:
		_send_command(BuffApi.build_remove_buff(player, source_key, used), modifier_ctx)
	return modifier_ctx

## 解析共享此修饰器的有效 Buff：优先燃烧键，跳过被无效化的 Buff
func _resolve_source_buff(manager: BuffManager, player: Player) -> Buff:
	var fallback: Buff = null
	for buff: Buff in manager.get_buffs(player):
		if not buff.data:
			continue
		if not buff.data.command_modifiers.has(self):
			continue
		if not manager.should_execute_effect(player, buff.data.buff_name):
			continue
		if buff.stack_count < stacks_per_trigger:
			continue
		if buff.data.buff_name == burn_key:
			return buff
		if not fallback:
			fallback = buff
	return fallback
