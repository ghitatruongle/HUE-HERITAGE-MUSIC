import Foundation
import Metal

#if os(iOS)
import Flutter
import UIKit
#elseif os(macOS)
import AppKit
import FlutterMacOS
#endif

@objc public class LocalAiNativePlugin: NSObject, FlutterPlugin, FlutterStreamHandler {
  private let queue = DispatchQueue(label: "com.ghita.hueheritagemusic.local_ai", qos: .userInitiated)
  private let probeQueue = DispatchQueue(label: "com.ghita.hueheritagemusic.local_ai.probe", qos: .utility)
  private let lock = NSLock()
  private var eventSink: FlutterEventSink?
  private var activeTaskId: String?
  private var cancelled = false
  private var idleRefCount = 0
  private var thermalObserver: NSObjectProtocol?
#if os(iOS)
  private var backgroundObserver: NSObjectProtocol?
  private var memoryWarningObserver: NSObjectProtocol?
  private var bgTaskId: UIBackgroundTaskIdentifier = .invalid
#elseif os(macOS)
  private var sleepActivity: NSObjectProtocol?
  private var willTerminateObserver: NSObjectProtocol?
  private var memoryPressureSource: DispatchSourceMemoryPressure?
#endif

  public override init() {
    super.init()
    thermalObserver = NotificationCenter.default.addObserver(
      forName: ProcessInfo.thermalStateDidChangeNotification,
      object: nil,
      queue: nil
    ) { _ in
      let state = ProcessInfo.processInfo.thermalState
      if state == .serious || state == .critical {
        GhmAceStepRunner.releaseCache()
      }
    }
#if os(iOS)
    backgroundObserver = NotificationCenter.default.addObserver(
      forName: UIApplication.didEnterBackgroundNotification,
      object: nil,
      queue: nil
    ) { [weak self] _ in
      guard let self = self else { return }
      self.lock.lock()
      let taskId = self.activeTaskId
      if taskId != nil {
        self.cancelled = true
      }
      self.lock.unlock()
      if let taskId = taskId {
        self.beginBackgroundCleanupTask()
        self.emitEvent([
          "taskId": taskId,
          "status": "running",
          "phase": "cancelling",
          "message": "cancelling",
        ])
      }
    }
    memoryWarningObserver = NotificationCenter.default.addObserver(
      forName: UIApplication.didReceiveMemoryWarningNotification,
      object: nil,
      queue: nil
    ) { _ in
      GhmAceStepRunner.releaseCache()
    }
#elseif os(macOS)
    willTerminateObserver = NotificationCenter.default.addObserver(
      forName: NSApplication.willTerminateNotification,
      object: nil,
      queue: nil
    ) { [weak self] _ in
      self?.lock.lock()
      if self?.activeTaskId != nil {
        self?.cancelled = true
      }
      self?.lock.unlock()
      GhmAceStepRunner.releaseCache()
    }
    let mpSource = DispatchSource.makeMemoryPressureSource(eventMask: [.warning, .critical], queue: probeQueue)
    mpSource.setEventHandler {
      GhmAceStepRunner.releaseCache()
    }
    mpSource.resume()
    memoryPressureSource = mpSource
#endif
  }

