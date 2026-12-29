## 标准对局模式（PVP）：实现 IGameMode，胜负评估委托纯规则 RuleVictory。
extends IGameMode
class_name StandardGameMode

## 胜负纯规则脚本（预加载常量；新建类名在无头模式不依赖全局类缓存）
const RuleVictoryScript: Script = preload("res://core/Class/GameMode/RuleVictory.gd")

## 评估阵营胜负：委托 RuleVictory（多于一个存活阵营返回 null）
## @override
func evaluate_victory(game_state: GameState) -> MatchResult:
	return RuleVictoryScript.evaluate(game_state)
## 开始一局：由 System 自身驱动开局命令，本模式无额外状态
## @override
func start_match(_match_config: Variant, _members: Array[RoomSeatData]) -> void:
	pass
## 生成观察者快照：由 System 快照构造器承担
## @override
func build_snapshot(_viewer_user_id: int) -> Variant:
	return null
## 停机并释放内核资源：由 System.shutdown_match 承担
## @override
func shutdown() -> void:
	pass
