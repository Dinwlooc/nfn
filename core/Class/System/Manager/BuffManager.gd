## Buff 管理器：唯一持有 Buff 运行时实例，排他维护 Item.buff_ids 宿主索引、层数策略与 BuffPack 组装。
extends RefCounted
class_name BuffManager
## Buff 引擎实例 id → 运行时 Buff 实例
var instances: Dictionary[int, Buff] = {}
## 下一个稳定施加序号
var _next_apply_seq: int = 0
## 施加 Buff；免疫时拦截挂载，按 BuffData 叠加策略处理
## @side_effect
func apply_buff(host_item: Item, buff_data: BuffData, stacks: int = 1, source: BuffSource = null) -> Buff:
	if not host_item or not buff_data:
		return null
	if stacks <= 0:
		return null
	if RuleBuff.is_immune(host_item, buff_data):
		return null
	var normalized_stacks: int = _clamp_stacks(buff_data, stacks)
	if buff_data.stack_policy == BuffData.StackPolicy.INDEPENDENT:
		return _build_buff(host_item, buff_data, normalized_stacks, source)
	var existing: Buff = get_buff(host_item, buff_data.buff_name)
	if not existing:
		return _build_buff(host_item, buff_data, normalized_stacks, source)
	match buff_data.stack_policy:
		BuffData.StackPolicy.REFRESH:
			_update_existing_stack(existing, normalized_stacks)
			if source:
				existing.source = source
			return existing
		BuffData.StackPolicy.REPLACE:
			if existing.locked:
				return existing
			_destroy_buff(existing)
			return _build_buff(host_item, buff_data, normalized_stacks, source)
		_:
			var target_stack: int = _clamp_stacks(buff_data, existing.stack_count + normalized_stacks)
			_update_existing_stack(existing, target_stack)
			return existing
## 按 Buff 实例扣减层数，归零时销毁实例；锁定由 forced 决定是否越过
## @side_effect
func remove_buff(buff: Buff, amount: int = 1, forced: bool = false) -> bool:
	if not buff:
		return false
	if not instances.has(buff.get_instance_id()):
		return false
	if not forced and buff.locked:
		return false
	var new_stack: int = buff.stack_count - amount
	if new_stack <= 0:
		_destroy_buff(buff)
		return true
	var old_stack: int = buff.stack_count
	buff.stack_count = new_stack
	buff.on_stack_changed(old_stack, new_stack)
	return true
## 按宿主与 Buff 键扣减层数
## @side_effect
func remove_buff_by_key(host_item: Item, buff_key: StringName, amount: int = 1, forced: bool = false) -> bool:
	var buff: Buff = get_buff(host_item, buff_key)
	return remove_buff(buff, amount, forced)
## 覆盖施加：移除同名旧实例后按新数据创建
## @side_effect
func override_buff(host_item: Item, buff_data: BuffData, stacks: int = 1, source: BuffSource = null) -> Buff:
	if not host_item or not buff_data:
		return null
	if stacks <= 0:
		return null
	if RuleBuff.is_immune(host_item, buff_data):
		return null
	var existing: Buff = get_buff(host_item, buff_data.buff_name)
	if existing:
		if existing.locked:
			return existing
		_destroy_buff(existing)
	return _build_buff(host_item, buff_data, _clamp_stacks(buff_data, stacks), source)
## 驱散指定 Buff 键的全部实例，返回是否移除过实例
## @side_effect
func dispel_buff(host_item: Item, buff_key: StringName, forced: bool = false) -> bool:
	var removed: bool = false
	var host_buff_list: Array[Buff] = get_buffs(host_item)
	for buff: Buff in host_buff_list:
		if not buff.data or buff.data.buff_name != buff_key:
			continue
		if remove_buff(buff, buff.stack_count, forced):
			removed = true
	return removed
## 刷新指定 Buff 的层数回调与稳定序号（到期刷新入口）
## @side_effect
func refresh_buff(host_item: Item, buff: Buff) -> void:
	if not host_item or not buff:
		return
	if not instances.has(buff.get_instance_id()):
		return
	buff.apply_seq = _next_apply_seq
	_next_apply_seq += 1
## 重置宿主 Buff：restore_inborn 为真时有固有层数的 Buff 恢复到固有层数，其余销毁
## @side_effect
func reset_host_buffs(host_item: Item, restore_inborn: bool = true) -> void:
	var host_buff_list: Array[Buff] = _collect_host_buffs(host_item)
	for buff: Buff in host_buff_list:
		if restore_inborn and buff.data and buff.data.inborn_stack > 0:
			buff.on_remove()
			buff.stack_count = buff.data.inborn_stack
			buff.source = BuffSource.new()
			buff.apply_seq = _next_apply_seq
			_next_apply_seq += 1
			buff.on_apply()
			continue
		_destroy_buff(buff)
