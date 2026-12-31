import Foundation

@main struct Verify {
  static func main() {
    setbuf(stdout, nil)
    let screen = CGRect(x: -180, y: 0, width: 1600, height: 990)
    let w = CGRect(x: 0, y: 20, width: 1200, height: 860)
    let field = CGRect(x: 253, y: 119, width: 703, height: 21)
    let box = CGRect(x: 238, y: 61, width: 733, height: 96)
    let c = Composer.resolved(
      id: 14, window: w, field: field, containers: [field, box, w], focused: false)!
    precondition(c.frame == box && c.exact)
    precondition(
      Composer.resolved(
        id: 4, window: w, field: field.offsetBy(dx: 0, dy: 630), containers: [w], focused: true)
        == nil)
    precondition(
      Composer.flipped(CGRect(x: 400, y: 1200, width: 200, height: 70), desktopTop: 990).minY
        == -280)
    for hz in [60, 120] {
      for size in [38.0, 66, 112] {
        var pig = Companion()
        var peak = 0.0
        var air = 0.0
        var at = 0.0
        var statuses = [Companion.Phase]()
        var old = CGPoint.zero
        let point = CGPoint(x: 403, y: 108)
        for i in 0...hz * 6 {
          let t = Double(i) / Double(hz)
          var box = c
          if t >= 2 { box.frame.size.height += 36 }
          let p = t < 0.4 ? CGPoint(x: 215, y: 396) : (t > 4.2 ? CGPoint(x: 650, y: 428) : point)
          let v = pig.update(
            p, bounds: screen, size: size, time: t, nap: true, shake: false, composer: box)
          if pig.phase != statuses.last {
            statuses.append(pig.phase)
            if pig.phase == .perched { at = t }
          }
          if pig.busy && i > 0 {
            if hypot(old.x - pig.x, old.y - pig.y) > size * 0.26 {
              print("excess", t, old, pig.position, pig.phase)
            }
            peak = max(peak, hypot(old.x - pig.x, old.y - pig.y))
          }
          old = pig.position
          air = max(air, Double(v.airLift))
          if t >= 1.82 && t < 2 || t > 2.45 && t <= 4.2 {
            if pig.phase != .perched || abs(pig.y - box.frame.maxY - 0.026 * size) > 0.119 {
              print("wrong", t, pig.position, pig.phase, box.frame.maxY)
            }
            precondition(pig.phase == .perched && abs(pig.y - box.frame.maxY - 0.026 * size) < 0.12)
          }
          precondition(screen.contains(pig.position) && v.yaw.isFinite)
        }
        print(hz, size, "edge", at, "peak", peak, statuses.map { $0.rawValue })
        precondition(air > 0.99 && at < 1.74 && peak < size * 0.26)
        precondition(statuses == [.free, .approach, .springUp, .perched, .springOff, .free])
      }
    }

    for hz in [60, 120] {
      for cutoff in [0.05, 0.14, 0.21, 0.33, 0.44, 0.63] {
        var pig = Companion()
        var jumping: Double?
        var after: Double?
        var last = CGPoint.zero
        var travel = 0.0
        for i in 0...hz * 3 {
          let t = Double(i) / Double(hz)
          let released = t > (jumping ?? 100) + cutoff
          let point = released ? CGPoint(x: 81, y: 406) : CGPoint(x: 385, y: 100)
          let pose = pig.update(
            point, bounds: screen, size: 66, time: t, nap: true, shake: false, composer: c)
          if pig.phase == .springUp && jumping == nil { jumping = t }
          if released && pig.phase == .free && after == nil { after = t }
          if released && pig.busy { travel = max(travel, hypot(last.x - pig.x, last.y - pig.y)) }
          last = pig.position
          precondition(pose.yaw.isFinite && pose.airLift.isFinite)
        }
        precondition(jumping != nil && after != nil)
        let delay = after! - jumping! - cutoff
        print("redirect", hz, cutoff, delay, travel)
        precondition(delay < 0.58 && travel < 13)
      }
      for variant in 0..<5 {
        var pig = Companion()
        var hit = false
        var off = false
        var zzz = false
        var dockX = 0.0
        var turn = 0.0
        let p = CGPoint(x: 560, y: 96)
        for i in 0...hz * 17 {
          let t = Double(i) / Double(hz)
          var mouse = p
          var present = true
          var drag = false
          var geom = c
          switch variant {
          case 0: if t > 0.12 { mouse.y = 420 }
          case 1: drag = true
          case 2: if t > 2.0 { present = false }
          case 3:
            mouse = CGPoint(x: 550, y: 250)
            geom.focused = t > 0.3
          default:
            if i == hz / 10 { pig.click(p, at: t, interval: 0.5, composer: c) }
            if t > 1 && t < 3 { mouse.x += 115 * sin(4 * t) }
            if t > 16 { mouse.x += 38 }
          }
          let pose = pig.update(
            mouse, bounds: screen, size: 66, time: t, nap: true, shake: true, dragging: drag,
            composer: present ? geom : nil)
          if pig.phase == .perched {
            if !hit { dockX = pig.x }
            hit = true
            precondition(abs(dockX - pig.x) < 0.15)
            turn = max(turn, abs(Double(pose.glance)))
          }
          if pose.nap > 0.96 { zzz = true }
          off = off || (hit && pig.phase == .free)
          if variant == 4 && t > 16.4 { precondition(pose.nap < 0.02) }
        }
        if variant < 2 { precondition(!hit) }
        if variant == 2 { precondition(hit && off) }
        if variant == 3 { precondition(hit && !off && zzz) }
        if variant == 4 { precondition(hit && !off && zzz && turn > 0.28) }
      }
    }
    print("OK landing, resizing, departure, midair reversals, dragging, focus, sleep and wake")
  }
}
