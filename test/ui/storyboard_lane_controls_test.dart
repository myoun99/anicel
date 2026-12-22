import 'dart:typed_data';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/gestures.dart' show kSecondaryButton;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/audio_clip.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/project_frame_rate.dart';
import 'package:anicel/src/ui/text/vertical_writing_text.dart'
    show VerticalWritingText;
import 'package:anicel/src/ui/timeline/property_lane_model.dart'
    show LaneGroupPress, PropertyLaneEditCallbacks, PropertyLaneRow;
import 'package:anicel/src/ui/timeline/timeline_exposure_comma_drag_policy.dart'
    show TimelineCommaDragCallbacks;
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/models/track_transform_lane_carrier.dart';
import 'package:anicel/src/ui/timeline/effect_lane_policy.dart'
    show effectGroupLaneId;
import 'package:anicel/src/services/audio/audio_peaks_extractor.dart';
import 'package:anicel/src/ui/audio/waveform_painter.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/storyboard_panel.dart';
import 'package:anicel/src/ui/timeline/layer_row_drag.dart'
    show
        LayerRowDragState,
        LayerRowDragSubject,
        LayerRowSubject,
        TimelineRowDragHooks;
import 'package:anicel/src/ui/timeline/timeline_current_row.dart';
import 'package:anicel/src/ui/timeline/timeline_layer_controls_row.dart'
    show TimelineLayerControlsRow;

import '../helpers/app_icon_button_probe.dart';
import '../helpers/named_finders.dart';
import '../helpers/storyboard_twirls.dart';
import 'timeline/timeline_row_chrome_probe.dart';

/// One second at half amplitude → 24 frames at 24 fps.
final _peaks = AudioPeaks(
  bucketsPerSecond: 80,
  peaks: Float32List.fromList(List.filled(80, 0.5)),
);

Layer _seLayer() => Layer(
  id: const LayerId('lane-se'),
  name: 'S1',
  kind: LayerKind.se,
  frames: [Frame(id: const FrameId('lane-f'), duration: 8)],
  timeline: {0: const TimelineExposure.drawing(FrameId('lane-f'), length: 8)},
  audioClips: [
    AudioClip(filePath: 'voice.wav', frameId: const FrameId('lane-f')),
  ],
);

Project _project({
  Cut Function(Cut cut)? mapCut,
  List<Layer>? seLayers,
  List<LayerEffect> trackEffects = const [],
}) {
  var cut = Cut(
    id: const CutId('lane-cut'),
    name: 'Lane Cut',
    duration: 10,
    canvasSize: const CanvasSize(width: 640, height: 360),
    layers: const [],
  );
  if (mapCut != null) {
    cut = mapCut(cut);
  }
  return Project(
    id: const ProjectId('lane-project'),
    name: 'Lanes',
    createdAt: DateTime.utc(2026, 7, 10),
    tracks: [
      Track(
        id: const TrackId('lane-track'),
        name: 'Video',
        cuts: [cut],
        // SE rows are TRACK-owned (global frame axis).
        seLayers: seLayers ?? [_seLayer()],
        effects: trackEffects,
      ),
    ],
  );
}

