## 玩家状态面板（HP/MP/AP/士气），支持自动绑定本地玩家。
## 本面板的数值通道不持补间槽位：数值归约经 [StatusData] 广播交给 UI 更新器与指示器，瞬时写入为主；
## 少量逐帧通道（流血粒子）不建补间、不写快照；仅开局移入持有 panel_tween。
extends AreaFace

#==enums==
## 绑定模式：自动绑定本地玩家 / 手动指定
enum Mode { AUTO, MANUAL }
## 当前绑定模式
@export var mode: Mode = Mode.AUTO
## 开场外延：就绪时移到屏外、首个阶段渲染请求后移入（仅本地自身面板启用）
@export var enter_offscreen_on_start: bool = false

#==consts==
## 生命/战意块指示器脚本
const BlockIndicator = preload("block_indicator.gd")
## 法力点指示器脚本
const DotIndicator = preload("dot_indicator.gd")
## 行动点图标指示器脚本
const TextIconIndicator = preload("text_icon_indicator.gd")
## 呼吸动画脚本
const BreathAnimation = preload("BreathAnimation.gd")
## 颤动动画脚本
const TremorAnimation = preload("TremorAnimation.gd")
## 粒子管理器脚本
const ParticleManager = preload("particle_manager.gd")
## 状态数据脚本
const StatusData = preload("StatusData.gd")
## 层视差换算（无状态工具）
const LayerParallaxRuntime = preload("res://core/Class/Face/Utils/LayerParallaxRuntime.gd")
## UI 更新器脚本
const StatusUIUpdater = preload("StatusUiUpdater.gd")
## 常量配置脚本
const C = preload("StatusConstants.gd")
## 面板移入补间时长（秒）
const PANEL_ENTER_TIME: float = 0.3

#==nodes==
## 生命条指示器
@onready var hp_indicator: BlockIndicator = $HPBar
## 法力点指示器
@onready var mp_indicator: DotIndicator = $MPContainer
## 行动点指示器
@onready var ap_indicator: TextIconIndicator = $APContainer
## 战意条指示器
@onready var morale_indicator: BlockIndicator = $MoraleBar
## 战意等级标签（优先读取 HeadersBand/LevelBadge/ValueLabel，回退兼容 MoraleBar/ValueLabel）
@onready var morale_level_label: Label = _resolve_morale_level_label()
## 战意数值标签
@onready var morale_value_label: RichTextLabel = $MoraleBar/MoraleValueLabel
## 粒子管理器
@onready var particle_manager: ParticleManager = $ParticleManager
## 速度徽标（预留于 HeadersBand 右侧，缺失时安全跳过）
@onready var speed_badge: Control = get_node_or_null(^"HeadersBand/SpeedBadge") as Control
## 面板背景（合并后的单场景，承担配色与装饰）
@onready var panel_background: Control = get_node_or_null(^"PanelBackground")
## 生命列标题标签
@onready var hp_caption_label: Label = get_node_or_null(^"HPBar/ColumnCaption") as Label
## 精神列标题标签
@onready var mp_caption_label: Label = get_node_or_null(^"MPContainer/ColumnCaption") as Label
## 战意列标题标签
@onready var morale_caption_label: Label = get_node_or_null(^"MoraleBar/ColumnCaption") as Label

#==signals==
## 匹配本面板玩家的升级事件已完成本地处理，供宿主组件同步演播
## @emitter
signal level_up_event_matched(event: RenderEvent)

#==vars==
## 状态数据（从 PlayerPack 同步）
var _data: StatusData
## UI 更新器
var _ui_updater: StatusUIUpdater
## 当前绑定的玩家卡实例
var _current_player: RenderItem = null
## 当前绑定玩家的 id（-1 表示未绑定）
var _cached_player_id: int = -1
## 是否已完成首次数据同步
var _initialized: bool = false
## 已播放过升级演出的玩家 id（防重放门）
var _last_level_up_player_id: int = -1
## 已播放过升级演出的最高等级（防重放门）
var _last_level_up_level: int = -1
## 流血粒子发射计数
var _bleed_frame_counter: int = 0
## 当前流血发射间隔（帧）
var _bleed_interval: int = 0
## 是否处于流血状态
var _bleed_active: bool = false
## 面板屏内位（就绪时记录一次）
var _original_position: Vector2
## 面板移入补间槽位（数值通道不建补间，仅开局移入使用）
var panel_tween: Tween = null
## 战意槽锚点登记所在渲染上下文
var _morale_anchor_context: RenderContext = null
## 已登记的战意槽锚点数据键（空表示未登记）
var _registered_morale_key: StringName = &""

