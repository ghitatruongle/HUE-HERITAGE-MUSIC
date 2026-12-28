import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show ChangeNotifier, kIsWeb;
import 'package:flutter/widgets.dart' show BuildContext;
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/localization/app_strings.dart';
import '../../models/heritage_item.dart';
import '../legacy_import.dart';
import '../locale_provider.dart';

class LocalCreationEntry {
  final String id;
  final String title;
  final String tuneTitle;
  final String kind;
  final String filePath;
  final String lyrics;
  final String vocal;
  final String tempo;
  final int durationSec;
  final DateTime createdAt;
  final int sizeBytes;
  final String modelId;
  final String quant;
  final int seed;

  const LocalCreationEntry({
    required this.id,
    required this.title,
    this.tuneTitle = '',
    this.kind = 'sing_original',
    required this.filePath,
    this.lyrics = '',
    this.vocal = '',
    this.tempo = '',
    this.durationSec = 0,
    required this.createdAt,
    this.sizeBytes = 0,
    this.modelId = '',
    this.quant = '',
    this.seed = 0,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'tuneTitle': tuneTitle,
        'kind': kind,
        'filePath': filePath,
        'lyrics': lyrics,
        'vocal': vocal,
        'tempo': tempo,
        'durationSec': durationSec,
        'createdAt': createdAt.toIso8601String(),
        'sizeBytes': sizeBytes,
        'modelId': modelId,
        'quant': quant,
        'seed': seed,
      };

  static LocalCreationEntry fromJson(Map<String, dynamic> j) => LocalCreationEntry(
        id: j['id']?.toString() ?? '',
        title: j['title']?.toString() ?? '',
        tuneTitle: j['tuneTitle']?.toString() ?? '',
        kind: j['kind']?.toString() ?? 'sing_original',
        filePath: j['filePath']?.toString() ?? '',
        lyrics: j['lyrics']?.toString() ?? '',
        vocal: j['vocal']?.toString() ?? '',
        tempo: j['tempo']?.toString() ?? '',
        durationSec: (j['durationSec'] as num?)?.toInt() ?? 0,
        createdAt: DateTime.tryParse(j['createdAt']?.toString() ?? '') ?? DateTime.now(),
        sizeBytes: (j['sizeBytes'] as num?)?.toInt() ?? 0,
        modelId: j['modelId']?.toString() ?? '',
        quant: j['quant']?.toString() ?? '',
        seed: (j['seed'] as num?)?.toInt() ?? 0,
      );

  HeritageItem toHeritageItem() {
    final displayTitle = title.trim().isNotEmpty
        ? title.trim()
        : (tuneTitle.trim().isNotEmpty ? tuneTitle.trim() : id);
    final dd = createdAt.day.toString().padLeft(2, '0');
    final mm = createdAt.month.toString().padLeft(2, '0');
    final yyyy = createdAt.year.toString();
    final hh = createdAt.hour.toString().padLeft(2, '0');
    final min = createdAt.minute.toString().padLeft(2, '0');
    final metaParts = <String>[
      if (durationSec > 0) '${durationSec}s',
      if (vocal.trim().isNotEmpty) vocal.trim(),
      if (tempo.trim().isNotEmpty) tempo.trim(),
      if (quant.trim().isNotEmpty) quant.trim(),
      if (seed > 0) 'seed $seed',
    ];
    final modelLabel = modelId.trim().isNotEmpty
        ? (modelId.trim() == 'ghm_v1'
            ? 'GHM V1'
            : (modelId.trim() == 'ghm_v1_preview' ? 'GHM V1 Preview' : modelId.trim()))
        : 'GHM V1 Preview';
    final artistLabel = quant.trim().isNotEmpty
        ? '$modelLabel ${quant.trim()} (Local AI)'
        : '$modelLabel (Local AI)';
    final s = AppStrings(LocaleProvider.currentLanguageCode);
    return HeritageItem(
      id: 'local_creation_$id',
      title: displayTitle,
      type: s.localCreationType,
      genre: s.localCreationGenre,
      artist: artistLabel,
      lyrics: lyrics,
      recordedTime: '$dd/$mm/$yyyy $hh:$min',
      notes: metaParts.join(' · '),
      hasAudio: true,
      localAudioPath: filePath,
      sha256: id,
      size: sizeBytes,
      createdAt: createdAt.toIso8601String(),
    );
  }
}

class LocalCreationsStore extends ChangeNotifier {
  static const String legacyPrefKey = 'local_ai_creations_v1';
  static const String legacyDirName = 'local_ai_outputs';

  String _scope = '';
  bool _hasLegacyData = false;
  int _legacyCount = 0;
  String get _prefKey => '$legacyPrefKey$_scope';
  String get directoryName => '$legacyDirName$_scope';
  bool get hasLegacyData => _hasLegacyData;
  int get legacyCount => _legacyCount;

