import AppKit
import QuartzCore
import SwiftUI

let smoke = CommandLine.arguments.contains("--smoke")
let prefs: UserDefaults = smoke ? UserDefaults(suiteName: "space.tuantuan.localtest")! : .standard

final class Overlay: NSPanel {
  override var canBecomeKey: Bool { false }
  override var canBecomeMain: Bool { false }
  override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
    frameRect
  }
}

final class PigView: NSView {
  private let shading = CGColorSpaceCreateDeviceGray()
  private lazy var grounded = gradient(0.22)
  private func gradient(_ opacity: CGFloat) -> CGGradient {
    let stops = [CGColor(gray: 0.14, alpha: opacity), CGColor(gray: 0.25, alpha: 0)] as CFArray
    return CGGradient(colorsSpace: shading, colors: stops, locations: nil)!
  }
  var image: CGImage?
  var pose = Pose()
  var offset = CGPoint.zero
  var imageOffset = CGPoint.zero
  override var isOpaque: Bool { false }
  override func draw(_ rect: NSRect) {
    guard let c = NSGraphicsContext.current?.cgContext, let image else { return }
    c.clear(bounds)
    c.saveGState()
    defer { c.restoreGState() }
    c.translateBy(x: offset.x, y: offset.y)
    let w = bounds.width
    let cx = bounds.midX
    let ground = w * 0.31
    let up = CGFloat(pose.hop + 0.91 * pose.airLift)
    c.saveGState()
    c.translateBy(x: cx, y: ground - 0.022 * w)
    c.scaleBy(x: w * (0.33 - 0.068 * up), y: w * 0.072)
    let gradient = up < 0.001 ? grounded : self.gradient(0.22 - 0.12 * up)
    c.drawRadialGradient(
      gradient, startCenter: .zero, startRadius: 0.07, endCenter: .zero, endRadius: 1,
      options: .drawsBeforeStartLocation)
    c.restoreGState()
    c.interpolationQuality = .high
    c.draw(image, in: bounds.offsetBy(dx: -imageOffset.x, dy: -imageOffset.y))
    if pose.nap > 0.89 || pose.happy > 0.56 {
      let sleepy = pose.nap > 0.89
      let u = CGFloat((pose.time * 0.51).truncatingRemainder(dividingBy: 1))
      let mark: NSString = sleepy ? "z" : "♥"
      let color =
        sleepy
        ? NSColor(red: 0.44, green: 0.53, blue: 0.68, alpha: 0.96)
        : NSColor(red: 0.98, green: 0.36, blue: 0.32, alpha: 0.98)
      for i in 0..<(sleepy ? 2 : 1) {
        let v = sleepy ? (u + CGFloat(i) * 0.5).truncatingRemainder(dividingBy: 1) : 0.3
        let px = cx + (sin(pose.yaw) < 0 ? -1 : 1) * w * (0.279 + 0.06 * v)
        let py = ground + (sleepy ? 0.31 + 0.211 * v : 0.42 + up * 0.19) * w
        let font = NSFont.systemFont(ofSize: max(8, w * (0.091 + 0.038 * v)), weight: .heavy)
        let opacity = sleepy ? sin(.pi * v) : 1
        let at = NSPoint(x: px - w * 0.043, y: py)
        mark.draw(
          at: at,
          withAttributes: [
            .font: font, .foregroundColor: color.withAlphaComponent(opacity),
            .strokeColor: NSColor.white.withAlphaComponent(opacity), .strokeWidth: -6,
          ])
      }
    }
  }
}

