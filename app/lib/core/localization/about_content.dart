enum GuideMotif { gate, moon, boat, incense, lotus, stage, fiddle, zither, pear, mono, flute }

class AboutCardData {
  final String id;
  final String indexLabel;
  final String topic;
  final int sortOrder;
  final String tagVi;
  final String tagEn;
  final String titleVi;
  final String titleEn;
  final String subtitleVi;
  final String subtitleEn;
  final String summaryVi;
  final String summaryEn;
  final List<String> highlightsVi;
  final List<String> highlightsEn;
  final List<String> matchTerms;
  final GuideMotif motif;
  final String? source;
  final String? sourceLabel;
  final String? sourceLabelEn;
  final int accentIndex;
  final String imageUrl;
  final int imageRev;
  final int version;
  final bool isBuiltin;
  final String updatedByUsername;
  final String updatedAt;

  const AboutCardData({
    required this.id,
    required this.indexLabel,
    this.topic = '',
    this.sortOrder = 0,
    this.tagVi = '',
    this.tagEn = '',
    required this.titleVi,
    required this.titleEn,
    required this.subtitleVi,
    required this.subtitleEn,
    required this.summaryVi,
    required this.summaryEn,
    this.highlightsVi = const [],
    this.highlightsEn = const [],
    this.matchTerms = const [],
    required this.motif,
    this.source,
    this.sourceLabel,
    this.sourceLabelEn,
    required this.accentIndex,
    this.imageUrl = '',
    this.imageRev = 0,
    this.version = 1,
    this.isBuiltin = true,
    this.updatedByUsername = '',
    this.updatedAt = '',
  });

  bool get hasImage => imageUrl.isNotEmpty;

  String tag(bool isVi) => isVi ? tagVi : (tagEn.isNotEmpty ? tagEn : tagVi);
  String title(bool isVi) => isVi ? titleVi : (titleEn.isNotEmpty ? titleEn : titleVi);
  String subtitle(bool isVi) => isVi ? subtitleVi : (subtitleEn.isNotEmpty ? subtitleEn : subtitleVi);
  String summary(bool isVi) => isVi ? summaryVi : (summaryEn.isNotEmpty ? summaryEn : summaryVi);
  List<String> highlights(bool isVi) =>
      isVi ? highlightsVi : (highlightsEn.isNotEmpty ? highlightsEn : highlightsVi);

  static GuideMotif parseMotif(String raw) {
    final lower = raw.trim().toLowerCase();
    for (final m in GuideMotif.values) {
      if (m.name == lower) return m;
    }
    return GuideMotif.lotus;
  }

  static List<String> _parseStringList(dynamic raw) {
    if (raw is List) {
      return raw.map((e) => e.toString().trim()).where((e) => e.isNotEmpty).toList();
    }
    return const [];
  }

