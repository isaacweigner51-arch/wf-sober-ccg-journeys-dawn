shader_type canvas_item;
render_mode unshaded;
uniform bool legendary = false;
uniform bool platinum = false;
void fragment() {
    vec4 base = COLOR;
    float cycle = fract(TIME * (legendary ? 0.32 : 0.23));
    float axis = UV.x + UV.y * 0.65;
    float sweep = mix(-0.4, 2.05, cycle);
    float band = 1.0 - smoothstep(0.025, legendary ? 0.23 : 0.16, abs(axis - sweep));
    vec3 tint = legendary ? vec3(1.0, 0.83, 0.42) : mix(vec3(0.65, 0.48, 1.0), vec3(0.42, 0.92, 1.0), 0.5 + 0.5 * sin(axis * 13.0 + TIME));
    float secondary = legendary ? (1.0 - smoothstep(0.01, 0.055, abs(axis - sweep + 0.28))) : 0.0;
    vec2 grid = UV * vec2(13.0, 11.0);
    vec2 cell = floor(grid);
    float seed = fract(sin(dot(cell, vec2(12.9898, 78.233))) * 43758.5453);
    vec2 d = abs(fract(grid) - vec2(0.5));
    float star = (1.0 - smoothstep(0.015, 0.07, min(d.x + d.y * 4.0, d.y + d.x * 4.0))) * pow(max(0.0, sin(TIME * 2.0 + seed * 6.283)), 8.0) * step(legendary ? 0.78 : 0.94, seed);
    float strength = band * (legendary ? 0.38 : 0.25) + secondary * 0.15;
    vec3 lit = mix(base.rgb, tint, strength * 0.65);
    lit += vec3(strength * 0.32 + star * 0.5);
    if (platinum) {
        float sweep_p = mix(-0.35, 2.0, fract(TIME * 0.48));
        float ribbon = 1.0 - smoothstep(0.025, 0.25, abs(axis - sweep_p));
        float glint = 1.0 - smoothstep(0.008, 0.045, abs(axis - sweep_p + 0.15));
        vec3 prism = 0.72 + 0.28 * cos(6.28318 * (axis * 1.5 + TIME * 0.2 + vec3(0.0, 0.33, 0.67)));
        float twinkle = pow(max(0.0, sin(TIME * 3.0 + seed * 6.283)), 8.0) * step(0.78, seed) * (1.0 - smoothstep(0.015, 0.09, min(d.x + d.y * 4.0, d.y + d.x * 4.0)));
        lit = base.rgb + (prism * ribbon * 0.65 + vec3(glint * 0.32 + twinkle * 0.65)) * (1.0 - base.rgb * 0.55);
    }
    COLOR = vec4(clamp(lit, 0.0, 1.0), base.a);
}
