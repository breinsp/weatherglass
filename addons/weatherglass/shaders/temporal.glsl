#[compute]
#version 450

// Averages the noisy new image with the one of the last frame, moved to where the clouds are now.
#include "params.glslinc"

layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
layout(set = 0, binding = 1) uniform sampler2D light_now;
layout(set = 0, binding = 2) uniform sampler2D distance_now;
layout(set = 0, binding = 3) uniform sampler2D light_before;
layout(rgba16f, set = 0, binding = 4) uniform restrict writeonly image2D result;

void main() {
	ivec2 texel = ivec2(gl_GlobalInvocationID.xy);
	ivec2 size = ivec2(p.sizes.zw);
	if (texel.x >= size.x || texel.y >= size.y) {
		return;
	}
	vec4 now = texelFetch(light_now, texel, 0);
	float t = texelFetch(distance_now, texel, 0).r;
	// Nothing to average where there can be no cloud: old ones would hang around the edges of houses.
	if (p.planes.w < 0.5 || t <= 0.0) {
		imageStore(result, texel, now);
		return;
	}

	vec4 sum = vec4(0.0);
	vec4 squares = vec4(0.0);
	for (int y = -1; y <= 1; y++)
	for (int x = -1; x <= 1; x++) {
		vec4 s = texelFetch(light_now, clamp(texel + ivec2(x, y), ivec2(0), size - 1), 0);
		sum += s;
		squares += s * s;
	}
	vec4 mean = sum / 9.0;
	vec4 spread = sqrt(max(squares / 9.0 - mean * mean, 0.0)) * 1.5 + 0.002;

	vec2 uv = (vec2(texel) + 0.5) / vec2(size);
	vec3 dir = normalize(to_world(view_ray(uv)));
	vec3 at = p.cam_pos.xyz + dir * t - p.drift.xyz - p.prev_pos.xyz;
	vec3 v = vec3(dot(at, p.prev_right.xyz), dot(at, p.prev_up.xyz), dot(at, p.prev_back.xyz));
	if (v.z >= 0.0) {
		imageStore(result, texel, now);
		return;
	}
	vec2 ndc = vec2(v.x * p.prev_right.w, v.y * p.prev_up.w) / -v.z - vec2(p.prev_back.w, p.prev_pos.w);
	vec2 old_uv = ndc * 0.5 + 0.5;
	if (any(lessThan(old_uv, vec2(0.0))) || any(greaterThan(old_uv, vec2(1.0)))) {
		// Nothing to average with at the edge of the screen: blur instead.
		imageStore(result, texel, mean);
		return;
	}
	vec4 before = clamp(textureLod(light_before, old_uv, 0.0), mean - spread, mean + spread);
	imageStore(result, texel, mix(now, before, p.quality.z));
}
