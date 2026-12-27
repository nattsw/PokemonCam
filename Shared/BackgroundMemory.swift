import CoreImage
import Foundation

/// One session-local room image. Unknown areas stay transparent so the renderer
/// can use its spatial fill there. Access only on the camera capture queue.
final class BackgroundMemory {
  private let context = CIContext(options: [.cacheIntermediates: false])
  private let space = CGColorSpace(name: CGColorSpace.sRGB)!
  private var previous = [UInt8]()
  private var lastSample = -TimeInterval.infinity
  private(set) var room: CIImage?

  func reset() {
    previous = []
    room = nil
    lastSample = -.infinity
  }

  func needsSample(at time: TimeInterval) -> Bool { time - lastSample >= 0.4 }

  func observe(_ source: CIImage, mask: CIImage?, at time: TimeInterval) {
    let bounds = source.extent
    if let room, room.extent != bounds { reset() }
    guard needsSample(at: time) else { return }
    lastSample = time
    guard let mask, !mask.extent.isEmpty else {
      previous = []
      return
    }

    // Compare small patches twice before accepting their full-resolution pixels.
    // Expand the exclusion zone so hair, hands and softened mask edges stay out.
    let w = 160, h = max(1, Int((CGFloat(w) * bounds.height / bounds.width).rounded()))
    let grid = CGRect(x: 0, y: 0, width: w, height: h)
    func small(_ image: CIImage) -> CIImage {
      image.transformed(by: CGAffineTransform(translationX: -image.extent.minX, y: -image.extent.minY))
        .transformed(by: CGAffineTransform(scaleX: grid.width / image.extent.width, y: grid.height / image.extent.height))
    }
    let excluded = small(mask).clampedToExtent()
      .applyingFilter("CIMorphologyMaximum", parameters: [kCIInputRadiusKey: 4])
      .cropped(to: grid)
    let visible = CIImage(color: .clear).cropped(to: grid).applyingFilter("CIBlendWithMask", parameters: [
      kCIInputBackgroundImageKey: small(source), kCIInputMaskImageKey: excluded,
    ])
    var sample = [UInt8](repeating: 0, count: w * h * 4)
    context.render(visible, toBitmap: &sample, rowBytes: w * 4, bounds: grid, format: .RGBA8, colorSpace: space)
    defer { previous = sample }
    guard sample.count == previous.count else { room = nil; return }

    var stable = [UInt8](repeating: 0, count: w * h)
    var compared = 0, changed = 0
    for i in stable.indices {
      let p = i * 4
      guard sample[p + 3] >= 250, previous[p + 3] >= 250 else { continue }
      compared += 1
      let delta = abs(Int(sample[p]) - Int(previous[p]))
        + abs(Int(sample[p + 1]) - Int(previous[p + 1]))
        + abs(Int(sample[p + 2]) - Int(previous[p + 2]))
      if delta > 72 { changed += 1 }
      if delta < 42 { stable[i] = 255 }
    }
    // Discard the old view after a substantial camera or lighting change.
    if compared > w * h / 12 && changed * 5 > compared { room = nil; return }
    guard compared > 0 else { return }
    let confidence = CIImage(bitmapData: Data(stable), bytesPerRow: w, size: grid.size,
                             format: .L8, colorSpace: nil)
      .clampedToExtent().applyingGaussianBlur(sigma: 0.7).cropped(to: grid)
      .transformed(by: CGAffineTransform(scaleX: bounds.width / grid.width, y: bounds.height / grid.height))
      .transformed(by: CGAffineTransform(translationX: bounds.minX, y: bounds.minY))
    let updated = source.applyingFilter("CIBlendWithMask", parameters: [
      kCIInputBackgroundImageKey: room ?? CIImage(color: .clear).cropped(to: bounds),
      kCIInputMaskImageKey: confidence,
    ])
    // Flatten the graph now; never retain a chain of live camera buffers.
    if let image = context.createCGImage(updated, from: bounds, format: .RGBA8, colorSpace: space) {
      room = CIImage(cgImage: image).transformed(by: CGAffineTransform(translationX: bounds.minX, y: bounds.minY))
    }
  }
}
