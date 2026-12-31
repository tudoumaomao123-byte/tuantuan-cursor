import Foundation
import simd

// Points are global AppKit coordinates. The edge is the actual top of the
// composer; the character's origin is the floor between the four paws.
struct Composer: Equatable {
  var id: UInt32
  var frame: CGRect
  var focused = false
  var exact = false
  func accepts(_ point: CGPoint) -> Bool {
    frame.insetBy(dx: 0, dy: -3).contains(point)
  }
  static func flipped(_ r: CGRect, desktopTop: Double) -> CGRect {
    CGRect(x: r.minX, y: desktopTop - r.maxY, width: r.width, height: r.height)
  }
  static func estimated(id: UInt32, window: CGRect, calibration: Double?, center: Double? = nil)
    -> Composer?
  {
    guard window.width >= 325, window.height >= 275 else { return nil }
    let margin: Double = window.height < 430 ? 18 : 36
    let top = min(window.height * 0.70, calibration ?? (margin + 101))
    let h = max(50, min(top - 9, top - margin))
    let sidebar = window.width > 910 ? 236.0 : 0
    let width = min(802.0, window.width - sidebar - 32)
    var mid: Double = window.midX + sidebar / 2
    if let center { mid = window.minX + center * window.width }
    let left = clamp(window.minX + 12, window.maxX - 12 - width, mid - width / 2)
    return Composer(
      id: id, frame: CGRect(x: left, y: window.minY + top - h, width: width, height: h))
  }
  // Reject the address bar, toolbar controls, search, and single-line fields.
  static func resolved(
    id: UInt32, window: CGRect, field: CGRect, containers: [CGRect], focused: Bool
  ) -> Composer? {
    let floor = window.minY
    guard field.width >= min(205, window.width * 0.56), field.height >= 12,
      field.height <= window.height * 0.60, field.minY >= floor + 10,
      field.minY - floor <= min(235, window.height * 0.38),
      window.insetBy(dx: -4, dy: -4).contains(field)
    else { return nil }
    let candidates = containers.filter { r in
      r.insetBy(dx: -2, dy: -2).contains(field) && r.minY >= floor - 1
        && r.width - field.width < 116 && r.maxY - field.maxY < 58 && r.height >= 62
        && field.minY - r.minY > 24 && field.minY - r.minY < 99
    }
    let box = candidates.min { abs($0.maxY - field.maxY - 16) < abs($1.maxY - field.maxY - 16) }
    let fallback = CGRect(
      x: field.minX - 16, y: max(floor + 8, field.minY - 55), width: field.width + 32,
      height: field.maxY + 16 - max(floor + 8, field.minY - 55))
    let area = (box ?? fallback).intersection(window)
    guard area.width > 190, area.height >= 46 else { return nil }
    return Composer(id: id, frame: area, focused: focused, exact: box != nil)
  }
}

private func clamp(_ a: Double, _ b: Double, _ x: Double) -> Double { min(b, max(a, x)) }
private func step01(_ x: Double) -> Double {
  let k = clamp(0, 1, x)
  return k * k * (3 - 2 * k)
}
private func ease(_ a: Double, _ b: Double, _ x: Double) -> Double { step01((x - a) / (b - a)) }
private func angle(_ v: Double) -> Double { atan2(sin(v), cos(v)) }
private func distance(_ a: CGPoint, _ b: CGPoint) -> Double { hypot(a.x - b.x, a.y - b.y) }
private func blend(_ a: CGPoint, _ b: CGPoint, _ k: Double) -> CGPoint {
  CGPoint(x: a.x + (b.x - a.x) * k, y: a.y + (b.y - a.y) * k)
}
private func pulse(_ x: Double, _ at: Double, _ width: Double) -> Double {
  let v = (x - at) / width
  return exp(-v * v)
}

