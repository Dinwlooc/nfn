## 房间场景层：承接外框/内框/牌桌底框与 2D 展开钩子。
extends Control

#==properties==
## 房间外框面板
@onready var outer_frame: Panel = $OuterFrame
## 房间内圈描边面板
@onready var inner_rim: Panel = $InnerRim
## 牌桌缩置区底框面板
@onready var table_bezel: Panel = $TableBezel

#==public_methods==
## 2D 展开钩子（阶段 1 占位）：后续接入进入房间的展开动效
## @hook
func play_expand_hook() -> void:
	pass

## 设置牌桌底框矩形范围（由 RoomShell 按牌桌缩置区外扩同步）
## @side_effect
func set_table_bezel_rect(rect: Rect2) -> void:
	var bezel: Panel = get_bezel_panel()
	if bezel == null:
		return
	bezel.position = rect.position
	bezel.size = rect.size

## 获取牌桌底框面板引用
## @nullable_pure
func get_bezel_panel() -> Panel:
	if table_bezel != null:
		return table_bezel
	return get_node_or_null(^"TableBezel") as Panel

## 获取房间外框装饰节点列表（供视口切换淡入淡出）
## @pure
func get_outer_frames() -> Array[Control]:
	var frames: Array[Control] = []
	var outer: Control = outer_frame if outer_frame != null else get_node_or_null(^"OuterFrame") as Control
	if outer != null:
		frames.append(outer)
	var inner: Control = inner_rim if inner_rim != null else get_node_or_null(^"InnerRim") as Control
	if inner != null:
		frames.append(inner)
	return frames
