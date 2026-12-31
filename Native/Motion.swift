import CoreGraphics
import Foundation
import simd

enum Trick: String, CaseIterable {
  case feed = "喂一口"
  case hop = "蹦一下"
  case spin = "转个圈"
  case sleep = "打个盹"
  var symbol: String {
    switch self {
    case .feed: return "carrot.fill"
    case .hop: return "sparkles"
    case .spin: return "arrow.triangle.2.circlepath"
    case .sleep: return "moon.zzz.fill"
    }
  }
}

private func limit(_ v: Double, _ low: Double, _ high: Double) -> Double {
  max(low, min(v, high))
}

private func ramp(_ a: Double, _ b: Double, _ x: Double) -> Double {
  let u = limit((x - a) / (b - a), 0, 1)
  return u * u * (3 - 2 * u)
}

// Keep each supporting paw at its previous world-space contact through
// turns and braking. Release the correction as that paw lifts, with a
// reach limit so a fast swipe cannot stretch a short leg across the body.
private struct PawContacts {
  private var valid = false
  private var previous = SIMD8<Float>.zero
  private var offsets = SIMD8<Float>.zero
  mutating func solve(
    _ pose: inout Pose, delta: SIMD2<Float>, turn: Float, dt: Float, enabled: Bool
  ) {
    let c = cos(pose.yaw)
    let s = sin(pose.yaw)
    let move = SIMD2<Float>(delta.x * c + delta.y * s, delta.x * s - delta.y * c)
    let a = cos(turn)
    let b = sin(turn)
    let energy = max(pose.run + pose.strideExtra, abs(pose.pivotStep), smooth(0, 0.18, pose.stroke))
    let reach: Float = 0.18 - 0.09 * smooth(0.64, 1, pose.run)
    for i: Float in [-1, 1] {
      for f: Float in [-1, 1] {
        let plan = pose.paw(i, f)
        let j = plan.index
        if enabled && valid {
          let u = previous[j]
          let v = previous[j + 1]
          let anchored = SIMD2<Float>(a * u - b * v, b * u + a * v) - move
          var correction = anchored - plan.position
          if plan.swing > 0.0001 {
            // Release a planted position at toe-off. The next target
            // comes from the swing, independent of the previous stance.
            correction = SIMD2<Float>(offsets[j], offsets[j + 1]) * exp(-dt * 38)
          } else {
            correction *= exp(-dt * 15 * (1 - smooth(0.002, 0.048, energy)))
          }
          correction *= min(1, reach / max(0.00001, simd_length(correction)))
          pose.foothold[j] = correction.x
          pose.foothold[j + 1] = correction.y
        }
        previous[j] = plan.position.x + pose.foothold[j]
        previous[j + 1] = plan.position.y + pose.foothold[j + 1]
      }
    }
    offsets = pose.foothold
    valid = enabled
  }
}

// All coordinates are global AppKit points. (x,y) is the floor between the paws.
struct Motion {
  var x = 0.0, y = 0.0
  // Ordinary desktop motion, separate from a directed jump onto a ledge.
  var trailEnabled = false
  private var turnSide = 0.0
  private var course = SIMD2<Double>.zero
  private var passSide = 0.0
  private var lastCourse = SIMD2<Double>.zero
  private var seen: CGPoint?
  private var screen = CGRect.zero
  private var contact = PawContacts()
  private var velocity = SIMD2<Double>.zero, escort = 0.0
  private var flight = 0.0, walk = 0.0, bound = 0.0
  private var bend = 0.0, glance = 0.0
  private var restPointer = CGPoint.zero
  private var quickVelocity = SIMD2<Double>.zero, slowVelocity = SIMD2<Double>.zero
  private var anticipation = SIMD2<Double>.zero, shift = SIMD2<Double>.zero
  private var stepping = 0.0, attention = 0.0
  private var pointer = CGPoint.zero, reference = CGPoint.zero, resting = CGPoint.zero
  private var sidestep: CGPoint?
  private var tracking = false, settle = 1.18
  private var flowing = 0.0
  private var pace = 0.0, speed = 0.0, angularVelocity = 0.0, sway = 0.0
  private var look: Float = 0, tilt: Float = 0, lift: Float = 0, lids: Float = 0
  private var vx = 0.0, vy = 0.0
  private var previous = -1.0, lastTouch = 0.0, lastReversal = -1.0
  private var lastClick = -2.0, lastScroll = -2.0
  private var flipCount = 0, side = 1.0
  private var reverse = false
  private var gait = 0.0, yaw = -0.61, run = 0.0, facing = -0.61, sleepy = 0.0, held = 0.0,
    clock = 0.0
  private var action: Trick?
  private var since = -10.0
  var idle: Double { previous - lastTouch }
  var quiet: Bool {
    if action == .sleep { return sleepy > 0.99 }
    let cycle = idle.truncatingRemainder(dividingBy: 8.65)
    return action == nil && idle > 2.4 && !(2.5...3.28).contains(cycle)
      && !(3.9...6.0).contains(cycle) && !(6.6...7.05).contains(cycle)
  }

