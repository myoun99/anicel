import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_edges.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/se_line_type.dart';
import 'package:anicel/src/models/timeline_coverage.dart'
    show TimelineBlockEdge;
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/storyboard_tab_host.dart';
import 'package:anicel/src/ui/timeline/axis_turn.dart'
    show partAlong, sizeAlong;
import 'package:anicel/src/ui/theme/app_theme.dart';
import 'package:anicel/src/ui/timeline/collapsed_row_overlay.dart';
import 'package:anicel/src/ui/timeline/dialogue_fit_text.dart';
import 'package:anicel/src/ui/timeline/timeline_frame_coordinate_policy.dart'
    show timelineFrameEdge;
import 'package:anicel/src/ui/timeline/timeline_se_row_visual.dart'
    show SeSpanVisual;
import 'package:anicel/src/ui/timeline/timeline_zoom_limits.dart';

import '../../helpers/a_move_lands.dart';
import '../../helpers/an_se_row.dart';
import '../../helpers/painted_glyph_boxes.dart';
import '../../helpers/until_the_panel_pictures_land.dart';

/// F-358 — 유저 2026-10-14: 「여러 컷에 걸친 se블록이 있을때, 글로벌에선
/// e라는 글자가 보이는 구간인데 로컬에선 T라는게 보인다던가 하는식으로 위치가
/// 서로 어긋남. 위치는 같도록. 글로벌기준으로」.
///
/// The cut a sound spilled into laid that block out AGAIN over the frames it
/// had left: its name chip at the cut's frame 0, its whole line spread over
/// the rest. A cut is a window on the track's block — the same span, laid
/// out from where it starts, seen from the cut's frame 0 on.
void main() {
  const line = 'ABCDEFGH';

  Cut cut(String id, int duration) => Cut(
    id: CutId(id),
    name: id,
    duration: duration,
    canvasSize: const CanvasSize(width: 640, height: 360),
    layers: [
      Layer(id: LayerId('$id-cel'), name: 'A', frames: const []),
    ],
  );

  /// One sound [4, 12) across the cut-1 → cut-2 boundary at 8, and one
  /// inside cut 2 right after it: cut 2 sees the first from 4 frames in.
  Project film({
    SeLineTypes seTypes = SeLineTypes.allOn,
    List<int> cuts = const [8, 6],
  }) => Project(
    id: const ProjectId('spilled-words'),
    name: 'Spilled words',
    createdAt: DateTime.utc(2026, 10, 18),
    tracks: [
      Track(
        id: const TrackId('spill-track'),
        name: 'Video',
        cuts: [
          for (final (index, frames) in cuts.indexed)
            cut('cut-${index + 1}', frames),
        ],
        seLayers: [
          Layer(
            id: const LayerId('se-row-1'),
            name: 'S1',
            kind: LayerKind.se,
            frames: [
              Frame(
                id: const FrameId('f-cross'),
                duration: 8,
                name: line,
                seName: 'X',
                seTypes: seTypes,
              ),
              Frame(
                id: const FrameId('f-after'),
                duration: 2,
                name: 'Yo',
              ),
            ],
            timeline: {
              4: const TimelineExposure.drawing(FrameId('f-cross'), length: 8),
              12: const TimelineExposure.drawing(FrameId('f-after'), length: 2),
            },
          ),
        ],
      ),
    ],
  );

  Future<void> pumpFilm(
    WidgetTester tester, {
    SeLineTypes seTypes = SeLineTypes.allOn,
    List<int> cuts = const [8, 6],
  }) async {
    await tester.binding.setSurfaceSize(const Size(1600, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: HomePage(initialProject: film(seTypes: seTypes, cuts: cuts)),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tapKey(WidgetTester tester, String key) async {
    await tester.tap(find.byKey(ValueKey<String>(key)));
    await tester.pumpAndSettle();
  }

  SeSpanVisual spanOf(WidgetTester tester, Finder host) =>
      tester.widget<SeSpanVisual>(
        find.descendant(of: host, matching: find.byType(SeSpanVisual)),
      );

  testWidgets('🚨the cut a sound spilled into lays out the TRACK\'s '
      'block — the span the storyboard draws, from where it starts', (
    tester,
  ) async {
    await pumpFilm(tester);
    await tapKey(tester, 'timeline-mode-storyboard-button');
    final track = spanOf(
      tester,
      find.byKey(const ValueKey<String>('storyboard-se-label-se-row-1-4')),
    );
    expect(
      [track.frames, track.dialogue, track.seName, track.shownFrom],
      [8, line, 'X', 0],
      reason: '⛔전제: the storyboard draws the whole block',
    );
    expect(track.cutEdges, [4], reason: 'the cut ends four frames in');
    // The panel opened: its pictures land before the test goes on — a
    // shot still laid as the test ends keeps its screen. Its stills lay
    // the shot's name tags too since F-651, one more lay of the engine's.
    await untilThePanelPicturesLand(
      tester,
      tester
          .widget<StoryboardTabHost>(find.byType(StoryboardTabHost))
          .thumbnails!,
    );

    final session = tester
        .widget<EditorWorkspace>(find.byType(EditorWorkspace))
        .session;
    session.selectCut(const CutId('cut-2'));
    await theMoveLands(tester, session);
    await tester.pumpAndSettle();
    await tapKey(tester, 'timeline-mode-timeline-button');

    final spilled = find.byKey(
      const ValueKey<String>('timeline-se-label-se-row-1-0'),
    );
    final inCut = spanOf(tester, spilled);
    expect(
      [inCut.frames, inCut.dialogue, inCut.seName],
      [track.frames, track.dialogue, track.seName],
      reason: 'the block the track has, not the four frames the cut holds',
    );
    expect(inCut.shownFrom, 4, reason: 'seen from the cut\'s frame 0 on');
    expect(
      inCut.cutEdges,
      track.cutEdges,
      reason: 'F-729: shared out at the same edge, so the glyphs stand where '
          'the storyboard has them',
    );

    // Laid from where it really starts: it ends where the next sound
    // begins, eight cells long.
    final after = tester.getRect(
      find.byKey(const ValueKey<String>('timeline-se-label-se-row-1-4')),
    );
    // Its ends on the axis' one law (F-220) at the zoom a cut opens at
    // (19.2, F-403): from four frames before the cut's 0 to its 4.
    // ↩️Eight times a cell read off the next block — a cell is its zoom
    // give or take a pixel, so eight of them were not the span.
    const cell = TimelineZoomLimits.referencePixelsPerFrame;
    final rect = tester.getRect(spilled);
    expect(rect.right, moreOrLessEquals(after.left, epsilon: 0.5));
    expect(
      rect.width,
      moreOrLessEquals(
        timelineFrameEdge(4, cell) - timelineFrameEdge(-4, cell),
        epsilon: 0.5,
      ),
    );
  });

  // F-729: the row is kept while its sound stands, and the cut under it is
  // what its line is shared out at.
  testWidgets('a cut trimmed under a sound that stands shares its line out '
      'at the cut\'s new end, on the storyboard', (tester) async {
    await pumpFilm(tester);
    await tapKey(tester, 'timeline-mode-storyboard-button');
    final session = tester
        .widget<EditorWorkspace>(find.byType(EditorWorkspace))
        .session;
    SeSpanVisual span() => spanOf(
      tester,
      find.byKey(const ValueKey<String>('storyboard-se-label-se-row-1-4')),
    );
    expect(span().cutEdges, [4], reason: '⛔전제');

    session.edgeDrag
      ..beginCutEdgeDrag(
        cutId: const CutId('cut-1'),
        edge: TimelineBlockEdge.end,
      )
      ..updateCutEdgeDrag(-2)
      ..endCutEdgeDrag();
    await tester.pumpAndSettle();
    expect(session.cutById(const CutId('cut-1'))!.duration, 6);
    expect(span().frames, 8, reason: '⛔전제: the sound stands');
    expect(
      span().cutEdges,
      CutEdges.of(session.activeTrack.cuts).within(4, 12),
    );
    expect(span().cutEdges.first, 2, reason: 'the cut ends two frames in');
    await untilThePanelPicturesLand(
      tester,
      tester
          .widget<StoryboardTabHost>(find.byType(StoryboardTabHost))
          .thumbnails!,
    );
  });

  testWidgets('🚨and the canvas\'s folded row sees it through the same '
      'window', (tester) async {
    // The sound runs past both ends of the cut stood in: the track's 8 and
    // 11. ⚠️A cut's own start is the track's 0 told by that cut's frames
    // and by the track's alike, so one edge tells nothing of which.
    await pumpFilm(tester, cuts: const [8, 3, 6]);
    final session = tester
        .widget<EditorWorkspace>(find.byType(EditorWorkspace))
        .session;
    session.selectCut(const CutId('cut-2'));
    await theMoveLands(tester, session);
    session.selectLayer(const LayerId('se-row-1'));
    await tester.pumpAndSettle();
    await tapKey(tester, 'floating-bottom-collapse');

    final folded = spanOf(
      tester,
      find.descendant(
        of: find.byType(CollapsedRowOverlay),
        matching: find.byKey(
          const ValueKey<String>('timeline-se-label-se-row-1-0'),
        ),
      ),
    );
    expect([folded.frames, folded.shownFrom], [8, 4]);
    expect(folded.cutEdges, [4, 7]);
  });

  // 🗣️F-496 (유저 2026-10-28): 「타임라인패널도 … OFF랑 MONO도 se블록에
  // 표시」 — and F-386's 「어떤컷에선 ON이지만 다음컷에선 OFF」: a cut's
  // rows write the delivery the block has IN THAT CUT; the storyboard's
  // track, in no one cut, the one its head plays in.
  testWidgets('🚨each cut writes the delivery the block has there, and the '
      'storyboard the head\'s', (tester) async {
    await pumpFilm(
      tester,
      seTypes: SeLineTypes(byCut: {const CutId('cut-2'): SeLineType.mono}),
    );
    final session = tester
        .widget<EditorWorkspace>(find.byType(EditorWorkspace))
        .session;
    /// The crossing line's span at [key], and what it writes.
    SeLineType? deliveryAt(String key, {Finder? within}) {
      final span = spanOf(
        tester,
        within == null
            ? find.byKey(ValueKey<String>(key))
            : find.descendant(of: within, matching: find.byKey(ValueKey(key))),
      );
      expect(span.dialogue, line, reason: '⛔전제: the line across the cuts');
      return span.delivery;
    }

    expect(deliveryAt('timeline-se-label-se-row-1-4'), SeLineType.on);
    session.selectCut(const CutId('cut-2'));
    await theMoveLands(tester, session);
    await tester.pumpAndSettle();
    expect(deliveryAt('timeline-se-label-se-row-1-0'), SeLineType.mono);

    await tapKey(tester, 'timeline-mode-storyboard-button');
    expect(
      deliveryAt('storyboard-se-label-se-row-1-4'),
      SeLineType.on,
      reason: 'cut 2 is the one open, and the track reads the head\'s',
    );
    await untilThePanelPicturesLand(
      tester,
      tester
          .widget<StoryboardTabHost>(find.byType(StoryboardTabHost))
          .thumbnails!,
    );

    await tapKey(tester, 'timeline-mode-timeline-button');
    session.selectLayer(const LayerId('se-row-1'));
    await tester.pumpAndSettle();
    await tapKey(tester, 'floating-bottom-collapse');
    expect(
      deliveryAt(
        'timeline-se-label-se-row-1-0',
        within: find.byType(CollapsedRowOverlay),
      ),
      SeLineType.mono,
      reason: 'the canvas\'s folded row, the same',
    );
  });

  /// The boxes the dialogue under [span] paints its glyphs in, where they
  /// stand on screen.
  List<Rect> painted(WidgetTester tester, Finder span) {
    final glyphs = find.descendant(
      of: find.descendant(of: span, matching: find.byType(DialogueFitText)),
      matching: find.byType(CustomPaint),
    );
    final canvas = PaintedGlyphBoxes();
    tester
        .widget<CustomPaint>(glyphs)
        .painter!
        .paint(canvas, tester.getSize(glyphs));
    return [
      for (final box in canvas.boxes) box.shift(tester.getTopLeft(glyphs)),
    ];
  }

  for (final axis in Axis.values) {
    testWidgets('🚨a window paints the glyphs whose centre it holds, WHOLE '
        'and where the whole line lays them, and the name chip at ITS head '
        '— ${axis.name}', (tester) async {
      // Eight frames of 24, seen from frame 4 on: the window opens at 96.
      const cellExtent = 24.0;
      Future<List<Rect>> seenFrom(int shownFrom) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Align(
                alignment: Alignment.topLeft,
                child: SizedBox.fromSize(
                  size: sizeAlong(axis, along: 8 * cellExtent, across: 30),
                  child: SeSpanVisual(
                    layer: anSeRow(),
                    axis: axis,
                    frames: 8,
                    dialogue: line,
                    seName: 'X',
                    shownFrom: shownFrom,
                  ),
                ),
              ),
            ),
          ),
        );
        return painted(tester, find.byType(SeSpanVisual));
      }

      final whole = await seenFrom(0);
      expect(whole, hasLength(line.length), reason: '⛔전제: the whole line');
      final shown = await seenFrom(4);
      const window = 4 * cellExtent;
      expect(shown, [
        for (final box in whole)
          if (partAlong(axis, box.center) >= window) box,
      ]);
      expect(
        shown.length,
        inExclusiveRange(0, whole.length),
        reason: '⛔전제: the window cuts the line',
      );
      // 🗣️F-496 (유저 2026-10-28): 「넘어간 다음 컷도 이름도 보이게」 — the
      // cut the line ran into names it where it sees it from, over the
      // words there. ↩️The chip was the head frame's alone (F-358-Q1).
      final chip = find.bySemanticsLabel('SE name X');
      expect(chip, findsOneWidget);
      expect(
        partAlong(axis, tester.getTopLeft(chip)),
        moreOrLessEquals(window),
        reason: 'at the window\'s head, not the block\'s',
      );
    });
  }
}
