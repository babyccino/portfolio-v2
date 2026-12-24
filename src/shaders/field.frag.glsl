precision highp float;

uniform sampler2D uBlueNoise;
uniform vec2 uResolution;
uniform float uAspect;
uniform float uTime;
uniform float uDark;
uniform float uColourSlider;
uniform float uReveal;
uniform float uScrollOffset;
uniform float uScrollVel;
uniform vec2 uSmoothMouse;
uniform vec2 uMouseVel;
uniform float uCursorActive;
uniform vec4 uRipples[6];

varying vec2 vUv;

// Fast 2D Simplex Noise (Ashima)
vec3 mod289(vec3 x) {
  return x - floor(x * (1.0 / 289.0)) * 289.0;
}

vec2 mod289(vec2 x) {
  return x - floor(x * (1.0 / 289.0)) * 289.0;
}

vec3 permute(vec3 x) {
  return mod289(((x * 34.0) + 1.0) * x);
}

float snoise2(vec2 v) {
  const vec4 C = vec4(
    0.211324865405187,
    0.366025403784439,
    -0.577350269189626,
    0.024390243902439
  );
  vec2 i = floor(v + dot(v, C.yy));
  vec2 x0 = v - i + dot(i, C.xx);
  vec2 i1 = (x0.x > x0.y) ? vec2(1.0, 0.0) : vec2(0.0, 1.0);
  vec4 x12 = x0.xyxy + C.xxzz;
  x12.xy -= i1;
  i = mod289(i);
  vec3 p = permute(permute(i.y + vec3(0.0, i1.y, 1.0)) + i.x + vec3(0.0, i1.x, 1.0));
  vec3 m = max(0.5 - vec3(dot(x0, x0), dot(x12.xy, x12.xy), dot(x12.zw, x12.zw)), 0.0);
  m = m * m;
  m = m * m;
  vec3 x = 2.0 * fract(p * C.www) - 1.0;
  vec3 h = abs(x) - 0.5;
  vec3 ox = floor(x + 0.5);
  vec3 a0 = x - ox;
  m *= 1.79284291400159 - 0.85373472095314 * (a0 * a0 + h * h);
  vec3 g;
  g.x = a0.x * x0.x + h.x * x0.y;
  g.yz = a0.yz * x12.xz + h.yz * x12.yw;
  return 130.0 * dot(m, g);
}

vec3 palette3(vec3 a, vec3 b, vec3 c, float s) {
  float t1 = smoothstep(0.0, 0.52, s);
  float t2 = smoothstep(0.48, 1.0, s);
  return mix(mix(a, b, t1), c, t2);
}

mat2 rot2(float a) {
  float c = cos(a);
  float s = sin(a);
  return mat2(c, -s, s, c);
}

