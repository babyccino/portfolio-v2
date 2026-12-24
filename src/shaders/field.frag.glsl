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

// Fast 2D Simplex Noise (Ashima) — ~5x faster than 3D noise on mobile GPUs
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

void main() {
  vec2 uv = vUv;
  vec2 p = (uv - 0.5) * vec2(uAspect, 1.0);
  vec2 mouseWorld = (uSmoothMouse - 0.5) * vec2(uAspect, 1.0);

  // Smooth interactive pointer wake & gravitational bend
  vec2 toCursor = p - mouseWorld;
  float cursorDist = length(toCursor);
  float cursorFalloff = exp(-cursorDist * cursorDist * 5.0) * uCursorActive;
  vec2 pointerWarp =
    uMouseVel * cursorFalloff * 0.36 -
    (toCursor / max(cursorDist, 0.02)) * cursorFalloff * 0.04;

  // Analytical expanding wave-packet ripples (click/tap shockwaves) — zero FBO cost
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
      float front = age * 0.55;
      float band = d - front;
      float env = exp(-(band * band) / 0.0055) * exp(-age * 1.15) * rip.w;
      float wave = sin(band * 28.0) * env;
      rippleWarp += (diff / max(d, 0.004)) * wave * 0.085;
      rippleCrest += max(wave, 0.0);
      rippleChroma += cos(band * 28.0) * env;
    }
  }

  // Smooth large-scale organic flow field (only 2 cheap 2D simplex noises!)
  float t = uTime;
  vec2 q = p * 0.85 + pointerWarp + rippleWarp + vec2(0.0, -uScrollOffset * 0.24);
  float n1 = snoise2(q * 0.95 + vec2(t * 0.075, -t * 0.045));
  float n2 = snoise2(q * 1.35 + vec2(-t * 0.055, t * 0.08) + n1 * 0.62);

  // Flowing diagonal silk-caustic interference sheets
  float diag = q.x * 0.72 + q.y * 0.68;
  float crossDiag = -q.x * 0.68 + q.y * 0.72;

  float f1 = sin(diag * 2.8 + n1 * 2.1 + n2 * 0.85 - t * 0.34 + uScrollVel * 0.22);
  float f2 = sin(diag * 4.1 - crossDiag * 1.15 + n2 * 2.25 + t * 0.25 - uScrollVel * 0.16);
  float f3 = sin(crossDiag * 2.3 + n1 * 1.65 - n2 * 1.2 + t * 0.17);

  // Sculpt graceful luminous silk folds with wide, calm negative space between them
  float ribbon1 = pow(clamp(1.0 - abs(f1), 0.0, 1.0), 4.2);
  float ribbon2 = pow(clamp(1.0 - abs(f2), 0.0, 1.0), 5.4);
  float caustic = pow(clamp(1.0 - abs(f1 + f2 * 0.68) * 0.62, 0.0, 1.0), 7.5);
  float veil = smoothstep(-0.3, 0.95, 0.45 + 0.32 * f1 + 0.24 * f2 + 0.22 * f3);

  // Organic entrance bloom driven by uReveal (0 -> 1 on load)
  float revealDist = length(p - vec2(0.18 * uAspect, 0.04));
  float revealWave = smoothstep(revealDist - 0.5, revealDist + 0.28, uReveal * 1.85);
  float revealAmp = smoothstep(0.0, 0.9, uReveal) * revealWave;

  // Readability envelope: keep text zone calm & ultra-legible; let margins & right side breathe
  float isLandscape = smoothstep(0.75, 1.25, uAspect);
  vec2 textCenter = mix(vec2(0.5, 0.48), vec2(0.42, 0.50), isLandscape);
  vec2 textScale = mix(vec2(1.4, 0.9), vec2(1.15, 0.78), isLandscape);
  float awayFromText = smoothstep(0.05, 0.75, length((uv - textCenter) * textScale));
  float calmMask = mix(0.36, 0.95, awayFromText) * mix(0.72, 1.0, isLandscape);

  // Subtle interactive sheen around cursor (stronger where folds pass beneath the pointer)
  float cursorSheen = cursorFalloff * (0.28 + 0.72 * max(ribbon1, ribbon2));
  float activeRip = clamp(rippleCrest, 0.0, 1.0);

  // ---- DARK MODE PALETTE (anchored strictly to #030712 / gray-950) ----
  vec3 darkBase = vec3(3.0, 7.0, 18.0) / 255.0;
  vec3 darkVeil = palette3(
    vec3(24.0, 32.0, 68.0) / 255.0,   // Top / About: deep nocturnal indigo
    vec3(8.0, 44.0, 56.0) / 255.0,    // Middle / Experience: abyssal teal
    vec3(36.0, 22.0, 62.0) / 255.0,   // Bottom / Projects: deep twilight plum
    uColourSlider
  );
  vec3 darkSilk = palette3(
    vec3(54.0, 92.0, 152.0) / 255.0,  // Liquid slate-indigo fold
    vec3(24.0, 122.0, 138.0) / 255.0, // Deep bioluminescent teal fold
    vec3(92.0, 64.0, 146.0) / 255.0,  // Dusk amethyst fold
    uColourSlider
  );
  vec3 darkCaustic = palette3(
    vec3(84.0, 176.0, 212.0) / 255.0, // Silky cyan highlight
    vec3(78.0, 194.0, 176.0) / 255.0, // Soft seafoam-aqua highlight
    vec3(156.0, 108.0, 204.0) / 255.0,// Iridescent violet highlight
    uColourSlider
  );

  vec3 darkCol = mix(darkBase, darkVeil, veil * 0.44 * calmMask * revealAmp);
  darkCol += darkSilk * (ribbon1 * 0.22 + ribbon2 * 0.16) * calmMask * revealAmp;
  darkCol += darkCaustic * (caustic * 0.24 * calmMask + cursorSheen * 0.20) * revealAmp;

  // Crisp, localized chromatic shimmer on expanding click/tap shockwaves
  darkCol += darkCaustic * activeRip * 0.26 * revealAmp;
  darkCol += vec3(rippleChroma * 0.08, 0.0, -rippleChroma * 0.11) * revealAmp;

  // ---- LIGHT MODE PALETTE (anchored strictly to #f9fafb / gray-50) ----
  vec3 lightBase = vec3(249.0, 250.0, 251.0) / 255.0;
  vec3 lightVeil = palette3(
    vec3(222.0, 206.0, 200.0) / 255.0, // Soft warm clay
    vec3(198.0, 216.0, 220.0) / 255.0, // Soft eucalyptus mist
    vec3(214.0, 202.0, 220.0) / 255.0, // Soft dusty lavender
    uColourSlider
  );
  vec3 lightSilk = palette3(
    vec3(182.0, 152.0, 146.0) / 255.0,
    vec3(138.0, 172.0, 180.0) / 255.0,
    vec3(166.0, 146.0, 182.0) / 255.0,
    uColourSlider
  );

  vec3 lightCol = mix(lightBase, lightVeil, veil * 0.42 * calmMask * revealAmp);
  lightCol = mix(lightCol, lightSilk, clamp((ribbon1 * 0.20 + ribbon2 * 0.14 + caustic * 0.18) * calmMask * revealAmp, 0.0, 0.42));
  lightCol = mix(lightCol, lightSilk, clamp((cursorSheen * 0.16 + activeRip * 0.22) * revealAmp, 0.0, 0.35));

  vec3 color = mix(lightCol, darkCol, uDark);

  // Signature true-pixel blue-noise dithering (1 texture fetch — zero banding, velvety grain)
  vec2 noiseUv = fract(gl_FragCoord.xy / 1024.0);
  vec3 bn = texture2D(uBlueNoise, noiseUv).rgb - 0.5;
  color += bn * mix(0.016, 0.024, uDark);

  gl_FragColor = vec4(clamp(color, 0.0, 1.0), 1.0);
}
