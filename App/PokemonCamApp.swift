import AVFoundation
import CoreMediaIO
import SwiftUI
import SystemExtensions

private let extensionID = "md.natalie.pokemoncam.CameraExtension"
private let cameraDeviceID = "6B2A9C1E-3F4D-4E8B-9A71-2C5D8E0F1A33"
private let dittoModeSelector: CMIOObjectPropertySelector = 0x6474_6D64  // 'dtmd'

@main
struct PokemonCamApp: App {
  var body: some Scene {
    WindowGroup("PokemonCam") { ContentView() }
      .windowResizability(.contentMinSize)
      .defaultSize(width: 960, height: 790)
  }
}

struct ContentView: View {
  @StateObject private var installer = ExtensionInstaller()
  @StateObject private var cameraState = CameraPreviewState(deviceName: "PokemonCam")
  private var dittoMode: String { cameraState.desiredMode }
  @State private var showCalibration = false

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack {
        Text("PokemonCam").font(.title2.bold())
        Spacer()
        HStack(spacing: 6) {
          Circle()
            .fill(cameraState.isConnected ? Color.green : Color.orange)
            .frame(width: 8, height: 8)
          Text(cameraState.isConnected ? "Camera live" : "Camera offline")
            .font(.callout)
            .foregroundStyle(.secondary)
        }
      }

      Text("Pick **PokemonCam** as your camera in Zoom, Meet or anything else. Hold up a red-and-white Poké Ball for a moment with the button facing the camera to transform. Lower it, then show it again to turn back.")
        .fixedSize(horizontal: false, vertical: true)

      Text("Hold 👍 for half a second to cycle characters. Show ✌️ briefly for Shiny Ditto or to switch back. Lower your hand between gestures.")
        .font(.callout)
        .fixedSize(horizontal: false, vertical: true)

      Picker("Style", selection: Binding(get: { dittoMode }, set: { mode in
        cameraState.desiredMode = mode
        CameraModeControl.setMode(mode, deviceName: "PokemonCam")
      })) {
        Text("Ditto").tag("full-body")
        Text("Bulbasaur").tag("bulbasaur")
        Text("Charmander").tag("charmander")
        Text("Squirtle").tag("squirtle")
        Text("Shiny Ditto").tag("shiny")
        Text("Face only").tag("face-only")
      }
      .pickerStyle(.segmented)

      ZStack {
        Color.black
          .aspectRatio(16.0 / 9.0, contentMode: .fit)
          .overlay { CameraPreview(state: cameraState) }
          .clipShape(RoundedRectangle(cornerRadius: 8))

        if !cameraState.isConnected {
          VStack(spacing: 6) {
            Text("PokemonCam is not active yet")
              .font(.headline)
              .foregroundStyle(.white)
            Text(cameraState.detail)
              .font(.callout)
              .foregroundStyle(.white.opacity(0.75))
              .multilineTextAlignment(.center)
          }
          .padding()
        }
      }
      .frame(minWidth: 640, maxWidth: .infinity, minHeight: 270, maxHeight: .infinity)

      HStack {
        Button("Reinstall") {
          cameraState.pauseForExtensionChange()
          installer.activate {
            cameraState.reconnect(mode: dittoMode)
          }
        }
        Button("Uninstall") {
          cameraState.pauseForExtensionChange()
          installer.deactivate()
        }
        Button("Refresh") {
          cameraState.reconnect(mode: dittoMode)
        }
        Spacer()
        Button("Calibrate expressions…") { showCalibration = true }
      }
      .disabled(installer.isBusy)
      .sheet(isPresented: $showCalibration) { CalibrationView() }

      Text(installer.status)
        .font(.callout)
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
    }
    .padding(20)
    .onAppear {
      if Bundle.main.bundlePath.hasPrefix("/Applications/") {
        installer.activate {
          // Give macOS a moment to start the user-domain CMIO extension before
          // initializing AVFoundation in this process.
          DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
            cameraState.startObserving(mode: dittoMode)
            cameraState.reconnect(mode: dittoMode)
          }
        }
      } else {
        cameraState.startObserving(mode: dittoMode)
      }
    }
    .onChange(of: cameraState.isConnected) { _, connected in
      if connected {
        CameraModeControl.setMode(dittoMode, deviceName: "PokemonCam")
        if !installer.isBusy {
          installer.status = "PokemonCam is online and ready."
        }
      }
    }
  }
}

