shader_type spatial;
render_mode unshaded, cull_disabled, fog_disabled, depth_draw_never;
#include "light.gdshaderinc"

varying vec3 ray;

void vertex() {
	ray = VERTEX;
	POSITION = PROJECTION_MATRIX * vec4(mat3(VIEW_MATRIX) * VERTEX, 1.0);
}

void fragment() {
	vec3 d = normalize(ray);
	float h = smoothstep(-0.08, 0.54, d.y);
	vec3 gold = vec3(1.0, 0.83, 0.50);
	vec3 dusk = mix(gold, vec3(1.0, 0.51, 0.39), smoothstep(0.0, 0.18, d.y));
	dusk = mix(dusk, vec3(0.28, 0.21, 0.38), smoothstep(0.12, 0.436, d.y));
	vec3 noon = mix(vec3(0.99, 0.89, 0.73), vec3(0.20, 0.48, 0.72), h);
	vec3 dark = mix(vec3(0.41, 0.28, 0.49), vec3(0.035, 0.069, 0.18), smoothstep(-0.08, 0.38, d.y));
	vec3 col = mix(mix(dusk, noon, daylight), dark, night);
	// Sparse stars stay fixed in world space as the camera turns.
	vec2 uv = d.xy / max(-d.z, 0.001) * 42.0;
	float id = hash21(floor(uv));
	float star = 1.0 - smoothstep(0.006, 0.047, length(fract(uv) - 0.5));
	col += step(0.93, id) * star * smoothstep(0.16, 0.33, d.y) * (0.47 + 0.75 * night) * (1.0 - daylight);
	float r = length(d - sun_dir);
	float radius = mix(0.109, 0.065, daylight);
	float halo = 0.67 * exp(-4.3 * r) + 0.57 * exp(-21.0 * abs(r - radius));
	col = mix(col, vec3(1.0, 0.86, 0.49), halo * (1.0 - night) * (1.0 - 0.6 * daylight));
	vec3 disk = mix(vec3(1.0, 0.82, 0.38), vec3(1.0, 1.0, 0.90), smoothstep(-radius, radius, d.y - sun_dir.y));
	col = mix(col, disk, 1.0 - smoothstep(radius - 0.001, radius + 0.001, r));
	vec3 moon = normalize(vec3(-0.15, 0.236, -1.0));
	float md = length(d - moon);
	float crescent = 1.0 - smoothstep(0.052,0.054,md);
	crescent *= smoothstep(0.05,0.052,length(d - normalize(moon + vec3(0.026,0.015,0.0))));
	col += night * (crescent * vec3(0.95,0.85,0.63) + exp(-10.0*md)*vec3(0.18,0.22,0.28));
	ALBEDO = display_color(col);
}
