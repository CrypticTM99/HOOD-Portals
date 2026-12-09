shader_type canvas_item;

uniform float scanline_strength : hint_range(0.0, 1.0) = 0.12;
uniform float vignette_strength : hint_range(0.0, 1.0) = 0.18;
uniform float flicker_strength : hint_range(0.0, 0.1) = 0.02;
uniform float line_strength : hint_range(0.0, 1.0) = 0.06;
uniform vec4 tint_color : source_color = vec4(0.2, 0.85, 1.0, 1.0);
uniform float tint_strength : hint_range(0.0, 1.0) = 0.35;

void fragment()
{
	vec2 uv = UV;
	vec4 overlay = vec4(0.0);

	// CRT scanlines
	float scanlines = sin(uv.y * 900.0);
	overlay.rgb -= vec3(scanlines * scanline_strength);

	// Soft flicker
	float flicker = sin(TIME * 6.5) * flicker_strength;
	overlay.rgb += flicker;

	// Broken horizontal tracking line
	float moving_line = smoothstep(
		0.015,
		0.0,
		abs(uv.y - fract(TIME * 0.12))
	);
	overlay.rgb += vec3(moving_line * line_strength);

	// Screen vignette
	vec2 center = uv - vec2(0.5);
	float vignette = length(center);
	overlay.rgb -= vec3(vignette * vignette_strength);

	// Portal tint
	overlay.rgb = mix(overlay.rgb, tint_color.rgb, tint_strength);

	overlay.a = 0.45;
	COLOR = overlay;
}
