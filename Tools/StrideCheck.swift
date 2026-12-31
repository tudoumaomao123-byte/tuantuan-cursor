import Foundation

@main struct Test {
  static func main() {
    for hz in [60, 120] {
      let s = 66.0
      var m = Motion()
      var py = 0.0
      var vy = 0.0
      var peak = 0.0
      var accel = 0.0
      var sq = 0.0
      for i in 0...hz * 6 {
        let t = Double(i) / Double(hz)
        let p = m.update(
          CGPoint(x: -1000 - 4.5 * s * t, y: 460),
          bounds: CGRect(x: -5000, y: 0, width: 10000, height: 900), size: s, time: t, nap: false,
          shake: false)
        let rig = Rig(p, Coat.all[0])
        let y = Double(rig.faceOrigin.y) * s * 1.34 / 3.96
        let v = y - py
        if i > hz * 2 {
          peak = max(peak, abs(v))
          accel = max(accel, abs(v - vy))
          sq += (v - vy) * (v - vy)
        }
        vy = v
        py = y
      }
      // Per-frame head motion at 4.5 body lengths per second, body size 66 pt.
      precondition(peak < 54.0 / Double(hz))
      precondition(accel < 1600.0 / Double(hz * hz))
      print(
        hz, "Hz peak head shift", peak, "pt/frame, peak and RMS second differences", accel,
        sqrt(sq / Double(hz * 4)))
    }
  }
}
