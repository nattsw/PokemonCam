import CoreImage
import CoreVideo
import Vision

func clamp01(_ x: CGFloat) -> CGFloat { min(1, max(0, x)) }

enum DittoExpression: String, CaseIterable {
  case neutral
  case tongue
  case sleepy
  case mildSmile = "mild-smile"
  case bigSmile = "big-smile"
  case smileEyesClosed = "smile-eyes-closed"
  case angry
  case shocked
}

/// Face points in image pixel coordinates (origin bottom-left, same as Core Image).
struct FaceFeatures {
  var eyeA: CGPoint  // eye nearer the left edge of the image
  var eyeB: CGPoint
  var eyeOpenA: CGFloat  // 0 closed ... 1 open
  var eyeOpenB: CGFloat
  var mouth: CGPoint
  var mouthOpen: CGFloat  // 0 closed ... 1 wide open
  var smile: CGFloat  // 0 neutral ... 1 big smile
  var anger: CGFloat  // 0 neutral ... 1 furrowed/angry
  var mouthWidthRatio: CGFloat
  var lipLiftRatio: CGFloat
  var browGapRatio: CGFloat
  var browDropRatio: CGFloat
  var hasBrows: Bool
  var tongueOut: Bool
  var faceRect: CGRect
  var faceContour: [CGPoint]

  var eyeDistance: CGFloat { hypot(eyeB.x - eyeA.x, eyeB.y - eyeA.y) }
  var roll: CGFloat { atan2(eyeB.y - eyeA.y, eyeB.x - eyeA.x) }

  var expression: DittoExpression {
    expression(eyesClosedHeld: (eyeOpenA + eyeOpenB) * 0.5 < 0.32, smileScore: smile, angerScore: anger)
  }

  func expression(eyesClosedHeld: Bool, smileScore: CGFloat, angerScore: CGFloat) -> DittoExpression {
    if tongueOut { return .tongue }
    if eyesClosedHeld {
      if smileScore > 0.65 { return .bigSmile }
      if smileScore > 0.28 { return .smileEyesClosed }
      return .sleepy
    }
    if smileScore > 0.65 { return .bigSmile }
    if mouthOpen > 0.35 && smileScore < 0.35 { return .shocked }
    if angerScore > 0.55 && smileScore < 0.15 { return .angry }
    if smileScore > 0.28 { return .mildSmile }
    return .neutral
  }

  func mixed(toward other: FaceFeatures, by t: CGFloat) -> FaceFeatures {
    func mix(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * t }
    func mix(_ a: CGPoint, _ b: CGPoint) -> CGPoint { CGPoint(x: mix(a.x, b.x), y: mix(a.y, b.y)) }
    let rect = CGRect(
      x: mix(faceRect.origin.x, other.faceRect.origin.x),
      y: mix(faceRect.origin.y, other.faceRect.origin.y),
      width: mix(faceRect.width, other.faceRect.width),
      height: mix(faceRect.height, other.faceRect.height)
    )
    let blendedContour: [CGPoint]
    if faceContour.count == other.faceContour.count {
      blendedContour = zip(faceContour, other.faceContour).map { mix($0, $1) }
    } else {
      blendedContour = other.faceContour
    }
    return FaceFeatures(
      eyeA: mix(eyeA, other.eyeA),
      eyeB: mix(eyeB, other.eyeB),
      eyeOpenA: mix(eyeOpenA, other.eyeOpenA),
      eyeOpenB: mix(eyeOpenB, other.eyeOpenB),
      mouth: mix(mouth, other.mouth),
      mouthOpen: mix(mouthOpen, other.mouthOpen),
      smile: mix(smile, other.smile),
      anger: mix(anger, other.anger),
      mouthWidthRatio: mix(mouthWidthRatio, other.mouthWidthRatio),
      lipLiftRatio: mix(lipLiftRatio, other.lipLiftRatio),
      browGapRatio: mix(browGapRatio, other.browGapRatio),
      browDropRatio: mix(browDropRatio, other.browDropRatio),
      hasBrows: other.hasBrows,
      tongueOut: other.tongueOut,
      faceRect: rect,
      faceContour: blendedContour
    )
  }
}

final class FrameAnalyzer {
  // A sequence handler lets person segmentation smooth the mask across frames.
  private let segmentationHandler = VNSequenceRequestHandler()

  private let segmentation: VNGeneratePersonSegmentationRequest = {
    let request = VNGeneratePersonSegmentationRequest()
    request.qualityLevel = .balanced
    request.outputPixelFormat = kCVPixelFormatType_OneComponent8
    return request
  }()

