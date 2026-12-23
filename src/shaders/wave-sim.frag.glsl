precision highp float;

uniform sampler2D uState;
uniform vec2 uTexel;
uniform float uAspect;
uniform float uInit;
uniform vec2 uMouse;
uniform vec2 uPrevMouse;
uniform float uMouseStrength;
uniform vec2 uPulsePos;
uniform float uPulseStrength;
uniform float uPulseRadius;
uniform float uScrollShift;

varying vec2 vUv;

vec2 encode16(float v) {
  float n = clamp(v * 0.5 + 0.5, 0.0, 1.0);
  float scaled = floor(n * 65534.0 + 0.5);
  float hi = floor(scaled / 256.0);
  float lo = scaled - hi * 256.0;
  return vec2(hi, lo) / 255.0;
}

float decode16(vec2 rg) {
  float hi = floor(rg.x * 255.0 + 0.5);
  float lo = floor(rg.y * 255.0 + 0.5);
  float n = (hi * 256.0 + lo) / 65534.0;
  return n * 2.0 - 1.0;
}

float sampleCurrent(vec2 uv) {
  vec2 clamped = clamp(uv, uTexel * 0.5, 1.0 - uTexel * 0.5);
  return decode16(texture2D(uState, clamped).rg);
}

float distToSegment(vec2 p, vec2 a, vec2 b, float aspect) {
  vec2 pa = (p - a) * vec2(aspect, 1.0);
  vec2 ba = (b - a) * vec2(aspect, 1.0);
  float denom = dot(ba, ba);
  float h = denom > 1e-6 ? clamp(dot(pa, ba) / denom, 0.0, 1.0) : 0.0;
  return length(pa - ba * h);
}

void main() {
  if (uInit > 0.5) {
    vec2 zero = encode16(0.0);
    gl_FragColor = vec4(zero, zero);
    return;
  }

  vec2 uv = vUv + vec2(0.0, uScrollShift);
  bool outOfBounds = uv.y < 0.0 || uv.y > 1.0;

  vec4 center = texture2D(uState, clamp(uv, uTexel * 0.5, 1.0 - uTexel * 0.5));
  float u = outOfBounds ? 0.0 : decode16(center.rg);
  float uPrev = outOfBounds ? 0.0 : decode16(center.ba);

  // 9-point isotropic Laplacian for circular, grid-artifact-free wavefronts
  float uL = sampleCurrent(uv + vec2(-uTexel.x, 0.0));
  float uR = sampleCurrent(uv + vec2(uTexel.x, 0.0));
  float uD = sampleCurrent(uv + vec2(0.0, -uTexel.y));
  float uU = sampleCurrent(uv + vec2(0.0, uTexel.y));

  float uDL = sampleCurrent(uv + vec2(-uTexel.x, -uTexel.y));
  float uDR = sampleCurrent(uv + vec2(uTexel.x, -uTexel.y));
  float uUL = sampleCurrent(uv + vec2(-uTexel.x, uTexel.y));
  float uUR = sampleCurrent(uv + vec2(uTexel.x, uTexel.y));

  float avg = (uL + uR + uD + uU) * 0.20 + (uDL + uDR + uUL + uUR) * 0.05;
  float lap = avg - u;

  // Soft absorbing boundary so ripples fade out cleanly at viewport edges
  float edgeDist = min(min(vUv.x, 1.0 - vUv.x), min(vUv.y, 1.0 - vUv.y));
  float edgeMask = smoothstep(0.0, 0.055, edgeDist);
  float damping = mix(0.90, 0.987, edgeMask);

  float uNext = (2.0 * u - uPrev + 1.15 * lap) * damping;

  // Continuous pointer fluid wake (capsule from previous pointer to current pointer)
  if (uMouseStrength > 0.001) {
    float d = distToSegment(vUv, uPrevMouse, uMouse, uAspect);
    float radius = 0.032;
    float brush = exp(-(d * d) / (radius * radius));
    uNext += brush * uMouseStrength;
  }

  // Click shockwave / ambient seismic pulse (Mexican-hat ring profile)
  if (abs(uPulseStrength) > 0.001) {
    vec2 diff = (vUv - uPulsePos) * vec2(uAspect, 1.0);
    float dist = length(diff);
    float r = max(uPulseRadius, 0.008);
    float x = dist / r;
    float impulse = (1.0 - 1.35 * x * x) * exp(-x * x);
    uNext += impulse * uPulseStrength;
  }

  uNext = clamp(uNext, -0.98, 0.98);

  gl_FragColor = vec4(encode16(uNext), encode16(u));
}
