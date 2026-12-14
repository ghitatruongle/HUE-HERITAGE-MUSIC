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
  final bool metalSupported;
  final bool isSimulator;
  final double? availableMemoryMb;
  final bool nativeEngineAvailable;
  final String recommendedBundleId;
  final bool isIntegratedGpu;
  final String backendName;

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
    this.metalSupported = false,
    this.isSimulator = false,
    this.availableMemoryMb,
    this.nativeEngineAvailable = false,
    this.recommendedBundleId = '',
    this.isIntegratedGpu = false,
    this.backendName = '',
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
  bool metalSupported = false,
  bool isSimulator = false,
  double? availableMemoryMb,
  bool nativeEngineAvailable = false,
  int? androidSdkInt,
  bool isIntegratedGpu = false,
  String backendName = '',
}) {
  final os = osName.trim().toLowerCase();
  final archLow = arch.trim().toLowerCase();

  if (os == 'ios') {
    final mobileBlockers = <String>[];
    if (ramGb < 3.5) mobileBlockers.add('mobile_low_ram');
    if (freeDiskGb < 3.0) mobileBlockers.add('mobile_low_disk');
    if (mobileBlockers.isNotEmpty) {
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
        reasons: mobileBlockers,
        metalSupported: metalSupported,
        isSimulator: isSimulator,
        availableMemoryMb: availableMemoryMb,
        nativeEngineAvailable: nativeEngineAvailable,
        isIntegratedGpu: isIntegratedGpu,
        backendName: backendName,
      );
    }
    if (isSimulator) {
      return HardwareProbeResult(
        osName: osName,
        arch: arch,
        cpuModel: cpuModel,
        gpuName: gpuName,
        vramGb: vramGb ?? ramGb,
        ramGb: ramGb,
        freeDiskGb: freeDiskGb,
        vulkanAvailable: vulkanAvailable,
        tier: LocalAiTier.cpuSlow,
        recommendedQuant: 'Q4_K_M',
        estimatedDownloadGb: 2.03,
        reasons: const ['ios_simulator_cpu'],
        metalSupported: false,
        isSimulator: true,
        availableMemoryMb: availableMemoryMb,
        nativeEngineAvailable: nativeEngineAvailable,
        recommendedBundleId: 'candidate_2_compact_speed',
        isIntegratedGpu: isIntegratedGpu,
        backendName: backendName,
      );
    }
    if (!metalSupported) {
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
        reasons: const ['ios_metal_unsupported'],
        metalSupported: false,
        isSimulator: false,
        availableMemoryMb: availableMemoryMb,
        nativeEngineAvailable: nativeEngineAvailable,
        isIntegratedGpu: isIntegratedGpu,
        backendName: backendName,
      );
    }
    if (ramGb >= 7.5 && freeDiskGb >= 5.0) {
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
        estimatedDownloadGb: 3.10,
        reasons: const ['ios_metal_ready'],
        metalSupported: true,
        isSimulator: false,
        availableMemoryMb: availableMemoryMb,
        nativeEngineAvailable: nativeEngineAvailable,
        recommendedBundleId: 'high_precision_q8_q5_embq6',
        isIntegratedGpu: true,
        backendName: backendName.isNotEmpty ? backendName : 'MTL0',
      );
    }
    if (ramGb >= 5.5 && freeDiskGb >= 4.0) {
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
        recommendedQuant: 'Q5_K_M',
        estimatedDownloadGb: 2.31,
        reasons: const ['ios_metal_ready'],
        metalSupported: true,
        isSimulator: false,
        availableMemoryMb: availableMemoryMb,
        nativeEngineAvailable: nativeEngineAvailable,
        recommendedBundleId: 'candidate_1_quality_first',
        isIntegratedGpu: true,
        backendName: backendName.isNotEmpty ? backendName : 'MTL0',
      );
    }
    if (ramGb >= 3.5 && freeDiskGb >= 3.5) {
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
        recommendedQuant: 'Q4_K_M',
        estimatedDownloadGb: 2.03,
        reasons: const ['ios_metal_ready'],
        metalSupported: true,
        isSimulator: false,
        availableMemoryMb: availableMemoryMb,
        nativeEngineAvailable: nativeEngineAvailable,
        recommendedBundleId: 'candidate_2_compact_speed',
        isIntegratedGpu: true,
        backendName: backendName.isNotEmpty ? backendName : 'MTL0',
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
      recommendedQuant: 'Q3_K_M',
      estimatedDownloadGb: 1.74,
      reasons: const ['ios_metal_ready', 'tight_disk_compact_quant'],
      metalSupported: true,
      isSimulator: false,
      availableMemoryMb: availableMemoryMb,
      nativeEngineAvailable: nativeEngineAvailable,
      recommendedBundleId: 'ultra_compact_q3_q4_embq6',
      isIntegratedGpu: true,
      backendName: backendName.isNotEmpty ? backendName : 'MTL0',
    );
  }

  if (os == 'android') {
    final isArm64 = archLow.contains('64');
    final androidBlockers = <String>[];
    if (!isArm64) androidBlockers.add('mobile_32bit_cpu');
    if (androidSdkInt != null && androidSdkInt < 29) {
      androidBlockers.add('android_old_os');
    }
    if (ramGb < 5.5) androidBlockers.add('mobile_low_ram');
    if (freeDiskGb < 3.0) androidBlockers.add('mobile_low_disk');
    if (androidBlockers.isNotEmpty) {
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
        reasons: androidBlockers,
        metalSupported: false,
        isSimulator: false,
        availableMemoryMb: availableMemoryMb,
        nativeEngineAvailable: nativeEngineAvailable,
        isIntegratedGpu: isIntegratedGpu,
        backendName: backendName,
      );
    }

    if (vulkanAvailable) {
      if (ramGb >= 11.0 && freeDiskGb >= 6.0) {
        return HardwareProbeResult(
          osName: osName,
          arch: arch,
          cpuModel: cpuModel,
          gpuName: gpuName,
          vramGb: vramGb,
          ramGb: ramGb,
          freeDiskGb: freeDiskGb,
          vulkanAvailable: true,
          tier: LocalAiTier.optimal,
          recommendedQuant: 'Q8_0',
          estimatedDownloadGb: 3.10,
          reasons: const ['android_vulkan_ready'],
          metalSupported: false,
          isSimulator: false,
          availableMemoryMb: availableMemoryMb,
          nativeEngineAvailable: nativeEngineAvailable,
          recommendedBundleId: 'high_precision_q8_q5_embq6',
          isIntegratedGpu: true,
          backendName: backendName.isNotEmpty ? backendName : 'Vulkan0',
        );
      }
      if (ramGb >= 7.2 && freeDiskGb >= 5.0) {
        return HardwareProbeResult(
          osName: osName,
          arch: arch,
          cpuModel: cpuModel,
          gpuName: gpuName,
          vramGb: vramGb,
          ramGb: ramGb,
          freeDiskGb: freeDiskGb,
          vulkanAvailable: true,
          tier: LocalAiTier.optimal,
          recommendedQuant: 'Q5_K_M',
          estimatedDownloadGb: 2.31,
          reasons: const ['android_vulkan_ready'],
          metalSupported: false,
          isSimulator: false,
          availableMemoryMb: availableMemoryMb,
          nativeEngineAvailable: nativeEngineAvailable,
          recommendedBundleId: 'candidate_1_quality_first',
          isIntegratedGpu: true,
          backendName: backendName.isNotEmpty ? backendName : 'Vulkan0',
        );
      }
      if (freeDiskGb >= 3.5) {
        return HardwareProbeResult(
          osName: osName,
          arch: arch,
          cpuModel: cpuModel,
          gpuName: gpuName,
          vramGb: vramGb,
          ramGb: ramGb,
          freeDiskGb: freeDiskGb,
          vulkanAvailable: true,
          tier: LocalAiTier.minimum,
          recommendedQuant: 'Q4_K_M',
          estimatedDownloadGb: 2.03,
          reasons: const ['android_vulkan_ready'],
          metalSupported: false,
          isSimulator: false,
          availableMemoryMb: availableMemoryMb,
          nativeEngineAvailable: nativeEngineAvailable,
          recommendedBundleId: 'candidate_2_compact_speed',
          isIntegratedGpu: true,
          backendName: backendName.isNotEmpty ? backendName : 'Vulkan0',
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
        vulkanAvailable: true,
        tier: LocalAiTier.minimum,
        recommendedQuant: 'Q3_K_M',
        estimatedDownloadGb: 1.74,
        reasons: const ['android_vulkan_ready', 'tight_disk_compact_quant'],
        metalSupported: false,
        isSimulator: false,
        availableMemoryMb: availableMemoryMb,
        nativeEngineAvailable: nativeEngineAvailable,
        recommendedBundleId: 'ultra_compact_q3_q4_embq6',
        isIntegratedGpu: true,
        backendName: backendName.isNotEmpty ? backendName : 'Vulkan0',
      );
    }

    if (ramGb >= 7.2 && freeDiskGb >= 5.0) {
      return HardwareProbeResult(
        osName: osName,
        arch: arch,
        cpuModel: cpuModel,
        gpuName: gpuName,
        vramGb: vramGb,
        ramGb: ramGb,
        freeDiskGb: freeDiskGb,
        vulkanAvailable: false,
        tier: LocalAiTier.cpuSlow,
        recommendedQuant: 'Q5_K_M',
        estimatedDownloadGb: 2.31,
        reasons: const ['cpu_fallback', 'vulkan_12_missing'],
        metalSupported: false,
        isSimulator: false,
        availableMemoryMb: availableMemoryMb,
        nativeEngineAvailable: nativeEngineAvailable,
        recommendedBundleId: 'candidate_1_quality_first',
        isIntegratedGpu: isIntegratedGpu,
        backendName: backendName.isNotEmpty ? backendName : 'CPU',
      );
    }
    if (freeDiskGb >= 3.5) {
      return HardwareProbeResult(
        osName: osName,
        arch: arch,
        cpuModel: cpuModel,
        gpuName: gpuName,
        vramGb: vramGb,
        ramGb: ramGb,
        freeDiskGb: freeDiskGb,
        vulkanAvailable: false,
        tier: LocalAiTier.cpuSlow,
        recommendedQuant: 'Q4_K_M',
        estimatedDownloadGb: 2.03,
        reasons: const ['cpu_fallback', 'vulkan_12_missing'],
        metalSupported: false,
        isSimulator: false,
        availableMemoryMb: availableMemoryMb,
        nativeEngineAvailable: nativeEngineAvailable,
        recommendedBundleId: 'candidate_2_compact_speed',
        isIntegratedGpu: isIntegratedGpu,
        backendName: backendName.isNotEmpty ? backendName : 'CPU',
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
      vulkanAvailable: false,
      tier: LocalAiTier.cpuSlow,
      recommendedQuant: 'Q3_K_M',
      estimatedDownloadGb: 1.74,
      reasons: const ['cpu_fallback', 'vulkan_12_missing', 'tight_disk_compact_quant'],
      metalSupported: false,
      isSimulator: false,
      availableMemoryMb: availableMemoryMb,
      nativeEngineAvailable: nativeEngineAvailable,
      recommendedBundleId: 'ultra_compact_q3_q4_embq6',
      isIntegratedGpu: isIntegratedGpu,
      backendName: backendName.isNotEmpty ? backendName : 'CPU',
    );
  }

  if (os != 'macos' && os != 'windows' && os != 'linux') {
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
      metalSupported: metalSupported,
      isSimulator: isSimulator,
      availableMemoryMb: availableMemoryMb,
      nativeEngineAvailable: nativeEngineAvailable,
      isIntegratedGpu: isIntegratedGpu,
      backendName: backendName,
    );
  }

  final is64Bit = archLow.contains('64') ||
      archLow == 'amd64' ||
      archLow == 'x86_64' ||
      archLow == 'x64' ||
      archLow == 'arm64' ||
      archLow == 'aarch64';
  if (os != 'macos' && !is64Bit) {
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
      metalSupported: false,
      isSimulator: false,
      availableMemoryMb: availableMemoryMb,
      nativeEngineAvailable: nativeEngineAvailable,
      isIntegratedGpu: isIntegratedGpu,
      backendName: backendName,
    );
  }

  final blockers = <String>[];
  if (ramGb < 7.5) blockers.add('low_ram');
  if (freeDiskGb < 4.0) blockers.add('low_disk');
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
      metalSupported: metalSupported,
      isSimulator: isSimulator,
      availableMemoryMb: availableMemoryMb,
      nativeEngineAvailable: nativeEngineAvailable,
      isIntegratedGpu: isIntegratedGpu,
      backendName: backendName,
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
          estimatedDownloadGb: 3.10,
          reasons: const ['apple_silicon'],
          metalSupported: true,
          isSimulator: false,
          availableMemoryMb: availableMemoryMb,
          nativeEngineAvailable: nativeEngineAvailable,
          recommendedBundleId: 'high_precision_q8_q5_embq6',
          isIntegratedGpu: true,
          backendName: backendName.isNotEmpty ? backendName : 'MTL0',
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
        estimatedDownloadGb: 2.03,
        reasons: const ['apple_silicon'],
        metalSupported: true,
        isSimulator: false,
        availableMemoryMb: availableMemoryMb,
        nativeEngineAvailable: nativeEngineAvailable,
        recommendedBundleId: 'candidate_2_compact_speed',
        isIntegratedGpu: true,
        backendName: backendName.isNotEmpty ? backendName : 'MTL0',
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
        estimatedDownloadGb: 2.03,
        reasons: const ['cpu_fallback'],
        metalSupported: metalSupported,
        isSimulator: false,
        availableMemoryMb: availableMemoryMb,
        nativeEngineAvailable: nativeEngineAvailable,
        recommendedBundleId: 'candidate_2_compact_speed',
        isIntegratedGpu: isIntegratedGpu,
        backendName: backendName.isNotEmpty ? backendName : 'CPU',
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
      metalSupported: metalSupported,
      isSimulator: false,
      availableMemoryMb: availableMemoryMb,
      nativeEngineAvailable: nativeEngineAvailable,
      isIntegratedGpu: isIntegratedGpu,
      backendName: backendName,
    );
  }

  final gpuMem = vramGb ?? 0;
  final osTag = os == 'linux' ? 'linux_desktop' : 'windows_desktop';

  if (vulkanAvailable &&
      !isIntegratedGpu &&
      gpuMem >= 7.5 &&
      ramGb >= 15.0 &&
      freeDiskGb >= 8.0) {
    return HardwareProbeResult(
      osName: osName,
      arch: arch,
      cpuModel: cpuModel,
      gpuName: gpuName,
      vramGb: vramGb,
      ramGb: ramGb,
      freeDiskGb: freeDiskGb,
      vulkanAvailable: true,
      tier: LocalAiTier.optimal,
      recommendedQuant: 'Q8_0',
      estimatedDownloadGb: 3.10,
      reasons: const ['dedicated_gpu'],
      metalSupported: false,
      isSimulator: false,
      availableMemoryMb: availableMemoryMb,
      nativeEngineAvailable: nativeEngineAvailable,
      recommendedBundleId: 'high_precision_q8_q5_embq6',
      isIntegratedGpu: false,
      backendName: backendName.isNotEmpty ? backendName : 'Vulkan0',
    );
  }

  if (vulkanAvailable &&
      ((!isIntegratedGpu && gpuMem >= 5.5 && ramGb >= 15.0) ||
          (isIntegratedGpu && ramGb >= 15.0)) &&
      freeDiskGb >= 6.0) {
    return HardwareProbeResult(
      osName: osName,
      arch: arch,
      cpuModel: cpuModel,
      gpuName: gpuName,
      vramGb: vramGb,
      ramGb: ramGb,
      freeDiskGb: freeDiskGb,
      vulkanAvailable: true,
      tier: LocalAiTier.optimal,
      recommendedQuant: 'Q5_K_M',
      estimatedDownloadGb: 2.31,
      reasons: [isIntegratedGpu ? 'igpu_vulkan' : 'dedicated_gpu'],
      metalSupported: false,
      isSimulator: false,
      availableMemoryMb: availableMemoryMb,
      nativeEngineAvailable: nativeEngineAvailable,
      recommendedBundleId: 'candidate_1_quality_first',
      isIntegratedGpu: isIntegratedGpu,
      backendName: backendName.isNotEmpty ? backendName : 'Vulkan0',
    );
  }

  if (vulkanAvailable &&
      ((!isIntegratedGpu && gpuMem >= 3.5 && ramGb >= 7.5) ||
          (isIntegratedGpu && ramGb >= 11.5)) &&
      freeDiskGb >= 5.0) {
    return HardwareProbeResult(
      osName: osName,
      arch: arch,
      cpuModel: cpuModel,
      gpuName: gpuName,
      vramGb: vramGb,
      ramGb: ramGb,
      freeDiskGb: freeDiskGb,
      vulkanAvailable: true,
      tier: LocalAiTier.minimum,
      recommendedQuant: 'Q4_K_M',
      estimatedDownloadGb: 2.03,
      reasons: [isIntegratedGpu ? 'igpu_vulkan' : 'dedicated_gpu'],
      metalSupported: false,
      isSimulator: false,
      availableMemoryMb: availableMemoryMb,
      nativeEngineAvailable: nativeEngineAvailable,
      recommendedBundleId: 'candidate_2_compact_speed',
      isIntegratedGpu: isIntegratedGpu,
      backendName: backendName.isNotEmpty ? backendName : 'Vulkan0',
    );
  }

  if (freeDiskGb >= 5.0) {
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
      estimatedDownloadGb: 2.03,
      reasons: [
        if (!vulkanAvailable) 'vulkan_12_missing',
        'cpu_fallback',
        osTag,
      ],
      metalSupported: false,
      isSimulator: false,
      availableMemoryMb: availableMemoryMb,
      nativeEngineAvailable: nativeEngineAvailable,
      recommendedBundleId: 'candidate_2_compact_speed',
      isIntegratedGpu: isIntegratedGpu,
      backendName: backendName.isNotEmpty ? backendName : 'CPU',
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
    tier: LocalAiTier.cpuSlow,
    recommendedQuant: 'Q3_K_M',
    estimatedDownloadGb: 1.74,
    reasons: const ['cpu_fallback', 'tight_disk_compact_quant'],
    metalSupported: false,
    isSimulator: false,
    availableMemoryMb: availableMemoryMb,
    nativeEngineAvailable: nativeEngineAvailable,
    recommendedBundleId: 'ultra_compact_q3_q4_embq6',
    isIntegratedGpu: isIntegratedGpu,
    backendName: backendName.isNotEmpty ? backendName : 'CPU',
  );
}