  String? _recipient;
  int _generation = 0;
  Future<int>? _importing;

  Future<void> selectAccount(String host, String? user, {bool verified = false}) async {
    final account = LegacyImport.scope(host, user);
    final scope = '_${account.substring(0, 32)}';
    final recipient = verified && user != null && user.isNotEmpty ? account : null;
    if (scope == _scope && recipient == _recipient) return;
    _recipient = recipient;
    _generation++;
    _scope = scope;
    _entries = [];
    _hasLegacyData = false;
    _legacyCount = 0;
    notifyListeners();
    await _saveChain;
    if (scope == _scope) await refresh();
  }

  final Future<Directory> Function()? _outputDirProvider;
  List<LocalCreationEntry> _entries = [];
  Future<void> _saveChain = Future<void>.value();

  LocalCreationsStore({Future<Directory> Function()? outputDirProvider})
      : _outputDirProvider = outputDirProvider;

  static LocalCreationsStore? maybeOf(BuildContext context, {bool listen = true}) {
    try {
      return Provider.of<LocalCreationsStore>(context, listen: listen);
    } on ProviderNotFoundException {
      return null;
    }
  }

  List<LocalCreationEntry> get entries => List.unmodifiable(_entries);

  List<HeritageItem> get heritageItems =>
      _entries.map((e) => e.toHeritageItem()).toList(growable: false);

  Future<Directory?> _resolveOutputDir() async {
    if (kIsWeb) return null;
    try {
      if (_outputDirProvider != null) {
        return await _outputDirProvider();
      }
      final support = await getApplicationSupportDirectory();
      return Directory('${support.path}/$directoryName');
    } catch (_) {
      return null;
    }
  }

  Future<void> load() => refresh();

  Future<Directory?> _resolveLegacyOutputDir() async {
    if (kIsWeb) return null;
    try {
      final support = await getApplicationSupportDirectory();
      return Directory('${support.path}/$legacyDirName');
    } catch (_) {
      return null;
    }
  }

