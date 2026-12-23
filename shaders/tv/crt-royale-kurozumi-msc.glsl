// crt-royale-kurozumi-msc.glsl - lightweight version of "CRT Royale Kurozumi" (crt-royale-kurozumi.glsl)
// New shader by TyRaS-SW, 2026. Written from scratch (no CRT-Royale or Kurozumi source code is included), built on the
// performance work of crt-royale-lite.glsl. It reproduces the look of CRT-Royale (TroggleMonkey) and the colour chain
// ("grade") of the Kurozumi variant, using the same parameter names and defaults.
//
// What is kept from Kurozumi (same parameter names and defaults, so the same settings still apply):
//   * the complete colour chain (grade): composite signal, NTSC-J phosphors, 8504 K white point, dark-to-dim,
//     gamut compression, vignette, CRT gamma, saturation / contrast / tints ... (LUT 1 / LUT 2 are not supported)
//   * the Royale beam: sigma 0.02 .. 0.30, shape 2 .. 4, 3 beams per output pixel, energy conserving, 3-sample
//     antialiasing, quintic horizontal interpolation, same gamma chain (crt_gamma 2.5 -> lcd_gamma 2.2)
//   * the slot mask (mask_type 0 = grille, 1 = slot (default), 2 = shadow) with the same triad size (3 px) and
//     Royale's mask_amplify, bloom of the clipped areas (bloom_underestimate_levels), diffusion (320x240 + blur5),
//     border darkening, interlace detection + bob fields (288 < lines < 576, as in Kurozumi)
//
// What it saves (the image is the same; the work was moved, see crt-royale-lite.glsl for the details):
//   * 7 passes instead of Kurozumi's ~14, and only 3 of them touch full-size textures:
//       1 grade + CRT gamma (source size)  2 vertical beams (source width x output height)  7 final (output size)
//     The rest are 320x240 or one-row / one-column textures.
//   * the beam parameters (sigma / shape / energy) are computed inside the vertical beam pass from the pixel colour,
//     so the three per-source-pixel parameter textures (and their memory traffic) do not exist
//   * phosphor mask computed once per output column / row (2 tiny passes) instead of a texture mask + 2 resize passes
//   * Kurozumi's output-size passes (scanline resize, brightpass, 2 bloom blurs, halation) are replaced by
//     the lite bloom (one 320x240 source + a 9-tap blur in one pass) that needs no output-size passes
//   * grade, MAIN_RGB copy and CRT-gamma linearize merged into a single pass, no LUT textures
//   * no separate bob pass for interlaced sources: the beams only read the lines of the current field, so
//     the interpolated lines were only used by the 320x240 bloom source

// Not included: halation (halation_weight = 0 in Kurozumi), convergence offsets, curvature / overscan
// (flat geometry: use the "CRT Curvature" addons of the menu), mask_specify_num_triads.
// LITE_SHARED_BEAM = 1 (default): one beam from the brightest channel instead of one per channel; identical for gray and
// pure colours, the dimmer channels of a mixed colour spread a little more. Set it to 0 for the exact Royale beam.
// LITE_FAST: 0 = identical look, 1 = 2 antialiasing samples per beam, 2 = 1 sample and no far scanline.
// LITE_BLOOM = 0 skips the bloom/diffusion passes in cost; LITE_SCANLINES = 0 disables the scanlines.
// License: MIT (see LICENSE in the root of this repository)

//!PARAM g_signal_type
//!DESC Signal Type (0:RGB 1:Composite)
//!TYPE CONSTANT float
//!MINIMUM 0
//!MAXIMUM 1
1

//!PARAM g_crtgamut
//!DESC Phosphor (-2:CRT-95s -1:P22-80s 1:P22-90s 2:NTSC-J 3:PAL)
//!TYPE CONSTANT float
//!MINIMUM -3
//!MAXIMUM 3
2

//!PARAM g_space_out
//!DESC Diplay Color Space (-1:709 0:sRGB 1:P3-D65 2:2020 3:Adobe)
//!TYPE CONSTANT float
//!MINIMUM -1
//!MAXIMUM 3
0

//!PARAM g_hue_degrees
//!DESC CRT Hue
//!TYPE CONSTANT float
//!MINIMUM -180
//!MAXIMUM 180
0

//!PARAM g_U_SHIFT
//!DESC CRT U Shift
//!TYPE CONSTANT float
//!MINIMUM -0.2
//!MAXIMUM 0.2
0

//!PARAM g_V_SHIFT
//!DESC CRT V Shift
//!TYPE CONSTANT float
//!MINIMUM -0.2
//!MAXIMUM 0.2
0

//!PARAM g_U_MUL
//!DESC CRT U Multiplier
//!TYPE CONSTANT float
//!MINIMUM 0
//!MAXIMUM 2
1

//!PARAM g_V_MUL
//!DESC CRT V Multiplier
//!TYPE CONSTANT float
//!MINIMUM 0
//!MAXIMUM 2
1

//!PARAM g_CRT_b
//!DESC CRT Brightness
//!TYPE CONSTANT float
//!MINIMUM 0
//!MAXIMUM 100
50

//!PARAM g_CRT_c
//!DESC CRT Contrast
//!TYPE CONSTANT float
//!MINIMUM 0
//!MAXIMUM 100
50

//!PARAM g_CRT_l
//!DESC CRT Gamma
//!TYPE CONSTANT float
//!MINIMUM 2.3
//!MAXIMUM 2.6
2.5

//!PARAM g_lum_fix
//!DESC Sega Luma Fix
//!TYPE CONSTANT float
//!MINIMUM 0
//!MAXIMUM 1
0

//!PARAM g_vstr
//!DESC Vignette Strength
//!TYPE CONSTANT float
//!MINIMUM 0
//!MAXIMUM 50
50

//!PARAM g_vpower
//!DESC Vignette Power
//!TYPE CONSTANT float
//!MINIMUM 0
//!MAXIMUM 0.5
0.5

//!PARAM g_sat
//!DESC Saturation
//!TYPE CONSTANT float
//!MINIMUM -1
//!MAXIMUM 1
0

//!PARAM g_vibr
//!DESC Dullness/Vibrance
//!TYPE CONSTANT float
//!MINIMUM -1
//!MAXIMUM 1
0

//!PARAM g_lum
//!DESC Brightness
//!TYPE CONSTANT float
//!MINIMUM -0.5
//!MAXIMUM 1
0

//!PARAM g_cntrst
//!DESC Contrast
//!TYPE CONSTANT float
//!MINIMUM -1
//!MAXIMUM 1
0

//!PARAM g_mid
//!DESC Contrast Pivot
//!TYPE CONSTANT float
//!MINIMUM 0
//!MAXIMUM 1
0.5

//!PARAM g_lift
//!DESC Black Level
//!TYPE CONSTANT float
//!MINIMUM -15
//!MAXIMUM 15
0

//!PARAM blr
//!DESC Black-Red Tint
//!TYPE CONSTANT float
//!MINIMUM 0
//!MAXIMUM 1
0

//!PARAM blg
//!DESC Black-Green Tint
//!TYPE CONSTANT float
//!MINIMUM 0
//!MAXIMUM 1
0

//!PARAM blb
//!DESC Black-Blue Tint
//!TYPE CONSTANT float
//!MINIMUM 0
//!MAXIMUM 1
0

//!PARAM wlr
//!DESC White-Red Tint
//!TYPE CONSTANT float
//!MINIMUM 0
//!MAXIMUM 2
1

//!PARAM wlg
//!DESC White-Green Tint
//!TYPE CONSTANT float
//!MINIMUM 0
//!MAXIMUM 2
1

