## 玩家状态数据管理器：缓存所有数值，发出数据变化信号。
extends RefCounted

#==signals==
## 生命值变化
## @emitter
signal hp_changed(old_hp, new_hp, old_max, new_max)
## 法力值变化
## @emitter
signal mp_changed(old_mp, new_mp, old_max, new_max)
## 行动点变化
## @emitter
signal ap_changed(old_ap, new_ap, old_init_ap, new_init_ap)
## 战意原子变化（等级/攻/无类型/防/所需/序列/是否首次静默，任意战意字段变更时只发射一次）
## @emitter
signal morale_state_changed(
	old_level: int,
	new_level: int,
	old_attack: int,
	new_attack: int,
	old_neutral: int,
	new_neutral: int,
	old_defense: int,
	new_defense: int,
	old_required: int,
	new_required: int,
	new_sequence: PackedInt32Array,
	initial: bool
)
## 战意变化兼容信号（等级/攻防/所需）
## @emitter
signal morale_changed(old_level, new_level, old_attack, new_attack, old_defense, new_defense, old_required, new_required)
## 无类型战意变化兼容信号
## @emitter
signal morale_neutral_changed(old_neutral: int, new_neutral: int)
## 手牌上限变化
## @emitter
signal hand_limit_changed(old_limit: int, new_limit: int)
## 速度变化
## @emitter
signal speed_changed(old_speed: int, new_speed: int)

#==vars==
## 生命上限
var hp_max: int = 0
## 当前生命
var hp_current: int = 0
## 法力上限
var mp_max: int = 0
## 当前法力
var mp_current: int = 0
## 当前行动点
var ap_current: int = 0
## 初始行动点（上限）
var ap_init_max: int = 0
## 战意等级
var morale_level: int = 0
## 攻击战意
var morale_attack: int = 0
## 防御战意
var morale_defense: int = 0
## 无类型战意
var morale_neutral: int = 0
## 战意获取顺序序列
var morale_sequence: PackedInt32Array = PackedInt32Array()
## 升级所需总战意
var morale_required: int = 0
## 手牌上限
var hand_limit: int = 0
## 速度
var speed: int = 0

#==public==
## 从 PlayerPack 更新数据并广播变化信号（战意侧原子发射 morale_state_changed）。
## @side_effect
func update_from_pack(pack: PlayerPack, initial: bool = false) -> void:
	var old_hp: int = hp_current
	var old_hp_max: int = hp_max
	var old_mp: int = mp_current
	var old_mp_max: int = mp_max
	var old_ap: int = ap_current
	var old_init_ap: int = ap_init_max
	var old_level: int = morale_level
	var old_attack: int = morale_attack
	var old_defense: int = morale_defense
	var old_neutral: int = morale_neutral
	var old_sequence: PackedInt32Array = morale_sequence
	var old_required: int = morale_required
	var old_hand_limit: int = hand_limit
	var old_speed: int = speed
	hp_max = pack.modified_HP_max
	hp_current = pack.HP
	mp_max = pack.modified_MP_max
	mp_current = pack.MP
	ap_current = pack.AP
	ap_init_max = pack.modified_init_AP
	morale_level = pack.morale_level
	morale_attack = pack.morale_attack
	morale_defense = pack.morale_defense
	morale_neutral = pack.morale_neutral
	morale_sequence = pack.morale_sequence.duplicate()
	if morale_sequence.is_empty() and (morale_attack + morale_neutral + morale_defense) > 0:
		morale_sequence = _build_fallback_morale_sequence(morale_attack, morale_neutral, morale_defense)
	morale_required = _get_morale_required(morale_level)
	hand_limit = pack.modified_hand_limit
	speed = pack.speed
	if not initial:
		if hp_current != old_hp or hp_max != old_hp_max:
			hp_changed.emit(old_hp, hp_current, old_hp_max, hp_max)
		if mp_current != old_mp or mp_max != old_mp_max:
			mp_changed.emit(old_mp, mp_current, old_mp_max, mp_max)
		if ap_current != old_ap or ap_init_max != old_init_ap:
			ap_changed.emit(old_ap, ap_current, old_init_ap, ap_init_max)
		var morale_dirty: bool = (
			morale_level != old_level
			or morale_attack != old_attack
			or morale_neutral != old_neutral
			or morale_defense != old_defense
			or morale_sequence != old_sequence
			or morale_required != old_required
		)
		if morale_dirty:
			morale_state_changed.emit(
				old_level,
				morale_level,
				old_attack,
				morale_attack,
				old_neutral,
				morale_neutral,
				old_defense,
				morale_defense,
				old_required,
				morale_required,
				morale_sequence.duplicate(),
				false
			)
		if morale_level != old_level or morale_attack != old_attack or morale_defense != old_defense or morale_required != old_required:
			morale_changed.emit(old_level, morale_level, old_attack, morale_attack, old_defense, morale_defense, old_required, morale_required)
		if morale_neutral != old_neutral:
			morale_neutral_changed.emit(old_neutral, morale_neutral)
		if hand_limit != old_hand_limit:
			hand_limit_changed.emit(old_hand_limit, hand_limit)
		if speed != old_speed:
			speed_changed.emit(old_speed, speed)
		return
	hp_changed.emit(0, hp_current, 0, hp_max)
	mp_changed.emit(0, mp_current, 0, mp_max)
	ap_changed.emit(0, ap_current, 0, ap_init_max)
	morale_state_changed.emit(
		0,
		morale_level,
		0,
		morale_attack,
		0,
		morale_neutral,
		0,
		morale_defense,
		0,
		morale_required,
		morale_sequence.duplicate(),
		true
	)
	morale_changed.emit(0, morale_level, 0, morale_attack, 0, morale_defense, 0, morale_required)
	morale_neutral_changed.emit(0, morale_neutral)
	hand_limit_changed.emit(0, hand_limit)
	speed_changed.emit(0, speed)
## 清空缓存数据。
## @side_effect
func clear() -> void:
	hp_max = 0
	hp_current = 0
	mp_max = 0
	mp_current = 0
	ap_current = 0
	ap_init_max = 0
	morale_level = 0
	morale_attack = 0
	morale_defense = 0
	morale_neutral = 0
	morale_sequence.clear()
	morale_required = 0
	hand_limit = 0
	speed = 0

#==internal==
## 按 攻、无类型、防 顺序合成兜底战意序列。
## @pure
func _build_fallback_morale_sequence(attack: int, neutral: int, defense: int) -> PackedInt32Array:
	var seq: PackedInt32Array = PackedInt32Array()
	for _i: int in range(maxi(0, attack)):
		seq.append(Player.MoraleType.ATTACK)
	for _i: int in range(maxi(0, neutral)):
		seq.append(Player.MoraleType.NEUTRAL)
	for _i: int in range(maxi(0, defense)):
		seq.append(Player.MoraleType.DEFENSE)
	return seq
## 取某等级升级所需的总士气（读取 Player 单一阈值来源，>=4 沿用最后一项 18）。
## @pure
func _get_morale_required(level: int) -> int:
	return Player.get_morale_upgrade_requirement(level)
