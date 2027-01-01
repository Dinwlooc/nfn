## 守区专用面板：按数量自适应缩放排布卡牌，并在预览条件下把顶层两张卡抬到屏幕中线。
## 预览叠加层由本脚本编排：构建展示状态、定位徽标与 rig、驱动五槽位动画与模块调用。
extends AreaFace

#==vars==
## 区域工作模式：自动或手动
@export var mode: Mode = Mode.AUTO
## 原始局部坐标（用于重置）
var original_position: Vector2
## 原始尺寸（用于重置）
var original_size: Vector2
## 目标位置（区域计算后的期望位置）
var area_target_position: Vector2
## 目标尺寸（区域计算后的期望尺寸）
var area_target_size: Vector2
## 卡牌排布补间槽位（同一时刻只保留一条）
var layout_tween: Tween = null
## 预览已激活标记（用于识别关闭并触发回场补间）
var _preview_active: bool = false
## 预览关闭回场待执行标记
var _preview_return_pending: bool = false
## 预览回场补间进行中标记（期间暂停逐帧位置逼近）
var _preview_returning: bool = false
## 预览关闭时天平演出未完成则留置场上继续演出的标记
var _preview_lingering: bool = false
## 留置演出清隐补间槽位
var _lingering_tween: Tween = null
## 所有卡牌的总缩放因子（根据数量自适应）
var total_scale_factor: float = 1.0
## 动画管理器
var _anim_manager: DefenceAnimationManager = null
## 预览管理器
var _preview_manager: DefencePreviewManager = null
## 浮动开始时间（秒）
var _float_start_time: float = 0.0
## 每张卡片的基准 Y 坐标缓存（键为 instance_id）
var _float_base_y: Dictionary[int, float] = {}
## 当前视差位移（屏幕像素，已平滑）
var _parallax_offset: Vector2 = Vector2.ZERO
## 玩家区域引用
var _players_area: RenderAreaPlayers = null
## 本地玩家接收回调（用于绑定/解绑）
var _local_player_received_callback: Callable
## 选择限制变更回调（用于绑定/解绑）
var _select_limit_changed_callback: Callable
## 屏幕空间预览画布层（独立于宿主视差/缩放）
@onready var _preview_layer: CanvasLayer = get_node_or_null(^"PreviewLayer") as CanvasLayer
## 预览叠加层根节点
@onready var _preview_overlay: Control = get_node_or_null(^"PreviewLayer/PreviewOverlay") as Control
## 徽标模块实例
@onready var _zone_badges: CompactBadges = get_node_or_null(^"PreviewLayer/PreviewOverlay/ZoneBadges") as CompactBadges
## 守区归属徽标（布局定位用）
@onready var _owner_badge: Control = get_node_or_null(^"PreviewLayer/PreviewOverlay/ZoneBadges/OwnerBadge") as Control
## 顶层牌徽标（布局定位用）
@onready var _top_badge: Control = get_node_or_null(^"PreviewLayer/PreviewOverlay/ZoneBadges/TopBadge") as Control
## 次层牌徽标（布局定位用）
@onready var _second_badge: Control = get_node_or_null(^"PreviewLayer/PreviewOverlay/ZoneBadges/SecondBadge") as Control
## 天平模块实例
@onready var _balance_rig: ClashScaleRig = get_node_or_null(^"PreviewLayer/PreviewOverlay/BalanceRig") as ClashScaleRig
## 伤害预测模块实例
@onready var _damage_rig: DamageForecastRig = get_node_or_null(^"PreviewLayer/PreviewOverlay/DamageRig") as DamageForecastRig
## 压制方向指示箭头（仅异主对抗时显示，本地 +X 指向次牌）
@onready var _suppression_arrow: Control = get_node_or_null(^"PreviewLayer/PreviewOverlay/SuppressionArrow") as Control
## 压制箭头填充多边形（绕自身中心旋转）
@onready var _arrow_fill: Polygon2D = get_node_or_null(^"PreviewLayer/PreviewOverlay/SuppressionArrow/ArrowFill") as Polygon2D
## 拼点胜负冲击模块实例
@onready var _duel_impact: DuelImpact = get_node_or_null(^"PreviewLayer/PreviewOverlay/DuelImpact") as DuelImpact
## 战意彗星粒子模块实例
@onready var _morale_comet: MoraleComet = get_node_or_null(^"PreviewLayer/PreviewOverlay/MoraleComet") as MoraleComet
## 压制箭头平滑旋转补间槽位
var _arrow_tween: Tween = null
## 天平倾角状态通道补间槽位
var _balance_tween: Tween = null
## 拼点胜负演出一次性补间槽位
var _impact_tween: Tween = null
## 伤害预测强调一次性补间槽位
var _damage_pulse_tween: Tween = null
## 战意彗星延迟槽位（天平平衡后触发）
var _morale_tween: Tween = null
## 最近一次已处理的拼点胜负演出斗牌交互事件（同一事件不重播）
var _last_impact_interaction: RenderRequest.CardInteraction = null
## 最近一次已处理的天平斗牌交互事件（同一事件不重播）
var _last_balance_interaction: RenderRequest.CardInteraction = null
## 当前守区预览牌对的战意追踪键
var _morale_pair_key: String = ""
## 各玩家上次观测到的战意快照：玩家 id -> {attack, defense, neutral, sequence}
var _morale_seen: Dictionary[int, Dictionary] = {}
## 本次斗牌期间待发送的战意槽条目：{player_id, slot_index, morale_type}
var _pending_morale_entries: Array[Dictionary] = []
## 天平是否已到达平衡演出终态（终态后新到的战意立即发彗星）
var _morale_settled: bool = false
## 上次天平状态快照签名（top_power|second_power|duel_result|diff，相同签名不重播）
## 上次伤害预测快照签名（相同签名不重播强调脉冲）
var _last_damage_signature: String = ""
## 压制箭头目标角度（弧度）
var _arrow_target_angle: float = 0.0
## 顶层预览牌的基准屏幕矩形（供浮动跟随复用）
var _cached_top_card_rect: Rect2 = Rect2()
## 次层预览牌的基准屏幕矩形
var _cached_second_card_rect: Rect2 = Rect2()
## 顶层徽标基准位置（随顶牌浮动跟随）
var _top_badge_base_position: Vector2 = Vector2.ZERO

#==consts==
## 防御动画管理器脚本
const DefenceAnimationManager = preload("DefenceAnimationManager.gd")
## 防御预览管理器脚本
const DefencePreviewManager = preload("DefencePreviewManager.gd")
## 守区预览预测助手脚本
const DefencePreviewForecast = preload("DefencePreviewForecast.gd")
## 徽标模块脚本
const CompactBadges = preload("modules/compact_badges/compact_badges.gd")
## 天平模块脚本
const ClashScaleRig = preload("modules/clash_scale/clash_scale_rig.gd")
## 伤害预测模块脚本
const DamageForecastRig = preload("modules/damage_forecast/damage_forecast_rig.gd")
## 拼点胜负冲击模块脚本
const DuelImpact = preload("modules/duel_impact/duel_impact.gd")
## 战意彗星粒子模块脚本
const MoraleComet = preload("modules/morale_comet/morale_comet.gd")
## 战意界面颜色与类型常量脚本
const StatusConstants = preload("res://resource/default/assets/Area/areaface/PlayerStatus/StatusConstants.gd")
## 补间动画时长（秒）
const TWEEN_TIME: float = 0.2
## 预览牌参考尺寸（节点尺寸未初始化时回落，真实牌 145×220）
const PREVIEW_CARD_SIZE_FALLBACK: Vector2 = Vector2(145.0, 220.0)
## 顶部禁区比例（相对视口高度）
const PREVIEW_TOP_BAND_RATIO: float = 0.15
## 底部禁区比例（相对视口高度）
const PREVIEW_BOTTOM_BAND_RATIO: float = 0.25
## 预览徽标与牌面之间的水平间距（像素）
const PREVIEW_BADGE_GAP_X: float = 16.0
## 手牌按钮区顶边相对视口高度的锚点比例（来自 main_game.tscn）
const PREVIEW_HAND_TOP_ANCHOR_RATIO: float = 0.782
## 手牌按钮区顶边固定偏移之和（main_game 9.726 + areaface_hand 10.0）
const PREVIEW_HAND_TOP_OFFSET_SUM: float = 19.726
## 压制箭头默认尺寸（像素，≤40×40）
const PREVIEW_ARROW_SIZE: Vector2 = Vector2(40.0, 40.0)
## 压制箭头中心相对牌心中点的垂直偏移（像素）
const PREVIEW_ARROW_Y_OFFSET: float = 12.0
## 压制箭头平滑旋转时长（秒）
const PREVIEW_ARROW_ROTATE_TIME: float = 0.45
## 预览关闭留置演出后等待战意彗星飞完的清隐时长（秒，对齐 MoraleComet.DURATION）
const LINGER_COMET_DURATION: float = 1.0
## 天平 rig 最大宽度（像素）
const PREVIEW_BALANCE_MAX_WIDTH: float = 168.0
## 天平 rig 最小宽度（像素）
const PREVIEW_BALANCE_MIN_WIDTH: float = 64.0
## 天平中心相对牌心中点的垂直偏移（像素）
const PREVIEW_BALANCE_Y_OFFSET: float = -66.0
## 拼点伤害 rig 中心相对牌心中点的垂直偏移（像素）
const PREVIEW_DAMAGE_Y_OFFSET: float = 60.0
## 玩家显示名最大字符数（超出截断并补省略号，防止吃掉尾部数值）
const PREVIEW_MAX_NAME_CHARS: int = 6
## 预览面板相对视口边缘与禁区线的留白（像素）
const PREVIEW_EDGE_MARGIN: float = 8.0
## 面板之间的最小安全间距（像素）
const PREVIEW_BLOCK_GAP: float = 8.0
## 布局搜索步长（像素）
const PREVIEW_LAYOUT_STEP: float = 8.0
## 布局候选每轴扫描步数
const PREVIEW_LAYOUT_SCAN: int = 48
## 层视差换算工具
const LayerParallax = preload("res://core/Class/Face/Utils/LayerParallax.gd")
## 视差深度系数
const PARALLAX_DEPTH: float = 0.60
## 推离幅度（屏幕像素）
const PARALLAX_PUSH: float = 30.0
## 推离的深度混入量（很小）
const PARALLAX_PUSH_MIX: float = 0.15
## 吸向幅度（屏幕像素）
const PARALLAX_PULL: float = 3.0
## 吸向的深度指数
const PARALLAX_PULL_POWER: float = 2.5
## 指针死区
const PARALLAX_DEADZONE: float = 0.08
## 跟随平滑（每秒衰减率）
const PARALLAX_FOLLOW: float = 10.0
## 卡牌位置跟随速率（每秒衰减率，帧率无关）
const CARD_FOLLOW_RATE: float = 5.0

#==enums==
## 展示模式：自动/手动
enum Mode { AUTO, MANUAL }

