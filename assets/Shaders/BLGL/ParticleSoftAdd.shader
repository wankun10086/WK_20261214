shader_type spatial;
render_mode shading_model_particle_unlit, blend_add, depth_draw_never, cull_disabled;

void fragment() {
    vec2 p = (UV - vec2(0.5)) * 2.0;
    float r2 = dot(p, p);
    float core = exp(-r2 * 5.2);
    float halo = exp(-r2 * 1.9) * 0.45;
    float mask = (core + halo) * smoothstep(1.0, 0.12, r2);
    ALBEDO = COLOR.rgb * (1.1 + core * 1.4);
    ALPHA = mask * COLOR.a;
}
