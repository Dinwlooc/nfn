##卡牌
extends Control
class_name RenderItem

#==enums==
## 卡牌拖拽状态机
enum DraggingState {
	READY,          # 0 - 准备就绪
	CHECKING,       # 1 - 长按检测中
	DRAGGING,       # 2 - 长按中
	FAILED          # 3 - 长按检测失败
}

#==consts==
## 拖拽起判最短按住时间（秒）
const DRAG_HOLD_TIME: float = 0.1
## 纯静止长按触发拖拽的时长阈值（秒）
const DRAG_LONG_PRESS_TIME: float = 0.25
## 超过短按窗口后触发拖拽的鼠标最小位移（像素）
const DRAG_MIN_DISTANCE: float = 10.0

#==vars==
## 当前所在渲染区域名
var area_name:StringName = &""
## 所属玩家 id（-1 表示未归属）
var player_id:int = -1
## 渲染上下文引用
var render_context:RenderContext
## 池内序号（-1 表示未入池）
var pool_id:int
## 是否被选中
var selected:bool = false
## 是否处于拖拽态
var dragged:bool = false
## 拖拽状态机当前状态
var dragging:DraggingState = DraggingState.READY
## 拖拽检测令牌（每次点击/取消递增，使过期异步计时器失效）
var _drag_check_token: int = 0
## 按下瞬间的鼠标全局坐标（用于位移阈值判定）
var _drag_press_mouse_pos: Vector2 = Vector2.ZERO
## 按下瞬间的毫秒时间戳
var _drag_press_start_ms: int = 0
## 鼠标是否悬停
var hovering:bool = false
## 当前数据包
var data:ItemPack
## 当前 Buff 展示数据（由 BuffUpdate 渲染请求维护，按 buff 键合并）
var buffs: Array[BuffPack] = []
## 视觉中心坐标。
## Get 返回当前 position + size*scale/2，Set 调整 position 使中心落在给定值。
var center_position: Vector2:
	get():
		return position - get_centered_offset()
	set(value):
		position = value + get_centered_offset()

#==signals==
## 请求外部执行渲染
## @requester
signal render_requested(render_event:RenderEvent)
## 请求外部执行重置
## @requester
signal reset_requested(item:RenderItem)
## 请求外部提供数据
## @requester
signal data_requested(item:RenderItem,render_event:RenderEvent)
## Buff 展示数据变化广播，携带自身引用
## @emitter
signal buff_data_changed(item: RenderItem)
## 请求外部执行选择
## @requester
signal request_select(item:RenderItem)
## 请求外部执行拖拽
## @requester
signal request_drag(item:RenderItem)
## 请求外部取消拖拽
## @requester
signal request_cancel_dragged(item:RenderItem)
## 请求外部执行释放（拖拽收尾由外部演出接管）
## @requester
signal request_release(item:RenderItem)
## 请求外部处理牌面
## @requester
signal request_face(item:RenderItem)
## 选择状态变化广播
## @emitter
signal selected_changed(selected: bool)
## 鼠标进入广播，携带自身引用
## @emitter
signal mouse_entered_item(item: RenderItem)
## 鼠标离开广播，携带自身引用
## @emitter
signal mouse_exited_item(item: RenderItem)

## 构造：设定节点名并绑定初始数据包
func _init(new_data:ItemPack = ItemPack.NULL_PACK) -> void:
	name = &"RenderItem"
	data = new_data

## 入树后请求牌面与数据，并接入鼠标进出信号
func _ready() -> void:
	request_face.emit(self)
	data_requested.emit(self)
	mouse_entered.connect(_emit_mouse_entered_item)
	mouse_exited.connect(_emit_mouse_exited_item)
## 帧更新：在拖拽待定态下监听松手、移动阈值与长按兜底，避免短按误进拖拽。
## @override
func _process(_delta: float) -> void:
	if dragging != DraggingState.CHECKING:
		return
	if not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		_drag_check_token += 1
		dragging = DraggingState.READY
		return
	var elapsed_ms: int = Time.get_ticks_msec() - _drag_press_start_ms
	if elapsed_ms < roundi(DRAG_HOLD_TIME * 1000.0):
		return
	var moved_distance: float = _drag_press_mouse_pos.distance_to(get_global_mouse_position())
	if moved_distance >= DRAG_MIN_DISTANCE or elapsed_ms >= roundi(DRAG_LONG_PRESS_TIME * 1000.0):
		_promote_to_dragging()
## 更新数据并请求刷新
## @side_effect
func data_update(new_card_data:ItemPack,render_event:RenderEvent = RenderEvent.NULL_EVENT)-> void:
	data = new_card_data
	if not is_inside_tree():
		request_ready()
		return
	data_requested.emit(self,render_event)
	render_update(render_event)
## 请求外部执行渲染
## @requester
func render_update(render_event:RenderEvent = RenderEvent.NULL_EVENT)->void:
	if render_context != null and render_context.silent_apply:
		return
	render_requested.emit(render_event)
## 合并数据包并刷新
## @side_effect
func apply_pack(pack: ItemPack) -> void:
	if not data:
		data_update(pack)
		return
	data.merge(pack)
	data_requested.emit(self)
	render_update(RenderEvent.new(RenderEvent.DefaultType.CARD_UPDATE))