#==record==
## 守区斗牌摘要展示状态（由预测与匹配交互事件计算，供状态通道与一次性演出消费）。
## @record
class DuelDisplayState:
	## 是否显示天平（仅匹配的 COMPLETED 异主拼点事件且非自身守区时为真）
	var show_balance: bool = false
	## 是否保持已显现天平的常驻可见状态（新牌入区等待态不清空）
	var hold_balance: bool = false
	## 是否显示伤害预测 rig
	var show_damage: bool = false
	## 拼点结果枚举（A_WIN/B_WIN/TIE）
	var duel_result: int = DuelCommand.Context.Result.TIE
	## 主牌实际计入点数
	var primary_power: int = 0
	## 次牌实际计入点数
	var secondary_power: int = 0
	## 拼点威力差（绝对值）
	var duel_diff: int = 0
	## 主牌实际计入点数与面板威力差值
	var primary_delta: int = 0
	## 次牌实际计入点数与面板威力差值
	var secondary_delta: int = 0
	## 主牌卡面威力
	var primary_face_power: int = 0
	## 次牌卡面威力
	var secondary_face_power: int = 0
	## 主牌归属玩家 id
	var top_owner_id: int = -1
	## 次牌归属玩家 id
	var second_owner_id: int = -1
	## 守区归属玩家 id
	var zone_owner_id: int = -1
	## 守区归属显示名（你/玩家昵称/玩家x）
	var owner_label: String = ""
	## 预测生命伤害
	var health_damage: int = 0
	## 预测精神伤害
	var mental_damage: int = 0
	## 伤害结算目标玩家 id
	var target_player_id: int = -1
	## 是否自身守区
	var is_self_zone: bool = false
	## 守区归属 tooltip 文案
	var owner_text: String = ""
	## 顶层结算牌 tooltip 文案
	var top_text: String = ""
	## 次层牌 tooltip 文案
	var second_text: String = ""
	## 天平 tooltip 文案
	var balance_text: String = ""
	## 伤害预测 tooltip 文案
	var damage_text: String = ""

#==lifecycle==
## 就绪：创建管理器、登记区域并记录原始几何。
## @override
func _ready() -> void:
	_anim_manager = DefenceAnimationManager.new()
	_preview_manager = DefencePreviewManager.new()
	_preview_manager.preview_state_changed.connect(_on_preview_state_changed)
	_preview_manager.request_preview_start.connect(_on_preview_start_requested)
	_local_player_received_callback = _on_local_player_received
	_select_limit_changed_callback = _on_player_area_limit_changed
	if mode == Mode.AUTO:
		request_area(RenderArea.DefaultArea.DEFENCE)
	original_position = position
	original_size = size
	area_target_position = original_position
	area_target_size = original_size
	_update_total_scale_factor()
	_clear_and_hide_overlay()

## 退树：隐藏并清空预览叠加层。
## @override
func _exit_tree() -> void:
	_clear_and_hide_overlay()

## 每帧：驱动预览延迟计时，并在补间未运行时于预览模式下更新浮动画。
## @override
func _process(delta: float) -> void:
	_preview_manager.update(delta)
	var layout_running: bool = layout_tween != null and layout_tween.is_valid() and layout_tween.is_running()
	var impact_moving: bool = _duel_impact != null and _duel_impact.is_card_motion_active()
	if _preview_manager.preview_mode and not layout_running and not impact_moving and area and not area.items_pool.is_empty():
		_update_floating()
	_update_card_positions(delta)

#==parallax==
## 计算当前视差位移（屏幕像素）：推离 + 吸向，量化后按区域缩放折回局部
## @internal
func _compute_parallax_offset() -> Vector2:
	var viewport_size: Vector2 = get_viewport_rect().size
	var mouse_position: Vector2 = get_viewport().get_mouse_position()
	var pointer: Vector2 = LayerParallax.normalize_pointer(mouse_position, viewport_size, PARALLAX_DEADZONE)
	var region_transform: Transform2D = get_global_transform()
	var center_global: Vector2 = region_transform * (size * 0.5)
	var push: Vector2 = LayerParallax.push_vector(pointer, PARALLAX_DEPTH, PARALLAX_PUSH, PARALLAX_PUSH_MIX)
	var pull: Vector2 = LayerParallax.pull_vector(center_global, mouse_position, PARALLAX_DEPTH, PARALLAX_PULL, PARALLAX_PULL_POWER)
	return LayerParallax.offset_for(push + pull, region_transform.get_scale().x)

## 每帧：非预览卡牌的位置按「落点 + 视差偏移」逐帧逼近；缩放与旋转仍由补间负责
## @internal
func _update_card_positions(delta: float) -> void:
	if not area or area.items_pool.is_empty() or target_position.is_empty():
		return
	var target_offset: Vector2 = Vector2.ZERO if _preview_manager.preview_mode else _compute_parallax_offset()
	_parallax_offset = _parallax_offset.lerp(target_offset, 1.0 - exp(-PARALLAX_FOLLOW * delta))
	var cards: Array[RenderItem] = area.items_pool
	var pool_size: int = cards.size()
	var scale_target: Vector2 = Vector2(total_scale_factor, total_scale_factor)
	var follow_weight: float = 1.0 - exp(-CARD_FOLLOW_RATE * delta)
	if _preview_returning:
		return
	for i in pool_size:
		var card: RenderItem = cards[i]
		if card == null or card.dragged or i >= target_position.size():
			continue
		if _preview_manager.preview_mode and i >= pool_size - 2:
			continue
		var local_target: Vector2 = target_position[i] + card.get_centered_offset(scale_target) + _parallax_offset
		card.position = UIAnimationUtils.smooth_move_animation(card.position, local_target, follow_weight)

#==queries==
## 获取当前关联的玩家。
## @pure
func get_associated_player() -> RenderItem:
	return _preview_manager.get_player()

## 刷新预览叠加层：按预览状态、牌池末两张、斗牌交互事件与预测口径更新展示状态、布局与动画。
## @side_effect
func refresh_preview_overlay(trigger_interaction_once: bool = false) -> void:
	if _preview_lingering:
		return
	_ensure_overlay_nodes()
	if _preview_manager == null or not _preview_manager.preview_mode:
		_clear_and_hide_overlay()
		return
	if area == null or area.items_pool.is_empty():
		_clear_and_hide_overlay()
		return
	var pool_size: int = area.items_pool.size()
	var top_item: RenderItem = area.items_pool[pool_size - 1]
	if top_item == null or not (top_item.data is HandCardPack):
		_clear_and_hide_overlay()
		return
	var local_id: int = _resolve_local_player_id()
	var preview: DefenceAnimationManager.PreviewParams = DefenceAnimationManager.compute_preview_params(
		area.items_pool,
		local_id,
		get_viewport(),
		_preview_manager.preview_mode
	)
	if not preview.active:
		_clear_and_hide_overlay()
		return
	var top_hand: HandCardPack = top_item.data as HandCardPack
	var second_item: RenderItem = area.items_pool[pool_size - 2] if pool_size >= 2 else null
	var second_data: ItemPack = second_item.data if second_item != null else null
	var second_hand: HandCardPack = second_data as HandCardPack if second_data is HandCardPack else null
	var zone_owner_id: int = _resolve_zone_owner_id()
	var attacker_id: int = _resolve_attacker_id()
	var forecast: DefencePreviewForecast.Forecast = DefencePreviewForecast.build_forecast(
		top_hand,
		second_data,
		zone_owner_id,
		attacker_id
	)
	if not forecast.valid:
		_clear_and_hide_overlay()
		return
	var interaction: RenderRequest.CardInteraction = _get_battle_interaction()
	var matched_interaction: RenderRequest.CardInteraction = interaction if _match_battle_interaction(interaction, top_hand, second_hand) else null
	var display: DuelDisplayState = _build_duel_display_state(forecast, matched_interaction, top_hand, second_hand, zone_owner_id, attacker_id)
	display.hold_balance = _should_hold_balance(forecast, interaction, matched_interaction)
	_sync_morale_tracking(display)
	_set_overlay_visible(true)
	if not _layout_overlay(top_item, second_item, preview, forecast, display):
		_clear_and_hide_overlay()
		return
	_apply_overlay_content(forecast, display, zone_owner_id, preview.has_second)
	_update_balance_channel(display, matched_interaction, trigger_interaction_once)
	_update_damage_pulse_channel(display, trigger_interaction_once)
	_update_impact_channel(display, matched_interaction, trigger_interaction_once, forecast, top_item, second_item)
	_detect_morale_changes()

#==hooks==
## 设置关联玩家，并触发预览条件检查。
## @side_effect
func set_player(player: RenderItem) -> void:
	_preview_manager.set_player(player)
	_preview_manager.check_condition(render_context)
	_update_face_cache(_preview_manager.preview_mode)
	refresh_preview_overlay()
## 检查当前预览条件，更新预览状态。
## @side_effect
func check_preview_condition() -> void:
	_preview_manager.check_condition(render_context)
	_update_face_cache(_preview_manager.preview_mode)
	refresh_preview_overlay()
## 渲染更新：按卡牌数量重算缩放与排列坐标，并提交排布补间。
## @override
func render_update(render_event: RenderEvent = RenderEvent.NULL_EVENT) -> void:
	var event_type: StringName = render_event.get_type()
	_update_total_scale_factor()
	if area:
		target_position = UIAnimationUtils.generate_coordinates(
			area_target_position,
			area_target_size,
			area.items_pool.size()
		)
	if event_type == RenderEvent.DefaultType.CARD_ADD and area and area.items_pool.size() == 1:
		_preview_manager.trigger_delayed_preview(render_context)
	tween_update(render_event)
	if _preview_manager != null and _preview_manager.preview_mode:
		refresh_preview_overlay(event_type == RenderEvent.DefaultType.CARD_INTERACTION)
## 补间更新：提交卡牌排布。
## @override
func tween_update(render_event: RenderEvent = RenderEvent.NULL_EVENT) -> void:
	card_move(render_event)
## 区域接入：额外接管玩家区（自动模式）与预览管理器。
## @override @signal_listener
func _connect_to_area(target_area: RenderArea) -> void:
	super._connect_to_area(target_area)
	if target_area is RenderAreaDefence:
		if render_context:
			_preview_manager.set_render_context(render_context)
			if mode == Mode.AUTO:
				render_context.connect_renderarea(
					RenderAreaPlayers.get_area_name_static(),
					_on_players_area_connected,
					RenderContext.PUBLIC_PLAYER_ID
				)
## 区域断开：先清理玩家区与预览管理器，再交给父类断连。
## @override @signal_listener
func _disconnect_from_area(target_area: RenderArea) -> void:
	if target_area is not RenderAreaDefence:
		return
	if render_context and mode == Mode.AUTO:
		render_context.disconnect_renderarea(
			RenderAreaPlayers.get_area_name_static(),
			_on_players_area_connected,
			RenderContext.PUBLIC_PLAYER_ID
		)
	if _players_area:
		_players_area.local_player_received.disconnect(_local_player_received_callback)
		_players_area.select_limit_changed.disconnect(_select_limit_changed_callback)
		if _players_area.render_requested.is_connected(_on_players_area_render_event):
			_players_area.render_requested.disconnect(_on_players_area_render_event)
		_players_area = null
	_preview_manager.preview_state_changed.disconnect(_on_preview_state_changed)
	_preview_manager.request_preview_start.disconnect(_on_preview_start_requested)
	_preview_manager.cleanup()
	_float_base_y.clear()
	_clear_and_hide_overlay(true)
	if area:
		area.unregister_face_cache(&"nfn:preview_mode")
	super._disconnect_from_area(target_area)

