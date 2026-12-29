## 玩家类，存储玩家数据，继承自 Item。
extends Item
class_name Player

#==consts==
## 战意等级升级所需总士气阈值（按等级顺序；4 级及以后沿用最后一项 18）
const MORALE_UPGRADE_REQUIREMENTS: Array[int] = [7, 12, 15, 18]

#==enums==
## 战意类型枚举（用于记录战意获取顺序）
enum MoraleType {
	ATTACK = 0,
	DEFENSE = 1,
	NEUTRAL = 2
}

#==vars==
## 公共玩家占位实例（id=1），用于无主归属
## @zero_instance
static var PUBLIC_PLAYER: Player = Player.new(PlayerData.new(), true).set_id(1)
## 连接对等体 id（-1 表示本地或未连接）
var peer_id: int = -1
## 座位索引（-1 表示未分配）
var seat_index: int = -1
## 阵营 id（0 表示各自为战）
var team_id: int = 0
## 角色渲染键（角色名，与卡牌名对等；数据层暂硬编码）
var character_name: StringName
## 生命值
var HP: int = 0
## 是否已死亡（死亡命令移除后置真，阻止后续治疗/伤害）
var is_dead: bool = false
## 法力值
var MP: int = 0
## 行动点
var AP: int = 0
## 本回合被禁止的操作类型
var disallowed_operations: Array[StringName] = []
## 士气·攻击侧
var morale_attack: int = 0
## 士气·防御侧
var morale_defense: int = 0
## 士气·无类型侧
var morale_neutral: int = 0
## 战意获取顺序序列（按获取先后记录 MoraleType）
var morale_sequence: PackedInt32Array = PackedInt32Array()
## 士气等级
var morale_level: int = 0

#==signals==
## 士气攻击侧增加，携带玩家自身
## @emitter
signal morale_attack_increased(amount: int, player: Player)
## 士气防御侧增加，携带玩家自身
## @emitter
signal morale_defense_increased(amount: int, player: Player)
## 士气无类型侧增加，携带玩家自身
## @emitter
signal morale_neutral_increased(amount: int, player: Player)
## 士气等级变更
## @emitter
signal morale_level_changed(new_level: int)
## 士气清空
## @emitter
signal morale_cleared()

#==lifecycle==
## 构造：绑定玩家蓝图，可指定虚拟实例（不创建修饰器）
func _init(player_data: PlayerData = PlayerData.new(), is_virtual: bool = false) -> void:
	super._init(player_data, is_virtual)
	character_name = player_data.character_name

#==queries==
## 获取指定战意等级升级所需的总士气阈值（4 级及以后沿用最后一个阈值 18）。
## @pure
static func get_morale_upgrade_requirement(level: int) -> int:
	if MORALE_UPGRADE_REQUIREMENTS.is_empty():
		return 0
	if level <= 0:
		return MORALE_UPGRADE_REQUIREMENTS[0]
	if level < MORALE_UPGRADE_REQUIREMENTS.size():
		return MORALE_UPGRADE_REQUIREMENTS[level]
	return MORALE_UPGRADE_REQUIREMENTS[MORALE_UPGRADE_REQUIREMENTS.size() - 1]
## 获取当前战意等级升级所需的总士气阈值。
## @pure
func get_current_morale_requirement() -> int:
	return get_morale_upgrade_requirement(morale_level)
## 获取角色渲染键
## @pure
func get_character_name() -> StringName:
	return character_name
## 物品类型标识
## @pure
static func get_item_type() -> StringName:
	return &"player"
## 手牌上限：基础值 = MP/4 向上取整，再叠临时加成
func get_hand_limit() -> int:
	var base_limit: int = ceili(float(MP) / 4.0)
	return attributeModifiers.compute_with_temporary_bonus(&"hand_limit", base_limit)
## 蓄力值：基础士气再叠临时加成
func get_charge_amount(base_morale: int) -> int:
	return attributeModifiers.compute_with_temporary_bonus(&"charge_amount", float(base_morale))

#==actions==
## 扣减生命值（可为负，不做下限保护）
## @side_effect
func apply_health_damage(amount: int) -> void:
	HP -= amount