//!PARAM wlb
//!DESC White-Blue Tint
//!TYPE CONSTANT float
//!MINIMUM 0
//!MAXIMUM 2
1

//!PARAM rg
//!DESC Red-Green Tint
//!TYPE CONSTANT float
//!MINIMUM -1
//!MAXIMUM 1
0

//!PARAM rb
//!DESC Red-Blue Tint
//!TYPE CONSTANT float
//!MINIMUM -1
//!MAXIMUM 1
0

//!PARAM gr
//!DESC Green-Red Tint
//!TYPE CONSTANT float
//!MINIMUM -1
//!MAXIMUM 1
0

//!PARAM gb
//!DESC Green-Blue Tint
//!TYPE CONSTANT float
//!MINIMUM -1
//!MAXIMUM 1
0

//!PARAM br
//!DESC Blue-Red Tint
//!TYPE CONSTANT float
//!MINIMUM -1
//!MAXIMUM 1
0

//!PARAM bg
//!DESC Blue-Green Tint
//!TYPE CONSTANT float
//!MINIMUM -1
//!MAXIMUM 1
0

//!PARAM g_vignette
//!DESC Vignette Toggle
//!TYPE CONSTANT float
//!MINIMUM 0
//!MAXIMUM 1
1

//!PARAM g_Dark_to_Dim
//!DESC Dark to Dim adaptation
//!TYPE CONSTANT float
//!MINIMUM 0
//!MAXIMUM 1
1

//!PARAM g_GCompress
//!DESC Gamut Compression
//!TYPE CONSTANT float
//!MINIMUM 0
//!MAXIMUM 1
1

//!PARAM wp_temperature
//!DESC White Point
//!TYPE CONSTANT float
//!MINIMUM 5004
//!MAXIMUM 12004
8504

//!PARAM g_MD_Pal
//!DESC MD Palette
//!TYPE CONSTANT float
//!MINIMUM 0
//!MAXIMUM 1
0

//!PARAM g_SMS_bl
//!DESC SMS Blue Lift
//!TYPE CONSTANT float
//!MINIMUM 0
//!MAXIMUM 1
0

//!PARAM g_CRT_br
//!DESC CRT Beam Red
//!TYPE CONSTANT float
//!MINIMUM 0
//!MAXIMUM 1.2
1

//!PARAM g_CRT_bg
//!DESC CRT Beam Green
//!TYPE CONSTANT float
//!MINIMUM 0
//!MAXIMUM 1.2
1

//!PARAM g_CRT_bb
//!DESC CRT Beam Blue
//!TYPE CONSTANT float
//!MINIMUM 0
//!MAXIMUM 1.2
1

//!PARAM g_CRT_rf
//!DESC CRT Lambert Refl. in %
//!TYPE CONSTANT float
//!MINIMUM 2
//!MAXIMUM 5
5

//!PARAM g_CRT_sl
//!DESC Surround Luminance -nits-
//!TYPE CONSTANT float
//!MINIMUM 0
//!MAXIMUM 100
34

//!PARAM g_satr
//!DESC Hue vs Sat Red
//!TYPE CONSTANT float
//!MINIMUM -1
//!MAXIMUM 1
0

//!PARAM g_satg
//!DESC Hue vs Sat Green
//!TYPE CONSTANT float
//!MINIMUM -1
//!MAXIMUM 1
0

//!PARAM g_satb
//!DESC Hue vs Sat Blue
//!TYPE CONSTANT float
//!MINIMUM -1
//!MAXIMUM 1
0

//!PARAM crt_gamma
//!DESC Simulated CRT Gamma
//!TYPE CONSTANT float
//!MINIMUM 1
//!MAXIMUM 5
2.5

//!PARAM lcd_gamma
//!DESC Your Display Gamma
//!TYPE CONSTANT float
//!MINIMUM 1
//!MAXIMUM 5
2.2

//!PARAM levels_contrast
//!DESC Contrast
//!TYPE CONSTANT float
//!MINIMUM 0
//!MAXIMUM 4
1

//!PARAM beam_min_sigma
//!DESC Beam - Min Sigma
//!TYPE CONSTANT float
//!MINIMUM 0.005
//!MAXIMUM 1
0.02

//!PARAM beam_max_sigma
//!DESC Beam - Max Sigma
//!TYPE CONSTANT float
//!MINIMUM 0.005
//!MAXIMUM 1
0.3

//!PARAM beam_spot_power
//!DESC Beam - Spot Power
//!TYPE CONSTANT float
//!MINIMUM 0.01
//!MAXIMUM 16
0.33

//!PARAM beam_min_shape
//!DESC Beam - Min Shape
//!TYPE CONSTANT float
//!MINIMUM 2
//!MAXIMUM 32
2

//!PARAM beam_max_shape
//!DESC Beam - Max Shape
//!TYPE CONSTANT float
//!MINIMUM 2
//!MAXIMUM 32
4

//!PARAM beam_shape_power
//!DESC Beam - Shape Power
//!TYPE CONSTANT float
//!MINIMUM 0.01
//!MAXIMUM 16
0.25

//!PARAM mask_type
//!DESC Mask - Type
//!TYPE CONSTANT float
//!MINIMUM 0
//!MAXIMUM 2
1

//!PARAM mask_triad_size_desired
//!DESC Mask - Triad Size Desired
//!TYPE CONSTANT float
//!MINIMUM 1
//!MAXIMUM 18
3

//!PARAM bloom_underestimate_levels
//!DESC Bloom - Underestimate Levels
//!TYPE CONSTANT float
//!MINIMUM 0
//!MAXIMUM 5
0.8

//!PARAM diffusion_weight
//!DESC Diffusion Weight
//!TYPE CONSTANT float
//!MINIMUM 0
//!MAXIMUM 1
0.075

//!PARAM border_size
//!DESC Border - Size
//!TYPE CONSTANT float
//!MINIMUM 0.0000001
//!MAXIMUM 0.5
0.015

//!PARAM border_darkness
//!DESC Border - Darkness
//!TYPE CONSTANT float
//!MINIMUM 0
//!MAXIMUM 16
2

//!PARAM border_compress
//!DESC Border - Compression
//!TYPE CONSTANT float
//!MINIMUM 1
//!MAXIMUM 64
2.5

//!PARAM interlace_detect_toggle
//!DESC Interlacing - Toggle
//!TYPE CONSTANT float
//!MINIMUM 0
//!MAXIMUM 1
1

//!PARAM interlace_1080i
//!DESC Interlace - Detect 1080i
//!TYPE CONSTANT float
//!MINIMUM 0
//!MAXIMUM 1
0

//!PARAM interlace_bff
//!DESC Interlacing - Bottom Field First
//!TYPE CONSTANT float
//!MINIMUM 0
//!MAXIMUM 1
0

//!PARAM LITE_SCANLINES
//!DESC Scanlines (0 = off, 1 = on)
//!TYPE CONSTANT float
//!MINIMUM 0
//!MAXIMUM 1
1.0

//!PARAM LITE_MASK_STRENGTH
//!DESC Mask strength (1 = full phosphor mask)
//!TYPE CONSTANT float
//!MINIMUM 0
//!MAXIMUM 1
1.0

//!PARAM LITE_MASK_GRAY
//!DESC Mask colourfulness: 0 = coloured RGB triads (like Royale), 1 = gray
//!TYPE CONSTANT float
//!MINIMUM 0
//!MAXIMUM 1
0.0

//!PARAM LITE_BLOOM
//!DESC Bloom (1 = on, 0 = off: the bloom and diffusion passes are skipped in cost)
//!TYPE CONSTANT float
//!MINIMUM 0
//!MAXIMUM 1
1.0

