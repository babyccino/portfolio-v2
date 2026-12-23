import * as THREE from "three"
import { getDarkMode, darkModeEvent } from "./dark"

// @ts-ignore
import fullscreenVert from "../shaders/fullscreen.vert.glsl"
// @ts-ignore
import waveSimFrag from "../shaders/wave-sim.frag.glsl"
// @ts-ignore
import fieldFrag from "../shaders/field.frag.glsl"

const COLOUR_CHANGE_SPEED = 0.045
const SIM_STEP_INTERVAL = 1 / 60
const AMBIENT_PULSE_INTERVAL = 4.2

export default class BlockWave {
  canvas: HTMLCanvasElement
  renderer: THREE.WebGLRenderer
  camera: THREE.OrthographicCamera
  quadGeo: THREE.PlaneGeometry

  simScene: THREE.Scene
  simMaterial: THREE.ShaderMaterial
  simTargets: [THREE.WebGLRenderTarget, THREE.WebGLRenderTarget]
  simReadIndex = 0
  simWidth = 256
  simHeight = 144

  displayScene: THREE.Scene
  displayMaterial: THREE.ShaderMaterial
  blueNoiseTex: THREE.Texture

  darkValue = 1.0
  darkMode = true
  time = Math.random() * 60

  colourSliderTarget = 0.0
  colourSliderValue = 0.0

  // Interactive pointer & ripple state
  mouse = new THREE.Vector2(-10, -10)
  prevMouse = new THREE.Vector2(-10, -10)
  smoothMouse = new THREE.Vector2(0.55, 0.45)
  pendingMouseStrength = 0
  cursorActive = 0
  cursorTargetActive = 0
  hasPointer = false

  // Click / ambient pulse state
  pendingPulsePos = new THREE.Vector2(0.5, 0.5)
  pendingPulseStrength = 0
  pendingPulseRadius = 0.04
  chromaticBoost = 0
  ambientTimer = 1.2

  // Scroll physics state
  lastScrollY = 0
  scrollOffset = 0
  scrollVel = 0
  pendingScrollShift = 0

  // Loop & lifecycle
  rafId: number | null = null
  lastFrameTime = 0
  simAccumulator = 0
  disposed = false
  reducedMotion = false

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

    this.camera = new THREE.OrthographicCamera(-1, 1, 1, -1, 0, 1)
    this.quadGeo = new THREE.PlaneGeometry(2, 2)

    this.renderer = new THREE.WebGLRenderer({
      canvas,
      antialias: false,
      alpha: false,
      powerPreference: "high-performance",
    })
    this.renderer.setPixelRatio(Math.min(window.devicePixelRatio || 1, 1.5))
    this.renderer.setSize(window.innerWidth, window.innerHeight, false)

    this.computeSimDimensions()
    this.simTargets = [this.createSimTarget(), this.createSimTarget()]

    this.simMaterial = new THREE.ShaderMaterial({
      vertexShader: fullscreenVert,
      fragmentShader: waveSimFrag,
      depthTest: false,
      depthWrite: false,
      uniforms: {
        uState: { value: this.simTargets[0].texture },
        uTexel: { value: new THREE.Vector2(1 / this.simWidth, 1 / this.simHeight) },
        uAspect: { value: window.innerWidth / Math.max(window.innerHeight, 1) },
        uInit: { value: 1.0 },
        uMouse: { value: new THREE.Vector2(-10, -10) },
        uPrevMouse: { value: new THREE.Vector2(-10, -10) },
        uMouseStrength: { value: 0.0 },
        uPulsePos: { value: new THREE.Vector2(0.5, 0.5) },
        uPulseStrength: { value: 0.0 },
        uPulseRadius: { value: 0.04 },
        uScrollShift: { value: 0.0 },
      },
    })
    this.simScene = new THREE.Scene()
    this.simScene.add(new THREE.Mesh(this.quadGeo, this.simMaterial))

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
    this.displayMaterial = new THREE.ShaderMaterial({
      vertexShader: fullscreenVert,
      fragmentShader: fieldFrag,
      depthTest: false,
      depthWrite: false,
      uniforms: {
        uWaveTex: { value: this.simTargets[0].texture },
        uBlueNoise: { value: this.blueNoiseTex },
        uResolution: {
          value: new THREE.Vector2(window.innerWidth * dpr, window.innerHeight * dpr),
        },
        uSimSize: { value: new THREE.Vector2(this.simWidth, this.simHeight) },
        uAspect: { value: window.innerWidth / Math.max(window.innerHeight, 1) },
        uTime: { value: this.time },
        uDark: { value: this.darkValue },
        uColourSlider: { value: this.colourSliderValue },
        uScrollOffset: { value: 0.0 },
        uScrollVel: { value: 0.0 },
        uSmoothMouse: { value: this.smoothMouse.clone() },
        uCursorActive: { value: 0.0 },
        uChromaticBoost: { value: 0.0 },
      },
    })
    this.displayScene = new THREE.Scene()
    this.displayScene.add(new THREE.Mesh(this.quadGeo, this.displayMaterial))

