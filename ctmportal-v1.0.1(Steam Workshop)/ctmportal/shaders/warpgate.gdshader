shader_type spatial;

/*
    Warp Gate energy surface — CrypticTM
    Concentric distorted rings + outward pulse from the core.
*/

render_mode unshaded, blend_add, cull_disabled, depth_draw_opaque;

uniform sampler2D portal_texture : source_color, hint_default_white;
uniform float flow_speed : hint_range(0.0, 3.0) = 0.55;
uniform float glitch_strength : hint_range(0.0, 0.15) = 0.035;
uniform float scanline_strength : hint_range(0.0, 1.0) = 0.18;
uniform float emission_strength : hint_range(0.0, 10.0) = 3.2;
uniform vec4 energy_color : source_color = vec4(1.0, 0.85, 0.25, 1.0);
uniform float ring_density : hint_range(2.0, 24.0) = 9.0;
uniform float wave_amp : hint_range(0.0, 0.4) = 0.12;
uniform float core_softness : hint_range(0.05, 0.6) = 0.22;
uniform float use_texture : hint_range(0.0, 1.0) = 0.25;
// Outward pulse from the middle of the portal
uniform float pulse_strength : hint_range(0.0, 1.5) = 0.55;
uniform float pulse_speed : hint_range(0.2, 4.0) = 1.35;

void fragment() {
	vec2 uv = UV;
	vec2 centered = uv - vec2(0.5);
	float rad = length(centered);
	float ang = atan(centered.y, centered.x);

	float t = TIME * flow_speed;

	float glitch = sin(uv.y * 140.0 + TIME * 9.0) * glitch_strength;
	vec2 guv = uv + vec2(glitch, 0.0);

	// Outward pulse: rings expand from center and fade
	float pulse_t = TIME * pulse_speed;
	float pulse_wave = fract(rad * 1.8 - pulse_t);
	float pulse_ring = 1.0 - abs(pulse_wave * 2.0 - 1.0);
	pulse_ring = pow(pulse_ring, 3.0);
	float pulse = pulse_ring * pulse_strength * (1.0 - smoothstep(0.15, 0.75, rad));
	float pulse2 = pow(1.0 - abs(fract(rad * 1.1 - pulse_t * 0.55) * 2.0 - 1.0), 4.0);
	pulse2 *= pulse_strength * 0.45 * (1.0 - smoothstep(0.0, 0.85, rad));

	float wave = sin(ang * 6.0 + t * 2.4) * wave_amp
		+ sin(ang * 13.0 - t * 1.7) * (wave_amp * 0.45);
	float r = rad + wave;
	float bands = abs(sin(r * ring_density * 3.14159 - t * 3.0));
	bands = pow(bands, 2.2);
	float outer = smoothstep(0.72, 0.28, rad);
	float core = 1.0 - smoothstep(0.0, core_softness, rad);
	float energy = bands * outer + core * 0.5 + pulse + pulse2;

	float streaks = pow(abs(sin((guv.y + t * 0.15) * 55.0)), 8.0) * 0.3;
	float scan = mix(1.0, sin(guv.y * 720.0) * 0.5 + 0.5, scanline_strength);

	float rgb_off = 0.006;
	vec3 texc = vec3(
		texture(portal_texture, guv + vec2(rgb_off, 0.0)).r,
		texture(portal_texture, guv).g,
		texture(portal_texture, guv - vec2(rgb_off, 0.0)).b
	);

	vec3 base = energy_color.rgb;
	vec3 col = mix(base * energy, texc * energy, use_texture);
	col += base * streaks;
	col *= scan;

	float edge = smoothstep(0.55, 0.48, rad);
	col *= edge;

	float emit_boost = 1.0 + pulse * 1.4 + pulse2 * 0.8;

	ALBEDO = col;
	EMISSION = col * emission_strength * emit_boost;
	ALPHA = clamp(energy * edge * 1.45, 0.12, 1.0);
}
