## 战意交叉色块条叠加绘制层：按获取顺序自底向上等分纵向槽展示攻/防/无类型纯平色块。
## 对齐老版动效：单格独立 5 段线性闪烁（0.75s）、满条立即全条白到紫 2.0s 线性渐变后波浪呼吸、升级清空熄灭与扩容淡出。
extends Control

#==consts==
## 共享常量与战意色板
const C = preload("StatusConstants.gd")
## 空槽填充色（低透明暗底）
const COLOR_SLOT_EMPTY_BG: Color = Color(0.05, 0.04, 0.08, 0.22)
## 空槽细框色
const COLOR_SLOT_EMPTY_BORDER: Color = Color(0.78, 0.72, 0.90, 0.34)
## 常态顶线色
const COLOR_THRESHOLD_IDLE: Color = Color(0.72, 0.62, 0.88, 0.58)
## 达标外框紫辉色
const COLOR_READY_FRAME: Color = Color(0.82, 0.48, 1.0, 1.0)
## 每 5 格侧刻度色
const COLOR_TICK_MAJOR: Color = Color(0.92, 0.88, 0.98, 0.78)
## 刻度步长
const TICK_STEP: int = 5
## 顶部/底部边距（像素）
const VERTICAL_PAD: float = 6.0
## 左右内缩（像素）
const SIDE_PAD: float = 5.0
## 64 步正弦表长度
const BREATH_TABLE_SIZE: int = 64
## 正弦表索引掩码
const BREATH_MASK: int = BREATH_TABLE_SIZE - 1
## 动画轨道模式：5 段线性闪烁 / 单段线性渐变
const TRACK_MODE_BLINK: int = 0
const TRACK_MODE_FADE: int = 1
## 5 段线性闪烁段数（times * 2 + 1 = 5）
const BLINK_SEGMENTS: int = C.MORALE_BLINK_TIMES * 2 + 1
## 单格获取闪烁总时长（秒）
const BLINK_TOTAL_DURATION: float = float(BLINK_SEGMENTS) * C.MORALE_BLINK_DURATION

#==classes==
## 单格独立动画轨道（避免多批连续获取互相打断）
class SlotAnimTrack:
	## 轨道模式（TRACK_MODE_BLINK / TRACK_MODE_FADE）
	var mode: int = 0
	## 起始颜色
	var from_color: Color = Color.TRANSPARENT
	## 目标颜色
	var to_color: Color = Color.TRANSPARENT
	## 已播放时长（秒）
	var elapsed: float = 0.0
	## 总时长（秒）
	var duration: float = 0.75

#==vars==
## 当前阈值（总格数，4 级及以上沿用 18）
var _required: int = 7
## 获取顺序序列（元素取值见 C.MORALE_KIND_*）
var _sequence: PackedInt32Array = PackedInt32Array()
## 是否使用显式计数/序列模式
var _use_explicit_counts: bool = false
## 攻击战意计数
var _attack: int = 0
## 无类型战意计数
var _neutral: int = 0
## 防御战意计数
var _defense: int = 0
## 兼容模式逐格颜色快照（由 block_indicator 同步）
var _fallback_colors: PackedColorArray = PackedColorArray()
## 是否已建立初始基线（首次同步或重连静默落稳）
var _baseline_ready: bool = false
## 是否处于满条状态（filled >= required）
var _ready_to_upgrade: bool = false
## 满条白到紫 2.0s 线性渐变是否进行中
var _full_flash_active: bool = false
## 满条白到紫渐变已进行时长（秒）
var _full_flash_elapsed: float = 0.0
## 每格独立动画轨道（null 表示无活跃轨道）
var _slot_tracks: Array[SlotAnimTrack] = []
## 64 步正弦表
var _sine_table: PackedFloat64Array = PackedFloat64Array()
## 波浪呼吸全局相位索引（0..63）
var _breath_phase_index: int = 0
## 上一次推进波浪呼吸的帧号（防同帧重复推进）
var _last_breath_frame: int = -1

#==lifecycle==
## 就绪：生成 64 步正弦表，默认关闭逐帧更新
## @hook
func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_generate_sine_table()
	set_process(false)
	resized.connect(queue_redraw)

