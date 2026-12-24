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
uniform vec4 uNameRect;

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
  float t = uTime;

  // Opening choreography progress (0 -> 1)
  float r = clamp(uReveal, 0.0, 1.0);
  float rSmooth = r * r * (3.0 - 2.0 * r);
  float uncoil = (1.0 - rSmooth) * (1.0 - rSmooth);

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

  float s = clamp(uColourSlider, 0.0, 1.0);
  float sMid = smoothstep(0.0, 0.55, s);
  float sBot = smoothstep(0.35, 1.0, s);

  // Shared low-frequency organic flow (2 cheap 2D simplex noises for 60fps mobile)
  vec2 q = p * (0.85 + 0.14 * uncoil) + pointerWarp + rippleWarp + vec2(0.0, -uScrollOffset * 0.12);
  float n1 = snoise2(q * 0.95 + vec2(t * 0.07, -t * 0.045));
  float n2 = snoise2(q * 1.35 + vec2(-t * 0.055, t * 0.075) + n1 * 0.6);

  // ---- SINGLE CONTINUOUS DEFORMING FORM (NO CROSS-FADE) ----
  float theta = mix(0.72, 0.14, sMid) - 0.52 * sBot + uncoil * 0.34;
  vec2 rp = rot2(theta) * q;

  float k = 0.22 * sMid + 1.15 * sBot * sBot;
  float denom = sqrt((k * rp.x) * (k * rp.x) + (1.0 - k * rp.y) * (1.0 - k * rp.y)) + 1.0;
  float curvedAxis = -(k * dot(rp, rp) - 2.0 * rp.y) / denom;
  float alongAxis = rp.x;

  float freq1 = (2.45 + 1.45 * sMid + 0.95 * sBot) * (1.0 - 0.16 * uncoil);
  float freq2 = (3.65 + 2.35 * sMid + 1.15 * sBot) * (1.0 - 0.12 * uncoil);
  float turb = mix(1.95, 1.25, sMid) + 0.35 * sBot;
  float harmonicAmp = 0.15 + 0.75 * sMid * (1.0 - 0.4 * sBot);
  float foldSharp1 = 3.8 + 1.9 * sMid - 0.4 * sBot;
  float foldSharp2 = 5.0 + 2.2 * sMid - 0.3 * sBot;

  float scrollPhase = uScrollVel * 0.18;
  float introPhase = -uncoil * 2.1;
  float harmonic = sin(alongAxis * (2.2 + 1.1 * sMid) - t * 0.24 + n2 * 0.85) * harmonicAmp;

  float phase1 =
    curvedAxis * freq1 + n1 * turb + n2 * 0.65 + harmonic - t * 0.32 + scrollPhase + introPhase;
  float phase2 =
    curvedAxis * freq2 - alongAxis * (0.95 + 0.45 * sMid) + n2 * (1.85 - 0.25 * sMid) +
    t * 0.24 - scrollPhase * 0.6 - introPhase * 0.65;

  float f1 = sin(phase1);
  float f2 = sin(phase2);
  float f3 = sin(alongAxis * 2.1 + curvedAxis * 1.1 + n1 * 1.4 - n2 * 1.1 + t * 0.16);

  // Prismatic RGB channel dispersion along ribbon folds
  float dispAmt = 0.18;
  float ribbonR = pow(clamp(1.0 - abs(sin(phase1 + dispAmt)), 0.0, 1.0), foldSharp1 + 1.6);
  float ribbonB = pow(clamp(1.0 - abs(sin(phase1 - dispAmt)), 0.0, 1.0), foldSharp1 + 1.6);

  float ribbon1 = pow(clamp(1.0 - abs(f1), 0.0, 1.0), foldSharp1);
  float ribbon2 = pow(clamp(1.0 - abs(f2), 0.0, 1.0), foldSharp2);
  float ribbon = ribbon1 * 0.78 + ribbon2 * 0.54;

  // Sleeker, tighter line definition for dark mode (mirrors light mode's subtle line-forward restraint)
  float darkLine1 = pow(clamp(1.0 - abs(f1), 0.0, 1.0), foldSharp1 + 1.6);
  float darkLine2 = pow(clamp(1.0 - abs(f2), 0.0, 1.0), foldSharp2 + 1.8);
  float darkLine = darkLine1 * 0.80 + darkLine2 * 0.56;

  float caustic = pow(clamp(1.0 - abs(f1 + f2 * 0.65) * 0.62, 0.0, 1.0), 6.5);
  float veil = smoothstep(-0.35, 0.95, 0.45 + 0.30 * f1 + 0.22 * f2 + 0.20 * f3);

  // ---- SILK UNFURL & CAUSTIC IGNITION INTRO ----
  float sweepCoord = uv.x * 0.62 + (1.0 - uv.y) * 0.38 + n1 * 0.16;
  float frontPos = mix(-0.32, 1.88, rSmooth);
  float localReveal = clamp((frontPos - sweepCoord) / 0.58, 0.0, 1.0);
  localReveal = localReveal * localReveal * (3.0 - 2.0 * localReveal);

  float causticStage = smoothstep(0.0, 0.52, localReveal);
  float ribbonStage = smoothstep(0.10, 0.78, localReveal);
  float veilStage = smoothstep(0.30, 1.0, localReveal);

  float emergedCaustic = pow(max(caustic, 0.0), mix(1.9, 1.0, causticStage)) * causticStage;
  float emergedRibbon =
    mix(smoothstep(0.32, 0.95, ribbon) * ribbon, ribbon, ribbonStage) * ribbonStage;
  float emergedDarkLine =
    mix(smoothstep(0.28, 0.92, darkLine) * darkLine, darkLine, ribbonStage) * ribbonStage;
  float emergedVeil = veil * veilStage;

  float ignitionBand = sin(localReveal * 3.14159265) * (1.0 - rSmooth * rSmooth);
  float ignitionSpark = ignitionBand * (ribbon * 0.65 + caustic * 1.15);

  // Tactile animated 35mm blue-noise film grain (slower cadence so it doesn't distract while reading)
  vec2 grainJitter = vec2(floor(t * 6.0) * 0.173, floor(t * 5.0) * 0.291);
  vec2 noiseUv = fract(gl_FragCoord.xy / 1024.0 + grainJitter * 0.45);
  vec3 bnTex = texture2D(uBlueNoise, noiseUv).rgb;

  // Stronger quiet zone around the text column so body copy stays effortless to read,
  // while preserving rich prismatic colour & grain along the outer flanks and edges
  float isLandscape = smoothstep(0.75, 1.25, uAspect);
  vec2 textCenter = mix(vec2(0.50, 0.48), vec2(0.46, 0.50), isLandscape);
  vec2 textScale = mix(vec2(1.25, 0.85), vec2(1.05, 0.72), isLandscape);
  float awayFromText = smoothstep(0.14, 0.80, length((uv - textCenter) * textScale));
  float calmMask = mix(0.18, 0.96, awayFromText) * mix(0.68, 1.0, isLandscape);
  float grainQuiet = mix(0.42, 1.0, awayFromText);

  // Softly awaken passing prismatic silk lines right behind #hero-name so they slice
  // vividly through the `mix-blend-exclusion` letters (zero box/halo where no lines exist)
  vec2 nameDelta = max(max(uNameRect.xy - uv, uv - uNameRect.zw), vec2(0.0));
  float nameDist = length(nameDelta * vec2(uAspect, 1.0));
  float hasName = step(0.001, uNameRect.z - uNameRect.x);
  float nameHalo = exp(-nameDist * nameDist * 130.0) * hasName;
  float nameCalm = mix(calmMask, 1.0, nameHalo * 0.85);

  float cursorSheen = cursorFalloff * clamp(emergedRibbon, 0.0, 1.0);
  float activeRip = clamp(rippleCrest, 0.0, 1.0) * ribbonStage;

  // ---- PRISMATIC DARK MODE PALETTE (anchored to #030712 / gray-950) ----
  vec3 darkBase = vec3(3.0, 7.0, 18.0) / 255.0;
  vec3 darkVeil = palette3(
    vec3(36.0, 28.0, 96.0) / 255.0,
    vec3(8.0, 56.0, 72.0) / 255.0,
    vec3(62.0, 20.0, 88.0) / 255.0,
    s
  );
  vec3 darkSilk = palette3(
    vec3(76.0, 108.0, 212.0) / 255.0,
    vec3(24.0, 162.0, 174.0) / 255.0,
    vec3(148.0, 72.0, 206.0) / 255.0,
    s
  );
  vec3 darkAccent = palette3(
    vec3(212.0, 84.0, 174.0) / 255.0,
    vec3(92.0, 224.0, 168.0) / 255.0,
    vec3(72.0, 198.0, 236.0) / 255.0,
    s
  );
  vec3 darkCaustic = palette3(
    vec3(92.0, 212.0, 246.0) / 255.0,
    vec3(114.0, 238.0, 196.0) / 255.0,
    vec3(236.0, 126.0, 204.0) / 255.0,
    s
  );

  float hueWave = 0.5 + 0.5 * sin(alongAxis * 1.9 + n2 * 2.2 - t * 0.25);
  vec3 richSilk = mix(darkSilk, darkAccent, hueWave * 0.48);
  vec3 chromaSplit = vec3(ribbonR - darkLine1, 0.0, ribbonB - darkLine1) * ribbonStage;

  // Dark mode mirrors light mode's subtle, line-forward editorial blending over deep #030712
  vec3 darkCol = mix(darkBase, darkVeil, emergedVeil * 0.18 * calmMask);
  darkCol = mix(
    darkCol,
    richSilk,
    clamp(
      (emergedDarkLine * 0.36 + emergedCaustic * 0.14) * nameCalm +
        nameHalo * emergedDarkLine * 0.34 +
        ignitionSpark * 0.15,
      0.0,
      0.68
    )
  );
  darkCol = mix(
    darkCol,
    darkCaustic,
    clamp(
      emergedCaustic * 0.14 * nameCalm +
        nameHalo * emergedCaustic * 0.28 +
        cursorSheen * 0.035 +
        activeRip * 0.09,
      0.0,
      0.42
    )
  );

  // Delicate prismatic edge rim + refined blue-noise grain matching light mode's restraint
  darkCol +=
    vec3(chromaSplit.r * 0.09, (chromaSplit.r - chromaSplit.b) * 0.02, -chromaSplit.b * 0.11) *
    (calmMask + nameHalo * 0.85);
  darkCol += (bnTex - 0.5) * (0.026 * grainQuiet + 0.012) * smoothstep(0.0, 0.3, rSmooth);
  darkCol += vec3(rippleChroma * 0.02, 0.0, -rippleChroma * 0.025) * ribbonStage;

  // ---- PRISMATIC LIGHT MODE PALETTE (anchored to #f9fafb / gray-50) ----
  vec3 lightBase = vec3(249.0, 250.0, 251.0) / 255.0;
  vec3 lightVeil = palette3(
    vec3(212.0, 198.0, 232.0) / 255.0,
    vec3(186.0, 222.0, 224.0) / 255.0,
    vec3(230.0, 196.0, 218.0) / 255.0,
    s
  );
  vec3 lightSilk = palette3(
    vec3(134.0, 146.0, 214.0) / 255.0,
    vec3(84.0, 174.0, 180.0) / 255.0,
    vec3(182.0, 118.0, 196.0) / 255.0,
    s
  );
  vec3 lightAccent = palette3(
    vec3(216.0, 132.0, 152.0) / 255.0,
    vec3(114.0, 192.0, 158.0) / 255.0,
    vec3(108.0, 176.0, 218.0) / 255.0,
    s
  );
  vec3 richLightSilk = mix(lightSilk, lightAccent, hueWave * 0.5);

  vec3 lightCol = mix(lightBase, lightVeil, emergedVeil * 0.44 * calmMask);
  lightCol = mix(
    lightCol,
    richLightSilk,
    clamp(
      (emergedRibbon * 0.28 + emergedCaustic * 0.20) * nameCalm +
        nameHalo * emergedRibbon * 0.30 +
        ignitionSpark * 0.18,
      0.0,
      0.62
    )
  );
  lightCol = mix(
    lightCol,
    richLightSilk,
    clamp(cursorSheen * 0.04 + activeRip * 0.10, 0.0, 0.24)
  );
  lightCol += (bnTex - 0.5) * (0.028 * grainQuiet + 0.012) * smoothstep(0.0, 0.3, rSmooth);

  vec3 color = mix(lightCol, darkCol, uDark);

  gl_FragColor = vec4(clamp(color, 0.0, 1.0), 1.0);
}
