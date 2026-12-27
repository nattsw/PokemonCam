import CoreGraphics
import CoreImage
import Foundation

enum DittoMode: String, CaseIterable {
  /// Option 1: Remove the whole person silhouette and place a large classic Ditto
  /// sitting on the bottom of the frame.
  case fullBody = "full-body"
  /// Ditto transformed into Bulbasaur, sitting in the tall grass.
  case bulbasaur = "bulbasaur"
  case charmander = "charmander"
  case squirtle
  case shiny

  var isBlob: Bool { self == .fullBody || self == .shiny }
  /// Option 2: Erase only the face (including glasses) and draw Ditto's eyes & mouth on it.
  case faceOnly = "face-only"

  var nextCharacter: DittoMode {
    switch self {
    case .fullBody: return .bulbasaur
    case .bulbasaur: return .charmander
    case .charmander: return .squirtle
    case .squirtle, .shiny: return .fullBody
    case .faceOnly: return .faceOnly
    }
  }
}

/// Renders either a full-body classic Ditto or a Ditto-face-only Transform effect,
/// reacting to facial expressions (neutral, tongue, sleepy, mild smile, big smile, smile+eyes closed).
final class DittoRenderer {
  // Vibrant plush-lavender Ditto palette (matching the reference photo).
  private static let topHighlightColor = CGColor(srgbRed: 0.84, green: 0.74, blue: 1.00, alpha: 1)
  private static let bodyColor = CGColor(srgbRed: 0.70, green: 0.53, blue: 0.96, alpha: 1)
  private static let shadowColor = CGColor(srgbRed: 0.52, green: 0.35, blue: 0.82, alpha: 1)
  private static let deepBaseColor = CGColor(srgbRed: 0.38, green: 0.24, blue: 0.66, alpha: 1)
  private static let highlightColor = CGColor(srgbRed: 0.95, green: 0.91, blue: 1.00, alpha: 0.42)
  private static let outlineColor = CGColor(srgbRed: 0.36, green: 0.23, blue: 0.56, alpha: 1)
  private static let shinyOutline = CGColor(srgbRed: 0.10, green: 0.37, blue: 0.54, alpha: 1)
  private static let shinyColors = [
    CGColor(srgbRed: 0.67, green: 0.94, blue: 1, alpha: 1),
    CGColor(srgbRed: 0.38, green: 0.83, blue: 1, alpha: 1),
    CGColor(srgbRed: 0.20, green: 0.68, blue: 0.91, alpha: 1),
    CGColor(srgbRed: 0.12, green: 0.49, blue: 0.74, alpha: 1),
  ] as CFArray

  private static let inkColor = CGColor(srgbRed: 0.16, green: 0.12, blue: 0.20, alpha: 1)
  private static let tongueColor = CGColor(srgbRed: 0.88, green: 0.24, blue: 0.36, alpha: 1)
  private static let tongueCreaseColor = CGColor(srgbRed: 0.62, green: 0.14, blue: 0.24, alpha: 1)
  private static let sleepyMouthColor = CGColor(srgbRed: 0.84, green: 0.31, blue: 0.33, alpha: 1)
  private static let shockedMouthFill = CGColor(srgbRed: 0.90, green: 0.55, blue: 0.43, alpha: 1)
  private static let blushColor = CGColor(srgbRed: 0.98, green: 0.53, blue: 0.55, alpha: 1)
  private static let joyYellowFill = CGColor(srgbRed: 1.0, green: 0.91, blue: 0.58, alpha: 1)
  private static let joyYellowStroke = CGColor(srgbRed: 0.96, green: 0.78, blue: 0.32, alpha: 1)
  private static let flashColor = CGColor(srgbRed: 0.93, green: 0.78, blue: 0.97, alpha: 1)

  // Painterly Pokémon meadow & tall-grass palette (matching the grass reference image).
  private static let grassDeep = CGColor(srgbRed: 0.16, green: 0.35, blue: 0.24, alpha: 1)
  private static let grassDark = CGColor(srgbRed: 0.23, green: 0.45, blue: 0.31, alpha: 1)
  private static let grassMid = CGColor(srgbRed: 0.31, green: 0.56, blue: 0.36, alpha: 1)
  private static let grassLight = CGColor(srgbRed: 0.46, green: 0.71, blue: 0.39, alpha: 1)
  private static let grassSunlit = CGColor(srgbRed: 0.62, green: 0.82, blue: 0.44, alpha: 1)
  private static let groundShadow = CGColor(srgbRed: 0.08, green: 0.20, blue: 0.13, alpha: 0.55)

  private let workContext = CIContext(options: [.cacheIntermediates: false])

  /// - Parameters:
  ///   - mask: person segmentation mask at any resolution
  ///   - amount: 0 shows the original frame, 1 is fully Ditto
  func compose(
    source: CIImage,
    mask: CIImage?,
    face: FaceFeatures?,
    amount: CGFloat,
    time: TimeInterval,
    mode: DittoMode = .fullBody,
    expressionOverride: DittoExpression? = nil,
    rememberedRoom: CIImage? = nil,
    transition: CharacterTransition? = nil
  ) -> CIImage {
    let extent = source.extent
    guard amount > 0.001, extent.width > 0, extent.height > 0 else { return source }

    let expression = expressionOverride ?? face?.expression ?? .neutral

    switch mode {
    case .fullBody, .shiny, .bulbasaur, .charmander, .squirtle:
      return composeCharacter(
        source: source, mask: mask, face: face, amount: amount, time: time,
        expression: expression, character: mode, rememberedRoom: rememberedRoom, transition: transition)
    case .faceOnly:
      return composeFaceOnly(
        source: source, face: face, amount: amount, time: time, expression: expression)
    }
  }

  // MARK: - Full-body characters (Ditto & Ditto Bulbasaur) sitting in the wild grass

  private func composeCharacter(
    source: CIImage,
    mask: CIImage?,
    face: FaceFeatures?,
    amount: CGFloat,
    time: TimeInterval,
    expression: DittoExpression,
    character: DittoMode,
    rememberedRoom: CIImage?,
    transition: CharacterTransition?
  ) -> CIImage {
    let extent = source.extent
    var backdrop = source

    if let mask, mask.extent.width > 0, mask.extent.height > 0 {
      let scaledMask = mask
        .transformed(by: CGAffineTransform(translationX: -mask.extent.minX, y: -mask.extent.minY))
        .transformed(by: CGAffineTransform(
          scaleX: extent.width / mask.extent.width, y: extent.height / mask.extent.height))
        .transformed(by: CGAffineTransform(translationX: extent.minX, y: extent.minY))

      let dilatedMask = scaledMask.clampedToExtent()
        .applyingFilter("CIMorphologyMaximum", parameters: [kCIInputRadiusKey: 22])
        .cropped(to: extent)

      let featheredMask = dilatedMask.clampedToExtent()
        .applyingGaussianBlur(sigma: 6)
        .cropped(to: extent)

      let fallback = inpaintHole(source: source, holeMask: dilatedMask, extent: extent)
        ?? source.clampedToExtent().applyingGaussianBlur(sigma: 48).cropped(to: extent)
      let cleanRoom = rememberedRoom?.composited(over: fallback) ?? fallback

      // Keep the real camera hidden through the poof, then reveal it with the grass exit.
      let bgFade = transition?.exiting == true ? 1 - (transition?.grassRemoval ?? 0) : clamp01(amount * 1.4)
      let scaledPersonMask = featheredMask.applyingFilter("CIColorMatrix", parameters: [
        "inputRVector": CIVector(x: bgFade, y: 0, z: 0, w: 0),
        "inputGVector": CIVector(x: bgFade, y: 0, z: 0, w: 0),
        "inputBVector": CIVector(x: bgFade, y: 0, z: 0, w: 0),
        "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 1),
      ])

      backdrop = cleanRoom.applyingFilter("CIBlendWithMask", parameters: [
        kCIInputBackgroundImageKey: source,
        kCIInputMaskImageKey: scaledPersonMask,
      ]).cropped(to: extent)
    }

    guard let sprite = renderCharacterInGrass(
      extent: extent, face: face, amount: amount, time: time,
      expression: expression, character: character, transition: transition
    ) else { return backdrop }

    return sprite.composited(over: backdrop).cropped(to: extent)
  }

