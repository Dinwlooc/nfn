## 配额求解结果：记录是否存在可行解、生效配额、剩余缺口单位与相对预设的改动单位。
extends RefCounted
class_name QuotaSolution

const QuotaDataScript = preload("res://core/Class/Shared/Rules/QuotaData.gd")

## 是否找到满足总单位守恒与单向取代约束的解
var found: bool = false
## 求解得到的生效配额
var effective: QuotaDataScript = QuotaDataScript.new()
## 剩余缺口单位（各档 max(0, q'_t - c_t) × weight_t 之和）
var gap_units: int = 0
## 相对预设配额的改动单位（各档 |q'_t - q_t| × weight_t 之和）
var change_units: int = 0
