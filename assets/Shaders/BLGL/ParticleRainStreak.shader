shader_type spatial;
render_mode shading_model_particle_unlit, blend_add, depth_draw_never, cull_disabled;

void fragment() {
    float u = (UV.x - 0.5) * 2.0;
    float streak = sin(UV.y * 3.14159265) * exp(-u * u * 3.2);
    ALBEDO = vec3(0.62, 0.74, 0.92) * streak * COLOR.rgb;
    ALPHA = streak * COLOR.a;
}
