shader_type spatial;
render_mode unshaded, skip_vertex_transform, cull_disabled, shadows_disabled, fog_disabled, depth_draw_never;

// Rain or snow in a box around the camera. Nothing is simulated: every drop finds its place from its
// number and from how far all of them have fallen, and comes in again on the other side of the box.

uniform vec3 fallen;      // meters, wrapped to the box
uniform vec3 velocity;
uniform vec3 light_color;
uniform float box = 24.0;
uniform float snow = 0.0;
uniform float sway = 0.0; // seconds, wrapped to 2 pi
// Height of the highest roof or ground, for a square around the camera that wraps like a tile.
uniform sampler2D shelter : filter_nearest, repeat_enable;
uniform float shelter_width = 32.0;

varying float strength;

vec3 hash(uint n) {
	uvec3 u = uvec3(n, n * 7919u, n * 104729u) * 1664525u + uvec3(1013904223u);
	u.x += u.y * u.z; u.y += u.z * u.x; u.z += u.x * u.y;
	u ^= u >> uvec3(16u);
	u.x += u.y * u.z; u.y += u.z * u.x; u.z += u.x * u.y;
	return vec3(u & uvec3(0xFFFFu)) / 65535.0;
}

void vertex() {
	vec3 dice = hash(uint(INSTANCE_ID));
	vec3 at = dice * box + fallen;
	at.xz += snow * 0.35 * vec2(sin(sway + dice.y * 40.0), cos(sway + dice.x * 40.0));
	vec3 off = mod(at - CAMERA_POSITION_WORLD + box * 0.5, box) - box * 0.5;
	at = CAMERA_POSITION_WORLD + off;

	float apart = length(off);
	strength = smoothstep(box * 0.5, box * 0.3, apart) * smoothstep(0.4, 1.5, apart);
	float roof = textureLod(shelter, at.xz / shelter_width, 0.0).r;
	if (at.y < roof) {
		strength = 0.0;
	}

	vec3 along = normalize(velocity);
	vec3 side = normalize(cross(along, off));
	// A drop is a streak as long as it falls in a fiftieth of a second. Never thinner than about a pixel,
	// but fainter instead.
	// abs: with Forward+ and Mobile the picture is upside down on its way, and the entry negative.
	float pixel = apart * 2.0 / (abs(PROJECTION_MATRIX[1][1]) * VIEWPORT_SIZE.y);
	float real_width = mix(0.0025, 0.011, snow);
	float width = max(real_width, pixel * 0.7);
	strength *= mix(sqrt(real_width / width), real_width / width, snow);
	float len = mix(length(velocity) * 0.02, width, snow);
	if (snow > 0.5) {
		along = normalize(cross(side, off));
	}
	vec3 world = at + side * VERTEX.x * 2.0 * width + along * VERTEX.y * 2.0 * len;
	VERTEX = (VIEW_MATRIX * vec4(strength > 0.0 ? world : at, 1.0)).xyz;
	if (strength <= 0.0) {
		VERTEX = vec3(0.0, 0.0, 1.0);
	}
}

void fragment() {
	// With MSAA a pixel that a drop only touches reads UV at its center, outside of the drop, where the shape would be
	// negative and the drop take light away: black dots.
	vec2 at = clamp(UV * 2.0 - 1.0, -1.0, 1.0);
	float shape = mix((1.0 - at.x * at.x) * (1.0 - at.y * at.y), smoothstep(1.0, 0.3, length(at)), step(0.5, snow));
	ALBEDO = light_color;
	ALPHA = shape * strength * mix(0.32, 0.9, snow);
}