final class ExtensionInstaller: NSObject, ObservableObject, OSSystemExtensionRequestDelegate {
  @Published var status: String
  @Published var isBusy = false

  private var onComplete: (() -> Void)?
  private var pendingReactivateAfterDeactivate = false

  override init() {
    let inApps = Bundle.main.bundlePath.hasPrefix("/Applications/")
    self.status = inApps
      ? "Ready. Click Install camera (or Clean reinstall after an update)."
      : "Move PokemonCam.app into /Applications before installing the camera."
    super.init()
  }

  func activate(onComplete: (() -> Void)? = nil) {
    guard checkInApplications() else { return }
    self.onComplete = onComplete
    self.pendingReactivateAfterDeactivate = false
    submit(.activationRequest(forExtensionWithIdentifier: extensionID, queue: .main), status: "Installing camera extension…")
  }

  /// Deactivates any existing extension first, then activates a fresh copy.
  /// Works around macOS failing to launch in-place replaced CMIO extensions.
  func cleanReinstall(onComplete: (() -> Void)? = nil) {
    guard checkInApplications() else { return }
    self.onComplete = onComplete
    self.pendingReactivateAfterDeactivate = true
    submit(.deactivationRequest(forExtensionWithIdentifier: extensionID, queue: .main), status: "Stopping old extension…")
  }

  func deactivate() {
    guard checkInApplications() else { return }
    self.onComplete = nil
    self.pendingReactivateAfterDeactivate = false
    submit(.deactivationRequest(forExtensionWithIdentifier: extensionID, queue: .main), status: "Uninstalling…")
  }

  private func checkInApplications() -> Bool {
    if Bundle.main.bundlePath.hasPrefix("/Applications/") { return true }
    status = "PokemonCam must be opened from /Applications (currently: \(Bundle.main.bundlePath))."
    return false
  }

  private func submit(_ request: OSSystemExtensionRequest, status: String) {
    request.delegate = self
    isBusy = true
    self.status = status
    OSSystemExtensionManager.shared.submitRequest(request)
  }

  func request(
    _ request: OSSystemExtensionRequest,
    actionForReplacingExtension existing: OSSystemExtensionProperties,
    withExtension ext: OSSystemExtensionProperties
  ) -> OSSystemExtensionRequest.ReplacementAction {
    .replace
  }

  func requestNeedsUserApproval(_ request: OSSystemExtensionRequest) {
    status = "Approve PokemonCam in System Settings → General → Login Items & Extensions → Camera Extensions."
  }

  func request(_ request: OSSystemExtensionRequest, didFinishWithResult result: OSSystemExtensionRequest.Result) {
    if pendingReactivateAfterDeactivate {
      pendingReactivateAfterDeactivate = false
      status = "Old extension stopped. Installing new version…"
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
        guard let self else { return }
        self.submit(
          .activationRequest(forExtensionWithIdentifier: extensionID, queue: .main),
          status: "Installing camera extension…"
        )
      }
      return
    }

    isBusy = false
    if result == .completed {
      status = "Installed! Waiting for PokemonCam to come online…"
      onComplete?()
    } else {
      status = "Update staged — macOS needs a reboot to finish replacing the old camera extension."
    }
    onComplete = nil
  }

  func request(_ request: OSSystemExtensionRequest, didFailWithError error: Error) {
    // If cleanReinstall tried to deactivate when nothing was installed, proceed straight to activate.
    if pendingReactivateAfterDeactivate {
      pendingReactivateAfterDeactivate = false
      submit(
        .activationRequest(forExtensionWithIdentifier: extensionID, queue: .main),
        status: "Installing camera extension…"
      )
      return
    }
    isBusy = false
    onComplete = nil
    status = "Failed: \(error.localizedDescription)"
  }
}

/// Manages the AVCaptureSession for PokemonCam and automatically reconnects whenever
/// macOS registers or replaces the virtual camera.
final class CameraPreviewState: ObservableObject {
  let deviceName: String
  let session = AVCaptureSession()
  @Published var isConnected = false
  @Published var detail = "Connecting to PokemonCam…"

