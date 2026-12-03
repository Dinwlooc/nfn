## 面板调色结果：一份固定角色的颜色表，字段即角色，按字段取值而非字符串键。
## 角色集合固定，故用类而非字典：字段有类型、拼错在编译期暴露、空表由对象自身默认值兜底。
class_name PanelPaletteResult
extends RefCounted

#==vars==
## 内板填充底色（大面积）
var fill: Color = Color(0.10, 0.10, 0.10, 0.80)
## 内板面色（承载数值的底面）
var plate: Color = Color(0.06, 0.06, 0.06, 0.90)
## 主描边
var border: Color = Color(0.86, 0.86, 0.86)
## 内层描边（提亮）
var border_inner: Color = Color(0.96, 0.96, 0.96)
## 点缀色（脊饰与缺口）
var accent: Color = Color(0.96, 0.96, 0.96)
## 辉光色（有光源色时取光源色）
var glow: Color = Color(0.86, 0.86, 0.86)
## 主文字色
var text: Color = Color(0.96, 0.96, 0.96)
## 次要文字色
var text_dim: Color = Color(0.68, 0.68, 0.68, 0.86)
## 压深与投影
var shadow: Color = Color(0.0, 0.0, 0.0, 1.0)
## 混色层主通道
var wash_main: Color = Color(1.0, 1.0, 1.0, 0.05)
## 混色层配色通道
var wash_accent: Color = Color(0.0, 0.0, 0.0, 0.0)
## 混色层光源通道
var wash_light: Color = Color(0.0, 0.0, 0.0, 0.0)
## 是否提供了主色
var has_main: bool = false
## 是否提供了配色
var has_accent: bool = false
## 是否提供了光源色
var has_light: bool = false
## 超容量配色混合后的颜色（透明即无）
var accent_overflow: Color = Color(0.0, 0.0, 0.0, 0.0)
