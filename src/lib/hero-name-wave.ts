import type * as THREE from "three"

type RGB = [number, number, number]

// Exact 1:1 port of Ashima 2D simplex noise from `src/shaders/field.frag.glsl`
// so ribbons slicing through the hero name match the WebGL canvas pixel-for-pixel.
function mod289(x: number): number {
  return x - Math.floor(x * (1.0 / 289.0)) * 289.0
}

function permute(x: number): number {
  return mod289((x * 34.0 + 1.0) * x)
}

function fract(x: number): number {
  return x - Math.floor(x)
}

function snoise2(vx: number, vy: number): number {
  const C0 = 0.211324865405187
  const C1 = 0.366025403784439
  const C2 = -0.577350269189626
  const C3 = 0.024390243902439

  const dotVC = (vx + vy) * C1
  let ix = Math.floor(vx + dotVC)
  let iy = Math.floor(vy + dotVC)

  const dotIC = (ix + iy) * C0
  const x0x = vx - ix + dotIC
  const x0y = vy - iy + dotIC

  const i1x = x0x > x0y ? 1.0 : 0.0
  const i1y = x0x > x0y ? 0.0 : 1.0

  const x12x = x0x + C0 - i1x
  const x12y = x0y + C0 - i1y
  const x12z = x0x + C2
  const x12w = x0y + C2

  ix = mod289(ix)
  iy = mod289(iy)

  const p0 = permute(permute(iy) + ix)
  const p1 = permute(permute(iy + i1y) + ix + i1x)
  const p2 = permute(permute(iy + 1.0) + ix + 1.0)

  let m0 = Math.max(0.5 - (x0x * x0x + x0y * x0y), 0.0)
  let m1 = Math.max(0.5 - (x12x * x12x + x12y * x12y), 0.0)
  let m2 = Math.max(0.5 - (x12z * x12z + x12w * x12w), 0.0)
  m0 = m0 * m0 * m0 * m0
  m1 = m1 * m1 * m1 * m1
  m2 = m2 * m2 * m2 * m2

  const x0 = 2.0 * fract(p0 * C3) - 1.0
  const x1 = 2.0 * fract(p1 * C3) - 1.0
  const x2 = 2.0 * fract(p2 * C3) - 1.0

  const h0 = Math.abs(x0) - 0.5
  const h1 = Math.abs(x1) - 0.5
  const h2 = Math.abs(x2) - 0.5

  const a0 = x0 - Math.floor(x0 + 0.5)
  const a1 = x1 - Math.floor(x1 + 0.5)
  const a2 = x2 - Math.floor(x2 + 0.5)

  m0 *= 1.79284291400159 - 0.85373472095314 * (a0 * a0 + h0 * h0)
  m1 *= 1.79284291400159 - 0.85373472095314 * (a1 * a1 + h1 * h1)
  m2 *= 1.79284291400159 - 0.85373472095314 * (a2 * a2 + h2 * h2)

  const g0 = a0 * x0x + h0 * x0y
  const g1 = a1 * x12x + h1 * x12y
  const g2 = a2 * x12z + h2 * x12w

  return 130.0 * (m0 * g0 + m1 * g1 + m2 * g2)
}

function smoothstep(edge0: number, edge1: number, x: number): number {
  const t = Math.max(0, Math.min(1, (x - edge0) / (edge1 - edge0)))
  return t * t * (3 - 2 * t)
}

function mixRgb(a: RGB, b: RGB, t: number): RGB {
  return [a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t]
}

function palette3Rgb(a: RGB, b: RGB, c: RGB, s: number): RGB {
  const t1 = smoothstep(0.0, 0.52, s)
  const t2 = smoothstep(0.48, 1.0, s)
  return mixRgb(mixRgb(a, b, t1), c, t2)
}

export interface HeroWaveState {
  aspect: number
  time: number
  darkValue: number
  colourSlider: number
  revealProgress: number
  scrollOffset: number
  scrollVel: number
  smoothMouseX: number
  smoothMouseY: number
  mouseVelX: number
  mouseVelY: number
  cursorActive: number
  ripples: THREE.Vector4[]
}

const PAD_Y = 8

export class HeroNameWaveRenderer {
  private container: HTMLElement | null = null
  private textEl: HTMLElement | null = null
  private canvas: HTMLCanvasElement | null = null
  private ctx: CanvasRenderingContext2D | null = null

  // Tiny smooth field buffer (evaluated with exact shader math, upscaled smoothly inside Retina text mask)
  private fieldCanvas: HTMLCanvasElement
  private fieldCtx: CanvasRenderingContext2D | null
  private fieldImageData: ImageData | null = null
  private fieldW = 72
  private fieldH = 20

