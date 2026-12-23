#[compute]
#version 450

// A map of how much sunlight gets through the clouds, around the camera, at the height of their base.
#include "params.glslinc"

layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
layout(set = 0, binding = 1) uniform sampler3D shape_tex;
layout(set = 0, binding = 2) uniform sampler3D detail_tex;
layout(set = 0, binding = 3) uniform sampler2D weather_tex;
layout(r16f, set = 0, binding = 4) uniform restrict writeonly image2D result;

#include "clouds.glslinc"

void main() {
	ivec2 texel = ivec2(gl_GlobalInvocationID.xy);
	vec2 uv = (vec2(texel) + 0.5) / vec2(imageSize(result));
	vec2 xz = p.shadow.xy + (uv - 0.5) * p.shadow.z;
	const int STEPS = 14;
	vec3 step_dir = p.sun_dir.xyz / max(p.sun_dir.y, 0.08);
	float rise = (p.layer.y - p.layer.x) / float(STEPS);
	float sum = 0.0;
	for (int i = 0; i < STEPS; i++) {
		float up = (float(i) + 0.5) * rise;
		sum += cloud_density(vec3(xz.x, p.layer.x, xz.y) + step_dir * up, false, 0.0);
	}
	imageStore(result, texel, vec4(exp(-sum * rise * length(step_dir))));
}
