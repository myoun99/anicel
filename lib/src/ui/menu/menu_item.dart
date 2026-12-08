import 'package:flutter/widgets.dart';

import '../text/app_strings.dart';
import '../widgets/panel_flyout.dart';

/// One menu entry. The single funnel every item of the top strip's menus
/// goes through — and of a list one of them lends a window (the import
/// window's 「파일 추가」, I-189) — so the key and the wording are decided in
/// one place.
///
/// A null [onPressed] disables the row, which is how the old menu said
/// the same thing.
PanelFlyoutItem menuItem({
  required String id,
  required String label,
  VoidCallback? onPressed,
  IconData? icon,
  bool? checked,
  List<PanelFlyoutEntry> Function()? submenuBuilder,
  List<String> shortcuts = const [],
  bool resets = false,
}) => PanelFlyoutItem(
  keyValue: 'menu-$id',
  // Every entry localizes HERE, by the id it is already keyed with, with
  // the English staying at the call sites where the strip is authored.
  label: AppText.strings.menuLabel(id, label),
  icon: icon,
  checked: checked,
  resets: resets,
  shortcuts: shortcuts,
  // A row that opens a SECOND level takes no tap of its own, so it has no
  // `onPressed` — and it must still be live (F-146).
  enabled: onPressed != null || submenuBuilder != null,
  onSelected: onPressed,
  submenuBuilder: submenuBuilder,
);
