import 'dart:math' as math;
import 'dart:typed_data';

class AudioWavUtils {
  static bool isRiffWav(Uint8List bytes) {
    if (bytes.length < 44) return false;
    return bytes[0] == 0x52 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x46 &&
        bytes[8] == 0x57 &&
        bytes[9] == 0x41 &&
        bytes[10] == 0x56 &&
        bytes[11] == 0x45;
  }

  static Uint8List buildWavHeader(
    int dataLength, {
    int sampleRate = 16000,
    int channels = 1,
    int bitsPerSample = 16,
  }) {
    final byteRate = sampleRate * channels * (bitsPerSample ~/ 8);
    final blockAlign = channels * (bitsPerSample ~/ 8);
    final bd = ByteData(44);
    const riff = [0x52, 0x49, 0x46, 0x46];
    const wave = [0x57, 0x41, 0x56, 0x45];
    const fmt = [0x66, 0x6D, 0x74, 0x20];
    const data = [0x64, 0x61, 0x74, 0x61];
    for (var i = 0; i < 4; i++) {
      bd.setUint8(i, riff[i]);
      bd.setUint8(8 + i, wave[i]);
      bd.setUint8(12 + i, fmt[i]);
      bd.setUint8(36 + i, data[i]);
    }
    bd.setUint32(4, 36 + dataLength, Endian.little);
    bd.setUint32(16, 16, Endian.little);
    bd.setUint16(20, 1, Endian.little);
    bd.setUint16(22, channels, Endian.little);
    bd.setUint32(24, sampleRate, Endian.little);
    bd.setUint32(28, byteRate, Endian.little);
    bd.setUint16(32, blockAlign, Endian.little);
    bd.setUint16(34, bitsPerSample, Endian.little);
    bd.setUint32(40, dataLength, Endian.little);
    return bd.buffer.asUint8List();
  }

  static bool _isCompressedAudio(Uint8List b) {
    if (b.length >= 4 && b[0] == 0x4F && b[1] == 0x67 && b[2] == 0x67 && b[3] == 0x53) {
      return true;
    }
    if ((b.length >= 3 && b[0] == 0x49 && b[1] == 0x44 && b[2] == 0x33) ||
        (b.length >= 2 && b[0] == 0xFF && (b[1] & 0xE0) == 0xE0)) {
      return true;
    }
    if (b.length >= 4 && b[0] == 0x66 && b[1] == 0x4C && b[2] == 0x61 && b[3] == 0x43) {
      return true;
    }
    if (b.length >= 8 && b[4] == 0x66 && b[5] == 0x74 && b[6] == 0x79 && b[7] == 0x70) {
      return true;
    }
    if (b.length >= 4 && b[0] == 0x1A && b[1] == 0x45 && b[2] == 0xDF && b[3] == 0xA3) {
      return true;
    }
    return false;
  }

  static Uint8List ensureWavBytes(
    Uint8List bytes, {
    int sampleRate = 16000,
    int channels = 1,
  }) {
    if (bytes.isEmpty) return bytes;
    if (isRiffWav(bytes)) {
      final bd = ByteData.sublistView(bytes);
      final riffSize = bd.getUint32(4, Endian.little);
      var badRiff = riffSize < 36 || riffSize == 0xFFFFFFFF || riffSize > bytes.length - 8;
      var pos = 12;
      int? dataPos;
      var badData = false;
      while (pos + 8 <= bytes.length) {
        final id0 = bytes[pos];
        final id1 = bytes[pos + 1];
        final id2 = bytes[pos + 2];
        final id3 = bytes[pos + 3];
        final csize = bd.getUint32(pos + 4, Endian.little);
        if (id0 == 0x64 && id1 == 0x61 && id2 == 0x74 && id3 == 0x61) {
          dataPos = pos;
          if (csize == 0 || csize == 0xFFFFFFFF || pos + 8 + csize > bytes.length) {
            badData = true;
          }
          break;
        }
        if (csize == 0xFFFFFFFF) {
          badRiff = true;
          break;
        }
        pos += 8 + csize + (csize.isOdd ? 1 : 0);
      }
      if (badRiff || badData) {
        final copy = Uint8List.fromList(bytes);
        final out = ByteData.sublistView(copy);
        out.setUint32(4, copy.length - 8, Endian.little);
        if (dataPos != null) {
          out.setUint32(dataPos + 4, copy.length - dataPos - 8, Endian.little);
        }
        return copy;
      }
      return bytes;
    }
    if (_isCompressedAudio(bytes)) {
      return bytes;
    }
    final usableLen = bytes.length & ~1;
    final header = buildWavHeader(
      usableLen,
      sampleRate: sampleRate,
      channels: channels,
      bitsPerSample: 16,
    );
    final out = Uint8List(44 + usableLen);
    out.setRange(0, 44, header);
    out.setRange(44, 44 + usableLen, bytes, 0);
    return out;
  }

