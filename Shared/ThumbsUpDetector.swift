import Vision

enum HandGesture { case thumbsUp, peace }

/// Sample the physical camera, not the composited character.
final class HandGestureDetector {
  private let request = VNDetectHumanHandPoseRequest()
  private var lastSample = -Double.infinity
  private var hold = GestureHold()

  func reset() {
    hold = GestureHold()
    lastSample = -.infinity
  }

  func detect(_ buffer: CVPixelBuffer, now: TimeInterval) -> HandGesture? {
    guard now - lastSample >= 0.08 else { return nil }
    lastSample = now
    let handler = VNImageRequestHandler(cvPixelBuffer: buffer, orientation: .up)
    guard (try? handler.perform([request])) != nil else { return nil }
    var gesture: HandGesture?
    for hand in request.results ?? [] {
      guard let points = try? hand.recognizedPoints(.all) else { continue }
      func point(_ joint: VNHumanHandPoseObservation.JointName) -> CGPoint? {
        guard let point = points[joint], point.confidence >= 0.25 else { return nil }
        return CGPoint(x: point.x * Double(CVPixelBufferGetWidth(buffer)),
                       y: point.y * Double(CVPixelBufferGetHeight(buffer)))
      }
      if Self.isPeace(point) { gesture = .peace; break }
      if Self.isThumbsUp(point) { gesture = .thumbsUp }
    }
    return hold.update(gesture, at: now)
  }

  static func isPeace(_ point: (VNHumanHandPoseObservation.JointName) -> CGPoint?) -> Bool {
    guard let wrist = point(.wrist), let knuckle = point(.middleMCP),
          let index = point(.indexTip), let middle = point(.middleTip),
          let indexBase = point(.indexMCP) else { return false }
    // Measure reach and separation relative to the hand, not the camera axes.
    let dx = knuckle.x - wrist.x, dy = knuckle.y - wrist.y
    let palm = hypot(dx, dy)
    guard palm > 15 else { return false }
    func reach(_ p: CGPoint) -> CGFloat {
      ((p.x - wrist.x) * dx + (p.y - wrist.y) * dy) / (palm * palm)
    }
    let spread = abs((index.x - middle.x) * dy - (index.y - middle.y) * dx) / (palm * palm)
    guard reach(index) - reach(indexBase) > 0.45, reach(middle) > 1.45,
          spread > 0.25 else { return false }

    // A curled fingertip can disappear behind the palm. Fall back to its last joint.
    let ring = point(.ringTip) ?? point(.ringDIP)
    let little = point(.littleTip) ?? point(.littleDIP)
    let folded = [ring, little].compactMap { $0 }
    return !folded.isEmpty && folded.allSatisfy {
      reach($0) < min(1.34, min(reach(index), reach(middle)) - 0.30)
    }
  }

  static func isThumbsUp(_ point: (VNHumanHandPoseObservation.JointName) -> CGPoint?) -> Bool {
    guard let thumb = point(.thumbTip), let base = point(.thumbMP),
          let wrist = point(.wrist), let middle = point(.middleMCP),
          let index = point(.indexMCP) else { return false }
    let palm = hypot(middle.x - wrist.x, middle.y - wrist.y)
    let rise = thumb.y - base.y
    guard palm > 18, rise > palm * 0.48, rise > abs(thumb.x - base.x) * 1.3,
          thumb.y > max(index.y, middle.y) + palm * 0.30 else { return false }

    // Curled fingertips stay near the fist. Reject a wave, pointing or a finger gun.
    let tips: [VNHumanHandPoseObservation.JointName] = [.indexTip, .middleTip, .ringTip, .littleTip]
    var curled = 0
    for joint in tips {
      guard let tip = point(joint) else { continue }
      guard tip.y < thumb.y - palm * 0.22,
            hypot(tip.x - wrist.x, tip.y - wrist.y) < palm * 1.48 else { return false }
      curled += 1
    }
    return curled >= 2
  }
}

struct GestureHold {
  private var candidate: HandGesture?
  private var start: TimeInterval?
  private var lastSeen = -Double.infinity
  private var latched = false

  mutating func update(_ gesture: HandGesture?, at now: TimeInterval) -> HandGesture? {
    if now - lastSeen > 0.28 { start = nil }
    guard let gesture else {
      if now - lastSeen >= 0.45 { latched = false }
      return nil
    }
    lastSeen = now
    guard !latched else { return nil }
    guard let start, candidate == gesture else {
      candidate = gesture
      self.start = now
      return nil
    }
    guard now - start >= (gesture == .peace ? 0.22 : 0.4) else { return nil }
    latched = true
    return gesture
  }
}
