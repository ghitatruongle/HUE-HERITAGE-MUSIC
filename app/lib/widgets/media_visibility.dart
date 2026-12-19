import 'package:flutter/widgets.dart';

class MediaVisibility extends InheritedWidget {
  const MediaVisibility({super.key, required this.active, required super.child});

  final bool active;

  static bool of(BuildContext context) =>
      (context.dependOnInheritedWidgetOfExactType<MediaVisibility>()?.active ?? true) &&
      TickerMode.valuesOf(context).enabled;

  @override
  bool updateShouldNotify(MediaVisibility oldWidget) => active != oldWidget.active;
}