  // Cached layout & font metrics
  private cssW = 0
  private cssH = 0
  private dpr = 1
  private left = 0
  private top = 0
  private isFixed = true
  private fontCss = ""
  private baselineY = 0
  private valid = false

  constructor() {
    this.fieldCanvas = document.createElement("canvas")
    this.fieldCanvas.width = this.fieldW
    this.fieldCanvas.height = this.fieldH
    this.fieldCtx = this.fieldCanvas.getContext("2d")
    if (this.fieldCtx) {
      this.fieldImageData = this.fieldCtx.createImageData(this.fieldW, this.fieldH)
    }
  }

  measure() {
    const container = document.getElementById("hero-name")
    const canvas = document.getElementById("hero-name-canvas") as HTMLCanvasElement | null
    const textEl = container?.querySelector(".hero-name-text") as HTMLElement | null

    this.container = container
    this.textEl = textEl
    this.canvas = canvas

    if (!container || !canvas || !textEl) {
      this.valid = false
      return
    }

    const rect = textEl.getBoundingClientRect()
    if (rect.width <= 0 || rect.height <= 0) {
      this.valid = false
      return
    }

    const headerEl = container.closest("header") ?? container
    this.isFixed = window.getComputedStyle(headerEl).position === "fixed"
    this.left = rect.left
    this.top = this.isFixed ? rect.top : rect.top + window.scrollY

    const style = window.getComputedStyle(textEl)
    this.fontCss = `${style.fontStyle} ${style.fontWeight} ${style.fontSize} ${style.fontFamily}`

    this.dpr = Math.min(window.devicePixelRatio || 1, 3)
    this.cssW = Math.ceil(rect.width) + 4
    this.cssH = Math.ceil(rect.height) + PAD_Y * 2

    canvas.width = Math.round(this.cssW * this.dpr)
    canvas.height = Math.round(this.cssH * this.dpr)
    canvas.style.width = `${this.cssW}px`
    canvas.style.height = `${this.cssH}px`

    this.ctx = canvas.getContext("2d")
    if (!this.ctx) {
      this.valid = false
      return
    }

    this.ctx.setTransform(this.dpr, 0, 0, this.dpr, 0, 0)
    this.ctx.font = this.fontCss
    const metrics = this.ctx.measureText("Gus Ryan")
    const ascent = metrics.actualBoundingBoxAscent || parseFloat(style.fontSize) * 0.72
    const descent = metrics.actualBoundingBoxDescent || parseFloat(style.fontSize) * 0.22
    // Center the glyph bounding box cleanly inside the text rect + vertical descender padding
    this.baselineY = PAD_Y + (rect.height + ascent - descent) * 0.5

    // Keep field resolution proportional to text box (~1,400 pixels total -> <0.1ms/frame on mobile)
    const targetW = 72
    const targetH = Math.max(18, Math.round((targetW * this.cssH) / Math.max(this.cssW, 1)))
    if (targetW !== this.fieldW || targetH !== this.fieldH) {
      this.fieldW = targetW
      this.fieldH = targetH
      this.fieldCanvas.width = targetW
      this.fieldCanvas.height = targetH
      this.fieldCtx = this.fieldCanvas.getContext("2d")
      this.fieldImageData = this.fieldCtx ? this.fieldCtx.createImageData(targetW, targetH) : null
    }

    this.valid = true
  }