  private let queue = DispatchQueue(label: "md.natalie.pokemoncam.preview")
  private var discoverySession: AVCaptureDevice.DiscoverySession?
  private var devicesObservation: NSKeyValueObservation?
  private var observers: [NSObjectProtocol] = []
  @Published var desiredMode = "full-body"
  private var stopModeListener: (() -> Void)?
  private var retryWorkItem: DispatchWorkItem?

  init(deviceName: String) {
    self.deviceName = deviceName
  }

  deinit {
    stopModeListener?()
    devicesObservation?.invalidate()
    for obs in observers { NotificationCenter.default.removeObserver(obs) }
    stopSession()
  }

  func startObserving(mode: String) {
    desiredMode = mode
    if discoverySession == nil {
      let ds = AVCaptureDevice.DiscoverySession(
        deviceTypes: [.external], mediaType: .video, position: .unspecified
      )
      discoverySession = ds
      devicesObservation = ds.observe(\.devices, options: [.new]) { [weak self] _, _ in
        self?.connectIfAvailable()
      }
    }
    if observers.isEmpty {
      let nc = NotificationCenter.default
      observers.append(nc.addObserver(forName: AVCaptureDevice.wasConnectedNotification, object: nil, queue: .main) { [weak self] _ in
        self?.connectIfAvailable()
      })
      observers.append(nc.addObserver(forName: AVCaptureDevice.wasDisconnectedNotification, object: nil, queue: .main) { [weak self] _ in
        self?.connectIfAvailable()
      })
    }
    connectIfAvailable()
  }

  /// Releases the camera stream before uninstall/reinstall so macOS can cleanly swap the extension.
  func pauseForExtensionChange() {
    retryWorkItem?.cancel()
    stopSession()
    DispatchQueue.main.async { self.isConnected = false }
  }

  func reconnect(mode: String) {
    desiredMode = mode
    stopSession()
    scheduleRetries(attemptsLeft: 20)
  }

  private func scheduleRetries(attemptsLeft: Int) {
    retryWorkItem?.cancel()
    connectIfAvailable()
    guard attemptsLeft > 0 else { return }
    let item = DispatchWorkItem { [weak self] in
      guard let self, !self.isConnected else { return }
      self.scheduleRetries(attemptsLeft: attemptsLeft - 1)
    }
    retryWorkItem = item
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: item)
  }

  private func stopSession() {
    queue.async { [session] in
      if session.isRunning { session.stopRunning() }
      session.beginConfiguration()
      for input in session.inputs { session.removeInput(input) }
      session.commitConfiguration()
    }
  }

  private func connectIfAvailable() {
    AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
      guard let self else { return }
      guard granted else {
        DispatchQueue.main.async {
          self.isConnected = false
          self.detail = "Camera access denied. Allow PokemonCam in System Settings → Privacy & Security → Camera."
        }
        return
      }
      self.queue.async {
        let freshDevices = AVCaptureDevice.DiscoverySession(
          deviceTypes: [.external, .builtInWideAngleCamera], mediaType: .video, position: .unspecified
        ).devices
        let device = AVCaptureDevice(uniqueID: cameraDeviceID)
          ?? freshDevices.first(where: { $0.localizedName == self.deviceName })
          ?? self.discoverySession?.devices.first(where: { $0.localizedName == self.deviceName })

        guard let device else {
          if self.session.isRunning { self.session.stopRunning() }
          let names = freshDevices.map(\.localizedName).joined(separator: ", ")
          DispatchQueue.main.async {
            self.isConnected = false
            self.detail = names.isEmpty
              ? "Waiting for PokemonCam…"
              : "Waiting for PokemonCam (currently see: \(names))."
          }
          return
        }

        // Already connected to this exact device?
        if self.session.isRunning,
          let existing = self.session.inputs.first as? AVCaptureDeviceInput,
          existing.device.uniqueID == device.uniqueID
        {
          DispatchQueue.main.async { self.isConnected = true }
          return
        }

        do {
          let input = try AVCaptureDeviceInput(device: device)
          self.session.beginConfiguration()
          for old in self.session.inputs { self.session.removeInput(old) }
          if self.session.canAddInput(input) { self.session.addInput(input) }
          self.session.commitConfiguration()
          self.session.startRunning()

          DispatchQueue.main.async { [self] in
            self.isConnected = true
            self.detail = "Connected"
            self.stopModeListener?()
            self.stopModeListener = CameraModeControl.observe(deviceName: self.deviceName) { [weak self] mode in
              self?.desiredMode = mode
            }
            CameraModeControl.setMode(self.desiredMode, deviceName: self.deviceName)
          }
        } catch {
          DispatchQueue.main.async {
            self.isConnected = false
            self.detail = "Preview error: \(error.localizedDescription)"
          }
        }
      }
    }
  }
}

