shader_type spatial;
render_mode shading_model_pbr, cull_back;

uniform vec4 base_color : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform float roughness_value : hint_range(0.0, 1.0, 0.01) = 0.65;
uniform float metallic_value : hint_range(0.0, 1.0, 0.01) = 0.0;
uniform vec3 emissive_color = vec3(0.0, 0.0, 0.0);

void fragment() {
    ALBEDO = base_color.rgb * COLOR.rgb;
    ROUGHNESS = roughness_value;
    METALLIC = metallic_value;
    EMISSION = emissive_color;
}
