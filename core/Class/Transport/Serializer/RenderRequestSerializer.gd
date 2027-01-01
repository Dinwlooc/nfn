extends TransPackSerializer
class_name RenderRequestSerializer

## 所有支持的渲染请求类型数组（官方类型 + 模组追加；新类型只追加，不改已有下标）
static var render_request_classes: Array[Script] = [
	RenderRequest.ItemSet,
	RenderRequest.ItemCountSet,
	RenderRequest.SettleSet,
	RenderRequest.StageSet,
	RenderRequest.BuffUpdate,
	RenderRequest.SnapshotApply,
	RenderRequest.ItemRemoveSet,
	RenderRequest.CardInteraction
]
## 构建注册表（类 -> 索引）
static var _registry: Dictionary = build_registry(render_request_classes)
## 序列化RenderRequest：先写类型标识与包体，再追加对局标识/客户端序号/控制纪元
static func serialize(obj: RenderRequest) -> PackedByteArray:
	var buffer: StreamPeerBuffer = StreamPeerBuffer.new()
	serialize_with_registry(buffer, obj, _registry)
	write(buffer, obj.match_id)
	write(buffer, obj.client_seq)
	write(buffer, obj.control_epoch)
	write(buffer, obj.render_seq)
	return buffer.data_array
## 反序列化数据：未知标识返回 null；成功后读回三个元数据字段
static func deserialize(serialized_data: PackedByteArray) -> RenderRequest:
	var buffer: StreamPeerBuffer = StreamPeerBuffer.new()
	buffer.data_array = serialized_data
	var result: RenderRequest = deserialize_with_registry(buffer, render_request_classes) as RenderRequest
	if result == null:
		return null
	result.match_id = read(buffer, TYPE_INT)
	result.client_seq = read(buffer, TYPE_INT)
	result.control_epoch = read(buffer, TYPE_INT)
	result.render_seq = read(buffer, TYPE_INT)
	return result
