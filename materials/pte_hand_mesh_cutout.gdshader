shader_type spatial;
render_mode unshaded, fog_disabled, cull_back, depth_draw_never, blend_sub;

uniform sampler2D room_color : hint_screen_texture, filter_nearest, repeat_disable;

void fragment() {
	// Clear only pixels covered by the skinned hand and in front of opaque room geometry.
	ALBEDO = textureLod(room_color, SCREEN_UV, 0.0).rgb;
	ALPHA = 1.0;
}
