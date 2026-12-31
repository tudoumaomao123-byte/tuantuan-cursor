import Foundation
import simd

struct EarBone {
  let side: Float
  let lift: Float
  func point(_ u: Float) -> V {
    let curve = sin(u * pi)
    let x = 0.41 + 0.586 * u + 0.084 * curve
    let y = 0.536 - 0.613 * u + 0.155 * curve + lift * u * u
    let z = 0.263 - 0.036 * u + 0.118 * curve
    return V(x * side, y, z)
  }
}
struct EarVertex {
  var point: V
  var normal: V
  var uv: V
}

struct Fold {
  var columns: Int
  var rows: Int
  var vertices: [EarVertex] = []
  // A single closed, tapered surface. The first rings sit inside the skull.
  // The free end moves more than the fold, which stays attached to the head.
  init(bone: EarBone, rig: Rig, resolution: Int) {
    columns = resolution
    rows = resolution
    func shape(_ angle: Float, _ azimuth: Float) -> (V, V) {
      let u = (1 - cos(angle)) * 0.5
      let k = sin(angle)
      let v = cos(azimuth)
      let w = sin(azimuth)
      let width = k * (0.128 + 0.211 * u) * v
      let thickness = k * (0.121 * w + 0.076 * (1 - v * v) - 0.013 * v * v)
      let arc = V(0.286 + 0.274 * u, 0.448, -0.818)
      let f = arc * width + V(0.82, 0.1, 0.56) * thickness
      return (bone.point(u) + V(f.x * bone.side, f.y, f.z), V(v, u, w))
    }
    vertices.reserveCapacity((rows + 1) * columns)
    for row in 0...rows {
      let r = pi * (0.0001 + 0.9998 * Float(row) / Float(rows))
      for col in 0..<columns {
        let a = (2 * pi * Float(col)) / Float(columns)
        let (p, uv) = shape(r, a)
        let d = shape(r + 0.002, a).0 - shape(r - 0.002, a).0
        let e = shape(r, a + 0.006).0 - shape(r, a - 0.006).0
        let normal = simd_normalize(simd_cross(d, e))
        let tip = rig.faceOrigin + rig.headAxes * p
        vertices.append(EarVertex(point: tip, normal: rig.headAxes * normal, uv: uv))
      }
    }
  }
}
