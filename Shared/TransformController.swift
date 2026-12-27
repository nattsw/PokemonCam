import CoreGraphics
import Foundation

/// Toggles between human and Ditto when the trigger is held in view, and animates the change.
final class TransformController {
  let holdDuration: TimeInterval = 0.6
  let cooldown: TimeInterval = 2.5
  let transitionDuration: TimeInterval = 1.0
  /// Short detection dropouts (motion blur, a hand briefly covering it) don't count as removing it.
  let dropoutGrace: TimeInterval = 0.35

  private(set) var isDitto = false
  private var visibleSince: TimeInterval?
  private var lastSeen: TimeInterval = -.infinity
  private var needsRelease = false
  private var lastToggle: TimeInterval = -.infinity

  func triggerRecentlyVisible(at now: TimeInterval) -> Bool {
    now - lastSeen <= dropoutGrace
  }

  /// Returns true when this update toggled the mode.
  @discardableResult
  func update(triggerVisible: Bool, now: TimeInterval) -> Bool {
    if triggerVisible { lastSeen = now }

    guard triggerRecentlyVisible(at: now) else {
      visibleSince = nil
      needsRelease = false
      return false
    }
    guard !needsRelease else { return false }

    let since = visibleSince ?? now
    visibleSince = since
    guard now - since >= holdDuration, now - lastToggle >= cooldown else { return false }

    isDitto.toggle()
    lastToggle = now
    visibleSince = nil
    needsRelease = true
    return true
  }

  /// 0 is fully human, 1 is fully Ditto.
  func amount(at now: TimeInterval) -> CGFloat {
    let progress = clamp01(CGFloat((now - lastToggle) / transitionDuration))
    let eased = progress * progress * (3 - 2 * progress)
    return isDitto ? eased : 1 - eased
  }
}