/// Shows what PokemonCam is sending, the same way a meeting app sees it.
struct CameraPreview: NSViewRepresentable {
  @ObservedObject var state: CameraPreviewState

  func makeNSView(context: Context) -> PreviewNSView {
    PreviewNSView(session: state.session)
  }

  func updateNSView(_ nsView: PreviewNSView, context: Context) {}
}

final class PreviewNSView: NSView {
  init(session: AVCaptureSession) {
    super.init(frame: .zero)
    wantsLayer = true
    let preview = AVCaptureVideoPreviewLayer(session: session)
    preview.videoGravity = .resizeAspect
    layer = preview
  }

  required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }
}

enum CameraModeControl {
  private static func withDevice(_ deviceName: String, perform: (CMIOObjectID, CMIOObjectPropertyAddress) -> Void) {
    var devicesAddr = CMIOObjectPropertyAddress(
      mSelector: CMIOObjectPropertySelector(kCMIOHardwarePropertyDevices),
      mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
      mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain)
    )
    var dataSize: UInt32 = 0
    guard CMIOObjectGetPropertyDataSize(
      CMIOObjectID(kCMIOObjectSystemObject), &devicesAddr, 0, nil, &dataSize
    ) == noErr, dataSize > 0 else { return }

    let count = Int(dataSize) / MemoryLayout<CMIOObjectID>.size
    var deviceIDs = [CMIOObjectID](repeating: 0, count: count)
    var dataUsed: UInt32 = 0
    guard CMIOObjectGetPropertyData(
      CMIOObjectID(kCMIOObjectSystemObject), &devicesAddr, 0, nil, dataSize, &dataUsed, &deviceIDs
    ) == noErr else { return }

    var nameAddr = CMIOObjectPropertyAddress(
      mSelector: CMIOObjectPropertySelector(kCMIOObjectPropertyName),
      mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
      mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain)
    )
    for id in deviceIDs {
      var cfName: CFString?
      var nameUsed: UInt32 = 0
      let nameSize = UInt32(MemoryLayout<CFString?>.size)
      guard withUnsafeMutablePointer(to: &cfName, { ptr in
        CMIOObjectGetPropertyData(id, &nameAddr, 0, nil, nameSize, &nameUsed, ptr)
      }) == noErr, (cfName as String?) == deviceName else { continue }

      let modeAddr = CMIOObjectPropertyAddress(
        mSelector: dittoModeSelector,
        mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
        mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain)
      )
      perform(id, modeAddr)
      return
    }
  }

  static func observe(deviceName: String, changed: @escaping (String) -> Void) -> (() -> Void)? {
    var stop: (() -> Void)?
    withDevice(deviceName) { id, address in
      let listener: CMIOObjectPropertyListenerBlock = { _, _ in
        var addr = address
        var value: Unmanaged<CFString>?
        var used: UInt32 = 0
        let size = UInt32(MemoryLayout.size(ofValue: value))
        guard CMIOObjectGetPropertyData(id, &addr, 0, nil, size, &used, &value) == noErr,
              let value else { return }
        changed(value.takeRetainedValue() as String)
      }
      var addr = address
      if CMIOObjectAddPropertyListenerBlock(id, &addr, .main, listener) == noErr {
        stop = {
          var addr = address
          _ = CMIOObjectRemovePropertyListenerBlock(id, &addr, .main, listener)
        }
      }
    }
    return stop
  }

  static func setMode(_ mode: String, deviceName: String) {
    withDevice(deviceName) { id, address in
      var modeAddr = address
      var cfValue: CFString = mode as CFString
      withUnsafePointer(to: &cfValue) { ptr in
        _ = CMIOObjectSetPropertyData(
          id, &modeAddr, 0, nil, UInt32(MemoryLayout<CFString>.size), ptr
        )
      }
      return
    }
  }
}
