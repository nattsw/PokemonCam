import CoreGraphics
import Foundation

/// The approved illustration's 373 × 531 view box, with its origin at the top left.
struct CharmanderArt: VectorArt {
  static let size = CGSize(width: 373, height: 531)
  let ctx: CGContext
  static let outline = color(0x94512f)
  private static let orange = gradient([color(0xffc17f), color(0xf5a45a), color(0xcc713e)], [0, 0.68, 1])
  private static let head = gradient([color(0xffc689), color(0xf5a95d), color(0xed994e), color(0xdc8547), color(0xcc7340)], [0, 0.5, 0.78, 0.91, 1])
  private static let gloss = gradient([color(0xfff8ed, alpha: 0.48), color(0xfff8ed, alpha: 0)], [0, 1])
  private static let belly = gradient([color(0xc78a51), color(0xffedc1), color(0xfff2c9), color(0xe2bf8b)], [0, 0.34, 0.7, 1])
  private static let pad = gradient([color(0xffefc3), color(0xecc68f)], [0, 1])
  private static let fire = gradient([color(0xe05232), color(0xff8735), color(0xec532b)], [0, 0.65, 1])

  func draw(time: TimeInterval) {
    ctx.setStrokeColor(Self.outline)
    ctx.setLineWidth(2.15)
    func skin() { shade(Self.orange, center: point(0.38, 0.34)) }

    // Tail and flame. Keep the root stationary; the tip and inner glow move out of phase.
    move(250,398); quad(325,415,337,346); quad(353,435,264,459); skin()
    let sway = CGFloat(4 * sin(time * 5.1) + 2 * sin(time * 9.7))
    let rise = CGFloat(4 * sin(time * 8.3) + 2 * sin(time * 13.1))
    move(330,368); curve(300,368,288,336,304,315); quad(310,308,310,298 + rise * 0.4)
    line(317,305); quad(318,291,328 + sway * 0.6,282 + rise * 0.6)
    quad(333 + sway,275 + rise,330 + sway,260 + rise)
    curve(348 + sway,270 + rise,347,293,352,306); line(359,299 - rise * 0.4)
    curve(353,313,372,318,369,338); quad(365,366,330,368); shade(Self.fire)
    move(332,367); curve(312,366,307,347,318,331); quad(331,315,333 + sway * 0.5,302 + rise)
    quad(337,317,347,330); curve(359,347,350,366,332,367)
    ctx.setFillColor(Self.color(0xffcb44)); ctx.fillPath()
    move(332,365); quad(315,359,326,341); quad(332,334,333 + sway * 0.3,324 + 5 * CGFloat(sin(time * 11)))
    curve(336,337,353,355,332,365); ctx.setFillColor(Self.color(0xfff19c)); ctx.fillPath()

    move(105,293); curve(74,340,52,380,56,426); quad(78,510,179,512)
    quad(286,511,294,425); curve(293,361,264,324,249,291); skin()
    move(124,303); quad(44,367,111,502); quad(172,523,235,504); quad(307,379,234,304); shade(Self.belly)

    func leg() {
      move(59,407); curve(42,411,22,423,7,437); curve(4,463,29,516,55,523)
      curve(77,530,89,516,112,502); curve(114,472,86,420,59,407); skin()
      move(23,464); quad(24,458,34,458); line(53,455); curve(70,453,81,495,72,510)
      curve(57,529,23,494,23,464); shade(Self.pad)
      move(6,446); quad(1,430,6,427); quad(12,425,21,437); quad(22,445,6,446); ctx.closePath()
      move(24,441); quad(19,440,23,421); quad(27,415,41,430); quad(48,443,24,441); ctx.closePath()
      move(47,439); quad(42,434,48,419); quad(54,413,67,429); quad(74,438,61,440); ctx.closePath()
      ctx.setFillColor(Self.color(0xfffdf6)); ctx.drawPath(using: .fillStroke)
    }
    func arm() {
      move(91,305); curve(77,322,58,365,59,389); curve(60,414,78,439,110,454)
      quad(114,456,116,445); line(130,447); line(131,433); line(141,429)
      curve(124,399,116,372,109,337); quad(112,320,121,309); skin()
    }
    leg()
    ctx.saveGState(); ctx.translateBy(x: 350, y: 3); ctx.scaleBy(x: -1, y: 1); leg(); ctx.restoreGState()
    arm()
    ctx.saveGState(); ctx.translateBy(x: 347, y: 0); ctx.scaleBy(x: -1, y: 1); arm(); ctx.restoreGState()

    move(181,3); curve(79,3,13,77,12,179); curve(10,271,84,324,179,324)
    curve(276,324,352,271,351,180); curve(350,79,288,3,181,3)
    shade(Self.head, center: point(0.36, 0.25), radius: 0.78)
    highlight(Self.gloss, x: 105, y: 64, width: 66, height: 39, angle: -33)
  }
}
