## 大厅房间整体视图模型（纯数据，无节点依赖）
extends RefCounted

const LobbySeatView = preload("res://core/tscn/room_shell/lobby_seat_view.gd")
const LobbySpectatorView = preload("res://core/tscn/room_shell/lobby_spectator_view.gd")

#==properties==
## 房主用户 ID
var host_user_id: int = 0
## 本地玩家用户 ID
var self_user_id: int = 0
## 本地玩家是否为房主
var self_is_host: bool = false
## 房间最大席位数
var max_seat_count: int = 2
## 是否开启团队模式
var team_mode: bool = false
## 启用的队伍 ID 列表
var enabled_team_ids: PackedInt32Array = PackedInt32Array()
## 席位编排模式
var arrangement_mode: int = 0
## 席位视图列表
var seats: Array[LobbySeatView] = []
## 观战者视图列表
var spectators: Array[LobbySpectatorView] = []
## 本地玩家是否已准备
var self_ready: bool = false
## 本地玩家是否已就座
var self_is_seated: bool = false
## 本地玩家是否正在观战
var self_is_spectator: bool = false
## 是否存在空闲席位
var has_free_seat: bool = false