#==tween==
## 卡牌排布：按目标快照与预览几何提交排布补间；全拖或空池由卫语句拦住。
## @atomic
func card_move(_render_event: RenderEvent = RenderEvent.NULL_EVENT) -> void:
	if not area or area.items_pool.is_empty() or target_position.is_empty():
		_preview_return_pending = false
		return
	if count_draggable_cards() == 0:
		_preview_return_pending = false
		return
	if _duel_impact != null and _duel_impact.is_card_motion_active():
		return
	var local_id: int = render_context.area_manager.local_player_id if render_context and render_context.area_manager else 0
	var preview: DefenceAnimationManager.PreviewParams = DefenceAnimationManager.compute_preview_params(
		area.items_pool,
		local_id,
		get_viewport(),
		_preview_manager.preview_mode
	)
	var master_tween: Tween = create_tween()
	var returning: bool = _preview_return_pending or _preview_returning
	_preview_return_pending = false
	if returning:
		_preview_returning = true
		if _duel_impact != null:
			_duel_impact.clear(false)
		DefenceAnimationManager.do_preview_return(master_tween, area.items_pool, target_position, total_scale_factor, _parallax_offset)
		layout_tween = UIAnimationUtils.replace_tween(layout_tween, master_tween)
		master_tween.finished.connect(_on_tween_finished, CONNECT_ONE_SHOT)
		return
	_preview_returning = false
	DefenceAnimationManager.do_card_layout(master_tween, area.items_pool, target_position, total_scale_factor, preview)
	layout_tween = UIAnimationUtils.replace_tween(layout_tween, master_tween)
	master_tween.finished.connect(_on_tween_finished, CONNECT_ONE_SHOT)

#==internal==
## 补间完成回调：记录顶层卡片的基准 Y 坐标并刷新预览叠加层。
## @internal
func _on_tween_finished() -> void:
	_preview_returning = false
	_float_base_y.clear()
	if _preview_manager.preview_mode and area and not area.items_pool.is_empty():
		var top_card: RenderItem = area.items_pool[area.items_pool.size() - 1]
		if top_card:
			_float_base_y[top_card.get_instance_id()] = top_card.global_position.y
	if _preview_lingering:
		return
	refresh_preview_overlay()
## 拼点胜负冲击补间完成回调：清空槽位并复位冲击模块。
## @internal
func _on_impact_tween_finished() -> void:
	_impact_tween = null
## 更新浮动画效果（逐帧程序化通道，不占补间槽位）。
## @internal
func _update_floating() -> void:
	var elapsed: float = (Time.get_ticks_msec() / 1000.0) - _float_start_time
	var cards: Array[RenderItem] = area.items_pool
	var pool_size: int = cards.size()
	var top_card: RenderItem = cards[pool_size - 1]
	if (not top_card) or top_card.dragged:
		return
	var offset: float = DefenceAnimationManager.get_float_offset(pool_size - 1, elapsed)
	if not _float_base_y.has(top_card.get_instance_id()):
		_float_base_y[top_card.get_instance_id()] = top_card.global_position.y
	top_card.global_position.y = _float_base_y[top_card.get_instance_id()] + offset
	_update_top_badge_float(offset)
## 更新总缩放因子（根据卡牌数量与区域尺寸）。
## @internal
func _update_total_scale_factor() -> void:
	if not area or area.items_pool.is_empty():
		total_scale_factor = 1.0
		return
	var first_card: RenderItem = area.items_pool[0]
	var area_width: float = size.x
	var area_height: float = size.y
	var n: int = area.items_pool.size()
	var s_width: float = area_width / (n * first_card.size.x)
	var s_height: float = area_height / first_card.size.y
	total_scale_factor = min(s_width, s_height)
	total_scale_factor = clamp(total_scale_factor, 0.2, 1.0)
## 更新区域缓存中的预览标志。
## @internal
func _update_face_cache(active: bool) -> void:
	if not area:
		return
	area.register_face_cache(&"nfn:preview_mode", active)
## 确保叠加层节点引用就绪（兼容直接实例化后立即刷新）。
## @internal
func _ensure_overlay_nodes() -> void:
	if _preview_layer == null:
		_preview_layer = get_node_or_null(^"PreviewLayer") as CanvasLayer
	if _preview_overlay == null:
		_preview_overlay = get_node_or_null(^"PreviewLayer/PreviewOverlay") as Control
	if _zone_badges == null:
		_zone_badges = get_node_or_null(^"PreviewLayer/PreviewOverlay/ZoneBadges") as CompactBadges
	if _owner_badge == null:
		_owner_badge = get_node_or_null(^"PreviewLayer/PreviewOverlay/ZoneBadges/OwnerBadge") as Control
	if _top_badge == null:
		_top_badge = get_node_or_null(^"PreviewLayer/PreviewOverlay/ZoneBadges/TopBadge") as Control
	if _second_badge == null:
		_second_badge = get_node_or_null(^"PreviewLayer/PreviewOverlay/ZoneBadges/SecondBadge") as Control
	if _balance_rig == null:
		_balance_rig = get_node_or_null(^"PreviewLayer/PreviewOverlay/BalanceRig") as ClashScaleRig
	if _damage_rig == null:
		_damage_rig = get_node_or_null(^"PreviewLayer/PreviewOverlay/DamageRig") as DamageForecastRig
	if _suppression_arrow == null:
		_suppression_arrow = get_node_or_null(^"PreviewLayer/PreviewOverlay/SuppressionArrow") as Control
	if _arrow_fill == null:
		_arrow_fill = get_node_or_null(^"PreviewLayer/PreviewOverlay/SuppressionArrow/ArrowFill") as Polygon2D
	if _duel_impact == null:
		_duel_impact = get_node_or_null(^"PreviewLayer/PreviewOverlay/DuelImpact") as DuelImpact
	if _morale_comet == null:
		_morale_comet = get_node_or_null(^"PreviewLayer/PreviewOverlay/MoraleComet") as MoraleComet
## 隐藏预览叠加层、清空全部 tooltip 并复位各模块与槽位。
## @internal
func _clear_and_hide_overlay(force: bool = false) -> void:
	_ensure_overlay_nodes()
	if not force and _is_balance_show_running():
		_begin_preview_linger()
		return
	_preview_lingering = false
	_lingering_tween = UIAnimationUtils.clear_tween(_lingering_tween)
	_arrow_tween = UIAnimationUtils.clear_tween(_arrow_tween)
	_balance_tween = UIAnimationUtils.clear_tween(_balance_tween)
	_impact_tween = UIAnimationUtils.clear_tween(_impact_tween)
	_morale_tween = UIAnimationUtils.clear_tween(_morale_tween)
	_damage_pulse_tween = UIAnimationUtils.clear_tween(_damage_pulse_tween)
	_last_damage_signature = ""
	_last_balance_interaction = null
	_morale_pair_key = ""
	_morale_seen.clear()
	_pending_morale_entries.clear()
	_morale_settled = false
	if _morale_comet != null:
		_morale_comet.clear()
	if _zone_badges != null:
		_zone_badges.clear()
	if _balance_rig != null:
		_balance_rig.clear()
	if _damage_rig != null:
		_damage_rig.clear()
	if _duel_impact != null:
		_duel_impact.clear(false)
		_duel_impact.visible = false
	if _suppression_arrow != null:
		_arrow_target_angle = _arrow_fill.rotation if _arrow_fill != null else 0.0
		_suppression_arrow.visible = false
	_set_overlay_visible(false)
	_cached_top_card_rect = Rect2()
	_cached_second_card_rect = Rect2()
	_top_badge_base_position = Vector2.ZERO
## 切换叠加层画布与根节点的可见性。
## @internal
func _set_overlay_visible(active: bool) -> void:
	if _preview_layer != null:
		_preview_layer.visible = active
	if _preview_overlay != null:
		_preview_overlay.visible = active
## 解析守区归属玩家 id：优先取 area.player_id，缺失时回落关联玩家数据 id。
## @pure
func _resolve_zone_owner_id() -> int:
	var local_id: int = _resolve_local_player_id()
	if area != null and local_id > 0 and area.player_id == RenderContext.PUBLIC_PLAYER_ID:
		return local_id
	if area != null and area.player_id > 0:
		return area.player_id
	var associated: RenderItem = _preview_manager.get_player() if _preview_manager != null else null
	if associated != null and associated.data != null:
		return associated.data.get_id()
	if area != null:
		return area.player_id
	return -1
## 解析当前攻方玩家 id：仅当主阶段非空时读取 get_main_stage_player_id()，否则返回 -1。
## @pure
func _resolve_attacker_id() -> int:
	if render_context == null or render_context.state_manager == null:
		return -1
	if render_context.state_manager.get_main_stage() == null:
		return -1
	if render_context.has_method(&"get_main_stage_player_id"):
		return int(render_context.call(&"get_main_stage_player_id"))
	return -1
## 解析本地玩家 id（不可用时返回 0）。
## @pure
func _resolve_local_player_id() -> int:
	if render_context != null and render_context.area_manager != null:
		return render_context.area_manager.local_player_id
	return 0
## 解析玩家显示名：负值返回「未知」、本地玩家返回「你」、否则优先会话昵称并回落「玩家<id>」，超过 6 字符截断补省略号。
## @pure
func _resolve_player_name(player_id: int) -> String:
	if player_id < 0:
		return "未知"
	var local_id: int = _resolve_local_player_id()
	if local_id > 0 and player_id == local_id:
		return "你"
	var session: Node = GlobalTransport.room_endpoint
	if session != null and session.has_method(&"get_user_name_by_player_id"):
		var resolved: String = String(session.get_user_name_by_player_id(player_id))
		if not resolved.is_empty():
			return _truncate_player_name(resolved)
	return _truncate_player_name("玩家%d" % player_id)
## 截断过长玩家名（≤6 字符 + “…”），优先保留尾部拼点结果与伤害数值。
## @pure
func _truncate_player_name(raw_name: String) -> String:
	if raw_name.length() <= PREVIEW_MAX_NAME_CHARS:
		return raw_name
	return raw_name.left(PREVIEW_MAX_NAME_CHARS) + "…"
## 从守区读取最近一次 Battle 斗牌交互事件（无或不匹配事件名时返回 null）。
## @nullable_pure
func _get_battle_interaction() -> RenderRequest.CardInteraction:
	if not (area is RenderAreaDefence):
		return null
	var defence_area: RenderAreaDefence = area as RenderAreaDefence
	var interaction: RenderRequest.CardInteraction = defence_area.get_latest_card_interaction()
	if interaction == null or interaction.event_name != &"Battle":
		return null
	return interaction
