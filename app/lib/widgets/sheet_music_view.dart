import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/theme/app_theme.dart';
import '../services/locale_provider.dart';
import 'hue_icons.dart';

class SheetNote {
  final int midi;
  final double start;
  final double end;

  const SheetNote({required this.midi, required this.start, required this.end});

  String get name {
    const names = ['C', 'C#', 'D', 'D#', 'E', 'F', 'F#', 'G', 'G#', 'A', 'A#', 'B'];
    final m = midi.clamp(0, 127);
    return '${names[m % 12]}${m ~/ 12 - 1}';
  }

  String get hueName {
    const labels = ['Ho', 'Ho+', 'Su', 'Su+', 'Xang', 'Xe', 'Xe+', 'Cong', 'Cong+', 'Liu', 'Liu+', 'U'];
    final m = midi.clamp(0, 127);
    return labels[m % 12];
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is SheetNote && other.midi == midi && other.start == start && other.end == end);

  @override
  int get hashCode => Object.hash(midi, start, end);
}

enum _SheetMode { staff, pianoRoll }

class SheetMusicView extends StatefulWidget {
  final List<SheetNote> notes;
  final String? disclaimer;
  final double bpm;

  const SheetMusicView({super.key, required this.notes, this.disclaimer, this.bpm = 60.0});

  @override
  State<SheetMusicView> createState() => _SheetMusicViewState();
}

class _SheetMusicViewState extends State<SheetMusicView> {
  _SheetMode _mode = _SheetMode.pianoRoll;
  bool _hueNotation = false;
  double _zoom = 1.0;

