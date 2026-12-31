import AppKit

func context(_ w: Int, _ h: Int) -> CGContext {
  CGContext(
    data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
    space: CGColorSpace(name: CGColorSpace.sRGB)!,
    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
}
func save(_ im: CGImage, _ path: String) {
  try! NSBitmapImageRep(cgImage: im).representation(using: .png, properties: [:])!.write(
    to: URL(fileURLWithPath: path))
}
func draw(
  _ c: CGContext, _ r: Renderer, _ pose: Pose, _ coat: Coat, _ x: Double, _ floor: Double,
  _ w: Double
) {
  let image = r.draw(Rig(pose, coat))
  let rect = CGRect(x: x - 0.5 * w, y: floor - 0.31 * w, width: w, height: w)
  c.saveGState()
  c.translateBy(x: x, y: floor - 0.022 * w)
  c.scaleBy(x: w * (0.326 - 0.075 * CGFloat(pose.hop + pose.airLift * 0.94)), y: w * 0.076)
  let colors =
    [
      CGColor(gray: 0.2, alpha: 0.27 - 0.17 * CGFloat(pose.hop + pose.airLift * 0.94)),
      CGColor(gray: 0.22, alpha: 0),
    ]
    as CFArray
  let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceGray(), colors: colors, locations: nil)!
  c.drawRadialGradient(
    g, startCenter: .zero, startRadius: 0.08, endCenter: .zero, endRadius: 1,
    options: .drawsBeforeStartLocation)
  c.restoreGState()
  c.interpolationQuality = .high
  c.draw(image, in: rect)
}

func drawDot(_ c: CGContext, at p: CGPoint, scale: Double) {
  c.saveGState()
  c.translateBy(x: p.x, y: p.y)
  c.scaleBy(x: scale, y: scale)
  c.setFillColor(CGColor(gray: 0.16, alpha: 0.30))
  c.fillEllipse(in: CGRect(x: -6.2, y: -6.5, width: 12.4, height: 12.4))
  c.setFillColor(CGColor(gray: 1, alpha: 1))
  c.fillEllipse(in: CGRect(x: -5.7, y: -5.7, width: 11.4, height: 11.4))
  c.setFillColor(CGColor(red: 0.97, green: 0.27, blue: 0.235, alpha: 1))
  c.fillEllipse(in: CGRect(x: -4.2, y: -4.2, width: 8.4, height: 8.4))
  c.restoreGState()
}
