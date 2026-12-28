import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../api/api_client.dart';
import '../../core/localization/about_content.dart';
import '../../core/localization/app_strings.dart';
import '../../core/theme/app_theme.dart';
import '../../services/about_content_provider.dart';
import '../../services/locale_provider.dart';
import '../../services/server_config.dart';
import '../../widgets/hue_icons.dart';
import 'guide_art.dart';

class AboutPickedImage {
  final Uint8List bytes;
  final String filename;
  final String contentType;

  const AboutPickedImage({
    required this.bytes,
    required this.filename,
    required this.contentType,
  });
}

Future<AboutCardData?> showAboutEditorDialog(
  BuildContext context, {
  required String initialTopic,
  AboutCardData? existing,
  Future<AboutPickedImage?> Function()? pickImage,
}) {
  return showDialog<AboutCardData>(
    context: context,
    barrierDismissible: false,
    builder: (dialogContext) => _AboutEditorDialog(
      initialTopic: existing?.topic.isNotEmpty == true ? existing!.topic : initialTopic,
      existing: existing,
      pickImage: pickImage,
    ),
  );
}

class _AboutEditorDialog extends StatefulWidget {
  final String initialTopic;
  final AboutCardData? existing;
  final Future<AboutPickedImage?> Function()? pickImage;

  const _AboutEditorDialog({
    required this.initialTopic,
    this.existing,
    this.pickImage,
  });

  @override
  State<_AboutEditorDialog> createState() => _AboutEditorDialogState();
}

class _AboutEditorDialogState extends State<_AboutEditorDialog> {
  static const _topics = ['traditions', 'instruments', 'artisans'];

  late String _topic = _topics.contains(widget.initialTopic) ? widget.initialTopic : 'traditions';
  late GuideMotif _motif = widget.existing?.motif ?? _defaultMotif(_topic);
  late int _accentIndex = widget.existing?.accentIndex ?? 0;

  late final _titleViCtrl = TextEditingController(text: widget.existing?.titleVi ?? '');
  late final _tagViCtrl = TextEditingController(text: widget.existing?.tagVi ?? '');
  late final _subtitleViCtrl = TextEditingController(text: widget.existing?.subtitleVi ?? '');
  late final _summaryViCtrl = TextEditingController(text: widget.existing?.summaryVi ?? '');
  late final _highlightsViCtrl = TextEditingController(text: (widget.existing?.highlightsVi ?? const []).join('\n'));
  late final _sourceLabelViCtrl = TextEditingController(text: widget.existing?.sourceLabel ?? '');
  late final _sourceUrlCtrl = TextEditingController(text: widget.existing?.source ?? '');

  late final _titleEnCtrl = TextEditingController(text: widget.existing?.titleEn ?? '');
  late final _tagEnCtrl = TextEditingController(text: widget.existing?.tagEn ?? '');
  late final _subtitleEnCtrl = TextEditingController(text: widget.existing?.subtitleEn ?? '');
  late final _summaryEnCtrl = TextEditingController(text: widget.existing?.summaryEn ?? '');
  late final _highlightsEnCtrl = TextEditingController(text: (widget.existing?.highlightsEn ?? const []).join('\n'));
  late final _sourceLabelEnCtrl = TextEditingController(text: widget.existing?.sourceLabelEn ?? '');
  late final _matchTermsCtrl = TextEditingController(text: (widget.existing?.matchTerms ?? const []).join(', '));

  AboutPickedImage? _pendingImage;
  bool _removeImage = false;
  bool _saving = false;
  String? _formError;
  String? _createdId;
  late int _expectedVersion = widget.existing?.version ?? 1;
  late Map<String, dynamic> _baseSnapshot = widget.existing != null
      ? _snapshotFromCard(widget.existing!)
      : <String, dynamic>{};
  AboutCardData? _conflictEntry;
  List<String> _conflictFields = const [];
  AboutCardData? _latestSaved;

