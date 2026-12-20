import 'hardware_probe_models.dart';

class HardwareProbeService {
  static bool get isDesktopSupported => false;
  static bool get isLocalAiSupported => false;
  static bool get shouldAutoProbe => false;

  static Future<double?> probeFreeDiskGb() async => null;

  static Future<HardwareProbeResult> probe() async {
    return evaluateHardwareCapability(
      osName: 'web',
      arch: 'wasm',
      cpuModel: '',
      gpuName: '',
      ramGb: 0,
      freeDiskGb: 0,
    );
  }
}
