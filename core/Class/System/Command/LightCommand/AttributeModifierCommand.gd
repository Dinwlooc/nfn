## 扁平化属性修饰命令：运行时直接向目标 Item 的属性修饰器写入一个约定键。
extends BehaviorCommand
class_name AttributeModifierCommand
## @context
class Context extends CommandContext:
	## 命令阶段
	enum Phase {
		INIT,
		APPLY,
		DONE
	}
	## 目标 Item
	var target_item: Item = null
	## 属性名
	var attribute: StringName = &""
	## 算术类型
	var modifier_type: int = 0
	## 修饰键名
	var modifier_name: StringName = &""
	## 写入数值
	var value: float = 0.0
## @internal @seam_override
func _init(
	target_item: Item = null,
	attribute: StringName = &"",
	modifier_type: int = 0,
	modifier_name: StringName = &"",
	value: float = 0.0,
	name_overriding: StringName = &"AttributeModifier",
	context_overriding: Context = Context.new()
) -> void:
	context_overriding.target_item = target_item
	context_overriding.attribute = attribute
	context_overriding.modifier_type = modifier_type
	context_overriding.modifier_name = modifier_name
	context_overriding.value = value
	super._init(0, name_overriding, context_overriding)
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
## 静态应用：写入属性修饰键
## @side_effect
static func do_apply(context: Context) -> void:
	if context.is_virtual:
		return
	if not context.target_item:
		return
	context.target_item.attributeModifiers.add_modifier(context.attribute, context.modifier_type, context.modifier_name, context.value)
## @hook
func _on_init_phase(_game_state: GameState, _context_overriding: Context) -> void:
	pass
## @hook @operation(do_apply)
func _on_apply_phase(_game_state: GameState, context_overriding: CommandContext = _context as Context) -> void:
	AttributeModifierCommand.do_apply(context_overriding as Context)
## 静态发送更新：同步卡牌数据包的 modified_power
## @side_effect
static func do_send_update(context: Context, game_state: GameState) -> void:
	if context.is_virtual or not context.target_item:
		return
	if not (context.target_item is Card):
		return
	var card: Card = context.target_item as Card
	var target_area: Area = game_state.area_registry.get_area(card.area_player_id, card.area_name)
	if not target_area:
		return
	RuleTrans.send_cards(null, target_area, [card], RenderRequest.ItemSet.EventType.UPDATE)
## @hook @operation(do_send_update) @delegates(complete)
func _on_done_phase(game_state: GameState, context_overriding: CommandContext = _context as Context) -> void:
	AttributeModifierCommand.do_send_update(context_overriding as Context, game_state)
	complete()