final class Controller: NSObject, NSApplicationDelegate, NSPopoverDelegate {
  private let panel = Overlay(
    contentRect: .init(x: 0, y: 0, width: 120, height: 120),
    styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
  private let canvas = PigView()
  private let pointer = Pointer()
  private let testDot = CommandLine.arguments.contains("--dot-check")
  private var item: NSStatusItem!
  private var pop = NSPopover()
  private var link: CADisplayLink?
  private var refreshLimit = 0
  private var cachedScreen: NSScreen?
  private var cachedRate = 60
  private var nextScrollAt = -1.0
  private var observer: Any?
  private var renderer = Renderer(176)
  private var motion = Companion()
  private let locator = ComposerLocator()
  private var composer: Composer?
  private var calibrationTicket = 0
  var calibrated: Bool { locator.calibrated }
  var hasAccessibility: Bool { AXIsProcessTrusted() }
  func requestLocation() {
    guard !smoke else { return }
    let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
    _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    pop.performClose(nil)
  }
  func beginCalibration() {
    if options.paused { options.paused = false }
    options.perch = true
    pop.performClose(nil)
    locator.calibrate()
    calibrationTicket += 1
    let stamp = calibrationTicket
    item.button?.toolTip = "18 秒内在 Codex 输入框上沿中点点一下"
    item.button?.image = NSImage(systemSymbolName: "scope", accessibilityDescription: "标记输入框上沿")
    DispatchQueue.main.asyncAfter(deadline: .now() + 18.1) { [weak self] in
      guard let self, self.calibrationTicket == stamp else { return }
      self.item.button?.toolTip = "团团光标"
      self.configure()
    }
  }
  func forgetCalibration() {
    calibrationTicket += 1
    locator.clear()
    composer = nil
    item.button?.toolTip = "团团光标"
    pop.performClose(nil)
  }
  private var down: CGPoint?
  private var dragging = false
  private var last = 0.0
  private let start = CACurrentMediaTime()
  private var screens = [NSScreen]()
  private var painted = 0
  private var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
  private var nextPowerCheck = 0.0
  private var options = Options()
  private var clock: Double { CACurrentMediaTime() - start }
  func applicationDidFinishLaunching(_ notification: Notification) {
    guard
      smoke
        || NSRunningApplication.runningApplications(
          withBundleIdentifier: Bundle.main.bundleIdentifier ?? ""
        ).count <= 1
    else {
      NSApp.terminate(nil)
      return
    }
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.ignoresMouseEvents = true
    panel.hasShadow = false
    panel.hidesOnDeactivate = false
    panel.animationBehavior = .none
    panel.collectionBehavior = [
      .canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .stationary,
    ]
    panel.level = .popUpMenu
    panel.isMovable = false
    panel.contentView = canvas
    NotificationCenter.default.addObserver(
      self, selector: #selector(checkVisibility),
      name: NSWindow.didChangeOcclusionStateNotification, object: panel)
    item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    item.button?.action = #selector(toggle)
    item.button?.target = self
    item.button?.toolTip = "团团光标"
    pop.behavior = .transient
    pop.animates = false
    pop.delegate = self
    pop.contentViewController = NSHostingController(
      rootView: Tray(options: options, controller: self))
    screens = NSScreen.screens
    options.changed = { [weak self] in self?.configure() }
    configure()
    observer = NSEvent.addGlobalMonitorForEvents(matching: [
      .leftMouseDown, .leftMouseUp, .scrollWheel,
    ]) { [weak self] e in
      self?.event(e)
    }
    if smoke {
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
        if self.testDot {
          print("during", self.pointer.debugStatus, "active", self.pointer.replacing)
        }
        self.motion.start(.hop, at: self.clock)
        self.toggle()
        if self.testDot { print("menu", self.pointer.debugStatus) }
      }
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.78) { self.pop.performClose(nil) }
      DispatchQueue.main.asyncAfter(deadline: .now() + 1.52) {
        print(
          "smoke: \(self.painted) frames, \(self.refreshLimit) Hz screen, \(self.renderer.n) px, overlay \(self.panel.isVisible), click-through \(self.panel.ignoresMouseEvents), menu \(self.item.button != nil)"
        )
        precondition(
          self.painted > 1 && self.panel.isVisible && self.panel.ignoresMouseEvents
            && self.item.button != nil)
        if self.testDot {
          print("resumed", self.pointer.debugStatus, "active", self.pointer.replacing)
          self.options.paused = true
          print("paused", self.pointer.debugStatus)
        }
        NSApp.terminate(nil)
      }
    }
  }
  func applicationDidChangeScreenParameters(_ notification: Notification) {
    screens = NSScreen.screens
  }
  private func configure() {
    if !options.dot { pointer.stop() }
    let small = Renderer(120)
    small.outline = 0.089
    let icon = small.draw(Rig(Pose(yaw: 0), options.coat)).cropping(
      to: CGRect(x: 25, y: 23, width: 70, height: 70))!
    item.button?.image = NSImage(cgImage: icon, size: .init(width: 21, height: 21))
    item.button?.appearsDisabled = options.paused
    if options.paused || pop.isShown {
      pointer.stop()
      panel.orderOut(nil)
      link?.invalidate()
      link = nil
      return
    }
    if link == nil {
      motion = Companion()
      composer = nil
      locator.reset()
      down = nil
      dragging = false
      let ticker = panel.displayLink(target: self, selector: #selector(refresh(_:)))
      refreshLimit = 0
      link = ticker
      ticker.add(to: .main, forMode: .common)
    }
    last = -1
    tick()
    panel.orderFrontRegardless()
  }
  @objc func toggle() {
    if pop.isShown {
      pop.performClose(nil)
      return
    }
    guard let b = item.button else { return }
    pointer.stop()
    panel.orderOut(nil)
    link?.invalidate()
    link = nil
    pop.show(relativeTo: b.bounds, of: b, preferredEdge: .minY)
    pop.contentViewController?.view.window?.makeKey()
  }
  func popoverDidClose(_ notification: Notification) { configure() }
  func perform(_ trick: Trick) {
    if options.paused { options.paused = false }
    pop.performClose(nil)
    if link == nil { configure() }
    motion.start(trick, at: clock)
    last = -1
    tick()
  }
  private func event(_ e: NSEvent) {
    guard !options.paused, !pop.isShown else { return }
    guard options.react || options.perch else { return }
    switch e.type {
    case .leftMouseDown:
      down = NSEvent.mouseLocation
      dragging = false
      let current = NSEvent.mouseLocation
      if options.perch && locator.calibrating {
        // The same click may activate a background editor. Wait for the
        // workspace and the geometry worker before committing a calibration.
        let ticket = calibrationTicket
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) { [weak self] in
          guard let self, self.options.perch, self.calibrationTicket == ticket,
            !self.options.paused, self.locator.calibrateClick(current)
          else { return }
          self.calibrationTicket += 1
          self.item.button?.toolTip = "团团光标"
          self.configure()
        }
        return
      }
      if options.react || composer?.accepts(current) == true {
        motion.click(current, at: clock, interval: NSEvent.doubleClickInterval, composer: composer)
      }
    case .leftMouseUp:
      down = nil
      dragging = false
    case .scrollWheel:
      // Fold a stream of high-rate touch deltas into a single gesture.
      // The display link owns all cursor work. Never paint on the scroll callback.
      guard options.react, e.momentumPhase.isEmpty, abs(e.scrollingDeltaY) > 0.3 else { return }
      let t = clock
      defer { nextScrollAt = t + 0.25 }
      if t >= nextScrollAt && !dragging { motion.scroll(at: t, delta: e.scrollingDeltaY) }
    default: break
    }
  }
  @objc private func checkVisibility() {
    if !panel.occlusionState.contains(.visible) { pointer.stop() }
  }
  private func syncPointer(at p: CGPoint) {
    if options.dot && (!smoke || testDot) && panel.isVisible
      && panel.occlusionState.contains(.visible)
    {
      pointer.update(at: p)
    } else {
      pointer.stop()
    }
  }
  @objc private func refresh(_ ticker: CADisplayLink) {
    // Integrate to presentation time. Jitter in callback delivery should
    // not change the speed of a turn, breath or step.
    tick(at: ticker.targetTimestamp - start)
  }
  private func tick(at timestamp: Double? = nil) {
    let p = NSEvent.mouseLocation
    if options.dot { syncPointer(at: p) }
    guard let screen = screens.first(where: { $0.frame.contains(p) }) ?? screens.first else {
      return
    }
    if screen !== cachedScreen || clock >= nextPowerCheck {
      cachedScreen = screen
      cachedRate = screen.maximumFramesPerSecond
      lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
      nextPowerCheck = clock + 1
    }
    let peak = cachedRate > 0 ? cachedRate : 60
    let hz = lowPower ? min(60, peak) : peak
    if refreshLimit != hz {
      refreshLimit = hz
      link?.preferredFrameRateRange = CAFrameRateRange(
        minimum: Float(min(60, hz)), maximum: Float(hz), preferred: Float(hz))
    }
    let t = timestamp ?? clock
    if let timestamp, timestamp <= last { return }
    if let down, hypot(p.x - down.x, p.y - down.y) > 4 { dragging = true }
    if (down != nil || dragging) && NSEvent.pressedMouseButtons & 1 == 0 {
      down = nil
      dragging = false
    }
    let s = options.size
    composer = locator.sample(
      p, enabled: options.perch && !smoke,
      desktopTop: Double(screens.first?.frame.maxY ?? screen.frame.maxY))
    let pose = motion.update(
      p, bounds: screen.frame, size: s, time: t, nap: options.nap, shake: options.react,
      dragging: dragging, composer: composer)
    // Keep sampling at display rate even while the asleep pose renders less often.
    if motion.quiet && t - last < 1.0 / 24 - 0.0005 { return }
    last = t
    let w = round(s * 1.34)
    let origin = CGPoint(x: motion.x - w * 0.5, y: motion.y - w * 0.31)
    let frame = NSRect(x: origin.x.rounded(), y: origin.y.rounded(), width: w, height: w)
    let px = Int(w * max(2, screen.backingScaleFactor))
    if renderer.n != px { renderer = Renderer(px) }
    renderer.lit = options.light
    renderer.outline = options.line ? 0.063 : 0
    canvas.pose = pose
    let subpixel = CGPoint(x: origin.x - frame.minX, y: origin.y - frame.minY)
    canvas.imageOffset = subpixel
    canvas.image = renderer.draw(
      Rig(pose, options.coat),
      offset: CGPoint(
        x: subpixel.x * Double(px) / w, y: subpixel.y * Double(px) / w))
    // Complete the expensive render before positioning the window. AppKit
    // rounds its origin, so draw the missing fraction inside the backing store.
    if frame.size != panel.frame.size {
      panel.setFrame(frame, display: false)
    } else if frame.origin != panel.frame.origin {
      panel.setFrameOrigin(frame.origin)
    }
    let actual = panel.frame.origin
    canvas.offset = CGPoint(x: origin.x - actual.x, y: origin.y - actual.y)
    canvas.needsDisplay = true
    panel.displayIfNeeded()
    painted += 1
  }
  func applicationWillTerminate(_ notification: Notification) {
    pointer.stop()
    link?.invalidate()
    if let observer { NSEvent.removeMonitor(observer) }
    if let item { NSStatusBar.system.removeStatusItem(item) }
  }
}

@main struct Tuantuan {
  static func main() {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    let delegate = Controller()
    app.delegate = delegate
    withExtendedLifetime(delegate) { app.run() }
  }
}
