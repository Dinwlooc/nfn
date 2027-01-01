## 角色目标卡：把玩家的 HP/MP 变化转成受击演出，并驱动选中态的位移/缩放与图标浮动。
extends ItemFace

## 层视差运行时
const LayerParallaxRuntime = preload("res://core/Class/Face/Utils/LayerParallaxRuntime.gd")

#==vars==
## 选中图标节点
@onready var selected_icon: TextureRect = $SelectedIcon
## 角色容器节点（用于选中动画的位移/缩放）
@onready var character_container: Control = $CharacterPanel
## 角色动画节点（已封装受击动画）
@onready var character: CharacterFace = $CharacterPanel/Anchor/CharacterContainer
## 角色属性节点
@onready var properties: AreaFace = $AreaFaceSelf_Properties
## 防御区域节点
@onready var area_defence: AreaFace = $AreaFaceDenfence
## 手牌表现节点
@onready var area_hand: AreaFace = $AreaFaceHand
## 身份标签随动锚点（紧随立绘容器 CharacterPanel 左下角，随选中动画与视差同步移位）
@onready var _identity_anchor: Control = get_node_or_null(^"IdentityAnchor") as Control
## 玩家昵称标签（UserPack 权威昵称）
@onready var name_label: Label = get_node_or_null(^"IdentityAnchor/NameLabel") as Label
## 阵营徽标标签（team_id > 0 显示队号）
@onready var team_label: Label = get_node_or_null(^"IdentityAnchor/TeamLabel") as Label
## 在线状态标签（离线下显示离线）
@onready var status_label: Label = get_node_or_null(^"IdentityAnchor/StatusLabel") as Label
## 选中态补间槽位（同一时刻只保留一条）
var selection_tween: Tween = null
## 战意升级脉冲一次性补间槽位（同一时刻只保留一条）
var level_up_tween: Tween = null
## 层视差运行时实例
var _parallax: LayerParallaxRuntime = null
## 原始位置（用于还原图标）
var _icon_original_position: Vector2
## 原始大小（用于还原角色容器）
var _container_original_size: Vector2
## 原始位置（用于还原角色容器）
var _container_original_position: Vector2
## 原始缩放（用于还原角色容器）
var _container_original_scale: Vector2 = Vector2.ONE
## 属性节点的原始位置
var _properties_original_position: Vector2
## 属性节点的原始缩放
var _properties_original_scale: Vector2
## 已提交的选中状态（用于差量判定）
var _was_selected: bool = false
## 缓存的HP值（用于检测变化）
var _cached_hp: int = 0
## 缓存的MP值（用于检测变化）
var _cached_mp: int = 0
## 已播放过升级反馈的玩家 id（防重放门）
var _last_level_up_player_id: int = -1
## 已播放过升级反馈的最高等级（防重放门）
var _last_level_up_level: int = -1
## 缓存的玩家ID（用于伤害事件）
var _cached_player_id: int = 0
## 缓存的属性计算结果（留作扩展）
var _cached_properties: Dictionary = {}
## 对手卡面 Buff 显示条（挂在 Button 之下，保证悬停可达且点击可冒泡选中）
var _buff_bar: BuffBar = null
## Buff 显示条随动锚点（紧随立绘容器 CharacterPanel 下方，随选中动画与视差同步移位）
var _buff_bar_anchor: Control = null
## 身份标签锚点相对于 CharacterPanel 左下角的原始局部偏移（由场景初始布局采样）
var _identity_anchor_offset: Vector2 = Vector2.ZERO
#==consts==
## 选中动画时长（秒）
const SELECT_ANIMATION_DURATION: float = 0.2
## 选中动画缓动类型（先快后慢）
const SELECT_ANIMATION_EASE: Tween.EaseType = Tween.EASE_OUT
## 选中动画过渡类型
const SELECT_ANIMATION_TRANS: Tween.TransitionType = Tween.TRANS_QUAD
## 选中时，属性节点向右平移的偏移量（像素）
const PROPERTIES_SHIFT_X: float = 120.0
## 选中时，属性节点的缩放倍数
const PROPERTIES_SCALE: float = 1.0
## 选中图标的浮动幅度（像素）
const FLOAT_AMPLITUDE: float = 10.0
## 选中图标的浮动频率（赫兹，即每秒周期数）
const FLOAT_FREQUENCY: float = 0.004
## 选中时角色容器的缩放系数
const CONTAINER_SELECTED_SCALE: float = 0.95
## 选中展开属性面板时的渲染层级（置于邻卡之上）
const SELECTED_Z_INDEX: int = 10
## 升级脉冲高亮色
const LEVEL_UP_GLOW_COLOR: Color = Color(1.35, 1.18, 1.55, 1.0)
## 升级脉冲上浮偏移（像素）
const LEVEL_UP_HOP_OFFSET: float = -8.0
## 升级脉冲亮起上浮时长（秒）
const LEVEL_UP_PULSE_UP_TIME: float = 0.14
## 升级脉冲回落归位时长（秒）
const LEVEL_UP_PULSE_DOWN_TIME: float = 0.24
## Buff 显示条锚点相对立绘容器左下角的偏移（x 为左内缩，y 为底边下间距）
const BUFF_BAR_OFFSET: Vector2 = Vector2(8.0, 8.0)

