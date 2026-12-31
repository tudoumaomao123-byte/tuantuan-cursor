import Foundation
import simd

@main struct UnevenCheck {
  static func main() {
    // One continuous gesture, including the old interruption point at 760ms.
    var track = Motion()
    let window = CGRect(x: 0, y: 0, width: 1440, height: 900)
    var previous = 0.0
    for i in 0...210 {
      let t = Double(i) / 120
      if i == 24 || i == 116 { track.scroll(at: t, delta: -9) }
      let pose = track.update(
        CGPoint(x: 600, y: 450), bounds: window, size: 66, time: t, nap: false, shake: false)
      if i > 0 {
        let turn = Double(pose.yaw) - previous
        precondition(abs(atan2(sin(turn), cos(turn))) < 0.110)
      }
      previous = Double(pose.yaw)
    }
    print("OK wheel: no spin restart during landing")
    let bounds = CGRect(x: -5000, y: 0, width: 10000, height: 920)
    var pig = Companion()
    var anchor = 0.0
    var maxRipple = 0.0
    var before = 0.0
    for i in 0..<440 {
      if i % 17 == 5 || i % 17 == 6 { continue }
      let t = Double(i) / 120
      _ = pig.update(
        CGPoint(x: -310 - t * 540, y: 432), bounds: bounds, size: 66, time: t, nap: true,
        shake: false)
      if i > 120 { maxRipple = max(maxRipple, abs((anchor - pig.x) / (t - before) / 540 - 1)) }
      anchor = pig.x
      before = t
    }
    print("Delayed callback speed error", maxRipple)
    precondition(maxRipple < 0.02)
    for hz in [60, 120] {
      for source in [60, 85, 125] {
        var rms = [Double]()
        var delay = [Double]()
        var stop = [Double]()
        for rate in [90.0, 240, 550, 950] {
          var pig = Companion()
          var velocities = [Double]()
          var distances = [Double]()
          for i in 0..<(hz * 4) {
            let t = Double(i) / Double(hz)
            let sampled = floor((t + 0.00001) * Double(source)) / Double(source)
            let p = CGPoint(x: -310 - (sampled * rate).rounded(), y: 480)
            let was = pig.x
            _ = pig.update(p, bounds: bounds, size: 66, time: t, nap: false, shake: false)
            if t > 1 {
              velocities.append((was - pig.x) * Double(hz))
              distances.append(abs(pig.x - p.x))
            }
          }
          rms.append(
            sqrt(velocities.map { pow($0 / rate - 1, 2) }.reduce(0, +) / Double(velocities.count))
              * 100)
          delay.append(distances.reduce(0, +) / Double(distances.count))
          stop.append(Double(velocities.filter { $0 < rate * 0.5 }.count))
        }
        precondition(rms.allSatisfy { $0 < 2.1 } && stop.allSatisfy { $0 == 0 })
        print(
          hz, source, "velocity rms %", rms.map { String(format: "%.2f", $0) }, "lag pt",
          delay.map { Int($0) }, "slow frames", stop.map { Int($0) })
      }
    }
  }
}
