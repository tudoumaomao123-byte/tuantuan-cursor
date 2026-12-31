import AppKit
import simd

@main struct Study {
  static func main() {
    let bounds = CGRect(x: -20000, y: -600, width: 40000, height: 1200)
    let s = 95.0
    let speeds = [0.78, 4.5]
    for hz in [60, 120] {
      for speed in [0.09, 0.45, 0.78, 1.20, 2.4, 3.3, 4.5, 6.7] {
        var motion = Motion()
        var p = Pose()
        var peaks = 0
        var fly = 0
        var feet = 0
        var ground = 0
        var contacts = 0
        var avg = 0.0
        var err = 0.0
        var maxHeight: Float = 0
        var span: Float = 0
        for i in 0...(hz * 4) {
          let t = Double(i) / Double(hz)
          let last = p
          let x = motion.x
          p = motion.update(
            CGPoint(x: (-5000) - s * speed * t, y: 180), bounds: bounds, size: s, time: t,
            nap: false, shake: false)
          if i <= hz { continue }
          if p.gait < last.gait { peaks += 1 }
          var count = 0
          for l: Float in [-1, 1] {
            for f: Float in [-1, 1] {
              let a = p.paw(l, f)
              let b = last.paw(l, f)
              let k = a.index + 1
              if a.swing < 0.0001 {
                count += 1
                if b.swing < 0.0001 {
                  contacts += 1
                  let shift =
                    Double(a.position.y + p.foothold[k] - b.position.y - last.foothold[k]) * s
                    * 1.34 / 3.96
                  err += abs(motion.x - x - shift)
                }
              }
            }
          }
          maxHeight = max(maxHeight, p.airborne)
          span = max(span, p.stroke)
          if count == 0 { fly += 1 }
          if count == 4 { feet += 1 }
          if count > 0 { ground += 1 }
          avg += Double(count)
        }
        let slip = err * Double(hz) / Double(max(1, contacts))
        let info = String(
          format:
            "%d Hz %.2f lengths/s, %.1f Hz, %.2f feet grounded, %.1f%% off ground, %.3f pt/s slip, stroke %.2f",
          hz, speed, Double(peaks) / 3, avg / Double(3 * hz), Double(fly) * 100 / Double(3 * hz),
          slip, span)
        FileHandle.standardError.write(Data((info + "\n").utf8))
        if speed < 1.21 { precondition(fly == 0 && avg / Double(3 * hz) > 2.13 && p.bound < 0.02) }
        if speed == 4.5 {
          precondition(fly > hz / 3 && maxHeight > 0.81 && p.bound > 0.98 && slip < 0.45)
        }
      }
    }
    if !CommandLine.arguments.contains("--render") { return }
    let c = context(1200, 1460)
    let r = Renderer(784)
    let ground = [905.0, 218.0]
    var state = [Motion(), Motion()]
    let slow = CommandLine.arguments.contains("--slow")
    let hz = slow ? 180.0 : 60.0
    for j in -Int(hz)...359 {
      let time = Double(j) / hz
      if j >= 0 {
        c.setFillColor(CGColor(red: 0.83, green: 0.927, blue: 0.976, alpha: 1))
        c.fill(CGRect(x: 0, y: 0, width: 1200, height: 1460))
      }
      for i in 0...1 {
        let p = state[i].update(
          CGPoint(x: (-5000) - time * speeds[i] * s, y: 180), bounds: bounds, size: s,
          time: time + 1.0, nap: false, shake: false)
        if j < 0 { continue }
        let y = ground[i]
        func label(_ txt: String, _ x: Double, _ y: Double, _ size: Double, _ color: NSColor) {
          let a = NSAttributedString(
            string: txt,
            attributes: [
              .font: NSFont.systemFont(ofSize: size, weight: .bold), .foregroundColor: color,
            ])
          let l = CTLineCreateWithAttributedString(a)
          c.textMatrix = .identity
          c.textPosition = CGPoint(x: x, y: y)
          CTLineDraw(l, c)
        }
        label(
          i == 0 ? "慢走" : "快跑", 74, y + 409, 59,
          NSColor(srgbRed: 0.23, green: 0.15, blue: 0.09, alpha: 1))
        label(
          i == 0 ? "四脚轮流迈步" : "后腿蹬地，前爪先落", 74, y + 343, 34,
          NSColor(srgbRed: 0.41, green: 0.32, blue: 0.23, alpha: 1))
        c.setFillColor(CGColor(red: 0.82, green: 0.90, blue: 0.705, alpha: 1))
        c.fill(CGRect(x: 0, y: y - 175, width: 1200, height: 195))
        if i == 0 { label(slow ? "1/3 ×" : "1 ×", 991, y + 421, 32, NSColor.darkGray) }
        let distance = ((-5000) - state[i].x) / s * 784 / 1.34
        for k in -1...8 {
          let xx = Double(k) * 174 + distance.truncatingRemainder(dividingBy: 174)
          let yy = y - 66
          c.setFillColor(CGColor(red: 0.52, green: 0.68, blue: 0.355, alpha: 0.55))
          c.fillEllipse(in: CGRect(x: xx, y: yy, width: 19, height: 9))
        }
        draw(c, r, p, Coat.all[0], 662, y, 784)
      }
      if j < 0 { continue }
      FileHandle.standardOutput.write(
        Data(bytesNoCopy: c.data!, count: c.bytesPerRow * 1460, deallocator: .none))
    }
  }
}
