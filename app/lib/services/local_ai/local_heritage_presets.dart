import '../../models/heritage_item.dart';

class LocalPromptPayload {
  final String caption;
  final String lyrics;
  final String vocalLanguage;
  final String taskType;
  final String solver;
  final double durationSec;
  final int inferenceSteps;
  final double guidanceScale;
  final double shift;
  final double audioCoverStrength;
  final double coverNoiseStrength;
  final int vaeChunk;
  final int vaeOverlap;
  final bool streamLayers;
  final int streamGroupSize;
  final double cfgEndRatio;
  final bool keepWarm;
  final String styleMode;
  final int bpm;
  final String keyscale;
  final String timesignature;
  final bool allowCpuFallback;

  const LocalPromptPayload({
    required this.caption,
    required this.lyrics,
    required this.vocalLanguage,
    required this.taskType,
    required this.solver,
    required this.durationSec,
    required this.inferenceSteps,
    required this.guidanceScale,
    required this.shift,
    required this.audioCoverStrength,
    required this.coverNoiseStrength,
    required this.vaeChunk,
    required this.vaeOverlap,
    required this.streamLayers,
    this.streamGroupSize = 1,
    this.cfgEndRatio = 1.0,
    this.keepWarm = false,
    this.styleMode = 'hue',
    this.bpm = 0,
    this.keyscale = '',
    this.timesignature = '',
    this.allowCpuFallback = true,
  });
}

class LocalHeritagePresets {
  static const String triggerVocal = 'hue_heritage_vocal, authentic Hue dialect singing';
  static const String triggerNhaNhac = 'hue_heritage_nha_nhac';
  static const String triggerSolo = 'hue_heritage_solo_instrument';

