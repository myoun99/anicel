// The storyboard's S row spans the whole film, and it built the pieces of
// every sound of the track — paper, waveform, words, grips, drop places —
// on every build: 🔬a fifth of reopening the storyboard on the AMMI OP
// (frame-panels-build-in-one-frame, 2026-10-24). It builds those of the
// panel's window now, as the painters beside it draw theirs.
import '../../helpers/screens_left_of_the_engine.dart';
import '../../helpers/storyboard_host.dart' show conteZoomShown;
import '../timeline/timeline_row_chrome_probe.dart';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/audio_clip.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_frame_rate.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/audio/audio_peaks_extractor.dart';
import 'package:anicel/src/ui/audio/sound_cannot_play.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/storyboard_panel.dart';
import 'package:anicel/src/ui/timeline/timeline_frame_window.dart';
import 'package:anicel/src/ui/timeline/timeline_se_row_visual.dart'
    show SeSpanVisual;

/// One cut [frames] long under a track whose S row holds a sound at frame 2
/// and one [far] on — each named after its words, and carrying
/// [audioClips]; the near one says [nearWords].
Project _project({
  required int far,
  int frames = 4000,
  List<AudioClip> audioClips = const [],
  String nearWords = 'Near!',
}) => Project(
  id: const ProjectId('s-row-window'),
  name: 'S row window',
  createdAt: DateTime.utc(2026, 10, 24),
  tracks: [
    Track(
      id: const TrackId('s-row-window-track'),
      name: 'Video',
      cuts: [
        Cut(
          id: const CutId('cut-1'),
          name: 'cut-1',
          duration: frames,
          canvasSize: const CanvasSize(width: 640, height: 360),
          layers: [
            Layer(
              id: const LayerId('cut-1-cel'),
              name: 'A',
              frames: const [],
              timeline: const {},
            ),
          ],
        ),
      ],
      seLayers: [
        Layer(
          id: const LayerId('se-row-1'),
          name: 'S1',
          kind: LayerKind.se,
          frames: [
            Frame(
              id: const FrameId('near'),
              duration: 6,
              name: nearWords,
              seName: 'Near',
            ),
            Frame(
              id: const FrameId('far'),
              duration: 40,
              name: 'Far!',
              seName: 'Far',
            ),
          ],
          timeline: {
            2: const TimelineExposure.drawing(FrameId('near'), length: 6),
            far: const TimelineExposure.drawing(FrameId('far'), length: 40),
          },
          audioClips: audioClips,
        ),
      ],
    ),
  ],
);

/// The storyboard on [project], two pixels a frame — a chip's length is
/// eight frames there, four times the window's overscan.
Future<void> _open(WidgetTester tester, Project project) async {
  await tester.pumpWidget(
    MaterialApp(home: HomePage(key: UniqueKey(), initialProject: project)),
  );
  await tester.pumpAndSettle();
  await tester.tap(
    find.byKey(const ValueKey<String>('timeline-mode-storyboard-button')),
  );
  await tester.pumpAndSettle();
  tester
          .widget<EditorWorkspace>(find.byType(EditorWorkspace))
          .session
          .panelViews
          .storyboardPixelsPerFrame
          .value =
      2;
  await tester.pumpAndSettle();
}

/// The storyboard's frame area — what scrolls along the frames.
List<ScrollPosition> _frameAreas(WidgetTester tester) => [
  for (final state in tester.stateList<ScrollableState>(
    find.descendant(
      of: find.byType(StoryboardPanel),
      matching: find.byType(Scrollable),
    ),
  ))
    if (state.position.axis == Axis.horizontal &&
        state.position.maxScrollExtent > 0)
      state.position,
];

/// Scrolls the storyboard's frame area to [offset].
Future<void> _scrollTo(WidgetTester tester, double offset) async {
  for (final position in _frameAreas(tester)) {
    position.jumpTo(offset);
  }
  await tester.pumpAndSettle();
}

Finder _key(String name) => find.byKey(ValueKey<String>(name));

