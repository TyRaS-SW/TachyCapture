// RPMSC5x.glsl - Retro Pixel MSC 5x - for TachyCapture - By TyRaS-SW, 2026
// License: MIT (see LICENSE in the root of this repository)
//
// Original region-aware corner-cut 5x upscaler for mpv (vo=gpu-next).
// Three passes: recover the logical pixel grid (GAME_W x GAME_H from the
// ACTIVE_* region) -> 5x upscale -> composite back into the frame.
// rpmsc5x_loader.lua rewrites GAME_W/H and ACTIVE_X/Y/W/H.
//
// Pass 2 rounds corners using an edge-direction vote over a 5x5 neighbourhood
// (diagonal colour consistency), so thin lines, checkerboards and soft
// gradients get rounded corners while straight edges are left alone.
// Cuts are rendered with analytic anti-aliased coverage.
//
// MODE: 0 bypass, 1 logical pixels only, 2 upscaler.
//
// v2 (performance, same image): per-corner decisions are computed once per logical pixel
// (pass 1b); pass 2 only decodes them. Change history: see SHADER_HISTORY.txt.
// Point sampling can recover a clean pixel grid; it cannot undo earlier blur.//!PARAM ACTIVE_X
//!DESC Left edge of game area (0.0 for cropped)
//!TYPE CONSTANT float
//!MINIMUM 0.0
//!MAXIMUM 1.0
0.157291
//!PARAM ACTIVE_Y
//!DESC Top edge of game area (0.0 for cropped)
//!TYPE CONSTANT float
//!MINIMUM 0.0
//!MAXIMUM 1.0
0.033333
//!PARAM ACTIVE_W
//!DESC Game area width (1.0 for cropped)
//!TYPE CONSTANT float
//!MINIMUM 0.01
//!MAXIMUM 1.0
0.685416
//!PARAM ACTIVE_H
//!DESC Game area height (1.0 for cropped)
//!TYPE CONSTANT float
//!MINIMUM 0.01
//!MAXIMUM 1.0
0.933333
//!PARAM GAME_W
//!DESC Original logical game width
//!TYPE CONSTANT int
//!MINIMUM 1
//!MAXIMUM 4096
256
//!PARAM GAME_H
//!DESC Original logical game height
//!TYPE CONSTANT int
//!MINIMUM 1
//!MAXIMUM 4096
224
//!PARAM MODE
//!DESC 0 bypass, 1 logical pixels only, 2 upscaler
//!TYPE CONSTANT int
//!MINIMUM 0
//!MAXIMUM 2
2
//!PARAM FINAL_FILTER
//!DESC Final fit: 0 nearest, 1 bilinear, 2 sharp bilinear (crisper on non-integer fits)
//!TYPE CONSTANT int
//!MINIMUM 0
//!MAXIMUM 2
2
//!PARAM NOISE_TOLERANCE
//!DESC Per-channel deadband treated as identical (0 exact, 0.008 about two 8-bit codes)
//!TYPE CONSTANT float
//!MINIMUM 0.0
//!MAXIMUM 0.05
0.008
//!PARAM EQ_THRESHOLD
//!DESC Colour similarity threshold (lower = stricter, more pixel-faithful)
//!TYPE CONSTANT float
//!MINIMUM 0.01
//!MAXIMUM 1.0
0.1176470588
//!PARAM CORNER_ROUNDING
//!DESC Size of the corner cuts (0 = off/pure pixels, 1 = full)
//!TYPE CONSTANT float
//!MINIMUM 0.0
//!MAXIMUM 1.0
1.0
//!PARAM DOM_THRESHOLD
//!DESC Factor for dominant edge detection (lower = more corners are dominant)
//!TYPE CONSTANT float
//!MINIMUM 1.0
//!MAXIMUM 9.0
3.6
//!PARAM STEEP_THRESHOLD
//!DESC Factor for shallow/steep slope detection (lower = more long slopes)
//!TYPE CONSTANT float
//!MINIMUM 1.0
//!MAXIMUM 9.0
2.2
//!PARAM WEAK_CUT
//!DESC Cut size for non-dominant corners next to other corners (0 = none, 0.5 = 45 deg full)
//!TYPE CONSTANT float
//!MINIMUM 0.0
//!MAXIMUM 0.5
0.25
//!PARAM LINE_SMOOTHING
//!DESC Detect shallow/steep edges for longer, smoother slopes (0 off, 1 on)
//!TYPE CONSTANT int
//!MINIMUM 0
//!MAXIMUM 1
1
//!PARAM EDGE_SOFTNESS
//!DESC Anti-aliasing width of cut edges in output pixels (lower = sharper)
//!TYPE CONSTANT float
//!MINIMUM 0.25
//!MAXIMUM 2.0
1.0
//!HOOK MAIN
//!BIND HOOKED
//!SAVE GRID
//!WIDTH GAME_W
//!HEIGHT GAME_H
//!DESC CornerCut 5x - recover logical pixels
vec4 hook() {
    vec2 src  = 1.0 / HOOKED_pt;
    vec2 org  = clamp(vec2(ACTIVE_X, ACTIVE_Y) * src, vec2(0.0), src - 1.0);
    vec2 ext  = clamp(vec2(ACTIVE_W, ACTIVE_H) * src, vec2(1.0), src - org);
    vec2 grid = vec2(float(GAME_W), float(GAME_H));
    vec2 cell   = floor(HOOKED_pos * grid);
    vec2 centre = org + (cell + 0.5) * (ext / grid);
    vec2 lo     = floor(org);
    vec2 hi     = max(lo, ceil(org + ext) - 1.0);
    vec2 texel  = clamp(floor(centre), lo, hi);
    return HOOKED_tex((texel + 0.5) * HOOKED_pt);
}
// ============================================================================
// Pass 1b - votes + corner decisions, once per LOGICAL pixel
// Nothing here depends on the position inside the logical pixel, so it is done
// at GAME_W x GAME_H instead of once per output pixel in pass 2 (25 times per
// logical pixel).  Result is identical.
// ============================================================================
//!HOOK MAIN
//!BIND GRID
//!SAVE CORNERS
//!WIDTH GAME_W
//!HEIGHT GAME_H
//!COMPONENTS 4
//!DESC CornerCut 5x - corner votes and decisions
vec3 T[25];
vec3 px(vec2 p) {
    vec2 sz = GRID_size;
    return GRID_tex((clamp(p, vec2(0.0), sz - 1.0) + 0.5) / sz).rgb;
}
float cdist2(vec3 a, vec3 b) {
    vec3  d  = a - b;
    float rm = 0.5 * (a.r + b.r);
    return ((2.0 + rm) * d.r * d.r + 4.0 * d.g * d.g + (3.0 - rm) * d.b * d.b) * (1.0 / 9.0);
}
bool same(vec3 a, vec3 b) {
    return all(lessThanEqual(abs(a - b), vec3(NOISE_TOLERANCE)));
}
float cdist(vec3 a, vec3 b) {
    if (same(a, b)) return 0.0;
    return sqrt(cdist2(a, b));
}
// Optimization: Compare squared distances to avoid unnecessary sqrt()
bool eqc(vec3 a, vec3 b) {
    return cdist2(a, b) < EQ_THRESHOLD * EQ_THRESHOLD;
}
vec3 S(int fx, int fy, int dx, int dy) {
    return T[(fy * dy + 2) * 5 + (fx * dx + 2)];
}
int vote(int fx, int fy) {
    vec3 s0  = S(fx, fy,  0,  0);
    vec3 s1  = S(fx, fy,  1,  0);
    vec3 s2  = S(fx, fy,  1,  1);
    vec3 s3  = S(fx, fy,  0,  1);
    vec3 s4  = S(fx, fy, -1,  1);
    vec3 s5  = S(fx, fy, -1,  0);
    vec3 s7  = S(fx, fy,  0, -1);
    vec3 s8  = S(fx, fy,  1, -1);
    vec3 s10 = S(fx, fy,  2,  0);
    vec3 s11 = S(fx, fy,  2,  1);
    vec3 s13 = S(fx, fy,  1,  2);
    vec3 s14 = S(fx, fy,  0,  2);
    bool straight = (same(s0, s1) && same(s3, s2)) || (same(s0, s3) && same(s1, s2));
    if (straight || same(s0, s1) || same(s0, s3)) return 0;
    float da = cdist(s4, s0) + cdist(s0, s8) + cdist(s14, s2) + cdist(s2, s10) + 4.0 * cdist(s3, s1);
    float db = cdist(s5, s3) + cdist(s3, s13) + cdist(s7, s1) + cdist(s1, s11) + 4.0 * cdist(s0, s2);
    if (!(da < db)) return 0;
    return (DOM_THRESHOLD * da < db) ? 2 : 1;
}
// Decision part of the old corner(): 0 = no cut, otherwise
// 1 + la_idx + 3*lb_idx + 9*tint   (idx 0 -> 0.5, 1 -> 1.0, 2 -> WEAK_CUT;
// tint 0 -> horizontal neighbour, 1 -> vertical neighbour)
float corner_code(int v, int h, int vv, bool b1, bool b3) {
    if (CORNER_ROUNDING <= 0.0 || vv == 0) return 0.0;
    int fx = (h == 1) ? 1 : -1;
    int fy = (v == 1) ? 1 : -1;
    vec3 s0 = S(fx, fy,  0,  0);
    vec3 s1 = S(fx, fy,  1,  0);
    vec3 s2 = S(fx, fy,  1,  1);
    vec3 s3 = S(fx, fy,  0,  1);
    vec3 s4 = S(fx, fy, -1,  1);
    vec3 s5 = S(fx, fy, -1,  0);
    vec3 s7 = S(fx, fy,  0, -1);
    vec3 s8 = S(fx, fy,  1, -1);
    int li = 0;
    int lj = 0;
    if (LINE_SMOOTHING != 0) {
        float da = cdist(s1, s4);
        float db = cdist(s3, s8);
        bool shallow = (STEEP_THRESHOLD * da <= db) && !same(s0, s4) && !same(s5, s4);
        bool steep   = (STEEP_THRESHOLD * db <= da) && !same(s0, s8) && !same(s7, s8);
        if (shallow && !steep) li = 1;
        if (steep && !shallow) lj = 1;
    }
    bool full = (vv >= 2) || !((b1 && !eqc(s0, s4)) ||
                               (b3 && !eqc(s0, s8)) ||
                               (eqc(s4, s3) && eqc(s3, s2) && eqc(s2, s1) && eqc(s1, s8) && !eqc(s0, s2)));
    if (!full) { li = 2; lj = 2; }
    float la = ((li == 0) ? 0.5 : ((li == 1) ? 1.0 : WEAK_CUT)) * CORNER_ROUNDING;
    float lb = ((lj == 0) ? 0.5 : ((lj == 1) ? 1.0 : WEAK_CUT)) * CORNER_ROUNDING;
    if (la <= 0.0 || lb <= 0.0) return 0.0;
    float t = (cdist2(s0, s1) <= cdist2(s0, s3)) ? 0.0 : 1.0;
    return 1.0 + float(li + 3 * lj) + 9.0 * t;
}
vec4 hook() {
    vec2 cell = floor(GRID_pos * GRID_size);
    for (int j = 0; j < 5; j++) {
        for (int i = 0; i < 5; i++) {
            T[j * 5 + i] = px(cell + vec2(float(i - 2), float(j - 2)));
        }
    }
    int V0 = vote(-1, -1);
    int V1 = vote( 1, -1);
    int V2 = vote(-1,  1);
    int V3 = vote( 1,  1);
    return vec4(corner_code(0, 0, V0, V2 > 0, V1 > 0),
                corner_code(0, 1, V1, V3 > 0, V0 > 0),
                corner_code(1, 0, V2, V0 > 0, V3 > 0),
                corner_code(1, 1, V3, V1 > 0, V2 > 0));
}
// ============================================================================
// Pass 2 — edge-voted corner-cut upscale to 5x
// ============================================================================
//!HOOK MAIN
//!BIND GRID
//!BIND CORNERS
//!SAVE UP5
//!WIDTH GAME_W 5 *
//!HEIGHT GAME_H 5 *
//!DESC CornerCut 5x - upscale logical pixels
const float UP = 5.0;
vec3 px(vec2 p) {
    vec2 sz = GRID_size;
    return GRID_tex((clamp(p, vec2(0.0), sz - 1.0) + 0.5) / sz).rgb;
}
float idx_len(int k) {
    return ((k == 0) ? 0.5 : ((k == 1) ? 1.0 : WEAK_CUT)) * CORNER_ROUNDING;
}
// coverage of one corner cut; returns 0 for "no cut"
float cut_cov(vec2 f, float code, int v, int h) {
    if (code < 0.5) return 0.0;
    int i  = int(code + 0.5) - 1;
    int li = i % 3;
    int lj = (i / 3) % 3;
    vec2  at   = vec2(float(h), float(v));
    vec2  uv   = abs(f - at);
    vec2  n    = vec2(1.0 / idx_len(li), 1.0 / idx_len(lj));
    float dist = (1.0 - dot(n, uv)) / length(n);
    return clamp(0.5 + dist * UP / EDGE_SOFTNESS, 0.0, 1.0);
}
vec3 cut_tint(float code, int v, int h, vec3 nL, vec3 nR, vec3 nU, vec3 nD) {
    int tn = (int(code + 0.5) - 1) / 9;
    return (tn == 0) ? ((h == 1) ? nR : nL) : ((v == 1) ? nD : nU);
}
vec4 hook() {
    vec2 q    = GRID_pos * GRID_size;
    vec2 cell = floor(q);
    vec2 f    = q - cell;
    vec4 cd = CORNERS_tex((cell + 0.5) / CORNERS_size);
    vec3 C = px(cell);
    float bestCov = 0.0;
    vec3  bestCol = C;
    if (cd.x + cd.y + cd.z + cd.w > 0.5) {
        vec3 nL = px(cell + vec2(-1.0, 0.0));
        vec3 nR = px(cell + vec2( 1.0, 0.0));
        vec3 nU = px(cell + vec2( 0.0,-1.0));
        vec3 nD = px(cell + vec2( 0.0, 1.0));
        float cov;
        cov = cut_cov(f, cd.x, 0, 0);
        if (cov > bestCov) { bestCov = cov; bestCol = cut_tint(cd.x, 0, 0, nL, nR, nU, nD); }
        cov = cut_cov(f, cd.y, 0, 1);
        if (cov > bestCov) { bestCov = cov; bestCol = cut_tint(cd.y, 0, 1, nL, nR, nU, nD); }
        cov = cut_cov(f, cd.z, 1, 0);
        if (cov > bestCov) { bestCov = cov; bestCol = cut_tint(cd.z, 1, 0, nL, nR, nU, nD); }
        cov = cut_cov(f, cd.w, 1, 1);
        if (cov > bestCov) { bestCov = cov; bestCol = cut_tint(cd.w, 1, 1, nL, nR, nU, nD); }
    }
    return vec4(mix(C, bestCol, bestCov), 1.0);
}
// ============================================================================
// Pass 3 — composite into the original frame
// ============================================================================
//!HOOK MAIN
//!BIND HOOKED
//!BIND GRID
//!BIND UP5
//!DESC CornerCut 5x - composite game area
vec4 hook() {
    if (MODE == 0) return HOOKED_tex(HOOKED_pos);
    vec2 src = 1.0 / HOOKED_pt;
    vec2 org = clamp(vec2(ACTIVE_X, ACTIVE_Y) * src, vec2(0.0), src - 1.0);
    vec2 ext = clamp(vec2(ACTIVE_W, ACTIVE_H) * src, vec2(1.0), src - org);
    vec2 local = (HOOKED_pos * src - org) / ext;
    // outside the game area: the only case that needs the original frame
    if (any(lessThan(local, vec2(0.0))) || any(greaterThanEqual(local, vec2(1.0))))
        return HOOKED_tex(HOOKED_pos);
    if (MODE == 1) {
        vec2 cell = floor(local * GRID_size);
        return GRID_tex((cell + 0.5) / GRID_size);
    }
    vec2 S = UP5_size;
    if (FINAL_FILTER == 0) {
        vec2 cell = floor(local * S);
        return UP5_tex((cell + 0.5) / S);
    }
    // bilinear / sharp bilinear as ONE hardware bilinear read: sampling at
    // (base + 0.5 + w) / S gives mix(mix(a,b,w.x), mix(c,d,w.x), w.y), the same
    // 4-tap blend that used to be done by hand (edges clamp the same way).
    vec2 p    = local * S - 0.5;
    vec2 base = floor(p);
    vec2 w    = p - base;
    if (FINAL_FILTER == 2) {
        vec2 texelsPerPixel = clamp(S / ext, vec2(0.001), vec2(1.0));
        w = clamp((w - 0.5) / texelsPerPixel + 0.5, 0.0, 1.0);
    }
    return UP5_tex((base + 0.5 + w) / S);
}
