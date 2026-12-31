import Accelerate.vImage
import CoreGraphics
import Foundation
import simd

struct Sample {
  var z: Float = -99
  var normal = V.zero
  var local = V.zero
  var index = -1
}
@inline(__always) private func noise(_ seed: Int) -> Float {
  var x = UInt32(truncatingIfNeeded: seed) &* 0x9e37_79b9
  x ^= x >> 16
  x &*= 0x45d9f3b
  x ^= x >> 16
  return Float(x & 0xffff) / 65535 - 0.5
}
final class Renderer {
  let n: Int
  let scale: Float
  var lit = true
  var outline: Float = 0
  private var depth: [Sample]
  private var color: [V]
  private var alpha: [Float]
  private var pixels: [UInt32]
  private var shifted = [UInt32]()
  init(_ pixelsWide: Int) {
    n = pixelsWide
    scale = Float(n) / 3.96
    depth = Array(repeating: Sample(), count: n * n)
    color = Array(repeating: V.zero, count: n * n)
    alpha = Array(repeating: 0, count: n * n)
    pixels = Array(repeating: 0, count: n * n)
  }
  func project(_ p: V) -> CGPoint {
    CGPoint(x: Double(n) / 2 + Double(p.x * scale), y: Double(n) * 0.69 - Double(p.y * scale))
  }
  // Intersect only the screen rectangle of each oriented ellipsoid. All materials
  // share the same depth field, so far ears and feet disappear behind the torso.
  private func splat(_ index: Int, _ parts: [Part], _ pose: Pose) {
    let b = parts[index]
    let world = b.axes * M(diagonal: b.radius)
    let t = world.transpose
    let r = simd_length(t.columns.0)
    let h = simd_length(t.columns.1)
    let cx = Float(n) * 0.5 + b.center.x * scale
    let cy = Float(n) * 0.69 - b.center.y * scale
    let x0 = max(0, Int(cx - r * scale))
    let x1 = min(n, Int(cx + r * scale) + 1)
    let y0 = max(0, Int(cy - h * scale))
    let y1 = min(n, Int(cy + h * scale) + 1)
    if x0 >= x1 || y0 >= y1 { return }
    let inv = M(diagonal: 1 / b.radius) * b.axes.transpose
    let dz = inv.columns.2
    let invZ = 1 / simd_length_squared(dz)
    let dx = inv.columns.0 / scale
    let dy = inv.columns.1 / scale
    let soft = b.surface == .fur || b.surface == .face || b.surface == .ear
    for y in y0..<y1 {
      let row = dy * (cy - Float(y) - 0.5)
      for x in x0..<x1 {
        let d = row + dx * (Float(x) + 0.5 - cx)
        let mid = -simd_dot(d, dz) * invZ
        let sq = (1 - simd_length_squared(d)) * invZ + mid * mid
        if sq < 0 { continue }
        let z = mid + sqrt(sq)
        let i = y * n + x
        let near = z + b.center.z
        let diff = near - depth[i].z
        if diff < (soft ? -0.26 : 0) { continue }
        let local = d + dz * z
        if b.surface == .eye {
          let closure = max(pose.nap, pose.blink)
          let middle = (0.162 - 0.372 * local.x * local.x) * closure * (1 - 2 * pose.nap)
          let gap = (1 - closure) * sqrt(max(0, 1 - local.x * local.x))
          if abs(local.y - middle) > gap { continue }
        }
        var normal = simd_normalize(inv.transpose * local)
        if soft && abs(diff) < 0.26 && depth[i].index >= 0 {
          let other = parts[depth[i].index].surface
          if (other == .face || other == .fur) && b.surface != .ear
            || (other == .ear && b.surface == .ear)
          {
            let radius: Float = other == .ear ? 0.08 : 0.26
            normal = simd_normalize(mix(depth[i].normal, normal, smooth(-radius, radius, diff)))
            if diff < 0 {
              depth[i].normal = normal
              continue
            }
          }
        }
        if diff >= 0 { depth[i] = Sample(z: near, normal: normal, local: local, index: index) }
      }
    }
  }

