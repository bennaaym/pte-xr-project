shader_type spatial;
render_mode unshaded, fog_disabled, cull_disabled, depth_draw_never;

uniform vec4 background_color : source_color = vec4(0.07, 0.055, 0.045, 1.0);

void vertex() {
	// The room wins the depth test. Uncovered pixels still get an opaque color.
	POSITION = vec4(VERTEX.xy, 0.0, 1.0);
}

void fragment() {
	ALBEDO = background_color.rgb;
}
