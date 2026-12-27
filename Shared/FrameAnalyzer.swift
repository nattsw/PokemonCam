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
  var headTopY: CGFloat? = nil

  // Approximate the crown from the eyes if segmentation is temporarily unavailable.
  var crownY: CGFloat { headTopY ?? (eyeA.y + eyeB.y) * 0.5 + 1.7 * eyeDistance }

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
      faceContour: blendedContour,
      // Hold the last reliable height through a mask dropout. Losing the face resets it.
      headTopY: other.headTopY.map { mix(crownY, $0) } ?? headTopY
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
  private let ballDetector = PokeBallDetector()

  func detectTrigger(in pixelBuffer: CVPixelBuffer) -> Bool {
    ballDetector.detect(in: pixelBuffer, context: thumbnailContext)
  }

  func personMask(in pixelBuffer: CVPixelBuffer) -> CVPixelBuffer? {
    guard (try? segmentationHandler.perform([segmentation], on: pixelBuffer, orientation: .up)) != nil else { return nil }
    return segmentation.results?.first?.pixelBuffer
  }

  func analyzeAppearance(of pixelBuffer: CVPixelBuffer) -> (mask: CIImage?, face: FaceFeatures?) {
    let size = CGSize(
      width: CVPixelBufferGetWidth(pixelBuffer),
      height: CVPixelBufferGetHeight(pixelBuffer)
    )

    let personMask = personMask(in: pixelBuffer)

    var face: FaceFeatures?
    let handler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer, orientation: .up)
    if (try? handler.perform([faceRequest])) != nil {
      let largest = faceRequest.results?.max {
        $0.boundingBox.width * $0.boundingBox.height < $1.boundingBox.width * $1.boundingBox.height
      }
      face = largest.flatMap { Self.features(from: $0, imageSize: size, pixelBuffer: pixelBuffer, context: thumbnailContext) }
    }

    if let personMask, let detected = face {
      face?.headTopY = Self.headTop(in: personMask, face: detected, imageSize: size)
    }
    return (personMask.map { CIImage(cvPixelBuffer: $0) }, face)
  }

  /// Scan a narrow strip from the eyes up, before the background mask is expanded.
  /// A hand beside the head or separated from it by background should not change the height.
  static func headTop(in mask: CVPixelBuffer, face: FaceFeatures, imageSize: CGSize) -> CGFloat? {
    let width = CVPixelBufferGetWidth(mask), height = CVPixelBufferGetHeight(mask)
    guard imageSize.width > 0, imageSize.height > 0, face.eyeDistance > 0,
      CVPixelBufferGetPixelFormatType(mask) == kCVPixelFormatType_OneComponent8,
      CVPixelBufferLockBaseAddress(mask, .readOnly) == kCVReturnSuccess
    else { return nil }
    defer { CVPixelBufferUnlockBaseAddress(mask, .readOnly) }
    guard let pixels = CVPixelBufferGetBaseAddress(mask)?.assumingMemoryBound(to: UInt8.self) else { return nil }
    let stride = CVPixelBufferGetBytesPerRow(mask)
    let scaleX = CGFloat(width) / imageSize.width
    let scaleY = CGFloat(height) / imageSize.height
    let midX = (face.eyeA.x + face.eyeB.x) * 0.5
    let midY = (face.eyeA.y + face.eyeB.y) * 0.5
    let halfBand = face.eyeDistance * 0.32
    let left = max(0, Int((midX - halfBand) * scaleX))
    let right = min(width, Int((midX + halfBand) * scaleX) + 1)
    // Vision landmarks start at the bottom; pixel buffer row zero is at the top.
    let eyeRow = Int((imageSize.height - midY) * scaleY)
    guard left < right, (0..<height).contains(eyeRow) else { return nil }
    var top = eyeRow
    for row in (0...eyeRow).reversed() {
      let start = pixels.advanced(by: row * stride)
      var covered = 0
      for x in left..<right where start[x] >= 128 { covered += 1 }
      if covered * 2 >= right - left {
        top = row
      } else if top - row >= 2 {
        break
      }
    }
    let crown = imageSize.height - CGFloat(top) / scaleY
    let rise = (crown - midY) / face.eyeDistance
    // Reject an empty mask or a joined hand extending far above the hair.
    guard top < eyeRow, top == 0 || rise >= 0.6, rise <= 2.5 else { return nil }
    return crown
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