## 驱动单格独立轨道、满条白到紫 2.0s 渐变与老版 64 步色块波浪呼吸
## @override
func _process(delta: float) -> void:
	var needs_redraw: bool = false
	if _advance_slot_tracks(delta):
		needs_redraw = true
	if _full_flash_active:
		_full_flash_elapsed += delta
		if _full_flash_elapsed >= C.MORALE_FULL_GRADIENT_DURATION:
			_full_flash_active = false
			_full_flash_elapsed = 0.0
			_breath_phase_index = 0
			_last_breath_frame = -1
		needs_redraw = true
	if _ready_to_upgrade and not _full_flash_active:
		var frame: int = Engine.get_process_frames()
		if frame != _last_breath_frame and frame % C.MORALE_BREATH_FRAME_INTERVAL == 0:
			_last_breath_frame = frame
			_breath_phase_index = (_breath_phase_index + 1) & BREATH_MASK
			needs_redraw = true
	if needs_redraw:
		queue_redraw()
	if not _has_active_motion():
		set_process(false)

#==public_methods==
## 单独设置战意获取顺序序列与阈值（保留兼容入口，内部复用同一状态机）
## @internal
func set_morale_sequence(sequence: PackedInt32Array, required: int, initial: bool = false) -> void:
	var next_required: int = maxi(0, required)
	var old_colors: PackedColorArray = _snapshot_current_colors(_required)
	var old_required: int = _required
	var was_ready: bool = _ready_to_upgrade
	_use_explicit_counts = true
	_sequence = sequence.duplicate()
	_required = next_required
	var filled: int = maxi(_sequence.size(), _attack + _neutral + _defense)
	var is_ready: bool = _required > 0 and filled >= _required
	_apply_transition(old_colors, old_required, was_ready, is_ready, initial)

## 原子设置三色计数、阈值与获取顺序序列（消除双入口竞态）
## @internal
func set_morale_counts(
	attack: int,
	neutral: int,
	defense: int,
	required: int,
	sequence: PackedInt32Array = PackedInt32Array(),
	initial: bool = false
) -> void:
	var next_required: int = maxi(0, required)
	var old_colors: PackedColorArray = _snapshot_current_colors(_required)
	var old_required: int = _required
	var was_ready: bool = _ready_to_upgrade
	_use_explicit_counts = true
	_attack = maxi(0, attack)
	_neutral = maxi(0, neutral)
	_defense = maxi(0, defense)
	_required = next_required
	var next_total: int = _attack + _neutral + _defense
	if not sequence.is_empty() or next_total == 0:
		_sequence = sequence.duplicate()
	var filled: int = maxi(_sequence.size(), next_total)
	var is_ready: bool = _required > 0 and filled >= _required
	_apply_transition(old_colors, old_required, was_ready, is_ready, initial)

## 取指定战意槽中心全局坐标（槽序号自底向上，越界或控件过小返回 Vector2.INF）
## @pure
func get_slot_center_global(slot_index: int) -> Vector2:
	if slot_index < 0 or slot_index >= _required:
		return Vector2.INF
	var width: float = size.x
	var height: float = size.y
	if width <= 8.0 or height <= 16.0:
		return Vector2.INF
	var top_y: float = VERTICAL_PAD
	var bottom_y: float = height - VERTICAL_PAD
	var span_h: float = maxf(2.0, bottom_y - top_y)
	var gap: float = 1.5 if _required > 15 else 2.0
	var raw_slot_h: float = (span_h - gap * float(maxi(0, _required - 1))) / float(_required)
	var slot_h: float = maxf(2.0, raw_slot_h)
	var y: float = bottom_y - float(slot_index + 1) * slot_h - float(slot_index) * gap
	var block_x: float = SIDE_PAD
	var block_w: float = maxf(4.0, width - SIDE_PAD * 2.0)
	var local_center: Vector2 = Vector2(block_x + block_w * 0.5, y + slot_h * 0.5)
	return get_global_transform() * local_center

## 兼容旧链路：按 block_indicator 的块颜色快照重绘
## @internal
func set_fallback_colors(colors: PackedColorArray, required: int) -> void:
	_fallback_colors = colors
	if _use_explicit_counts:
		queue_redraw()
		return
	var next_required: int = maxi(0, required)
	var old_colors: PackedColorArray = _snapshot_current_colors(_required)
	var old_required: int = _required
	var was_ready: bool = _ready_to_upgrade
	_required = next_required
	var filled_count: int = 0
	for c: Color in colors:
		if c.a > 0.001:
			filled_count += 1
	var is_ready: bool = _required > 0 and filled_count >= _required
	_apply_transition(old_colors, old_required, was_ready, is_ready, not _baseline_ready)

