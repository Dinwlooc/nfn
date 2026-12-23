## 玩家自己的角色面板：把角色卡对位到角色立绘位置，并把伤害事件转给角色受击动画。
extends AreaFace

#==vars==
## 角色形象容器
@onready var character_container: CharacterFace = $BackgoundCharacter/CharacterContainer
## 角色立绘
@onready var character: Sprite2D = $BackgoundCharacter/CharacterContainer/Character
## 角色背板
@onready var background: ColorRect = $Backgound
## 角色背板容器
@onready var background_character: ColorRect = $BackgoundCharacter
## 选择按钮
@onready var select_button: Button = $SelectButton
## 选中图标
@onready var selected_icon: TextureRect = $BackgoundCharacter/SelectedIcon
## Buff 显示条视差锚点（位于立绘下方空带）
@onready var buff_bar_anchor: Control = get_node_or_null(^"BuffBarAnchor") as Control
## 本地玩家 Buff 显示条（恒展开）
@onready var buff_bar: BuffBar = get_node_or_null(^"BuffBarAnchor/BuffBar") as BuffBar
## 角色卡应处的全局位置
var character_position: Vector2
## 角色卡对位补间槽位
var layout_tween: Tween = null
## 面板屏内位（就绪时记录一次）
var _original_position: Vector2
## 面板移入补间槽位
var panel_tween: Tween = null
## 战意升级脉冲一次性补间槽位
var level_up_tween: Tween = null

## 层视差运行时实例
## 选中图标原始位置（用于还原与浮动基准）
var _icon_original_position: Vector2
## 已提交的选中态（用于差量判定）
var _was_selected: bool = false
var _parallax: LayerParallaxRuntime = null
## 已发布到公共渲染数据的键（空表示未发布）
var _published_color_scheme_key: StringName = &""
## 已播放过升级脉冲的玩家 id（防重放门）
var _last_level_up_player_id: int = -1
## 已播放过升级脉冲的最高等级（防重放门）
var _last_level_up_level: int = -1
#==consts==
## 角色卡对位补间时长（秒）
const CARD_MOVE_TIME: float = 0.1
## 面板移入补间时长（秒）
## 选中图标浮动幅度（像素）
const FLOAT_AMPLITUDE: float = 10.0
## 选中图标浮动频率（赫兹，即每秒周期数）
const FLOAT_FREQUENCY: float = 0.004
const PANEL_ENTER_TIME: float = 0.3
## 升级脉冲高亮色
const LEVEL_UP_GLOW_COLOR: Color = Color(1.35, 1.18, 1.55, 1.0)
## 升级脉冲亮起时长（秒）
const LEVEL_UP_PULSE_UP_TIME: float = 0.14
## 升级脉冲回落时长（秒）
const LEVEL_UP_PULSE_DOWN_TIME: float = 0.24
## 层视差运行时
const LayerParallaxRuntime = preload("res://core/Class/Face/Utils/LayerParallaxRuntime.gd")

#==lifecycle==
## 就绪：登记玩家区并接线尺寸/按钮回调。
## @override
func _ready() -> void:
	request_area(RenderArea.DefaultArea.PLAYERS)
	_setup_character_pivot.call_deferred()
	character_container.resized.connect(_update_character_pivot)
	_setup_parallax()
	if buff_bar:
		buff_bar.set_expanded(true, false)
	select_button.pressed.connect(_on_select_button_pressed)
	_icon_original_position = selected_icon.position
	_original_position = position
	position = UIAnimationUtils.compute_offscreen_position(self, get_viewport_rect().size)

#==parallax==
## 建立层表：背板最远、立绘中层、能力条最近；选择按钮不参与位移。
## @internal
func _setup_parallax() -> void:
	_parallax = LayerParallaxRuntime.new()
	_parallax.setup(self, [], [])
	_add_parallax_layer(&"Backgound", 0.30)
	_add_parallax_layer(&"BackgoundCharacter", 0.55)
	_add_parallax_layer(&"BackgoundAbility", 0.80)
	_add_parallax_layer(&"BuffBarAnchor", 0.85)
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
func _apply_theme_profile(profile: CharacterProfile) -> void:
	var background: Node = get_node_or_null(^"PanelBackground")
	if background == null or profile == null or not background.has_method(&"apply_profile"):
		return
	background.call(&"apply_profile", profile)
## 每帧：按指针位置更新层视差
## @override
func _process(delta: float) -> void:
	if _parallax != null:
		_parallax.update(delta, get_viewport().get_mouse_position())
	if selected_icon.visible:
		_update_floating_icon()

#==hooks==
## 进入区域：向区域广播一次入区渲染请求。
## @override
func on_into_area() -> void:
	if area:
		area.render_requested.emit(RenderEvent.new(RenderEvent.DefaultType.INTO_AREA))
## 离开区域：向区域广播一次出区渲染请求。
## @override
func on_outto_area() -> void:
	if area:
		area.render_requested.emit(RenderEvent.new(RenderEvent.DefaultType.OUTTO_AREA))
