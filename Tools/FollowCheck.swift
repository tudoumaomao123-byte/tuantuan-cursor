import Foundation

@main struct Trace {
  static func main() {
    for hz in [60, 120] {
      for rate in [15.0, 38, 90, 200, 450, 850] {
        var m = Motion()
        var delay = 0.0
        var reverse = 0.0
        var err = 0.0
        var vel = [Double]()
        var lag = 0.0
        var peak = 0.0
        var startX = 0.0
        var farX = 0.0
        var overshoot = 0.0
        var track = [Double]()
        let box = CGRect(x: -5000, y: 0, width: 10000, height: 950)
        for i in 0...hz * 6 {
          let t = Double(i) / Double(hz)
          let k = min(1.85, max(0, t - 0.65)) - min(1.85, max(0, t - 2.5))
          let x = (-1200.0 - rate * k).rounded()
          let ox = m.x
          let p = m.update(
            CGPoint(x: x, y: 336), bounds: box, size: 66, time: t, nap: false, shake: false)
          let v = (m.x - ox) * Double(hz)
          if t <= 0.65 { startX = m.x }
          if delay == 0 && t > 0.65 && startX - m.x > 1 { delay = t - 0.65 }
          if t <= 2.5 { farX = m.x }
          if t > 2.50 && t <= 4.35 {
            if reverse == 0 && m.x - farX > 1 { reverse = t - 2.5 }
            overshoot = max(overshoot, farX - m.x)
          }
          if t >= 1.25 && t < 2.46 {
            vel.append(-v)
            err = max(err, abs(v + rate))
            lag += abs(x - m.x)
          }
          if t > 2.5 && t < 4.45 { peak = max(peak, v) }
          if t > 2.5 && t < 3.28 && i % (hz / 10) == 0 { track.append(v) }
          precondition(p.yaw.isFinite)
        }
        let rms = sqrt(vel.map { pow($0 - rate, 2) }.reduce(0, +) / Double(vel.count))
        let maxDelay = rate < 20 ? 0.7 : (rate < 45 ? 0.44 : 0.30)
        precondition(delay > 0 && delay < 0.24 && reverse > 0 && reverse < maxDelay)
        precondition(peak / rate < 1.18 && rms / rate < 0.03)
        print(
          String(
            format:
              "%d Hz %3.0f pt/s | 1pt %.0fms | reverse %.0fms | velocity rms %.1f%% | lag %.1f | peak %.2fx | coast %.1f",
            hz, rate, delay * 1000, reverse * 1000, rms / rate * 100, lag / Double(vel.count),
            peak / rate, overshoot), track.map { Int($0) })
      }
    }
  }
}
