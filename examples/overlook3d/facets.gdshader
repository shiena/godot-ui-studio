shader_type spatial;
render_mode ambient_light_disabled, specular_disabled, cull_disabled, fog_disabled;
#include "light.gdshaderinc"

uniform bool forest = false;
uniform float wind_clock;
uniform bool cloud = false;
uniform bool bird = false;
varying vec3 world_pos;
varying vec3 face;

void vertex() {
	vec3 p = VERTEX;
	if (bird) {
		float phase = TIME * 5.0 + MODEL_MATRIX[3].z;
		p.y += abs(p.x) * sin(phase) * 0.43;
	}
	if (forest) {
		// Gust fronts travel across the valley. Each crown lags its neighbors slightly.
		vec2 origin = MODEL_MATRIX[3].xz;
		float lag = hash21(origin) * 6.283;
		float phase = wind_clock - dot(origin, vec2(0.31, 0.12));
		float gust = 0.54 + 0.34 * sin(phase) + 0.12 * sin(phase * 1.87 + lag);
		float h = clamp(p.y, 0.0, 1.0);
		float bend = h * h * breeze * (0.059 * gust + 0.011 * sin(phase * 1.55 + lag - h));
		// Rotate world wind into the randomly oriented, non-uniformly scaled tree.
		vec3 axis = vec3(0.94, 0.0, 0.342);
		float height = length(MODEL_MATRIX[1].xyz);
		float width = length(MODEL_MATRIX[0].xyz);
		vec3 local = (axis * mat3(MODEL_MATRIX)) / width;
		float branch = smoothstep(0.034, 0.27 - h * 0.17, length(p.xz)) * smoothstep(0.0, 0.10, h);
		float flutter = sin(phase * 3.7 + h * 24.0 + lag + p.z * 2.0)
			+ 0.46 * sin(phase * 5.2 + p.x * 8.0 + lag);
		float sway = breeze * branch * (0.28 + 0.72 * gust);
		p += local * (bend * height / width + sway * 0.044 * flutter);
		p.y += sway * 0.017 * flutter - 0.48 * bend * bend;
	}
	world_pos = (MODEL_MATRIX * vec4(p, 1.0)).xyz;
	face = normalize(MODEL_NORMAL_MATRIX * NORMAL);
	VERTEX = p;
}

void fragment() {
	if (world_pos.y < -0.04) { discard; }
	// Distance selects the ridge palette. Sharp normal changes keep the facets readable.
	float dist = max(0.0, -world_pos.z);
	vec3 n = normalize(face);
	float sunward = dot(n, normalize(vec3(sun_dir.x - 0.72, 0.48 + sun_dir.y, -0.37)));
	float light = smoothstep(-0.2, 0.85, sunward);
	float fade = pow(clamp((dist - 25.0) / 360.0, 0.0, 1.0), 0.82);
	fade = clamp(fade * (0.48 + mist * 1.1), 0.0, 1.0);
	float warmth = (1.0 - daylight) * (1.0 - night);
	vec3 base = COLOR.rgb;
	vec3 col = base * mix(0.69, 1.07, light);
	col += vec3(0.18, 0.08, 0.023) * light * warmth * (forest ? 0.12 : 0.38);
	col = mix(col, col * vec3(1.20, 1.54, 1.38) + vec3(0.05, 0.10, 0.085) * light, daylight);
	col = mix(col, col * vec3(0.36, 0.44, 0.72), night);
	vec3 haze = mix(vec3(0.61, 0.24, 0.37), vec3(1.0, 0.56, 0.36), fade);
	haze += (light - 0.40) * vec3(0.15, 0.10, 0.045);
	haze = mix(haze, vec3(0.42, 0.60, 0.74) + (light - 0.32) * 0.21, daylight);
	haze = mix(haze, vec3(0.13, 0.18, 0.36) + light * 0.075, night);
	col = mix(col, haze, pow(fade, 0.92));
	if (forest) {
		vec3 pine = mix(vec3(0.048,0.077,0.14),vec3(0.25,0.126,0.221),smoothstep(16.0,91.0,dist));
		pine += vec3(0.13,0.20,0.16) * daylight;
		col = mix(pine * (1.0 - night*0.48), col, 0.36);
		col += vec3(0.103,0.047,0.041) * light * warmth * smoothstep(0.12,0.29,base.b);
	}
	if (cloud) {
		float top = abs(n.y);
		col = mix(vec3(1.0,0.79,0.58), vec3(0.87,0.49,0.48), 0.2 + 0.67 * top);
		col = mix(col, vec3(0.79,0.86,0.94) + top * 0.05, daylight);
		col = mix(col, vec3(0.19,0.18,0.351) + top * 0.07, night);
		col += vec3(0.19,0.16,0.08) * pow(max(0.0,dot(normalize(world_pos),sun_dir)),20.0) * warmth;
	} else if (!bird && base.r > 0.90) {
		col = mix(vec3(1.0, 0.68, 0.24), vec3(1.0, 0.91, 0.54), light);
	} else if (bird) {
		col = mix(vec3(0.16,0.10,0.17), vec3(0.95,0.55,0.39), light * 0.085);
	}
	ALBEDO = display_color(col);
}

void light() {
	// Keep the silhouettes legible when the late sun falls behind the mountains.
	float contrast = (cloud || bird || ALBEDO.r > 0.90) ? 0.0 : (1.0 - night) * 0.18;
	DIFFUSE_LIGHT += vec3(1.0) * mix(1.0 - contrast, 1.0, ATTENUATION);
}