  private func ear(_ mesh: Fold, _ id: Int) {
    let v = mesh.vertices
    for row in 0..<mesh.rows {
      for col in 0..<mesh.columns {
        let a = row * mesh.columns + col
        let b = row * mesh.columns + (col + 1) % mesh.columns
        let c = a + mesh.columns
        let d = b + mesh.columns
        triangle(v[a], v[b], v[c], id)
        triangle(v[c], v[b], v[d], id)
      }
    }
  }
  private func triangle(_ a: EarVertex, _ b: EarVertex, _ c: EarVertex, _ id: Int) {
    let m = SIMD2<Float>(Float(n) * 0.5 - 0.5, Float(n) * 0.69 - 0.5)
    let unit = SIMD2<Float>(scale, -scale)
    let p = SIMD2<Float>(a.point.x, a.point.y) * unit + m
    let q = SIMD2<Float>(b.point.x, b.point.y) * unit + m
    let r = SIMD2<Float>(c.point.x, c.point.y) * unit + m
    let u = q - p
    let v = r - p
    let det = u.x * v.y - v.x * u.y
    if abs(det) < 0.000001 { return }
    let lo = simd_min(p, simd_min(q, r))
    let hi = simd_max(p, simd_max(q, r))
    let x0 = max(0, Int(ceil(lo.x)))
    let x1 = min(n - 1, Int(hi.x))
    let y0 = max(0, Int(ceil(lo.y)))
    let y1 = min(n - 1, Int(hi.y))
    if x0 > x1 || y0 > y1 { return }
    for y in y0...y1 {
      for x in x0...x1 {
        let t = SIMD2<Float>(Float(x), Float(y)) - p
        let j = (t.x * v.y - t.y * v.x) / det
        let k = (t.y * u.x - t.x * u.y) / det
        let i = 1 - j - k
        if min(i, min(j, k)) < -0.0002 { continue }
        let z = i * a.point.z + j * b.point.z + k * c.point.z
        let at = y * n + x
        if z <= depth[at].z { continue }
        var normal = simd_normalize(a.normal * i + b.normal * j + c.normal * k)
        if normal.z < 0 { normal = -normal }
        depth[at] = Sample(z: z, normal: normal, local: a.uv * i + b.uv * j + c.uv * k, index: id)
      }
    }
  }

