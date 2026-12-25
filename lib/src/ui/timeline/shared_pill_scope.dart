import 'package:flutter/widgets.dart';

/// Whether the shared verbs stand open over the canvas (`SharedCommandPill`)
/// — the workspace's to keep, with its layout; the 「편집」 button on either
/// frame panel's bar turns it.
///
/// One answer for both panels: opened, it is open whichever of the two is in
/// front (유저 2026-12-24, I-228: 「열면 항상 열려있도록. 해당버튼 다시눌러서
/// 닫지않는이상」).
class SharedPillScope extends InheritedWidget {
  const SharedPillScope({super.key, required this.open, required super.child});

  final ValueNotifier<bool> open;

  /// Null on a bar with no workspace round it.
  static ValueNotifier<bool>? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SharedPillScope>()?.open;

  @override
  bool updateShouldNotify(SharedPillScope oldWidget) =>
      !identical(oldWidget.open, open);
}