#==record==
## 选中态目标位姿（四项总是成组使用）。
## @record
class SelectionPose:
	## 角色容器目标位置
	var container_position: Vector2
	## 角色容器目标尺寸
	var container_size: Vector2
	## 属性节点目标位置
	var properties_position: Vector2
	## 属性节点目标缩放
	var properties_scale: Vector2

	## 构造：记录四项目标位姿
	func _init(p_container_position: Vector2, p_container_size: Vector2, p_properties_position: Vector2, p_properties_scale: Vector2) -> void:
		container_position = p_container_position
		container_size = p_container_size
		properties_position = p_properties_position
		properties_scale = p_properties_scale

#==lifecycle==
## 就绪：记录原始位姿并让角色朝外。
## @override
func _ready() -> void:
	_icon_original_position = selected_icon.position
	_container_original_size = character_container.size
	_container_original_position = character_container.position
	_container_original_scale = character_container.scale
	_properties_original_position = properties.position
	_properties_original_scale = properties.scale
	character.set_mirrored(true)
	_setup_parallax()
	_buff_bar_anchor = get_node_or_null(^"Button/BuffBarAnchor") as Control
	_buff_bar = get_node_or_null(^"Button/BuffBarAnchor/BuffBar") as BuffBar
	_sync_buff_bar_anchor()
	if _identity_anchor != null and character_container != null:
		_identity_anchor_offset = _identity_anchor.position - character_container.get_transform() * Vector2(0.0, character_container.size.y)
	_sync_identity_anchor()
	if _buff_bar:
		_buff_bar.set_expanded(false, false)
	if properties and properties.has_signal(&"level_up_event_matched"):
		properties.connect(&"level_up_event_matched", tween_update)
## 退树时断开属性面板升级事件转发并清理升级补间。
## @override
func _exit_tree() -> void:
	if properties and properties.has_signal(&"level_up_event_matched") and properties.is_connected(&"level_up_event_matched", tween_update):
		properties.disconnect(&"level_up_event_matched", tween_update)
	level_up_tween = UIAnimationUtils.clear_tween(level_up_tween)
	_last_level_up_player_id = -1
	_last_level_up_level = -1
## 物理帧：更新视差、同步 Buff 与身份标签锚点并驱动选中图标浮动。
## @override
func _physics_process(delta: float) -> void:
	if _parallax != null:
		_parallax.update(delta, get_viewport().get_mouse_position())
	_sync_buff_bar_anchor()
	_sync_identity_anchor()
	if selected_icon.visible:
		_update_floating_icon()
