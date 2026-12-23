#[compute]
#version 450

// Where clouds are, seen from above: r = how likely a cloud is, g = how tall it grows.
#include "noise.glslinc"

layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
layout(rgba8, set = 0, binding = 0) uniform restrict writeonly image2D result;

void main() {
	ivec2 texel = ivec2(gl_GlobalInvocationID.xy);
	vec2 flat_at = (vec2(texel) + 0.5) / vec2(imageSize(result));
	vec3 at = vec3(flat_at, 0.37);

	// Spread so that about as much of the map lies above 1 - x as x says. That makes coverage a share of the sky.
	float likely = perlin_fbm(at, 9, 5, 100) * 0.75 + (worley_fbm(at, 20, 110) - 0.5) * 0.5;
	likely = 1.0 / (1.0 + exp(-likely * 5.5));
	float tall = clamp(perlin_fbm(at, 8, 3, 120) * 0.9 + 0.5, 0.0, 1.0);
	imageStore(result, texel, vec4(likely, tall, 0.0, 1.0));
}
