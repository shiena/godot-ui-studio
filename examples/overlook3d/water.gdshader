shader_type spatial;
render_mode unshaded, cull_disabled, fog_disabled;
#include "light.gdshaderinc"

uniform sampler2D mirror : filter_linear, repeat_disable;
uniform float reflection;
uniform float wind_clock;
varying vec3 point;

void vertex() {
	point = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 p = point.xz;
	float phase = wind_clock * 0.52;
	float wave = noise2(p * vec2(0.19, 1.7) + phase) - 0.50;
	float ripple = noise2(p * vec2(0.41, 3.5) - phase) - 0.50;
	vec2 offset = vec2(ripple * 0.010, wave * 0.062 + ripple * 0.024);
	vec3 view_dir = normalize(point - CAMERA_POSITION_WORLD);
	vec2 reflected_uv = vec2(SCREEN_UV.x, 1.0 - SCREEN_UV.y) + offset;
	vec3 scene = texture(mirror, reflected_uv).rgb;
	if (!OUTPUT_IS_SRGB) { scene = pow(max(scene,vec3(0.0)),vec3(0.4545)); }
	float distance_fade = smoothstep(22.0, 162.0, -p.y);
	vec3 lake = mix(vec3(0.40, 0.19, 0.35), vec3(1.0, 0.68, 0.42), distance_fade);
	lake = mix(lake, vec3(0.24,0.49,0.62), daylight);
	lake = mix(lake, vec3(0.065,0.094,0.21), night);
	vec3 color = mix(lake, scene * 0.86 + lake * 0.14, reflection * 0.76);
	float dx = abs(view_dir.x - sun_dir.x + wave * 0.055);
	float streak = 1.0 - smoothstep(0.0, 0.15 + ripple * 0.19, dx);
	float spark = smoothstep(0.22,0.31,wave + ripple * 0.4);
	float glint = (streak * 0.69 + spark * smoothstep(0.0,0.4,streak)) * reflection;
	color = mix(color, vec3(1.0,0.89,0.51), clamp(glint,0.0,1.0) * (1.0-night) * (1.0-daylight*0.68));
	color += spark * vec3(0.086,0.055,0.047) * reflection * (1.0 - night);
	color += vec3(0.49,0.56,0.78) * night * reflection * (0.28 + spark) * (1.0 - smoothstep(0.0,0.094,abs(view_dir.x + 0.146 + wave*0.045)));
	ALBEDO = display_color(color);
}
