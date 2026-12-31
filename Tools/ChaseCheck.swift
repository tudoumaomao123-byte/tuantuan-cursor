import Foundation

// Check the production desktop path, not an isolated pose or a fixed-offset proxy.
// Each test travels several body lengths before sampling at a constant speed.
@main struct ChaseCheck {
  static func main() {
    let box = CGRect(x: -11000, y: -11000, width: 22000, height: 22000)
    var cases = 0
    var wrong = 0
    var behind = 0
    var largestError = 0.0
    var smallestDot = 1.0
    var maxLate = 0.0
    var gapAfterRest = 100.0
    for hz in [60, 120] {
      for s in [38.0, 66, 108, 112] {
        for i in 0..<16 {
          let theta = Double(i) * Double.pi / 8
          let dx = cos(theta)
          let dy = sin(theta)
          for speed in [90.0, 240, 550, 950] {
            var pet = Companion()
            var old = CGPoint.zero
            let span = max(2.0, 6.0 * s / speed)
            var reversed = false
            for k in 0...Int((2 * span + 1.0) * Double(hz)) {
              let t = Double(k) / Double(hz)
              let elapsed = min(span, t) - min(span, max(0, t - span))
              let p = CGPoint(x: -2700 + speed * elapsed * dx, y: 1500 + speed * elapsed * dy)
              let pose = pet.update(p, bounds: box, size: s, time: t, nap: true, shake: false)
              let vx = (pet.x - old.x) * Double(hz)
              let vy = (pet.y - old.y) * Double(hz)
              let rx = p.x - pet.x
              let ry = p.y - pet.y - 0.343 * s
              let v = hypot(vx, vy)
              if k > 0 && v > 3 {
                let cosAngle = (vx * sin(Double(pose.yaw)) - vy * cos(Double(pose.yaw))) / v
                smallestDot = min(smallestDot, cosAngle)
                if cosAngle < 0.0 { wrong += 1 }
              }
              if t > span && !reversed && vx * dx + vy * dy < -0.25 * speed {
                reversed = true
                maxLate = max(maxLate, t - span)
              }
              if (t > span - 0.34 && t < span - 0.05)
                || (t > 2 * span - 0.34 && t < 2 * span - 0.05)
              {
                let sign = t < span ? 1.0 : -1.0
                if sign * (dx * rx + dy * ry) <= 0.0 { behind += 1 }
                largestError = max(largestError, abs((vx * dx + vy * dy) * sign / speed - 1))
              }
              if t > 2 * span + 0.70 { gapAfterRest = min(gapAfterRest, hypot(rx, ry) / s) }
              old = pet.position
            }
            precondition(reversed)
            cases += 1
          }
        }
      }
    }
    print(
      "Chase", cases, "backward frames", wrong, "minimum heading dot", smallestDot,
      "mouse behind in cruise", behind, "largest cruise speed error", largestError,
      "reverse onset max", maxLate, "rest gap in body lengths", gapAfterRest)
    precondition(
      wrong == 0 && behind == 0 && smallestDot > 0.95 && largestError < 0.035 && gapAfterRest > 0.59
    )
  }
}
