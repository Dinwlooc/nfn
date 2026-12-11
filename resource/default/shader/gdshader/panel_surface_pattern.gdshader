shader_type canvas_item;
render_mode blend_mix, unshaded;

// 底盘纹样层：按模式在深色底盘上叠图案，色取面板配色的点缀色。
// 现只实现虎皮纹（非等宽条带：各向异性 FBM 等值线 + 逐条宽度 + 局部断裂 + 端尖收窄 + 像素级软边）。
// 后续配色混合模式在此加 pattern_mode 分支，不新建场景节点。
uniform int pattern_mode = 0;
uniform vec4 stripe_color : source_color = vec4(1.0, 0.68, 0.12, 1.0);
uniform float stripe_alpha : hint_range(0.0, 1.0) = 0.55;
uniform float stripe_scale : hint_range(1.0, 30.0) = 6.0;
uniform float stripe_width : hint_range(0.05, 0.6) = 0.26;
uniform float stripe_softness : hint_range(0.0, 3.0) = 0.9;
uniform float stripe_warp : hint_range(0.0, 1.0) = 0.35;
uniform float stripe_break : hint_range(0.0, 1.0) = 0.45;
uniform float stripe_taper : hint_range(0.0, 1.0) = 0.60;
uniform float stripe_seed = 0.0;
uniform vec2 stripe_aspect = vec2(1.0, 1.5);
#include "res://resource/default/shader/gdshaderinc/noise_fbm.gdshaderinc"

void fragment() {
	if (pattern_mode == 0) {
		discard;
	}
	vec2 p = UV * stripe_aspect;
	float seed = stripe_seed * 13.7;
	vec2 warp = vec2(fbm3(p * vec2(2.2, 1.7) + seed), fbm3(p * vec2(1.9, 2.4) + seed + 11.0)) - 0.5;
	warp *= stripe_warp * 0.85;
	float field = (p.x + warp.x) * stripe_scale + warp.y * 2.0;
	float band_id = floor(field);
	float width = stripe_width * (0.62 + 0.76 * hash11(band_id * 1.73 + seed));
	float gate = smoothstep(0.5 - stripe_break * 0.5, 0.5 + 0.12, fbm3(p * vec2(0.9, 1.1) + seed * 3.0));
	float envelope = smoothstep(0.0, 1.0, fbm3(p * vec2(2.0, 0.7) + seed * 5.0));
	width *= mix(1.0, 0.35 + 0.65 * envelope, stripe_taper);
	// 距离与像素级软边：对未取 fract 的 field 求导，避免接缝尖峰。
	float center_distance = abs(fract(field) - 0.5) * 2.0;
	float aa = max(fwidth(field) * 0.5, 0.0015) * max(stripe_softness, 0.2);
	float mask = 1.0 - smoothstep(1.0 - width - aa, 1.0 - width + aa, center_distance);
	mask *= gate;
	// 面板边缘淡出：跨 UV 接缝不切半条。
	float edge = min(min(UV.x, 1.0 - UV.x), min(UV.y, 1.0 - UV.y));
	mask *= smoothstep(0.0, 0.05, edge);
	// 内明度：中心亮、边缘暗，避免平涂贴纸感。
	float core = clamp(1.0 - center_distance / max(width, 0.001), 0.0, 1.0);
	vec3 color = mix(stripe_color.rgb * 0.78, stripe_color.rgb * 1.06, core * 0.5);
	float alpha = mask * stripe_alpha * (0.82 + 0.18 * core);
	COLOR = vec4(color, alpha);
}
