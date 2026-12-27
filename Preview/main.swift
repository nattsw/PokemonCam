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

var thumb = GestureHold()
var switches: [Int] = []
for tick in 0...40 {
  // A quick flash, a held thumb with one missed sample, release, then another hold.
  let visible = tick < 2 || (7...23).contains(tick) && tick != 16 || tick >= 31
  if thumb.update(visible ? .thumbsUp : nil, at: Double(tick) * 0.12) == .thumbsUp { switches.append(tick) }
}
guard switches == [11, 35] else { fail("unexpected thumb switches: \(switches)") }
print("thumb hold and release ok: \(switches)")
var peace = GestureHold()
let peaceSwitches = (0...28).filter { tick in
  let gesture: HandGesture? = (12...18).contains(tick) ? nil : .peace
  return peace.update(gesture, at: Double(tick) * 0.12) == .peace
}
precondition(peaceSwitches == [2, 21])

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
  print("\(label):", analyzer.detectTrigger(in: buffer) ? "TRIGGER" : "no trigger")
}

let pixelBuffer = makePixelBuffer(image)
let analyzer = FrameAnalyzer()
describe("plain frame", pixelBuffer)

// Red alone, without the button and belt, must not trigger a transformation.
let cardRect = CGRect(x: image.extent.width * 0.55, y: image.extent.height * 0.1,
                      width: image.extent.width * 0.3, height: image.extent.height * 0.35)
let redCard = CIImage(color: CIColor(red: 0.9, green: 0.1, blue: 0.1))
  .cropped(to: cardRect).composited(over: image)
describe("plain red card", makePixelBuffer(redCard))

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
try writeExpressionSheet(mode: .charmander, filename: "sheet-charmander.png")
try writeExpressionSheet(mode: .squirtle, filename: "sheet-squirtle.png")
try writeExpressionSheet(mode: .shiny, filename: "sheet-shiny.png")
precondition(DittoMode.fullBody.nextCharacter == .bulbasaur && DittoMode.bulbasaur.nextCharacter == .charmander
             && DittoMode.charmander.nextCharacter == .squirtle && DittoMode.squirtle.nextCharacter == .fullBody
             && DittoMode.faceOnly.nextCharacter == .faceOnly)
if face != nil {
  try writeExpressionSheet(mode: .faceOnly, filename: "sheet-face-only.png")
}
