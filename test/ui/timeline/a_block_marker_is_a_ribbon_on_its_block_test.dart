import 'dart:typed_data';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/gestures.dart'
    show
        PointerDeviceKind,
        kLongPressTimeout,
        kPressTimeout,
        kSecondaryMouseButton;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/block_marker.dart';
import 'package:anicel/src/models/camera_instruction.dart';
import 'package:anicel/src/models/exposure_instruction.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/ruler_marker.dart' show RulerMarkerColor;
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/ui/input/held_press.dart';
import 'package:anicel/src/ui/theme/ruler_marker_palette.dart';
import 'package:anicel/src/ui/timeline/axis_turn.dart';
import 'package:anicel/src/ui/timeline/press_menu_scope.dart';
import 'package:anicel/src/ui/timeline/timeline_beat_lines.dart'
    show timelineBlockPaperShape;
import 'package:anicel/src/ui/timeline/timeline_block_markers.dart';
import 'package:anicel/src/ui/timeline/timeline_cell_exposure_state.dart';
import 'package:anicel/src/ui/timeline/timeline_exposure_comma_drag_policy.dart'
    show TimelineCommaDragCallbacks;
import 'package:anicel/src/ui/timeline/timeline_frame_cells_row.dart';
import 'package:anicel/src/ui/timeline/timeline_frame_geometry.dart';
import 'package:anicel/src/ui/timeline/timeline_frame_range_gesture.dart'
    show TimelineRangeGestureCallbacks;
import 'package:anicel/src/ui/timeline/timeline_frame_span_layout.dart';
import 'package:anicel/src/ui/timeline/timeline_row_cells_painter.dart'
    show timelineRowWritingAcross;

import '../../helpers/raster_parity.dart';
import 'timeline_frame_geometry_probe.dart';

