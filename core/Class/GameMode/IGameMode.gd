## 对局模式最小契约：房间外壳只通过本接口挂载/卸载游戏内核；PVP 与未来 PVE 通过实现本接口替换。
@abstract
extends RefCounted
class_name IGameMode

## 开始一局：match_config 为对局配置对象（具体数据类由后续切片冻结），members 为参战席数据
@abstract func start_match(match_config: Variant, members: Array[RoomSeatData]) -> void
## 生成某观察者视角的权威快照（具体快照类型由 M2a 冻结，当前返回 Variant）
@abstract func build_snapshot(viewer_user_id: int) -> Variant
## 评估阵营胜负并返回对局结果
@abstract func evaluate_victory(game_state: GameState) -> MatchResult
## 停机并释放内核资源
@abstract func shutdown() -> void