## 渲染更新：重算角色卡应处位置。
## @override
func render_update(render_event: RenderEvent = RenderEvent.NULL_EVENT) -> void:
	character_position = position + background.position
	tween_update(render_event)
## 补间更新：处理伤害、升级事件并提交角色卡对位。
## @override
func tween_update(render_event: RenderEvent = RenderEvent.NULL_EVENT) -> void:
	var event_type: StringName = render_event.get_type()
	if event_type == RenderEvent.DefaultType.DAMAGED:
		_handle_damage_event(render_event)
	if event_type == RenderEvent.DefaultType.MORALE_LEVEL_UP:
		_handle_level_up_event(render_event)
	_update_selected_effects()
	card_move()
## 区域接入：额外订阅本地玩家出现事件。
## @override @signal_listener
func _connect_to_area(target_area: RenderArea) -> void:
	super._connect_to_area(target_area)
	_watch_game_start(target_area)
	if target_area is not RenderAreaPlayers:
		return
	if target_area.local_player:
		_on_local_player_received(target_area.local_player)
	if not target_area.local_player_received.is_connected(_on_local_player_received):
		target_area.local_player_received.connect(_on_local_player_received)
## 区域断开：取消本地玩家监听后交给父类清理。
## @override @signal_listener
func _disconnect_from_area(target_area: RenderArea) -> void:
	if target_area is RenderAreaPlayers:
		if target_area.local_player_received.is_connected(_on_local_player_received):
			target_area.local_player_received.disconnect(_on_local_player_received)
	if render_context and _published_color_scheme_key != &"":
		render_context.unregister_render_data(_published_color_scheme_key)
		_published_color_scheme_key = &""
	if buff_bar:
		buff_bar.clear()
	_last_level_up_player_id = -1
	_last_level_up_level = -1
	_unwatch_game_start(target_area)
	super._disconnect_from_area(target_area)

## 离树时清理 Buff 显示条绑定与升级补间槽位。
## @override
func _exit_tree() -> void:
	level_up_tween = UIAnimationUtils.clear_tween(level_up_tween)
	modulate = Color.WHITE
	_last_level_up_player_id = -1
	_last_level_up_level = -1
	if buff_bar:
		buff_bar.clear()
	super._exit_tree()

## 发布角色渲染色系数据：把本区角色配置写入渲染上下文的公共数据。
## @internal
func _publish_render_color_scheme(local_player: RenderItem) -> void:
	if local_player == null:
		return
	var player_pack: PlayerPack = local_player.data as PlayerPack
	if player_pack == null:
		return
	var character_profile: CharacterProfile = CharacterFace.resolve_character_profile(player_pack.character_name)
	if character_profile != null:
		character_container.apply_character_profile(character_profile)
	_published_color_scheme_key = RenderContext.character_color_scheme_key(local_player.get_id())
	character_container.register_render_color_scheme(render_context, local_player.get_id())
	_apply_theme_profile(character_profile)

#==tween==
## 角色卡对位：把本地玩家卡补间到角色立绘位置；已在位时由卫语句拦住。
## @atomic
func card_move(_render_event: RenderEvent = RenderEvent.NULL_EVENT) -> void:
	if not area or area.items_pool.is_empty() or not area.local_player:
		return
	if area.local_player.position == character_position:
		return
	var tween: Tween = create_tween()
	do_card_align(tween, area.local_player, character_position)
	layout_tween = UIAnimationUtils.replace_tween(layout_tween, tween)
## 对位装配：单卡位移到目标。
## @atomic
static func do_card_align(tween: Tween, card: RenderItem, target_position_overriding: Vector2) -> void:
	tween.tween_property(card, ^"position", target_position_overriding, CARD_MOVE_TIME).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
## 升级一次性演出入口：我方角色面板亮起脉冲后回落。
## @hook
func play_level_up_animation() -> void:
	modulate = Color.WHITE
	var tween: Tween = create_tween()
	do_level_up_pulse(tween, self)
	level_up_tween = UIAnimationUtils.replace_tween(level_up_tween, tween)
## 升级脉冲装配：令目标亮起后恢复原色。
## @atomic @seam
static func do_level_up_pulse(
	tween: Tween,
	target: CanvasItem,
	glow_color_overriding: Color = LEVEL_UP_GLOW_COLOR,
	up_duration_overriding: float = LEVEL_UP_PULSE_UP_TIME,
	down_duration_overriding: float = LEVEL_UP_PULSE_DOWN_TIME
) -> void:
	tween.tween_property(target, ^"modulate", glow_color_overriding, up_duration_overriding) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(target, ^"modulate", Color.WHITE, down_duration_overriding) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)