/// 🗣️I-186 (유저 2026-12-01): 「블록에 마크를 달 수 있도록」, its Q1
/// (2026-12-04): the ruler marker's ribbon, 「이름 보이게 … 블록 실루엣
/// 안나가고 딱맞는」, and the build (2026-12-06): 「프레임 마커처럼 블록 위에
/// 붙어서 마커가 달려있어야함」 · 「이거 조작불가능한데」.
///
/// A block marker is the ruler marker's ribbon hung from the top of its
/// cell, over the words, and what cuts it is its block's paper (F-270) —
/// pinned by the shapes its painter lays and by the pixels they leave; and
/// a press on it is its own on a row as the app mounts it, its range layer
/// and its grips over the cells.
void main() {
  const cell = 8.0;
  const row = 28.0;
  const frames = 20;
  const origin = Offset(20, 20);
  const pink = BlockMarker(text: 'ここ', color: RulerMarkerColor.pink);

  /// A drawing row with one block over 2..6, a marker on its head and one
  /// on its last cell.
  Layer marked({LayerKind kind = LayerKind.animation}) => Layer(
    id: const LayerId('A'),
    name: 'A',
    kind: kind,
    frames: [Frame(id: const FrameId('a1'), duration: 1)],
    timeline: {
      2: const TimelineExposure.drawing(
        FrameId('a1'),
        length: 4,
        markers: {0: BlockMarker(), 3: pink},
      ),
    },
  );

  final across = timelineBlockMarkerAcross(
    timelineRowWritingAcross(row, blockPictures: false, devicePixelRatio: 1),
    wordExtent: 12,
  );

  test('it hangs from the top of the band it writes in, down to a word '
      'centred in it', () {
    expect(across, (from: 0.0, to: 7.5), reason: 'paper 27, word 12');
    expect(
      timelineBlockMarkerAcross((from: 0, to: 20), wordExtent: 12),
      (from: 0.0, to: 4.0),
    );
  });

  List<Widget> markersOf(Layer layer, Axis axis) => timelineRowBlockMarkers(
    layer: layer,
    geometry: ValueNotifier(
      const TimelineFrameGeometry(
        frameCellExtent: cell,
        frameStartIndex: 0,
        frameEndIndexExclusive: frames,
      ),
    ),
    crossAxisExtent: row,
    across: across,
    axis: axis,
  );

  Future<ByteData> shoot(WidgetTester tester, Axis axis) async {
    final box = sizeAlong(axis, along: frames * cell, across: row);
    await pumpSurface(
      tester,
      TimelineFrameSpanLayout(
        geometry: ValueNotifier(
          const TimelineFrameGeometry(
            frameCellExtent: cell,
            frameStartIndex: 0,
            frameEndIndexExclusive: frames,
          ),
        ),
        crossAxisExtent: row,
        axis: axis,
        children: markersOf(marked(), axis),
      ),
      left: origin.dx,
      width: box.width,
      height: box.height,
    );
    await tester.pump();
    return captureBytes(tester);
  }

  for (final axis in Axis.values) {
    testWidgets('what cuts it is its block\'s paper, from its cell — the '
        'ribbon the ruler marker wears, in its colour ($axis)', (tester) async {
      await shoot(tester, axis);
      final paper = timelineBlockPaperShape(
        axis: axis,
        along: 4 * cell,
        rowExtent: row,
        frameCellExtent: cell,
      );
      expect(paper.tlRadius, const Radius.circular(4), reason: '⛔전제');

      final head = _laidUnder(tester, _ribbonOn(2));
      final last = _laidUnder(tester, _ribbonOn(5));
      // Laid in its band over the word, from its cell.
      expect(head.clips, [
        paper.shift(offsetAlong(axis, along: 0, across: -across.from)),
      ]);
      expect(last.clips, [
        paper.shift(offsetAlong(axis, along: -3 * cell, across: -across.from)),
      ]);
      // The ruler's ribbon over the band: half a pixel in from each end, and
      // flush with its block's edge — 🗣️I-186 (유저 2026-12-08): 「블록마커
      // 위에 블록의 빈공간 보이는데, 그런거 없이 딱 붙여서 빈공간없게」.
      final ribbon = rectAlong(
        axis,
        along: (from: 0.5, to: cell - 0.5),
        across: (from: 0, to: across.to - across.from),
      );
      expect(head.paths.single.getBounds(), ribbon);
      expect(
        head.colors.single,
        rulerMarkerRibbon(RulerMarkerColor.yellow).toARGB32(),
      );
      expect(
        last.colors.single,
        rulerMarkerRibbon(RulerMarkerColor.pink).toARGB32(),
      );
    });

    testWidgets('🚨on the block\'s first and last cells it keeps to the '
        'block\'s rounded corner, and its notch and the word over it show '
        'the block ($axis)', (tester) async {
      final bytes = await shoot(tester, axis);
      final ratio = tester.view.devicePixelRatio;
      int alphaAt(double along, double across) {
        final at = origin + offsetAlong(axis, along: along, across: across);
        final width = (parityCaptureWidth * ratio).round();
        final x = (at.dx * ratio).floor();
        final y = (at.dy * ratio).floor();
        return bytes.getUint8((y * width + x) * 4 + 3);
      }

      // The head's cell is 16..24 along; the block's corner circle stands 4
      // in from its start and from the paper's near edge (0); the ribbon
      // hangs 0..7.5 across, its notch cut up to 5.25 at its middle.
      expect(alphaAt(20, 3), greaterThan(0), reason: '⛔전제: painted');
      expect(
        alphaAt(22, 0.4),
        greaterThan(0),
        reason: 'flush with the edge of its block — no paper above it',
      );
      expect(alphaAt(44, 3), greaterThan(0), reason: '⛔전제: the last');
      expect(
        alphaAt(16.6, 1.2),
        0,
        reason: 'past the block\'s corner, inside the ribbon\'s head',
      );
      expect(alphaAt(47.4, 1.2), 0, reason: 'the last cell\'s corner');
      expect(alphaAt(20, 7), 0, reason: 'the notch');
      expect(alphaAt(20, 15), 0, reason: 'where the word is written');
      expect(alphaAt(28, 3), 0, reason: 'a cell with no marker');
    });
  }

  group('on the timeline\'s rows', () {
    TimelineCellExposureState stateFor(Layer layer, int frameIndex) =>
        TimelineCellExposureState.uncovered;

    /// What the row was asked to do, in order.
    late List<String> heard;

    /// [layer] mounted as the app mounts a row — or, given [shows], the
    /// row it says, drawn again as it changes ([onMoved] hears each whole
    /// frames update a drag reports, as the session's preview does).
    Future<void> mount(
      WidgetTester tester,
      Layer layer, {
      ValueListenable<Layer>? shows,
      ValueChanged<int>? onMoved,
    }) async {
      heard = [];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Material(
              child: PressMenuScope(
                menus: _HeardMenus(heard.add),
                child: BlockMarkerScope(
                verbs: (
                  onBegin: (layerId, frame) {
                    heard.add('begin $layerId $frame');
                    return true;
                  },
                  onUpdate: (frames) {
                    heard.add('update $frames');
                    onMoved?.call(frames);
                  },
                  onEnd: () => heard.add('end'),
                  onCancel: () => heard.add('cancel'),
                  onOpen: (layerId, frame) =>
                      heard.add('marker window $layerId $frame'),
                  onDelete: (layerId, frame) =>
                      heard.add('marker off $layerId $frame'),
                ),
                // As the app mounts it: the range layer and the grips over
                // the cells.
                child: ValueListenableBuilder<Layer>(
                  valueListenable: shows ?? ValueNotifier(layer),
                  builder: (context, layer, _) => TimelineFrameCellsRow(
                  layer: layer,
                  drawnFrameCount: 12,
                  rangeGesture: TimelineRangeGestureCallbacks(
                    isInSelection: (_, _) => false,
                    onSelectUpdate: (_, anchor, head, _, {required from}) =>
                        heard.add('sweep $anchor $head'),
                    onTapClear: (_) {},
                    onMoveBegin: (_, _) => false,
                    onMoveUpdate: (_, _) {},
                    onMoveEnd: () {},
                    onMoveCancel: () {},
                  ),
                  commaDrag: TimelineCommaDragCallbacks(
                    onBegin: (_, start, edge) {
                      heard.add('grip $start');
                      return false;
                    },
                    onUpdate: (_) {},
                    onEnd: () {},
                    onCancel: () {},
                  ),
                  geometry: testFrameGeometry(
                    frameCellExtent: 48,
                    frameEndIndexExclusive: 12,
                  ),
                  crossAxisExtent: 52,
                  exposureStateForLayer: stateFor,
                  onSelectLayer: (_) {},
                  onSelectFrame: (frame) => heard.add('select $frame'),
                  onActivateCell: (layerId, frame) =>
                      heard.add('open $layerId $frame'),
                ),
                ),
              ),
              ),
            ),
          ),
        ),
      );
    }

    /// The row's point [along] its frames and [across] it.
    Offset at(WidgetTester tester, double along, double across) =>
        tester.getTopLeft(find.byType(TimelineFrameCellsRow)) +
        Offset(along, across);

    // 🗣️I-186-Q2: 「블록이 있는 모든 행(SE · 연출 · 트랜지션 포함)」.
    for (final kind in [LayerKind.animation, LayerKind.se]) {
      testWidgets('a ${kind.name} row shows its blocks\' markers', (
        tester,
      ) async {
        await mount(tester, marked(kind: kind));

        for (final frame in [2, 5]) {
          expect(
            _ribbonOn(frame),
            findsOneWidget,
            reason: '$frame',
          );
        }
        expect(
          _ribbonOn(3),
          findsNothing,
        );
      });
    }

    testWidgets('a direction row shows its blocks\' markers', (tester) async {
      await mount(
        tester,
        Layer(
          id: const LayerId('d'),
          name: 'D',
          kind: LayerKind.instruction,
          frames: const [],
          timeline: {
            1: const TimelineExposure.drawing(
              FrameId('d-f1'),
              length: 3,
              instruction: ExposureInstruction(instructionId: 'pan'),
              markers: {1: pink},
            ),
          },
        ),
      );

      expect(
        _ribbonOn(2),
        findsOneWidget,
      );
    });

    testWidgets('a transition row shows its spans\' markers — its blocks are '
        'its stored spans', (tester) async {
      await mount(
        tester,
        Layer(
          id: const LayerId('t'),
          name: 'T',
          kind: LayerKind.transition,
          frames: const [],
          instructions: {
            3: const InstructionEvent(
              instructionId: 'fi',
              length: 4,
              markers: {2: pink},
            ),
          },
        ),
      );

      expect(_ribbonOn(5), findsOneWidget);
      expect(_ribbonOn(3), findsNothing);
    });

    // Cells of 48 on a row of 52: paper 51, the word's 12 centred — the
    // ribbon hangs 0..19.5 across. The head's cell is 96..144 along.
    testWidgets('🗣️Q3: a drag on a marker moves it by whole frames, through '
        'the verbs its panel hands down — past the range layer over the '
        'cells', (tester) async {
      await mount(tester, marked());

      await tester.dragFrom(at(tester, 120, 10), const Offset(96, 0));
      await tester.pumpAndSettle();

      expect(heard.first, 'begin A 2');
      expect(heard, contains('update 2'));
      expect(heard.last, 'end');
      expect(
        heard.where((said) => said.startsWith('sweep')),
        isEmpty,
        reason: 'the marker\'s pan, not the range\'s',
      );
    });

    // 🔬검증/서피스 on the build (12-08): a drag of 2–3 cells drew the ribbon
    // one cell on and no further, and the release left it drawn there with
    // nothing written — the row drawing the marker where the drag had it
    // took the grip away with the ribbon it was on.
    testWidgets('🗣️Q3: the row drawing the marker where the drag has it, '
        'the grip keeps the drag to its release', (tester) async {
      final shows = ValueNotifier(marked());
      addTearDown(shows.dispose);
      final block = marked().timeline[2]!;
      await mount(
        tester,
        marked(),
        shows: shows,
        onMoved: (frames) => shows.value = marked().copyWith(
          timeline: {
            2: block.copyWith(markers: {frames: const BlockMarker(), 3: pink}),
          },
        ),
      );

      final hand = await tester.startGesture(at(tester, 120, 10));
      for (var step = 0; step < 8; step += 1) {
        await hand.moveBy(const Offset(12, 0));
        await tester.pump();
      }
      await hand.up();
      await tester.pumpAndSettle();

      expect(heard, containsAllInOrder(['begin A 2', 'update 1', 'update 2']));
      expect(heard.last, 'end');
    });

    testWidgets('🗣️I-202: a tap on a marker is the marker\'s, a double tap '
        'opens the marker\'s own window and not its cell\'s, and a press '
        'under it is the cell\'s', (tester) async {
      await mount(tester, marked());

      await tester.tapAt(at(tester, 120, 40));
      await tester.pump(const Duration(milliseconds: 500));
      expect(heard, ['select 2']);

      heard.clear();
      await tester.tapAt(at(tester, 120, 10));
      await tester.pump(const Duration(milliseconds: 500));
      expect(heard, isEmpty);

      heard.clear();
      await tester.tapAt(at(tester, 120, 10));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tapAt(at(tester, 120, 10));
      await tester.pump(const Duration(milliseconds: 500));
      expect(heard, ['marker window A 2']);

      heard.clear();
      await tester.dragFrom(at(tester, 120, 40), const Offset(96, 0));
      await tester.pumpAndSettle();
      expect(heard.where((said) => said.startsWith('begin')), isEmpty);
      expect(
        heard.where((said) => said.startsWith('sweep')),
        isNotEmpty,
        reason: 'under the marker the pan is the range\'s, as on any cell',
      );
    });

    // 🗣️I-202: 「우클릭 범위 확장해서 마커에도 우클릭 가능하게. 누르면
    // 편집/삭제 버튼」 — and held, the press menu's other door (I-188).
    for (final (door, press) in <(String, _Press)>[
      (
        'right-clicked',
        (tester, at) async {
          final mouse = await tester.startGesture(
            at,
            kind: PointerDeviceKind.mouse,
            buttons: kSecondaryMouseButton,
          );
          await mouse.up();
          await mouse.removePointer();
          await tester.pump(const Duration(milliseconds: 500));
        },
      ),
      (
        'held',
        (tester, at) async {
          final gesture = await tester.startGesture(at);
          await tester.pump(kLongPressTimeout + kPressTimeout);
          await gesture.up();
          await tester.pump(const Duration(milliseconds: 500));
        },
      ),
    ]) {
      testWidgets('$door, a marker opens its own menu — its window and its '
          'removal, on its cell — and under it the frame\'s', (tester) async {
        await mount(tester, marked());

        await press(tester, at(tester, 120, 10));
        expect(heard, ['marker menu', 'marker window A 2', 'marker off A 2']);

        heard.clear();
        await press(tester, at(tester, 120, 40));
        expect(heard, contains('frame menu'));
        expect(heard, isNot(contains('marker menu')));
      });
    }
  });
}

