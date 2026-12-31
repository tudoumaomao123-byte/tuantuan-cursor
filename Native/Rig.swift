import Foundation
import simd

func rx(_ t: Float) -> M {
  let c = cos(t)
  let s = sin(t)
  return M(V(1, 0, 0), V(0, c, s), V(0, -s, c))
}
func ry(_ t: Float) -> M {
  let c = cos(t)
  let s = sin(t)
  return M(V(c, 0, -s), V(0, 1, 0), V(s, 0, c))
}
func rz(_ t: Float) -> M {
  let c = cos(t)
  let s = sin(t)
  return M(V(c, s, 0), V(-s, c, 0), V(0, 0, 1))
}
let identity = matrix_identity_float3x3

struct Pose {
  var yaw: Float = -0.60, look: Float = 0, tilt: Float = 0, lift: Float = 0
  var gait: Float = 0, run: Float = 0, hop: Float = 0, roll: Float = 0
  var reach: Float = 0, grip: Float = 0, turn: Float = 0
  var blink: Float = 0, nap: Float = 0, eat: Float = 0, chew: Float = 0
  var time: Float = 0, happy: Float = 0, sway: Float = 0
  var weightX: Float = 0, weightZ: Float = 0, pivotStep: Float = 0
  var spine: Float = 0, strideExtra: Float = 0, glance: Float = 0
  // Secondary body compression, ear follow-through and muzzle motion.
  var compress: Float = 0, earLag: Float = 0, nod: Float = 0
  var shortBite: Float = 0, jaw: Float = 0
  var flight: Float = 0
  var airLift: Float = 0, fold: Float = 0
  // A full cycle is one landing of each foot. Values change continuously
  // across the four-beat walk, diagonal trot and paired hind push-off.
  var walk: Float = 0, bound: Float = 0
  var duty: Float = 0.5, stroke: Float = -1
  var airborne: Float {
    guard bound > 0 else { return 0 }
    let cycle = gait / (2 * pi)
    let depart = 0.446 + duty
    let arch = sat((cycle - depart) / max(0.07, 1 - depart))
    let flight = sin(pi * arch)
    return bound * flight * flight
  }
  var foothold = SIMD8<Float>.zero