## 判断当前是否处于静默应用状态（渲染上下文或区域上下文标记静默）。
## @pure
func _is_silent_apply() -> bool:
	if render_context != null and render_context.silent_apply:
		return true
	if area != null and area.render_context != null and area.render_context.silent_apply:
		return true
	return false
## 判断斗牌事件是否与当前顶层/次层手牌匹配；非 COMPLETED 状态仅匹配原主牌（无次牌或原次牌）或仅剩原次牌。
## @pure
func _match_battle_interaction(interaction: RenderRequest.CardInteraction, top_hand: HandCardPack, second_hand: HandCardPack) -> bool:
	if interaction == null or top_hand == null:
		return false
	var top_id: int = top_hand.get_id()
	var second_id: int = second_hand.get_id() if second_hand != null else -1
	if interaction.event_status_code == BattleCommand.EventStatus.COMPLETED:
		return second_hand != null and top_id == interaction.primary_card_id and second_id == interaction.secondary_card_id
	if top_id == interaction.primary_card_id and (second_hand == null or second_id == interaction.secondary_card_id):
		return true
	if second_hand == null and top_id == interaction.secondary_card_id:
		return true
	return false
## 判断已显现天平是否应在新牌入区等待态下保持常驻（预览中且异主非自身守区，排除非 COMPLETED 终止事件）。
## @pure
func _should_hold_balance(forecast: DefencePreviewForecast.Forecast, interaction: RenderRequest.CardInteraction, matched_interaction: RenderRequest.CardInteraction) -> bool:
	if _balance_rig == null or not _balance_rig.visible:
		return false
	if _preview_manager == null or not _preview_manager.preview_mode:
		return false
	if not forecast.valid or not forecast.is_duel or forecast.is_self_zone:
		return false
	if matched_interaction != null:
		return false
	if interaction != null and interaction.event_status_code != BattleCommand.EventStatus.COMPLETED:
		return false
	return true
## 根据预测与匹配的斗牌事件构建展示状态（无匹配事件且为异主双牌时进入等待态隐藏结果）。
## @pure
func _build_duel_display_state(forecast: DefencePreviewForecast.Forecast, matched_interaction: RenderRequest.CardInteraction, top_hand: HandCardPack, second_hand: HandCardPack, zone_owner_id: int, attacker_id: int) -> DuelDisplayState:
	var state: DuelDisplayState = DuelDisplayState.new()
	state.duel_result = forecast.duel_result
	state.health_damage = forecast.health_damage
	state.mental_damage = forecast.mental_damage
	state.target_player_id = forecast.target_player_id
	state.is_self_zone = forecast.is_self_zone
	var local_id: int = _resolve_local_player_id()
	state.primary_face_power = top_hand.modified_power
	state.secondary_face_power = second_hand.modified_power if second_hand != null else 0
	state.top_owner_id = forecast.top_owner_id
	state.second_owner_id = forecast.second_owner_id
	state.zone_owner_id = zone_owner_id
	state.owner_label = _resolve_player_name(zone_owner_id)
	state.owner_text = "该守区属于 你" if (local_id > 0 and zone_owner_id == local_id) else "该守区属于 %s" % _resolve_player_name(zone_owner_id)
	state.top_text = "顶层 结算牌\n%s" % _resolve_player_name(forecast.top_owner_id)
	if forecast.has_second:
		state.second_text = ("次层 对抗牌\n%s" % _resolve_player_name(forecast.second_owner_id)) if forecast.is_duel else "次层 同归属\n单边不产生对抗"
	if matched_interaction == null:
		if forecast.is_duel:
			return state
		_apply_damage_display(state, forecast, zone_owner_id, attacker_id)
		return state
	if matched_interaction.event_status_code != BattleCommand.EventStatus.COMPLETED:
		return state
	if not forecast.is_duel:
		_apply_damage_display(state, forecast, zone_owner_id, attacker_id)
		return state
	var params: Dictionary[StringName, Variant] = matched_interaction.custom_params
	var primary_power: int = int(params.get(&"primary_power", forecast.top_power))
	var secondary_power: int = int(params.get(&"secondary_power", forecast.oppose_power))
	var duel_result: int = int(params.get(&"result", forecast.duel_result))
	var duel_diff: int = int(params.get(&"point_difference", forecast.duel_diff))
	state.duel_result = duel_result
	state.primary_power = primary_power
	state.secondary_power = secondary_power
	state.duel_diff = duel_diff
	state.show_balance = not forecast.is_self_zone
	state.balance_text = "威力 %d 对 威力 %d 拼点\n%s" % [primary_power, secondary_power, _duel_result_text(duel_result)]
	state.primary_delta = primary_power - top_hand.modified_power
	state.secondary_delta = (secondary_power - second_hand.modified_power) if second_hand != null else 0
	_apply_damage_display(state, forecast, zone_owner_id, attacker_id)
	return state
## 按伤害预测口径填充展示状态的伤害文案与可见性（格式化文本非空即显示）。
## @internal
func _apply_damage_display(state: DuelDisplayState, forecast: DefencePreviewForecast.Forecast, zone_owner_id: int, attacker_id: int) -> void:
	var damage_text: String = _format_damage_text(forecast, zone_owner_id, attacker_id)
	state.damage_text = damage_text
	state.show_damage = not damage_text.is_empty()
## 把拼点结果枚举转为中文提示词。
## @pure
func _duel_result_text(duel_result: int) -> String:
	match duel_result:
		DuelCommand.Context.Result.A_WIN:
			return "顶层牌胜"
		DuelCommand.Context.Result.B_WIN:
			return "次层牌胜"
	return "平局"
## 格式化结算伤害预测文本；按自身守区、全零伤害、未知目标、攻击者/防守者分支优先级生成文案。
## @pure
func _format_damage_text(forecast: DefencePreviewForecast.Forecast, zone_owner_id: int, attacker_id: int) -> String:
	if forecast.is_self_zone:
		return "无结算伤害\n未计入修饰器效果"
	if forecast.health_damage == 0 and forecast.mental_damage == 0:
		return "无结算伤害\n未计入修饰器效果"
	if forecast.target_player_id < 0:
		return ""
	if forecast.target_player_id == attacker_id and attacker_id >= 0:
		return "结算将对攻击者造成 %d 点生命伤害， %d 点精神伤害\n未计入修饰器效果" % [
			forecast.health_damage,
			forecast.mental_damage
		]
	if forecast.target_player_id == zone_owner_id:
		return "结算将对防守者造成 %d 点生命伤害， %d 点精神伤害\n未计入修饰器效果" % [
			forecast.health_damage,
			forecast.mental_damage
		]
	return ""
## 应用展示状态到各模块：tooltip、可见性与图标着色（模块内部细节不在此处展开）。
## @internal
func _apply_overlay_content(forecast: DefencePreviewForecast.Forecast, display: DuelDisplayState, zone_owner_id: int, preview_has_second: bool) -> void:
	var show_second: bool = preview_has_second and forecast.has_second
	var local_id: int = _resolve_local_player_id()
	var owner_is_local: bool = local_id > 0 and zone_owner_id == local_id
	var top_is_local: bool = local_id > 0 and forecast.top_owner_id == local_id
	var second_is_local: bool = local_id > 0 and forecast.second_owner_id == local_id
	if _zone_badges != null:
		_zone_badges.apply_state(display.owner_text, display.top_text, display.second_text if show_second else "", show_second, owner_is_local, top_is_local, second_is_local, display.owner_label)
	if _suppression_arrow != null:
		_suppression_arrow.visible = show_second and forecast.is_duel
	if _balance_rig != null and display.show_balance:
		_balance_rig.visible = true
		_apply_balance_rig_state(display, _is_top_card_left())
	if _balance_rig != null and not display.show_balance and not display.hold_balance:
		_balance_rig.clear()
	if _damage_rig != null and display.show_damage:
		var is_zero_damage: bool = display.is_self_zone or (display.health_damage == 0 and display.mental_damage == 0)
		_damage_rig.apply_state(display.health_damage, display.mental_damage, is_zero_damage, display.damage_text)
	if _damage_rig != null and not display.show_damage:
		_damage_rig.clear()
## 按展示状态写入天平 rig 的终态示数、工具提示与归属着色（不改倾角）。
## @internal
func _apply_balance_rig_state(display: DuelDisplayState, left_is_top: bool) -> void:
	if _balance_rig == null:
		return
	var local_id: int = _resolve_local_player_id()
	var left_owner_id: int = display.top_owner_id if left_is_top else display.second_owner_id
	var right_owner_id: int = display.second_owner_id if left_is_top else display.top_owner_id
	var left_is_local: bool = local_id > 0 and left_owner_id == local_id
	var right_is_local: bool = local_id > 0 and right_owner_id == local_id
	_balance_rig.apply_state(display.primary_power, display.secondary_power, display.duel_result, display.duel_diff, left_is_top, left_is_local, right_is_local, display.balance_text, display.primary_face_power, display.secondary_face_power)
## 天平状态通道：实时匹配 COMPLETED 异主拼点播放完整演出；静默/非实时直接写目标角与终态示数。
## @internal
func _update_balance_channel(display: DuelDisplayState, matched_interaction: RenderRequest.CardInteraction, trigger_interaction_once: bool) -> void:
	if _balance_rig == null:
		return
	var completed: bool = matched_interaction != null and matched_interaction.event_status_code == BattleCommand.EventStatus.COMPLETED
	var eligible: bool = display.show_balance and completed
	if not eligible:
		var balance_animating: bool = _balance_rig.is_animating()
		if display.hold_balance and balance_animating:
			_flush_pending_morale_early()
			return
		var morale_running: bool = _morale_tween != null and _morale_tween.is_valid() and _morale_tween.is_running()
		if not display.hold_balance or not balance_animating:
			_balance_tween = UIAnimationUtils.clear_tween(_balance_tween)
		if not display.hold_balance:
			_balance_rig.cancel_animation()
		_morale_tween = UIAnimationUtils.clear_tween(_morale_tween)
		if morale_running:
			_flush_pending_morale_early()
		_morale_settled = false
		_last_balance_interaction = null
		return
	var left_is_top: bool = _is_top_card_left()
	var target_angle: float = ClashScaleRig.compute_balance_tilt(display.duel_result, display.duel_diff, left_is_top)
	if _is_silent_apply():
		_balance_tween = UIAnimationUtils.clear_tween(_balance_tween)
		_balance_rig.cancel_animation()
		_apply_balance_rig_state(display, left_is_top)
		_balance_rig.set_beam_angle(target_angle)
		_morale_tween = UIAnimationUtils.clear_tween(_morale_tween)
		_morale_settled = false
		_last_balance_interaction = matched_interaction
		return
	if not trigger_interaction_once:
		if _balance_rig.is_animating():
			return
		_balance_tween = UIAnimationUtils.clear_tween(_balance_tween)
		_balance_rig.cancel_animation()
		_apply_balance_rig_state(display, left_is_top)
		_balance_rig.set_beam_angle(target_angle)
		_last_balance_interaction = matched_interaction
		return
	if matched_interaction == _last_balance_interaction:
		return
	var interrupted_show: bool = _balance_rig.is_animating() or (_morale_tween != null and _morale_tween.is_valid() and _morale_tween.is_running())
	_last_balance_interaction = matched_interaction
	_balance_tween = UIAnimationUtils.clear_tween(_balance_tween)
	_balance_rig.cancel_animation()
	_morale_tween = UIAnimationUtils.clear_tween(_morale_tween)
	if interrupted_show:
		_flush_pending_morale_early()
	var left_face: int = display.primary_face_power if left_is_top else display.secondary_face_power
	var right_face: int = display.secondary_face_power if left_is_top else display.primary_face_power
	var left_duel: int = display.primary_power if left_is_top else display.secondary_power
	var right_duel: int = display.secondary_power if left_is_top else display.primary_power
	var has_delta: bool = left_face != left_duel or right_face != right_duel
	var tween: Tween = create_tween()
	ClashScaleRig.do_duel_show(tween, _balance_rig, left_face, right_face, left_duel, right_duel, target_angle)
	_balance_tween = UIAnimationUtils.replace_tween(_balance_tween, tween)
	_schedule_morale_settle(ClashScaleRig.compute_show_duration(has_delta))
