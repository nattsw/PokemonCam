import CoreGraphics
import Foundation

struct SquirtleArt: VectorArt {
  static let size = CGSize(width: 583, height: 585)
  let ctx: CGContext

  static let outline = color(0x775657)
  private static let skin = gradient([color(0xe0f4fb), color(0xc2e2ed), color(0xbddde9), color(0x9cbbca)], [0, 0.45, 0.77, 1])
  private static let tail = gradient([color(0xd6f4ff), color(0xaacddd), color(0x93b9ce)], [0, 0.47, 1])
  private static let shell = gradient([color(0xe4a072), color(0xc27b52), color(0x9b5840)], [0, 0.63, 1])
  private static let belly = gradient([color(0xfff8e8), color(0xfbe7b8), color(0xffedc5), color(0xdfc493)], [0, 0.44, 0.78, 1])
  private static let shine = gradient([color(0xffffff, alpha: 0.46), color(0xffffff, alpha: 0)], [0, 1])

  func draw(time: TimeInterval) {
    ctx.setStrokeColor(Self.outline)
    ctx.setLineWidth(3.2)

    // Pivot the whole curl behind the shell so its spiral stays in register.
    ctx.saveGState()
    ctx.translateBy(x: 367, y: 471)
    ctx.rotate(by: 0.045 * CGFloat(sin(time * 2.4)))
    ctx.translateBy(x: -367, y: -471)
    move(357, 472); curve(416, 425, 440, 357, 520, 366)
    curve(602, 376, 589, 491, 517, 514); quad(470, 534, 355, 503)
    shade(Self.tail, center: point(0.64, 0.17), radius: 0.74)
    move(522, 512); curve(435, 525, 476, 388, 524, 435); quad(529, 440, 530, 442)
    ctx.strokePath()
    ctx.restoreGState()

    // Far foot, then the shell and its cream rim.
    move(102, 460); curve(53, 511, 87, 549, 77, 560); quad(56, 577, 73, 579)
    quad(95, 582, 158, 574); quad(168, 565, 154, 504); shade(Self.skin, center: point(0.35, 0.31))
    move(267, 271); curve(420, 260, 473, 468, 325, 529); line(231, 392); shade(Self.shell)
    move(338, 332); quad(389, 352, 410, 375); move(354, 457); quad(390, 438, 413, 395); ctx.strokePath()
    move(303, 296); quad(365, 345, 359, 469); line(328, 505)
    ctx.setFillColor(Self.color(0xfff6ef)); ctx.drawPath(using: .fillStroke)

    move(111, 272); curve(31, 415, 104, 575, 264, 547)
    curve(380, 524, 360, 385, 309, 314); line(320, 229); line(145, 220)
    shade(Self.belly, center: point(0.31, 0.39), radius: 0.63)
    ctx.setLineWidth(2.6)
    move(126, 296); quad(151, 322, 182, 338); quad(256, 319, 308, 296)
    move(182, 338); quad(175, 415, 185, 490); quad(247, 503, 300, 527)
    move(185, 490); quad(156, 499, 132, 518)
    move(102, 334); line(132, 405); quad(195, 422, 270, 407); line(320, 330)
    move(132, 405); quad(122, 443, 102, 484); move(270, 407); quad(292, 445, 319, 476)
    ctx.strokePath()
    ctx.setLineWidth(3.2)

    // Near foot.
    move(359, 454); curve(421, 506, 365, 554, 393, 569); quad(403, 579, 374, 579)
    quad(293, 584, 307, 572); curve(336, 547, 242, 507, 359, 454)
    shade(Self.skin, center: point(0.35, 0.31))
    highlight(Self.shine, x: 319, y: 500, width: 13, height: 22, angle: 24)

    // Outstretched arms.
    move(132, 253); curve(108, 255, 3, 263, 5, 280); quad(6, 284, 29, 303)
    quad(8, 308, 22, 316); quad(56, 341, 85, 348); quad(148, 326, 132, 253)
    shade(Self.skin, center: point(0.42, 0.19), radius: 0.77)
    move(322, 252); curve(273, 311, 330, 349, 330, 349); line(416, 322)
    curve(435, 313, 404, 311, 431, 281); curve(440, 266, 355, 253, 322, 252)
    shade(Self.skin, center: point(0.58, 0.23), radius: 0.72)
    move(39, 275); quad(31, 280, 39, 289); move(401, 275); quad(409, 282, 400, 289); ctx.strokePath()

    move(224, 4); curve(117, 4, 64, 72, 69, 160); curve(72, 239, 145, 275, 230, 272)
    curve(333, 270, 396, 220, 393, 140); curve(388, 47, 317, 3, 224, 4)
    shade(Self.skin, center: point(0.33, 0.22), radius: 0.76)
    highlight(Self.shine, x: 161, y: 64, width: 91, height: 39, angle: -30)
  }
}
