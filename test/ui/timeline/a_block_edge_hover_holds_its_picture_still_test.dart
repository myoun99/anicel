import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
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
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/ui/input/value_control_pointers.dart';
import 'package:anicel/src/ui/timeline/row_picture.dart';
import 'package:anicel/src/ui/timeline/timeline_row_edit_chrome.dart'
    show TimelineRowEditChromePainter;

import '../../helpers/a_canvas_standing_on_a_frame.dart';
import '../../helpers/named_finders.dart';
import '../../helpers/timeline_host.dart';
import 'timeline_row_chrome_probe.dart';

/// 🗣️H121 (유저 2026-12-03, 17시 빌드): 「블록 엣지에 호버할때 해당 블록에서
/// 커서랑 가까운 일부 그림이 1프레임정도 위치가 튀엇다가 돌아와.」 · 「엣지
/// 드래그중에도 마찬가지」 — a big row's block pictures hold still, every
/// frame, while a hand rests on a block's edge and while it drags it.
void main() {
  opensTheEnginesScreens();
  tearDown(debugClearValueControlPointers);

  const row = LayerId('l0');

  Project project() => Project(
    id: const ProjectId('h121'),
    name: 'H121',
    createdAt: DateTime.utc(2026, 12, 4),
    tracks: [
      Track(
        id: const TrackId('t'),
        name: 'V',
        cuts: [
          Cut(
            id: const CutId('c'),
            name: 'C',
            duration: 24,
            canvasSize: const CanvasSize(width: 640, height: 360),
            layers: [
              Layer(
                id: row,
                name: 'A',
                kind: LayerKind.animation,
                frames: [
                  for (final id in ['f1', 'f2'])
                    Frame(id: FrameId(id), duration: 1),
                ],
                timeline: const {
                  0: TimelineExposure.drawing(FrameId('f1'), length: 6),
                  8: TimelineExposure.drawing(FrameId('f2'), length: 6),
                },
              ),
            ],
          ),
        ],
      ),
    ],
  );

  Future<ui.Image> red(WidgetTester tester) async => (await tester.runAsync(
    () async {
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawRect(
        const Rect.fromLTWH(0, 0, 32, 18),
        Paint()..color = const Color(0xFFFF0000),
      );
      final picture = recorder.endRecording();
      try {
        return await picture.toImage(32, 18);
      } finally {
        picture.dispose();
      }
    },
  ))!;

  RowPictures redPictures(ui.Image image) => (
    standsAt: (_) => 0,
    at: (_, _, {required shownHeight}) =>
        (canvas: const ui.Size(16, 9), image: image, drawn: true),
    noticesFor: (_) => const _Silent(),
    cursor: const _Silent(),
  );

  /// The red the row shows, column by column across its box: how many red
  /// pixels stand in each.
  Future<List<int>> redColumns(WidgetTester tester) async {
    final element = tester.element(find.named('timeline-layer-row-l0'));
    final rowBox = element.renderObject! as RenderBox;
    final boundary = rowBox.parent is RenderRepaintBoundary
        ? rowBox.parent! as RenderRepaintBoundary
        : element.findAncestorRenderObjectOfType<RenderRepaintBoundary>()!;
    final ratio = tester.view.devicePixelRatio;
    final image = (await tester.runAsync(
      () => boundary.toImage(pixelRatio: ratio),
    ))!;
    final bytes = (await tester.runAsync(
      () => image.toByteData(format: ui.ImageByteFormat.rawRgba),
    ))!;
    final origin = rowBox.localToGlobal(Offset.zero, ancestor: boundary);
    final rect = origin & rowBox.size;
    final columns = <int>[];
    final width = image.width;
    for (var x = (rect.left * ratio).ceil(); x < rect.right * ratio; x += 1) {
      var count = 0;
      for (var y = (rect.top * ratio).ceil(); y < rect.bottom * ratio; y += 1) {
        final at = (y * width + x) * 4;
        if (x < 0 || x >= width || at + 3 >= bytes.lengthInBytes) {
          continue;
        }
        if (bytes.getUint8(at) > 200 &&
            bytes.getUint8(at + 1) < 60 &&
            bytes.getUint8(at + 2) < 60) {
          count += 1;
        }
      }
      columns.add(count);
    }
    image.dispose();
    return columns;
  }

  Future<void> bigRowShown(WidgetTester tester) async {
    final image = await red(tester);
    addTearDown(image.dispose);
    final s = await pumpTimelineHost(
      tester,
      project(),
      pictures: redPictures(image),
    );
    s.railView.bigRowIds.value = {row};
    await tester.pumpAndSettle();
  }

  /// Where the first block ends — the middle of its grip, the edge a hand
  /// takes.
  Offset firstBlocksEnd(WidgetTester tester) => timelineRowChromeCenter(
    tester,
    row.value,
    'block-edge-grip-end-${row.value}-0',
  );

  for (final ratio in const [3.0, 1.25, 1.5, 1.75]) {
    group('at $ratio', () {
      setUp(() {
        final view = TestWidgetsFlutterBinding.instance.platformDispatcher
            .implicitView!;
        view.devicePixelRatio = ratio;
        addTearDown(view.resetDevicePixelRatio);
      });

      testWidgets('🎯a hand resting on a block\'s edge moves none of its row\'s '
          'pictures, in any frame', (tester) async {
        await bigRowShown(tester);
        final still = await redColumns(tester);
        expect(
          still.where((count) => count > 0),
          isNotEmpty,
          reason: '⛔premise: the blocks show their red pictures',
        );

        final hand = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await hand.addPointer(location: Offset.zero);
        addTearDown(hand.removePointer);
        await hand.moveTo(firstBlocksEnd(tester));
        for (var frame = 0; frame < 6; frame += 1) {
          await tester.pump();
          expect(await redColumns(tester), still, reason: 'frame $frame');
        }
        expect(aGripIsLit(tester), isTrue, reason: '⛔premise: the hand is on it');
        await tester.pumpAndSettle();
        expect(await redColumns(tester), still, reason: 'settled');
      });

      testWidgets('🎯a hand dragging a block\'s end shows, in the first frame '
          'of each step, the pictures that step settles on', (tester) async {
        await bigRowShown(tester);
        final still = await redColumns(tester);

        final hand = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await hand.addPointer(location: Offset.zero);
        addTearDown(hand.removePointer);
        await hand.moveTo(firstBlocksEnd(tester));
        await tester.pumpAndSettle();
        await hand.down(firstBlocksEnd(tester));
        await tester.pump();
        expect(await redColumns(tester), still, reason: 'pressed');
        for (var step = 0; step < 6; step += 1) {
          await hand.moveBy(const Offset(4, 0));
          await tester.pump();
          final first = await redColumns(tester);
          await tester.pumpAndSettle();
          expect(first, await redColumns(tester), reason: 'step $step');
        }
        await hand.up();
        await tester.pumpAndSettle();
      });
    });
  }
}

class _Silent implements Listenable {
  const _Silent();

  @override
  void addListener(VoidCallback listener) {}

  @override
  void removeListener(VoidCallback listener) {}
}

/// Whether a row's edit chrome holds a grip under the hand — the hover the
/// test means to make.
bool aGripIsLit(WidgetTester tester) => tester
    .widgetList<CustomPaint>(find.byType(CustomPaint))
    .map((paint) => paint.painter)
    .whereType<TimelineRowEditChromePainter>()
    .any((painter) => painter.hoveredId != null);
