import AppKit
import CoreGraphics

private final class DotView: NSView {
  var center = CGPoint(x: 9, y: 9)
  override var isOpaque: Bool { false }
  override func draw(_ rect: NSRect) {
    guard let c = NSGraphicsContext.current?.cgContext else { return }
    c.clear(bounds)
    c.translateBy(x: center.x, y: center.y)
    c.setFillColor(CGColor(gray: 0.16, alpha: 0.30))
    c.fillEllipse(in: CGRect(x: -6.2, y: -6.5, width: 12.4, height: 12.4))
    c.setFillColor(CGColor(gray: 1, alpha: 1))
    c.fillEllipse(in: CGRect(x: -5.7, y: -5.7, width: 11.4, height: 11.4))
    c.setFillColor(CGColor(red: 0.97, green: 0.27, blue: 0.235, alpha: 1))
    c.fillEllipse(in: CGRect(x: -4.2, y: -4.2, width: 8.4, height: 8.4))
  }
}

// Adapted from the MIT-licensed SpaceX-Vision/CatCursor (see ThirdPartyNotices).
// AppKit menu-bar agents need this per-connection WindowServer property to
// balance Quartz cursor visibility while other applications have focus.
// Do not modify any system preferences, move the pointer or synthesize clicks.
private struct BackgroundCursor {
  typealias Connection = @convention(c) () -> Int32
  typealias Property = @convention(c) (Int32, Int32, CFString, CFTypeRef) -> Int32
  typealias Visible = @convention(c) () -> Bool
  let visible: Visible
  init?() {
    guard let symbols = dlopen(nil, RTLD_LAZY) else { return nil }
    defer { dlclose(symbols) }
    guard let connection = dlsym(symbols, "CGSMainConnectionID"),
      let set = dlsym(symbols, "CGSSetConnectionProperty"),
      let query = dlsym(symbols, "CGCursorIsVisible")
    else { return nil }
    let owner = unsafeBitCast(connection, to: Connection.self)()
    let configure = unsafeBitCast(set, to: Property.self)
    guard configure(owner, owner, "SetsCursorInBackground" as CFString, kCFBooleanTrue) == 0
    else { return nil }
    visible = unsafeBitCast(query, to: Visible.self)
  }
}

final class Pointer: NSObject {
  private let dot = DotView()
  private let overlay = Overlay(
    contentRect: CGRect(x: 0, y: 0, width: 18, height: 18),
    styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
  private lazy var cursor = BackgroundCursor()
  private var hidden = false
  private var suspended = false
  private var retryAfter: TimeInterval = 0
  private var retryDelay: TimeInterval = 0.5
  private var lastPoint: CGPoint?
  var replacing: Bool { hidden && overlay.isVisible && cursor?.visible() == false }
  var debugStatus: String {
    "dot visible=\(overlay.isVisible), click-through=\(overlay.ignoresMouseEvents), system visible=\(String(describing:cursor?.visible())), balanced=\(!hidden)"
  }

  override init() {
    super.init()
    overlay.backgroundColor = .clear
    overlay.isOpaque = false
    overlay.ignoresMouseEvents = true
    overlay.hasShadow = false
    overlay.hidesOnDeactivate = false
    overlay.animationBehavior = .none
    overlay.collectionBehavior = [
      .canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .stationary,
    ]
    overlay.level = .init(rawValue: Int(CGWindowLevelForKey(.cursorWindow)) + 1)
    overlay.isMovable = false
    overlay.contentView = dot
    NotificationCenter.default.addObserver(
      self, selector: #selector(occlusionChanged),
      name: NSWindow.didChangeOcclusionStateNotification, object: overlay)
    let workspace = NSWorkspace.shared.notificationCenter
    for name in [
      NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.screensDidSleepNotification,
    ] {
      workspace.addObserver(self, selector: #selector(suspend), name: name, object: nil)
    }
    for name in [
      NSWorkspace.sessionDidBecomeActiveNotification, NSWorkspace.screensDidWakeNotification,
    ] {
      workspace.addObserver(self, selector: #selector(resume), name: name, object: nil)
    }
  }
  @objc private func suspend() {
    suspended = true
    stop()
  }
  @objc private func resume() { suspended = false }
  @objc private func occlusionChanged() {
    if !overlay.occlusionState.contains(.visible) { restore() }
  }
  private func restore() {
    guard hidden else { return }
    hidden = false
    CGDisplayShowCursor(CGMainDisplayID())
  }
  func stop() {
    restore()
    if overlay.isVisible { overlay.orderOut(nil) }
    lastPoint = nil
  }
  func update(at point: CGPoint) {
    guard !suspended, (retryAfter == 0 || ProcessInfo.processInfo.systemUptime >= retryAfter),
      let cursor else { return }
    // This window follows the unfiltered system hotspot, even when the
    // guinea pig is asleep, turning around or accelerating to catch up.
    if point != lastPoint {
      let origin = CGPoint(x: (point.x - 9).rounded(), y: (point.y - 9).rounded())
      overlay.setFrameOrigin(origin)
      let actual = overlay.frame.origin
      let center = CGPoint(x: point.x - actual.x, y: point.y - actual.y)
      if center != dot.center || lastPoint == nil {
        dot.center = center
        dot.needsDisplay = true
      }
      lastPoint = point
    }
    if !overlay.isVisible { overlay.orderFrontRegardless() }
    overlay.displayIfNeeded()
    guard overlay.isVisible && overlay.occlusionState.contains(.visible) else {
      restore()
      return
    }
    if hidden && cursor.visible() { restore() }
    if !hidden {
      hidden = CGDisplayHideCursor(CGMainDisplayID()) == .success
      if !hidden || cursor.visible() {
        // A Space change can briefly reject background hiding. Keep the
        // arrow usable until a retry succeeds, and back off on repeat failures.
        retryAfter = ProcessInfo.processInfo.systemUptime + retryDelay
        retryDelay = min(retryDelay * 2, 8)
        stop()
        return
      }
      retryAfter = 0
      retryDelay = 0.5
    }
  }
}