/// Pumps the panel over a session holding [project], its twirls wired as
/// the workspace wires them ([withStoryboardTwirls]).
Future<void> _pumpPanel(
  WidgetTester tester, {
  required Project project,
  CutId? activeCutId = const CutId('lane-cut'),
  void Function(CutId cutId, int fadeInFrames, int fadeOutFrames)? onSetCutFade,
  ValueChanged<LayerId>? onToggleLayerVisibility,
  ValueChanged<LayerId>? onToggleLayerMute,
  void Function(LayerId layerId, double share)? onLayerTotalVolumeChangeEnd,
  void Function(LayerId layerId, double opacity)? onLayerOpacityChanged,
  StoryboardRowFramePress? onRowFramePress,
  TimelineCommaDragCallbacks? seCommaDrag,
  PropertyLaneEditCallbacks? Function(Track track)? trackLaneEditFor,
  PropertyLaneEditCallbacks? layerLaneEdit,
  ValueListenable<int?>? playheadFrame,
  LayerFxState Function(Track track)? trackFxStateOf,
  ValueChanged<Track>? onToggleTrackFx,
  TimelineCurrentRowHooks? currentRowHooks,
  TimelineRowDragHooks? rowDragHooks,
  LaneGroupPress? onResetLaneGroup,
  LaneGroupPress? onRasterizeLaneGroup,
  void Function(Layer layer, PropertyLaneRow lane)? onToggleLaneGroupEnabled,
}) async {
  final session = EditorSessionManager(initialProject: project);
  addTearDown(session.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: withStoryboardTwirls(
          session,
          (twirls) => StoryboardPanel(
            project: session.repository.requireProject(),
            stoodCut: ValueNotifier<CutId?>(activeCutId),
            onRowFramePress: onRowFramePress,
            pixelsPerFrame: 12,
            projectFrameRate: ProjectFrameRate.fps24,
            audioPeaksFor: (path) => path == 'voice.wav' ? _peaks : null,
            expandedLaneLayerIds: twirls.expandedLaneLayerIds,
            onToggleLayerLanes: twirls.onToggleLayerLanes,
            expandedLaneGroupKeys: twirls.expandedLaneGroupKeys,
            onToggleLaneGroupKey: twirls.onToggleLaneGroupKey,
            layerLanesOpenOf: twirls.layerLanesOpenOf,
            trackLaneEditFor: trackLaneEditFor,
            layerLaneEdit: layerLaneEdit,
            playheadFrame: playheadFrame,
            currentRowHooks: currentRowHooks,
            rowDragHooks: rowDragHooks,
            poseDisplaySize: const CanvasSize(width: 640, height: 360),
            onSetCutFade: onSetCutFade,
            onToggleLayerVisibility: onToggleLayerVisibility,
            onToggleLayerMute: onToggleLayerMute,
            onLayerTotalVolumeChangeEnd: onLayerTotalVolumeChangeEnd,
            onLayerOpacityChanged: onLayerOpacityChanged,
            seCommaDrag: seCommaDrag,
            trackFxStateOf: trackFxStateOf,
            onToggleTrackFx: onToggleTrackFx,
            onResetLaneGroup: onResetLaneGroup,
            onRasterizeLaneGroup: onRasterizeLaneGroup,
            onToggleLaneGroupEnabled: onToggleLaneGroupEnabled,
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// [_project] with a chain of one effect on its track — the V row's lanes,
/// so it draws a twirl: a row with nothing to twirl down draws none, as
/// every row of the timeline's.
Project _projectWithAChain() => _project(
  trackEffects: [
    LayerEffect.defaults(
      id: const EffectId('lane-blur'),
      kind: EffectKind.blur,
    ),
  ],
);

// `_expandVTransform` went with the V row's Transform group: the chevron opens
// the row's fx chain now, and an effect group opens by its own header.

void main() {
  // ㉒ (user, 2026-08-12): 「스토리보드 레전드에 fx 펼치기 버튼이 없다 ⇒
  // 타임라인과 통일」. The rows always twirled; the LEGEND's bulk verb over
  // them was missing, because the shared header only draws that button when
  // a host hands it both verbs — and this host handed it neither.
  testWidgets('the legend twirls every row open and shut, like the '
      'timeline\'s', (tester) async {
    // A track effect gives the V row lanes: the sweep turns the rows that
    // have some, as the timeline's turns its layers' (F-360 — a twirl is the
    // row's, and one with nothing under it is nothing to write).
    await _pumpPanel(tester, project: _projectWithAChain());

    const laneToggle = ValueKey<String>('legend-lanes-toggle');
    const seLane = ValueKey<String>('storyboard-se-lane-row-0-1-sound-group');

    // The V row's own state is read off its chevron: its lanes are its fx
    // chain.
    bool vRowOpen() =>
        tester
            .appIconButton(
              find.named('storyboard-track-lane-toggle-lane-track'),
            )
            .icon ==
        Icons.arrow_drop_down;

    expect(find.byKey(laneToggle), findsOneWidget);
    expect(find.byKey(seLane), findsNothing);
    expect(vRowOpen(), isFalse);

    // ONE tap opens BOTH kinds of row — an S row and the V row. A verb that
    // reached only one of them would look right on whichever row the tester
    // happened to check.
    await tester.tap(find.byKey(laneToggle));
    await tester.pumpAndSettle();
    expect(find.byKey(seLane), findsOneWidget);
    expect(vRowOpen(), isTrue);

    // The same button is the CLOSING verb once anything is open (the icon
    // flips with `anyLanesExpanded`), so a second tap shuts what the first
    // opened rather than toggling each row back to where it started.
    await tester.tap(find.byKey(laneToggle));
    await tester.pumpAndSettle();
    expect(find.byKey(seLane), findsNothing);
    expect(vRowOpen(), isFalse);
  });

  testWidgets('an S row\'s twirl is the timeline row\'s, in the box its type '
      'button stands in', (tester) async {
    await _pumpPanel(tester, project: _project());
    final twirl = find.named('storyboard-lane-toggle-lane-se');
    final typeCell = find.named('storyboard-layer-type-button-lane-se');
    expect(
      find.ancestor(
        of: twirl,
        matching: find.byType(TimelineLayerControlsRow),
      ),
      findsOneWidget,
      reason: 'the S row is the timeline\'s own row (I-89 ①)',
    );
    // ↩️It stood as tall as the row's cells, as this rail's own label's
    // InkWell had: the rail's control box now, as the conte and camera
    // heads beside it stand in.
    expect(
      tester.getSize(twirl).height,
      tester.getSize(typeCell).height,
      reason: 'both stand in the rail\'s control box',
    );
    expect(
      tester.appIconButton(twirl).tooltip,
      isNotEmpty,
      reason: 'the one twirl says what it does, here as on the timeline',
    );
  });

  // F-583 · I-120 round ②: a group header wears the press its host answers
  // — an S row's sound group, which no Rasterize bakes, none at all (its
  // slot empty), and its Reset beside it as asked.
  testWidgets('an S row\'s sound group wears its Reset and no Rasterize, '
      'where the host answers none', (tester) async {
    await _pumpPanel(
      tester,
      project: _project(),
      onResetLaneGroup: (_, _) => (press: () {}),
      onRasterizeLaneGroup: (_, _) => null,
    );
    await tester.tap(find.named('storyboard-lane-toggle-lane-se'));
    await tester.pumpAndSettle();

    expect(
      find.named('storyboard-lane-group-reset-lane-se-sound-group'),
      findsOneWidget,
      reason: '⛔premise: the header stands, and asks its presses',
    );
    expect(
      find.named('storyboard-lane-group-rasterize-lane-se-sound-group'),
      findsNothing,
    );
  });

  // I-199 ②: the V row's group headers press the S rows' own Reset, on
  // the row's lane carrier — which the lane verbs take to its track.
  // ↩️They pressed a reset of the track's own, which read the cut's local
  // playhead on the track's global chain.
  testWidgets('the V row\'s fx header Reset and switch are the S rows\', '
      'pressed on its lane carrier', (tester) async {
    final pressed = <(LayerId, String)>[];
    final switched = <(LayerId, String)>[];
    await _pumpPanel(
      tester,
      project: _projectWithAChain(),
      onResetLaneGroup: (layer, lane) =>
          (press: () => pressed.add((layer.id, lane.laneId))),
      onToggleLaneGroupEnabled: (layer, lane) =>
          switched.add((layer.id, lane.laneId)),
    );
    await tester.tap(
      find.named('storyboard-track-lane-toggle-lane-track'),
    );
    await tester.pumpAndSettle();
    final carrier = trackTransformLaneCarrierId(const TrackId('lane-track'));
    final header = effectGroupLaneId(const EffectId('lane-blur'));

    await tester.tap(
      find.named('storyboard-lane-group-reset-${carrier.value}-$header'),
    );
    await tester.pumpAndSettle();

    expect(pressed, [(carrier, header)]);

    await tester.tap(
      find.named('storyboard-lane-group-fx-${carrier.value}-$header'),
    );
    await tester.pumpAndSettle();

    expect(switched, [(carrier, header)]);
  });

  testWidgets('one open row makes the legend button the CLOSING verb, and '
      'it shuts the rest with it', (tester) async {
    // The mixed state: with a single S row twirled open by hand, the button
    // must not re-toggle row by row — that would open the V row and close
    // the S row in the same tap, which is what a blind sweep does.
    await _pumpPanel(tester, project: _projectWithAChain());

    await tester.tap(
      find.named('storyboard-lane-toggle-lane-se'),
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>('storyboard-se-lane-row-0-1-sound-group')),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const ValueKey<String>('legend-lanes-toggle')));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey<String>('storyboard-se-lane-row-0-1-sound-group')),
      findsNothing,
    );
    expect(
      tester
          .appIconButton(
            find.named('storyboard-track-lane-toggle-lane-track'),
          )
          .icon,
      Icons.arrow_right,
      reason: 'a collapse verb never opens anything',
    );
  });

  testWidgets('the V row\'s chevron opens its fx chain and NO Transform group '
      '— a track row does not own one', (tester) async {
    await _pumpPanel(tester, project: _projectWithAChain());
    await tester.tap(
      find.named('storyboard-track-lane-toggle-lane-track'),
    );
    await tester.pumpAndSettle();

    expect(
      find.named(
        'storyboard-lane-group-toggle-v-track:lane-track-fx-group:lane-blur',
      ),
      findsOneWidget,
      reason: 'its lanes are its fx chain',
    );
    expect(
      find.named(
        'storyboard-lane-group-toggle-v-track:lane-track-transform-group',
      ),
      findsNothing,
    );
    expect(
      find.byKey(
        const ValueKey<String>(
          'storyboard-lane-label-v-track:lane-track-transform-group',
        ),
      ),
      findsNothing,
      reason: 'nor on the rail — the rail ASKS the policy instead of deciding',
    );
  });

  testWidgets('an S row takes the row-order drag — the third surface, and '
      'the track list is what it re-orders', (tester) async {
    final begun = <LayerRowDragSubject>[];
    final updates = <({List<String> rows, int slot})>[];
    final drag = ValueNotifier<LayerRowDragState?>(null);
    addTearDown(drag.dispose);

    await _pumpPanel(
      tester,
      project: _project(
        seLayers: [
          _seLayer(),
          Layer(
            id: const LayerId('lane-se2'),
            name: 'S2',
            kind: LayerKind.se,
            frames: const [],
          ),
        ],
      ),
      onToggleLayerVisibility: (_) {},
      rowDragHooks: TimelineRowDragHooks(
        drag: drag,
        onBegin: begun.add,
        onRowTarget: (_, _, _) {},
        onUpdate: (rows, slot, {pointer}) => updates.add((
          rows: [for (final row in rows) row.id.value],
          slot: slot,
        )),
        onEffectUpdate: (_, _, _) {},
        onEnd: () {},
        onCancel: () {},
      ),
    );

    // The rail lists slots TOP-DOWN, so 'lane-se2' (the higher slot) is the
    // first display row and downward is toward 'lane-se'.
    //
    // ④: the landing is the gap the POINTER is nearest, so WHERE in the row
    // the drag began counts.
    //
    // ⚠️H1 (2026-08-21) MOVED THE GRAB. This used to begin ON THE
    // VISIBILITY BUTTON, and that is refused now — 「버튼쪽 클릭하면
    // 선택범위 작동 안 하도록」. It begins on the row itself instead, which
    // is what a person grabs a row by. Vertically that is the same place
    // the button's centre was, and the drag reads the MAIN axis alone, so
    // the grab fraction and the landing below are unchanged.
    await tester.drag(
      find.byKey(const ValueKey<String>('storyboard-se-label-lane-track-2')),
      const Offset(0, 50),
    );
    await tester.pumpAndSettle();

    expect(begun, [const LayerRowSubject(LayerId('lane-se2'))]);
    expect(updates.last.rows, [
      'lane-se2',
      'lane-se',
    ], reason: 'the display list is the track list reversed');
    expect(
      updates.last.slot,
      2,
      reason: 'one step down clears the row own gap and lands past S1',
    );
  });

  testWidgets('a GAP (no active cut) keeps the SE rail controls up '
      '(UI-R10 #12): track-owned rows never depend on a cut', (tester) async {
    await _pumpPanel(
      tester,
      project: _project(),
      activeCutId: null,
      onToggleLayerVisibility: (_) {},
    );

    expect(
      find.named('storyboard-layer-visibility-lane-se'),
      findsOneWidget,
      reason: 'the SE eye survives the no-cut state',
    );
  });

  testWidgets('the S-row chevron twirls down its 「오디오」 group plus its name '
      'tag, which holds its transform, on the active cut\'s slot layer', (
    tester,
  ) async {
    await _pumpPanel(tester, project: _project());

    expect(
      find.byKey(
        const ValueKey<String>('storyboard-se-lane-row-0-1-sound-group'),
      ),
      findsNothing,
    );

    await tester.tap(
      find.named('storyboard-lane-toggle-lane-se'),
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(
        const ValueKey<String>('storyboard-se-lane-row-0-1-sound-group'),
      ),
      findsOneWidget,
    );
    expect(
      find.byKey(
        const ValueKey<String>('storyboard-lane-label-lane-se-sound-group'),
      ),
      findsOneWidget,
    );
    // F-101: the timeline's own list — the Name Tag group under the
    // 「오디오」 group, collapsed like it, the transform's lanes its members
    // (audio-fx-grows-like-the-pros-Q3 · Q4): no Transform group of its own.
    expect(
      find.byKey(
        const ValueKey<String>('storyboard-lane-label-lane-se-name-tag-group'),
      ),
      findsOneWidget,
    );
    expect(
      find.byKey(
        const ValueKey<String>('storyboard-lane-label-lane-se-transform-group'),
      ),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey<String>('storyboard-se-lane-row-0-1-position')),
      findsNothing,
    );

    await tester.tap(
      find.named('storyboard-lane-group-toggle-lane-se-name-tag-group'),
    );
    await tester.pumpAndSettle();
    for (final laneId in [
      'anchor-point',
      'position',
      'scale',
      'rotation',
      'opacity',
    ]) {
      expect(
        find.byKey(ValueKey<String>('storyboard-lane-label-lane-se-$laneId')),
        findsOneWidget,
      );
      expect(
        find.byKey(ValueKey<String>('storyboard-se-lane-row-0-1-$laneId')),
        findsOneWidget,
      );
    }
  });

  testWidgets('the S-row Transform lanes edit the slot LAYER\'s track '
      'through the shared layer lane hooks', (tester) async {
    final toggles = <(String, String, int)>[];
    await _pumpPanel(
      tester,
      project: _project(),
      layerLaneEdit: PropertyLaneEditCallbacks(
        onToggleKeyAt: (layer, lane, frame) =>
            toggles.add((layer.id.value, lane.laneId, frame)),
      ),
    );

    await tester.tap(
      find.named('storyboard-lane-toggle-lane-se'),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.named('storyboard-lane-group-toggle-lane-se-name-tag-group'),
    );
    await tester.pumpAndSettle();

    await tester.tap(
      find.byKey(
        const ValueKey<String>('storyboard-lane-key-toggle-lane-se-position'),
      ),
    );
    await tester.pumpAndSettle();
    expect(toggles, [('lane-se', 'position', 0)]);
  });

  testWidgets('🚨the S-row lane labels read the GLOBAL playhead — an S row\'s '
      'keys are the track\'s, so its ◆ keys at the frame the track stands on '
      '(F-102)', (tester) async {
    // ↩️They read the ACTIVE cut's local cursor, so in any cut but the first
    // the value showed at the wrong frame and the ◆ keyed there.
    final toggles = <(String, String, int)>[];
    final playhead = ValueNotifier<int?>(7);
    addTearDown(playhead.dispose);
    await _pumpPanel(
      tester,
      project: _project(),
      playheadFrame: playhead,
      layerLaneEdit: PropertyLaneEditCallbacks(
        onToggleKeyAt: (layer, lane, frame) =>
            toggles.add((layer.id.value, lane.laneId, frame)),
      ),
    );

    await tester.tap(
      find.named('storyboard-lane-toggle-lane-se'),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.named('storyboard-lane-group-toggle-lane-se-name-tag-group'),
    );
    await tester.pumpAndSettle();

    await tester.tap(
      find.byKey(
        const ValueKey<String>('storyboard-lane-key-toggle-lane-se-position'),
      ),
    );
    await tester.pumpAndSettle();
    expect(toggles, [('lane-se', 'position', 7)]);
  });

  testWidgets('track groups run in TIMELINE order (R6 B3): the S rows sit '
      'ABOVE the V track, and the section divider caps the group', (
    tester,
  ) async {
    await _pumpPanel(tester, project: _project());

    final seLabelTop = tester
        .getTopLeft(
          find.byKey(
            const ValueKey<String>('storyboard-se-label-lane-track-1'),
          ),
        )
        .dy;
    final vLabelTop = tester
        .getTopLeft(
          find.byKey(
            const ValueKey<String>('storyboard-track-label-row-lane-track'),
          ),
        )
        .dy;
    expect(
      seLabelTop,
      lessThan(vLabelTop),
      reason: 'rail order: S rows above the V track',
    );

    final seRowTop = tester
        .getTopLeft(find.byKey(const ValueKey<String>('storyboard-se-row-0-1')))
        .dy;
    final vRowTop = tester
        .getTopLeft(
          find.byKey(const ValueKey<String>('storyboard-track-row-lane-track')),
        )
        .dy;
    expect(
      seRowTop,
      lessThan(vRowTop),
      reason: 'strip order mirrors the rail: S rows above the V track',
    );

    // UI-R5: the extra 2px section divider is retired (single shared row
    // lines); UI-R7 #2: the group reads from the section ZONES spanning
    // each group's rows (the old gutter bracket, inside the rows).
    expect(
      find.byKey(
        const ValueKey<String>('storyboard-section-divider-rail-lane-track'),
      ),
      findsNothing,
    );
    expect(
      find.byKey(
        const ValueKey<String>('storyboard-section-zone-lane-track-se'),
      ),
      findsOneWidget,
    );
    expect(
      find.byKey(
        const ValueKey<String>('storyboard-section-zone-lane-track-v'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('the S-row waveform-hide eye is retired (UI-R7 #8) — the '
      'waveform always shows, the toggle key is gone', (tester) async {
    await _pumpPanel(tester, project: _project());

    expect(
      find.byKey(const ValueKey<String>('storyboard-audio-clip-lane-se-0-b0')),
      findsOneWidget,
    );
    expect(
      find.byKey(
        const ValueKey<String>('storyboard-se-waveform-toggle-lane-track-1'),
      ),
      findsNothing,
    );
  });

  // I-89 ① ⓕ (2026-10-20): the timeline SE row's own strips. ↩️The row
  // read its sounds on its own, and drew no gain and no fade.
  testWidgets('an S row\'s sound wears its gain, as the timeline row\'s '
      'does', (tester) async {
    await _pumpPanel(
      tester,
      project: _project(
        seLayers: [
          _seLayer().copyWith(
            audioClips: [
              AudioClip(
                filePath: 'voice.wav',
                frameId: const FrameId('lane-f'),
                gain: 0.5,
              ),
            ],
          ),
        ],
      ),
    );
    final strip = find.descendant(
      of: find.byKey(
        const ValueKey<String>('storyboard-audio-clip-lane-se-0-b0'),
      ),
      matching: find.byWidgetPredicate(
        (widget) => widget is CustomPaint && widget.painter is WaveformPainter,
      ),
    );
    final painter =
        tester.widget<CustomPaint>(strip).painter! as WaveformPainter;

    expect(painter.gain, 0.5);
  });

  group('timeline-parity S rows (R4-⑨ 완벽통일)', () {
    testWidgets('the rail carries the ACTIVE cut layer\'s eye/speaker/opacity '
        'and Total with the shared session hooks — the speaker a mute '
        'toggle and the Total written at its release (F-577)', (tester) async {
      final visibilityToggles = <LayerId>[];
      final mutes = <LayerId>[];
      final opacityChanges = <(LayerId, double)>[];
      final totals = <(LayerId, double)>[];
      await _pumpPanel(
        tester,
        project: _project(),
        onToggleLayerVisibility: visibilityToggles.add,
        onToggleLayerMute: mutes.add,
        onLayerTotalVolumeChangeEnd: (layerId, share) =>
            totals.add((layerId, share)),
        onLayerOpacityChanged: (layerId, opacity) =>
            opacityChanges.add((layerId, opacity)),
      );

      await tester.tap(
        find.named('storyboard-layer-visibility-lane-se'),
      );
      await tester.tap(
        find.named('storyboard-layer-mute-lane-se'),
      );
      await tester.drag(
        find.named('storyboard-layer-opacity-lane-se'),
        const Offset(-20, 0),
      );
      await tester.pumpAndSettle();
      final total = await tester.startGesture(
        tester.getCenter(find.named('storyboard-layer-total-volume-lane-se')),
      );
      await total.moveBy(const Offset(-10, 0));
      await total.moveBy(const Offset(-10, 0));
      await tester.pump();
      expect(totals, isEmpty, reason: 'nothing written while it moves');
      await total.up();
      await tester.pumpAndSettle();

      expect(visibilityToggles, [const LayerId('lane-se')]);
      expect(mutes, [const LayerId('lane-se')]);
      expect(opacityChanges, isNotEmpty);
      expect(opacityChanges.last.$1, const LayerId('lane-se'));
      expect(opacityChanges.last.$2, lessThan(1));
      expect(totals, hasLength(1));
      expect(totals.single.$1, const LayerId('lane-se'));
      expect(totals.single.$2, lessThan(1));
    });

    testWidgets('pressing an S row selects the row and the frame under the '
        'pointer — an EMPTY cell included (timeline cell parity)', (
      tester,
    ) async {
      const pixelsPerFrame = 12.0;
      final presses = <(TimelineRowAddress, int)>[];
      await _pumpPanel(
        tester,
        project: _project(),
        onRowFramePress: (row, globalFrame) => presses.add((row, globalFrame)),
      );

      final rowLeft = tester
          .getTopLeft(
            find.byKey(const ValueKey<String>('storyboard-se-row-0-1')),
          )
          .dx;
      final rowCentreY = tester
          .getCenter(
            find.byKey(const ValueKey<String>('storyboard-se-row-0-1')),
          )
          .dy;

      // Frame 2: inside the row's written block.
      await tester.tapAt(Offset(rowLeft + 2.5 * pixelsPerFrame, rowCentreY));
      await tester.pumpAndSettle();
      // Frame 6: past the writing, where the old per-BLOCK tap zones had
      // nothing to answer with.
      await tester.tapAt(Offset(rowLeft + 6.5 * pixelsPerFrame, rowCentreY));
      await tester.pumpAndSettle();

      expect(presses, [
        (const LayerRowAddress(LayerId('lane-se')), 2),
        (const LayerRowAddress(LayerId('lane-se')), 6),
      ]);
    });

    testWidgets('the ACTIVE cut\'s SE blocks carry the timeline comma '
        'grips: an end-edge drag rides the session drag hooks', (tester) async {
      final log = <String>[];
      await _pumpPanel(
        tester,
        project: _project(),
        seCommaDrag: TimelineCommaDragCallbacks(
          onBegin: (layerId, blockStartIndex, edge) {
            log.add('begin $layerId $blockStartIndex ${edge.name}');
            return true;
          },
          onUpdate: (delta) => log.add('update $delta'),
          onEnd: () => log.add('end'),
          onCancel: () => log.add('cancel'),
        ),
      );

      // 12px per frame; the recognizer's slop eats ~20px, so 48px lands a
      // whole-frame delta (same allowance as the XSheet grip tests).
      await tester.dragFrom(
        timelineRowChromeCenter(
          tester,
          'lane-se',
          'block-edge-grip-end-lane-se-0',
          prefix: 'storyboard',
        ),
        const Offset(48, 0),
      );
      await tester.pumpAndSettle();

      expect(log.first, 'begin lane-se 0 end');
      expect(
        log.where((entry) => entry.startsWith('update')),
        isNotEmpty,
        reason: 'the drag must report whole-frame deltas',
      );
      expect(log.last, 'end');
    });
  });

  // ↩️The head carried an EYE and an OPACITY BAR beside the switch, and four
  // pins of them stood in this group: that the eye acted on the active cut,
  // that it hid without wiring, that a GAP kept it normal and a press there
  // a no-op (UI-R13 #2), and that the bar committed once on release. Both
  // left the head on 2026-10-08 (I-73, 유저: 「V행의 불투명도랑 비지블
  // 필요없어보여서 삭제하고싶은데 어때」); that they are gone and their columns
  // still stand is pinned where the whole rail is mounted
  // (storyboard_track_display_test.dart).
  group('V-row display toggle (R9 #21: the fx column is the TRACK\'s)', () {
    testWidgets('the fx switch acts on the TRACK — a row\'s columns describe '
        'the row\'s own subject, and this row is the track\'s', (
      tester,
    ) async {
      final fxToggles = <Track>[];
      await _pumpPanel(
        tester,
        project: _project(),
        trackFxStateOf: (_) => LayerFxState.on,
        onToggleTrackFx: fxToggles.add,
      );

      final fxFinder = find.named('storyboard-track-fx-lane-track');
      expect(fxFinder, findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('storyboard-cut-fx-lane-cut')),
        findsNothing,
        reason:
            'R10 R3 retired the per-cut axis — the track switch is the '
            'film\'s only fx switch',
      );

      await tester.tap(fxFinder);
      await tester.pumpAndSettle();
      expect(fxToggles.single.id.value, 'lane-track');
    });

    testWidgets('a GAP leaves the switch as it is — its subject is the '
        'track, which is always there', (tester) async {
      final fxToggles = <Track>[];
      await _pumpPanel(
        tester,
        project: _project(),
        activeCutId: null, // gap: no cut selected anywhere
        trackFxStateOf: (_) => LayerFxState.on,
        onToggleTrackFx: fxToggles.add,
      );

      await tester.tap(
        find.named('storyboard-track-fx-lane-track'),
      );
      await tester.pumpAndSettle();
      expect(fxToggles.single.id.value, 'lane-track');
    });

    testWidgets('a RIGHT-CLICK on the fx switch opens nothing — R10 R3 took '
        'the context menu off the rails for good', (tester) async {
      await _pumpPanel(
        tester,
        project: _project(),
        trackFxStateOf: (_) => LayerFxState.on,
        onToggleTrackFx: (_) {},
      );

      await tester.tap(
        find.named('storyboard-track-fx-lane-track'),
        buttons: kSecondaryButton,
      );
      await tester.pumpAndSettle();

      expect(find.byType(PopupMenuItem<String>), findsNothing);
    });

    testWidgets('the switch hides without wiring (display-only rail)', (
      tester,
    ) async {
      await _pumpPanel(tester, project: _project());
      expect(
        find.named('storyboard-track-fx-lane-track'),
        findsNothing,
      );
    });
  });

  group('rail layout (R7-④⑤)', () {
    final twoSeRows = [
      _seLayer(),
      Layer(
        id: const LayerId('lane-se-2'),
        name: 'S2',
        kind: LayerKind.se,
        frames: const [],
        timeline: const {},
      ),
    ];

    testWidgets('SE slots count UP from the bottom like the timeline '
        '(top-down S2, S1, V) and the rows stack FLUSH — no inter-row '
        'padding', (tester) async {
      await _pumpPanel(tester, project: _project(seLayers: twoSeRows));

      final s1 = tester.getRect(
        find.byKey(const ValueKey<String>('storyboard-se-label-lane-track-1')),
      );
      final s2 = tester.getRect(
        find.byKey(const ValueKey<String>('storyboard-se-label-lane-track-2')),
      );
      final vRow = tester.getRect(
        find.byKey(
          const ValueKey<String>('storyboard-track-label-row-lane-track'),
        ),
      );
      expect(s2.top, lessThan(s1.top), reason: 'S2 above S1 (bottom-up)');
      expect(s1.top, s2.bottom, reason: 'rows flush: no padding S2 → S1');
      expect(vRow.top, s1.bottom, reason: 'rows flush: no padding S1 → V');

      // The strips column mirrors the rail row for row.
      final s1Strip = tester.getRect(
        find.byKey(const ValueKey<String>('storyboard-se-row-0-1')),
      );
      final s2Strip = tester.getRect(
        find.byKey(const ValueKey<String>('storyboard-se-row-0-2')),
      );
      expect(s2Strip.top, lessThan(s1Strip.top));
      expect(s1Strip.top, s2Strip.bottom);
    });

    testWidgets('sections live INSIDE the rows as run-spanning ZONES '
        '(UI-R7 #2): the SE zone covers S2+S1 as one vertical sub-zone, '
        'the V zone the track row', (tester) async {
      await _pumpPanel(tester, project: _project(seLayers: twoSeRows));

      // The SE zone spans BOTH S rows (S1·S2 read as one section).
      final seZone = tester.getRect(
        find.byKey(
          const ValueKey<String>('storyboard-section-zone-lane-track-se'),
        ),
      );
      final s2 = tester.getRect(
        find.byKey(const ValueKey<String>('storyboard-se-label-lane-track-2')),
      );
      final s1 = tester.getRect(
        find.byKey(const ValueKey<String>('storyboard-se-label-lane-track-1')),
      );
      expect(seZone.top, lessThanOrEqualTo(s2.top + 1));
      expect(seZone.bottom, greaterThanOrEqualTo(s1.bottom - 1));

      final vZone = tester.getRect(
        find.byKey(
          const ValueKey<String>('storyboard-section-zone-lane-track-v'),
        ),
      );
      final vRow = tester.getRect(
        find.byKey(
          const ValueKey<String>('storyboard-track-label-row-lane-track'),
        ),
      );
      expect(vZone.top, lessThanOrEqualTo(vRow.top + 1));
      expect(vZone.bottom, greaterThanOrEqualTo(vRow.bottom - 1));
    });

    // ㉑ (user, 2026-08-12). The WIRED half of the rule: the law itself is
    // covered in timeline_section_test, but only a pumped panel proves the
    // band measures ITS OWN box — a fit computed against the wrong height
    // would pass every pure test and still ship `C⋮`.
    // ↩️The one-row band here was the CAM band, the transition row alone,
    // until the camera row joined it on top (I-73 ④): CAM is two rows now
    // and keeps its word, and the one-row band is the conte row's.
    testWidgets('the one-row conte band shortens ACTION to A, while the '
        'two-row CAM and SE bands beside it keep theirs', (tester) async {
      await _pumpPanel(tester, project: _project(seLayers: twoSeRows));

      String bandText(String keyValue) => tester
          .widget<VerticalWritingText>(
            find.descendant(
              of: find.byKey(ValueKey<String>(keyValue)),
              matching: find.byType(VerticalWritingText),
            ),
          )
          .text;

      expect(bandText('storyboard-section-zone-lane-track-conte'), 'A');
      expect(bandText('storyboard-section-zone-lane-track-camera'), 'CAM');
      expect(bandText('storyboard-section-zone-lane-track-se'), 'SE');

      // The REGION still announces the whole word: shortening is a drawing
      // decision, and a reader that said 'A' would be reading geometry.
      expect(
        find.descendant(
          of: find.byKey(
            const ValueKey<String>('storyboard-section-zone-lane-track-conte'),
          ),
          // The widget, not the semantics tree: `bySemanticsLabel` needs the
          // binding turned on, and what is being asserted here is what the
          // band DECLARES, which is exactly this property.
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is Semantics && widget.properties.label == 'ACTION',
          ),
        ),
        findsOneWidget,
      );
    });
  });
}
