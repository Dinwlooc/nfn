## 角色表现基类（Face，表现控件）：受击/起身动画与水平镜像的钩子契约。
## 本基类承载一次性演出通道：演出可被事件重复触发，由实现方的互斥门与补间槽位拦重复，不做状态差量。
extends Control
class_name CharacterFace

#==hooks==
## 播放受击动画钩子（由子类实现）。
## @hook
func play_damage_animation(_hp_damage: int, _mp_damage: int, _remaining_hp_ratio: float = 1.0) -> void:
	pass
## 停止当前受击动画钩子（由子类实现）。
## @hook
func stop_damage_animation() -> void:
	pass
## 设置水平镜像钩子（由子类实现）。
## @hook
func set_mirrored(_flip_h: bool) -> void:
	pass

## 重新锚定当前位姿为演出原点（由调用者在重新摆放后调用）。
## @hook
func sync_anchor() -> void:
	pass

#==query==
## 取本角色的渲染配置；基类无配置，由子类覆写。
## 应用角色配置钩子：换贴图与帧定义（由子类实现）。
## @hook
func apply_character_profile(_profile_overriding: CharacterProfile) -> void:
	pass
## @nullable_pure
func get_character_profile() -> CharacterProfile:
	return null
## 按角色渲染键从资源表取角色配置；未登记或类型不符时为 null。
## @nullable_pure
static func resolve_character_profile(character_name: StringName) -> CharacterProfile:
	if character_name == &"":
		return null
	return GlobalConfig.load_resource(&"characters", character_name) as CharacterProfile

#==color_scheme==
## 把本角色的渲染色系数据登记到渲染上下文的公共数据（键按玩家 id 分区）。
## @side_effect
func register_render_color_scheme(context: RenderContext, player_id: int) -> void:
	var scheme: CharacterProfile = get_character_profile()
	if context == null or scheme == null:
		return
	context.register_render_data(RenderContext.character_color_scheme_key(player_id), scheme)