  private let faceRequest = VNDetectFaceLandmarksRequest()

  private let thumbnailContext = CIContext(options: [.cacheIntermediates: false])
  private static let thumbWidth = 96
  private static let thumbHeight = 54
  private var thumbnail = [UInt8](repeating: 0, count: thumbWidth * thumbHeight * 4)

  struct TriggerReport {
    /// Share of the frame that is lavender.
    var coverage: Double = 0
    /// Share of the lavender bounding box that is lavender.
    var fill: Double = 0
    /// Number of eye-like dots found inside the lavender patch.
    var dots = 0
    var hasEyes = false

    var isTriggered: Bool { coverage > 0.03 && fill > 0.35 && hasEyes }
  }

  /// True when your Ditto toy is in view: a large lavender blob with two dark dot eyes.
  func detectTrigger(in pixelBuffer: CVPixelBuffer) -> Bool {
    triggerReport(in: pixelBuffer).isTriggered
  }

  func triggerReport(in pixelBuffer: CVPixelBuffer) -> TriggerReport {
    var report = TriggerReport()
    let source = CIImage(cvPixelBuffer: pixelBuffer)
    guard source.extent.width > 0, source.extent.height > 0,
      let patch = lavenderPatch(in: source)
    else { return report }

    report.coverage = patch.coverage
    report.fill = patch.fill
    // Only zoom in when the patch could qualify, to keep the per-frame cost low.
    guard patch.coverage > 0.03, patch.fill > 0.35 else { return report }

    let eyes = findDotEyes(in: source, region: patch.rect)
    report.dots = eyes.dots
    report.hasEyes = eyes.pairFound
    return report
  }

  /// Finds the lavender area on a small thumbnail of the frame.
  private func lavenderPatch(in source: CIImage) -> (coverage: Double, fill: Double, rect: CGRect)? {
    let w = Self.thumbWidth
    let h = Self.thumbHeight
    let extent = source.extent
    let small = source
      .transformed(by: CGAffineTransform(translationX: -extent.minX, y: -extent.minY))
      .transformed(by: CGAffineTransform(scaleX: CGFloat(w) / extent.width, y: CGFloat(h) / extent.height))
    thumbnailContext.render(
      small, toBitmap: &thumbnail, rowBytes: w * 4,
      bounds: CGRect(x: 0, y: 0, width: w, height: h),
      format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB))

    var count = 0
    var minX = w, maxX = -1, minRow = h, maxRow = -1
    for row in 0..<h {
      for x in 0..<w {
        let i = (row * w + x) * 4
        guard Self.isLavender(thumbnail[i], thumbnail[i + 1], thumbnail[i + 2]) else { continue }
        count += 1
        minX = min(minX, x); maxX = max(maxX, x)
        minRow = min(minRow, row); maxRow = max(maxRow, row)
      }
    }
    guard count > 0 else { return nil }

    // Bitmap rows run top to bottom; Core Image's y axis runs bottom to top.
    let scaleX = extent.width / CGFloat(w)
    let scaleY = extent.height / CGFloat(h)
    let rect = CGRect(
      x: extent.minX + CGFloat(minX) * scaleX,
      y: extent.maxY - CGFloat(maxRow + 1) * scaleY,
      width: CGFloat(maxX - minX + 1) * scaleX,
      height: CGFloat(maxRow - minRow + 1) * scaleY
    ).insetBy(dx: -scaleX, dy: -scaleY).intersection(extent)