  static final List<HeritageItem> defaultTunes = [
    HeritageItem(
      id: 'local_co_ban',
      title: 'Cổ Bản',
      type: 'Ca Huế',
      genre: 'Ca Huế',
      artist: 'Dân gian Cố đô Huế',
      modeSystem: 'Điệu Bắc',
      instruments: 'Đàn Tranh, Đàn Nguyệt, Tỳ Bà, Đàn Nhị, Song Loan',
      verseStructure: 'Thể cổ bản cung đình Huế',
      lyrics:
          'Ai phong lưu người điệu là khách Hương Bình,\n'
          'Bên bạn chung tình với mình mà chơi ư...\n'
          'Rượu khuyên mời càng lời đinh ninh,\n'
          'Trăng bóng trăng vằng vặc luồng gió như,\n'
          'Hình khơi khéo tình cảnh lịch người xinh ư...\n'
          'Trời để dành riêng dành bạn tài danh quốc anh.',
      lyricsWithOrnaments:
          '[Intro]\n\n[Verse 1]\n'
          'Ai phong lưu người điệu là khách Hương Bình,\n'
          'Bên bạn chung tình với mình mà chơi ư...\n'
          'Rượu khuyên mời càng lời đinh ninh,\n'
          'Trăng bóng trăng vằng vặc luồng gió như,\n'
          'Hình khơi khéo tình cảnh lịch người xinh ư...\n'
          'Trời để dành riêng dành bạn tài danh quốc anh.',
      sha256: 'local_co_ban',
      size: 0,
      createdAt: '',
      hasAudio: false,
    ),
    HeritageItem(
      id: 'local_ly_muoi_thuong',
      title: 'Lý Mười Thương',
      type: 'Ca Huế',
      genre: 'Dân ca Huế',
      artist: 'Dân gian Thừa Thiên Huế',
      modeSystem: 'Điệu Lý',
      instruments: 'Sáo Trúc, Đàn Tranh, Đàn Nguyệt, Đàn Bầu, Trống Cơm, Song Loan',
      verseStructure: 'Lục bát + điệp khúc Ô tang tình tang',
      lyrics:
          'Một thương tóc xõa ngang vai,\n'
          'Hai thương đi đứng vẻ người có duyên.\n'
          'Ô tang ô tang tình tang,\n'
          'Tình tang tình ô tang tình.',
      lyricsWithOrnaments:
          '[Verse 1]\n'
          'Một thương tóc xõa ngang vai,\n'
          'Hai thương đi đứng vẻ người có duyên.\n'
          'Ô tang ô tang tình tang,\n'
          'Tình tang tình ô tang tình.\n\n'
          '[Verse 2]\n'
          'Ba thương ăn nói dịu hiền,\n'
          'Bốn thương mơ mộng mắt huyền thêm xinh.\n'
          'Ô tang ô tang tình tang,\n'
          'Tình tang tình ô tang tình.',
      sha256: 'local_ly_muoi_thuong',
      size: 0,
      createdAt: '',
      hasAudio: false,
    ),
    HeritageItem(
      id: 'local_hanh_van',
      title: 'Hành Vân',
      type: 'Ca Huế',
      genre: 'Ca Huế',
      artist: 'Dân gian Cố đô Huế',
      modeSystem: 'Điệu Bắc',
      instruments: 'Đàn Tranh, Đàn Nguyệt, Đàn Nhị',
      verseStructure: 'Bài Bắc trữ tình mượt mà',
      lyrics:
          'Dạo cung đàn, dạo cung đàn nhắn bạn mình ơi\n'
          'Ngồi nghe tiếng thêm nhớ bấy nhiêu quê hương tạm biệt\n'
          'Dù xa cách nhưng người đi khắc trọn tình quê\n'
          'Núi Ngự Bình thông chiều ngân nhẹ\n'
          'Dòng Hương đẹp tựa nhung êm gợi bao tình\n'
          'Nhịp chèo khoan nhặt dạ nào quên nào quên',
      lyricsWithOrnaments:
          '[Intro]\n\n[Đoạn 1]\n'
          'Dạo cung đàn, dạo cung đàn nhắn bạn mình ơi\n'
          'Ngồi nghe tiếng thêm nhớ bấy nhiêu quê hương tạm biệt\n'
          'Dù xa cách nhưng người đi khắc trọn tình quê\n'
          'Núi Ngự Bình thông chiều ngân nhẹ\n'
          'Dòng Hương đẹp tựa nhung êm gợi bao tình\n'
          'Nhịp chèo khoan nhặt dạ nào quên nào quên',
      sha256: 'local_hanh_van',
      size: 0,
      createdAt: '',
      hasAudio: false,
    ),
    HeritageItem(
      id: 'local_nam_binh',
      title: 'Nam Bình',
      type: 'Ca Huế',
      genre: 'Ca Huế',
      artist: 'Dân gian Cố đô Huế',
      modeSystem: 'Điệu Nam',
      instruments: 'Đàn Nguyệt, Đàn Tranh, Đàn Nhị, Phách Tiền',
      verseStructure: 'Điệu Nam ai oán khoan thai',
      lyrics:
          'Nước non a... ngàn dặm ra í đi\n'
          'Cái tình chi ê... mượn...\n'
          'Mượn màu son phấn đền ơ a nợ ô ô lý\n'
          'Đắng cay vì... đương ê độ xuân ề thì',
      lyricsWithOrnaments:
          '[Intro]\n\n[Đoạn 1]\n'
          'Nước non a... ngàn dặm ra í đi\n'
          'Cái tình chi ê... mượn...\n'
          'Mượn màu son phấn đền ơ a nợ ô ô lý\n'
          'Đắng cay vì... đương ê độ xuân ề thì',
      sha256: 'local_nam_binh',
      size: 0,
      createdAt: '',
      hasAudio: false,
    ),
    HeritageItem(
      id: 'local_xuan_nu',
      title: 'Xuân Nữ (Nhã nhạc)',
      type: 'Nhã nhạc cung đình Huế',
      genre: 'Nhã nhạc',
      artist: 'Nhã nhạc Cung đình Huế',
      modeSystem: 'Nhã nhạc cung đình',
      instruments: 'Kèn Bóp, Trống Chiến, Phách Tiền',
      isInstrumental: true,
      sha256: 'local_xuan_nu',
      size: 0,
      createdAt: '',
      hasAudio: false,
    ),
    HeritageItem(
      id: 'local_doc_tau_dan_nguyet',
      title: 'Độc tấu Đàn Nguyệt',
      type: 'Nhạc cụ truyền thống Huế',
      genre: 'Độc tấu',
      artist: 'Khí nhạc Cố đô Huế',
      modeSystem: 'Ngũ cung Điệu Bắc',
      instruments: 'Đàn Nguyệt',
      isInstrumental: true,
      sha256: 'local_doc_tau_dan_nguyet',
      size: 0,
      createdAt: '',
      hasAudio: false,
    ),
  ];

  static bool isInstrumentalRequest(
    HeritageItem? tune,
    String vocal, {
    String customLyrics = '',
  }) {
    final v = vocal.trim().toLowerCase();
    if (v == 'không lời' || v == 'khong loi' || v == 'instrumental' || v == 'none') {
      return true;
    }
    if (customLyrics.trim().isNotEmpty) {
      return false;
    }
    if (tune == null) {
      return true;
    }
    return tune.isInstrumental;
  }