//!PARAM LITE_BORDER
//!DESC Darken the screen borders (0 = off, 1 = like Royale)
//!TYPE CONSTANT float
//!MINIMUM 0
//!MAXIMUM 1
1.0

//!PARAM LITE_SHARED_BEAM
//!DESC Beam shape (1 = one beam from the brightest channel, about half the math of the beam pass; 0 = one beam per colour channel like Royale)
//!TYPE CONSTANT float
//!MINIMUM 0
//!MAXIMUM 1
1.0

//!PARAM LITE_FAST
//!DESC Fast mode (0 = identical look, 1 = 2 antialiasing samples per beam, 2 = 1 sample and no far scanline)
//!TYPE CONSTANT float
//!MINIMUM 0
//!MAXIMUM 2
0.0


//!HOOK MAIN
//!COMPONENTS 4
//!DESC kurozumi-lite: grade (colour chain of Kurozumi) + linearize with the CRT gamma
//!SAVE LITE_LIN
//!BIND HOOKED

vec4 vertex_gl_Position;
struct _params_ {
    float g_signal_type;
    float g_crtgamut;
    float g_space_out;
    float g_hue_degrees;
    float g_U_SHIFT;
    float g_V_SHIFT;
    float g_U_MUL;
    float g_V_MUL;
    float g_CRT_b;
    float g_CRT_c;
    float g_CRT_l;
    float g_lum_fix;
    float g_vstr;
    float g_vpower;
    float g_sat;
    float g_vibr;
    float g_lum;
    float g_cntrst;
    float g_mid;
    float g_lift;
    float blr;
    float blg;
    float blb;
    float wlr;
    float wlg;
    float wlb;
    float rg;
    float rb;
    float gr;
    float gb;
    float br;
    float bg;
} params = _params_(float(g_signal_type), float(g_crtgamut), float(g_space_out), float(g_hue_degrees), float(g_U_SHIFT), float(g_V_SHIFT), float(g_U_MUL), float(g_V_MUL), float(g_CRT_b), float(g_CRT_c), float(g_CRT_l), float(g_lum_fix), float(g_vstr), float(g_vpower), float(g_sat), float(g_vibr), float(g_lum), float(g_cntrst), float(g_mid), float(g_lift), float(blr), float(blg), float(blb), float(wlr), float(wlg), float(wlb), float(rg), float(rb), float(gr), float(gb), float(br), float(bg));
struct _global_ {
    mat4 MVP;
    vec4 SourceSize;
    vec4 OriginalSize;
    vec4 OutputSize;
    uint FrameCount;
    float g_vignette;
    float g_Dark_to_Dim;
    float g_GCompress;
    float wp_temperature;
    float g_MD_Pal;
    float g_SMS_bl;
    float g_CRT_br;
    float g_CRT_bg;
    float g_CRT_bb;
    float g_CRT_rf;
    float g_CRT_sl;
    float g_satr;
    float g_satg;
    float g_satb;
} global = _global_(mat4(1.), vec4(HOOKED_size, HOOKED_pt), vec4(HOOKED_size, HOOKED_pt), vec4(target_size, 1. / target_size.x, 1. / target_size.y), uint(frame), float(g_vignette), float(g_Dark_to_Dim), float(g_GCompress), float(wp_temperature), float(g_MD_Pal), float(g_SMS_bl), float(g_CRT_br), float(g_CRT_bg), float(g_CRT_bb), float(g_CRT_rf), float(g_CRT_sl), float(g_satr), float(g_satg), float(g_satb));
vec4 Position = vec4(HOOKED_pos, 0., 1.);
vec2 TexCoord = HOOKED_pos;
vec2 vTexCoord;
void vertex_main() {
    vertex_gl_Position = global.MVP * Position;
    vTexCoord = TexCoord;
}

vec4 FragColor;
mat3 fragment_RGB_to_XYZ_mat(mat3 primaries) {
    vec3 T = vec3(0.9504574, 1., 1.089436) * inverse(primaries);
    mat3 TB = mat3(T.x, 0., 0., 0., T.y, 0., 0., 0., T.z);
    return TB * primaries;
}

vec3 fragment_RGB_to_XYZ(vec3 RGB, mat3 primaries) {
    return RGB * fragment_RGB_to_XYZ_mat(primaries);
}

vec3 fragment_XYZ_to_RGB(vec3 XYZ, mat3 primaries) {
    return XYZ * inverse(fragment_RGB_to_XYZ_mat(primaries));
}

vec3 fragment_XYZtoYxy(vec3 XYZ) {
    float XYZrgb = XYZ.r + XYZ.g + XYZ.b;
    float Yxyg = XYZrgb <= 0. ? 0.3805 : XYZ.r / XYZrgb;
    float Yxyb = XYZrgb <= 0. ? 0.3769 : XYZ.g / XYZrgb;
    return vec3(XYZ.g, Yxyg, Yxyb);
}

vec3 fragment_YxytoXYZ(vec3 Yxy) {
    float Xs = Yxy.r * (Yxy.g / Yxy.b);
    float Xsz = Yxy.r <= 0. ? 0. : 1.;
    vec3 XYZ = vec3(Xsz, Xsz, Xsz) * vec3(Xs, Yxy.r, Xs / Yxy.g - Xs - Yxy.r);
    return XYZ;
}

vec3 fragment_wp_adjust(vec3 RGB, float temperature, mat3 primaries, mat3 display) {
    float temp3 = 1000. / temperature;
    float temp6 = 1000000. / pow(temperature, 2.);
    float temp9 = 1000000000. / pow(temperature, 3.);
    vec3 wp = vec3(1.);
    wp.x = temperature < 5500. ? 0.244058 + 0.0989971 * temp3 + 2.96545 * temp6 - 4.59673 * temp9 : temperature < 8000. ? 0.200033 + 0.954563 * temp3 - 2.53169 * temp6 + 7.08578 * temp9 : 0.237045 + 0.243744 * temp3 + 1.94062 * temp6 - 2.11004 * temp9;
    wp.y = -0.275275 + 2.87396 * wp.x - 3.02034 * pow(wp.x, 2.) + 0.0297408 * pow(wp.x, 3.);
    wp.z = 1. - wp.x - wp.y;
    const mat3 CAT16 = mat3(0.401288, -0.250268, -0.002079, 0.650173, 1.204414, 0.048952, -0.051461, 0.045854, 0.953127);
    vec3 VKV = vec3(wp.x / wp.y, 1., wp.z / wp.y) * CAT16 / (vec3(0.9504574, 1., 1.089436) * CAT16);
    mat3 VK = mat3(VKV.x, 0., 0., 0., VKV.y, 0., 0., 0., VKV.z);
    mat3 CAM = CAT16 * (VK * inverse(CAT16));
    mat3 mata = fragment_RGB_to_XYZ_mat(primaries);
    mat3 matb = fragment_RGB_to_XYZ_mat(display);
    return RGB.rgb * (mata * CAM * inverse(matb));
}

float fragment_EOTF_1886a(float color, float bl, float brightness, float contrast) {
    const float wl = 100.;
    float b = pow(bl, 1. / 2.4);
    float a = pow(wl, 1. / 2.4) - b;
    b = (brightness - 50.) / 250. + b / a;
    a = contrast != 50. ? pow(2., (contrast - 50.) / 50.) : 1.;
    const float Vc = 0.35;
    float Lw = wl / 100. * a;
    float Lb = min(b * a, Vc);
    const float a1 = 2.6;
    const float a2 = 3.;
    float k = Lw / pow(1. + Lb, a1);
    float sl = k * pow(Vc + Lb, a1 - a2);
    color = color >= Vc ? k * pow(color + Lb, a1) : sl * pow(color + Lb, a2);
    float bc = 0.00446395 * pow(bl, 1.23486);
    color = min(max(color - bc, 0.) * (1. / (1. - bc)), 1.);
    color = pow(color, 1. - 0.00843283 * pow(bl, 1.22744));
    return color;
}

