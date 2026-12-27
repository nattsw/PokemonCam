import CoreImage
import CoreMediaIO
import Foundation
import IOKit.audio
import os.log

let cameraLog = Logger(subsystem: "md.natalie.pokemoncam.CameraExtension", category: "camera")

let deviceName = "PokemonCam"
let deviceModel = "PokemonCam Ditto"
private let deviceID = UUID(uuidString: "6B2A9C1E-3F4D-4E8B-9A71-2C5D8E0F1A33")!
private let streamID = UUID(uuidString: "A3E1F7C2-8B4D-4C69-B0E5-7D2F9A6C4B18")!
private let width: Int32 = 1280
private let height: Int32 = 720
private let fps: Int32 = 30

// MARK: - Provider

final class ExtensionProviderSource: NSObject, CMIOExtensionProviderSource {
  private(set) var provider: CMIOExtensionProvider!
  private var deviceSource: ExtensionDeviceSource!

  init(clientQueue: DispatchQueue?) {
    super.init()
    provider = CMIOExtensionProvider(source: self, clientQueue: clientQueue)
    deviceSource = ExtensionDeviceSource(localizedName: deviceName)
    do {
      try provider.addDevice(deviceSource.device)
    } catch {
      fatalError("Failed to add device: \(error)")
    }
  }

  func connect(to client: CMIOExtensionClient) throws {}
  func disconnect(from client: CMIOExtensionClient) {}

  var availableProperties: Set<CMIOExtensionProperty> { [.providerManufacturer] }

  func providerProperties(forProperties properties: Set<CMIOExtensionProperty>) throws
    -> CMIOExtensionProviderProperties
  {
    let props = CMIOExtensionProviderProperties(dictionary: [:])
    if properties.contains(.providerManufacturer) { props.manufacturer = "natalie.md" }
    return props
  }

  func setProviderProperties(_ providerProperties: CMIOExtensionProviderProperties) throws {}
}

// MARK: - Device

private let modeProperty = CMIOExtensionProperty(rawValue: "4cc_dtmd_glob_0000")

final class ExtensionDeviceSource: NSObject, CMIOExtensionDeviceSource {
  private(set) var device: CMIOExtensionDevice!
  private var streamSource: ExtensionStreamSource!

  private let stateQueue = DispatchQueue(label: "md.natalie.pokemoncam.state")
  private var streamingCount = 0
  private var bufferPool: CVPixelBufferPool?
  private let capture = CameraCapture()
  private let pipeline = DittoPipeline()
  private var selectedMode: DittoMode = .fullBody {
    didSet {
      if selectedMode != .shiny && selectedMode != .faceOnly { regularMode = selectedMode }
    }
  }
  private var regularMode: DittoMode = .fullBody
  private let ciContext = CIContext(options: [.cacheIntermediates: false])

  init(localizedName: String) {
    super.init()
    device = CMIOExtensionDevice(
      localizedName: localizedName, deviceID: deviceID, legacyDeviceID: nil, source: self)

    var format: CMFormatDescription?
    CMVideoFormatDescriptionCreate(
      allocator: kCFAllocatorDefault, codecType: kCVPixelFormatType_32BGRA,
      width: width, height: height, extensions: nil, formatDescriptionOut: &format)
    guard let format else { fatalError("Failed to create format description") }

    let attributes: NSDictionary = [
      kCVPixelBufferWidthKey: width,
      kCVPixelBufferHeightKey: height,
      kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_32BGRA,
      kCVPixelBufferIOSurfacePropertiesKey: [:] as NSDictionary,
    ]
    CVPixelBufferPoolCreate(kCFAllocatorDefault, nil, attributes, &bufferPool)

    let frameDuration = CMTime(value: 1, timescale: fps)
    let streamFormat = CMIOExtensionStreamFormat(
      formatDescription: format, maxFrameDuration: frameDuration,
      minFrameDuration: frameDuration, validFrameDurations: nil)
    streamSource = ExtensionStreamSource(
      localizedName: "\(localizedName).Video", streamID: streamID,
      streamFormat: streamFormat, device: device)
    do {
      try device.addStream(streamSource.stream)
    } catch {
      fatalError("Failed to add stream: \(error)")
    }

    capture.onFrame = { [weak self] pixelBuffer in self?.send(frame: pixelBuffer) }
  }

  var availableProperties: Set<CMIOExtensionProperty> { [.deviceTransportType, .deviceModel, modeProperty] }

  func deviceProperties(forProperties properties: Set<CMIOExtensionProperty>) throws
    -> CMIOExtensionDeviceProperties
  {
    let props = CMIOExtensionDeviceProperties(dictionary: [:])
    if properties.contains(.deviceTransportType) { props.transportType = kIOAudioDeviceTransportTypeVirtual }
    if properties.contains(.deviceModel) { props.model = deviceModel }
    if properties.contains(modeProperty) {
      let current = stateQueue.sync { selectedMode.rawValue }
      props.setPropertyState(CMIOExtensionPropertyState(value: current as NSString), forProperty: modeProperty)
    }
    return props
  }

