extends TransPackSerializer
class_name OperationRequestSerializer

## 所有支持的操作请求类型数组（下标即序列化标识；新类型只追加、不插队）。
## 物品操作族已收敛为 ItemsOperation（枚举区分），通用放弃请求仍是独立类型。
static var operation_classes: Array[Script] = [
	ItemsOperation,
	OperationRequest.AbandonResponse
]

## 类名 → 索引 的正向注册表
static var _registry: Dictionary[StringName, int] = build_registry(operation_classes)

## 序列化OperationRequest：先写类型标识与包体，再追加对局标识/客户端序号/控制纪元
static func serialize(obj: OperationRequest) -> PackedByteArray:
	var buffer: StreamPeerBuffer = StreamPeerBuffer.new()
	serialize_with_registry(buffer, obj, _registry)
	write(buffer, obj.match_id)
	write(buffer, obj.client_seq)
	write(buffer, obj.control_epoch)
	return buffer.data_array

## 反序列化OperationRequest：未知标识返回 null；成功后读回三个元数据字段
static func deserialize(serialized_data: PackedByteArray) -> OperationRequest:
	var buffer: StreamPeerBuffer = StreamPeerBuffer.new()
	buffer.data_array = serialized_data
	var result: OperationRequest = deserialize_with_registry(buffer, operation_classes) as OperationRequest
	if result == null:
		return null
	result.match_id = read(buffer, TYPE_INT)
	result.client_seq = read(buffer, TYPE_INT)
	result.control_epoch = read(buffer, TYPE_INT)
	return result