## 建立层表：背板与子面板绝对写回；立绘连同剪切框一起走 CharacterPanel 的相对叠加；选中图标与主题背板各按深度随动。
## @internal
func _setup_parallax() -> void:
	_parallax = LayerParallaxRuntime.new()
	_parallax.setup(self, [], [])
	_add_parallax_layer(&"Backgound", 0.30)
	_add_parallax_layer(&"AreaFaceDenfence", 0.65)
	_add_parallax_layer(&"AreaFaceHand", 0.75)
	_parallax.add($CharacterPanel, 0.60, true, true)
	_parallax.add($SelectedIcon, 0.90, false)
	_bind_theme_parallax()
## 按节点名追加一层随动；节点缺失时跳过，便于能力面板暂时移除。
## @internal
func _add_parallax_layer(layer_name: StringName, depth: float) -> void:
	var layer: Node = get_node_or_null(NodePath(layer_name))
	if layer == null:
		return
	_parallax.add(layer, depth)
## 把主题背板并入同一套指针视差：装饰带与背板按同一深度表随动，不各走各的。
## @internal
func _bind_theme_parallax() -> void:
	var background: Node = get_node_or_null(^"PanelBackground")
	if background == null or not background.has_method(&"bind_parallax"):
		return
	background.call(&"bind_parallax", _parallax)
## 把角色配色下发到主题背板；无背板或无配置时不动。
## @internal
func _apply_theme_profile(profile_overriding: CharacterProfile) -> void:
	var background: Node = get_node_or_null(^"PanelBackground")
	if background == null or profile_overriding == null or not background.has_method(&"apply_profile"):
		return
	background.call(&"apply_profile", profile_overriding)

#==hooks==
## 数据更新：绑定新卡牌、接线子区域，并在同一张卡上比较 HP/MP 变化。
## @override
func data_update(new_item: RenderItem, _render_item: RenderEvent = RenderEvent.NULL_EVENT) -> void:
	if not new_item:
		return
	if _buff_bar:
		_buff_bar.bind_item(new_item)
		_buff_bar.set_expanded(new_item.selected, false)
	var button: Button = get_node(^"Button")
	if item == new_item:
		_handle_same_item_update(new_item)
		call_deferred(&"_refresh_ui")
		return
	if item:
		button.button_down.disconnect(item.request_selecting)
		button.button_down.disconnect(item.request_dragging)
		button.button_up.disconnect(item.request_dragging)
	if new_item.data.peer_id == multiplayer.get_unique_id():
		queue_free()
		return
	item = new_item
	button.button_down.connect(item.request_selecting)
	button.button_down.connect(item.request_dragging)
	button.button_up.connect(item.request_dragging)
	properties.set_player(item)
	properties.set_render_context(item.render_context)
	area_defence.request_area(RenderArea.DefaultArea.DEFENCE, item.data.get_id())
	area_defence.set_render_context(item.render_context)
	area_defence.set_player(item)
	area_hand.request_area(RenderArea.DefaultArea.HAND, item.data.get_id())
	area_hand.set_render_context(item.render_context)
	item.set_item_size(size)
	_init_cached_stats()
	_apply_character_theme()
	call_deferred(&"_refresh_ui")
## 补间更新：先提交选中态差量，再处理伤害与战意升级事件。
## @override
func tween_update(render_event: RenderEvent = RenderEvent.NULL_EVENT) -> void:
	_update_selected_effects()
	var event_type: StringName = render_event.get_type()
	if event_type == RenderEvent.DefaultType.DAMAGED:
		_handle_damage_event(render_event)
	if event_type == RenderEvent.DefaultType.MORALE_LEVEL_UP:
		_handle_level_up_event(render_event)