  render(state: HeroWaveState) {
    if (!this.valid || !this.ctx || !this.fieldCtx || !this.fieldImageData || !this.container) {
      return
    }

    const winW = Math.max(window.innerWidth, 1)
    const winH = Math.max(window.innerHeight, 1)
    const aspect = state.aspect
    const scrollAdj = this.isFixed ? 0 : window.scrollY
    const topPx = this.top - scrollAdj - PAD_Y

    // Skip work if scrolled completely offscreen on mobile
    if (topPx + this.cssH < -20 || topPx > winH + 20) {
      return
    }

    const t = state.time
    const r = Math.max(0, Math.min(1, state.revealProgress))
    const rSmooth = r * r * (3 - 2 * r)
    const uncoil = (1 - rSmooth) * (1 - rSmooth)

    const s = Math.max(0, Math.min(1, state.colourSlider))
    const sMid = smoothstep(0.0, 0.55, s)
    const sBot = smoothstep(0.35, 1.0, s)

    const theta = 0.72 + (0.14 - 0.72) * sMid - 0.52 * sBot + uncoil * 0.34
    const cosT = Math.cos(theta)
    const sinT = Math.sin(theta)
    const k = 0.22 * sMid + 1.15 * sBot * sBot

    const freq1 = (2.45 + 1.45 * sMid + 0.95 * sBot) * (1.0 - 0.16 * uncoil)
    const freq2 = (3.65 + 2.35 * sMid + 1.15 * sBot) * (1.0 - 0.12 * uncoil)
    const turb = 1.95 + (1.25 - 1.95) * sMid + 0.35 * sBot
    const harmonicAmp = 0.15 + 0.75 * sMid * (1.0 - 0.4 * sBot)
    const foldSharp1 = 3.8 + 1.9 * sMid - 0.4 * sBot
    const foldSharp2 = 5.0 + 2.2 * sMid - 0.3 * sBot
    const scrollPhase = state.scrollVel * 0.18
    const introPhase = -uncoil * 2.1

    const mouseWorldX = (state.smoothMouseX - 0.5) * aspect
    const mouseWorldY = state.smoothMouseY - 0.5

    // High-contrast, vivid jewel hues for Light Mode & luminous prismatic hues for Dark Mode
    // matching the exact About -> Experience -> Projects scroll progression of `field.frag.glsl`
    const lightBase: RGB = [15, 23, 42]
    const lightSilk = palette3Rgb([46, 78, 224], [10, 138, 152], [128, 56, 222], s)
    const lightAccent = palette3Rgb([220, 46, 132], [16, 168, 126], [16, 132, 224], s)
    const lightPeak = palette3Rgb([14, 165, 233], [16, 185, 129], [217, 70, 239], s)

    const darkBase: RGB = [244, 247, 251]
    const darkSilk = palette3Rgb([92, 164, 255], [48, 212, 210], [186, 120, 255], s)
    const darkAccent = palette3Rgb([244, 108, 196], [96, 238, 186], [76, 206, 252], s)
    const darkPeak = palette3Rgb([168, 242, 255], [176, 248, 222], [248, 196, 255], s)

    const baseCol = mixRgb(lightBase, darkBase, state.darkValue)
    const silkCol = mixRgb(lightSilk, darkSilk, state.darkValue)
    const accentCol = mixRgb(lightAccent, darkAccent, state.darkValue)
    const peakCol = mixRgb(lightPeak, darkPeak, state.darkValue)

    const data = this.fieldImageData.data
    const fw = this.fieldW
    const fh = this.fieldH
    const qScale = 0.85 + 0.14 * uncoil
    const dispAmt = 0.22

    // Pre-filter active ripples so idle frames skip the inner ripple loop completely
    const activeRipples: THREE.Vector4[] = []
    for (let i = 0; i < state.ripples.length; i++) {
      if (state.ripples[i].w > 0.001) activeRipples.push(state.ripples[i])
    }

    let idx = 0
    for (let pyIdx = 0; pyIdx < fh; pyIdx++) {
      const screenY = topPx + ((pyIdx + 0.5) / fh) * this.cssH
      const uvY = 1.0 - screenY / winH
      const pY = uvY - 0.5

      for (let pxIdx = 0; pxIdx < fw; pxIdx++) {
        const screenX = this.left + ((pxIdx + 0.5) / fw) * this.cssW
        const uvX = screenX / winW
        const pX = (uvX - 0.5) * aspect

        // Exact pointer warp from `field.frag.glsl`
        let warpX = 0
        let warpY = 0
        if (state.cursorActive > 0.001) {
          const toX = pX - mouseWorldX
          const toY = pY - mouseWorldY
          const d2 = toX * toX + toY * toY
          const falloff = Math.exp(-d2 * 45.0) * state.cursorActive
          const invD = 1.0 / Math.max(Math.sqrt(d2), 0.02)
          warpX = state.mouseVelX * falloff * 0.045 - toX * invD * falloff * 0.004
          warpY = state.mouseVelY * falloff * 0.045 - toY * invD * falloff * 0.004
        }

        // Exact ripple warp & crest from `field.frag.glsl`
        let rippleCrest = 0
        for (let ri = 0; ri < activeRipples.length; ri++) {
          const rip = activeRipples[ri]
          const dx = pX - (rip.x - 0.5) * aspect
          const dy = pY - (rip.y - 0.5)
          const d = Math.hypot(dx, dy)
          const band = d - rip.z * 0.44
          const env = Math.exp(-(band * band) / 0.0026) * Math.exp(-rip.z * 1.4) * rip.w
          const wave = Math.sin(band * 30.0) * env
          const invD = 1.0 / Math.max(d, 0.004)
          warpX += dx * invD * wave * 0.024
          warpY += dy * invD * wave * 0.024
          if (wave > 0) rippleCrest += wave
        }

        // Exact domain coordinates & simplex noise from `field.frag.glsl`
        const qX = pX * qScale + warpX
        const qY = pY * qScale + warpY - state.scrollOffset * 0.12

        const n1 = snoise2(qX * 0.95 + t * 0.07, qY * 0.95 - t * 0.045)
        const n2 = snoise2(qX * 1.35 - t * 0.055 + n1 * 0.6, qY * 1.35 + t * 0.075 + n1 * 0.6)

        // Exact column-major rot2(theta) * q and singularity-free curvature
        const rpX = cosT * qX + sinT * qY
        const rpY = -sinT * qX + cosT * qY
        const kRx = k * rpX
        const kRy = 1.0 - k * rpY
        const denom = Math.sqrt(kRx * kRx + kRy * kRy) + 1.0
        const curvedAxis = -(k * (rpX * rpX + rpY * rpY) - 2.0 * rpY) / denom

        const harmonic =
          Math.sin(rpX * (2.2 + 1.1 * sMid) - t * 0.24 + n2 * 0.85) * harmonicAmp

        const phase1 =
          curvedAxis * freq1 + n1 * turb + n2 * 0.65 + harmonic - t * 0.32 + scrollPhase + introPhase
        const phase2 =
          curvedAxis * freq2 -
          rpX * (0.95 + 0.45 * sMid) +
          n2 * (1.85 - 0.25 * sMid) +
          t * 0.24 -
          scrollPhase * 0.6 -
          introPhase * 0.65

        const f1 = Math.sin(phase1)
        const f2 = Math.sin(phase2)

        // Broaden the ribbon silhouette slightly inside the letters so every passing line
        // unmistakably illuminates and colours the exact glyph pixels it intersects
        const r1 = Math.pow(Math.max(0, 1.0 - Math.abs(f1)), foldSharp1 * 0.62)
        const r2 = Math.pow(Math.max(0, 1.0 - Math.abs(f2)), foldSharp2 * 0.65)
        const rR = Math.pow(Math.max(0, 1.0 - Math.abs(Math.sin(phase1 + dispAmt))), foldSharp1 * 0.72)
        const rB = Math.pow(Math.max(0, 1.0 - Math.abs(Math.sin(phase1 - dispAmt))), foldSharp1 * 0.72)

        const ribbon = r1 * 0.88 + r2 * 0.62
        const caustic = Math.pow(Math.max(0, 1.0 - Math.abs(f1 + f2 * 0.65) * 0.62), 4.2)

        const hueWave = 0.5 + 0.5 * Math.sin(rpX * 1.9 + n2 * 2.2 - t * 0.25)
        const richSilk = mixRgb(silkCol, accentCol, hueWave * 0.58)

        // Blend from crisp base ink into exact matching ribbon colour wherever a line intersects the letter
        const intensity = Math.min(1.0, ribbon * 1.05 + caustic * 0.55 + rippleCrest * 1.5)
        const peakMix = Math.min(0.7, caustic * 0.75 + rippleCrest * 1.1)
        const ribbonTone = mixRgb(richSilk, peakCol, peakMix)
        const col = mixRgb(baseCol, ribbonTone, intensity)

        // Subtle prismatic chromatic edge split along the ribbon intersection
        const cShiftR = (rR - r1) * (state.darkValue > 0.5 ? 55 : 42)
        const cShiftB = (rB - r1) * (state.darkValue > 0.5 ? 65 : 48)

        data[idx++] = Math.max(0, Math.min(255, Math.round(col[0] + cShiftR)))
        data[idx++] = Math.max(0, Math.min(255, Math.round(col[1] + (cShiftR - cShiftB) * 0.15)))
        data[idx++] = Math.max(0, Math.min(255, Math.round(col[2] - cShiftB)))
        data[idx++] = 255
      }
    }

    this.fieldCtx.putImageData(this.fieldImageData, 0, 0)

    const ctx = this.ctx
    ctx.save()
    ctx.setTransform(this.dpr, 0, 0, this.dpr, 0, 0)
    ctx.clearRect(0, 0, this.cssW, this.cssH)

    // 1. Draw crisp native-Retina text alpha mask
    ctx.globalCompositeOperation = "source-over"
    ctx.font = this.fontCss
    ctx.textBaseline = "alphabetic"
    ctx.fillStyle = "#ffffff"
    ctx.fillText("Gus Ryan", 0, this.baselineY)

    // 2. Clip the pixel-exact live ribbon field strictly inside the Retina glyphs
    ctx.globalCompositeOperation = "source-in"
    ctx.imageSmoothingEnabled = true
    ctx.drawImage(this.fieldCanvas, 0, 0, this.cssW, this.cssH)
    ctx.restore()

    if (!this.container.dataset.canvasActive) {
      this.container.dataset.canvasActive = "true"
    }
  }

  dispose() {
    if (this.container) {
      delete this.container.dataset.canvasActive
    }
    this.container = null
    this.textEl = null
    this.canvas = null
    this.ctx = null
    this.valid = false
  }
}
