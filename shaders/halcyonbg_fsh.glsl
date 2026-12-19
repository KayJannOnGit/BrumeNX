// Halcyon (the second menu, the bright one) - the background. v4 (Yass, 2026-12-03: « supprime le Frutiger Aero... moderne et
// plat... ambiance Wii, LED bleue, ultra futuriste »). Flat, quiet, and one living light:
//  - « Clair » (uScreen.w = 0): Wii white. Faint horizontal pinstripes (the console's grooved front), a cool white that greys a
//    little toward the floor, and a blue LED glow low in the middle (the disc slot's light) that breathes very slowly. A thin
//    line of light runs along the floor and a faint sweep crosses the wall every ~14 s.
//  - « Sombre » (uScreen.w = 1): the same room at night: deep navy, the pinstripes barely there, the LED glow larger and
//    brighter, a faint perspective grid on the floor, a few motes of blue light drifting up.
// uScreen.z = time (s), 1280x720 menu space. Cheap: no loops but the motes (6), no texture.
layout (location = 0) in vec2 vUV;
layout (location = 0) out vec4 outColor;

float H(vec2 p) { return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453); }

void main() {
    vec2 p = vUV * vec2(1280.0, 720.0);
    float t = uScreen.z;
    bool dark = uScreen.w > 0.5;
    vec3 led = vec3(0.133, 0.702, 1.0);                                   // #22b3ff
    float breathe = 0.80 + 0.20 * sin(t * 0.45);                         // a slow breath (~14 s)

    vec3 c = dark ? mix(vec3(0.050, 0.070, 0.105), vec3(0.022, 0.032, 0.052), vUV.y)
                  : mix(vec3(0.972, 0.978, 0.988), vec3(0.900, 0.912, 0.930), smoothstep(0.1, 1.0, vUV.y));
    // the pinstripes: 1 px every 4 px, fading toward the edges
    float stripe = step(3.0, mod(p.y, 4.0)) * (1.0 - 0.6 * abs(vUV.x - 0.5) * 2.0);
    c *= 1.0 - (dark ? 0.06 : 0.018) * stripe;

    // the LED glow, low in the middle (an ellipse that breathes)
    float dg = length((p - vec2(640.0, 760.0)) / vec2(dark ? 820.0 : 700.0, dark ? 420.0 : 330.0));
    float glow = exp(-dg * dg * 2.4) * breathe;
    c = mix(c, dark ? led * 0.55 : mix(c, led, 0.55), (dark ? 0.55 : 0.20) * glow);
    // the floor line: a thin streak of light low on the screen, brightest in the middle
    float fl = exp(-abs(p.y - 668.0) / (dark ? 1.6 : 1.1)) * exp(-pow((p.x - 640.0) / 520.0, 2.0));
    c = mix(c, dark ? vec3(0.55, 0.88, 1.0) : led, (dark ? 0.55 : 0.30) * fl * breathe);

    // a faint sweep of light across the wall, every ~14 s
    float sw = mod(t, 14.0) / 14.0 * 2.2 - 0.6;
    float band = exp(-pow((vUV.x + vUV.y * 0.35 - sw) / 0.06, 2.0));
    c += (dark ? led * 0.05 : vec3(0.025)) * band;

    if (dark) {
        // the floor grid, in perspective, below the floor line
        if (p.y > 668.0) {
            float z = 1.0 / max((p.y - 660.0) / 60.0, 0.05);
            float gx = abs(fract((p.x - 640.0) * z / 90.0) - 0.5);
            float gz = abs(fract(z * 2.0 + t * 0.15) - 0.5);
            float g = (smoothstep(0.47, 0.5, gx) + smoothstep(0.46, 0.5, gz)) * smoothstep(668.0, 720.0, p.y) * 0.5;
            c += led * 0.10 * g * (0.6 + 0.4 * glow);
        }
        // a few motes drifting up
        for (int i = 0; i < 6; i++) {
            float fi = float(i);
            float x = 140.0 + 1000.0 * fract(sin(fi * 78.233) * 12345.6) + 24.0 * sin(t * 0.25 + fi * 2.0);
            float y = 740.0 - mod(t * (9.0 + 6.0 * fract(fi * 0.37)) + fi * 131.0, 800.0);
            float d = length(p - vec2(x, y));
            float tw = 0.5 + 0.5 * sin(t * 1.3 + fi * 1.7);
            c += led * (0.35 * exp(-d / 2.2) + 0.06 * exp(-d / 14.0)) * tw;
        }
    }
    c *= 1.0 - (dark ? 0.20 : 0.05) * length((vUV - vec2(0.5, 0.45)) * vec2(1.0, 0.9));   // vignette
    c += (H(floor(p)) - 0.5) * (dark ? 0.010 : 0.008);                   // dither (no banding)
    outColor = vec4(c, 1.0);
}