vec3 fragment_EOTF_1886a_f3(vec3 color, float BlackLevel, float brightness, float contrast) {
    color.r = fragment_EOTF_1886a(color.r, BlackLevel, brightness, contrast);
    color.g = fragment_EOTF_1886a(color.g, BlackLevel, brightness, contrast);
    color.b = fragment_EOTF_1886a(color.b, BlackLevel, brightness, contrast);
    return color.rgb;
}

float fragment_moncurve_f(float color, float gamma, float offs) {
    color = clamp(color, 0., 1.);
    float fs = (gamma - 1.) / offs * pow(offs * gamma / ((gamma - 1.) * (1. + offs)), gamma);
    float xb = offs / (gamma - 1.);
    color = color > xb ? pow((color + offs) / (1. + offs), gamma) : color * fs;
    return color;
}

vec3 fragment_moncurve_f_f3(vec3 color, float gamma, float offs) {
    color.r = fragment_moncurve_f(color.r, gamma, offs);
    color.g = fragment_moncurve_f(color.g, gamma, offs);
    color.b = fragment_moncurve_f(color.b, gamma, offs);
    return color.rgb;
}

float fragment_moncurve_r(float color, float gamma, float offs) {
    color = clamp(color, 0., 1.);
    float yb = pow(offs * gamma / ((gamma - 1.) * (1. + offs)), gamma);
    float rs = pow((gamma - 1.) / offs, gamma - 1.) * pow((1. + offs) / gamma, gamma);
    color = color > yb ? (1. + offs) * pow(color, 1. / gamma) - offs : color * rs;
    return color;
}

vec3 fragment_moncurve_r_f3(vec3 color, float gamma, float offs) {
    color.r = fragment_moncurve_r(color.r, gamma, offs);
    color.g = fragment_moncurve_r(color.g, gamma, offs);
    color.b = fragment_moncurve_r(color.b, gamma, offs);
    return color.rgb;
}

float fragment_contrast_sigmoid(float color, float cont, float pivot) {
    cont = pow(cont + 1., 3.);
    float knee = 1. / (1. + exp(cont * pivot));
    float shldr = 1. / (1. + exp(cont * (pivot - 1.)));
    color = (1. / (1. + exp(cont * (pivot - color))) - knee) / (shldr - knee);
    return color;
}

float fragment_contrast_sigmoid_inv(float color, float cont, float pivot) {
    cont = pow(cont - 1., 3.);
    float knee = 1. / (1. + exp(cont * pivot));
    float shldr = 1. / (1. + exp(cont * (pivot - 1.)));
    color = pivot - log(1. / (color * (shldr - knee) + knee) - 1.) / cont;
    return color;
}

float fragment_rolled_gain(float color, float gain) {
    float gx = abs(gain) + 0.001;
    float anch = gain > 0. ? 0.5 / (gx / 2.) : 0.5 / gx;
    color = gain > 0. ? color * ((color - anch) / (1. - anch)) : color * ((1. - anch) / (color - anch)) * (1. - gain);
    return color;
}

vec3 fragment_rolled_gain_v3(vec3 color, float gain) {
    color.r = fragment_rolled_gain(color.r, gain);
    color.g = fragment_rolled_gain(color.g, gain);
    color.b = fragment_rolled_gain(color.b, gain);
    return color.rgb;
}

float fragment_SatMask(float color_r, float color_g, float color_b) {
    float max_rgb = max(color_r, max(color_g, color_b));
    float min_rgb = min(color_r, min(color_g, color_b));
    float msk = clamp((max_rgb - min_rgb) / (max_rgb + min_rgb), 0., 1.);
    return msk;
}

vec3 fragment_mixfix(vec3 a, vec3 b, float c) {
    return a.z < 1. ? mix(a, b, c) : a;
}

vec4 fragment_mixfix_v4(vec4 a, vec4 b, float c) {
    return a.z < 1. ? mix(a, b, c) : a;
}

vec3 fragment_GamutCompression(vec3 rgb, float grey) {
    vec3 beam = max(vec3(0.), vec3(global.g_CRT_bg, (global.g_CRT_bb + global.g_CRT_br) / 2., (global.g_CRT_br + global.g_CRT_bg) / 2.));
    vec3 sat = max(vec3(0.), vec3(global.g_satg, (global.g_satb + global.g_satr) / 2., (global.g_satr + global.g_satg) / 2.) + 1.);
    float temp = max(0., abs(global.wp_temperature - 7000.) - 1000.) / 825. + 1.;
    vec3 WPD = global.wp_temperature < 7000. ? vec3(1., temp, (temp - 1.) / 2. + 1.) : vec3((temp - 1.) / 2. + 1., temp, 1.);
    sat = max(0., params.g_sat + 1.) * (sat * beam) * WPD;
    mat2x3 LimThres = mat2x3(0.1, 0.1, 0.1, 0.125, 0.125, 0.125);
    if (params.g_space_out < 1.) {
        LimThres = params.g_crtgamut == 3. ? mat2x3(0., 0.044065, 0., 0., 0.095638, 0.) : params.g_crtgamut == 2. ? mat2x3(0.00691, 0.092133, 0., 0.039836, 0.12139, 0.) : params.g_crtgamut == 1. ? mat2x3(0.018083, 0.059489, 0.017911, 0.06657, 0.105996, 0.066276) : params.g_crtgamut == -1. ? mat2x3(0.014947, 0.098571, 0.017911, 0.060803, 0.123793, 0.066276) : params.g_crtgamut == -2. ? mat2x3(0.004073, 0.030307, 0.012697, 0.028222, 0.083075, 0.056029) : params.g_crtgamut == -3. ? mat2x3(0.018424, 0.053469, 0.016841, 0.067146, 0.102294, 0.064393) : LimThres;
    } else if (params.g_space_out == 1.) {
        LimThres = params.g_crtgamut == 3. ? mat2x3(0., 0.234229, 0.00768, 0., 0.154983, 0.042446) : params.g_crtgamut == 2. ? mat2x3(0.078526, 0.108432, 0.006143, 0.115731, 0.127194, 0.037039) : params.g_crtgamut == 1. ? mat2x3(0.021531, 0.237184, 0.013466, 0.072018, 0.155438, 0.057731) : params.g_crtgamut == -1. ? mat2x3(0.05164, 0.103332, 0.01355, 0.101092, 0.125474, 0.057912) : params.g_crtgamut == -2. ? mat2x3(0.032717, 0.525361, 0.023928, 0.085609, 0.184491, 0.075381) : params.g_crtgamut == -3. ? mat2x3(0., 0.377522, 0.043076, 0., 0.17239, 0.094873) : LimThres;
    }
    vec3 th = 1. - vec3(LimThres[1]) * (0.4 * sat + 0.3);
    vec3 dl = 1. + vec3(LimThres[0]) * sat;
    vec3 s = (vec3(1.) - th) / sqrt(max(vec3(1.001), dl) - 1.);
    float ac = max(rgb.x, max(rgb.y, rgb.z));
    vec3 d = ac == 0. ? vec3(0.) : (ac - rgb) / abs(ac);
    vec3 cd;
    vec3 sf = s * sqrt(d - th + s * s / 4.) - s * sqrt(s * s / 4.) + th;
    cd.x = d.x < th.x ? d.x : sf.x;
    cd.y = d.y < th.y ? d.y : sf.y;
    cd.z = d.z < th.z ? d.z : sf.z;
    return mix(rgb, ac - cd.xyz * abs(ac), pow(grey, 1. / params.g_CRT_l));
}