## 同步当前守区牌对的战意追踪基线（牌对变化时重置并快照，未记录玩家先建立基线）
## @internal
func _sync_morale_tracking(display: DuelDisplayState) -> void:
	if display.top_owner_id <= 0 or display.second_owner_id <= 0 or display.top_owner_id == display.second_owner_id:
		_reset_morale_pair()
		return
	var pair_key: String = "%d|%d" % [display.top_owner_id, display.second_owner_id]
	if pair_key != _morale_pair_key:
		if _is_balance_show_running():
			_flush_pending_morale_early()
		_morale_pair_key = pair_key
		_morale_seen.clear()
		_pending_morale_entries.clear()
		_morale_settled = false
	_snapshot_morale_if_absent(display.top_owner_id)
	_snapshot_morale_if_absent(display.second_owner_id)
## 重置战意牌对追踪状态
## @internal
func _reset_morale_pair() -> void:
	if _is_balance_show_running():
		_flush_pending_morale_early()
	_morale_pair_key = ""
	_morale_seen.clear()
	_pending_morale_entries.clear()
	_morale_settled = false
## 为尚无快照的玩家建立战意基线
## @internal
func _snapshot_morale_if_absent(player_id: int) -> void:
	if _morale_seen.has(player_id):
		return
	var pack: PlayerPack = _get_player_pack(player_id)
	if pack == null:
		return
	_store_morale_snapshot(player_id, pack)
## 取指定玩家的玩家数据包
## @nullable_pure
func _get_player_pack(player_id: int) -> PlayerPack:
	if render_context == null:
		return null
	var item: RenderItem = render_context.get_render_item_by_id(PlayerPack.get_class_name_static(), player_id)
	if item == null or item.data == null:
		return null
	return item.data as PlayerPack
## 记录玩家战意快照
## @internal
func _store_morale_snapshot(player_id: int, pack: PlayerPack) -> void:
	_morale_seen[player_id] = {
		&"attack": pack.morale_attack,
		&"defense": pack.morale_defense,
		&"neutral": pack.morale_neutral,
		&"sequence": pack.morale_sequence.duplicate(),
	}
## 比较玩家战意快照，记录新增槽位；清空/回绕时重置基线不产生彗星
## @internal
func _detect_morale_changes() -> void:
	if _morale_pair_key.is_empty():
		return
	var gained: bool = false
	for player_id: int in _morale_seen.keys():
		var pack: PlayerPack = _get_player_pack(player_id)
		if pack == null:
			continue
		var prev: Dictionary = _morale_seen[player_id]
		var old_attack: int = int(prev.get(&"attack", 0))
		var old_defense: int = int(prev.get(&"defense", 0))
		var old_neutral: int = int(prev.get(&"neutral", 0))
		var old_seq: PackedInt32Array = prev.get(&"sequence", PackedInt32Array())
		var old_total: int = old_attack + old_defense + old_neutral
		var new_total: int = pack.morale_attack + pack.morale_defense + pack.morale_neutral
		var new_seq: PackedInt32Array = pack.morale_sequence
		if new_total < old_total or new_seq.size() < old_seq.size():
			_store_morale_snapshot(player_id, pack)
			continue
		if new_total == old_total and new_seq.size() == old_seq.size():
			continue
		var player_gained: bool = false
		if new_seq.size() > old_seq.size():
			for idx: int in range(old_seq.size(), new_seq.size()):
				_pending_morale_entries.append({&"player_id": player_id, &"slot_index": idx, &"morale_type": int(new_seq[idx])})
				player_gained = true
		if not player_gained:
			var fallback_type: int = _infer_morale_type(old_attack, old_defense, old_neutral, pack)
			for idx: int in range(old_total, new_total):
				_pending_morale_entries.append({&"player_id": player_id, &"slot_index": idx, &"morale_type": fallback_type})
				player_gained = true
		_store_morale_snapshot(player_id, pack)
		if player_gained:
			gained = true
	if gained and _morale_settled:
		_spawn_pending_morale_comets()
## 序列缺失时按三侧计数增量推断新增战意类型
## @pure
func _infer_morale_type(old_attack: int, old_defense: int, old_neutral: int, pack: PlayerPack) -> int:
	if pack.morale_attack > old_attack:
		return StatusConstants.MORALE_KIND_ATTACK
	if pack.morale_defense > old_defense:
		return StatusConstants.MORALE_KIND_DEFENSE
	return StatusConstants.MORALE_KIND_NEUTRAL
## 安排天平平衡后的战意彗星触发
## @internal
func _schedule_morale_settle(duration: float) -> void:
	_morale_settled = false
	_morale_tween = UIAnimationUtils.clear_tween(_morale_tween)
	var tween: Tween = create_tween()
	tween.tween_interval(maxf(0.0, duration))
	tween.tween_callback(_on_balance_settled)
	_morale_tween = UIAnimationUtils.replace_tween(_morale_tween, tween)
## 天平达到平衡：标记已平衡并发送待发战意彗星
## @signal_listener
func _on_balance_settled() -> void:
	_morale_settled = true
	_spawn_pending_morale_comets()
	if _preview_lingering:
		_schedule_lingering_cleanup()
## 天平演出被中途打断时，提前释放已累积的战意粒子槽条目。
## @internal
func _flush_pending_morale_early() -> void:
	if _pending_morale_entries.is_empty():
		return
	_spawn_pending_morale_comets()
## 把待发战意槽条目转化为战意彗星
## @internal
func _spawn_pending_morale_comets() -> void:
	if _pending_morale_entries.is_empty() or _morale_comet == null:
		return
	var origin: Vector2 = _get_comet_origin_global()
	var targets: Array[Dictionary] = []
	for entry: Dictionary in _pending_morale_entries:
		var player_id: int = int(entry.get(&"player_id", 0))
		var slot_index: int = int(entry.get(&"slot_index", -1))
		var morale_type: int = int(entry.get(&"morale_type", StatusConstants.MORALE_KIND_NEUTRAL))
		var target_pos: Vector2 = _resolve_morale_slot_global(player_id, slot_index)
		if target_pos == Vector2.INF:
			continue
		targets.append({&"pos": target_pos, &"color": _morale_color(morale_type)})
	_pending_morale_entries.clear()
	if targets.is_empty():
		return
	_morale_comet.spawn_flights(origin, targets)
## 经公共渲染数据取目标玩家战意槽中心全局坐标
## @nullable_pure
func _resolve_morale_slot_global(player_id: int, slot_index: int) -> Vector2:
	if render_context == null:
		return Vector2.INF
	var provider: Variant = render_context.get_render_data(RenderContext.morale_slot_anchor_key(player_id))
	if provider == null or not (provider is Object):
		return Vector2.INF
	var obj: Object = provider as Object
	if not obj.has_method(&"get_morale_slot_center_global"):
		return Vector2.INF
	var center: Vector2 = obj.call(&"get_morale_slot_center_global", slot_index)
	return center
## 把战意类型映射为状态面板同源颜色
## @pure
func _morale_color(morale_type: int) -> Color:
	match morale_type:
		StatusConstants.MORALE_KIND_ATTACK:
			return StatusConstants.COLOR_MORALE_ATTACK
		StatusConstants.MORALE_KIND_DEFENSE:
			return StatusConstants.COLOR_MORALE_DEFENSE
	return StatusConstants.COLOR_MORALE_NEUTRAL
## 取彗星发射起点（天平 rig 中心，缺失时预览overlay中心）
## @pure
func _get_comet_origin_global() -> Vector2:
	if _balance_rig != null:
		return _balance_rig.global_position + _balance_rig.size * 0.5
	if _preview_overlay != null:
		return _preview_overlay.global_position + _preview_overlay.size * 0.5
	return Vector2.ZERO
## 玩家区渲染事件回调：观察战意增量
## @signal_listener
func _on_players_area_render_event(_event: RenderEvent) -> void:
	if _preview_manager != null and _preview_manager.preview_mode:
		_detect_morale_changes()
## 伤害强调一次性通道：伤害数值快照变化时播放脉冲；静默路径直接复位不建 tween。
## @internal
func _update_damage_pulse_channel(display: DuelDisplayState, trigger_interaction_once: bool) -> void:
	if _damage_rig == null:
		return
	if not display.show_damage:
		_damage_pulse_tween = UIAnimationUtils.clear_tween(_damage_pulse_tween)
		_last_damage_signature = ""
		_damage_rig.reset_pulse()
		return
	var signature: String = "%d|%d|%d" % [display.health_damage, display.mental_damage, 1 if display.is_self_zone else 0]
	if _is_silent_apply() or not trigger_interaction_once:
		_damage_pulse_tween = UIAnimationUtils.clear_tween(_damage_pulse_tween)
		_damage_rig.reset_pulse()
		_last_damage_signature = signature
		return
	if signature == _last_damage_signature:
		return
	_last_damage_signature = signature
	_damage_pulse_tween = UIAnimationUtils.clear_tween(_damage_pulse_tween)
	_damage_rig.reset_pulse()
	var tween: Tween = create_tween()
	DamageForecastRig.do_damage_pulse(tween, _damage_rig)
	_damage_pulse_tween = UIAnimationUtils.replace_tween(_damage_pulse_tween, tween)
