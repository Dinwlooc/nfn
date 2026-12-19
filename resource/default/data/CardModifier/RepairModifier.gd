## 治疗修饰器：在【技能】阶段生效，治疗目标玩家4点生命与2点精神。
extends Modifier

## 生命变化量（负值为治疗）
@export var health_damage: int = 0
## 法力变化量（负值为治疗）
@export var mental_damage: int = 0

## 技能阶段：对技能目标玩家施加治疗
## @side_effect
func process(ctx: CommandContext, _state: GameState, modifier_ctx: ModifierContext, creator: Item) -> ModifierContext:
	if RuleModifierRuntime.should_skip(modifier_ctx):
		return modifier_ctx
	if not RuleModifierTiming.is_skill_phase(ctx, creator as Card):
		return modifier_ctx
	if not (creator is Card):
		return modifier_ctx.set_error(ModifierContext.ERR_INVALID_TARGET)
	var sctx: SkillCommand.Context = ctx as SkillCommand.Context
	if sctx.target_players.is_empty():
		return modifier_ctx
	var source_player_id: int = 0
	if creator is Card:
		source_player_id = creator.get_owner_id()
	for target_player in sctx.target_players:
		var heal_cmd := DamageCommand.new(
			target_player,
			health_damage,
			mental_damage,
			DamageCommand.SourceMechanism.GENERAL,
			source_player_id
		)
		heal_cmd.add_source_item(creator)
		_send_command(heal_cmd, modifier_ctx)
	return modifier_ctx
