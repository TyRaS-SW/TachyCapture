// Port of Timothy Lottes' CRT shader
// Original shader by Timothy Lottes (public domain / original license)
// mpv port by the mpv-retro-shaders Contributors (c) 2022
// This file includes additional modifications by TyRaS-SW, 2026
//
// MSC performance rewrite v2: 4 texture reads per pixel instead of 168, scanline gain read
// from a precomputed table (_LT_G). Output identical to the previous version (max 1 level).
// NOTE: in this "fix" version nearest_emulated_sample() ignores its offset, so there is no
// horizontal blur between source pixels; restoring it would cost extra reads.
// Change history: see SHADER_HISTORY.txt.
//!HOOK MAIN
//!BIND MAIN
//!WIDTH 1351
//!HEIGHT 1
//!SAVE _LT_G
//!COMPONENTS 4
//!DESC Lottes scanline gain per virtual row (computed once, 1351x1)
// Parameters
#define HARD_SCAN -8.0
#define CURVATURE vec2(0.031, 0.041)
#define MASK_DARK 0.5
#define MASK_LIGHT 1.5
#define SHADOW_MASK 2
#define BRIGHTNESS_BOOST 1.0
#define HARD_BLOOM_SCAN -2.0
#define BLOOM_AMOUNT (1.0/16.0)
#define SHAPE 2.0

float gauss1d(float pos, float scale) {
    return exp2(scale * pow(abs(pos), SHAPE));
}

float scan_gain(float dst) {
    float tri = gauss1d(dst - 1.0, HARD_SCAN)
              + gauss1d(dst,       HARD_SCAN)
              + gauss1d(dst + 1.0, HARD_SCAN);
    float blm = gauss1d(dst - 2.0, HARD_BLOOM_SCAN)
              + gauss1d(dst - 1.0, HARD_BLOOM_SCAN)
              + gauss1d(dst,       HARD_BLOOM_SCAN)
              + gauss1d(dst + 1.0, HARD_BLOOM_SCAN)
              + gauss1d(dst + 2.0, HARD_BLOOM_SCAN);
    return tri + blm * BLOOM_AMOUNT;
}

// Same distance_to_texel().y as before, but only the row matters now.
float row_dst(float pos_y) {
    return -1.0 * fract(pos_y * MAIN_size.y - 0.5);
}

vec4 hook() {
	// texel i <-> virtual row i of the 2400x1350 grid (i = 1350 is the clamped bottom edge)
	float i = floor(MAIN_pos.x * 1351.0);
	float py = clamp((i + 0.5) / 1350.0, 0.0, 1.0);
	return vec4(scan_gain(row_dst(py)), 0.0, 0.0, 1.0);
}

//!HOOK MAIN
//!BIND MAIN
//!BIND _LT_G
//!WIDTH OUTPUT.w
//!HEIGHT OUTPUT.h
//!DESC CRT Lottes FIX-CIRCLES FULLSCREEN (full)

// Parameters
#define HARD_SCAN -8.0
#define CURVATURE vec2(0.031, 0.041)
#define MASK_DARK 0.5
#define MASK_LIGHT 1.5
#define SHADOW_MASK 2
#define BRIGHTNESS_BOOST 1.0
#define HARD_BLOOM_SCAN -2.0
#define BLOOM_AMOUNT (1.0/16.0)
#define SHAPE 2.0

#ifndef linearize
vec4 linearize(vec4 color) {
    const float _const_0_1 = 0.05958483740687370300;
    const float _const_1_1 = 0.87031054496765136718;
    color.rgb = max(color.rgb, 0.0);
    color.rgb = _const_1_1 * pow(color.rgb + vec3(_const_0_1), vec3(2.4));
    return color;
}
#endif

#ifndef delinearize
vec4 delinearize(vec4 color) {
    const float _const_0_2 = 0.05958483740687370300;
    const float _const_1_2 = 1.14901518821716308593;
    color.rgb = max(color.rgb, 0.0);
    color.rgb = pow(_const_1_2 * color.rgb, vec3(1.0/2.4)) - vec3(_const_0_2);
    return color;
}
#endif

// Sum of the 3 scanline weights used by the old tri()  (offsets -1, 0, +1)
// plus BLOOM_AMOUNT times the 5 bloom weights (offsets -2 ... +2).
// With all horizontal taps identical, tri()+bloom()*BLOOM_AMOUNT is exactly
// color * scan_gain(dst).
float gauss1d(float pos, float scale) {
    return exp2(scale * pow(abs(pos), SHAPE));
}

float scan_gain(float dst) {
    float tri = gauss1d(dst - 1.0, HARD_SCAN)
              + gauss1d(dst,       HARD_SCAN)
              + gauss1d(dst + 1.0, HARD_SCAN);
    float blm = gauss1d(dst - 2.0, HARD_BLOOM_SCAN)
              + gauss1d(dst - 1.0, HARD_BLOOM_SCAN)
              + gauss1d(dst,       HARD_BLOOM_SCAN)
              + gauss1d(dst + 1.0, HARD_BLOOM_SCAN)
              + gauss1d(dst + 2.0, HARD_BLOOM_SCAN);
    return tri + blm * BLOOM_AMOUNT;
}