  Map<String, dynamic> _snapshotFromCard(AboutCardData card) => {
        'title_vi': card.titleVi,
        'title_en': card.titleEn,
        'tag_vi': card.tagVi,
        'tag_en': card.tagEn,
        'subtitle_vi': card.subtitleVi,
        'subtitle_en': card.subtitleEn,
        'summary_vi': card.summaryVi,
        'summary_en': card.summaryEn,
        'highlights_vi': List<String>.from(card.highlightsVi),
        'highlights_en': List<String>.from(card.highlightsEn),
        'match_terms': List<String>.from(card.matchTerms),
        if (card.topic != 'traditions') 'motif': card.motif.name,
        if (card.topic != 'traditions') 'accent_index': card.accentIndex,
        'source_url': card.source ?? '',
        'source_label_vi': card.sourceLabel ?? '',
        'source_label_en': card.sourceLabelEn ?? '',
      };

  bool _valuesEqual(dynamic a, dynamic b) {
    if (a is List && b is List) {
      if (a.length != b.length) return false;
      for (var i = 0; i < a.length; i++) {
        if (a[i].toString() != b[i].toString()) return false;
      }
      return true;
    }
    return a == b;
  }

  String _fieldLabel(AppStrings strings, String field) => switch (field) {
        'title_vi' => strings.aboutTitleLabel(_topic),
        'title_en' => strings.aboutTitleEnLabel,
        'tag_vi' => strings.aboutTagLabel,
        'tag_en' => strings.aboutTagEnLabel,
        'subtitle_vi' => strings.aboutSubtitleLabel,
        'subtitle_en' => strings.aboutSubtitleEnLabel,
        'summary_vi' => strings.aboutSummaryLabel,
        'summary_en' => strings.aboutSummaryEnLabel,
        'highlights_vi' => strings.aboutHighlightsLabel,
        'highlights_en' => strings.aboutHighlightsEnLabel,
        'match_terms' => strings.aboutMatchTermsLabel,
        'source_url' => strings.aboutSourceUrlLabel,
        'source_label_vi' => strings.aboutSourceLabelInput,
        'source_label_en' => strings.aboutSourceLabelEnInput,
        'motif' => strings.aboutMotifLabel,
        'accent_index' => strings.aboutAccentLabel,
        _ => field,
      };

  String _displayValue(dynamic val) {
    if (val is List) return val.join(', ');
    final s = (val ?? '').toString();
    return s.isEmpty ? '—' : s;
  }

  void _applyCardToForm(AboutCardData card) {
    _titleViCtrl.text = card.titleVi;
    _titleEnCtrl.text = card.titleEn;
    _tagViCtrl.text = card.tagVi;
    _tagEnCtrl.text = card.tagEn;
    _subtitleViCtrl.text = card.subtitleVi;
    _subtitleEnCtrl.text = card.subtitleEn;
    _summaryViCtrl.text = card.summaryVi;
    _summaryEnCtrl.text = card.summaryEn;
    _highlightsViCtrl.text = card.highlightsVi.join('\n');
    _highlightsEnCtrl.text = card.highlightsEn.join('\n');
    _matchTermsCtrl.text = card.matchTerms.join(', ');
    _sourceUrlCtrl.text = card.source ?? '';
    _sourceLabelViCtrl.text = card.sourceLabel ?? '';
    _sourceLabelEnCtrl.text = card.sourceLabelEn ?? '';
    _motif = card.motif;
    _accentIndex = card.accentIndex;
    _latestSaved = card;
    _expectedVersion = card.version;
    _baseSnapshot = _snapshotFromCard(card);
    _conflictEntry = null;
    _conflictFields = const [];
    _formError = null;
  }

