## 主游戏场景根：按启动参数 [LaunchContext] 决定是否额外实例化系统层。
extends Node2D

## 创建游戏时额外实例化系统层（服务器在其就绪时启动）；加入游戏保持无系统层
## 由常驻房间外壳托管时仅作为闲置牌桌，不装配系统层（真实内核由 RoomShell 启动时调用 mount_system）
## @side_effect
func _ready() -> void:
	var context: LaunchContext = GlobalRegistry.get_launch_context()
	if context.room_shell_hosted:
		return
	if context.mode != LaunchContext.Mode.CREATE:
		GlobalConsole._print("加入游戏：未装载系统层，本场景为客户端")
		return
	mount_system()

## 装配系统层内核（幂等）：已挂 System 时跳过
## @side_effect
func mount_system() -> void:
	if get_node_or_null("System") != null:
		return
	var system: System = System.new()
	system.name = &"System"
	add_child(system)
	move_child(system, 0)
