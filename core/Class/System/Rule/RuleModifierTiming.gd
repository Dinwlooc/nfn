@abstract
extends Object
class_name RuleModifierTiming

## 时机枚举
enum Timing {
	SETTLE_EFFECT,
	SUPPRESSING,
	BEING_SUPPRESSED,
	DUEL_START_FROM_BATTLE,
	DUEL_START_FROM_SETTLE,
	ANY_DUEL_START,
	DISCARD,
	PLAY,
	SKILL_PHASE,
	DRAW,
	SETTLE_DAMAGE,
}

## 统一检查方法
static func check(ctx: CommandContext, creator: Item, timing: Timing) -> bool:
	match timing:
		Timing.SETTLE_EFFECT:
			return is_settle_effect(ctx, creator)
		Timing.SUPPRESSING:
			return is_suppressing(ctx, creator)
		Timing.BEING_SUPPRESSED:
			return is_being_suppressed(ctx, creator)
		Timing.DUEL_START_FROM_BATTLE:
			return is_duel_start_from_battle(ctx, creator)
		Timing.DUEL_START_FROM_SETTLE:
			return is_duel_start_from_settle(ctx, creator)
		Timing.ANY_DUEL_START:
			return is_any_duel_start(ctx, creator)
		Timing.DISCARD:
			return is_discard(ctx, creator)
		Timing.PLAY:
			return is_play(ctx, creator)
		Timing.SKILL_PHASE:
			return is_skill_phase(ctx, creator)
		Timing.DRAW:
			return is_draw(ctx, creator)
		Timing.SETTLE_DAMAGE:
			return is_settle_damage(ctx, creator)
		_:
			return false

## ----- 原有静态方法（保持不变）-----

## 是否处于该牌的结算效果阶段
## @pure
static func is_settle_effect(ctx: CommandContext, creator: Item) -> bool:
	if not (ctx is SettleCommand.Context):
		return false
	var sctx: SettleCommand.Context = ctx as SettleCommand.Context
	if sctx.phase != SettleCommand.Context.Phase.EFFECT:
		return false
	return sctx.get_settle_card() == creator

## 是否正在压制（斗牌预拼点阶段的顶部牌）
## @pure
static func is_suppressing(ctx: CommandContext, source_creator: Item) -> bool:
	if not (ctx is BattleCommand.Context):
		return false
	var bctx: BattleCommand.Context = ctx as BattleCommand.Context
	if bctx.phase != BattleCommand.Context.Phase.PRE_DUEL:
		return false
	return bctx.top_card == source_creator

## 是否正被压制（斗牌预拼点阶段的第二张牌）
## @pure
static func is_being_suppressed(ctx: CommandContext, target_creator: Item) -> bool:
	if not (ctx is BattleCommand.Context):
		return false
	var bctx: BattleCommand.Context = ctx as BattleCommand.Context
	if bctx.phase != BattleCommand.Context.Phase.PRE_DUEL:
		return false
	return bctx.second_card == target_creator

## 是否由斗牌发起的拼点开始
## @pure
static func is_duel_start_from_battle(ctx: CommandContext, _creator: Item) -> bool:
	if not (ctx is DuelCommand.Context):
		return false
	var dctx: DuelCommand.Context = ctx as DuelCommand.Context
	if dctx.phase != DuelCommand.Context.Phase.INIT:
		return false
	return dctx.event_name == &"BattleCommand"

## 是否由结算发起的拼点开始
## @pure
static func is_duel_start_from_settle(ctx: CommandContext, _creator: Item) -> bool:
	if not (ctx is DuelCommand.Context):
		return false
	var dctx: DuelCommand.Context = ctx as DuelCommand.Context
	if dctx.phase != DuelCommand.Context.Phase.INIT:
		return false
	return dctx.event_name == &"Settle"

## 是否为任意拼点的开始阶段
## @pure
static func is_any_duel_start(ctx: CommandContext, _creator: Item) -> bool:
	if not (ctx is DuelCommand.Context):
		return false
	var dctx: DuelCommand.Context = ctx as DuelCommand.Context
	return dctx.phase == DuelCommand.Context.Phase.INIT

## 是否正处于该牌的弃置移动中
## @pure
static func is_discard(ctx: CommandContext, creator: Item) -> bool:
	if not (ctx is DiscardCardsCommand.Context):
		return false
	var dctx: DiscardCardsCommand.Context = ctx as DiscardCardsCommand.Context
	if dctx.phase != CardMoveCommand.Context.Phase.MOVE_IN:
		return false
	if not dctx.get_moved_cards().has(creator):
		return false
	return true

## 是否正处于该牌的打牌移动中
## @pure
static func is_play(ctx: CommandContext, creator: Item) -> bool:
	if not (ctx is PlayCardsCommand.Context):
		return false
	var pctx: PlayCardsCommand.Context = ctx as PlayCardsCommand.Context
	if pctx.phase != CardMoveCommand.Context.Phase.MOVE_IN:
		return false
	if not pctx.get_moved_cards().has(creator):
		return false
	return true

## 是否处于该技能牌的技能阶段
## @pure
static func is_skill_phase(ctx: CommandContext, creator: Item) -> bool:
	if not (ctx is SkillCommand.Context):
		return false
	var sctx: SkillCommand.Context = ctx as SkillCommand.Context
	if sctx.phase != SkillCommand.Context.Phase.SKILL:
		return false
	return sctx.skill_card == creator

## 是否为该玩家发起并已完成移出的抽牌命令（MOVE_IN 单阶段）
## @pure
static func is_draw(ctx: CommandContext, creator: Item) -> bool:
	if not (ctx is DrawCardsCommand.Context):
		return false
	var dctx: DrawCardsCommand.Context = ctx as DrawCardsCommand.Context
	if dctx.phase != CardMoveCommand.Context.Phase.MOVE_IN:
		return false
	return dctx.get_source_player() == creator

## 是否为该牌的结算伤害阶段（DAMAGE 单阶段）
## @pure
static func is_settle_damage(ctx: CommandContext, creator: Item) -> bool:
	if not (ctx is SettleCommand.Context):
		return false
	var sctx: SettleCommand.Context = ctx as SettleCommand.Context
	if sctx.phase != SettleCommand.Context.Phase.DAMAGE:
		return false
	return sctx.get_settle_card() == creator
