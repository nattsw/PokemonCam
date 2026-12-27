import CoreGraphics
import Foundation

/// Motion in a 960x540 reference space, anchored to the tracked character's feet.
struct CharacterTransition {
  let elapsed: TimeInterval
  let exiting: Bool

  // On return, skip the toss and play the burst while the character shrinks away.
  private var burst: Double { exiting ? elapsed * 1.8 : elapsed - 1.06 }
  var grassRemoval: CGFloat {
    guard exiting else { return 0 }
    let t = clip((elapsed - 0.60) / 0.40)
    return t * t * (3 - 2 * t)
  }
  private var progress: Double { clip((burst - 0.04) / 0.37) }
  var scale: CGFloat {
    if exiting {
      let t = clip(elapsed / 0.18)
      return 1 - t * t * (3 - 2 * t)
    }
    return 1 - pow(1 - progress, 3) + 0.16 * sin(progress * .pi)
  }
  var lift: CGFloat { exiting ? 70 * (1 - scale) : sin(.pi * progress) * 60 }
  var squash: CGFloat {
    if exiting { return 0 }
    return sin(23 * (burst - 0.40)) * exp(-max(0, burst - 0.4) * 9) * 0.15 * clip((burst - 0.34) * 15)
  }
  static func at(_ elapsed: TimeInterval?, exiting: Bool) -> CharacterTransition? {
    guard let elapsed, elapsed >= 0, elapsed < (exiting ? 1 : 2.18) else { return nil }
    return CharacterTransition(elapsed: elapsed, exiting: exiting)
  }
  private func clip(_ x: Double) -> Double { min(1, max(0, x)) }