  private func renderCharacterInGrass(
    extent: CGRect,
    face: FaceFeatures?,
    amount: CGFloat,
    time: TimeInterval,
    expression: DittoExpression,
    character: DittoMode,
    transition: CharacterTransition?
  ) -> CIImage? {
    let width = Int(extent.width)
    let height = Int(extent.height)
    guard width > 0, height > 0,
      let space = CGColorSpace(name: CGColorSpace.sRGB),
      let ctx = CGContext(
        data: nil,
        width: width,
        height: height,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: space,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
      )
    else { return nil }

    ctx.translateBy(x: -extent.minX, y: -extent.minY)
    ctx.setShouldAntialias(true)
    ctx.setAllowsAntialiasing(true)
    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)

    // Fit the resting silhouette from the grass to the smoothed crown, including Ditto's
    // curved outline and the small transparent margins in the other vector view boxes.
    let bottomY = extent.minY + extent.height * 0.055
    let heightInRadii: CGFloat = character.isBlob ? 1.69 : 1.845
    let measuredHeight = face.map { $0.crownY - bottomY } ?? extent.height * 0.70
    let restingHeight = min(extent.height * 0.90, max(extent.height * 0.30, measuredHeight))
    let baseRadius = min(extent.width * 0.39, restingHeight / heightInRadii)
    let anchorX: CGFloat
    let roll: CGFloat
    let talkBounce: CGFloat

    if let face {
      let eyeMidX = (face.eyeA.x + face.eyeB.x) * 0.5
      let margin = baseRadius * 0.68
      anchorX = min(max(eyeMidX, extent.minX + margin), extent.maxX - margin)
      roll = max(-0.45, min(0.45, face.roll))

      // Subtle bounce when talking.
      let talkEnergy = clamp01((face.mouthOpen - 0.14) / 0.45)
      talkBounce = talkEnergy * 0.025 * CGFloat(abs(sin(time * 7.0)))
    } else {
      anchorX = extent.midX
      roll = 0
      talkBounce = 0
    }

    let exiting = transition?.exiting == true
    let spriteScale = exiting ? 1 : 0.45 + 0.55 * easeOutBack(amount)
    let alpha: CGFloat = exiting ? 1 : clamp01(amount * 1.8)
    let radius = baseRadius * spriteScale

    // Head tracking already follows nods. Add only idle breathing, sway and expression motion.
    let breathe = CGFloat(sin(time * 2.0))
    let joyBounce: CGFloat = expression == .bigSmile ? 0.018 * CGFloat(abs(sin(time * 4.2))) : 0
    let stretchY = 1.0 - 0.018 * breathe + talkBounce + joyBounce
    let stretchX = 1.0 / sqrt(max(0.85, stretchY))
    let idleSway = 0.014 * CGFloat(sin(time * 1.2))

    // Sit Ditto comfortably on top of the wild grass patch near the bottom of the frame.
    let squash = transition?.squash ?? 0
    let lift = (transition?.lift ?? 0) * extent.height / 540
    // Keep the bulb and ears inside the frame during the bounce, even up close.
    let headroom = max(0, extent.maxY - bottomY - lift - extent.height * 0.015)
    let bodyHeight = radius * stretchY * (1 - squash) * (character.isBlob ? 1.70 : 1.85)
    let growth = transition.map { min($0.scale, max(1, headroom / bodyHeight)) } ?? 1
    let center = CGPoint(x: anchorX, y: bottomY + lift + radius * 0.85 * stretchY * growth * (1 - squash))

    // Back layer: wild Pokémon grass patch & ground shadow behind Ditto.
    let removal = transition?.grassRemoval ?? 0
    ctx.saveGState()
    ctx.translateBy(x: 0, y: -extent.height * 0.38 * removal)
    drawWildGrassBack(in: ctx, space: space, extent: extent, anchorX: anchorX, bottomY: bottomY,
                      radius: radius * growth * (character == .charmander ? 0.78 : 1), alpha: alpha * (1 - removal), time: time)
    ctx.restoreGState()
    transition?.draw(in: ctx, extent: extent, anchorX: anchorX, bottomY: bottomY, foreground: false)

    // Brief lavender Transform glow during transition.
    let flashIntensity = transition == nil ? sin(amount * .pi) : 0
    if flashIntensity > 0.02 {
      ctx.saveGState()
      ctx.translateBy(x: center.x, y: center.y)
      let glowRadius = baseRadius * (1.2 + 0.3 * (1 - flashIntensity))
      let colors = [
        Self.flashColor.copy(alpha: 0.7 * flashIntensity)!,
        Self.flashColor.copy(alpha: 0.0)!,
      ] as CFArray
      if let gradient = CGGradient(colorsSpace: space, colors: colors, locations: [0, 1]) {
        ctx.drawRadialGradient(
          gradient, startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: glowRadius,
          options: []
        )
      }
      ctx.restoreGState()
    }

    if growth == 0 {
      transition?.draw(in: ctx, extent: extent, anchorX: anchorX, bottomY: bottomY, foreground: true)
      return ctx.makeImage().map {
        CIImage(cgImage: $0).transformed(by: CGAffineTransform(translationX: extent.minX, y: extent.minY))
      }
    }
    ctx.saveGState()
    ctx.setAlpha(alpha)
    ctx.translateBy(x: center.x, y: center.y)
    ctx.rotate(by: roll * 0.35 + idleSway)
    ctx.scaleBy(x: stretchX * growth * (1 + squash), y: stretchY * growth * (1 - squash))

    if !character.isBlob {
      drawIllustratedDitto(
        character, in: ctx, space: space, radius: radius, roll: roll,
        time: time, expression: expression
      )
    } else {
      let bodyPath = makeClassicDittoPath(
        radius: radius, time: time, expression: expression, talkBounce: talkBounce)

      // 1. Soft 3D plush-vinyl shading (radial highlight on crown -> vibrant purple -> deep violet base).
      ctx.saveGState()
      ctx.addPath(bodyPath)
      ctx.clip()

      let bodyGradColors = character == .shiny ? Self.shinyColors : [
        Self.topHighlightColor,
        Self.bodyColor,
        Self.shadowColor,
        Self.deepBaseColor,
      ] as CFArray
      if let grad = CGGradient(colorsSpace: space, colors: bodyGradColors, locations: [0.0, 0.45, 0.82, 1.0]) {
        ctx.drawLinearGradient(
          grad,
          start: CGPoint(x: -radius * 0.15, y: radius * 0.92),
          end: CGPoint(x: radius * 0.10, y: -radius * 0.88),
          options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
        )
      }

      // Soft radial ambient glow across the upper chest/crown for plush 3D volume.
      let glowColors = [
        Self.highlightColor,
        Self.highlightColor.copy(alpha: 0.0)!,
      ] as CFArray
      if let radial = CGGradient(colorsSpace: space, colors: glowColors, locations: [0, 1]) {
        ctx.drawRadialGradient(
          radial,
          startCenter: CGPoint(x: -radius * 0.18, y: radius * 0.58), startRadius: 0,
          endCenter: CGPoint(x: -radius * 0.18, y: radius * 0.58), endRadius: radius * 0.75,
          options: []
        )
        ctx.drawRadialGradient(
          radial,
          startCenter: CGPoint(x: -radius * 0.78, y: radius * 0.42), startRadius: 0,
          endCenter: CGPoint(x: -radius * 0.78, y: radius * 0.42), endRadius: radius * 0.34,
          options: []
        )
        ctx.drawRadialGradient(
          radial,
          startCenter: CGPoint(x: radius * 0.80, y: radius * 0.24), startRadius: 0,
          endCenter: CGPoint(x: radius * 0.80, y: radius * 0.24), endRadius: radius * 0.32,
          options: []
        )
      }
      ctx.restoreGState()

      // 2. Very subtle soft edge definition (no harsh cartoon outline).
      ctx.addPath(bodyPath)
      let ink = character == .shiny ? Self.shinyOutline : Self.outlineColor
      ctx.setStrokeColor(ink)
      ctx.setLineWidth(max(1.5, radius * 0.019))
      ctx.strokePath()

      // 3. Facial expression positioned in the upper-middle of Ditto.
      ctx.saveGState()
      ctx.translateBy(x: 0, y: radius * 0.32)
      ctx.rotate(by: roll * 0.42)
      drawExpression(
        in: ctx,
        space: space,
        eyeSpacing: radius * 0.44,
        expression: expression,
        showJoyFlowers: true,
        flowerRadius: radius,
        time: time,
        outline: ink
      )
      ctx.restoreGState()
    }