## 拼点胜负冲击一次性通道：仅实时 CARD_INTERACTION 匹配 COMPLETED 异主拼点且 trigger_interaction_once 为真时播放；牌偏移持续到事件切换或清理。
## @internal
func _update_impact_channel(display: DuelDisplayState, matched_interaction: RenderRequest.CardInteraction, trigger_interaction_once: bool, _forecast: DefencePreviewForecast.Forecast, top_item: RenderItem, second_item: RenderItem) -> void:
	if _duel_impact == null:
		return
	var completed: bool = matched_interaction != null and matched_interaction.event_status_code == BattleCommand.EventStatus.COMPLETED
	var eligible: bool = display.show_balance and completed
	if not eligible:
		_reset_duel_impact()
		_last_impact_interaction = null
		return
	if _is_silent_apply():
		_reset_duel_impact()
		_last_impact_interaction = matched_interaction
		return
	if matched_interaction != _last_impact_interaction:
		if not trigger_interaction_once:
			_reset_duel_impact()
			_last_impact_interaction = matched_interaction
			return
		_last_impact_interaction = matched_interaction
		_reset_duel_impact()
		_snap_preview_cards_to_layout(top_item, second_item)
		_duel_impact.set_card_rects(_cached_top_card_rect, _cached_second_card_rect)
		_duel_impact.set_card_targets(top_item, second_item)
		_duel_impact.visible = true
		var tween: Tween = create_tween()
		DuelImpact.do_duel_effect(tween, _duel_impact, display.duel_result)
		_impact_tween = UIAnimationUtils.replace_tween(_impact_tween, tween)
		tween.finished.connect(_on_impact_tween_finished, CONNECT_ONE_SHOT)
		return
	_duel_impact.set_card_targets(top_item, second_item)
## 清空冲击补间槽位并复位隐藏冲击模块（含恢复牌基准与清空牌绑定）。
## @internal
func _reset_duel_impact() -> void:
	_impact_tween = UIAnimationUtils.clear_tween(_impact_tween)
	if _duel_impact == null:
		return
	_duel_impact.clear()
	_duel_impact.visible = false
## 立即把顶/次牌按当前预览几何落位，作为新事件冲击位移的稳定基准。
## @internal
func _snap_preview_cards_to_layout(top_item: RenderItem, second_item: RenderItem) -> void:
	layout_tween = UIAnimationUtils.clear_tween(layout_tween)
	_snap_card_to_rect(top_item, _cached_top_card_rect)
	_snap_card_to_rect(second_item, _cached_second_card_rect)
## 将单张牌缩放并定位到目标屏幕矩形（矩形或牌尺寸无效时跳过）。
## @internal
func _snap_card_to_rect(item: RenderItem, rect: Rect2) -> void:
	if item == null or rect.size.x <= 0.0 or rect.size.y <= 0.0 or item.size.x <= 0.0 or item.size.y <= 0.0:
		return
	item.scale = Vector2(rect.size.x / item.size.x, rect.size.y / item.size.y)
	item.rotation = 0.0
	item.global_position = rect.position
## 仅复位并隐藏冲击模块，不动补间槽位。
## @internal
func _hide_duel_impact() -> void:
	if _duel_impact == null:
		return
	_duel_impact.reset_impact()
	_duel_impact.visible = false
## 把顶/次牌矩形换算为布局障碍并返回合并副本。
## @pure
func _merge_obstacles(base: Array[Rect2], extra: Array[Rect2]) -> Array[Rect2]:
	var out: Array[Rect2] = []
	for rect: Rect2 in base:
		out.append(rect)
	for rect: Rect2 in extra:
		out.append(rect)
	return out
## 按预览参数计算牌矩形（含顶牌 ±FLOAT_AMPLITUDE 浮动包络）并放置徽标、天平、伤害 rig 与箭头。
## @internal
func _layout_overlay(top_item: RenderItem, second_item: RenderItem, preview: DefenceAnimationManager.PreviewParams, forecast: DefencePreviewForecast.Forecast, display: DuelDisplayState) -> bool:
	var top_size: Vector2 = _resolve_card_size(top_item)
	_cached_top_card_rect = _compute_card_rect(preview.top_global, top_size, preview.top_scale)
	var top_envelope: Rect2 = _expand_float_envelope(_cached_top_card_rect)
	var show_second: bool = preview.has_second and forecast.has_second and second_item != null
	_cached_second_card_rect = _compute_card_rect(preview.second_global, _resolve_card_size(second_item), preview.second_scale) if show_second else Rect2()
	var second_envelope: Rect2 = _expand_float_envelope(_cached_second_card_rect) if show_second else Rect2()
	var show_arrow: bool = show_second and forecast.is_duel
	_update_suppression_arrow(_cached_top_card_rect, show_arrow)
	var view_size: Vector2 = _get_view_size()
	var safe: Rect2 = _safe_vertical_bounds(view_size)
	var obstacles: Array[Rect2] = [top_envelope]
	if show_second:
		obstacles.append(second_envelope)
	var arrow_rect: Rect2 = _get_arrow_unrotated_rect()
	if arrow_rect.size != Vector2.ZERO:
		obstacles.append(arrow_rect)
	var placed: Array[Rect2] = []
	if not show_second:
		return _layout_single_card(display, safe, obstacles, placed)
	return _layout_two_cards(display, safe, obstacles, placed)
## 单牌布局：OwnerBadge 与 DamageRig 位于牌左侧右对齐成列（牌左 16px、间距 8px、整体垂直居中），TopBadge 位于牌外侧。
## @internal
func _layout_single_card(display: DuelDisplayState, safe: Rect2, obstacles: Array[Rect2], placed: Array[Rect2]) -> bool:
	var column_left_ok: bool = _try_single_column(false, display, safe, obstacles, placed)
	var badge_prefer_right: bool = true
	if not column_left_ok:
		var column_right_ok: bool = _try_single_column(true, display, safe, obstacles, placed)
		if not column_right_ok:
			return false
		badge_prefer_right = false
	var all_obstacles: Array[Rect2] = _merge_obstacles(obstacles, placed)
	return _place_badge(_top_badge, _cached_top_card_rect, badge_prefer_right, all_obstacles, safe, placed)
## 单牌左列/右列尝试：OwnerBadge 在上、DamageRig 在其下（间距 8px），整列垂直居中牌心并夹入安全区。
## @internal
func _try_single_column(place_right: bool, display: DuelDisplayState, safe: Rect2, obstacles: Array[Rect2], placed: Array[Rect2]) -> bool:
	if _owner_badge == null:
		return false
	var card_rect: Rect2 = _cached_top_card_rect
	var owner_size: Vector2 = _owner_badge.size
	var damage_size: Vector2 = Vector2.ZERO
	if display.show_damage and _damage_rig != null:
		damage_size = _damage_rig.size
	var total_h: float = owner_size.y
	if display.show_damage:
		total_h += PREVIEW_BLOCK_GAP + damage_size.y
	if total_h > safe.size.y:
		return false
	var col_top: float = clampf(card_rect.get_center().y - total_h * 0.5, safe.position.y, safe.end.y - total_h)
	var owner_x: float = (card_rect.end.x + PREVIEW_BADGE_GAP_X) if place_right else (card_rect.position.x - PREVIEW_BADGE_GAP_X - owner_size.x)
	var owner_rect: Rect2 = Rect2(Vector2(owner_x, col_top), owner_size)
	if not _is_rect_inside(owner_rect, safe):
		return false
	if _rect_hits_any(owner_rect, obstacles, PREVIEW_BLOCK_GAP):
		return false
	if not display.show_damage:
		_owner_badge.position = owner_rect.position
		placed.append(owner_rect)
		return true
	var damage_x: float = (card_rect.end.x + PREVIEW_BADGE_GAP_X) if place_right else (card_rect.position.x - PREVIEW_BADGE_GAP_X - damage_size.x)
	var damage_rect: Rect2 = Rect2(Vector2(damage_x, col_top + owner_size.y + PREVIEW_BLOCK_GAP), damage_size)
	if not _is_rect_inside(damage_rect, safe):
		return false
	if _rect_hits_any(damage_rect, obstacles, PREVIEW_BLOCK_GAP):
		return false
	var owner_obstacle: Array[Rect2] = [owner_rect]
	if _rect_hits_any(damage_rect, owner_obstacle, PREVIEW_BLOCK_GAP):
		return false
	_owner_badge.position = owner_rect.position
	_damage_rig.position = damage_rect.position
	placed.append(owner_rect)
	placed.append(damage_rect)
	return true
## 双牌布局：天平与伤害 rig 按中缝定位，TopBadge 在顶牌外侧，OwnerBadge 居中列，DamageRig（同归属）在次牌外侧，SecondBadge 在次牌上方优先。
## @internal
func _layout_two_cards(display: DuelDisplayState, safe: Rect2, obstacles: Array[Rect2], placed: Array[Rect2]) -> bool:
	var top_rect: Rect2 = _cached_top_card_rect
	var second_rect: Rect2 = _cached_second_card_rect
	var mid: Vector2 = (top_rect.get_center() + second_rect.get_center()) * 0.5
	if display.show_balance or display.hold_balance:
		if not _place_balance_rig(mid, top_rect, second_rect, safe, obstacles, placed):
			return false
		if display.show_damage:
			if not _place_duel_damage_rig(mid, safe, obstacles, placed):
				return false
	var top_prefer_right: bool = top_rect.get_center().x >= second_rect.get_center().x
	var top_obstacles: Array[Rect2] = _merge_obstacles(obstacles, placed)
	if not _place_badge(_top_badge, top_rect, top_prefer_right, top_obstacles, safe, placed):
		return false
	if not _place_owner_badge(safe, obstacles, placed):
		return false
	if display.show_damage and not display.show_balance:
		var damage_obstacles: Array[Rect2] = _merge_obstacles(obstacles, placed)
		if not _place_side_damage_rig(safe, damage_obstacles, placed):
			return false
	var second_obstacles: Array[Rect2] = _merge_obstacles(obstacles, placed)
	return _place_second_badge(second_rect, top_rect, second_obstacles, safe, placed)
## 放置天平 rig：中心 (mid.x, mid.y-66)，宽度 min(168, 空隙宽-16)，不越安全区、不碰牌包络与箭头。
## @internal
func _place_balance_rig(mid: Vector2, top_rect: Rect2, second_rect: Rect2, safe: Rect2, obstacles: Array[Rect2], placed: Array[Rect2]) -> bool:
	if _balance_rig == null:
		return false
	var left_card: Rect2 = top_rect if top_rect.get_center().x <= second_rect.get_center().x else second_rect
	var right_card: Rect2 = second_rect if left_card == top_rect else top_rect
	var gap: float = right_card.position.x - left_card.end.x
	var available: float = gap - PREVIEW_BLOCK_GAP * 2.0
	var width: float = minf(PREVIEW_BALANCE_MAX_WIDTH, available)
	if width < PREVIEW_BALANCE_MIN_WIDTH:
		return false
	var rig_size: Vector2 = Vector2(width, _balance_rig.size.y)
	var rect: Rect2 = Rect2(Vector2(mid.x, mid.y + PREVIEW_BALANCE_Y_OFFSET) - rig_size * 0.5, rig_size)
	if not _is_rect_inside(rect, safe):
		return false
	if _rect_hits_any(rect, obstacles, PREVIEW_BLOCK_GAP):
		return false
	_balance_rig.size = rig_size
	_balance_rig.position = rect.position
	placed.append(rect)
	return true
## 拼点进行时放置 DamageRig：中心 (mid.x, mid.y+60)，与箭头底边及牌包络保持 8px 净距。
## @internal
func _place_duel_damage_rig(mid: Vector2, safe: Rect2, obstacles: Array[Rect2], placed: Array[Rect2]) -> bool:
	if _damage_rig == null:
		return false
	var rect_size: Vector2 = _damage_rig.size
	var rect: Rect2 = Rect2(Vector2(mid.x, mid.y + PREVIEW_DAMAGE_Y_OFFSET) - rect_size * 0.5, rect_size)
	if not _is_rect_inside(rect, safe):
		return false
	var all_obstacles: Array[Rect2] = _merge_obstacles(obstacles, placed)
	if _rect_hits_any(rect, all_obstacles, PREVIEW_BLOCK_GAP):
		return false
	_damage_rig.position = rect.position
	placed.append(rect)
	return true
