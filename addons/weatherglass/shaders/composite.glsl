#[vertex]
#version 450

void main() {
	gl_Position = vec4(vec2(gl_VertexIndex & 1, gl_VertexIndex >> 1) * 4.0 - 1.0, 0.0, 1.0);
}

#[fragment]
#version 450

// Puts clouds, their shadows and the fog into the picture, at full resolution. All of them only take light
// away or add some, so blending does it: picture = picture * alpha + rgb. That also works with MSAA.
#include "params.glslinc"

layout(set = 0, binding = 1) uniform sampler2D light_tex;
layout(set = 0, binding = 2) uniform sampler2D distance_tex;
layout(set = 0, binding = 3) uniform sampler2D shadow_tex;
layout(set = 0, binding = 4) uniform sampler2D scene_depth;
layout(location = 0) out vec4 result;

float sunlight(vec3 at) {
	float strength = p.shadow.w;
	if (strength <= 0.0 || at.y >= p.layer.y) {
		return 1.0;
	}
	vec2 xz = at.xz + p.sun_dir.xz / max(p.sun_dir.y, 0.08) * (p.layer.x - at.y);
	vec2 uv = (xz - p.shadow.xy) / p.shadow.z + 0.5;
	vec2 border = abs(uv - 0.5) * 2.0;
	// Beyond the map, the shade that this weather has on average.
	float inside = 1.0 - smoothstep(0.8, 1.0, max(border.x, border.y));
	float through = mix(1.0 - p.ambient_bottom.w * 0.8, textureLod(shadow_tex, uv, 0.0).r, inside);
	// A mountain in the clouds has only a part of them above it.
	float above = clamp((p.layer.y - at.y) / (p.layer.y - p.layer.x), 0.0, 1.0);
	return mix(1.0, pow(max(through, 1e-4), above), strength);
}

// How much haze lies on the first t meters of a ray. It gets thinner with height, so this can be solved.
float haze(float t, float dir_y) {
	float start = p.fog.x * exp(clamp(-(p.cam_pos.y - p.fog.z) * p.fog.y, -40.0, 3.0));
	float k = dir_y * p.fog.y;
	float x = k * t;
	return abs(x) < 1e-3 ? start * t : start * (1.0 - exp(-clamp(x, -30.0, 80.0))) / k;
}

void main() {
	ivec2 texel = ivec2(gl_FragCoord.xy);
	vec2 uv = gl_FragCoord.xy / p.sizes.xy;
	vec3 ray = view_ray(uv);
	vec3 dir = normalize(to_world(ray));
	float scene = depth_to_distance(texelFetch(scene_depth, texel, 0).r, ray);

	// Bilinear, but only from cloud texels that saw about the same distance.
	ivec2 cloud_size = ivec2(p.sizes.zw);
	vec2 at = uv * p.sizes.zw - 0.5;
	ivec2 corner = ivec2(floor(at));
	vec2 f = at - vec2(corner);
	vec4 sum = vec4(0.0);
	float distance_sum = 0.0;
	float weights = 0.0;
	float near_scene = min(scene, p.layer.w);
	for (int i = 0; i < 4; i++) {
		ivec2 o = ivec2(i & 1, i >> 1);
		ivec2 c = clamp(corner + o, ivec2(0), cloud_size - 1);
		vec2 d = abs(texelFetch(distance_tex, c, 0).rg);
		// A cloud behind this pixel, which the texel could see past an edge. Where both saw the same thing, its
		// clouds are in front, even if this frame's one sample missed them and only the average has them.
		vec4 l = d.r > scene && d.g > scene * 1.1 ? vec4(0.0, 0.0, 0.0, 1.0) : texelFetch(light_tex, c, 0);
		vec2 b = mix(1.0 - f, f, vec2(o));
		float apart = abs(min(d.g, p.layer.w) - near_scene) / near_scene;
		float w = (b.x * b.y + 1e-3) / (0.02 + apart);
		sum += l * w;
		distance_sum += min(d.r, scene) * w;
		weights += w;
	}
	vec4 cloud = sum / weights;
	float cloud_distance = distance_sum / weights;

	float toward_sun = max(dot(dir, p.sun_dir.xyz), 0.0);
	vec3 fog_light = p.fog_color.rgb + p.sun_color.rgb * p.fog.w * (pow(toward_sun, 6.0) * 0.25 + pow(toward_sun, 40.0) * 0.5);

	float keep = 1.0;
	vec3 add = vec3(0.0);
	if (scene < NO_HIT) {
		keep = sunlight(p.cam_pos.xyz + dir * scene) * (1.0 + p.fog_color.w);
	}
	// The sky has the haze of a clear day already.
	float depth_all = haze(min(scene, 150000.0), dir.y);
	float depth_front = haze(min(cloud_distance, scene), dir.y);
	if (scene >= NO_HIT) {
		float clear_day = 3.0 / 60000.0 / max(p.fog.x, 1e-9);
		depth_all *= clamp(1.0 - clear_day, 0.0, 1.0);
		depth_front = min(depth_front, depth_all);
	}
	float behind = exp(-max(depth_all - depth_front, 0.0));
	float front = exp(-depth_front);
	keep *= behind;
	add = add * behind + fog_light * (1.0 - behind);
	keep *= cloud.a;
	add = add * cloud.a + cloud.rgb;
	keep *= front;
	add = add * front + fog_light * (1.0 - front);
	result = vec4(add, keep);
}