  deinit {
    if let tObs = thermalObserver {
      NotificationCenter.default.removeObserver(tObs)
    }
#if os(iOS)
    if let obs = backgroundObserver {
      NotificationCenter.default.removeObserver(obs)
    }
    if let memObs = memoryWarningObserver {
      NotificationCenter.default.removeObserver(memObs)
    }
    let staleBgId = bgTaskId
    bgTaskId = .invalid
    if staleBgId != .invalid {
      DispatchQueue.main.async {
        UIApplication.shared.endBackgroundTask(staleBgId)
      }
    }
#elseif os(macOS)
    if let termObs = willTerminateObserver {
      NotificationCenter.default.removeObserver(termObs)
    }
    memoryPressureSource?.cancel()
    memoryPressureSource = nil
    if let act = sleepActivity {
      ProcessInfo.processInfo.endActivity(act)
      sleepActivity = nil
    }
#endif
    GhmAceStepRunner.releaseCache()
  }

#if os(iOS)
  private func beginBackgroundCleanupTask() {
    DispatchQueue.main.async { [weak self] in
      guard let self = self else { return }
      if self.bgTaskId != .invalid {
        return
      }
      self.bgTaskId = UIApplication.shared.beginBackgroundTask(withName: "ghm_local_ai_cleanup") { [weak self] in
        self?.endBackgroundCleanupTask()
      }
    }
  }

  private func endBackgroundCleanupTask() {
    DispatchQueue.main.async { [weak self] in
      guard let self = self else { return }
      if self.bgTaskId != .invalid {
        let id = self.bgTaskId
        self.bgTaskId = .invalid
        UIApplication.shared.endBackgroundTask(id)
      }
    }
  }
#endif

  public static func register(with registrar: FlutterPluginRegistrar) {
#if os(iOS)
    let messenger = registrar.messenger()
#elseif os(macOS)
    let messenger = registrar.messenger
#endif
    let methodChannel = FlutterMethodChannel(name: "com.ghita.hueheritagemusic/local_ai", binaryMessenger: messenger)
    let eventChannel = FlutterEventChannel(name: "com.ghita.hueheritagemusic/local_ai_events", binaryMessenger: messenger)
    let instance = LocalAiNativePlugin()
    registrar.addMethodCallDelegate(instance, channel: methodChannel)
    eventChannel.setStreamHandler(instance)
  }

  public func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    lock.lock()
    eventSink = events
    lock.unlock()
    return nil
  }

  public func onCancel(withArguments arguments: Any?) -> FlutterError? {
    lock.lock()
    eventSink = nil
    lock.unlock()
    return nil
  }

  public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "probeHardware":
      probeQueue.async { [weak self] in
        guard let self = self else {
          DispatchQueue.main.async { result([:]) }
          return
        }
        let info = self.probeHardware()
        DispatchQueue.main.async {
          result(info)
        }
      }
    case "isEngineAvailable":
      result(GhmAceStepRunner.isNativeAvailable())
    case "releaseCache":
      GhmAceStepRunner.releaseCache()
      result(true)
    case "excludeFromBackup":
      if let args = call.arguments as? [String: Any], let path = args["path"] as? String {
        var url = URL(fileURLWithPath: path)
        var rv = URLResourceValues()
        rv.isExcludedFromBackup = true
        try? url.setResourceValues(rv)
        result(true)
      } else {
        result(false)
      }
    case "setIdleTimerDisabled":
      let disabled = (call.arguments as? [String: Any])?["disabled"] as? Bool ?? false
      lock.lock()
      if disabled {
        idleRefCount += 1
      } else if idleRefCount > 0 {
        idleRefCount -= 1
      }
      let keepAwake = idleRefCount > 0
#if os(iOS)
      lock.unlock()
      DispatchQueue.main.async {
        UIApplication.shared.isIdleTimerDisabled = keepAwake
      }
#elseif os(macOS)
      if keepAwake {
        if sleepActivity == nil {
          sleepActivity = ProcessInfo.processInfo.beginActivity(
            options: [.idleSystemSleepDisabled, .userInitiated],
            reason: "On-device music synthesis or model download"
          )
        }
      } else if let act = sleepActivity {
        ProcessInfo.processInfo.endActivity(act)
        sleepActivity = nil
      }
      lock.unlock()
