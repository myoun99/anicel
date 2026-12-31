import 'package:flutter/foundation.dart' show setEquals;
import 'package:flutter/widgets.dart';

import '../../models/working_panel.dart';

/// Which frame panel's the shared verbs open over the canvas are
/// (`SharedCommandPill`), null while they are shut — the workspace's to keep,
/// with its layout; the 「편집」 button on a panel's bar turns them.
///
/// 🗣️F-770 (유저 2027-01-01): 「콘티패널이랑 타임라인패널이랑 다른곳에 동시에
/// 존재할때, 편집버튼누르면 둘다 열리는데 그게아니라 한쪽만 열리게하고」 — one
/// panel's at a time, the one pressed last. ↩️It said open or shut, and each
/// panel in front showed its own.
class SharedPillScope extends InheritedWidget {
  const SharedPillScope({
    super.key,
    required this.openOn,
    required this.inFront,
    required super.child,
  });

  final ValueNotifier<WorkingPanel?> openOn;

  /// The frame panels in front.
  final Set<WorkingPanel> inFront;

  /// Null on a bar with no workspace round it.
  static SharedPillScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SharedPillScope>();

  /// The panel in front whose verbs show: the one they were opened on, or the
  /// other while that one is behind (유저 2026-12-24, I-228: 「열면 항상
  /// 열려있도록. 해당버튼 다시눌러서 닫지않는이상」).
  static WorkingPanel? shownOn(
    WorkingPanel? openOn,
    Set<WorkingPanel> inFront,
  ) => openOn == null || inFront.contains(openOn)
      ? openOn
      : inFront.firstOrNull;

  bool showsOn(WorkingPanel panel) => shownOn(openOn.value, inFront) == panel;

  /// The button of [panel] pressed: its verbs shown, or put away.
  void turn(WorkingPanel panel) =>
      openOn.value = showsOn(panel) ? null : panel;

  @override
  bool updateShouldNotify(SharedPillScope oldWidget) =>
      !identical(oldWidget.openOn, openOn) ||
      !setEquals(oldWidget.inFront, inFront);
}