    ctx.restoreGState()

    transition?.draw(in: ctx, extent: extent, anchorX: anchorX, bottomY: bottomY, foreground: true)

    // Front layer: a few grass tufts peeking in front of Ditto's base.
    drawWildGrassFront(in: ctx, extent: extent, anchorX: anchorX, bottomY: bottomY,
                       radius: radius, alpha: alpha, time: time)

    return ctx.makeImage().map {
      CIImage(cgImage: $0).transformed(by: CGAffineTransform(translationX: extent.minX, y: extent.minY))
    }
  }

  /// Draws a painterly Pokémon meadow floor with a dense, feathery tall-grass ridge
  /// spanning horizontally across the bottom ~28% of the frame, keeping your room visible above.
  private func drawWildGrassBack(
    in ctx: CGContext,
    space: CGColorSpace,
    extent: CGRect,
    anchorX: CGFloat,
    bottomY: CGFloat,
    radius: CGFloat,
    alpha: CGFloat,
    time: TimeInterval
  ) {
    ctx.saveGState()
    ctx.setAlpha(alpha)

    let w = extent.width
    let h = extent.height
    let horizonY = extent.minY + h * 0.17

    // Deterministic pseudo-random helper so tufts look organic without frame flicker.
    func hash(_ n: Int) -> CGFloat {
      let x = sin(Double(n) * 12.9898 + 78.233) * 43758.5453
      return CGFloat(x - floor(x))
    }

    // 1. Dense, feathery 3-layer tall-grass hedge along the meadow horizon.
    let layers: [(count: Int, minH: CGFloat, maxH: CGFloat, width: CGFloat, yOff: CGFloat, cA: CGColor, cB: CGColor)] = [
      (68, 0.08, 0.17, 0.022, 0.00, Self.grassSunlit, Self.grassLight),
      (74, 0.06, 0.13, 0.020, -0.01, Self.grassLight, Self.grassMid),
      (64, 0.04, 0.09, 0.019, -0.015, Self.grassDark, Self.grassDeep),
    ]

    for (li, layer) in layers.enumerated() {
      for i in 0..<layer.count {
        let seed = li * 1000 + i * 17
        let jitterX = (hash(seed) - 0.5) * (w / CGFloat(layer.count)) * 0.9
        let bx = extent.minX + (CGFloat(i) + 0.5) / CGFloat(layer.count) * w + jitterX
        // Gentle clumping so tufts rise and dip organically like real tall grass.
        let clump = 0.72 + 0.42 * CGFloat(sin(Double(bx / w) * 19.0 + Double(li) * 1.3) * 0.5 + 0.5)
        let bladeH = h * (layer.minH + hash(seed + 1) * (layer.maxH - layer.minH)) * clump
        let bladeW = w * layer.width * (0.75 + hash(seed + 2) * 0.55)
        let leanDir = (hash(seed + 3) - 0.5) * 2.0
        let sway = CGFloat(sin(time * 1.4 + Double(i) * 0.35 + Double(li))) * w * 0.004
        let color = hash(seed + 4) > 0.45 ? layer.cA : layer.cB

        drawGrassBlade(
          in: ctx,
          base: CGPoint(x: bx, y: horizonY + h * layer.yOff - h * 0.015),
          width: bladeW,
          height: bladeH,
          lean: leanDir * bladeH * 0.42 + sway,
          color: color
        )
      }
    }

    // 2. Painterly meadow ground floor spanning edge-to-edge below the tall grass.
    let groundRect = CGRect(x: extent.minX, y: extent.minY, width: w, height: horizonY - extent.minY + h * 0.01)
    ctx.saveGState()
    ctx.clip(to: groundRect)

    let groundColors = [Self.grassDark, Self.grassMid, Self.grassDark, Self.grassDeep] as CFArray
    if let grad = CGGradient(colorsSpace: space, colors: groundColors, locations: [0.0, 0.42, 0.78, 1.0]) {
      ctx.drawLinearGradient(
        grad,
        start: CGPoint(x: extent.midX, y: groundRect.maxY),
        end: CGPoint(x: extent.midX, y: extent.minY),
        options: []
      )
    }

    // Soft horizontal dappled grass-texture strokes across the meadow floor.
    for i in 0..<28 {
      let seed = 4000 + i * 23
      let sx = extent.minX + hash(seed) * w
      let sy = extent.minY + hash(seed + 1) * groundRect.height
      let sw = w * (0.10 + hash(seed + 2) * 0.16)
      let sh = h * (0.012 + hash(seed + 3) * 0.018)
      let isLight = hash(seed + 4) > 0.48
      let strokeColor = (isLight ? Self.grassLight : Self.grassDeep).copy(alpha: isLight ? 0.22 : 0.26)!
      ctx.setFillColor(strokeColor)
      ctx.fillEllipse(in: CGRect(x: sx - sw * 0.5, y: sy - sh * 0.5, width: sw, height: sh))
    }

    // Soft shadowed seam right along the base of the tall grass.
    let seamColors = [
      Self.grassDeep.copy(alpha: 0.55)!,
      Self.grassDeep.copy(alpha: 0.0)!,
    ] as CFArray
    if let seam = CGGradient(colorsSpace: space, colors: seamColors, locations: [0, 1]) {
      ctx.drawLinearGradient(
        seam,
        start: CGPoint(x: extent.midX, y: groundRect.maxY),
        end: CGPoint(x: extent.midX, y: groundRect.maxY - h * 0.045),
        options: []
      )
    }
    ctx.restoreGState()

    // 3. Soft dark contact shadow hugging Ditto's bottom curve on the grass.
    ctx.setFillColor(Self.groundShadow)
    ctx.fillEllipse(in: CGRect(
      x: anchorX - radius * 0.88,
      y: bottomY - radius * 0.055,
      width: radius * 1.76,
      height: radius * 0.13
    ))

    ctx.restoreGState()
  }

  private func drawWildGrassFront(
    in ctx: CGContext,
    extent: CGRect,
    anchorX: CGFloat,
    bottomY: CGFloat,
    radius: CGFloat,
    alpha: CGFloat,
    time: TimeInterval
  ) {
    // Keep Ditto cleanly visible on the painterly lawn, just like the reference image.
  }

  private func drawGrassBlade(
    in ctx: CGContext, base: CGPoint, width: CGFloat, height: CGFloat, lean: CGFloat, color: CGColor
  ) {
    let tip = CGPoint(x: base.x + lean, y: base.y + height)
    let path = CGMutablePath()
    path.move(to: CGPoint(x: base.x - width * 0.5, y: base.y))
    path.addQuadCurve(
      to: tip,
      control: CGPoint(x: base.x - width * 0.2 + lean * 0.35, y: base.y + height * 0.55)
    )
    path.addQuadCurve(
      to: CGPoint(x: base.x + width * 0.5, y: base.y),
      control: CGPoint(x: base.x + width * 0.2 + lean * 0.45, y: base.y + height * 0.50)
    )
    path.closeSubpath()
    ctx.addPath(path)
    ctx.setFillColor(color)
    ctx.fillPath()
  }

  // MARK: - Illustrated characters

  private func drawIllustratedDitto(
    _ character: DittoMode, in ctx: CGContext, space: CGColorSpace,
    radius r: CGFloat, roll: CGFloat, time: TimeInterval, expression: DittoExpression
  ) {
    let art: any VectorArt.Type
    let xOffset, faceHeight, weight: CGFloat
    switch character {
    case .squirtle:
      (art, xOffset, faceHeight, weight) = (SquirtleArt.self, -0.106, 0.68, 0.64)
    case .charmander:
      (art, xOffset, faceHeight, weight) = (CharmanderArt.self, -0.015, 0.64, 0.58)
    case .bulbasaur:
      (art, xOffset, faceHeight, weight) = (BulbasaurArt.self, -0.057, 0.394, 0.51)
    default: return
    }
    let drawH = r * 1.88
    let drawW = drawH * (art.size.width / art.size.height)
    let drawRect = CGRect(x: -drawW * 0.5, y: -r * 0.88, width: drawW, height: drawH)
    art.draw(in: ctx, rect: drawRect, time: time)

    ctx.saveGState()
    let faceCenter = CGPoint(x: drawW * xOffset, y: drawRect.minY + drawH * faceHeight)
    ctx.translateBy(x: faceCenter.x, y: faceCenter.y)
    ctx.rotate(by: roll * 0.25)
    drawExpression(
      in: ctx,
      space: space,
      eyeSpacing: character == .bulbasaur ? drawW * 0.27 : drawH * (character == .squirtle ? 0.225 : 0.28),
      expression: expression,
      showJoyFlowers: true,
      flowerRadius: r * 0.95,
      time: time,
      lineScale: weight,
      outline: art.outline
    )
    ctx.restoreGState()
  }

  /// Canonical Ditto silhouette matching the grass reference image:
  /// soft, plump rounded lobes (raised left arm, two gentle crown bumps, chubby right arm,
  /// tucked waist, and wide pillowy base).
  private func makeClassicDittoPath(
    radius r: CGFloat, time: TimeInterval, expression: DittoExpression, talkBounce: CGFloat
  ) -> CGPath {
    let waveSpeed = (expression == .bigSmile || expression == .angry) ? 4.2 : 2.2
    let waveAmp: CGFloat = expression == .bigSmile ? 0.05 : (expression == .angry ? 0.045 : 0.032)
    let leftWiggle = CGFloat(sin(time * waveSpeed)) * waveAmp
    let rightWiggle = CGFloat(sin(time * waveSpeed + 1.4)) * waveAmp
    let crownWobble = CGFloat(sin(time * 1.8 + 0.7)) * 0.012
    let joyLift: CGFloat = expression == .bigSmile ? 0.055 : 0
    let angryLift: CGFloat = expression == .angry ? 0.28 : 0
    let sleepyDroop: CGFloat = expression == .sleepy ? -0.065 : 0
    let leftShift = leftWiggle + joyLift + angryLift + sleepyDroop + talkBounce * 0.5
    let rightShift = rightWiggle + joyLift + angryLift + sleepyDroop + talkBounce * 0.5

    // Plump, cloud-soft Ditto silhouette matching the plush reference photo:
    // wide rounded horizontal-ish arms, soft double-hill crown, gentle waist, chubby base.
    let pts: [CGPoint] = [
      CGPoint(x: -0.54, y: 0.52),                    // gentle valley between left crown & left arm
      CGPoint(x: -0.78, y: 0.56 + leftShift),        // left arm top-round cap
      CGPoint(x: -0.94, y: 0.45 + leftShift),        // left arm outer-top round
      CGPoint(x: -0.93, y: 0.26 + leftShift * 0.7),  // left arm outer-bottom round
      CGPoint(x: -0.76, y: 0.04),                    // soft left waist
      CGPoint(x: -0.84, y: -0.34),                   // left plump hip
      CGPoint(x: -0.92, y: -0.66),                   // bottom-left rounded corner
      CGPoint(x: -0.64, y: -0.83),                   // bottom-left base
      CGPoint(x: -0.22, y: -0.85),                   // bottom-mid-left base
      CGPoint(x: 0.22, y: -0.85),                    // bottom-mid-right base
      CGPoint(x: 0.66, y: -0.83),                    // bottom-right base
      CGPoint(x: 0.92, y: -0.64),                    // bottom-right rounded corner
      CGPoint(x: 0.84, y: -0.28),                    // right plump hip
      CGPoint(x: 0.77, y: 0.04),                     // soft right waist
      CGPoint(x: 0.94, y: 0.18 + rightShift * 0.7),  // right arm outer-bottom round
      CGPoint(x: 0.95, y: 0.34 + rightShift),        // right arm outer-top round
      CGPoint(x: 0.78, y: 0.42 + rightShift),        // right arm top-round cap
      CGPoint(x: 0.55, y: 0.46),                     // gentle valley between right arm & right crown
      CGPoint(x: 0.36, y: 0.70 - crownWobble),       // right crown right slope
      CGPoint(x: 0.18, y: 0.75 - crownWobble),       // right crown top dome
      CGPoint(x: 0.00, y: 0.69),                     // very shallow crown dip
      CGPoint(x: -0.20, y: 0.82 + crownWobble),      // left crown top dome
      CGPoint(x: -0.38, y: 0.74 + crownWobble),      // left crown left slope
    ].map { CGPoint(x: $0.x * r, y: $0.y * r) }

    let path = CGMutablePath()
    let n = pts.count
    path.move(to: pts[0])
    for i in 0..<n {
      let p0 = pts[(i - 1 + n) % n]
      let p1 = pts[i]
      let p2 = pts[(i + 1) % n]
      let p3 = pts[(i + 2) % n]
      let c1 = CGPoint(x: p1.x + (p2.x - p0.x) / 6, y: p1.y + (p2.y - p0.y) / 6)
      let c2 = CGPoint(x: p2.x - (p3.x - p1.x) / 6, y: p2.y - (p3.y - p1.y) / 6)
      path.addCurve(to: p2, control1: c1, control2: c2)
    }
    path.closeSubpath()
    return path
  }

  // MARK: - Option 2: Face-only Ditto (clean skin-matched face + glasses removal + Ditto face)

  private func composeFaceOnly(
    source: CIImage,
    face: FaceFeatures?,
    amount: CGFloat,
    time: TimeInterval,
    expression: DittoExpression
  ) -> CIImage {
    let extent = source.extent
    guard let face else { return source }

    let d = face.eyeDistance
    let roll = face.roll
    let eyeMid = CGPoint(x: (face.eyeA.x + face.eyeB.x) * 0.5, y: (face.eyeA.y + face.eyeB.y) * 0.5)
    let right = CGPoint(x: cos(roll), y: sin(roll))
    let up = CGPoint(x: -sin(roll), y: cos(roll))

    func offset(_ p: CGPoint, _ r: CGFloat, _ u: CGFloat) -> CGPoint {
      CGPoint(x: p.x + right.x * r + up.x * u, y: p.y + right.y * r + up.y * u)
    }

    // Sample clean skin patches starting with the forehead right above the eyes (most reliable
    // unobstructed skin), plus lower cheeks and chin for natural top-to-bottom lighting.
    let patchR = max(6, d * 0.12)
    let forehead = sampleSkinRGB(in: source, center: offset(eyeMid, 0, 0.65 * d), radius: patchR)
    let leftCheek = sampleSkinRGB(in: source, center: offset(face.eyeA, -0.08 * d, -0.68 * d), radius: patchR)
    let rightCheek = sampleSkinRGB(in: source, center: offset(face.eyeB, 0.08 * d, -0.68 * d), radius: patchR)
    let chin = sampleSkinRGB(in: source, center: offset(face.mouth, 0, -0.38 * d), radius: patchR * 0.85)

    // Prefer forehead as the anchor color so the top edge melts seamlessly into the forehead.
    let samples = [forehead, leftCheek, rightCheek, chin].compactMap { $0 }
    let baseRGB: (r: CGFloat, g: CGFloat, b: CGFloat)
    if let forehead {
      baseRGB = forehead
    } else if !samples.isEmpty {
      let rs = samples.map(\.r).sorted()
      let gs = samples.map(\.g).sorted()
      let bs = samples.map(\.b).sorted()
      let mid = samples.count / 2
      baseRGB = (rs[mid], gs[mid], bs[mid])
    } else {
      baseRGB = (0.72, 0.56, 0.48)
    }

    func blendTowardBase(_ s: (r: CGFloat, g: CGFloat, b: CGFloat)?, weight: CGFloat = 0.55) -> (r: CGFloat, g: CGFloat, b: CGFloat) {
      guard let s else { return baseRGB }
      let baseLuma = 0.299 * baseRGB.r + 0.587 * baseRGB.g + 0.114 * baseRGB.b
      let sLuma = 0.299 * s.r + 0.587 * s.g + 0.114 * s.b
      if abs(sLuma - baseLuma) > 0.18 { return baseRGB }
      return (
        baseRGB.r * (1 - weight) + s.r * weight,
        baseRGB.g * (1 - weight) + s.g * weight,
        baseRGB.b * (1 - weight) + s.b * weight
      )
    }
    let topRGB = baseRGB
    let bottomRGB = blendTowardBase(chin ?? leftCheek ?? rightCheek, weight: 0.65)
    let leftRGB = blendTowardBase(leftCheek, weight: 0.45)
    let rightRGB = blendTowardBase(rightCheek, weight: 0.45)

    guard let overlay = renderCleanFaceOverlay(
      source: source,
      extent: extent,
      face: face,
      topRGB: topRGB,
      bottomRGB: bottomRGB,
      leftRGB: leftRGB,
      rightRGB: rightRGB,
      alpha: clamp01(amount * 1.5),
      expression: expression,
      time: time
    ) else { return source }

    return overlay.composited(over: source).cropped(to: extent)
  }

  /// Samples the brightest-60% pixels in a small patch (rejecting dark hair/glasses/shadows)
  /// to get an accurate skin color reading.
  private func sampleSkinRGB(
    in source: CIImage, center: CGPoint, radius: CGFloat
  ) -> (r: CGFloat, g: CGFloat, b: CGFloat)? {
    let rect = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
      .intersection(source.extent)
    guard rect.width > 2, rect.height > 2,
      let sRGB = CGColorSpace(name: CGColorSpace.sRGB)
    else { return nil }

    let grid = 10
    let cropped = source.cropped(to: rect)
      .transformed(by: CGAffineTransform(translationX: -rect.minX, y: -rect.minY))
      .transformed(by: CGAffineTransform(
        scaleX: CGFloat(grid) / rect.width, y: CGFloat(grid) / rect.height))
    var rgba = [UInt8](repeating: 0, count: grid * grid * 4)
    workContext.render(
      cropped, toBitmap: &rgba, rowBytes: grid * 4,
      bounds: CGRect(x: 0, y: 0, width: grid, height: grid),
      format: .RGBA8, colorSpace: sRGB
    )

    var pixels: [(luma: CGFloat, r: CGFloat, g: CGFloat, b: CGFloat)] = []
    pixels.reserveCapacity(grid * grid)
    for i in 0..<(grid * grid) {
      let r = CGFloat(rgba[i * 4]) / 255
      let g = CGFloat(rgba[i * 4 + 1]) / 255
      let b = CGFloat(rgba[i * 4 + 2]) / 255
      let luma = 0.299 * r + 0.587 * g + 0.114 * b
      // Reject dark pixels (hair, glasses rims, deep shadows) and blown-out white glare.
      if luma > 0.22 && luma < 0.94 && r >= g * 0.92 && r >= b * 0.92 {
        pixels.append((luma, r, g, b))
      }
    }
    guard pixels.count >= 12 else { return nil }
    pixels.sort { $0.luma < $1.luma }
    let lo = pixels.count * 25 / 100
    let hi = max(lo + 1, pixels.count * 75 / 100)
    let slice = pixels[lo..<hi]
    let inv = 1.0 / CGFloat(slice.count)
    return (
      slice.reduce(0) { $0 + $1.r } * inv,
      slice.reduce(0) { $0 + $1.g } * inv,
      slice.reduce(0) { $0 + $1.b } * inv
    )
  }

  /// Builds a crisp, smooth skin-shaded face mask from Vision's `faceContour` (staying inside
  /// the hairline & ears while covering glasses, eyes, brows, nose, and mouth), then draws
  /// Ditto's crisp expression right on top.
  private func renderCleanFaceOverlay(
    source: CIImage,
    extent: CGRect,
    face: FaceFeatures,
    topRGB: (r: CGFloat, g: CGFloat, b: CGFloat),
    bottomRGB: (r: CGFloat, g: CGFloat, b: CGFloat),
    leftRGB: (r: CGFloat, g: CGFloat, b: CGFloat),
    rightRGB: (r: CGFloat, g: CGFloat, b: CGFloat),
    alpha: CGFloat,
    expression: DittoExpression,
    time: TimeInterval
  ) -> CIImage? {
    let w = Int(extent.width)
    let h = Int(extent.height)
    guard w > 0, h > 0,
      let space = CGColorSpace(name: CGColorSpace.sRGB)
    else { return nil }

    let d = face.eyeDistance
    let roll = face.roll
    let eyeMid = CGPoint(x: (face.eyeA.x + face.eyeB.x) * 0.5, y: (face.eyeA.y + face.eyeB.y) * 0.5)
    let right = CGPoint(x: cos(roll), y: sin(roll))
    let up = CGPoint(x: -sin(roll), y: cos(roll))

    func offset(_ p: CGPoint, _ r: CGFloat, _ u: CGFloat) -> CGPoint {
      CGPoint(x: p.x + right.x * r + up.x * u, y: p.y + right.y * r + up.y * u)
    }

    // 1. Render a generously sized face contour mask covering glasses frames, brows, eyes,
    // nose, and mouth, with a soft feathered edge that melts into the forehead & jawline.
    guard let maskCtx = CGContext(
      data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { return nil }

    maskCtx.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1))
    maskCtx.fill(CGRect(x: 0, y: 0, width: w, height: h))
    maskCtx.translateBy(x: -extent.minX, y: -extent.minY)
    maskCtx.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))

    if face.faceContour.count >= 8 {
      var contour = face.faceContour
      if let first = contour.first, let last = contour.last, first.x > last.x {
        contour.reverse()
      }
      // Expand slightly outward so glasses temples/frames are completely covered.
      let faceCenter = offset(eyeMid, 0, -0.30 * d)
      let pts: [CGPoint] = contour.map { p in
        CGPoint(
          x: faceCenter.x + (p.x - faceCenter.x) * 1.07,
          y: faceCenter.y + (p.y - faceCenter.y) * 1.04
        )
      }
      let topRight = offset(eyeMid, 0.98 * d, 0.98 * d)
      let topMid = offset(eyeMid, 0, 1.24 * d)
      let topLeft = offset(eyeMid, -0.98 * d, 0.98 * d)

      let path = CGMutablePath()
      path.move(to: pts[0])
      for p in pts.dropFirst() { path.addLine(to: p) }
      path.addQuadCurve(to: topMid, control: topRight)
      path.addQuadCurve(to: pts[0], control: topLeft)
      path.closeSubpath()
      maskCtx.addPath(path)
      maskCtx.fillPath()
    } else {
      let faceCenter = offset(eyeMid, 0, -0.20 * d)
      maskCtx.saveGState()
      maskCtx.translateBy(x: faceCenter.x, y: faceCenter.y)
      maskCtx.rotate(by: roll)
      maskCtx.fillEllipse(in: CGRect(x: -d * 1.15, y: -d * 1.22, width: d * 2.30, height: d * 2.48))
      maskCtx.restoreGState()
    }

    guard let rawMaskCG = maskCtx.makeImage() else { return nil }
    let feather = max(7, d * 0.11)
    let maskCI = CIImage(cgImage: rawMaskCG)
      .transformed(by: CGAffineTransform(translationX: extent.minX, y: extent.minY))
      .clampedToExtent()
      .applyingGaussianBlur(sigma: feather)
      .cropped(to: extent)

    // 2. Render top-to-bottom (forehead -> chin) + left-to-right skin fill, then softly
    // blend in ambient blurred lighting from the real frame so it matches your skin seamlessly
    // without letting eyes or glasses ghost through.
    guard let skinCtx = CGContext(
      data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { return nil }

    skinCtx.translateBy(x: -extent.minX, y: -extent.minY)
    let topColor = CGColor(srgbRed: topRGB.r, green: topRGB.g, blue: topRGB.b, alpha: 1)
    let bottomColor = CGColor(srgbRed: bottomRGB.r, green: bottomRGB.g, blue: bottomRGB.b, alpha: 1)
    if let vGrad = CGGradient(colorsSpace: space, colors: [topColor, bottomColor] as CFArray, locations: [0, 1]) {
      skinCtx.drawLinearGradient(
        vGrad,
        start: offset(eyeMid, 0, 0.72 * d),
        end: offset(eyeMid, 0, -1.05 * d),
        options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
      )
    }

    let leftColor = CGColor(srgbRed: leftRGB.r, green: leftRGB.g, blue: leftRGB.b, alpha: 0.35)
    let rightColor = CGColor(srgbRed: rightRGB.r, green: rightRGB.g, blue: rightRGB.b, alpha: 0.35)
    if let hGrad = CGGradient(colorsSpace: space, colors: [leftColor, rightColor] as CFArray, locations: [0, 1]) {
      skinCtx.drawLinearGradient(
        hGrad,
        start: offset(eyeMid, -1.0 * d, 0),
        end: offset(eyeMid, 1.0 * d, 0),
        options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
      )
    }

    guard let skinCG = skinCtx.makeImage() else { return nil }
    let baseSkinCI = CIImage(cgImage: skinCG)
      .transformed(by: CGAffineTransform(translationX: extent.minX, y: extent.minY))

    // Blend 22% of heavily-blurred source lighting into the skin fill so real room shadows
    // and warmth carry across naturally while keeping eyes/glasses completely hidden.
    let ambientSkin = source.clampedToExtent()
      .applyingGaussianBlur(sigma: max(18, d * 0.28))
      .cropped(to: extent)
    let skinCI = ambientSkin.applyingFilter("CIBlendWithMask", parameters: [
      kCIInputBackgroundImageKey: baseSkinCI,
      kCIInputMaskImageKey: CIImage(color: CIColor(red: 0.22, green: 0.22, blue: 0.22, alpha: 1)).cropped(to: extent),
    ]).cropped(to: extent)

    // Apply the feathered face mask as the alpha channel of the skin layer.
    let clearBG = CIImage(color: CIColor(red: 0, green: 0, blue: 0, alpha: 0)).cropped(to: extent)
    let scaledMask = maskCI.applyingFilter("CIColorMatrix", parameters: [
      "inputRVector": CIVector(x: alpha, y: 0, z: 0, w: 0),
      "inputGVector": CIVector(x: alpha, y: 0, z: 0, w: 0),
      "inputBVector": CIVector(x: alpha, y: 0, z: 0, w: 0),
      "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 1),
    ])
    let maskedSkin = skinCI.applyingFilter("CIBlendWithMask", parameters: [
      kCIInputBackgroundImageKey: clearBG,
      kCIInputMaskImageKey: scaledMask,
    ]).cropped(to: extent)

    // 3. Draw crisp Ditto face features on top of the clean blank face.
    guard let faceCtx = CGContext(
      data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { return maskedSkin }

    faceCtx.translateBy(x: -extent.minX, y: -extent.minY)
    faceCtx.setShouldAntialias(true)
    faceCtx.setAllowsAntialiasing(true)
    faceCtx.setLineCap(.round)
    faceCtx.setLineJoin(.round)
    faceCtx.setAlpha(alpha)

    let anchor = offset(eyeMid, 0, -0.18 * d)
    faceCtx.saveGState()
    faceCtx.translateBy(x: anchor.x, y: anchor.y)
    faceCtx.rotate(by: roll)
    drawExpression(
      in: faceCtx,
      space: space,
      eyeSpacing: d * 1.04,
      expression: expression,
      showJoyFlowers: true,
      flowerRadius: d * 1.50,
      time: time
    )
    faceCtx.restoreGState()

    guard let faceCG = faceCtx.makeImage() else { return maskedSkin }
    let faceCI = CIImage(cgImage: faceCG)
      .transformed(by: CGAffineTransform(translationX: extent.minX, y: extent.minY))

    return faceCI.composited(over: maskedSkin).cropped(to: extent)
  }

  // MARK: - Shared Ditto Facial Expressions

  /// Draws Ditto's eyes, mouth, blush, tongue, or joy flowers centered around (0, 0).
  /// `eyeSpacing` is the full distance between the two eyes.
  private func drawExpression(
    in ctx: CGContext,
    space: CGColorSpace,
    eyeSpacing s: CGFloat,
    expression: DittoExpression,
    showJoyFlowers: Bool,
    flowerRadius: CGFloat,
    time: TimeInterval,
    lineScale: CGFloat = 1.0,
    outline: CGColor? = nil
  ) {
    // Keep the outline hue but give small facial features slightly more contrast.
    let characterInk = outline.map { color -> CGColor in
      guard let rgb = color.components, rgb.count == 4 else { return color }
      return CGColor(srgbRed: rgb[0] * 0.9, green: rgb[1] * 0.9, blue: rgb[2] * 0.9, alpha: color.alpha)
    }
    let ink = characterInk ?? Self.inkColor
    let halfEye = s * 0.5
    let eyeY = s * 0.16
    let mouthY = -s * 0.14
    let dotR = max(2.0, s * 0.085 * lineScale)
    let strokeW = max(1.6, s * 0.062 * lineScale)

    // 1. Optional shy blush (mild smile reference image).
    if expression == .mildSmile {
      for side: CGFloat in [-1, 1] {
        let bx = side * (halfEye + s * 0.24)
        let by = (eyeY + mouthY) * 0.5
        let br = s * 0.26
        let colors = [
          Self.blushColor.copy(alpha: 0.72)!,
          Self.blushColor.copy(alpha: 0.0)!,
        ] as CFArray
        if let grad = CGGradient(colorsSpace: space, colors: colors, locations: [0, 1]) {
          ctx.drawRadialGradient(
            grad, startCenter: CGPoint(x: bx, y: by), startRadius: 0,
            endCenter: CGPoint(x: bx, y: by), endRadius: br, options: []
          )
        }
      }
    }

    // 2. Eyes.
    for side: CGFloat in [-1, 1] {
      let ex = side * halfEye
      switch expression {
      case .neutral, .tongue, .mildSmile, .shocked:
        ctx.setFillColor(ink)
        ctx.fillEllipse(in: CGRect(x: ex - dotR, y: eyeY - dotR, width: dotR * 2, height: dotR * 2))

      case .sleepy:
        // Small downward-curved sleepy arcs (moon Ditto reference).
        ctx.setStrokeColor(ink)
        ctx.setLineWidth(strokeW)
        ctx.move(to: CGPoint(x: ex - dotR * 1.4, y: eyeY + dotR * 0.25))
        ctx.addQuadCurve(
          to: CGPoint(x: ex + dotR * 1.4, y: eyeY + dotR * 0.25),
          control: CGPoint(x: ex, y: eyeY - dotR * 1.15)
        )
        ctx.strokePath()

      case .smileEyesClosed:
        // Cute resting curved closed eyes (purple smiling Ditto reference).
        ctx.setStrokeColor(ink)
        ctx.setLineWidth(strokeW)
        ctx.move(to: CGPoint(x: ex - dotR * 1.35, y: eyeY + dotR * 0.35))
        ctx.addQuadCurve(
          to: CGPoint(x: ex + dotR * 1.35, y: eyeY + dotR * 0.35),
          control: CGPoint(x: ex, y: eyeY - dotR * 1.35)
        )
        ctx.strokePath()

      case .bigSmile:
        // Happy upward-curved dashes (*joy* reference).
        ctx.setStrokeColor(ink)
        ctx.setLineWidth(strokeW * 1.05)
        ctx.move(to: CGPoint(x: ex - dotR * 1.5, y: eyeY - dotR * 0.2))
        ctx.addQuadCurve(
          to: CGPoint(x: ex + dotR * 1.5, y: eyeY - dotR * 0.2),
          control: CGPoint(x: ex, y: eyeY + dotR * 0.95)
        )
        ctx.strokePath()

      case .angry:
        // Small crisp `>  <` eyes (left eye `>`, right eye `<`).
        ctx.setStrokeColor(ink)
        ctx.setLineWidth(strokeW * 1.05)
        let tipX = ex - side * dotR * 1.15
        let backX = ex + side * dotR * 1.05
        ctx.move(to: CGPoint(x: backX, y: eyeY + dotR * 1.05))
        ctx.addLine(to: CGPoint(x: tipX, y: eyeY))
        ctx.addLine(to: CGPoint(x: backX, y: eyeY - dotR * 1.05))
        ctx.strokePath()
      }
    }

    // 3. Mouth.
    switch expression {
    case .neutral:
      // Classic wide, very shallow thin Ditto smile (grass Ditto reference).
      let hw = s * 0.82
      ctx.setStrokeColor(ink)
      ctx.setLineWidth(strokeW)
      ctx.move(to: CGPoint(x: -hw, y: mouthY + s * 0.04))
      ctx.addQuadCurve(
        to: CGPoint(x: hw, y: mouthY + s * 0.04),
        control: CGPoint(x: 0, y: mouthY - s * 0.14)
      )
      ctx.strokePath()

    case .mildSmile:
      // Gentle shy upturned smile.
      let hw = s * 0.78
      ctx.setStrokeColor(ink)
      ctx.setLineWidth(strokeW)
      ctx.move(to: CGPoint(x: -hw, y: mouthY + s * 0.06))
      ctx.addQuadCurve(
        to: CGPoint(x: hw, y: mouthY + s * 0.06),
        control: CGPoint(x: 0, y: mouthY - s * 0.20)
      )
      ctx.strokePath()

    case .bigSmile:
      // Wide, super happy upturned smile (*joy* reference).
      let hw = s * 0.90
      ctx.setStrokeColor(ink)
      ctx.setLineWidth(strokeW * 1.05)
      ctx.move(to: CGPoint(x: -hw, y: mouthY + s * 0.12))
      ctx.addQuadCurve(
        to: CGPoint(x: hw, y: mouthY + s * 0.12),
        control: CGPoint(x: 0, y: mouthY - s * 0.30)
      )
      ctx.strokePath()

    case .smileEyesClosed:
      // Wide happy curved smile (purple smiling Ditto reference).
      let hw = s * 0.86
      ctx.setStrokeColor(ink)
      ctx.setLineWidth(strokeW)
      ctx.move(to: CGPoint(x: -hw, y: mouthY + s * 0.10))
      ctx.addQuadCurve(
        to: CGPoint(x: hw, y: mouthY + s * 0.10),
        control: CGPoint(x: 0, y: mouthY - s * 0.28)
      )
      ctx.strokePath()

    case .sleepy:
      // Face-only mode retains its pink sleepy mouth.
      let pw = s * 0.54
      let ph = s * 0.13
      let pill = CGRect(x: -pw * 0.5, y: mouthY - ph * 0.5, width: pw, height: ph)
      ctx.setFillColor(characterInk ?? Self.sleepyMouthColor)
      ctx.addPath(CGPath(roundedRect: pill, cornerWidth: ph * 0.5, cornerHeight: ph * 0.5, transform: nil))
      ctx.fillPath()

    case .tongue:
      // Wide thin smile + cute red-pink tongue sticking out with center crease (tongue reference).
      let hw = s * 0.78
      let tongueW = s * 0.40
      let tongueH = s * 0.34
      let tongueTop = mouthY - s * 0.02

      let tonguePath = CGMutablePath()
      tonguePath.move(to: CGPoint(x: -tongueW * 0.5, y: tongueTop))
      tonguePath.addCurve(
        to: CGPoint(x: tongueW * 0.5, y: tongueTop),
        control1: CGPoint(x: -tongueW * 0.52, y: tongueTop - tongueH * 1.25),
        control2: CGPoint(x: tongueW * 0.52, y: tongueTop - tongueH * 1.25)
      )
      tonguePath.closeSubpath()

      ctx.addPath(tonguePath)
      ctx.setFillColor(Self.tongueColor)
      ctx.fillPath()

      ctx.addPath(tonguePath)
      ctx.setStrokeColor(characterInk ?? Self.tongueCreaseColor)
      ctx.setLineWidth(max(1.5, strokeW * 0.6))
      ctx.strokePath()

      // Little vertical crease down the middle of the tongue.
      ctx.setStrokeColor(Self.tongueCreaseColor)
      ctx.setLineWidth(max(1.5, strokeW * 0.55))
      ctx.move(to: CGPoint(x: 0, y: tongueTop - s * 0.02))
      ctx.addLine(to: CGPoint(x: 0, y: tongueTop - tongueH * 0.55))
      ctx.strokePath()

      // Smile line across the top of the tongue.
      ctx.setStrokeColor(ink)
      ctx.setLineWidth(strokeW)
      ctx.move(to: CGPoint(x: -hw, y: mouthY + s * 0.06))
      ctx.addQuadCurve(
        to: CGPoint(x: hw, y: mouthY + s * 0.06),
        control: CGPoint(x: 0, y: mouthY - s * 0.10)
      )
      ctx.strokePath()

    case .angry:
      // Wide downward frown (angry Ditto plush reference).
      let hw = s * 0.78
      ctx.setStrokeColor(ink)
      ctx.setLineWidth(strokeW * 1.05)
      ctx.move(to: CGPoint(x: -hw, y: mouthY - s * 0.10))
      ctx.addQuadCurve(
        to: CGPoint(x: hw, y: mouthY - s * 0.10),
        control: CGPoint(x: 0, y: mouthY + s * 0.18)
      )
      ctx.strokePath()

    case .shocked:
      // Soft, almost square opening with a raised tongue and a dark upper lip.
      ctx.saveGState()
      ctx.translateBy(x: 0, y: mouthY)
      ctx.scaleBy(x: s * 0.46, y: s * 0.40)
      let opening = CGMutablePath()
      opening.move(to: CGPoint(x: -0.5, y: 0.04))
      opening.addCurve(to: CGPoint(x: -0.02, y: 0.5), control1: CGPoint(x: -0.5, y: 0.39), control2: CGPoint(x: -0.36, y: 0.5))
      opening.addCurve(to: CGPoint(x: 0.49, y: 0.04), control1: CGPoint(x: 0.37, y: 0.5), control2: CGPoint(x: 0.49, y: 0.39))
      opening.addCurve(to: CGPoint(x: 0.08, y: -0.49), control1: CGPoint(x: 0.51, y: -0.39), control2: CGPoint(x: 0.42, y: -0.49))
      opening.addCurve(to: CGPoint(x: -0.5, y: 0.04), control1: CGPoint(x: -0.31, y: -0.49), control2: CGPoint(x: -0.5, y: -0.33))
      opening.closeSubpath()
      ctx.saveGState()
      ctx.addPath(opening)
      ctx.clip()
      ctx.setFillColor(characterInk ?? CGColor(srgbRed: 0.32, green: 0.16, blue: 0.12, alpha: 1))
      ctx.fill(opening.boundingBox)
      ctx.setFillColor(Self.shockedMouthFill)
      ctx.fillEllipse(in: CGRect(x: -0.38, y: -0.62, width: 0.94, height: 0.91))
      ctx.restoreGState()
      ctx.addPath(opening)
      ctx.setStrokeColor(ink)
      ctx.setLineWidth(strokeW / (s * 0.43))
      ctx.strokePath()
      ctx.restoreGState()
    }

    // 4. Optional floating yellow flowers for bigSmile (*joy* reference).
    if expression == .bigSmile && showJoyFlowers {
      let fr = flowerRadius
      let flowers: [(x: CGFloat, y: CGFloat, size: CGFloat, phase: Double)] = [
        (-0.82 * fr, 0.72 * fr, 0.11 * fr, 0.0),
        (-0.56 * fr, 0.88 * fr, 0.13 * fr, 1.3),
        (0.58 * fr, 0.86 * fr, 0.13 * fr, 2.5),
        (0.84 * fr, 0.68 * fr, 0.10 * fr, 3.8),
      ]
      for f in flowers {
        let bob = CGFloat(sin(time * 3.8 + f.phase)) * fr * 0.035
        let spin = CGFloat(sin(time * 2.2 + f.phase)) * 0.25
        drawJoyFlower(in: ctx, center: CGPoint(x: f.x, y: f.y + bob), radius: f.size, rotation: spin)
      }
    }
  }

  private func drawJoyFlower(in ctx: CGContext, center: CGPoint, radius r: CGFloat, rotation: CGFloat) {
    ctx.saveGState()
    ctx.translateBy(x: center.x, y: center.y)
    ctx.rotate(by: rotation)
    let petals = 5
    let path = CGMutablePath()
    for i in 0..<petals {
      let angle = CGFloat(i) * (2 * .pi / CGFloat(petals))
      let px = cos(angle) * r * 0.52
      let py = sin(angle) * r * 0.52
      path.addEllipse(in: CGRect(x: px - r * 0.42, y: py - r * 0.42, width: r * 0.84, height: r * 0.84))
    }
    ctx.addPath(path)
    ctx.setStrokeColor(Self.joyYellowStroke)
    ctx.setLineWidth(max(2.0, r * 0.24))
    ctx.strokePath()

    ctx.addPath(path)
    ctx.setFillColor(Self.joyYellowFill)
    ctx.fillPath()
    ctx.restoreGState()
  }

  // MARK: - Fast Pull-Push Hole Inpainting

  /// Reconstructs pixels inside `holeMask` strictly from surrounding non-hole pixels
  /// via a pull-push image pyramid so no foreground pixels bleed into the fill.
  private func inpaintHole(
    source: CIImage, holeMask: CIImage, extent: CGRect, gridWidth w: Int = 160
  ) -> CIImage? {
    let h = max(1, Int((CGFloat(w) * extent.height / extent.width).rounded()))
    let scaleX = CGFloat(w) / extent.width
    let scaleY = CGFloat(h) / extent.height
    let toGrid = CGAffineTransform(translationX: -extent.minX, y: -extent.minY)
      .concatenating(CGAffineTransform(scaleX: scaleX, y: scaleY))
    let gridBounds = CGRect(x: 0, y: 0, width: w, height: h)
    guard let sRGB = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }

    var rgba = [UInt8](repeating: 0, count: w * h * 4)
    workContext.render(
      source.transformed(by: toGrid),
      toBitmap: &rgba, rowBytes: w * 4, bounds: gridBounds,
      format: .RGBA8, colorSpace: sRGB
    )

    var maskBytes = [UInt8](repeating: 0, count: w * h * 4)
    workContext.render(
      holeMask.transformed(by: toGrid),
      toBitmap: &maskBytes, rowBytes: w * 4, bounds: gridBounds,
      format: .RGBA8, colorSpace: sRGB
    )

    struct Level {
      let w: Int
      let h: Int
      var r: [Float]
      var g: [Float]
      var b: [Float]
      var a: [Float]
    }

    let count = w * h
    var base = Level(
      w: w, h: h,
      r: [Float](repeating: 0, count: count),
      g: [Float](repeating: 0, count: count),
      b: [Float](repeating: 0, count: count),
      a: [Float](repeating: 0, count: count)
    )
    var isHole = [Bool](repeating: false, count: count)
    var knownCount = 0

    for i in 0..<count {
      let hole = maskBytes[i * 4] > 24
      isHole[i] = hole
      if !hole {
        base.r[i] = Float(rgba[i * 4])
        base.g[i] = Float(rgba[i * 4 + 1])
        base.b[i] = Float(rgba[i * 4 + 2])
        base.a[i] = 1
        knownCount += 1
      }
    }
    guard knownCount > 0 else { return nil }

    var levels = [base]
    while let cur = levels.last, cur.w > 1 || cur.h > 1 {
      let nw = max(1, (cur.w + 1) / 2)
      let nh = max(1, (cur.h + 1) / 2)
      var next = Level(
        w: nw, h: nh,
        r: [Float](repeating: 0, count: nw * nh),
        g: [Float](repeating: 0, count: nw * nh),
        b: [Float](repeating: 0, count: nw * nh),
        a: [Float](repeating: 0, count: nw * nh)
      )
      for y in 0..<nh {
        let sy0 = y * 2
        let sy1 = min(cur.h - 1, sy0 + 1)
        for x in 0..<nw {
          let sx0 = x * 2
          let sx1 = min(cur.w - 1, sx0 + 1)
          var sr: Float = 0, sg: Float = 0, sb: Float = 0, sa: Float = 0
          let indices = [sy0 * cur.w + sx0, sy0 * cur.w + sx1, sy1 * cur.w + sx0, sy1 * cur.w + sx1]
          for idx in indices {
            let wgt = cur.a[idx]
            if wgt > 0 {
              sr += cur.r[idx] * wgt
              sg += cur.g[idx] * wgt
              sb += cur.b[idx] * wgt
              sa += wgt
            }
          }
          let dst = y * nw + x
          if sa > 0 {
            next.r[dst] = sr / sa
            next.g[dst] = sg / sa
            next.b[dst] = sb / sa
            next.a[dst] = min(1, sa)
          }
        }
      }
      levels.append(next)
    }

    for li in stride(from: levels.count - 2, through: 0, by: -1) {
      let coarse = levels[li + 1]
      var fine = levels[li]
      for y in 0..<fine.h {
        let fy = (Float(y) + 0.5) * Float(coarse.h) / Float(fine.h) - 0.5
        let cy0 = max(0, min(coarse.h - 1, Int(floor(fy))))
        let cy1 = min(coarse.h - 1, cy0 + 1)
        let ty = max(0, min(1, fy - Float(cy0)))
        for x in 0..<fine.w {
          let idx = y * fine.w + x
          guard fine.a[idx] < 0.5 else { continue }
          let fx = (Float(x) + 0.5) * Float(coarse.w) / Float(fine.w) - 0.5
          let cx0 = max(0, min(coarse.w - 1, Int(floor(fx))))
          let cx1 = min(coarse.w - 1, cx0 + 1)
          let tx = max(0, min(1, fx - Float(cx0)))

          let i00 = cy0 * coarse.w + cx0
          let i10 = cy0 * coarse.w + cx1
          let i01 = cy1 * coarse.w + cx0
          let i11 = cy1 * coarse.w + cx1
          let w00 = (1 - tx) * (1 - ty)
          let w10 = tx * (1 - ty)
          let w01 = (1 - tx) * ty
          let w11 = tx * ty

          fine.r[idx] = coarse.r[i00] * w00 + coarse.r[i10] * w10 + coarse.r[i01] * w01 + coarse.r[i11] * w11
          fine.g[idx] = coarse.g[i00] * w00 + coarse.g[i10] * w10 + coarse.g[i01] * w01 + coarse.g[i11] * w11
          fine.b[idx] = coarse.b[i00] * w00 + coarse.b[i10] * w10 + coarse.b[i01] * w01 + coarse.b[i11] * w11
          fine.a[idx] = 1
        }
      }
      levels[li] = fine
    }

    var filled = levels[0]
    for _ in 0..<4 {
      var nr = filled.r, ng = filled.g, nb = filled.b
      for y in 0..<h {
        let ym = max(0, y - 1), yp = min(h - 1, y + 1)
        for x in 0..<w {
          let idx = y * w + x
          guard isHole[idx] else { continue }
          let xm = max(0, x - 1), xp = min(w - 1, x + 1)
          let l = y * w + xm, r = y * w + xp, u = ym * w + x, d = yp * w + x
          nr[idx] = (filled.r[l] + filled.r[r] + filled.r[u] + filled.r[d]) * 0.25
          ng[idx] = (filled.g[l] + filled.g[r] + filled.g[u] + filled.g[d]) * 0.25
          nb[idx] = (filled.b[l] + filled.b[r] + filled.b[u] + filled.b[d]) * 0.25
        }
      }
      filled.r = nr; filled.g = ng; filled.b = nb
    }

    for i in 0..<count {
      rgba[i * 4] = UInt8(max(0, min(255, Int(filled.r[i].rounded()))))
      rgba[i * 4 + 1] = UInt8(max(0, min(255, Int(filled.g[i].rounded()))))
      rgba[i * 4 + 2] = UInt8(max(0, min(255, Int(filled.b[i].rounded()))))
      rgba[i * 4 + 3] = 255
    }

    let data = Data(rgba)
    guard let provider = CGDataProvider(data: data as CFData),
      let cgImage = CGImage(
        width: w, height: h,
        bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4,
        space: sRGB,
        bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
        provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent
      )
    else { return nil }

    return CIImage(cgImage: cgImage)
      .transformed(by: CGAffineTransform(scaleX: extent.width / CGFloat(w), y: extent.height / CGFloat(h)))
      .transformed(by: CGAffineTransform(translationX: extent.minX, y: extent.minY))
      .cropped(to: extent)
  }

  private func easeOutBack(_ t: CGFloat) -> CGFloat {
    let c1: CGFloat = 1.45
    let c3 = c1 + 1
    let u = t - 1
    return 1 + c3 * u * u * u + c1 * u * u
  }
}