#==lifecycle==
## 就绪：登记玩家区，创建数据与 UI 更新器并接线
## @override
func _ready() -> void:
	if mode == Mode.AUTO:
		request_area(RenderArea.DefaultArea.PLAYERS)
	_data = StatusData.new()
	_ui_updater = StatusUIUpdater.new(
		hp_indicator,
		mp_indicator,
		ap_indicator,
		morale_indicator,
		morale_level_label,
		morale_value_label,
		particle_manager,
		speed_badge
	)
	_data.hp_changed.connect(_ui_updater.on_hp_changed)
	_data.mp_changed.connect(_ui_updater.on_mp_changed)
	_data.ap_changed.connect(_ui_updater.on_ap_changed)
	_data.morale_state_changed.connect(_ui_updater.on_morale_state_changed)
	_data.hand_limit_changed.connect(_ui_updater.on_hand_limit_changed)
	_data.speed_changed.connect(_ui_updater.on_speed_changed)
	if enter_offscreen_on_start:
		_original_position = position
		position = UIAnimationUtils.compute_offscreen_position(self, get_viewport_rect().size)
	_setup_parallax()
	_bind_style_parallax()
	_refresh_localized_texts()
	if GlobalConfig and not GlobalConfig.resource_packs_reloaded.is_connected(_refresh_localized_texts):
		GlobalConfig.resource_packs_reloaded.connect(_refresh_localized_texts)

#==hooks==
## 每帧：驱动 UI 更新器；满足间隔时从当前血量块发出流血粒子
## @override
func _process(delta: float) -> void:
	if not visible:
		return
	_apply_parallax(delta)
	_ui_updater.process(delta)
	if not _bleed_active or _data.hp_current <= 0 or _bleed_interval <= 0:
		_bleed_frame_counter = 0
		return
	_bleed_frame_counter += 1
	if _bleed_frame_counter % _bleed_interval != 0:
		return
	var blocks: Array[Panel] = hp_indicator.blocks
	if blocks.is_empty():
		return
	var max_idx: int = mini(_data.hp_current, blocks.size()) - 1
	if max_idx < 0:
		return
	var idx: int = randi_range(0, max_idx)
	var block: Panel = blocks[idx]
	var dir: int = 1 if randf() > 0.5 else -1
	var pos_x: float = block.global_position.x + (block.size.x if dir == 1 else 0.0)
	var pos: Vector2 = Vector2(pos_x, block.global_position.y + block.size.y * 0.5)
	var ratio: float = float(_data.hp_current) / float(_data.hp_max) if _data.hp_max > 0 else 0.0
	particle_manager.emit_blood_bleed_single(pos, dir, ratio)

## 补间更新：响应玩家区战意升级事件，匹配本面板玩家并通过防重放门后触发升级粒子演出。
## @override
func tween_update(render_event: RenderEvent = RenderEvent.NULL_EVENT) -> void:
	if render_event.get_type() != RenderEvent.DefaultType.MORALE_LEVEL_UP:
		return
	var player_id: int = int(render_event.config.get(&"player_id", -1))
	var new_level: int = int(render_event.config.get(&"new_level", 0))
	if player_id == -1 or player_id != _cached_player_id or new_level <= 0:
		return
	if _last_level_up_player_id == player_id and new_level <= _last_level_up_level:
		return
	_last_level_up_player_id = player_id
	_last_level_up_level = new_level
	play_level_up_animation()
	level_up_event_matched.emit(render_event)
## 升级一次性演出入口：复用粒子管理器发射升级粒子。
## @hook
func play_level_up_animation() -> void:
	if _ui_updater:
		_ui_updater.play_level_up_effect()