## 重置卡面到初始状态（用于回收复用）：清槽位、瞬时归位、清缓存。
## @override
func reset() -> void:
	super.reset()
	if _buff_bar:
		_buff_bar.clear()
		_buff_bar.set_expanded(false, false)
	properties.set_player(null)
	item = null
	_was_selected = false
	selection_tween = UIAnimationUtils.clear_tween(selection_tween)
	level_up_tween = UIAnimationUtils.clear_tween(level_up_tween)
	character.stop_damage_animation()
	_restore_original_pose()
	_cached_hp = 0
	_cached_mp = 0
	_last_level_up_player_id = -1
	_last_level_up_level = -1
	_cached_player_id = 0
	_cached_properties.clear()
	if name_label != null:
		name_label.text = ""
	if team_label != null:
		team_label.text = ""
	if status_label != null:
		status_label.text = ""

#==tween==
## 选中态：按目标态装配并提交补间（单槽位提交）。
## @atomic
func tween_selected(selected: bool) -> void:
	_was_selected = selected
	z_index = SELECTED_Z_INDEX if selected else 0
	if _buff_bar:
		_buff_bar.set_expanded(selected, true)
	var tween: Tween = create_tween()
	do_selected(tween, character_container, properties, _build_selection_pose(selected))
	tween.finished.connect(_sync_buff_bar_anchor)
	tween.finished.connect(_sync_identity_anchor)
	selection_tween = UIAnimationUtils.replace_tween(selection_tween, tween)
	selected_icon.visible = selected
	if not selected:
		selected_icon.position = _icon_original_position
## 选中态装配：角色容器与属性节点并行位移、缩放。
## @atomic
static func do_selected(tween: Tween, container: Control, properties_overriding: Control, pose: SelectionPose) -> void:
	tween.set_ease(SELECT_ANIMATION_EASE)
	tween.set_trans(SELECT_ANIMATION_TRANS)
	tween.parallel().tween_property(container, ^"position", pose.container_position, SELECT_ANIMATION_DURATION)
	tween.parallel().tween_property(container, ^"size", pose.container_size, SELECT_ANIMATION_DURATION)
	tween.parallel().tween_property(properties_overriding, ^"position", pose.properties_position, SELECT_ANIMATION_DURATION)
	tween.parallel().tween_property(properties_overriding, ^"scale", pose.properties_scale, SELECT_ANIMATION_DURATION)
## 升级一次性演出入口：目标卡亮起并轻幅上浮脉冲后归位。
## @hook
func play_level_up_animation() -> void:
	modulate = Color.WHITE
	position.y = 0.0
	var tween: Tween = create_tween()
	do_level_up_pulse(tween, self)
	level_up_tween = UIAnimationUtils.replace_tween(level_up_tween, tween)
## 升级脉冲装配：目标卡亮起并轻幅上浮后平滑回位。
## @atomic @seam
static func do_level_up_pulse(
	tween: Tween,
	target: Control,
	glow_color_overriding: Color = LEVEL_UP_GLOW_COLOR,
	hop_offset_overriding: float = LEVEL_UP_HOP_OFFSET,
	up_duration_overriding: float = LEVEL_UP_PULSE_UP_TIME,
	down_duration_overriding: float = LEVEL_UP_PULSE_DOWN_TIME
) -> void:
	tween.set_parallel(true)
	tween.tween_property(target, ^"modulate", glow_color_overriding, up_duration_overriding) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(target, ^"position:y", hop_offset_overriding, up_duration_overriding) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.chain()
	tween.set_parallel(true)
	tween.tween_property(target, ^"modulate", Color.WHITE, down_duration_overriding) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tween.tween_property(target, ^"position:y", 0.0, down_duration_overriding) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)

#==internal==
## 处理同一物品的数据更新（数值变化）
## @internal
func _handle_same_item_update(new_item: RenderItem) -> void:
	var hp_change: int = _cached_hp - new_item.data.HP
	var mp_change: int = _cached_mp - new_item.data.MP
	if hp_change != 0 or mp_change != 0:
		_send_damage_event(hp_change, mp_change)
	_cached_hp = new_item.data.HP
	_cached_mp = new_item.data.MP

