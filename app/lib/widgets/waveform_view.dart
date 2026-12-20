import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/theme/app_theme.dart';
import '../services/locale_provider.dart';

WaveformData parseWaveformData(Uint8List bytes) {
  return WaveformData.fromWavBytes(bytes);
}

class WaveformData {
  final List<double> peaks;

  const WaveformData(this.peaks);

  static double _readSample(ByteData bd, int offset, int audioFormat, int bits) {
    if (audioFormat == 3 && bits == 32) {
      return bd.getFloat32(offset, Endian.little).abs().clamp(0.0, 1.0);
    }
    if (audioFormat == 1 && bits == 8) {
      return ((bd.getUint8(offset) - 128).abs() / 128.0).clamp(0.0, 1.0);
    }
    if (audioFormat == 1 && bits == 16) {
      return (bd.getInt16(offset, Endian.little).abs() / 32768.0).clamp(0.0, 1.0);
    }
    if (audioFormat == 1 && bits == 24) {
      final b0 = bd.getUint8(offset);
      final b1 = bd.getUint8(offset + 1);
      final b2 = bd.getUint8(offset + 2);
      var val = b0 | (b1 << 8) | (b2 << 16);
      if ((val & 0x800000) != 0) val -= 0x1000000;
      return (val.abs() / 8388608.0).clamp(0.0, 1.0);
    }
    if (audioFormat == 1 && bits == 32) {
      return (bd.getInt32(offset, Endian.little).abs() / 2147483648.0).clamp(0.0, 1.0);
    }
    return 0.0;
  }

  static WaveformData fromWavBytes(Uint8List bytes, {int buckets = 120}) {
    if (bytes.length < 44 || buckets <= 0) return const WaveformData([]);
    if (bytes[0] != 0x52 ||
        bytes[1] != 0x49 ||
        bytes[2] != 0x46 ||
        bytes[3] != 0x46 ||
        bytes[8] != 0x57 ||
        bytes[9] != 0x41 ||
        bytes[10] != 0x56 ||
        bytes[11] != 0x45) {
      return const WaveformData([]);
    }
    final bd = ByteData.sublistView(bytes);
    int pos = 12;
    int audioFormat = 0;
    int channels = 0;
    int bits = 0;
    int dataStart = -1;
    int dataLen = 0;
    while (pos + 8 <= bytes.length) {
      final id = String.fromCharCodes(bytes.sublist(pos, pos + 4));
      final size = bd.getUint32(pos + 4, Endian.little);
      final chunkDataStart = pos + 8;
      if (id == 'fmt ') {
        if (size < 16 || chunkDataStart + 16 > bytes.length) {
          return const WaveformData([]);
        }
        audioFormat = bd.getUint16(chunkDataStart, Endian.little);
        channels = bd.getUint16(chunkDataStart + 2, Endian.little);
        bits = bd.getUint16(chunkDataStart + 14, Endian.little);
      } else if (id == 'data') {
        dataStart = chunkDataStart;
        final avail = bytes.length - dataStart;
        if (size == 0xFFFFFFFF || size > avail) {
          dataLen = avail;
        } else {
          dataLen = size;
        }
        break;
      }
      final next = chunkDataStart + size + (size % 2);
      if (next <= pos || next > bytes.length) break;
      pos = next;
    }
    final supported = (audioFormat == 1 && (bits == 8 || bits == 16 || bits == 24 || bits == 32)) ||
        (audioFormat == 3 && bits == 32);
    if (dataStart < 0 || !supported || channels < 1 || dataLen <= 0) {
      return const WaveformData([]);
    }
    final sampleBytes = bits ~/ 8;
    final frameBytes = sampleBytes * channels;
    final frames = dataLen ~/ frameBytes;
    if (frames <= 0) return const WaveformData([]);
    final step = math.max(1, (frames / buckets).ceil());
    final peaks = <double>[];
    for (int b = 0; b < buckets; b++) {
      final start = b * step;
      if (start >= frames) break;
      final end = math.min(frames, start + step);
      double peak = 0;
      for (int f = start; f < end; f++) {
        final base = dataStart + f * frameBytes;
        if (base + frameBytes > bytes.length) break;
        double sum = 0;
        for (int c = 0; c < channels; c++) {
          sum += _readSample(bd, base + c * sampleBytes, audioFormat, bits);
        }
        final avg = sum / channels;
        if (avg > peak) peak = avg;
      }
      peaks.add(peak);
    }
    return WaveformData(peaks);
  }
}

class WaveformView extends StatelessWidget {
  final WaveformData data;
  final Color? color;
  final double? playheadFraction;

  const WaveformView({super.key, required this.data, this.color, this.playheadFraction});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final waveColor = color ?? scheme.primary;
    return Container(
      height: 96,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppRadius.md),
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.4),
      ),
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm, vertical: AppSpacing.sm),
      child: data.peaks.isEmpty
          ? Center(child: Text(context.watch<LocaleProvider>().strings.waveformEmpty))
          : CustomPaint(
              size: Size.infinite,
              painter: _WavePainter(
                peaks: data.peaks,
                color: waveColor,
                playheadFraction: playheadFraction,
                playheadColor: scheme.secondary,
              ),
            ),
    );
  }
}

class _WavePainter extends CustomPainter {
  final List<double> peaks;
  final Color color;
  final double? playheadFraction;
  final Color playheadColor;

  _WavePainter({
    required this.peaks,
    required this.color,
    this.playheadFraction,
    required this.playheadColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    final n = peaks.length;
    if (n == 0 || size.width <= 0 || size.height <= 0) return;
    final barW = size.width / n;
    for (int i = 0; i < n; i++) {
      final rawH = (peaks[i].clamp(0.0, 1.0)) * size.height * 0.9;
      final h = math.max(2.0, rawH);
      final x = i * barW;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x + barW * 0.15, (size.height - h) / 2, math.max(1.0, barW * 0.7), h),
          const Radius.circular(AppRadius.xs),
        ),
        paint,
      );
    }
    final pf = playheadFraction;
    if (pf != null && pf >= 0 && pf <= 1) {
      final px = pf * size.width;
      canvas.drawLine(
        Offset(px, 0),
        Offset(px, size.height),
        Paint()
          ..color = playheadColor
          ..strokeWidth = 2,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _WavePainter old) =>
      !listEquals(old.peaks, peaks) ||
      old.color != color ||
      old.playheadFraction != playheadFraction ||
      old.playheadColor != playheadColor;
}
