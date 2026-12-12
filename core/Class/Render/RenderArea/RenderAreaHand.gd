extends ItemRenderArea
class_name RenderAreaHand

## 静态区域名：供工厂与注册表在无实例时查询
static func get_area_name_static()->StringName:
	return DefaultArea.HAND

## 拖拽释放：手牌区把释放演出交给手牌面，过冲收尾后才结束拖拽态
## @override
func on_release(_item:RenderItem) -> void:
	pass