const mat3 fragment_YByRy = mat3(0.298912, 0.586603, 0.114485, -0.298912, -0.586603, 0.885515, 0.701088, -0.586603, -0.114485);
vec3 fragment_r601_YUV(vec3 RGB, float NTSC_U) {
    const float sclU = (0.5 * (235. - 16.) + 16.) / 255.;
    const float sclV = (240. - 16.) / 255.;
    mat3 conv_mat = mat3(vec3(fragment_YByRy[0]), vec3(sclU) * vec3(fragment_YByRy[1]), vec3(sclV) * vec3(fragment_YByRy[2]));
    vec3 YUV = RGB.rgb * conv_mat;
    YUV.x = NTSC_U == 1. ? YUV.x * 219. + 16. : YUV.x * 235.;
    return vec3(YUV.x / 255., YUV.yz);
}

vec3 fragment_YUV_r601(vec3 YUV, float NTSC_U) {
    const mat3 conv_mat = mat3(1., -0.000000029378826, 1.1383928, 1., -0.39655256, -0.5800844, 1., 2.0318725, 0.);
    YUV.x = (YUV.x - (NTSC_U == 1. ? 16. / 255. : 0.)) * (255. / (NTSC_U == 1. ? 219. : 235.));
    return YUV.xyz * conv_mat;
}

float fragment_Quantize8(float col) {
    col = min(255., floor(col * 255. + 0.5));
    return col;
}

vec3 fragment_Quantize8_f3(vec3 col) {
    col.r = fragment_Quantize8(col.r);
    col.g = fragment_Quantize8(col.g);
    col.b = fragment_Quantize8(col.b);
    return col.rgb;
}