## 清除全部状态并停止全部动效（重连或清空重置时静默归零）
## @internal
func clear_state() -> void:
	_use_explicit_counts = false
	_attack = 0
	_neutral = 0
	_defense = 0
	_sequence = PackedInt32Array()
	_fallback_colors = PackedColorArray()
	_slot_tracks.clear()
	_ready_to_upgrade = false
	_full_flash_active = false
	_full_flash_elapsed = 0.0
	_breath_phase_index = 0
	_last_breath_frame = -1
	_baseline_ready = false
	set_process(false)
	queue_redraw()

#==hooks==
## 恒定先画最底层空槽底框，再叠纯平前景色块（无 alpha 阈值跳变，无额外顶边高光与内框叠画）
## @hook
func _draw() -> void:
	var width: float = size.x
	var height: float = size.y
	if width <= 8.0 or height <= 16.0 or _required <= 0:
		return
	var top_y: float = VERTICAL_PAD
	var bottom_y: float = height - VERTICAL_PAD
	var span_h: float = maxf(2.0, bottom_y - top_y)
	var gap: float = 1.5 if _required > 15 else 2.0
	var raw_slot_h: float = (span_h - gap * float(maxi(0, _required - 1))) / float(_required)
	var slot_h: float = maxf(2.0, raw_slot_h)
	var actual_span: float = slot_h * float(_required) + gap * float(maxi(0, _required - 1))
	var actual_top: float = bottom_y - actual_span
	var block_x: float = SIDE_PAD
	var block_w: float = maxf(4.0, width - SIDE_PAD * 2.0)
	_draw_frame_and_threshold(width, height, actual_top, bottom_y)
	for i in range(_required):
		var y: float = bottom_y - float(i + 1) * slot_h - float(i) * gap
		var rect: Rect2 = Rect2(block_x, y, block_w, slot_h)
		draw_rect(rect, COLOR_SLOT_EMPTY_BG, true)
		draw_rect(rect, COLOR_SLOT_EMPTY_BORDER, false, 1.0, false)
		var fg_color: Color = _compute_foreground_color(i)
		if fg_color.a > 0.001:
			draw_rect(rect, fg_color, true)
		var slot_number: int = i + 1
		if slot_number % TICK_STEP == 0 and slot_number < _required:
			var tick_y: float = y - gap * 0.5
			draw_line(Vector2(1.0, tick_y), Vector2(SIDE_PAD - 1.0, tick_y), COLOR_TICK_MAJOR, 1.0, false)
			draw_line(Vector2(width - SIDE_PAD + 1.0, tick_y), Vector2(width - 1.0, tick_y), COLOR_TICK_MAJOR, 1.0, false)

#==private_methods==
## 统一处理战意状态跃迁：同步初始也照常播动画，满条方案 2 立即白到紫 2.0s 渐变，清空熄灭，扩容白淡出，单格独立闪烁
func _apply_transition(
	old_colors: PackedColorArray,
	old_required: int,
	was_ready: bool,
	is_ready: bool,
	_initial: bool
) -> void:
	_ensure_track_capacity(maxi(old_required, _required))
	_baseline_ready = true
	if is_ready and not was_ready:
		_slot_tracks.fill(null)
		_ready_to_upgrade = true
		_full_flash_active = true
		_full_flash_elapsed = 0.0
		_breath_phase_index = 0
		_last_breath_frame = -1
		set_process(true)
		queue_redraw()
		return
	if is_ready and was_ready:
		_ready_to_upgrade = true
		set_process(true)
		queue_redraw()
		return
	if was_ready and not is_ready:
		_ready_to_upgrade = false
		_full_flash_active = false
		_full_flash_elapsed = 0.0
		_breath_phase_index = 0
		_last_breath_frame = -1
	_schedule_slot_transitions(old_colors, old_required)
	set_process(_has_active_motion())
	queue_redraw()