  factory AboutCardData.fromJson(Map<String, dynamic> json, {int position = 1}) {
    final rawSource = (json['source_url'] ?? json['source'] ?? '').toString().trim();
    final rawLabelVi = (json['source_label_vi'] ?? json['source_label'] ?? '').toString().trim();
    final rawLabelEn = (json['source_label_en'] ?? '').toString().trim();
    final fallbackIndex = position.toString().padLeft(2, '0');
    final rawIndex = (json['index_label'] ?? '').toString().trim();
    final accentRaw = json['accent_index'];
    final accent = accentRaw is num ? accentRaw.toInt().clamp(0, 5) : 0;
    final sortRaw = json['sort_order'];
    final revRaw = json['image_rev'];
    final verRaw = json['version'];
    return AboutCardData(
      id: (json['id'] ?? '').toString(),
      indexLabel: rawIndex.isNotEmpty ? rawIndex : fallbackIndex,
      topic: (json['topic'] ?? '').toString(),
      sortOrder: sortRaw is num ? sortRaw.toInt() : position,
      tagVi: (json['tag_vi'] ?? '').toString(),
      tagEn: (json['tag_en'] ?? '').toString(),
      titleVi: (json['title_vi'] ?? '').toString(),
      titleEn: (json['title_en'] ?? '').toString(),
      subtitleVi: (json['subtitle_vi'] ?? '').toString(),
      subtitleEn: (json['subtitle_en'] ?? '').toString(),
      summaryVi: (json['summary_vi'] ?? '').toString(),
      summaryEn: (json['summary_en'] ?? '').toString(),
      highlightsVi: _parseStringList(json['highlights_vi']),
      highlightsEn: _parseStringList(json['highlights_en']),
      matchTerms: _parseStringList(json['match_terms']),
      motif: parseMotif((json['motif'] ?? '').toString()),
      source: rawSource.isEmpty ? null : rawSource,
      sourceLabel: rawLabelVi.isEmpty ? null : rawLabelVi,
      sourceLabelEn: rawLabelEn.isEmpty ? null : rawLabelEn,
      accentIndex: accent,
      imageUrl: (json['image_url'] ?? '').toString(),
      imageRev: revRaw is num ? revRaw.toInt() : 0,
      version: verRaw is num ? verRaw.toInt() : 1,
      isBuiltin: json['is_builtin'] == true,
      updatedByUsername: (json['updated_by_username'] ?? '').toString(),
      updatedAt: (json['updated_at'] ?? '').toString(),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'index_label': indexLabel,
      'topic': topic,
      'sort_order': sortOrder,
      'tag_vi': tagVi,
      'tag_en': tagEn,
      'title_vi': titleVi,
      'title_en': titleEn,
      'subtitle_vi': subtitleVi,
      'subtitle_en': subtitleEn,
      'summary_vi': summaryVi,
      'summary_en': summaryEn,
      'highlights_vi': highlightsVi,
      'highlights_en': highlightsEn,
      'match_terms': matchTerms,
      'motif': motif.name,
      'accent_index': accentIndex,
      'source_url': source ?? '',
      'source_label_vi': sourceLabel ?? '',
      'source_label_en': sourceLabelEn ?? '',
      'image_url': imageUrl,
      'image_rev': imageRev,
      'version': version,
      'is_builtin': isBuiltin,
      'updated_by_username': updatedByUsername,
      'updated_at': updatedAt,
    };
  }
}

