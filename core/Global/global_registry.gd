## 全局配置表：常量名↔序映射与单例注册/取用。
extends Node
#==types==
## 单例订阅记录：外部回调与其连接到注册信号的桥接 Callable
class SingletonSubscription:
	extends RefCounted
	## 外部回调
	var callback: Callable
	## 桥接 Callable
	var bridge: Callable
# 统一信号定义
## 单例注册完成（类型键 + 实例）
## @emitter
signal singleton_registered(type: String, instance: Node)
## 常量表注册完成
## @emitter
signal constant_registered(type: StringName)  # 新增常量注册信号

# 注册表存储
## 单例表：类型键 → 实例
var _singletons: Dictionary = {}
## 上下文表：类型键 → 数据对象（如启动参数）
var _contexts: Dictionary = {}
## 常量表：类型键 → { &"array": Array[StringName], &"dic": Dictionary }
var _constants: Dictionary = {}  # 新增常量存储 { type: { array: [], dic: {} } }
## 单例订阅记录表：类型键 → Array[SingletonSubscription]
var _singleton_subscriptions: Dictionary = {}

#== Lifecycle ==
## 构造：提前建立启动上下文，供场景成员初始化期读取（此时自动加载尚未就绪）
func _init() -> void:
	_contexts[LAUNCH_TYPE] = LaunchContext.new()
## 就绪时把官方常量表注册进来，使常量表不依赖系统层是否已装载
## （任何 CardPack 构造前必须已注册，故不放在系统层）
## @operation
func _ready() -> void:
	GlobalConstants.register_to(self)

# 预定义类型常量
## 控制台单例类型键
const CONSOLE_TYPE := &"console"
## 系统单例类型键
const SYSTEM_TYPE := &"system"
## 计时器单例类型键
const TIMER_TYPE := &"timer"
## 渲染控制单例类型键
const RENDER_CONTROL_TYPE := &"render_control"
## 网络管理器单例类型键
const NETWORK_MANAGER_TYPE := &"network_manager"
## Agent 管理器单例类型键
const AGENT_MANAGER_TYPE := &"agent_manager"
## 启动上下文类型键
const LAUNCH_TYPE := &"launch"
# 新增常量注册接口
## 注册一组常量名，建立 名↔序 双向映射（断言名称数与枚举长度一致）
## @side_effect @emitter
func register_constant(type: StringName, names: Array[StringName], enum_size: int) -> void:
	assert(names.size() == enum_size,
		"Constant size mismatch for %s: expected %d got %d" % [type, enum_size, names.size()])
	# 创建双向映射
	var array_map := names.duplicate()
	var dict_map := {}
	for i in names.size():
		dict_map[names[i]] = i
	_constants[type] = {
		&"array": array_map,
		&"dic": dict_map
	}
	constant_registered.emit(type)
# 常量查询接口
## 按序号取常量名（未注册或越界断言失败）
func get_constant_name(type: StringName, index: int) -> StringName:
	assert(_constants.has(type), "Constant type not registered: " + type)
	var arr: Array = _constants[type][&"array"]
	assert(index >= 0 and index < arr.size(), "Index out of range for constant " + type)
	return arr[index]

## 按常量名取序号（未注册或未知名断言失败）
func get_constant_index(type: StringName, _name: StringName) -> int:
	assert(_constants.has(type), "Constant type not registered: " + type)
	var dict: Dictionary = _constants[type][&"dic"]
	assert(dict.has(_name), "Name %s not found in constant %s" % [_name, type])
	return dict[_name]

## 注册单例，并按类型键做类型校验
## @side_effect @emitter
func register_singleton(type: StringName, instance: Node) -> void:
	check_type(type, instance)
	_singletons[type] = instance
	singleton_registered.emit(type, instance)

## 按类型键断言实例类型；未知类型仅告警
func check_type(type: StringName, instance: Object) -> void:
	assert(instance != null, "Cannot register null instance")
	match type:
		CONSOLE_TYPE:
			assert(instance is Node, "Console must be a Node")
		SYSTEM_TYPE:
			assert(instance is System, "System must be System type")
		TIMER_TYPE:
			assert(instance is GameTimer, "Timer must be GameTimer type")
		RENDER_CONTROL_TYPE:
			assert(instance is RenderControl, "RenderControl must be RenderControl type")
		NETWORK_MANAGER_TYPE:
			assert(instance is NetworkManager, "NetworkManager must be NetworkManager type")
		AGENT_MANAGER_TYPE:
			assert(instance is AgentManager, "AgentManager must be AgentManager type")
		_:
			push_warning("Registering unknown singleton type: " + type)

## 注销单例（传实例时仅注销同一实例，防止切场景误删新单例）
## @side_effect
func unregister_singleton(type: StringName, instance_overriding: Node = null) -> void:
	if instance_overriding != null and _singletons.get(type) != instance_overriding:
		return
	_singletons.erase(type)

## 订阅某类型单例：已注册立即回调，未注册则等注册完成后回调
## @side_effect
func connect_singleton(type: StringName, callback: Callable) -> void:
	if _singletons.has(type) and not is_instance_valid(_singletons[type]):
		_singletons.erase(type)
	if _singletons.has(type):
		callback.call(_singletons[type])
	if not _singleton_subscriptions.has(type):
		var bucket: Array[SingletonSubscription] = []
		_singleton_subscriptions[type] = bucket
	var bucket: Array = _singleton_subscriptions[type]
	for subscription in bucket:
		if subscription.callback == callback:
			return
	var subscription: SingletonSubscription = SingletonSubscription.new()
	subscription.callback = callback
	subscription.bridge = func(t: StringName, instance: Node) -> void:
		if t != type or not subscription.callback.is_valid():
			return
		subscription.callback.call(instance)
	singleton_registered.connect(subscription.bridge)
	bucket.append(subscription)
## 取消某类型单例订阅（节点退出清理用）
## @side_effect
func disconnect_singleton(type: StringName, callback: Callable) -> void:
	if not _singleton_subscriptions.has(type):
		return
	var bucket: Array = _singleton_subscriptions[type]
	for index in range(bucket.size() - 1, -1, -1):
		var subscription: SingletonSubscription = bucket[index]
		if subscription.callback != callback:
			continue
		if singleton_registered.is_connected(subscription.bridge):
			singleton_registered.disconnect(subscription.bridge)
		bucket.remove_at(index)
	if bucket.is_empty():
		_singleton_subscriptions.erase(type)

## 取已注册单例（未注册断言失败）
func get_singleton(type: StringName) -> Node:
	assert(_singletons.has(type), "Singleton not registered: " + type)
	return _singletons[type]

## 是否有某类型单例已注册且实例有效
## @pure
func has_singleton(type: StringName) -> bool:
	return _singletons.has(type) and is_instance_valid(_singletons[type])

## 取启动上下文：菜单写入，主场景与系统层读取
func get_launch_context() -> LaunchContext:
	assert(_contexts.has(LAUNCH_TYPE), "Launch context not registered")
	return _contexts[LAUNCH_TYPE]
