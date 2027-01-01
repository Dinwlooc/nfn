## 动态箭头管理器：维护手牌箭头、玩家箭头与主连接线，通过信号驱动更新，主循环使用状态机（等待→排列→绘制）轮询。
extends Control
# 导入内部依赖
## 箭头节点脚本
const ArrowNode = preload("ArrowNode.gd")
## 箭头线脚本
const ArrowLine = preload("ArrowLine.gd")
## 箭头线构建器脚本
const ArrowLineBuilder = preload("ArrowLineBuilder.gd")
## 箭头评估器脚本
const ArrowEvaluator = preload("ArrowEvaluator.gd")
# ==================== 常量 ====================
## 手牌区名称
const HAND_AREA_NAME: StringName = RenderArea.DefaultArea.HAND
## 玩家区名称
const PLAYERS_AREA_NAME: StringName = RenderArea.DefaultArea.PLAYERS
## 守区名称
const DEFENCE_AREA_NAME: StringName = RenderArea.DefaultArea.DEFENCE
## 守区预览状态键
const PREVIEW_MODE_KEY: StringName = &"nfn:preview_mode"
## 曲线细分精度
const CURVE_TESSELLATE_PRECISION: int = 5
## 箭头激活延迟（毫秒）
const ACTIVATION_DELAY_MS: int = 250
## 主循环状态机
enum State { IDLE, WAITING, ARRANGING, DRAWING }
# ==================== 状态 ====================
## 手牌箭头
var _hand_arrow: ArrowNode
## 玩家箭头
var _player_arrow: ArrowNode
## 主线连接线
var _line: ArrowLine
## 激活延迟时间戳（毫秒），仅在 WAITING 状态有意义
var _activation_timestamp: int = 0
## 曲线插值数组是否有效（无需重新计算）
var _line_curve_valid: bool = false
## 当前是否允许建立主线
var _line_allowed: bool = false
## 是否正在拖拽卡牌
var _is_dragging: bool = false
## 当前是否处于“连线区域”（影响线的绘制与生成）
var _in_area: bool = false
## 是否需要重绘
var _needs_redraw: bool = false
## 已连接预览状态信号的守区列表
var _watched_defence_areas: Array[RenderArea] = []
## 渲染上下文
var render_context: RenderContext
## 渲染控件引用
@export var render_control: RenderControl
## 当前状态
var _state: State = State.IDLE
## 子组件实例
var _line_builder: ArrowLineBuilder
## 箭头评估器实例
var _evaluator: ArrowEvaluator
# ==================== 生命周期 ====================
## 初始化，创建子控件并连接区域信号与守区预览信号
func _ready() -> void:
	if not render_control:
		return
	render_context = render_control.render_context
	if not render_context:
		return
	_line_builder = ArrowLineBuilder.new()
	_evaluator = ArrowEvaluator.new()
	_hand_arrow = ArrowNode.new()
	_player_arrow = ArrowNode.new()
	_line = ArrowLine.new()
	add_child(_hand_arrow)
	add_child(_player_arrow)
	_hand_arrow.hide_arrow()
	_player_arrow.hide_arrow()
	_evaluator.init(_hand_arrow, _player_arrow, render_context)
	render_context.connect_renderarea(HAND_AREA_NAME, _on_area_connected)
	render_context.connect_renderarea(PLAYERS_AREA_NAME, _on_area_connected)
	_watch_defence_areas()
## 主循环处理状态机
func _process(_delta: float) -> void:
	match _state:
		State.IDLE:
			set_process(false)
			return
		State.WAITING:
			_waiting_process()
		State.ARRANGING:
			_arranging_process()
		State.DRAWING:
			_drawing_process()
	if _needs_redraw:
		_needs_redraw = false
		queue_redraw()
## 退出场景时断开所有信号连接并清理
func _exit_tree() -> void:
	_cleanup_all()
	_disconnect_defence_watch()
	if not render_context:
		return
	render_context.disconnect_renderarea(HAND_AREA_NAME, _on_area_connected)
	render_context.disconnect_renderarea(PLAYERS_AREA_NAME, _on_area_connected)
