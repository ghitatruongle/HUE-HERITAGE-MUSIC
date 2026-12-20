import 'dart:math' as math;
import 'dart:typed_data';

import '../models/transcribe_result.dart';

class MidiSynthWav {
  static Uint8List render(List<TransNote> notes, {int sampleRate = 22050, double maxSeconds = 60.0}) {
    if (notes.isEmpty) return Uint8List(0);
    final rawDur = notes.map((n) => n.end).reduce(math.max);
    final totalSec = rawDur.clamp(0.25, maxSeconds);
    final totalSamples = (totalSec * sampleRate).round();
    final mix = Float32List(totalSamples);
    for (final nt in notes) {
      if (nt.start >= maxSeconds) continue;
      final sIdx = (nt.start.clamp(0.0, totalSec) * sampleRate).round();
      final eIdx = (nt.end.clamp(0.0, totalSec) * sampleRate).round();
      if (eIdx <= sIdx || sIdx >= totalSamples) continue;
      final freq = nt.freq > 0 ? nt.freq : 440.0 * math.pow(2.0, (nt.midi - 69) / 12.0).toDouble();
      final vel = (nt.velocity.clamp(16, 127) / 127.0) * 0.25;
      final len = math.min(eIdx, totalSamples) - sIdx;
      final attack = math.min(len ~/ 4, (sampleRate * 0.015).round()).clamp(1, len);
      final release = math.min(len ~/ 3, (sampleRate * 0.06).round()).clamp(1, len);
      for (int i = 0; i < len; i++) {
        double env = 1.0;
        if (i < attack) {
          env = i / attack;
        } else if (i > len - release) {
          env = (len - i) / release;
        }
        final phase = 2.0 * math.pi * freq * i / sampleRate;
        mix[sIdx + i] += vel * env * (math.sin(phase) + 0.25 * math.sin(2.0 * phase));
      }
    }
    double peak = 0;
    for (int i = 0; i < totalSamples; i++) {
      final a = mix[i].abs();
      if (a > peak) peak = a;
    }
    final gain = peak > 0.9 ? 0.9 / peak : 1.0;
    final byteLen = 44 + totalSamples * 2;
    final out = Uint8List(byteLen);
    final bd = ByteData.sublistView(out);
    out.setRange(0, 4, const [0x52, 0x49, 0x46, 0x46]);
    bd.setUint32(4, byteLen - 8, Endian.little);
    out.setRange(8, 12, const [0x57, 0x41, 0x56, 0x45]);
    out.setRange(12, 16, const [0x66, 0x6D, 0x74, 0x20]);
    bd.setUint32(16, 16, Endian.little);
    bd.setUint16(20, 1, Endian.little);
    bd.setUint16(22, 1, Endian.little);
    bd.setUint32(24, sampleRate, Endian.little);
    bd.setUint32(28, sampleRate * 2, Endian.little);
    bd.setUint16(32, 2, Endian.little);
    bd.setUint16(34, 16, Endian.little);
    out.setRange(36, 40, const [0x64, 0x61, 0x74, 0x61]);
    bd.setUint32(40, totalSamples * 2, Endian.little);
    for (int i = 0; i < totalSamples; i++) {
      final v = (mix[i] * gain).clamp(-1.0, 1.0);
      bd.setInt16(44 + i * 2, (v * 32767.0).round(), Endian.little);
    }
    return out;
  }
}