struct Companion {
  enum Phase: String { case free, approach, springUp, perched, springOff }
  private(set) var phase = Phase.free
  private(set) var position = CGPoint.zero
  private(set) var pose = Pose()
  private var walker = Motion()
  private var candidate: UInt32?
  private var hoveredAt = 0.0, cooldown = 0.0, previous = -1.0, lastFocus: UInt32?
  private var current: UInt32 = 0
  private var seat = CGPoint.zero, start = CGPoint.zero, finish = CGPoint.zero, pad = CGPoint.zero
  private var landing = Pose()
  private var redirect: Double?
  private var reroute = CGPoint.zero
  private var departureYaw = 0.0
  private var lastMouse: CGPoint?
  private var cursorVelocity = SIMD2<Double>.zero
  private var phaseBegan = 0.0, airTime = 0.0, squatTime = 0.0, fromPose = Pose()
  private var orientation = 0.0, gaze = 0.0, nap = 0.0, lastActivity = 0.0
  private var remembered = CGPoint.zero, lastScreen = CGRect.zero
  private var yawAtLift = 0.0, yawAtRest = 0.0, standFraction = 0.5
  private var awaySince: Double?
  private var requested = false, keyboardAnchor: CGPoint?
  private var seatVelocity = SIMD2<Double>.zero
  private var lastBox = CGRect.zero
  private var lastClick = -5.0
  var sleepDelay = 12.0
  var quiet: Bool { phase == .free ? walker.quiet : phase == .perched && nap > 0.995 }
  var x: Double { position.x }
  var y: Double { position.y }
  var busy: Bool { phase != .free }
  mutating func start(_ trick: Trick, at t: Double) {
    if phase == .free {
      walker.start(trick, at: t)
      cooldown = t + 0.88
    }
  }
  mutating func click(_ p: CGPoint, at t: Double, interval: Double, composer: Composer?) {
    if composer?.accepts(p) == true {
      requested = true
      lastActivity = t
      lastClick = t
    } else if phase == .free {
      walker.click(at: t, interval: interval)
    }
  }
  mutating func scroll(at t: Double, delta: Double) {
    if phase == .free { walker.scroll(at: t, delta: delta) }
  }

