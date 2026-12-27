import CoreImage
import CoreVideo
import Foundation

// Usage: ditto-preview <input image> <output dir> [trigger image]
// Runs the camera extension's effect code on a still image and writes PNGs.
// With a trigger image, also checks detection with that image held up in the frame.

func fail(_ message: String) -> Never {
  FileHandle.standardError.write(Data((message + "\n").utf8))
  exit(1)
}

func checkGestureTimeline() {
  let controller = TransformController()
  var toggles: [Double] = []
  for frame in 0..<180 {
    let t = Double(frame) / 30
    // A hold with every fourth frame missed, a brief return that must not toggle back,
    // a quick 0.3s wave that must not count, then a clean hold after the cooldown.
    let flickeryHold = (0.5..<1.6).contains(t) && frame % 4 != 0
    let visible = flickeryHold || (1.8..<2.4).contains(t) || (2.9..<3.2).contains(t) || (3.6..<4.6).contains(t)
    if controller.update(triggerVisible: visible, now: t) { toggles.append(t) }
  }
  let rounded = toggles.map { ($0 * 10).rounded() / 10 }
  guard rounded == [1.1, 4.2] else { fail("gesture timeline: expected toggles at [1.1, 4.2], got \(rounded)") }
  print("gesture timeline ok: toggles at \(rounded)")
}

checkGestureTimeline()

let args = CommandLine.arguments
guard args.count >= 3 else { fail("usage: ditto-preview <input image> <output dir>") }
let outputDir = URL(fileURLWithPath: args[2], isDirectory: true)
try FileManager.default.createDirectory(at: outputDir, withIntermediateDirectories: true)

guard let loaded = CIImage(contentsOf: URL(fileURLWithPath: args[1]), options: [.applyOrientationProperty: true])
else { fail("could not read \(args[1])") }
let image = loaded.transformed(by: CGAffineTransform(translationX: -loaded.extent.minX, y: -loaded.extent.minY))

let context = CIContext()

func makePixelBuffer(_ image: CIImage) -> CVPixelBuffer {
  var buffer: CVPixelBuffer?
  CVPixelBufferCreate(
    kCFAllocatorDefault, Int(image.extent.width), Int(image.extent.height), kCVPixelFormatType_32BGRA,
    [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &buffer)
  guard let buffer else { fail("could not allocate pixel buffer") }
  context.render(image, to: buffer)
  return buffer
}

func describe(_ label: String, _ buffer: CVPixelBuffer) {
  let r = analyzer.triggerReport(in: buffer)
  print(String(format: "%@: %@ (coverage %.3f, fill %.2f, dots %d, eyes %@)",
               label, r.isTriggered ? "TRIGGER" : "no trigger", r.coverage, r.fill, r.dots,
               r.hasEyes ? "yes" : "no"))
}

let pixelBuffer = makePixelBuffer(image)
let analyzer = FrameAnalyzer()
describe("plain frame", pixelBuffer)

// Negative check: a plain lavender card the same colour as the toy, with no eyes.
let cardRect = CGRect(x: image.extent.width * 0.55, y: image.extent.height * 0.1,
                      width: image.extent.width * 0.3, height: image.extent.height * 0.35)
let lavenderCard = CIImage(color: CIColor(red: 0.80, green: 0.61, blue: 0.87))
  .cropped(to: cardRect).composited(over: image)
describe("plain lavender card", makePixelBuffer(lavenderCard))

if args.count >= 4 {
  guard let loadedTrigger = CIImage(contentsOf: URL(fileURLWithPath: args[3])) else {
    fail("could not read \(args[3])")
  }
  // Hold the trigger up in the lower-right corner at about a third of the frame height,
  // on top of a white card like a phone screen or printout.
  let target = image.extent.height * 0.35
  let scale = target / loadedTrigger.extent.height
  let trigger = loadedTrigger
    .transformed(by: CGAffineTransform(translationX: -loadedTrigger.extent.minX, y: -loadedTrigger.extent.minY))
    .transformed(by: CGAffineTransform(scaleX: scale, y: scale))
  let origin = CGPoint(x: image.extent.width - trigger.extent.width - 40, y: 40)
  let card = CIImage(color: .white).cropped(to: CGRect(origin: origin, size: trigger.extent.size))
  let held = trigger
    .transformed(by: CGAffineTransform(translationX: origin.x, y: origin.y))
    .composited(over: card)
    .composited(over: image)
  try context.writePNGRepresentation(
    of: held, to: outputDir.appendingPathComponent("trigger-held.png"),
    format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)
  describe("trigger held up", makePixelBuffer(held))
}
let (mask, face) = analyzer.analyzeAppearance(of: pixelBuffer)
print("mask:", mask.map { "\(Int($0.extent.width))x\(Int($0.extent.height))" } ?? "none")
if let face {
  print(String(format: "face: eye distance %.0f, eyes open %.2f / %.2f, mouth open %.2f",
               face.eyeDistance, face.eyeOpenA, face.eyeOpenB, face.mouthOpen))
} else {
  print("face: none")
}

let renderer = DittoRenderer()
let source = CIImage(cvPixelBuffer: pixelBuffer)
let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!
for amount in [0.4, 0.75, 1.0] {
  let output = renderer.compose(source: source, mask: mask, face: face, amount: amount, time: 0.6)
  let url = outputDir.appendingPathComponent(String(format: "ditto-%03d.png", Int(amount * 100)))
  try context.writePNGRepresentation(of: output, to: url, format: .RGBA8, colorSpace: sRGB)
  print("wrote", url.path)
}

// Render a 4x2 contact sheet of all Ditto expressions for each applicable mode.
func writeExpressionSheet(mode: DittoMode, filename: String) throws {
  let cols = 4
  let rows = 2
  let tileW: CGFloat = 480
  let tileH = (tileW * source.extent.height / source.extent.width).rounded()
  let totalW = Int(tileW * CGFloat(cols))
  let totalH = Int(tileH * CGFloat(rows))

  guard let ctx = CGContext(
    data: nil, width: totalW, height: totalH, bitsPerComponent: 8, bytesPerRow: 0,
    space: sRGB, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
  ) else { return }

  for (idx, expr) in DittoExpression.allCases.enumerated() {
    let col = idx % cols
    let row = rows - 1 - (idx / cols)
    let rendered = renderer.compose(
      source: source, mask: mask, face: face, amount: 1.0, time: 0.6,
      mode: mode, expressionOverride: expr
    )
    if let cg = context.createCGImage(rendered, from: rendered.extent) {
      let rect = CGRect(x: CGFloat(col) * tileW, y: CGFloat(row) * tileH, width: tileW, height: tileH)
      ctx.draw(cg, in: rect)
    }
  }

  if let sheetCG = ctx.makeImage() {
    let url = outputDir.appendingPathComponent(filename)
    try context.writePNGRepresentation(of: CIImage(cgImage: sheetCG), to: url, format: .RGBA8, colorSpace: sRGB)
    print("wrote", url.path)
  }
}

try writeExpressionSheet(mode: .fullBody, filename: "sheet-full-body.png")
try writeExpressionSheet(mode: .bulbasaur, filename: "sheet-bulbasaur.png")
if face != nil {
  try writeExpressionSheet(mode: .faceOnly, filename: "sheet-face-only.png")
}
