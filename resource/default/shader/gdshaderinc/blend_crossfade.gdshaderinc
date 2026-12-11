#ifndef BLEND_CROSSFADE_INC
#define BLEND_CROSSFADE_INC

vec4 blend_crossfade(vec4 early, vec4 curr, float t) {
	float early_weight = early.a * (1.0 - t);
	float curr_weight = curr.a * t;
	float total_weight = early_weight + curr_weight;
	vec4 result;
	if (total_weight > 0.0) {
		result.rgb = (early.rgb * early_weight + curr.rgb * curr_weight) / total_weight;
	} else {
		result.rgb = vec3(0.0);
	}
	result.a = early.a * (1.0 - t) + curr.a * t;
	return result;
}
#endif