  @override
  Widget build(BuildContext context) {
    final strings = context.watch<LocaleProvider>().strings;
    final scheme = Theme.of(context).colorScheme;
    if (widget.notes.isEmpty) {
      return Container(
        height: 160,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(AppRadius.md),
          color: scheme.surfaceContainerHighest.withValues(alpha: 0.4),
        ),
        child: Center(child: Text(strings.sheetEmpty)),
      );
    }
    final minMidi = (widget.notes.map((n) => n.midi).reduce(math.min) - 2).clamp(0, 125);
    final maxMidi = (widget.notes.map((n) => n.midi).reduce(math.max) + 2).clamp(minMidi + 1, 127);
    final maxTime = math.max(1.0, widget.notes.map((n) => n.end).reduce(math.max));
    final effBpm = widget.bpm > 0 ? widget.bpm : 60.0;
    final totalBeats = maxTime * effBpm / 60.0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              ChoiceChip(
                label: Text(strings.sheetModePianoRoll),
                selected: _mode == _SheetMode.pianoRoll,
                onSelected: (_) => setState(() => _mode = _SheetMode.pianoRoll),
              ),
              const SizedBox(width: AppSpacing.xs),
              ChoiceChip(
                label: Text(strings.sheetModeStaff),
                selected: _mode == _SheetMode.staff,
                onSelected: (_) => setState(() => _mode = _SheetMode.staff),
              ),
              const SizedBox(width: AppSpacing.xs),
              FilterChip(
                label: Text(_hueNotation ? strings.sheetNotationHue : strings.sheetNotationWestern),
                selected: _hueNotation,
                onSelected: (v) => setState(() => _hueNotation = v),
              ),
              for (final z in const [0.75, 1.0, 1.5]) ...[
                const SizedBox(width: AppSpacing.xs),
                ChoiceChip(
                  label: Text('${z}x'),
                  selected: (_zoom - z).abs() < 0.01,
                  onSelected: (_) => setState(() => _zoom = z),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        LayoutBuilder(builder: (context, constraints) {
          final baseW = constraints.maxWidth.isFinite ? constraints.maxWidth : 320.0;
          final canvasW = math.max(baseW - AppSpacing.md, math.min(2400.0, totalBeats * 40.0 * _zoom + 64.0));
          return Container(
            height: 176,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(AppRadius.md),
              color: scheme.surfaceContainerHighest.withValues(alpha: 0.4),
            ),
            padding: const EdgeInsets.all(AppSpacing.sm),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: SizedBox(
                width: canvasW,
                height: 160,
                child: CustomPaint(
                  painter: _mode == _SheetMode.staff
                      ? _StaffPainter(
                          notes: widget.notes,
                          maxTime: maxTime,
                          bpm: effBpm,
                          hueNotation: _hueNotation,
                          color: scheme.primary,
                          lineColor: scheme.outlineVariant.withValues(alpha: 0.7),
                          textColor: scheme.onSurfaceVariant,
                        )
                      : _PianoRollPainter(
                          notes: widget.notes,
                          minMidi: minMidi,
                          maxMidi: maxMidi,
                          maxTime: maxTime,
                          bpm: effBpm,
                          hueNotation: _hueNotation,
                          color: scheme.primary,
                          gridColor: scheme.outlineVariant.withValues(alpha: 0.5),
                          textColor: scheme.onSurfaceVariant,
                        ),
                ),
              ),
            ),
          );
        }),
        const SizedBox(height: AppSpacing.xs),
        Row(
          children: [
            HueIcon(HueIcons.info, size: 14, color: scheme.onSurfaceVariant, decorative: true),
            const SizedBox(width: AppSpacing.xs),
            Expanded(
              child: Text(
                widget.disclaimer ?? strings.sheetDisclaimer,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _PianoRollPainter extends CustomPainter {
  final List<SheetNote> notes;
  final int minMidi;
  final int maxMidi;
  final double maxTime;
  final double bpm;
  final bool hueNotation;
  final Color color;
  final Color gridColor;
  final Color textColor;

  _PianoRollPainter({
    required this.notes,
    required this.minMidi,
    required this.maxMidi,
    required this.maxTime,
    required this.bpm,
    required this.hueNotation,
    required this.color,
    required this.gridColor,
    required this.textColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0 || maxTime <= 0) return;
    const labelW = 44.0;
    const footerH = 16.0;
    final plotW = math.max(1.0, size.width - labelW);
    final plotH = math.max(1.0, size.height - footerH);
    final grid = Paint()
      ..color = gridColor
      ..strokeWidth = 1;
    final span = math.max(1, maxMidi - minMidi).toDouble();
    final rows = (maxMidi - minMidi).clamp(1, 96);
    for (int r = 0; r <= rows; r++) {
      final y = r * plotH / rows;
      canvas.drawLine(Offset(labelW, y), Offset(size.width, y), grid);
    }
    final stepMidi = math.max(1, ((maxMidi - minMidi) / 5).ceil());
    final maxLblY = math.max(0.0, plotH - 12.0);
    for (int m = minMidi; m <= maxMidi; m += stepMidi) {
      final y = ((maxMidi - m) / span * plotH).clamp(0.0, maxLblY);
      final sample = SheetNote(midi: m, start: 0, end: 0);
      final tp = TextPainter(
        text: TextSpan(
          text: hueNotation ? sample.hueName : sample.name,
          style: TextStyle(color: textColor, fontSize: AppFontSize.xs),
        ),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: labelW - 4);
      tp.paint(canvas, Offset(0, y));
    }
    final beatSec = 60.0 / math.max(1.0, bpm);
    final barSec = beatSec * 4.0;
    final totalBars = math.max(1, (maxTime / barSec).ceil()).clamp(1, 64);
    final maxBarX = math.max(labelW, size.width);
    for (int b = 0; b <= totalBars; b++) {
      final t = b * barSec;
      final x = (labelW + (t / maxTime) * plotW).clamp(labelW, maxBarX);
      canvas.drawLine(Offset(x, 0), Offset(x, plotH), grid);
      if (b < totalBars && x + 20 <= size.width) {
        final tp = TextPainter(
          text: TextSpan(text: 'M${b + 1}', style: TextStyle(color: textColor, fontSize: AppFontSize.xs)),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, Offset(x + 2, plotH + 2));
      }
    }
    final paint = Paint()..color = color.withValues(alpha: 0.85);
    final minW = math.max(2.0, plotW * 0.01);
    final maxNoteY = math.max(0.0, plotH - 2.0);
    final maxNoteX = math.max(labelW, size.width - minW);
    for (final n in notes) {
      final clampedMidi = n.midi.clamp(minMidi, maxMidi);
      final y0 = ((maxMidi - clampedMidi) / span * plotH).clamp(0.0, maxNoteY);
      final y1 = math.min(plotH, math.max(y0 + 3.0, (maxMidi - clampedMidi + 1) / span * plotH));
      final x0 = (labelW + (n.start / maxTime) * plotW).clamp(labelW, maxNoteX);
      final x1 = math.min(size.width, math.max(x0 + minW, labelW + (n.end / maxTime) * plotW));
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTRB(x0, y0, x1, y1), const Radius.circular(AppRadius.xs)),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _PianoRollPainter old) =>
      old.notes.length != notes.length ||
      !listEquals(old.notes, notes) ||
      old.minMidi != minMidi ||
      old.maxMidi != maxMidi ||
      old.maxTime != maxTime ||
      old.bpm != bpm ||
      old.hueNotation != hueNotation ||
      old.color != color ||
      old.gridColor != gridColor ||
      old.textColor != textColor;
}

class _StaffPainter extends CustomPainter {
  final List<SheetNote> notes;
  final double maxTime;
  final double bpm;
  final bool hueNotation;
  final Color color;
  final Color lineColor;
  final Color textColor;

  _StaffPainter({
    required this.notes,
    required this.maxTime,
    required this.bpm,
    required this.hueNotation,
    required this.color,
    required this.lineColor,
    required this.textColor,
  });

  int _diatonicStep(int midi) {
    const map = [0, 0, 1, 1, 2, 3, 3, 4, 4, 5, 5, 6];
    final m = midi.clamp(0, 127);
    final oct = m ~/ 12 - 1;
    return oct * 7 + map[m % 12];
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0 || maxTime <= 0) return;
    const leftPad = 40.0;
    final plotW = math.max(1.0, size.width - leftPad - 8.0);
    final lineGap = math.min(12.0, (size.height - 56.0) / 8.0);
    final centerY = size.height / 2;
    final bottomLineY = centerY + 2 * lineGap;
    final topLineY = centerY - 2 * lineGap;
    final staffPaint = Paint()
      ..color = lineColor
      ..strokeWidth = 1;
    for (int i = 0; i < 5; i++) {
      final y = topLineY + i * lineGap;
      canvas.drawLine(Offset(leftPad - 32, y), Offset(size.width, y), staffPaint);
    }
    final sorted = notes.map((n) => n.midi).toList()..sort();
    final isBass = sorted.isNotEmpty && sorted[sorted.length ~/ 2] < 57;
    final refBottomStep = isBass ? _diatonicStep(43) : _diatonicStep(64);
    final clefTp = TextPainter(
      text: TextSpan(
        text: isBass ? 'F' : 'G',
        style: TextStyle(color: textColor, fontSize: AppFontSize.headline, fontWeight: FontWeight.bold),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    clefTp.paint(canvas, Offset(10, centerY - clefTp.height / 2));
    final beatSec = 60.0 / math.max(1.0, bpm);
    final barSec = beatSec * 4.0;
    final totalBars = math.max(1, (maxTime / barSec).ceil()).clamp(1, 64);
    final maxStaffX = math.max(leftPad, size.width);
    for (int b = 0; b <= totalBars; b++) {
      final x = (leftPad + (b * barSec / maxTime) * plotW).clamp(leftPad, maxStaffX);
      canvas.drawLine(Offset(x, topLineY), Offset(x, bottomLineY), staffPaint);
    }
    final notePaint = Paint()..color = color;
    final minStaffNoteX = math.min(leftPad + 4.0, size.width);
    final maxStaffNoteX = math.max(minStaffNoteX, size.width - 6.0);
    final maxStaffY = math.max(12.0, size.height - 20.0);
    for (final n in notes) {
      final x = (leftPad + (n.start / maxTime) * plotW).clamp(minStaffNoteX, maxStaffNoteX);
      final stepDiff = _diatonicStep(n.midi) - refBottomStep;
      final y = (bottomLineY - stepDiff * (lineGap / 2)).clamp(12.0, maxStaffY);
      canvas.drawOval(Rect.fromCenter(center: Offset(x, y), width: 10, height: 7), notePaint);
      final stemUp = stepDiff < 4;
      final stemX = stemUp ? x + 4.5 : x - 4.5;
      final stemY = stemUp ? math.max(6.0, y - lineGap * 2.8) : math.min(size.height - 6.0, y + lineGap * 2.8);
      canvas.drawLine(Offset(stemX, y), Offset(stemX, stemY), notePaint..strokeWidth = 1.5);
      if (y > bottomLineY + lineGap * 0.5) {
        for (double ly = bottomLineY + lineGap; ly <= y + 1; ly += lineGap) {
          canvas.drawLine(Offset(x - 8, ly), Offset(x + 8, ly), staffPaint);
        }
      } else if (y < topLineY - lineGap * 0.5) {
        for (double ly = topLineY - lineGap; ly >= y - 1; ly -= lineGap) {
          canvas.drawLine(Offset(x - 8, ly), Offset(x + 8, ly), staffPaint);
        }
      }
      if (notes.length <= 48) {
        final lbl = TextPainter(
          text: TextSpan(
            text: hueNotation ? n.hueName : n.name,
            style: TextStyle(color: textColor, fontSize: AppFontSize.xs),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        lbl.paint(canvas, Offset(x - lbl.width / 2, math.min(size.height - 12, bottomLineY + 14)));
      }
    }
  }

  @override
  bool shouldRepaint(covariant _StaffPainter old) =>
      old.notes.length != notes.length ||
      !listEquals(old.notes, notes) ||
      old.maxTime != maxTime ||
      old.bpm != bpm ||
      old.hueNotation != hueNotation ||
      old.color != color ||
      old.lineColor != lineColor ||
      old.textColor != textColor;
}
