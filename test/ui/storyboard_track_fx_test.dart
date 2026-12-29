import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_frame_rate.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_burn_in.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/storyboard_panel.dart';
import 'package:anicel/src/ui/text/app_strings.dart' show AppText;
import 'package:anicel/src/ui/timeline/layer_row_drag.dart'
    show TimelineRowDragHooks;
import 'package:anicel/src/ui/timeline/se_name_tag_lane_policy.dart'
    show seNameTagGroupLaneId;
import 'package:anicel/src/ui/timeline/timeline_beat_lines.dart'
    show TimelineGridSheetPainter, timelineLaneGround;

import '../helpers/named_finders.dart';
import '../helpers/storyboard_twirls.dart';

/// The V row's fx chain ON SCREEN: its lane rows show up under the Transform
/// group, and grabbing a group header re-orders the chain — the layer rail's
/// gesture, one level up (user 2026-08-08).

const _track = TrackId('fx-track');
const _above = TrackId('fx-above');
const _cut = CutId('fx-cut');

LayerEffect _effect(String id, EffectKind kind) =>
    LayerEffect.defaults(id: EffectId(id), kind: kind);

Project _project(
  List<LayerEffect> effects, {
  List<LayerEffect>? above,
}) => Project(
  id: const ProjectId('fx-project'),
  name: 'Project',
  createdAt: DateTime.utc(2026, 8, 8),
  tracks: [
    if (above != null)
      Track(id: _above, name: 'Above', effects: above, cuts: const []),
    Track(
      id: _track,
      name: 'Video',
      effects: effects,
      cuts: [
        Cut(
          id: _cut,
          name: '1',
          duration: 12,
          canvasSize: const CanvasSize(width: 1280, height: 720),
          layers: [
            Layer(id: const LayerId('layer-1'), name: 'A', frames: const []),
          ],
        ),
      ],
    ),
  ],
);

