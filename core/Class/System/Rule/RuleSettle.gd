## 守区结算规则类
@abstract
extends Rule
class_name RuleSettle

## 验证器名称常量
## @deep_inherit
@abstract class Validator:
	## 生命伤害衰减模式
	const LIFE_DAMAGE_MODE: StringName = &"life_damage_mode"
	## 法力伤害衰减模式
	const MENTAL_DAMAGE_MODE: StringName = &"mental_damage_mode"
	## 战意掩码
	const COMBAT_WILL_MODE: StringName = &"combat_will_mode"
	## 攻击朝向
	const ATTACK_ORIENTATION: StringName = &"attack_orientation"

## 伤害衰减模式枚举
enum DamageMode {
	NONE = 0,
	NO_DECAY = 1,
	DECAY_ON_LOSE = 2,
	SUPPRESS_BY_OPPOSE = 3,
}

## 攻击朝向枚举
enum AttackOrientation {
	DEFENDER = 0,
	ATTACKER = 1,
}

## 战意掩码标志位
enum CombatWillFlag {
	ENABLE_BASE = 1 << 0,
	TYPE_IS_DEFENSE = 1 << 1,
	EXTRA_ON_SETTLE_WIN = 1 << 2,
	EXTRA_ON_OPPOSE_WIN = 1 << 3,
}

## 允许参与规则合并的校验器键
static var _allowed_validator_keys: Array[StringName] = [
	Validator.LIFE_DAMAGE_MODE,
	Validator.MENTAL_DAMAGE_MODE,
	Validator.COMBAT_WILL_MODE,
	Validator.ATTACK_ORIENTATION,
]

## 结算结果类
## @record
class Result:
	## 结算目标玩家
	var target: Player
	## 最终生命伤害
	var health_damage_value: int
	## 最终法力伤害
	var mental_damage_value: int
	## 本次结算产生的战意授予
	var combat_will_grants: Array[CombatWillGrant]

	## 构造：默认零伤害
	func _init(p_target: Player = null, p_health: int = 0, p_mental: int = 0) -> void:
		target = p_target
		health_damage_value = p_health
		mental_damage_value = p_mental
		combat_will_grants = []

## 战意授予条目
## @record
class CombatWillGrant:
	## 受益玩家
	var target_player: Player
	## 是否是防御侧授予
	var is_defense: bool
	## 基础战意值
	var base_value: int
	## 对决结算的额外战意值
	var extra_value: int

	## 构造：绑定受益方与战意数值
	func _init(p_target: Player, p_is_defense: bool, p_base: int, p_extra: int) -> void:
		target_player = p_target
		is_defense = p_is_defense
		base_value = p_base
		extra_value = p_extra

## 各卡牌类型的默认结算规则
static var _settle_rules: Dictionary[StringName, Variant] = {
	GlobalConstants.DefaultCard.ATTACK: {
		Validator.LIFE_DAMAGE_MODE: DamageMode.DECAY_ON_LOSE,
		Validator.MENTAL_DAMAGE_MODE: DamageMode.SUPPRESS_BY_OPPOSE,
		Validator.COMBAT_WILL_MODE: CombatWillFlag.ENABLE_BASE | CombatWillFlag.EXTRA_ON_SETTLE_WIN,
		Validator.ATTACK_ORIENTATION: AttackOrientation.DEFENDER,
	},
	GlobalConstants.DefaultCard.DEFENCE: {
		Validator.LIFE_DAMAGE_MODE: DamageMode.NONE,
		Validator.MENTAL_DAMAGE_MODE: DamageMode.DECAY_ON_LOSE,
		Validator.COMBAT_WILL_MODE: CombatWillFlag.ENABLE_BASE | CombatWillFlag.TYPE_IS_DEFENSE | CombatWillFlag.EXTRA_ON_SETTLE_WIN | CombatWillFlag.EXTRA_ON_OPPOSE_WIN,
		Validator.ATTACK_ORIENTATION: AttackOrientation.ATTACKER,
	},
}