## 放置 OwnerBadge：双牌且压制箭头可见时贴近箭头（上、下、左、右），否则沿用近中心扫描。
## @internal
func _place_owner_badge(safe: Rect2, obstacles: Array[Rect2], placed: Array[Rect2]) -> bool:
	if _owner_badge == null:
		return false
	var all_obstacles: Array[Rect2] = _merge_obstacles(obstacles, placed)
	var arrow_rect: Rect2 = _get_arrow_unrotated_rect()
	var rect: Rect2 = Rect2()
	if arrow_rect.size != Vector2.ZERO:
		rect = _solve_owner_badge_near_arrow(arrow_rect, all_obstacles, safe)
	if rect.size == Vector2.ZERO:
		var view_size: Vector2 = _get_view_size()
		var hand_top_y: float = view_size.y * PREVIEW_HAND_TOP_ANCHOR_RATIO + PREVIEW_HAND_TOP_OFFSET_SUM
		var preferred_y: float = (hand_top_y + _cached_top_card_rect.get_center().y) * 0.5
		rect = _solve_near_rect(_owner_badge.size, Vector2(view_size.x * 0.5, preferred_y), all_obstacles, safe)
	if rect.size == Vector2.ZERO:
		return false
	_owner_badge.position = rect.position
	placed.append(rect)
	return true
## 在压制箭头四周按 上→下→左→右 锚定归属徽标；均不可行返回零矩形由近中心扫描退化。
## @pure
func _solve_owner_badge_near_arrow(arrow_rect: Rect2, obstacles: Array[Rect2], safe: Rect2) -> Rect2:
	var badge_size: Vector2 = _owner_badge.size
	var arrow_center: Vector2 = arrow_rect.get_center()
	var anchors: Array[Vector2] = [
		Vector2(arrow_center.x - badge_size.x * 0.5, arrow_rect.position.y - PREVIEW_BLOCK_GAP - badge_size.y),
		Vector2(arrow_center.x - badge_size.x * 0.5, arrow_rect.end.y + PREVIEW_BLOCK_GAP),
		Vector2(arrow_rect.position.x - PREVIEW_BLOCK_GAP - badge_size.x, arrow_center.y - badge_size.y * 0.5),
		Vector2(arrow_rect.end.x + PREVIEW_BLOCK_GAP, arrow_center.y - badge_size.y * 0.5),
	]
	for anchor_pos: Vector2 in anchors:
		var candidate: Rect2 = Rect2(anchor_pos, badge_size)
		if not _is_rect_inside(candidate, safe):
			continue
		if _rect_hits_any(candidate, obstacles, PREVIEW_BLOCK_GAP):
			continue
		return candidate
	return Rect2()
## 同归属双牌放置 DamageRig：在次牌外侧空区，从贴近次牌处向外按步长扫描避让。
## @internal
func _place_side_damage_rig(safe: Rect2, obstacles: Array[Rect2], placed: Array[Rect2]) -> bool:
	if _damage_rig == null:
		return false
	var rect_size: Vector2 = _damage_rig.size
	var outer_right: bool = _cached_second_card_rect.get_center().x >= _cached_top_card_rect.get_center().x
	var min_x: float = (_cached_second_card_rect.end.x + PREVIEW_BADGE_GAP_X) if outer_right else safe.position.x
	var max_x: float = safe.end.x if outer_right else (_cached_second_card_rect.position.x - PREVIEW_BADGE_GAP_X)
	var max_pos_x: float = max_x - rect_size.x
	if max_pos_x < min_x:
		return false
	var start_x: float = min_x if outer_right else max_pos_x
	var min_y: float = safe.position.y
	var max_y: float = safe.end.y - rect_size.y
	if max_y < min_y:
		return false
	var ideal_y: float = clampf(_cached_second_card_rect.get_center().y - rect_size.y * 0.5, min_y, max_y)
	for xi in PREVIEW_LAYOUT_SCAN:
		var x_step: float = _scan_offset(xi)
		var x_val: float = start_x + x_step if outer_right else start_x - x_step
		if x_val < min_x or x_val > max_pos_x:
			continue
		for yi in PREVIEW_LAYOUT_SCAN:
			var y_val: float = ideal_y + _scan_offset(yi)
			if y_val < min_y or y_val > max_y:
				continue
			var candidate: Rect2 = Rect2(Vector2(x_val, y_val), rect_size)
			if _rect_hits_any(candidate, obstacles, PREVIEW_BLOCK_GAP):
				continue
			_damage_rig.position = candidate.position
			placed.append(candidate)
			return true
	return false
## 放置 SecondBadge：优先侧面且右侧优先，侧面不可行时回退上下/内外锚点扫描。
## @internal
func _place_second_badge(second_rect: Rect2, top_rect: Rect2, obstacles: Array[Rect2], safe: Rect2, placed: Array[Rect2]) -> bool:
	if _second_badge == null:
		return false
	if _place_badge(_second_badge, second_rect, true, obstacles, safe, placed):
		return true
	var badge_size: Vector2 = _second_badge.size
	var second_is_right: bool = second_rect.get_center().x >= top_rect.get_center().x
	var outer_x: float = (second_rect.end.x + PREVIEW_BADGE_GAP_X) if second_is_right else (second_rect.position.x - PREVIEW_BADGE_GAP_X - badge_size.x)
	var inner_x: float = (second_rect.position.x - PREVIEW_BADGE_GAP_X - badge_size.x) if second_is_right else (second_rect.end.x + PREVIEW_BADGE_GAP_X)
	var centered_x: float = second_rect.get_center().x - badge_size.x * 0.5
	var centered_y: float = second_rect.get_center().y - badge_size.y * 0.5
	var anchors: Array[Vector2] = [
		Vector2(centered_x, second_rect.position.y - PREVIEW_BADGE_GAP_X - badge_size.y),
		Vector2(centered_x, second_rect.end.y + PREVIEW_BADGE_GAP_X),
		Vector2(outer_x, centered_y),
		Vector2(inner_x, centered_y),
	]
	for anchor: Vector2 in anchors:
		for yi in PREVIEW_LAYOUT_SCAN:
			var y_val: float = anchor.y + _scan_offset(yi)
			if y_val < safe.position.y or y_val > safe.end.y - badge_size.y:
				continue
			for xi in PREVIEW_LAYOUT_SCAN:
				var x_val: float = anchor.x + _scan_offset(xi)
				var candidate: Rect2 = Rect2(Vector2(x_val, y_val), badge_size)
				if not _is_rect_inside(candidate, safe):
					continue
				if _rect_hits_any(candidate, obstacles, PREVIEW_BLOCK_GAP):
					continue
				_second_badge.position = candidate.position
				placed.append(candidate)
				return true
	return false
## 在牌外侧（优先首选侧）放置顶/次徽标，先竖向扫描再横向内收，避开全部障碍与安全区边界。
## @internal
func _place_badge(target: Control, card_rect: Rect2, prefer_right: bool, obstacles: Array[Rect2], safe: Rect2, placed: Array[Rect2]) -> bool:
	if target == null:
		return false
	var rect: Rect2 = _solve_badge_rect(target.size, card_rect, prefer_right, obstacles, safe)
	if rect.size == Vector2.ZERO:
		return false
	target.position = rect.position
	if target == _top_badge:
		_top_badge_base_position = rect.position
	placed.append(rect)
	return true
## 徽标外侧候选求解：左右两侧各按「竖向步进 × 横向步进」扫描安全区内的无冲突矩形。
## @pure
func _solve_badge_rect(rect_size: Vector2, card_rect: Rect2, prefer_right: bool, obstacles: Array[Rect2], safe: Rect2) -> Rect2:
	var min_center_y: float = safe.position.y + rect_size.y * 0.5
	var max_center_y: float = safe.end.y - rect_size.y * 0.5
	if max_center_y < min_center_y:
		return Rect2()
	var center_y: float = clampf(card_rect.get_center().y, min_center_y, max_center_y)
	var base_y: float = center_y - rect_size.y * 0.5
	var side_options: Array[bool] = [prefer_right, not prefer_right]
	for on_right: bool in side_options:
		var base_x: float = (card_rect.end.x + PREVIEW_BADGE_GAP_X) if on_right else (card_rect.position.x - PREVIEW_BADGE_GAP_X - rect_size.x)
		for yi in PREVIEW_LAYOUT_SCAN:
			var y_val: float = base_y + _scan_offset(yi)
			if y_val < safe.position.y or y_val > safe.end.y - rect_size.y:
				continue
			for xi in PREVIEW_LAYOUT_SCAN:
				var x_step: float = _scan_offset(xi)
				var x_val: float = base_x + x_step if on_right else base_x - x_step
				var candidate: Rect2 = Rect2(Vector2(x_val, y_val), rect_size)
				if not _is_rect_inside(candidate, safe):
					continue
				if _rect_hits_any(candidate, obstacles, PREVIEW_BLOCK_GAP):
					continue
				return candidate
	return Rect2()
## 以首选中心为起点、按 ±步长扫描求解不越安全区且不碰障碍的矩形（先纵向再横向）。
## @pure
func _solve_near_rect(rect_size: Vector2, preferred_center: Vector2, obstacles: Array[Rect2], safe: Rect2) -> Rect2:
	var min_center_x: float = safe.position.x + rect_size.x * 0.5
	var max_center_x: float = safe.end.x - rect_size.x * 0.5
	var min_center_y: float = safe.position.y + rect_size.y * 0.5
	var max_center_y: float = safe.end.y - rect_size.y * 0.5
	if max_center_x < min_center_x or max_center_y < min_center_y:
		return Rect2()
	var center_x: float = clampf(preferred_center.x, min_center_x, max_center_x)
	var center_y: float = clampf(preferred_center.y, min_center_y, max_center_y)
	for xi in PREVIEW_LAYOUT_SCAN:
		var x_val: float = center_x + _scan_offset(xi)
		if x_val < min_center_x or x_val > max_center_x:
			continue
		for yi in PREVIEW_LAYOUT_SCAN:
			var y_val: float = center_y + _scan_offset(yi)
			if y_val < min_center_y or y_val > max_center_y:
				continue
			var candidate: Rect2 = Rect2(Vector2(x_val - rect_size.x * 0.5, y_val - rect_size.y * 0.5), rect_size)
			if _rect_hits_any(candidate, obstacles, PREVIEW_BLOCK_GAP):
				continue
			return candidate
	return Rect2()
## 扫描步长偏移：index=0→0，1→+step，2→-step，3→+2step，4→-2step，依此类推。
## @pure
func _scan_offset(index: int) -> float:
	if index == 0:
		return 0.0
	var half_index: float = floorf(float(index + 1) * 0.5)
	if index % 2 == 1:
		return half_index * PREVIEW_LAYOUT_STEP
	return -half_index * PREVIEW_LAYOUT_STEP
