import 'dart:collection';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/block_marker.dart';
import 'package:anicel/src/models/camera_instruction.dart';
import 'package:anicel/src/models/ruler_marker.dart' show RulerMarkerColor;
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/session/layer_marks.dart';
import 'package:anicel/src/ui/session/panel_block_markers.dart';
import 'package:anicel/src/ui/session/transitions.dart';
import 'package:anicel/src/ui/timeline/instance_editor_commands.dart'
    show activateCellEditor;
import 'package:anicel/src/ui/timeline/marker_commands.dart'
    show editBlockMarkerAt;
import '../../helpers/a_cut_with_a_drawing_row.dart';

/// 🗣️I-186-Q2 (유저 2026-12-04): 「블록이 있는 모든 행(SE · 연출 · 트랜지션
/// 포함)」 — the transition row's blocks are its stored spans, kept on the
/// TRACK's axis. The cut's row is a projection of it: a marker pressed,
/// opened or dragged there stands on the track's cell the cut shows, in a
/// span the cut may edit — an O.L's mark is the storyboard's (유저
/// 2026-09-26) — as the comma's cursor finds it
/// (`StoryboardCursor.timelineCursorBlockOrNull`).
///
/// Every case stands in the SECOND cut, where the track's frames and the
/// cut's differ.
///
/// The collaborators the law lives in — named so `tool/mutation_run.dart`
/// runs this file for each of them.
LayerMarks marksOf(EditorSessionManager session) => session.layerMarks;

PanelBlockMarkers panelOf(EditorSessionManager session) =>
    session.layerMarks.timelinePanel;

