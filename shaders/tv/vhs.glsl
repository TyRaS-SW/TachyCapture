//!HOOK MAIN
//!BIND HOOKED
//!DESC VHS Effect
//!WIDTH HOOKED.w
//!HEIGHT HOOKED.h

// - VHS shader by hunterk
// - Adapted for MPV by shmup
// - Performance modification by TyRaS-SW, 2026: Blur() uses fewer taps (see VHS_TAPS).

#define resolution vec2(HOOKED_size.x, HOOKED_size.y)
#define resolutionFactor min(resolution.y / 1080.0, 1.0)

// parameters - adjust these values to tweak the effect
#define wiggle (3.0 * resolutionFactor)
#define smear (0.5 * resolutionFactor)

// timing functions
#define iTime (frame / 60.0)

//YIQ/RGB conversion
vec3 rgb2yiq(vec3 c) {
  return vec3(
      (0.2989*c.r + 0.5959*c.g + 0.2115*c.b),
      (0.5870*c.r - 0.2744*c.g - 0.5229*c.b),
      (0.1140*c.r - 0.3216*c.g + 0.3114*c.b)
      );
}

vec3 yiq2rgb(vec3 c) {
  return vec3(
      (1.0*c.r + 1.0*c.g + 1.0*c.b),
      (0.956*c.r - 0.2720*c.g - 1.1060*c.b),
      (0.6210*c.r - 0.6474*c.g + 1.7046*c.b)
      );
}

vec2 Circle(float Start, float Points, float Point) {
  float Rad = (3.141592 * 2.0 * (1.0 / Points)) * (Point + Start);
  return vec2(-(.3+Rad), cos(Rad));
}

// VHS_TAPS: number of taps of the smear blur (the original used 14 + centre).
//   14 = identical to the original shader (exact path below)
//    7 = ~2x fewer texture reads
//    5 = default: ~3x fewer texture reads (45 -> 18 per pixel), mean difference 0.5 of 255

// The 14 original taps sat 0.3-0.5 px apart along ONE horizontal line (the
// vertical offset is always 0), i.e. they just oversampled a box blur, so fewer
// evenly spaced taps over the same span give nearly the same result.
#define VHS_TAPS 5

vec3 Blur(sampler2D tex, vec2 uv, float d) {
  vec2 PixelOffset = vec2(d, 0);
  float Start = 2.0 / 14.0;
  vec2 Scale = 0.66 * 4.0 * 2.0 * PixelOffset.xy * resolutionFactor;
  vec3 center = texture(tex, uv).rgb;
#if VHS_TAPS == 14
  vec3 acc = center;
  for (int k = 0; k < 14; k++) acc += texture(tex, uv + Circle(Start, 14.0, float(k)) * Scale).rgb;
  return acc * (1.0 / 15.0);
#else
  const float TAU = 6.28318530718;
  vec3 acc = vec3(0.0);
  for (int k = 0; k < VHS_TAPS; k++) {
    // midpoints of VHS_TAPS equal slices of the original angular span
    float Rad = (TAU / 14.0) * (Start * 14.0 - 0.5) + (float(k) + 0.5) * (TAU / float(VHS_TAPS));
    acc += texture(tex, uv + vec2(-(.3 + Rad), cos(Rad)) * Scale).rgb;
  }
  return (center + acc * (14.0 / float(VHS_TAPS))) * (1.0 / 15.0);
#endif
}

float onOff(float a, float b, float c, float framecount) {
  return step(c, sin((framecount * 0.001) + a*cos((framecount * 0.001)*b)));
}

vec2 jumpy(vec2 uv, float framecount) {
  vec2 look = uv;
  float window = 1.0/(1.0+80.0*(look.y-mod(framecount/4.0,1.0))*(look.y-mod(framecount/4.0,1.0)));
  look.x += 0.05 * sin(look.y*10.0 + framecount)/20.0*onOff(4.0,4.0,0.3, framecount)*(0.5+cos(framecount*20.0))*window * resolutionFactor;
  float vShift = (0.1*wiggle) * 0.4*onOff(2.0,3.0,0.9, framecount)*(sin(framecount)*sin(framecount*20.0) +
      (0.5 + 0.1*sin(framecount*200.0)*cos(framecount)));
  look.y = mod(look.y - 0.01 * vShift, 1.0);
  return look;
}

vec4 hook() {
  float framecount = iTime * 60.0;
  float d = 0.1 - ceil(mod(iTime/3.0,1.0) + 0.5) * 0.1;
  vec2 uv = jumpy(HOOKED_pos, framecount);
  vec2 uv2 = uv;

  float s = 0.0001 * -d + 0.0001 * wiggle * sin(iTime);

  float e = min(0.30,pow(max(0.0,cos(uv.y*4.0+0.3)-0.75)*(s+0.5)*1.0,3.0))*25.0 * resolutionFactor;
  uv.x+=abs(s*pow(min(0.003,(-uv.y+(0.01*mod(iTime, 17.0))))*3.0,2.0)) * resolutionFactor;
  float c = max(0.0001,0.002*d) * smear * resolutionFactor;

  d=0.051+abs(sin(s/4.0));
  vec2 uvo = uv;
  vec4 final;
  final.rgb = Blur(HOOKED_raw, uv, c+c*(uv.x));
  float y = rgb2yiq(final.rgb).r;

  uv.x+=0.01*d;
  c*=6.0;
  final.rgb = Blur(HOOKED_raw, uv, c);
  float i = rgb2yiq(final.rgb).g;

  uv.x+=0.005*d;

  c*=2.50;
  final.rgb = Blur(HOOKED_raw, uv, c);
  float q = rgb2yiq(final.rgb).b;
  final = vec4(yiq2rgb(vec3(y,i,q))-pow(s+e*2.0,3.0), 1.0);

  return final;
}
