import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../../models/lesson.dart';
import '../audio_wav_utils.dart';

class PracticeAudio {
  static bool publicClip(String id, LessonSection section) =>
      section.practiceUrl ==
      '/api/lessons/$id/sections/${section.index}/practice.wav';

  static bool valid(Uint8List bytes, String expected) {
    if (bytes.length <= 44 || !AudioWavUtils.isRiffWav(bytes)) return false;
    final data = ByteData.sublistView(bytes);
    final size = data.getUint32(4, Endian.little) + 8;
    if (size > bytes.length || size <= 44) return false;
    int align = 0;
    for (int offset = 12; offset + 8 <= size;) {
      final tag = data.getUint32(offset);
      final len = data.getUint32(offset + 4, Endian.little);
      offset += 8;
      if (offset + len > size) return false;
      if (tag == 0x666d7420) {
        if (len < 16 ||
            data.getUint16(offset, Endian.little) != 1 ||
            data.getUint32(offset + 4, Endian.little) == 0 ||
            data.getUint16(offset + 14, Endian.little) != 16) {
          return false;
        }
        align = data.getUint16(offset + 12, Endian.little);
        if (align != data.getUint16(offset + 2, Endian.little) * 2) {
          return false;
        }
      }
      if (tag == 0x64617461) {
        return align > 0 &&
            len > 0 &&
            len % align == 0 &&
            (expected.isEmpty || sha256.convert(bytes).toString() == expected);
      }
      offset += len + len % 2;
    }
    return false;
  }
}