const List<AboutCardData> kAboutCards = [
  AboutCardData(
    id: 'court',
    indexLabel: '01',
    topic: 'traditions',
    tagVi: 'Triều đình',
    tagEn: 'Royal court',
    titleVi: 'Âm nhạc cung đình',
    titleEn: 'Royal court music',
    subtitleVi: 'Nhã nhạc trong nghi lễ triều đình',
    subtitleEn: 'Nhã nhạc in royal ceremonies',
    summaryVi:
        'Trong cung điện, tại đàn tế và ở các miếu, tiếng nhạc theo từng nghi thức của triều đình Huế.',
    summaryEn:
        'In Huế’s palaces, at ceremonial altars and in ancestral temples, music accompanied each stage of court ritual.',
    highlightsVi: ['Đại nhạc và Tiểu nhạc', 'Nhạc đệm múa cung đình', 'Âm nhạc trong Tuồng cung đình'],
    highlightsEn: ['Đại nhạc and Tiểu nhạc ensembles', 'Music for court dances', 'Music for Tuồng at court'],
    matchTerms: ['nhã nhạc', 'nha nhac', 'cung đình', 'cung dinh', 'đăng đàn cung'],
    motif: GuideMotif.gate,
    accentIndex: 0,
  ),
  AboutCardData(
    id: 'chamber',
    indexLabel: '02',
    topic: 'traditions',
    tagVi: 'Phủ đệ',
    tagEn: 'Princely homes',
    titleVi: 'Âm nhạc thính phòng',
    titleEn: 'Chamber music',
    subtitleVi: 'Ca Huế và hòa tấu nhạc Huế',
    subtitleEn: 'Ca Huế singing and instrumental ensembles',
    summaryVi:
        'Trong những buổi gặp gỡ ở phủ đệ và tư gia, người yêu nhạc cùng thưởng thức tiếng đàn, giọng ca qua các bài bản thuộc hệ thống điệu Bắc và điệu Nam.',
    summaryEn:
        'In princely residences and private homes, listeners gathered to hear singers and instrumentalists perform pieces in the Bắc and Nam modes.',
    highlightsVi: ['Nam Ai', 'Nam Bình', 'Tứ Đại Cảnh'],
    highlightsEn: ['Nam Ai', 'Nam Bình', 'Tứ Đại Cảnh'],
    matchTerms: ['ca huế', 'ca hue', 'thính phòng', 'tứ đại cảnh', 'nam bình', 'nam ai'],
    motif: GuideMotif.moon,
    accentIndex: 1,
  ),
  AboutCardData(
    id: 'folk',
    indexLabel: '03',
    topic: 'traditions',
    tagVi: 'Đời sống',
    tagEn: 'Daily life',
    titleVi: 'Âm nhạc dân gian',
    titleEn: 'Folk music',
    subtitleVi: 'Câu hò trên sông, lời ru trong nhà',
    subtitleEn: 'River songs and lullabies',
    summaryVi:
        'Từ bến sông đến đồng ruộng, câu hò theo nhịp lao động. Trong gia đình và làng xóm, trẻ nhỏ làm quen với âm nhạc qua lời ru và đồng dao.',
    summaryEn:
        'Along the rivers and in the fields, workers sing hò in time with their work. At home and in the village, children learn their first tunes through lullabies and rhymes.',
    highlightsVi: ['Hò giã gạo', 'Hò mái nhì, hò mái đẩy', 'Vè kể chuyện và các điệu lý'],
    highlightsEn: [
      'Rice-pounding songs',
      'Boat songs of the mái nhì and mái đẩy styles',
      'Narrative verse and lý songs'
    ],
    matchTerms: ['dân ca', 'dan ca', 'hò giã gạo', 'hò mái', 'lý hoài nam', 'lý mười thương'],
    motif: GuideMotif.boat,
    accentIndex: 2,
  ),
  AboutCardData(
    id: 'ritual',
    indexLabel: '04',
    topic: 'traditions',
    tagVi: 'Lễ làng',
    tagEn: 'Village rites',
    titleVi: 'Âm nhạc tín ngưỡng, nghi lễ dân gian',
    titleEn: 'Folk religious and ritual music',
    subtitleVi: 'Chầu văn Huế và nhạc lễ',
    subtitleEn: 'Chầu văn Huế and ceremonial music',
    summaryVi:
        'Ở đình, đền, miếu và điện thờ, tiếng đàn và lời hát gắn với sinh hoạt tín ngưỡng của cộng đồng làng xã.',
    summaryEn:
        'At communal houses, temples and shrines, singing and instrumental music accompany local acts of worship.',
    highlightsVi: ['Nhạc trong lễ tế làng', 'Nhạc trong lễ cầu ngư', 'Nhạc tang trong nghi thức tiễn đưa'],
    highlightsEn: ['Music for village ceremonies', 'Music for rites seeking a good catch', 'Funeral music'],
    matchTerms: ['chầu văn', 'chau van', 'nhạc lễ', 'lễ cầu ngư'],
    motif: GuideMotif.incense,
    accentIndex: 3,
  ),
  AboutCardData(
    id: 'buddhist',
    indexLabel: '05',
    topic: 'traditions',
    tagVi: 'Thiền môn',
    tagEn: 'Monastic life',
    titleVi: 'Âm nhạc Phật giáo',
    titleEn: 'Buddhist music',
    subtitleVi: 'Lời kinh và tiếng tán nơi cửa chùa',
    subtitleEn: 'Chanting and hymns in Buddhist temples',
    summaryVi:
        'Trong chùa và tu viện ở Huế, cách cất giọng thay đổi theo từng phần của thời kinh và nghi lễ.',
    summaryEn:
        'In Huế’s Buddhist temples and monasteries, the voice shifts between different forms of chanting as the service unfolds.',
    highlightsVi: ['Tụng kinh và niệm Phật', 'Tán và xướng', 'Âm nhạc trong nghi lễ trai đàn'],
    highlightsEn: [
      'Sutra chanting and recitation of the Buddha’s name',
      'Sung praises and intoned calls',
      'Music for trai đàn ceremonies'
    ],
    matchTerms: ['phật giáo', 'tụng kinh', 'trai đàn'],
    motif: GuideMotif.lotus,
    accentIndex: 4,
  ),
  AboutCardData(
    id: 'stage',
    indexLabel: '06',
    topic: 'traditions',
    tagVi: 'Diễn xướng',
    tagEn: 'Performance',
    titleVi: 'Âm nhạc sân khấu truyền thống',
    titleEn: 'Traditional theatre music',
    subtitleVi: 'Tuồng và bài chòi',
    subtitleEn: 'Tuồng theatre and bài chòi games',
    summaryVi:
        'Trên sân khấu Tuồng, tiếng nhạc theo lời ca và động tác của nhân vật. Trong hội bài chòi, người chơi lắng nghe câu hô để nhận ra tên quân bài.',
    summaryEn:
        'In Tuồng theatre, music follows the characters’ singing and gestures. At a bài chòi festival, players listen for clues in sung verses to identify a card.',
    highlightsVi: [
      'Hát Tuồng trên sân khấu',
      'Hô bài chòi trong lễ hội',
      'Diễn xướng dân gian trong sinh hoạt cộng đồng'
    ],
    highlightsEn: [
      'Tuồng singing on stage',
      'Bài chòi calls at festivals',
      'Folk performances at community gatherings'
    ],
    matchTerms: ['tuồng', 'bài chòi'],
    motif: GuideMotif.stage,
    accentIndex: 5,
  ),
];

