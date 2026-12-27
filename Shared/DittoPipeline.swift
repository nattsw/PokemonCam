import CoreImage
import CoreVideo
import Foundation

/// Per-frame processing shared by the camera extension: gesture, Vision, then rendering.
final class DittoPipeline {
  let analyzer = FrameAnalyzer()
  let controller = TransformController()
  let renderer = DittoRenderer()
  let background = BackgroundMemory()
  private let hands = HandGestureDetector()

  private struct NeutralBaseline {
    var mouthWidth: CGFloat
    var lipLift: CGFloat
    var browGap: CGFloat
    var browDrop: CGFloat
    var samples: Int
  }

  private var transitionStart: TimeInterval?
  private var frameIndex = 0
  private var face: FaceFeatures?
  private var framesWithoutFace = 0
  private var eyesClosedSince: TimeInterval?
  private let eyesClosedHoldDuration: TimeInterval = 2.0
  private var baseline: NeutralBaseline?
  private var shown: DittoExpression = .neutral
  private var pending: (expression: DittoExpression, since: TimeInterval)?

  func process(_ pixelBuffer: CVPixelBuffer, now: TimeInterval, mode: DittoMode,
               switchCharacter: (HandGesture) -> DittoMode) -> CIImage {
    frameIndex += 1

    // Checking every other frame is plenty for a half-second hold.
    if frameIndex % 2 == 0,
       controller.update(triggerVisible: analyzer.detectTrigger(in: pixelBuffer), now: now) {
      transitionStart = now
    }
    if mode == .faceOnly { transitionStart = nil }

    var character = mode
    if !controller.isDitto || mode == .faceOnly {
      hands.reset()
    } else if let gesture = hands.detect(pixelBuffer, now: now) {
      character = switchCharacter(gesture)
    }
    let source = CIImage(cvPixelBuffer: pixelBuffer)
    let amount = controller.amount(at: now)
    // Vision may classify a held Poké Ball as part of the room.
    let learnRoom = background.needsSample(at: now) && !controller.triggerRecentlyVisible(at: now)
    guard amount > 0 else {
      if learnRoom {
        let mask = analyzer.personMask(in: pixelBuffer).map { CIImage(cvPixelBuffer: $0) }
        background.observe(source, mask: mask, at: now)
      }
      face = nil
      eyesClosedSince = nil
      baseline = nil
      pending = nil
      shown = .neutral
      return source
    }

    let (mask, detected) = analyzer.analyzeAppearance(of: pixelBuffer)
    if learnRoom { background.observe(source, mask: mask, at: now) }
    let expression = updateExpression(with: detected, now: now)
    return renderer.compose(
      source: source, mask: mask, face: face, amount: amount, time: now,
      mode: character, expressionOverride: expression, rememberedRoom: background.room,
      transition: CharacterTransition.at(transitionStart.map { now - $0 }, exiting: !controller.isDitto)
    )
  }

  func updateExpression(with detected: FaceFeatures?, now: TimeInterval) -> DittoExpression {
    updateFace(with: detected)
    guard detected != nil else {
      pending = nil
      if face == nil { shown = .neutral; eyesClosedSince = nil }
      return shown
    }

    let eyesClosedNow = face.map { ($0.eyeOpenA + $0.eyeOpenB) * 0.5 < 0.32 } ?? false
    if eyesClosedNow {
      if eyesClosedSince == nil { eyesClosedSince = now }
    } else {
      eyesClosedSince = nil
    }
    let eyesClosedHeld = eyesClosedSince.map { now - $0 >= eyesClosedHoldDuration } ?? false

    let expression: DittoExpression
    if let face {
      updateBaseline(with: face)
      let (smileScore, angerScore) = calibratedScores(for: face)
      expression = face.expression(
        eyesClosedHeld: eyesClosedHeld,
        smileScore: smileScore,
        angerScore: angerScore
      )
    } else {
      expression = .neutral
    }

    guard expression != shown else {
      pending = nil
      return shown
    }
    // Require sustained evidence on entry and bridge brief dropouts on exit.
    let delay: TimeInterval
    switch expression {
    case .angry: delay = 0.20
    case .tongue, .shocked: delay = 0.12
    default: delay = (shown == .tongue || shown == .shocked) ? 0.10 : 0
    }
    if pending?.expression != expression { pending = (expression, now) }
    if let candidate = pending, now - candidate.since >= delay {
      shown = expression
      pending = nil
    }
    return shown
  }

  /// Learns the user's own resting face proportions over the first ~0.5s so neutral
  /// stays neutral regardless of glasses, brow height, or resting mouth width.
  private func updateBaseline(with face: FaceFeatures) {
    guard face.mouthOpen < 0.22 else { return }
    if var b = baseline {
      if b.samples < 15 {
        let a: CGFloat = 0.18
        b.mouthWidth += (face.mouthWidthRatio - b.mouthWidth) * a
        b.lipLift += (face.lipLiftRatio - b.lipLift) * a
        if face.hasBrows {
          b.browGap += (face.browGapRatio - b.browGap) * a
          b.browDrop += (face.browDropRatio - b.browDrop) * a
        }
        b.samples += 1
        baseline = b
      }
    } else {
      baseline = NeutralBaseline(
        mouthWidth: face.mouthWidthRatio,
        lipLift: face.lipLiftRatio,
        browGap: face.browGapRatio,
        browDrop: face.browDropRatio,
        samples: 1
      )
    }
  }

  private func calibratedScores(for face: FaceFeatures) -> (smile: CGFloat, anger: CGFloat) {
    guard let b = baseline else { return (face.smile, 0) }

    let dWidth = face.mouthWidthRatio - b.mouthWidth
    let dLift = face.lipLiftRatio - b.lipLift
    let widthScore = clamp01((dWidth - 0.04) / 0.18)
    let liftScore = clamp01((dLift - 0.015) / 0.09)
    let smile = clamp01(sqrt(widthScore * liftScore))

    var browAnger: CGFloat = 0
    if face.hasBrows {
      let dBrowGap = b.browGap - face.browGapRatio      // positive when brows pull down toward eyes
      let dBrowDrop = face.browDropRatio - b.browDrop   // positive when inner brows tilt downward
      browAnger = clamp01((max(dBrowGap, dBrowDrop) - 0.02) / 0.055)
    }
    // A sustained brow furrow is enough, without requiring a downturned mouth.
    let anger = b.samples >= 15 && face.mouthOpen < 0.22 ? browAnger : 0
    return (smile, anger)
  }

  /// Smooths landmark jitter and keeps the face briefly when detection drops out.
  private func updateFace(with detected: FaceFeatures?) {
    guard let detected else {
      framesWithoutFace += 1
      if framesWithoutFace > 10 { face = nil }
      return
    }
    framesWithoutFace = 0
    face = face.map { $0.mixed(toward: detected, by: 0.30) } ?? detected
  }
}
