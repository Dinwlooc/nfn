## 面板配色条目：一个颜色与其配色类型的绑定，供色系数组逐条传入。
## 调用方构造条目再传数组，不传裸字典；字段类型与取值集合在此收口。
class_name PanelColorEntry
extends RefCounted

#==enums==
## 配色类型：主色 / 配色 / 光源色。
enum Slot { MAIN, ACCENT, LIGHT }

#==vars==
## 颜色值；alpha 为 0 表示该条未配置。
@export var color: Color = Color.WHITE
## 配色类型。
@export var slot: Slot = Slot.MAIN

#==methods==
## 构造条目。
static func of(color_value: Color, slot_value: Slot = Slot.MAIN) -> PanelColorEntry:
	var entry: PanelColorEntry = PanelColorEntry.new()
	entry.color = color_value
	entry.slot = slot_value
	return entry

## 该条是否可用：透明色视为未配置。
func is_set() -> bool:
	return color.a > 0.0