const _ensembleSource =
    'https://vienamnhac.vn/khong-gian-nhac-viet/bao-tang/dan-nhac/dan-nhac-thinh-phong-hue';
const _ensembleName = 'Viện Âm nhạc · Dàn nhạc thính phòng Huế';
const _ensembleNameEn = 'Vietnam Institute of Musicology · Huế Chamber Ensemble';

const kAboutInstruments = [
  AboutCardData(
    id: 'moon',
    indexLabel: '01',
    topic: 'instruments',
    titleVi: 'Đàn nguyệt',
    titleEn: 'Đàn nguyệt · Moon lute',
    subtitleVi: 'Hai dây đàn trên bầu đàn tròn như vầng trăng.',
    subtitleEn: 'Two strings stretch over a round soundbox.',
    summaryVi:
        'Tay phải gảy dây, tay trái bấm trên những phím cao. Khoảng trống giữa dây và cần đàn cho phép người chơi nhấn sâu để thay đổi cao độ.',
    summaryEn:
        'The player plucks the strings with the right hand. Tall frets leave room for the left hand to press the strings deeper and bend the pitch.',
    motif: GuideMotif.moon,
    accentIndex: 0,
    source: _ensembleSource,
    sourceLabel: _ensembleName,
    sourceLabelEn: _ensembleNameEn,
  ),
  AboutCardData(
    id: 'fiddle',
    indexLabel: '02',
    topic: 'instruments',
    titleVi: 'Đàn nhị',
    titleEn: 'Đàn nhị · Two-string fiddle',
    subtitleVi: 'Vĩ kéo luồn giữa hai dây, bầu đàn nhỏ nằm ở chân cần.',
    subtitleEn: 'The bow passes between two strings above a small resonator.',
    summaryVi:
        'Người chơi dựng đàn thẳng đứng, tay trái bấm trực tiếp trên dây. Đổi hướng kéo vĩ và lướt ngón tay giúp nối các nốt thành một câu liền hơi.',
    summaryEn:
        'The player holds the fiddle upright. Changing bow direction while sliding a finger along the strings lets one note flow into the next.',
    motif: GuideMotif.fiddle,
    accentIndex: 1,
    source: _ensembleSource,
    sourceLabel: _ensembleName,
    sourceLabelEn: _ensembleNameEn,
  ),
  AboutCardData(
    id: 'zither',
    indexLabel: '03',
    topic: 'instruments',
    titleVi: 'Đàn tranh',
    titleEn: 'Đàn tranh · Zither',
    subtitleVi: 'Các dây căng dọc mặt đàn, mỗi dây tựa trên một ngựa đàn.',
    subtitleEn: 'Each string rests on a separate movable bridge.',
    summaryVi:
        'Tay phải gảy dây ở một phía của hàng ngựa đàn. Ở phía bên kia, tay trái nhấn hoặc rung dây để uốn cao độ của âm vừa gảy.',
    summaryEn:
        'The right hand plucks on one side of the bridges. On the other side the left hand presses or shakes the strings to bend a ringing note.',
    motif: GuideMotif.zither,
    accentIndex: 2,
    source: _ensembleSource,
    sourceLabel: _ensembleName,
    sourceLabelEn: _ensembleNameEn,
  ),
  AboutCardData(
    id: 'pear',
    indexLabel: '04',
    topic: 'instruments',
    titleVi: 'Đàn tỳ bà',
    titleEn: 'Đàn tỳ bà · Pear-shaped lute',
    subtitleVi: 'Bốn dây chạy dọc thân đàn hình quả lê.',
    subtitleEn: 'Four strings run along a pear-shaped body.',
    summaryVi:
        'Khi ôm đàn gần thẳng đứng, người chơi bấm phím bằng tay trái và gảy bằng tay phải. Những lần gảy liên tiếp thật nhanh tạo thành một tiếng vê kéo dài.',
    summaryEn:
        'The player holds the lute nearly upright, fretting with the left hand and plucking with the right. Rapid repeated strokes sustain the sound.',
    motif: GuideMotif.pear,
    accentIndex: 3,
    source: _ensembleSource,
    sourceLabel: _ensembleName,
    sourceLabelEn: _ensembleNameEn,
  ),
  AboutCardData(
    id: 'mono',
    indexLabel: '05',
    topic: 'instruments',
    titleVi: 'Đàn bầu',
    titleEn: 'Đàn bầu · Monochord',
    subtitleVi: 'Một dây đàn nối với cần mềm để uốn tiếng.',
    subtitleEn: 'A flexible rod controls the pitch of a single string.',
    summaryVi:
        'Người chơi chạm nhẹ vào một điểm trên dây rồi gảy để tạo âm bồi. Tay còn lại đẩy hoặc kéo cần đàn, làm một tiếng ngân có thể lượn lên rồi hạ xuống.',
    summaryEn:
        'The player lightly touches a node on the string and plucks to produce a harmonic. Pushing and pulling the rod makes the note rise and fall.',
    motif: GuideMotif.mono,
    accentIndex: 4,
    source: _ensembleSource,
    sourceLabel: _ensembleName,
    sourceLabelEn: _ensembleNameEn,
  ),
  AboutCardData(
    id: 'flute',
    indexLabel: '06',
    topic: 'instruments',
    titleVi: 'Sáo trúc',
    titleEn: 'Sáo trúc · Bamboo flute',
    subtitleVi: 'Ống trúc có lỗ thổi và các lỗ bấm dọc thân.',
    subtitleEn: 'A bamboo tube with an embouchure hole and finger holes.',
    summaryVi:
        'Người thổi đặt sáo nằm ngang, hướng luồng hơi qua mép lỗ thổi. Khi các ngón tay lần lượt đóng và mở lỗ bấm, chiều dài cột khí rung trong ống thay đổi.',
    summaryEn:
        'The flutist holds the instrument horizontally and blows across the edge of the opening. Covering and uncovering the finger holes changes the length of the vibrating air column.',
    motif: GuideMotif.flute,
    accentIndex: 5,
    source: _ensembleSource,
    sourceLabel: _ensembleName,
    sourceLabelEn: _ensembleNameEn,
  ),
];