  func draw(in c: CGContext, extent: CGRect, anchorX: CGFloat, bottomY: CGFloat, foreground: Bool) {
    let unit = extent.height / 540
    let startX = 480 - (anchorX - extent.minX) / unit - 150
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    c.saveGState()
    defer { c.restoreGState() }
    c.translateBy(x: anchorX, y: bottomY)
    c.scaleBy(x: unit, y: unit)
    c.translateBy(x: -480, y: -30)
    func col(_ n: Int, _ a: Double = 1) -> CGColor {
      CGColor(
        srgbRed: Double(n >> 16) / 255, green: Double(n >> 8 & 255) / 255,
        blue: Double(n & 255) / 255, alpha: a)
    }
    func dot(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ color: CGColor) {
      c.setFillColor(color)
      c.fillEllipse(in: CGRect(x: x - w, y: y - h, width: w * 2, height: h * 2))
    }
    func glow(_ x: Double, _ y: Double, _ r: Double, _ color: Int, _ alpha: Double) {
      let p = CGPoint(x: x, y: y)
      c.drawRadialGradient(
        CGGradient(
          colorsSpace: space, colors: [col(color, alpha), col(color, 0)] as CFArray, locations: nil)!,
        startCenter: p, startRadius: 0, endCenter: p, endRadius: r, options: [])
    }
    func star(_ x: Double, _ y: Double, _ r: Double, _ color: Int) {
      c.beginPath()
      for i in 0..<8 {
        let a = Double(i) * Double.pi / 4
        let d = i % 2 == 0 ? r : r * 0.28
        let p = CGPoint(x: x + cos(a) * d * 0.78, y: y + sin(a) * d)
        if i == 0 { c.move(to: p) } else { c.addLine(to: p) }
      }
      c.closePath()
      c.setFillColor(col(color))
      c.fillPath()
    }

    let t = elapsed
    let d = burst
    if d < 0 {
      guard !foreground else { return }
      let u = clip(t / 0.62)
      // A diagonal toss from just behind the camera, then two diminishing hops.
      let hop = clip((t - 0.62) / 0.24)
      let tap = clip((t - 0.86) / 0.12)
      let x = startX + (400 - startX) * u + 67 * hop + 13 * tap
      let y = 255 + 780 * u - 940 * u * u + 62 * 4 * hop * (1 - hop) + 12 * 4 * tap * (1 - tap)
      let size = 1 + 1.18 * pow(1 - u, 2)
      let impact = 0.20 * exp(-pow((t - 0.62) / 0.027, 2)) + 0.09 * exp(-pow((t - 0.86) / 0.022, 2))

      let shadow = clip(1 - (y - 95) / 435)
      dot(x, 30, 70 * size, 10 * size, col(0x111731, 0.34 * shadow))

      if u < 1 {
        for j in 0..<3 {
          let i = Double(j)
          c.beginPath()
          c.setLineCap(.round)
          c.setLineWidth((4 - i) * size)
          c.setStrokeColor(col(0xfff6ca, 0.48 - i * 0.10))
          for k in 0...12 {
            let a = u - 0.10 - Double(k) * 0.012 + i * 0.013
            let p = CGPoint(
              x: startX + (400 - startX) * a - 18 * i, y: 255 + 780 * a - 940 * a * a + (i - 1) * 39
            )
            if k == 0 { c.move(to: p) } else { c.addLine(to: p) }
          }
          c.strokePath()
        }
      }
      c.saveGState()
      c.translateBy(x: x, y: y - 60 * impact)
      c.scaleBy(x: size * (1 + impact), y: size * (1 - impact))
      c.rotate(by: (1 - u) * 8.6 + (1 - hop) * 1.8 + (1 - tap) * 0.28)
      let spin = (1 - u) * 8.6 + (1 - hop) * 1.8 + (1 - tap) * 0.28
      let ink = col(0x302339)
      dot(0, 0, 66, 66, ink)
      c.saveGState()
      c.addEllipse(in: CGRect(x: -62.5, y: -62.5, width: 125, height: 125))
      c.clip()
      dot(0, 0, 64, 64, col(0xff4759))
      c.setFillColor(col(0xfffcff))
      c.fill(CGRect(x: -65, y: -65, width: 130, height: 65))
      c.saveGState()
      c.rotate(by: -spin)
      c.addRect(CGRect(x: -66, y: -66, width: 132, height: 132))
      c.addEllipse(in: CGRect(x: -79, y: -44, width: 127, height: 122))
      c.setFillColor(col(0x6a429c, 0.20))
      c.fillPath(using: .evenOdd)
      c.translateBy(x: -28, y: 37)
      c.rotate(by: 0.61)
      dot(0, 0, 11, 5.5, col(0xffffff, 0.84))
      c.restoreGState()
      c.setFillColor(ink)
      c.fill(CGRect(x: -65, y: -5, width: 130, height: 10))
      c.restoreGState()
      dot(0, 0, 20, 20, ink)
      dot(0, 0, 14, 14, col(0xfffcff))
      c.restoreGState()

    } else {
      let f = clip(d / 0.68)
      let e = 1 - pow(1 - f, 3)
      if !foreground && f < 1 {
        glow(480, 155, 470, 0xfff3b7, 1 - f)
        c.setStrokeColor(col(0xfffbc0, 1 - f))
        c.setLineWidth(10 * (1 - f))
        c.strokeEllipse(
          in: CGRect(x: 480 - 365 * e, y: 130 - 295 * e, width: 730 * e, height: 590 * e))
      }

      guard foreground else { return }
      if f < 1 {
        for j in 0..<22 {
          let i = Double(j)
          let a = i * 2.4
          let v = clip(d / (0.46 + 0.18 * abs(sin(i))))
          let dist = 1 - pow(1 - v, 2)
          let px = 480 + cos(a) * dist * (280 + 55 * sin(i))
          let py = 100 + dist * (158 + sin(a) * 209)
          let r = (70 + 24 * cos(i * 7)) * (1 - v * v)
          dot(px, py, r, r, col(0xdcd6ff, 1 - v))
          dot(px, py + r * 0.12, r * 0.96, r * 0.95, col(0xfffaff, 1 - v * v))
        }
        glow(480, 110, 340, 0xffffff, clip(1 - d * 5))
      }
      if d < 1.12 {
        for j in 0..<24 {
          let i = Double(j)
          let a = i * 2.4
          let q = clip(d / (0.66 + 0.44 * abs(cos(i))))
          let dist = 1 - pow(1 - q, 3)
          let px = 480 + cos(a) * dist * (305 + 100 * sin(i))
          let py = 110 + (190 + sin(a) * 220) * dist - 60 * q * q
          let r = (10 + 15 * abs(sin(i))) * sin(q * .pi)
          glow(px, py, 2 * r, 0xffed91, 0.5)
          star(px, py, r, j % 2 == 0 ? 0xffef88 : 0xffffff)
        }
      }
    }

  }
}
