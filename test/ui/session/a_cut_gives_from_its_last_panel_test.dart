import 'package:anicel/src/models/attached_mode.dart';
import 'package:anicel/src/models/attached_placement.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/storyboard_panel_slots.dart';
import 'package:anicel/src/models/timeline_coverage.dart'
    show TimelineBlockEdge;
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/timeline/length_windows.dart';
import 'package:anicel/src/ui/timeline/timeline_drag_preview.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/number_pad_keyboard.dart';

/// 🗣️F-756 (유저 2026-12-30): 「패널길이변경은 지금처럼, 컷길이 변경은 엄청
/// 줄이면 마지막패널부터 길이 줄이기 시작해서 줄일수있는만큼 최대한 줄이도록.
/// 패널갯수가 3개면 각각 1코마가 최소한이니까 컷 길이를 최소한으로 0+1으로
/// 줄여버리면 0+3정도가 된다거나? 아니면 알아서 최소길이 계산해서 컷길이
/// 조절하는창에서 0+3을 최소 조절가능숫자로 한다거나」.
void main() {
  Layer conte(Map<int, int> panels) => Layer(
    id: const LayerId('conte'),
    name: 'conte',
    kind: LayerKind.storyboard,
    frames: [
      for (final start in panels.keys)
        Frame(id: FrameId('panel-$start'), duration: 1),
    ],
    timeline: {
      for (final MapEntry(key: start, value: length) in panels.entries)
        start: TimelineExposure.drawing(
          FrameId('panel-$start'),
          length: length,
        ),
    },
  );

  Cut cutOf(String id, int duration, [List<Layer> layers = const []]) => Cut(
    id: CutId(id),
    name: id,
    duration: duration,
    canvasSize: const CanvasSize(width: 640, height: 360),
    layers: layers,
  );

  /// a: three panels of four, five and three frames, and b glued behind it.
  EditorSessionManager threePanels([List<Layer> riding = const []]) {
    final session = EditorSessionManager(
      initialProject: Project(
        id: const ProjectId('three'),
        name: 'Three',
        createdAt: DateTime.utc(2026, 12, 30),
        tracks: [
          Track(
            id: const TrackId('t'),
            name: 'V1',
            cuts: [
              cutOf('a', 12, [
                conte({0: 4, 4: 5, 9: 3}),
                ...riding,
              ]),
              cutOf('b', 6),
            ],
          ),
        ],
      ),
    );
    addTearDown(session.dispose);
    session.selectCut(const CutId('a'));
    return session;
  }

  Cut a(EditorSessionManager session) => session.cutById(const CutId('a'))!;

  List<int> panelsOf(Cut cut) => [
    for (final exposure in cut.layers.single.timeline.values)
      if (!exposure.ghost) exposure.length!,
  ];

  void dragTheEnd(EditorSessionManager session, int by) {
    expect(
      session.edgeDrag.beginCutEdgeDrag(
        cutId: const CutId('a'),
        edge: TimelineBlockEdge.end,
      ),
      isTrue,
    );
    session.edgeDrag.updateCutEdgeDrag(by);
    session.edgeDrag.endCutEdgeDrag();
  }

  test('the last panel gives first, down to the frame it keeps, then the one '
      'before it — and takes all of a growth', () {
    for (final (total, left) in [
      (15, [4, 5, 6]),
      (12, [4, 5, 3]),
      (10, [4, 5, 1]),
      (9, [4, 4, 1]),
      (6, [4, 1, 1]),
      (4, [2, 1, 1]),
      (3, [1, 1, 1]),
    ]) {
      expect(panelsEndingAt([4, 5, 3], total), left, reason: '$total');
    }
  });

  // Every way a CUT's length is set: its end dragged (the strip's and the
  // timeline's end line begin the one drag), a comma pressed on its block,
  // the length asked for in the window.
  final ways = <String, void Function(EditorSessionManager session, int to)>{
    'its end dragged': (session, to) => dragTheEnd(session, to - 12),
    'its length set': (session, to) =>
        session.edgeDrag.setCutLength(a(session), to),
  };
  for (final MapEntry(key: way, value: set) in ways.entries) {
    test('🎯$way short, the panels give from the last back, each keeping a '
        'frame; the cut behind rides its end; one undo', () {
      for (final (to, left) in [
        (15, [4, 5, 6]),
        (9, [4, 4, 1]),
        (1, [1, 1, 1]),
      ]) {
        final session = threePanels();
        final undos = session.historyManager.undoCount;
        final cels = [for (final cel in a(session).layers.single.frames) cel.id];
        set(session, to);

        expect(panelsOf(a(session)), left, reason: '$to');
        expect(a(session).duration, left.fold<int>(0, (sum, l) => sum + l));
        expect(session.cutById(const CutId('b'))!.leadingGapFrames, 0);
        expect(
          [for (final cel in a(session).layers.single.frames) cel.id],
          cels,
          reason: 'no panel goes',
        );
        expect(session.historyManager.undoCount, undos + 1);
        session.historyManager.undo();
        expect(panelsOf(a(session)), [4, 5, 3]);
        expect(a(session).duration, 12);
      }
    });
  }

  test('while the end is dragged the panels are shown as the release leaves '
      'them, and a drag let go of leaves them be', () {
    final session = threePanels();
    session.edgeDrag.beginCutEdgeDrag(
      cutId: const CutId('a'),
      edge: TimelineBlockEdge.end,
    );
    session.edgeDrag.updateCutEdgeDrag(-7);
    final shown = projectWithTimelineDragPreview(
      session.repository.requireProject(),
      session.dragPreview.value,
    ).tracks.single.cuts.first;
    expect(panelsOf(shown), [3, 1, 1]);
    expect(shown.duration, 5);
    session.edgeDrag.updateCutEdgeDrag(-2);
    session.edgeDrag.cancelCutEdgeDrag();
    expect(panelsOf(a(session)), [4, 5, 3]);
  });

  test('a panel\'s own length is still the panel\'s alone: the last one\'s '
      'grip stops at its one frame', () {
    final session = threePanels();
    session.edgeDrag.beginStoryboardCommaDrag(
      cutId: const CutId('a'),
      blockStartIndex: 9,
    );
    session.edgeDrag.updateCutEdgeDrag(-7);
    session.edgeDrag.endCutEdgeDrag();
    expect(panelsOf(a(session)), [4, 5, 1]);
    expect(a(session).duration, 10);
  });

  test('the row riding the conte gives as the conte does, and the one with '
      'the most blocks says how short the cut may be', () {
    final riding = Layer(
      id: const LayerId('riding'),
      name: 'riding',
      kind: LayerKind.storyboard,
      attachedToLayerId: const LayerId('conte'),
      attachedPlacement: AttachedPlacement.above,
      attachedMode: AttachedMode.free,
      frames: [
        for (var i = 0; i < 4; i += 1)
          Frame(id: FrameId('r$i'), duration: 1),
      ],
      timeline: {
        for (var i = 0; i < 4; i += 1)
          i * 3: TimelineExposure.drawing(FrameId('r$i'), length: 3),
      },
    );
    final session = threePanels([riding]);
    session.edgeDrag.setCutLength(a(session), 1);
    final [conteRow, ridingRow] = a(session).layers;
    int endOf(Layer row) => [
      for (final entry in row.timeline.entries)
        if (!entry.value.ghost) entry.key + entry.value.length!,
    ].last;
    expect(a(session).duration, 4);
    expect(
      [
        for (final entry in ridingRow.timeline.entries)
          if (!entry.value.ghost) entry.value.length,
      ],
      [1, 1, 1, 1],
    );
    expect(endOf(conteRow), 4);
  });

  Finder keyed(String key) => find.byKey(ValueKey<String>(key));

  /// The window that asks cut a's length, its count given in frames.
  Future<void> openTheWindow(
    WidgetTester tester,
    EditorSessionManager session,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => askCutLength(context, session, a(session)),
            child: const SizedBox(),
          ),
        ),
      ),
    );
    await tester.tap(find.byType(TextButton));
    await tester.pumpAndSettle();
    await tester.tap(keyed('cut-end-line-entry-frames'));
    await tester.pump();
  }

  testWidgets('🎯the window of the cut\'s length goes no shorter than its '
      'panels: given short on the pad or stepped down, that many are '
      'applied', (tester) async {
    final session = threePanels();
    await openTheWindow(tester, session);

    await typeOnThePad(tester, 'cut-end-line-field', '1');
    expect(
      find.descendant(
        of: keyed('cut-end-line-field'),
        matching: find.text('3'),
      ),
      findsOneWidget,
      reason: 'the least it may be',
    );
    await tester.tap(keyed('cut-end-line-field-step-down'));
    await tester.pump();
    await tester.tap(keyed('cut-end-line-apply'));
    await tester.pumpAndSettle();
    expect(panelsOf(a(session)), [1, 1, 1]);
  });

  testWidgets('and typed short on the keyboard, that many are applied', (
    tester,
  ) async {
    for (final short in [
      LogicalKeyboardKey.digit1,
      LogicalKeyboardKey.digit0,
    ]) {
      final session = threePanels();
      await openTheWindow(tester, session);

      await tester.sendKeyEvent(short);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();

      expect(keyed('cut-end-line-dialog'), findsNothing);
      expect(panelsOf(a(session)), [1, 1, 1], reason: short.keyLabel);
    }
  });
}
