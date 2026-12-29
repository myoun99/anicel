import 'package:flutter/gestures.dart'
    show PointerDeviceKind, kSecondaryMouseButton;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/layer_effect.dart'
    show EffectId, EffectKind;
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/models/track_transform_lane_carrier.dart';
import 'package:anicel/src/models/working_panel.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/panels/effects_panel.dart' show EffectsPanel;
import 'package:anicel/src/ui/theme/app_theme.dart';

import '../../helpers/named_finders.dart';
import '../../helpers/rail_group_button.dart';
import 'package:anicel/src/ui/timeline/effect_lane_policy.dart'
    show effectGroupLaneId;
import 'package:anicel/src/ui/timeline/se_name_tag_lane_policy.dart'
    show seNameTagGroupLaneId;
import 'package:anicel/src/ui/timeline/timeline_lane_rows.dart'
    show TimelineLaneControlsRow;
import 'package:anicel/src/ui/timeline/timeline_row_selection_bands.dart'
    show TimelineRowSelectionBands;

/// 🗣️I-199 (유저 2026-12-09): an AE-like effects panel whose fx are the
/// timeline's — the same members, the same operation. -Q1: 「같은 행을
/// 세로로 넓게 — 패널은 「다른 자리」일 뿐」.
void main() {
  Finder key(String keyValue) => find.byKey(ValueKey<String>(keyValue));

  Future<void> pressFound(WidgetTester tester, Finder found) async {
    final target = found.first;
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  /// The app, wide enough for its rails, and its session.
  Future<EditorSessionManager> pumpTheApp(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(1600, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(theme: buildAppTheme(), home: const HomePage()),
    );
    await tester.pumpAndSettle();
    return tester.widget<EditorWorkspace>(find.byType(EditorWorkspace)).session;
  }

  /// The effects tab, in the rail group it ships in.
  Future<void> openThePanel(WidgetTester tester) async {
    await tester.tap(railGroupButton('rail-L4'));
    await tester.pumpAndSettle();
    await pressFound(tester, key('panel-tab-${EditorWorkspace.effectsTabId}'));
  }

  /// The lane ids of the label rows keyed under [prefix], top to bottom.
  List<String> laneIdsDown(WidgetTester tester, String prefix) {
    final rows = <({double top, String laneId})>[];
    for (final element in find
        .byWidgetPredicate((widget) {
          final key = widget.key;
          return key is ValueKey<String> && key.value.startsWith(prefix);
        })
        .evaluate()) {
      final key = (element.widget.key! as ValueKey<String>).value;
      final box = element.renderObject! as RenderBox;
      rows.add((
        top: box.localToGlobal(Offset.zero).dy,
        laneId: key.substring(prefix.length),
      ));
    }
    rows.sort((a, b) => a.top.compareTo(b.top));
    return [for (final row in rows) row.laneId];
  }

  /// The label row the panel built for [laneId] of [row].
  TimelineLaneControlsRow labelOf(
    WidgetTester tester,
    String row,
    String laneId,
  ) => tester.widget<TimelineLaneControlsRow>(
    find
        .ancestor(
          of: find.byKey(ValueKey<String>('effects-lane-label-$row-$laneId')),
          matching: find.byType(TimelineLaneControlsRow),
        )
        .first,
  );

  testWidgets('the effects panel lists the held row\'s fx rows — the '
      'timeline\'s own, in its order — and a twirl or a switch pressed there '
      'is the timeline\'s', (tester) async {
    final session = await pumpTheApp(tester);
    final layer = session.activeLayer!.id.value;
    await openThePanel(tester);

    // The panel's Fx is the bar's: its menu adds to the held row.
    await pressFound(tester, key('effects-panel-fx-button'));
    // I-224-Q1: the blur is two levels down — 映像 ▸ ブラー＆シャープ ▸.
    await pressFound(tester, key('fx-of-picture'));
    await pressFound(tester, key('fx-category-blurAndSharpen'));
    await pressFound(tester, key('add-effect-blur'));
    expect(session.activeLayer!.effects, hasLength(1));

    String panelPrefix() => 'effects-lane-label-$layer-';
    String timelinePrefix() => 'timeline-lane-label-$layer-';
    final panel = laneIdsDown(tester, panelPrefix());
    expect(
      panel,
      containsAll(<String>['transform-group']),
      reason: 'the row\'s Transform, as the rail opens it',
    );
    final fxHeader = panel.firstWhere((laneId) => laneId.startsWith('fx'));
    expect(
      labelOf(tester, layer, fxHeader).frameCursor,
      same(session.playheadCursors.cutFrame),
      reason: 'a cut\'s row reads the cut\'s own frames',
    );
    expect(
      panel,
      laneIdsDown(tester, timelinePrefix()),
      reason: '「같은 행」 — the rows the timeline opens under the row, in '
          'its order',
    );

    // A twirl pressed in the panel folds the group — an effect added opens
    // its own — on the timeline too.
    await pressFound(
      tester,
      find.named('effects-lane-group-toggle-$layer-$fxHeader'),
    );
    final folded = laneIdsDown(tester, panelPrefix());
    expect(folded.length, lessThan(panel.length),
        reason: 'the group\'s members leave from under its header');
    expect(folded, laneIdsDown(tester, timelinePrefix()));

    // And its switch is the effect's.
    await pressFound(
      tester,
      find.named('effects-lane-group-fx-$layer-$fxHeader'),
    );
    expect(session.activeLayer!.effects.single.enabled, isFalse);
  });
  testWidgets('in the conte, on the V row, its Fx adds to the V row\'s chain '
      'and the panel lists the V row\'s fx rows — the conte\'s, so a twirl '
      'and a switch there are the V row\'s', (tester) async {
    final session = await pumpTheApp(tester);
    final track = session.selectedTrackId;
    // Open while the timeline is worked in: the panel follows the move.
    await openThePanel(tester);
    session.standOnRow(
      TrackRowAddress(track),
      panel: WorkingPanel.storyboard,
    );
    await tester.pumpAndSettle();

    await pressFound(tester, key('effects-panel-fx-button'));
    // I-224-Q1: the blur is two levels down — 映像 ▸ ブラー＆シャープ ▸.
    await pressFound(tester, key('fx-of-picture'));
    await pressFound(tester, key('fx-category-blurAndSharpen'));
    await pressFound(tester, key('add-effect-blur'));
    final chain = session.trackById(track)!.effects;
    expect(chain, hasLength(1), reason: 'the add is the V row\'s');
    expect(session.activeLayer!.effects, isEmpty);

    final carrier = trackTransformLaneCarrierId(track).value;
    final header = effectGroupLaneId(chain.single.id);
    final prefix = 'effects-lane-label-$carrier-';
    final open = laneIdsDown(tester, prefix);
    expect(open.first, header, reason: 'its fx header heads the rows');
    expect(
      labelOf(tester, carrier, header).frameCursor,
      same(session.playheadCursors.trackFrame),
      reason: 'a V row\'s chain is keyed on the track\'s frames (R4b)',
    );
    expect(
      find.named('effects-lane-group-rasterize-$carrier-$header'),
      findsNothing,
      reason: 'as the conte\'s V row: a track\'s chain bakes into no cel',
    );

    await pressFound(
      tester,
      find.named('effects-lane-group-toggle-$carrier-$header'),
    );
    // The V row's other fx, its burn-in, stands under it (I-234).
    expect(laneIdsDown(tester, prefix), [header, seNameTagGroupLaneId]);
    expect(
      session.trackById(track)!.expandedLaneGroups,
      isNot(contains(header)),
      reason: 'the twirl is the V row\'s own',
    );

    await pressFound(
      tester,
      find.named('effects-lane-group-fx-$carrier-$header'),
    );
    expect(session.trackById(track)!.effects.single.enabled, isFalse);

    // Pressing its label stands on the lane where the conte stands — the
    // panel worked in stays the conte.
    await pressFound(
      tester,
      key('effects-lane-stand-cell-$carrier-$header'),
    );
    expect(session.workingPanel, WorkingPanel.storyboard);
    expect(
      session.storyboardStandingRow,
      LaneRowAddress(trackTransformLaneCarrierId(track), header),
    );
  });

  /// Three blurs on the held row, folded, and the panel open on them; their
  /// header rows, top to bottom.
  Future<List<LaneRowAddress>> threeBlursShown(
    WidgetTester tester,
    EditorSessionManager session,
  ) async {
    final layer = session.activeLayer!.id;
    for (var count = 0; count < 3; count += 1) {
      session.effectsAndFx.addEffectToActiveLayer(EffectKind.blur);
    }
    await openThePanel(tester);
    final prefix = 'effects-lane-label-$layer-';
    for (final effect in session.activeLayer!.effects) {
      final header = effectGroupLaneId(effect.id);
      final rows = laneIdsDown(tester, prefix);
      final next = rows.indexOf(header) + 1;
      if (next < rows.length && !rows[next].startsWith('fx-group')) {
        await pressFound(
          tester,
          find.named('effects-lane-group-toggle-$layer-$header'),
        );
      }
    }
    return [
      for (final laneId in laneIdsDown(tester, prefix))
        if (laneId.startsWith('fx-group')) LaneRowAddress(layer, laneId),
    ];
  }

  Offset nameOf(WidgetTester tester, LaneRowAddress row) => tester.getCenter(
    key('effects-lane-stand-cell-${row.layerId}-${row.laneId}'),
  );

  Future<TestGesture> dragOver(
    WidgetTester tester,
    LaneRowAddress from,
    Offset to,
  ) async {
    final start = nameOf(tester, from);
    final hand = await tester.startGesture(
      start,
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump(const Duration(milliseconds: 16));
    for (var step = 1; step <= 4; step += 1) {
      await hand.moveTo(Offset.lerp(start, to, step / 4)!);
      await tester.pump(const Duration(milliseconds: 16));
    }
    return hand;
  }

  testWidgets('🎯a drag over the panel\'s rows chooses them, and a drag begun '
      'inside carries them all — the rails\' own', (tester) async {
    final session = await pumpTheApp(tester);
    final headers = await threeBlursShown(tester, session);
    expect(headers, hasLength(3), reason: '⛔premise');
    List<String> chain() => laneIdsDown(
      tester,
      'effects-lane-label-${session.activeLayer!.id}-',
    ).where((laneId) => laneId.startsWith('fx-group')).toList();

    final sweep = await dragOver(tester, headers[0], nameOf(tester, headers[1]));
    await sweep.up();
    await tester.pumpAndSettle();
    expect(session.rowSelection.value, headers.take(2));
    final band = find.descendant(
      of: find.descendant(
        of: find.byType(EffectsPanel),
        matching: find.byType(TimelineRowSelectionBands),
      ),
      matching: find.byType(DecoratedBox),
    );
    expect(band, findsOneWidget, reason: 'one shape round the two');
    expect(
      tester.getRect(band).bottom,
      moreOrLessEquals(
        tester
            .getRect(
              key(
                'effects-lane-stand-cell-'
                '${headers[1].layerId}-${headers[1].laneId}',
              ),
            )
            .bottom,
        epsilon: 1.5,
      ),
      reason: 'it ends where the second row does',
    );

    final last = nameOf(tester, headers[2]);
    final carry = await dragOver(tester, headers[1], last + const Offset(0, 9));
    expect(session.layerRowDragVerbs.inFlight.value!.legal, isTrue);
    await carry.up();
    await tester.pumpAndSettle();
    expect(chain(), [headers[2].laneId, headers[0].laneId, headers[1].laneId]);
  });

  testWidgets('🎯an effect dragged onto a folder\'s row goes into it, the row '
      'lit and saying so; dragged past its last row, out again', (tester) async {
    final session = await pumpTheApp(tester);
    final headers = await threeBlursShown(tester, session);
    session.rowSelectionVerbs.rowSelection.value = [headers[0]];
    session.laneVerbs.addEffectFolder();
    session.rowSelectionVerbs.rowSelection.value = [headers[2]];
    await tester.pumpAndSettle();
    List<EffectId?> folders() => [
      for (final effect in session.activeLayer!.effects) effect.folderId,
    ];
    final folder = session.activeLayer!.effects.first;
    expect(folders(), [null, folder.id, null, null], reason: '⛔premise');
    final folderRow = LaneRowAddress(
      headers[0].layerId,
      effectGroupLaneId(folder.id),
    );
    final lit = find.descendant(
      of: find.byType(EffectsPanel),
      matching: key('timeline-row-swallow-${folder.id.value}'),
    );

    final into = await dragOver(tester, headers[2], nameOf(tester, folderRow));
    expect(lit, findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(EffectsPanel),
        matching: find.byWidgetPredicate(
          (widget) => switch (widget.key) {
            ValueKey<String>(:final value) => value.startsWith(
              'timeline-row-swallow-',
            ),
            _ => false,
          },
        ),
      ),
      findsOneWidget,
      reason: 'that row alone',
    );
    expect(
      session.layerRowDragVerbs.inFlight.value!.joinLabel,
      contains(folder.name),
    );
    await into.up();
    await tester.pumpAndSettle();
    expect(lit, findsNothing);
    expect(folders(), [null, folder.id, folder.id, null]);
    expect(
      effectGroupLaneId(session.activeLayer!.effects[1].id),
      headers[2].laneId,
      reason: 'first of what it holds',
    );

    session.undo();
    await tester.pumpAndSettle();
    expect(folders(), [null, folder.id, null, null], reason: 'one undo');

    session.rowSelectionVerbs.rowSelection.value = [headers[0]];
    await tester.pumpAndSettle();
    final out = await dragOver(
      tester,
      headers[0],
      nameOf(tester, headers[1]) - const Offset(0, 9),
    );
    await out.up();
    await tester.pumpAndSettle();
    expect(folders(), everyElement(isNull));
  });

  testWidgets('a right press on the panel\'s row opens the row\'s menu, the '
      'row its subject', (tester) async {
    final session = await pumpTheApp(tester);
    final headers = await threeBlursShown(tester, session);

    await tester.tapAt(
      nameOf(tester, headers[1]),
      buttons: kSecondaryMouseButton,
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
    expect(session.rowSelection.value, [headers[1]]);
  });

  testWidgets('a switch pressed on a chosen row turns every chosen effect',
      (tester) async {
    final session = await pumpTheApp(tester);
    final headers = await threeBlursShown(tester, session);
    session.rowSelectionVerbs.rowSelection.value = headers.take(2).toList();
    await tester.pumpAndSettle();
    List<bool> on() => [
      for (final header in headers)
        session.laneVerbs.isLaneGroupOn(header.layerId, header.laneId)!,
    ];

    Finder switchOf(LaneRowAddress row) =>
        find.named('effects-lane-group-fx-${row.layerId}-${row.laneId}');
    await pressFound(tester, switchOf(headers[1]));
    expect(on(), [false, false, true]);
    session.undo();
    await tester.pumpAndSettle();
    expect(on(), [true, true, true], reason: 'one undo');

    await pressFound(tester, switchOf(headers[2]));
    expect(on(), [true, true, false], reason: 'pressed outside, it alone');
  });
}