    this.clearSimTargets()

    this.lastScrollY = window.scrollY
    this.syncScrollProgress()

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

  private computeSimDimensions() {
    const aspect = window.innerWidth / Math.max(window.innerHeight, 1)
    if (aspect >= 1) {
      this.simWidth = 256
      this.simHeight = Math.max(112, Math.min(256, Math.round(256 / aspect)))
    } else {
      this.simHeight = 256
      this.simWidth = Math.max(112, Math.min(256, Math.round(256 * aspect)))
    }
  }

  private createSimTarget() {
    return new THREE.WebGLRenderTarget(this.simWidth, this.simHeight, {
      minFilter: THREE.NearestFilter,
      magFilter: THREE.NearestFilter,
      format: THREE.RGBAFormat,
      type: THREE.UnsignedByteType,
      depthBuffer: false,
      stencilBuffer: false,
    })
  }

  private clearSimTargets() {
    this.simMaterial.uniforms.uInit.value = 1.0
    for (const target of this.simTargets) {
      this.renderer.setRenderTarget(target)
      this.renderer.render(this.simScene, this.camera)
    }
    this.renderer.setRenderTarget(null)
    this.simMaterial.uniforms.uInit.value = 0.0
  }

  private syncScrollProgress() {
    const maxScroll = Math.max(
      document.documentElement.scrollHeight - window.innerHeight,
      1,
    )
    this.setColourTarget(window.scrollY / maxScroll)
  }

  private onScroll() {
    const y = window.scrollY
    const dy = y - this.lastScrollY
    this.lastScrollY = y

    const normDy = dy / Math.max(window.innerHeight, 1)
    this.scrollVel = THREE.MathUtils.clamp(this.scrollVel + normDy * 5.0, -2.5, 2.5)
    this.pendingScrollShift = THREE.MathUtils.clamp(
      this.pendingScrollShift - normDy * 0.45,
      -0.12,
      0.12,
    )
    this.syncScrollProgress()
  }

  private onPointerMove(e: PointerEvent) {
    const nx = e.clientX / Math.max(window.innerWidth, 1)
    const ny = 1.0 - e.clientY / Math.max(window.innerHeight, 1)

    if (!this.hasPointer) {
      this.mouse.set(nx, ny)
      this.prevMouse.set(nx, ny)
      this.smoothMouse.set(nx, ny)
      this.hasPointer = true
    } else {
      const dx = (nx - this.mouse.x) * (window.innerWidth / Math.max(window.innerHeight, 1))
      const dy = ny - this.mouse.y
      const speed = Math.hypot(dx, dy)
      this.pendingMouseStrength = Math.min(0.42, this.pendingMouseStrength + speed * 4.4)
      this.mouse.set(nx, ny)
    }
    this.cursorTargetActive = 1.0
  }

  private onPointerDown(e: PointerEvent) {
    const nx = e.clientX / Math.max(window.innerWidth, 1)
    const ny = 1.0 - e.clientY / Math.max(window.innerHeight, 1)
    this.pendingPulsePos.set(nx, ny)
    this.pendingPulseStrength = 0.88
    this.pendingPulseRadius = 0.045
    this.chromaticBoost = 1.0
    this.mouse.set(nx, ny)
    this.prevMouse.set(nx, ny)
    this.hasPointer = true
    this.cursorTargetActive = 1.0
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
    const aspect = width / height

    this.renderer.setPixelRatio(Math.min(window.devicePixelRatio || 1, 1.5))
    this.renderer.setSize(width, height, false)

    const dpr = this.renderer.getPixelRatio()
    this.displayMaterial.uniforms.uResolution.value.set(width * dpr, height * dpr)
    this.displayMaterial.uniforms.uAspect.value = aspect
    this.simMaterial.uniforms.uAspect.value = aspect

    const prevW = this.simWidth
    const prevH = this.simHeight
    this.computeSimDimensions()
    if (this.simWidth !== prevW || this.simHeight !== prevH) {
      this.simTargets[0].dispose()
      this.simTargets[1].dispose()
      this.simTargets = [this.createSimTarget(), this.createSimTarget()]
      this.simReadIndex = 0
      this.simMaterial.uniforms.uTexel.value.set(1 / this.simWidth, 1 / this.simHeight)
      this.displayMaterial.uniforms.uSimSize.value.set(this.simWidth, this.simHeight)
      this.clearSimTargets()
    }

    this.syncScrollProgress()
    if (this.reducedMotion) {
      this.renderFrame()
    }
  }

