import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

class FeatureFlagsProvider extends ChangeNotifier {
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

  Future<void> refresh(Dio dio, {String? serverUrl}) async {
    if (_loading) return;
    _loading = true;
    try {
      final res = await dio.get('/api/system/features');
      final data = res.data;
      if (data is Map) {
        final creation = data['creation_enabled'];
        final transcription = data['transcription_enabled'];
        final publicAudio = data['heritage_audio_public'];
        if (creation is bool) _creationEnabled = creation;
        if (transcription is bool) _transcriptionEnabled = transcription;
        if (publicAudio is bool) _heritageAudioPublic = publicAudio;
        _loaded = true;
        if (serverUrl != null) _loadedServer = serverUrl;
      }
    } catch (_) {
    } finally {
      _loading = false;
      notifyListeners();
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
