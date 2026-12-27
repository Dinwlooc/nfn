## 启动上下文：菜单写入、主场景读取的启动期参数；`room_shell_hosted` 与 `room_shell_click_start` 为房间外壳托管期的运行期只写状态（由 RoomShell 维护，其他节点只读）；新增启动参数一律在此扩展。
extends RefCounted
class_name LaunchContext
#==types==
## 进入模式
enum Mode {
	## 创建游戏：主场景额外实例化 [System]，由其启动服务器
	CREATE,
	## 加入游戏：不实例化 [System]，场景内没有系统层
	JOIN,
}
#==vars==
## 当前进入模式
## @context
var mode: Mode = Mode.CREATE
## 创建游戏时请求的监听端口，0 表示随机分配
## @context
var server_port: int = 0
## 加入游戏时的目标主机
## @context
var host: String = ""
## 加入游戏时的完整连接地址（ws:// 或 wss://）
## @context
var join_url: String = ""
## 是否由常驻房间外壳托管（为真时 main_game 作为闲置牌桌跳过 System 自动装配）
## @context
var room_shell_hosted: bool = false
## 房间外壳内是否允许牌桌点击启动（仅未开局且房间内只有房主并已连接时为真，由 RoomShell 维护）
## @context
var room_shell_click_start: bool = false
## 仅房主点击启动状态变化广播
signal room_shell_click_start_changed(enabled: bool)
## 设置仅房主点击启动状态，仅在值变化时广播（供 GameHintProvider 与 StartArea 同步）
## @side_effect
func set_room_shell_click_start(enabled: bool) -> void:
	if room_shell_click_start == enabled:
		return
	room_shell_click_start = enabled
	room_shell_click_start_changed.emit(enabled)
