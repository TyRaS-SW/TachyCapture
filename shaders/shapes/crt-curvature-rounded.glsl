// CRT Curvature + Rounded Corners Shape. By TyRaS-SW, 2026
// Curvature inspired by CRT Lottes. Fusion of crt-curvature-only.glsl and rounded-corners.glsl
// License: MIT (see LICENSE in the root of this repository)
//!HOOK MAIN
//!BIND HOOKED
//!DESC CRT Curvature + Rounded Corners

// Screen curvature (x = horizontal bulge, y = vertical bulge)
#define CURVATURE vec2(0.048, 0.062)

// Corner radius, relative to half the screen height (0.0 - 1.0).
// Corners are circular regardless of the aspect ratio.
#define CORNER_RADIUS 0.12

// Antialiasing width of the edge, in pixels of the image this shader receives
#define EDGE_AA_PX 1.5

// Similar curvature as CRT Lottes FIX
vec2 bend_screen(vec2 pos) {
    pos = pos * 2.0 - 1.0;
    pos *= vec2(1.0 + (pos.y * pos.y) * CURVATURE.x,
                1.0 + (pos.x * pos.x) * CURVATURE.y);
    return pos * 0.5 + 0.5;
}

// Signed distance to a rounded rectangle (negative = inside)
float roundedRect(vec2 p, vec2 b, float r) {
    vec2 q = abs(p) - b + vec2(r);
    return length(max(q, 0.0)) - r + min(max(q.x, q.y), 0.0);
}

vec4 hook() {
    // 1) Curvature: bend the sampling coordinates
    vec2 pos = bend_screen(HOOKED_pos);

    // 2) Rounded corners evaluated in the bent space, so the rounded
    //    rectangle follows the curved edges of the "tube".
    float aspect = HOOKED_size.x / HOOKED_size.y;
    vec2 p = (pos * 2.0 - 1.0) * vec2(aspect, 1.0);   // aspect-corrected, height = -1..1
    vec2 halfSize = vec2(aspect, 1.0);

    float d = roundedRect(p, halfSize, CORNER_RADIUS);

    // Edge width in the same units (1 pixel of height = 2.0 / height)
    float aa = EDGE_AA_PX * 2.0 / HOOKED_size.y;
    float mask = 1.0 - smoothstep(-aa, 0.0, d);

    // Everything outside is pure black
    if (mask <= 0.0)
        return vec4(0.0, 0.0, 0.0, 1.0);

    // Sample the curved image (clamp to avoid border artifacts)
    vec4 color = HOOKED_tex(clamp(pos, 0.0, 1.0));

    return vec4(color.rgb * mask, 1.0);
}
