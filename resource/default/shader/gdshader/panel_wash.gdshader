shader_type canvas_item;
render_mode blend_mix, unshaded;

// 平涂：主色铺满整块，悬停时叠一层同色光源，不做上下过渡，也不做位置性光晕。
// 三路透明度由面板配色解算下发；配色只进装饰带，不参与混色层。
uniform vec4 wash_main : source_color = vec4(0.99, 0.55, 0.16, 0.16);
uniform vec4 wash_accent : source_color = vec4(0.88, 0.30, 0.08, 0.10);
uniform vec4 wash_light : source_color = vec4(1.0, 0.85, 0.50, 0.0);
uniform float wash_enabled : hint_range(0.0, 1.0) = 1.0;

void fragment() {
	vec3 color = mix(wash_main.rgb, wash_light.rgb, wash_light.a * 0.55);
	float alpha = clamp(wash_main.a + wash_light.a * 0.90, 0.0, 0.95);
	COLOR = vec4(color, alpha * wash_enabled);
}
