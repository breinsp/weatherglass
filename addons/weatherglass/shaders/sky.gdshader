shader_type sky;

// Sky with sun, moon and stars. The clouds are not in here: weatherglass_effect.gd draws them. Only the light
// that the sky gives to the scene knows about them. The Weatherglass node sets everything.
// The air is the same as in weatherglass_atmosphere.gd. Lengths are in kilometers.

// Of the camera. From high up the horizon lies lower, and there is less air in front of it.
uniform float altitude = 0.0;
uniform vec3 sun_direction = vec3(0.4, 0.7, -0.5);
uniform float sun_energy = 1.7;
uniform vec3 moon_direction = vec3(-0.4, -0.7, 0.5);
uniform vec3 moon_light = vec3(0.0);
uniform vec3 night_glow = vec3(0.0015, 0.0025, 0.006);
uniform float stars = 1.0;
uniform mat3 star_turn = mat3(1.0);
uniform vec3 ground = vec3(0.1);
// What the clouds look like from below, and how much of the sky they hide.
uniform vec3 cloud_light = vec3(0.5);
uniform float overcast = 0.0;

const float PLANET = 6360.0;
const float TOP = 60.0;
const vec3 RAYLEIGH = vec3(5.8e-3, 13.5e-3, 33.1e-3);
const float MIE = 4.0e-3;
const vec3 OZONE = vec3(1.2e-3, 3.5e-3, 0.16e-3);

float air_mass(float height, float up, float scale) {
	float x = PLANET / scale;
	float h = height / scale;
	float c = sqrt(x + h);
	if (up >= 0.0) {
		return scale * c / (c * up + 1.0) * exp(-h);
	}
	float x0 = sqrt(1.0 - up * up) * (x + h);
	return scale * (2.0 * sqrt(x0) * exp(min(x - x0, 60.0)) - c / (1.0 - c * up) * exp(-h));
}

vec3 sunlight(float height, float up) {
	float r = min(air_mass(height, up, 8.0), 1e5);
	float m = min(air_mass(height, up, 1.2), 1e5);
	return exp(-(RAYLEIGH + OZONE) * r - MIE * 1.1 * m);
}

float henyey_greenstein(float c, float g) {
	return (1.0 - g * g) / (4.0 * PI * pow(1.0 + g * g - 2.0 * g * c, 1.5));
}

// How far below the middle the horizon lies.
float horizon() {
	return sqrt(2.0 * altitude / PLANET);
}

vec3 atmosphere(vec3 dir, vec3 sun, out vec3 through) {
	const int STEPS = 10;
	float up = max(dir.y, -horizon());
	float len = -PLANET * up + sqrt(PLANET * PLANET * up * up + 2.0 * PLANET * (TOP - altitude));
	float c = dot(dir, sun);
	float rayleigh_phase = 3.0 / (16.0 * PI) * (1.0 + c * c) + 0.035;
	float mie_phase = henyey_greenstein(c, 0.76) + 0.035;
	vec3 light = vec3(0.0);
	vec3 depth = vec3(0.0);
	float from = 0.0;
	for (int i = 0; i < STEPS; i++) {
		float share = float(i + 1) / float(STEPS);
		float to = len * share * share;
		float t = (from + to) * 0.5;
		float part = to - from;
		from = to;
		float height = altitude + t * up + t * t * (1.0 - up * up) / (2.0 * PLANET);
		float sun_up = clamp((sun.y * PLANET + t * c) / (PLANET + height), -1.0, 1.0);
		float r = exp(-height / 8.0) * part;
		float m = exp(-height / 1.2) * part;
		vec3 here = (RAYLEIGH + OZONE) * r + MIE * 1.1 * m;
		// A part of what the air takes out of the sunlight comes back from all sides. That keeps the horizon white.
		vec3 lit = sunlight(height, sun_up);
		lit += (1.0 - lit) * 0.45 * smoothstep(0.05, 0.4, sun_up);
		light += lit * exp(-depth - here * 0.5) * (RAYLEIGH * r * rayleigh_phase + MIE * m * mie_phase);
		depth += here;
	}
	through = exp(-depth);
	return light * PI;
}

vec3 hash(vec3 v) {
	uvec3 u = uvec3(ivec3(v)) * 1664525u + uvec3(1013904223u);
	u.x += u.y * u.z; u.y += u.z * u.x; u.z += u.x * u.y;
	u ^= u >> uvec3(16u);
	u.x += u.y * u.z; u.y += u.z * u.x; u.z += u.x * u.y;
	return vec3(u & uvec3(0xFFFFu)) / 65535.0;
}

vec3 star_field(vec3 dir) {
	// Cells on the faces of a cube, with at most one star in each.
	vec3 a = abs(dir);
	float face = a.x > a.y && a.x > a.z ? (dir.x > 0.0 ? 0.0 : 1.0) : a.y > a.z ? (dir.y > 0.0 ? 2.0 : 3.0) : (dir.z > 0.0 ? 4.0 : 5.0);
	vec2 uv = face < 2.0 ? dir.yz / a.x : face < 4.0 ? dir.xz / a.y : dir.xy / a.z;
	vec2 at = (uv + 1.0) * 90.0;
	vec3 h = hash(vec3(floor(at), face));
	vec3 k = hash(vec3(floor(at), face + 10.0));
	if (h.z < 0.72) {
		return vec3(0.0);
	}
	vec2 d = fract(at) - (0.2 + 0.6 * h.xy);
	float magnitude = pow(k.x, 7.0) + 0.035;
	float spot = smoothstep(0.16, 0.0, length(d));
	return mix(vec3(1.0, 0.82, 0.65), vec3(0.7, 0.82, 1.0), k.y) * spot * magnitude;
}

void sky() {
	vec3 through;
	vec3 color = atmosphere(EYEDIR, sun_direction, through) * sun_energy + night_glow * (1.0 + 1.5 * (1.0 - max(EYEDIR.y, 0.0)));

	float to_moon = dot(EYEDIR, moon_direction);
	color += moon_light * (pow(max(to_moon, 0.0), 400.0) * 0.4 + pow(max(to_moon, 0.0), 12.0) * 0.05);
	if (!AT_CUBEMAP_PASS && EYEDIR.y > -horizon() - 0.02) {
		float above = smoothstep(-0.005, 0.01, EYEDIR.y + horizon());
		float to_sun = dot(EYEDIR, sun_direction);
		color += sunlight(altitude, sun_direction.y) * sun_energy * smoothstep(0.999955, 0.999975, to_sun) * 60.0 * above;
		// The moon, with a hint of its dark seas.
		float disc = smoothstep(0.99994, 0.99996, to_moon);
		if (disc > 0.0) {
			vec3 side = normalize(cross(moon_direction, vec3(0.0, 1.0, 0.1)));
			vec2 on = vec2(dot(EYEDIR, side), dot(EYEDIR, cross(side, moon_direction))) * 100.0;
			float seas = smoothstep(0.5, 0.2, length(on - vec2(0.3, 0.25))) + smoothstep(0.35, 0.1, length(on + vec2(0.35, -0.2)));
			color = mix(color, moon_light * (4.5 - 1.7 * min(seas, 1.0)) * through + color * 0.3, disc * above);
		} else if (stars > 0.0) {
			color += star_field(star_turn * EYEDIR) * stars * through * above;
		}
	}
	if (AT_CUBEMAP_PASS) {
		color = mix(color, cloud_light, overcast);
	}
	COLOR = mix(color, ground, smoothstep(0.0, -0.08, EYEDIR.y + horizon()));
}