# ==================== 区域信号回调 ====================
## 区域连接/替换回调（新架构），自动断开旧区域并连接新区域
func _on_area_connected(new_area: RenderArea, old_area: RenderArea) -> void:
	if old_area:
		if old_area.render_requested.is_connected(_on_area_render_event):
			old_area.render_requested.disconnect(_on_area_render_event)
		if old_area.tween_requested.is_connected(_on_area_render_event):
			old_area.tween_requested.disconnect(_on_area_render_event)
	if not new_area:
		return
	if not (new_area is RenderAreaHand) and not (new_area is RenderAreaPlayers):
		return
	new_area.render_requested.connect(_on_area_render_event)
	new_area.tween_requested.connect(_on_area_render_event)
## 区域事件回调，根据类型更新状态并触发评估
func _on_area_render_event(event: RenderEvent) -> void:
	match event.get_type():
		RenderEvent.DefaultType.INTO_AREA:
			_in_area = true
		RenderEvent.DefaultType.OUTTO_AREA:
			_in_area = false
			_remove_line_only()
		RenderEvent.DefaultType.CARD_START_DRAGGING:
			_is_dragging = true
			_remove_line_only()
			_hide_hand_arrow()
			_to_idle()
			return
		RenderEvent.DefaultType.CARD_CANCEL_DRAGGING:
			_is_dragging = false
		_:
			pass
	_schedule_evaluation()
# ==================== 守区预览观察 ====================
## 监听区域注册并为已存在的守区连接预览状态信号
func _watch_defence_areas() -> void:
	if not render_context or not render_context.area_manager:
		return
	var manager: RenderAreaManager = render_context.area_manager
	if not manager.render_area_registered.is_connected(_on_render_area_registered):
		manager.render_area_registered.connect(_on_render_area_registered)
	var local_id: int = render_context.get_local_player_id()
	if local_id > 0:
		_connect_defence_area(render_context.get_defense_area(local_id))
	for player_id: int in render_context.get_all_player_ids():
		_connect_defence_area(render_context.get_defense_area(player_id))
## 区域注册回调：守区注册时为该守区连接预览状态信号
func _on_render_area_registered(area_name: StringName, area: RenderArea, _player_id: int) -> void:
	if area_name != DEFENCE_AREA_NAME:
		return
	_connect_defence_area(area)
## 为指定守区连接预览状态信号，已连接则跳过
func _connect_defence_area(area: RenderArea) -> void:
	if area == null:
		return
	if _watched_defence_areas.has(area):
		return
	if not area.face_cache_changed.is_connected(_on_defence_face_cache_changed):
		area.face_cache_changed.connect(_on_defence_face_cache_changed)
	_watched_defence_areas.append(area)
## 守区预览状态变化回调：仅响应预览键，开启与关闭均立即刷新箭头与指示线
func _on_defence_face_cache_changed(key: StringName, _value: Variant) -> void:
	if key != PREVIEW_MODE_KEY:
		return
	_refresh_arrows_immediately()
## 断开守区预览观察的全部信号连接
func _disconnect_defence_watch() -> void:
	if render_context and render_context.area_manager:
		var manager: RenderAreaManager = render_context.area_manager
		if manager.render_area_registered.is_connected(_on_render_area_registered):
			manager.render_area_registered.disconnect(_on_render_area_registered)
	for area: RenderArea in _watched_defence_areas:
		if not is_instance_valid(area):
			continue
		if area.face_cache_changed.is_connected(_on_defence_face_cache_changed):
			area.face_cache_changed.disconnect(_on_defence_face_cache_changed)
	_watched_defence_areas.clear()
# ==================== 评估调度 ====================
## 调度评估（非拖拽且树内时执行）
func _schedule_evaluation() -> void:
	if not is_inside_tree() or _is_dragging:
		return
	_evaluate_arrows()
## 执行箭头评估并进入等待
func _evaluate_arrows() -> void:
	if not render_context or _is_dragging:
		return
	var hand_area: RenderArea = render_context.get_render_area(HAND_AREA_NAME)
	var players_area: RenderArea = render_context.get_render_area(PLAYERS_AREA_NAME)
	if not hand_area or not players_area:
		return
	_remove_line_only()
	_activation_timestamp = Time.get_ticks_msec()
	_change_state(State.WAITING)
## 立即刷新箭头与指示线（不被激活延迟阻塞，也不依赖连线区域残值）
func _refresh_arrows_immediately() -> void:
	if not is_inside_tree() or not render_context or _is_dragging:
		return
	_apply_arrow_evaluation()
	_remove_line_only()
	if _in_area and _line_allowed:
		_line_curve_valid = false
		_change_state(State.DRAWING)
		return
	_to_idle()
	queue_redraw()
