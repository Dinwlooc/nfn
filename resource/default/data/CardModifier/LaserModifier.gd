## 激光修饰器：压制时对被压制牌造成「摧毁4」并摧毁自身。
extends Modifier

## 摧毁组件脚本
const ComponentDestroyX: Script = preload("Component/ComponentDestroyX.gd")
## 摧毁值 x
@export var destroy_x: int = 4

## 压制时：自身进弃牌堆，并对被压制牌施加「摧毁 x」
## @side_effect
func apply(ctx: CommandContext, state: GameState, creator: Item) -> Array[BehaviorCommand]:
	var commands: Array[BehaviorCommand] = []
	if not RuleModifierTiming.is_suppressing(ctx, creator):
		return commands
	if not (creator is Card):
		return commands
	var source_card: Card = creator as Card
	var bctx: BattleCommand.Context = ctx as BattleCommand.Context
	var owner: Player = source_card.get_player()
	var src_area: AreaDefence = bctx.defensive_area
	var self_destroy_cmd := DestroyCardsCommand.new(
		src_area,
		source_card.get_id(),
		owner,
		source_card
	)
	commands.append(self_destroy_cmd)
	if not ComponentDestroyX:
		return commands
	var cmd: BehaviorCommand = ComponentDestroyX.generate_command(owner, source_card, bctx.second_card, src_area, destroy_x, state)
	commands.append(cmd)
	return commands