  mutating func start(_ trick: Trick, at time: Double, reverse: Bool = false) {
    action = trick
    since = time
    lastTouch = time
    self.reverse = reverse
  }
  mutating func click(at t: Double, interval: Double) {
    if t - lastClick < interval {
      start(.hop, at: t)
      lastClick = -2
    } else {
      start(.feed, at: t)
      lastClick = t
    }
  }
  mutating func scroll(at t: Double, delta: Double) {
    defer { lastScroll = t }
    if t - lastScroll > 0.25 && (action != .spin || t - since >= 0.83)
      && (action != .hop || t - since >= 0.84)
    {
      start(.spin, at: t, reverse: delta < 0)
    }
  }

  // A leap hands its final pose back to the normal follower. Keep the
  // same world position and heading, discarding stale pointer velocity.
  mutating func rejoin(_ point: CGPoint, pose: Pose, cursor: CGPoint, bounds: CGRect, time: Double)
  {
    let mode = trailEnabled
    self = Motion()
    trailEnabled = mode
    x = point.x
    y = point.y
    yaw = Double(pose.yaw)
    facing = yaw
    side = point.x > cursor.x ? 1 : -1
    screen = bounds
    seen = cursor
    pointer = cursor
    reference = cursor
    restPointer = cursor
    resting = point
    previous = time
    lastTouch = time
    clock = Double(pose.time)
    gait = Double(pose.gait)
    tracking = true
    look = pose.look
    tilt = pose.tilt
    lift = pose.lift
    lids = pose.blink
  }
  mutating func update(
    _ input: CGPoint, bounds: CGRect, size s: Double, time t: Double,
    nap: Bool, shake: Bool, dragging: Bool = false, goal: CGPoint? = nil
  ) -> Pose {
    let dt = limit(t - previous, 0.001, 0.08)
    let changed = seen == nil || screen != bounds
    // Measure sleep drift from the last accepted position. Several short
    // movements in the same direction must still add up to a wake gesture.
    let p: CGPoint
    if !changed, action == .sleep, !dragging, let anchor = seen,
      hypot(input.x - anchor.x, input.y - anchor.y) < 3.5
    {
      p = anchor
    } else {
      p = input
    }
    let dx = p.x - (seen?.x ?? p.x)
    let dy = p.y - (seen?.y ?? p.y)
    seen = p
    previous = t
    if changed {
      if action == .sleep { action = nil }
      screen = bounds
      side = p.x > bounds.midX ? -1 : 1
      yaw = -side * 0.61
      lastTouch = t
      vx = 0
      vy = 0
      flipCount = 0
    } else if dx != 0 || dy != 0 {
      lastTouch = t
      if action == .sleep { action = nil }
      let d = hypot(dx, dy)
      if d > 5 {
        if shake && vx * dx + vy * dy < -0.62 * d * hypot(vx, vy) {
          flipCount = t - lastReversal < 0.24 ? flipCount + 1 : 1
          lastReversal = t
          if flipCount >= 3 && t - since > 0.75 {
            start(.hop, at: t)
            flipCount = 0
          }
        }
        vx = dx
        vy = dy
      }
    }
    // The point halfway up the torso is the pursuit origin.
    let minX = bounds.minX + s * 0.55
    let maxX = bounds.maxX - s * 0.55
    let minY = bounds.minY + s * 0.105
    let maxY = bounds.maxY - s * 0.78
    let pursuit = trailEnabled && goal == nil
    let radius = pursuit ? (s * 0.665 + 6) : (s * 0.595 + 4)
    let center = s * 0.343
    if changed {
      turnSide = 0
      passSide = 0
      course = .zero
      lastCourse = .zero
      x = limit(p.x + side * radius, minX, maxX)
      y = limit(p.y - center, minY, maxY)
      facing = yaw
      angularVelocity = 0
      pointer = p
      reference = p
      resting = CGPoint(x: x, y: y)
      tracking = false
      sidestep = nil
      pace = 0
      flowing = 0
      speed = 0
      sway = 0
      contact = PawContacts()
      flight = 0
      walk = 0
      bound = 0
      bend = 0
      glance = 0
      restPointer = p
      quickVelocity = .zero
      slowVelocity = .zero
      shift = .zero
      anticipation = .zero
      stepping = 0
      attention = 0
      look = 0
      settle = 1.18
      run = 0
      velocity = .zero
      escort = 0
      flipCount = 0
    }
    // Estimate intent over a short history, not a single sample. One-point
    // stair steps are common on slow diagonals, even on high-refresh displays.
    let lag = hypot(p.x - reference.x, p.y - reference.y)
    let brisk = ramp(2.5, 20, lag)
    let history = 1 - exp(-dt * 10)
    reference.x += (p.x - reference.x) * history
    reference.y += (p.y - reference.y) * history
    let lastP = SIMD2<Double>(pointer.x, pointer.y)
    let follow = 1 - exp(-dt * (pursuit ? (12.0 + 20.0 * ramp(1.0, 6.0, lag)) : (11 + 94 * brisk)))
    pointer.x += (p.x - pointer.x) * follow
    pointer.y += (p.y - pointer.y) * follow
    if dx != 0 || dy != 0 {
      settle = 1.18 - 0.73 * ramp(1.4, 8, lag)
      sidestep = nil
    }
    let rx = pointer.x - x
    let ry = pointer.y - y - center
    let range = hypot(rx, ry)
    let pull = max(0, range - radius) / max(1, range)
    var tx = limit(x + rx * pull, minX, maxX)
    var ty = limit(y + ry * pull, minY, maxY)
    if abs(rx) > 0.16 * s { side = rx > 0 ? -1 : 1 }

    // Estimate the trail tangent from time-based samples.
    let measured = (SIMD2<Double>(pointer.x, pointer.y) - lastP) / dt
    velocity += (measured - velocity) * (1 - exp(-dt * 31))
    let velocityNorm = simd_length(velocity)
    let weight: Double
    var routing = false
    if pursuit {
      weight = 0
      sidestep = nil
      let fresh = SIMD2<Double>(dx, dy) / dt
      course += (fresh - course) * (1 - exp(-dt * 46))
      let mag = simd_length(course)
      let tangent = velocity + (course - velocity) * ramp(16, 120, velocityNorm)
      let magnitude = simd_length(tangent)
      let running = idle < 0.055 && magnitude > 6 && (tracking || lag > 1.60)
      let ray = SIMD2<Double>(rx, ry) / max(0.001, range)
      if running { lastCourse = tangent / magnitude }
      let heading = lastCourse
      let dot = simd_dot(ray, heading)
      // An approaching pointer can double back through the existing trail.
      // Make a short lateral step across that line, then wait for the nose
      // to point down the new path. Never start an orbit around the cursor.
      if running && dot < -0.56 && range < radius * 1.15 && passSide == 0 && mag > 9 {
        let normal = SIMD2<Double>(-heading.y, heading.x)
        let signed = -simd_dot(ray, normal)
        let preferred = normal.y >= 0 ? -1.0 : 1.0
        passSide = abs(signed) > 0.18 ? copysign(1, signed) : preferred
        let q = SIMD2<Double>(x, y) + normal * passSide * radius
        if q.x < minX || q.x > maxX || q.y < minY || q.y > maxY { passSide *= -1 }
      }
      if dot > 0.14 || range > radius * 1.2 || idle > 0.08 { passSide = 0 }
      if passSide != 0 && running {
        let normal = SIMD2<Double>(-heading.y, heading.x) * passSide
        let lateral = simd_dot(-SIMD2<Double>(rx, ry), normal)
        let progress = limit(1 + dot * range / radius, 0, 1)
        let lift = radius * min(1.06, sqrt(progress * 1.84) + 0.14)
        let step = max(0, lift - lateral)
        let pivot = ramp(0.42, 0.98, progress)
        let along = min(step * 0.65, max(0, velocityNorm * 0.024)) * pivot
        tx = limit(x + normal.x * step + heading.x * along, minX, maxX)
        ty = limit(y + normal.y * step + heading.y * along, minY, maxY)
        routing = true
      } else if !running && idle > 0.12 && range < radius * 0.84 && !changed {
        let unit = range > 0.08 * radius ? ray : SIMD2<Double>(-side, 0)
        tx = limit(pointer.x - radius * unit.x, minX, maxX)
        ty = limit(pointer.y - center - radius * unit.y, minY, maxY)
        routing = true
      }
    } else {
      let direction = velocity / max(1, velocityNorm)
      let ray = SIMD2<Double>(rx, ry)
      let forward = simd_dot(ray, direction)
      let inside = 1 - ramp(0.88, 1.066, range / radius)
      if velocityNorm > 11 && inside > 0.075 && (forward < 0 || range < 0.9 * radius) { escort = 1 }
      let release = max(radius * 0.08, velocityNorm / 20)
      if range > radius + release || idle > 0.18 { escort = 0 }
      weight =
        ramp(10.3, 14.5, velocityNorm)
        * max(
          escort * (1 - ramp(0.7, 1, (range - radius) / release)),
          (1 - ramp(0.2, 0.96, abs(forward) / max(1, range))) * inside)
        * (1 - ramp(0.07, 0.15, idle))
      if weight > 0 && !changed {
        let targetSpeed = velocityNorm * (0.92 + 0.06 * ramp(0, radius, forward))
        let factor = 11 + 15 * max(brisk, 0.84 * weight * ramp(10, 15, velocityNorm))
        let goal = direction * max(0, targetSpeed - max(0, forward) * pull * factor)
        tx = limit(tx + goal.x * weight / factor, minX, maxX)
        ty = limit(ty + goal.y * weight / factor, minY, maxY)
      }
      let destination = SIMD2<Double>(tx - x, ty - y)
      let rawRay = SIMD2<Double>(p.x - x, p.y - center - y)
      let towards = simd_dot(destination, rawRay)
      if towards < simd_length_squared(destination)
        && simd_dot(destination, SIMD2<Double>(dx, dy)) <= 0 && (dx != 0 || dy != 0)
      {
        tx = x
        ty = y
      }
      // Hold a single destination until clear, including when the cursor is
      // exactly over the center. Do not dodge between slow pointer events.
      if dragging || action != nil { sidestep = nil }
      if idle > settle && range < radius * 0.81 && !dragging && action == nil && sidestep == nil {
        let available = side > 0 ? maxX - p.x : p.x - minX
        let free = available >= radius * 0.92 ? side : -side
        sidestep = CGPoint(
          x: limit(p.x + free * radius, minX, maxX),
          y: limit(p.y - center, minY, maxY))
      }
    }
    if let goal {
      sidestep = nil
      tracking = true
      tx = limit(goal.x, minX, maxX)
      ty = limit(goal.y, minY, maxY)
      if action != nil { action = nil }
    }
    let clearing = sidestep != nil
    if let goal = sidestep {
      tx = goal.x
      ty = goal.y
    }
    let travelX = tx - x
    let travelY = ty - y
    let distance = hypot(travelX, travelY)
    if clearing && distance < 0.01 { sidestep = nil }
    if !pursuit && idle > settle && (distance < 0.05 || clearing) {
      tracking = false
      resting = CGPoint(x: x, y: y)
    }
    // Lead a continuous curve slightly. Estimate the trend over many
    // samples and suppress prediction on a stationary, noisy pointer.
    let trend = SIMD2<Double>(p.x - reference.x, p.y - reference.y)
    let trendLength = hypot(trend.x, trend.y)
    let lead = min(0.76 * radius / max(1, trendLength), 0.62 * ramp(1.8, 14, trendLength))
    anticipation += (trend * lead - anticipation) * (1 - exp(-dt * 24))
    let ax = rx + anticipation.x
    let ay = ry + anticipation.y
    let bearing = atan2(ax, -ay)
    let watching = hypot(ax, ay) > radius * 0.37
    let intent = hypot(tx - resting.x, ty - resting.y)
    if pursuit {
      // The same vector controls travel and yaw. Hold a heading through
      // sub-point noise. The eyes start turning before the supporting feet.
      if distance > (routing ? 0.65 : 0.12) && (tracking || intent > 1.25 || routing) {
        tracking = true
        let next = atan2(travelX, -travelY)
        let change = atan2(sin(next - facing), cos(next - facing))
        if abs(change) > 0.04 || distance > 1.2 { facing = next }
      } else if velocityNorm > 8 && range < radius * 1.12 && routing {
        tracking = true
        facing = atan2(lastCourse.x, -lastCourse.y)
      } else if velocityNorm > 8 && range > 0.45 * radius && range < 1.13 * radius {
        tracking = true
        facing = atan2(rx, -ry)
      } else if idle > 0.11 && distance < 0.25 && range > radius * 0.55 {
        facing = atan2(rx, -ry)
      }
      if distance < 0.24 && ((idle > 0.72 && action == nil) || (idle > 0.20 && action == .feed)) {
        tracking = false
        resting = CGPoint(x: x, y: y)
      }
    } else if !clearing && distance > 0.035 && (tracking || intent > 2.2) {
      tracking = true
      let path = atan2(travelX, -travelY)
      let bend = atan2(sin(bearing - path), cos(bearing - path))
      // At a screen edge the feet must still point along the free axis.
      facing =
        path + limit(bend, -0.48, 0.48) * ramp(0.25, 0.95, distance / max(0.01, range - radius))
    } else if !clearing && watching && range < radius && (tracking || trendLength > 4) {
      // Track the cursor while it crosses the slack. Keep the current
      // heading at the center where the bearing is poorly defined.
      if velocityNorm > 16 && ax * trend.x + ay * trend.y > 0 {
        tracking = true
        facing = bearing
      }
    }
    if goal != nil && distance > 0.8 { facing = atan2(travelX, -travelY) }
    let cycle = idle.truncatingRemainder(dividingBy: 8.65)
    let listen = action == nil ? ramp(3.88, 4.50, cycle) * (1 - ramp(5.05, 5.73, cycle)) : 0
    let gaze = -side * (0.64 - 0.59 * listen)
    let target = tracking ? facing : gaze
    var delta = atan2(sin(target - yaw), cos(target - yaw))
    if !pursuit && abs(delta) > .pi - 0.42 && abs(angularVelocity) > 0.15
      && delta * angularVelocity < 0
    {
      delta -= copysign(2 * Double.pi, delta)
    }
    // Exact critically damped turn. Preserve angular velocity at the yaw
    // seam, and bound it gently at walking speed while allowing fast flicks.
    let urgent =
      tracking
      ? max(brisk, ramp(3, 0.9 * s, distance), 0.84 * weight * ramp(10, 15, velocityNorm)) : 0
    let step: Double
    if !pursuit {
      let omega = (tracking ? 10.8 : 7.1) + 14 * urgent
      let cap = (tracking ? 4.0 : 2.9) + 13.5 * urgent
      let decay = exp(-omega * dt)
      let correction = (angularVelocity - omega * delta) * dt
      step = limit(delta * (1 - decay) + correction * decay, -cap * dt, cap * dt)
      angularVelocity = limit((angularVelocity - omega * correction) * decay, -cap, cap)
    } else {
      let speedRatio = max(velocityNorm, pace) / s
      let turnRate = tracking ? (12.5 + 6 * ramp(0.12, 2.3, speedRatio)) : 3.0
      if abs(delta) > 2.68 {
        if turnSide == 0 {
          turnSide = abs(angularVelocity) > 1 ? copysign(1, angularVelocity) : (yaw > 0 ? -1 : 1)
        }
        if turnSide * delta < 0 { delta += turnSide * 2 * .pi }
      } else if abs(delta) < 2.28 {
        turnSide = 0
      }
      let omega = tracking ? (26.0 + 12.0 * urgent) : 9.5
      let decay = exp(-omega * dt)
      let correction = (angularVelocity - omega * delta) * dt
      step = limit(delta * (1 - decay) + correction * decay, -turnRate * dt, turnRate * dt)
      angularVelocity = limit((angularVelocity - omega * correction) * decay, -turnRate, turnRate)
    }
    yaw = atan2(sin(yaw + step), cos(yaw + step))

    // Project along the actual travel direction so a turn cannot drag the
    // planted paws backwards. A deliberate sidestep keeps the face visible.
    let along = (travelX * sin(yaw) - travelY * cos(yaw)) / max(0.00001, distance)
    let alignment = pursuit ? ramp(0.32, 0.94, along) : (clearing ? 1 : ramp(0, 0.52, along))
    // Ease towards a distance-dependent speed, with faster braking. A
    // large jump in cursor position no longer teleports the entire window.
    let approach = pursuit ? 32 : (clearing ? 7.5 : 11 + 15 * urgent)
    let catchup = max(s * 0.16, velocityNorm * 1.07) + 2.3 * max(0, distance - 0.28 * s)
    let ceiling = idle > 0.035 || clearing || distance > 2 * s ? distance * approach : catchup
    let desired =
      pursuit
      ? min(
        distance * approach,
        routing
          ? max(1.15 * s, velocityNorm * 1.73)
          : max(velocityNorm * 1.13, s * 0.3) + 3.6 * max(0, distance - velocityNorm / 23)
            + (idle > 0.04 ? distance * 24 : 0)) * alignment
      : (goal != nil
        ? min(distance * 10, s * 6.9) : min(distance * approach, ceiling, s * 17 + 5.4 * distance))
        * alignment
    let response =
      pursuit ? 54 : (desired > pace ? 34.0 : 44.0) + 20 * urgent - 18 * ramp(1.2, 3.4, pace / s)
    // A mouse report and a display refresh need not coincide. Ignore
    // one-frame speed errors on a steady line. Preserve start, turn and stop.
    let deltaSpeed = abs(desired - pace) / max(20, pace)
    let settled =
      !clearing && goal == nil && deltaSpeed < 0.34 && (pursuit || along > 0.80) && idle < 0.035
      && pace > 18
    flowing = settled ? min(0.45, flowing + dt) : 0
    let steadyLine =
      ramp(22, 65, pace) * (1 - ramp(0.125, 0.32, deltaSpeed))
      * (pursuit ? 1 : ramp(0.81, 0.98, along))
      * (1 - ramp(0.017, 0.035, idle)) * ramp(0.12, 0.32, flowing)
    let bandwidth = response + (5.4 - response) * steadyLine
    pace += (desired - pace) * (1 - exp(-dt * bandwidth))
    let arc = min(pace * dt, distance * alignment)
    let advance = arc / max(0.000001, distance)
    let oldX = x
    let oldY = y
    if pursuit {
      // Pivot on the supporting paw. Never translate backwards on a turn.
      // At full stride align the paws with the same path used by the nose.
      let path = atan2(travelX, -travelY)
      let residual = atan2(sin(path - yaw), cos(path - yaw))
      let stepYaw = yaw + limit(residual, -0.095, 0.095)
      let length = arc * alignment
      x = limit(x + sin(stepYaw) * length, minX, maxX)
      y = limit(y - cos(stepYaw) * length, minY, maxY)
    } else {
      x += advance * travelX
      y += advance * travelY
    }
    let strideX = x - oldX
    let strideY = y - oldY
    let travelled = hypot(strideX, strideY)

    // Continuous gait envelope. Slow, quantized input never forces a
    // minimum stride. The phase follows the actual distance under the paws.
    let ground =
      clearing
      ? 0 : travelled * (pursuit ? 1 : hypot(max(0, along), 0.45 * sqrt(max(0, 1 - along * along))))
    let responseHz = 8 + 20 * max(urgent, ramp(25, 180, speed)) + 12 * ramp(0.11, 0.26, idle)
    speed += (ground / dt - speed) * (1 - exp(-dt * responseHz))
    let drive = 1 - exp(-pow(speed / (s * 1.65), 1.14))
    run += (drive - run) * (1 - exp(-dt * (14 + 12 * urgent)))
    let modelScale = s * 1.34 / 3.96
    // A pivot is a sequence of tiny alternating placements, not a slide.
    let pivot = tanh(angularVelocity * 0.19) * (1 - run)
    stepping += (pivot - stepping) * (1 - exp(-dt * 22))
    let extra = 0.14 * tanh(speed / (s * 0.28)) * (1 - run)
    // Calibrate speed in body lengths per second so a small pet changes
    // gait at the same relative speed as a large one. Use the measured
    // path under the paws, never the raw input or display refresh rate.
    let rate = speed / s
    let walkAim = 1 - ramp(0.91, 1.94, rate)
    let push = ramp(2.25, 4.02, rate) * (1 - ramp(0.73, 1.46, abs(delta)))
    let filter = 1 - exp(-dt * 11.5)
    walk += (walkAim - walk) * filter
    bound += (push - bound) * filter
    // Let cadence taper continuously at a gallop. Higher speed then
    // lengthens the stride instead of shortening every landing.
    let cadence = 0.76 * (1 - exp(-rate * 8.2)) + 1.73 * pow(rate, 0.86)
    let strideHz = cadence < 3.1 ? cadence : 3.1 + 1.54 * tanh((cadence - 3.1) / 1.54)
    let cycleLength = speed / max(0.012, strideHz)
    let support = 0.50 + 0.112 * walk - 0.228 * bound
    let duty = max(0.139, min(support, 1.037 * modelScale / max(0.001, cycleLength)))
    let stroke = min(1.037, cycleLength * duty / modelScale) * ramp(0, 0.075, rate)
    let stepPhase = ground / max(s * 0.087, cycleLength)
    let steady = strideHz * dt
    let phaseBlend = ramp(1.9, 3.3, rate)
    let tunedPhase = stepPhase * (1 - phaseBlend) + steady * phaseBlend
    let angle = max(4.8 * abs(step) * (1 - run), 2 * Double.pi * tunedPhase)
    gait = (gait + min(angle, dt * 2 * Double.pi * 5.85)).truncatingRemainder(
      dividingBy: 2 * Double.pi)
    clock += dt
    let age = max(0, t - since)
    if (action == .hop && age >= 0.84) || (action == .spin && age >= 0.83)
      || (action == .feed && (age >= 1.62 || (speed > 8 && !clearing && age > 0.17)))
    {
      action = nil
    }
    if action == nil && nap && idle > 12 { start(.sleep, at: t) }
    if dragging {
      action = nil
      lastTouch = t
    }
    held += ((dragging ? 1.0 : 0.0) - held) * (1 - exp(-18 * dt))
    sleepy +=
      ((action == .sleep ? 1.0 : 0.0) - sleepy) * (1 - exp(-dt * (action == .sleep ? 5 : 14)))
    var pose = Pose(yaw: Float(yaw))
    // A short delay between the nose, shoulders and soft ears gives
    // turns some weight without rotating the planted feet off the floor.
    sway += (tanh(angularVelocity * 0.10) - sway) * (1 - exp(-dt * 13))
    pose.sway = Float(sway)
    pose.pivotStep = Float(stepping * (1 - sleepy))
    pose.strideExtra = Float(extra)
    pose.walk = Float(walk)
    pose.bound = Float(bound)
    pose.duty = Float(duty)
    pose.stroke = Float(stroke)
    pose.flight = pose.airborne
    let bendTarget = 0.295 * tanh(angularVelocity * 0.135)
    bend += (bendTarget - bend) * (1 - exp(-dt * (abs(bendTarget) > abs(bend) ? 16 : 10)))
    pose.spine = Float(bend * (1 - sleepy))
    // The eyes and muzzle can respond before the whole body commits.
    // Use the same stable heading near the center and across the yaw seam.
    if idle > settle + 0.78 { restPointer = pointer }
    let drift = hypot(pointer.x - restPointer.x, pointer.y - restPointer.y)
    let interest =
      watching && !clearing && action == nil
      ? ramp(1.4, 5.6, drift) * (1 - ramp(settle, settle + 0.70, idle))
        * ramp(0.36, 0.74, range / radius) : 0
    attention += (interest - attention) * (1 - exp(-dt * 13))
    let toward = atan2(sin(bearing - yaw), cos(bearing - yaw))
    let headLead = tracking ? delta : (abs(toward) < 2.3 ? toward * attention : delta)
    glance += (tanh(1.45 * headLead) - glance) * (1 - exp(-dt * 32))
    pose.glance = Float(glance * (1 - sleepy))
    pose.look = Float(0.34 * tanh(0.94 * headLead) + 0.045 * sway)

    // A difference of two velocity estimates captures acceleration and
    // braking. Apply the response in the pig's own shoulder and nose axes.
    let v = SIMD2<Double>(strideX, strideY) / (dt * s)
    quickVelocity += (v - quickVelocity) * (1 - exp(-dt * 30))
    slowVelocity += (v - slowVelocity) * (1 - exp(-dt * 9))
    let pending = (slowVelocity - quickVelocity) * 0.54
    let impulse = pending / max(1, hypot(pending.x, pending.y))
    shift += (impulse - shift) * (1 - exp(-dt * 17))
    pose.weightX = Float(shift.x * cos(yaw) + shift.y * sin(yaw)) * 0.086
    pose.weightZ = Float(shift.x * sin(yaw) - shift.y * cos(yaw)) * 0.115
    pose.time = Float(clock.truncatingRemainder(dividingBy: Double.pi * 200))
    pose.gait = Float(gait.truncatingRemainder(dividingBy: 2 * Double.pi))
    pose.run = Float(run)
    pose.grip = Float(held)
    pose.nap = Float(sleepy)
    pose.tilt = 0.028 * sin(pose.time * 2.6) + 0.073 * pose.grip - 0.066 * pose.sway
    pose.lift = 0.022 * sin(pose.time * 3.4) + 0.12 * pose.grip - 0.42 * pose.weightZ
    pose.blink = blink(Float(cycle), 2.67) + blink(Float(cycle), 6.78)
    if !tracking && !dragging && action == nil {
      let restTime = idle < 3 ? max(0, idle - (settle - 0.45)) : cycle
      pose.curious(Float(restTime), side: Float(side))
    }
    // A pointer event can interrupt a sniff or blink on any frame.
    // Blend it out with the same timing at 60 Hz and 120 Hz.
    let blend = Float(1 - exp(-dt * 17))
    let maxLookStep = Float(dt * (1.50 + 3.7 * urgent))
    look += max(-maxLookStep, min(maxLookStep, (pose.look - look) * blend))
    tilt += (pose.tilt - tilt) * blend
    lift += (pose.lift - lift) * blend
    lids += (pose.blink - lids) * Float(1 - exp(-dt * 46))
    pose.look = look
    pose.tilt = tilt
    pose.lift = lift
    pose.blink = lids
    pose.earLag = pose.bound * (0.099 * sin(pose.gait - 0.84) + 0.061)
    pose.lift += 0.040 * pose.bound * sin(pose.gait - 3.4) - 0.051 * pose.bound
    pose.nod =
      pose.run
      * (0.029 * pose.walk * sin(pose.gait * 2 - 0.9) - 0.023 * pose.bound * cos(pose.gait + 0.72))
    pose.tilt += pose.walk * pose.run * 0.042 * sin(pose.gait - 0.37)
    if let action { perform(action, age: Float(age), reverse: reverse, pose: &pose) }
    pose.tilt *= 1 - 0.85 * pose.nap
    pose.lift *= 1 - 0.75 * pose.nap
    pose.hop = min(pose.hop, max(0, Float((bounds.maxY - y) / s) * 2.96 - 2.05))
    contact.solve(
      &pose,
      delta: SIMD2<Float>(
        Float(strideX / modelScale), Float(strideY / modelScale)),
      turn: Float(step), dt: Float(dt), enabled: !changed && !clearing && !dragging && action == nil
    )
    return pose
  }
}

