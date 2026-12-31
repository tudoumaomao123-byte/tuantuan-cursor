import Foundation
import simd

typealias V = SIMD3<Float>
typealias M = simd_float3x3
let pi = Float.pi
@inline(__always) func sat(_ a: Float) -> Float { min(1, max(0, a)) }
@inline(__always) func mix(_ a: V, _ b: V, _ u: Float) -> V { a + (b - a) * u }
@inline(__always) func smooth(_ a: Float, _ b: Float, _ x: Float) -> Float {
  let u = sat((x - a) / (b - a))
  return u * u * (3 - 2 * u)
}
func rgb(_ h: Int) -> V { V(Float(h >> 16 & 255), Float(h >> 8 & 255), Float(h & 255)) }
let milk = rgb(0xfff6ed)
let cocoa = rgb(0x503f39)
let black = rgb(0x372c2e)
let caramel = rgb(0xd8884a)
let toast = rgb(0x925134)
let blush = rgb(0xea9e8a)

struct Coat: Identifiable {
  enum Mark { case point, solid, tricolor, dutch, crest, speckle, blaze, silver, tan, patch }
  let name: String, kind: String
  let base: V, marking: V, ear: V, feet: V
  let style: Mark
  let tuft: Float
  let length: Float
  var id: String { name }
  init(
    _ name: String, _ kind: String, _ base: V, _ style: Mark = .solid,
    _ marking: V = milk, _ ear: V = blush, _ feet: V = blush, tuft: Float = 0, length: Float = 1
  ) {
    self.name = name
    self.kind = kind
    self.base = base
    self.style = style
    self.marking = marking
    self.ear = ear
    self.feet = feet
    self.tuft = tuft
    self.length = length
  }
  static let all: [Coat] = [
    Coat("糯米", "白底黑鼻美加", rgb(0xfff8f1), .point, rgb(0x443630), rgb(0x493b37), cocoa),
    Coat("栗子", "棕身黑嘴美加", rgb(0xc78755), .point, rgb(0x37292a), rgb(0x41312e), cocoa),
    Coat("布丁", "三花短顺", milk, .tricolor, rgb(0xe9ae70), rgb(0x91593d)),
    Coat("奶盖", "奶油加州", rgb(0xffe4bc), .point, rgb(0x835842), rgb(0x865c47), cocoa),
    Coat("饭团", "黑白道奇", milk, .dutch, rgb(0x494044), rgb(0x372d31), rgb(0xe9a794)),
    Coat("棉花", "奶油泰迪", rgb(0xffebd5), .solid, milk, rgb(0xecac99), blush, tuft: 0.27, length: 1.6),
    Coat(
      "燕麦", "燕麦白花", rgb(0xfffaf3), .blaze, rgb(0xd9b797), rgb(0xb28264), blush, tuft: 0.13,
      length: 1.45),
    Coat("可可", "巧克力白冠", rgb(0x98644f), .crest, milk, rgb(0x69483d)),
    Coat("蜂蜜", "金色英冠", rgb(0xeab069), .crest, rgb(0xffd394), rgb(0xb57850)),
    Coat("年糕", "橘白短顺", milk, .blaze, rgb(0xf4a360), rgb(0xd17e52)),
    Coat("芝麻", "斑点短顺", rgb(0xfffaf2), .speckle, rgb(0x544948), rgb(0x493c3b)),
    Coat("琥珀", "红棕缎毛", rgb(0xc9764d), .solid, milk, rgb(0x995136)),
    Coat(
      "花卷", "三花短逆", rgb(0xfff7eb), .tricolor, rgb(0xd78854), rgb(0x784931), blush, tuft: 0.31,
      length: 1.55),
    Coat(
      "松塔", "棕白短逆", rgb(0xfff4df), .blaze, rgb(0xab704a), rgb(0x825139), blush, tuft: 0.32,
      length: 1.8),
    Coat("麦芽", "浅金泰迪", rgb(0xffd79e), .solid, milk, rgb(0xd98b67), blush, tuft: 0.2, length: 1.6),
    Coat(
      "灰豆", "烟灰泰迪", rgb(0xb5a7a0), .silver, rgb(0xfff4eb), rgb(0x806d66), blush, tuft: 0.25,
      length: 1.6),
    Coat("山楂", "赤白道奇", milk, .dutch, rgb(0xc66a45), rgb(0x9c4c31)),
    Coat("银杏", "银灰短顺", rgb(0xb9bac5), .silver, rgb(0xfffcf7), rgb(0x7a6e73)),
    Coat("雪饼", "黑白花", rgb(0xfffaf4), .patch, rgb(0x40393a), rgb(0x382f31)),
    Coat("黑糖", "黑褐短顺", rgb(0x463537), .tan, rgb(0xd79c6b), rgb(0x362929), rgb(0xac6745)),
    Coat("芋圆", "丁香灰短顺", rgb(0xd3bdc3), .solid, milk, rgb(0xab7c80)),
    Coat("冰糕", "喜马拉雅", rgb(0xfffefa), .point, rgb(0x9d8073), rgb(0x856964), cocoa),
    Coat("芝士", "金白长毛", milk, .blaze, rgb(0xffd798), rgb(0xdba272), blush, tuft: 0.32, length: 2.65),
    Coat("桃酥", "焦糖长毛", rgb(0xe59c64), .solid, milk, rgb(0xb1714b), blush, tuft: 0.38, length: 2.65),
    Coat("摩卡", "巧克力长顺", rgb(0xfff5e8), .blaze, rgb(0x8b5947), rgb(0x633f34), blush, length: 2.8),
    Coat("泡芙", "奶白长顺", rgb(0xfff8eb), .solid, milk, rgb(0xf2b3a1), blush, length: 2.8),
    Coat("松饼", "金棕冠毛", rgb(0xd5985e), .crest, rgb(0xffefd1), rgb(0x9b5a36), blush, length: 2.45),
  ]

