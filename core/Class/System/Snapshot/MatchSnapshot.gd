## M2a-1 权威全量快照数据对象（服务端内部 DTO；线协议与序列化由 M2a-2 定义）。
## 快照只持有新生成的数据包副本，不引用 Area/Player/Buff 实例或实体 last_pack 缓存。
extends RefCounted
## 快照线协议版本（末尾追加 winner_player_ids 后为 4；旧版拒解码）
var protocol_version: int = 4
## 是否全量快照（线上恒为 true，解码端拒绝 false）
var is_full_update: bool = true

## 区域快照：可见区域带卡牌包，不可见/他人私有区域只带 card_count
class AreaSnapshot extends RefCounted:
	var player_id: int = 0
	var area_name: StringName = &""
	var visibility: int = 0
	var card_count: int = 0
	var cards: Array[ItemPack] = []

## 宿主 Buff 快照
class BuffSnapshot extends RefCounted:
	var host_type: StringName = &""
	var host_id: int = 0
	var packs: Array[BuffPack] = []

## 阶段快照（主阶段位点 0 或临时阶段栈位点）
class StageSnapshot extends RefCounted:
	var site: int = 0
	var pack: StagePack = null
	var is_current: bool = false
	var is_paused: bool = false
	var time_limit: float = 0.0

## 席位控制权快照
class SeatSnapshot extends RefCounted:
	var player_id: int = 0
	var peer_id: int = 0
	var seat_index: int = -1
	var team_id: int = 0
	var control_epoch: int = 0
	var is_ai: bool = false

var match_id: int = 0
var match_seq: int = 0
## 服务端渲染包序号（快照抓取时的当前值；增量重放游标）
var render_seq: int = 0
var viewer_user_id: int = 0
var local_player_id: int = 0
var areas: Array[AreaSnapshot] = []
var players: Array[PlayerPack] = []
var buffs: Array[BuffSnapshot] = []
var stages: Array[StageSnapshot] = []
var main_stage_index: int = -1
var main_stage_name: StringName = &""
var current_stage_name: StringName = &""
var current_player_id: int = 0
var timer_remaining: float = 0.0
var timer_paused: bool = false
var responsive_player_ids: PackedInt32Array = PackedInt32Array()
var seats: Array[SeatSnapshot] = []
## 是否处于 SETTLING 终局结算态
var is_settling: bool = false
## 终局胜方 team_id 列表（平局为空）
var winner_team_ids: PackedInt32Array = PackedInt32Array()
## 终局是否平局
var is_draw: bool = false
## 终局胜方玩家 id 列表（团队战与各自为战均含获胜阵营全员，含阵亡；平局为空）
var winner_player_ids: PackedInt32Array = PackedInt32Array()