#==color_scheme==
## 应用角色色系：entries 为 PanelColorEntry 数组，可为空或任意组合。
## @facade
func apply_color_scheme(entries: Array[PanelColorEntry]) -> void:
	if panel_background == null or not panel_background.has_method(&"apply_color_scheme"):
		return
	panel_background.apply_color_scheme(entries)

## 清空色系：无颜色数据时回到黑白无光的默认观感。
## @facade
func clear_color_scheme() -> void:
	if panel_background == null or not panel_background.has_method(&"clear_color_scheme"):
		return
	panel_background.clear_color_scheme()

## 应用角色配置：主色、配色与光源色转为色系；白色为「未配置」，不参与混色。
## @facade
func apply_character_profile(profile: CharacterProfile) -> void:
	if panel_background == null or not panel_background.has_method(&"apply_profile"):
		return
	panel_background.apply_profile(profile)

#==parallax==
## 指针视差：面板不动，内部视觉层按「层中心到鼠标的矢量」位移——离鼠标越远位移越大、缩得越小。
## 运行时由 LayerParallaxRuntime 承担；指针由本面板自己读取，不依赖背景节点。
## 层视差运行时实例
var _parallax: LayerParallaxRuntime = null

## 建立层表：三列主指标统一 0.55，顶栏 0.50，行动点 0.62，粒子最前 1.00；HeadersBand 缺失时安全跳过。
## @internal
func _setup_parallax() -> void:
	_parallax = LayerParallaxRuntime.new()
	_parallax.setup(
		self,
		[ $HPBar, $MPContainer, $MoraleBar, $APContainer, $ParticleManager ],
		[0.55, 0.55, 0.55, 0.62, 1.00]
	)
	var headers_band: Control = get_node_or_null(^"HeadersBand") as Control
	if headers_band:
		_parallax.add(headers_band, 0.50)
## 解析战意等级标签节点（优先新路径 HeadersBand/LevelBadge/ValueLabel，回退旧路径 MoraleBar/ValueLabel）。
## @nullable_pure
func _resolve_morale_level_label() -> Label:
	var badge_label: Label = get_node_or_null(^"HeadersBand/LevelBadge/ValueLabel") as Label
	if badge_label:
		return badge_label
	return get_node_or_null(^"MoraleBar/ValueLabel") as Label

## 把风格装饰带并入同一套指针视差：装饰与原背景按同一深度表随动，不各走各的。
## @internal
func _bind_style_parallax() -> void:
	var background: Node = get_node_or_null(^"PanelBackground")
	if background == null:
		return
	if not background.has_method(&"bind_parallax"):
		return
	background.bind_parallax(_parallax)

## 每帧：按指针位置更新各层
## @internal
func _apply_parallax(delta: float) -> void:
	if _parallax == null:
		return
	_parallax.update(delta, get_viewport().get_mouse_position())

## 接入区域：AUTO 模式下监听本地玩家出现事件
## @override @signal_listener
func _connect_to_area(target_area: RenderArea) -> void:
	if area == target_area:
		return
	super._connect_to_area(target_area)
	if mode == Mode.AUTO:
		_subscribe_shared_color_scheme(target_area.render_context)
	if enter_offscreen_on_start:
		_watch_game_start(target_area)
	if not (target_area is RenderAreaPlayers):
		return
	if mode == Mode.AUTO:
		if not target_area.local_player_received.is_connected(_on_local_player_received):
			target_area.local_player_received.connect(_on_local_player_received)
		if target_area.local_player:
			_on_local_player_received(target_area.local_player)

## 断开区域连接
## @override @signal_listener
func _disconnect_from_area(target_area: RenderArea) -> void:
	if target_area is RenderAreaPlayers:
		if target_area.local_player_received.is_connected(_on_local_player_received):
			target_area.local_player_received.disconnect(_on_local_player_received)
	if enter_offscreen_on_start:
		_unwatch_game_start(target_area)
	_unsubscribe_shared_color_scheme(target_area.render_context)
	_last_level_up_player_id = -1
	_last_level_up_level = -1
	super._disconnect_from_area(target_area)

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
## 面板移入：从屏外位补间回屏内位
## @atomic
func _enter_panel() -> void:
	var tween: Tween = create_tween()
	UIAnimationUtils.do_panel_enter(tween, self, _original_position, PANEL_ENTER_TIME)
	panel_tween = UIAnimationUtils.replace_tween(panel_tween, tween)

