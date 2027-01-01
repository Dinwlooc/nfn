extends RefCounted
class_name ResourcePackLoader

## 单个资源包加载完成
## @emitter
signal pack_loaded(pack_name)
## 全部资源包加载完成
## @emitter
signal all_packs_loaded()

## 资源表：资源类型 → { 资源键 → 绝对路径（后加载覆盖前者） }
var _registry: Dictionary[StringName,Dictionary] = {}
## 分层资源表：资源类型 → { 资源键 → 按加载顺序排列的路径数组 }
var _layered_registry: Dictionary[StringName,Dictionary] = {}

## 按分组加载资源包（official → res://resource/，mods → res://mods/）
## @side_effect @emitter
func load_all(packs: Dictionary) -> void:
	clear_registry()
	_load_pack_set(packs.get(&"official", []), "res://resource/")
	_load_pack_set(packs.get(&"mods", []), "res://mods/")
	all_packs_loaded.emit()

## 加载一个分组下的若干资源包
## @side_effect
func _load_pack_set(pack_names: Array, base_path: String) -> void:
	for pack_name in pack_names:
		var pack_path := "%s%s" % [base_path, pack_name]
		_load_single_pack(pack_path, pack_name)

## 读取单个资源包的 resource_config.cfg 并登记其资源
## @side_effect @emitter
func _load_single_pack(pack_path: String, pack_name: String) -> void:
	var config_path := "%s/resource_config.cfg" % pack_path
	if not FileAccess.file_exists(config_path):
		push_error("Missing resource config: %s" % config_path)
		return
	var config := _load_config(config_path)
	if not config:
		return
	for section in config.get_sections():
		var section_name: StringName = StringName(section)
		var type_dict: Dictionary = _registry.get(section_name, {})
		var layered_dict: Dictionary = _layered_registry.get(section_name, {})
		for key in config.get_section_keys(section):
			var key_name: StringName = StringName(key)
			var rel_path: String = config.get_value(section, key)
			var full_path: String = "%s/%s" % [pack_path, rel_path]
			type_dict[key] = full_path
			var layer_paths: PackedStringArray = layered_dict.get(key_name, PackedStringArray())
			layer_paths.append(full_path)
			layered_dict[key_name] = layer_paths
		_registry[section_name] = type_dict
		_layered_registry[section_name] = layered_dict
	pack_loaded.emit(pack_name)

## 取资源路径；未登记时返回空串
func get_resource_path(res_type: StringName, res_key: StringName) -> String:
	return _registry.get(res_type, {}).get(res_key, "")

## 按加载顺序取资源全部层级路径；未登记时返回空数组
## @pure
func get_resource_paths(res_type: StringName, res_key: StringName) -> PackedStringArray:
	var type_layers: Dictionary = _layered_registry.get(res_type, {})
	var paths: PackedStringArray = type_layers.get(res_key, PackedStringArray())
	return paths.duplicate()
## 取某类资源中已登记且对应文件存在的键集（按字典序）
## @pure
func get_existing_resource_keys(res_type: StringName) -> PackedStringArray:
	var keys: PackedStringArray = PackedStringArray()
	var type_dict: Dictionary = _registry.get(res_type, {})
	for key: Variant in type_dict:
		var path_text: String = String(type_dict[key])
		if ResourceLoader.exists(path_text):
			keys.append(String(key))
	keys.sort()
	return keys

## 清空资源表
## @side_effect
func clear_registry() -> void:
	_registry.clear()
	_layered_registry.clear()

## 读取配置文件；失败返回 null
## @nullable_pure
func _load_config(path: String) -> ConfigFile:
	var config := ConfigFile.new()
	return config if config.load(path) == OK else null
