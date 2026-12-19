## Buff 管理的属性修饰键记录，用于按同键精确撤销。
extends RefCounted
class_name AttributeModifierKey
## 属性名
var attribute: StringName = &""
## 算术类型（对应 AttributeModifiers 的 TYPE_*）
var modifier_type: int = 0
## 修饰器名称
var modifier_name: StringName = &""
## 构造：记录属性的修饰键三元组
func _init(p_attribute: StringName = &"", p_modifier_type: int = 0, p_modifier_name: StringName = &"") -> void:
	attribute = p_attribute
	modifier_type = p_modifier_type
	modifier_name = p_modifier_name