## 扣减法力值（下限 0）
## @side_effect
func apply_mental_damage(amount: int) -> void:
	MP = max(0, MP - amount)
## 把生命与法力恢复到上限
## @side_effect
func recover_to_full() -> void:
	HP = get_attribute(&"HP_max")
	MP = get_attribute(&"MP_max")
## 把行动点重置为初始值
## @side_effect
func reset_ap() -> void:
	AP = get_attribute(&"init_AP")
## 增加士气攻击侧并广播（总战意按当前等级阈值钳制在 [0, 阈值]，超出部分截断）
## @side_effect @emitter
func add_morale_attack(value: int) -> void:
	var added: int = _clamp_morale_increase(value)
	if added <= 0:
		return
	morale_attack += added
	_append_morale_sequence(MoraleType.ATTACK, added)
	morale_attack_increased.emit(added, self)
## 增加士气防御侧并广播（总战意按当前等级阈值钳制在 [0, 阈值]，超出部分截断）
## @side_effect @emitter
func add_morale_defense(value: int) -> void:
	var added: int = _clamp_morale_increase(value)
	if added <= 0:
		return
	morale_defense += added
	_append_morale_sequence(MoraleType.DEFENSE, added)
	morale_defense_increased.emit(added, self)
## 增加士气无类型侧并广播（总战意按当前等级阈值钳制在 [0, 阈值]，超出部分截断）
## @side_effect @emitter
func add_morale_neutral(value: int) -> void:
	var added: int = _clamp_morale_increase(value)
	if added <= 0:
		return
	morale_neutral += added
	_append_morale_sequence(MoraleType.NEUTRAL, added)
	morale_neutral_increased.emit(added, self)
## 设置士气等级并广播
## @side_effect @emitter
func set_morale_level(level: int) -> void:
	morale_level = level
	morale_level_changed.emit(level)
## 清空三侧士气与获取序列并广播
## @side_effect @emitter
func clear_morale() -> void:
	morale_attack = 0
	morale_defense = 0
	morale_neutral = 0
	morale_sequence.clear()
	morale_cleared.emit()
## 直接设定各侧士气（不广播，兼容旧两参签名；三值非负且按 attack → defense → neutral 顺序钳制后按 攻、无类型、防 重建序列）
## @side_effect
func set_morale(attack: int, defense: int, neutral: int = 0) -> void:
	var threshold: int = get_current_morale_requirement()
	var safe_attack: int = clampi(attack, 0, threshold)
	var safe_defense: int = clampi(defense, 0, threshold - safe_attack)
	var safe_neutral: int = clampi(neutral, 0, threshold - safe_attack - safe_defense)
	morale_attack = safe_attack
	morale_defense = safe_defense
	morale_neutral = safe_neutral
	morale_sequence.clear()
	_append_morale_sequence(MoraleType.ATTACK, safe_attack)
	_append_morale_sequence(MoraleType.NEUTRAL, safe_neutral)
	_append_morale_sequence(MoraleType.DEFENSE, safe_defense)
## 增加行动点（下限 0）
## @side_effect
func add_ap(amount: int) -> void:
	AP += amount
	if AP < 0:
		AP = 0
## 扣减行动点（下限 0）
## @side_effect
func sub_ap(amount: int) -> void:
	AP -= amount
	if AP < 0:
		AP = 0
## 设定行动点（下限 0）
## @side_effect
func set_ap(value: int) -> void:
	AP = max(0, value)

#==internal==
## 计算本次增加战意在当前等级阈值下的实际可增量（非负且总和不超过阈值）。
## @pure
func _clamp_morale_increase(value: int) -> int:
	if value <= 0:
		return 0
	var threshold: int = get_current_morale_requirement()
	var current_total: int = morale_attack + morale_defense + morale_neutral
	var remaining: int = maxi(0, threshold - current_total)
	return mini(value, remaining)
## 向战意获取顺序序列尾部追加指定类型的次数。
## @internal
func _append_morale_sequence(morale_type: MoraleType, count: int) -> void:
	for _i: int in range(count):
		morale_sequence.append(morale_type)