  func setDeviceProperties(_ deviceProperties: CMIOExtensionDeviceProperties) throws {
    if let raw = deviceProperties.propertiesDictionary[modeProperty]?.value as? String,
      let mode = DittoMode(rawValue: raw)
    {
      stateQueue.sync { selectedMode = mode }
      cameraLog.info("Switched Ditto mode to \(mode.rawValue, privacy: .public)")
    }
  }

  func startStreaming() {
    stateQueue.sync {
      streamingCount += 1
      if streamingCount == 1 { capture.start(excludingUniqueID: deviceID.uuidString) }
    }
  }

  func stopStreaming() {
    stateQueue.sync {
      streamingCount = max(0, streamingCount - 1)
      if streamingCount == 0 {
        capture.stop { [pipeline] in pipeline.background.reset() }
      }
    }
  }

  private func send(frame: CVPixelBuffer) {
    guard let bufferPool else { return }
    let now = CMClockGetTime(CMClockGetHostTimeClock())
    let mode = stateQueue.sync { selectedMode }
    let image = aspectFill(pipeline.process(frame, now: now.seconds, mode: mode) { gesture in
      let next = stateQueue.sync {
        // A simultaneous picker change takes precedence over the gesture.
        if selectedMode == mode && mode != .faceOnly {
          switch gesture {
          case .thumbsUp: selectedMode = regularMode.nextCharacter
          case .peace: selectedMode = mode == .shiny ? regularMode : .shiny
          }
        }
        return selectedMode
      }
      device.notifyPropertiesChanged([modeProperty: CMIOExtensionPropertyState<AnyObject>(value: next.rawValue as NSString)])
      return next
    })

    var output: CVPixelBuffer?
    guard CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, bufferPool, &output) == kCVReturnSuccess,
      let output
    else { return }
    ciContext.render(image, to: output)

    var format: CMFormatDescription?
    CMVideoFormatDescriptionCreateForImageBuffer(
      allocator: kCFAllocatorDefault, imageBuffer: output, formatDescriptionOut: &format)
    var timing = CMSampleTimingInfo(
      duration: CMTime(value: 1, timescale: fps), presentationTimeStamp: now, decodeTimeStamp: .invalid)
    var sampleBuffer: CMSampleBuffer?
    guard let format,
      CMSampleBufferCreateForImageBuffer(
        allocator: kCFAllocatorDefault, imageBuffer: output, dataReady: true,
        makeDataReadyCallback: nil, refcon: nil, formatDescription: format,
        sampleTiming: &timing, sampleBufferOut: &sampleBuffer) == noErr,
      let sampleBuffer
    else { return }

    streamSource.stream.send(
      sampleBuffer, discontinuity: [],
      hostTimeInNanoseconds: UInt64(now.seconds * Double(NSEC_PER_SEC)))
  }

  /// Scales and crops whatever the camera gives us to exactly 1280x720.
  private func aspectFill(_ image: CIImage) -> CIImage {
    let target = CGRect(x: 0, y: 0, width: CGFloat(width), height: CGFloat(height))
    let extent = image.extent
    guard extent.width > 0, extent.height > 0 else { return image }
    let scale = max(target.width / extent.width, target.height / extent.height)
    let scaled = image
      .transformed(by: CGAffineTransform(translationX: -extent.minX, y: -extent.minY))
      .transformed(by: CGAffineTransform(scaleX: scale, y: scale))
    let dx = (scaled.extent.width - target.width) / 2
    let dy = (scaled.extent.height - target.height) / 2
    return scaled
      .transformed(by: CGAffineTransform(translationX: -dx, y: -dy))
      .cropped(to: target)
  }
}

// MARK: - Stream

final class ExtensionStreamSource: NSObject, CMIOExtensionStreamSource {
  private(set) var stream: CMIOExtensionStream!
  let device: CMIOExtensionDevice
  private let streamFormat: CMIOExtensionStreamFormat

  init(localizedName: String, streamID: UUID, streamFormat: CMIOExtensionStreamFormat, device: CMIOExtensionDevice) {
    self.device = device
    self.streamFormat = streamFormat
    super.init()
    stream = CMIOExtensionStream(
      localizedName: localizedName, streamID: streamID, direction: .source,
      clockType: .hostTime, source: self)
  }

  var formats: [CMIOExtensionStreamFormat] { [streamFormat] }

  var availableProperties: Set<CMIOExtensionProperty> { [.streamActiveFormatIndex, .streamFrameDuration] }

  func streamProperties(forProperties properties: Set<CMIOExtensionProperty>) throws
    -> CMIOExtensionStreamProperties
  {
    let props = CMIOExtensionStreamProperties(dictionary: [:])
    if properties.contains(.streamActiveFormatIndex) { props.activeFormatIndex = 0 }
    if properties.contains(.streamFrameDuration) { props.frameDuration = CMTime(value: 1, timescale: fps) }
    return props
  }

  // Only one format, so there is nothing to change.
  func setStreamProperties(_ streamProperties: CMIOExtensionStreamProperties) throws {}

  func authorizedToStartStream(for client: CMIOExtensionClient) -> Bool { true }

  func startStream() throws {
    (device.source as? ExtensionDeviceSource)?.startStreaming()
  }

  func stopStream() throws {
    (device.source as? ExtensionDeviceSource)?.stopStreaming()
  }
}