  private mutating func walk(
    _ p: CGPoint, _ screen: CGRect, _ s: Double, _ t: Double, _ sleep: Bool, _ shake: Bool,
    _ drag: Bool, goal: CGPoint? = nil
  ) {
    walker.trailEnabled = true
    pose = walker.update(
      p, bounds: screen, size: s, time: t, nap: sleep, shake: shake, dragging: drag, goal: goal)
    position = CGPoint(x: walker.x, y: walker.y)
  }
  private func safe(_ point: CGPoint, _ screen: CGRect, _ size: Double) -> CGPoint {
    CGPoint(
      x: clamp(screen.minX + size * 0.56, screen.maxX - size * 0.56, point.x),
      y: clamp(screen.minY + size * 0.11, screen.maxY - size * 0.79, point.y))
  }
  private func goal(_ r: CGRect, _ screen: CGRect, _ s: Double) -> CGPoint {
    let margin = min(r.width * 0.43, 0.55 * s + 23)
    let u = clamp(r.minX + margin, r.maxX - margin, r.minX + standFraction * r.width)
    return safe(CGPoint(x: u, y: r.maxY + 0.026 * s), screen, s)
  }
  private mutating func enter(
    _ c: Composer, _ cursor: CGPoint, _ screen: CGRect, _ s: Double, _ t: Double
  ) {
    requested = false
    redirect = nil
    current = c.id
    let r = c.frame
    let margin = min(0.4 * r.width, 0.56 * s + 30)
    let side = cursor.x < r.midX ? 1.0 : -1.0
    let beside = cursor.x + side * min(1.4 * s, 0.22 * r.width)
    standFraction = clamp(margin / r.width, 1 - margin / r.width, (beside - r.minX) / r.width)
    seat = goal(r, screen, s)
    seatVelocity = .zero
    lastBox = r
    remembered = cursor
    phase = .approach
    phaseBegan = t
    awaySince = nil
    let fromRight = position.x > seat.x ? 1.0 : -1.0
    pad = safe(CGPoint(x: seat.x + fromRight * 0.70 * s, y: seat.y - 0.64 * s), screen, s)
  }
  private mutating func jump(_ dest: CGPoint, up: Bool, t: Double, size: Double) {
    phase = up ? .springUp : .springOff
    start = position
    finish = dest
    fromPose = pose
    phaseBegan = t
    let span = distance(start, dest) / size
    squatTime = up ? 0.123 : 0.077
    airTime = up ? 0.274 + 0.045 * min(2, span) : 0.219 + 0.036 * min(2, span)
    let sign = dest.x >= start.x ? 1.0 : -1.0
    let target = up ? (sign * 1.52) : atan2(dest.x - start.x, start.y - dest.y)
    let initial = Double(pose.yaw)
    yawAtLift = initial + clamp(-1.07, 1.07, angle(target - initial))
    yawAtRest = yawAtLift + angle((up ? -sign * 0.36 : target) - yawAtLift)
  }
  private mutating func leave(_ cursor: CGPoint, _ screen: CGRect, _ s: Double, _ t: Double) {
    // A pointer leaving through the ledge is often directly over the
    // pig. Lead the launch a little so this is a leap out, not a hop in place.
    let lead = cursorVelocity * min(0.136, 1.55 * s / max(1, simd_length(cursorVelocity)))
    var target = CGPoint(x: cursor.x + lead.x, y: cursor.y - s * 0.34 + lead.y)
    let len = max(0, distance(position, target))
    let progress = min(1.24 * s, max(0, len - 0.61 * s)) / max(1, len)
    target = blend(position, target, progress)
    jump(safe(target, screen, s), up: false, t: t, size: s)
    keyboardAnchor = nil
    awaySince = nil
    candidate = nil
  }
  private mutating func resume(_ cursor: CGPoint, _ screen: CGRect, _ s: Double, _ t: Double) {
    phase = .free
    walker.rejoin(position, pose: pose, cursor: cursor, bounds: screen, time: t)
    candidate = nil
    requested = false
    cooldown = t + 0.26
  }
  private mutating func flight(_ cursor: CGPoint, _ screen: CGRect, _ s: Double, _ t: Double) {
    let up = phase == .springUp
    let age = t - phaseBegan
    let u = clamp(0, 1, (age - squatTime) / airTime)
    let after = age - squatTime - airTime
    let push = ease(0, squatTime, age)
    let settle = ease(-0.012, 0.13, after)
    let arc = 4 * u * (1 - u)
    let amplitude = s * (up ? 0.47 : 0.29)
    let horizontal = u * 0.72 + step01(u) * 0.28
    position = blend(start, finish, horizontal)
    // Ballistic rise, then an asymmetric landing on the new floor.
    position.y = min(screen.maxY - s * 0.75, start.y + (finish.y - start.y) * u + amplitude * arc)
    var p = fromPose
    let fold = Float(ease(0.1, 0.44, u) * (1 - ease(0.66, 0.99, u)))
    let release = Float(1 - ease(0, squatTime + 0.08, age))
    p.time += Float(age)
    p.run *= release
    p.stroke = max(0, p.stroke) * release
    p.bound *= release
    p.strideExtra *= release
    p.sway *= release
    p.spine *= release
    p.pivotStep *= release
    p.weightZ *= release
    p.weightX *= release
    p.foothold *= release
    p.hop *= release
    p.eat *= release
    p.happy *= release
    p.nap *= release
    p.yaw = Float(
      Double(fromPose.yaw) + (yawAtLift - Double(fromPose.yaw)) * push + (yawAtRest - yawAtLift)
        * ease(0, 1.09, u + 0.09 * settle))
    let preload = ease(0, squatTime * 0.84, age) * (1 - ease(0.0, 0.21, u))
    let catchWeight = ease(-0.045, 0.042, after) * (1 - ease(0.043, 0.165, after))
    p.compress = Float(0.47 * preload + 0.45 * catchWeight) + fromPose.compress * release
    p.airLift = Float(arc)
    p.fold = fold
    p.reach *= release
    p.grip *= release
    p.look = fromPose.look * release + Float(0.12 * sin(u * Double.pi))
    p.glance = fromPose.glance * release + Float(0.34 * sin(u * Double.pi))
    p.lift =
      fromPose.lift * release + Float((up ? 0.22 : 0.07) * sin(Double.pi * u) - 0.121 * catchWeight)
    p.nod = fromPose.nod * release + Float(-0.034 * preload + 0.041 * sin(2 * Double.pi * u))
    p.tilt = fromPose.tilt * release + Float(0.069 * sin(2 * Double.pi * u))
    p.roll = Float(0.072 * sin(2 * Double.pi * u))
    p.earLag =
      fromPose.earLag * release
      + Float(-0.12 * preload + 0.163 * sin(2 * Double.pi * u) + 0.17 * catchWeight)
    p.blink = max(fromPose.blink * release, Float(0.70 * pulse(after, 0.038, 0.043)))
    // Preserve the current arc on interruption. Steer the landing point
    // over the remaining flight instead of snapping the origin to the mouse.
    if let redirected = redirect, up {
      let q = ease(redirected, max(redirected + 0.085, phaseBegan + squatTime + airTime + 0.055), t)
      position.x += (reroute.x - finish.x) * q
      position.y += (reroute.y - finish.y) * q
      p.yaw += Float(departureYaw * q)
      p.look += Float(0.15 * sin(q * Double.pi))
    }
    pose = p
    if after >= (up && redirect == nil ? 0.16 : 0.103) {
      if up && redirect == nil {
        phase = .perched
        phaseBegan = t
        lastActivity = t
        nap = 0
        gaze = 0
        orientation = Double(p.yaw)
        landing = p
        remembered = cursor
      } else {
        resume(cursor, screen, s, t)
      }
    }
  }
  private mutating func rest(
    _ cursor: CGPoint, _ t: Double, _ dt: Double, _ s: Double, _ sleep: Bool
  ) {
    let age = t - phaseBegan
    if distance(remembered, cursor) > 3 {
      lastActivity = t
      remembered = cursor
    }
    let since = t - lastActivity
    nap +=
      ((sleep && since > sleepDelay ? 1 : 0) - nap)
      * (1 - exp(-dt * (since > sleepDelay ? 4.1 : 17)))
    let awake = 1 - nap
    let aim = tanh((cursor.x - position.x) / (s * 1.09))
    let notice = 1 - ease(0.85, 2.36, since)
    let lookAround = 0.32 * sin(age * 1.34) + 0.18 * sin(age * 0.69 + 0.3)
    gaze += ((aim * notice + lookAround * (1 - notice)) - gaze) * (1 - exp(-20 * dt))
    let target = 0.59 * gaze - 0.33 * (1 - notice) - 0.34 * nap
    orientation += angle(target - orientation) * (1 - exp(-dt * 4.6))
    let reveal = ease(0, 0.23, age)
    let moment = age.truncatingRemainder(dividingBy: 7.97)
    let sniff = pulse(moment, 1.54, 0.095) + 0.8 * pulse(moment, 1.83, 0.098)
    let interest = pulse(moment, 0.79, 0.32) - 0.81 * pulse(moment, 4.33, 0.39)
    let breath = sin(3.72 * age) + 0.32 * sin(2.19 * age)
    var p = Pose(yaw: Float(orientation))
    p.time = landing.time + Float(age)
    p.nap = Float(nap)
    p.walk = 1
    p.stroke = 0
    p.tilt = Float((0.149 * interest + 0.028 * breath) * awake * reveal)
    p.look = Float(0.18 * gaze * awake * reveal)
    p.glance = Float(0.72 * gaze * awake * reveal)
    p.lift = Float(
      (-0.14 * notice + 0.056 * sniff + 0.049 * interest + 0.026 * breath) * awake * reveal)
    p.nod = Float((0.012 * breath + 0.022 * sniff) * awake * reveal)
    p.blink = max(
      Float(nap), blink(Float(moment), 2.71), blink(Float(moment), 5.86), blink(Float(moment), 6.16)
    )
    p.earLag = Float((0.074 * sniff + 0.055 * sin(age * 4.1)) * awake * reveal)
    p.weightX = Float(0.03 * breath * awake * reveal)
    p.compress = Float(0.067 * (1 + 0.51 * breath) * reveal * awake)
    p.happy = Float(0.87 * pulse(age, 0.46, 0.161))
    pose = p
  }
  mutating func update(
    _ point: CGPoint, bounds: CGRect, size s: Double, time t: Double, nap sleep: Bool, shake: Bool,
    dragging: Bool = false, composer c: Composer? = nil
  ) -> Pose {
    // Integrate the missing part of the path on a late display tick.
    // No queue of old frames, clicks, scrolls or intermediate draws.
    let elapsed = t - previous
    if let origin = lastMouse, bounds == lastScreen, elapsed > 0.018, elapsed < 0.105,
      !requested, !dragging, phase == .free, c == nil
    {
      let steps = min(12, Int((elapsed * 120).rounded(.up)))
      let from = previous
      for i in 1..<steps {
        let u = Double(i) / Double(steps)
        _ = integrate(
          blend(origin, point, u), bounds: bounds, size: s, time: from + u * elapsed, nap: sleep,
          shake: shake, dragging: false, composer: nil)
      }
    }
    return integrate(
      point, bounds: bounds, size: s, time: t, nap: sleep, shake: shake, dragging: dragging,
      composer: c)
  }
  private mutating func integrate(
    _ point: CGPoint, bounds: CGRect, size s: Double, time t: Double, nap sleep: Bool, shake: Bool,
    dragging: Bool, composer c: Composer?
  ) -> Pose {
    let dt = clamp(0.001, 0.06, t - previous)
    previous = t
    if let lastMouse, lastScreen == bounds {
      let delta = SIMD2<Double>(point.x - lastMouse.x, point.y - lastMouse.y)
      let velocity = delta / max(0.004, dt)
      cursorVelocity += (velocity - cursorVelocity) * (1 - exp(-dt * 25))
    } else {
      cursorVelocity = .zero
    }
    lastMouse = point
    if bounds != lastScreen {
      phase = .free
      lastScreen = bounds
      candidate = nil
      keyboardAnchor = nil
      walker = Motion()
      lastFocus = nil
      awaySince = nil
      redirect = nil
    }
    let focus = c?.focused == true ? c?.id : nil
    let keyboard = focus != nil && lastFocus != focus
    lastFocus = focus
    let inBox = c?.accepts(point) == true
    if phase == .free {
      let before = position
      walk(point, bounds, s, t, sleep, shake, dragging)
      defer { requested = false }
      if c?.focused != true || dragging { keyboardAnchor = nil }
      guard let c, !dragging, t > cooldown, c.frame.intersects(bounds),
        c.frame.maxY < bounds.maxY - s * 1.27
      else {
        candidate = nil
        return pose
      }
      let explicit = requested && inBox
      if keyboard && !inBox
        && distance(point, CGPoint(x: c.frame.midX, y: c.frame.midY))
          < min(620, bounds.width * 0.52)
      {
        keyboardAnchor = point
      }
      if let anchor = keyboardAnchor, !c.focused || distance(point, anchor) > 12 {
        keyboardAnchor = nil
      }
      guard inBox || keyboardAnchor != nil else {
        candidate = nil
        return pose
      }
      if candidate != c.id {
        candidate = c.id
        hoveredAt = t
      }
      if (explicit || t - lastClick < 0.21 || t - hoveredAt > 0.18)
        && distance(before, position) < 8.5 * s * dt
      {
        enter(c, point, bounds, s, t)
      }
      return pose
    }
    if let anchor = keyboardAnchor, distance(point, anchor) > 12 || c?.focused != true {
      keyboardAnchor = nil
    }
    let active = c?.id == current && !dragging && (c?.frame.intersects(bounds) ?? false)
    if active, let c {
      if abs(c.frame.maxY - lastBox.maxY) > 1.5 { lastActivity = t }
      lastBox = c.frame
      let destination = goal(c.frame, bounds, s)
      let displacement = SIMD2<Double>(destination.x - seat.x, destination.y - seat.y)
      let w = 28.0
      let factor = exp(-w * dt)
      let extra = (seatVelocity - w * displacement) * dt
      seatVelocity = (seatVelocity - w * extra) * factor
      var translation = displacement * (1 - factor) + extra * factor
      let len = simd_length(translation)
      if len > dt * s * 8 {
        translation *= dt * s * 8 / len
        seatVelocity = .zero
      }
      seat.x += translation.x
      seat.y += translation.y
      let inRange = c.frame.insetBy(dx: -28, dy: -30).contains(point) || keyboardAnchor != nil
      if inRange { awaySince = nil } else if awaySince == nil { awaySince = t }
    }
    let abrupt = distance(point, remembered) > max(s * 2.6, 180)
    let release = !active || (awaySince.map { t - $0 > (abrupt ? 0.021 : 0.085) } ?? false)
    switch phase {
    case .approach:
      if release {
        phase = .free
        candidate = nil
        keyboardAnchor = nil
        walk(point, bounds, s, t, sleep, shake, dragging)
        return pose
      }
      let d = distance(position, seat)
      if d < 1.52 * s {
        jump(seat, up: true, t: t, size: s)
      } else {
        let sign = position.x < seat.x ? -1.0 : 1.0
        pad = safe(CGPoint(x: seat.x + sign * 0.69 * s, y: seat.y - 0.59 * s), bounds, s)
        walk(point, bounds, s, t, false, false, false, goal: pad)
      }
    case .springUp:
      if release && redirect == nil {
        let remaining = max(0, squatTime + airTime - (t - phaseBegan))
        if t - phaseBegan < squatTime {
          resume(point, bounds, s, t)
          return pose
        }
        let target = CGPoint(x: point.x, y: point.y - s * 0.34)
        let toward = atan2(target.x - position.x, position.y - target.y)
        departureYaw = clamp(-1.7, 1.7, angle(toward - yawAtRest)) * min(1, remaining * 6.5)
        let ratio = min(1, remaining * 3.82 * s / max(distance(target, finish), 1))
        reroute = safe(blend(finish, target, ratio), bounds, s)
        redirect = t
        keyboardAnchor = nil
      }
      if redirect == nil { finish = seat }
      flight(point, bounds, s, t)
    case .perched:
      if release {
        leave(point, bounds, s, t)
      } else {
        position = seat
        rest(point, t, dt, s, sleep)
      }
    case .springOff: flight(point, bounds, s, t)
    case .free: break
    }
    return pose
  }
}
