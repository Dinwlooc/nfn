## 治疗修饰器：在【技能】阶段生效，治疗目标玩家4点生命与2点精神。
extends Modifier

## 生命变化量（负值为治疗）
@export var health_damage: int = 0
## 法力变化量（负值为治疗）
@export var mental_damage: int = 0

## 技能阶段：对技能目标玩家施加治疗
## @side_effect
func apply(ctx: CommandContext, _state: GameState, creator: Item) -> Array[BehaviorCommand]:
	var commands: Array[BehaviorCommand] = []
	if not (creator is Card):
		return commands
	if not RuleModifierTiming.is_skill_phase(ctx, creator):
		return commands
	var sctx: SkillCommand.Context = ctx as SkillCommand.Context
	if sctx.target_players.is_empty():
		return commands
	var source_player_id: int = creator.get_owner_id()
	for target_player in sctx.target_players:
		var heal_cmd := DamageCommand.new(
			target_player,
			health_damage,
			mental_damage,
			DamageCommand.SourceMechanism.GENERAL,
			source_player_id
		)
		heal_cmd.add_source_item(creator)
		commands.append(heal_cmd)
	return commands
