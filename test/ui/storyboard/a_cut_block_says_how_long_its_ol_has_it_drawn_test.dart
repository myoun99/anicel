import 'package:anicel/src/models/app_language.dart';
import 'package:anicel/src/models/camera_instruction.dart'
    show CameraInstructionMarkType, InstructionEvent;
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/layer_section_defaults.dart'
    show transitionLayerIdForTrack;
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/storyboard_timeline_layout.dart';
import 'package:anicel/src/models/timeline_coverage.dart'
    show TimelineBlockEdge;
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/models/transition_geometry.dart'
    show TransitionSpan;
import 'package:anicel/src/ui/conte/conte_words_in.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/storyboard_cut_blocks_painter.dart';
import 'package:anicel/src/ui/timeline/frame_ruler_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/storyboard_host.dart';
import '../storyboard_cut_block_probe.dart';
import '../timeline/timeline_frame_geometry_probe.dart';

/// 🗣️F-755 (유저 2026-12-29): 「콘티패널, 컷블록. ol넣으면 컷블록의
/// 오른쪽아래 초수 쓰는곳에 ol포함한 샤쿠도 적도록. 공간있으면
/// 콘티용지패널이랑 동일하게 2+12 OL포함길이 (3+6) 이렇게 쓰고, 부족하면
/// OL포함길이 없애고 2+12 (3+6) 이렇게 쓰도록」.
void main() {
  const trackId = TrackId('t1');

  Cut cut(String id, int frames) => Cut(
    id: CutId(id),
    name: id,
    duration: frames,
    canvasSize: const CanvasSize(width: 64, height: 36),
    layers: [Layer(id: LayerId('cel-$id'), name: 'A', frames: const [])],
  );

  /// Cuts of 60, 48 and 24 frames, the first two joined by an O.L of 36
  /// that runs 18 frames past the line between them on each side.
  final project = Project(
    id: const ProjectId('p'),
    name: 'P',
    createdAt: DateTime.utc(2026, 12, 29),
    tracks: [
      Track(
        id: trackId,
        name: 'T',
        cuts: [cut('1', 60), cut('2', 48), cut('3', 24)],
        transitionLayer: Layer(
          id: transitionLayerIdForTrack(trackId),
          name: 'Transition',
          frames: const [],
          timeline: const {},
          kind: LayerKind.transition,
          instructions: const {
            42: InstructionEvent(instructionId: 'ol', length: 36),
          },
        ),
      ),
    ],
  );

  String wordOf(EditorSessionManager session) => conteWordsIn(
    session.languageSettings.value.notationLanguage,
  ).olLength;

  List<String?> printed(WidgetTester tester) {
    final painter = cutBlocksPainter(tester);
    return [
      for (final block in painter.blocks()) painter.lengthPrintedOn(block),
    ];
  }

  Future<EditorSessionManager> pump(WidgetTester tester) => pumpStoryboardHost(
    tester,
    project,
    pixelsPerFrame: 8,
    rulerView: FrameRulerView.secondsPlusFrames,
  );

  testWidgets('a cut its O.L draws longer says that length after its own, in '
      'the conte sheet\'s word — and a cut without one says its own alone', (
    tester,
  ) async {
    final session = await pump(tester);
    final word = wordOf(session);

    expect(word, isNotEmpty, reason: 'premise');
    expect(printed(tester), [
      '2+12 $word (3+6)',
      '2+0 $word (2+18)',
      '1+0',
    ]);
  });

  testWidgets('the word is the notation language\'s, and changes with it', (
    tester,
  ) async {
    final session = await pump(tester);
    final before = wordOf(session);
    final now = session.languageSettings.value.notationLanguage;
    final other = now == AppLanguage.ja ? AppLanguage.ko : AppLanguage.ja;

    session.languageSettings.value = session.languageSettings.value.copyWith(
      notationLanguage: other,
    );
    await tester.pumpAndSettle();

    expect(wordOf(session), isNot(before), reason: 'premise');
    expect(printed(tester).first, '2+12 ${wordOf(session)} (3+6)');
  });

  testWidgets('both lengths follow the hand — an O.L\'s own end, and the cut\'s'
      ' end, which takes its O.L along', (tester) async {
    final session = await pump(tester);
    final word = wordOf(session);

    expect(
      session.edgeDrag.beginTransitionEdgeDrag(
        spanStartIndex: 42,
        edge: TimelineBlockEdge.end,
      ),
      isTrue,
    );
    session.edgeDrag.updateTransitionEdgeDrag(6);
    await tester.pump();
    expect(printed(tester).first, '2+12 $word (3+12)');
    session.edgeDrag.cancelTransitionEdgeDrag();
    await tester.pump();
    expect(printed(tester).first, '2+12 $word (3+6)');

    expect(
      session.edgeDrag.beginCutEdgeDrag(
        cutId: const CutId('1'),
        edge: TimelineBlockEdge.end,
      ),
      isTrue,
    );
    session.edgeDrag.updateCutEdgeDrag(6);
    await tester.pump();
    expect(printed(tester).first, '2+18 $word (3+12)');
    session.edgeDrag.cancelCutEdgeDrag();
    await tester.pumpAndSettle();
  });

  /// The row on its own, a frame [cell] wide, its O.L [length] frames long.
  StoryboardCutBlocksPainter rowAt(
    double cell, {
    int length = 36,
    String word = 'with its O.L',
  }) {
    final geometry = testFrameGeometry(
      frameCellExtent: cell,
      frameEndIndexExclusive: 132,
    );
    addTearDown(geometry.dispose);
    return StoryboardCutBlocksPainter(
      entries: buildStoryboardTimelineLayout(project),
      geometry: geometry,
      crossAxisExtent: 70,
      minBlockWidth: 1,
      selectedRange: null,
      rowAddress: const TrackRowAddress(trackId),
      colorScheme: const ColorScheme.dark(),
      baseTextStyle: const TextStyle(fontSize: 11),
      showSeconds: true,
      countingBase: 24,
      transitionSpans: <TransitionSpan>[
        (start: 42, length: length, mark: CameraInstructionMarkType.ol),
      ],
      drawnLengthWord: word,
      devicePixelRatio: 1,
    );
  }

  testWidgets('as its block narrows it gives up the word, then the bracket '
      'whole — never the cut\'s own length', (tester) async {
    final said = <String?>[];
    for (var cell = 8.0; cell >= 0.25; cell -= 0.25) {
      final row = rowAt(cell);
      final now = row.lengthPrintedOn(row.blocks().first);
      if (said.isEmpty || said.last != now) {
        said.add(now);
      }
    }
    expect(said, ['2+12 with its O.L (3+6)', '2+12 (3+6)', '2+12']);
  });

  testWidgets('a screen reader hears it, however narrow the block', (
    tester,
  ) async {
    expect(
      [
        for (final node in rowAt(0.5).semanticsBuilder(const Size(66, 70)))
          node.properties.label,
      ],
      ['1 2+12 (3+6)', '2 2+0 (2+18)', '3 1+0'],
    );
  });

  test('an O.L of another length paints the row again, and another word '
      'does', () {
    final row = rowAt(8);
    expect(rowAt(8).shouldRepaint(row), isFalse, reason: 'premise');
    expect(rowAt(8, length: 40).shouldRepaint(row), isTrue);
    expect(rowAt(8, word: 'O.L').shouldRepaint(row), isTrue);
  });
}