  private func shade(_ rig: Rig) {
    let light = simd_normalize(V(-0.45, 0.73, 0.62))
    for i in depth.indices where depth[i].index >= 0 {
      let s = depth[i]
      let b = rig.parts[s.index]
      let nor = s.normal
      let grain = noise(i)
      let dot = simd_dot(light, nor)
      let x = Float(i % n) + 0.5 - Float(n) * 0.5
      let y = Float(n) * 0.69 - Float(i / n) - 0.5
      let p = V(x / scale, y / scale, s.z)
      let f = rig.headAxes.transpose * (p - rig.faceOrigin)
      var rgb0 = b.color
      var mat: Float = 0.731 + 0.195 * dot + 0.115 * nor.z
      var shine: Float = max(0, dot) * 6
      switch b.surface {
      case .face, .fur:
        let face = b.surface == .face
        let m = face ? f : rig.axes.transpose * (p - rig.origin)
        rgb0 = rig.coat.fur(m, face: face, grain: grain)
        if s.index < 4 && s.local.x > 0 && s.local.x < 1 {
          let rear = rig.axes.transpose * (p - rig.origin)
          let a = rig.coat.fur(rear, face: false, grain: grain)
          let b = rig.coat.fur(f, face: true, grain: grain)
          rgb0 = mix(a, b, smooth(0.16, 0.84, s.local.x + 0.07 * grain))
        }
        let floor = smooth(0.47, -0.075, p.y + 0.23 * s.z - rig.pose.hop)
        mat += 0.062 + 0.016 * grain - 0.12 * floor
        shine += max(0, 1 - nor.z) * 12
        if face || s.index < 4 {
          let u = abs(f.x) - 0.401
          let v = f.y - 0.174
          let eyeShadow = smooth(0.042, 0.016, u * u + 0.68 * v * v) * smooth(0.31, 0.62, f.z)
          let under =
            smooth(0.17, 0.02, pow(abs(f.x) - 0.76, 2) + pow(f.y - 0.24, 2))
            * smooth(0.0, 0.24, f.z)
          let mask: Float = s.index < 4 ? smooth(0.025, 0.88, s.local.x) : 1
          let cheek = pow((abs(f.x) - 0.535) / 0.245, 2) + pow((f.y + 0.068) / 0.147, 2)
          let warm = smooth(1.3, 0.02, cheek) * smooth(0.31, 0.6, f.z)
          rgb0 = mix(rgb0, V(255, 159, 144), 0.232 * warm * mask)
          mat -=
            mask * (0.20 * eyeShadow * (1 - max(rig.pose.blink, rig.pose.nap)) + 0.285 * under)
        }
        if s.index < 4 {
          let h = s.local.x
          mat -= 0.052 * h * (1 - h) * 4 * smooth(0.27, -0.44, f.y)
          let jaw = smooth(0.0, 0.42, f.z) * smooth(-0.14, -0.48, f.y)
          mat -= jaw * 0.063 * smooth(0.42, 0.09, abs(f.y + 0.72) + 0.29 * abs(f.x))
        }
      case .ear:
        let u = s.local.y
        rgb0 = mix(
          rig.coat.fur(f, face: true, grain: grain), rgb0,
          0.31 + 0.69 * smooth(0.17, 0.46, u + 0.112 * grain))
        mat += 0.095 * grain - 0.109 * smooth(0.35, 0.99, u)
        let edge = smooth(0.77, 0.985, abs(s.local.x))
        rgb0 +=
          V(25, 14, 11) * edge + V(13, 6, 3) * smooth(0.04, 0.34, u) * (1 - smooth(0.54, 0.89, u))
        shine += 5 * smooth(0.5, 0.21, u) + 7 * smooth(0.55, 0.17, abs(s.local.x - 0.63))
      case .eye:
        let q = s.local
        let pupil = q.x - rig.pose.glance * 0.17
        let d = sqrt(pupil * pupil + q.y * q.y)
        let lower = sat(-q.y * 0.87 + 0.25)
        let iris = smooth(0.57, 0.85, d)
        rgb0 = mix(V(17, 12, 16), V(63, 40, 31) + V(52, 39, 28) * lower, iris)
        rgb0 = mix(rgb0, V(45, 30, 27), smooth(0.79, 0.93, d))
        rgb0 = mix(rgb0, V(110, 80, 64), smooth(0.946, 1, d))
        let crescent = smooth(0.087, 0, abs(d - 0.814)) * lower
        rgb0 += V(36, 24, 19) * crescent
        let sky = smooth(0.77, 0.12, simd_length(V(q.x + 0.08, q.y - 0.49, 0)))
        rgb0 += V(27, 29, 37) * sky
        let glint = simd_length(V(q.x + 0.195, q.y - 0.305, 0))
        let little = simd_length(V(q.x - 0.318, q.y + 0.388, 0))
        let key = smooth(0.275, 0.186, glint)
        let sparkle = 0.83 * smooth(0.127, 0.062, little)
        rgb0 = mix(rgb0, V(repeating: 255), max(key, sparkle))
        color[i] = rgb0 * (0.96 + 0.04 * nor.z)
        alpha[i] = 1
        continue
      case .nose: shine += 14 * max(0, dot) + 13 * max(0, nor.y)
      case .paw: mat -= 0.02
      default: break
      }
      let tint = V(1, 0.974, 0.946)
      let shaded =
        rgb0 * mix(tint, V(repeating: 1), sat(2 * mat - 1)) * min(0.989, mat)
        + V(repeating: shine * 0.76)
      color[i] = lit ? shaded : rgb0
      alpha[i] = 1
    }
  }

