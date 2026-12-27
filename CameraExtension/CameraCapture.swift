import AVFoundation
import os.log

/// Reads frames from a real camera inside the extension.
final class CameraCapture: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
  var onFrame: ((CVPixelBuffer) -> Void)?

  private let session = AVCaptureSession()
  private let queue = DispatchQueue(label: "md.natalie.pokemoncam.capture")
  private var isConfigured = false

  func start(excludingUniqueID ownID: String) {
    queue.async { [self] in
      if !isConfigured { isConfigured = configure(excludingUniqueID: ownID) }
      guard isConfigured else {
        cameraLog.error("No physical camera available")
        return
      }
      if !session.isRunning { session.startRunning() }
    }
  }

  func stop(onStopped: @escaping () -> Void) {
    queue.async { [self] in
      if session.isRunning { session.stopRunning() }
      onStopped()
    }
  }

  private func configure(excludingUniqueID ownID: String) -> Bool {
    let discovery = AVCaptureDevice.DiscoverySession(
      deviceTypes: [.builtInWideAngleCamera, .continuityCamera, .external],
      mediaType: .video,
      position: .unspecified
    )
    // Never read from ourselves.
    let candidates = discovery.devices.filter { $0.uniqueID != ownID && $0.modelID != deviceModel }
    guard let camera = candidates.first(where: { $0.deviceType == .builtInWideAngleCamera })
      ?? candidates.first,
      let input = try? AVCaptureDeviceInput(device: camera)
    else { return false }

    session.beginConfiguration()
    defer { session.commitConfiguration() }

    session.sessionPreset = session.canSetSessionPreset(.hd1280x720) ? .hd1280x720 : .high
    guard session.canAddInput(input) else { return false }
    session.addInput(input)

    let output = AVCaptureVideoDataOutput()
    output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
    output.alwaysDiscardsLateVideoFrames = true
    output.setSampleBufferDelegate(self, queue: queue)
    guard session.canAddOutput(output) else { return false }
    session.addOutput(output)

    cameraLog.info("Capturing from \(camera.localizedName, privacy: .public)")
    return true
  }

  func captureOutput(
    _ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection
  ) {
    guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
    onFrame?(pixelBuffer)
  }
}
