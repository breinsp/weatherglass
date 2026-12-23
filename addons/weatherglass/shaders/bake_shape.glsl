#[compute]
#version 450

// The big shapes: r = Perlin noise with Worley billows, gba = Worley noise at rising frequencies.
#include "noise.glslinc"

layout(local_size_x = 4, local_size_y = 4, local_size_z = 4) in;
layout(rgba8, set = 0, binding = 0) uniform restrict writeonly image3D result;

void main() {
	ivec3 texel = ivec3(gl_GlobalInvocationID);
	vec3 at = (vec3(texel) + 0.5) / vec3(imageSize(result));

	float soft = clamp(perlin_fbm(at, 4, 6, 1) * 0.5 + 0.5, 0.0, 1.0);
	float billows = worley_fbm(at, 4, 20);
	float shape = clamp(remap(remap(soft, 0.0, 1.0, billows, 1.0), 0.53, 0.91, 0.0, 1.0), 0.0, 1.0);

	imageStore(result, texel, vec4(
		shape, spread(worley_fbm(at, 8, 30)), spread(worley_fbm(at, 16, 40)), spread(worley_fbm(at, 26, 50))));
}