extension Pose {
  mutating func curious(_ t: Float, side: Float = 1) {
    // A brief sniff, followed by a head tilt and a soft double blink.
    let perk = smooth(0.54, 0.89, t) * (1 - smooth(1.36, 1.99, t))
    let listen = smooth(4.02, 4.62, t) * (1 - smooth(5.02, 5.51, t))
    tilt += side * (0.137 * perk - 0.124 * listen)
    lift += 0.081 * perk + 0.061 * listen
    look += 0.086 * side * perk
    blink = max(blink, smooth(2.945, 3.014, t) * (1 - smooth(3.047, 3.175, t)) * 0.97)
  }
}
func blink(_ t: Float, _ at: Float) -> Float {
  let a = t - at
  return smooth(-0.091, -0.015, a) * (1 - smooth(0.048, 0.159, a))
}
func perform(_ action: Trick, age t: Float, reverse: Bool = false, pose p: inout Pose) {
  switch action {
  case .feed:
    p.eat = smooth(0.04, 0.20, t) * (1 - smooth(0.94, 1.16, t))
    p.chew = p.eat * sin(t * 20.4)
    p.shortBite =
      0.19 * smooth(0.31, 0.38, t) + 0.26 * smooth(0.61, 0.69, t) + 0.31 * smooth(0.91, 0.98, t)
    p.nod -= 0.024 * p.eat * cos(t * 20.4)
    p.jaw = p.eat * (0.5 + 0.5 * cos(t * 20.4))
    p.blink = max(p.blink, blink(t, 1.12))
    p.happy = smooth(1.09, 1.24, t) * (1 - smooth(1.38, 1.58, t))
    p.lift += p.happy * 0.16
    p.reach = max(0, sin(pi * sat(t / 0.23)))
  case .hop:
    let a = sat((t - 0.065) / 0.436)
    let b = sat((t - 0.513) / 0.2)
    p.hop = 2.91 * a * (1 - a) + 0.48 * b * (1 - b)
    p.compress = 0.26 * blink(t, 0.014) + 0.39 * blink(t, 0.553)
    p.earLag += 0.14 * sin(3 * pi * a) - 0.12 * sin(2 * pi * b)
    p.roll = 0.143 * sin(2 * pi * a)
    p.lift += 0.16 * sin(pi * a)
    p.grip = max(p.grip, 0.7 * sin(pi * a))
    p.happy = sin(pi * sat((t - 0.2) / 0.54))
  case .spin:
    let u = smooth(0, 0.823, t)
    p.yaw += (reverse ? -2 : 2) * pi * u
    p.turn = sin(pi * u)
    p.tilt += 0.17 * p.turn
    // A soft transfer of weight at each half-turn, with zero velocity
    // on contact instead of a cusp as the rear paws exchange support.
    let rise = sin(2 * pi * u)
    p.hop = 0.063 * rise * rise
    p.run = max(p.run, p.turn)
    p.stroke = max(p.stroke, 0.51 * p.turn)
    p.gait += u * 4 * pi
  case .sleep:
    p.blink = max(p.blink, smooth(0, 0.3, t))
  }
}