  private stepSimulation() {
    const readTarget = this.simTargets[this.simReadIndex]
    const writeIndex = 1 - this.simReadIndex
    const writeTarget = this.simTargets[writeIndex]

    const u = this.simMaterial.uniforms
    u.uState.value = readTarget.texture
    u.uMouse.value.copy(this.mouse)
    u.uPrevMouse.value.copy(this.prevMouse)
    u.uMouseStrength.value = this.pendingMouseStrength
    u.uPulsePos.value.copy(this.pendingPulsePos)
    u.uPulseStrength.value = this.pendingPulseStrength
    u.uPulseRadius.value = this.pendingPulseRadius
    u.uScrollShift.value = this.pendingScrollShift

    this.renderer.setRenderTarget(writeTarget)
    this.renderer.render(this.simScene, this.camera)
    this.renderer.setRenderTarget(null)

    this.simReadIndex = writeIndex
    this.prevMouse.copy(this.mouse)
    this.pendingMouseStrength = 0
    this.pendingPulseStrength = 0
    this.pendingScrollShift = 0
  }

  private renderFrame() {
    const u = this.displayMaterial.uniforms
    u.uWaveTex.value = this.simTargets[this.simReadIndex].texture
    u.uTime.value = this.time
    u.uDark.value = this.darkValue
    u.uColourSlider.value = this.colourSliderValue
    u.uScrollOffset.value = this.scrollOffset
    u.uScrollVel.value = this.scrollVel
    u.uSmoothMouse.value.copy(this.smoothMouse)
    u.uCursorActive.value = this.cursorActive
    u.uChromaticBoost.value = this.chromaticBoost

    this.renderer.setRenderTarget(null)
    this.renderer.render(this.displayScene, this.camera)
  }

  renderStatic() {
    this.renderFrame()
  }

  animate() {
    if (this.disposed) return

    if (this.reducedMotion) {
      this.renderStatic()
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

      // Smooth dark/light transition
      const darkTarget = this.darkMode ? 1.0 : 0.0
      this.darkValue += (darkTarget - this.darkValue) * Math.min(1, dt * 4.5)

      // Smooth scroll colour progression
      const diff = this.colourSliderTarget - this.colourSliderValue
      this.colourSliderValue += diff * Math.min(1, dt * (COLOUR_CHANGE_SPEED * 60))

      // Smooth scroll parallax & momentum decay
      const scrollNorm = window.scrollY / Math.max(window.innerHeight, 1)
      this.scrollOffset += (scrollNorm - this.scrollOffset) * Math.min(1, dt * 6.0)
      this.scrollVel *= Math.exp(-dt * 5.5)

      // Smooth pointer lighting & chromatic decay
      if (this.hasPointer) {
        this.smoothMouse.lerp(this.mouse, Math.min(1, dt * 7.5))
      }
      this.cursorActive += (this.cursorTargetActive - this.cursorActive) * Math.min(1, dt * 4.0)
      this.chromaticBoost *= Math.exp(-dt * 3.2)

      // Subtle ambient seismic drop on open canvas space so the field stays alive even idle
      this.ambientTimer -= dt
      if (this.ambientTimer <= 0) {
        this.ambientTimer = AMBIENT_PULSE_INTERVAL + Math.random() * 2.4
        if (this.pendingPulseStrength === 0) {
          this.pendingPulsePos.set(0.55 + Math.random() * 0.36, 0.18 + Math.random() * 0.64)
          this.pendingPulseStrength = 0.32
          this.pendingPulseRadius = 0.036
        }
      }

      this.time += dt * 0.65

      // Fixed-timestep wave simulation for frame-rate independent ripple physics
      this.simAccumulator = Math.min(this.simAccumulator + dt, SIM_STEP_INTERVAL * 3)
      while (this.simAccumulator >= SIM_STEP_INTERVAL) {
        this.stepSimulation()
        this.simAccumulator -= SIM_STEP_INTERVAL
      }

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

    this.simTargets[0].dispose()
    this.simTargets[1].dispose()
    this.simMaterial.dispose()
    this.displayMaterial.dispose()
    this.quadGeo.dispose()
    this.blueNoiseTex.dispose()
    this.renderer.dispose()
  }
}
