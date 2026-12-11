#ifndef SCIFI_HUD_INC
#define SCIFI_HUD_INC

instance uniform vec4 accent_color : source_color = vec4(0.15, 0.85, 1.0, 1.0);

vec4 compute_scifi_overlay(vec2 uv, float time) {
	float scan = sin(uv.y * 220.0 + time * 3.0) * 0.5 + 0.5;
	float scan_alpha = scan * 0.04;
	float edge_x = min(uv.x, 1.0 - uv.x);
	float edge_y = min(uv.y, 1.0 - uv.y);
	float rim = smoothstep(0.05, 0.0, min(edge_x, edge_y));
	float corner = step(0.88, max(abs(uv.x - 0.5) * 2.0, abs(uv.y - 0.5) * 2.0)) * step(0.75, abs(uv.x - 0.5) * 2.0 + abs(uv.y - 0.5) * 2.0);
	float sweep = smoothstep(0.08, 0.0, abs(uv.x + uv.y - mod(time * 0.6, 2.8) + 0.4)) * 0.12;
	float alpha = clamp(scan_alpha + rim * 0.25 + corner * 0.35 + sweep, 0.0, 0.65);
	return vec4(accent_color.rgb, alpha);
}
#endif