import 'dart:async';

import 'package:flutter/material.dart';

import '../text/app_strings.dart';
import '../widgets/app_icon_button.dart';
import '../widgets/panel_flyout.dart';

/// The settings glyph: what holds a panel's rarer verbs and views, on its
/// sill and wherever a panel folds what it cannot show (the canvas pill).
///
/// 🗣️I-212-Q2 (유저 2026-12-10): 「⋮(more_vert)」 — every panel's settings
/// and the canvas pill's alike. ↩️The canvas pill wore a gear (`tune`) and
/// the brush library a ⋮ of its own.
const IconData panelSettingsGlyph = Icons.more_vert;

/// What a panel's ⋮ lists, given by the panel that has the verbs (I-212):
/// a panel whose list reads its own state — the rename it starts, the
/// window it opens — attaches it while it stands and lets go as it goes.
/// The ⋮ asks only when pressed, so the sill never waits a frame for the
/// panel to be built.
class PanelSettingsMenu {
  Object? _owner;
  List<PanelFlyoutEntry> Function()? _entries;

  /// [owner]'s list, until [owner] lets go.
  void attach(Object owner, List<PanelFlyoutEntry> Function() entries) {
    _owner = owner;
    _entries = entries;
  }

  /// Lets go of [owner]'s list — not of one attached after it.
  void detach(Object owner) {
    if (identical(_owner, owner)) {
      _owner = null;
      _entries = null;
    }
  }

  /// The list as it stands now; none while no panel holds it.
  List<PanelFlyoutEntry> entries() => _entries?.call() ?? const [];
}

/// A tab's own controls on its group's sill ([EditorPanelTab.sill]):
/// [actions], the ones used often, then the ⋮ that lists [settings] —
/// standing dead while [settingsLive] is false, never gone. A panel with
/// nothing to settle has no ⋮ ([settings] null).
///
/// 🗣️I-212 (유저 2026-12-10): 「패널에서 진짜 버튼 적은데 그거 넣기위해서
/// 한 줄 차지하는게있음 … 설정버튼 안에 넣고, 이런건 문턱에 탭 아이콘의
/// 반대(일반적으로 오른쪽정렬)로」 — the row a panel kept for a few buttons
/// goes, its buttons to the sill or into the ⋮ (I-212-Q1).
class PanelSill extends StatelessWidget {
  const PanelSill({
    super.key,
    required this.keyValue,
    this.actions = const [],
    this.settings,
    this.settingsLive = true,
  });

  /// `<keyValue>-settings` is the ⋮.
  final String keyValue;
  final List<Widget> actions;
  final List<PanelFlyoutEntry> Function()? settings;
  final bool settingsLive;

  @override
  Widget build(BuildContext context) {
    final settings = this.settings;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ...actions,
        if (settings != null)
          PanelSettingsButton(
            keyValue: '$keyValue-settings',
            entries: settingsLive ? settings : null,
          ),
      ],
    );
  }
}

/// The ⋮ on a sill: a press lists [entries] under it. Null stands it dead.
class PanelSettingsButton extends StatelessWidget {
  const PanelSettingsButton({
    super.key,
    required this.keyValue,
    required this.entries,
  });

  final String keyValue;
  final List<PanelFlyoutEntry> Function()? entries;

  @override
  Widget build(BuildContext context) {
    final entries = this.entries;
    // This element wraps the button alone, so its box IS the anchor the
    // flyout measures.
    return Builder(
      builder: (anchor) => AppIconButton(
        keyValue: keyValue,
        tooltip: AppText.strings.panelSettings,
        size: AppIconButtonSize.dense,
        icon: const Icon(panelSettingsGlyph),
        onPressed: entries == null
            ? null
            : () => unawaited(showPanelFlyout(anchor, entries: entries())),
      ),
    );
  }
}