  // Comb short tapered fibers around the cheeks, down the head and along the flanks.
  private func fibers(_ rig: Rig) {
    // In 4K close-ups, resampling a strand from previously painted fibers
    // carries pigment across the cheek. Read each root from the clean shading.
    let roots = n > 512 ? color : []
    let span = rig.coat.length
    for i in depth.indices where depth[i].index >= 0 {
      let s = depth[i]
      let type = rig.parts[s.index].surface
      if type != .fur && type != .face && type != .ear { continue }
      let z = noise(i &+ 87455)
      if z < -0.266 { continue }
      let x = i % n
      let y = i / n
      let normal = s.normal
      let a: Float = type == .ear ? 0.5 : type == .face ? 0.92 : span
      let jitter = noise(i &+ 3984)
      var flow = normal
      if s.index < 4 {
        let a = rig.headAxes.transpose * normal
        let back = rig.axes * V(0, -0.45 * span, -0.62)
        flow += mix(back, rig.headAxes * V(a.x, -0.44, -0.77), s.local.x)
        flow.x += rig.coat.tuft * sin(Float(y) * 0.34) * (1 - s.local.x)
      } else if type == .fur {
        flow += rig.axes * V(0, -0.45 * span, -0.62)
        flow.x += rig.coat.tuft * sin(Float(y) * 0.34)
      } else if type == .ear {
        flow -= 1.53 * rig.headAxes.columns.1
      } else {
        let f = rig.headAxes.transpose * normal
        flow += rig.headAxes * V(f.x, -0.44, -0.77)
        if rig.coat.style == .crest && f.y > 0.65 {
          flow = rig.headAxes * V(-f.x * 2, 0.77, 0.38 - f.z)
        }
      }
      let direction = SIMD2<Float>(flow.x, -flow.y)
      let vec = direction / max(0.00001, simd_length(direction))
      let count = Int((0.059 + 0.028 * z) * min(245, scale) * a)
      let end = Float(count) * 0.43
      let tone = (roots.isEmpty ? color[i] : roots[i]) + V(repeating: jitter * 38 + z * 9)
      for j in 0..<count {
        let u = Float(j) - end
        let o = u * (z * 0.4 + 0.072)
        let xx = Int(Float(x) + 0.5 + vec.x * u - vec.y * o)
        let yy = Int(Float(y) + 0.5 + vec.y * u + vec.x * o)
        if xx < 0 || yy < 0 || xx >= n || yy >= n { continue }
        let idx = xx + yy * n
        if depth[idx].z > s.z + 0.097 { continue }
        let w = (1 - abs(u) / max(1, Float(count) * 0.64)) * 0.51
        if depth[idx].index < 0 {
          if j < Int(end) { continue }
          color[idx] = tone
          alpha[idx] = max(alpha[idx], w)
        } else if rig.parts[depth[idx].index].surface == type {
          color[idx] = mix(color[idx], tone, w)
        }
      }
    }
  }
  // A 1:1 CGContext draw can quantize a fractional translation to a small
  // set of steps. Resample the premultiplied buffer once at the exact phase.
  // The model is still solved and shaded anew for every presentation.
  private func rasterData(offset: CGPoint) -> CFData {
    if abs(offset.x) + abs(offset.y) > 0.0001 {
      if shifted.count != pixels.count { shifted = Array(repeating: 0, count: pixels.count) }
      let size = vImagePixelCount(n)
      let status = pixels.withUnsafeMutableBytes { src in
        shifted.withUnsafeMutableBytes { dst in
          var source = vImage_Buffer(
            data: src.baseAddress!, height: size, width: size, rowBytes: n * 4)
          var dest = vImage_Buffer(
            data: dst.baseAddress!, height: size, width: size, rowBytes: n * 4)
          var transform = vImage_AffineTransform(
            a: 1, b: 0, c: 0, d: 1, tx: Float(offset.x), ty: Float(offset.y))
          return vImageAffineWarp_ARGB8888(
            &source, &dest, nil, &transform, nil,
            vImage_Flags(kvImageDoNotTile | kvImageEdgeExtend))
        }
      }
      if status == kvImageNoError { return shifted.withUnsafeBytes { Data($0) } as CFData }
    }
    return pixels.withUnsafeBytes { Data($0) } as CFData
  }
  func draw(_ rig: Rig, offset: CGPoint = .zero) -> CGImage {
    depth.withUnsafeMutableBufferPointer { $0.update(repeating: Sample()) }
    alpha.withUnsafeMutableBufferPointer { $0.update(repeating: 0) }
    Trunk(rig.parts).raster(n, scale, &depth)
    for i in 4..<rig.parts.count {
      if let earBone = rig.ears[i] {
        ear(Fold(bone: earBone, rig: rig, resolution: n < 230 ? 12 : 24), i)
      } else {
        splat(i, rig.parts, rig.pose)
      }
    }
    shade(rig)
    if lit { fibers(rig) }
    let stroke = Int((outline * scale).rounded())
    for i in pixels.indices {
      var a = alpha[i]
      var c = color[i]
      if stroke > 0 && a < 1 && i >= n * stroke && i < pixels.count - n * stroke
        && (depth[i + stroke].index >= 0 || depth[i - stroke].index >= 0
          || depth[i + stroke * n].index >= 0 || depth[i - stroke * n].index >= 0)
      {
        c = V(255, 251, 246)
        a = 1
      }
      if a <= 0 {
        pixels[i] = 0
        continue
      }
      let q = simd_clamp(c, V.zero, V(repeating: 255)) * a
      pixels[i] = UInt32(q.x) | (UInt32(q.y) << 8) | (UInt32(q.z) << 16) | (UInt32(255 * a) << 24)
    }
    let data = rasterData(offset: offset)
    return CGImage(
      width: n, height: n, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: n * 4,
      space: CGColorSpace(name: CGColorSpace.sRGB)!,
      bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
      provider: CGDataProvider(data: data)!, decode: nil, shouldInterpolate: true,
      intent: .defaultIntent)!
  }
}
