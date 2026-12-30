import 'dart:math';

import '../../models/lesson.dart';
import 'offline_lesson_store.dart';

class ProgressSync {
  final OfflineLessonStore store;
  Future<void>? _active;

  ProgressSync(this.store);

  static String takeId() {
    final rng = Random.secure();
    return List.generate(
        16, (_) => rng.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
  }

  Future<void> flush(Future<Set<String>> Function(List<ProgressEntry>) send,
      {required bool Function() active}) {
    return _active ??= _run(send, active).whenComplete(() => _active = null);
  }

  Future<void> _run(Future<Set<String>> Function(List<ProgressEntry>) send,
      bool Function() active) async {
    try {
      final queue = (await store.loadProgress())
          .where((e) => e.pending && e.takeId.isNotEmpty)
          .toList();
      for (int offset = 0; offset < queue.length && active(); offset += 120) {
        final batch = queue.skip(offset).take(120).toList();
        final accepted = await send(batch);
        if (accepted.isNotEmpty) await store.acknowledge(batch, accepted);
      }
    } catch (_) {}
  }

  static List<ProgressEntry> merge(
      List<ProgressEntry> remote, List<ProgressEntry> local) {
    final seen = remote
        .where((e) => e.engine == 'classic')
        .map((e) => e.takeId)
        .toSet();
    final all = [
      ...remote,
      ...local.where((e) => e.pending && !seen.contains(e.takeId))
    ];
    all.sort((a, b) => b.createdAt
        .replaceFirst(' ', 'T')
        .compareTo(a.createdAt.replaceFirst(' ', 'T')));
    return all;
  }
}
