shader_type spatial;

uniform float wetness = 0.0;
uniform float snow = 0.0;
varying vec3 at;

float hash(vec2 v) {
	return fract(sin(dot(v, vec2(127.1, 311.7))) * 43758.5453);
}

float noise(vec2 v) {
	vec2 c = floor(v);
	vec2 f = fract(v);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(c), hash(c + vec2(1, 0)), f.x), mix(hash(c + vec2(0, 1)), hash(c + vec2(1, 1)), f.x), f.y);
}

void vertex() {
	at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 n = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	float patches = noise(at.xz * 0.004) * 0.6 + noise(at.xz * 0.03) * 0.4;
	vec3 grass = mix(vec3(0.07, 0.115, 0.03), vec3(0.16, 0.165, 0.06), patches);
	vec3 rock = vec3(0.19, 0.175, 0.16) * (0.8 + 0.4 * noise(at.xz * 0.02 + at.y * 0.03));
	vec3 ground = mix(grass, rock, smoothstep(0.88, 0.72, n.y + (patches - 0.5) * 0.1));
	float white = max(smoothstep(1500.0, 1900.0, at.y + patches * 300.0), snow) * smoothstep(0.5, 0.75, n.y);
	ALBEDO = mix(ground * (1.0 - 0.45 * wetness), vec3(0.78, 0.81, 0.85), white);
	ROUGHNESS = mix(0.95, 0.35, wetness * (1.0 - white));
	SPECULAR = 0.3;
}