## 随顶牌浮动位移实时更新顶层徽标位置（基于布局时的基准位置平移，不重算布局）。
## @internal
func _update_top_badge_float(float_offset: float) -> void:
	if _top_badge == null or _top_badge_base_position == Vector2.ZERO:
		return
	if _preview_overlay == null or not _preview_overlay.visible:
		return
	_top_badge.position = _top_badge_base_position + Vector2(0.0, float_offset)
## 定位中央压制箭头至顶/次牌心连线中点下方基准位，并从当前角度经最短角路径平滑旋转填充多边形指向次牌（保持控件的矩形中心不随旋转偏移）。
## @internal
func _update_suppression_arrow(top_card_rect: Rect2, show_arrow: bool) -> void:
	if _suppression_arrow == null:
		return
	if not show_arrow or _cached_second_card_rect.size == Vector2.ZERO:
		_arrow_tween = UIAnimationUtils.clear_tween(_arrow_tween)
		_arrow_target_angle = _arrow_fill.rotation if _arrow_fill != null else 0.0
		_suppression_arrow.visible = false
		return
	var arrow_size: Vector2 = _suppression_arrow.size if _suppression_arrow.size.x > 0.0 and _suppression_arrow.size.y > 0.0 else PREVIEW_ARROW_SIZE
	_suppression_arrow.size = arrow_size
	var top_center: Vector2 = top_card_rect.get_center()
	var second_center: Vector2 = _cached_second_card_rect.get_center()
	var mid: Vector2 = (top_center + second_center) * 0.5
	_suppression_arrow.position = mid + Vector2(0.0, PREVIEW_ARROW_Y_OFFSET) - arrow_size * 0.5
	_suppression_arrow.visible = true
	var target_angle: float = atan2(second_center.y - top_center.y, second_center.x - top_center.x)
	var current_angle: float = _arrow_fill.rotation if _arrow_fill != null else 0.0
	var running_same: bool = _arrow_tween != null and _arrow_tween.is_valid() and _arrow_tween.is_running() and absf(angle_difference(_arrow_target_angle, target_angle)) <= 0.005
	if running_same:
		return
	_arrow_target_angle = target_angle
	var delta_angle: float = angle_difference(current_angle, target_angle)
	if absf(delta_angle) <= 0.002:
		_set_arrow_rotation(target_angle)
		return
	if _arrow_fill == null:
		return
	var goal_angle: float = current_angle + delta_angle
	var tween: Tween = create_tween()
	tween.tween_property(_arrow_fill, ^"rotation", goal_angle, PREVIEW_ARROW_ROTATE_TIME) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_arrow_tween = UIAnimationUtils.replace_tween(_arrow_tween, tween)
## 立即写入箭头填充多边形的旋转角（跳过动画时使用）。
## @internal
func _set_arrow_rotation(angle: float) -> void:
	if _arrow_fill != null:
		_arrow_fill.rotation = angle
## 判断顶层牌是否位于画面左侧（决定左右盘归属与倾角方向）。
## @pure
func _is_top_card_left() -> bool:
	if _cached_second_card_rect.size == Vector2.ZERO:
		return true
	return _cached_top_card_rect.get_center().x <= _cached_second_card_rect.get_center().x
## 将顶牌矩形上下各扩展浮动振幅，构成避让用浮动包络。
## @pure
func _expand_float_envelope(card_rect: Rect2) -> Rect2:
	var amp: float = DefenceAnimationManager.FLOAT_AMPLITUDE
	return Rect2(card_rect.position - Vector2(0.0, amp), card_rect.size + Vector2(0.0, amp * 2.0))
## 取压制箭头未旋转基准矩形（用于避让占位）。
## @pure
func _get_arrow_unrotated_rect() -> Rect2:
	if _suppression_arrow == null or not _suppression_arrow.visible:
		return Rect2()
	return Rect2(_suppression_arrow.position, _suppression_arrow.size)
## 判断矩形 inner 是否完全落在 outer 内（x/y 双轴）。
## @pure
func _is_rect_inside(inner: Rect2, outer: Rect2) -> bool:
	return inner.position.x >= outer.position.x and inner.end.x <= outer.end.x and inner.position.y >= outer.position.y and inner.end.y <= outer.end.y
## 判断候选矩形是否与任意障碍矩形相交（可附加间距膨胀，间距等于 padding 的贴合不算相交）。
## @pure
func _rect_hits_any(candidate: Rect2, obstacles: Array[Rect2], padding: float) -> bool:
	for rect: Rect2 in obstacles:
		if padding > 0.0 and rect.grow(padding).intersects(candidate):
			return true
		if padding <= 0.0 and rect.intersects(candidate):
			return true
	return false
## 解析卡牌参考尺寸（未初始化时回落默认 145×220）。
## @pure
func _resolve_card_size(item: RenderItem) -> Vector2:
	if item != null and item.size.x > 0.0 and item.size.y > 0.0:
		return item.size
	return PREVIEW_CARD_SIZE_FALLBACK
## 由牌心坐标、原始尺寸与预览缩放计算屏幕空间牌矩形。
## @pure
func _compute_card_rect(center_global: Vector2, card_size: Vector2, scale_val: float) -> Rect2:
	var scaled_size: Vector2 = card_size * scale_val
	return Rect2(center_global - scaled_size * 0.5, scaled_size)
## 计算视口尺寸（无视口时回落 1280×720）。
## @pure
func _get_view_size() -> Vector2:
	var viewport: Viewport = get_viewport()
	if viewport != null:
		return viewport.get_visible_rect().size
	return Vector2(1280.0, 720.0)
## 计算避开顶部 15% 与底部 25% 禁区后的安全矩形（底边 H×0.75-8）。
## @pure
func _safe_vertical_bounds(view_size: Vector2) -> Rect2:
	var top_y: float = view_size.y * PREVIEW_TOP_BAND_RATIO + PREVIEW_EDGE_MARGIN
	var bottom_y: float = view_size.y * (1.0 - PREVIEW_BOTTOM_BAND_RATIO) - PREVIEW_EDGE_MARGIN
	return Rect2(PREVIEW_EDGE_MARGIN, top_y, maxf(1.0, view_size.x - PREVIEW_EDGE_MARGIN * 2.0), maxf(1.0, bottom_y - top_y))
#==signals_in==
## 预览状态变更回调。
## @signal_listener
func _on_preview_state_changed(active: bool) -> void:
	if not active:
		_float_base_y.clear()
	if active:
		_preview_active = true
		_preview_return_pending = false
		_preview_returning = false
	if active and _preview_lingering:
		_cancel_preview_linger_early()
	if not active and _preview_active:
		_preview_active = false
		_preview_return_pending = true
	_update_face_cache(active)
	if not active and _is_balance_show_running():
		_begin_preview_linger()
		return
	refresh_preview_overlay()
## 请求预览启动回调：重置浮动基准并重新排布。
## @signal_listener
func _on_preview_start_requested() -> void:
	_float_start_time = Time.get_ticks_msec() / 1000.0
	card_move()
	_update_face_cache(_preview_manager.preview_mode)
	if _preview_lingering:
		return
	refresh_preview_overlay()
## 判断天平演出是否仍在进行（天平动画或战意定时未到）。
## @pure
func _is_balance_show_running() -> bool:
	if _balance_rig != null and _balance_rig.is_animating():
		return true
	if _morale_tween != null and _morale_tween.is_valid() and _morale_tween.is_running():
		return true
	if _morale_comet != null and bool(_morale_comet.call(&"is_flying")):
		return true
	return false
## 预览关闭且天平演出仍在进行：保留天平与战意彗星继续演完，其余预览叠加元素先清隐。
## @internal
func _begin_preview_linger() -> void:
	if _preview_lingering:
		return
	_preview_lingering = true
	_set_overlay_visible(true)
	_arrow_tween = UIAnimationUtils.clear_tween(_arrow_tween)
	_impact_tween = UIAnimationUtils.clear_tween(_impact_tween)
	_damage_pulse_tween = UIAnimationUtils.clear_tween(_damage_pulse_tween)
	if _zone_badges != null:
		_zone_badges.clear()
	if _damage_rig != null:
		_damage_rig.clear()
	if _duel_impact != null:
		_duel_impact.clear()
		_duel_impact.visible = false
	if _suppression_arrow != null:
		_arrow_target_angle = _arrow_fill.rotation if _arrow_fill != null else 0.0
		_suppression_arrow.visible = false
	var settle_pending: bool = _morale_tween != null and _morale_tween.is_valid() and _morale_tween.is_running()
	if not settle_pending:
		_schedule_lingering_cleanup()
## 留置期间有新预览到来：提前释放待发战意粒子并清掉旧天平演出，交新预览重建。
## @internal
func _cancel_preview_linger_early() -> void:
	_preview_lingering = false
	_lingering_tween = UIAnimationUtils.clear_tween(_lingering_tween)
	_balance_tween = UIAnimationUtils.clear_tween(_balance_tween)
	_morale_tween = UIAnimationUtils.clear_tween(_morale_tween)
	_morale_settled = false
	_flush_pending_morale_early()
	if _balance_rig != null:
		_balance_rig.clear()
## 安排留置演出结束后的叠加层清隐（等战意彗星飞完）。
## @internal
func _schedule_lingering_cleanup() -> void:
	_lingering_tween = UIAnimationUtils.clear_tween(_lingering_tween)
	var tween: Tween = create_tween()
	tween.tween_interval(LINGER_COMET_DURATION)
	tween.tween_callback(_finish_preview_linger)
	_lingering_tween = UIAnimationUtils.replace_tween(_lingering_tween, tween)
## 留置收尾：清隐叠加层并复位留置标记。
## @internal
func _finish_preview_linger() -> void:
	_lingering_tween = null
	_preview_lingering = false
	_clear_and_hide_overlay(true)
## 玩家区域连接回调。
## @signal_listener
func _on_players_area_connected(new_players: RenderArea, old_players: RenderArea) -> void:
	if not new_players is RenderAreaPlayers:
		return
	if old_players and old_players is RenderAreaPlayers:
		old_players.local_player_received.disconnect(_local_player_received_callback)
		old_players.select_limit_changed.disconnect(_select_limit_changed_callback)
		if old_players.render_requested.is_connected(_on_players_area_render_event):
			old_players.render_requested.disconnect(_on_players_area_render_event)
	var pa: RenderAreaPlayers = new_players as RenderAreaPlayers
	pa.local_player_received.connect(_local_player_received_callback)
	pa.select_limit_changed.connect(_select_limit_changed_callback)
	pa.render_requested.connect(_on_players_area_render_event)
	_players_area = pa
	if pa.local_player:
		set_player(pa.local_player)
## 本地玩家接收回调。
## @signal_listener
func _on_local_player_received(player: RenderItem) -> void:
	set_player(player)
## 玩家区域选择限制变更回调。
## @signal_listener
func _on_player_area_limit_changed(_new_limit: int) -> void:
	_preview_manager.check_condition(render_context)
