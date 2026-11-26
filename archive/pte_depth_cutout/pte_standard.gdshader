shader_type spatial;
// Stand-in for the room's StandardMaterial3Ds while the PTE cutout is active.
// PTECutoutController copies albedo, albedo texture, roughness, metallic and
// emission from each StandardMaterial3D; the room uses no other properties.
#ifdef PTE_UNSHADED
render_mode unshaded;
#endif

#include "res://materials/pte_cutout.gdshaderinc"

uniform vec4 albedo : source_color = vec4(1.0);
uniform sampler2D texture_albedo : source_color, filter_linear_mipmap, repeat_enable;
uniform bool use_albedo_texture = false;
uniform float roughness : hint_range(0.0, 1.0) = 1.0;
uniform float metallic : hint_range(0.0, 1.0) = 0.0;
uniform float specular : hint_range(0.0, 1.0) = 0.5;
uniform vec3 emission : source_color = vec3(0.0);
uniform float emission_energy = 1.0;

void fragment() {
	PTE_FRAGMENT_BEGIN
	vec4 color = albedo;
	if (use_albedo_texture) {
		color *= texture(texture_albedo, UV);
	}
	ALBEDO = color.rgb;
	ROUGHNESS = roughness;
	METALLIC = metallic;
	SPECULAR = specular;
	EMISSION = emission * emission_energy;
	PTE_FRAGMENT_END
}