# ==================== 状态机处理 ====================
## 切换状态并启用处理
func _change_state(new_state: State) -> void:
	_state = new_state
	if _state != State.IDLE:
		set_process(true)
## 回到空闲状态，停止处理
func _to_idle() -> void:
	_state = State.IDLE
	_activation_timestamp = 0
	set_process(false)
## 等待延迟结束
func _waiting_process() -> void:
	if Time.get_ticks_msec() - _activation_timestamp < ACTIVATION_DELAY_MS:
		return
	_change_state(State.ARRANGING)
## 执行箭头评估
func _arranging_process() -> void:
	_apply_arrow_evaluation()
	_change_state(State.DRAWING)
## 应用箭头评估结果，并标记曲线是否失效
func _apply_arrow_evaluation() -> void:
	if not render_context:
		return
	var hand_area: RenderAreaHand = render_context.get_render_area(HAND_AREA_NAME)
	var players_area: RenderAreaPlayers = render_context.get_render_area(PLAYERS_AREA_NAME)
	if not hand_area or not players_area:
		return
	var hand_selected: Array[RenderItem] = hand_area.get_selected_items()
	var player_selected: Array[RenderItem] = players_area.get_selected_items()
	var hand_changed: bool = _evaluator.apply_hand_arrow(hand_selected)
	var player_changed: bool = _evaluator.apply_player_arrow(player_selected, players_area)
	var line_allowed: bool = _evaluator.should_build_main_line(hand_selected, player_selected)
	if hand_changed or player_changed or line_allowed != _line_allowed:
		_line_curve_valid = false
	_line_allowed = line_allowed
## 绘制阶段：等待箭头稳定后构建或启动线动画
func _drawing_process() -> void:
	# 若已离开连线区域，直接退出
	if not _in_area:
		_to_idle()
		return
	# 等待箭头稳定
	if _hand_arrow.state != ArrowNode.State.STABLE or _player_arrow.state != ArrowNode.State.STABLE:
		return
	# 若曲线无效则尝试构建
	if not _line_curve_valid and not _build_line():
		_to_idle()
		return
	# 根据主线状态进行分支处理
	match _line.state:
		ArrowLine.State.HIDDEN:
			# 曲线已构建但未启动，启动动画
			_line.start_animation(self)
			_needs_redraw = true
		ArrowLine.State.ANIMATING:
			_needs_redraw = true
		ArrowLine.State.STABLE:
			# 主线稳定，完成绘制
			_to_idle()
		_:
			# 意外状态，安全退出
			_to_idle()
# ==================== 主线连线管理（委托给构建器） ====================
## 构建主线，返回是否成功；当前不允许建线时仅隐藏主线
func _build_line() -> bool:
	if not _line_allowed:
		_line.kill_animation()
		_line_curve_valid = false
		return false
	var success: bool = _line_builder.build_main_line(
		_hand_arrow,
		_player_arrow,
		_line,
		self,
		global_position
	)
	if success:
		_line_curve_valid = true
		_needs_redraw = true
		return true
	_line_curve_valid = false
	return false
# ==================== 隐藏辅助 ====================
## 仅移除主线
func _remove_line_only() -> void:
	_line.kill_animation()
	_needs_redraw = true
## 隐藏手牌箭头并清空评估器缓存
func _hide_hand_arrow() -> void:
	_hand_arrow.hide_arrow()
	_evaluator.clear_cache()
# ==================== 绘制 ====================
## 绘制主线（使用电光效果）
func _draw() -> void:
	if _in_area and _line.state != ArrowLine.State.HIDDEN and not _line.points.is_empty():
		if _line.outer_width > 0.0 and _line.outer_color.a > 0.0:
			draw_polyline(_line.points, _line.outer_color, _line.outer_width, true)
		if _line.inner_alpha > 0.0:
			var col: Color = _line.inner_color
			col.a = _line.inner_alpha
			draw_polyline(_line.points, col, _line.inner_width, true)
# ==================== 清理 ====================
## 停止所有渲染，重置状态
func _stop_render() -> void:
	_line.kill_animation()
	_line.points.clear()
	_hand_arrow.hide_arrow()
	_player_arrow.hide_arrow()
	_line_curve_valid = false
	_line_allowed = false
	_activation_timestamp = 0
	_needs_redraw = false
	_state = State.IDLE
## 完整清理，包括状态机停止
func _cleanup_all() -> void:
	_stop_render()