  static Uint8List sliceWavBytes(Uint8List bytes, double startSec, double endSec) {
    if (!isRiffWav(bytes) || endSec <= startSec) return bytes;
    final bd = ByteData.sublistView(bytes);
    var pos = 12;
    var format = 1;
    var channels = 1;
    var sampleRate = 16000;
    var bitsPerSample = 16;
    int? dataStart;
    int? dataLen;
    while (pos + 8 <= bytes.length) {
      final id0 = bytes[pos];
      final id1 = bytes[pos + 1];
      final id2 = bytes[pos + 2];
      final id3 = bytes[pos + 3];
      final csize = bd.getUint32(pos + 4, Endian.little);
      if (id0 == 0x66 && id1 == 0x6D && id2 == 0x74 && id3 == 0x20) {
        if (pos + 8 + csize > bytes.length || csize < 16) return bytes;
        format = bd.getUint16(pos + 8, Endian.little);
        channels = bd.getUint16(pos + 10, Endian.little);
        sampleRate = bd.getUint32(pos + 12, Endian.little);
        bitsPerSample = bd.getUint16(pos + 22, Endian.little);
      } else if (id0 == 0x64 && id1 == 0x61 && id2 == 0x74 && id3 == 0x61) {
        dataStart = pos + 8;
        dataLen = csize;
        break;
      }
      if (csize == 0xFFFFFFFF) break;
      pos += 8 + csize + (csize.isOdd ? 1 : 0);
    }
    if (dataStart == null || dataLen == null || format != 1 || sampleRate <= 0 || channels <= 0 || bitsPerSample <= 0) {
      return bytes;
    }
    final blockAlign = channels * (bitsPerSample ~/ 8);
    if (blockAlign <= 0) return bytes;
    final availData = math.min(dataLen > 0 ? dataLen : bytes.length - dataStart, bytes.length - dataStart);
    final totalFrames = availData ~/ blockAlign;
    if (totalFrames <= 0) return bytes;
    final f0 = (math.max(0.0, startSec) * sampleRate).floor().clamp(0, totalFrames - 1);
    final f1 = (endSec * sampleRate).ceil().clamp(f0 + 1, totalFrames);
    final sliceBytes = (f1 - f0) * blockAlign;
    if (sliceBytes <= 0 || (f0 == 0 && f1 == totalFrames)) return bytes;
    final header = buildWavHeader(
      sliceBytes,
      sampleRate: sampleRate,
      channels: channels,
      bitsPerSample: bitsPerSample,
    );
    final out = Uint8List(44 + sliceBytes);
    out.setRange(0, 44, header);
    final srcOffset = dataStart + f0 * blockAlign;
    out.setRange(44, 44 + sliceBytes, bytes, srcOffset);
    return out;
  }

  static Uint8List encodePcm16Wav(
    Int16List samples, {
    int sampleRate = 22050,
    int channels = 1,
  }) {
    final dataBytes = samples.length * 2;
    final header = buildWavHeader(
      dataBytes,
      sampleRate: sampleRate,
      channels: channels,
      bitsPerSample: 16,
    );
    final out = Uint8List(44 + dataBytes);
    out.setRange(0, 44, header);
    final bd = ByteData.sublistView(out, 44);
    for (var i = 0; i < samples.length; i++) {
      bd.setInt16(i * 2, samples[i], Endian.little);
    }
    return out;
  }

  static Uint8List synthesizeMelodyWav({
    required List<double> times,
    required List<double> f0,
    int sampleRate = 22050,
  }) {
    if (times.isEmpty || f0.isEmpty || times.length != f0.length) {
      return encodePcm16Wav(Int16List((sampleRate * 0.5).round()), sampleRate: sampleRate);
    }
    final totalSec = math.max(1.0, times.last + 0.05);
    final nSamples = (totalSec * sampleRate).round();
    final samples = Int16List(nSamples);
    var phase = 0.0;
    var ptr = 0;
    for (var i = 0; i < nSamples; i++) {
      final t = i / sampleRate;
      while (ptr + 1 < times.length && times[ptr + 1] <= t) {
        ptr++;
      }
      final freq = f0[ptr];
      if (freq <= 40.0) {
        samples[i] = 0;
        continue;
      }
      final noteEdge = (ptr == 0 || f0[ptr - 1] <= 40.0 || (freq - f0[ptr - 1]).abs() > freq * 0.04)
          ? (t - times[ptr]).abs()
          : 0.2;
      final atk = math.min(1.0, noteEdge / 0.025 + 0.35);
      final tail = math.min(1.0, (totalSec - t) / 0.05);
      final env = math.min(atk, tail);
      phase += 2.0 * math.pi * freq / sampleRate;
      if (phase > 2.0 * math.pi * 1000) {
        phase -= 2.0 * math.pi * 1000;
      }
      final sig = 0.72 * math.sin(phase) +
          0.20 * math.sin(2.0 * phase) +
          0.08 * math.sin(3.0 * phase);
      samples[i] = (8800.0 * env * sig).round().clamp(-32767, 32767);
    }
    return encodePcm16Wav(samples, sampleRate: sampleRate);
  }
}
