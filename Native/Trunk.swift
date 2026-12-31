import Foundation
import simd

// Four moving volumes describe the rump, shoulders, crown and cheeks. Their
// distance fields share one zero surface instead of cutting a seam at the neck.
private typealias Q = SIMD4<Float>
private struct Field {
  let value: Float
  let weights: Q
  @inline(__always) init(_ q: Q) {
    let ha = sat(0.5 + (q.y - q.x) * (0.5 / 0.176))
    let hb = sat(0.5 + (q.w - q.z) * (0.5 / 0.127))
    let body = q.y + ha * (q.x - q.y - 0.176 * (1 - ha))
    let head = q.w + hb * (q.z - q.w - 0.127 * (1 - hb))
    let h = sat(0.5 + (head - body) * (0.5 / 0.313))
    value = head + h * (body - head - 0.313 * (1 - h))
    weights = Q(ha * h, (1 - ha) * h, hb * (1 - h), (1 - hb) * (1 - h))
  }
}
struct Trunk {
  private let xx, xy, xz, yy, yz, zz, sx, sy, sz, c: Q
  init(_ parts: [Part]) {
    // Evaluate four quadratic forms together. Coefficients only change
    // when a joint moves, so no per-pixel matrix inversions are needed.
    var xx = Q.zero
    var xy = Q.zero
    var xz = Q.zero
    var yy = Q.zero
    var yz = Q.zero
    var zz = Q.zero
    var sx = Q.zero
    var sy = Q.zero
    var sz = Q.zero
    var c = Q.zero
    for i in 0..<4 {
      let b = parts[i]
      let inv = M(diagonal: 1 / b.radius) * b.axes.transpose
      let m = inv.transpose * inv * (0.5 * simd_reduce_min(b.radius))
      let d = -(m * b.center)
      xx[i] = m[0, 0]
      xy[i] = m[0, 1]
      xz[i] = m[0, 2]
      yy[i] = m[1, 1]
      yz[i] = m[1, 2]
      zz[i] = m[2, 2]
      sx[i] = d.x
      sy[i] = d.y
      sz[i] = d.z
      c[i] = -simd_dot(b.center, d) - 0.5 * simd_reduce_min(b.radius)
    }
    self.xx = xx
    self.xy = xy
    self.xz = xz
    self.yy = yy
    self.yz = yz
    self.zz = zz
    self.sx = sx
    self.sy = sy
    self.sz = sz
    self.c = c
  }
  func raster(_ n: Int, _ scale: Float, _ output: inout [Sample]) {
    let inv = 1 / zz
    for y in 0..<n {
      let v = (Float(n) * 0.69 - Float(y) - 0.5) / scale
      let ay = yy * v + sy
      let r = xy * v + sx
      let s = yz * v + sz
      let t = (ay + sy) * v + c
      for x in 0..<n {
        let u = (Float(x) + 0.5 - Float(n) * 0.5) / scale
        let b = xz * u + s
        let d = (xx * u + r * 2) * u + t
        let mid = -b * inv
        let gap = d + mid * b
        if simd_reduce_min(gap) > 0.121 { continue }
        // Start on the camera side of the smooth hull. Follow its
        // analytic derivative to the front surface at this pixel.
        let top = mid + simd_max(Q.zero, (0.123 - gap) * inv).squareRoot()
        var z = simd_reduce_max(top.replacing(with: Q(repeating: -10), where: gap .> 0.123))
        let start = z
        for _ in 0..<11 {
          let slope = zz * z + b
          let field = Field((slope + b) * z + d)
          let w = field.weights
          let nz = simd_dot(slope, w)
          if nz < 0 || z < -3 { break }
          if abs(field.value) < 0.00013 {
            let nx = simd_dot(xx * u + r + xz * z, w)
            let ny = simd_dot(xy * u + ay + yz * z, w)
            let normal = simd_normalize(V(nx, ny, nz))
            let h = w.z + w.w
            output[y * n + x] = Sample(
              z: z, normal: normal, local: V(h, 0, 0), index: h > 0.5 ? 2 : 0)
            break
          }
          z -= min(0.233, field.value / max(0.01, 2 * nz))
        }
        // A tangent to the cheek may be in front of a second visible
        // surface. Bracket the rear hit rather than leaving a pinhole.
        if output[y * n + x].index < 0 && simd_reduce_min(gap) <= 0 {
          let far = mid + simd_max(Q.zero, -gap * inv).squareRoot()
          var lo = simd_reduce_max(far.replacing(with: Q(repeating: -10), where: gap .> 0))
          var hi = start
          for _ in 0..<12 {
            let center = (lo + hi) * 0.5
            if Field((zz * center + b * 2) * center + d).value > 0 {
              hi = center
            } else {
              lo = center
            }
          }
          let w = Field((zz * lo + b * 2) * lo + d).weights
          let norm = V(
            simd_dot(xx * u + r + xz * lo, w), simd_dot(xy * u + ay + yz * lo, w),
            simd_dot(zz * lo + b, w))
          let h = w.z + w.w
          output[y * n + x] = Sample(
            z: lo, normal: simd_normalize(norm), local: V(h, 0, 0), index: h > 0.5 ? 2 : 0)
        }
      }
    }
  }
}
