precision highp float;

uniform sampler2D uWaveTex;
uniform sampler2D uBlueNoise;
uniform vec2 uResolution;
uniform vec2 uSimSize;
uniform float uAspect;
uniform float uTime;
uniform float uDark;
uniform float uColourSlider;
uniform float uScrollOffset;
uniform float uScrollVel;
uniform vec2 uSmoothMouse;
uniform float uCursorActive;
uniform float uChromaticBoost;

varying vec2 vUv;

float decode16(vec2 rg) {
  float hi = floor(rg.x * 255.0 + 0.5);
  float lo = floor(rg.y * 255.0 + 0.5);
  float n = (hi * 256.0 + lo) / 65534.0;
  return n * 2.0 - 1.0;
}

// Manual bilinear interpolation over 16-bit RGBA8 encoded wave simulation texture
float sampleWave(vec2 uv) {
  vec2 clamped = clamp(uv, vec2(0.0), vec2(1.0));
  vec2 coord = clamped * uSimSize - 0.5;
  vec2 f = fract(coord);
  vec2 base = (floor(coord) + 0.5) / uSimSize;
  vec2 texel = 1.0 / uSimSize;

  float a = decode16(texture2D(uWaveTex, clamp(base, vec2(0.0), vec2(1.0))).rg);
  float b = decode16(texture2D(uWaveTex, clamp(base + vec2(texel.x, 0.0), vec2(0.0), vec2(1.0))).rg);
  float c = decode16(texture2D(uWaveTex, clamp(base + vec2(0.0, texel.y), vec2(0.0), vec2(1.0))).rg);
  float d = decode16(texture2D(uWaveTex, clamp(base + texel, vec2(0.0), vec2(1.0))).rg);

  return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

// Ashima 3D Simplex Noise
vec4 permute(vec4 x) {
  return mod(((x * 34.0) + 1.0) * x, 289.0);
}

vec4 taylorInvSqrt(vec4 r) {
  return 1.79284291400159 - 0.85373472095314 * r;
}

float snoise(vec3 v) {
  const vec2 C = vec2(1.0 / 6.0, 1.0 / 3.0);
  const vec4 D = vec4(0.0, 0.5, 1.0, 2.0);

  vec3 i = floor(v + dot(v, C.yyy));
  vec3 x0 = v - i + dot(i, C.xxx);

  vec3 g = step(x0.yzx, x0.xyz);
  vec3 l = 1.0 - g;
  vec3 i1 = min(g.xyz, l.zxy);
  vec3 i2 = max(g.xyz, l.zxy);

  vec3 x1 = x0 - i1 + C.xxx;
  vec3 x2 = x0 - i2 + 2.0 * C.xxx;
  vec3 x3 = x0 - 1.0 + 3.0 * C.xxx;

  i = mod(i, 289.0);
  vec4 p = permute(
    permute(
      permute(i.z + vec4(0.0, i1.z, i2.z, 1.0)) +
      i.y + vec4(0.0, i1.y, i2.y, 1.0)
    ) +
    i.x + vec4(0.0, i1.x, i2.x, 1.0)
  );

  float n_ = 1.0 / 7.0;
  vec3 ns = n_ * D.wyz - D.xzx;

  vec4 j = p - 49.0 * floor(p * ns.z * ns.z);
  vec4 x_ = floor(j * ns.z);
  vec4 y_ = floor(j - 7.0 * x_);

  vec4 x = x_ * ns.x + ns.yyyy;
  vec4 y = y_ * ns.x + ns.yyyy;
  vec4 h = 1.0 - abs(x) - abs(y);

  vec4 b0 = vec4(x.xy, y.xy);
  vec4 b1 = vec4(x.zw, y.zw);

  vec4 s0 = floor(b0) * 2.0 + 1.0;
  vec4 s1 = floor(b1) * 2.0 + 1.0;
  vec4 sh = -step(h, vec4(0.0));

  vec4 a0 = b0.xzyw + s0.xzyw * sh.xxyy;
  vec4 a1 = b1.xzyw + s1.xzyw * sh.zzww;

  vec3 p0 = vec3(a0.xy, h.x);
  vec3 p1 = vec3(a0.zw, h.y);
  vec3 p2 = vec3(a1.xy, h.z);
  vec3 p3 = vec3(a1.zw, h.w);

  vec4 norm = taylorInvSqrt(vec4(dot(p0, p0), dot(p1, p1), dot(p2, p2), dot(p3, p3)));
  p0 *= norm.x;
  p1 *= norm.y;
  p2 *= norm.z;
  p3 *= norm.w;

  vec4 m = max(0.6 - vec4(dot(x0, x0), dot(x1, x1), dot(x2, x2), dot(x3, x3)), 0.0);
  m = m * m;
  return 42.0 * dot(m * m, vec4(dot(p0, x0), dot(p1, x1), dot(p2, x2), dot(p3, x3)));
}

// 3-octave FBM with octave rotation to avoid directional grid bias
const mat2 OCTAVE_ROT = mat2(0.80, -0.60, 0.60, 0.80);

float fbm(vec2 p, float z) {
  float value = 0.0;
  float amp = 0.52;
  for (int i = 0; i < 3; i++) {
    value += amp * snoise(vec3(p, z));
    p = OCTAVE_ROT * p * 2.03 + vec2(17.1, 31.7);
    z += 0.37;
    amp *= 0.5;
  }
  return value;
}

float evalHeight(vec2 wp, vec2 r, float t) {
  float base = fbm(wp * 1.35 + 1.85 * r, t * 0.14);
  float nRidge1 = snoise(vec3(wp * 1.9 + 2.15 * r, t * 0.21));
  float nRidge2 = snoise(vec3(OCTAVE_ROT * wp * 3.1 - 1.3 * r, t * 0.28 + 4.2));
  float ridge1 = pow(clamp(1.0 - abs(nRidge1), 0.0, 1.0), 2.5);
  float ridge2 = pow(clamp(1.0 - abs(nRidge2), 0.0, 1.0), 3.0);
  return base * 0.55 + ridge1 * 0.42 + ridge2 * 0.18;
}

float hash21(vec2 p) {
  p = fract(p * vec2(123.34, 456.21));
  p += dot(p, p + 45.32);
  return fract(p.x * p.y);
}

// 3-stop palette interpolation driven by scroll progress (About -> Experience -> Projects)
vec3 palette3(vec3 a, vec3 b, vec3 c, float s) {
  float t1 = smoothstep(0.0, 0.52, s);
  float t2 = smoothstep(0.48, 1.0, s);
  return mix(mix(a, b, t1), c, t2);
}

void main() {
  vec2 uv = vUv;
  vec2 simTexel = 1.0 / uSimSize;

  // Sample real-time 2D wave simulation + gradient
  float wC = sampleWave(uv);
  float wL = sampleWave(uv - vec2(simTexel.x, 0.0));
  float wR = sampleWave(uv + vec2(simTexel.x, 0.0));
  float wD = sampleWave(uv - vec2(0.0, simTexel.y));
  float wU = sampleWave(uv + vec2(0.0, simTexel.y));

  vec2 waveGrad = vec2(wR - wL, wU - wD) * 0.5 * uSimSize.y * 0.025;
  float waveSlope = length(waveGrad);
  float waveEnergy = clamp(waveSlope * 5.2 + abs(wC) * 1.6, 0.0, 1.5);

  // Subtle chromatic dispersion along active wavefronts
  vec2 chromaShift = waveGrad * (0.018 + 0.025 * uChromaticBoost);
  float wChromaR = sampleWave(uv + chromaShift);
  float wChromaB = sampleWave(uv - chromaShift);
  vec3 waveChroma = vec3(wChromaR - wC, 0.0, wChromaB - wC);

  // Aspect-corrected world coordinates with subtle parallax & scroll drift
  vec2 p = (uv - 0.5) * vec2(uAspect, 1.0);
  vec2 mouseWorld = (uSmoothMouse - 0.5) * vec2(uAspect, 1.0);
  p -= mouseWorld * 0.032;
  p.y -= uScrollOffset * 0.42;

  // Refract domain coordinates through the physical ripple surface
  vec2 wp = p + waveGrad * 0.34;
  float t = uTime;

  // Two-stage curl-like domain warping (ferrofluid currents)
  vec2 q = vec2(
    fbm(wp * 1.25 + vec2(t * 0.11, -t * 0.07), t * 0.09),
    fbm(wp * 1.25 + vec2(-t * 0.08, t * 0.12) + vec2(5.2, 1.3), t * 0.09 + 2.1)
  );

  vec2 scrollShear = vec2(uScrollVel * 0.18, -uScrollVel * 0.28);
  vec2 r = vec2(
    fbm(wp * 1.55 + 2.2 * q + vec2(1.7, 9.2) + vec2(t * 0.14, -t * 0.09) + scrollShear, t * 0.11),
    fbm(wp * 1.55 + 2.2 * q + vec2(8.3, 2.8) + vec2(-t * 0.11, t * 0.13) - scrollShear * 0.6, t * 0.11 + 3.4)
  );

  // Evaluate field height + cheap analytical gradient reusing warped coordinates
  float eps = 0.008;
  float hBase = evalHeight(wp, r, t);
  float hX = evalHeight(wp + vec2(eps, 0.0), r, t);
  float hY = evalHeight(wp + vec2(0.0, eps), r, t);

  vec2 fieldGrad = vec2(hX - hBase, hY - hBase) / eps;
  float H = hBase + wC * 0.58;
  vec2 totalGrad = fieldGrad * 0.55 + waveGrad * 4.8;

  // Surface normal for ferrofluid specular & thin-film Fresnel
  vec3 N = normalize(vec3(-totalGrad.x * 1.35, -totalGrad.y * 1.35, 1.0));
  vec3 V = vec3(0.0, 0.0, 1.0);

  // Orbiting grazing key light
  vec3 L1 = normalize(vec3(cos(t * 0.26) * 0.78, sin(t * 0.21) * 0.58 + 0.35, 0.62));
  vec3 H1 = normalize(L1 + V);
  float diff1 = max(dot(N, L1), 0.0);
  float spec1 = pow(max(dot(N, H1), 0.0), 20.0);

  // Interactive cursor spotlight gliding across the fluid ridges
  vec2 toMouse = mouseWorld - (uv - 0.5) * vec2(uAspect, 1.0);
  float mouseDist = length(toMouse);
  float cursorFalloff = exp(-mouseDist * mouseDist * 5.2) * uCursorActive;
  vec3 L2 = normalize(vec3(toMouse, 0.42));
  vec3 H2 = normalize(L2 + V);
  float spec2 = pow(max(dot(N, H2), 0.0), 14.0) * cursorFalloff;

  float fresnel = pow(1.0 - max(dot(N, V), 0.0), 2.8);

  // Anti-aliased topographic iso-contour lines using exact world-space gradient
  float pixelWorld = 1.0 / max(uResolution.y, 1.0);
  float contourFreq = 10.5;
  float contourPhase = H * contourFreq;
  vec2 trueWaveGrad = vec2(
    (wR - wL) / max(2.0 * simTexel.x * uAspect, 0.0001),
    (wU - wD) / max(2.0 * simTexel.y, 0.0001)
  );
  vec2 trueGrad = fieldGrad + trueWaveGrad * 0.58;
  float contourGrad = max(length(trueGrad) * contourFreq * pixelWorld, 0.008);
  float distMajor = abs(fract(contourPhase - 0.5) - 0.5) / contourGrad;
  float majorLine = 1.0 - smoothstep(0.45, 1.65, distMajor);

  float minorPhase = H * contourFreq * 2.0;
  float distMinor = abs(fract(minorPhase - 0.5) - 0.5) / (contourGrad * 2.0);
  float minorLine = (1.0 - smoothstep(0.35, 1.35, distMinor)) * 0.32;

  // Reveal contours organically on crests, near cursor, and along wave ripples
  float crestMask = smoothstep(-0.08, 0.68, H);
  float contourMask = clamp(crestMask * 0.62 + waveEnergy * 0.72 + cursorFalloff * 0.45, 0.0, 1.0);
  float contours = (majorLine + minorLine) * contourMask;

  // Signature quantized micro-block caustic shimmer on peak crests & shockwaves
  vec2 blockGrid = vec2(0.055 / max(uAspect, 0.5), 0.055);
  vec2 blockId = floor(uv / blockGrid);
  float blockRand = hash21(blockId + floor(t * 2.5) * 0.01);
  float blockTrigger = smoothstep(0.55, 1.15, waveEnergy + fresnel * 0.55) * step(0.62, blockRand);
  float blockCaustic = blockTrigger * (0.28 + 0.45 * waveEnergy);

  // Fluid luminance envelope
  float swell = smoothstep(-0.42, 0.88, H);
  float warpAccent = clamp(length(r) * 0.85, 0.0, 1.0);

  // Gentle spatial balance: keep center-left text column clean & readable, let edges breathe
  float textColumnMask = 1.0 - 0.24 * exp(-pow((uv.x - 0.36) / 0.32, 2.0));
  float atmosphere = mix(0.76, 1.08, textColumnMask);

  // ---- DARK MODE PALETTE (anchored to #030712 / gray-950) ----
  vec3 darkBase = vec3(3.0, 7.0, 18.0) / 255.0;
  vec3 darkMid = palette3(
    vec3(36.0, 44.0, 92.0) / 255.0,   // Top / About: midnight indigo
    vec3(9.0, 62.0, 76.0) / 255.0,    // Middle / Experience: deep oceanic teal
    vec3(48.0, 31.0, 78.0) / 255.0,   // Bottom / Projects: cosmic plum-indigo
    uColourSlider
  );
  vec3 darkRidge = palette3(
    vec3(68.0, 118.0, 184.0) / 255.0, // Electric slate-cyan
    vec3(34.0, 158.0, 174.0) / 255.0, // Bioluminescent cyan-teal
    vec3(114.0, 82.0, 168.0) / 255.0, // Dusk amethyst
    uColourSlider
  );
  vec3 darkIrid = palette3(
    vec3(96.0, 210.0, 232.0) / 255.0, // Cyan highlight
    vec3(104.0, 224.0, 198.0) / 255.0,// Mint-aqua highlight
    vec3(188.0, 126.0, 226.0) / 255.0,// Violet-rose highlight
    uColourSlider
  );

  vec3 darkCol = mix(darkBase, darkMid, swell * (0.48 + 0.32 * diff1) * atmosphere);
  darkCol = mix(darkCol, darkRidge, smoothstep(0.45, 0.96, swell) * warpAccent * 0.42 * atmosphere);

  // Specular ferrofluid sheen & iridescent Fresnel rim
  darkCol += darkIrid * (spec1 * 0.24 + spec2 * 0.42 + fresnel * 0.22 * (0.45 + waveEnergy)) * atmosphere;

  // Crisp glowing topographic contours
  vec3 darkContourCol = mix(darkRidge, darkIrid, clamp(waveEnergy * 0.7 + cursorFalloff * 0.5, 0.0, 1.0));
  darkCol += darkContourCol * contours * (0.26 + 0.34 * waveEnergy);

  // Chromatic dispersion & quantized micro-block caustic sparks
  darkCol += vec3(waveChroma.r * 0.9, (waveChroma.r - waveChroma.b) * 0.25, -waveChroma.b * 1.1) * 0.55;
  darkCol += darkIrid * blockCaustic * 0.22;

  // ---- LIGHT MODE PALETTE (anchored to #f9fafb / gray-50) ----
  vec3 lightBase = vec3(249.0, 250.0, 251.0) / 255.0;
  vec3 lightMid = palette3(
    vec3(204.0, 176.0, 168.0) / 255.0, // Warm clay stone
    vec3(164.0, 188.0, 192.0) / 255.0, // Misty eucalyptus slate
    vec3(186.0, 168.0, 194.0) / 255.0, // Dusty lavender stone
    uColourSlider
  );
  vec3 lightRidge = palette3(
    vec3(132.0, 110.0, 118.0) / 255.0, // Warm architectural graphite
    vec3(86.0, 124.0, 134.0) / 255.0,  // Deep slate-teal ink
    vec3(114.0, 96.0, 134.0) / 255.0,  // Plum-graphite ink
    uColourSlider
  );

  vec3 lightCol = mix(lightBase, lightMid, swell * (0.42 + 0.25 * diff1) * atmosphere);
  lightCol = mix(lightCol, lightRidge, smoothstep(0.5, 0.98, swell) * warpAccent * 0.24 * atmosphere);
  lightCol = mix(lightCol, lightBase, clamp(spec1 * 0.22 + spec2 * 0.36, 0.0, 0.45));
  lightCol = mix(lightCol, lightRidge, clamp(contours * (0.28 + 0.32 * waveEnergy), 0.0, 0.55));
  lightCol -= vec3(waveChroma.r * 0.35, 0.0, -waveChroma.b * 0.42) * 0.35;
  lightCol = mix(lightCol, lightRidge, clamp(blockCaustic * 0.14, 0.0, 0.22));

  vec3 color = mix(lightCol, darkCol, uDark);

  // Signature true-pixel blue-noise dithering for silky zero-banding film grain
  vec2 noiseUv = fract(gl_FragCoord.xy / 1024.0);
  vec3 bn = texture2D(uBlueNoise, noiseUv).rgb - 0.5;
  float grainAmp = mix(0.022, 0.032, uDark);
  color += bn * grainAmp;

  gl_FragColor = vec4(clamp(color, 0.0, 1.0), 1.0);
}
