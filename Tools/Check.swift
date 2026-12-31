import CoreGraphics
import Foundation
import simd

@main struct Check {
  static func main() {
    let area = CGRect(x: 0, y: 0, width: 1440, height: 900)
    let p = CGPoint(x: 462, y: 532)
    var engine = Motion()
    func frame(_ t: Double, _ q: CGPoint, drag: Bool = false) -> Pose {
      engine.update(q, bounds: area, size: 66, time: t, nap: true, shake: true, dragging: drag)
    }
    _ = frame(0, p)
    engine.click(at: 0.15, interval: 0.5)
    check(frame(0.37, p).eat > 0.99)
    engine.click(at: 0.39, interval: 0.5)
    check(frame(0.67, p).hop > 0.61)
    engine.scroll(at: 1.8, delta: 3.0)
    check(frame(2.21, p).turn > 0.94)
    for i in 0..<61 { _ = frame(3 + Double(i) / 60, p, drag: true) }
    check(frame(4.01, p, drag: true).grip > 0.9)
    for i in 0..<830 { _ = frame(4.1 + Double(i) / 60, p) }
    check(frame(18, p).nap > 0.99)
    _ = frame(18.02, .init(x: 492, y: 532))
    let awake = frame(18.09, .init(x: 641, y: 534))
    check(awake.run > 0.5 && awake.nap < 0.32)
    var maxHop: Float = 0
    for i in 0..<50 {
      let pos = CGPoint(x: 460 + 80 * ((i / 3) % 2), y: 532)
      maxHop = max(maxHop, frame(18.1 + Double(i) / 60, pos).hop)
    }
    check(maxHop > 0.6)
    for (j, bounds) in [area, CGRect(x: -1728, y: -320, width: 1728, height: 1117)].enumerated() {
      for i in 0..<500 {
        let t = Double(i) / 60
        let q = CGPoint(
          x: bounds.midX + (bounds.width / 2) * cos(t * 2.1),
          y: bounds.midY + (bounds.height / 2) * sin(t * 3.9))
        let pose = engine.update(
          q, bounds: bounds, size: 112, time: t + 21 + Double(j) * 10, nap: true, shake: true)
        check(bounds.contains(CGPoint(x: engine.x, y: engine.y)))
        check(pose.yaw.isFinite && pose.hop >= 0 && pose.hop < 0.8)
      }
    }
    // Quantize the pointer independently of presentation times. A single
    // point can otherwise look like a 120 pt/s flick on a ProMotion screen.
    for hz in [60, 120] {
      for trace in 0...6 {
        var m = Motion()
        var old = Pose()
        var angleChange = 0.0
        var drift = 0.0
        var gaitVariation = 0.0
        var peakMove = 0.0
        var peakAngle = 0.0
        var peakRun = 0.0
        for i in 0..<(hz * 7) {
          let t = Double(i) / Double(hz)
          var q = CGPoint(x: 540, y: 410)
          switch trace {
          case 0:
            q.x += (t * 5).rounded()
            q.y += (t * 3).rounded()
          case 1:
            q.x += sin(t * 29).rounded()
            q.y += cos(t * 21).rounded()
          case 2: q.x += t.rounded()
          case 3: q.x -= (t * 4).rounded()
          case 4:
            q.x -= (t * 10).rounded()
            q.y += (t * 7).rounded()
          case 5:
            q.x = 3
            q.y += (t * 8).rounded()
          default:
            q.y = 896
            q.x -= (t * 5).rounded()
          }
          let ox = m.x
          let oy = m.y
          let pose = m.update(q, bounds: area, size: 66, time: t, nap: true, shake: true)
          defer { old = pose }
          if i == 0 { continue }
          let d = Double(pose.yaw - old.yaw)
          let turn = abs(atan2(sin(d), cos(d)))
          let step = hypot(m.x - ox, m.y - oy)
          angleChange += turn
          drift += step
          peakAngle = max(peakAngle, turn)
          peakRun = max(peakRun, Double(pose.run))
          gaitVariation += abs(Double(pose.run - old.run))
          if t > 0.5 { peakMove = max(peakMove, step) }
          check(pose.hop == 0 && pose.yaw.isFinite && pose.run.isFinite)
        }
        if trace <= 2 {
          check(angleChange < 0.09 && drift < 2 && peakRun < 0.04)
        } else {
          check(drift > 20 && peakAngle * Double(hz) < 5)
          if trace == 3 {
            check(peakRun < 0.06 && peakMove * Double(hz) < 7 && gaitVariation < 0.3)
          }
          if trace == 4 { check(angleChange < 1.8 && drift > 65) }
        }
      }
      // Sudden jumps approach gradually and settle at leash length. Small
      // sleep bumps are ignored until the accumulated drift is intentional.
      var jump = Motion()
      _ = jump.update(p, bounds: area, size: 66, time: 0, nap: true, shake: true)
      let begin = jump.x
      let end = CGPoint(x: 1250, y: p.y)
      for i in 1...hz {
        let pose = jump.update(
          end, bounds: area, size: 66, time: Double(i) / Double(hz), nap: true, shake: true)
        if i == 1 { check(abs(jump.x - begin) < 100) }
        if i == hz { check(abs(end.x - jump.x - 43.27) < 0.1 && pose.run < 0.01) }
      }
      jump.start(.sleep, at: 1)
      for i in 1...hz {
        let q = CGPoint(x: end.x + Double(3 * i / hz), y: end.y)
        let pose = jump.update(
          q, bounds: area, size: 66, time: 1 + Double(i) / Double(hz), nap: true, shake: true)
        if i == hz { check(pose.nap > 0.98) }
      }
      let wake = CGPoint(x: end.x + 4, y: end.y)
      for i in 1...hz {
        let pose = jump.update(
          wake, bounds: area, size: 66, time: 2 + Double(i) / Double(hz), nap: true, shake: true)
        if i == hz { check(pose.nap < 0.01) }
      }
    }
    print("OK — 60/120 Hz micro-movements, slow diagonals, edges, braking and sleep drift")
    // Moving paws swing towards the nose; ground contact moves in the
    // opposite direction in the local coordinate system of the torso.
    for side: Float in [-1, 1] {
      var first = Pose(yaw: side * pi / 2)
      first.gait = 0.26 * pi
      first.run = 1
      var second = first
      second.gait = 0.74 * pi
      let frameA = Rig(first, Coat.all[0])
      let frameB = Rig(second, Coat.all[0])
      func pawCenters(_ rig: Rig) -> [V] {
        let paws = rig.parts.filter { $0.surface == .paw }
        return [0, 4, 8, 12].map { paws[$0].center }
      }
      let a = pawCenters(frameA)
      let b = pawCenters(frameB)
      for i in 0..<4 {
        let stance = (i == 0 || i == 3)
        let forward = (b[i].x - a[i].x) * side
        check(stance ? forward < -0.15 : forward > 0.15)
      }
    }
    for speed in [30.0, 96.0, 310.0, 960.0] {
      for axis in [CGPoint(x: 1, y: 0), CGPoint(x: 0, y: 1), CGPoint(x: 0.8, y: 0.6)] {
        var trial = Motion()
        let ticks = Int(530 / speed * 60)
        var advancing = 0
        var lastPoint = CGPoint.zero
        for i in 0..<(ticks * 2) {
          let u = Double(i < ticks ? i : 2 * ticks - i) / Double(ticks)
          let q = CGPoint(x: 720 + axis.x * 530 * (u - 0.5), y: 450 + axis.y * 530 * (u - 0.5))
          let ox = trial.x
          let oy = trial.y
          let pose = trial.update(
            q, bounds: area, size: 66, time: Double(i) / 60, nap: true, shake: false)
          let dx = trial.x - ox
          let dy = trial.y - oy
          if i > 0 && hypot(dx, dy) > 0.05 {
            let along = dx * sin(Double(pose.yaw)) - dy * cos(Double(pose.yaw))
            check(along >= -0.00001)
            let errX = Double(q.x) - trial.x
            let errY = Double(q.y) - trial.y - 66.0 * 0.343
            // Within the turn, the dot can be behind the shoulders.
            // Steps must either close on the dot or match its travel
            // while still within one body length.
            let alongside = dx * (q.x - lastPoint.x) + dy * (q.y - lastPoint.y)
            check(dx * errX + dy * errY > 0 || (hypot(errX, errY) < 66 && alongside > 0))
            advancing += 1
          }
          lastPoint = q
        }
        check(advancing > ticks)
      }
    }
    print("OK — foot contact in both directions, 12 slow/fast reversal traces")
    // Check the ground contact speed of the supporting diagonal. The
    // solver must stay within leg reach while shortening contact at a run.
    for hz in [60, 120] {
      for pace in [8.0, 60.0, 140.0] {
        var model = Motion()
        var old = Pose()
        var total = 0.0
        var contacts = 0
        for frame in 0...(4 * hz) {
          let t = Double(frame) / Double(hz)
          let before = model.x
          let now = model.update(
            CGPoint(x: 655 - t * pace, y: 414), bounds: area, size: 66,
            time: t, nap: false, shake: false)
          defer { old = now }
          guard t > 0.8 else { continue }
          for i: Float in [-1, 1] {
            for f: Float in [-1, 1] {
              let a = old.paw(i, f)
              let b = now.paw(i, f)
              let z = b.index + 1
              check(abs(now.foothold[z]) <= 0.181)
              if a.swing < 0.0001 && b.swing < 0.0001 {
                let start = a.position.y + old.foothold[z]
                let end = b.position.y + now.foothold[z]
                total += abs(model.x - before - Double(end - start) * 66 * 1.34 / 3.96)
                contacts += 1
              }
            }
          }
        }
        check(contacts > hz && total * Double(hz) / Double(contacts) < 0.35)
      }
    }
    print("OK — planted paw slip under 0.35 pt/s in six steady walking and running trials")
    // Track the centroid of the rendered silhouette at 4 pt/s. Include
    // rounding of the screen-space window and the fractional inset in
    // both axes. A reversed Y coordinate can otherwise hide in pose tests.
    let fine = Renderer(176)
    let fixed = Rig(Pose(yaw: -1.57), Coat.all[0])
    let samples = 60
    var previous = CGPoint.zero
    for k in 0...samples {
      let q = Double(k) / 30
      let origin = q.rounded()
      let delta = (q - origin) * 2
      let im = fine.draw(fixed, offset: CGPoint(x: delta, y: delta))
      var mass = 0.0
      var sx = 0.0
      var sy = 0.0
      let bytes = im.dataProvider!.data! as Data
      for i in 0..<(im.width * im.height) {
        let a = Double(bytes[i * 4 + 3])
        mass += a
        sx += Double(i % im.width) * a
        sy -= Double(i / im.width) * a
      }
      let center = CGPoint(x: origin + 0.5 * sx / mass, y: origin + 0.5 * sy / mass)
      if k > 0 {
        check((0.002...0.085).contains(center.x - previous.x))
        check((0.002...0.085).contains(center.y - previous.y))
      }
      previous = center
    }
    print("OK — subpixel raster motion at 4 pt/s across both window axes")
    let r = Renderer(126)
    var count = 0
    for coat in Coat.all {
      for i in 0..<36 {
        var pose = Pose(yaw: Float(i) * pi / 18)
        pose.time = Float(i) / 7
        pose.look = 0.26 * sin(pose.time)
        pose.gait = pose.time * 9.52
        pose.run = 0.77
        if i % 2 == 0 { perform(.feed, age: 0.65, pose: &pose) }
        if i % 5 == 0 { perform(.hop, age: 0.28, pose: &pose) }
        if i % 7 == 0 {
          pose.nap = 1
          pose.run = 0
        }
        let rig = Rig(pose, coat)
        check(rig.ears.count == 2 && rig.joints.count == 20)
        for (a, b) in rig.joints {
          check(simd_length(a - b).isFinite && simd_length(a - b) > 0.01)
        }
        let image = r.draw(rig)
        let bytes = image.dataProvider!.data! as Data
        let pt = r.project(rig.parts[1].center)
        let mid = Int(pt.y) * image.bytesPerRow + Int(pt.x) * 4 + 3
        check(bytes[mid] > 128)
        check(bytes[3] == 0 && bytes[bytes.count - 1] == 0)
        count += 1
      }
    }
    print(
      "OK — click, jump, spin, drag, sleep/wake, shake, two display bounds, \(count) renders, \(Coat.all.count) coats"
    )
  }
}
func check(_ success: Bool, line: Int = #line) {
  if !success {
    print("Failed check near line", line)
    exit(1)
  }
}