void main() {
  vec2 uv = vUv;
  vec2 p = (uv - 0.5) * vec2(uAspect, 1.0);
  vec2 mouseWorld = (uSmoothMouse - 0.5) * vec2(uAspect, 1.0);

  // Whisper-subtle, tightly localized pointer influence
  vec2 toCursor = p - mouseWorld;
  float cursorDist = length(toCursor);
  float cursorFalloff = exp(-cursorDist * cursorDist * 45.0) * uCursorActive;
  vec2 pointerWarp =
    uMouseVel * cursorFalloff * 0.045 -
    (toCursor / max(cursorDist, 0.02)) * cursorFalloff * 0.004;

  // Delicate expanding click/tap ripples
  vec2 rippleWarp = vec2(0.0);
  float rippleCrest = 0.0;
  float rippleChroma = 0.0;

  for (int i = 0; i < 6; i++) {
    vec4 rip = uRipples[i];
    if (rip.w > 0.001) {
      vec2 ripWorld = (rip.xy - 0.5) * vec2(uAspect, 1.0);
      vec2 diff = p - ripWorld;
      float d = length(diff);
      float age = rip.z;
      float front = age * 0.44;
      float band = d - front;
      float env = exp(-(band * band) / 0.0026) * exp(-age * 1.4) * rip.w;
      float wave = sin(band * 30.0) * env;
      rippleWarp += (diff / max(d, 0.004)) * wave * 0.024;
      rippleCrest += max(wave, 0.0);
      rippleChroma += cos(band * 30.0) * env;
    }
  }

  float t = uTime;
  float s = clamp(uColourSlider, 0.0, 1.0);
  float sMid = smoothstep(0.0, 0.55, s);
  float sBot = smoothstep(0.35, 1.0, s);

  // Shared low-frequency organic flow (2 cheap 2D simplex noises for 60fps mobile)
  vec2 q = p * 0.85 + pointerWarp + rippleWarp + vec2(0.0, -uScrollOffset * 0.12);
  float n1 = snoise2(q * 0.95 + vec2(t * 0.07, -t * 0.045));
  float n2 = snoise2(q * 1.35 + vec2(-t * 0.055, t * 0.075) + n1 * 0.6);

  // ---- SINGLE CONTINUOUS DEFORMING FORM (NO CROSS-FADE) ----
  // The exact same silk ribbons persist from top to bottom while scroll continuously:
  //   1. Rotates the flow orientation (diagonal curtain -> sleek stream -> bowed arc)
  //   2. Bends space itself via exact singularity-free curvature k (0 = straight, 1.3 = curved arcs)
  //   3. Tightens spacing, sharpens folds, and shifts harmonic ripple character
  float theta = mix(0.72, 0.14, sMid) - 0.52 * sBot;
  vec2 rp = rot2(theta) * q;

  // Singularity-free continuous curvature:
  //   k = 0  -> d = -rp.y  (exact parallel silk curtains)
  //   k > 0  -> d = r - 1/k (the exact same lines smoothly bending into curved orbital arcs)
  float k = 0.22 * sMid + 1.15 * sBot * sBot;
  float denom = sqrt((k * rp.x) * (k * rp.x) + (1.0 - k * rp.y) * (1.0 - k * rp.y)) + 1.0;
  float curvedAxis = -(k * dot(rp, rp) - 2.0 * rp.y) / denom;
  float alongAxis = rp.x;

  // Continuous evolution of ribbon density, turbulence, harmonic undulation, and fold sharpness
  float freq1 = 2.45 + 1.45 * sMid + 0.95 * sBot;
  float freq2 = 3.65 + 2.35 * sMid + 1.15 * sBot;
  float turb = mix(1.95, 1.25, sMid) + 0.35 * sBot;
  float harmonicAmp = 0.15 + 0.75 * sMid * (1.0 - 0.4 * sBot);
  float foldSharp1 = 3.8 + 1.9 * sMid - 0.4 * sBot;
  float foldSharp2 = 5.0 + 2.2 * sMid - 0.3 * sBot;

  float scrollPhase = uScrollVel * 0.18;
  float harmonic = sin(alongAxis * (2.2 + 1.1 * sMid) - t * 0.24 + n2 * 0.85) * harmonicAmp;

  float f1 = sin(curvedAxis * freq1 + n1 * turb + n2 * 0.65 + harmonic - t * 0.32 + scrollPhase);
  float f2 = sin(
    curvedAxis * freq2 - alongAxis * (0.95 + 0.45 * sMid) + n2 * (1.85 - 0.25 * sMid) +
      t * 0.24 - scrollPhase * 0.6
  );
  float f3 = sin(alongAxis * 2.1 + curvedAxis * 1.1 + n1 * 1.4 - n2 * 1.1 + t * 0.16);

  float ribbon1 = pow(clamp(1.0 - abs(f1), 0.0, 1.0), foldSharp1);
  float ribbon2 = pow(clamp(1.0 - abs(f2), 0.0, 1.0), foldSharp2);
  float ribbon = ribbon1 * 0.78 + ribbon2 * 0.54;
  float caustic = pow(clamp(1.0 - abs(f1 + f2 * 0.65) * 0.62, 0.0, 1.0), 7.2);
  float veil = smoothstep(-0.35, 0.95, 0.45 + 0.30 * f1 + 0.22 * f2 + 0.20 * f3);

  // Silky cubic-out opening bloom — background emerges smoothly from darkness before text
  float easedReveal = 1.0 - pow(1.0 - clamp(uReveal, 0.0, 1.0), 3.0);
  float revealDist = length(p - vec2(0.14 * uAspect, 0.02));
  float revealWave = smoothstep(revealDist - 0.65, revealDist + 0.35, easedReveal * 1.95);
  float revealAmp = smoothstep(0.0, 0.85, easedReveal) * revealWave;

  // Readability envelope: calm ground behind text, richer depth along margins & open canvas
  float isLandscape = smoothstep(0.75, 1.25, uAspect);
  vec2 textCenter = mix(vec2(0.5, 0.48), vec2(0.42, 0.50), isLandscape);
  vec2 textScale = mix(vec2(1.4, 0.9), vec2(1.15, 0.78), isLandscape);
  float awayFromText = smoothstep(0.05, 0.75, length((uv - textCenter) * textScale));
  float calmMask = mix(0.36, 0.95, awayFromText) * mix(0.72, 1.0, isLandscape);

  // Barely perceptible sheen strictly on ribbon crests directly under the pointer
  float cursorSheen = cursorFalloff * clamp(ribbon, 0.0, 1.0);
  float activeRip = clamp(rippleCrest, 0.0, 1.0);

  // ---- DARK MODE PALETTE (anchored to #030712 / gray-950) ----
  vec3 darkBase = vec3(3.0, 7.0, 18.0) / 255.0;
  vec3 darkVeil = palette3(
    vec3(24.0, 32.0, 68.0) / 255.0,
    vec3(8.0, 44.0, 56.0) / 255.0,
    vec3(36.0, 22.0, 62.0) / 255.0,
    s
  );
  vec3 darkSilk = palette3(
    vec3(54.0, 92.0, 152.0) / 255.0,
    vec3(24.0, 122.0, 138.0) / 255.0,
    vec3(96.0, 66.0, 152.0) / 255.0,
    s
  );
  vec3 darkCaustic = palette3(
    vec3(84.0, 176.0, 212.0) / 255.0,
    vec3(78.0, 194.0, 176.0) / 255.0,
    vec3(156.0, 112.0, 210.0) / 255.0,
    s
  );

  vec3 darkCol = mix(darkBase, darkVeil, veil * 0.44 * calmMask * revealAmp);
  darkCol += darkSilk * ribbon * 0.28 * calmMask * revealAmp;
  darkCol += darkCaustic * (caustic * 0.24 * calmMask + cursorSheen * 0.04) * revealAmp;

  darkCol += darkCaustic * activeRip * 0.11 * revealAmp;
  darkCol += vec3(rippleChroma * 0.025, 0.0, -rippleChroma * 0.035) * revealAmp;

  // ---- LIGHT MODE PALETTE (anchored to #f9fafb / gray-50) ----
  vec3 lightBase = vec3(249.0, 250.0, 251.0) / 255.0;
  vec3 lightVeil = palette3(
    vec3(222.0, 206.0, 200.0) / 255.0,
    vec3(198.0, 216.0, 220.0) / 255.0,
    vec3(214.0, 202.0, 220.0) / 255.0,
    s
  );
  vec3 lightSilk = palette3(
    vec3(182.0, 152.0, 146.0) / 255.0,
    vec3(138.0, 172.0, 180.0) / 255.0,
    vec3(166.0, 146.0, 182.0) / 255.0,
    s
  );

  vec3 lightCol = mix(lightBase, lightVeil, veil * 0.42 * calmMask * revealAmp);
  lightCol = mix(
    lightCol,
    lightSilk,
    clamp((ribbon * 0.24 + caustic * 0.18) * calmMask * revealAmp, 0.0, 0.42)
  );
  lightCol = mix(
    lightCol,
    lightSilk,
    clamp((cursorSheen * 0.035 + activeRip * 0.09) * revealAmp, 0.0, 0.22)
  );

  vec3 color = mix(lightCol, darkCol, uDark);

  // True-pixel blue-noise dithering
  vec2 noiseUv = fract(gl_FragCoord.xy / 1024.0);
  vec3 bn = texture2D(uBlueNoise, noiseUv).rgb - 0.5;
  color += bn * mix(0.016, 0.024, uDark);

  gl_FragColor = vec4(clamp(color, 0.0, 1.0), 1.0);
}
