import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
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
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/ui/storyboard_panel.dart';
import 'package:anicel/src/models/storyboard_timeline_layout.dart';
import 'package:anicel/src/services/editing/default_layer_helpers.dart'
    show conteRowBornName;
import 'storyboard_conte_row_probe.dart';
import 'storyboard_cut_block_probe.dart';

void main() {
  group('StoryboardPanel baseline smoke tests', () {
    testWidgets('renders current root key without a title header', (
      tester,
    ) async {
      await _pumpStoryboardPanel(tester, _projectWithStoryboardLayer());

      expect(
        find.byKey(const ValueKey<String>('storyboard-panel')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('storyboard-panel-title')),
        findsNothing,
      );
      expect(find.text('STORYBOARD'), findsNothing);
    });

    testWidgets('renders current track row and track label keys', (
      tester,
    ) async {
      await _pumpStoryboardPanel(tester, _projectWithStoryboardLayer());

      expect(
        find.byKey(const ValueKey<String>('storyboard-track-row-track-a')),
        findsOneWidget,
      );
      expect(
        find.byKey(
          const ValueKey<String>('storyboard-track-label-row-track-a'),
        ),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('storyboard-track-label-track-a')),
        findsOneWidget,
      );
      expect(
        find.byKey(
          const ValueKey<String>('storyboard-track-timeline-area-track-a'),
        ),
        findsOneWidget,
      );
      expect(find.text('Cut'), findsOneWidget);
    });

    testWidgets('renders the current cut as a painted block', (tester) async {
      await _pumpStoryboardPanel(tester, _projectWithStoryboardLayer());

      expect(cutBlock(tester, 'cut-a'), isNotNull);
    });

    testWidgets('renders current cut title and cumulative end time', (
      tester,
    ) async {
      await _pumpStoryboardPanel(tester, _projectWithStoryboardLayer());

      final block = requireCutBlock(tester, 'cut-a');
      expect(block.title, 'Cut A');
      // Conte-sheet TIME column bottom-right; the old duration/frame-range
      // row is gone.
      expect(block.total, '24');
    });

    testWidgets('renders the cut\'s storyboard layer on the conte row when '
        'present', (tester) async {
      await _pumpStoryboardPanel(tester, _projectWithStoryboardLayer());

      expect(conteRowBlocks(tester, 'track-a'), isNotEmpty);
      expect(conteRowName(tester, 'track-a'), 'Storyboard');
    });

    testWidgets('marks the active cut without an ACTIVE label', (tester) async {
      await _pumpStoryboardPanel(
        tester,
        _projectWithStoryboardLayer(),
        activeCutId: const CutId('cut-a'),
      );

      // The block's active highlight carries the state; the old text badge
      // is gone.
      expect(find.text('ACTIVE'), findsNothing);
      expect(
        tester
            .widget<StoryboardPanel>(find.byType(StoryboardPanel))
            .stoodCut
            .value,
        const CutId('cut-a'),
      );
    });

    testWidgets('preserves current inactive cut selection callback', (
      tester,
    ) async {
      CutId? selectedCutId;

      await _pumpStoryboardPanel(
        tester,
        _twoCutProject(),
        activeCutId: const CutId('cut-a'),
        onCutSelected: (cutId) => selectedCutId = cutId,
      );

      await tester.tapAt(cutBlockCenter(tester, 'cut-b'));
      await tester.pumpAndSettle();

      expect(selectedCutId, const CutId('cut-b'));
    });

    testWidgets('a teller swapped for another is let go of: the panel hears '
        'the one it is handed now, and none once it is gone', (tester) async {
      final first = _CountingTeller(const CutId('cut-a'));
      final second = _CountingTeller(const CutId('cut-b'));
      addTearDown(first.dispose);
      addTearDown(second.dispose);

      await _pumpStoryboardPanel(tester, _twoCutProject(), stoodCut: first);
      final heard = first.listeners;
      expect(heard, isPositive);

      await _pumpStoryboardPanel(tester, _twoCutProject(), stoodCut: second);
      expect(first.listeners, 0, reason: 'the teller let go of is not heard');
      expect(
        second.listeners,
        heard,
        reason: 'the one handed now is heard as the first was',
      );

      await tester.pumpWidget(const SizedBox());
      expect(second.listeners, 0, reason: 'a panel gone hears nothing');
    });

    testWidgets('renders current empty layer state when no storyboard layer', (
      tester,
    ) async {
      await _pumpStoryboardPanel(tester, _projectWithoutStoryboardLayer());

      // The row is there with no block on it, and the cut's stretch wears
      // the button that makes one. D27: no explanatory copy — the row's
      // name is the one a conte row is born with. ↩️It was the kind's own
      // word, which read 「콘티」 in Korean until the first panel made a row
      // called Conte: 🗣️F-322 (유저 2026-10-09) 「그냥 통일. 멋대로 한글로
      // 콘티라고 하지말것」.
      expect(conteRowBlocks(tester, 'track-a'), isEmpty);
      expect(conteCreatePlates(tester, 'track-a'), hasLength(1));
      expect(conteRowName(tester, 'track-a'), conteRowBornName);
    });

    testWidgets(
      'renders storyboard layer between animation layers in raw order',
      (tester) async {
        await _pumpStoryboardPanel(tester, _projectWithLayerStack());

        expect(conteRowName(tester, 'track-a'), 'Middle Storyboard');
      },
    );

    testWidgets('does not select storyboard layer by name', (tester) async {
      await _pumpStoryboardPanel(tester, _projectWithMisleadingLayerNames());

      expect(conteRowBlocks(tester, 'track-a'), isNotEmpty);
      expect(conteRowName(tester, 'track-a'), 'Animation Named Layer');
    });

    testWidgets('a cut holding two storyboard layers still DRAWS: the row '
        'takes the first as its own rather than red-screening', (tester) async {
      await _pumpStoryboardPanel(
        tester,
        _projectWithMultipleStoryboardLayers(),
      );

      expect(tester.takeException(), isNull);
      expect(
        find.byKey(const ValueKey<String>('storyboard-track-row-track-a')),
        findsOneWidget,
      );
    });

    testWidgets('renders multi-track rows as storyboard overview', (
      tester,
    ) async {
      await _pumpStoryboardPanel(tester, _multiTrackProject());

      expect(
        find.byKey(const ValueKey<String>('storyboard-track-row-track-a')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('storyboard-track-row-track-b')),
        findsOneWidget,
      );
      expect(find.text('Cut'), findsOneWidget);
      expect(find.text('Cut 2'), findsOneWidget);
      expect(
        find.byKey(
          const ValueKey<String>('storyboard-timeline-horizontal-viewport'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('carries the timeline 3-row scrollbar structure '
        '(UI-R10 #15/#21)', (tester) async {
      await _pumpStoryboardPanel(tester, _projectWithStoryboardLayer());

      // TOP: the corner over the scrollbar lane carries the seconds
      // toggle now (it used to be a blank slot, and the toggle used to be
      // a command-bar button).
      expect(
        find.byKey(
          const ValueKey<String>('storyboard-time-display-toggle-button'),
        ),
        findsOneWidget,
      );
      // MIDDLE: the timeline's pinned rail — past the splitter, before
      // the frames, the corner over it (F-459: 「예전처럼 역시
      // 레이어영역이랑 프레임 사이에 … 위치는 현재 레이어영역 스플리터의
      // 오른쪽」 — ↩️F-409 had it at the far right).
      final verticalRail = find.byKey(
        const ValueKey<String>('storyboard-vertical-scrollbar'),
      );
      expect(verticalRail, findsOneWidget);
      final panel = tester.getRect(
        find.byKey(const ValueKey<String>('storyboard-panel')),
      );
      final bar = tester.getRect(verticalRail);
      expect(
        tester.getRect(
          find.byKey(
            const ValueKey<String>('storyboard-time-display-toggle-button'),
          ),
        ),
        Rect.fromLTRB(bar.left, panel.top, bar.right, bar.top),
        reason: 'the corner over it',
      );
      final splitter = find.byKey(
        const ValueKey<String>('storyboard-rail-splitter'),
      );
      expect(splitter, findsOneWidget);
      expect(
        tester.getTopLeft(splitter).dx,
        panel.left + 441,
        reason:
            'the splitter follows the 441px rail — the timeline\'s number '
            'since 2026-08-04, though still this panel\'s own constant',
      );
      expect(
        bar.left,
        tester.getRect(splitter).right,
        reason: 'the layer-axis bar stands right past the splitter',
      );
      expect(
        tester
            .getRect(
              find.byKey(
                const ValueKey<String>(
                  'storyboard-timeline-horizontal-viewport',
                ),
              ),
            )
            .left,
        bar.right,
        reason: 'the strips start past the bar',
      );
      expect(
        find.byKey(const ValueKey<String>('storyboard-rail-scrollbar')),
        findsOneWidget,
      );
      // BOTTOM: the pinned horizontal scrollbar row (it must NOT live
      // inside the vertical scroll content anymore).
      final horizontalRail = find.byKey(
        const ValueKey<String>('storyboard-horizontal-scrollbar'),
      );
      expect(horizontalRail, findsOneWidget);
      expect(
        find.ancestor(
          of: horizontalRail,
          matching: find.byKey(
            const ValueKey<String>('storyboard-vertical-viewport'),
          ),
        ),
        findsNothing,
      );
      final room = tester.getRect(
        find.byKey(
          const ValueKey<String>(
            'storyboard-vertical-scrollbar-bottom-spacer',
          ),
        ),
      );
      expect(
        [room.left, room.right],
        [bar.left, bar.right],
        reason: 'the room under the bar stands before the frame bar',
      );
      expect(
        tester.getRect(horizontalRail).left,
        room.right,
        reason: 'the frame bar starts where the frames do',
      );
    });
  });
}

Future<void> _pumpStoryboardPanel(
  WidgetTester tester,
  Project project, {
  CutId activeCutId = const CutId('cut-a'),
  ValueListenable<CutId?>? stoodCut,
  ValueChanged<CutId>? onCutSelected,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: StoryboardPanel(
          project: project,
          stoodCut: stoodCut ?? ValueNotifier<CutId?>(activeCutId),
          onRowFramePress: onCutSelected == null
              ? null
              : (row, globalFrame) {
                  for (final entry in buildStoryboardTimelineLayout(project)) {
                    if (globalFrame >= entry.startFrame &&
                        globalFrame < entry.endFrame) {
                      onCutSelected(entry.cutId);
                      return;
                    }
                  }
                },
        ),
      ),
    ),
  );
}

/// A teller that counts the listeners it HOLDS, so a swap can be seen to
/// let the old one go — a stale one changes nothing on screen, it only
/// leaks a listener a swap (as frame_axis_handle_subscription_test's).
class _CountingTeller extends ValueNotifier<CutId?> {
  _CountingTeller(super.value);

  final List<VoidCallback> _held = [];

  int get listeners => _held.length;

  @override
  void addListener(VoidCallback listener) {
    _held.add(listener);
    super.addListener(listener);
  }

  @override
  void removeListener(VoidCallback listener) {
    _held.remove(listener);
    super.removeListener(listener);
  }
}

Project _projectWithStoryboardLayer() {
  return _project(storyboardLayer: _layer(LayerKind.storyboard, 'Storyboard'));
}

Project _projectWithoutStoryboardLayer() {
  return _project(storyboardLayer: null);
}

Project _project({required Layer? storyboardLayer}) {
  return Project(
    id: const ProjectId('project-a'),
    name: 'Project A',
    createdAt: DateTime.utc(2026, 6, 20),
    tracks: [
      Track(
        id: const TrackId('track-a'),
        name: 'Track A',
        cuts: [
          Cut(
            id: const CutId('cut-a'),
            name: 'Cut A',
            duration: 24,
            canvasSize: const CanvasSize(width: 1280, height: 720),
            layers: [
              _layer(LayerKind.animation, 'Animation'),
              ?storyboardLayer,
            ],
          ),
        ],
      ),
    ],
  );
}

Project _twoCutProject() {
  return Project(
    id: const ProjectId('project-two-cut'),
    name: 'Project Two Cut',
    createdAt: DateTime.utc(2026, 6, 20),
    tracks: [
      Track(
        id: const TrackId('track-a'),
        name: 'Track A',
        cuts: [
          Cut(
            id: const CutId('cut-a'),
            name: 'Cut A',
            duration: 24,
            canvasSize: const CanvasSize(width: 1280, height: 720),
            layers: [_layer(LayerKind.animation, 'Animation A')],
          ),
          Cut(
            id: const CutId('cut-b'),
            name: 'Cut B',
            duration: 12,
            canvasSize: const CanvasSize(width: 1280, height: 720),
            layers: [_layer(LayerKind.animation, 'Animation B')],
          ),
        ],
      ),
    ],
  );
}

Project _projectWithLayerStack() {
  return _projectWithLayers([
    _layer(LayerKind.animation, 'Below Animation'),
    _layer(LayerKind.storyboard, 'Middle Storyboard'),
    _layer(LayerKind.animation, 'Above Animation'),
  ]);
}

Project _projectWithMisleadingLayerNames() {
  return _projectWithLayers([
    _layer(LayerKind.animation, 'Storyboard'),
    _layer(LayerKind.storyboard, 'Animation Named Layer'),
  ]);
}

Project _projectWithMultipleStoryboardLayers() {
  return _projectWithLayers([
    _layer(LayerKind.storyboard, 'Storyboard A'),
    _layer(LayerKind.animation, 'Animation'),
    _layer(LayerKind.storyboard, 'Storyboard B'),
  ]);
}

Project _projectWithLayers(List<Layer> layers) {
  return Project(
    id: const ProjectId('project-layer-stack'),
    name: 'Project Layer Stack',
    createdAt: DateTime.utc(2026, 6, 20),
    tracks: [
      Track(
        id: const TrackId('track-a'),
        name: 'Track A',
        cuts: [
          Cut(
            id: const CutId('cut-a'),
            name: 'Cut A',
            duration: 24,
            canvasSize: const CanvasSize(width: 1280, height: 720),
            layers: layers,
          ),
        ],
      ),
    ],
  );
}

Project _multiTrackProject() {
  return Project(
    id: const ProjectId('project-multi-track'),
    name: 'Project Multi Track',
    createdAt: DateTime.utc(2026, 6, 20),
    tracks: [
      Track(
        id: const TrackId('track-a'),
        name: 'Track A',
        cuts: [
          Cut(
            id: const CutId('cut-a'),
            name: 'Cut A',
            duration: 24,
            canvasSize: const CanvasSize(width: 1280, height: 720),
            layers: [_layer(LayerKind.storyboard, 'Storyboard A')],
          ),
        ],
      ),
      Track(
        id: const TrackId('track-b'),
        name: 'Track B',
        cuts: [
          Cut(
            id: const CutId('cut-b'),
            name: 'Cut B',
            duration: 12,
            canvasSize: const CanvasSize(width: 1280, height: 720),
            layers: [_layer(LayerKind.storyboard, 'Storyboard B')],
          ),
        ],
      ),
    ],
  );
}

Layer _layer(LayerKind kind, String name) {
  return Layer(
    id: LayerId('layer-${kind.name}-$name'),
    name: name,
    kind: kind,
    frames: [
      Frame(
        id: FrameId('frame-${kind.name}-$name'),
        duration: 1,
      ),
    ],
  );
}
