import AppKit

@main struct Icon {
  static func main() throws {
    let dst = URL(fileURLWithPath: CommandLine.arguments[1])
    let r = Renderer(1350)
    let pig = r.draw(Rig(Pose(yaw: -0.29, tilt: 0.06), Coat.all[0]))
    let c = CGContext(
      data: nil, width: 1024, height: 1024, bitsPerComponent: 8, bytesPerRow: 0,
      space: CGColorSpace(name: CGColorSpace.sRGB)!,
      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.saveGState()
    c.setShadow(
      offset: CGSize(width: 0, height: -10), blur: 18, color: CGColor(gray: 0.17, alpha: 0.19))
    c.setFillColor(red: 1, green: 0.774, blue: 0.538, alpha: 1)
    c.addPath(
      CGPath(
        roundedRect: CGRect(x: 92, y: 92, width: 840, height: 840), cornerWidth: 188,
        cornerHeight: 188, transform: nil))
    c.fillPath()
    c.restoreGState()
    c.setShadow(
      offset: CGSize(width: 0, height: -15), blur: 25, color: CGColor(gray: 0.18, alpha: 0.28))
    c.draw(pig, in: CGRect(x: -163, y: -190, width: 1350, height: 1350))
    let im = c.makeImage()!
    for s in [16, 32, 128, 256, 512] {
      for k in [1, 2] {
        let w = k * s
        let ctx = CGContext(
          data: nil, width: w, height: w, bitsPerComponent: 8, bytesPerRow: 0,
          space: CGColorSpace(name: CGColorSpace.sRGB)!,
          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.interpolationQuality = .high
        ctx.draw(im, in: CGRect(x: 0, y: 0, width: w, height: w))
        let file = "icon_\(s)x\(s)" + (k == 1 ? "" : "@2x") + ".png"
        try NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(
          using: .png, properties: [:])!.write(to: dst.appendingPathComponent(file))
      }
    }
  }
}