Transitions transitionsOf(EditorSessionManager session) =>
    session.transitions;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late EditorSessionManager session;
  late int cut2;

  setUp(() {
    session = EditorSessionManager(initialProject: createDefaultProject());
    createCutWithADrawingRow(session);
    cut2 = session.activeCutGlobalStartFrame;
    expect(cut2, greaterThan(0), reason: '⛔premise: past the first cut');
  });
  tearDown(() => session.dispose());

  /// The track's transition spans' markers, by the track's frame.
  Map<int, BlockMarker> markers() => {
    for (final MapEntry(key: start, value: span)
        in session.activeTrack.transitionLayer.instructions.entries)
      for (final MapEntry(key: offset, value: marker) in span.markers.entries)
        start + offset: marker,
  };

  /// A fade over the cut's frames 2..5, stood on in the cut's row at
  /// [localFrame].
  void fadeStoodOnAt(int localFrame) {
    transitionsOf(session).updateTransitionInstructions(
      SplayTreeMap<int, InstructionEvent>.from({
        cut2 + 2: const InstructionEvent(instructionId: 'fi', length: 4),
      }),
    );
    session.selectLayer(session.activeTrack.transitionLayer.id);
    session.selectFrameIndex(localFrame);
  }

  test('the button lights on a span the cut shows, and the press puts the '
      'marker on the track\'s cell under the cursor, as ONE undo step', () {
    fadeStoodOnAt(3);

    expect(marksOf(session).canToggleMarkerAtCurrentFrame, isTrue);
    marksOf(session).toggleMarkerAtCurrentFrame(RulerMarkerColor.pink);

    expect(markers(), {
      cut2 + 3: const BlockMarker(color: RulerMarkerColor.pink),
    });
    session.undo();
    expect(markers(), isEmpty, reason: 'one press, one step');
  });

  test('on a cell no span covers, the button is dark', () {
    fadeStoodOnAt(7);

    expect(marksOf(session).canToggleMarkerAtCurrentFrame, isFalse);
  });

  test('an O.L\'s mark is drawn here and edited on the storyboard: dark, '
      'and left alone', () {
    transitionsOf(session).updateTransitionInstructions(
      SplayTreeMap<int, InstructionEvent>.from({
        cut2 - 4: const InstructionEvent(instructionId: 'ol', length: 8),
      }),
    );
    session.selectLayer(session.activeTrack.transitionLayer.id);
    session.selectFrameIndex(1);
    expect(
      transitionsOf(session).transitionShownInCutAt(1),
      isTrue,
      reason: '⛔premise: the cut draws the mark under the cursor',
    );

    expect(marksOf(session).canToggleMarkerAtCurrentFrame, isFalse);
    marksOf(session).toggleMarkerAtCurrentFrame(RulerMarkerColor.pink);
    expect(markers(), isEmpty);
    expect(
      panelOf(session).markerAt(session.activeTrack.transitionLayer.id, 1),
      isNull,
      reason: 'nor is one read there',
    );
  });

  /// A fade over the cut's frames 2..5 with a marker on its second cell —
  /// the cut's 3.
  void fadeWithAMarker() =>
      transitionsOf(session).updateTransitionInstructions(
        SplayTreeMap<int, InstructionEvent>.from({
          cut2 + 2: const InstructionEvent(
            instructionId: 'fi',
            length: 4,
            markers: {1: BlockMarker()},
          ),
        }),
      );

  test('🗣️I-202: a marker pressed in the cut is read and written on the '
      'track\'s cell the cut shows — its window\'s note, its Delete — each '
      'ONE undo step', () {
    fadeWithAMarker();
    final row = session.activeTrack.transitionLayer.id;

    expect(panelOf(session).markerAt(row, 3), const BlockMarker());
    expect(panelOf(session).markerAt(row, 4), isNull);

    panelOf(session).setMarkerAt(row, 3, const BlockMarker(text: 'ここ'));
    expect(markers(), {cut2 + 3: const BlockMarker(text: 'ここ')});
    panelOf(session).setMarkerAt(row, 3, null);
    expect(markers(), isEmpty);
    session.undo();
    expect(markers(), {cut2 + 3: const BlockMarker(text: 'ここ')});
    session.undo();
    expect(markers(), {cut2 + 3: const BlockMarker()});

    panelOf(session).setMarkerAt(row, 4, const BlockMarker(text: 'x'));
    expect(
      markers(),
      {cut2 + 3: const BlockMarker()},
      reason: 'a cell that holds none is given none',
    );
  });

  testWidgets('🗣️I-202: the marker\'s own window writes its note on the '
      'track\'s cell — and the span\'s window holds no marker of its own', (
    tester,
  ) async {
    fadeWithAMarker();
    final row = session.activeTrack.transitionLayer.id;
    late BuildContext context;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (inner) {
              context = inner;
              return const SizedBox.expand();
            },
          ),
        ),
      ),
    );

    final marking = editBlockMarkerAt(context, panelOf(session), row, 3);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey<String>('block-marker-text-field')),
      'ここ',
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('instance-edit-ok-button')),
    );
    await tester.pumpAndSettle();
    await marking;
    expect(markers(), {cut2 + 3: const BlockMarker(text: 'ここ')});

    session.selectLayer(row);
    session.selectFrameIndex(3);
    final editing = activateCellEditor(
      context,
      session,
      layerId: row,
      frameIndex: 3,
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>('instance-edit-ok-button')),
      findsOneWidget,
      reason: '⛔premise: the span\'s window stands',
    );
    expect(
      find.byKey(const ValueKey<String>('block-marker-text-field')),
      findsNothing,
      reason: '「블록쪽만 더블클릭된거면 마커편집창 없애고 예전처럼 이름편집만」',
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('instance-edit-cancel-button')),
    );
    await tester.pumpAndSettle();
    await editing;
  });

  test('a marker dragged in the cut moves cell by cell on the track\'s row, '
      'and stays put over a cell no span it may edit covers', () {
    fadeStoodOnAt(3);
    marksOf(session).toggleMarkerAtCurrentFrame(RulerMarkerColor.yellow);
    final transitionRow = session.activeTrack.transitionLayer.id;

    expect(panelOf(session).beginDrag(transitionRow, 3), isTrue);
    panelOf(session).updateDrag(1);
    panelOf(session).updateDrag(4);
    panelOf(session).endDrag();

    expect(
      markers(),
      {cut2 + 4: const BlockMarker()},
      reason: 'past the span\'s end (cut 6) it stood where it last could',
    );
    session.undo();
    expect(markers(), {cut2 + 3: const BlockMarker()}, reason: 'one step');
  });
}