#endif
      result(true)
    case "startGeneration":
      guard let args = call.arguments as? [String: Any],
            let taskId = args["taskId"] as? String,
            !taskId.isEmpty else {
        result(FlutterError(code: "INVALID_ARGS", message: "Missing taskId", details: nil))
        return
      }
      startGeneration(taskId: taskId, args: args, result: result)
    case "cancelGeneration":
      let taskId = (call.arguments as? [String: Any])?["taskId"] as? String ?? ""
      lock.lock()
      if activeTaskId != nil && (taskId.isEmpty || activeTaskId == taskId) {
        cancelled = true
      }
      lock.unlock()
      result(true)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func emitEvent(_ payload: [String: Any]) {
    DispatchQueue.main.async { [weak self] in
      guard let self = self else { return }
      self.lock.lock()
      let sink = self.eventSink
      self.lock.unlock()
      sink?(payload)
    }
  }

  private func startGeneration(taskId: String, args: [String: Any], result: @escaping FlutterResult) {
    if !GhmAceStepRunner.isNativeAvailable() {
      result(FlutterError(code: "ENGINE_UNAVAILABLE", message: "AceStep native engine is not linked", details: nil))
      return
    }

    var effectiveArgs = args
#if os(iOS) && !targetEnvironment(simulator)
    let dev = MTLCreateSystemDefaultDevice()
    let supportsApple6 = dev?.supportsFamily(.apple6) ?? false
    let supportsApple7 = dev?.supportsFamily(.apple7) ?? false
    if !supportsApple6 {
      result(FlutterError(code: "UNSUPPORTED_GPU", message: "Metal Apple6+ (iPhone 11 or newer) required", details: nil))
      return
    }
    if effectiveArgs["useFlashAttention"] == nil {
      effectiveArgs["useFlashAttention"] = supportsApple7
    }
#endif

    lock.lock()
    if activeTaskId != nil {
      lock.unlock()
      result(FlutterError(code: "BUSY", message: "Another on-device synthesis task is already running", details: nil))
      return
    }
    activeTaskId = taskId
    cancelled = false
    lock.unlock()

    if let outWavPath = args["outWavPath"] as? String, !outWavPath.isEmpty {
      let parent = URL(fileURLWithPath: outWavPath).deletingLastPathComponent()
      try? FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
    }

    result(true)

    queue.async { [weak self] in
      guard let self = self else { return }
      var errMsg: NSString?
      let rc = GhmAceStepRunner.run(
        withConfig: effectiveArgs,
        progress: { phase, progress, message in
          self.emitEvent([
            "taskId": taskId,
            "status": "running",
            "phase": phase,
            "progress": progress,
            "message": message,
          ])
        },
        shouldCancel: {
          self.lock.lock()
          let c = self.cancelled
          self.lock.unlock()
          return c
        },
        errorMessage: &errMsg
      )

      self.lock.lock()
      if self.activeTaskId == taskId {
        self.activeTaskId = nil
      }
      self.cancelled = false
      self.lock.unlock()
#if os(iOS)
      self.endBackgroundCleanupTask()
#endif

      if rc == 0 {
        self.emitEvent([
          "taskId": taskId,
          "status": "done",
          "progress": 1.0,
          "localFilePath": (args["outWavPath"] as? String) ?? "",
        ])
      } else if rc == 2 {
        self.emitEvent([
          "taskId": taskId,
          "status": "cancelled",
          "reason": (errMsg as String?) ?? "cancelled",
        ])
      } else {
        self.emitEvent([
          "taskId": taskId,
          "status": "failed",
          "reason": (errMsg as String?) ?? "native generation failed",
        ])
      }
    }
  }

  private func freeDiskGb() -> Double {
    let supportUrl = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
      ?? FileManager.default.temporaryDirectory
    try? FileManager.default.createDirectory(at: supportUrl, withIntermediateDirectories: true)
    let vals = try? supportUrl.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey])
    let bytes = vals?.volumeAvailableCapacityForImportantUsage ?? Int64(vals?.volumeAvailableCapacity ?? 0)
    return Double(bytes) / (1024.0 * 1024.0 * 1024.0)
  }

  private func probeHardware() -> [String: Any] {
    var info = utsname()
    uname(&info)
    let machine = withUnsafePointer(to: &info.machine) {
      $0.withMemoryRebound(to: CChar.self, capacity: Int(_SYS_NAMELEN)) {
        String(cString: $0)
      }
    }
    let ramGb = Double(ProcessInfo.processInfo.physicalMemory) / (1024.0 * 1024.0 * 1024.0)
    let freeGb = freeDiskGb()
    let availBytes = GhmAceStepRunner.availableMemoryBytes()
    let availMb = Double(availBytes) / (1024.0 * 1024.0)

    let metalDev = MTLCreateSystemDefaultDevice()
    let gpuName = metalDev?.name ?? ""
    var metalOk = metalDev != nil
    let probed = GhmAceStepRunner.probeBackend()
    let probedBackend = (probed["backendName"] as? String) ?? ""
    let vramBytes = (probed["vramTotalBytes"] as? UInt64) ?? 0
    let metalWorkingSet = metalDev?.recommendedMaxWorkingSetSize ?? 0
    let effectiveVramBytes = vramBytes > 0 ? vramBytes : metalWorkingSet
    let effectiveVramGb = Double(effectiveVramBytes) / (1024.0 * 1024.0 * 1024.0)

#if os(iOS)
#if targetEnvironment(simulator)
    let isSim = true
    metalOk = false
    let supportsFa = false
    let osName = "ios"
    let arch = "arm64"
    let cpu = "\(UIDevice.current.model) Simulator (\(machine))"
    let backendName = "CPU"
#else
    let isSim = false
    let osName = "ios"
    let arch = "arm64"
    let cpu = "\(UIDevice.current.model) (\(machine))"
    var supportsFa = false
    if let dev = metalDev {
      metalOk = dev.supportsFamily(.apple6)
      supportsFa = dev.supportsFamily(.apple7)
    }
    let backendName = probedBackend.isEmpty ? (metalOk ? "Metal" : "CPU") : probedBackend
#endif
    return [
      "osName": osName,
      "arch": arch,
      "cpuModel": cpu,
      "gpuName": gpuName,
      "ramGb": ramGb,
      "vramGb": metalOk ? effectiveVramGb : 0.0,
      "freeDiskGb": freeGb,
      "backendName": backendName,
      "metalSupported": metalOk,
      "supportsFlashAttention": supportsFa,
      "isSimulator": isSim,
      "availableMemoryMb": availMb,
      "nativeEngineAvailable": GhmAceStepRunner.isNativeAvailable(),
    ]
#elseif os(macOS)
    let cpuBrand = sysctlString("machdep.cpu.brand_string") ?? "Apple Silicon"
    let backendName = probedBackend.isEmpty ? (metalOk ? "Metal" : "CPU") : probedBackend
    return [
      "osName": "macos",
      "arch": machine.isEmpty ? "arm64" : machine,
      "cpuModel": cpuBrand,
      "gpuName": gpuName.isEmpty ? cpuBrand : "\(gpuName) (Metal)",
      "ramGb": ramGb,
      "freeDiskGb": freeGb,
      "vramGb": metalOk ? effectiveVramGb : 0.0,
      "backendName": backendName,
      "metalSupported": metalOk,
      "supportsFlashAttention": metalOk,
      "isSimulator": false,
      "availableMemoryMb": availMb,
      "nativeEngineAvailable": GhmAceStepRunner.isNativeAvailable(),
    ]
#endif
  }

#if os(macOS)
  private func sysctlString(_ key: String) -> String? {
    var size: size_t = 0
    sysctlbyname(key, nil, &size, nil, 0)
    guard size > 0 else { return nil }
    var buf = [CChar](repeating: 0, count: Int(size))
    sysctlbyname(key, &buf, &size, nil, 0)
    return String(cString: buf)
  }
#endif
}
