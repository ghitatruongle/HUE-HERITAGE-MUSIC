import '../core/localization/app_strings.dart';
import '../core/youtube_source.dart';
import '../services/locale_provider.dart';

class HeritageItem {
  final String id;
  final String title;
  final String type;
  final String artist;
  final String genre;
  final String composer;
  final String performers;
  final String artisans;
  final String collector;
  final String recordedTime;
  final String location;
  final String source;
  final String license;
  final String lyrics;
  final String instruments;
  final String tonal;
  final String description;
  final String notes;
  final String modeSystem;
  final String verseStructure;
  final String rhymeGuide;
  final String lyricsWithOrnaments;
  final bool isInstrumental;
  final String audioBackingPath;
  final bool featuredInCreation;
  final String youtubeUrl;
  final String youtubeId;
  final bool hasAudio;
  final bool isOwner;
  final bool canDelete;
  final String localAudioPath;
  final double? bpm;
  final String sha256;
  final int size;
  final String createdAt;

  HeritageItem({
    required this.id,
    required this.title,
    required this.type,
    required this.artist,
    required this.sha256,
    required this.size,
    required this.createdAt,
    this.genre = '',
    this.composer = '',
    this.performers = '',
    this.artisans = '',
    this.collector = '',
    this.recordedTime = '',
    this.location = '',
    this.source = '',
    this.license = '',
    this.lyrics = '',
    this.instruments = '',
    this.tonal = '',
    this.description = '',
    this.notes = '',
    this.modeSystem = '',
    this.verseStructure = '',
    this.rhymeGuide = '',
    this.lyricsWithOrnaments = '',
    this.isInstrumental = false,
    this.audioBackingPath = '',
    this.featuredInCreation = true,
    this.youtubeUrl = '',
    this.youtubeId = '',
    this.hasAudio = true,
    this.isOwner = false,
    this.canDelete = false,
    this.localAudioPath = '',
    this.bpm,
  });

  static String searchKey(String text) {
    var folded = text.trim().toLowerCase().replaceAll(RegExp(r'[\u0300-\u036f]'), '');
    const groups = {
      'a':'àáảãạăằắẳẵặâầấẩẫậ', 'e':'èéẻẽẹêềếểễệ','i':'ìíỉĩị',
      'o':'òóỏõọôồốổỗộơờớởỡợ','u':'ùúủũụưừứửữự','y':'ỳýỷỹỵ','d':'đ',
    };
    for (final group in groups.entries) {
      folded = folded.replaceAll(RegExp('[${group.value}]'),group.key);
    }
    return folded;
  }

  bool get isLocalCreation => localAudioPath.isNotEmpty;

  bool get hasYoutube => YoutubeSource.resolve(youtubeId, youtubeUrl).isNotEmpty;

  String get categoryBucket {
    if (isLocalCreation) {
      return 'ai_local';
    }
    final combined = '$type $genre'.toLowerCase();
    if (combined.contains('nhã nhạc') ||
        combined.contains('nha nhac') ||
        combined.contains('cung đình') ||
        combined.contains('cung dinh')) {
      return 'nhanhac';
    }
    if (isInstrumental ||
        combined.contains('độc tấu') ||
        combined.contains('doc tau') ||
        combined.contains('hòa tấu') ||
        combined.contains('hoa tau') ||
        combined.contains('khí nhạc') ||
        combined.contains('khi nhac') ||
        combined.contains('nhạc cụ')) {
      return 'khinhac';
    }
    return 'cahue';
  }

  static bool _parseBool(dynamic v, {bool fallback = false}) {
    if (v == null) return fallback;
    if (v is bool) return v;
    if (v is num) return v != 0;
    if (v is String) return v.toLowerCase() == 'true' || v == '1';
    return fallback;
  }

  factory HeritageItem.fromJson(Map<String, dynamic> json) {
    final ytUrl = json['youtube_url']?.toString() ?? '';
    final fn = json['filename']?.toString() ?? '';
    final sz = (json['size'] as num?)?.toInt() ?? 0;
    final hasLocal = json.containsKey('has_audio')
        ? _parseBool(json['has_audio'], fallback: false)
        : (fn.isNotEmpty || sz > 0 || ytUrl.isEmpty);
    return HeritageItem(
      id: json['id']?.toString() ?? '',
      title: json['title']?.toString() ?? '',
      type: json['type']?.toString() ?? '',
      artist: json['artist']?.toString() ?? '',
      genre: json['genre']?.toString() ?? '',
      composer: json['composer']?.toString() ?? '',
      performers: json['performers']?.toString() ?? '',
      artisans: json['artisans']?.toString() ?? '',
      collector: json['collector']?.toString() ?? '',
      recordedTime: json['recorded_time']?.toString() ?? '',
      location: json['location']?.toString() ?? '',
      source: json['source']?.toString() ?? '',
      license: json['license']?.toString() ?? '',
      lyrics: json['lyrics']?.toString() ?? '',
      instruments: json['instruments']?.toString() ?? '',
      tonal: json['tonal']?.toString() ?? '',
      description: json['description']?.toString() ?? '',
      notes: json['notes']?.toString() ?? '',
      modeSystem: json['mode_system']?.toString() ?? '',
      verseStructure: json['verse_structure']?.toString() ?? '',
      rhymeGuide: json['rhyme_guide']?.toString() ?? '',
      lyricsWithOrnaments: json['lyrics_with_ornaments']?.toString() ?? '',
      isInstrumental: _parseBool(json['is_instrumental'], fallback: false),
      audioBackingPath: json['audio_backing_path']?.toString() ?? '',
      featuredInCreation: _parseBool(json['featured_in_creation'], fallback: true),
      youtubeUrl: ytUrl,
      youtubeId: YoutubeSource.resolve(json['youtube_id']?.toString() ?? '', ytUrl),
      hasAudio: hasLocal,
      isOwner: _parseBool(json['is_owner'], fallback: false),
      canDelete: _parseBool(json['can_delete'], fallback: false),
      bpm: (json['bpm'] as num?)?.toDouble(),
      sha256: json['sha256']?.toString() ?? '',
      size: sz,
      createdAt: json['created_at']?.toString() ?? '',
    );
  }

  Map<String, String> metadataRows([AppStrings? strings]) {
    final s = strings ?? AppStrings(LocaleProvider.currentLanguageCode);
    final rows = <String, String>{
      s.heritageMetaType: type,
      s.heritageMetaGenre: genre,
      s.heritageMetaMode: modeSystem.isNotEmpty ? modeSystem : tonal,
      s.heritageMetaVerse: verseStructure,
      s.heritageMetaArtist: artist,
      s.heritageMetaComposer: composer,
      s.heritageMetaPerformers: performers,
      s.heritageMetaInstruments: instruments,
      s.heritageMetaRecorded: recordedTime,
      s.heritageMetaLocation: location,
      s.heritageMetaSource: isLocalCreation ? s.localAiModeLocal : (source.trim().isEmpty ? s.unverifiedSource : source),
      s.heritageMetaLicense: license.trim().isEmpty ? s.unverifiedSource : license,
      if (bpm != null) 'BPM': bpm!.toStringAsFixed(0),
    };
    rows.removeWhere((_, v) => v.isEmpty);
    return rows;
  }
}