## 订阅公共渲染数据变更并应用已有数据
## @internal
func _subscribe_shared_color_scheme(context: RenderContext) -> void:
	if context == null:
		return
	if not context.render_data_changed.is_connected(_on_render_data_changed):
		context.render_data_changed.connect(_on_render_data_changed)
	_apply_shared_color_scheme()
## 退订公共渲染数据变更
## @internal
func _unsubscribe_shared_color_scheme(context: RenderContext) -> void:
	if context == null:
		return
	if context.render_data_changed.is_connected(_on_render_data_changed):
		context.render_data_changed.disconnect(_on_render_data_changed)
## 应用公共数据中的角色渲染色系；本键被撤回时回到默认观感
## @internal
func _apply_shared_color_scheme() -> void:
	if render_context == null or _cached_player_id < 0:
		return
	var key: StringName = RenderContext.character_color_scheme_key(_cached_player_id)
	var profile: CharacterProfile = render_context.get_render_data(key) as CharacterProfile
	if profile == null:
		clear_color_scheme()
		return
	apply_character_profile(profile)
#==internal==
## 本地玩家出现：自动绑定
## @signal_listener
func _on_local_player_received(local_player: RenderItem) -> void:
	set_player(local_player)
	_apply_shared_color_scheme()
## 公共渲染数据变更：只处理本玩家绑定的角色渲染色系数据
## @signal_listener
func _on_render_data_changed(key: StringName) -> void:
	if _cached_player_id < 0:
		return
	if key != RenderContext.character_color_scheme_key(_cached_player_id):
		return
	_apply_shared_color_scheme()
## 设置渲染上下文：覆盖后同步战意槽锚点登记
## @override
func set_render_context(p_render_context: RenderContext) -> void:
	super.set_render_context(p_render_context)
	_sync_morale_anchor()
## 设置当前绑定的玩家（切换玩家时复位同步与防重放门，避免跨玩家误推理）
## @side_effect
func set_player(player: RenderItem) -> void:
	if _current_player == player:
		return
	if _current_player:
		_current_player.data_requested.disconnect(_on_player_data_requested)
		_current_player = null
		_cached_player_id = -1
	_reset_cached_stats()
	_current_player = player
	if not _current_player or _current_player.data is not PlayerPack:
		_clear_display()
		_sync_morale_anchor()
		return
	_current_player.data_requested.connect(_on_player_data_requested)
	_cached_player_id = _current_player.get_id()
	_update_cached_stats(_current_player.data)
	_sync_morale_anchor()
## 取指定战意槽中心全局坐标（委托战意叠加层几何，缺失或越界返回 Vector2.INF）
## @nullable_pure
func get_morale_slot_center_global(slot_index: int) -> Vector2:
	var overlay: Control = get_node_or_null(^"MoraleBar/FillBackground/MoraleDnaOverlay") as Control
	if overlay == null or not overlay.has_method(&"get_slot_center_global"):
		return Vector2.INF
	var center: Vector2 = overlay.call(&"get_slot_center_global", slot_index)
	return center
## 同步战意槽锚点提供者登记（玩家 id 或上下文变化时重建）
## @internal
func _sync_morale_anchor() -> void:
	var desired_key: StringName = &""
	if render_context != null and _cached_player_id > 0:
		desired_key = RenderContext.morale_slot_anchor_key(_cached_player_id)
	if desired_key == _registered_morale_key and _morale_anchor_context == render_context:
		return
	_unregister_morale_anchor()
	if desired_key.is_empty():
		return
	render_context.register_render_data(desired_key, self)
	_registered_morale_key = desired_key
	_morale_anchor_context = render_context
## 注销战意槽锚点提供者登记
## @internal
func _unregister_morale_anchor() -> void:
	if _registered_morale_key.is_empty():
		return
	if _morale_anchor_context != null:
		_morale_anchor_context.unregister_render_data(_registered_morale_key)
	_registered_morale_key = &""
	_morale_anchor_context = null
