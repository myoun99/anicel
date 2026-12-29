import 'dart:async' show unawaited;

import 'package:flutter/material.dart';

import '../../models/layer.dart';
import '../../models/value_motion.dart';
import '../dialogs/motion_preset_window.dart';
import '../editor_session_manager.dart';
import '../session/tab_rail_wiring.dart' show TabRailWiring;
import '../text/app_strings.dart' show AppText;
import '../widgets/panel_flyout.dart';
import 'lane_motion.dart';
import 'lane_motion_letter.dart' show laneMotionWord;
import 'number_lane.dart' show expressionLaneId;
import 'property_lane_model.dart';

/// The letters of a panel's lanes wired to [session], a text's row opened on
/// its [rail] — the timeline's and the conte's.
LaneMotionHooks sessionLaneMotionHooks(
  EditorSessionManager session,
  TabRailWiring rail,
) {
  final menu = _LaneMotionMenu(session, rail);
  return (nameOf: menu.nameOf, entries: menu.entries);
}

final class _LaneMotionMenu {
  const _LaneMotionMenu(this.session, this.rail);

  final EditorSessionManager session;
  final TabRailWiring rail;

  /// The name of the row it follows, or of the kept way of moving it wears.
  ({Listenable changes, String Function() name})? nameOf(
    Layer layer,
    PropertyLaneRow lane,
  ) => switch (laneValueMotion(lane)) {
    ValueMotion.follow => (
      changes: session,
      name: () => _followed(layer, lane) ?? '',
    ),
    ValueMotion.written => (
      changes: session.motionPresets,
      name: () {
        final said = session.laneMotions.wordsOf(layer.id, lane.laneId);
        return session.motionPresets.presets
                .where((preset) => preset.isWornBy(said))
                .firstOrNull
                ?.name ??
            '';
      },
    ),
    _ => null,
  };

  String? _followed(Layer layer, PropertyLaneRow lane) {
    final row = lane.motion?.expression?.expression?.follows.firstOrNull;
    return row == null ? null : session.laneMotions.labelOf(layer.id, row);
  }

  /// THE LETTER'S LIST: what the app has of its own, what a person kept, and
  /// the text of all of them.
  ///
  /// 🗣️유저 2026-12-29 「A 전부.」, of the mock: 「처음부터 있는 것도, 이름을
  /// 붙여 저장한 것도 같은 자리에서 고릅니다」.
  List<PanelFlyoutEntry> entries(
    BuildContext context,
    Layer layer,
    PropertyLaneRow lane,
  ) {
    final motions = session.laneMotions;
    final now = laneValueMotion(lane);
    final texted = expressionLaneId(lane.laneId);
    final textKey = laneGroupKey(layer.id, texted);
    final textShows = rail.expandedLaneGroupKeys.contains(textKey);
    void showText() {
      if (!textShows) {
        rail.toggleLaneGroup(textKey);
      }
    }

    final kept = _kept(layer, lane, onRefused: showText);
    PanelFlyoutItem own(ValueMotion motion) => PanelFlyoutItem(
      keyValue: 'lane-motion-${motion.name}',
      label: laneMotionWord(motion),
      glyph: _letter(motion),
      selected: now == motion,
      onSelected: () => motions.goBy(
        layer.id,
        lane.laneId,
        motion == ValueMotion.hold ? null : motion.text,
        description: 'Set how a value goes on',
      ),
    );

    return [
      for (final motion in const [
        ValueMotion.hold,
        ValueMotion.repeat,
        ValueMotion.pingPong,
        ValueMotion.goOn,
      ])
        own(motion),
      const PanelFlyoutDivider(),
      own(ValueMotion.wiggle),
      _follows(layer, lane, now),
      const PanelFlyoutDivider(),
      ...kept,
      if (kept.isNotEmpty) const PanelFlyoutDivider(),
      PanelFlyoutItem(
        keyValue: 'lane-motion-text',
        label: AppText.strings.tlMotionShowExpression,
        checked: textShows,
        onSelected: () => rail.toggleLaneGroup(textKey),
      ),
      _presets(context, layer, lane),
    ];
  }

  /// The way to the window the kept ways are changed in, over what [lane]
  /// goes by now.
  PanelFlyoutItem _presets(
    BuildContext context,
    Layer layer,
    PropertyLaneRow lane,
  ) => PanelFlyoutItem(
    keyValue: 'lane-motion-presets',
    label: AppText.strings.tlMotionPresetsOpen,
    icon: Icons.settings_outlined,
    onSelected: () => unawaited(
      showMotionPresetWindow(
        context,
        presets: session.motionPresets,
        text: lane.motion?.expression == null
            ? null
            : session.laneMotions.wordsOf(layer.id, lane.laneId),
      ),
    ),
  );

  /// The ways a person kept: one that cannot be taken here says why, in the
  /// lane's text ([onRefused] shows it).
  List<PanelFlyoutItem> _kept(
    Layer layer,
    PropertyLaneRow lane, {
    required VoidCallback onRefused,
  }) {
    final motions = session.laneMotions;
    final written = laneValueMotion(lane) == ValueMotion.written;
    final words = motions.wordsOf(layer.id, lane.laneId);
    return [
      for (final preset in session.motionPresets.presets)
        PanelFlyoutItem(
          keyValue: 'lane-motion-kept-${preset.id}',
          label: preset.name,
          glyph: _letter(ValueMotion.written),
          selected: written && preset.isWornBy(words),
          onSelected: () {
            if (!motions.write(
              layer.id,
              lane.laneId,
              preset.text,
              description: 'Set how a value goes on',
            )) {
              onRefused();
            }
          },
        ),
    ];
  }

  PanelFlyoutItem _follows(
    Layer layer,
    PropertyLaneRow lane,
    ValueMotion now,
  ) {
    final motions = session.laneMotions;
    final rows = motions.followable(layer.id, lane.laneId);
    final followed = now == ValueMotion.follow
        ? lane.motion?.expression?.expression?.follows.first
        : null;
    return PanelFlyoutItem(
      keyValue: 'lane-motion-follow',
      label: AppText.strings.tlMotionFollow,
      glyph: _letter(ValueMotion.follow),
      selected: followed != null,
      enabled: rows.isNotEmpty,
      submenuBuilder: () => [
        for (final (:of, rows: ofIt) in rows) ...[
          PanelFlyoutHeader(of),
          for (final (:name, :label) in ofIt)
            PanelFlyoutItem(
              keyValue: 'lane-motion-follow-$name',
              label: label,
              selected: name == followed,
              onSelected: () => motions.goBy(
                layer.id,
                lane.laneId,
                ValueMotion.following(name),
                description: 'Set how a value goes on',
              ),
            ),
        ],
      ],
    );
  }

  static Widget _letter(ValueMotion motion) => Text(
    motion.letter,
    textAlign: TextAlign.center,
    style: const TextStyle(
      fontSize: 12,
      height: 1,
      fontWeight: FontWeight.w700,
    ),
  );
}
