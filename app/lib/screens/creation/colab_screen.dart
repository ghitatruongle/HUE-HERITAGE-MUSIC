import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../api/api_client.dart';
import '../../api/endpoints/music_api.dart';
import '../../models/music_task.dart';
import '../../core/localization/app_strings.dart';
import '../../services/admin_reauth.dart';
import '../../services/auth_service.dart';
import '../../services/locale_provider.dart';
import '../../services/server_config.dart';
import '../../widgets/hue_icons.dart';
import 'task_result_card.dart';

class ColabEntry extends StatelessWidget {
  final bool admin;
  const ColabEntry({super.key, this.admin = false});

  @override
  Widget build(BuildContext context) {
    final strings = context.watch<LocaleProvider>().strings;
    final label = admin ? strings.colabManage : strings.colabEntry;
    return TextButton.icon(
      icon: const HueIcon(HueIcons.cloud, size: 18),
      label: Text(label),
      onPressed: () => Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => _ColabScreen(admin: admin),
          )),
    );
  }
}

class _ColabScreen extends StatefulWidget {
  final bool admin;
  const _ColabScreen({required this.admin});

  @override
  State<_ColabScreen> createState() => _ColabScreenState();
}

class _ColabScreenState extends State<_ColabScreen> {
  static const path = '/api/music/colab';
  final prompt = TextEditingController();
  final lyrics = TextEditingController();
  final duration = TextEditingController(text: '30');
  final rate = TextEditingController(text: '2.73');
  String gpu = '';
  int completed = 0;
  double inferenceSeconds = 0;
  final selected = <String>{};
  PlatformFile? source;
  bool consent = false;
  bool macOnly = false;
  bool automatic = false;
  Map? session;
  int packets = 0;
  String? next;
  Timer? timer;
  bool refreshing = false;
  final streams = <String, StreamSubscription<MusicTask>>{};
  bool busy = false;
  bool accepting = false;
  bool loaded = false;
  String? error;
  List<Map> jobs = [];
  List<MusicTask> recent = [];
  late final String server;
  late final String? owner;
  late final Dio dio;

  AppStrings get strings => context.read<LocaleProvider>().strings;