/// The window the app opens in before [_viewEndingOnASpan] sets it where
/// the storyboard's view ends on a span — near it: the view was 499px
/// there on 12-04, 507 before the lane below.
///
/// ↩️It WAS that window, picked by hand: 1550, and 1580 while the rail was
/// 20 wider (F-606 till I-177), each picked again when what stands beside
/// the view moved. 🔬Then the lane a body's floor keeps (536c9ab85) took 8px
/// of the view, the premise failed and the test ended with a shot still
/// being laid (the-i97-workspace-test-leaves-engine-screens-unfreed) — the
/// third time, so the window is found from the view now.
const _windowNearASpan = Size(1550, 900);

/// The storyboard's view, with the window set where its last cell and the
/// window's overscan end on a span's edge — where a window ends least past
/// the view ([timelineFrameWindowFor]): the cells the view shows, and the
/// overscan, fill whole spans. Found from the view itself: the window
/// widens by what the view lacks of the nearest such breadth, at the rate
/// the view follows the window, measured as it goes.
Future<double> _viewEndingOnASpan(WidgetTester tester) async {
  double view() => _frameAreas(tester).first.viewportDimension;
  int short() =>
      timelineFrameWindowFor(
        bucket: 0,
        cellExtent: 2,
        viewportExtent: view(),
      ).endIndexExclusive -
      (timelineFrameWindowSpanFor(2) +
          (view() / 2).ceil() +
          timelineFrameWindowOverscanCells);
  var width = _windowNearASpan.width;
  var seen = (width: width, view: view());
  // Two thirds of a pixel of view for a pixel of window, till it is seen.
  var rate = 2 / 3;
  for (var tries = 0; tries < 4 && short() != 0; tries += 1) {
    // The middle of the breadths whose cells end `short` cells sooner.
    final aim = 2 * ((seen.view / 2).ceil() + short()) - 1;
    width += ((aim - seen.view) / rate).roundToDouble();
    await tester.binding.setSurfaceSize(Size(width, _windowNearASpan.height));
    await tester.pumpAndSettle();
    if (width != seen.width && view() != seen.view) {
      rate = (view() - seen.view) / (width - seen.width);
    }
    seen = (width: width, view: view());
  }
  expect(
    short(),
    0,
    reason: '⛔전제: the view ends on a span, overscan too (${view()}px)',
  );
  return view();
}

