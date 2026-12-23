## Face（表现控件）层管理器：按 item_type 从资源配置创建 [ItemFace]，绑定 [RenderItem] 的渲染/数据信号，并按类型回收。
extends RefCounted
class_name FaceManager
## ItemFace回收池，按类型存储
var _face_pool: Dictionary[StringName, Array] = {}
## 最大缓存数量
const MAX_POOL_SIZE: int = 6
## Buff 附加 Face 的元数据键：记录所属 Buff 渲染键
const BUFF_FACE_META: StringName = &"buff_face_key"
## Buff 附加 Face 回收池，按 Buff 渲染键存储
var _buff_face_pool: Dictionary[StringName, Array] = {}

## 初始化
func _init() -> void:
	_face_pool = {}
	_buff_face_pool = {}
## 连接到RenderItem
func connect_to_item(item: RenderItem) -> void:
	item.request_face.connect(create_item_face)
	item.reset_requested.connect(_on_item_reset_requested)
	item.buff_data_changed.connect(_on_item_buff_data_changed)
## 创建ItemFace（使用回收池）
func create_item_face(item: RenderItem) -> void:
	if not item or not item.data:
		return
	var type_name: StringName = item.data.get_class_name()
	var itemface: ItemFace = null
	itemface = _get_from_pool(type_name)
	if not itemface:
		var resource_path: String = GlobalConfig.get_resource_path(&"cardface", type_name)
		var resource: Resource = load(resource_path)
		if resource:
			itemface = resource.instantiate() as ItemFace
			if itemface:
				itemface.item_type = type_name
	if itemface:
		item.add_child(itemface)
		_init_item_face(item, itemface)
		itemface.position = Vector2.ZERO
	_sync_buff_faces(item)
## 从回收池获取ItemFace
func _get_from_pool(type_name: StringName) -> ItemFace:
	if not _face_pool.has(type_name):
		return null
	var pool_array: Array = _face_pool[type_name]
	if pool_array.is_empty():
		return null
	return pool_array.pop_back() as ItemFace

## 将ItemFace放入回收池
func _add_to_pool(itemface: ItemFace) -> void:
	if not itemface:
		return
	var type_name: StringName = itemface.item_type
	# 先重置状态，再移除父节点
	_cleanup_item_face(itemface)
	itemface.reset()
	if not _face_pool.has(type_name):
		_face_pool[type_name] = []
	var pool_array: Array = _face_pool[type_name]
	if pool_array.size() >= MAX_POOL_SIZE:
		itemface.queue_free()
		return
	pool_array.append(itemface)
## 清理ItemFace状态（仅断开信号和移除父节点，不重置内容）
func _cleanup_item_face(itemface: ItemFace) -> void:
	if not itemface:
		return
	if itemface.item:
		itemface.item.render_requested.disconnect(itemface.render_update)
		itemface.item.data_requested.disconnect(itemface.data_update)
	if itemface.get_parent():
		itemface.get_parent().remove_child(itemface)
## 初始化ItemFace
func _init_item_face(item: RenderItem, itemface: ItemFace) -> void:
	itemface.item_type = item.data.get_class_name()
	itemface.data_update(item)
	_connect_item_face_signals(item, itemface)
## 连接ItemFace信号
func _connect_item_face_signals(item: RenderItem, itemface: ItemFace) -> void:
	item.render_requested.connect(itemface.render_update)
	item.data_requested.connect(itemface.data_update)
## 处理重置请求
func _on_item_reset_requested(item: RenderItem) -> void:
	_clear_buff_faces(item)
	for child in item.get_children():
		item.remove_child(child)
		if child is ItemFace:
			_add_to_pool(child as ItemFace)

## 宿主 Buff 展示数据变化：同步附加 Face 的挂载与回收
## @signal_listener
func _on_item_buff_data_changed(item: RenderItem) -> void:
	_sync_buff_faces(item)

## 按宿主当前 Buff 列表同步附加 Face：缺失的挂载，不再需要的回收
## @side_effect
func _sync_buff_faces(item: RenderItem) -> void:
	if not item:
		return
	var desired: Dictionary[StringName, bool] = {}
	for pack: BuffPack in item.buffs:
		if pack and not _get_buff_face_path(pack.buff).is_empty():
			desired[pack.buff] = true
	for child: Node in item.get_children():
		if not child.has_meta(BUFF_FACE_META):
			continue
		var buff_key: StringName = child.get_meta(BUFF_FACE_META) as StringName
		if not desired.has(buff_key):
			_remove_buff_face(item, child as Control, buff_key)
	for buff_key: StringName in desired:
		if not _has_buff_face(item, buff_key):
			_mount_buff_face(item, buff_key)
	for child: Node in item.get_children():
		if child.has_meta(BUFF_FACE_META):
			item.move_child(child, item.get_child_count() - 1)

## 判断宿主是否已挂载指定 Buff 的附加 Face
## @pure
func _has_buff_face(item: RenderItem, buff_key: StringName) -> bool:
	for child: Node in item.get_children():
		if child.has_meta(BUFF_FACE_META) and child.get_meta(BUFF_FACE_META) == buff_key:
			return true
	return false

## 取 Buff 附加 Face 的场景路径（未配置返回空串）
## @pure
func _get_buff_face_path(buff_key: StringName) -> String:
	return GlobalConfig.get_resource_path(&"buff_face", buff_key)

## 为宿主挂载指定 Buff 的附加 Face（优先复用池）
## @side_effect
func _mount_buff_face(item: RenderItem, buff_key: StringName) -> void:
	var face: Control = _take_buff_face_from_pool(buff_key)
	if not face:
		var path: String = _get_buff_face_path(buff_key)
		if path.is_empty() or not ResourceLoader.exists(path):
			return
		var resource: Resource = load(path)
		if not resource:
			return
		face = resource.instantiate() as Control
	if not face:
		return
	face.set_meta(BUFF_FACE_META, buff_key)
	item.add_child(face)
	face.position = Vector2.ZERO
	face.mouse_filter = Control.MOUSE_FILTER_IGNORE
	face.visible = true
	if item.size.x > 0.0 and item.size.y > 0.0:
		face.size = item.size

## 回收宿主上指定 Buff 的附加 Face
## @side_effect
func _remove_buff_face(item: RenderItem, face: Control, buff_key: StringName) -> void:
	if not face:
		return
	if face.get_parent():
		face.get_parent().remove_child(face)
	if face.has_method(&"reset"):
		face.call(&"reset")
	face.visible = true
	if not _buff_face_pool.has(buff_key):
		_buff_face_pool[buff_key] = []
	var pool_array: Array = _buff_face_pool[buff_key]
	if pool_array.size() >= MAX_POOL_SIZE:
		face.queue_free()
		return
	pool_array.append(face)

## 回收宿主上全部 Buff 附加 Face
## @side_effect
func _clear_buff_faces(item: RenderItem) -> void:
	for child: Node in item.get_children():
		if not child.has_meta(BUFF_FACE_META):
			continue
		var buff_key: StringName = child.get_meta(BUFF_FACE_META) as StringName
		_remove_buff_face(item, child as Control, buff_key)

## 从池中取指定 Buff 的附加 Face（无可用返回 null）
## @nullable_pure
func _take_buff_face_from_pool(buff_key: StringName) -> Control:
	if not _buff_face_pool.has(buff_key):
		return null
	var pool_array: Array = _buff_face_pool[buff_key]
	if pool_array.is_empty():
		return null
	return pool_array.pop_back() as Control
