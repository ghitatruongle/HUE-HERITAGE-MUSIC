import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'hardware_probe_models.dart';

class HardwareProbeService {
  static bool get isDesktopSupported => Platform.isWindows || Platform.isMacOS;
  static bool get shouldAutoProbe => !Platform.environment.containsKey('FLUTTER_TEST');

  static Future<String> _runCmd(String exe, List<String> args) async {
    try {
      final res = await Process.run(exe, args).timeout(const Duration(seconds: 4));
      if (res.exitCode == 0) {
        return res.stdout.toString().trim();
      }
    } catch (_) {}
    return '';
  }

  static Future<String> _probeDir() async {
    try {
      final dir = await getApplicationSupportDirectory();
      if (dir.existsSync()) return dir.path;
    } catch (_) {}
    return Directory.current.path;
  }

  static Future<double> _macFreeDiskGb(String path) async {
    final out = await _runCmd('df', ['-k', path]);
    final lines = out.split('\n').where((l) => l.trim().isNotEmpty).toList();
    if (lines.length < 2) return 0;
    final parts = lines.last.trim().split(RegExp(r'\s+'));
    if (parts.length < 4) return 0;
    final availKb = double.tryParse(parts[3]) ?? 0;
    return availKb / (1024 * 1024);
  }

  static Future<HardwareProbeResult> _probeMacOs() async {
    final sysRaw = await _runCmd('sysctl', ['-n', 'hw.machine', 'machdep.cpu.brand_string', 'hw.memsize']);
    final lines = sysRaw.split('\n').map((e) => e.trim()).toList();
    final arch = lines.isNotEmpty && lines[0].isNotEmpty ? lines[0] : 'arm64';
    final cpu = lines.length > 1 && lines[1].isNotEmpty ? lines[1] : 'Apple Silicon';
    final memBytes = lines.length > 2 ? (double.tryParse(lines[2]) ?? 0) : 0;
    final ramGb = memBytes / (1024 * 1024 * 1024);
    final freeDiskGb = await _macFreeDiskGb(await _probeDir());
    final isAppleSilicon = arch.toLowerCase() == 'arm64' || cpu.toLowerCase().contains('apple');
    return evaluateHardwareCapability(
      osName: 'macos',
      arch: arch,
      cpuModel: cpu,
      gpuName: isAppleSilicon ? '$cpu (Metal)' : 'Intel Mac',
      vramGb: isAppleSilicon ? ramGb : null,
      ramGb: ramGb,
      freeDiskGb: freeDiskGb,
    );
  }

  static Future<HardwareProbeResult> _probeWindows() async {
    final arch = (Platform.environment['PROCESSOR_ARCHITECTURE'] ?? 'AMD64').trim();
    final targetPath = await _probeDir();
    final driveLetter = targetPath.length >= 2 && targetPath[1] == ':' ? targetPath[0] : 'C';

    var cpu = '';
    var ramGb = 0.0;
    var freeDiskGb = 0.0;
    var gpuName = '';
    double? vramGb;

    final psInfo = await _runCmd('powershell', [
      '-NoProfile',
      '-Command',
      r"$cs = Get-CimInstance Win32_ComputerSystem; $cpu = (Get-CimInstance Win32_Processor | Select-Object -First 1).Name; $drv = Get-PSDrive -Name '" +
          driveLetter +
          r"' -ErrorAction SilentlyContinue; $free = if ($drv) { [double]$drv.Free } else { 0 }; [PSCustomObject]@{ram=[double]$cs.TotalPhysicalMemory;cpu=$cpu;free=$free} | ConvertTo-Json -Compress",
    ]);
    if (psInfo.isNotEmpty) {
      try {
        final map = jsonDecode(psInfo);
        if (map is Map) {
          ramGb = ((map['ram'] as num?)?.toDouble() ?? 0) / (1024 * 1024 * 1024);
          freeDiskGb = ((map['free'] as num?)?.toDouble() ?? 0) / (1024 * 1024 * 1024);
          cpu = map['cpu']?.toString().trim() ?? '';
        }
      } catch (_) {}
    }

    final nvOut = await _runCmd('nvidia-smi', [
      '--query-gpu=name,memory.total',
      '--format=csv,noheader,nounits',
    ]);
    if (nvOut.isNotEmpty) {
      final first = nvOut.split('\n').first.split(',');
      if (first.length >= 2) {
        gpuName = first[0].trim();
        final mb = double.tryParse(first[1].trim());
        if (mb != null && mb > 0) {
          vramGb = mb / 1024.0;
        }
      }
    }

    if (gpuName.isEmpty) {
      final regGpu = await _runCmd('powershell', [
        '-NoProfile',
        '-Command',
        r"$g = Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Class\{4d36e968-e325-11ce-bfc1-08002be10318}\0*' -ErrorAction SilentlyContinue | Where-Object { $_.DriverDesc } | Select-Object DriverDesc, @{n='qmem';e={$_.'HardwareInformation.qwMemorySize'}} | Sort-Object qmem -Descending | Select-Object -First 1; if ($g) { $g | ConvertTo-Json -Compress }",
      ]);
      if (regGpu.isNotEmpty) {
        try {
          final map = jsonDecode(regGpu);
          if (map is Map) {
            gpuName = map['DriverDesc']?.toString().trim() ?? '';
            final qb = (map['qmem'] as num?)?.toDouble();
            if (qb != null && qb > 0) {
              vramGb = qb / (1024 * 1024 * 1024);
            }
          }
        } catch (_) {}
      }
    }

    final windir = Platform.environment['WINDIR'] ?? r'C:\Windows';
    final vulkanAvailable = File('$windir\\System32\\vulkan-1.dll').existsSync();

    return evaluateHardwareCapability(
      osName: 'windows',
      arch: arch,
      cpuModel: cpu,
      gpuName: gpuName,
      vramGb: vramGb,
      ramGb: ramGb,
      freeDiskGb: freeDiskGb,
      vulkanAvailable: vulkanAvailable,
    );
  }

  static Future<HardwareProbeResult> probe() async {
    if (Platform.isMacOS) {
      return _probeMacOs();
    }
    if (Platform.isWindows) {
      return _probeWindows();
    }
    return evaluateHardwareCapability(
      osName: Platform.operatingSystem,
      arch: '',
      cpuModel: '',
      gpuName: '',
      ramGb: 0,
      freeDiskGb: 0,
    );
  }
}