const kAboutArtisans = [
  AboutCardData(
    id: 'minh-man',
    indexLabel: '01',
    topic: 'artisans',
    titleVi: 'Minh Mẫn',
    titleEn: 'Minh Mẫn',
    subtitleVi: 'Ca Huế · Sịa, Quảng Điền',
    subtitleEn: 'Ca Huế singing · Sịa, Quảng Điền',
    summaryVi:
        'Thuở nhỏ, sau mỗi buổi chợ ở Sịa, Nguyễn Thị Mẫn thường tìm đến những chiếu đàn để xin ca vài bài. Bà học cả đàn nguyệt, đàn bầu và đàn tranh. Về sau, bà cùng nghệ nhân Thanh Hương truyền dạy Ca Huế cho trẻ mồ côi.',
    summaryEn:
        'After market days in Sịa, young Nguyễn Thị Mẫn would seek out musicians and ask to sing. She studied the moon lute, monochord and zither. Later she and Thanh Hương taught Ca Huế to children at an orphanage.',
    motif: GuideMotif.boat,
    accentIndex: 0,
    source:
        'https://huengaynay.vn/van-hoa-nghe-thuat/van-nghe-am-nhac/nghe-nhan-minh-man-va-hanh-trinh-den-voi-ca-hue-54178.html',
    sourceLabel: 'Huế Ngày Nay · Nghệ nhân Minh Mẫn và hành trình đến với ca Huế',
    sourceLabelEn: 'Huế Ngày Nay · Artisan Minh Mẫn and her journey into Ca Huế',
  ),
  AboutCardData(
    id: 'lu-huu-thi',
    indexLabel: '02',
    topic: 'artisans',
    titleVi: 'Lữ Hữu Thi',
    titleEn: 'Lữ Hữu Thi',
    subtitleVi: 'Nhã nhạc · Làng Thế Lại Thượng',
    subtitleEn: 'Court music · Thế Lại Thượng village',
    summaryVi:
        'Sinh ra trong một gia đình làm nghề nhạc lễ, Lữ Hữu Thi từng là thành viên đội nhạc Hòa Thanh dưới triều Bảo Đại. Ông là một trong những nhạc công cuối cùng của đội nhạc cung đình này.',
    summaryEn:
        'Born into a family of ceremonial musicians, Lữ Hữu Thi played in the Hòa Thanh ensemble under Emperor Bảo Đại. He was one of the last surviving members of this court ensemble.',
    motif: GuideMotif.gate,
    accentIndex: 1,
    source: 'https://huengaynay.vn/thua-thien-hue-cuoi-tuan/dien-dan/nghe-nhan-xu-hue-1739.html',
    sourceLabel: 'Huế Ngày Nay · Nghệ nhân xứ Huế',
    sourceLabelEn: 'Huế Ngày Nay · Artisans of Huế',
  ),
  AboutCardData(
    id: 'thanh-huong',
    indexLabel: '03',
    topic: 'artisans',
    titleVi: 'Thanh Hương',
    titleEn: 'Thanh Hương',
    subtitleVi: 'Ca Huế · Làng Thanh Phước',
    subtitleEn: 'Ca Huế singing · Thanh Phước village',
    summaryVi:
        'Từ niềm say mê tiếng đàn bầu, Thanh Hương gắn bó với những đêm ca cùng Quế Trân, Vân Phi và Minh Mẫn. Khi tuổi đã cao, bà vẫn sinh hoạt đều đặn ở Câu lạc bộ Ca Huế của Nhà Văn hóa Huế.',
    summaryEn:
        'Drawn to the sound of the monochord, Thanh Hương spent nights singing with Quế Trân, Vân Phi and Minh Mẫn. She remained active in the Ca Huế club at the Huế Cultural House into old age.',
    motif: GuideMotif.mono,
    accentIndex: 2,
    source:
        'https://huengaynay.vn/van-hoa-nghe-thuat/thong-tin-van-hoa/nghe-nhan-nhan-dan-thanh-huong-giong-ca-dong-dieu-tai-danh-da-di-90346.html',
    sourceLabel: 'Huế Ngày Nay · Nghệ nhân Nhân dân Thanh Hương',
    sourceLabelEn: 'Huế Ngày Nay · People\'s Artisan Thanh Hương',
  ),
];