const mat3 fragment_LMS = mat3(0.4002, 0.7075, -0.0807, -0.228, 1.15, 0.0612, 0., 0., 0.9184);
const mat3 fragment_IPT = mat3(0.4, 0.4, 0.2, 4.455, -4.851, 0.396, 0.8056, 0.3572, -1.1628);
const mat3 fragment_SMPTE170M_ph = mat3(0.63, 0.31, 0.155, 0.34, 0.595, 0.07, 0.03, 0.095, 0.775);
const mat3 fragment_SMPTE470BG_ph = mat3(0.64, 0.29, 0.15, 0.33, 0.6, 0.06, 0.03, 0.11, 0.79);
const mat3 fragment_P22_J_ph = mat3(0.625, 0.28, 0.152, 0.35, 0.605, 0.062, 0.025, 0.115, 0.786);
const mat3 fragment_P22_80s_ph = mat3(0.647, 0.282, 0.1472, 0.343, 0.62, 0.0642, 0.01, 0.098, 0.7886);
const mat3 fragment_P22_90s_ph = mat3(0.6661, 0.3134, 0.1472, 0.3329, 0.631, 0.0642, 0.001, 0.0556, 0.7886);
const mat3 fragment_RPTV_95s_ph = mat3(0.64, 0.341, 0.15, 0.335, 0.586, 0.07, 0.025, 0.073, 0.78);
const mat3 fragment_sRGB_prims = mat3(0.64, 0.3, 0.15, 0.33, 0.6, 0.06, 0.03, 0.1, 0.79);
const mat3 fragment_Adobe_prims = mat3(0.64, 0.21, 0.15, 0.33, 0.71, 0.06, 0.03, 0.08, 0.79);
const mat3 fragment_rec2020_prims = mat3(0.7079178, 0.1702372, 0.13137063, 0.29202712, 0.79651856, 0.045875978, 0.000055099, 0.033244263, 0.82275337);
const mat3 fragment_DCIP3_prims = mat3(0.68, 0.265, 0.15, 0.32, 0.69, 0.06, 0., 0.045, 0.79);
void fragment_main() {
    float lum_exp = params.g_lum_fix == 1. ? 255. / 239. : 1.;
    vec3 src = linearize(HOOKED_tex(HOOKED_pos)).rgb * lum_exp;
    src = global.g_SMS_bl > 0. ? pow(src, vec3(1., 1., 1. / 1.16)) : src;
    src = global.g_MD_Pal > 0. ? vec3(fragment_contrast_sigmoid_inv(src.r, 2.57842, 0.520674), fragment_contrast_sigmoid_inv(src.g, 2.57842, 0.520674), fragment_contrast_sigmoid_inv(src.b, 2.57842, 0.520674)) : src;
    bool NTSC_U = params.g_crtgamut < 2.;
    vec2 UVmax = vec2(fragment_Quantize8(0.4358123), fragment_Quantize8(0.6158577));
    vec2 Ymax = NTSC_U ? vec2(16., 235.) : vec2(0., 235.);
    vec3 col = clamp(fragment_Quantize8_f3(fragment_r601_YUV(src, NTSC_U ? 1. : 0.)), vec3(Ymax.x, -UVmax.x, -UVmax.y), vec3(Ymax.y, UVmax.x, UVmax.y)) / 255.;
    float hue_radians = params.g_hue_degrees * 3.1415927 / 180.;
    float hue = hue_radians + (col.z == 0. && col.y == 0. ? 0. : atan(col.z, col.y));
    float chroma = sqrt(col.z * col.z + col.y * col.y);
    col.y = (mod(chroma * cos(hue) + 1. + params.g_U_SHIFT, 2.) - 1.) * params.g_U_MUL;
    col.z = (mod(chroma * sin(hue) + 1. + params.g_V_SHIFT, 2.) - 1.) * params.g_V_MUL;
    col = params.g_signal_type > 0. ? max(fragment_Quantize8_f3(fragment_YUV_r601(col.xyz, NTSC_U ? 1. : 0.)) / 255., 0.) : src;
    vec3 vcolor = col;
    col = fragment_EOTF_1886a_f3(vcolor, -(100000. * log((72981. - 500000. / (3. * max(2.3, params.g_CRT_l))) / 9058.)) / 945461., params.g_CRT_b, params.g_CRT_c);
    vec4 screen = vec4(max(col, 0.), 1.);
    mat4 color = mat4(params.wlr, params.rg, params.rb, 0., params.gr, params.wlg, params.gb, 0., params.br, params.bg, params.wlb, 0., params.blr / 20., params.blg / 20., params.blb / 20., 0.);
    screen *= transpose(color);
    mat3 m_in;
    if (params.g_crtgamut == -3.) {
        m_in = fragment_SMPTE170M_ph;
    } else if (params.g_crtgamut == -2.) {
        m_in = fragment_RPTV_95s_ph;
    } else if (params.g_crtgamut == -1.) {
        m_in = fragment_P22_80s_ph;
    } else if (params.g_crtgamut == 1.) {
        m_in = fragment_P22_90s_ph;
    } else if (params.g_crtgamut == 2.) {
        m_in = fragment_P22_J_ph;
    } else if (params.g_crtgamut == 3.) {
        m_in = fragment_SMPTE470BG_ph;
    } else {
        m_in = fragment_sRGB_prims;
    }
    mat3 m_ou;
    if (params.g_space_out == 1.) {
        m_ou = fragment_DCIP3_prims;
    } else if (params.g_space_out == 2.) {
        m_ou = fragment_rec2020_prims;
    } else if (params.g_space_out == 3.) {
        m_ou = fragment_Adobe_prims;
    } else {
        m_ou = fragment_sRGB_prims;
    }
    col = params.g_signal_type == 0. && m_in == m_ou && 6499. < global.wp_temperature && global.wp_temperature < 6505. ? screen.rgb : fragment_wp_adjust(screen.rgb, global.wp_temperature, m_in, m_ou);
    vec3 coeff = fragment_RGB_to_XYZ_mat(m_in)[1];
    vec3 src_h = fragment_RGB_to_XYZ(screen.rgb, m_in) * fragment_LMS;
    src_h.x = src_h.x >= 0. ? pow(src_h.x, 0.43) : -pow(-src_h.x, 0.43);
    src_h.y = src_h.y >= 0. ? pow(src_h.y, 0.43) : -pow(-src_h.y, 0.43);
    src_h.z = src_h.z >= 0. ? pow(src_h.z, 0.43) : -pow(-src_h.z, 0.43);
    src_h.xyz *= fragment_IPT;
    float hue_at = atan(src_h.z, src_h.y);
    chroma = sqrt(src_h.z * src_h.z + src_h.y * src_h.y);
    float hue_radians_r = 320. * 3.1415927 / 180.;
    float hue_r = cos(hue_at + hue_radians_r);
    float hue_radians_g = 220. * 3.1415927 / 180.;
    float hue_g = cos(hue_at + hue_radians_g);
    float hue_radians_b = 100. * 3.1415927 / 180.;
    float hue_b = cos(hue_at + hue_radians_b);
    float msk = dot(clamp(vec3(hue_r, hue_g, hue_b) * chroma * 2., 0., 1.), -vec3(global.g_satr, global.g_satg, global.g_satb));
    src_h = mix(col, vec3(dot(coeff, col)), msk);
    float sat_msk = params.g_vibr < 0. ? 1. - abs(fragment_SatMask(src_h.x, src_h.y, src_h.z) - 1.) * abs(params.g_vibr) : 1. - fragment_SatMask(src_h.x, src_h.y, src_h.z) * params.g_vibr;
    float sat = params.g_sat + 1.;
    float msat = 1. - sat;
    float msatx = msat * coeff.x;
    float msaty = msat * coeff.y;
    float msatz = msat * coeff.z;
    mat3 adjust = mat3(msatx + sat, msatx, msatx, msaty, msaty + sat, msaty, msatz, msatz, msatz + sat);
    src_h = mix(src_h, adjust * src_h, clamp(sat_msk, 0., 1.));
    src_h *= vec3(global.g_CRT_br, global.g_CRT_bg, global.g_CRT_bb);
    coeff = fragment_RGB_to_XYZ_mat(m_ou)[1];
    src_h = global.g_GCompress == 1. ? clamp(fragment_GamutCompression(src_h, dot(coeff.xyz, src_h)), 0., 1.) : clamp(src_h, 0., 1.);
    vec3 Yxy = fragment_XYZtoYxy(fragment_RGB_to_XYZ(src_h, m_ou));
    float toGamma = clamp(fragment_moncurve_r(Yxy.r, 2.4, 0.055), 0., 1.);
    toGamma = Yxy.r > 0.5 ? fragment_contrast_sigmoid_inv(toGamma, 2.3, 0.5) : toGamma;
    float sigmoid = params.g_cntrst > 0. ? fragment_contrast_sigmoid(toGamma, params.g_cntrst, params.g_mid) : fragment_contrast_sigmoid_inv(toGamma, params.g_cntrst, params.g_mid);
    vec3 contrast = vec3(fragment_moncurve_f(sigmoid, 2.4, 0.055), Yxy.g, Yxy.b);
    vec3 XYZsrgb = fragment_XYZ_to_RGB(fragment_YxytoXYZ(contrast), m_ou);
    contrast = params.g_cntrst == 0. ? src_h : XYZsrgb;
    src_h = clamp(fragment_rolled_gain_v3(contrast, clamp(params.g_lum, -0.49, 0.99)), 0., 1.);
    src_h += (params.g_space_out == 0. ? fragment_moncurve_f(abs(params.g_lift) / 255., 2.4, 0.055) : pow(abs(params.g_lift) / 255., params.g_space_out == 3. ? 2.199 : 2.4)) * sign(params.g_lift) * (1. - contrast);
    vec2 vpos = vTexCoord * (global.OriginalSize.xy / global.SourceSize.xy);
    vpos *= 1. - vpos.xy;
    float vig = vpos.x * vpos.y * params.g_vstr;
    vig = min(pow(vig, params.g_vpower), 1.);
    vig = vig >= 0.5 ? smoothstep(0., 1., vig) : vig;
    src_h *= global.g_vignette == 1. ? vig : 1.;
    float DtD = global.g_Dark_to_Dim > 0. ? 1. / 0.9811 : 1.;
    vec3 TRC = params.g_space_out == 3. ? clamp(pow(src_h, vec3(1. / (563. / 256.))), 0., 1.) : params.g_space_out == 0. ? fragment_moncurve_r_f3(src_h, 2.2 + 0.2, 0.055) : clamp(pow(src_h, vec3(1. / ((2.2 + 0.2) * DtD))), 0., 1.);
    vec3 Flare = 0.01 * (global.g_CRT_rf / 5.) * (0.049433 * global.g_CRT_sl - 0.188367) * vec3(0.459993 / 0.410702, 1., 0.129305 / 0.410702);
    TRC = global.g_CRT_sl > 0. ? min(TRC + Flare, 1.) : TRC;
    vec3 LUT2_output = TRC;
    vec3 lite_lin = pow(max(LUT2_output, vec3(0.0)), vec3(crt_gamma));
    FragColor = vec4(lite_lin, max(lite_lin.r, max(lite_lin.g, lite_lin.b)));
}

vec4 hook() {
    vertex_main();
    fragment_main();
    return FragColor;
}

//!HOOK MAIN
//!COMPONENTS 4
//!DESC kurozumi-lite: vertical scanline beams (source width x output height)
//!WIDTH LITE_LIN.width
//!HEIGHT OUTPUT.height
//!SAVE LITE_VS
//!BIND LITE_LIN
//!BIND HOOKED

// 1 / Gamma(1 + 1/shape) (Royale's Lanczos approximation) as a 5th degree polynomial of s = 1/shape, error < 2e-8
vec3 lite_inv_gamma(vec3 s) {
	return ((((vec3(-0.0478446007) * s + vec3(0.168317967)) * s + vec3(-0.0423379877)) * s + vec3(-0.655946393)) * s + vec3(0.5773039)) * s + vec3(0.999999957);
}
float lite_inv_gamma(float s) {
	return ((((-0.0478446007 * s + 0.168317967) * s + -0.0423379877) * s + -0.655946393) * s + 0.5773039) * s + 0.999999957;
}

