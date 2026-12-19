// Halcyon (the second menu, bright and Nintendo-like) - the skeuomorphic shapes, one program (Ui class 4, modes 40-49).
// vUV = local pixels inside the shape (0 .. its size; a shadow's quad reaches past it), vColor = straight rgba,
// vParam = mode, then the mode's three numbers. Output is premultiplied (the interface's blending).
layout (location = 0) in vec2 vPos;
layout (location = 1) in vec2 vUV;
layout (location = 2) in vec4 vColor;
layout (location = 3) in vec4 vParam;
layout (location = 0) out vec4 outColor;
layout (binding = 1) uniform sampler2D uIcons;     // the Switch games' icons: 64 squares of 128 px one above the other (BC1)
layout (binding = 2) uniform sampler2D uCovers;    // the opened console's covers, the same sheet
layout (binding = 3) uniform sampler2D uApps;      // the homebrews' icons (Pages.hpp): the same 64 squares of 128 px
layout (binding = 4) uniform sampler2D uThumbs;    // the album's thumbnails: 32 prints of 256 x 144 one above the other
layout (binding = 5) uniform sampler2D uPhoto;     // the chosen capture, sharp (1280 x 720)
layout (binding = 6) uniform sampler2D uAvatars;   // the profiles' avatars: 8 squares of 128 px side by side (Profiles.hpp)

// a label's picture: code = source * 1000 + its square (1 the Switch icons, 2 the covers, 3 the apps, 4 the thumbnails,
// 5 the sharp photo); lu = 0..1 inside it
vec3 Label(float code, vec2 lu) {
    float src = floor(code / 1000.0), cell = code - src * 1000.0;
    if (cell >= 499.5) cell -= 500.0;                   // (v1.5: a real disc's scan, the same square)
    if (src > 5.5) return texture(uPhoto, clamp(lu, vec2(0.002), vec2(0.998)) * vec2(256.0 / 1280.0, 256.0 / 720.0)).rgb;   // (v1.5: the chosen disc, sharp)
    if (src > 4.5) return texture(uPhoto, clamp(lu, vec2(0.001), vec2(0.999))).rgb;
    if (src > 3.5) return texture(uThumbs, vec2(lu.x, (cell + clamp(lu.y, 0.006, 0.994)) / 32.0)).rgb;
    vec2 uv = vec2(lu.x, (cell + clamp(lu.y, 0.004, 0.996)) / 64.0);
    if (src > 2.5) return texture(uApps, uv).rgb;
    return src > 1.5 ? texture(uCovers, uv).rgb : texture(uIcons, uv).rgb;
}

float RBox(vec2 p, vec2 b, float r) { vec2 q = abs(p) - b + r; return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r; }
float Aa(float d) { return 1.0 - smoothstep(-0.75, 0.75, d); }
float Hash(vec2 p) { return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453); }

