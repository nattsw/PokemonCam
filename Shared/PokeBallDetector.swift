import CoreImage
import CoreVideo

/// Look for the white button first, then use its diameter as a ruler for the ring,
/// belt and two hemispheres. No dependence on the color of the surrounding room.
final class PokeBallDetector {
  private var pixels = [UInt8]()
  private let space = CGColorSpace(name: CGColorSpace.sRGB)

  func detect(in buffer: CVPixelBuffer, context: CIContext) -> Bool {
    let source = CIImage(cvPixelBuffer: buffer)
    let scale = min(1, 384 / max(source.extent.width, source.extent.height))
    let w = Int(source.extent.width * scale), h = Int(source.extent.height * scale)
    guard w >= 24, h >= 24 else { return false }
    if pixels.count != w * h * 4 { pixels = [UInt8](repeating: 0, count: w * h * 4) }
    context.render(source.transformed(by: CGAffineTransform(scaleX: scale, y: scale)),
                   toBitmap: &pixels, rowBytes: w * 4, bounds: CGRect(x: 0, y: 0, width: w, height: h),
                   format: .RGBA8, colorSpace: space)

    return pixels.withUnsafeBufferPointer { data in
      func white(_ x: Int, _ y: Int) -> Bool {
        let i = (y * w + x) * 4
        let r = data[i], g = data[i + 1], b = data[i + 2]
        return min(r, g, b) >= 115 && max(r, g, b) - min(r, g, b) <= 55
      }
      func red(_ x: Int, _ y: Int) -> Bool {
        let i = (y * w + x) * 4
        let r = Int(data[i]), g = Int(data[i + 1]), b = Int(data[i + 2])
        return r >= 95 && r > g + 44 && r > b + 35 && g * 3 < r * 2
      }
      func dark(_ x: Int, _ y: Int) -> Bool {
        let i = (y * w + x) * 4
        return max(data[i], data[i + 1], data[i + 2]) < 110
      }

      // CIContext bitmap rows run from the top of the image down. Scan for a
      // light chord with a dark rim, leaving room for antialiasing at each end.
      let minButton = max(6, min(w, h) / 32)
      for y in 0..<h {
        var x = 0
        while x < w {
          guard white(x, y) else { x += 1; continue }
          let start = x
          while x < w && white(x, y) { x += 1 }
          let d = x - start, cx = start + d / 2
          guard d >= minButton, cx >= d, cx + d < w, y >= d, y + d < h else { continue }
          let rim = max(2, d / 4)
          guard (1...rim).contains(where: { dark(start - $0, y) }),
                (0..<rim).contains(where: { dark(x + $0, y) }) else { continue }

          // A circular button has a comparable vertical diameter and a closed rim.
          var top = y, bottom = y
          while top > y - d && white(cx, top - 1) { top -= 1 }
          while bottom < y + d && white(cx, bottom + 1) { bottom += 1 }
          let height = bottom - top + 1
          guard abs(height - d) <= d / 3, top >= rim, bottom + rim < h,
                (1...rim).contains(where: { dark(cx, top - $0) }),
                (1...rim).contains(where: { dark(cx, bottom + $0) }) else { continue }
          let cy = (top + bottom) / 2
          guard cy >= d, cy + d < h else { continue }

          // Check both sides of the button. Allow the black seam to curve or tilt,
          // and a finger or reflection to obscure one of the color samples.
          var cap = 0, base = 0
          for offset in [-d, -d / 2, 0, d / 2, d] {
            if red(cx + offset, cy - d) { cap += 1 }
            if white(cx + offset, cy + d) { base += 1 }
          }
          guard cap >= 3, base >= 3 else { continue }
          // Probe beyond the button ring, even if this row cuts a short chord.
          let diameter = max(d, height)
          let beltX = diameter + diameter / 5
          guard cx >= beltX, cx + beltX < w else { continue }
          let reach = diameter / 3
          let belt = (-reach...reach)
          if belt.contains(where: { dark(cx - beltX, cy + $0) }),
             belt.contains(where: { dark(cx + beltX, cy + $0) }) { return true }
        }
      }
      return false
    }
  }
}
