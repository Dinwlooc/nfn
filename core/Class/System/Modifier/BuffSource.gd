## Buff 来源数据：记录施加 Buff 的玩家、卡牌与自定义来源标识。
extends RefCounted
class_name BuffSource
## 来源玩家
var source_player: Player = null
## 来源卡牌
var source_card: Card = null
## 自定义来源标识
var source_key: StringName = &""
## 构造：绑定来源玩家、卡牌与自定义标识
func _init(p_source_player: Player = null, p_source_card: Card = null, p_source_key: StringName = &"") -> void:
	source_player = p_source_player
	source_card = p_source_card
	source_key = p_source_key