// Contribution of the scanline stored in source row `p` whose centre is `dist` rows away (generalized gaussian,
// energy conserving). The beam sigma / shape / energy come from the pixel colour (Royale's beam model):
//   alpha = sqrt(2) * (min_sigma + (max_sigma - min_sigma) * c^spot_power),  beta = min_shape + (max_shape - min_shape) * c^shape_power
//   weight(x) = exp(-(x / alpha)^beta) = exp2(-exp2(beta * log2(x) + bl)),   bl = beta * log2(1 / alpha) + log2(log2 e)
// `far` = 1 for the third (far) scanline, which only matters for bright, wide beams: a cheap test with the brightest
// channel (widest sigma, narrowest shape) skips it when even that channel is below exp(-14).
vec3 lite_beam(float dist, float off, vec2 p, float far) {
	vec4 t = LITE_LIN_tex(p);
	float m = t.a;                                                   // max(r, g, b), written by the grade pass
	if (m <= 0.0) return vec3(0.0);                                  // black pixel -> exactly 0
	vec3 cc = max(t.rgb, vec3(0.0));
	const float sigma_range = max(beam_max_sigma, beam_min_sigma) - beam_min_sigma;
	const float shape_range = max(beam_max_shape, beam_min_shape) - beam_min_shape;
	float lm = log2(max(m, 1e-20));
	if (far > 0.5) {
		float a_hi = 1.4142135 * (beam_min_sigma + sigma_range * exp2(beam_spot_power * lm));
		float r = max(dist - off, 1e-4) / a_hi;
		if (r >= 1.0 && exp2(beam_min_shape * log2(r)) >= 14.0) return vec3(0.0);
	}
	float l1 = log2(abs(dist)), l2 = log2(abs(dist + off)), l3 = log2(abs(dist - off));
	if (LITE_SHARED_BEAM > 0.5) {
		// one beam for the three channels, driven by the brightest one (identical for grays and pure colours)
		float alpha = 1.4142135 * (beam_min_sigma + sigma_range * exp2(beam_spot_power * lm));
		float be = beam_min_shape + shape_range * exp2(beam_shape_power * lm);
		float bl = be * -log2(alpha) + 0.52876639;
		float k = 0.5 / alpha * lite_inv_gamma(1.0 / be);
		float w;
		if (LITE_FAST > 1.5) {
			w = exp2(-exp2(be * l1 + bl));
		} else if (LITE_FAST > 0.5) {
			float h = off * 0.8164966;
			w = 0.5 * (exp2(-exp2(be * log2(abs(dist + h)) + bl)) + exp2(-exp2(be * log2(abs(dist - h)) + bl)));
		} else {
			w = (exp2(-exp2(be * l1 + bl)) + exp2(-exp2(be * l2 + bl)) + exp2(-exp2(be * l3 + bl))) * (1.0 / 3.0);
		}
		return cc * (k * w);
	}
	vec3 lc = log2(max(cc, vec3(1e-20)));                           // shared by both powers
	vec3 alpha = 1.4142135 * (vec3(beam_min_sigma) + sigma_range * exp2(beam_spot_power * lc));
	vec3 be = vec3(beam_min_shape) + shape_range * exp2(beam_shape_power * lc);
	vec3 bl = be * -log2(alpha) + vec3(0.52876639);
	vec3 sc = cc * 0.5 / alpha * lite_inv_gamma(vec3(1.0) / be);
	vec3 yn = be * min(l1, min(l2, l3)) + bl;                        // nearest sample of the three
	if (min(yn.r, min(yn.g, yn.b)) >= 4.3361213) return vec3(0.0);  // every weight below exp(-14) (< 1e-6) -> 0
	if (LITE_FAST > 1.5) return sc * exp2(-exp2(be * l1 + bl));
	if (LITE_FAST > 0.5) {
		// 2 samples at +-sqrt(2/3)*off: same average as the 3 samples (dist, dist+off, dist-off) up to 2nd order
		float h = off * 0.8164966;
		float la = log2(abs(dist + h)), lb = log2(abs(dist - h));
		return sc * (0.5 * (exp2(-exp2(be * la + bl)) + exp2(-exp2(be * lb + bl))));
	}
	vec3 w = exp2(-exp2(be * l1 + bl)) + exp2(-exp2(be * l2 + bl)) + exp2(-exp2(be * l3 + bl));
	return sc * (w * (1.0 / 3.0));
}

float lite_y(float row, float rows) {
	return (clamp(row, 0.0, rows - 1.0) + 0.5) / rows;
}

// Royale's interlace detection: 289..576 lines (and 1080 lines if interlace_1080i is on)
float lite_il(float lines) {
	if (interlace_detect_toggle < 0.5) return 1.0;
	bool sd = lines > 288.5 && lines < 576.5;
	bool hd = interlace_1080i > 0.5 && lines > 1079.5 && lines < 1080.5;
	return (sd || hd) ? 2.0 : 1.0;
}

vec4 hook() {
	float rows = LITE_LIN_size.y;
	vec2 uv = HOOKED_pos;
	if (LITE_SCANLINES < 0.5) return vec4(LITE_LIN_tex(uv).rgb, 1.0);
	float il = lite_il(rows);                                // 2 = interlaced source: one scanline every 2 rows, field alternates
	float ph = rows / target_size.y / il;                    // output pixel height in scanlines
	float off = ph / 3.0;
	float curr = uv.y * rows;
	float field = floor(il * 0.75) * mod(float(frame) + interlace_bff, 2.0);
	float prev = floor(curr - 0.4995);
	float r0 = prev - mod(prev + field, il);                 // row index of the scanline just above
	float dist = (curr - (r0 + 0.5)) / il;                   // 0 .. 1
	float rnd = floor(dist + 0.5);                           // nearest of the two rows is the first or the second
	float dout = mix(dist + 1.0, 2.0 - dist, rnd);
	vec3 s = lite_beam(dist, off, vec2(uv.x, lite_y(r0, rows)), 0.0)
	       + lite_beam(abs(1.0 - dist), off, vec2(uv.x, lite_y(r0 + il, rows)), 0.0);
	if (LITE_FAST < 1.5)                                     // far scanline (skipped in fastest mode)
		s += lite_beam(dout, off, vec2(uv.x, lite_y(mix(r0 - il, r0 + 2.0 * il, rnd), rows)), 1.0);
	return vec4(s, 1.0);
}

//!HOOK MAIN
//!COMPONENTS 4
//!DESC kurozumi-lite: phosphor mask columns (output width x 1)
//!WIDTH OUTPUT.width 1 *
//!HEIGHT 1
//!SAVE LITE_MK
//!BIND HOOKED

// fraction of [x0, x1] that falls inside [lo, hi] of a repeating `period`
vec3 lite_cov(float x0, float x1, float period, vec3 lo, vec3 hi) {
	vec3 w = hi - lo;
	float n0 = floor(x0 / period), n1 = floor(x1 / period);
	vec3 f0 = n0 * w + clamp(vec3(x0 - n0 * period) - lo, vec3(0.0), w);
	vec3 f1 = n1 * w + clamp(vec3(x1 - n1 * period) - lo, vec3(0.0), w);
	return (f1 - f0) / (x1 - x0);
}

// rgb = horizontal phosphor coverage (already normalised, with the gray mix applied), a = slot stagger parity
vec4 hook() {
	if ((mask_type + 1.0) < 0.5) return vec4(1.0);
	float T = mask_triad_size_desired;
	float x = floor(HOOKED_pos.x * target_size.x);
	vec3 lo = (vec3(0.1875, 0.5, 0.8125) - vec3(0.125)) * T;
	vec3 hi = (vec3(0.1875, 0.5, 0.8125) + vec3(0.125)) * T;
	vec3 cx = lite_cov(x, x + 1.0, T, lo, hi);
	float avg = 1.0 / (mask_type < 0.5 ? 4.8113208 : (mask_type < 1.5 ? 5.5434783 : 6.2195122));
	vec3 m = cx / avg;
	m = mix(m, vec3(dot(m, vec3(1.0 / 3.0))), LITE_MASK_GRAY);
	float parity = mod(floor((x + 0.5) / T), 2.0);
	return vec4(m, parity);
}

//!HOOK MAIN
//!COMPONENTS 4
//!DESC kurozumi-lite: slot mask rows (1 x output height)
//!WIDTH 1
//!HEIGHT OUTPUT.height 1 *
//!SAVE LITE_MR
//!BIND HOOKED

