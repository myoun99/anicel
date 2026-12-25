import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/exposure_memo.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/ui/storyboard_panel.dart';

// The conte's words row spans the whole film, and it built every panel of
// it: 🔬1500 cuts on the Surface (card the-contes-words-row-lays-every-
// block-of-the-film, 2026-12-24) — 7,135 blocks, each thrown away and made
// anew after a cut that came or went, 1.6 s of the UI thread. It builds
// those of the panel's window, as the S row over it does
// (the_s_row_builds_what_its_window_reaches_test).

/// The cuts numbered [cuts], each of [panels] panels four frames long with
/// words on it.
Project _film(Iterable<int> cuts, {int panels = 2}) => Project(
  id: const ProjectId('words-window'),
  name: 'Words window',
  createdAt: DateTime.utc(2026, 12, 24),
  tracks: [
    Track(
      id: const TrackId('t'),
      name: 'V1',
      cuts: [for (final cut in cuts) _cut(cut, panels)],
    ),
  ],
);

final _whole = [for (var cut = 0; cut < 400; cut += 1) cut];

Cut _cut(int number, int panels) => Cut(
  id: CutId('c$number'),
  name: 'c$number',
  duration: 4 * panels,
  canvasSize: const CanvasSize(width: 640, height: 360),
  layers: [
    Layer(
      id: LayerId('conte-$number'),
      name: 'Conte',
      kind: LayerKind.storyboard,
      frames: [
        for (var panel = 0; panel < panels; panel += 1)
          Frame(id: FrameId('f$number-$panel'), duration: 1, name: '$panel'),
      ],
      timeline: {
        for (var panel = 0; panel < panels; panel += 1)
          panel * 4: TimelineExposure.drawing(
            FrameId('f$number-$panel'),
            length: 4,
            memo: ExposureMemo(actionMemo: 'words $number-$panel'),
          ),
      },
    ),
  ],
);

Finder _key(String name) => find.byKey(ValueKey<String>(name));
Finder _block(int cut, [int panel = 0]) =>
    _key('storyboard-conte-words-c$cut-$panel');
Finder _tip(int cut) => _key('storyboard-conte-words-tip-c$cut-0');

typedef _Shown = ({Project film, double pixelsPerFrame});

/// The panel on what the notifier says — ten pixels a frame at first, so a
/// cut is 80 wide in a view of some 1,000.
Future<ValueNotifier<_Shown>> _pump(
  WidgetTester tester, {
  Project? film,
}) async {
  await tester.binding.setSurfaceSize(const Size(1400, 700));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final shown = ValueNotifier<_Shown>(
    (film: film ?? _film(_whole), pixelsPerFrame: 10),
  );
  addTearDown(shown.dispose);
  final stood = ValueNotifier<CutId?>(const CutId('c0'));
  addTearDown(stood.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: ValueListenableBuilder<_Shown>(
          valueListenable: shown,
          builder: (_, now, _) => StoryboardPanel(
            project: now.film,
            stoodCut: stood,
            pixelsPerFrame: now.pixelsPerFrame,
            conteWordsShown: true,
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return shown;
}

Future<void> _scrollTo(WidgetTester tester, double offset) async {
  for (final state in tester.stateList<ScrollableState>(
    find.descendant(
      of: find.byType(StoryboardPanel),
      matching: find.byType(Scrollable),
    ),
  )) {
    if (state.position.axis == Axis.horizontal &&
        state.position.maxScrollExtent > 0) {
      state.position.jumpTo(offset);
    }
  }
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('it builds the panels its window reaches, and further ones '
      'once the view goes there', (tester) async {
    await _pump(tester);
    expect(_block(0), findsOneWidget);
    expect(_block(0, 1), findsOneWidget);
    expect(_tip(0), findsOneWidget);
    expect(_block(300), findsNothing);
    expect(_tip(300), findsNothing);

    await _scrollTo(tester, 300 * 80);
    expect(_block(300), findsOneWidget);
    expect(_block(300, 1), findsOneWidget);
    expect(_tip(300), findsOneWidget);
    expect(_block(0), findsNothing);
    expect(_tip(0), findsNothing);
  });

  testWidgets('of a cut longer than the view, the panels its window reaches', (
    tester,
  ) async {
    await _pump(tester, film: _film([0], panels: 800));
    expect(_block(0), findsOneWidget);
    expect(_block(0, 600), findsNothing);

    await _scrollTo(tester, 600 * 40);
    expect(_block(0, 600), findsOneWidget);
    expect(_block(0), findsNothing);
  });

  testWidgets('🚨a cut gone from before them leaves the panels after it '
      'their pieces: laid where they stand now, none made anew', (
    tester,
  ) async {
    final shown = await _pump(tester);
    final kept = [_block(3), _block(5, 1), _tip(5)];
    final before = [for (final piece in kept) tester.element(piece)];
    final left = tester.getRect(_block(3)).left;

    shown.value = (
      film: _film(_whole.where((cut) => cut != 1)),
      pixelsPerFrame: 10,
    );
    await tester.pumpAndSettle();

    expect(tester.getRect(_block(3)).left, left - 80, reason: '⛔premise');
    expect(_block(1), findsNothing, reason: '⛔premise');
    for (final (index, piece) in kept.indexed) {
      expect(tester.element(piece), same(before[index]), reason: '$piece');
    }
  });

  testWidgets('a scroll that lets panels go from the front leaves the rest '
      'as they were built', (tester) async {
    await _pump(tester);
    final kept = [_block(9), _tip(9)];
    final before = [
      for (final piece in kept) (tester.widget(piece), tester.element(piece)),
    ];
    await _scrollTo(tester, 8.5 * 80);
    expect(_block(0), findsNothing, reason: '⛔premise');
    for (final (index, piece) in kept.indexed) {
      expect(tester.widget(piece), same(before[index].$1), reason: '$piece');
      expect(tester.element(piece), same(before[index].$2), reason: '$piece');
    }
  });

  testWidgets('a zoom step lays the panels it still reaches and builds none '
      'of them — and builds those it brings in', (tester) async {
    final shown = await _pump(tester);
    final before = tester.widget(_block(0));
    final width = tester.getSize(_block(0)).width;
    expect(_block(60), findsNothing, reason: '⛔premise');

    shown.value = (film: shown.value.film, pixelsPerFrame: 2);
    await tester.pump();

    expect(tester.widget(_block(0)), same(before));
    expect(tester.getSize(_block(0)).width, closeTo(width / 5, .01));
    expect(_block(60), findsOneWidget);
  });
}