#==panel_entry==
## 订阅开局标志：首个阶段渲染请求到达后把面板移回屏内位；已开局则立即移入
## @signal_listener
func _watch_game_start(target_area: RenderArea) -> void:
	var state: RenderStateManager = target_area.render_context.state_manager if target_area.render_context else null
	if not state:
		return
	if state.game_started:
		_enter_panel()
		return
	if not state.game_started_notified.is_connected(_on_game_started):
		state.game_started_notified.connect(_on_game_started, CONNECT_ONE_SHOT)
## 退订开局标志
## @signal_listener
func _unwatch_game_start(target_area: RenderArea) -> void:
	var state: RenderStateManager = target_area.render_context.state_manager if target_area.render_context else null
	if state and state.game_started_notified.is_connected(_on_game_started):
		state.game_started_notified.disconnect(_on_game_started)
## 开局：把面板补间回屏内位
## @signal_listener
func _on_game_started() -> void:
	_enter_panel()
## 面板移入：从屏外位补间回屏内位，完成后重算角色卡对位
## @atomic
func _enter_panel() -> void:
	var tween: Tween = create_tween()
	UIAnimationUtils.do_panel_enter(tween, self, _original_position, PANEL_ENTER_TIME)
	tween.finished.connect(render_update)
	panel_tween = UIAnimationUtils.replace_tween(panel_tween, tween)

#==internal==
## 延迟设置角色枢轴（等待容器尺寸就绪）
## @internal
func _setup_character_pivot() -> void:
	_update_character_pivot()
## 把枢轴设到容器底部中心（便于缩放与受击动画）
## @internal
func _update_character_pivot() -> void:
	character_container.pivot_offset = Vector2(
		character_container.size.x / 2.0,
		character_container.size.y
	)
## 选中态：读取本地玩家的选中标志并做差量提交；未变化即早退。
## @internal
func _update_selected_effects() -> void:
	if not area or not (area is RenderAreaPlayers) or area.local_player == null:
		return
	var is_selected: bool = area.local_player.selected
	if is_selected == _was_selected:
		return
	_was_selected = is_selected
	selected_icon.visible = is_selected
	if is_selected:
		return
	selected_icon.position = _icon_original_position
## 选中图标浮动：逐帧程序化通道，不占补间槽位。
## @internal
func _update_floating_icon() -> void:
	var offset: float = FLOAT_AMPLITUDE * sin(Time.get_ticks_msec() * FLOAT_FREQUENCY)
	selected_icon.position = _icon_original_position + Vector2(0, offset)
## 本地玩家接收：设置卡片尺寸并绑定 Buff 显示条
## @signal_listener
func _on_local_player_received(local_player: RenderItem) -> void:
	_last_level_up_player_id = -1
	_last_level_up_level = -1
	_bind_buff_bar(local_player)
	if local_player == null:
		return
	_was_selected = local_player.selected
	selected_icon.visible = _was_selected
	local_player.set_item_size(background.size)
	_publish_render_color_scheme(local_player)
## 绑定或清空角色卡底部的 Buff 显示条（我方恒展开）
## @internal
func _bind_buff_bar(local_player: RenderItem) -> void:
	if not buff_bar:
		buff_bar = get_node_or_null(^"BuffBarAnchor/BuffBar") as BuffBar
	if not buff_bar:
		return
	if local_player == null:
		buff_bar.clear()
		buff_bar.set_expanded(true, false)
		return
	buff_bar.bind_item(local_player)
	buff_bar.set_expanded(true, false)
## 处理伤害事件（触发角色受击动画）
## @external
func _handle_damage_event(event: RenderEvent) -> void:
	var player_id: int = event.config.get(&"player_id", 0)
	var hp_damage: int = event.config.get(&"hp_damage", 0)
	var mp_damage: int = event.config.get(&"mp_damage", 0)
	if not area or not (area is RenderAreaPlayers) or area.local_player == null:
		return
	if player_id != area.local_player.get_id():
		return
	var player_data: PlayerPack = area.render_context.get_render_item_by_id(PlayerPack.get_class_name_static(), player_id).data
	var remaining_hp_ratio: float = float(player_data.HP) / float(player_data.modified_HP_max)
	if character_container:
		character_container.play_damage_animation(hp_damage, mp_damage, remaining_hp_ratio)
## 处理战意升级事件：按 player_id 过滤本地玩家并经防重放门后触发升级反馈。
## @internal
func _handle_level_up_event(event: RenderEvent) -> void:
	if not area or not (area is RenderAreaPlayers) or area.local_player == null:
		return
	var player_id: int = int(event.config.get(&"player_id", -1))
	var new_level: int = int(event.config.get(&"new_level", 0))
	if player_id != area.local_player.get_id() or new_level <= 0:
		return
	if _last_level_up_player_id == player_id and new_level <= _last_level_up_level:
		return
	_last_level_up_player_id = player_id
	_last_level_up_level = new_level
	play_level_up_animation()
## 选择按钮：请求选中本地玩家
## @signal_listener
func _on_select_button_pressed() -> void:
	if area is RenderAreaPlayers and area.local_player:
		area.local_player.request_selecting()