  void _adoptUntouchedFieldsFrom(AboutCardData latest) {
    final latestSnap = _snapshotFromCard(latest);
    bool untouched(String field) =>
        _baseSnapshot.containsKey(field) &&
        _valuesEqual(_baseSnapshot[field], _draftValueFor(field));
    if (untouched('title_vi')) _titleViCtrl.text = latest.titleVi;
    if (untouched('title_en')) _titleEnCtrl.text = latest.titleEn;
    if (untouched('tag_vi')) _tagViCtrl.text = latest.tagVi;
    if (untouched('tag_en')) _tagEnCtrl.text = latest.tagEn;
    if (untouched('subtitle_vi')) _subtitleViCtrl.text = latest.subtitleVi;
    if (untouched('subtitle_en')) _subtitleEnCtrl.text = latest.subtitleEn;
    if (untouched('summary_vi')) _summaryViCtrl.text = latest.summaryVi;
    if (untouched('summary_en')) _summaryEnCtrl.text = latest.summaryEn;
    if (untouched('highlights_vi')) _highlightsViCtrl.text = latest.highlightsVi.join('\n');
    if (untouched('highlights_en')) _highlightsEnCtrl.text = latest.highlightsEn.join('\n');
    if (untouched('match_terms')) _matchTermsCtrl.text = latest.matchTerms.join(', ');
    if (untouched('source_url')) _sourceUrlCtrl.text = latest.source ?? '';
    if (untouched('source_label_vi')) _sourceLabelViCtrl.text = latest.sourceLabel ?? '';
    if (untouched('source_label_en')) _sourceLabelEnCtrl.text = latest.sourceLabelEn ?? '';
    if (_topic != 'traditions') {
      if (untouched('motif') && latestSnap.containsKey('motif')) _motif = latest.motif;
      if (untouched('accent_index') && latestSnap.containsKey('accent_index')) {
        _accentIndex = latest.accentIndex;
      }
    }
  }

  static GuideMotif _defaultMotif(String topic) => switch (topic) {
        'instruments' => GuideMotif.moon,
        'artisans' => GuideMotif.boat,
        _ => GuideMotif.lotus,
      };

  static String? _mimeForName(String filename) {
    final lower = filename.trim().toLowerCase();
    if (lower.endsWith('.png')) return 'image/png';
    if (lower.endsWith('.jpg') || lower.endsWith('.jpeg')) return 'image/jpeg';
    if (lower.endsWith('.webp')) return 'image/webp';
    return null;
  }

  static bool _isValidSourceUrl(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return true;
    if (trimmed.contains(RegExp(r'\s'))) return false;
    final parsed = Uri.tryParse(trimmed);
    return parsed != null && (parsed.scheme == 'http' || parsed.scheme == 'https') && parsed.host.isNotEmpty;
  }

  @override
  void dispose() {
    _titleViCtrl.dispose();
    _tagViCtrl.dispose();
    _subtitleViCtrl.dispose();
    _summaryViCtrl.dispose();
    _highlightsViCtrl.dispose();
    _sourceLabelViCtrl.dispose();
    _sourceUrlCtrl.dispose();
    _titleEnCtrl.dispose();
    _tagEnCtrl.dispose();
    _subtitleEnCtrl.dispose();
    _summaryEnCtrl.dispose();
    _highlightsEnCtrl.dispose();
    _sourceLabelEnCtrl.dispose();
    _matchTermsCtrl.dispose();
    super.dispose();
  }

  String _mbText(int bytes) {
    final mb = bytes / (1024 * 1024);
    return mb == mb.roundToDouble() ? mb.toInt().toString() : mb.toStringAsFixed(1);
  }

  String _topicLabel(AppStrings strings, String topic) => switch (topic) {
        'instruments' => strings.aboutTopicInstruments,
        'artisans' => strings.aboutTopicArtisans,
        _ => strings.aboutTopicTraditions,
      };

  Color _accentColor(BuildContext context, int index) {
    return switch (index) {
      0 || 5 => AppTheme.amberGoldReadable(context),
      2 || 4 => AppTheme.emeraldReadable(context),
      _ => Theme.of(context).colorScheme.primary,
    };
  }