## 为变化的单格与扩容空槽创建独立轨道，不打断其它仍在播动画的格子
func _schedule_slot_transitions(old_colors: PackedColorArray, old_required: int) -> void:
	var min_len: int = mini(old_required, _required)
	for i in range(min_len):
		var old_color: Color = old_colors[i] if i < old_colors.size() else Color.TRANSPARENT
		var new_color: Color = _resolve_slot_color(i)
		if old_color == new_color:
			continue
		if new_color.a > 0.001 and old_color.a <= 0.001:
			var from_transparent: Color = Color(new_color.r, new_color.g, new_color.b, 0.0)
			_set_blink_track(i, from_transparent, new_color)
			continue
		if new_color.a <= 0.001 and old_color.a > 0.001:
			var to_transparent: Color = Color(old_color.r, old_color.g, old_color.b, 0.0)
			_set_blink_track(i, old_color, to_transparent)
			continue
		_set_blink_track(i, old_color, new_color)
	if _required > old_required:
		for i in range(old_required, _required):
			var new_color: Color = _resolve_slot_color(i)
			if new_color.a > 0.001:
				var from_transparent: Color = Color(new_color.r, new_color.g, new_color.b, 0.0)
				_set_blink_track(i, from_transparent, new_color)
				continue
			_set_fade_track(i, Color.WHITE, Color(1.0, 1.0, 1.0, 0.0), C.MORALE_NEW_BLOCK_FADE_DURATION)

## 写入单格 5 段线性闪烁轨道（0.15s × 5 = 0.75s）
func _set_blink_track(index: int, from_color: Color, to_color: Color) -> void:
	if index < 0 or index >= _slot_tracks.size():
		return
	var track: SlotAnimTrack = SlotAnimTrack.new()
	track.mode = TRACK_MODE_BLINK
	track.from_color = from_color
	track.to_color = to_color
	track.elapsed = 0.0
	track.duration = BLINK_TOTAL_DURATION
	_slot_tracks[index] = track

## 写入单格线性渐变轨道（用于扩容新空槽白→透明 1.0s）
func _set_fade_track(index: int, from_color: Color, to_color: Color, duration: float) -> void:
	if index < 0 or index >= _slot_tracks.size():
		return
	var track: SlotAnimTrack = SlotAnimTrack.new()
	track.mode = TRACK_MODE_FADE
	track.from_color = from_color
	track.to_color = to_color
	track.elapsed = 0.0
	track.duration = maxf(0.01, duration)
	_slot_tracks[index] = track

## 推进全部活跃单格轨道，清理已结束轨道
func _advance_slot_tracks(delta: float) -> bool:
	var any_active: bool = false
	for i in range(_slot_tracks.size()):
		var track: SlotAnimTrack = _slot_tracks[i]
		if track == null:
			continue
		track.elapsed += delta
		any_active = true
		if track.elapsed >= track.duration:
			_slot_tracks[i] = null
	return any_active

## 计算第 index 格此刻的前景色（优先满条渐变/波浪呼吸，其次单格轨道，最后静态色）
func _compute_foreground_color(index: int) -> Color:
	if _ready_to_upgrade:
		var base_slot: Color = _resolve_slot_color(index)
		if base_slot.a <= 0.001:
			return Color.TRANSPARENT
		var full_target: Color = C.COLOR_MORALE_FULL
		if _full_flash_active:
			var t: float = clampf(_full_flash_elapsed / C.MORALE_FULL_GRADIENT_DURATION, 0.0, 1.0)
			return Color(1.0, 1.0, 1.0, 1.0).lerp(full_target, t)
		var phase: int = (_breath_phase_index + index * C.MORALE_BREATH_PHASE_OFFSET) & BREATH_MASK
		var brightness: float = 1.0 + C.MORALE_BREATH_AMPLITUDE * _sine_table[phase]
		return Color(
			clampf(full_target.r * brightness, 0.0, 1.0),
			clampf(full_target.g * brightness, 0.0, 1.0),
			clampf(full_target.b * brightness, 0.0, 1.0),
			full_target.a
		)
	if index >= 0 and index < _slot_tracks.size():
		var track: SlotAnimTrack = _slot_tracks[index]
		if track != null:
			return _evaluate_track(track)
	return _resolve_slot_color(index)

## 采样单格动画轨道当前色（5 段线性插值或单段线性淡出）
func _evaluate_track(track: SlotAnimTrack) -> Color:
	if track.mode == TRACK_MODE_FADE:
		var t: float = clampf(track.elapsed / maxf(track.duration, 0.001), 0.0, 1.0)
		return track.from_color.lerp(track.to_color, t)
	var seg_pos: float = track.elapsed / C.MORALE_BLINK_DURATION
	var seg_idx: int = mini(int(seg_pos), BLINK_SEGMENTS - 1)
	var seg_t: float = clampf(seg_pos - float(seg_idx), 0.0, 1.0)
	var forward: bool = seg_idx % 2 == 0
	var start_c: Color = track.from_color if forward else track.to_color
	var end_c: Color = track.to_color if forward else track.from_color
	return start_c.lerp(end_c, seg_t)

