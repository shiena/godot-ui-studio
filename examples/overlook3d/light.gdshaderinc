// Colors are specified in display space to keep the illustrated palette predictable.
uniform vec3 sun_dir;
uniform float daylight;
uniform float night;
uniform float mist;
uniform float breeze;

vec3 display_color(vec3 rgb) {
	return OUTPUT_IS_SRGB ? rgb : pow(max(rgb, vec3(0.0)), vec3(2.2));
}

float hash21(vec2 p) {
	vec3 a = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
	a += dot(a, a.yzx + 33.33);
	return fract((a.x + a.y) * a.z);
}

float noise2(vec2 p) {
	vec2 cell = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash21(cell), hash21(cell + vec2(1,0)), f.x),
			   mix(hash21(cell + vec2(0,1)), hash21(cell + vec2(1)), f.x), f.y);
}
