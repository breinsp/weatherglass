#[compute]
#version 450

// The small wisps that are cut out of the edges.
#include "noise.glslinc"

layout(local_size_x = 4, local_size_y = 4, local_size_z = 4) in;
layout(rgba8, set = 0, binding = 0) uniform restrict writeonly image3D result;

void main() {
	ivec3 texel = ivec3(gl_GlobalInvocationID);
	vec3 at = (vec3(texel) + 0.5) / vec3(imageSize(result));
	imageStore(result, texel, vec4(
		spread(worley_fbm(at, 2, 60)), spread(worley_fbm(at, 4, 70)), spread(worley_fbm(at, 8, 80)), 1.0));
}