## 采集状态跃迁前的各格目标色快照（满条态快照为满层紫，确保清空闪烁从满层紫起步）
func _snapshot_current_colors(count: int) -> PackedColorArray:
	var snap: PackedColorArray = PackedColorArray()
	snap.resize(maxi(0, count))
	for i in range(snap.size()):
		var c: Color = _resolve_slot_color(i)
		if _ready_to_upgrade and c.a > 0.001:
			c = C.COLOR_MORALE_FULL
		snap[i] = c
	return snap

## 扩容单格轨道容器，保留仍在播放的旧轨道
func _ensure_track_capacity(target_size: int) -> void:
	while _slot_tracks.size() < target_size:
		_slot_tracks.append(null)
	while _slot_tracks.size() > target_size:
		_slot_tracks.pop_back()

## 判断是否仍有活跃动效（轨道、满条渐变或满条波浪呼吸）
func _has_active_motion() -> bool:
	if _ready_to_upgrade or _full_flash_active:
		return true
	for track: SlotAnimTrack in _slot_tracks:
		if track != null:
			return true
	return false

## 绘制顶部阈值线与达标时的外框紫辉
func _draw_frame_and_threshold(width: float, height: float, top_y: float, bottom_y: float) -> void:
	var cap_color: Color = COLOR_THRESHOLD_IDLE
	if _ready_to_upgrade:
		var pulse: float = 0.65 + 0.35 * _sine_table[_breath_phase_index] if not _sine_table.is_empty() else 1.0
		cap_color = Color(COLOR_READY_FRAME.r, COLOR_READY_FRAME.g, COLOR_READY_FRAME.b, 0.72 + 0.28 * pulse)
		var outer_glow: Color = Color(COLOR_READY_FRAME.r, COLOR_READY_FRAME.g, COLOR_READY_FRAME.b, 0.24 + 0.26 * pulse)
		draw_rect(Rect2(1.0, 1.0, width - 2.0, height - 2.0), outer_glow, false, 2.0, false)
		var frame_core: Color = Color(COLOR_READY_FRAME.r, COLOR_READY_FRAME.g, COLOR_READY_FRAME.b, 0.70 + 0.30 * pulse)
		draw_rect(Rect2(0.5, 0.5, width - 1.0, height - 1.0), frame_core, false, 1.0, false)
	var line_y: float = maxf(2.0, top_y - 2.0)
	draw_line(Vector2(2.0, line_y), Vector2(width - 2.0, line_y), cap_color, 1.6 if _ready_to_upgrade else 1.0, false)
	draw_line(Vector2(2.0, bottom_y + 2.0), Vector2(width - 2.0, bottom_y + 2.0), Color(0.70, 0.62, 0.84, 0.42), 1.0, false)

## 解析第 index 格（自底向上）的静态基础色，优先使用获取顺序序列
func _resolve_slot_color(index: int) -> Color:
	if not _sequence.is_empty():
		if index < _sequence.size():
			return _color_for_kind(_sequence[index])
		return Color.TRANSPARENT
	if _use_explicit_counts:
		if index < _attack:
			return C.COLOR_MORALE_ATTACK
		if index < _attack + _defense:
			return C.COLOR_MORALE_DEFENSE
		if index < _attack + _defense + _neutral:
			return C.COLOR_MORALE_NEUTRAL
		return Color.TRANSPARENT
	if index < _fallback_colors.size():
		return _fallback_colors[index]
	return Color.TRANSPARENT

## 将战意类型编码映射为老版标准色值
func _color_for_kind(kind: int) -> Color:
	match kind:
		C.MORALE_KIND_ATTACK:
			return C.COLOR_MORALE_ATTACK
		C.MORALE_KIND_DEFENSE:
			return C.COLOR_MORALE_DEFENSE
		C.MORALE_KIND_NEUTRAL:
			return C.COLOR_MORALE_NEUTRAL
		_:
			return C.COLOR_MORALE_NEUTRAL

## 生成 64 步呼吸正弦表（对齐 BreathAnimation.gd）
func _generate_sine_table() -> void:
	_sine_table.resize(BREATH_TABLE_SIZE)
	for i in range(BREATH_TABLE_SIZE):
		var angle: float = 2.0 * PI * float(i) / float(BREATH_TABLE_SIZE)
		_sine_table[i] = sin(angle)