    let coverage = Double(count) / Double(w * h)
    let fill = Double(count) / Double((maxX - minX + 1) * (maxRow - minRow + 1))
    return (coverage, fill, rect)
  }

  /// Looks for two small, round, dark dots side by side inside the lavender region.
  private func findDotEyes(in source: CIImage, region: CGRect) -> (dots: Int, pairFound: Bool) {
    guard region.width > 4, region.height > 4 else { return (0, false) }
    let w = 160
    let h = min(320, max(24, Int(CGFloat(w) * region.height / region.width)))
    let crop = source.cropped(to: region)
      .transformed(by: CGAffineTransform(translationX: -region.minX, y: -region.minY))
      .transformed(by: CGAffineTransform(scaleX: CGFloat(w) / region.width, y: CGFloat(h) / region.height))
    var pixels = [UInt8](repeating: 0, count: w * h * 4)
    thumbnailContext.render(
      crop, toBitmap: &pixels, rowBytes: w * 4,
      bounds: CGRect(x: 0, y: 0, width: w, height: h),
      format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB))

    var dark = [Bool](repeating: false, count: w * h)
    for i in 0..<(w * h) {
      let brightest = max(pixels[i * 4], pixels[i * 4 + 1], pixels[i * 4 + 2])
      dark[i] = brightest < 97  // brightness below ~0.38
    }

    // Group dark pixels into connected blobs.
    struct Blob { var area = 0; var minX: Int; var maxX: Int; var minY: Int; var maxY: Int; var sumX = 0; var sumY = 0 }
    var visited = [Bool](repeating: false, count: w * h)
    var blobs: [Blob] = []
    var stack: [Int] = []
    for start in 0..<(w * h) where dark[start] && !visited[start] {
      var blob = Blob(minX: w, maxX: -1, minY: h, maxY: -1)
      visited[start] = true
      stack.append(start)
      while let i = stack.popLast() {
        let x = i % w, y = i / w
        blob.area += 1; blob.sumX += x; blob.sumY += y
        blob.minX = min(blob.minX, x); blob.maxX = max(blob.maxX, x)
        blob.minY = min(blob.minY, y); blob.maxY = max(blob.maxY, y)
        for (nx, ny) in [(x - 1, y), (x + 1, y), (x, y - 1), (x, y + 1)]
        where nx >= 0 && nx < w && ny >= 0 && ny < h {
          let n = ny * w + nx
          if dark[n] && !visited[n] { visited[n] = true; stack.append(n) }
        }
      }
      blobs.append(blob)
    }

    // Eye dots: small, roughly round, solid, and not touching the edge (hair, background).
    let maxArea = Double(w * h) * 0.012
    let dots = blobs.filter { b in
      let bw = b.maxX - b.minX + 1, bh = b.maxY - b.minY + 1
      let aspect = Double(bw) / Double(bh)
      return b.area >= 2 && Double(b.area) <= maxArea
        && (0.4...2.5).contains(aspect)
        && Double(b.area) / Double(bw * bh) > 0.4
        && b.minX > 0 && b.minY > 0 && b.maxX < w - 1 && b.maxY < h - 1
    }

    for i in 0..<dots.count {
      for j in (i + 1)..<dots.count {
        let a = dots[i], b = dots[j]
        let ax = Double(a.sumX) / Double(a.area), ay = Double(a.sumY) / Double(a.area)
        let bx = Double(b.sumX) / Double(b.area), by = Double(b.sumY) / Double(b.area)
        let sameHeight = abs(ay - by) / Double(h) < 0.1
        let spacing = abs(ax - bx) / Double(w)
        let similarSize = Double(max(a.area, b.area)) / Double(min(a.area, b.area)) < 3.5
        if sameHeight && (0.1...0.6).contains(spacing) && similarSize {
          return (dots.count, true)
        }
      }
    }
    return (dots.count, false)
  }

  /// Lavender measured from Natalie's toy on her webcam is hue ~280–286°, saturation 0.22–0.37,
  /// brightness 0.6+ (a reference picture of the same character sits lower, at 257–275°).
  /// The range covers both, with margin for white balance and room lighting.
  static func isLavender(_ r: UInt8, _ g: UInt8, _ b: UInt8) -> Bool {
    let rf = Double(r) / 255, gf = Double(g) / 255, bf = Double(b) / 255
    let maxC = max(rf, gf, bf), minC = min(rf, gf, bf)
    let delta = maxC - minC
    guard maxC > 0.45, delta > 0 else { return false }
    let saturation = delta / maxC
    guard (0.12...0.6).contains(saturation) else { return false }

    var hue: Double
    if maxC == rf {
      hue = 60 * ((gf - bf) / delta).truncatingRemainder(dividingBy: 6)
    } else if maxC == gf {
      hue = 60 * ((bf - rf) / delta + 2)
    } else {
      hue = 60 * ((rf - gf) / delta + 4)
    }
    if hue < 0 { hue += 360 }
    return (250...300).contains(hue)
  }

  func analyzeAppearance(of pixelBuffer: CVPixelBuffer) -> (mask: CIImage?, face: FaceFeatures?) {
    let size = CGSize(
      width: CVPixelBufferGetWidth(pixelBuffer),
      height: CVPixelBufferGetHeight(pixelBuffer)
    )

    var mask: CIImage?
    if (try? segmentationHandler.perform([segmentation], on: pixelBuffer, orientation: .up)) != nil,
      let result = segmentation.results?.first
    {
      mask = CIImage(cvPixelBuffer: result.pixelBuffer)
    }

    var face: FaceFeatures?
    let handler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer, orientation: .up)
    if (try? handler.perform([faceRequest])) != nil {
      let largest = faceRequest.results?.max {
        $0.boundingBox.width * $0.boundingBox.height < $1.boundingBox.width * $1.boundingBox.height
      }
      face = largest.flatMap { Self.features(from: $0, imageSize: size, pixelBuffer: pixelBuffer, context: thumbnailContext) }
    }

    return (mask, face)
  }

  static func features(
    from observation: VNFaceObservation,
    imageSize: CGSize,
    pixelBuffer: CVPixelBuffer? = nil,
    context: CIContext? = nil
  ) -> FaceFeatures? {
    guard let landmarks = observation.landmarks,
      let leftEye = landmarks.leftEye,
      let rightEye = landmarks.rightEye,
      let outerLips = landmarks.outerLips
    else { return nil }

    func points(_ region: VNFaceLandmarkRegion2D?) -> [CGPoint] {
      region?.pointsInImage(imageSize: imageSize) ?? []
    }
    func bounds(_ pts: [CGPoint]) -> CGRect {
      guard let first = pts.first else { return .null }
      return pts.dropFirst().reduce(CGRect(origin: first, size: .zero)) {
        $0.union(CGRect(origin: $1, size: .zero))
      }
    }
    func center(_ pts: [CGPoint]) -> CGPoint {
      let b = bounds(pts)
      return CGPoint(x: b.midX, y: b.midY)
    }
    func openness(_ pts: [CGPoint]) -> CGFloat {
      let b = bounds(pts)
      guard b.width > 0 else { return 1 }
      // Open eyes are roughly 0.3 to 0.4 as tall as they are wide; closed ones about 0.15.
      return clamp01((b.height / b.width - 0.15) / 0.17)
    }

    let leftPts = points(leftEye)
    let rightPts = points(rightEye)
    var a = (points(landmarks.leftPupil).first ?? center(leftPts), openness(leftPts))
    var b = (points(landmarks.rightPupil).first ?? center(rightPts), openness(rightPts))
    if a.0.x > b.0.x { swap(&a, &b) }

    let eyeDistance = hypot(b.0.x - a.0.x, b.0.y - a.0.y)
    guard eyeDistance > 4 else { return nil }

    let outerLipPts = points(outerLips)
    let outerLipBox = bounds(outerLipPts)
    let innerLipBox = bounds(points(landmarks.innerLips))
    let innerLipHeight = innerLipBox.height
    let mouthOpen = innerLipHeight.isFinite ? clamp01((innerLipHeight / eyeDistance - 0.06) / 0.3) : 0

    let mouthWidthRatio = outerLipBox.width / eyeDistance
    let widthScore = clamp01((mouthWidthRatio - 0.88) / 0.28)
    var lift: CGFloat = 0
    if let leftCorner = outerLipPts.min(by: { $0.x < $1.x }),
      let rightCorner = outerLipPts.max(by: { $0.x < $1.x })
    {
      let cornerAvgY = (leftCorner.y + rightCorner.y) * 0.5
      let lipLineY = outerLipBox.midY + outerLipBox.height * 0.10
      lift = (cornerAvgY - lipLineY) / eyeDistance
    }
    let liftScore = clamp01((lift - 0.025) / 0.13)
    let smile = clamp01(sqrt(widthScore * liftScore))

    var browGapRatio: CGFloat = 0.28
    var browDropRatio: CGFloat = 0
    var hasBrows = false
    var browFurrow: CGFloat = 0
    let leftBrowPts = points(landmarks.leftEyebrow)
    let rightBrowPts = points(landmarks.rightEyebrow)
    if !leftBrowPts.isEmpty && !rightBrowPts.isEmpty {
      hasBrows = true
      let browA = center(leftBrowPts).x < center(rightBrowPts).x ? leftBrowPts : rightBrowPts
      let browB = center(leftBrowPts).x < center(rightBrowPts).x ? rightBrowPts : leftBrowPts

      let innerA = browA.max(by: { $0.x < $1.x })!
      let outerA = browA.min(by: { $0.x < $1.x })!
      let innerB = browB.min(by: { $0.x < $1.x })!
      let outerB = browB.max(by: { $0.x < $1.x })!

      browDropRatio = ((outerA.y - innerA.y) + (outerB.y - innerB.y)) * 0.5 / eyeDistance
      browGapRatio = ((innerA.y - a.0.y) + (innerB.y - b.0.y)) * 0.5 / eyeDistance

      let tiltScore = clamp01((browDropRatio - 0.04) / 0.09)
      let lowBrowScore = clamp01((0.20 - browGapRatio) / 0.08)
      browFurrow = clamp01(max(tiltScore, lowBrowScore))
    }
    let frownScore = clamp01((-lift - 0.03) / 0.06)
    let anger = clamp01(max(browFurrow, frownScore * 0.85))

    // Distinguish tongue-out (bright pink/red at the lower mouth, clearly redder than cheek skin)
    // from shocked open mouth (dark interior) and teethy smiles.
    var tongueOut = false
    if mouthOpen > 0.14, let pixelBuffer, let context, !innerLipBox.isNull, innerLipBox.width > 6, innerLipBox.height > 4 {
      let cheekPoint = CGPoint(x: a.0.x, y: a.0.y - eyeDistance * 0.42)
      tongueOut = Self.detectTonguePink(
        in: pixelBuffer, mouthBox: innerLipBox, cheekPoint: cheekPoint,
        eyeDistance: eyeDistance, context: context
      )
    }

    let bb = observation.boundingBox
    let faceRect = CGRect(
      x: bb.origin.x * imageSize.width,
      y: bb.origin.y * imageSize.height,
      width: bb.width * imageSize.width,
      height: bb.height * imageSize.height
    )

    return FaceFeatures(
      eyeA: a.0,
      eyeB: b.0,
      eyeOpenA: a.1,
      eyeOpenB: b.1,
      mouth: center(outerLipPts),
      mouthOpen: mouthOpen,
      smile: smile,
      anger: anger,
      mouthWidthRatio: mouthWidthRatio,
      lipLiftRatio: lift,
      browGapRatio: browGapRatio,
      browDropRatio: browDropRatio,
      hasBrows: hasBrows,
      tongueOut: tongueOut,
      faceRect: faceRect,
      faceContour: points(landmarks.faceContour)
    )
  }

  /// Compares the strict inner mouth cavity against the user's cheek skin to detect
  /// an actual pink/red tongue (bright + redder than skin) vs a dark open `:O` mouth.
  private static func detectTonguePink(
    in pixelBuffer: CVPixelBuffer,
    mouthBox: CGRect,
    cheekPoint: CGPoint,
    eyeDistance: CGFloat,
    context: CIContext
  ) -> Bool {
    let source = CIImage(cvPixelBuffer: pixelBuffer)
    let sRGB = CGColorSpace(name: CGColorSpace.sRGB)

    func sampleStats(_ rect: CGRect) -> (luma: Float, redness: Float, darkShare: Float)? {
      let clipped = rect.intersection(source.extent)
      guard clipped.width > 2, clipped.height > 2 else { return nil }
      let grid = 12
      let cropped = source.cropped(to: clipped)
        .transformed(by: CGAffineTransform(translationX: -clipped.minX, y: -clipped.minY))
        .transformed(by: CGAffineTransform(
          scaleX: CGFloat(grid) / clipped.width, y: CGFloat(grid) / clipped.height))
      var rgba = [UInt8](repeating: 0, count: grid * grid * 4)
      context.render(
        cropped, toBitmap: &rgba, rowBytes: grid * 4,
        bounds: CGRect(x: 0, y: 0, width: grid, height: grid),
        format: .RGBA8, colorSpace: sRGB
      )
      let total = grid * grid
      var sumLuma: Float = 0, sumRed: Float = 0
      var darkCount = 0
      for i in 0..<total {
        let r = Float(rgba[i * 4]) / 255
        let g = Float(rgba[i * 4 + 1]) / 255
        let b = Float(rgba[i * 4 + 2]) / 255
        let luma = 0.299 * r + 0.587 * g + 0.114 * b
        sumLuma += luma
        sumRed += r - (g + b) * 0.5
        if max(r, max(g, b)) < 0.28 { darkCount += 1 }
      }
      return (sumLuma / Float(total), sumRed / Float(total), Float(darkCount) / Float(total))
    }

    // Focus on the lower-center of the mouth and just over the lower lip where a tongue sits
    // (avoiding the dark roof of the mouth above).
    let innerRect = CGRect(
      x: mouthBox.minX + mouthBox.width * 0.25,
      y: mouthBox.minY - mouthBox.height * 0.15,
      width: mouthBox.width * 0.50,
      height: mouthBox.height * 0.70
    )
    let cheekR = eyeDistance * 0.14
    let cheekRect = CGRect(x: cheekPoint.x - cheekR, y: cheekPoint.y - cheekR, width: cheekR * 2, height: cheekR * 2)

    guard let mouth = sampleStats(innerRect), let skin = sampleStats(cheekRect) else { return false }

    // An open mouth can look red too. A protruding tongue is also well lit
    // relative to the cheek, unlike the inside of an open mouth.
    guard mouth.darkShare < 0.20, mouth.luma >= skin.luma * 0.64 else { return false }

    return mouth.redness > skin.redness + 0.022 && mouth.redness > 0.085
  }
}