void main() {
  itsTestsLeaveScreensOfTheEngine({ScreensLeft.ofAShot});
  testWidgets('an S row builds the pieces of the sounds its window reaches '
      '— and a sound further on once the view goes there', (tester) async {
    await _open(tester, _project(far: 3000));
    expect(conteZoomShown(tester), 2, reason: '⛔전제');

    expect(_key('storyboard-se-paper-se-row-1-2'), findsOneWidget);
    expect(_key('storyboard-se-label-se-row-1-2'), findsOneWidget);
    List<String> grips() =>
        timelineRowChromeIds(tester, 'se-row-1', prefix: 'storyboard');
    expect(grips(), [
      'block-edge-grip-start-se-row-1-0',
      'block-edge-grip-end-se-row-1-0',
    ]);
    for (final far in [
      'storyboard-se-paper-se-row-1-3000',
      'storyboard-se-label-se-row-1-3000',
      'storyboard-se-cell-drop-se-row-1-3040',
    ]) {
      expect(_key(far), findsNothing, reason: '$far lies far past the view');
    }

    await _scrollTo(tester, 3000 * 2 - 20);

    for (final far in [
      'storyboard-se-paper-se-row-1-3000',
      'storyboard-se-label-se-row-1-3000',
      'storyboard-se-cell-drop-se-row-1-3040',
    ]) {
      expect(_key(far), findsOneWidget, reason: '$far is in view now');
    }
    expect(_key('storyboard-se-paper-se-row-1-2'), findsNothing);
    expect(grips(), [
      'block-edge-grip-start-se-row-1-1',
      'block-edge-grip-end-se-row-1-1',
    ]);
  });

  // A name stands in the frames free before its block (F-358), so a sound
  // that starts just past the window can show its chip inside the view.
  testWidgets('a sound just past the window still builds its words, whose '
      'name stands in the view', (tester) async {
    // Where the window ends at the last pixel of a bucket: the view is two
    // cells and a hair short of it there — what a chip's eight frames reach
    // past.
    //
    // ↩️A window reaches whole spans now (storyboard-strips-build-on-every-
    // view-pixel, 10-30), so it ends that close only for a view whose last
    // cell and overscan end ON a span's edge ([_viewEndingOnASpan]).
    await tester.binding.setSurfaceSize(_windowNearASpan);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await _open(tester, _project(far: 3000));
    final viewportWidth = await _viewEndingOnASpan(tester);
    final bucketWidth = timelineFrameWindowSpanFor(2) * 2.0;
    final offset = bucketWidth * 10 - 1;
    expect(
      timelineFrameWindowBucketOf(offset: offset, cellExtent: 2),
      9,
      reason: '⛔전제: the last pixel of a bucket',
    );
    final window = visibleFrameWindowFor(
      bucket: ValueNotifier<int>(9),
      viewportMainExtent: viewportWidth,
      cellExtent: 2,
      frameStartIndex: 0,
      frameEndIndexExclusive: 1 << 30,
    );
    final edge = window.endIndexExclusive;

    await _open(tester, _project(far: edge));
    expect(
      await _viewEndingOnASpan(tester),
      viewportWidth,
      reason: '⛔전제: the view the window was cut for',
    );
    await _scrollTo(tester, offset);
    expect(
      _key('storyboard-se-paper-se-row-1-$edge'),
      findsNothing,
      reason: '⛔전제: the sound starts past the window',
    );

    final chip = tester.getRect(find.bySemanticsLabel('SE name Far'));
    final rowLeft = tester.getTopLeft(_key('storyboard-se-row-0-1')).dx;
    expect(
      chip.left,
      lessThan(rowLeft + offset + viewportWidth),
      reason: 'its name stands in the view, so its words are built',
    );
  });

  // The waveforms and the warning lines are the window's too — the overlays
  // that draw them take the window
  // (an_se_row_draws_the_sounds_over_its_window_test); this is the row
  // handing it over.
  testWidgets('and only the window\'s sounds draw their waveforms and their '
      'warnings', (tester) async {
    final peaks = AudioPeaks(
      bucketsPerSecond: 80,
      peaks: Float32List.fromList(List.filled(80, 0.5)),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StoryboardPanel(
            project: _project(
              far: 3000,
              audioClips: [
                for (final sound in ['near', 'far'])
                  AudioClip(filePath: 'voice.wav', frameId: FrameId(sound)),
              ],
            ),
            stoodCut: ValueNotifier<CutId?>(const CutId('cut-1')),
            pixelsPerFrame: 2,
            projectFrameRate: ProjectFrameRate.fps24,
            audioPeaksFor: (path) => path == 'voice.wav' ? peaks : null,
            soundCannotPlay: (_) => SoundCannotPlay.missing,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(_key('storyboard-audio-clip-se-row-1-0-b2'), findsOneWidget);
    expect(
      _key('storyboard-audio-clip-se-row-1-1-b3000'),
      findsNothing,
      reason: 'a sound far past the view draws no waveform',
    );
    const warning = 'storyboard-se-row-1-block-warning-se-row-1';
    expect(_key('$warning-b2'), findsOneWidget);
    expect(_key('$warning-b3000'), findsNothing, reason: 'nor its warning');
  });

  // A zoom step moves the frames the window reaches, and the row's pieces
  // are picked by what it reaches: those of the sounds it still reaches are
  // laid at the new zoom and built no more, and a sound it comes to reach
  // is built (F-658).
  Future<ValueNotifier<double>> pumpAtZoom(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(1400, 600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final zoom = ValueNotifier<double>(2);
    final project = _project(far: 3000);
    addTearDown(zoom.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ValueListenableBuilder<double>(
            valueListenable: zoom,
            builder: (_, pixelsPerFrame, _) => StoryboardPanel(
              project: project,
              stoodCut: ValueNotifier<CutId?>(const CutId('cut-1')),
              pixelsPerFrame: pixelsPerFrame,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return zoom;
  }

  testWidgets('a zoom step builds no piece of a sound the window still '
      'reaches — they are laid at the new zoom', (tester) async {
    final zoom = await pumpAtZoom(tester);
    const pieces = [
      'storyboard-se-paper-se-row-1-2',
      'storyboard-se-label-se-row-1-2',
    ];
    final before = [for (final piece in pieces) tester.widget(_key(piece))];
    final paperBefore = tester.getSize(_key(pieces.first)).width;

    zoom.value = 3;
    await tester.pump();

    for (final (index, piece) in pieces.indexed) {
      expect(tester.widget(_key(piece)), same(before[index]), reason: piece);
    }
    expect(
      tester.getSize(_key(pieces.first)).width,
      paperBefore * 3 / 2,
      reason: 'not vacuous: the sound is laid at the new zoom',
    );
  });

  testWidgets('a sound that leaves the front of the window leaves the next '
      'one its piece', (tester) async {
    await _open(tester, _project(far: 300));
    final far = _key('storyboard-se-paper-se-row-1-300');
    final before = tester.element(far);

    await _scrollTo(tester, 280 * 2);

    expect(
      _key('storyboard-se-paper-se-row-1-2'),
      findsNothing,
      reason: '⛔premise: the near sound is out of the window',
    );
    expect(tester.element(far), same(before));
  });

  testWidgets('and a sound a zoom step brings into the window is built',
      (tester) async {
    final zoom = await pumpAtZoom(tester);
    expect(
      _key('storyboard-se-paper-se-row-1-3000'),
      findsNothing,
      reason: '⛔전제: the far sound lies past the window',
    );

    zoom.value = 0.25;
    await tester.pump();

    expect(_key('storyboard-se-paper-se-row-1-3000'), findsOneWidget);
    expect(_key('storyboard-se-label-se-row-1-3000'), findsOneWidget);
  });

  testWidgets('a sound whose words change shows the new ones — a row built '
      'again builds its pieces again, none kept from the row it was', (
    tester,
  ) async {
    final words = ValueNotifier<String>('Near!');
    addTearDown(words.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ValueListenableBuilder<String>(
            valueListenable: words,
            builder: (_, near, _) => StoryboardPanel(
              project: _project(far: 3000, nearWords: near),
              stoodCut: ValueNotifier<CutId?>(const CutId('cut-1')),
              pixelsPerFrame: 2,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    String said() => tester
        .widget<SeSpanVisual>(
          find.descendant(
            of: _key('storyboard-se-label-se-row-1-2'),
            matching: find.byType(SeSpanVisual),
          ),
        )
        .dialogue;
    expect(said(), 'Near!', reason: '⛔전제');

    words.value = 'Nearer!';
    await tester.pump();

    expect(said(), 'Nearer!');
  });

  testWidgets('the drop place the window ends in reaches the window\'s end '
      'at every zoom', (tester) async {
    final zoom = ValueNotifier<double>(2);
    addTearDown(zoom.dispose);
    final project = _project(far: 3000);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ValueListenableBuilder<double>(
            valueListenable: zoom,
            builder: (_, pixelsPerFrame, _) => StoryboardPanel(
              project: project,
              stoodCut: ValueNotifier<CutId?>(const CutId('cut-1')),
              pixelsPerFrame: pixelsPerFrame,
              onDropMediaAsset: (_, _, _) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    // The gap after the near sound runs to the far one, past the window.
    final drop = _key('storyboard-se-cell-drop-se-row-1-8');
    double frames() => tester.getSize(drop).width / zoom.value;
    final before = frames();

    zoom.value = 1;
    await tester.pump();

    expect(
      frames(),
      greaterThan(before + 10),
      reason: 'it runs on to the end of the window a step widened',
    );
  });
}