  Future<List<LocalCreationEntry>> _readLegacyEntries(SharedPreferences prefs) async {
    final found = <LocalCreationEntry>[];
    final knownFiles = <String>{};
    final legacyDir = await _resolveLegacyOutputDir();
    final raw = prefs.getString(legacyPrefKey);
    if (raw != null && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          for (final item in decoded) {
            if (item is! Map) continue;
            final entry = LocalCreationEntry.fromJson(Map<String, dynamic>.from(item));
            if (entry.id.isEmpty || entry.filePath.isEmpty) continue;
            if (kIsWeb) {
              found.add(entry);
              continue;
            }
            var file = File(entry.filePath);
            var resolved = entry.filePath;
            if (!file.existsSync() && legacyDir != null) {
              final base = resolved.split(Platform.pathSeparator).last.split('/').last;
              final alt = File('${legacyDir.path}/$base');
              if (alt.existsSync()) {
                file = alt;
                resolved = alt.path;
              }
            }
            if (!file.existsSync()) continue;
            final base = resolved.split(Platform.pathSeparator).last.split('/').last;
            knownFiles.add(base);
            knownFiles.add(resolved);
            found.add(LocalCreationEntry(
              id: entry.id,
              title: entry.title,
              tuneTitle: entry.tuneTitle,
              kind: entry.kind,
              filePath: resolved,
              lyrics: entry.lyrics,
              vocal: entry.vocal,
              tempo: entry.tempo,
              durationSec: entry.durationSec,
              createdAt: entry.createdAt,
              sizeBytes: file.lengthSync(),
              modelId: entry.modelId,
              quant: entry.quant,
              seed: entry.seed,
            ));
          }
        }
      } catch (_) {}
    }
    if (!kIsWeb && legacyDir != null && legacyDir.existsSync()) {
      try {
        for (final entity in legacyDir.listSync()) {
          if (entity is! File) continue;
          final path = entity.path;
          if (!path.toLowerCase().endsWith('.wav')) continue;
          final base = path.split(Platform.pathSeparator).last.split('/').last;
          if (knownFiles.contains(path) || knownFiles.contains(base)) continue;
          final stat = entity.statSync();
          final dt = stat.modified;
          final stem = base.length > 4 ? base.substring(0, base.length - 4) : base;
          final dd = dt.day.toString().padLeft(2, '0');
          final mm = dt.month.toString().padLeft(2, '0');
          final hh = dt.hour.toString().padLeft(2, '0');
          final min = dt.minute.toString().padLeft(2, '0');
          final fallbackS = AppStrings(LocaleProvider.currentLanguageCode);
          found.add(LocalCreationEntry(
            id: stem,
            title: fallbackS.localCreationFallbackTitle('$dd/$mm $hh:$min'),
            kind: 'sing_original',
            filePath: path,
            durationSec: _estimateWavDuration(stat.size),
            createdAt: dt,
            sizeBytes: stat.size,
          ));
          knownFiles.add(path);
          knownFiles.add(base);
        }
      } catch (_) {}
    }
    return found;
  }

  Future<int> importLegacyData() async {
    if (!_hasLegacyData || _importing != null) return 0;
    try {
      return await (_importing = _importForAccount());
    } finally {
      _importing = null;
    }
  }

  Future<int> _importForAccount() async {
    final generation = _generation;
    final key = _prefKey;
    final prefs = await SharedPreferences.getInstance();
    if (generation != _generation || !LegacyImport.ownsSource(prefs, _recipient) ||
        prefs.getBool('${key}_legacy_done') == true) {
      return 0;
    }
    final legacy = await _readLegacyEntries(prefs);
    if (generation != _generation) return 0;
    final outDir = await _resolveOutputDir();
    if (generation != _generation || (!kIsWeb && outDir == null)) return 0;
    if (!kIsWeb && outDir != null && !outDir.existsSync()) {
      outDir.createSync(recursive: true);
    }
    final existingIds = {for (final e in _entries) e.id};
    final existingNames = {
      for (final e in _entries) e.filePath.split(Platform.pathSeparator).last.split('/').last
    };
    final added = <LocalCreationEntry>[];
    for (final entry in legacy) {
      if (generation != _generation) return 0;
      final base = entry.filePath.split(Platform.pathSeparator).last.split('/').last;
      if (existingIds.contains(entry.id) || existingNames.contains(base)) {
        continue;
      }
      var targetPath = entry.filePath;
      if (!kIsWeb && outDir != null) {
        final src = File(entry.filePath);
        if (!src.existsSync()) return 0;
        final dst = File('${outDir.path}/$base');
        if (!dst.existsSync()) {
          await src.copy(dst.path);
        }
        targetPath = dst.path;
      }
      existingIds.add(entry.id);
      existingNames.add(base);
      added.add(LocalCreationEntry(
        id: entry.id,
        title: entry.title,
        tuneTitle: entry.tuneTitle,
        kind: entry.kind,
        filePath: targetPath,
        lyrics: entry.lyrics,
        vocal: entry.vocal,
        tempo: entry.tempo,
        durationSec: entry.durationSec,
        createdAt: entry.createdAt,
        sizeBytes: entry.sizeBytes,
        modelId: entry.modelId,
        quant: entry.quant,
        seed: entry.seed,
      ));
    }
    if (generation != _generation) return 0;
    if (added.isNotEmpty) {
      final next = [..._entries, ...added];
      next.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      final previous = _entries;
      _entries = next;
      if (!await _persist()) {
        if (generation == _generation && identical(_entries, next)) _entries = previous;
        return 0;
      }
    }
    if (generation != _generation) return 0;
    await prefs.setBool('${key}_legacy_done', true);
    if (generation == _generation) {
      _hasLegacyData = false;
      _legacyCount = 0;
      notifyListeners();
    }
    return added.length;
  }

  Future<void> dismissLegacyImport() async {
    final scope = _scope;
    final key = _prefKey;
    final generation = _generation;
    if (scope.isEmpty) return;
    final prefs = await SharedPreferences.getInstance();
    if (generation != _generation) return;
    await prefs.setBool('${key}_legacy_done', true);
    if (generation == _generation) {
      _hasLegacyData = false;
      _legacyCount = 0;
      notifyListeners();
    }
  }

  Future<void> refresh() async {
    final generation = _generation;
    final loaded = <LocalCreationEntry>[];
    SharedPreferences? prefs;
    try {
      prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          for (final item in decoded) {
            if (item is Map) {
              try {
                final entry = LocalCreationEntry.fromJson(Map<String, dynamic>.from(item));
                if (entry.id.isNotEmpty && entry.filePath.isNotEmpty) {
                  loaded.add(entry);
                }
              } catch (_) {}
            }
          }
        }
      }
    } catch (_) {}

    final outDir = await _resolveOutputDir();
    if (generation != _generation) return;
    final verified = <LocalCreationEntry>[];
    final knownFiles = <String>{};
    var changed = false;

    for (final entry in loaded) {
      if (kIsWeb) {
        verified.add(entry);
        continue;
      }
      var resolvedPath = entry.filePath;
      var file = File(resolvedPath);
      if (!file.existsSync() && outDir != null) {
        final base = resolvedPath.split(Platform.pathSeparator).last.split('/').last;
        final alt = File('${outDir.path}/$base');
        if (alt.existsSync()) {
          file = alt;
          resolvedPath = alt.path;
          changed = true;
        }
      }
      if (!file.existsSync()) {
        changed = true;
        continue;
      }
      final size = file.lengthSync();
      final base = resolvedPath.split(Platform.pathSeparator).last.split('/').last;
      knownFiles.add(base);
      knownFiles.add(resolvedPath);
      if (resolvedPath != entry.filePath || size != entry.sizeBytes) {
        verified.add(LocalCreationEntry(
          id: entry.id,
          title: entry.title,
          tuneTitle: entry.tuneTitle,
          kind: entry.kind,
          filePath: resolvedPath,
          lyrics: entry.lyrics,
          vocal: entry.vocal,
          tempo: entry.tempo,
          durationSec: entry.durationSec > 0 ? entry.durationSec : _estimateWavDuration(size),
          createdAt: entry.createdAt,
          sizeBytes: size,
          modelId: entry.modelId,
          quant: entry.quant,
          seed: entry.seed,
        ));
        changed = true;
      } else {
        verified.add(entry);
      }
    }

    if (!kIsWeb && outDir != null && outDir.existsSync()) {
      try {
        for (final entity in outDir.listSync()) {
          if (entity is! File) continue;
          final path = entity.path;
          if (!path.toLowerCase().endsWith('.wav')) continue;
          final base = path.split(Platform.pathSeparator).last.split('/').last;
          if (knownFiles.contains(path) || knownFiles.contains(base)) continue;
          final stat = entity.statSync();
          final dt = stat.modified;
          final stem = base.length > 4 ? base.substring(0, base.length - 4) : base;
          final dd = dt.day.toString().padLeft(2, '0');
          final mm = dt.month.toString().padLeft(2, '0');
          final hh = dt.hour.toString().padLeft(2, '0');
          final min = dt.minute.toString().padLeft(2, '0');
          final fallbackS = AppStrings(LocaleProvider.currentLanguageCode);
          verified.add(LocalCreationEntry(
            id: stem,
            title: fallbackS.localCreationFallbackTitle('$dd/$mm $hh:$min'),
            kind: 'sing_original',
            filePath: path,
            durationSec: _estimateWavDuration(stat.size),
            createdAt: dt,
            sizeBytes: stat.size,
          ));
          knownFiles.add(path);
          knownFiles.add(base);
          changed = true;
        }
      } catch (_) {}
    }

    if (prefs != null && LegacyImport.ownsSource(prefs, _recipient) && prefs.getBool('${_prefKey}_legacy_done') != true) {
      final legacy = await _readLegacyEntries(prefs);
      if (generation != _generation) return;
      _hasLegacyData = legacy.isNotEmpty;
      _legacyCount = legacy.length;
    } else if (generation == _generation) {
      _hasLegacyData = false;
      _legacyCount = 0;
    }

    verified.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    _entries = verified;
    notifyListeners();
    if (changed) {
      await _persist();
    }
  }

  int _estimateWavDuration(int sizeBytes) {
    if (sizeBytes <= 44) return 0;
    return ((sizeBytes - 44) / 192000.0).round();
  }

  Future<void> registerCreation(LocalCreationEntry entry) async {
    if(_scope.isNotEmpty && !entry.filePath.split(Platform.pathSeparator).contains(directoryName)) return;
    final base = entry.filePath.split(Platform.pathSeparator).last.split('/').last;
    final next = _entries.where((e) {
      final eBase = e.filePath.split(Platform.pathSeparator).last.split('/').last;
      return e.id != entry.id && e.filePath != entry.filePath && eBase != base;
    }).toList();
    next.add(entry);
    next.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    _entries = next;
    notifyListeners();
    await _persist();
  }

  Future<void> removeCreation(String id, {bool deleteFile = true}) async {
    final rawId = id.startsWith('local_creation_') ? id.substring(15) : id;
    final removed = <LocalCreationEntry>[];
    final kept = <LocalCreationEntry>[];
    for (final e in _entries) {
      if (e.id == rawId || 'local_creation_${e.id}' == id) {
        removed.add(e);
      } else {
        kept.add(e);
      }
    }
    if (removed.isEmpty) return;
    _entries = kept;
    notifyListeners();
    if (deleteFile && !kIsWeb) {
      for (final e in removed) {
        try {
          final f = File(e.filePath);
          if (f.existsSync()) {
            f.deleteSync();
          }
        } catch (_) {}
      }
    }
    await _persist();
  }

  Future<bool> _persist() {
    final key = _prefKey;
    final payload = jsonEncode(_entries.map((e) => e.toJson()).toList());
    final saved = _saveChain.then((_) async {
      try {
        final prefs = await SharedPreferences.getInstance();
        return await prefs.setString(key, payload);
      } catch (_) {
        return false;
      }
    });
    _saveChain = saved.then((_) {});
    return saved;
  }
}
