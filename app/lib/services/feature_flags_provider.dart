import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/theme/holiday_theme.dart';

class FeatureFlagsProvider extends ChangeNotifier {
  HolidayTheme _holidayTheme = HolidayTheme.standard;
  HolidayTheme get holidayTheme => _holidayTheme;
  int _holidayRevision = 0;
  int _requestSeq = 0;
  String? _activeServer;

  void applyHoliday(HolidayTheme theme) {
    _holidayRevision++;
    _holidayTheme = theme;
    notifyListeners();
  }

  void resetForServerSwitch([String? nextServer]) {
    _requestSeq++;
    _holidayRevision++;
    _holidayTheme = HolidayTheme.standard;
    _creationEnabled = true;
    _transcriptionEnabled = true;
    _heritageAudioPublic = true;
    _loading = false;
    _loaded = false;
    _loadedServer = null;
    _activeServer = (nextServer != null && nextServer.isNotEmpty) ? nextServer : null;
    notifyListeners();
  }

  bool _creationEnabled = true;
  bool _transcriptionEnabled = true;
  bool _heritageAudioPublic = true;
  bool _loading = false;
  bool _loaded = false;
  String? _loadedServer;

  bool get creationEnabled => _creationEnabled;
  bool get transcriptionEnabled => _transcriptionEnabled;
  bool get heritageAudioPublic => _heritageAudioPublic;
  bool get isLoading => _loading;
  bool get isLoaded => _loaded;
  String? get loadedServer => _loadedServer;

  static FeatureFlagsProvider? maybeOf(BuildContext context, {bool listen = true}) {
    try {
      return Provider.of<FeatureFlagsProvider>(context, listen: listen);
    } on ProviderNotFoundException {
      return null;
    }
  }

  Future<void> refresh(Dio dio, {String? serverUrl, bool force = false}) async {
    final target = (serverUrl != null && serverUrl.isNotEmpty)
        ? serverUrl
        : (dio.options.baseUrl.isNotEmpty ? dio.options.baseUrl : null);
    if (target != null && _activeServer != null && target != _activeServer) {
      _requestSeq++;
      _holidayRevision++;
      _holidayTheme = HolidayTheme.standard;
      _creationEnabled = true;
      _transcriptionEnabled = true;
      _heritageAudioPublic = true;
      _loading = false;
      _loaded = false;
      _loadedServer = null;
    }
    if (_loading && !force && (target == null || target == _activeServer)) return;
    _activeServer = target ?? _activeServer;
    final seq = ++_requestSeq;
    _loading = true;
    final revision = _holidayRevision;
    try {
      final res = await dio.get('/api/system/features');
      if (seq != _requestSeq) return;
      final data = res.data;
      if (data is Map) {
        if (revision == _holidayRevision) {
          _holidayTheme = HolidayTheme.parse(data['holiday_theme']);
        }
        final creation = data['creation_enabled'];
        final transcription = data['transcription_enabled'];
        final publicAudio = data['heritage_audio_public'];
        if (creation is bool) _creationEnabled = creation;
        if (transcription is bool) _transcriptionEnabled = transcription;
        if (publicAudio is bool) _heritageAudioPublic = publicAudio;
        _loaded = true;
        if (target != null) _loadedServer = target;
      }
    } catch (_) {
    } finally {
      if (seq == _requestSeq) {
        _loading = false;
        notifyListeners();
      }
    }
  }

  void applyLocal({bool? creationEnabled, bool? transcriptionEnabled, bool? heritageAudioPublic}) {
    var changed = false;
    if (creationEnabled != null && creationEnabled != _creationEnabled) {
      _creationEnabled = creationEnabled;
      changed = true;
    }
    if (transcriptionEnabled != null && transcriptionEnabled != _transcriptionEnabled) {
      _transcriptionEnabled = transcriptionEnabled;
      changed = true;
    }
    if (heritageAudioPublic != null && heritageAudioPublic != _heritageAudioPublic) {
      _heritageAudioPublic = heritageAudioPublic;
      changed = true;
    }
    if (changed) {
      _loaded = true;
      notifyListeners();
    }
  }
}
