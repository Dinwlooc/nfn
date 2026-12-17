#ifndef RGB_SHIFT_INC
#define RGB_SHIFT_INC

instance uniform float distortion_intensity : hint_range(0, 3) = 0.0;
instance uniform float distortion_angle : hint_range(0.0, 6.2831853) = 0.785398;

vec4 apply_rgb_shift(sampler2D tex, vec2 uv, float intensity, vec2 texel_size) {
	if (intensity <= 0.0) {
		return texture(tex, uv);
	}
	vec2 offset = vec2(cos(distortion_angle), sin(distortion_angle)) * intensity * texel_size;
	float r = texture(tex, clamp(uv + offset, vec2(0.0), vec2(1.0))).r;
	float g = texture(tex, uv).g;
	float b = texture(tex, clamp(uv - offset, vec2(0.0), vec2(1.0))).b;
	float a = texture(tex, uv).a;
	return vec4(r, g, b, a);
}
#endif
