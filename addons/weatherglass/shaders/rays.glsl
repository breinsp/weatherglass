#[compute]
#version 450

// God rays, at half the clouds' resolution. Two things throw them: clouds, by their shadow map, wherever the camera
// looks, and whatever stands between the camera and the sun, by the picture itself.
#include "params.glslinc"

layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
layout(set = 0, binding = 1) uniform sampler2D scene_depth;
layout(set = 0, binding = 2) uniform sampler2D shadow_tex;
layout(set = 0, binding = 3) uniform sampler2D light_tex;
layout(set = 0, binding = 4) uniform sampler2D before_tex;
// r = share of the air on this ray that the sun reaches, g = how free the way to the sun is, b = distance of the scene
layout(rgba16f, set = 0, binding = 5) uniform restrict writeonly image2D result;

#include "sunlight.glslinc"

const float FARTHEST = 60000.0; // fits into 16 bits

float lit_air(vec3 dir, float scene, float noise) {
	float end = min(scene, 25000.0);
	// Above the clouds nothing is in the shade.
	float begin = 0.0;
	float to_top = (p.layer.y - p.cam_pos.y) / (abs(dir.y) < 1e-4 ? 1e-4 : dir.y);
	if (p.cam_pos.y < p.layer.y) {
		end = dir.y > 0.0 ? min(end, to_top) : end;
	} else {
		if (dir.y >= 0.0 || to_top >= end) {
			return 1.0;
		}
		begin = to_top;
	}
	int steps = int(p.rays.z);
	float sum = 0.0;
	float weights = 0.0;
	for (int i = 0; i < steps; i++) {
		// Closer together near the camera.
		float f = (float(i) + noise) / float(steps);
		float t = begin + (end - begin) * f * f;
		vec3 at = p.cam_pos.xyz + dir * t;
		float air = exp(-max(at.y - p.fog.z, 0.0) * p.fog.y);
		float w = f * air * exp(-p.fog.x * air * (t - begin));
		sum += clouds_let_through(at) * w;
		weights += w;
	}
	return weights > 1e-6 ? sum / weights : 1.0;
}

float way_to_sun(vec2 uv, float noise) {
	vec3 v = vec3(dot(p.sun_dir.xyz, p.cam_right.xyz), dot(p.sun_dir.xyz, p.cam_up.xyz), dot(p.sun_dir.xyz, p.cam_back.xyz));
	if (v.z > -0.05) {
		return 0.0;
	}
	vec2 ndc = vec2(v.x / p.cam_right.w, v.y / p.cam_up.w) / -v.z - vec2(p.cam_back.w, p.cam_pos.w);
	vec2 sun = ndc * 0.5 + 0.5;
	// Fades out while the sun leaves the picture, because nothing is known about what is there.
	vec2 outside = max(abs(ndc) - 1.0, 0.0);
	float fade = 1.0 - smoothstep(0.0, 0.7, max(outside.x, outside.y));
	if (fade <= 0.0) {
		return 0.0;
	}
	int steps = int(p.rays.z);
	float sum = 0.0;
	float weights = 0.0;
	for (int i = 0; i < steps; i++) {
		float f = (float(i) + noise) / float(steps);
		vec2 at = mix(uv, sun, f);
		if (any(lessThan(at, vec2(0.0))) || any(greaterThan(at, vec2(1.0)))) {
			break;
		}
		float open = textureLod(scene_depth, at, 0.0).r <= 0.0 ? textureLod(light_tex, at, 0.0).a : 0.0;
		// What is close to the sun counts most: it cuts the light into rays.
		float w = 0.25 + f;
		sum += open * w;
		weights += w;
	}
	return weights > 0.0 ? sum / weights * fade : 0.0;
}

void main() {
	ivec2 texel = ivec2(gl_GlobalInvocationID.xy);
	ivec2 size = imageSize(result);
	if (texel.x >= size.x || texel.y >= size.y) {
		return;
	}
	vec2 uv = (vec2(texel) + 0.5) / vec2(size);
	vec3 ray = view_ray(uv);
	vec3 dir = normalize(to_world(ray));
	float scene = min(depth_to_distance(textureLod(scene_depth, uv, 0.0).r, ray), FARTHEST);
	float noise = fract(52.9829189 * fract(dot(vec2(texel), vec2(0.06711056, 0.00583715))));
	noise = fract(noise + p.planes.z * 0.61803399);

	float lit = p.rays.x > 0.0 ? lit_air(dir, scene, noise) : 1.0;
	float way = p.rays.y > 0.0 && dot(dir, p.sun_dir.xyz) > 0.0 ? way_to_sun(uv, noise) : 0.0;
	vec2 now = vec2(lit, way);

	// The frames before take the noise out.
	if (p.planes.w > 0.5) {
		vec3 at = p.cam_pos.xyz + dir * scene - p.prev_pos.xyz;
		vec3 v = vec3(dot(at, p.prev_right.xyz), dot(at, p.prev_up.xyz), dot(at, p.prev_back.xyz));
		vec2 old_uv = (vec2(v.x * p.prev_right.w, v.y * p.prev_up.w) / -v.z - vec2(p.prev_back.w, p.prev_pos.w)) * 0.5 + 0.5;
		if (v.z < 0.0 && all(greaterThan(old_uv, vec2(0.0))) && all(lessThan(old_uv, vec2(1.0)))) {
			vec4 before = textureLod(before_tex, old_uv, 0.0);
			float apart = abs(before.b - min(length(at), FARTHEST)) / scene;
			now = mix(now, before.rg, 0.88 * (1.0 - smoothstep(0.05, 0.2, apart)));
		}
	}
	imageStore(result, texel, vec4(now, scene, 0.0));
}
