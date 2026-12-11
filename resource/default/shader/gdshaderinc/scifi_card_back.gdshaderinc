#ifndef SCIFI_CARD_BACK_INC
#define SCIFI_CARD_BACK_INC

instance uniform vec4 primary_color : source_color = vec4(0.04, 0.09, 0.16, 1.0);
instance uniform vec4 glow_color : source_color = vec4(0.15, 0.88, 1.0, 1.0);
// 悬停/选中强度：0 常态，悬停 0.3，选中 0.7
instance uniform float state_glow : hint_range(0.0, 1.0) = 0.0;

// 卡面尺寸：六边形按短边归一化，保证正六边形不被拉伸
uniform vec2 card_size = vec2(145.0, 220.0);

// 尖顶六边形距离场
float sd_hexagon(vec2 p, float radius) {
	const vec3 k = vec3(-0.866025404, 0.5, 0.577350269);
	vec2 q = abs(p);
	q -= 2.0 * min(dot(k.xy, q), 0.0) * k.xy;
	q -= vec2(clamp(q.x, -k.z * radius, k.z * radius), radius);
	return length(q) * sign(q.y);
}

// 线段距离场
float sd_segment(vec2 p, vec2 a, vec2 b) {
	vec2 pa = p - a;
	vec2 ba = b - a;
	float t = clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0);
	return length(pa - ba * t);
}

// 粗体 N：左右竖笔 + 左上到右下的斜笔
float sd_logo_n(vec2 p, float half_width, float half_height, float bar) {
	float left = sd_segment(p, vec2(-half_width, -half_height), vec2(-half_width, half_height)) - bar;
	float right = sd_segment(p, vec2(half_width, -half_height), vec2(half_width, half_height)) - bar;
	float diagonal = sd_segment(p, vec2(-half_width, half_height), vec2(half_width, -half_height)) - bar;
	return min(min(left, right), diagonal);
}

vec4 compute_scifi_card_back(vec4 tex, vec2 uv, float time) {
	vec2 centered = uv - 0.5;
	float diamond = abs(centered.x) * 1.4 + abs(centered.y);
	float ring = smoothstep(0.015, 0.0, abs(diamond - 0.28));
	float core = smoothstep(0.12, 0.02, diamond) * (0.6 + 0.4 * sin(time * 2.5));
	vec3 proc_col = primary_color.rgb + glow_color.rgb * (ring * 0.8 + core * 0.65);
	vec2 p = (uv - 0.5) * card_size / min(card_size.x, card_size.y);
	float hex_distance = sd_hexagon(p, 0.36);
	float hex_body = smoothstep(0.012, -0.012, hex_distance);
	float hex_ring = smoothstep(0.02, 0.008, abs(hex_distance) - 0.012);
	float n_distance = sd_logo_n(p, 0.16, 0.18, 0.034);
	float n_mask = smoothstep(0.006, 0.0, n_distance);
	float pulse = 0.5 + 0.5 * sin(time * 2.0);
	proc_col = mix(proc_col, primary_color.rgb * 0.85, hex_body * 0.65);
	proc_col += glow_color.rgb * hex_ring * (0.85 + state_glow * 0.9);
	proc_col = mix(proc_col, glow_color.rgb, n_mask * 0.92);
	proc_col += glow_color.rgb * smoothstep(0.05, 0.0, n_distance) * pulse * (0.18 + state_glow * 0.3);
	return mix(vec4(proc_col, 1.0), tex, step(0.01, tex.a));
}
#endif