## 按玩家数据中的角色渲染键解析角色配置，并驱动立绘与属性面板的主题（属性面板是本场景组件，不经公共数据）。
## @internal
func _apply_character_theme() -> void:
	if item == null or item.data == null:
		return
	var player_pack: PlayerPack = item.data as PlayerPack
	if player_pack == null:
		return
	var profile: CharacterProfile = CharacterFace.resolve_character_profile(player_pack.character_name)
	if profile == null:
		return
	character.apply_character_profile(profile)
	if properties.has_method(&"apply_character_profile"):
		properties.call(&"apply_character_profile", profile)
	_apply_theme_profile(profile)
## 初始化或重置缓存值（根据当前item）
## @internal
func _init_cached_stats() -> void:
	if not item:
		_cached_hp = 0
		_cached_mp = 0
		_last_level_up_player_id = -1
		_last_level_up_level = -1
		_cached_player_id = 0
		return
	_cached_hp = item.data.HP
	_cached_mp = item.data.MP
	_last_level_up_player_id = -1
	_last_level_up_level = -1
	_cached_player_id = item.data.get_id()
	_cached_properties.clear()
## 生成伤害渲染事件并直接交给内部处理器
## @internal
func _send_damage_event(hp_change: int, mp_change: int) -> void:
	var event: RenderEvent = RenderEvent.new()
	event.set_type(RenderEvent.DefaultType.DAMAGED)
	event.config[&"player_id"] = _cached_player_id
	event.config[&"hp_damage"] = hp_change
	event.config[&"mp_damage"] = mp_change
	_handle_damage_event(event)
## 刷新界面（根据数据重绘）
## @internal
func _refresh_ui() -> void:
	if not item:
		return
	_refresh_identity_labels()
## 刷新玩家卡身份标识：UserPack 权威昵称、PlayerPack 队标与在线态
## @side_effect
func _refresh_identity_labels() -> void:
	if item == null or item.data == null or not (item.data is PlayerPack):
		return
	var player_pack: PlayerPack = item.data as PlayerPack
	if name_label != null:
		name_label.text = _resolve_player_name(player_pack)
	if team_label != null:
		var team_id: int = int(player_pack.team_id)
		team_label.text = "队%d" % team_id if team_id > 0 else ""
	if status_label != null:
		status_label.text = "" if _is_player_online(player_pack.get_id()) else "离线"
## 经会话层读取对局玩家 id 的 UserPack 权威昵称（无会话层时回落默认名）
## @pure
func _resolve_player_name(player_pack: PlayerPack) -> String:
	var session: Node = GlobalTransport.room_endpoint
	if session != null and session.has_method(&"get_user_name_by_player_id"):
		var resolved: String = String(session.get_user_name_by_player_id(player_pack.get_id()))
		if not resolved.is_empty():
			return resolved
	return "玩家%d" % player_pack.get_id()
## 经会话层读取对局玩家 id 的在线态（无会话层时按在线）
## @pure
func _is_player_online(player_id: int) -> bool:
	var session: Node = GlobalTransport.room_endpoint
	if session != null and session.has_method(&"is_user_online_by_player_id"):
		return bool(session.is_user_online_by_player_id(player_id))
	return true
## 按目标选中态构造位姿记录。
## @internal
func _build_selection_pose(selected: bool) -> SelectionPose:
	var container_position: Vector2 = Vector2.ZERO if selected else _container_original_position
	var container_size: Vector2 = size * CONTAINER_SELECTED_SCALE if selected else _container_original_size
	var properties_position: Vector2 = _properties_original_position + Vector2(PROPERTIES_SHIFT_X, 0) if selected else _properties_original_position
	var properties_scale: Vector2 = _properties_original_scale * PROPERTIES_SCALE if selected else _properties_original_scale
	return SelectionPose.new(container_position, container_size, properties_position, properties_scale)