const _traditionTerms = {
  'court': ['nhã nhạc', 'nha nhac', 'cung đình', 'cung dinh', 'đăng đàn cung'],
  'chamber': ['ca huế', 'ca hue', 'thính phòng', 'tứ đại cảnh', 'nam bình', 'nam ai'],
  'folk': ['dân ca', 'dan ca', 'hò giã gạo', 'hò mái', 'lý hoài nam', 'lý mười thương'],
  'ritual': ['chầu văn', 'chau van', 'nhạc lễ', 'lễ cầu ngư'],
  'buddhist': ['phật giáo', 'tụng kinh', 'trai đàn'],
  'stage': ['tuồng', 'bài chòi'],
};

extension GuideRecordingMatch on AboutCardData {
  bool matches({
    required String title,
    required String genre,
    required String instruments,
    required String credits,
  }) {
    final resolvedTopic = topic.isNotEmpty
        ? topic
        : _traditionTerms.containsKey(id)
            ? 'traditions'
            : kAboutArtisans.contains(this)
                ? 'artisans'
                : 'instruments';
    if (resolvedTopic == 'traditions') {
      final terms = matchTerms.isNotEmpty
          ? matchTerms
          : (_traditionTerms[id] ?? (titleVi.trim().isEmpty ? const [] : [titleVi]));
      final text = '$genre $title'.toLowerCase();
      return terms.any((t) => t.trim().isNotEmpty && text.contains(t.toLowerCase()));
    }
    final field = (resolvedTopic == 'artisans' ? credits : '$instruments $title').toLowerCase();
    final terms = matchTerms.isNotEmpty
        ? matchTerms
        : (titleVi.trim().isEmpty ? const [] : [titleVi]);
    return terms.any((t) => t.trim().isNotEmpty && field.contains(t.toLowerCase()));
  }
}
