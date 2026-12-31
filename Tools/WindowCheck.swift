import AppKit

@main struct WindowCheck {
  static func main() {
    setbuf(stdout, nil)
    _ = NSApplication.shared
    NSApp.setActivationPolicy(.prohibited)
    guard let main = NSScreen.screens.first else { fatalError("An active display is required") }
    let top = main.frame.maxY
    let window = NSWindow(
      contentRect: CGRect(x: 63, y: 144, width: 735, height: 482), styleMask: [.borderless],
      backing: .buffered, defer: false)
    window.animationBehavior = .none
    window.isOpaque = false
    window.backgroundColor = .clear
    window.ignoresMouseEvents = true
    window.hasShadow = false
    window.orderBack(nil)
    defer { window.orderOut(nil) }
    precondition(
      ComposerLocator.supports("com.openai.codex")
        && !ComposerLocator.supports("com.apple.TextEdit") && !ComposerLocator.supports(nil))
    var id: UInt32?
    var previous: CGRect?
    for i in 0..<2 {
      if i == 1 {
        window.setFrame(CGRect(x: 123, y: 118, width: 1110, height: 510), display: true)
      }
      RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.28))
      guard let (number, box) = LayoutReader.window(pid: getpid(), top: top) else {
        fatalError("Missing test window")
      }
      print("received", number, box, "expected", window.windowNumber, window.frame, "top", top)
      if let id { precondition(id == number) }
      id = number
      precondition(box == window.frame)
      if let previous {
        precondition(box.minX - previous.minX == 60 && box.minY - previous.minY == -26)
        precondition(box.width - previous.width == 375 && box.height - previous.height == 28)
      }
      previous = box
      let fallback = Composer.estimated(id: number, window: box, calibration: nil)!
      precondition(fallback.frame.maxY == box.minY + 137 && box.contains(fallback.frame))
      let manual = Composer.estimated(id: number, window: box, calibration: 126, center: 0.5)!
      precondition(manual.frame.maxY == box.minY + 126 && manual.frame.midX == box.midX)
      print("Own window", i, box, "calibrated", manual.frame)
    }
    // Resolve this fixture using the same asynchronous reader as the live
    // desktop, without changing the active application or the user's settings.
    let name = "local.tuantuan.verify." + UUID().uuidString
    let store = UserDefaults(suiteName: name)!
    defer { store.removePersistentDomain(forName: name) }
    var front = getpid()
    let read = ComposerLocator(storage: store, foreground: { front })
    let marker = CGPoint(x: window.frame.midX, y: window.frame.minY + 116)
    func advance(_ seconds: Double) {
      let end = Date().addingTimeInterval(seconds)
      while Date() < end {
        _ = read.sample(marker, enabled: true, desktopTop: top)
        RunLoop.current.run(until: Date().addingTimeInterval(0.012))
      }
    }
    read.calibrate()
    advance(0.16)
    precondition(!read.calibrateClick(.zero))
    precondition(read.calibrateClick(marker))
    advance(0.20)
    precondition(read.calibrated && ComposerLocator(storage: store).calibrated)
    guard let measured = read.sample(marker, enabled: true, desktopTop: top) else {
      fatalError("Missing async frame")
    }
    precondition(measured.frame.maxY == marker.y && measured.frame.midX == marker.x)
    window.setFrameOrigin(CGPoint(x: window.frame.minX + 55, y: window.frame.minY + 57))
    advance(0.32)
    let moved = read.sample(marker, enabled: true, desktopTop: top)!
    precondition(moved.frame == measured.frame.offsetBy(dx: 55, dy: 57))
    precondition(read.sample(marker, enabled: false, desktopTop: top) == nil)
    read.clear()
    precondition(!ComposerLocator(storage: store).calibrated)
    front = 0
    advance(0.12)
    precondition(read.sample(marker, enabled: true, desktopTop: top) == nil)
    print("OK native window, relocation, sidebar, calibration and app filter")
  }
}