## 选中态差量提交：状态未变则早退。
## @internal
func _update_selected_effects() -> void:
	if not is_instance_valid(item):
		return
	var is_selected: bool = item.selected
	if is_selected == _was_selected:
		return
	tween_selected(is_selected)
## 瞬时写回未选中位姿（回收路径禁止建补间）。
## @internal
func _restore_original_pose() -> void:
	z_index = 0
	modulate = Color.WHITE
	position = Vector2.ZERO
	character_container.position = _container_original_position
	character_container.size = _container_original_size
	character_container.scale = _container_original_scale
	properties.position = _properties_original_position
	properties.scale = _properties_original_scale
	_sync_buff_bar_anchor()
	_sync_identity_anchor()
	selected_icon.visible = false
	selected_icon.position = _icon_original_position
## 同步 Buff 显示条锚点至立绘容器 CharacterPanel 下方，随其位置、底边与视差变化。
## @internal
func _sync_buff_bar_anchor() -> void:
	if not _buff_bar_anchor or not character_container:
		return
	var button: Control = _buff_bar_anchor.get_parent() as Control
	var button_offset: Vector2 = button.position if button else Vector2.ZERO
	var anchor_card_pos: Vector2 = Vector2(
		character_container.position.x + BUFF_BAR_OFFSET.x,
		character_container.position.y + character_container.size.y + BUFF_BAR_OFFSET.y
	)
	_buff_bar_anchor.position = anchor_card_pos - button_offset
	_buff_bar_anchor.scale = character_container.scale
## 同步身份标签锚点至 CharacterPanel 左下角加原始偏移（不继承面板缩放与裁剪）。
## @internal
func _sync_identity_anchor() -> void:
	if _identity_anchor == null or character_container == null:
		return
	_identity_anchor.position = character_container.get_transform() * Vector2(0.0, character_container.size.y) + _identity_anchor_offset
## 更新选中图标的浮动效果（逐帧程序化通道，不占补间槽位）
## @internal
func _update_floating_icon() -> void:
	var offset: float = FLOAT_AMPLITUDE * sin(Time.get_ticks_msec() * FLOAT_FREQUENCY)
	selected_icon.position = _icon_original_position + Vector2(0, offset) + _parallax.shift_of(selected_icon)
## 处理受击事件（转发给 CharacterFace）
## @external
func _handle_damage_event(event: RenderEvent) -> void:
	var player_id: int = event.config.get(&"player_id", 0)
	var hp_damage: int = event.config.get(&"hp_damage", 0)
	var mp_damage: int = event.config.get(&"mp_damage", 0)
	if hp_damage == 0 and mp_damage == 0:
		return
	if not item or not item.data:
		return
	if player_id != item.data.get_id():
		return
	if not character:
		return
	var data: PlayerPack = item.data as PlayerPack
	var current_hp: int = data.HP
	var max_hp: int = data.modified_HP_max
	var remaining_ratio: float = float(current_hp) / float(max_hp) if max_hp > 0 else 1.0
	character.play_damage_animation(hp_damage, mp_damage, remaining_ratio)
## 处理战意升级事件：按 player_id 过滤并通过防重放门后触发升级脉冲反馈。
## @internal
func _handle_level_up_event(event: RenderEvent) -> void:
	if not item or not item.data:
		return
	var player_id: int = int(event.config.get(&"player_id", -1))
	var new_level: int = int(event.config.get(&"new_level", 0))
	if player_id != item.data.get_id() or new_level <= 0:
		return
	if _last_level_up_player_id == player_id and new_level <= _last_level_up_level:
		return
	_last_level_up_player_id = player_id
	_last_level_up_level = new_level
	play_level_up_animation()