// Same distance_to_texel().y as before, but only the row matters now.
float row_dst(float pos_y) {
    return -1.0 * fract(pos_y * MAIN_size.y - 0.5);
}

vec3 mask(vec2 pos) {
    vec3 m = vec3(MASK_DARK, MASK_DARK, MASK_DARK);
    if (SHADOW_MASK == 1) {
        float line = MASK_LIGHT;
        float odd = 0.0;
        if (fract(pos.x / 6.0) < 0.5) odd = 1.0;
        if (fract((pos.y + odd) / 2.0) < 0.5) line = MASK_DARK;
        pos.x = fract(pos.x / 3.0);
        if (pos.x < 1.0 / 3.0) m.r = MASK_LIGHT;
        else if (pos.x < 2.0 / 3.0) m.g = MASK_LIGHT;
        else m.b = MASK_LIGHT;
        m *= line;
    } else if (SHADOW_MASK == 2) {
        pos.x = fract(pos.x / 3.0);
        if (pos.x < 1.0 / 3.0) m.r = MASK_LIGHT;
        else if (pos.x < 2.0 / 3.0) m.g = MASK_LIGHT;
        else m.b = MASK_LIGHT;
    } else if (SHADOW_MASK == 3) {
        pos.x += pos.y * 3.0;
        pos.x = fract(pos.x / 6.0);
        if (pos.x < 1.0 / 3.0) m.r = MASK_LIGHT;
        else if (pos.x < 2.0 / 3.0) m.g = MASK_LIGHT;
        else m.b = MASK_LIGHT;
    } else if (SHADOW_MASK == 4) {
        pos = floor(pos * vec2(1.0, 0.5));
        pos.x += pos.y * 3.0;
        pos.x = fract(pos.x / 6.0);
        if (pos.x < 1.0 / 3.0) m.r = MASK_LIGHT;
        else if (pos.x < 2.0 / 3.0) m.g = MASK_LIGHT;
        else m.b = MASK_LIGHT;
    }

    return m;
}

// Curvature disabled: geometry is flat, external Form shaders handle shape.
vec2 bend_screen(vec2 pos) {
    return clamp(pos, 0.0, 1.0);
}

// gain = scan_gain() of this corner's row (shared by the 2 corners of a row).
vec4 calculate_crt(vec2 mpos, vec2 tsize, float scale_x, float scale_y, float gain) {
    vec2 pos = bend_screen(mpos);

    // One read (it used to be 42).  BRIGHTNESS_BOOST is applied before
    // linearize(), exactly like nearest_emulated_sample() did.
    vec3 c = BRIGHTNESS_BOOST * MAIN_tex(clamp(pos, 0.0, 1.0)).rgb;
    vec3 color = linearize(vec4(c, 1.0)).rgb * gain;

    #if SHADOW_MASK != 0
    vec2 m_pos = clamp(floor(mpos * tsize) + vec2(0.5, 0.5),
                       vec2(0.5), tsize - vec2(0.5));
    color *= mask(vec2(floor((m_pos.x - 0.5) / scale_x) + 0.5,
                       floor((m_pos.y - 0.5) / scale_y) + 0.5));
    #endif

    return delinearize(vec4(color, 1.0));
}

vec4 hook() {
    // Always virtual grid, without else
    vec2 virtual_size = vec2(2400.0, 1350.0);
    vec2 vpos = clamp(MAIN_pos * virtual_size,
                      vec2(0.5), virtual_size - vec2(0.5));
    vec2 p = vpos - vec2(0.5, 0.5);
    vec2 fpos = floor(p);
    vec2 f = fract(p);

    vec2 pos00 = clamp((fpos + vec2(0.5, 0.5)) / virtual_size, 0.0, 1.0);
    vec2 pos10 = clamp((fpos + vec2(1.5, 0.5)) / virtual_size, 0.0, 1.0);
    vec2 pos01 = clamp((fpos + vec2(0.5, 1.5)) / virtual_size, 0.0, 1.0);
    vec2 pos11 = clamp((fpos + vec2(1.5, 1.5)) / virtual_size, 0.0, 1.0);

    // pos00/pos10 share Y and pos01/pos11 share Y -> 2 scanline gains, not 4.
    // scan_gain only depends on the virtual row: read it from the 1351x1 table
    int iy = int(fpos.y);
    float g0 = texelFetch(_LT_G_raw, ivec2(iy, 0), 0).r;
    float g1 = texelFetch(_LT_G_raw, ivec2(min(iy + 1, 1350), 0), 0).r;

    vec4 c00 = calculate_crt(pos00, virtual_size, 1.0, 1.0, g0);
    vec4 c10 = calculate_crt(pos10, virtual_size, 1.0, 1.0, g0);
    vec4 c01 = calculate_crt(pos01, virtual_size, 1.0, 1.0, g1);
    vec4 c11 = calculate_crt(pos11, virtual_size, 1.0, 1.0, g1);

    return mix(mix(c00, c10, f.x), mix(c01, c11, f.x), f.y);
}
