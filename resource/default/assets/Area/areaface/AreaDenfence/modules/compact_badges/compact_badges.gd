## 守区紧凑徽标模块：承载守区归属、顶层与次层紧凑徽标图标、着色、原生悬浮提示与守区归属文本。
extends Control

#==consts==
## 归属本地玩家徽标颜色（金）
const COLOR_OWNER_LOCAL: Color = Color(1.0, 0.84, 0.42, 1.0)
## 归属其他玩家徽标颜色（青）
const COLOR_OWNER_OTHER: Color = Color(0.55, 0.85, 1.0, 1.0)
## 顶层牌徽标颜色（金）
const COLOR_TOP_CREST: Color = Color(1.0, 0.86, 0.45, 1.0)
## 次层牌徽标颜色（蓝）
const COLOR_SECOND_CREST: Color = Color(0.68, 0.86, 1.0, 1.0)

#==vars==
## 守区归属徽标容器（挂载 tooltip_text）
@onready var _owner_badge: Control = get_node_or_null(^"OwnerBadge") as Control
## 守区归属徽标图标
@onready var _owner_crest: TextureRect = get_node_or_null(^"OwnerBadge/OwnerCrest") as TextureRect
## 顶层牌徽标容器（挂载 tooltip_text）
@onready var _top_badge: Control = get_node_or_null(^"TopBadge") as Control
## 顶层牌徽标图标
@onready var _top_crest: TextureRect = get_node_or_null(^"TopBadge/TopCrest") as TextureRect
## 次层牌徽标容器（挂载 tooltip_text）
@onready var _second_badge: Control = get_node_or_null(^"SecondBadge") as Control
## 次层牌徽标图标
@onready var _second_crest: TextureRect = get_node_or_null(^"SecondBadge/SecondCrest") as TextureRect
## 守区归属文本标签（显示玩家/你/玩家昵称）
@onready var _owner_name_label: Label = get_node_or_null(^"OwnerBadge/OwnerNameLabel") as Label

#==lifecycle==
## 就绪：确保徽标子节点引用就绪。
## @override
func _ready() -> void:
	_ensure_nodes()

#==public==
## 按状态数据刷新三个徽标的悬浮提示、图标着色与可见性，并刷新守区归属文本；次层隐藏时清空其提示文本。
## @internal
@warning_ignore("unused_parameter")
func apply_state(
	owner_tooltip: String,
	top_tooltip: String,
	second_tooltip: String,
	show_second: bool,
	owner_is_local: bool,
	top_is_local: bool,
	second_is_local: bool,
	owner_label: String = ""
) -> void:
	_ensure_nodes()
	if _owner_badge != null:
		_owner_badge.tooltip_text = owner_tooltip
		_owner_badge.visible = true
	if _owner_crest != null:
		_owner_crest.modulate = COLOR_OWNER_LOCAL if owner_is_local else COLOR_OWNER_OTHER
	if _owner_name_label != null:
		_owner_name_label.text = owner_label
		_owner_name_label.visible = not owner_label.is_empty()
	if _top_badge != null:
		_top_badge.tooltip_text = top_tooltip
		_top_badge.visible = true
	if _top_crest != null:
		_top_crest.modulate = COLOR_TOP_CREST
	if _second_badge != null:
		_second_badge.tooltip_text = second_tooltip if show_second else ""
		_second_badge.visible = show_second
	if _second_crest != null:
		_second_crest.modulate = COLOR_SECOND_CREST
## 清空三个徽标的悬浮提示文本并隐藏徽标。
## @internal
func clear() -> void:
	_ensure_nodes()
	if _owner_badge != null:
		_owner_badge.tooltip_text = ""
		_owner_badge.visible = false
	if _owner_name_label != null:
		_owner_name_label.text = ""
		_owner_name_label.visible = false
	if _top_badge != null:
		_top_badge.tooltip_text = ""
		_top_badge.visible = false
	if _second_badge != null:
		_second_badge.tooltip_text = ""
		_second_badge.visible = false

#==internal==
## 确保徽标节点引用就绪（兼容实例未入树时直接调用）。
## @internal
func _ensure_nodes() -> void:
	if _owner_badge == null:
		_owner_badge = get_node_or_null(^"OwnerBadge") as Control
	if _owner_crest == null:
		_owner_crest = get_node_or_null(^"OwnerBadge/OwnerCrest") as TextureRect
	if _top_badge == null:
		_top_badge = get_node_or_null(^"TopBadge") as Control
	if _top_crest == null:
		_top_crest = get_node_or_null(^"TopBadge/TopCrest") as TextureRect
	if _second_badge == null:
		_second_badge = get_node_or_null(^"SecondBadge") as Control
	if _second_crest == null:
		_second_crest = get_node_or_null(^"SecondBadge/SecondCrest") as TextureRect
	if _owner_name_label == null:
		_owner_name_label = get_node_or_null(^"OwnerBadge/OwnerNameLabel") as Label
