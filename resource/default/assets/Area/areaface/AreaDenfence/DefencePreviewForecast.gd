## 守区预览只读预测助手：按顶牌、次牌与守区归属计算拼点与伤害预测。
extends RefCounted

#==record==
## 守区预览预测结果（固定字段，供叠加层与校验夹具只读消费）。
## @record
class Forecast:
	## 预测是否有效（顶牌为 HandCardPack 时为 true）
	var valid: bool = false
	## 是否自身守区（攻方 id 已知且等于守区归属 id，规则判定不造成伤害）
	var is_self_zone: bool = false
	## 是否存在有效的次层 HandCardPack
	var has_second: bool = false
	## 是否进入拼点（存在不同归属的次层 HandCardPack）
	var is_duel: bool = false
	## 是否单边结算（无对抗牌）
	var is_unilateral: bool = true
	## 顶牌归属玩家 id（无效时为 -1）
	var top_owner_id: int = -1
	## 次牌归属玩家 id（无则 -1）
	var second_owner_id: int = -1
	## 顶牌修正威力（modified_power）
	var top_power: int = 0
	## 对抗牌修正威力（无对抗时为 0）
	var oppose_power: int = 0
	## 拼点结果（DuelCommand.Context.Result 枚举值；单边为 TIE）
	var duel_result: int = DuelCommand.Context.Result.TIE
	## 双方威力差值（绝对值；单边为 0）
	var duel_diff: int = 0
	## 结算目标玩家 id（未知时为 -1）
	var target_player_id: int = -1
	## 预测生命伤害
	var health_damage: int = 0
	## 预测精神伤害
	var mental_damage: int = 0

#==pure==
## 构建守区预览预测结果；非 HandCardPack 顶牌返回 valid=false，非 HandCardPack 或同归属次牌视为单边。
## 参数以 ItemPack 接收以兼容运行期传入非 HandCardPack（CardPack/ItemPack），内部仍按 HandCardPack 严格判别。
## @factory
static func build_forecast(top_card: ItemPack, second_card: ItemPack, zone_owner_id: int, attacker_id: int = -1) -> Forecast:
	var forecast: Forecast = Forecast.new()
	if not (top_card is HandCardPack):
		return forecast
	var top_hand: HandCardPack = top_card as HandCardPack
	forecast.valid = true
	forecast.top_owner_id = top_hand.player_id
	forecast.top_power = top_hand.modified_power
	var oppose_hand: HandCardPack = null
	if second_card is HandCardPack:
		var second_hand: HandCardPack = second_card as HandCardPack
		forecast.has_second = true
		forecast.second_owner_id = second_hand.player_id
		if second_hand.player_id != top_hand.player_id:
			oppose_hand = second_hand
	if oppose_hand != null:
		forecast.is_duel = true
		forecast.is_unilateral = false
		forecast.oppose_power = oppose_hand.modified_power
		forecast.duel_diff = absi(forecast.top_power - forecast.oppose_power)
		forecast.duel_result = _evaluate_duel_result(forecast.top_power, forecast.oppose_power)
	if attacker_id >= 0 and attacker_id == zone_owner_id:
		forecast.is_self_zone = true
		forecast.target_player_id = -1
		forecast.health_damage = 0
		forecast.mental_damage = 0
		return forecast
	_apply_damage_forecast(forecast, top_hand.get_card_type(), zone_owner_id, attacker_id)
	return forecast

#==internal==
## 按双方修正威力判定拼点结果。
## @pure
static func _evaluate_duel_result(top_power: int, oppose_power: int) -> int:
	if top_power > oppose_power:
		return DuelCommand.Context.Result.A_WIN
	if top_power < oppose_power:
		return DuelCommand.Context.Result.B_WIN
	return DuelCommand.Context.Result.TIE
## 按卡牌类型、拼点结果与单边标识填充目标与预测伤害。
## @atomic
static func _apply_damage_forecast(forecast: Forecast, card_type: StringName, zone_owner_id: int, attacker_id: int) -> void:
	match card_type:
		GlobalConstants.DefaultCard.ATTACK:
			_apply_attack_forecast(forecast, zone_owner_id)
		GlobalConstants.DefaultCard.DEFENCE:
			_apply_defence_forecast(forecast, attacker_id)
## 填充攻击牌预测：目标为守区归属玩家；单边无衰减，对抗时生命失利按差值衰减、精神恒受对抗威力压制。
## @atomic
static func _apply_attack_forecast(forecast: Forecast, zone_owner_id: int) -> void:
	forecast.target_player_id = zone_owner_id
	if forecast.is_unilateral:
		forecast.health_damage = forecast.top_power
		forecast.mental_damage = forecast.top_power
		return
	var lost_duel: bool = forecast.duel_result == DuelCommand.Context.Result.B_WIN
	forecast.health_damage = maxi(0, forecast.top_power - forecast.duel_diff) if lost_duel else forecast.top_power
	forecast.mental_damage = maxi(0, forecast.top_power - forecast.oppose_power)
## 填充防御牌预测：目标取已知攻方 id（未知为 -1，不从次牌推断）；生命恒为 0，精神仅对抗失利时按差值衰减。
## @atomic
static func _apply_defence_forecast(forecast: Forecast, attacker_id: int) -> void:
	forecast.health_damage = 0
	forecast.target_player_id = attacker_id if attacker_id >= 0 else -1
	if forecast.is_unilateral:
		forecast.mental_damage = forecast.top_power
		return
	var lost_duel: bool = forecast.duel_result == DuelCommand.Context.Result.B_WIN
	forecast.mental_damage = maxi(0, forecast.top_power - forecast.duel_diff) if lost_duel else forecast.top_power
