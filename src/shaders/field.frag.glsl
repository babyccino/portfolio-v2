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

void main() {
  vec2 uv = vUv;
  vec2 p = (uv - 0.5) * vec2(uAspect, 1.0);
  vec2 mouseWorld = (uSmoothMouse - 0.5) * vec2(uAspect, 1.0);

  // Tight, subtle pointer influence (small localized bend & whisper of sheen)
  vec2 toCursor = p - mouseWorld;
  float cursorDist = length(toCursor);
  float cursorFalloff = exp(-cursorDist * cursorDist * 24.0) * uCursorActive;
  vec2 pointerWarp =
    uMouseVel * cursorFalloff * 0.16 -
    (toCursor / max(cursorDist, 0.02)) * cursorFalloff * 0.015;

  // Compact expanding click/tap shockwave ripples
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
      float front = age * 0.48;
      float band = d - front;
      float env = exp(-(band * band) / 0.0032) * exp(-age * 1.25) * rip.w;
      float wave = sin(band * 32.0) * env;
      rippleWarp += (diff / max(d, 0.004)) * wave * 0.055;
      rippleCrest += max(wave, 0.0);
      rippleChroma += cos(band * 32.0) * env;
    }
  }

  // Shared low-frequency organic flow (2 cheap 2D simplex noises for locked 60fps on mobile)
  float t = uTime;
  float scrollPhase = uScrollVel * 0.2;
  vec2 q = p * 0.85 + pointerWarp + rippleWarp + vec2(0.0, -uScrollOffset * 0.2);
  float n1 = snoise2(q * 0.95 + vec2(t * 0.07, -t * 0.045));
  float n2 = snoise2(q * 1.35 + vec2(-t * 0.055, t * 0.075) + n1 * 0.6);

  // ---- SCROLL-DRIVEN MORPHING FORMS ----
  // Top (About):      Horizon silk — broad, serene diagonal atmospheric curtains
  // Middle (Exp):     Kinetic streamlines — sleek, rhythmic flowing wave currents
  // Bottom (Projects): Gravitational lens — sweeping orbital caustic arcs around a dark well
  float s = uColourSlider;
  float wAbout = 1.0 - smoothstep(0.05, 0.52, s);
  float wProj = smoothstep(0.48, 0.95, s);
  float wExp = clamp(1.0 - wAbout - wProj, 0.0, 1.0);

  // 1. Horizon Silk (About)
  float diag = q.x * 0.72 + q.y * 0.68;
  float crossDiag = -q.x * 0.68 + q.y * 0.72;
  float a1 = sin(diag * 2.5 + n1 * 1.9 + n2 * 0.75 - t * 0.30 + scrollPhase);
  float a2 = sin(diag * 3.7 - crossDiag * 1.05 + n2 * 2.0 + t * 0.22 - scrollPhase * 0.7);
  float a3 = sin(crossDiag * 2.1 + n1 * 1.5 - n2 * 1.1 + t * 0.16);
  float ribbonA =
    pow(clamp(1.0 - abs(a1), 0.0, 1.0), 4.2) * 0.78 +
    pow(clamp(1.0 - abs(a2), 0.0, 1.0), 5.4) * 0.52;
  float causticA = pow(clamp(1.0 - abs(a1 + a2 * 0.65) * 0.62, 0.0, 1.0), 7.2);
  float veilA = smoothstep(-0.35, 0.95, 0.45 + 0.30 * a1 + 0.22 * a2 + 0.20 * a3);

  // 2. Kinetic Streamlines (Experience)
  float flowY = q.y * 1.15 - q.x * 0.24 + n1 * 0.44;
  float flowX = q.x * 0.65 + n2 * 0.52 - t * 0.22;
  float e1 = sin(flowY * 5.0 + sin(flowX * 2.3) * 1.1 - t * 0.36 + scrollPhase);
  float e2 = sin(flowY * 7.6 - flowX * 1.55 + n2 * 1.55 + t * 0.26);
  float ribbonE =
    pow(clamp(1.0 - abs(e1), 0.0, 1.0), 5.6) * 0.76 +
    pow(clamp(1.0 - abs(e2), 0.0, 1.0), 7.4) * 0.52;
  float causticE = pow(clamp(1.0 - abs(e1 * 0.8 - e2 * 0.6), 0.0, 1.0), 8.0);
  float veilE = smoothstep(-0.25, 0.92, 0.42 + 0.30 * e1 + 0.22 * e2);

  // 3. Gravitational Lens / Orbital Caustics (Projects)
  float isLandscape = smoothstep(0.75, 1.25, uAspect);
  vec2 wellPos = mix(vec2(0.26 * uAspect, -0.14), vec2(0.36 * uAspect, -0.05), isLandscape);
  vec2 rel = (p + pointerWarp + rippleWarp) * 0.88 - wellPos;
  float rad = length(rel);
  float ang = atan(rel.y, rel.x);
  float lens = log(rad + 0.14) * 3.8;
  float p1 = sin(lens * 1.85 - ang * 2.0 + n1 * 1.35 - t * 0.32);
  float p2 = sin(rad * 7.2 + n2 * 1.55 - t * 0.40 + scrollPhase);
  float coreFade = smoothstep(0.03, 0.22, rad);
  float ribbonP =
    (pow(clamp(1.0 - abs(p1), 0.0, 1.0), 5.0) * 0.72 +
      pow(clamp(1.0 - abs(p2), 0.0, 1.0), 6.5) * 0.58) *
    coreFade;
  float causticP = pow(clamp(1.0 - abs(p1 + p2 * 0.7) * 0.62, 0.0, 1.0), 7.5) * coreFade;
  float veilP = smoothstep(-0.3, 0.95, 0.42 + 0.28 * p1 + 0.28 * p2) * (0.28 + 0.72 * coreFade);

  // Seamless morph across scroll depth
  float ribbon = ribbonA * wAbout + ribbonE * wExp + ribbonP * wProj;
  float caustic = causticA * wAbout + causticE * wExp + causticP * wProj;
  float veil = veilA * wAbout + veilE * wExp + veilP * wProj;

  // Silky cubic-out opening bloom — background emerges smoothly from darkness before text
  float easedReveal = 1.0 - pow(1.0 - clamp(uReveal, 0.0, 1.0), 3.0);
  float revealDist = length(p - vec2(0.14 * uAspect, 0.02));
  float revealWave = smoothstep(revealDist - 0.65, revealDist + 0.35, easedReveal * 1.95);
  float revealAmp = smoothstep(0.0, 0.85, easedReveal) * revealWave;

  // Readability envelope: calm ground behind text, richer depth along margins & open canvas
  vec2 textCenter = mix(vec2(0.5, 0.48), vec2(0.42, 0.50), isLandscape);
  vec2 textScale = mix(vec2(1.4, 0.9), vec2(1.15, 0.78), isLandscape);
  float awayFromText = smoothstep(0.05, 0.75, length((uv - textCenter) * textScale));
  float calmMask = mix(0.36, 0.95, awayFromText) * mix(0.72, 1.0, isLandscape);

  // Subtle localized pointer sheen
  float cursorSheen = cursorFalloff * (0.14 + 0.86 * clamp(ribbon, 0.0, 1.0));
  float activeRip = clamp(rippleCrest, 0.0, 1.0);

  // ---- DARK MODE PALETTE (anchored to #030712 / gray-950) ----
  vec3 darkBase = vec3(3.0, 7.0, 18.0) / 255.0;
  vec3 darkVeil = palette3(
    vec3(24.0, 32.0, 68.0) / 255.0,   // About: nocturnal indigo
    vec3(8.0, 44.0, 56.0) / 255.0,    // Experience: abyssal teal
    vec3(36.0, 22.0, 62.0) / 255.0,   // Projects: cosmic twilight plum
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
  darkCol += darkCaustic * (caustic * 0.24 * calmMask + cursorSheen * 0.11) * revealAmp;

  // Crisp localized shimmer on click/tap ripples
  darkCol += darkCaustic * activeRip * 0.22 * revealAmp;
  darkCol += vec3(rippleChroma * 0.06, 0.0, -rippleChroma * 0.08) * revealAmp;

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
    clamp((cursorSheen * 0.09 + activeRip * 0.18) * revealAmp, 0.0, 0.30)
  );

  vec3 color = mix(lightCol, darkCol, uDark);

  // True-pixel blue-noise dithering
  vec2 noiseUv = fract(gl_FragCoord.xy / 1024.0);
  vec3 bn = texture2D(uBlueNoise, noiseUv).rgb - 0.5;
  color += bn * mix(0.016, 0.024, uDark);

  gl_FragColor = vec4(clamp(color, 0.0, 1.0), 1.0);
}
