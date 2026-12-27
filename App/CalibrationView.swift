@preconcurrency import AVFoundation
import SwiftUI

struct CalibrationView: View {
  @Environment(\.dismiss) private var dismiss
  @StateObject private var recorder = CalibrationRecorder()
  private let prompts = ["😐 Relax your face", "😛 Stick your tongue out", "😮 Make an O with your mouth",
                         "😛 Stick your tongue out again", "😮 Open your mouth wider", "💬 Talk normally"]

  var body: some View {
    VStack(spacing: 16) {
      Text("Expression calibration").font(.title2.bold())
      switch recorder.phase {
      case .ready:
        Text("After a 3-second countdown, follow six prompts for 5 seconds each. Start with a relaxed face.")
        Text("Records 30 seconds of webcam video on this Mac only. No audio or uploads. The clip is for tuning, not an automatic settings change.")
          .foregroundStyle(.secondary)
        HStack {
          Button("Cancel") { dismiss() }
          Button("Start") { recorder.start() }.buttonStyle(.borderedProminent)
        }
      case .preparing:
        Text("Starting camera…")
      case .countdown(let seconds):
        Text("Get ready · \(seconds)").font(.largeTitle.bold())
        Text("Relax your face")
      case .recording:
        TimelineView(.periodic(from: .now, by: 0.1)) { _ in
          let elapsed = recorder.elapsed
          let index = min(Int(elapsed) / 5, prompts.count - 1)
          Text("● Recording  ·  \(index + 1) of \(prompts.count)").foregroundStyle(.red)
          Text(prompts[index]).font(.title.bold())
          Text("\(5 - Int(elapsed) % 5)").font(.system(size: 48, weight: .bold)).monospacedDigit()
          ProgressView(value: elapsed, total: 30)
          if index + 1 < prompts.count { Text("Next: \(prompts[index + 1])").foregroundStyle(.secondary) }
        }
      case .saved(let url, let seconds):
        Text(seconds.map { String(format: "Saved %.1f seconds locally.", $0) } ?? "Clip saved locally.")
        Text(seconds == nil ? "Checking the saved clip…" : seconds == 0 ? "The file was saved but I couldn’t verify the video. Please check it in Finder." : "No need to repeat it yet. Tell me you’re done so I can check the recording.")
        HStack {
          Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
          Button("Done") { dismiss() }
        }
      case .failed(let message):
        Text(message)
        Button("Close") { dismiss() }
      }
      if recorder.active {
        Button("Cancel and discard") { recorder.cancel(); dismiss() }
      }
    }
    .multilineTextAlignment(.center)
    .frame(width: 400)
    .padding(28)
    .interactiveDismissDisabled(recorder.active)
    .onDisappear { recorder.cancel() }
  }
}

@MainActor
private final class CalibrationRecorder: NSObject, ObservableObject, AVCaptureFileOutputRecordingDelegate {
  enum Phase { case ready, preparing, countdown(Int), recording, saved(URL, Double?), failed(String) }
  @Published private(set) var phase = Phase.ready
  private let session = AVCaptureSession()
  private let movie = AVCaptureMovieFileOutput()
  private let queue = DispatchQueue(label: "pokemoncam.calibration")
  private var task: Task<Void, Never>?
  private var cancelled = false

  var active: Bool {
    switch phase {
    case .preparing, .countdown, .recording: return true
    default: return false
    }
  }

  // Use the clip's clock so the prompts match the frames during offline replay.
  var elapsed: Double {
    let seconds = movie.recordedDuration.seconds
    return seconds.isFinite ? min(29.99, max(0, seconds)) : 0
  }

  func start() {
    phase = .preparing
    task = Task {
      guard await AVCaptureDevice.requestAccess(for: .video) else {
        phase = .failed("Allow PokemonCam in System Settings → Privacy & Security → Camera, then try again.")
        return
      }
      guard !Task.isCancelled else { return }
      do {
        let cameras = AVCaptureDevice.DiscoverySession(deviceTypes: [.builtInWideAngleCamera, .continuityCamera, .external], mediaType: .video, position: .unspecified).devices
        let candidates = cameras.filter { $0.localizedName != "PokemonCam" && $0.modelID != "PokemonCam Ditto" }
        guard let camera = candidates.first(where: { $0.deviceType == .builtInWideAngleCamera }) ?? candidates.first else {
          phase = .failed("No webcam found. Connect your camera and try again.")
          return
        }
        let input = try AVCaptureDeviceInput(device: camera)
        if session.canSetSessionPreset(.hd1280x720) { session.sessionPreset = .hd1280x720 }
        guard session.canAddInput(input) else { phase = .failed("Cannot use this webcam."); return }
        session.addInput(input)
        guard session.canAddOutput(movie) else { phase = .failed("Cannot record this webcam."); return }
        session.addOutput(movie)
        movie.maxRecordedDuration = CMTime(seconds: 30, preferredTimescale: 600)
        let running = await withCheckedContinuation { continuation in
          queue.async { [session] in
            session.startRunning()
            continuation.resume(returning: session.isRunning)
          }
        }
        guard !Task.isCancelled else { return }
        guard running else { phase = .failed("Camera failed to start."); return }
        for second in (1...3).reversed() {
          phase = .countdown(second)
          try await Task.sleep(for: .seconds(1))
        }
        try Task.checkCancellation()
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("calibration-\(UUID()).mov")
        phase = .recording
        movie.startRecording(to: url, recordingDelegate: self)
      } catch {
        stopCamera()
        phase = .failed(error.localizedDescription)
      }
    }
  }

  private func stopCamera() {
    queue.async { [session] in session.stopRunning() }
  }

  func cancel() {
    guard active else { return }
    cancelled = true
    task?.cancel()
    if movie.isRecording { movie.stopRecording() }
    stopCamera()
  }

  nonisolated func fileOutput(_ output: AVCaptureFileOutput, didFinishRecordingTo url: URL,
                              from connections: [AVCaptureConnection], error: Error?) {
    Task { @MainActor in
      stopCamera()
      guard !cancelled else {
        try? FileManager.default.removeItem(at: url)
        return
      }
      do {
        let folder = URL.applicationSupportDirectory.appendingPathComponent("Calibration")
        let destination = try CalibrationClip.save(url, in: folder, recordingError: error)
        phase = .saved(destination, nil)
        // Duration is informational. Even a partial take can contain both expressions.
        if let duration = try? await AVURLAsset(url: destination).load(.duration), duration.isNumeric, duration.seconds > 0 {
          phase = .saved(destination, duration.seconds)
        } else {
          phase = .saved(destination, 0)
        }
      } catch { phase = .failed(error.localizedDescription) }
    }
  }
}

enum CalibrationClip {
  static func save(_ url: URL, in folder: URL, recordingError: Error?) throws -> URL {
    let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize
    guard let size, size > 0 else {
      throw recordingError ?? CocoaError(.fileReadCorruptFile)
    }
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let destination = folder.appendingPathComponent(url.lastPathComponent)
    try FileManager.default.moveItem(at: url, to: destination)
    return destination
  }
}