  Future<void> _handlePickImage(AppStrings strings, int maxBytes) async {
    if (_saving) return;
    try {
      AboutPickedImage? pickedImage;
      if (widget.pickImage != null) {
        pickedImage = await widget.pickImage!();
      } else {
        final result = await FilePicker.platform.pickFiles(
          type: FileType.image,
          withData: true,
        );
        final file = result?.files.single;
        if (file == null) return;
        final bytes = file.bytes;
        if (bytes == null || bytes.isEmpty) {
          if (mounted) setState(() => _formError = strings.aboutImagePickFail);
          return;
        }
        final mime = _mimeForName(file.name);
        if (mime == null) {
          if (mounted) setState(() => _formError = strings.aboutImageInvalidType);
          return;
        }
        pickedImage = AboutPickedImage(bytes: bytes, filename: file.name, contentType: mime);
      }
      if (pickedImage == null) return;
      final mime = _mimeForName(pickedImage.filename) ?? pickedImage.contentType;
      if (!const {'image/png', 'image/jpeg', 'image/jpg', 'image/webp'}.contains(mime.toLowerCase())) {
        if (mounted) setState(() => _formError = strings.aboutImageInvalidType);
        return;
      }
      if (pickedImage.bytes.length > maxBytes) {
        if (mounted) setState(() => _formError = strings.aboutImageTooLarge(_mbText(maxBytes)));
        return;
      }
      if (mounted) {
        setState(() {
          _pendingImage = AboutPickedImage(
            bytes: pickedImage!.bytes,
            filename: pickedImage.filename,
            contentType: mime == 'image/jpg' ? 'image/jpeg' : mime,
          );
          _removeImage = false;
          _formError = null;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _formError = strings.aboutImagePickFail);
    }
  }

  List<String> _splitLines(String raw) => raw.split('\n').map((s) => s.trim()).where((s) => s.isNotEmpty).toList();

  List<String> _splitTerms(String raw) => raw.split(',').map((s) => s.trim()).where((s) => s.isNotEmpty).toList();

  dynamic _draftValueFor(String field) => switch (field) {
        'title_vi' => _titleViCtrl.text.trim(),
        'title_en' => _titleEnCtrl.text.trim(),
        'tag_vi' => _tagViCtrl.text.trim(),
        'tag_en' => _tagEnCtrl.text.trim(),
        'subtitle_vi' => _subtitleViCtrl.text.trim(),
        'subtitle_en' => _subtitleEnCtrl.text.trim(),
        'summary_vi' => _summaryViCtrl.text.trim(),
        'summary_en' => _summaryEnCtrl.text.trim(),
        'highlights_vi' => _splitLines(_highlightsViCtrl.text),
        'highlights_en' => _splitLines(_highlightsEnCtrl.text),
        'match_terms' => _splitTerms(_matchTermsCtrl.text),
        'motif' => _motif.name,
        'accent_index' => _accentIndex,
        'source_url' => _sourceUrlCtrl.text.trim(),
        'source_label_vi' => _sourceLabelViCtrl.text.trim(),
        'source_label_en' => _sourceLabelEnCtrl.text.trim(),
        _ => '',
      };

  Future<void> _save(AppStrings strings) async {
    if (_saving) return;
    final titleVi = _titleViCtrl.text.trim();
    if (titleVi.isEmpty) {
      setState(() => _formError = strings.aboutTitleRequired);
      return;
    }
    final sourceUrl = _sourceUrlCtrl.text.trim();
    if (!_isValidSourceUrl(sourceUrl)) {
      setState(() => _formError = strings.aboutSourceUrlInvalid);
      return;
    }
    final server = context.read<ServerConfig>();
    final provider = context.read<AboutContentProvider>();
    final dio = server.api.dio;
    final baseUrl = server.baseUrl;

    setState(() {
      _saving = true;
      _formError = null;
    });

    final fullPayload = <String, dynamic>{
      'title_vi': titleVi,
      'title_en': _titleEnCtrl.text.trim(),
      'tag_vi': _tagViCtrl.text.trim(),
      'tag_en': _tagEnCtrl.text.trim(),
      'subtitle_vi': _subtitleViCtrl.text.trim(),
      'subtitle_en': _subtitleEnCtrl.text.trim(),
      'summary_vi': _summaryViCtrl.text.trim(),
      'summary_en': _summaryEnCtrl.text.trim(),
      'highlights_vi': _splitLines(_highlightsViCtrl.text),
      'highlights_en': _splitLines(_highlightsEnCtrl.text),
      'match_terms': _splitTerms(_matchTermsCtrl.text),
      if (_topic != 'traditions') 'motif': _motif.name,
      if (_topic != 'traditions') 'accent_index': _accentIndex,
      'source_url': sourceUrl,
      'source_label_vi': _sourceLabelViCtrl.text.trim(),
      'source_label_en': _sourceLabelEnCtrl.text.trim(),
    };

    try {
      final targetId = widget.existing?.id ?? _createdId;
      AboutCardData? saved;
      if (targetId == null) {
        saved = await provider.createEntry(
          dio,
          serverUrl: baseUrl,
          payload: {'topic': _topic, ...fullPayload},
        );
        _createdId = saved.id;
      } else {
        final changed = <String, dynamic>{};
        final baseValues = <String, dynamic>{};
        fullPayload.forEach((key, value) {
          if (!_baseSnapshot.containsKey(key) || !_valuesEqual(_baseSnapshot[key], value)) {
            changed[key] = value;
            if (_baseSnapshot.containsKey(key)) {
              baseValues[key] = _baseSnapshot[key];
            }
          }
        });
        if (changed.isNotEmpty) {
          saved = await provider.updateEntry(
            dio,
            serverUrl: baseUrl,
            id: targetId,
            payload: {
              ...changed,
              'expected_version': _expectedVersion,
              if (baseValues.isNotEmpty) 'base_values': baseValues,
            },
          );
        }
      }
      if (!mounted) return;
      if (saved != null) {
        _applyCardToForm(saved);
      } else {
        saved = _latestSaved ?? widget.existing;
      }
      final idForImage = saved?.id ?? targetId;
      if (idForImage != null && _pendingImage != null) {
        saved = await provider.uploadImage(
          dio,
          serverUrl: baseUrl,
          id: idForImage,
          bytes: _pendingImage!.bytes,
          filename: _pendingImage!.filename,
          contentType: _pendingImage!.contentType,
        );
        _latestSaved = saved;
      } else if (idForImage != null && _removeImage && saved?.hasImage == true) {
        saved = await provider.deleteImage(dio, serverUrl: baseUrl, id: idForImage);
        _latestSaved = saved;
      }
      if (mounted) {
        Navigator.of(context).pop(saved);
      }
    } on DioException catch (e) {
      final rawData = e.response?.data;
      final detail = rawData is Map ? rawData['detail'] : null;
      if (e.response?.statusCode == 409 &&
          detail is Map &&
          detail['code'] == 'about_conflict' &&
          detail['current'] is Map) {
        final current = AboutCardData.fromJson(Map<String, dynamic>.from(detail['current'] as Map));
        final fields = (detail['conflicting_fields'] as List? ?? const [])
            .map((x) => x.toString())
            .toList();
        await provider.applyServerEntry(baseUrl, current);
        if (mounted) {
          setState(() {
            _saving = false;
            _conflictEntry = current;
            _conflictFields = fields;
            _formError = null;
          });
        }
        return;
      }
      if (mounted) {
        setState(() {
          _saving = false;
          _formError = ApiClient.describe(e, languageCode: strings.isVi ? 'vi' : 'en');
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _formError = ApiClient.describe(e, languageCode: strings.isVi ? 'vi' : 'en');
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.watch<LocaleProvider>().strings;
    final provider = context.watch<AboutContentProvider>();
    final maxBytes = provider.maxImageBytes;
    final mbLabel = _mbText(maxBytes);
    final current = _latestSaved ?? widget.existing;
    final hasExistingImage = current?.hasImage == true && !_removeImage;
    final showRemoveBtn = _pendingImage != null || hasExistingImage;
    final previewCard = AboutCardData(
      id: widget.existing?.id ?? 'preview',
      indexLabel: widget.existing?.indexLabel ?? '01',
      topic: _topic,
      titleVi: _titleViCtrl.text.trim(),
      titleEn: _titleEnCtrl.text.trim(),
      subtitleVi: _subtitleViCtrl.text.trim(),
      subtitleEn: _subtitleEnCtrl.text.trim(),
      summaryVi: '',
      summaryEn: '',
      motif: _motif,
      accentIndex: _accentIndex,
      imageUrl: _removeImage ? '' : (current?.imageUrl ?? ''),
      imageRev: current?.imageRev ?? 0,
    );

    return AlertDialog(
      title: Text(widget.existing == null ? strings.aboutEditorAddTitle : strings.aboutEditorEditTitle),
      content: SizedBox(
        width: 540,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_conflictEntry != null) ...[
                Container(
                  key: const Key('about-conflict-panel'),
                  margin: const EdgeInsets.only(bottom: AppSpacing.md),
                  padding: const EdgeInsets.all(AppSpacing.md),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.errorContainer,
                    borderRadius: BorderRadius.circular(AppRadius.sm),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        strings.aboutConflictTitle,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.onErrorContainer,
                          fontSize: AppFontSize.sm,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      for (final field in _conflictFields) ...[
                        Text(
                          _fieldLabel(strings, field),
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.onErrorContainer,
                            fontSize: AppFontSize.xs,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          '${strings.aboutConflictServerLabel}: ${_displayValue(_snapshotFromCard(_conflictEntry!)[field])}',
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.onErrorContainer,
                            fontSize: AppFontSize.xs,
                          ),
                        ),
                        Text(
                          '${strings.aboutConflictDraftLabel}: ${_displayValue(_draftValueFor(field))}',
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.onErrorContainer,
                            fontSize: AppFontSize.xs,
                          ),
                        ),
                        const SizedBox(height: AppSpacing.xs),
                      ],
                      Wrap(
                        spacing: AppSpacing.sm,
                        runSpacing: AppSpacing.xs,
                        children: [
                          OutlinedButton(
                            key: const Key('about-conflict-reload'),
                            onPressed: _saving
                                ? null
                                : () => setState(() => _applyCardToForm(_conflictEntry!)),
                            child: Text(strings.aboutConflictReload),
                          ),
                          FilledButton(
                            key: const Key('about-conflict-overwrite'),
                            onPressed: _saving
                                ? null
                                : () {
                                    final latest = _conflictEntry!;
                                    setState(() {
                                      _adoptUntouchedFieldsFrom(latest);
                                      _latestSaved = latest;
                                      _expectedVersion = latest.version;
                                      _baseSnapshot = _snapshotFromCard(latest);
                                      _conflictEntry = null;
                                      _conflictFields = const [];
                                    });
                                    _save(strings);
                                  },
                            child: Text(strings.aboutConflictOverwrite),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
              if (_formError != null) ...[
                Container(
                  margin: const EdgeInsets.only(bottom: AppSpacing.md),
                  padding: const EdgeInsets.all(AppSpacing.sm),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.errorContainer,
                    borderRadius: BorderRadius.circular(AppRadius.sm),
                  ),
                  child: Text(
                    _formError!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onErrorContainer,
                      fontSize: AppFontSize.sm,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
              GuideArt(
                previewCard,
                height: 120,
                numbered: false,
                previewBytes: _pendingImage?.bytes,
                hideRemoteImage: _removeImage,
              ),
              const SizedBox(height: AppSpacing.sm),
              if (_topic != 'traditions') ...[
                Text(
                  strings.aboutImageSectionTitle,
                  style: Theme.of(context).textTheme.labelLarge,
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  strings.aboutImageLimitHint(mbLabel),
                  style: Theme.of(context)
                      .textTheme
                      .bodySmall
                      ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
                ),
                const SizedBox(height: AppSpacing.xs),
                Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.xs,
                  children: [
                    OutlinedButton.icon(
                      key: const Key('about-editor-pick-image'),
                      onPressed: _saving ? null : () => _handlePickImage(strings, maxBytes),
                      icon: const HueIcon(HueIcons.uploadFile, size: 18, decorative: true),
                      label: Text(
                        (_pendingImage != null || hasExistingImage)
                            ? strings.aboutImageChangeBtn
                            : strings.aboutImagePickBtn,
                      ),
                    ),
                    if (showRemoveBtn)
                      TextButton.icon(
                        key: const Key('about-editor-remove-image'),
                        onPressed: _saving
                            ? null
                            : () => setState(() {
                                  if (_pendingImage != null) {
                                    _pendingImage = null;
                                  } else {
                                    _removeImage = true;
                                  }
                                }),
                        icon: const HueIcon(HueIcons.delete, size: 18, decorative: true),
                        label: Text(strings.aboutImageRemoveBtn),
                      ),
                  ],
                ),
                if (_pendingImage != null)
                  Padding(
                    padding: const EdgeInsets.only(top: AppSpacing.xs),
                    child: Text(
                      '${strings.aboutImagePending} (${_pendingImage!.filename})',
                      style: TextStyle(
                        fontSize: AppFontSize.xs,
                        color: AppTheme.emeraldReadable(context),
                      ),
                    ),
                  )
                else if (_removeImage && current?.hasImage == true)
                  Padding(
                    padding: const EdgeInsets.only(top: AppSpacing.xs),
                    child: Text(
                      strings.aboutImageWillRemove,
                      style: TextStyle(
                        fontSize: AppFontSize.xs,
                        color: AppTheme.statusReadable(context, AppStatusKind.danger),
                      ),
                    ),
                  ),
              ],
              if (widget.existing == null && _createdId == null) ...[
                const SizedBox(height: AppSpacing.md),
                Text(strings.aboutTopicLabel, style: Theme.of(context).textTheme.labelLarge),
                const SizedBox(height: AppSpacing.xs),
                Wrap(
                  spacing: AppSpacing.xs,
                  runSpacing: AppSpacing.xs,
                  children: [
                    for (final topic in _topics.skip(1))
                      ChoiceChip(
                        key: Key('about-editor-topic-$topic'),
                        label: Text(_topicLabel(strings, topic)),
                        selected: _topic == topic,
                        onSelected: _saving
                            ? null
                            : (_) => setState(() {
                                  _topic = topic;
                                  _motif = _defaultMotif(topic);
                                }),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: AppSpacing.md),
              TextField(
                key: const Key('about-editor-title-vi'),
                controller: _titleViCtrl,
                enabled: !_saving,
                decoration: InputDecoration(
                  labelText: strings.aboutTitleLabel(_topic),
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              TextField(
                key: const Key('about-editor-tag-vi'),
                controller: _tagViCtrl,
                enabled: !_saving,
                decoration: InputDecoration(
                  labelText: strings.aboutTagLabel,
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              TextField(
                key: const Key('about-editor-subtitle-vi'),
                controller: _subtitleViCtrl,
                enabled: !_saving,
                decoration: InputDecoration(
                  labelText: strings.aboutSubtitleLabel,
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              TextField(
                key: const Key('about-editor-summary-vi'),
                controller: _summaryViCtrl,
                enabled: !_saving,
                maxLines: 4,
                decoration: InputDecoration(
                  labelText: strings.aboutSummaryLabel,
                  border: const OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              TextField(
                key: const Key('about-editor-highlights-vi'),
                controller: _highlightsViCtrl,
                enabled: !_saving,
                maxLines: 3,
                decoration: InputDecoration(
                  labelText: strings.aboutHighlightsLabel,
                  hintText: strings.aboutHighlightsHint,
                  border: const OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              TextField(
                key: const Key('about-editor-source-label-vi'),
                controller: _sourceLabelViCtrl,
                enabled: !_saving,
                decoration: InputDecoration(
                  labelText: strings.aboutSourceLabelInput,
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              TextField(
                key: const Key('about-editor-source-url'),
                controller: _sourceUrlCtrl,
                enabled: !_saving,
                decoration: InputDecoration(
                  labelText: strings.aboutSourceUrlLabel,
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              if (_topic != 'traditions') ...[
                Text(strings.aboutMotifLabel, style: Theme.of(context).textTheme.labelLarge),
                const SizedBox(height: AppSpacing.xs),
                Wrap(
                  spacing: AppSpacing.xs,
                  runSpacing: AppSpacing.xs,
                  children: [
                    for (final m in GuideMotif.values)
                      ChoiceChip(
                        label: Text(strings.aboutMotifName(m.name)),
                        selected: _motif == m,
                        onSelected: _saving ? null : (_) => setState(() => _motif = m),
                      ),
                  ],
                ),
                const SizedBox(height: AppSpacing.md),
                Text(strings.aboutAccentLabel, style: Theme.of(context).textTheme.labelLarge),
                const SizedBox(height: AppSpacing.xs),
                Wrap(
                  spacing: AppSpacing.sm,
                  children: [
                    for (var i = 0; i < 6; i++)
                      InkWell(
                        onTap: _saving ? null : () => setState(() => _accentIndex = i),
                        borderRadius: BorderRadius.circular(AppRadius.lg),
                        child: Container(
                          width: 28,
                          height: 28,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: _accentColor(context, i),
                            border: Border.all(
                              width: _accentIndex == i ? 3 : 1,
                              color: _accentIndex == i
                                  ? Theme.of(context).colorScheme.onSurface
                                  : Theme.of(context).colorScheme.outline,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: AppSpacing.sm),
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: Text(strings.aboutEnglishSectionTitle),
                children: [
                  const SizedBox(height: AppSpacing.xs),
                  TextField(
                    key: const Key('about-editor-title-en'),
                    controller: _titleEnCtrl,
                    enabled: !_saving,
                    decoration: InputDecoration(
                      labelText: strings.aboutTitleEnLabel,
                      border: const OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  TextField(
                    controller: _tagEnCtrl,
                    enabled: !_saving,
                    decoration: InputDecoration(
                      labelText: strings.aboutTagEnLabel,
                      border: const OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  TextField(
                    controller: _subtitleEnCtrl,
                    enabled: !_saving,
                    decoration: InputDecoration(
                      labelText: strings.aboutSubtitleEnLabel,
                      border: const OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  TextField(
                    controller: _summaryEnCtrl,
                    enabled: !_saving,
                    maxLines: 3,
                    decoration: InputDecoration(
                      labelText: strings.aboutSummaryEnLabel,
                      border: const OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  TextField(
                    controller: _highlightsEnCtrl,
                    enabled: !_saving,
                    maxLines: 3,
                    decoration: InputDecoration(
                      labelText: strings.aboutHighlightsEnLabel,
                      border: const OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  TextField(
                    controller: _sourceLabelEnCtrl,
                    enabled: !_saving,
                    decoration: InputDecoration(
                      labelText: strings.aboutSourceLabelEnInput,
                      border: const OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  TextField(
                    key: const Key('about-editor-match-terms'),
                    controller: _matchTermsCtrl,
                    enabled: !_saving,
                    decoration: InputDecoration(
                      labelText: strings.aboutMatchTermsLabel,
                      hintText: strings.aboutMatchTermsHint,
                      border: const OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                ],
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(),
          child: Text(strings.adminCancel),
        ),
        FilledButton(
          key: const Key('about-editor-save'),
          onPressed: _saving ? null : () => _save(strings),
          child: _saving
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Text(strings.aboutSaveBtn),
        ),
      ],
    );
  }
}
