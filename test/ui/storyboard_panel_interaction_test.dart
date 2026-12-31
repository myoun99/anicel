import 'dart:collection';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart'
    show PointerDeviceKind, kDoubleTapTimeout;
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/attached_mode.dart';
import 'package:anicel/src/models/attached_placement.dart';
import 'package:anicel/src/models/camera_instruction.dart'
    show InstructionEvent;
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/project_frame_rate.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/layer_section_defaults.dart'
    show createTrackSeLayer, seLayerIdForTrack;
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/timeline_coverage.dart'
    show TimelineBlockEdge;
import 'package:anicel/src/models/timeline_frame_range.dart'
    show TimelineFrameRangeSelection;
import 'package:anicel/src/models/timeline_frame_range.dart'
    show TimelineLaneSelection;
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/ui/timeline/timeline_frame_range_gesture.dart'
    show TimelineLaneRangeHooks;
import 'package:anicel/src/ui/timeline/se_name_tag_lane_policy.dart'
    show seNameTagGroupLaneId, seNameTagLaneDisplayOrder;
import 'package:anicel/src/ui/timeline/se_sound_lane_policy.dart'
    show seSoundGroupLaneId;
import 'package:anicel/src/ui/timeline/property_lane_model.dart'
    show laneGroupKey;
import 'package:anicel/src/models/track_frame_range.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/ui/storyboard_cut_thumbnail_store.dart'
    show StoryboardThumbnailResolver;
import 'package:anicel/src/ui/storyboard_panel.dart';
import 'package:anicel/src/ui/timeline/frame_ruler_view.dart';
import 'package:anicel/src/ui/timeline/timeline_double_tap.dart'
    show TimelineDoubleTapGate;
import 'package:anicel/src/ui/theme/app_scroll_behavior.dart';
import 'package:anicel/src/models/storyboard_timeline_layout.dart';
import '../helpers/fixed_thumbnails.dart';
import '../helpers/storyboard_host.dart' show conteZoomShown;
import 'storyboard_conte_row_probe.dart';
import 'storyboard_cut_block_probe.dart';
import 'timeline/timeline_row_chrome_probe.dart';

