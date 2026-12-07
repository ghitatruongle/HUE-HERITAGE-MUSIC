enum LocalAiTier { optimal, minimum, cpuSlow, unsupported }

class HardwareProbeResult {
  final String osName;
  final String arch;
  final String cpuModel;
  final String gpuName;
  final double? vramGb;
  final double ramGb;
  final double freeDiskGb;
  final bool vulkanAvailable;
  final LocalAiTier tier;
  final String recommendedQuant;
  final double estimatedDownloadGb;
  final List<String> reasons;

  const HardwareProbeResult({
    required this.osName,
    required this.arch,
    required this.cpuModel,
    required this.gpuName,
    required this.vramGb,
    required this.ramGb,
    required this.freeDiskGb,
    required this.vulkanAvailable,
    required this.tier,
    required this.recommendedQuant,
    required this.estimatedDownloadGb,
    required this.reasons,
  });
}

HardwareProbeResult evaluateHardwareCapability({
  required String osName,
  required String arch,
  required String cpuModel,
  required String gpuName,
  double? vramGb,
  required double ramGb,
  required double freeDiskGb,
  bool vulkanAvailable = false,
}) {
  final os = osName.trim().toLowerCase();
  final archLow = arch.trim().toLowerCase();
  if (os != 'macos' && os != 'windows') {
    return HardwareProbeResult(
      osName: osName,
      arch: arch,
      cpuModel: cpuModel,
      gpuName: gpuName,
      vramGb: vramGb,
      ramGb: ramGb,
      freeDiskGb: freeDiskGb,
      vulkanAvailable: vulkanAvailable,
      tier: LocalAiTier.unsupported,
      recommendedQuant: '',
      estimatedDownloadGb: 0,
      reasons: const ['non_desktop'],
    );
  }

  final blockers = <String>[];
  if (ramGb < 8.0) blockers.add('low_ram');
  if (freeDiskGb < 5.0) blockers.add('low_disk');
  if (blockers.isNotEmpty) {
    return HardwareProbeResult(
      osName: osName,
      arch: arch,
      cpuModel: cpuModel,
      gpuName: gpuName,
      vramGb: vramGb,
      ramGb: ramGb,
      freeDiskGb: freeDiskGb,
      vulkanAvailable: vulkanAvailable,
      tier: LocalAiTier.unsupported,
      recommendedQuant: '',
      estimatedDownloadGb: 0,
      reasons: blockers,
    );
  }

  if (os == 'macos') {
    final isAppleSilicon = archLow == 'arm64' ||
        archLow == 'aarch64' ||
        cpuModel.toLowerCase().contains('apple');
    if (isAppleSilicon) {
      if (ramGb >= 16.0 && freeDiskGb >= 8.0) {
        return HardwareProbeResult(
          osName: osName,
          arch: arch,
          cpuModel: cpuModel,
          gpuName: gpuName,
          vramGb: vramGb ?? ramGb,
          ramGb: ramGb,
          freeDiskGb: freeDiskGb,
          vulkanAvailable: vulkanAvailable,
          tier: LocalAiTier.optimal,
          recommendedQuant: 'Q8_0',
          estimatedDownloadGb: 3.5,
          reasons: const ['apple_silicon'],
        );
      }
      return HardwareProbeResult(
        osName: osName,
        arch: arch,
        cpuModel: cpuModel,
        gpuName: gpuName,
        vramGb: vramGb ?? ramGb,
        ramGb: ramGb,
        freeDiskGb: freeDiskGb,
        vulkanAvailable: vulkanAvailable,
        tier: LocalAiTier.minimum,
        recommendedQuant: 'Q4_K_M',
        estimatedDownloadGb: 2.5,
        reasons: const ['apple_silicon'],
      );
    }
    if (ramGb >= 16.0 && freeDiskGb >= 6.0) {
      return HardwareProbeResult(
        osName: osName,
        arch: arch,
        cpuModel: cpuModel,
        gpuName: gpuName,
        vramGb: vramGb,
        ramGb: ramGb,
        freeDiskGb: freeDiskGb,
        vulkanAvailable: vulkanAvailable,
        tier: LocalAiTier.cpuSlow,
        recommendedQuant: 'Q4_K_M',
        estimatedDownloadGb: 2.5,
        reasons: const ['cpu_fallback'],
      );
    }
    return HardwareProbeResult(
      osName: osName,
      arch: arch,
      cpuModel: cpuModel,
      gpuName: gpuName,
      vramGb: vramGb,
      ramGb: ramGb,
      freeDiskGb: freeDiskGb,
      vulkanAvailable: vulkanAvailable,
      tier: LocalAiTier.unsupported,
      recommendedQuant: '',
      estimatedDownloadGb: 0,
      reasons: const ['cpu_fallback', 'low_ram'],
    );
  }

  final is64Bit = archLow.contains('64') || archLow == 'amd64' || archLow == 'x86_64' || archLow == 'x64';
  if (!is64Bit) {
    return HardwareProbeResult(
      osName: osName,
      arch: arch,
      cpuModel: cpuModel,
      gpuName: gpuName,
      vramGb: vramGb,
      ramGb: ramGb,
      freeDiskGb: freeDiskGb,
      vulkanAvailable: vulkanAvailable,
      tier: LocalAiTier.unsupported,
      recommendedQuant: '',
      estimatedDownloadGb: 0,
      reasons: const ['non_desktop'],
    );
  }

  final gpuMem = vramGb ?? 0;
  if (gpuMem >= 8.0 && ramGb >= 16.0 && freeDiskGb >= 8.0) {
    return HardwareProbeResult(
      osName: osName,
      arch: arch,
      cpuModel: cpuModel,
      gpuName: gpuName,
      vramGb: vramGb,
      ramGb: ramGb,
      freeDiskGb: freeDiskGb,
      vulkanAvailable: vulkanAvailable,
      tier: LocalAiTier.optimal,
      recommendedQuant: 'Q8_0',
      estimatedDownloadGb: 3.5,
      reasons: const ['dedicated_gpu'],
    );
  }
  if (gpuMem >= 4.0 && ramGb >= 12.0 && freeDiskGb >= 6.0) {
    return HardwareProbeResult(
      osName: osName,
      arch: arch,
      cpuModel: cpuModel,
      gpuName: gpuName,
      vramGb: vramGb,
      ramGb: ramGb,
      freeDiskGb: freeDiskGb,
      vulkanAvailable: vulkanAvailable,
      tier: LocalAiTier.minimum,
      recommendedQuant: 'Q4_K_M',
      estimatedDownloadGb: 2.5,
      reasons: const ['dedicated_gpu'],
    );
  }
  if (ramGb >= 16.0 && freeDiskGb >= 6.0) {
    return HardwareProbeResult(
      osName: osName,
      arch: arch,
      cpuModel: cpuModel,
      gpuName: gpuName,
      vramGb: vramGb,
      ramGb: ramGb,
      freeDiskGb: freeDiskGb,
      vulkanAvailable: vulkanAvailable,
      tier: LocalAiTier.cpuSlow,
      recommendedQuant: 'Q4_K_M',
      estimatedDownloadGb: 2.5,
      reasons: const ['cpu_fallback'],
    );
  }
  return HardwareProbeResult(
    osName: osName,
    arch: arch,
    cpuModel: cpuModel,
    gpuName: gpuName,
    vramGb: vramGb,
    ramGb: ramGb,
    freeDiskGb: freeDiskGb,
    vulkanAvailable: vulkanAvailable,
    tier: LocalAiTier.unsupported,
    recommendedQuant: '',
    estimatedDownloadGb: 0,
    reasons: const ['cpu_fallback', 'low_ram'],
  );
}
