#[compute]
#version 450

// Walks along every ray through the cloud layer and gathers the light that is scattered towards the camera.
#include "params.glslinc"

layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
layout(set = 0, binding = 1) uniform sampler3D shape_tex;
layout(set = 0, binding = 2) uniform sampler3D detail_tex;
layout(set = 0, binding = 3) uniform sampler2D weather_tex;
layout(set = 0, binding = 4) uniform sampler2D scene_depth;
// rgb = light, a = how much of the background is still seen
layout(rgba16f, set = 0, binding = 5) uniform restrict writeonly image2D out_light;
// r = distance of the cloud, negative if there can be none; g = distance of the scene behind it
layout(rg32f, set = 0, binding = 6) uniform restrict writeonly image2D out_distance;

#include "clouds.glslinc"

const float PI = 3.14159265;

float henyey_greenstein(float c, float g) {
	float g2 = g * g;
	return (1.0 - g2) / (4.0 * PI * pow(1.0 + g2 - 2.0 * g * c, 1.5));
}

float phase(float c, float squash) {
	float g = p.sun_dir.w;
	return mix(henyey_greenstein(c, g * squash), henyey_greenstein(c, -0.25 * squash), 0.35);
}

// How much cloud lies between a point and the sun.
float depth_to_sun(vec3 at, float close) {
	int count = int(p.quality.y);
	float reach = (p.layer.y - p.layer.x) * 0.55;
	float sum = 0.0;
	float from = 0.0;
	for (int i = 1; i <= count; i++) {
		float f = float(i) / float(count);
		float to = reach * f * f;
		float middle = mix(from, to, 0.5);
		sum += cloud_density(at + p.sun_dir.xyz * middle, i <= count / 2, i <= 2 ? close : 0.0) * (to - from);
		from = to;
	}
	return sum;
}

void main() {
	ivec2 texel = ivec2(gl_GlobalInvocationID.xy);
	ivec2 size = ivec2(p.sizes.zw);
	if (texel.x >= size.x || texel.y >= size.y) {
		return;
	}
	vec2 uv = (vec2(texel) + 0.5) / vec2(size);
	vec3 ray = view_ray(uv);
	vec3 dir = normalize(to_world(ray));

	// The farthest depth below this texel, so that the sky next to an edge always has its clouds.
	ivec2 full = ivec2(p.sizes.xy);
	ivec2 from = texel * full / size;
	ivec2 to = max((texel + 1) * full / size, from + 1);
	float depth = 1.0;
	for (int y = from.y; y < to.y; y++)
	for (int x = from.x; x < to.x; x++) {
		depth = min(depth, texelFetch(scene_depth, min(ivec2(x, y), full - 1), 0).r);
	}
	float scene = depth_to_distance(depth, ray);

	vec2 part = layer_segment(dir.y);
	part.x = max(part.x, 0.0);
	part.y = min(part.y, min(scene, p.layer.w));

	vec3 light = vec3(0.0);
	float seen = 1.0;
	float distance_sum = 0.0;
	float distance_weight = 0.0;

	if (part.x < part.y) {
		int steps = int(p.quality.x);
		float finest = (p.layer.y - p.layer.x) / float(steps) * 1.2;
		float growth = 3.0 / float(steps);
		// A short way through the layer needs no long steps, however far away it is.
		float longest = max(finest, (part.y - part.x) / float(steps) * 2.0);

		// Interleaved gradient noise, moved on every frame; the temporal pass averages it out.
		float noise = fract(52.9829189 * fract(dot(vec2(texel), vec2(0.06711056, 0.00583715))));
		noise = fract(noise + p.planes.z * 0.61803399);

		float c = dot(dir, p.sun_dir.xyz);
		// Light that is scattered more than once goes deeper and forgets where it came from.
		vec3 phases = vec3(phase(c, 1.0), phase(c, 0.5), phase(c, 0.2));

		float t = part.x + noise * clamp(part.x * growth, finest, longest) * 2.5;
		bool coarse = true;
		int empty = 0;
		for (int i = 0; i < steps * 2 && t < part.y; i++) {
			float dt = clamp(t * growth, finest, longest);
			vec3 at = vec3(p.cam_pos.x + dir.x * t, altitude_at(t, dir.y), p.cam_pos.z + dir.z * t);

			if (coarse) {
				if (cloud_density(at, false, 0.0) > 0.0) {
					// Something is here: go back and look closely.
					coarse = false;
					empty = 0;
					t = max(t - dt * (2.5 - noise), part.x + noise * dt);
				} else {
					t += dt * 2.5;
				}
				continue;
			}

			float close = 1.0 - smoothstep(800.0, 3500.0, t);
			float d = cloud_density(at, t < 40000.0, close);
			if (d > 0.0) {
				empty = 0;
				float h = (at.y - p.layer.x) / (p.layer.y - p.layer.x);
				float shade = depth_to_sun(at, close);
				// `sun_color` is the light on a white wall; times pi is what arrives from the sun.
				float sun = PI * (phases.x * exp(-shade)
					+ phases.y * 0.55 * exp(-shade * 0.35)
					+ phases.z * 0.35 * exp(-shade * 0.10));
				// Thick parts see less of the sky than the wisps around them.
				float open = mix(1.4, 0.5, clamp(d / p.ambient_top.w * 1.6, 0.0, 1.0));
				vec3 source = p.sun_color.rgb * sun
					+ mix(p.ambient_bottom.rgb, p.ambient_top.rgb, sqrt(clamp(h, 0.0, 1.0))) * open;
				if (p.flash.w > 0.0) {
					vec3 apart = (at - p.flash.xyz) / 1100.0;
					source += vec3(0.75, 0.82, 1.0) * p.flash.w * exp(-dot(apart, apart));
				}
				float through = exp(-d * dt);
				float gain = seen * (1.0 - through);
				light += source * gain;
				distance_sum += t * gain;
				distance_weight += gain;
				seen *= through;
				if (seen < 0.01) {
					seen = 0.0;
					break;
				}
			} else if (++empty > 5) {
				coarse = true;
			}
			t += dt;
		}
	}

	float distance_to_cloud = distance_weight > 0.0 ? distance_sum / distance_weight : min(scene, p.layer.w);
	// Far clouds sink into whatever sky is behind them.
	float haze = distance_to_cloud / p.drift.w;
	float clear_air = exp(-haze * haze) * (1.0 - smoothstep(0.8, 1.0, distance_to_cloud / p.layer.w));
	light *= clear_air;
	seen = mix(1.0, seen, clear_air);

	imageStore(out_light, texel, vec4(light, seen));
	// Negative where something stands in front of the whole layer.
	imageStore(out_distance, texel, vec4(part.x < part.y ? distance_to_cloud : -distance_to_cloud, scene, 0.0, 0.0));
}