/// A press at a point of the screen, as a hand makes it.
typedef _Press = Future<void> Function(WidgetTester tester, Offset at);

/// The panel's press menus, heard. A marker's runs both its rows at once,
/// so what each does is heard too.
class _HeardMenus implements PressMenus {
  _HeardMenus(this.say);

  final ValueChanged<String> say;

  @override
  bool frame(
    BuildContext context,
    HeldPress held, {
    required VoidCallback pick,
  }) {
    say('frame menu');
    return true;
  }

  @override
  bool cut(BuildContext context, HeldPress held, {required VoidCallback pick}) {
    say('cut menu');
    return true;
  }

  @override
  bool row(
    BuildContext context,
    HeldPress held,
    TimelineRowAddress row, {
    required VoidCallback pick,
  }) {
    say('row menu');
    return true;
  }

  @override
  bool marker(
    BuildContext context,
    HeldPress held, {
    required VoidCallback edit,
    required VoidCallback delete,
  }) {
    say('marker menu');
    edit();
    delete();
    return true;
  }

  @override
  bool ruler(
    BuildContext context,
    HeldPress held, {
    required VoidCallback add,
  }) {
    say('ruler menu');
    return true;
  }

  @override
  void downLetsGo(int pointer) {}
}

/// The ribbon a block marker on [frame] is drawn by.
Finder _ribbonOn(int frame) => find.byWidgetPredicate(
  (widget) =>
      widget is CustomPaint &&
      widget.painter is BlockMarkerRibbonPainter &&
      (widget.painter! as BlockMarkerRibbonPainter).frame == frame,
);

/// What [ribbon]'s painter lays, at the size it is mounted at.
_RibbonSpy _laidUnder(WidgetTester tester, Finder ribbon) {
  final paint = ribbon.first;
  final spy = _RibbonSpy();
  tester.widget<CustomPaint>(paint).painter!.paint(spy, tester.getSize(paint));
  return spy;
}

/// The shapes a painter clips to and lays, and the colour it lays each in.
class _RibbonSpy implements Canvas {
  final clips = <RRect>[];
  final paths = <Path>[];
  /// As 32-bit ARGB: a paint holds its colour in single precision.
  final colors = <int>[];

  @override
  void clipRRect(RRect rrect, {bool doAntiAlias = true}) => clips.add(rrect);

  @override
  void drawPath(Path path, Paint paint) {
    paths.add(path);
    colors.add(paint.color.toARGB32());
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}