  static LocalPromptPayload buildLocalPrompt({
    required HeritageItem? tune,
    required String kind,
    required String vocal,
    required String tempo,
    String mood = '',
    String style = '',
    String customLyrics = '',
    String srcAudioPath = '',
    int durationSeconds = 30,
    int inferenceSteps = 32,
    int vaeChunk = 256,
    int vaeOverlap = 64,
    bool streamLayers = true,
    int streamGroupSize = 1,
    double cfgEndRatio = 1.0,
    bool keepWarm = false,
    String styleMode = 'hue',
    String vocalLanguage = '',
    int? bpm,
    String keyscale = '',
    String timesignature = '',
    bool allowCpuFallback = true,
  }) {
    final reqInst = isInstrumentalRequest(
      tune,
      vocal,
      customLyrics: customLyrics,
    );
    var lyricsText = '[Instrumental]';
    if (!reqInst) {
      if (customLyrics.trim().isNotEmpty) {
        lyricsText = customLyrics.trim();
      } else if (tune != null) {
        final rawLyrics = tune.lyricsWithOrnaments.trim().isNotEmpty
            ? tune.lyricsWithOrnaments.trim()
            : tune.lyrics.trim();
        if (rawLyrics.isNotEmpty) {
          lyricsText = rawLyrics;
        }
      }
    }
    final effectiveInst = reqInst || lyricsText == '[Instrumental]';
    final cleanStyleMode = styleMode.trim().toLowerCase() == 'neutral' ? 'neutral' : 'hue';
    final hasSource = srcAudioPath.trim().isNotEmpty;
    final title = tune?.title.trim() ?? '';
    final genre = tune?.genre.trim() ?? tune?.type.trim() ?? '';
    final mode = tune?.modeSystem.trim() ?? '';
    final instruments = tune?.instruments.trim() ?? '';

    final parts = <String>[];
    if (cleanStyleMode == 'hue') {
      String trigger;
      if (!effectiveInst) {
        trigger = triggerVocal;
      } else {
        final hay = '$title $genre ${tune?.type ?? ''} $instruments'.toLowerCase();
        final isNhaNhac = hay.contains('nhã nhạc') ||
            hay.contains('nha nhac') ||
            hay.contains('cung đình') ||
            hay.contains('cung dinh') ||
            hay.contains('hòa tấu') ||
            hay.contains('hoa tau') ||
            hay.contains('ngũ tuyệt') ||
            hay.contains('ngu tuyet') ||
            hay.contains('đại nhạc') ||
            hay.contains('dai nhac') ||
            hay.contains('tiểu nhạc') ||
            hay.contains('tieu nhac') ||
            hay.contains('bát âm') ||
            hay.contains('bat am');
        trigger = isNhaNhac ? triggerNhaNhac : triggerSolo;
      }
      parts.add(trigger);
      if (effectiveInst) {
        parts.add('traditional Vietnamese Hue music');
      } else {
        final vocalHint = vocal.trim() == 'Nam' ? 'male Hue vocal' : 'female Hue vocal';
        parts.add('traditional Vietnamese Ca Hue chamber music, $vocalHint with expressive melismatic ornaments');
      }
      if (title.isNotEmpty) {
        parts.add(title);
      }
      if (mode.isNotEmpty) {
        parts.add(mode);
      }
    } else {
      if (effectiveInst) {
        parts.add('instrumental arrangement');
      } else {
        final vocalHint = vocal.trim() == 'Nam' ? 'male vocal' : 'female vocal';
        parts.add(vocalHint);
      }
    }

    if (instruments.isNotEmpty && cleanStyleMode == 'hue') {
      parts.add('accompanied by $instruments');
    }
    if (mood.trim().isNotEmpty) {
      parts.add('mood: ${mood.trim()}');
    }
    if (style.trim().isNotEmpty) {
      parts.add(style.trim());
    }
    if (tempo.trim().isNotEmpty) {
      final tempoEn = switch (tempo.trim()) {
        'Chậm' => 'slow stately tempo',
        'Nhanh' => 'lively moderate tempo',
        _ => 'moderate lyrical tempo',
      };
      parts.add(tempoEn);
    }

    final rawLang = vocalLanguage.trim().toLowerCase();
    final effectiveLang = effectiveInst
        ? 'unknown'
        : ((rawLang.isNotEmpty && rawLang != 'auto') ? rawLang : 'vi');
    final effBpm = (bpm != null && bpm > 0) ? bpm : (tune?.bpm != null ? tune!.bpm!.round() : 0);
    final effKeyscale = keyscale.trim().isNotEmpty ? keyscale.trim() : (tune?.tonal.trim() ?? '');
    final maxDur = hasSource ? 78 : 120;

    return LocalPromptPayload(
      caption: parts.join(', '),
      lyrics: lyricsText,
      vocalLanguage: effectiveLang,
      taskType: hasSource ? 'cover' : 'text2music',
      solver: 'euler',
      durationSec: durationSeconds.clamp(10, maxDur).toDouble(),
      inferenceSteps: inferenceSteps,
      guidanceScale: 4.0,
      shift: 3.0,
      audioCoverStrength: hasSource ? 0.75 : 1.0,
      coverNoiseStrength: hasSource ? 0.5 : 0.0,
      vaeChunk: vaeChunk,
      vaeOverlap: vaeOverlap,
      streamLayers: streamLayers,
      streamGroupSize: streamGroupSize,
      cfgEndRatio: cfgEndRatio,
      keepWarm: keepWarm,
      styleMode: cleanStyleMode,
      bpm: effBpm,
      keyscale: effKeyscale,
      timesignature: timesignature.trim(),
      allowCpuFallback: allowCpuFallback,
    );
  }
}