  // Uncorrected contact and swing targets shared by the IK and stance solvers.
  func paw(_ i: Float, _ f: Float) -> (index: Int, position: SIMD2<Float>, swing: Float) {
    let index = (i > 0 ? 4 : 0) + (f > 0 ? 2 : 0)
    let diagonal: Float = i * f > 0 ? 0 : 0.5
    let pair: Float = f > 0 ? (i > 0 ? 0.0 : 0.066) : (i > 0 ? 0.438 : 0.369)
    let beat = diagonal + (f > 0 ? -0.072 : 0.121) * walk + (pair - diagonal) * bound
    let phase = gait / (2 * pi) - beat
    let cycle = phase - floor(phase)
    let stance = sat(cycle / duty)
    let air = sat((cycle - duty) / (1 - duty))
    let lift = max(0, sin(pi * air))
    let swing = lift * smooth(0, 0.34, lift)
    let stride = cycle < duty ? 1 - 2 * stance : 2 * smooth(0, 1, air) - 1
    let z: Float = f > 0 ? 0.665 : -0.788
    let half = stroke >= 0 ? stroke * 0.5 : 0.32 * (run + strideExtra)
    let arc = 0.17 * stride * pivotStep
    let spread: Float = 0.037 * bound * swing
    // Match fore-aft paw velocity to the planted foot at both ends
    // of a fast swing. The leg folds under the ribcage between contacts.
    let reach = min(0.20, half * (1 - duty) / max(0.001, pi * duty))
    let flick = bound * reach * sin(2 * pi * air)
    let target = SIMD2<Float>(
      i * (0.344 + spread) + z * arc, z + stride * half - i * 0.344 * arc - flick)
    return (index, target, swing)
  }

}
enum Surface { case fur, face, ear, paw, nose, eye, lip, food }
struct Part {
  let center: V, radius: V, axes: M, surface: Surface, color: V
}
// The elbow folds backwards, the rear knee folds forwards. Both segments
// share a pole vector in body coordinates even when the pet turns or jumps.
struct Limb {
  let socket: V
  let bend: V
  let paw: V
  init(socket: V, target: V, front: Bool) {
    self.socket = socket
    paw = target
    let chord = target - socket
    let distance = max(simd_length(chord), 0.001)
    let axis = chord / distance
    let pole = V(socket.x * 0.15, -0.23, front ? -1 : 1)
    let side = pole - axis * simd_dot(axis, pole)
    let reach = max(distance * 0.505, front ? 0.355 : 0.362)
    let off = sqrt(max(0, reach * reach - 0.25 * distance * distance))
    bend = socket + 0.5 * chord + side * (min(off, 0.184) / max(0.0001, simd_length(side)))
  }
}
struct Rig {
  var parts: [Part] = []
  var joints: [(V, V)] = []
  var ears: [Int: EarBone] = [:]
  var faceOrigin = V.zero
  var headAxes = identity
  var origin = V.zero, axes = identity
  let coat: Coat
  let pose: Pose
  // Orthographic view. Y is up and the snout points along local +Z.
  init(_ p: Pose, _ palette: Coat) {
    coat = palette
    pose = p
    let breathe = sin(p.time * 3.8) * 0.014
    let walkBob = p.run * (0.035 - 0.015 * p.walk) * (1 - cos(p.gait * 2))
    let gather = cos(p.gait - 2.48) * p.bound
    let thrust = sin(p.gait - 2.6) * p.bound
    // Move the pelvis over the full stride. A ballistic pulse gated by
    // toe-off would give a sharp vertical impulse at either end.
    let spring = p.bound * (0.5 + 0.5 * cos(p.gait - 5.33))
    let bounce = walkBob * (1 - p.bound) + 0.135 * p.run + 0.026 * p.bound + 0.118 * spring
    let lateral = 0.052 * sin(p.gait + 0.34) * p.walk * p.run
    let extensionZ = -0.103 * gather + 0.027 * spring
    let step = sin(p.gait) * p.run * (1 - 0.72 * p.bound)
    let rest = p.nap + p.compress
    let lean = p.eat * 0.22 + 0.10 * p.happy + 0.054 * p.airLift
    let pivot = V(0, 0.92, 0)
    let cam = rx(0.182)
    axes = cam * ry(p.yaw) * rz(p.roll + 0.031 * step) * rx(-lean)
    origin = cam * (pivot + V(0, p.hop + bounce + 0.05 * p.eat, 0)) - axes * pivot
    let length = min(1, (coat.length - 1) * 0.55)
    // Transfer weight through the continuous torso. The hip moves
    // least, the ribcage follows, and the nose travels the farthest.
    let weight = V(p.weightX + lateral, -0.23 * abs(p.weightZ), p.weightZ)
    // Hips trail the direction of travel while the shoulders and muzzle
    // steer into the bend. The trunk remains a single continuous surface.
    let hips = ry(-p.spine)
    let shoulders = ry(0.46 * p.spine)
    let rear =
      0.30 * weight + hips
      * V(
        -lateral, 0.874 - 0.09 * rest + breathe - 0.048 * thrust,
        -0.404 - 0.055 * p.run - extensionZ)
    let rib = 0.63 * weight + shoulders * V(0, 0.891 - 0.17 * rest + 0.018 * step, 0.036)
    body(
      rear,
      V(0.986 + length * 0.055 + 0.054 * p.compress, 0.839 - rest * 0.058, 1.034 + length * 0.09),
      .fur, .zero,
      hips)
    body(
      rib, V(0.956 + length * 0.044 + 0.073 * p.compress, 0.84 - 0.063 * rest, 1.087), .fur, .zero,
      shoulders)
    let head =
      weight
      + shoulders
      * V(
        0,
        0.993 + 0.023 * step + 0.033 * thrust - 0.23 * rest + p.nod + 0.018 * p.chew + 0.018
          * p.happy,
        0.609 + 0.085 * rest + 0.48 * extensionZ
      )
    faceOrigin = origin + axes * head
    headAxes =
      axes * ry(p.look + 0.17 * p.spine) * rz(p.tilt + step * 0.026)
      * rx(-0.136 - p.lift + 0.2 * rest + 0.039 * p.chew + 0.11 * p.eat)
    joints.append((origin + axes * rear, origin + axes * rib))
    joints.append((origin + axes * rib, faceOrigin))
    face(.zero, V(0.893, 0.856 - 0.056 * rest, 0.736), .face)
    face(V(0, -0.239, 0.092), V(1.008, 0.616 - 0.076 * rest, 0.746), .face)
    face(V(0, -0.123, 0.645), V(0.386, 0.314, 0.268), .face)
    let mouth: Float = -0.218 + 0.018 * p.chew - p.jaw * 0.025
    let bite = V(0, mouth, 0.935)
    let carrot = V(-0.09, -0.391, 0.443) * (1 - p.shortBite)
    for i: Float in [-1, 1] {
      let flick = sin(p.time * 2.5 + i * 0.32)
      let earWave =
        0.017 * sin(p.time * 4 + i) - 0.084 * i * p.sway + 0.071 * step + 0.165 * p.hop + 0.065
        * smooth(0.91, 1, flick)
        * (1 - rest)
      let ear = EarBone(side: i, lift: earWave + p.earLag * (1 + 0.12 * i))
      ears[parts.count] = ear
      face(ear.point(0.5), .zero, .ear, coat.ear)
      let root = faceOrigin + headAxes * ear.point(0)
      let fold = faceOrigin + headAxes * ear.point(0.53)
      let tip = faceOrigin + headAxes * ear.point(1)
      joints += [(faceOrigin, root), (root, fold), (fold, tip)]
      let eyeAxis = ry(i * 0.51) * rx(-0.216) * rz(i * 0.126)
      let eye = V(i * 0.406, 0.168, 0.647)
      let shut = max(p.blink, p.nap)
      // The cornea keeps its curvature when the lids shut.
      if shut < 0.989 {
        face(eye, V(0.147, 0.159, 0.069), .eye, .zero, eyeAxis)
      }
      if shut > 0.62 {
        for j in -9...9 {
          let u = Float(j) / 9
          let y = (0.022 - 0.0505 * u * u) * shut * (1 - 2 * p.nap)
          let lid = y + (1 - shut) * 0.159 * sqrt(max(0, 1 - u * u))
          let cover = 0.069 * sqrt(max(0, 1 - u * u - lid * lid / (0.159 * 0.159)))
          let pt = eye + eyeAxis * V(0.147 * u, lid, max(0.006, cover))
          face(pt, V(0.015, 0.004 + 0.012 * shut, 0.014), .lip, black, eyeAxis)
        }
      }
      for f: Float in [-1, 1] {
        let plan = p.paw(i, f)
        let up = plan.swing * (p.run + p.strideExtra + 0.47 * abs(p.pivotStep))
        let z: Float = f > 0 ? 0.665 : -0.788
        let hold = f > 0 ? max(p.grip, p.eat) : 0
        let paw = f > 0 && i < 0 ? p.reach * (1 - p.eat) : 0
        // +Z points towards the nose. A raised paw swings forward,
        // a planted paw travels backwards relative to the torso.
        let clearance: Float = (0.176 + 0.063 * p.bound) * up
        let flightToe: Float = p.fold * (f > 0 ? 0.184 : 0.118)
        let height: Float =
          0.11 + clearance + paw * 0.35 + p.nap * 0.047 - bounce + 0.056 * spring * up + flightToe
        let foot = V(
          plan.position.x + p.foothold[plan.index],
          height - 0.031 * step * i * 0.344,
          plan.position.y + p.foothold[plan.index + 1] + 0.503 * paw + f * p.hop * 0.18 - f * p.fold
            * 0.171)
        // Solve the grip in the head frame so the two paws follow each bite.
        let handle = bite + carrot * 0.48 + V(i * 0.169, -0.033, 0)
        let atCarrot = axes.transpose * (faceOrigin + headAxes * handle - origin)
        let grip = mix(V(i * 0.171, 0.469, 1.406), atCarrot, p.eat)
        let toe = mix(foot, grip, hold)
        let socket =
          weight * (f > 0 ? Float(0.63) : Float(0.30))
          + (f > 0 ? shoulders : hips)
          * V(
            i * (0.376 + 0.029 * hold), 0.669 - 0.113 * hold, z - f * 0.138 + 0.413 * hold)
        let limb = Limb(socket: socket, target: toe, front: f > 0)
        segment(limb.socket, limb.bend, radius: 0.162)
        segment(limb.bend, limb.paw, radius: 0.134)
        body(toe, V(0.124, 0.091 + 0.014 * hold, 0.121), .paw, coat.feet)
        for j in -1...1 {
          body(toe + V(Float(j) * 0.063, -0.028, 0.068), V(0.054, 0.062, 0.096), .paw, coat.feet)
        }
        joints.append((origin + axes * (f > 0 ? rib : rear), origin + axes * socket))
      }
    }
    // A soft triangular rhinarium and a short split upper lip.
    let sniff = (1 - rest) * smooth(0.41, 1, sin(p.time * 2.7)) * sin(p.time * 23)
    let nose = V(0, -0.062 + 0.007 * p.chew + 0.011 * sniff, 0.908)
    let noseColor = palette.style == .point ? rgb(0x352424) : rgb(0xc17068)
    for j in 0...5 {
      let q = Float(j) / 5
      face(nose + V(0, -0.049 * q, 0.015 * q), V(0.102 - 0.068 * q, 0.025, 0.027), .nose, noseColor)
    }
    for i: Float in [-1, 1] {
      face(
        nose + V(0.052 * i, -0.005, 0.023), V(0.027, 0.012, 0.012), .lip, rgb(0x20191a),
        rz(i * 0.44))
    }
    face(V(0, -0.152, 0.912), V(0.011, 0.068, 0.012), .lip, black)
    for i: Float in [-1, 1] {
      for j in 0...8 {
        let u = Float(j) / 8
        face(
          V(i * u * 0.114, mouth - 0.040 * sin(u * pi * 0.84), 0.903 - 0.020 * u * u),
          V(0.015, 0.013, 0.014), .lip, rgb(0x28191c))
      }
    }
    if p.happy > 0.04 {
      face(V(0, -0.257, 0.904), V(0.096, 0.102 * p.happy, 0.018), .lip, rgb(0x482426))
      face(
        V(0, -0.257 - 0.038 * p.happy, 0.921), V(0.067, 0.046 * p.happy, 0.009), .nose,
        rgb(0xeb8181))
    }
    if p.eat > 0.04 {
      let start = bite
      for j in 0...12 {
        let u = Float(j) / 12
        let r = (0.054 + u * 0.09) * p.eat * (1 - 0.32 * p.shortBite)
        face(
          start + carrot * u * p.eat, V(r, r, r), .food,
          j == 8 || j == 4 ? rgb(0xe97424) : rgb(0xff922c))
      }
      for i: Float in [-1, 0, 1] {
        face(
          start + V(-0.12 + i * 0.068, -0.51, 0.565) * p.eat * (1 - p.shortBite),
          V(0.04, 0.186, 0.04) * p.eat * (1 - p.shortBite), .food,
          rgb(0x8ba635), rx(-0.8) * rz(i * 0.66))
      }
    }
  }
  mutating func segment(_ base: V, _ tip: V, radius: Float) {
    let relative = tip - base
    let rotation = M(simd_quatf(from: V(0, -1, 0), to: simd_normalize(relative)))
    body(
      base + relative * 0.447, V(radius, simd_length(relative) * 0.46 + 0.052, radius), .fur, .zero,
      rotation)
    joints.append((origin + axes * base, origin + axes * tip))
  }
  mutating func face(_ p: V, _ r: V, _ type: Surface, _ color: V = .zero, _ spin: M = identity) {
    parts.append(
      Part(
        center: faceOrigin + headAxes * p, radius: r, axes: headAxes * spin, surface: type,
        color: color))
  }
  mutating func body(
    _ p: V, _ r: V, _ type: Surface = .fur, _ color: V = .zero, _ spin: M = identity
  ) {
    parts.append(
      Part(center: origin + axes * p, radius: r, axes: axes * spin, surface: type, color: color))
  }
}
