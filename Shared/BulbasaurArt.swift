import CoreGraphics
import Foundation

struct BulbasaurArt: VectorArt {
  static let size = CGSize(width: 826, height: 674)
  let ctx: CGContext

  static let outline = color(0x436e73)
  private static let leafEdge = color(0x50805c)
  private static let leaf = gradient([color(0xc1f5ac), color(0x85db86), color(0x67b772), color(0x518a60)], [0, 0.38, 0.78, 1])
  private static let vine = gradient([color(0xb6eea2), color(0x85d889), color(0x66ae76), color(0x55865e)], [0, 0.2, 0.76, 1])
  private static let skin = gradient([color(0xa5ede3), color(0x69d4cf), color(0x63cbc8), color(0x4d9ea5)], [0, 0.4, 0.8, 1])
  private static let body = gradient([color(0x478e99), color(0x58b6bd), color(0x72d6d3)], [0, 0.57, 1])
  private static let claw = gradient([color(0xfdffff), color(0xc7e6e6)], [0, 1])
  private static let spot = color(0x45a5a2)
  private static let shine = gradient([color(0xffffff, alpha: 0.45), color(0xffffff, alpha: 0)], [0, 1])

  func draw(time: TimeInterval) {
    ctx.setStrokeColor(Self.leafEdge)
    ctx.setLineWidth(3.5)
    let lift = CGFloat(6 * sin(time * 2.1))
    let sway = CGFloat(5 * sin(time * 1.7))
    // The left loop passes behind the bulb. Move its bend, not its attachment.
    move(120, 250); curve(4, 302 - lift, -66, 430 - lift, 102, 452)
    line(121, 411); curve(24, 409 - lift, 36, 319 - lift, 112, 323); shade(Self.vine)
    move(139, 196); curve(24, 299, 85, 451, 131, 459); line(660, 458)
    curve(699, 373, 697, 263, 611, 184); line(511, 97); quad(497, 55, 512, 16)
    quad(489, 26, 469, 58); quad(415, 12, 398, 3); quad(356, 43, 319, 63)
    quad(299, 17, 276, 14); quad(284, 55, 266, 82); quad(210, 115, 139, 196)
    shade(Self.leaf, center: point(0.48, 0.15), radius: 0.8)
    move(178, 166); curve(222, 101, 312, 92, 330, 6); quad(382, 67, 389, 147)
    line(345, 210); shade(Self.leaf, center: point(0.54, 0.23))
    move(382, 155); quad(398, 66, 467, 9); curve(486, 93, 544, 107, 586, 166)
    line(445, 221); shade(Self.leaf, center: point(0.35, 0.21))
    highlight(Self.shine, x: 304, y: 85, width: 22, height: 53, angle: 36)
    highlight(Self.shine, x: 433, y: 77, width: 20, height: 48, angle: 26)

    // Curled vine with a rounded tip and a separate inner fold.
    move(608, 192); curve(739, 245, 691, 406, 743, 416)
    curve(820, 431, 696 + sway, 204 + lift, 781 + sway, 199 + lift)
    curve(845 + sway, 200 + lift, 815, 322, 807, 394)
    curve(794, 500, 702, 491, 681, 394); quad(678, 388, 675, 394)
    curve(699, 311, 643, 226, 608, 192); shade(Self.vine)
    move(809, 373); curve(800, 329, 780 + sway, 253 + lift, 799 + sway, 257 + lift)
    curve(817 + sway, 262 + lift, 809 + sway, 304 + lift, 794 + sway, 292 + lift); ctx.strokePath()
    highlight(Self.shine, x: 771 + sway, y: 239 + lift, width: 17, height: 34, angle: 16)

    ctx.setStrokeColor(Self.outline)
    ctx.setLineWidth(3.6)
    move(115, 423); curve(6, 569, 115, 636, 172, 615); line(560, 616)
    curve(667, 631, 716, 507, 619, 401); line(530, 330); line(178, 340)
    ctx.closePath()
    let rearLegs = ctx.path
    shade(Self.skin, center: point(0.47, 0.35), stroke: false)
    ctx.saveGState()
    if let rearLegs { ctx.addPath(rearLegs); ctx.clip() }
    move(54, 480); curve(118, 483, 116, 554, 55, 561); spot()
    move(687, 457); curve(629, 461, 639, 541, 690, 536); spot()
    ctx.restoreGState()
    if let rearLegs { ctx.addPath(rearLegs); ctx.strokePath() }
    move(123, 600); quad(61, 641, 129, 625); quad(115, 639, 165, 627); line(144, 601); shade(Self.claw)
    move(623, 600); quad(684, 635, 624, 624); quad(635, 637, 587, 626); line(601, 598); shade(Self.claw)

    move(139, 422); curve(90, 515, 132, 632, 199, 663); quad(221, 666, 254, 650)
    line(259, 612); quad(370, 659, 484, 615); line(488, 650); quad(521, 666, 554, 658)
    curve(630, 623, 657, 494, 604, 406); line(310, 310); shade(Self.body)
    move(260, 613); quad(260, 573, 256, 540); move(484, 615); quad(483, 570, 474, 540); ctx.strokePath()
    move(121, 538); curve(161, 504, 191, 586, 142, 591); quad(130, 575, 121, 538); spot()
    ctx.addEllipse(in: CGRect(x: 551, y: 527, width: 54, height: 60)); spot()
    highlight(Self.shine, x: 177, y: 563, width: 33, height: 76, angle: -20)
    highlight(Self.shine, x: 517, y: 579, width: 26, height: 56, angle: 14)
    move(191, 660); quad(208, 623, 225, 662); quad(225, 683, 191, 660); shade(Self.claw)
    move(242, 660); quad(246, 618, 275, 660); quad(275, 664, 242, 660); shade(Self.claw)
    move(473, 657); quad(494, 616, 505, 656); quad(479, 663, 473, 657); shade(Self.claw)
    move(521, 658); quad(536, 622, 554, 658); quad(524, 686, 521, 658); shade(Self.claw)

    // Ears sit behind the curved forehead.
    move(135, 277); curve(107, 230, 97, 130, 119, 125); quad(187, 115, 249, 157)
    line(204, 287); shade(Self.skin, center: point(0.22, 0.18))
    move(474, 158); quad(556, 117, 605, 134); curve(619, 144, 611, 226, 587, 276)
    line(492, 258); shade(Self.skin, center: point(0.43, 0.19))
    move(159, 227); curve(108, 322, 88, 414, 136, 454)
    curve(240, 540, 513, 548, 599, 442); curve(642, 390, 602, 284, 562, 226)
    quad(537, 182, 479, 155); quad(345, 106, 225, 163); quad(180, 187, 159, 227)
    shade(Self.skin, center: point(0.39, 0.28), radius: 0.73, stroke: false)
    move(159, 227); curve(108, 322, 88, 414, 136, 454); quad(174, 486, 257, 510)
    move(490, 504); quad(564, 485, 599, 442); curve(642, 390, 602, 284, 562, 226)
    move(225, 163); quad(345, 106, 479, 155); ctx.strokePath()
    highlight(Self.shine, x: 224, y: 213, width: 87, height: 41, angle: -36)
    highlight(Self.shine, x: 141, y: 168, width: 18, height: 48, angle: -26)
    highlight(Self.shine, x: 531, y: 163, width: 50, height: 22, angle: -30)
    ctx.setLineWidth(2.8)
    move(298, 230); curve(302, 207, 413, 146, 419, 177); quad(426, 237, 401, 251)
    quad(366, 280, 348, 280); quad(313, 277, 298, 230); spot()
    move(272, 254); quad(278, 249, 294, 275); quad(300, 287, 281, 286); quad(261, 283, 272, 254); spot()
    move(371, 288); quad(387, 266, 400, 290); quad(401, 308, 379, 307); quad(362, 302, 371, 288); spot()
  }

  private func spot() {
    ctx.closePath()
    ctx.setFillColor(Self.spot)
    ctx.drawPath(using: .fillStroke)
  }
}