// v4 (Yass, 2026-12-03: « supprime le Frutiger Aero... moderne et plat... ambiance Wii, LED bleue, ultra futuriste ») - FLAT.
// No gloss, no grain, no plastic any more: plain surfaces with a hairline edge, and LIGHT (a blue LED, the Wii's disc slot)
// only on what is chosen or on. uScreen.w = 0 « Clair » (Wii white), 1 « Sombre » (the same room at night: the light glows more).
// e = how far inside the shape (px), y = 0 top .. 1 bottom, h = the shape's height
bool DarkOn() { return uScreen.w > 0.5; }
vec3 Surf() { return DarkOn() ? vec3(0.110, 0.135, 0.175) : vec3(1.0); }
vec3 SoftTouch(vec3 base, float e, float y, float h, vec2 pos) {   // a flat surface: its colour, a hairline round its edge
    float line = exp(-e / 0.8);
    return mix(base, DarkOn() ? base + vec3(0.08) : base * 0.88, 0.60 * line);
}
vec3 Anthracite(vec3 led, float e, float y, float h, float x, vec2 pos) {   // the chosen one: lit by its LED, flat
    float breathe = 0.93 + 0.07 * sin(uScreen.z * 1.6);
    vec3 c = led * breathe;
    c += vec3(0.28) * exp(-e / 1.1) * smoothstep(0.6, 0.0, y);    // the bright core along the top edge (an LED strip)
    float pass = fract(uScreen.z * 0.11) * 1.6 - 0.3;               // a soft light passing through it, slowly
    c = mix(c, vec3(1.0), 0.16 * exp(-pow((x - pass) / 0.10, 2.0)));
    return c;
}
// the LED ring (the selection): its blue, breathing toward cyan, a brighter spark travelling slowly round it. ang = 0..1
vec3 RunLight(vec3 acc, float ang) {
    float t = fract(ang - uScreen.z * 0.16);
    float spot = exp(-pow(min(t, 1.0 - t) / 0.09, 2.0));
    return mix(acc, vec3(0.55, 0.92, 1.0), 0.20 + 0.20 * sin(uScreen.z * 1.3)) + vec3(0.75) * spot;
}
// an LED ring at distance R outside a shape (d = its distance field): a thin bright stroke and a soft halo (stronger at night)
vec4 LedRing(float d, float R, vec3 rl) {
    float stroke = 1.0 - smoothstep(1.2, 2.4, abs(d - R));
    float halo = exp(-max(d - R, 0.0) / (DarkOn() ? 8.0 : 6.0)) * step(R, d) * (DarkOn() ? 0.85 : 0.55) * (1.0 - smoothstep(6.0, 16.0, d - R));
    float inner = exp(-max(R - d, 0.0) / 2.5) * step(d, R) * step(0.0, d) * 0.35;   // a little light spilling inward, onto the gap
    float a = max(stroke, max(halo, inner) * 0.8);
    return vec4(mix(rl, vec3(1.0), stroke * 0.35) * a, a);
}