## 重置卡牌状态
## @side_effect
func reset() -> void:
	selected = false
	dragged = false
	dragging = DraggingState.READY
	_drag_check_token += 1
	_drag_press_mouse_pos = Vector2.ZERO
	_drag_press_start_ms = 0
	hovering = false
	data = null
	buffs.clear()
	area_name = &""
	render_context = null
	pool_id = -1
	player_id = -1
	position = Vector2.ZERO
	rotation = 0
	scale = Vector2.ONE
	mouse_entered.disconnect(_emit_mouse_entered_item)
	mouse_exited.disconnect(_emit_mouse_exited_item)
	reset_requested.emit(self)

## 按 BuffUpdate 事件更新 Buff 展示数据并刷新宿主表现
## @side_effect
func apply_buff_update(event_type: RenderRequest.BuffUpdate.EventType, packs: Array[BuffPack]) -> void:
	match event_type:
		RenderRequest.BuffUpdate.EventType.ADD:
			for pack: BuffPack in packs:
				_upsert_buff_pack(pack)
		RenderRequest.BuffUpdate.EventType.UPDATE:
			buffs.clear()
			buffs.append_array(packs)
		RenderRequest.BuffUpdate.EventType.REMOVE:
			for pack: BuffPack in packs:
				_remove_buff_pack(pack.buff)
		RenderRequest.BuffUpdate.EventType.CLEAR:
			buffs.clear()
	buff_data_changed.emit(self)

## 按 Buff 键取展示数据（不存在返回 null）
## @nullable_pure
func get_buff_pack(buff_key: StringName) -> BuffPack:
	for pack: BuffPack in buffs:
		if pack and pack.buff == buff_key:
			return pack
	return null

## 是否有指定 Buff 键
## @pure
func has_buff(buff_key: StringName) -> bool:
	return get_buff_pack(buff_key) != null

## 按 buff 键写入或替换一条 Buff 展示数据
## @internal
func _upsert_buff_pack(pack: BuffPack) -> void:
	if not pack:
		return
	for i: int in range(buffs.size()):
		if buffs[i] and buffs[i].buff == pack.buff:
			buffs[i] = pack
			return
	buffs.append(pack)

## 按 buff 键移除一条 Buff 展示数据
## @internal
func _remove_buff_pack(buff_key: StringName) -> void:
	for i: int in range(buffs.size() - 1, -1, -1):
		if buffs[i] and buffs[i].buff == buff_key:
			buffs.remove_at(i)

## 取缩放后的实际显示尺寸
func get_item_size()->Vector2:
	return Vector2(size.x * scale.x,size.y * scale.y)

## 取居中偏移量（可用于按视觉中心定位）
func get_centered_offset(scale_overriding:Vector2 = scale)->Vector2:
	return - Vector2(size.x * scale_overriding.x,size.y * scale_overriding.y)/2

## 设置显示尺寸
func set_item_size(new_size:Vector2):
	size = new_size
## 设置悬停状态并请求刷新
func set_hovering(new_hovering: bool) -> void:
	if hovering == new_hovering:
		return
	hovering = new_hovering
	render_update()
## 设置选择状态并广播
func set_selected(new_selected: bool) -> void:
	if selected == new_selected:
		return
	selected = new_selected
	selected_changed.emit(selected)
	render_update()
## 请求外部执行选择
## @requester
func request_selecting():
	request_select.emit(self)
## 请求拖拽（含短按防误触计时、位移阈值与令牌防竞态）
## @side_effect
func request_dragging() -> void:
	match dragging:
		DraggingState.READY, DraggingState.FAILED:
			_drag_check_token += 1
			var token: int = _drag_check_token
			dragging = DraggingState.CHECKING
			_drag_press_start_ms = Time.get_ticks_msec()
			_drag_press_mouse_pos = get_global_mouse_position()
			await get_tree().create_timer(DRAG_HOLD_TIME).timeout
			if not is_inside_tree() or token != _drag_check_token or dragging != DraggingState.CHECKING:
				return
			if not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
				_drag_check_token += 1
				dragging = DraggingState.READY
				return
			var moved_distance: float = _drag_press_mouse_pos.distance_to(get_global_mouse_position())
			if moved_distance >= DRAG_MIN_DISTANCE:
				_promote_to_dragging()
		DraggingState.CHECKING:
			_drag_check_token += 1
			dragging = DraggingState.READY
		DraggingState.DRAGGING:
			_drag_check_token += 1
			dragging = DraggingState.READY
## 满足起拖条件：提交拖拽请求与拖拽态。
## @internal
func _promote_to_dragging() -> void:
	if dragging != DraggingState.CHECKING:
		return
	_drag_check_token += 1
	dragging = DraggingState.DRAGGING
	request_drag.emit(self)
	if not selected:
		request_selecting()
## 请求取消拖拽
## @side_effect
func request_cancel_dragging() -> void:
	_drag_check_token += 1
	dragging = DraggingState.READY
	request_cancel_dragged.emit(self)

## 请求外部执行释放（拖拽收尾由外部演出接管）
## @requester
func request_releasing():
	request_release.emit(self)

## 判断鼠标位置是否落在本卡牌矩形内
func is_hovering(mouse_pos):
	return Rect2(position,size).has_point(mouse_pos)

## 取当前数据包的物品 id（无数据时返回 -1）
func get_id()->int:
	if data:
		return data.get_id()
	return -1
## 内置鼠标进入信号转发为携带自身引用的广播
## @emitter
func _emit_mouse_entered_item() -> void:
	mouse_entered_item.emit(self)
## 内置鼠标离开信号转发为携带自身引用的广播
## @emitter
func _emit_mouse_exited_item() -> void:
	mouse_exited_item.emit(self)