/// The panel with the SESSION's own drag hooks and twirls — the host's
/// wiring, so the gesture runs the real command path.
Future<EditorSessionManager> _pumpPanel(
  WidgetTester tester,
  List<LayerEffect> effects, {
  List<LayerEffect>? above,
}) async {
  final session = EditorSessionManager(
    initialProject: _project(effects, above: above),
  );
  await tester.binding.setSurfaceSize(const Size(1200, 800));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: withStoryboardTwirls(
          session,
          (twirls) => StoryboardPanel(
            project: session.repository.requireProject(),
            stoodCut: ValueNotifier<CutId?>(_cut),
            pixelsPerFrame: 12,
            projectFrameRate: ProjectFrameRate.fps24,
            audioPeaksFor: (_) => null,
            expandedLaneLayerIds: twirls.expandedLaneLayerIds,
            onToggleLayerLanes: twirls.onToggleLayerLanes,
            expandedLaneGroupKeys: twirls.expandedLaneGroupKeys,
            onToggleLaneGroupKey: twirls.onToggleLaneGroupKey,
            layerLanesOpenOf: twirls.layerLanesOpenOf,
            poseDisplaySize: const CanvasSize(width: 640, height: 360),
            onToggleLaneGroupEnabled: (layer, lane) =>
                session.laneVerbs.toggleLaneGroupEnabled(
                  layer.id,
                  lane.laneId,
                  description: 'Toggle effect',
                ),
            rowDragHooks: TimelineRowDragHooks(
              drag: session.layerRowDragVerbs.inFlight,
              onBegin: session.layerRowDragVerbs.beginLayerRowDrag,
              onUpdate: session.layerRowDragVerbs.updateLayerRowDrag,
              onRowTarget: session.layerRowDragVerbs.updateLayerRowDropOnRow,
              onEffectUpdate: session.layerRowDragVerbs.updateEffectRowDrag,
              onEnd: session.layerRowDragVerbs.endLayerRowDrag,
              onCancel: session.layerRowDragVerbs.cancelLayerRowDrag,
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  for (final track in [if (above != null) _above, _track]) {
    await tester.tap(find.named('storyboard-track-lane-toggle-$track'));
    await tester.pumpAndSettle();
  }
  return session;
}

List<EffectKind> _chain(EditorSessionManager session) => [
  for (final effect in session.repository.requireProject().tracks.single.effects)
    effect.kind,
];

Finder _fxHeaderLabel(String effectId, {TrackId on = _track}) => find.byKey(
  ValueKey<String>(
    'storyboard-lane-label-v-track:${on.value}-fx-group:$effectId',
  ),
);

void main() {
  testWidgets('the V row shows one lane row per effect, label and strip', (
    tester,
  ) async {
    await _pumpPanel(tester, [
      _effect('fx-a', EffectKind.blur),
      _effect('fx-b', EffectKind.hueSaturation),
    ]);

    expect(_fxHeaderLabel('fx-a'), findsOneWidget);
    expect(_fxHeaderLabel('fx-b'), findsOneWidget);
    // The two columns are built from the SAME lane list, so the strip row
    // exists for every label row (their heights must stay in lockstep).
    expect(
      find.byKey(
        const ValueKey<String>('storyboard-track-lane-row-0-fx-group:fx-a'),
      ),
      findsOneWidget,
    );
    expect(
      find.byKey(
        const ValueKey<String>('storyboard-track-lane-row-0-fx-group:fx-b'),
      ),
      findsOneWidget,
    );
    // LOCKSTEP: the rail and the strips share no scaffolding, so the only
    // thing keeping them aligned is that both are built from that one list.
    // The row-to-row step must be the same in each column.
    double stepOf(Finder a, Finder b) =>
        tester.getTopLeft(b).dy - tester.getTopLeft(a).dy;
    final labelStep = stepOf(_fxHeaderLabel('fx-a'), _fxHeaderLabel('fx-b'));
    final stripStep = stepOf(
      find.byKey(
        const ValueKey<String>('storyboard-track-lane-row-0-fx-group:fx-a'),
      ),
      find.byKey(
        const ValueKey<String>('storyboard-track-lane-row-0-fx-group:fx-b'),
      ),
    );
    expect(labelStep, 26);
    expect(stripStep, labelStep);
  });

  // 🗣️I-234 (유저 2026-12-21: 「콘티패널의 컷 행 고정fx로서」).
  testWidgets('a V row with no effect twirls down to its burn-in, label and '
      'strip — and the switch on its header turns it on', (tester) async {
    final session = await _pumpPanel(tester, const []);
    const row = 'v-track:fx-track-$seNameTagGroupLaneId';
    expect(
      find.byKey(const ValueKey<String>('storyboard-lane-label-$row')),
      findsOneWidget,
    );
    expect(find.text(AppText.strings.tlBurnInGroup), findsOneWidget);
    expect(
      find.byKey(
        const ValueKey<String>(
          'storyboard-track-lane-row-0-$seNameTagGroupLaneId',
        ),
      ),
      findsOneWidget,
    );
    TrackBurnIn burnIn() =>
        session.repository.requireProject().tracks.single.burnIn;
    expect(burnIn().enabled, isFalse);

    await tester.tap(find.named('storyboard-lane-group-fx-$row'));
    await tester.pumpAndSettle();
    expect(burnIn().enabled, isTrue);
  });

  /// I-44: the lane band paints no ground of its own any more — the one grid
  /// sheet under the strips does, off the rail's own row table, so a lane
  /// row stands on the lane ground and the V row beside it on the panel's.
  testWidgets('I-44: the V row\'s fx lanes stand on the lane ground the one '
      'sheet paints', (tester) async {
    await _pumpPanel(tester, [_effect('fx-a', EffectKind.blur)]);

    final sheet =
        tester
                .widget<CustomPaint>(
                  find.descendant(
                    of: find.byKey(
                      const ValueKey<String>('storyboard-grid-sheet'),
                    ),
                    matching: find.byType(CustomPaint),
                  ),
                )
                .painter!
            as TimelineGridSheetPainter;
    final top = tester
        .getTopLeft(
          find.byKey(
            const ValueKey<String>('storyboard-timeline-scroll-content'),
          ),
        )
        .dy;
    Color groundAt(Finder row) {
      final at = tester.getTopLeft(row).dy - top;
      var edge = 0.0;
      for (final band in sheet.rows.rows) {
        if ((edge - at).abs() < 0.5) {
          return band.ground!;
        }
        edge += band.extent;
      }
      fail('no sheet row starts where $row does ($at)');
    }

    expect(
      groundAt(
        find.byKey(
          const ValueKey<String>('storyboard-track-lane-row-0-fx-group:fx-a'),
        ),
      ),
      timelineLaneGround(sheet.ground),
    );
    expect(
      groundAt(
        find.byKey(
          ValueKey<String>('storyboard-track-timeline-area-${_track.value}'),
        ),
      ),
      sheet.ground,
    );
  });

  testWidgets('dragging an fx header re-orders the V row\'s chain', (
    tester,
  ) async {
    final session = await _pumpPanel(tester, [
      _effect('fx-a', EffectKind.blur),
      _effect('fx-b', EffectKind.hueSaturation),
    ]);
    expect(_chain(session), [EffectKind.blur, EffectKind.hueSaturation]);

    // One lane row of downward travel takes the first header past the
    // second — the same half-row step the layer rail commits on.
    final header = _fxHeaderLabel('fx-a');
    await tester.ensureVisible(header);
    await tester.pumpAndSettle();
    await tester.drag(header, const Offset(0, 26));
    await tester.pumpAndSettle();

    expect(_chain(session), [EffectKind.hueSaturation, EffectKind.blur]);

    session.undo();
    expect(_chain(session), [EffectKind.blur, EffectKind.hueSaturation]);

    // Drain the prerender scheduler's debounced warming (the established
    // idiom for a test that commits through the session).
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
  });

  // 🗣️유저 2026-12-29, of effects: 「다 기존재료 쓰면 되는것들인데」 — the
  // conte reads the row under the hand as the timeline does.
  testWidgets('🎯an fx header dragged onto another V row\'s chain goes there, '
      'in the gap under the hand', (tester) async {
    final session = await _pumpPanel(
      tester,
      [_effect('fx-a', EffectKind.blur)],
      above: [_effect('fx-b', EffectKind.hueSaturation)],
    );
    List<String> chainOf(TrackId track) => [
      for (final effect in session.trackById(track)!.effects) effect.id.value,
    ];
    final from = tester.getCenter(_fxHeaderLabel('fx-a'));
    final over = tester.getRect(_fxHeaderLabel('fx-b', on: _above));

    for (final (upper, chain) in [
      (true, ['fx-a', 'fx-b']),
      (false, ['fx-b', 'fx-a']),
    ]) {
      final hand = await tester.startGesture(from);
      final to = Offset(from.dx, upper ? over.top + 3 : over.bottom - 3);
      for (var step = 1; step <= 6; step += 1) {
        await hand.moveTo(Offset.lerp(from, to, step / 6)!);
        await tester.pump(const Duration(milliseconds: 16));
      }
      await hand.up();
      await tester.pumpAndSettle();
      expect(chainOf(_above), chain, reason: 'upper half: $upper');
      expect(chainOf(_track), isEmpty);

      session.undo();
      await tester.pumpAndSettle();
      expect(chainOf(_above), ['fx-b'], reason: 'one undo');
      expect(chainOf(_track), ['fx-a']);
    }
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
  });

  testWidgets('a PARAMETER lane is not a handle — twirling one open and '
      'dragging it moves nothing', (tester) async {
    final session = await _pumpPanel(tester, [
      _effect('fx-a', EffectKind.blur),
      _effect('fx-b', EffectKind.hueSaturation),
    ]);
    await tester.tap(
      find.named('storyboard-lane-group-toggle-v-track:fx-track-fx-group:fx-a'),
    );
    await tester.pumpAndSettle();
    final parameter = find.byKey(
      const ValueKey<String>(
        'storyboard-lane-label-v-track:fx-track-fx:fx-a:blurriness',
      ),
    );
    expect(parameter, findsOneWidget);

    await tester.drag(parameter, const Offset(0, 52));
    await tester.pumpAndSettle();

    expect(_chain(session), [EffectKind.blur, EffectKind.hueSaturation]);
  });
}
