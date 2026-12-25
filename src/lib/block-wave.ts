import * as THREE from "three"
import { getDarkMode, darkModeEvent } from "./dark"

// @ts-ignore
import fullscreenVert from "../shaders/fullscreen.vert.glsl"
// @ts-ignore
import fieldFrag from "../shaders/field.frag.glsl"

const MAX_RIPPLES = 6
const RIPPLE_LIFETIME = 3.2
const REVEAL_DURATION = 2.0

type RGB = [number, number, number]

function smoothstep(edge0: number, edge1: number, x: number) {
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

function toCssRgb(c: RGB) {
  return `rgb(${Math.round(c[0])},${Math.round(c[1])},${Math.round(c[2])})`
}

export default class BlockWave {
  canvas: HTMLCanvasElement
  renderer: THREE.WebGLRenderer
  camera: THREE.OrthographicCamera
  quadGeo: THREE.PlaneGeometry
  scene: THREE.Scene
  material: THREE.ShaderMaterial
  blueNoiseTex: THREE.Texture

  darkValue = 1.0
  darkMode = true
  time = Math.random() * 40
  revealProgress = 0.0

  colourSliderTarget = 0.0
  colourSliderValue = 0.0
  colourSliderVel = 0.0

  // Smooth pointer wake
  mouse = new THREE.Vector2(0.65, 0.45)
  smoothMouse = new THREE.Vector2(0.65, 0.45)
  mouseVel = new THREE.Vector2(0, 0)
  cursorActive = 0
  cursorTargetActive = 0
  hasPointer = false

  // Ring buffer of analytical ripples: (x, y, age, strength)
  ripples: THREE.Vector4[] = Array.from(
    { length: MAX_RIPPLES },
    () => new THREE.Vector4(0.5, 0.5, 99, 0),
  )
  nextRippleIndex = 0

  // Scroll physics (critically-damped 2nd-order lag for weighty, fluid inertia)
  lastScrollY = 0
  scrollOffset = 0
  scrollOffsetVel = 0
  scrollVel = 0
  scrollImpulse = 0

  // Hero name live wave-coupled ink element & cached layout bounds
  heroNameEl: HTMLElement | null = null
  nameMetrics = { left: 0, top: 0, right: 0, bottom: 0, isFixed: true, valid: false }

  // Loop & lifecycle
  rafId: number | null = null
  lastFrameTime = 0
  disposed = false
  reducedMotion = false
  isCoarsePointer = false
  lastWidth = 0
  lastHeight = 0

  private boundResize: () => void
  private boundDarkMode: () => void
  private boundPointerMove: (e: PointerEvent) => void
  private boundPointerDown: (e: PointerEvent) => void
  private boundPointerLeave: () => void
  private boundScroll: () => void
  private boundVisibility: () => void

  constructor(canvas: HTMLCanvasElement, options?: { reducedMotion?: boolean }) {
    this.canvas = canvas
    this.reducedMotion = options?.reducedMotion ?? false
    this.isCoarsePointer = window.matchMedia("(pointer: coarse)").matches
    this.revealProgress = this.reducedMotion ? 1.0 : 0.0

    this.camera = new THREE.OrthographicCamera(-1, 1, 1, -1, 0, 1)
    this.quadGeo = new THREE.PlaneGeometry(2, 2)

    this.renderer = new THREE.WebGLRenderer({
      canvas,
      antialias: false,
      alpha: false,
      depth: false,
      stencil: false,
      powerPreference: this.isCoarsePointer ? "default" : "high-performance",
    })
    this.applySize()

    const loader = new THREE.TextureLoader()
    this.blueNoiseTex = loader.load("/textures/blue-noise.webp", () => {
      if (this.reducedMotion && !this.disposed) {
        this.renderFrame()
      }
    })
    this.blueNoiseTex.wrapS = THREE.RepeatWrapping
    this.blueNoiseTex.wrapT = THREE.RepeatWrapping
    this.blueNoiseTex.minFilter = THREE.NearestFilter
    this.blueNoiseTex.magFilter = THREE.NearestFilter

    this.setDarkMode()
    this.darkValue = this.darkMode ? 1.0 : 0.0

    const dpr = this.renderer.getPixelRatio()
    this.material = new THREE.ShaderMaterial({
      vertexShader: fullscreenVert,
      fragmentShader: fieldFrag,
      depthTest: false,
      depthWrite: false,
      uniforms: {
        uBlueNoise: { value: this.blueNoiseTex },
        uResolution: {
          value: new THREE.Vector2(window.innerWidth * dpr, window.innerHeight * dpr),
        },
        uAspect: { value: window.innerWidth / Math.max(window.innerHeight, 1) },
        uTime: { value: this.time },
        uDark: { value: this.darkValue },
        uColourSlider: { value: this.colourSliderValue },
        uReveal: { value: this.revealProgress },
        uScrollOffset: { value: 0.0 },
        uScrollVel: { value: 0.0 },
        uSmoothMouse: { value: this.smoothMouse.clone() },
        uMouseVel: { value: this.mouseVel.clone() },
        uCursorActive: { value: 0.0 },
        uRipples: { value: this.ripples },
      },
    })

    this.scene = new THREE.Scene()
    this.scene.add(new THREE.Mesh(this.quadGeo, this.material))

    this.lastScrollY = window.scrollY
    this.syncScrollProgress()
    this.measureNameRect()
    document.fonts?.ready.then(() => {
      if (!this.disposed) this.measureNameRect()
    })
    this.colourSliderValue = this.colourSliderTarget
    this.scrollOffset = window.scrollY / Math.max(window.innerHeight, 1)

    if (!this.reducedMotion) {
      // Soft opening wave bloom on mount
      this.spawnRipple(0.68, 0.54, 0.38)
    }

    this.boundResize = this.onResize.bind(this)
    this.boundDarkMode = this.setDarkMode.bind(this)
    this.boundPointerMove = this.onPointerMove.bind(this)
    this.boundPointerDown = this.onPointerDown.bind(this)
    this.boundPointerLeave = this.onPointerLeave.bind(this)
    this.boundScroll = this.onScroll.bind(this)
    this.boundVisibility = this.onVisibilityChange.bind(this)

    window.addEventListener("resize", this.boundResize)
    window.addEventListener(darkModeEvent.type, this.boundDarkMode)
    window.addEventListener("scroll", this.boundScroll, { passive: true })
    document.addEventListener("visibilitychange", this.boundVisibility)

    if (!this.reducedMotion) {
      window.addEventListener("pointermove", this.boundPointerMove, { passive: true })
      window.addEventListener("pointerdown", this.boundPointerDown, { passive: true })
      document.addEventListener("pointerleave", this.boundPointerLeave)
    }
  }

  private getTargetDpr() {
    const rawDpr = window.devicePixelRatio || 1
    // Smooth caustic sheets + blue-noise dithering look crisp at 1x on high-DPI phones
    // while avoiding 4x-9x pixel fill rate overhead on mobile GPUs
    return this.isCoarsePointer ? Math.min(rawDpr, 1.0) : Math.min(rawDpr, 1.5)
  }

  private applySize() {
    const width = window.innerWidth
    const height = Math.max(window.innerHeight, 1)
    this.lastWidth = width
    this.lastHeight = height
    this.renderer.setPixelRatio(this.getTargetDpr())
    this.renderer.setSize(width, height, false)
  }

  private spawnRipple(nx: number, ny: number, strength: number) {
    this.ripples[this.nextRippleIndex].set(nx, ny, 0.0, strength)
    this.nextRippleIndex = (this.nextRippleIndex + 1) % MAX_RIPPLES
  }

  private measureNameRect() {
    const el = document.getElementById("hero-name")
    this.heroNameEl = el
    if (!el) {
      this.nameMetrics.valid = false
      return
    }
    const rect = el.getBoundingClientRect()
    const headerEl = el.closest("header") ?? el
    const isFixed = window.getComputedStyle(headerEl).position === "fixed"
    this.nameMetrics = {
      left: rect.left,
      right: rect.right,
      top: isFixed ? rect.top : rect.top + window.scrollY,
      bottom: isFixed ? rect.bottom : rect.bottom + window.scrollY,
      isFixed,
      valid: rect.width > 0 && rect.height > 0,
    }
    if (!this.reducedMotion) {
      el.dataset.bgSync = "true"
    }
  }

  // Evaluates the same live silk-ribbon geometry, scroll palette, and ripples across
  // `#hero-name` so passing background ribbons visibly wash colour through each letter
  // in both light mode and dark mode.
  private updateHeroNameBlend() {
    const el = this.heroNameEl
    if (!el || !this.nameMetrics.valid || this.reducedMotion) return

    const w = Math.max(window.innerWidth, 1)
    const h = Math.max(window.innerHeight, 1)
    const aspect = w / h
    const scrollAdj = this.nameMetrics.isFixed ? 0 : window.scrollY
    const midY = (this.nameMetrics.top + this.nameMetrics.bottom) * 0.5 - scrollAdj
    const uvY = 1.0 - midY / h

    const s = Math.max(0, Math.min(1, this.colourSliderValue))
    const sMid = smoothstep(0.0, 0.55, s)
    const sBot = smoothstep(0.35, 1.0, s)
    const t = this.time

    const theta = 0.72 + (0.14 - 0.72) * sMid - 0.52 * sBot
    const cosT = Math.cos(theta)
    const sinT = Math.sin(theta)
    const k = 0.22 * sMid + 1.15 * sBot * sBot
    const freq1 = 2.45 + 1.45 * sMid + 0.95 * sBot
    const freq2 = 3.65 + 2.35 * sMid + 1.15 * sBot
    const scrollPhase = this.scrollVel * 0.18

    // High-contrast saturated jewel hues for Light Mode, luminous prismatic hues for Dark Mode
    const lightBase: RGB = [15, 23, 42]
    const lightPrimary = palette3Rgb([37, 70, 240], [8, 132, 146], [124, 58, 237], s)
    const lightSecondary = palette3Rgb([225, 29, 132], [5, 162, 118], [2, 132, 199], s)
    const lightPeak = palette3Rgb([14, 165, 233], [16, 185, 129], [217, 70, 239], s)

    const darkBase: RGB = [248, 250, 252]
    const darkPrimary = palette3Rgb([56, 189, 248], [45, 212, 191], [192, 132, 252], s)
    const darkSecondary = palette3Rgb([244, 114, 182], [52, 211, 153], [56, 189, 248], s)
    const darkPeak = palette3Rgb([165, 243, 252], [167, 243, 208], [245, 208, 254], s)

    const baseCol = mixRgb(lightBase, darkBase, this.darkValue)
    const primCol = mixRgb(lightPrimary, darkPrimary, this.darkValue)
    const secCol = mixRgb(lightSecondary, darkSecondary, this.darkValue)
    const peakCol = mixRgb(lightPeak, darkPeak, this.darkValue)

    const stops: string[] = []
    const sampleCount = 7
    for (let i = 0; i < sampleCount; i++) {
      const frac = i / (sampleCount - 1)
      const xPx = this.nameMetrics.left + (this.nameMetrics.right - this.nameMetrics.left) * frac
      const uvX = xPx / w

      const px = (uvX - 0.5) * aspect
      const py = uvY - 0.5
      const qx = px * 0.85
      const qy = py * 0.85 - this.scrollOffset * 0.12

      // GLSL mat2(c, -s, s, c) * q (column-major)
      const rpx = cosT * qx + sinT * qy
      const rpy = -sinT * qx + cosT * qy
      const denom = Math.sqrt(k * rpx * (k * rpx) + (1 - k * rpy) * (1 - k * rpy)) + 1
      const curvedAxis = -(k * (rpx * rpx + rpy * rpy) - 2 * rpy) / denom

      // Amplified spatial spread across the letters so an unmistakable colour band
      // glides smoothly from letter to letter in sync with the live background ribbons
      const letterSpread = (frac - 0.5) * 2.1
      const flow =
        Math.sin(qx * 1.45 + letterSpread * 0.5 + t * 0.14) *
          Math.cos(qy * 1.45 - t * 0.1) *
          0.8 +
        Math.sin(rpx * 2.1 + letterSpread * 0.7 - t * 0.28) * 0.35

      const f1 = Math.sin(
        curvedAxis * freq1 + letterSpread * 1.45 + flow * 1.3 - t * 0.42 + scrollPhase * 1.4,
      )
      const f2 = Math.sin(
        curvedAxis * freq2 -
          letterSpread * 1.15 -
          rpx * (0.95 + 0.45 * sMid) +
          flow +
          t * 0.32 -
          scrollPhase * 0.8,
      )

      let energy =
        Math.pow(Math.max(0, 1 - Math.abs(f1)), 1.55) * 0.95 +
        Math.pow(Math.max(0, 1 - Math.abs(f2)), 2.1) * 0.55

      // Active click/tap ripples visibly wash across the name as the wavefront hits
      for (let j = 0; j < MAX_RIPPLES; j++) {
        const rip = this.ripples[j]
        if (rip.w > 0.001) {
          const rx = (rip.x - 0.5) * aspect
          const ry = rip.y - 0.5
          const d = Math.hypot(px - rx, py - ry)
          const band = d - rip.z * 0.44
          const env = Math.exp(-(band * band) / 0.005) * Math.exp(-rip.z * 1.35) * rip.w
          energy += Math.max(0, Math.sin(band * 30)) * env * 1.65
        }
      }

      const blend = Math.min(1.0, 0.22 + energy * 0.92)
      const peakMix = smoothstep(0.75, 1.35, energy) * 0.65
      const hueMix = 0.5 + 0.5 * Math.sin(rpx * 2.4 + frac * 3.2 - t * 0.48)
      const ribbonCol = mixRgb(mixRgb(primCol, secCol, hueMix), peakCol, peakMix)
      const col = mixRgb(baseCol, ribbonCol, blend)
      stops.push(`${toCssRgb(col)} ${Math.round(frac * 100)}%`)
    }

    const angleDeg = Math.round(100 + ((theta * 180) / Math.PI) * 0.45)
    el.style.setProperty("--hero-wave-bg", `linear-gradient(${angleDeg}deg, ${stops.join(", ")})`)
  }

  private syncScrollProgress() {
    const maxScroll = Math.max(document.documentElement.scrollHeight - window.innerHeight, 1)
    this.setColourTarget(window.scrollY / maxScroll)
  }

  private onScroll() {
    const y = window.scrollY
    const dy = y - this.lastScrollY
    this.lastScrollY = y

    const normDy = dy / Math.max(window.innerHeight, 1)
    this.scrollImpulse = THREE.MathUtils.clamp(this.scrollImpulse + normDy * 0.85, -0.8, 0.8)
    this.syncScrollProgress()
  }

  private onPointerMove(e: PointerEvent) {
    if (e.pointerType === "touch") return
    const nx = e.clientX / Math.max(window.innerWidth, 1)
    const ny = 1.0 - e.clientY / Math.max(window.innerHeight, 1)

    if (!this.hasPointer) {
      this.mouse.set(nx, ny)
      this.smoothMouse.set(nx, ny)
      this.hasPointer = true
    } else {
      const dx = (nx - this.mouse.x) * (window.innerWidth / Math.max(window.innerHeight, 1))
      const dy = ny - this.mouse.y
      this.mouseVel.x = THREE.MathUtils.clamp(this.mouseVel.x + dx * 0.7, -0.35, 0.35)
      this.mouseVel.y = THREE.MathUtils.clamp(this.mouseVel.y + dy * 0.7, -0.35, 0.35)
      this.mouse.set(nx, ny)
    }
    this.cursorTargetActive = 1.0
  }

  private onPointerDown(e: PointerEvent) {
    const nx = e.clientX / Math.max(window.innerWidth, 1)
    const ny = 1.0 - e.clientY / Math.max(window.innerHeight, 1)
    this.spawnRipple(nx, ny, 0.42)
    this.mouse.set(nx, ny)
    this.hasPointer = true
    if (e.pointerType !== "touch") {
      this.cursorTargetActive = 1.0
    }
  }

  private onPointerLeave() {
    this.cursorTargetActive = 0.0
  }

  private onVisibilityChange() {
    if (!document.hidden) {
      this.lastFrameTime = performance.now()
    }
  }

  onResize() {
    const width = window.innerWidth
    const height = Math.max(window.innerHeight, 1)
    this.isCoarsePointer = window.matchMedia("(pointer: coarse)").matches

    // Ignore mobile browser chrome show/hide height jitters during scroll to prevent WebGL stutter
    if (
      this.isCoarsePointer &&
      width === this.lastWidth &&
      Math.abs(height - this.lastHeight) < 160
    ) {
      return
    }

    this.applySize()

    const dpr = this.renderer.getPixelRatio()
    this.material.uniforms.uResolution.value.set(width * dpr, height * dpr)
    this.material.uniforms.uAspect.value = width / height

    this.syncScrollProgress()
    this.measureNameRect()
    if (this.reducedMotion) {
      this.renderFrame()
    }
  }

  private renderFrame() {
    const u = this.material.uniforms
    u.uTime.value = this.time
    u.uDark.value = this.darkValue
    u.uColourSlider.value = this.colourSliderValue
    u.uReveal.value = this.revealProgress
    u.uScrollOffset.value = this.scrollOffset
    u.uScrollVel.value = this.scrollVel
    u.uSmoothMouse.value.copy(this.smoothMouse)
    u.uMouseVel.value.copy(this.mouseVel)
    u.uCursorActive.value = this.cursorActive

    this.renderer.render(this.scene, this.camera)
    this.updateHeroNameBlend()
  }

  animate() {
    if (this.disposed) return

    if (this.reducedMotion) {
      this.renderFrame()
      return
    }

    this.lastFrameTime = performance.now()
    const loop = (now: number) => {
      if (this.disposed) return
      this.rafId = requestAnimationFrame(loop)

      if (document.hidden) {
        this.lastFrameTime = now
        return
      }

      const dt = Math.min((now - this.lastFrameTime) / 1000, 0.05)
      this.lastFrameTime = now

      // Smooth opening silk emergence right in the shader (2.0s)
      if (this.revealProgress < 1.0) {
        this.revealProgress = Math.min(1.0, this.revealProgress + dt / REVEAL_DURATION)
      }

      // Smooth dark/light transition
      const darkTarget = this.darkMode ? 1.0 : 0.0
      this.darkValue += (darkTarget - this.darkValue) * Math.min(1, dt * 5.0)

      // Viscous overdamped 2nd-order spring for ultra-smooth, delayed scroll shape & colour morphing
      const morphOmega = 0.85
      const morphForce = (this.colourSliderTarget - this.colourSliderValue) * morphOmega * morphOmega
      this.colourSliderVel += (morphForce - 2.2 * morphOmega * this.colourSliderVel) * dt
      this.colourSliderValue = THREE.MathUtils.clamp(
        this.colourSliderValue + this.colourSliderVel * dt,
        0,
        1,
      )

      const scrollTarget = window.scrollY / Math.max(window.innerHeight, 1)
      const offsetOmega = 1.0
      const offsetForce = (scrollTarget - this.scrollOffset) * offsetOmega * offsetOmega
      this.scrollOffsetVel += (offsetForce - 2.2 * offsetOmega * this.scrollOffsetVel) * dt
      this.scrollOffset += this.scrollOffsetVel * dt

      // Very gentle lagged scroll drift (slowly gathers and settles like deep water)
      this.scrollImpulse *= Math.exp(-dt * 1.2)
      this.scrollVel += (this.scrollImpulse - this.scrollVel) * Math.min(1, dt * 1.1)

      // Smooth pointer inertia
      if (this.hasPointer) {
        this.smoothMouse.lerp(this.mouse, Math.min(1, dt * 7.0))
      }
      this.mouseVel.multiplyScalar(Math.exp(-dt * 6.0))
      this.cursorActive += (this.cursorTargetActive - this.cursorActive) * Math.min(1, dt * 4.0)

      // Advance analytical ripples
      for (let i = 0; i < MAX_RIPPLES; i++) {
        const rip = this.ripples[i]
        if (rip.w > 0) {
          rip.z += dt
          if (rip.z > RIPPLE_LIFETIME) {
            rip.w = 0
          }
        }
      }

      this.time += dt * 0.36
      this.renderFrame()
    }

    this.rafId = requestAnimationFrame(loop)
  }

  setDarkMode() {
    this.darkMode = getDarkMode()
    if (this.reducedMotion) {
      this.darkValue = this.darkMode ? 1.0 : 0.0
      this.renderFrame()
    }
  }

  setColourTarget(val: number) {
    this.colourSliderTarget = Math.min(Math.max(val, 0), 1)
  }

  dispose() {
    if (this.disposed) return
    this.disposed = true

    if (this.rafId !== null) {
      cancelAnimationFrame(this.rafId)
      this.rafId = null
    }

    window.removeEventListener("resize", this.boundResize)
    window.removeEventListener(darkModeEvent.type, this.boundDarkMode)
    window.removeEventListener("scroll", this.boundScroll)
    document.removeEventListener("visibilitychange", this.boundVisibility)
    window.removeEventListener("pointermove", this.boundPointerMove)
    window.removeEventListener("pointerdown", this.boundPointerDown)
    document.removeEventListener("pointerleave", this.boundPointerLeave)

    if (this.heroNameEl) {
      delete this.heroNameEl.dataset.bgSync
      this.heroNameEl.style.removeProperty("--hero-wave-bg")
      this.heroNameEl = null
    }

    this.material.dispose()
    this.quadGeo.dispose()
    this.blueNoiseTex.dispose()
    this.renderer.dispose()
  }
}