void main() {
    int mode = int(vParam.x + 0.5);
    vec4 o = vec4(0.0);
    if (mode == 40 || mode == 48) {                     // a game tile (48 = chosen): v4, a flat plate, its picture inset
        float S = vParam.y, r = vParam.z, cell = vParam.w;
        vec2 c = vUV - vec2(S * 0.5);
        float d = RBox(c, vec2(S * 0.5), r), a = Aa(d);
        if (a <= 0.0) discard;
        float e = max(-d, 0.0);
        float inset = S * 0.045, ri = max(r - inset, 4.0);
        float di = RBox(c, vec2(S * 0.5 - inset), ri), pin = Aa(di);
        vec2 lu = clamp((c + vec2(S * 0.5 - inset)) / (S - 2.0 * inset), 0.0, 1.0);
        vec3 pic = cell >= 0.0 ? Label(cell, lu) : vColor.rgb;
        vec3 col = mix(SoftTouch(Surf(), e, 0.0, S, vPos), pic, pin);
        col += (fract(sin(dot(vPos, vec2(12.9898, 78.233))) * 43758.5453) - 0.5) / 255.0;   // dither (no banding)
        o = vec4(col, 1.0) * a * vColor.a;
    } else if (mode == 47) {                            // (v4: flat - a tile has no thickness any more)
        discard;
    } else if (mode == 41) {                            // a soft shadow under a rounded box (its quad is wider than the box)
        float S = vParam.y, r = vParam.z, blur = max(vParam.w, 1.0);
        vec2 c = vUV - vec2(S * 0.5);
        float d = RBox(c, vec2(S * 0.5), r);
        float a = 1.0 - smoothstep(-blur * 0.6, blur, d);
        a *= a;
        o = vec4(vColor.rgb * a, a) * vColor.a;
    } else if (mode == 42) {                            // the selection: the blue LED ring 5 px outside the tile
        float S = vParam.y, r = vParam.z;
        vec2 c = vUV - vec2(S * 0.5);
        float d = RBox(c, vec2(S * 0.5), r);
        o = LedRing(d, 5.0, RunLight(vColor.rgb, atan(c.y, c.x) / 6.2831853 + 0.5)) * vColor.a;
    } else if (mode == 43) {                            // a CAPSULE (a button, a pill, a row): p1, p2 = size, p3 = its material:
        // 0 flat surface (vColor = its colour), 1 chosen: lit by its LED (vColor), 2 a slot (vColor fills it), 3 a button key
        // (dark, its letter drawn over it), 4 a slot lit (vColor: a switch that is on, glowing)
        float W = vParam.y, H = vParam.z, mat = vParam.w;
        vec2 c = vUV - vec2(W, H) * 0.5;
        float d = RBox(c, vec2(W, H) * 0.5, min(W, H) * 0.5), a = Aa(d);   // (v2.3: a standing one too - a Joy-Con)
        if (a <= 0.0) discard;
        float y = vUV.y / H, e = max(-d, 0.0);
        vec3 col;
        if (mat < 0.5) col = SoftTouch(vColor.rgb, e, y, H, vPos);
        else if (mat < 1.5) col = Anthracite(vColor.rgb, e, y, H, vUV.x / W, vPos);
        else if (mat < 2.5) col = vColor.rgb;                            // a slot: flat
        else if (mat < 3.5) {                                            // a key: flat, dark, a hairline
            vec3 k = DarkOn() ? vec3(0.235, 0.270, 0.330) : vec3(0.125, 0.140, 0.180);
            col = mix(k, k + vec3(0.10), exp(-e / 0.9));
        } else {                                                         // lit: the LED colour, brighter at its rim
            col = vColor.rgb * (0.95 + 0.05 * sin(uScreen.z * 1.6)) + vec3(0.30) * exp(-e / 1.6);
        }
        o = vec4(col, 1.0) * a * vColor.a;
    } else if (mode == 44) {                            // a flat rounded rect (panels, bars); p1, p2 = size, p3 = radius
        vec2 c = vUV - vParam.yz * 0.5;
        float a = Aa(RBox(c, vParam.yz * 0.5, vParam.w));
        o = vec4(vColor.rgb * a, a) * vColor.a;
    } else if (mode == 46) {                            // a soft shadow under a capsule (a bubble, a pill); p1, p2 = its size, p3 = blur
        vec2 sz = vParam.yz; float blur = max(vParam.w, 1.0);
        float d = RBox(vUV - sz * 0.5, sz * 0.5, sz.y * 0.5);
        float a = 1.0 - smoothstep(-blur * 0.6, blur, d);
        a *= a;
        o = vec4(vColor.rgb * a, a) * vColor.a;
    } else if (mode == 45) {                            // a dot (the pages); p1 = diameter
        float a = Aa(length(vUV - vec2(vParam.y * 0.5)) - vParam.y * 0.5);
        o = vec4(vColor.rgb * a, a) * vColor.a;
    } else if (mode == 50) {                            // a DISC seen from above: p1 = size, p2 = its label, p3 = kind * 10 + its turn
        // v1.5 (Yass: « exactement comme ceux de Cartouche, comme les vrais ») - after Cartouche's disc (disc_shape.gd, label and
        // disc_mirror shaders, GPL-3), drawn face on. Its real dimensions (mm from the centre; a mini DVD keeps the same hub):
        // the hole, the CLEAR hub with its stacking ring, the printed label from 18.5 mm to 1 mm from the edge, a clear rim.
        // The label: the scan of the game's REAL disc (+500 in its code: its own band, logos, silver ink) or else its cover
        // printed with the console's band below the hub. Its unprinted grey parts shine like the bare metal they are, a
        // rainbow spoke (the grooves' diffraction) stays toward the light while the disc turns under it, a varnish glare.
        // kind 0 a CD, 1 a DVD (the PS2), 2 the GameCube's mini disc
        float S = vParam.y, label = vParam.z, kind = floor(vParam.w / 10.0), ang = vParam.w - kind * 10.0;
        vec2 c = (vUV - vec2(S * 0.5)) / (S * 0.5);
        float r = length(c), px = 2.0 / S;
        float R = kind > 1.5 ? 40.0 : 60.0;                          // its radius (mm)
        float hole = 7.5 / R, ring = 17.0 / R, lin = 18.5 / R, lout = (R - 1.0) / R;
        float a = (1.0 - smoothstep(1.0 - px, 1.0, r)) * smoothstep(hole - px, hole + px, r);
        if (a <= 0.0) discard;
        vec2 L = normalize(vec2(-0.55, -0.83));                      // the light: high, a little to the left
        vec2 nc = c / max(r, 1e-4);
        float th = atan(c.y, c.x), lang = atan(L.y, L.x);
        float spoke = exp(-pow(sin(th - lang) / 0.11, 2.0));          // the grooves' streak: a spoke toward the light (and away)
        vec3 rainbow = 0.55 + 0.45 * cos(6.2831853 * (r * 1.7 - 0.15 + vec3(0.0, 0.33, 0.67)));
        float facing = max(0.0, dot(nc, -L));                         // the side of an edge that faces the light
        vec3 col; float alpha = 1.0;
        if (r < lin) {                                               // the clear hub: the table shows through, lit edges
            col = vec3(0.90, 0.92, 0.96);
            alpha = 0.30 + 0.25 * facing;
            float sr = 1.0 - smoothstep(0.0, max(px * 1.6, 0.012), abs(r - ring));      // the stacking ring, a raised bead
            col += vec3(0.30) * sr * (0.4 + 0.6 * facing); alpha = max(alpha, 0.55 * sr + alpha);
            float lip = 1.0 - smoothstep(0.0, px * 2.5, r - hole);                     // the hole's moulded lip
            alpha = max(alpha, 0.65 * lip); col += vec3(0.20) * lip;
            col += rainbow * 0.25 * spoke * smoothstep(hole, lin, r);
            float inner = smoothstep(lin - 0.035, lin, r);                             // the mirror's inner edge, under the plastic
            col = mix(col, vec3(0.78, 0.80, 0.84), inner * 0.8); alpha = max(alpha, inner * 0.9);
        } else if (r < lout) {                                       // the label
            float s = sin(ang), co = cos(ang);
            vec2 q = vec2(co * c.x - s * c.y, s * c.x + co * c.y);   // (the print turns with the disc)
            bool scan = false;
            float code = label;
            if (label >= 0.0) { float cell = label - floor(label / 1000.0) * 1000.0; if (cell >= 499.5) { scan = true; code -= 500.0; } }
            if (scan) col = Label(code, clamp(q * 0.5 + 0.5, 0.0, 1.0));             // the real disc's face, edge to edge
            else {
                vec2 lu = clamp(q / lout * 0.5 + 0.5, 0.0, 1.0);
                if (label >= 0.0) col = Label(code, lu);                              // its cover, printed
                else {
                    vec3 c0 = vColor.rgb, c1 = mix(vColor.rgb, vec3(1.0), 0.55);
                    col = mix(c0, c1, smoothstep(-0.9, 0.9, q.x * 0.6 + q.y * 0.8));
                }
                // the console's band below the hub (where a real disc has its logo and the legal text)
                float bandTop = lin + 0.13;
                vec3 bandCol = kind > 1.5 ? vec3(0.86, 0.87, 0.89) : (kind > 0.5 ? vec3(0.07, 0.07, 0.08) : vec3(0.10, 0.10, 0.11));
                float band = smoothstep(bandTop - px, bandTop + px, q.y) * step(-2.5, label);   // (-3: a plain disc, no band)
                col = mix(col, bandCol, band);
                col = mix(col, vec3(0.95), (1.0 - smoothstep(0.0, px * 1.5, abs(q.y - bandTop))) * 0.6 * step(-2.5, label));   // a fine line over it
                float hubPrint = 1.0 - smoothstep(lin, lin + 0.06, r);                    // the silver ring printed round the hub
                col = mix(col, vec3(0.74, 0.76, 0.80), hubPrint);
            }
            // the ink: grey, unsaturated mid tones are bare metal (Cartouche's « silver »), the rest varnished print
            float lum = dot(col, vec3(0.299, 0.587, 0.114));
            float sat = max(col.r, max(col.g, col.b)) - min(col.r, min(col.g, col.b));
            float metal = (1.0 - smoothstep(0.05, 0.14, sat)) * smoothstep(0.35, 0.55, lum) * (1.0 - smoothstep(0.88, 0.97, lum));
            float grooves = 0.5 + 0.5 * sin(r * S * 1.6);
            grooves = mix(0.5, grooves, smoothstep(140.0, 260.0, S));                 // (only when big enough: no shimmer)
            vec3 silver = col * (0.80 + 0.12 * grooves) + rainbow * 0.55 * spoke + vec3(0.55) * spoke * spoke;
            col = mix(col, silver, metal * 0.9);
            col += rainbow * 0.06 * spoke * (1.0 - metal);                            // (through the varnish, faintly)
            vec2 g = c - vec2(-0.38, -0.46);
            col += vec3(0.10) * exp(-dot(g, g) * 5.0);                                // the varnish's soft glare
            col *= 1.0 - 0.10 * smoothstep(lin + 0.03, lin, r);                       // the label's inner edge
        } else {                                                     // the clear rim: polycarbonate, the mirror's edge under it
            float t = (r - lout) / (1.0 - lout);
            col = mix(vec3(0.82, 0.84, 0.88), vec3(0.96, 0.97, 1.0), facing);
            alpha = 0.55 + 0.40 * facing * (1.0 - t);
            col += rainbow * 0.35 * spoke;
        }
        col *= 0.95 + 0.07 * dot(c, -L) * 0.5;                      // the volume: lit from above
        col += (Hash(floor(vPos)) - 0.5) / 255.0;
        o = vec4(col * alpha, alpha) * a * vColor.a;
    } else if (mode == 51) {                            // a CARTRIDGE, a game CARD or an UMD: p1 = width, p2 = its label,
        // p3 = kind * 10000 + height. Glossy plastic in vColor (the console's), a recessed label (the cover), the details of
        // each one: the grip ridges (cartridges), the cut corner (the Switch card), the UMD's window on its disc.
        float W = vParam.y, label = vParam.z, kind = floor(vParam.w / 10000.0), H = vParam.w - kind * 10000.0;
        vec2 c = vUV - vec2(W, H) * 0.5;
        float rad = W * (kind == 5.0 ? 0.08 : (kind == 3.0 ? 0.16 : 0.06));
        float d = RBox(c, vec2(W, H) * 0.5, rad);
        if (kind == 5.0) d = max(d, ((c.x - c.y) - (W * 0.5 + H * 0.5 - W * 0.16)) * 0.7071);   // the cut corner (top right)
        float a = Aa(d);
        if (a <= 0.0) discard;
        vec2 f = vUV / vec2(W, H);
        float e = max(-d, 0.0);
        vec3 body = vColor.rgb;
        float dome = 1.0 - 0.45 * dot(f - vec2(0.35, 0.28), f - vec2(0.35, 0.28));
        vec3 col = body * (0.82 + 0.26 * dome);
        col += vec3(0.16) * exp(-e / 1.6) * smoothstep(0.6, 0.0, f.y);          // the lit top lip
        col -= vec3(0.10) * exp(-e / 2.4) * smoothstep(0.4, 1.0, f.y);          // the lower lip in shade
        // the label: where it sits on each kind
        vec4 lb;                                                                  // x0, y0, x1, y1 (0..1)
        if (kind == 5.0) lb = vec4(0.10, 0.12, 0.90, 0.88);                       // Switch card: almost the whole face
        else if (kind == 7.0) lb = vec4(0.12, 0.10, 0.88, 0.70);                  // DS card
        else if (kind == 6.0) lb = vec4(0.14, 0.10, 0.86, 0.66);                  // GB / GBA
        else if (kind == 3.0) lb = vec4(0.12, 0.08, 0.88, 0.50);                  // UMD: the sticker on the shell's top
        else lb = vec4(0.13, 0.10, 0.87, 0.64);                                   // a home console's cartridge
        vec2 l0 = lb.xy * vec2(W, H), l1 = lb.zw * vec2(W, H);
        vec2 lc = (l0 + l1) * 0.5, lh = (l1 - l0) * 0.5;
        float dl = RBox(vUV - lc, lh, 4.0), pin = Aa(dl);
        vec2 lu = clamp((vUV - l0) / (l1 - l0), 0.0, 1.0);
        vec3 pic;
        if (label >= 0.0) {
            float src = floor(label / 1000.0), cell = label - src * 1000.0;
            // the cover's square, fitted to the label's shape (its middle)
            float asp = (l1.x - l0.x) / (l1.y - l0.y);
            vec2 q = asp > 1.0 ? vec2(lu.x, 0.5 + (lu.y - 0.5) / asp) : vec2(0.5 + (lu.x - 0.5) * asp, lu.y);
            vec2 uv = vec2(clamp(q.x, 0.0, 1.0), (cell + clamp(q.y, 0.004, 0.996)) / 64.0);
            pic = src > 1.5 ? texture(uCovers, uv).rgb : texture(uIcons, uv).rgb;
        } else pic = mix(vec3(0.95), mix(body, vec3(1.0), 0.6), lu.y);
        float ei = max(-dl, 0.0);
        pic *= 1.0 - 0.30 * exp(-ei / 2.5) * smoothstep(0.4, 0.0, lu.y);         // the recess: its top in the lip's shade
        pic += vec3(0.12) * smoothstep(0.32, 0.0, abs((lu.x * 0.6 + lu.y) - 0.35));   // the label's sheen
        col = mix(col, pic, pin);
        if (kind == 4.0 || kind == 6.0) {                                         // the grip ridges under the label
            float ry = (f.y - 0.74) * H, rr = step(0.0, ry) * step(ry, H * 0.18) * step(0.18, f.x) * step(f.x, 0.82);
            col *= 1.0 - 0.10 * rr * smoothstep(0.3, 0.7, fract(ry / 6.0));
        }
        if (kind == 3.0) {                                                        // the UMD: its window on the disc, below
            vec2 wc = vec2(W * 0.5, H * 0.74); float wr = W * 0.30;
            float dw = length(vUV - wc) - wr, inw = Aa(dw);
            vec2 dc = (vUV - wc) / wr; float film = fract(atan(dc.y, dc.x) / 6.2831853 * 2.0 + length(dc));
            vec3 disc = 0.6 + 0.35 * cos(6.2831853 * (film + vec3(0.0, 0.33, 0.67)));
            col = mix(col, mix(vec3(0.75, 0.78, 0.84), disc, 0.45) * 0.9, inw * step(0.18, length(dc)));
        }
        col = mix(col, col * 0.75, 0.35 * exp(-e / 0.9));                         // the thin edge
        col += (fract(sin(dot(vPos, vec2(12.9898, 78.233))) * 43758.5453) - 0.5) / 255.0;
        o = vec4(col, 1.0) * a * vColor.a;
    } else if (mode == 56) {                            // a PRINT (the album): p1, p2 = its size, p3 = its picture (+ 10000: a video)
        // glossy photo paper: a white border (wider below, like an instant photo), the picture in it, a sheen across
        float W = vParam.y, H = vParam.z, code = vParam.w;
        bool movie = code >= 9999.5; if (movie) code -= 10000.0;
        vec2 c = vUV - vec2(W, H) * 0.5;
        float d = RBox(c, vec2(W, H) * 0.5, W * 0.025), a = Aa(d);
        if (a <= 0.0) discard;
        float b = W * 0.06, ph = (W - 2.0 * b) * 9.0 / 16.0;
        vec2 p0 = vec2(b, b), p1 = vec2(W - b, b + ph);
        float dp = RBox(vUV - (p0 + p1) * 0.5, (p1 - p0) * 0.5, 2.0), pin = Aa(dp);
        vec2 lu = clamp((vUV - p0) / (p1 - p0), 0.0, 1.0);
        vec2 f = vUV / vec2(W, H);
        vec3 paper = vColor.rgb * (0.93 + 0.07 * (1.0 - dot(f - vec2(0.35, 0.25), f - vec2(0.35, 0.25))));
        vec3 pic = code >= 0.0 ? Label(code, lu) : mix(vec3(0.80, 0.86, 0.95), vec3(0.62, 0.70, 0.84), lu.y);
        pic *= 1.0 - 0.18 * exp(-max(-dp, 0.0) / 2.0);                            // the picture's edge, pressed in
        if (movie) {                                                               // a video: a round play sign in the middle
            vec2 q = (lu - 0.5) * vec2(16.0 / 9.0, 1.0);
            float disc = Aa((length(q) - 0.17) * ph);
            vec2 t = q * 6.0 + vec2(0.30, 0.0);
            float tri = Aa((max(abs(t.y) * 0.866 + t.x * 0.5, -t.x) - 0.42) * ph / 6.0);
            pic = mix(pic, vec3(0.10, 0.12, 0.18), disc * 0.55);
            pic = mix(pic, vec3(1.0), tri);
        }
        vec3 col = mix(paper, pic, pin);
        col += vec3(0.10) * smoothstep(0.28, 0.0, abs((f.x * 0.6 + f.y) - 0.40));  // the gloss
        col = mix(col, col * 0.80, 0.4 * exp(-max(-d, 0.0) / 0.9));               // the paper's thin edge
        col += (fract(sin(dot(vPos, vec2(12.9898, 78.233))) * 43758.5453) - 0.5) / 255.0;
        o = vec4(col, 1.0) * a * vColor.a;
    } else if (mode == 57) {                            // a picture alone, rounded (the full screen photo): p1, p2 = size, p3 = picture
        float W = vParam.y, H = vParam.z, code = vParam.w;
        float d = RBox(vUV - vec2(W, H) * 0.5, vec2(W, H) * 0.5, 18.0), a = Aa(d);
        if (a <= 0.0) discard;
        vec3 col = Label(code, clamp(vUV / vec2(W, H), 0.0, 1.0));
        o = vec4(col, 1.0) * a * vColor.a;
    } else if (mode == 58) {                            // an AVATAR in a round white plastic frame: p1 = size, p2 = its square (-1: a
        // plain coloured disc, vColor), p3 = chosen (a brighter rim)
        float S = vParam.y, slot = vParam.z;
        vec2 c = (vUV - vec2(S * 0.5)) / (S * 0.5);
        float r = length(c), px = 2.0 / S;
        float a = 1.0 - smoothstep(1.0 - px, 1.0, r);
        if (a <= 0.0) discard;
        const float ring = 0.11;
        vec3 col;
        if (r > 1.0 - ring) {                                       // the frame: white plastic, lit from above
            float t = (r - (1.0 - ring)) / ring;
            col = mix(Surf(), vec3(0.133, 0.702, 1.0), vParam.w * 0.85);   // (v4: flat; chosen = its LED)
            col = mix(col, DarkOn() ? col + vec3(0.08) : col * 0.88, 0.6 * smoothstep(0.75, 1.0, t));
        } else {
            vec2 lu = c / (1.0 - ring) * 0.5 + 0.5;
            if (slot >= 0.0) col = texture(uAvatars, vec2((slot + clamp(lu.x, 0.004, 0.996)) / 8.0, clamp(lu.y, 0.004, 0.996))).rgb;
            else col = vColor.rgb * mix(1.03, 0.88, lu.y) * (1.0 - 0.10 * smoothstep(0.6, 1.0, r / (1.0 - ring))) + (Hash(floor(vPos)) - 0.5) * 0.025;   // (v1.4: matte, no gloss)
            col *= 1.0 - 0.22 * smoothstep(0.78, 1.0, r / (1.0 - ring));               // its edge, in the frame's shade
            col += vec3(0.04) * smoothstep(0.30, 0.0, abs(lu.x * 0.6 + lu.y - 0.35));   // a faint satin over it
        }
        o = vec4(col, 1.0) * a * vColor.a;
    } else if (mode == 59) {                            // v2.9 - a game as a SQUIRCLE tile (the Wii U's icons): p1 = side, p2 = its picture
        // (a label code, -1 none: vColor), p3 = chosen. A superellipse (n = 5), the picture to its edge inside a thin rim, matte
        // (Matière) or glossy gel (Aero), the edge turning away from the light
        float S = vParam.y, code = vParam.z;
        bool sel = vParam.w > 0.5;
        vec2 q = (vUV - vec2(S * 0.5)) / (S * 0.5);
        float f = pow(pow(abs(q.x), 5.0) + pow(abs(q.y), 5.0), 0.2);
        float d = (f - 1.0) * S * 0.5, a = Aa(d);
        if (a <= 0.0) discard;
        float e = max(-d, 0.0), y = vUV.y / S;
        const float rim = 0.075;
        vec2 lu = clamp(q / (1.0 - rim) * 0.5 + 0.5, 0.0, 1.0);
        vec3 pic = code >= 0.0 ? Label(code, lu) : mix(vColor.rgb * 1.12, vColor.rgb * 0.78, lu.y + 0.2 * lu.x);
        float inPic = 1.0 - smoothstep(1.0 - rim - 2.0 / S, 1.0 - rim, f);
        vec3 frame = SoftTouch(Surf(), e, y, S, vPos);
        vec3 col = mix(frame, pic, inPic);
        col = mix(col, DarkOn() ? col + vec3(0.08) : col * 0.86, 0.5 * exp(-e / 1.0));   // (v4: flat, a hairline edge)
        col += (Hash(floor(vPos)) - 0.5) / 255.0;
        o = vec4(col, 1.0) * a * vColor.a;
    } else if (mode == 52) {                            // the black circle (a launch): the quad is the screen; p1, p2 = its centre, p3 = radius
        float d = length(vUV - vParam.yz) - vParam.w;
        float a = 1.0 - smoothstep(-2.0, 2.0, d);
        o = vec4(vColor.rgb * a, a) * vColor.a;
    } else if (mode == 53) {                            // a soft round shadow (the quad is centred: -w..w, -h..h)
        vec2 q = vUV / vParam.yz;
        float a = exp(-3.2 * dot(q, q)) * (1.0 - smoothstep(0.85, 1.0, length(q)));
        o = vec4(vColor.rgb * a, a) * vColor.a;
    } else if (mode == 54) {                            // the chosen disc's ring: p1 = the disc's size
        float S = vParam.y;
        float d = length(vUV - vec2(S * 0.5)) - S * 0.5;
        vec2 c4 = vUV - vec2(S * 0.5);
        o = LedRing(d, 6.0, RunLight(vColor.rgb, atan(c4.y, c4.x) / 6.2831853 + 0.5)) * vColor.a;
    } else if (mode == 55) {                            // the chosen cartridge's ring: p1, p2 = its size, p3 = its radius
        vec2 sz = vParam.yz;
        float d = RBox(vUV - sz * 0.5, sz * 0.5, vParam.w);
        vec2 c5 = vUV - sz * 0.5;
        o = LedRing(d, 6.0, RunLight(vColor.rgb, atan(c5.y, c5.x) / 6.2831853 + 0.5)) * vColor.a;
    }
    outColor = o;
}