  @override
  void initState() {
    super.initState();
    final config = context.read<ServerConfig>();
    server = config.baseUrl;
    owner = context.read<AuthService>().username;
    dio = config.api.dio;
    timer = Timer.periodic(const Duration(seconds: 15), (_) => refresh());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) run();
    });
  }

  @override
  void dispose() {
    timer?.cancel();
    for (final stream in streams.values) {
      stream.cancel();
    }
    rate.dispose();
    prompt.dispose();
    lyrics.dispose();
    duration.dispose();
    super.dispose();
  }

  bool get active =>
      mounted &&
      context.read<ServerConfig>().baseUrl == server &&
      context.read<AuthService>().username == owner &&
      context.read<AuthService>().isLoggedIn;

  Future<T> request<T>(Future<T> Function() operation) {
    Future<T> checked() {
      if (!active) throw AdminReauthCancelled();
      return operation();
    }

    return widget.admin ? runWithAdminReauth(context, checked) : checked();
  }

  Future<void> run([Future<void> Function()? action]) async {
    if (busy || !active) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await action?.call();
      if (!active) return;
      final res = await request(
          () => dio.get<Map>(widget.admin ? '$path/admin' : path));
      if (!active) return;
      apply(res.data!);
    } on AdminReauthCancelled {
      if (mounted) {
        error = context.read<LocaleProvider>().strings.adminReauthCancelled;
      }
    } catch (e) {
      if (mounted) {
        error = e is DioException && e.response?.statusCode == 404
            ? strings.colabUnavailable
            : ApiClient.describe(e);
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> refresh() async {
    if (!active || refreshing || busy) return;
    refreshing = true;
    try {
      final res = await dio.get<Map>(widget.admin ? '$path/admin' : path);
      if (active && !busy) {
        setState(() {
          apply(res.data!);
          error = null;
        });
      }
    } on DioException catch (e) {
      if (active && !busy) setState(() => error = ApiClient.describe(e));
    } finally {
      refreshing = false;
    }
  }

  void apply(Map data) {
    automatic = data['automatic'] == true;
    if (!automatic) macOnly = false;
    next = automatic
        ? strings.colabNext(data['next_check'], data['deadline'])
        : null;
    session = data['session'];
    packets = data['packets'] ?? 0;
    accepting = data['accepting'] == true;
    jobs = (data['tasks'] as List).cast<Map>();
    selected.removeWhere((id) => !jobs.any((job) =>
        job['id'] == id &&
        !['colab_gpu', 'queued', 'running', 'error'].contains(job['status'])));
    final previousUrls = <String, String>{
      for (final task in recent)
        if (task.status == 'done' && task.audioUrl.isNotEmpty) task.id: task.audioUrl,
    };
    final nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    recent = (data['recent'] as List? ?? [])
        .whereType<Map>()
        .map((item) {
          final map = Map<String, dynamic>.from(item);
          final id = map['id']?.toString() ?? '';
          final oldUrl = previousUrls[id];
          final nextUrl = map['audio_url']?.toString() ?? '';
          if (map['status'] == 'done' && oldUrl != null && nextUrl.isNotEmpty) {
            final oldUri = Uri.tryParse(oldUrl);
            final nextUri = Uri.tryParse(nextUrl);
            final expiry = int.tryParse(oldUri?.queryParameters['e'] ?? '') ?? 0;
            if (oldUri != null &&
                nextUri != null &&
                oldUri.path == nextUri.path &&
                expiry > nowSec + 60) {
              map['audio_url'] = oldUrl;
            }
          }
          return MusicTask.fromJson(map);
        })
        .toList();
    loaded = true;

    if (widget.admin || kIsWeb) return;
    final ids = {
      for (final job in jobs) job['id'] as String,
      for (final task in recent)
        if (task.status == 'queued' || task.status == 'running') task.id,
    };
    for (final id in streams.keys.toList()) {
      if (!ids.contains(id)) streams.remove(id)?.cancel();
    }
    for (final id in ids.take(5)) {
      if (streams.containsKey(id)) continue;
      streams[id] = MusicApi(dio).taskEvents(id).listen((task) {
        if (active) refresh();
      }, onError: (Object _) {}, onDone: () => streams.remove(id));
    }
  }

  Future<void> issueSession() async {
    final response = await request(() => dio.post<Map>('$path/session',
        queryParameters: {'rate': rate.text.replaceAll(',', '.')}));
    if (!mounted || !active) return;
    await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
              title: Text(strings.colabStart),
              content: Column(mainAxisSize: MainAxisSize.min, children: [
                Text(strings.colabKey),
                const SizedBox(height: 16),
                SelectableText(response.data!['key'] as String),
              ]),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('OK')),
              ],
            ));
  }

  Future<void> pickAudio() async {
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['wav'],
      withData: true,
      allowMultiple: widget.admin,
    );
    if (!active || picked == null || picked.files.isEmpty) return;
    if (!widget.admin) {
      source = picked.files.single;
      consent = false;
      return;
    }
    for (final file in picked.files) {
      await request(() => dio.post('$path/result',
          data: FormData.fromMap({
            'file': MultipartFile.fromBytes(file.bytes!, filename: file.name),
          })));
    }
  }

  Future<void> submit() async {
    final seconds = int.tryParse(duration.text);
    if (seconds == null ||
        seconds < 10 ||
        seconds > (source == null ? 120 : 78) ||
        prompt.text.trim().isEmpty) {
      setState(() => error = strings.colabCheck);
      return;
    }
    final pickedFile = source;
    if (pickedFile != null &&
        pickedFile.bytes == null &&
        (pickedFile.path == null || pickedFile.path!.isEmpty)) {
      setState(() => error = strings.colabCheck);
      return;
    }
    await run(() async {
      final multipart = pickedFile == null
          ? null
          : pickedFile.bytes != null
              ? MultipartFile.fromBytes(pickedFile.bytes!, filename: 'source.wav')
              : await MultipartFile.fromFile(pickedFile.path!, filename: 'source.wav');
      await request(() => MusicApi(dio).submitBatch(FormData.fromMap({
            'prompt': prompt.text.trim(),
            'lyrics': lyrics.text.trim(),
            'consent': consent,
            if (macOnly) 'mac_only': true,
            'duration': seconds,
            if (multipart != null) 'file': multipart,
          })));
      if (!active) return;
      source = null;
      consent = false;
      lyrics.clear();
      prompt.clear();
    });
  }

  Future<void> readMetrics() async {
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['json'],
      withData: true,
    );
    if (picked == null || !active) return;
    final bytes = picked.files.single.bytes;
    if (bytes == null || bytes.length > 65536) throw const FormatException();
    final report = jsonDecode(utf8.decode(bytes)) as Map;
    final tasks = report['tasks'] as List;
    if (tasks.isEmpty || tasks.length > 5) throw const FormatException();
    double elapsed = 0;
    for (final job in tasks) {
      final duration = (job['inference_seconds'] as num).toDouble();
      if (!duration.isFinite || duration <= 0) throw const FormatException();
      elapsed += duration;
    }
    gpu = report['gpu'] as String;
    inferenceSeconds = elapsed;
    completed = tasks.length;
  }

  Future<void> export() async {
    const name = 'HHM-jobs.zip';
    final desktop =
        !kIsWeb && (Platform.isWindows || Platform.isMacOS || Platform.isLinux);
    final target =
        desktop ? await FilePicker.platform.saveFile(fileName: name) : null;
    if (desktop && target == null || !active) return;
    final result = await request(() => dio.post<List<int>>('$path/export',
        data: selected.toList(),
        options: Options(responseType: ResponseType.bytes)));
    if (!active) return;
    final bytes = Uint8List.fromList(result.data!);
    if (target != null) {
      await File(target).writeAsBytes(bytes, flush: true);
    } else {
      await FilePicker.platform.saveFile(fileName: name, bytes: bytes);
    }
    selected.clear();
  }

  @override
  Widget build(BuildContext context) {
    context.watch<LocaleProvider>();
    final hourly = double.tryParse(rate.text.replaceAll(',', '.'));
    final auth = context.watch<AuthService>();
    final address = context.watch<ServerConfig>().baseUrl;
    if (!auth.isLoggedIn ||
        auth.username != owner ||
        server != address ||
        widget.admin && !auth.isAdmin) {
      return Scaffold(appBar: AppBar());
    }
    return Scaffold(
      appBar: AppBar(
          title:
              Text(widget.admin ? 'Colab · Admin' : 'Colab · GHM V1 Preview'),
          actions: [
            IconButton(
                onPressed: busy ? null : () => run(),
                icon: const HueIcon(HueIcons.refresh),
                tooltip: strings.colabRefresh)
          ]),
      body: SafeArea(
          child: AbsorbPointer(
              absorbing: busy,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  if (busy) const LinearProgressIndicator(),
                  if (error != null)
                    Text(error!,
                        style: TextStyle(
                            color: Theme.of(context).colorScheme.error)),
                  if (loaded && widget.admin) ...[
                    SwitchListTile(
                        value: accepting,
                        title: Text(strings.colabAccept),
                        onChanged: (v) => run(() async {
                              await request(() => dio.post('$path/mode',
                                  queryParameters: {'enabled': v}));
                            })),
                    if (session != null) ...[
                      SwitchListTile(
                          value: automatic,
                          title: Text(strings.colabSchedule),
                          onChanged: (v) => run(() async {
                                await request(() => dio.post('$path/schedule',
                                    queryParameters: {'enabled': v}));
                              })),
                      Text(strings.colabStats(session!, packets)),
                      if (automatic) ...[
                        TextField(
                            controller: rate,
                            keyboardType: const TextInputType.numberWithOptions(
                                decimal: true),
                            decoration:
                                InputDecoration(labelText: strings.colabRate)),
                        if (['loading', 'ready', 'busy']
                            .contains(session!['state']))
                          OutlinedButton(
                              onPressed: () => run(() async {
                                    await request(() => dio.post('$path/stop'));
                                  }),
                              child: Text(strings.colabStop))
                        else
                          OutlinedButton(
                              onPressed: () => run(issueSession),
                              child: Text(strings.colabStart)),
                      ],
                    ],
                    Text(strings.colabInstructions),
                    Wrap(spacing: 12, children: [
                      FilledButton(
                          onPressed:
                              selected.isEmpty ? null : () => run(export),
                          child: Text(strings.colabExport)),
                      OutlinedButton(
                          onPressed: () => run(pickAudio),
                          child: Text(strings.colabImport)),
                      TextButton(
                          onPressed: () => run(readMetrics),
                          child: Text(strings.colabMetrics)),
                    ]),
                    if (completed > 0) ...[
                      if (!automatic)
                        TextField(
                            controller: rate,
                            keyboardType: const TextInputType.numberWithOptions(
                                decimal: true),
                            onChanged: (_) => setState(() {}),
                            decoration:
                                InputDecoration(labelText: strings.colabRate)),
                      Text(gpu),
                      if (hourly != null && hourly.isFinite && hourly > 0)
                        Text(strings.colabSummary(
                            completed,
                            (inferenceSeconds / completed).toStringAsFixed(2),
                            (inferenceSeconds * hourly / 3600)
                                .toStringAsFixed(3))),
                    ],
                  ] else if (loaded && accepting) ...[
                    Text(strings.colabReview),
                    TextField(
                        controller: prompt,
                        maxLength: 1000,
                        maxLines: 2,
                        decoration:
                            InputDecoration(labelText: strings.colabPrompt)),
                    TextField(
                        controller: lyrics,
                        maxLength: 4000,
                        maxLines: 3,
                        decoration:
                            InputDecoration(labelText: strings.colabLyrics)),
                    TextField(
                        controller: duration,
                        keyboardType: TextInputType.number,
                        decoration: InputDecoration(
                            labelText:
                                source == null ? '10–120 s' : '10–78 s')),
                    OutlinedButton(
                        onPressed: () => run(pickAudio),
                        child: Text(source?.name ?? strings.colabWav)),
                    if (source != null)
                      TextButton(
                          onPressed: () => setState(() {
                                source = null;
                                consent = false;
                              }),
                          child: Text(strings.colabRemove)),
                    if (automatic)
                      SwitchListTile(
                          value: macOnly,
                          title: Text(strings.colabMacOnly),
                          onChanged: (v) => setState(() {
                                macOnly = v;
                                consent = false;
                              })),
                    if (!macOnly)
                      CheckboxListTile(
                          value: consent,
                          onChanged: (v) => setState(() => consent = v == true),
                          title: Text(strings.colabConsent)),
                    FilledButton(
                        onPressed: consent || macOnly ? submit : null,
                        child: Text(strings.colabQueue)),
                  ] else if (loaded)
                    Text(strings.colabPaused),
                  for (final job in jobs) jobTile(job),
                  for (final task in recent)
                    TaskResultCard(
                        key: ValueKey(task.id),
                        task: task,
                        polling: false,
                        statusLabel: strings.colabState(task.status),
                        onCancel: cancel),
                ],
              ))),
    );
  }

  void cancel(String id) => run(() async {
        await request(() => dio.post('/api/music/task/$id/cancel'));
      });

  Widget jobTile(Map job) {
    final id = job['id'] as String;
    final state = job['status'] as String;
    final manual = ['colab_wait', 'colab_sent', 'colab_ready', 'colab_mac']
        .contains(state);
    final rawPrompt = (job['prompt']?.toString() ?? '').trim();
    final kind = job['kind']?.toString() ?? '';
    final titleText = rawPrompt.isNotEmpty ? rawPrompt : strings.colabKindLabel(kind);
    final stateText = job['mac_only'] == true && state == 'colab_mac'
        ? strings.colabState('queued')
        : state == 'colab_wait' && next != null
            ? next!
            : strings.colabState(state);
    final shortId = id.length > 8 ? id.substring(0, 8) : id;
    final subtitleParts = <String>[
      stateText,
      if ((job['error']?.toString() ?? '').isNotEmpty && state == 'error')
        job['error'].toString(),
      '#$shortId',
    ];
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: widget.admin && manual && job['mac_only'] != true
          ? Checkbox(
              value: selected.contains(id),
              onChanged: selected.length >= 5 && !selected.contains(id)
                  ? null
                  : (v) => setState(() {
                        if (v == true) {
                          selected.add(id);
                        } else {
                          selected.remove(id);
                        }
                      }))
          : null,
      title: Text('$titleText · ${job["duration"]} s', maxLines: 2, overflow: TextOverflow.ellipsis),
      subtitle: Text(subtitleParts.join(' · ')),
      trailing: widget.admin
          ? !manual && state != 'error'
              ? null
              : TextButton(
                  onPressed: busy
                      ? null
                      : () => run(() async {
                            await request(() => dio.post('$path/$id/mac'));
                          }),
                  child: const Text('Mac'))
          : TextButton(
              onPressed: () => cancel(id), child: Text(strings.colabCancel)),
    );
  }
}
