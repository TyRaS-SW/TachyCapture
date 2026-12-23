// vhs-tracking.glsl v3 - VHS tape artefacts: magnetic ripple, popping lines (dropouts),
// head-switching / tracking band, chroma bleed and tape grain.
// Original shader by TyRaS-SW, 2026 (not derived from the hunterk/shmup vhs.glsl; the effects differ).
// Single pass, 3-5 texture reads per pixel, no loops.
// Every effect is a CONSTANT parameter: set it to 0 and its code is removed at compile time.
//
// Coordinates are fractions of the picture, so the look does not depend on the capture size.
// Time comes from mpv's `frame` counter (assumes ~60 fps).
// License: MIT (see LICENSE in the root of this repository)

//!PARAM VT_AGE
//!DESC Old tape look (soft picture, faded colour, lifted blacks, drifting luma bands)
//!TYPE CONSTANT float
//!MINIMUM 0
//!MAXIMUM 1
0.5

//!PARAM VT_RIPPLE
//!DESC Magnetic ripple (wavy horizontal bands that drift)
//!TYPE CONSTANT float
//!MINIMUM 0
//!MAXIMUM 1
0.5

//!PARAM VT_DROPOUTS
//!DESC Popping lines (white dropout streaks)
//!TYPE CONSTANT float
//!MINIMUM 0
//!MAXIMUM 1
0.5

//!PARAM VT_TRACKING
//!DESC Tracking / head-switching band at the bottom
//!TYPE CONSTANT float
//!MINIMUM 0
//!MAXIMUM 1
0.5

//!PARAM VT_CHROMA
//!DESC Chroma bleed (colour shifted to the right)
//!TYPE CONSTANT float
//!MINIMUM 0
//!MAXIMUM 1
0.4

//!PARAM VT_GRAIN
//!DESC Tape grain
//!TYPE CONSTANT float
//!MINIMUM 0
//!MAXIMUM 1
0.3

//!HOOK MAIN
//!BIND HOOKED
//!DESC VHS tracking (ripple, popping lines, tracking band)
//!WIDTH HOOKED.w
//!HEIGHT HOOKED.h

uint vt_hash(uint x) {
	x ^= x >> 16; x *= 0x7feb352dU;
	x ^= x >> 15; x *= 0x846ca68bU;
	x ^= x >> 16;
	return x;
}

float vt_rand(uint a, uint b, uint c) {
	return float(vt_hash(a * 747796405U + vt_hash(b * 2891336453U + vt_hash(c)))) * (1.0 / 4294967295.0);
}

vec4 hook() {
	vec2 uv = HOOKED_pos;
	vec2 size = HOOKED_size;
	float t = float(frame) * (1.0 / 60.0);
	uint line = uint(floor(uv.y * 270.0));   // ~270 'tape lines': same look at 240p or 1080p

	float dx = 0.0;   // horizontal displacement (fraction of width)

	// --- magnetic ripple: two sine waves modulated by a band that scrolls down the picture
	if (VT_RIPPLE > 0.0) {
		float band = 0.5 + 0.5 * sin(uv.y * 5.0 - t * 0.8);
		band *= band; band *= band;                       // narrow bands
		float wave = 0.6 * sin(uv.y * 90.0 + t * 7.0) + 0.4 * sin(uv.y * 243.0 - t * 11.0);
		dx += VT_RIPPLE * 0.007 * band * wave;
	}

	// --- tracking / head-switching band: bottom of the picture is skewed and noisy
	float trackMask = 0.0;
	if (VT_TRACKING > 0.0) {
		float h = 0.05 * VT_TRACKING + 0.01;            // band height (fraction)
		float k = smoothstep(1.0 - 4.0 * h, 1.0, uv.y);  // skew grows towards the bottom
		float inBand = step(1.0 - h, uv.y);
		float jitter = vt_rand(line, uint(floor(t * 30.0)), 17u) - 0.5;
		dx += VT_TRACKING * (0.07 * k * k + 0.03 * inBand * jitter);
		trackMask = inBand;
	}

	vec2 p = vec2(uv.x + dx, uv.y);

	// --- chroma bleed: red a little to the right, blue a little to the left
	float cb = VT_CHROMA * 0.004;   // up to 0.4 % of the width (~8 px at 1920)
	vec3 col;
	col.r = HOOKED_tex(p - vec2(cb, 0.0)).r;
	col.g = HOOKED_tex(p).g;
	col.b = HOOKED_tex(p + vec2(cb, 0.0)).b;

	// --- old tape: VHS only resolves ~240 lines horizontally, so the picture is soft
	if (VT_AGE > 0.0) {
		float s = VT_AGE * 0.0016;          // fraction of the width (3 px at 1920 for AGE 1 per tap step)
		vec3 soft = 0.34 * col
			+ 0.22 * (HOOKED_tex(p - vec2(s, 0.0)).rgb + HOOKED_tex(p + vec2(s, 0.0)).rgb)
			+ 0.11 * (HOOKED_tex(p - vec2(2.0 * s, 0.0)).rgb + HOOKED_tex(p + vec2(2.0 * s, 0.0)).rgb);
		col = mix(col, soft, min(1.0, VT_AGE * 1.6));
		float y = dot(col, vec3(0.299, 0.587, 0.114));
		col = mix(vec3(y), col, 1.0 - 0.35 * VT_AGE);               // faded colour
		col = col * (1.0 - 0.10 * VT_AGE) + vec3(0.025 * VT_AGE);    // lifted blacks, softer whites
		col *= vec3(1.0 + 0.03 * VT_AGE, 1.0, 1.0 - 0.04 * VT_AGE);  // slight warm cast
		col *= 1.0 + VT_AGE * 0.025 * sin(uv.y * 110.0 - t * 2.5);    // faint luma bands that drift
	}

	// --- popping lines: short bright streaks on random lines, change ~15 times a second
	if (VT_DROPOUTS > 0.0) {
		uint tb = uint(floor(t * 15.0));
		float r = vt_rand(line, tb, 3u);
		if (r < 0.004 * VT_DROPOUTS) {
			float x0 = vt_rand(line, tb, 5u);
			float len = 0.04 + 0.25 * vt_rand(line, tb, 7u);
			float inside = step(x0, uv.x) * step(uv.x, x0 + len);
			float soft = smoothstep(0.0, 0.02, uv.x - x0) * smoothstep(0.0, 0.02, x0 + len - uv.x);
			col = mix(col, vec3(0.95), inside * soft * (0.55 + 0.4 * vt_rand(line, tb, 11u)));
		}
	}

	// --- grain (stronger inside the tracking band)
	if (VT_GRAIN > 0.0 || VT_TRACKING > 0.0) {
		uint px = uint(floor(uv.x * 640.0));
		uint ly = uint(floor(uv.y * 360.0));
		float n = vt_rand(px, ly, uint(frame)) - 0.5;
		col += n * (VT_GRAIN * 0.12 + trackMask * VT_TRACKING * 0.35);
	}

	return vec4(clamp(col, 0.0, 1.0), 1.0);
}