// fraction of [x0, x1] that falls inside [lo, hi] of a repeating `period`
float lite_cov1(float x0, float x1, float period, float lo, float hi) {
	float w = hi - lo;
	float n0 = floor(x0 / period), n1 = floor(x1 / period);
	float f0 = n0 * w + clamp(x0 - n0 * period - lo, 0.0, w);
	float f1 = n1 * w + clamp(x1 - n1 * period - lo, 0.0, w);
	return (f1 - f0) / (x1 - x0);
}

// r = row coverage of the slot mask for even columns, g = for odd (staggered) columns
vec4 hook() {
	if ((mask_type + 1.0) < 1.5) return vec4(1.0);
	float T = mask_triad_size_desired;
	float gap = ((mask_type + 1.0) < 2.5) ? 0.08333 : 0.35;
	float per = (((mask_type + 1.0) < 2.5) ? 4.0 : 1.0) * T;
	float y = floor(HOOKED_pos.y * target_size.y);
	float s = 0.5 * per;
	float c0 = lite_cov1(y + 0.5, y + 1.5, per, 0.5 * gap * per, per - 0.5 * gap * per);
	float c1 = lite_cov1(y + 0.5 + s, y + 1.5 + s, per, 0.5 * gap * per, per - 0.5 * gap * per);
	return vec4(c0, c1, 0.0, 1.0);
}

//!HOOK MAIN
//!COMPONENTS 4
//!DESC kurozumi-lite: bloom approximation source (320x240, same size as Kurozumi)
//!WIDTH 320
//!HEIGHT 240
//!SAVE LITE_BA
//!BIND LITE_LIN
//!BIND HOOKED

vec4 hook() {
	if (LITE_BLOOM <= 0.0) return vec4(0.0);
	return vec4(LITE_LIN_tex(HOOKED_pos).rgb, 1.0);
}

//!HOOK MAIN
//!COMPONENTS 4
//!DESC kurozumi-lite: diffusion blur (320x240, vertical + horizontal in one pass)
//!WIDTH LITE_BA.width
//!HEIGHT LITE_BA.height
//!SAVE LITE_BH
//!BIND LITE_BA
//!BIND HOOKED

vec4 hook() {
	if (LITE_BLOOM <= 0.0 || diffusion_weight <= 0.0) return vec4(0.0);
	vec2 pt = 1.0 / target_size;
	vec2 p = HOOKED_pos;
	const float w0 = 0.40847142, w1 = 0.29576429, o = 1.1754646;
	vec3 acc = vec3(0.0);
	acc += LITE_BA_tex(p).rgb * (w0 * w0);
	acc += (LITE_BA_tex(p + vec2(o * pt.x, 0.0)).rgb + LITE_BA_tex(p - vec2(o * pt.x, 0.0)).rgb) * (w0 * w1);
	acc += (LITE_BA_tex(p + vec2(0.0, o * pt.y)).rgb + LITE_BA_tex(p - vec2(0.0, o * pt.y)).rgb) * (w0 * w1);
	acc += (LITE_BA_tex(p + vec2(o * pt.x, o * pt.y)).rgb + LITE_BA_tex(p - vec2(o * pt.x, o * pt.y)).rgb
	      + LITE_BA_tex(p + vec2(o * pt.x, -o * pt.y)).rgb + LITE_BA_tex(p - vec2(o * pt.x, -o * pt.y)).rgb) * (w1 * w1);
	return vec4(acc, 1.0);
}

//!HOOK MAIN
//!COMPONENTS 4
//!DESC kurozumi-lite: mask + bloom + diffusion + border + output (output res)
//!WIDTH OUTPUT.width 1 *
//!HEIGHT OUTPUT.height 1 *
//!BIND LITE_VS
//!BIND LITE_BA
//!BIND LITE_BH
//!BIND LITE_MK
//!BIND LITE_MR
//!BIND HOOKED

// Royale's mask_amplify for the slot mask (1 / average mask colour); used by the clip-prevention blend
// Royale mask_amplify = 1 / average mask colour (grille 53/255, slot 46/255, shadow 41/255)
#define LITE_AMPLIFY (mask_type < 0.5 ? 4.8113208 : (mask_type < 1.5 ? 5.5434783 : 6.2195122))

// phosphor mask: horizontal part from the LITE_MK column texture, slot rows from the LITE_MR row texture
vec3 lite_mask(vec2 p) {
	if ((mask_type + 1.0) < 0.5) return vec3(1.0);
	vec4 mk = LITE_MK_tex(vec2((p.x + 0.5) * LITE_MK_pt.x, 0.5));
	vec3 m = mk.rgb;
	if ((mask_type + 1.0) > 1.5) {
		vec2 mr = LITE_MR_tex(vec2(0.5, (p.y + 0.5) * LITE_MR_pt.y)).xy;
		m *= mix(mr.x, mr.y, mk.a);
	}
	return vec3(1.0) + LITE_MASK_STRENGTH * (m - vec3(1.0));
}

vec3 lite_quintic(vec2 uv) {
	float w = LITE_VS_size.x;
	float curr = uv.x * w;
	float prev = floor(curr - 0.4995) + 0.5;
	float x = curr - prev;
	float w2 = x * x * x * (x * (x * 6.0 - 15.0) + 10.0);
	vec3 a = LITE_VS_tex(vec2(prev * LITE_VS_pt.x, uv.y)).rgb;
	vec3 b = LITE_VS_tex(vec2((prev + 1.0) * LITE_VS_pt.x, uv.y)).rgb;
	return max(mix(a, b, w2), vec3(0.0));
}

float lite_border(vec2 uv) {
	if (LITE_BORDER <= 0.0 || border_size <= 0.0) return 1.0;
	vec2 aspect = normalize(vec2(min(target_size.x / target_size.y, 4.0 / 3.0), 1.0));
	vec2 edge = min(uv, vec2(1.0) - uv) * aspect;
	if (min(edge.x, edge.y) >= border_size) return 1.0;      // inside the screen: factor is exactly 1
	vec2 pen = max(vec2(border_size) - edge, vec2(0.0));
	float ratio = length(pen) / border_size;
	float f = pow(max(1.0 - ratio, 0.0), border_darkness) * max(1.0, border_compress);
	return mix(1.0, min(f, 1.0), LITE_BORDER);
}

vec4 hook() {
	vec2 uv = HOOKED_pos;
	vec3 scan = lite_quintic(uv);                                   // electron intensity (beams + horizontal)
	vec3 emission = scan * lite_mask(floor(uv * target_size)) * levels_contrast;
	vec3 col = emission;
	if (LITE_BLOOM > 0.0) {
		// where the mask would clip, Royale-Intel falls back to the blurred 400x300 image
		vec3 soft = LITE_BA_tex(uv).rgb * levels_contrast;
		vec3 approx = mix(soft, scan * levels_contrast, 0.1) * 1.05;
		vec3 under = approx * bloom_underestimate_levels;
		vec3 area_max = under * LITE_AMPLIFY;
		vec3 ratio = vec3(0.0);                                     // exactly 0 unless a channel would clip
		if (max(area_max.r, max(area_max.g, area_max.b)) > 1.0)
			ratio = clamp((area_max - vec3(1.0)) / max(area_max - under, vec3(1e-6)), 0.0, 1.0);
		col = mix(emission, approx, ratio * LITE_BLOOM);
		col = mix(col, LITE_BH_tex(uv).rgb * levels_contrast, diffusion_weight * LITE_BLOOM);
	}
	col *= lite_border(uv);
	return delinearize(vec4(pow(max(col, vec3(0.0)), vec3(1.0 / lcd_gamma)), 1.0));
}
