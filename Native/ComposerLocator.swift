import AppKit
import ApplicationServices

// Read-only geometry. Never inspect a title, value, selection, key event,
// or pixel. No focus changes or AX setters. Resolve on a serial worker so
// an unresponsive editor cannot stall CADisplayLink.
enum LayoutReader {
  static func window(pid: pid_t, top: Double) -> (UInt32, CGRect)? {
    guard
      let list = CGWindowListCopyWindowInfo(
        [.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]
    else { return nil }
    for row in list {
      guard (row[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value == pid,
        (row[kCGWindowLayer as String] as? NSNumber)?.intValue == 0,
        let id = (row[kCGWindowNumber as String] as? NSNumber)?.uint32Value,
        let data = row[kCGWindowBounds as String] as? NSDictionary,
        let box = CGRect(dictionaryRepresentation: data), box.width >= 325, box.height >= 275
      else { continue }
      return (id, Composer.flipped(box, desktopTop: top))
    }
    return nil
  }
  static func get(_ node: AXUIElement, _ key: String) -> CFTypeRef? {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(node, key as CFString, &value) == .success else {
      return nil
    }
    return value
  }
  static func child(_ node: AXUIElement, _ key: String) -> AXUIElement? {
    guard let object = get(node, key), CFGetTypeID(object) == AXUIElementGetTypeID() else {
      return nil
    }
    return (object as! AXUIElement)
  }
  static func bounds(_ node: AXUIElement, _ top: Double) -> CGRect? {
    var p = CGPoint.zero
    var sz = CGSize.zero
    guard let a = get(node, kAXPositionAttribute), let b = get(node, kAXSizeAttribute),
      CFGetTypeID(a) == AXValueGetTypeID(), CFGetTypeID(b) == AXValueGetTypeID(),
      AXValueGetValue(a as! AXValue, .cgPoint, &p), AXValueGetValue(b as! AXValue, .cgSize, &sz),
      p.x.isFinite, p.y.isFinite, sz.width.isFinite, sz.height.isFinite
    else { return nil }
    return Composer.flipped(CGRect(origin: p, size: sz), desktopTop: top)
  }
  static func inspect(_ node: AXUIElement, id: UInt32, win: CGRect, top: Double, focused: Bool)
    -> Composer?
  {
    var next: AXUIElement? = node
    var field: CGRect?
    var parents = [CGRect]()
    for _ in 0..<10 {
      guard let e = next, let role = get(e, kAXRoleAttribute) as? String,
        role != kAXWindowRole && role != kAXApplicationRole
      else { break }
      if let rect = bounds(e, top) {
        if field == nil {
          if role == kAXTextAreaRole || role == kAXTextFieldRole { field = rect }
        } else {
          parents.append(rect)
        }
      }
      next = child(e, kAXParentAttribute)
    }
    guard let field else { return nil }
    return Composer.resolved(
      id: id, window: win, field: field, containers: parents, focused: focused)
  }
  static func find(pid: pid_t, window: CGRect, id: UInt32, top: Double, mouse: CGPoint) -> Composer?
  {
    let app = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(app, 0.055)
    if let focused = child(app, kAXFocusedUIElementAttribute),
      let c = inspect(focused, id: id, win: window, top: top, focused: true)
    {
      return c
    }
    guard window.contains(mouse), mouse.y < window.minY + window.height * 0.52 else { return nil }
    var hit: AXUIElement?
    guard
      AXUIElementCopyElementAtPosition(app, Float(mouse.x), Float(top - mouse.y), &hit) == .success,
      let hit
    else { return nil }
    return inspect(hit, id: id, win: window, top: top, focused: false)
  }
}

final class ComposerLocator {
  private let worker = DispatchQueue(label: "local.tuantuan.composer", qos: .userInitiated)
  private var lastPid: pid_t = 0, token = 0
  private var polling = false, nextTime = 0.0, activeCheck = 0.0
  private var lastWindow = CGRect.zero, lastRefresh = -5.0
  private var lastId: UInt32?
  private var cached: Composer?
  private var calibration: Double?
  private var center: Double?
  private let storage: UserDefaults
  private let foreground: () -> pid_t
  private static func activeEditor() -> pid_t {
    let app = NSWorkspace.shared.frontmostApplication
    return supports(app?.bundleIdentifier) ? (app?.processIdentifier ?? 0) : 0
  }
  init(storage: UserDefaults = .standard, foreground: (() -> pid_t)? = nil) {
    self.storage = storage
    self.foreground = foreground ?? Self.activeEditor
    calibration = storage.object(forKey: "perchHeight") as? Double
    center = storage.object(forKey: "perchCenter") as? Double
  }
  private var lastDetected = -5.0
  private var calibratingUntil = 0.0
  var calibrating: Bool { ProcessInfo.processInfo.systemUptime < calibratingUntil }
  var calibrated: Bool { calibration != nil }
  static func supports(_ bundle: String?) -> Bool {
    guard let bundle else { return false }
    return ["com.openai.codex", "com.openai.codex.beta"].contains(bundle.lowercased())
  }
  func reset() {
    token += 1
    cached = nil
    lastId = nil
    lastWindow = .zero
    nextTime = 0
    lastRefresh = -5
    activeCheck = 0
    lastPid = 0
    lastDetected = -5
  }
  func calibrate() {
    calibratingUntil = ProcessInfo.processInfo.systemUptime + 18
    reset()
  }
  func clear() {
    storage.removeObject(forKey: "perchHeight")
    storage.removeObject(forKey: "perchCenter")
    center = nil
    calibration = nil
    calibratingUntil = 0
    reset()
  }
  @discardableResult func calibrateClick(_ point: CGPoint) -> Bool {
    guard calibrating, lastPid != 0, lastWindow.contains(point), let id = lastId,
      foreground() == lastPid
    else { return false }
    let inset = point.y - lastWindow.minY
    guard inset >= 55, inset < min(lastWindow.height * 0.7, 500) else { return false }
    calibration = inset
    let unit = (point.x - lastWindow.minX) / lastWindow.width
    center = unit
    storage.set(unit, forKey: "perchCenter")
    calibratingUntil = 0
    storage.set(inset, forKey: "perchHeight")
    cached = Composer.estimated(id: id, window: lastWindow, calibration: inset, center: center)
    nextTime = 0
    token += 1
    return true
  }
  func sample(_ mouse: CGPoint, enabled: Bool, desktopTop: Double) -> Composer? {
    let now = ProcessInfo.processInfo.systemUptime
    if !enabled {
      if lastPid != 0 { reset() }
      return nil
    }
    if now >= activeCheck {
      activeCheck = now + 0.052
      let pid = foreground()
      if pid != lastPid {
        reset()
        lastPid = pid
      }
    }
    guard lastPid != 0 else { return nil }
    if !polling && now >= nextTime {
      polling = true
      let pid = lastPid
      let generation = token
      let manual = calibration
      let middle = center
      let marking = calibrating
      nextTime = now + (calibrating ? 0.056 : 0.12)
      worker.async { [weak self] in
        let pair = LayoutReader.window(pid: pid, top: desktopTop)
        let measured = pair.flatMap { pair -> Composer? in
          guard !marking, manual == nil, AXIsProcessTrusted() else { return nil }
          return LayoutReader.find(
            pid: pid, window: pair.1, id: pair.0, top: desktopTop, mouse: mouse)
        }
        let detected =
          measured
          ?? pair.flatMap {
            Composer.estimated(id: $0.0, window: $0.1, calibration: manual, center: middle)
          }
        DispatchQueue.main.async { [weak self] in
          guard let self else { return }
          self.polling = false
          guard self.token == generation, self.lastPid == pid else { return }
          let time = ProcessInfo.processInfo.systemUptime
          // Keep the current landing spot through short gaps in editor geometry.
          if measured != nil {
            self.lastDetected = time
          } else if let pair, pair.0 == self.lastId, pair.1 == self.lastWindow,
            time - self.lastDetected < 0.46
          {
            self.lastRefresh = time
            return
          } else {
            self.lastDetected = -5
          }
          self.lastWindow = pair?.1 ?? .zero
          self.lastId = pair?.0
          self.cached = detected
          self.lastRefresh = ProcessInfo.processInfo.systemUptime
        }
      }
    }
    return now - lastRefresh < 0.52 ? cached : nil
  }
}