## 取宿主全部 Buff 实例，按 Item.buff_ids 顺序返回
## @pure
func get_buffs(host_item: Item) -> Array[Buff]:
	var result: Array[Buff] = []
	if not host_item:
		return result
	for buff_id: int in host_item.buff_ids:
		var buff: Buff = instances.get(buff_id)
		if buff:
			result.append(buff)
	return result
## 按宿主与 Buff 键取首个匹配实例
## @nullable_pure
func get_buff(host_item: Item, buff_key: StringName) -> Buff:
	for buff: Buff in get_buffs(host_item):
		if buff.data and buff.data.buff_name == buff_key:
			return buff
	return null
## 宿主是否拥有指定 Buff 键
## @pure
func has_buff(host_item: Item, buff_key: StringName) -> bool:
	return get_buff(host_item, buff_key) != null
## 宿主是否有任一 Buff 携带指定标签（普通与无效化实例均计入）
## @pure
func has_tag(host_item: Item, tag: StringName) -> bool:
	for buff: Buff in get_buffs(host_item):
		if buff.data and buff.data.tags.has(tag):
			return true
	return false
## 按引擎实例 id 取 Buff
## @nullable_pure
func get_buff_by_id(buff_engine_id: int) -> Buff:
	return instances.get(buff_engine_id)
## 效果执行门：宿主对指定 Buff 键无效化时返回 false
## @pure
func should_execute_effect(host_item: Item, buff_key: StringName) -> bool:
	if not host_item:
		return true
	var tags: Array[StringName] = []
	var buff: Buff = get_buff(host_item, buff_key)
	if buff and buff.data:
		tags = buff.data.tags
	return not RuleBuff.is_invalidated(host_item, buff_key, tags)
## 组装宿主当前全部 Buff 的 BuffPack 列表
## @pure
func build_buff_packs(host_item: Item) -> Array[BuffPack]:
	var packs: Array[BuffPack] = []
	if not host_item:
		return packs
	var host_type: StringName = host_item.data.pack_class.get_class_name_static()
	for buff: Buff in get_buffs(host_item):
		if not buff.data:
			continue
		var pack: BuffPack = BuffPack.new()
		pack.buff = buff.data.buff_name
		pack.stack_count = buff.stack_count
		pack.host_item_type = host_type
		pack.host_item_id = host_item.get_id()
		var render_values: Dictionary[StringName, Variant] = {}
		for key: StringName in buff.data.render_values:
			render_values[key] = buff.data.render_values[key]
		render_values[BuffRenderKeys.TAGS] = buff.data.tags.duplicate()
		render_values[BuffRenderKeys.APPLY_SEQ] = buff.apply_seq
		render_values[BuffRenderKeys.INBORN_STACK] = buff.data.inborn_stack
		if buff.source:
			render_values[BuffRenderKeys.SOURCE_PLAYER_ID] = buff.source.source_player.get_id() if buff.source.source_player else 0
			render_values[BuffRenderKeys.SOURCE_CARD_ID] = buff.source.source_card.get_id() if buff.source.source_card else 0
		pack.render_values = render_values
		packs.append(pack)
	return packs
## 创建并挂载运行时 Buff，写入实例表与 Item.buff_ids
## @side_effect
func _build_buff(host_item: Item, buff_data: BuffData, stacks: int, source: BuffSource) -> Buff:
	var buff: Buff = Buff.new(buff_data)
	buff.stack_count = stacks
	buff.source = source if source else BuffSource.new()
	buff.apply_seq = _next_apply_seq
	_next_apply_seq += 1
	buff.host_item = host_item
	var buff_id: int = buff.get_instance_id()
	instances[buff_id] = buff
	host_item.add_buff_id(buff_id)
	buff.on_apply()
	return buff
## 销毁 Buff：先触发离场清理，再移除实例与 Item.buff_ids
## @side_effect
func _destroy_buff(buff: Buff) -> void:
	if not buff:
		return
	var buff_id: int = buff.get_instance_id()
	buff.on_remove()
	instances.erase(buff_id)
	var host_item: Item = buff.host_item
	if host_item:
		host_item.remove_buff_id(buff_id)
	buff.host_item = null
## 冷路径兜底：按 instances 收集属于该宿主的 Buff，容忍 Item.buff_ids 已被提前清空
## @pure
func _collect_host_buffs(host_item: Item) -> Array[Buff]:
	var result: Array[Buff] = []
	if not host_item:
		return result
	for buff: Buff in instances.values():
		if buff and buff.host_item == host_item:
			result.append(buff)
	return result
## 更新已有 Buff 层数并触发钩子
## @side_effect
func _update_existing_stack(buff: Buff, new_stack: int) -> void:
	if buff.stack_count == new_stack:
		return
	var old_stack: int = buff.stack_count
	buff.stack_count = new_stack
	buff.on_stack_changed(old_stack, new_stack)
## 按 max_stack 裁剪层数，0 表示不限制
## @pure
func _clamp_stacks(buff_data: BuffData, stacks: int) -> int:
	if buff_data.max_stack <= 0:
		return stacks
	return min(stacks, buff_data.max_stack)
