import CoreGraphics
import Foundation

/// Illustration coordinates are measured from the top left of each character's original artwork.
protocol VectorArt {
  static var size: CGSize { get }
  static var outline: CGColor { get }
  var ctx: CGContext { get }
  init(ctx: CGContext)
  func draw(time: TimeInterval)
}

extension VectorArt {
  static func draw(in ctx: CGContext, rect: CGRect, time: TimeInterval) {
    ctx.saveGState()
    defer { ctx.restoreGState() }
    ctx.translateBy(x: rect.minX, y: rect.maxY)
    ctx.scaleBy(x: rect.width / size.width, y: -rect.height / size.height)
    ctx.setLineJoin(.round)
    ctx.setLineCap(.round)
    Self(ctx: ctx).draw(time: time)
  }

  static func color(_ rgb: Int, alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat(rgb >> 16) / 255, green: CGFloat((rgb >> 8) & 255) / 255,
            blue: CGFloat(rgb & 255) / 255, alpha: alpha)
  }

  static func gradient(_ colors: [CGColor], _ stops: [CGFloat]) -> CGGradient {
    CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors as CFArray, locations: stops)!
  }

  func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
  func move(_ x: CGFloat, _ y: CGFloat) { ctx.move(to: point(x, y)) }
  func line(_ x: CGFloat, _ y: CGFloat) { ctx.addLine(to: point(x, y)) }
  func quad(_ a: CGFloat, _ b: CGFloat, _ x: CGFloat, _ y: CGFloat) {
    ctx.addQuadCurve(to: point(x, y), control: point(a, b))
  }
  func curve(_ a: CGFloat, _ b: CGFloat, _ c: CGFloat, _ d: CGFloat, _ x: CGFloat, _ y: CGFloat) {
    ctx.addCurve(to: point(x, y), control1: point(a, b), control2: point(c, d))
  }

  /// The gradient is relative to the current path, so mirrored and moving parts carry their shading.
  func shade(_ fill: CGGradient, center: CGPoint? = nil, radius: CGFloat = 0.7, stroke: Bool = true) {
    ctx.closePath()
    guard let path = ctx.path else { return }
    let box = path.boundingBoxOfPath
    ctx.saveGState()
    ctx.clip()
    ctx.translateBy(x: box.minX, y: box.minY)
    ctx.scaleBy(x: box.width, y: box.height)
    if let center {
      ctx.drawRadialGradient(fill, startCenter: center, startRadius: 0, endCenter: center,
                             endRadius: radius, options: .drawsAfterEndLocation)
    } else {
      ctx.drawLinearGradient(fill, start: .zero, end: point(0, 1), options: [])
    }
    ctx.restoreGState()
    if stroke {
      ctx.addPath(path)
      ctx.strokePath()
    }
  }

  func highlight(_ gradient: CGGradient, x: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat, angle: CGFloat) {
    ctx.saveGState()
    ctx.translateBy(x: x, y: y)
    ctx.rotate(by: angle * .pi / 180)
    ctx.scaleBy(x: width, y: height)
    ctx.drawRadialGradient(gradient, startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: 1, options: [])
    ctx.restoreGState()
  }
}
