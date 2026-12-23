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
layout(set = 0, binding = 5) uniform sampler2D rays_tex;
layout(location = 0) out vec4 result;

#include "sunlight.glslinc"

float sunlight(vec3 at) {
	return p.shadow.w > 0.0 ? mix(1.0, clouds_let_through(at), p.shadow.w) : 1.0;
}

// The god rays at this pixel, from the texels that saw about the same distance.
vec2 rays(vec2 uv, float scene) {
	ivec2 size = textureSize(rays_tex, 0);
	vec2 at = uv * vec2(size) - 0.5;
	ivec2 corner = ivec2(floor(at));
	vec2 f = at - vec2(corner);
	vec2 sum = vec2(0.0);
	float weights = 0.0;
	for (int i = 0; i < 4; i++) {
		ivec2 o = ivec2(i & 1, i >> 1);
		vec3 r = texelFetch(rays_tex, clamp(corner + o, ivec2(0), size - 1), 0).rgb;
		vec2 b = mix(1.0 - f, f, vec2(o));
		float w = (b.x * b.y + 1e-3) / (0.05 + abs(r.b - scene) / scene);
		sum += r.rg * w;
		weights += w;
	}
	return sum / weights;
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
	// The sun is so bright that the last few percent would show its disc through any cloud.
	cloud.a = max(cloud.a - 0.04, 0.0) / 0.96;
	float cloud_distance = distance_sum / weights;

	float toward_sun = max(dot(dir, p.sun_dir.xyz), 0.0);
	vec3 fog_light = p.fog_color.rgb + p.sun_color.rgb * p.fog.w * (pow(toward_sun, 6.0) * 0.25 + pow(toward_sun, 40.0) * 0.5);

	float depth_all = haze(min(scene, 150000.0), dir.y);
	// Air in the shade of a cloud glows less, and the light between the shades stands out.
	float shade = 0.0;
	vec3 beams = vec3(0.0);
	if (p.rays.x + p.rays.y > 0.0) {
		vec2 r = rays(uv, min(scene, 60000.0));
		float air = 1.0 - exp(-depth_all);
		shade = (1.0 - r.x) * min(p.rays.x * 0.4, 0.8);
		fog_light *= 1.0 - shade;
		float cloudy = p.ambient_bottom.w * 0.8;
		// Thicker than the air really is, or nobody would see them on a clear day.
		float dust = 1.0 - exp(-depth_all * 5.0);
		beams = p.sun_color.rgb * (r.x * r.x * p.rays.x * cloudy * dust * (0.08 + 1.5 * pow(toward_sun, 4.0))
			// Most where some of the light is cut off: an open sky has its glow already.
			+ r.y * (1.1 - r.y) * p.rays.y * (0.12 + 0.88 * dust) * 1.8 * pow(toward_sun, 8.0));
	}

	float keep = 1.0;
	vec3 add = vec3(0.0);
	if (scene < NO_HIT) {
		keep = sunlight(p.cam_pos.xyz + dir * scene) * (1.0 + p.fog_color.w);
	}
	// The sky has the haze of a clear day already.
	float depth_front = haze(min(cloud_distance, scene), dir.y);
	if (scene >= NO_HIT) {
		keep *= 1.0 - shade * (1.0 - exp(-depth_all));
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
	result = vec4(add + beams, keep);
}