void main() {
  group('StoryboardPanel cut selection interactions', () {
    testWidgets('tapping an inactive cut calls onCutSelected once', (
      tester,
    ) async {
      final selectedCutIds = <CutId>[];

      await _pumpStoryboardPanel(
        tester,
        _singleTrackProject([
          _cut('cut-a', name: 'Cut A'),
          _cut('cut-b', name: 'Cut B'),
        ]),
        activeCutId: const CutId('cut-a'),
        onCutSelected: selectedCutIds.add,
      );

      await tester.tapAt(cutBlockCenter(tester, 'cut-b'));
      await tester.pumpAndSettle();

      expect(selectedCutIds, [const CutId('cut-b')]);
    });

    testWidgets('a press in a GAP announces no cut', (tester) async {
      final selectedCutIds = <CutId>[];

      await _pumpStoryboardPanel(
        tester,
        _singleTrackProject([
          _cut('cut-a', name: 'Cut A'),
          // A 10-frame gap sits before cut-b.
          _cut('cut-b', name: 'Cut B').copyWith(leadingGapFrames: 10),
        ]),
        activeCutId: const CutId('cut-a'),
        onCutSelected: selectedCutIds.add,
      );

      // 8 px/frame: cut-a spans frames 0..23, the gap 24..33.
      final blockA = cutBlockScreenRect(tester, 'cut-a');
      final gesture = await tester.startGesture(
        blockA.topLeft + const Offset(8 * 28.0, 10),
      );
      await gesture.up();
      await tester.pumpAndSettle();

      expect(selectedCutIds, isEmpty);
    });

    // 🗣️F-255 (유저 2026-10-01): 「이름변경 입구 확대 … 콘티블록이나
    // 컷블록에도 통일적용」 — what the PANEL says of a double click: the
    // block it was on, and nothing where no block stands.
    testWidgets('F-255: a double click names the cut block it is on by its '
        'track and the frame clicked — and a GAP names no block', (
      tester,
    ) async {
      TimelineDoubleTapGate.reset();
      final cuts = <(TrackId, int)>[];
      final contes = <(TrackId, LayerId, int)>[];
      await _pumpStoryboardPanel(
        tester,
        _singleTrackProject([
          _cut('cut-a', name: 'Cut A'),
          // A 10-frame gap sits before cut-b.
          _cut('cut-b', name: 'Cut B').copyWith(leadingGapFrames: 10),
        ]),
        activeCutId: const CutId('cut-a'),
        onCutSelected: (_) {},
        onEditCutBlock: (track, frame) => cuts.add((track, frame)),
        onEditConteBlock: (track, layer, frame) =>
            contes.add((track, layer, frame)),
      );
      Future<void> clickTwice(Offset at) async {
        await tester.tapAt(at, kind: PointerDeviceKind.mouse);
        await tester.pump(const Duration(milliseconds: 60));
        await tester.tapAt(at, kind: PointerDeviceKind.mouse);
        await tester.pumpAndSettle();
        await tester.pump(kDoubleTapTimeout * 2);
      }

      // 8 px/frame: cut-a spans frames 0..23, the gap 24..33.
      final blockA = cutBlockScreenRect(tester, 'cut-a');
      await clickTwice(blockA.topLeft + const Offset(8 * 28.0 + 4, 10));
      expect(cuts, isEmpty, reason: 'a gap holds no block');

      await clickTwice(blockA.topLeft + const Offset(8 * 5.0 + 4, 10));
      expect(cuts, [(const TrackId('track-a'), 5)]);

      // No storyboard row: the plate is all the cut's paper.
      await clickTwice(blockA.centerLeft + const Offset(8 * 7.0 + 4, 0));
      expect(cuts, [
        (const TrackId('track-a'), 5),
        (const TrackId('track-a'), 7),
      ]);
      expect(contes, isEmpty);
    });

    testWidgets('cut selection works across multiple tracks', (tester) async {
      final selectedCutIds = <CutId>[];

      await _pumpStoryboardPanel(
        tester,
        _project([
          Track(
            id: const TrackId('track-a'),
            name: 'V1',
            cuts: [_cut('cut-a', name: 'Cut A')],
          ),
          Track(
            id: const TrackId('track-b'),
            name: 'V2',
            cuts: [_cut('cut-b', name: 'Cut B')],
          ),
        ]),
        activeCutId: const CutId('cut-a'),
        onCutSelected: selectedCutIds.add,
      );

      await tester.tapAt(cutBlockCenter(tester, 'cut-b'));
      await tester.pumpAndSettle();

      expect(selectedCutIds, [const CutId('cut-b')]);
    });

    testWidgets('selection uses CutId identity, not cut name', (tester) async {
      final selectedCutIds = <CutId>[];

      await _pumpStoryboardPanel(
        tester,
        _singleTrackProject([
          _cut('cut-a', name: 'Duplicate Cut'),
          _cut('cut-b', name: 'Duplicate Cut'),
        ]),
        activeCutId: const CutId('cut-a'),
        onCutSelected: selectedCutIds.add,
      );

      await tester.tapAt(cutBlockCenter(tester, 'cut-b'));
      await tester.pumpAndSettle();

      expect(
        cutBlocks(
          tester,
        ).where((block) => block.title == 'Duplicate Cut').length,
        2,
      );
      expect(selectedCutIds, [const CutId('cut-b')]);
    });

    testWidgets(
      'storyboard layer presence does not change inactive cut selection',
      (tester) async {
        final selectedCutIds = <CutId>[];

        await _pumpStoryboardPanel(
          tester,
          _singleTrackProject([
            _cut(
              'cut-a',
              name: 'Cut A',
              layers: [_storyboardLayer('storyboard-a')],
            ),
            _cut('cut-b', name: 'Cut B'),
          ]),
          activeCutId: const CutId('cut-a'),
          onCutSelected: selectedCutIds.add,
        );

        // Cut A's panels are on the conte row; cut B wears the button.
        expect(conteRowBlocks(tester, 'track-a'), isNotEmpty);
        expect(conteCreatePlates(tester, 'track-a'), hasLength(1));

        await tester.tapAt(cutBlockCenter(tester, 'cut-b'));
        await tester.pumpAndSettle();

        expect(selectedCutIds, [const CutId('cut-b')]);
      },
    );

    testWidgets(
      'storyboard layer absence does not change inactive cut selection',
      (tester) async {
        final selectedCutIds = <CutId>[];

        await _pumpStoryboardPanel(
          tester,
          _singleTrackProject([
            _cut('cut-a', name: 'Cut A'),
            _cut('cut-b', name: 'Cut B'),
          ]),
          activeCutId: const CutId('cut-a'),
          onCutSelected: selectedCutIds.add,
        );

        // Neither cut has a conte layer: each wears its own button.
        expect(conteRowBlocks(tester, 'track-a'), isEmpty);
        expect(conteCreatePlates(tester, 'track-a'), hasLength(2));

        await tester.tapAt(cutBlockCenter(tester, 'cut-b'));
        await tester.pumpAndSettle();

        expect(selectedCutIds, [const CutId('cut-b')]);
      },
    );
  });

  group('StoryboardPanel cut drag', () {
    testWidgets('a drag on a cut SLIDES it (R10-④): begin, from the frame '
        'under the hand → whole-frame updates → end', (tester) async {
      final began = <(CutId, int?)>[];
      final updates = <int>[];
      var ended = 0;

      await _pumpStoryboardPanel(
        tester,
        _singleTrackProject([
          _cut('cut-a', name: 'Cut A'),
          _cut('cut-b', name: 'Cut B'),
        ]),
        activeCutId: const CutId('cut-a'),
        onCutSelected: (_) {},
        cutMove: StoryboardCutMoveCallbacks(
          onBegin: (cutId, frame) {
            began.add((cutId, frame));
            return true;
          },
          onUpdate: updates.add,
          onEnd: () => ended += 1,
          onCancel: () {},
        ),
      );

      // Drag the SECOND block 40px right at 8 px/frame = +5 frames.
      // MOUSE: the shared range gesture uses the timeline's edit-pan
      // device policy, where a finger scrolls unless the user says
      // otherwise.
      final block = cutBlockScreenRect(tester, 'cut-b');
      final gesture = await tester.startGesture(
        block.center,
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      await gesture.moveBy(const Offset(20, 0));
      await tester.pump();
      await gesture.moveBy(const Offset(20, 0));
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();

      final head = cutBlockScreenRect(tester, 'cut-a').left;
      expect(began, [
        (const CutId('cut-b'), (block.center.dx - head) ~/ 8),
      ]);
      expect(updates, isNotEmpty);
      expect(updates.last, 5);
      expect(ended, 1);
    });

    testWidgets('a drag that starts in a GAP begins no slide', (tester) async {
      final began = <CutId>[];

      await _pumpStoryboardPanel(
        tester,
        _singleTrackProject([
          _cut('cut-a', name: 'Cut A'),
          _cut('cut-b', name: 'Cut B').copyWith(leadingGapFrames: 10),
        ]),
        activeCutId: const CutId('cut-a'),
        onCutSelected: (_) {},
        cutMove: StoryboardCutMoveCallbacks(
          onBegin: (cutId, _) {
            began.add(cutId);
            return true;
          },
          onUpdate: (_) {},
          onEnd: () {},
          onCancel: () {},
        ),
      );

      final blockA = cutBlockScreenRect(tester, 'cut-a');
      final gesture = await tester.startGesture(
        blockA.topLeft + const Offset(8 * 28.0, 10),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      await gesture.moveBy(const Offset(40, 0));
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();

      expect(began, isEmpty);
    });

    testWidgets('the slide still works when the track carries TRANSITION spans '
        '(R12-⑧, R4: track-owned authoring)', (tester) async {
      final began = <CutId>[];
      final updates = <int>[];

      final keyed = Cut(
        id: const CutId('cut-b'),
        name: 'Cut B',
        duration: 24,
        canvasSize: const CanvasSize(width: 1280, height: 720),
        layers: [_animationLayer('animation-cut-b')],
      );
      final base = _singleTrackProject([_cut('cut-a', name: 'Cut A'), keyed]);
      final track = base.tracks.first;
      await _pumpStoryboardPanel(
        tester,
        base.copyWith(
          tracks: [
            // The V row's transform is gone; what a track owns on the global
            // axis now is its transition spans, so that is what the slide
            // must not disturb.
            track.copyWith(
              transitionLayer: track.transitionLayer.copyWith(
                instructions: SplayTreeMap<int, InstructionEvent>.from({
                  10: const InstructionEvent(instructionId: 'ol', length: 6),
                }),
              ),
            ),
          ],
        ),
        activeCutId: const CutId('cut-a'),
        onCutSelected: (_) {},
        cutMove: StoryboardCutMoveCallbacks(
          onBegin: (cutId, _) {
            began.add(cutId);
            return true;
          },
          onUpdate: updates.add,
          onEnd: () {},
          onCancel: () {},
        ),
      );

      final block = cutBlockScreenRect(tester, 'cut-b');
      final gesture = await tester.startGesture(
        block.center,
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      await gesture.moveBy(const Offset(40, 0));
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();

      expect(began, [const CutId('cut-b')]);
      expect(updates, isNotEmpty);
      expect(updates.last, 5);
    });

    testWidgets('with cutSelect a drag on an UNSELECTED cut paints a '
        'run selection instead of sliding (UI-R18 #1)', (tester) async {
      final selection = ValueNotifier<TrackFrameRangeSelection?>(null);
      addTearDown(selection.dispose);
      final dragSteps = <(TrackId, int, int)>[];
      final began = <CutId>[];

      await _pumpStoryboardPanel(
        tester,
        _singleTrackProject([
          _cut('cut-a', name: 'Cut A'),
          _cut('cut-b', name: 'Cut B'),
          _cut('cut-c', name: 'Cut C'),
        ]),
        activeCutId: const CutId('cut-a'),
        onCutSelected: (_) {},
        cutMove: StoryboardCutMoveCallbacks(
          onBegin: (cutId, _) {
            began.add(cutId);
            return true;
          },
          onUpdate: (_) {},
          onEnd: () {},
          onCancel: () {},
        ),
        cutSelect: StoryboardCutSelectCallbacks(
          selectedRange: selection,
          onDrag:
              ({
                required TrackId trackId,
                required int anchorGlobalFrame,
                required int headGlobalFrame,
                TimelineRowAddress? anchorRow,
                List<TimelineRowAddress> spanRows = const [],
              }) {
                dragSteps.add((trackId, anchorGlobalFrame, headGlobalFrame));
              },
          onClear: () => selection.value = null,
        ),
      );

      // Sweep from the middle of cut-a (frame 12) across into cut-b: the
      // anchor holds, the head follows the pointer's FRAME. No slide
      // begins. 24-frame cuts at 8 px/frame → cut-b starts at frame 24.
      final blockA = cutBlockScreenRect(tester, 'cut-a');
      final gesture = await tester.startGesture(
        blockA.topLeft + const Offset(8 * 12.0 + 4, 10),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      await gesture.moveBy(const Offset(8 * 20.0, 0));
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();

      expect(began, isEmpty);
      // F-316: no band before the first step (off the pressed cell, or
      // farther than a tap, F-468) — the first
      // update IS that step.
      expect(dragSteps, isNotEmpty);
      expect(dragSteps.first, (const TrackId('track-a'), 12, 32));
      expect(dragSteps.last, (const TrackId('track-a'), 12, 32));
    });

    testWidgets('R9 #25 — dragging UP from the V row reaches the S row above '
        'it, whatever the V row is measuring', (tester) async {
      // THE regression test for the reported asymmetry. The old reach was a
      // row COUNT computed as "pixels ÷ the height of the row I started on",
      // so starting on the V row (28–160px) and travelling one 30px S row
      // read as less than one row and the head never moved. Down-drags
      // survived only because the end clamp caught them, which is why the
      // one gesture test that existed — dragging DOWN — stayed green.
      // THREE S rows, and travel past TWO of them. With one row the end
      // clamp rescues both directions, which is exactly why the bug hid:
      // 30px of travel divided by the V row's 64 still floors to one row.
      // 60px does not — it floors to one row while the screen shows two.
      final selection = ValueNotifier<TrackFrameRangeSelection?>(null);
      addTearDown(selection.dispose);
      final spans = <List<TimelineRowAddress>>[];
      const trackId = TrackId('track-a');
      // The rail stacks the HIGHEST slot on top, so the row two above the
      // V row is the middle one: slot 2.
      final expectedHead = seLayerIdForTrack(trackId, 2);
      final bottomSeId = seLayerIdForTrack(trackId, 1);

      await _pumpStoryboardPanel(
        tester,
        _project([
          Track(
            id: trackId,
            name: 'Track A',
            cuts: [_cut('cut-a', name: 'Cut A')],
            seLayers: [
              for (var slot = 1; slot <= 3; slot += 1)
                createTrackSeLayer(trackId: trackId, slot: slot),
            ],
          ),
        ]),
        activeCutId: const CutId('cut-a'),
        onCutSelected: (_) {},
        cutSelect: StoryboardCutSelectCallbacks(
          selectedRange: selection,
          onDrag:
              ({
                required TrackId trackId,
                required int anchorGlobalFrame,
                required int headGlobalFrame,
                TimelineRowAddress? anchorRow,
                List<TimelineRowAddress> spanRows = const [],
              }) {
                spans.add(spanRows);
              },
          onClear: () => selection.value = null,
        ),
      );

      final seRow = tester.getRect(
        find.byKey(ValueKey<String>('storyboard-se-press-$bottomSeId')),
      );
      final blockA = cutBlockScreenRect(tester, 'cut-a');
      final gesture = await tester.startGesture(
        blockA.topLeft + const Offset(8 * 4.0, 10),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      // End exactly TWO S rows above the V row's own top.
      await gesture.moveBy(Offset(8 * 2.0, -(10 + seRow.height * 2)));
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();

      expect(spans, isNotEmpty);
      expect(
        spans.last,
        [
          LayerRowAddress(expectedHead),
          LayerRowAddress(bottomSeId),
          const TrackRowAddress(trackId),
        ],
        reason:
            'the pointer is two S rows up, so the span reaches two S rows '
            'up — the answer must not depend on how tall the V row happens '
            'to be',
      );
    });

    testWidgets('a drag starting in a GAP still paints a run — the gesture '
        'covers the row, not the blocks', (tester) async {
      final selection = ValueNotifier<TrackFrameRangeSelection?>(null);
      addTearDown(selection.dispose);
      final dragSteps = <(int, int)>[];

      await _pumpStoryboardPanel(
        tester,
        _singleTrackProject([
          _cut('cut-a', name: 'Cut A'),
          _cut('cut-b', name: 'Cut B').copyWith(leadingGapFrames: 10),
        ]),
        activeCutId: const CutId('cut-a'),
        onCutSelected: (_) {},
        cutSelect: StoryboardCutSelectCallbacks(
          selectedRange: selection,
          onDrag:
              ({
                required TrackId trackId,
                required int anchorGlobalFrame,
                required int headGlobalFrame,
                TimelineRowAddress? anchorRow,
                List<TimelineRowAddress> spanRows = const [],
              }) {
                dragSteps.add((anchorGlobalFrame, headGlobalFrame));
              },
          onClear: () => selection.value = null,
        ),
      );

      // Press at frame 28 — inside the gap between the cuts, where no
      // block exists — and sweep right into cut-b (frame 34 onward).
      final blockA = cutBlockScreenRect(tester, 'cut-a');
      final gesture = await tester.startGesture(
        blockA.topLeft + const Offset(8 * 28.0, 10),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      await gesture.moveBy(const Offset(8 * 10.0, 0));
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();

      // F-316: no band before the first step (off the pressed cell, or
      // farther than a tap, F-468).
      expect(dragSteps.first, (28, 38));
      expect(dragSteps.last, (28, 38));
    });

    testWidgets('a body drag starting INSIDE the selection slides the run '
        'through cutMove (UI-R18 #1)', (tester) async {
      // Both 24-frame cuts: the run is the range [0,48) on the track axis.
      final selection = ValueNotifier<TrackFrameRangeSelection?>(
        const TrackFrameRangeSelection(
          trackId: TrackId('track-a'),
          anchorRow: TrackRowAddress(TrackId('track-a')),
          startFrame: 0,
          endFrameExclusive: 48,
        ),
      );
      addTearDown(selection.dispose);
      final began = <CutId>[];
      final updates = <int>[];
      var selectDrags = 0;

      await _pumpStoryboardPanel(
        tester,
        _singleTrackProject([
          _cut('cut-a', name: 'Cut A'),
          _cut('cut-b', name: 'Cut B'),
        ]),
        activeCutId: const CutId('cut-a'),
        onCutSelected: (_) {},
        cutMove: StoryboardCutMoveCallbacks(
          onBegin: (cutId, _) {
            began.add(cutId);
            return true;
          },
          onUpdate: updates.add,
          onEnd: () {},
          onCancel: () {},
        ),
        cutSelect: StoryboardCutSelectCallbacks(
          selectedRange: selection,
          onDrag:
              ({
                required TrackId trackId,
                required int anchorGlobalFrame,
                required int headGlobalFrame,
                TimelineRowAddress? anchorRow,
                List<TimelineRowAddress> spanRows = const [],
              }) => selectDrags += 1,
          onClear: () => selection.value = null,
        ),
      );

      final blockA = cutBlockScreenRect(tester, 'cut-a');
      final gesture = await tester.startGesture(
        blockA.center,
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      await gesture.moveBy(const Offset(40, 0));
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();

      expect(selectDrags, 0);
      expect(began, [const CutId('cut-a')]);
      expect(updates, isNotEmpty);
      expect(updates.last, 5);
    });

    testWidgets('tapping a V-row label selects its TRACK (UI-R18 #6)', (
      tester,
    ) async {
      final selectedTracks = <TrackId>[];

      await _pumpStoryboardPanel(
        tester,
        _singleTrackProject([_cut('cut-a', name: 'Cut A')]),
        activeCutId: const CutId('cut-a'),
        onCutSelected: (_) {},
        onSelectTrack: selectedTracks.add,
      );

      await tester.tap(
        find.byKey(const ValueKey<String>('storyboard-track-select-track-a')),
      );
      await tester.pumpAndSettle();

      expect(selectedTracks, [const TrackId('track-a')]);
    });

    testWidgets('while a selection is live a tap clears it — even on the '
        'ACTIVE cut (UI-R18 #1)', (tester) async {
      // cut-b alone: the second 24-frame cut is the range [24,48).
      final selection = ValueNotifier<TrackFrameRangeSelection?>(
        const TrackFrameRangeSelection(
          trackId: TrackId('track-a'),
          anchorRow: TrackRowAddress(TrackId('track-a')),
          startFrame: 24,
          endFrameExclusive: 48,
        ),
      );
      addTearDown(selection.dispose);
      var clears = 0;
      final selectedCuts = <CutId>[];

      await _pumpStoryboardPanel(
        tester,
        _singleTrackProject([
          _cut('cut-a', name: 'Cut A'),
          _cut('cut-b', name: 'Cut B'),
        ]),
        activeCutId: const CutId('cut-a'),
        onCutSelected: selectedCuts.add,
        cutSelect: StoryboardCutSelectCallbacks(
          selectedRange: selection,
          onDrag:
              ({
                required TrackId trackId,
                required int anchorGlobalFrame,
                required int headGlobalFrame,
                TimelineRowAddress? anchorRow,
                List<TimelineRowAddress> spanRows = const [],
              }) {},
          onClear: () {
            clears += 1;
            selection.value = null;
          },
        ),
      );

      // Tap an UNSELECTED cut while cut-b is selected: the press picks the
      // cut, the release clears the selection (the timeline cell contract).
      await tester.tapAt(cutBlockCenter(tester, 'cut-a'));
      await tester.pumpAndSettle();

      expect(clears, 1);
      expect(selectedCuts, [const CutId('cut-a')]);
    });

    testWidgets('a press INSIDE the selection picks no cut — it is starting '
        'a move, not choosing (UI-R10 #12)', (tester) async {
      // cut-b alone: the second 24-frame cut is the range [24,48).
      final selection = ValueNotifier<TrackFrameRangeSelection?>(
        const TrackFrameRangeSelection(
          trackId: TrackId('track-a'),
          anchorRow: TrackRowAddress(TrackId('track-a')),
          startFrame: 24,
          endFrameExclusive: 48,
        ),
      );
      addTearDown(selection.dispose);
      final selectedCuts = <CutId>[];

      await _pumpStoryboardPanel(
        tester,
        _singleTrackProject([
          _cut('cut-a', name: 'Cut A'),
          _cut('cut-b', name: 'Cut B'),
        ]),
        activeCutId: const CutId('cut-a'),
        onCutSelected: selectedCuts.add,
        cutSelect: StoryboardCutSelectCallbacks(
          selectedRange: selection,
          onDrag:
              ({
                required TrackId trackId,
                required int anchorGlobalFrame,
                required int headGlobalFrame,
                TimelineRowAddress? anchorRow,
                List<TimelineRowAddress> spanRows = const [],
              }) {},
          onClear: () => selection.value = null,
        ),
      );

      await tester.tapAt(cutBlockCenter(tester, 'cut-b'));
      await tester.pumpAndSettle();

      expect(selectedCuts, isEmpty);
    });

    testWidgets('the ruler PRESS itself scrubs and the release commits '
        'once — the timeline scheme (UI-R18 #13)', (tester) async {
      final scrubbed = <int>[];
      var ends = 0;

      await _pumpStoryboardPanel(
        tester,
        _singleTrackProject([
          _cut('cut-a', name: 'Cut A'),
          _cut('cut-b', name: 'Cut B'),
        ]),
        activeCutId: const CutId('cut-a'),
        onCutSelected: (_) {},
        onScrubGlobalFrame: scrubbed.add,
        onScrubEnd: () => ends += 1,
      );

      final ruler = find.byKey(const ValueKey<String>('storyboard-ruler'));
      // Press on frame 4 (8 px/frame): the DOWN scrubs immediately.
      final gesture = await tester.startGesture(
        tester.getTopLeft(ruler) + const Offset(8 * 4 + 4, 10),
      );
      await tester.pump();
      expect(scrubbed, [4], reason: 'the press itself scrubs');
      expect(ends, 0);

      await gesture.moveBy(const Offset(8 * 3, 0));
      await tester.pump();
      expect(scrubbed.last, 7);
      expect(ends, 0, reason: 'moves never commit');

      await gesture.up();
      await tester.pumpAndSettle();
      expect(ends, 1, reason: 'the raw release commits exactly once');

      // A plain TAP scrubs + commits too (the timeline behavior).
      await tester.tapAt(
        tester.getTopLeft(ruler) + const Offset(8 * 9 + 4, 10),
      );
      await tester.pumpAndSettle();
      expect(scrubbed.last, 9);
      expect(ends, 2);
    });

    testWidgets('the end line drags the MOVIE length (UI-R20 #3) — the '
        'trailing gap, never a cut trim', (tester) async {
      var begins = 0;
      final updates = <int>[];
      var ends = 0;
      final trims = <CutId>[];

      await _pumpStoryboardPanel(
        tester,
        _singleTrackProject([
          _cut('cut-a', name: 'Cut A'),
          _cut('cut-b', name: 'Cut B'),
        ]),
        activeCutId: const CutId('cut-a'),
        onCutSelected: (_) {},
        stripEdges: StoryboardStripEdgeCallbacks(
          onCutEdgeBegin: (cutId, edge, panelIndex) {
            trims.add(cutId);
            return true;
          },
          onCommaBegin: (_, _) => false,
          onRowEdgeBegin: (_, _, _, _) => false,
          onUpdate: (_) {},
          onEnd: () {},
          onCancel: () {},
        ),
        movieEnd: StoryboardMovieEndCallbacks(
          onBegin: () {
            begins += 1;
            return true;
          },
          onUpdate: updates.add,
          onEnd: () => ends += 1,
          onCancel: () {},
        ),
      );

      expect(
        find.byKey(const ValueKey<String>('storyboard-cut-end-line')),
        findsOneWidget,
      );
      final handle = find.byKey(
        const ValueKey<String>('storyboard-cut-end-handle'),
      );
      final gesture = await tester.startGesture(tester.getCenter(handle));
      await tester.pump();
      await gesture.moveBy(const Offset(32, 0));
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();

      // +32px at 8 px/frame = the movie grows 4 frames of trailing gap.
      expect(begins, 1);
      expect(updates, isNotEmpty);
      expect(updates.last, 4);
      expect(ends, 1);
      expect(trims, isEmpty, reason: 'no cut is ever trimmed by the end line');
    });

    testWidgets('nothing lifts a block any more — reordering is the move '
        'drag reaching past a neighbour', (tester) async {
      await _pumpStoryboardPanel(
        tester,
        _singleTrackProject([
          _cut('cut-a', name: 'Cut A'),
          _cut('cut-b', name: 'Cut B'),
        ]),
        activeCutId: const CutId('cut-a'),
        onCutSelected: (_) {},
      );

      expect(find.byType(LongPressDraggable<CutId>), findsNothing);
      expect(find.byType(DragTarget<CutId>), findsNothing);
    });

    testWidgets('ruler tap seeks the frame under the pointer', (tester) async {
      final seekedFrames = <int>[];

      // Two 24-frame cuts: the ruler spans 48 frames at 8px each.
      await _pumpStoryboardPanel(
        tester,
        _singleTrackProject([
          _cut('cut-a', name: 'Cut A'),
          _cut('cut-b', name: 'Cut B'),
        ]),
        activeCutId: const CutId('cut-a'),
        onCutSelected: (_) {},
        onSeekGlobalFrame: seekedFrames.add,
      );

      final ruler = find.byKey(const ValueKey<String>('storyboard-ruler'));
      expect(ruler, findsOneWidget);

      final topLeft = tester.getTopLeft(ruler);
      // Frame 30 starts at 240px; tap inside its cell.
      await tester.tapAt(topLeft + const Offset(30 * 8 + 3, 10));
      await tester.pumpAndSettle();

      expect(seekedFrames, [30]);
    });

    testWidgets('ruler scrub reports frames while dragging', (tester) async {
      final seekedFrames = <int>[];

      await _pumpStoryboardPanel(
        tester,
        _singleTrackProject([
          _cut('cut-a', name: 'Cut A'),
          _cut('cut-b', name: 'Cut B'),
        ]),
        activeCutId: const CutId('cut-a'),
        onCutSelected: (_) {},
        onSeekGlobalFrame: seekedFrames.add,
      );

      final topLeft = tester.getTopLeft(
        find.byKey(const ValueKey<String>('storyboard-ruler')),
      );
      final gesture = await tester.startGesture(
        topLeft + const Offset(8 * 8 + 3, 10),
      );
      await gesture.moveBy(const Offset(8 * 8, 0));
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();

      expect(seekedFrames.first, 8);
      expect(seekedFrames.last, 16);
    });

    testWidgets('playhead line sits on the global frame', (tester) async {
      await _pumpStoryboardPanel(
        tester,
        _singleTrackProject([
          _cut('cut-a', name: 'Cut A'),
          _cut('cut-b', name: 'Cut B'),
        ]),
        activeCutId: const CutId('cut-a'),
        onCutSelected: (_) {},
        playheadGlobalFrame: 30,
      );

      final playhead = find.byKey(
        const ValueKey<String>('storyboard-playhead'),
      );
      expect(playhead, findsOneWidget);
      // Timeline-style frame-wide tint: sits ON the frame, one cell wide.
      expect(tester.widget<Positioned>(playhead).left, 30 * 8);
      expect(tester.widget<Positioned>(playhead).width, 8);
    });

    testWidgets('no playhead line without a frame', (tester) async {
      await _pumpStoryboardPanel(
        tester,
        _singleTrackProject([_cut('cut-a', name: 'Cut A')]),
        activeCutId: const CutId('cut-a'),
        onCutSelected: (_) {},
      );

      expect(
        find.byKey(const ValueKey<String>('storyboard-playhead')),
        findsNothing,
      );
    });

    testWidgets('blocks show resolver thumbnails, placeholder when pending', (
      tester,
    ) async {
      final image = await tester.runAsync(() async {
        final recorder = ui.PictureRecorder();
        Canvas(recorder).drawRect(const Rect.fromLTWH(0, 0, 2, 2), Paint());
        final picture = recorder.endRecording();
        try {
          return await picture.toImage(2, 2);
        } finally {
          picture.dispose();
        }
      });
      addTearDown(() => image!.dispose());

      await _pumpStoryboardPanel(
        tester,
        _singleTrackProject([
          _cut('cut-a', name: 'Cut A'),
          _cut('cut-b', name: 'Cut B'),
        ]),
        activeCutId: const CutId('cut-a'),
        onCutSelected: (_) {},
        thumbnailFor: (cut, _, {required shownHeight, region}) =>
            cut.id == const CutId('cut-a') ? image : null,
      );

      expect(requireCutBlock(tester, 'cut-a').thumbnails.first, isNotNull);
      expect(requireCutBlock(tester, 'cut-b').thumbnails.first, isNull);
    });

    testWidgets('no thumbnails at all without a resolver', (tester) async {
      await _pumpStoryboardPanel(
        tester,
        _singleTrackProject([_cut('cut-a', name: 'Cut A')]),
        activeCutId: const CutId('cut-a'),
        onCutSelected: (_) {},
      );

      expect(cutBlocksPainter(tester).showThumbnails, isFalse);
      // Not "one null picture" — no pictures asked for at all, which is
      // what keeps the store idle when nothing can show its output.
      expect(requireCutBlock(tester, 'cut-a').thumbnails, isEmpty);
    });

    testWidgets('each PANEL asks for its own picture, at its own frame', (
      tester,
    ) async {
      final asked = <(CutId, int)>[];

      await _pumpStoryboardPanel(
        tester,
        _singleTrackProject([
          _cut(
            'cut-a',
            name: 'Cut A',
            duration: 12,
            layers: [
              Layer(
                id: const LayerId('sb-a'),
                name: 'SB',
                kind: LayerKind.storyboard,
                frames: [
                  Frame(
                    id: const FrameId('sb-a-0'),
                    duration: 1,
                  ),
                  Frame(
                    id: const FrameId('sb-a-5'),
                    duration: 1,
                  ),
                ],
                timeline: const {
                  0: TimelineExposure.drawing(FrameId('sb-a-0'), length: 5),
                  5: TimelineExposure.drawing(FrameId('sb-a-5'), length: 7),
                },
              ),
            ],
          ),
        ]),
        activeCutId: const CutId('cut-a'),
        onCutSelected: (_) {},
        thumbnailFor:
            (cut, frameIndex, {required shownHeight, region}) {
              asked.add((cut.id, frameIndex));
              return null;
            },
      );

      // Two panels, two pictures, each at the division it opens on — the
      // conte's cells are panels, so this IS the sheet's picture column.
      // Asked as a SET: the painter reads its blocks for painting, for
      // hit-testing and for semantics, and the store answers a repeat from
      // cache.
      expect(asked.toSet(), {
        (const CutId('cut-a'), 0),
        (const CutId('cut-a'), 5),
      });
      expect(requireCutBlock(tester, 'cut-a').thumbnails, hasLength(2));
    });

    testWidgets('pixelsPerFrame rescales blocks, ruler and playhead', (
      tester,
    ) async {
      Future<void> pumpAt(double pixelsPerFrame) {
        return _pumpStoryboardPanel(
          tester,
          _singleTrackProject([
            _cut('cut-a', name: 'Cut A'),
            _cut('cut-b', name: 'Cut B'),
          ]),
          activeCutId: const CutId('cut-a'),
          onCutSelected: (_) {},
          playheadGlobalFrame: 24,
          pixelsPerFrame: pixelsPerFrame,
        );
      }

      final playhead = find.byKey(
        const ValueKey<String>('storyboard-playhead'),
      );

      await pumpAt(8);
      expect(requireCutBlock(tester, 'cut-a').rect.width, 24 * 8);
      expect(tester.widget<Positioned>(playhead).left, 24 * 8);

      await pumpAt(16);
      expect(requireCutBlock(tester, 'cut-a').rect.width, 24 * 16);
      expect(tester.widget<Positioned>(playhead).left, 24 * 16);

      // Fully zoomed out blocks stay frame-linear (no min-width overlap).
      await pumpAt(4);
      expect(requireCutBlock(tester, 'cut-a').rect.width, 24 * 4);
      expect(
        requireCutBlock(tester, 'cut-a').rect.right,
        lessThanOrEqualTo(requireCutBlock(tester, 'cut-b').rect.left),
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('thumbnails fill the block background, centered', (
      tester,
    ) async {
      final image = await tester.runAsync(() async {
        final recorder = ui.PictureRecorder();
        Canvas(recorder).drawRect(const Rect.fromLTWH(0, 0, 4, 2), Paint());
        final picture = recorder.endRecording();
        try {
          return await picture.toImage(4, 2);
        } finally {
          picture.dispose();
        }
      });
      addTearDown(() => image!.dispose());

      await _pumpStoryboardPanel(
        tester,
        _singleTrackProject([
          _cut('cut-a', name: 'Cut A'),
          _cut('cut-b', name: 'Cut B'),
        ]),
        activeCutId: const CutId('cut-a'),
        onCutSelected: (_) {},
        thumbnailFor: (cut, _, {required shownHeight, region}) =>
            cut.id == const CutId('cut-a') ? image : null,
      );

      expect(requireCutBlock(tester, 'cut-a').thumbnails.first, same(image));
      // Pending cuts have no picture yet — the block paints its
      // placeholder for them.
      expect(requireCutBlock(tester, 'cut-b').thumbnails.first, isNull);
      // The old ACTIVE badge is gone.
      expect(find.text('ACTIVE'), findsNothing);
    });

    testWidgets('cut totals switch between frames and seconds', (tester) async {
      await _pumpStoryboardPanel(
        tester,
        _singleTrackProject([
          _cut('cut-a', name: 'Cut A'),
          _cut('cut-b', name: 'Cut B'),
        ]),
        activeCutId: const CutId('cut-a'),
        onCutSelected: (_) {},
      );
      // ↩️F-89 (유저 2026-09-12): the second cut states its own 24 frames,
      // not where it ends (48).
      expect(requireCutBlock(tester, 'cut-b').total, '24');

      await _pumpStoryboardPanel(
        tester,
        _singleTrackProject([
          _cut('cut-a', name: 'Cut A'),
          _cut('cut-b', name: 'Cut B'),
        ]),
        activeCutId: const CutId('cut-a'),
        onCutSelected: (_) {},
        rulerView: FrameRulerView.secondsPlusFrames,
        projectFrameRate: ProjectFrameRate.fps24,
      );
      expect(requireCutBlock(tester, 'cut-b').total, '1+0');
    });

    testWidgets('frame axis: scrolling stays CLAMPED to the built cells; '
        'the ruler edge-drag alone extends it (UI-R12 #16)', (tester) async {
      await _pumpStoryboardPanel(
        tester,
        _singleTrackProject([
          _cut('cut-a', name: 'Cut A'),
          _cut('cut-b', name: 'Cut B'),
        ]),
        activeCutId: const CutId('cut-a'),
        onCutSelected: (_) {},
      );

      final ruler = find.byKey(const ValueKey<String>('storyboard-ruler'));
      final initialWidth = tester.getSize(ruler).width;

      // Scroll gestures wall at the built extent: the strip never grows
      // from scrolling (the scrollbar range = the existing cells).
      for (var i = 0; i < 3; i += 1) {
        await tester.drag(
          find.byKey(
            const ValueKey<String>('storyboard-timeline-horizontal-viewport'),
          ),
          const Offset(-1200, 0),
        );
        await tester.pumpAndSettle();
      }
      expect(
        tester.getSize(ruler).width,
        initialWidth,
        reason: 'scroll cannot extend the axis (UI-R12 #16)',
      );

      // The ruler edge-drag is THE way past the wall — each move pans the
      // axis (overshooting the built extent) and growth materializes the
      // frames the view needs. The pointer sits inside the 24px edge zone
      // of the ruler's viewport, the frame column's — ↩️at the surface's
      // own edge until the vertical bar stood right of it (F-409).
      final rulerTop = tester.getTopLeft(ruler).dy;
      final viewEnd = tester
          .getTopRight(
            find.byKey(
              const ValueKey<String>('storyboard-timeline-horizontal-viewport'),
            ),
          )
          .dx;
      final gesture = await tester.startGesture(
        Offset(viewEnd - 10, rulerTop + 12),
      );
      for (var i = 0; i < 12; i += 1) {
        await gesture.moveBy(const Offset(30, 0));
        await tester.pump();
      }
      await gesture.up();
      await tester.pumpAndSettle();
      expect(tester.getSize(ruler).width, greaterThan(initialWidth));
    });

    testWidgets('cut edge grips report trim drags', (tester) async {
      final began = <(CutId, TimelineBlockEdge)>[];
      final updates = <int>[];
      var ended = 0;

      await _pumpStoryboardPanel(
        tester,
        _singleTrackProject([
          _cut('cut-a', name: 'Cut A'),
          _cut('cut-b', name: 'Cut B'),
        ]),
        activeCutId: const CutId('cut-a'),
        onCutSelected: (_) {},
        stripEdges: StoryboardStripEdgeCallbacks(
          onCutEdgeBegin: (cutId, edge, panelIndex) {
            began.add((cutId, edge));
            return true;
          },
          onCommaBegin: (_, _) => false,
          onRowEdgeBegin: (_, _, _, _) => false,
          onUpdate: updates.add,
          onEnd: () => ended += 1,
          onCancel: () {},
        ),
      );

      // These cuts have no storyboard row, so each is ONE panel and its two
      // edges are the cut's own: the ordinals below are those panels'. The
      // TRAILING edge is the cut's length and reaches these hooks; the
      // leading one is the first panel's comma and has its own verb.
      // The grips are PAINTED targets on the timeline's chrome layer now,
      // so they are read off its model rather than found by key — the
      // PLATE's layer, where a cut with no conte blocks keeps its edges
      // (유저 2026-09-26: 「콘티레이어 없으면 컷블록 기존처럼 배치」).
      expect(
        timelineRowChromeIds(tester, 'track-a', prefix: 'storyboard-plate'),
        containsAll(<String>[
          'block-edge-grip-start-track-a-0',
          'block-edge-grip-start-track-a-1',
          'block-edge-grip-end-track-a-0',
        ]),
      );

      final gesture = await tester.startGesture(
        timelineRowChromeCenter(
          tester,
          'track-a',
          'block-edge-grip-end-track-a-0',
          prefix: 'storyboard-plate',
        ),
      );
      await gesture.moveBy(const Offset(19, 0));
      await tester.pump();
      await gesture.moveBy(const Offset(16, 0));
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();

      expect(began, [(const CutId('cut-a'), TimelineBlockEdge.end)]);
      expect(updates, isNotEmpty);
      expect(updates.last, greaterThanOrEqualTo(2));
      expect(ended, 1);
    });

    testWidgets('tap-to-select still works when dragging is enabled', (
      tester,
    ) async {
      final selectedCutIds = <CutId>[];

      await _pumpStoryboardPanel(
        tester,
        _singleTrackProject([
          _cut('cut-a', name: 'Cut A'),
          _cut('cut-b', name: 'Cut B'),
        ]),
        activeCutId: const CutId('cut-a'),
        onCutSelected: selectedCutIds.add,
      );

      await tester.tapAt(cutBlockCenter(tester, 'cut-b'));
      await tester.pumpAndSettle();

      expect(selectedCutIds, [const CutId('cut-b')]);
    });
  });

  group('StoryboardPanel zoom-around-playhead', () {
    testWidgets('zooming keeps a visible playhead at the same screen spot', (
      tester,
    ) async {
      Future<void> pumpAtZoom(double pixelsPerFrame) {
        return _pumpStoryboardPanel(
          tester,
          _singleTrackProject([
            _cut('cut-a', name: 'Cut A', duration: 60),
            _cut('cut-b', name: 'Cut B', duration: 60),
          ]),
          activeCutId: const CutId('cut-a'),
          onCutSelected: (_) {},
          playheadGlobalFrame: 30,
          pixelsPerFrame: pixelsPerFrame,
        );
      }

      await pumpAtZoom(8);
      final playhead = find.byKey(
        const ValueKey<String>('storyboard-playhead'),
      );
      final centerBefore = tester.getRect(playhead).center.dx;

      await pumpAtZoom(16);
      await tester.pumpAndSettle();

      expect(tester.getRect(playhead).center.dx, centerBefore);
    });

    testWidgets('a step heard through the place\'s own zoom keeps a visible '
        'playhead at the same screen spot, and builds the panel no more '
        '(F-658)', (tester) async {
      final zoom = ValueNotifier<double>(8);
      addTearDown(zoom.dispose);
      await _pumpStoryboardPanel(
        tester,
        _singleTrackProject([
          _cut('cut-a', name: 'Cut A', duration: 60),
          _cut('cut-b', name: 'Cut B', duration: 60),
        ]),
        activeCutId: const CutId('cut-a'),
        onCutSelected: (_) {},
        playheadGlobalFrame: 30,
        pixelsPerFrameListenable: zoom,
      );
      final playhead = find.byKey(
        const ValueKey<String>('storyboard-playhead'),
      );
      final centerBefore = tester.getRect(playhead).center.dx;
      final panel = tester.widget(find.byType(StoryboardPanel));

      zoom.value = 16;
      await tester.pumpAndSettle();

      expect(tester.getRect(playhead).center.dx, centerBefore);
      expect(
        conteZoomShown(tester),
        16,
        reason: 'not vacuous: the panel shows the zoom it heard',
      );
      expect(
        tester.widget(find.byType(StoryboardPanel)),
        same(panel),
        reason: 'the panel heard the step itself',
      );
    });

    testWidgets('zooming with the playhead off screen keeps the leading '
        'edge anchored', (tester) async {
      Future<void> pumpAtZoom(double pixelsPerFrame) {
        return _pumpStoryboardPanel(
          tester,
          _singleTrackProject([
            _cut('cut-a', name: 'Cut A', duration: 200),
            _cut('cut-b', name: 'Cut B', duration: 200),
          ]),
          activeCutId: const CutId('cut-a'),
          onCutSelected: (_) {},
          // Far beyond the (now wider, UI-R5) viewport at either zoom.
          playheadGlobalFrame: 380,
          pixelsPerFrame: pixelsPerFrame,
        );
      }

      await pumpAtZoom(8);
      final blockBefore = cutBlockScreenRect(tester, 'cut-a').left;

      await pumpAtZoom(16);
      await tester.pumpAndSettle();

      // Offset 0 scales to 0: the track start stays at the same edge.
      expect(cutBlockScreenRect(tester, 'cut-a').left, blockBefore);
    });
  });

  group('StoryboardPanel pinned ruler', () {
    testWidgets('the ruler stays put while tracks scroll vertically', (
      tester,
    ) async {
      // Enough tracks that the panel scrolls vertically.
      await _pumpStoryboardPanel(
        tester,
        _project([
          for (var index = 0; index < 10; index += 1)
            Track(
              id: TrackId('track-$index'),
              name: 'V${index + 1}',
              cuts: [_cut('cut-$index', name: 'Cut $index')],
            ),
        ]),
        activeCutId: const CutId('cut-0'),
        onCutSelected: (_) {},
      );

      final ruler = find.byKey(const ValueKey<String>('storyboard-ruler'));
      final rulerTopLeft = tester.getTopLeft(ruler);

      await tester.drag(
        find.byKey(const ValueKey<String>('storyboard-vertical-viewport')),
        const Offset(0, -200),
      );
      await tester.pumpAndSettle();

      // Tracks scrolled under the ruler; the ruler did not move.
      expect(_tracksScroll(tester).pixels, greaterThan(0));
      expect(tester.getTopLeft(ruler), rulerTopLeft);
    });

    testWidgets('🚨F-202: under the app\'s scroll behaviour a pull down the '
        'frames still scrolls the tracks — the tracks and the frames are ONE '
        'surface, and the frames hold no press against the tracks', (
      tester,
    ) async {
      await _pumpStoryboardPanel(
        tester,
        _project([
          for (var index = 0; index < 10; index += 1)
            Track(
              id: TrackId('track-$index'),
              name: 'V${index + 1}',
              // The last track runs long, so the frames scroll too; the
              // rest stay short, so the press lands on an empty lane.
              cuts: [
                _cut(
                  'cut-$index',
                  name: 'Cut $index',
                  duration: index == 9 ? 600 : 24,
                ),
              ],
            ),
        ]),
        activeCutId: const CutId('cut-0'),
        onCutSelected: (_) {},
        scrollBehavior: const AppScrollBehavior(),
      );
      final frames = tester
          .state<ScrollableState>(
            find.descendant(
              of: find.byKey(
                const ValueKey<String>(
                  'storyboard-timeline-horizontal-viewport',
                ),
              ),
              matching: find.byType(Scrollable),
            ),
          )
          .position;
      expect(
        frames.maxScrollExtent,
        greaterThan(0),
        reason: '⛔fixture premise: the frames scroll too, so they are a '
            'scroller running across the tracks',
      );
      await tester.drag(
        find.byKey(const ValueKey<String>('storyboard-vertical-viewport')),
        const Offset(0, -200),
      );
      await tester.pumpAndSettle();

      expect(_tracksScroll(tester).pixels, greaterThan(0));
    });

    testWidgets('the pinned ruler follows horizontal scrolling with the '
        'blocks', (tester) async {
      // Cuts longer than the view, so there is room to scroll. Two 24-frame
      // cuts were 384px in a 936px view: the only room was the view filled
      // up to a whole cell, 0–7px, and it was 0 once the OPAC column made
      // the view a whole number of cells (text-scale-rail-opac).
      await _pumpStoryboardPanel(
        tester,
        _singleTrackProject([
          _cut('cut-a', name: 'Cut A', duration: 120),
          _cut('cut-b', name: 'Cut B', duration: 120),
        ]),
        activeCutId: const CutId('cut-a'),
        onCutSelected: (_) {},
      );

      final ruler = find.byKey(const ValueKey<String>('storyboard-ruler'));
      final rulerX = tester.getTopLeft(ruler).dx;
      final blockX = cutBlockScreenRect(tester, 'cut-a').left;

      await tester.drag(
        find.byKey(
          const ValueKey<String>('storyboard-timeline-horizontal-viewport'),
        ),
        const Offset(-160, 0),
      );
      await tester.pumpAndSettle();

      final rulerShift = rulerX - tester.getTopLeft(ruler).dx;
      final blockShift = blockX - cutBlockScreenRect(tester, 'cut-a').left;
      expect(rulerShift, greaterThan(0));
      // Frame labels stay aligned with the blocks under them.
      expect(rulerShift, blockShift);
    });
  });

  group('C② — a lane-anchored drag escalates off its group (storyboard)', () {
    Track trackWithSound(List<Cut> cuts) => Track(
      id: const TrackId('track-a'),
      name: 'Track A',
      cuts: cuts,
      seLayers: [
        createTrackSeLayer(trackId: const TrackId('track-a'), slot: 1),
      ],
    );

    Finder positionLane() => find.byWidgetPredicate(
      (widget) =>
          widget.key is ValueKey<String> &&
          (widget.key! as ValueKey<String>).value.startsWith(
            'storyboard-se-lane-row-',
          ) &&
          (widget.key! as ValueKey<String>).value.endsWith('-position'),
    );

    Future<
      ({
        List<(String laneId, List<String> span)> inGroup,
        List<
          ({
            LayerId layerId,
            TimelineRowAddress? anchorRow,
            List<TimelineRowAddress> spanRows,
          })
        >
        escalated,
        Track track,
      })
    >
    pumpLanes(WidgetTester tester) async {
      final track = trackWithSound([_cut('cut-a', name: 'Cut A')]);
      final selection = ValueNotifier<TrackFrameRangeSelection?>(null);
      final laneSelection = ValueNotifier<TimelineLaneSelection?>(null);
      addTearDown(selection.dispose);
      addTearDown(laneSelection.dispose);
      final inGroup = <(String, List<String>)>[];
      final escalated =
          <
            ({
              LayerId layerId,
              TimelineRowAddress? anchorRow,
              List<TimelineRowAddress> spanRows,
            })
          >[];

      await _pumpStoryboardPanel(
        tester,
        _project([track]),
        activeCutId: const CutId('cut-a'),
        onCutSelected: (_) {},
        // An S row's twirl is its SE row's, and its groups key like the
        // timeline's (F-101 · F-360) — its name tag open, whose members its
        // transform's lanes are (audio-fx-grows-like-the-pros-Q3 · Q4), on a
        // surface tall enough to hold them all.
        surface: const Size(1400, 900),
        expandedLaneLayerIds: {for (final row in track.seLayers) row.id},
        expandedLaneGroupKeys: {
          for (final row in track.seLayers)
            laneGroupKey(row.id, seNameTagGroupLaneId),
        },
        laneRange: TimelineLaneRangeHooks(
          selection: laneSelection,
          onSelectUpdate: (layerId, laneId, anchor, head, span) =>
              inGroup.add((laneId, span)),
          onTapAt: (_, _, _) {},
          onTapClear: () {},
          moveLands: (_) => true,
          onMoveBegin: () => false,
          onMoveUpdate: (_, {stretch, values, landings}) {},
          onMoveEnd: () {},
          onMoveCancel: () {},
        ),
        seSelect: StoryboardSeSelectCallbacks(
          selectedRange: selection,
          onDrag:
              ({
                required LayerId layerId,
                required int anchorGlobalFrame,
                required int headGlobalFrame,
                TimelineRowAddress? anchorRow,
                List<TimelineRowAddress> spanRows = const [],
              }) {
                escalated.add((
                  layerId: layerId,
                  anchorRow: anchorRow,
                  spanRows: spanRows,
                ));
              },
          onClear: () => selection.value = null,
        ),
      );
      return (inGroup: inGroup, escalated: escalated, track: track);
    }

    testWidgets('UP out of the group — across the 「오디오」 header onto the '
        'SE row — JOINS the cells law with the sliced span', (tester) async {
      final log = await pumpLanes(tester);
      final seId = log.track.seLayers.single.id;
      expect(positionLane(), findsOneWidget);

      // The rail above the position lane: anchor-point (26), the name tag's
      // ten members (26 each) and its header (26) — the transform's lanes
      // are its members (audio-fx-grows-like-the-pros-Q3 · Q4) — the
      // 「오디오」 header (26 — every S row has one, I-140), then the SE row
      // (30). -353 from the press point (13px into the 26px lane) puts the
      // pointer 340px above the lane top: inside the SE row by the painted
      // heights, 28px below its top, but a fourteenth uniform 26px row up —
      // the exact reach a uniform resolve mis-answers (R9 #25's mutation
      // pin).
      final gesture = await tester.startGesture(
        tester.getCenter(positionLane()),
        kind: PointerDeviceKind.mouse,
      );
      await gesture.moveBy(const Offset(4, -353));
      await tester.pump();
      await gesture.up();
      await tester.pump();

      expect(log.escalated, isNotEmpty, reason: 'the drag left the group');
      final last = log.escalated.last;
      expect(last.layerId, seId);
      expect(last.anchorRow, LaneRowAddress(seId, 'position'));
      expect(last.spanRows, [
        LayerRowAddress(seId),
        LaneRowAddress(seId, seSoundGroupLaneId),
        LaneRowAddress(seId, seNameTagGroupLaneId),
        for (final laneId in seNameTagLaneDisplayOrder)
          LaneRowAddress(seId, laneId),
        LaneRowAddress(seId, 'anchor-point'),
        LaneRowAddress(seId, 'position'),
      ], reason: 'the display slice, top to bottom');
    });

    testWidgets('DOWN past the group\'s last member reaches the V row — '
        'the TrackRowAddress head the old resolver could not represent', (
      tester,
    ) async {
      final log = await pumpLanes(tester);
      expect(positionLane(), findsOneWidget);

      // Below position: scale (26), rotation (26), opacity (26), then the
      // V row. +114 from the press point lands inside the V row.
      final gesture = await tester.startGesture(
        tester.getCenter(positionLane()),
        kind: PointerDeviceKind.mouse,
      );
      await gesture.moveBy(const Offset(4, 114));
      await tester.pump();
      await gesture.up();
      await tester.pump();

      expect(log.escalated, isNotEmpty);
      expect(
        log.escalated.last.spanRows.last,
        TrackRowAddress(log.track.id),
        reason:
            'the cut row is a rail row like any other — the span may '
            'end on it (선택범위는 자유롭게)',
      );
    });

    testWidgets('IN-GROUP vertical reach hands the host the span to a real '
        'head lane — the stale hand-kept walk answered null for every SE '
        'anchor', (tester) async {
      final log = await pumpLanes(tester);
      expect(positionLane(), findsOneWidget);

      // One lane row down: scale (26px pitch).
      final gesture = await tester.startGesture(
        tester.getCenter(positionLane()),
        kind: PointerDeviceKind.mouse,
      );
      await gesture.moveBy(const Offset(4, 26));
      await tester.pump();
      await gesture.up();
      await tester.pump();

      expect(log.escalated, isEmpty, reason: 'never left the group');
      expect(log.inGroup.last.$1, 'position');
      expect(
        log.inGroup.last.$2,
        ['position', 'scale'],
        reason: 'the head lane resolves off the rows the panel draws, and '
            'the span runs to it',
      );
    });
  });

  group('selection unification (2026-07-29 real-device round)', () {
    Track trackWithSound(List<Cut> cuts) => Track(
      id: const TrackId('track-a'),
      name: 'Track A',
      cuts: cuts,
      seLayers: [
        createTrackSeLayer(trackId: const TrackId('track-a'), slot: 1),
      ],
    );

    testWidgets('dragging DOWN from an S row reports a POSITIVE row reach — '
        'the rail stacks S rows above the V row, and the real-device '
        'inversion lived exactly here', (tester) async {
      final selection = ValueNotifier<TrackFrameRangeSelection?>(null);
      addTearDown(selection.dispose);
      final spans = <List<TimelineRowAddress>>[];

      await _pumpStoryboardPanel(
        tester,
        _project([
          trackWithSound([_cut('cut-a', name: 'Cut A')]),
        ]),
        activeCutId: const CutId('cut-a'),
        onCutSelected: (_) {},
        seSelect: StoryboardSeSelectCallbacks(
          selectedRange: selection,
          onDrag:
              ({
                required LayerId layerId,
                required int anchorGlobalFrame,
                required int headGlobalFrame,
                TimelineRowAddress? anchorRow,
                List<TimelineRowAddress> spanRows = const [],
              }) {
                spans.add(spanRows);
              },
          onClear: () => selection.value = null,
        ),
      );

      final seRow = tester.getRect(
        find.byKey(
          ValueKey<String>(
            'storyboard-se-press-${seLayerIdForTrack(const TrackId('track-a'), 1)}',
          ),
        ),
      );
      // Press mid-row, then pull one full S-row height DOWNWARD — into the
      // V row sitting below.
      final gesture = await tester.startGesture(
        Offset(seRow.left + 8 * 3.0, seRow.top + seRow.height / 2),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      await gesture.moveBy(Offset(8 * 2.0, seRow.height));
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();

      expect(spans, isNotEmpty);
      expect(
        spans.last,
        [
          LayerRowAddress(seLayerIdForTrack(const TrackId('track-a'), 1)),
          const TrackRowAddress(TrackId('track-a')),
        ],
        reason:
            'downward on screen must reach the V row below — and now it '
            'arrives as the ROWS THEMSELVES, resolved from the painted '
            'heights, not a count derived from the anchor row\x27s own height '
            '(R9 #25)',
      );
    });

    testWidgets('the V row answers a select drag PAST its last cut: an '
        'empty cell out there is still a cell', (tester) async {
      final selection = ValueNotifier<TrackFrameRangeSelection?>(null);
      addTearDown(selection.dispose);
      final dragSteps = <(int, int)>[];

      await _pumpStoryboardPanel(
        tester,
        _singleTrackProject([
          _cut('cut-a', name: 'Cut A'),
          _cut('cut-b', name: 'Cut B'),
        ]),
        activeCutId: const CutId('cut-a'),
        onCutSelected: (_) {},
        cutSelect: StoryboardCutSelectCallbacks(
          selectedRange: selection,
          onDrag:
              ({
                required TrackId trackId,
                required int anchorGlobalFrame,
                required int headGlobalFrame,
                TimelineRowAddress? anchorRow,
                List<TimelineRowAddress> spanRows = const [],
              }) {
                dragSteps.add((anchorGlobalFrame, headGlobalFrame));
              },
          onClear: () => selection.value = null,
        ),
      );

      // Both cuts end at frame 48; press at frame 60, in the endless
      // runway where no block has ever been.
      final row = tester.getRect(
        find.byKey(
          const ValueKey<String>('storyboard-track-timeline-area-track-a'),
        ),
      );
      final gesture = await tester.startGesture(
        Offset(row.left + 8 * 60.0 + 4, row.center.dy),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      await gesture.moveBy(const Offset(8 * 6.0, 0));
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();

      expect(dragSteps, isNotEmpty);
      expect(dragSteps.first.$1, 60);
      expect(dragSteps.last.$2, 66);
    });

    // ↩️One row held both until I-73: the panels' gesture lay over the cut
    // block, and in a gap its press fell through to the cut-axis gesture
    // instead of dying (the real-device 「no selection where there is no cut
    // block」). They are two rows now, each with its own.
    testWidgets('the panels\' gesture claims only where the conte row HAS '
        'panels — and the V row\'s drag is the cut-axis one everywhere, a '
        'cut with panels included', (tester) async {
      final trackSelection = ValueNotifier<TrackFrameRangeSelection?>(null);
      final stripSelection = ValueNotifier<TimelineFrameRangeSelection?>(null);
      addTearDown(trackSelection.dispose);
      addTearDown(stripSelection.dispose);
      final cutDrags = <(int, int)>[];
      final stripDrags = <(LayerId, int, int)>[];

      await _pumpStoryboardPanel(
        tester,
        _singleTrackProject([
          _cut(
            'cut-a',
            name: 'Cut A',
            layers: [_animationLayer('anim-a'), _storyboardLayer('sb-a')],
          ),
          // A 10-frame gap before cut-b: frames 24..33 belong to no cut.
          _cut('cut-b', name: 'Cut B').copyWith(leadingGapFrames: 10),
        ]),
        activeCutId: const CutId('cut-a'),
        onCutSelected: (_) {},
        cutSelect: StoryboardCutSelectCallbacks(
          selectedRange: trackSelection,
          onDrag:
              ({
                required TrackId trackId,
                required int anchorGlobalFrame,
                required int headGlobalFrame,
                TimelineRowAddress? anchorRow,
                List<TimelineRowAddress> spanRows = const [],
              }) {
                cutDrags.add((anchorGlobalFrame, headGlobalFrame));
              },
          onClear: () => trackSelection.value = null,
        ),
        stripSelect: StoryboardStripSelectCallbacks(
          selection: stripSelection,
          onDrag:
              ({
                required LayerId layerId,
                required int anchorIndex,
                required int headIndex,
                LayerId? headLayerId,
              }) {
                stripDrags.add((layerId, anchorIndex, headIndex));
              },
          onClear: () {},
        ),
      );

      final blockA = cutBlockScreenRect(tester, 'cut-a');
      final conteRow = conteRowRect(tester, 'track-a');

      Future<void> dragFrom(double frame, double y) async {
        stripDrags.clear();
        cutDrags.clear();
        final gesture = await tester.startGesture(
          Offset(blockA.left + 8 * frame, y),
          kind: PointerDeviceKind.mouse,
        );
        await tester.pump();
        await gesture.moveBy(const Offset(8 * 4.0, 0));
        await tester.pump();
        await gesture.up();
        await tester.pumpAndSettle();
      }

      // The conte row over the cut — it has a storyboard layer: the panels'
      // gesture owns the drag.
      await dragFrom(4, conteRow.center.dy);
      expect(stripDrags, isNotEmpty);
      expect(stripDrags.last.$1, const LayerId('sb-a'));
      expect(cutDrags, isEmpty);

      // The conte row in the gap: it holds nothing there, and no cut is
      // swept from this row.
      await dragFrom(28, conteRow.center.dy);
      expect(stripDrags, isEmpty);
      expect(cutDrags, isEmpty);

      // The V row over the same cut, on its pictures: the cut's — 「선택도
      // 내부 콘티쪽 조작해도 … 컷 선택만 되도록」.
      await dragFrom(4, blockA.center.dy);
      expect(stripDrags, isEmpty);
      expect(cutDrags, isNotEmpty);
      expect(cutDrags.first.$1, 4);

      // …and in the gap, a cut-axis run all the same.
      await dragFrom(28, blockA.center.dy);
      expect(stripDrags, isEmpty);
      expect(cutDrags, isNotEmpty);
      expect(cutDrags.first.$1, 28);
    });

    // 🗣️H75 (유저 2026-11-24): 「콘티레이어도 동일하게 싱크어태치랑 블록
    // 그림교체라던가 가능하게. 제발 이런거 별개규칙 만들지않고 통일」 — the
    // panels name the row a hand goes to, as the timeline's rows do: the
    // move's trades and the band over the rows are the session's own.
    // ↩️None was named (「a cut has exactly one conte layer」, 07-27).
    testWidgets('🎯the panels name the conte row a hand goes to — a sweep\'s '
        'head and a move\'s landing, a synced row\'s above the conte '
        '(H75)', (tester) async {
      const conte = LayerId('sb-a');
      const synced = LayerId('sb-a-over');
      final stripSelection = ValueNotifier<TimelineFrameRangeSelection?>(null);
      addTearDown(stripSelection.dispose);
      final heads = <LayerId?>[];
      final landings = <LayerId?>[];

      await _pumpStoryboardPanel(
        tester,
        _singleTrackProject([
          _cut(
            'cut-a',
            name: 'Cut A',
            layers: [
              _animationLayer('anim-a'),
              _storyboardLayer(conte.value),
              _storyboardLayer(synced.value).copyWith(
                attachedToLayerId: conte,
                attachedPlacement: AttachedPlacement.above,
                attachedMode: AttachedMode.synced,
              ),
            ],
          ),
        ]),
        activeCutId: const CutId('cut-a'),
        onCutSelected: (_) {},
        stripSelect: StoryboardStripSelectCallbacks(
          selection: stripSelection,
          onDrag:
              ({
                required LayerId layerId,
                required int anchorIndex,
                required int headIndex,
                LayerId? headLayerId,
              }) {
                heads.add(headLayerId);
              },
          onClear: () {},
          move: StoryboardRangeMoveCallbacks(
            onBegin: (_, _) => true,
            onUpdate: (_, targetLayerId) => landings.add(targetLayerId),
            onEnd: () {},
            onCancel: () {},
          ),
        ),
      );

      final blockA = cutBlockScreenRect(tester, 'cut-a');
      final conteRow = conteRowRect(tester, 'track-a');
      final syncedRow = conteRowRect(tester, 'track-a-conte+1');
      final up = syncedRow.center.dy - conteRow.center.dy;
      expect(up, lessThan(0), reason: 'fixture: the synced row is above');

      Future<void> dragFrom(double frame, double rise) async {
        final gesture = await tester.startGesture(
          Offset(blockA.left + 8 * frame, conteRow.center.dy),
          kind: PointerDeviceKind.mouse,
        );
        await tester.pump();
        await gesture.moveBy(const Offset(8 * 4.0, 0));
        await tester.pump();
        await gesture.moveBy(Offset(0, rise));
        await tester.pump();
        await gesture.up();
        await tester.pumpAndSettle();
      }

      await dragFrom(4, up);
      expect(heads, isNotEmpty);
      expect(heads.last, synced, reason: 'the sweep ended on the synced row');

      stripSelection.value = const TimelineFrameRangeSelection(
        layerId: conte,
        startIndex: 0,
        endIndexExclusive: 24,
      );
      await tester.pump();
      await dragFrom(4, 0);
      expect(landings, isNotEmpty);
      expect(landings.last, conte, reason: 'along its own row, as a row does');

      landings.clear();
      await dragFrom(4, up);
      expect(landings, isNotEmpty);
      expect(landings.last, synced, reason: 'the hand went up to it');
    });

    // 🗣️H111 (유저 2026-11-30): 「심플하게 커서가 다른블록에 닿으면」 — a
    // trade of pictures asks the block under the hand, so a move is told the
    // frame it was grabbed at: on the panels, a frame of the cut's OWN axis,
    // the axis the strip's selection is stated on.
    testWidgets('🎯a move on the panels is told the frame it was grabbed '
        'at, on its cut\'s own axis (H111)', (tester) async {
      const conte = LayerId('sb-b');
      final stripSelection = ValueNotifier<TimelineFrameRangeSelection?>(
        const TimelineFrameRangeSelection(
          layerId: conte,
          startIndex: 0,
          endIndexExclusive: 24,
        ),
      );
      addTearDown(stripSelection.dispose);
      final grabs = <(LayerId, int)>[];

      await _pumpStoryboardPanel(
        tester,
        _singleTrackProject([
          _cut(
            'cut-a',
            name: 'Cut A',
            layers: [_animationLayer('anim-a'), _storyboardLayer('sb-a')],
          ),
          _cut(
            'cut-b',
            name: 'Cut B',
            layers: [_animationLayer('anim-b'), _storyboardLayer(conte.value)],
          ),
        ]),
        activeCutId: const CutId('cut-b'),
        onCutSelected: (_) {},
        stripSelect: StoryboardStripSelectCallbacks(
          selection: stripSelection,
          onDrag:
              ({
                required LayerId layerId,
                required int anchorIndex,
                required int headIndex,
                LayerId? headLayerId,
              }) {},
          onClear: () {},
          move: StoryboardRangeMoveCallbacks(
            onBegin: (layerId, frame) {
              grabs.add((layerId, frame));
              return true;
            },
            onUpdate: (_, _) {},
            onEnd: () {},
            onCancel: () {},
          ),
        ),
      );

      final blockB = cutBlockScreenRect(tester, 'cut-b');
      final conteRow = conteRowRect(tester, 'track-a');
      final gesture = await tester.startGesture(
        Offset(blockB.left + 8 * 5 + 4, conteRow.center.dy),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      await gesture.moveBy(const Offset(8 * 4.0, 0));
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();

      expect(
        grabs,
        [(conte, 5)],
        reason: 'the sixth frame of cut B — the track\'s thirtieth',
      );
    });

    testWidgets('the range selection draws the timeline\'s ONE band across '
        'its spanned rows — S row top to V row bottom, rounded and '
        'bordered', (tester) async {
      final selection = ValueNotifier<TrackFrameRangeSelection?>(null);
      addTearDown(selection.dispose);
      const seLayerId = LayerId('track-a-se-1');

      await _pumpStoryboardPanel(
        tester,
        _project([
          trackWithSound([_cut('cut-a', name: 'Cut A')]),
        ]),
        activeCutId: const CutId('cut-a'),
        onCutSelected: (_) {},
        cutSelect: StoryboardCutSelectCallbacks(
          selectedRange: selection,
          onDrag:
              ({
                required TrackId trackId,
                required int anchorGlobalFrame,
                required int headGlobalFrame,
                TimelineRowAddress? anchorRow,
                List<TimelineRowAddress> spanRows = const [],
              }) {},
          onClear: () => selection.value = null,
        ),
      );

      expect(
        find.byKey(const ValueKey<String>('storyboard-frame-range-selection')),
        findsNothing,
      );

      selection.value = const TrackFrameRangeSelection(
        trackId: TrackId('track-a'),
        anchorRow: LayerRowAddress(seLayerId),
        rows: [LayerRowAddress(seLayerId), TrackRowAddress(TrackId('track-a'))],
        startFrame: 0,
        endFrameExclusive: 24,
      );
      await tester.pump();

      final band = tester.getRect(
        find.byKey(const ValueKey<String>('storyboard-frame-range-selection')),
      );
      final seRow = tester.getRect(
        find.byKey(const ValueKey<String>('storyboard-se-press-track-a-se-1')),
      );
      final vRow = tester.getRect(
        find.byKey(
          const ValueKey<String>('storyboard-track-timeline-area-track-a'),
        ),
      );
      expect(band.top, moreOrLessEquals(seRow.top, epsilon: 0.01));
      expect(band.bottom, moreOrLessEquals(vRow.bottom, epsilon: 0.01));
      expect(band.left, moreOrLessEquals(vRow.left, epsilon: 0.01));
      expect(band.width, moreOrLessEquals(8.0 * 24, epsilon: 0.01));
    });
  });

  group('R27 #14 — the LANE selection draws the same band on the rail', () {
    testWidgets('a lane span bands exactly the spanned lane row at the '
        'selection\'s own frames, and nothing when there is none', (
      tester,
    ) async {
      final track = Track(
        id: const TrackId('track-a'),
        name: 'Track A',
        cuts: [_cut('cut-a', name: 'Cut A')],
        seLayers: [
          createTrackSeLayer(trackId: const TrackId('track-a'), slot: 1),
        ],
      );
      final laneSelection = ValueNotifier<TimelineLaneSelection?>(null);
      addTearDown(laneSelection.dispose);
      await _pumpStoryboardPanel(
        tester,
        _project([track]),
        activeCutId: const CutId('cut-a'),
        onCutSelected: (_) {},
        // An S row's twirl is its SE row's, and its groups key like the
        // timeline's (F-101 · F-360).
        expandedLaneLayerIds: {track.seLayers.single.id},
        expandedLaneGroupKeys: {
          laneGroupKey(
            track.seLayers.single.id,
            seNameTagGroupLaneId,
          ),
        },
        laneRange: TimelineLaneRangeHooks(
          selection: laneSelection,
          onSelectUpdate: (_, _, _, _, _) {},
          onTapAt: (_, _, _) {},
          onTapClear: () {},
          moveLands: (_) => true,
          onMoveBegin: () => false,
          onMoveUpdate: (_, {stretch, values, landings}) {},
          onMoveEnd: () {},
          onMoveCancel: () {},
        ),
      );
      const bandKey = ValueKey<String>('storyboard-lane-range-selection');
      expect(find.byKey(bandKey), findsNothing);

      laneSelection.value = TimelineLaneSelection(
        layerId: track.seLayers.single.id,
        laneId: 'position',
        startIndex: 2,
        endIndexExclusive: 6,
      );
      await tester.pump();

      final band = tester.getRect(find.byKey(bandKey));
      final laneRow = tester.getRect(
        find.byKey(const ValueKey<String>('storyboard-se-lane-row-0-1-position')),
      );
      expect(band.top, moreOrLessEquals(laneRow.top, epsilon: 0.01));
      expect(band.bottom, moreOrLessEquals(laneRow.bottom, epsilon: 0.01));
      expect(band.left, moreOrLessEquals(laneRow.left + 8.0 * 2, epsilon: 0.01));
      expect(band.width, moreOrLessEquals(8.0 * 4, epsilon: 0.01));
    });
  });
}

Future<void> _pumpStoryboardPanel(
  WidgetTester tester,
  Project project, {
  required CutId activeCutId,
  required ValueChanged<CutId> onCutSelected,
  StoryboardStripEdgeCallbacks? stripEdges,
  StoryboardCutMoveCallbacks? cutMove,
  StoryboardCutSelectCallbacks? cutSelect,
  StoryboardSeSelectCallbacks? seSelect,
  StoryboardStripSelectCallbacks? stripSelect,
  StoryboardMovieEndCallbacks? movieEnd,
  TimelineLaneRangeHooks? laneRange,
  Set<LayerId> expandedLaneLayerIds = const {},
  Set<String> expandedLaneGroupKeys = const {},
  ValueChanged<TrackId>? onSelectTrack,
  int? playheadGlobalFrame,
  ValueChanged<int>? onSeekGlobalFrame,
  ValueChanged<int>? onScrubGlobalFrame,
  VoidCallback? onScrubEnd,
  StoryboardThumbnailResolver? thumbnailFor,
  double pixelsPerFrame = 8,
  ValueListenable<double>? pixelsPerFrameListenable,
  FrameRulerView rulerView = FrameRulerView.frames,
  ProjectFrameRate projectFrameRate = ProjectFrameRate.fps24,
  ScrollBehavior? scrollBehavior,
  void Function(TrackId trackId, int globalFrame)? onEditCutBlock,
  void Function(TrackId trackId, LayerId layerId, int globalFrame)?
  onEditConteBlock,
  Size surface = const Size(1400, 600),
}) async {
  // The rail matches the timeline's — 372 in UI-R5, 434 since the user
  // unified the two widths (2026-08-04), 443 since the OPAC column widened
  // (2026-09-25) — so the surface must stay wide
  // enough to keep every cut block of the three-cut fixtures on screen.
  await tester.binding.setSurfaceSize(surface);
  addTearDown(() => tester.binding.setSurfaceSize(null));

  await tester.pumpWidget(
    MaterialApp(
      scrollBehavior: scrollBehavior,
      home: Scaffold(
        body: StoryboardPanel(
          project: project,
          stoodCut: ValueNotifier<CutId?>(activeCutId),
          // The HOST's landing verb, stood in for: a cells press states a
          // row and a frame, and the seek behind it is what picks the cut
          // (a frame in a gap picks none). These tests keep asserting on
          // the cut so the press contract stays readable as "this cut".
          onRowFramePress: (row, globalFrame) {
            for (final entry in buildStoryboardTimelineLayout(project)) {
              if (row == TrackRowAddress(entry.trackId) &&
                  globalFrame >= entry.startFrame &&
                  globalFrame < entry.endFrame) {
                onCutSelected(entry.cutId);
                return;
              }
            }
          },
          stripEdges: stripEdges,
          cutMove: cutMove,
          cutSelect: cutSelect,
          seSelect: seSelect,
          stripSelect: stripSelect,
          movieEnd: movieEnd,
          laneRange: laneRange,
          expandedLaneLayerIds: expandedLaneLayerIds,
          expandedLaneGroupKeys: expandedLaneGroupKeys,
          onSelectTrack: onSelectTrack,
          playheadFrame: playheadGlobalFrame == null
              ? null
              : ValueNotifier<int?>(playheadGlobalFrame),
          onSeekGlobalFrame: onSeekGlobalFrame,
          onScrubGlobalFrame: onScrubGlobalFrame,
          onScrubEnd: onScrubEnd,
          thumbnails: thumbnailFor == null
              ? null
              : fixedThumbnails(thumbnailFor),
          pixelsPerFrame: pixelsPerFrame,
          pixelsPerFrameListenable: pixelsPerFrameListenable,
          rulerView: rulerView,
          projectFrameRate: projectFrameRate,
          onEditCutBlock: onEditCutBlock,
          onEditConteBlock: onEditConteBlock,
        ),
      ),
    ),
  );
}

/// Where the tracks stand scrolled — read off the scroller, as a row that
/// leaves the view is no longer built (`TimelineRowEdges.window`).
ScrollPosition _tracksScroll(WidgetTester tester) => tester
    .state<ScrollableState>(
      find
          .descendant(
            of: find.byKey(
              const ValueKey<String>('storyboard-vertical-viewport'),
            ),
            matching: find.byType(Scrollable),
          )
          .first,
    )
    .position;

Project _singleTrackProject(List<Cut> cuts) {
  return _project([
    Track(id: const TrackId('track-a'), name: 'Track A', cuts: cuts),
  ]);
}

Project _project(List<Track> tracks) {
  return Project(
    id: const ProjectId('project-storyboard-interactions'),
    name: 'Project Storyboard Interactions',
    createdAt: DateTime.utc(2026, 6, 21),
    tracks: tracks,
  );
}

Cut _cut(
  String id, {
  required String name,
  List<Layer>? layers,
  int duration = 24,
}) {
  return Cut(
    id: CutId(id),
    name: name,
    duration: duration,
    canvasSize: const CanvasSize(width: 1280, height: 720),
    layers: layers ?? [_animationLayer('animation-$id')],
  );
}

Layer _animationLayer(String id) {
  return _layer(id, LayerKind.animation, name: 'Animation $id');
}

Layer _storyboardLayer(String id) {
  return _layer(id, LayerKind.storyboard, name: 'Storyboard $id');
}

Layer _layer(String id, LayerKind kind, {required String name}) {
  return Layer(
    id: LayerId(id),
    name: name,
    kind: kind,
    frames: [Frame(id: FrameId('frame-$id'), duration: 1)],
  );
}
