shader_type spatial;
render_mode shading_model_particle_unlit, blend_mix, depth_draw_never, cull_disabled;

void fragment() {
    vec2 p = (UV - vec2(0.5)) * 2.0;
    float r2 = dot(p, p);
    float soft = exp(-r2 * 2.8) * smoothstep(1.0, 0.18, r2);
    ALBEDO = COLOR.rgb;
    ALPHA = soft * COLOR.a;
}