## 退出场景树：注销战意槽锚点并提供父类清理
## @override
func _exit_tree() -> void:
	_unregister_morale_anchor()
	super._exit_tree()

## 绑定玩家的数据更新回调：重新同步并计算增减
## @signal_listener
func _on_player_data_requested(player: RenderItem, _render_event: RenderEvent = RenderEvent.NULL_EVENT) -> void:
	if player == _current_player and player and player.data is PlayerPack:
		_update_cached_stats(player.data)
## 更新统计数据，计算伤害/升级并触发事件（首次同步只同步静态读数，不发布事件）
## @internal
func _update_cached_stats(player_data: PlayerPack) -> void:
	var was_initialized: bool = _initialized
	var old_hp: int = _data.hp_current
	var old_mp: int = _data.mp_current
	var old_level: int = _data.morale_level
	_data.update_from_pack(player_data, not was_initialized)
	_initialized = true
	if was_initialized:
		var hp_damage: int = old_hp - _data.hp_current
		var mp_damage: int = old_mp - _data.mp_current
		if hp_damage != 0 or mp_damage != 0:
			_trigger_damage_event(hp_damage, mp_damage)
		if _data.morale_level > old_level:
			_trigger_morale_level_up_event(old_level, _data.morale_level)
	_update_bleed_state()

## 复位同步标志、防重放门与内部统计缓存
## @internal
func _reset_cached_stats() -> void:
	_initialized = false
	_bleed_active = false
	_last_level_up_player_id = -1
	_last_level_up_level = -1
	_data.clear()

## 清空显示与内部统计
## @internal
func _clear_display() -> void:
	_ui_updater.on_clear_display()
	_reset_cached_stats()
## 向守区发送伤害事件（用于视觉反馈）
## @internal
func _trigger_damage_event(hp_damage: int, mp_damage: int) -> void:
	if _cached_player_id == -1 or not render_context or not area:
		return
	var event: RenderEvent = RenderEvent.new().set_type(RenderEvent.DefaultType.DAMAGED)
	event.config[&"player_id"] = _cached_player_id
	event.config[&"hp_damage"] = hp_damage
	event.config[&"mp_damage"] = mp_damage
	area.tween_update(event)
## 向玩家区发布战意升级事件（从 PlayerPack 等级增量推理）
## @internal
func _trigger_morale_level_up_event(old_level: int, new_level: int) -> void:
	if _cached_player_id == -1 or not render_context or not area:
		return
	var event: RenderEvent = RenderEvent.new().set_type(RenderEvent.DefaultType.MORALE_LEVEL_UP)
	event.config[&"player_id"] = _cached_player_id
	event.config[&"old_level"] = old_level
	event.config[&"new_level"] = new_level
	event.config[&"draw_count"] = new_level - old_level
	# 仅当目标等级 >= 4 且跨过的最高旧等级已 >= 3 时，该次升级才无任何固定加成
	event.config[&"bonus_empty"] = new_level >= 4 and old_level >= 3
	area.tween_update(event)
## 根据血量比更新流血状态
## @internal
func _update_bleed_state() -> void:
	if _data.hp_max <= 0 or _data.hp_current <= 0:
		_bleed_active = false
		return
	var ratio: float = float(_data.hp_current) / float(_data.hp_max)
	if ratio > 0.5:
		_bleed_active = false
		return
	_bleed_active = true
	var t: float = ratio * 2.0
	_bleed_interval = int(lerp(float(C.BLEED_INTERVAL_AT_0), float(C.BLEED_INTERVAL_AT_50), t))
## 从文本处理器刷新面板静态标题与初始等级显示
## @internal
func _refresh_localized_texts() -> void:
	if hp_caption_label:
		hp_caption_label.text = GlobalConfig.get_text(&"nfn:ui_caption_hp")
	if mp_caption_label:
		mp_caption_label.text = GlobalConfig.get_text(&"nfn:ui_caption_mp")
	if morale_caption_label:
		morale_caption_label.text = GlobalConfig.get_text(&"nfn:ui_caption_morale")
	if morale_level_label and not _initialized:
		morale_level_label.text = GlobalConfig.get_text(&"nfn:ui_morale_level_fmt", [0])