  // Keep markings in local face and trunk coordinates. The eyes, nose,
  // belly and shoulder line serve as landmarks, so spots cannot wander
  // across a cheek or end up as a dark stripe through the mouth.
  @inline(__always) func fur(_ p: V, face: Bool, grain: Float) -> V {
    let x = abs(p.x)
    let y = p.y
    let z = p.z
    let front = face ? smooth(0.20, 0.56, z) : 0
    let chin = face ? smooth(0.08, -0.52, y) : smooth(0.89, 0.22, y)
    let r = x * x + (y + 0.145) * (y + 0.145) * 1.18
    let muzzle = smooth(0.195, 0.079, r + grain * 0.025) * front
    let down = max(chin, muzzle)
    let fuzz = grain * 0.033
    var color = base
    switch style {
    case .point:
      color = mix(mix(base, milk, 0.14 * chin), marking, muzzle)
    case .solid:
      color = mix(base, milk, 0.42 * down)
    case .crest:
      let crown: Float =
        face
        ? smooth(0.13, 0.042, x * x + (z - 0.39) * (z - 0.39) + 0.53 * fuzz) * smooth(0.33, 0.6, y)
        : 0
      color = mix(mix(base, milk, 0.38 * down), marking, crown)
    case .dutch, .tricolor, .blaze:
      var pigment = marking
      var mask: Float = 0
      if face {
        let band: Float = style == .blaze ? 0.285 : 0.204
        let shift: Float = style == .tricolor ? 0.064 * sin(y * 4.4) : 0
        let cheek = band - 0.145 * y + 0.28 * smooth(0.17, -0.46, y) + 0.014 * sin(9 * y)
        mask = smooth(cheek - 0.055, cheek + 0.055, abs(p.x + shift) + fuzz) * (1 - muzzle)
        if style == .tricolor && p.x > 0 { pigment = mix(marking, toast, 0.60) }
        if style == .blaze { mask *= 1 - 0.58 * chin }
      } else {
        let saddle = z + 0.11 * sin(p.x * 3.5 + y * 1.7) + fuzz
        mask = smooth(0.08, -0.08, saddle + (style == .dutch ? 0.33 : 0.04))
        if style == .tricolor {
          let patch = smooth(-0.55, -0.78, z + 0.23 * p.x + fuzz)
          pigment = mix(marking, rgb(0x59403a), patch)
        }
        mask *= 1 - 0.56 * chin
      }
      color = mix(base, pigment, mask)
    case .silver:
      color = mix(base, marking, face ? max(0.84 * muzzle, chin) : chin)
    case .tan:
      let brow = (x - 0.42) * (x - 0.42) + (y - 0.336) * (y - 0.336)
      let tan = face ? max(0.90 * down, 0.8 * smooth(0.062, 0.004, brow) * front) : chin
      color = mix(base, marking, tan)
    case .speckle:
      if face {
        // One little cocoa fleck on the crown. Leave the cheeks clean.
        let crown = (p.x + 0.27) * (p.x + 0.27) + (z - 0.30) * (z - 0.30)
        color = mix(
          base, marking, smooth(0.052, 0.018, crown + 0.20 * fuzz) * smooth(0.45, 0.66, y))
      } else {
        let a = (z + 0.22) * (z + 0.22) + 1.25 * (y - 1.1) * (y - 1.1)
        let b = (z + 0.92) * (z + 0.92) + 0.78 * (y - 0.74) * (y - 0.74)
        let c = (z + 0.85) * (z + 0.85) + 0.93 * (y - 1.63) * (y - 1.63)
        let patch = min(a - 0.072, min(b - 0.095, c - 0.127))
        color = mix(base, marking, smooth(0.024, -0.024, patch + 0.41 * fuzz))
      }
    case .patch:
      if face {
        let hood = smooth(0.38, 0.50, x + y * 0.19 - 0.09 * z + fuzz) * smooth(-0.41, 0.08, y)
        color = mix(base, marking, hood * (1 - muzzle))
      } else {
        let saddle = z + 0.52 - 0.33 * (y - 0.91) + 0.21 * p.x + fuzz
        color = mix(base, marking, smooth(0.095, -0.095, saddle) * (1 - 0.72 * chin))
      }
    }
    // Chestnut and charcoal coats still need a soft rim around a dark eye.
    if face && color.x < 177 {
      let d = (x - 0.404) * (x - 0.404) + (y - 0.177) * (y - 0.177)
      let light = 0.28 * smooth(177, 64, color.x) * smooth(0.13, 0.013, d) * front
      color = mix(color, rgb(0xffdbc1), light)
    }
    return color
  }
}
