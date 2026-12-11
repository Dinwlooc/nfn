#ifndef SCIFI_CARD_BACK_INC
#define SCIFI_CARD_BACK_INC

instance uniform vec4 primary_color : source_color = vec4(0.04, 0.09, 0.16, 1.0);
instance uniform vec4 glow_color : source_color = vec4(0.15, 0.88, 1.0, 1.0);

vec4 compute_scifi_card_back(vec4 tex, vec2 uv, float time) {
	vec2 centered = uv - 0.5;
	float grid = step(0.92, fract(uv.x * 12.0)) + step(0.92, fract(uv.y * 18.0));
	float diamond = abs(centered.x) * 1.4 + abs(centered.y);
	float ring = smoothstep(0.015, 0.0, abs(diamond - 0.28));
	float core = smoothstep(0.12, 0.02, diamond) * (0.6 + 0.4 * sin(time * 2.5));
	float border = smoothstep(0.04, 0.0, min(min(uv.x, 1.0 - uv.x), min(uv.y, 1.0 - uv.y)));
	vec3 proc_col = primary_color.rgb + glow_color.rgb * (grid * 0.12 + ring * 0.8 + core * 0.65 + border * 0.7);
	vec4 proc = vec4(proc_col, 1.0);
	return mix(proc, tex, step(0.01, tex.a));
}
#endif