## 计算结算初值：结算目标与未衰减的生命/法力伤害
## @delegates
static func get_initial_info(
	settle_card: Card,
	_oppose_card: Card,
	_is_unilateral: bool,
	attacker: Player,
	defender: Player,
	override_rules: Dictionary[StringName, Variant] = {}
) -> Result:
	if not settle_card:
		return Result.new()
	var rules: Dictionary[StringName, Variant] = _get_merged_rules(settle_card, override_rules)
	var base_power: int = settle_card.get_attribute(&"power")
	var health_mode: DamageMode = rules.get(Validator.LIFE_DAMAGE_MODE, DamageMode.NONE)
	var mental_mode: DamageMode = rules.get(Validator.MENTAL_DAMAGE_MODE, DamageMode.NONE)
	var orientation: AttackOrientation = rules.get(Validator.ATTACK_ORIENTATION, AttackOrientation.DEFENDER)
	var target: Player = _get_player_by_orientation(orientation, attacker, defender)
	if attacker == defender:
		return Result.new(target, 0, 0)
	var health_init: int = base_power if health_mode != DamageMode.NONE else 0
	var mental_init: int = base_power if mental_mode != DamageMode.NONE else 0
	return Result.new(target, health_init, mental_init)

## 按模式对初始伤害施加衰减（单边结算不衰减）
static func apply_decay(
	initial: Result,
	is_unilateral: bool,
	duel_result: int,
	duel_diff: int,
	oppose_power: int,
	health_mode: DamageMode,
	mental_mode: DamageMode
) -> Result:
	var result: Result = Result.new(initial.target, initial.health_damage_value, initial.mental_damage_value)
	if is_unilateral:
		return result
	result.health_damage_value = _apply_single_decay(initial.health_damage_value, health_mode, duel_result, duel_diff, oppose_power)
	result.mental_damage_value = _apply_single_decay(initial.mental_damage_value, mental_mode, duel_result, duel_diff, oppose_power)
	return result

## 按战意掩码生成战意授予列表（单边结算不再给对决额外战意；单方面攻击死亡玩家不授予战意，与死亡玩家拼点仍授予生者）
## @atomic
static func generate_combat_will_grants(
	settle_card: Card,
	oppose_card: Card,
	duel_result: int,
	duel_diff: int,
	is_unilateral: bool,
	mask: int,
	_attacker: Player,
	defender: Player
) -> Array[CombatWillGrant]:
	var out_grants: Array[CombatWillGrant] = []
	if mask == 0 or not settle_card:
		return out_grants
	var settle_owner: Player = settle_card.player
	var oppose_owner: Player = oppose_card.player if oppose_card else null
	if not settle_owner:
		return out_grants
	if is_unilateral and defender != null and defender.is_dead:
		return out_grants
	var is_defense: bool = (mask & CombatWillFlag.TYPE_IS_DEFENSE) != 0
	if mask & CombatWillFlag.ENABLE_BASE:
		var base_val: int = settle_card.get_attribute(&"power")
		if base_val > 0 and not settle_owner.is_dead:
			out_grants.append(CombatWillGrant.new(settle_owner, is_defense, base_val, 0))
	if is_unilateral:
		return out_grants
	if duel_result == DuelCommand.Context.Result.A_WIN and (mask & CombatWillFlag.EXTRA_ON_SETTLE_WIN) and duel_diff > 0 and not settle_owner.is_dead:
		out_grants.append(CombatWillGrant.new(settle_owner, is_defense, 0, duel_diff))
	if duel_result == DuelCommand.Context.Result.B_WIN and oppose_owner and (mask & CombatWillFlag.EXTRA_ON_OPPOSE_WIN) and duel_diff > 0 and not oppose_owner.is_dead:
		out_grants.append(CombatWillGrant.new(oppose_owner, is_defense, 0, duel_diff))
	return out_grants

## --- 内部辅助 ---

## 单项伤害的衰减计算
## @atomic
static func _apply_single_decay(base: int, mode: DamageMode, duel_result: int, duel_diff: int, oppose_power: int) -> int:
	if base <= 0 or mode == DamageMode.NONE or mode == DamageMode.NO_DECAY:
		return base
	match mode:
		DamageMode.DECAY_ON_LOSE:
			if duel_result == DuelCommand.Context.Result.B_WIN:
				return max(0, base - duel_diff)
			return base
		DamageMode.SUPPRESS_BY_OPPOSE:
			return max(0, base - oppose_power)
	return base

## 合并卡牌类型默认规则、卡牌自身覆盖与调用方覆盖
static func _get_merged_rules(settle_card: Card, override_rules: Dictionary[StringName, Variant]) -> Dictionary[StringName, Variant]:
	var base_rules: Dictionary[StringName, Variant]
	base_rules.assign(_settle_rules.get(settle_card.type, {}))
	return Rule.get_rule_config(settle_card, base_rules, _allowed_validator_keys, override_rules)

## 按攻击朝向取结算目标
static func _get_player_by_orientation(orientation: AttackOrientation, attacker: Player, defender: Player) -> Player:
	match orientation:
		AttackOrientation.DEFENDER:
			return defender
		AttackOrientation.ATTACKER:
			return attacker
	return null
