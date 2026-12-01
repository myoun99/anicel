import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/ui/canvas/canvas_touch_contacts.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/timeline/timeline_frame_geometry.dart';
import 'package:anicel/src/ui/timeline/timeline_frame_range_gesture.dart';

import '../../helpers/timeline_host.dart';
import 'timeline_cell_probe.dart';

/// 🗣️I-182 (유저 2026-11-30): 「쉬프트 누른채로 대상 … 선택하면 현재랑
/// 대상이랑 범위선택하는기능. 이는 범위선택가능한 곳 모두. 프레임블록이라던가」.
///
/// A Shift press on a cel selects from the cel you stand on — the standing
/// row at the playhead — to the cel pressed, through the cells' own sweep
/// (the span sliced off the rows the grid draws, snapped to whole blocks),
/// and stands nowhere: the row and the playhead stay. Held into a drag it
/// sweeps on from the same cel, inside the selection too — it never moves
/// a block.
///
/// ⚠️Every press is a real pointer on a cel (`timelineCellCenter`).
void main() {
  /// Three cel rows, bottom to top, each holding a drawing at 2 and at 6,
  /// standing on [lower] at frame 2.
  Future<
    ({
      EditorSessionManager s,
      LayerId lower,
      LayerId middle,
      LayerId upper,
    })
  >
  threeRows(WidgetTester tester) async {
    final s = await pumpTimelineHost(
      tester,
      createDefaultProject(),
      surface: const Size(900, 446),
    );
    LayerId added() {
      s.layerStack.addLayerOfKind(LayerKind.animation);
      return s.activeLayer!.id;
    }

    void drawAt2And6() {
      for (final frame in const [2, 6]) {
        s.selectFrameIndex(frame);
        s.createDrawingAtCurrentFrame();
      }
    }

    final lower = s.activeLayer!.id;
    drawAt2And6();
    final middle = added();
    drawAt2And6();
    final upper = added();
    drawAt2And6();
    s.selectLayer(lower);
    s.selectFrameIndex(2);
    await tester.pumpAndSettle();
    return (s: s, lower: lower, middle: middle, upper: upper);
  }

  Offset cel(WidgetTester tester, LayerId row, int frame) =>
      timelineCellCenter(tester, row.value, frame);

  Future<void> press(
    WidgetTester tester,
    Offset at, {
    PointerDeviceKind kind = PointerDeviceKind.mouse,
  }) async {
    final gesture = await tester.startGesture(at, kind: kind);
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
  }

  Future<void> shiftPress(WidgetTester tester, Offset at) async {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await press(tester, at);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  }

  Set<LayerId> spanned(EditorSessionManager s) =>
      s.frameRangeSelection.value?.spanLayerIds.toSet() ?? const {};

  List<Object?> frameIdsOf(EditorSessionManager s, LayerId id) {
    final layer = s.requireActiveCut.layers.firstWhere(
      (layer) => layer.id == id,
    );
    return [
      for (var frame = 0; frame < 9; frame += 1) layer.timeline[frame]?.frameId,
    ];
  }

  testWidgets('a Shift press selects from the cel you stand on to the cel '
      'pressed, and stands where it stood', (tester) async {
    final (:s, :lower, :middle, :upper) = await threeRows(tester);
    expect(s.frameRangeSelection.value, isNull, reason: '⛔전제');

    await shiftPress(tester, cel(tester, upper, 6));

    final selection = s.frameRangeSelection.value;
    expect(spanned(s), {lower, middle, upper});
    expect(selection!.contains(2) && selection.contains(6), isTrue);
    expect(s.currentFrameIndex, 2, reason: 'the playhead stays');
    expect(
      s.standing.timelineStandingRow,
      LayerRowAddress(lower),
      reason: 'the press selects, it does not stand',
    );
  });

  testWidgets('Shift held into a drag sweeps on from the cel you stand on — '
      'from inside the selection too, and moves no block', (tester) async {
    final (:s, :lower, :middle, :upper) = await threeRows(tester);
    await shiftPress(tester, cel(tester, upper, 6));
    expect(spanned(s), {lower, middle, upper}, reason: '⛔전제');
    final before = [
      for (final row in [lower, middle, upper]) frameIdsOf(s, row),
    ];

    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    // On another row than the press before it: the same cel pressed twice
    // is a double tap, the cel's activation.
    final from = cel(tester, middle, 6);
    final to = cel(tester, middle, 3);
    final gesture = await tester.startGesture(
      from,
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    for (var step = 1; step <= 6; step += 1) {
      await gesture.moveTo(Offset.lerp(from, to, step / 6)!);
      await tester.pump();
    }
    await gesture.up();
    await tester.pumpAndSettle();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);

    expect(spanned(s), {lower, middle});
    expect(
      [for (final row in [lower, middle, upper]) frameIdsOf(s, row)],
      before,
      reason: 'a Shift drag never moves blocks',
    );
    expect(s.standing.timelineStandingRow, LayerRowAddress(lower));
    expect(s.currentFrameIndex, 2);
  });

  testWidgets("a pen's press beside a resting finger is the Shift press", (
    tester,
  ) async {
    final (:s, :lower, :middle, upper: _) = await threeRows(tester);
    CanvasTouchContacts.noteAppWide(
      const PointerDownEvent(pointer: 77, kind: PointerDeviceKind.touch),
    );
    addTearDown(
      () => CanvasTouchContacts.noteAppWide(
        const PointerUpEvent(pointer: 77, kind: PointerDeviceKind.touch),
      ),
    );

    await press(
      tester,
      cel(tester, middle, 6),
      kind: PointerDeviceKind.stylus,
    );

    expect(spanned(s), {lower, middle});
    expect(s.currentFrameIndex, 2);
  });

  testWidgets("a finger's press with Shift held — a tablet's keyboard — "
      'selects as a mouse does', (tester) async {
    final (:s, :lower, :middle, upper: _) = await threeRows(tester);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await press(
      tester,
      cel(tester, middle, 6),
      kind: PointerDeviceKind.touch,
    );
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);

    expect(spanned(s), {lower, middle});
    expect(s.currentFrameIndex, 2);
    expect(s.standing.timelineStandingRow, LayerRowAddress(lower));
  });

  testWidgets("a finger's press beside a resting finger is no Shift press — "
      'its second finger stays a pinch (I-136)', (tester) async {
    final (:s, lower: _, :middle, upper: _) = await threeRows(tester);
    CanvasTouchContacts.noteAppWide(
      const PointerDownEvent(pointer: 77, kind: PointerDeviceKind.touch),
    );
    addTearDown(
      () => CanvasTouchContacts.noteAppWide(
        const PointerUpEvent(pointer: 77, kind: PointerDeviceKind.touch),
      ),
    );

    await press(
      tester,
      cel(tester, middle, 6),
      kind: PointerDeviceKind.touch,
    );

    expect(s.frameRangeSelection.value, isNull);
    expect(s.standing.timelineStandingRow, LayerRowAddress(middle));
    expect(s.currentFrameIndex, 6);
  });

  testWidgets('a plain press after it stands there and lets the range go, '
      'as every press does (T10)', (tester) async {
    final (:s, lower: _, :middle, :upper) = await threeRows(tester);
    await shiftPress(tester, cel(tester, upper, 6));
    expect(s.frameRangeSelection.value, isNotNull, reason: '⛔전제');

    await press(tester, cel(tester, middle, 6));

    expect(s.frameRangeSelection.value, isNull);
    expect(s.standing.timelineStandingRow, LayerRowAddress(middle));
    expect(s.currentFrameIndex, 6);
  });

  // A Shift press selects in place of the pick, so its down is no plain
  // press's — it lets nothing go even where it selects nothing: the conte
  // row's, its playhead parked in a gap, has no cut to select in.
  testWidgets('a Shift press that selects nothing lets no selection go', (
    tester,
  ) async {
    const row = LayerRowAddress(LayerId('row'));
    final geometry = ValueNotifier(
      const TimelineFrameGeometry(
        frameCellExtent: 20,
        frameStartIndex: 0,
        frameEndIndexExclusive: 20,
      ),
    );
    addTearDown(geometry.dispose);
    var cleared = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 400,
              height: 24,
              child: Stack(
                children: [
                  TimelineFrameRangeGestureLayer(
                    row: row,
                    geometry: geometry,
                    crossAxisExtent: 24,
                    callbacks: TimelineRangeGestureCallbacks(
                      isInSelection: (_, _) => false,
                      onSelectUpdate: (_, _, _, _, {required from}) {},
                      onTapClear: (_) => cleared += 1,
                      onMoveBegin: (_, _) => false,
                      onMoveUpdate: (_, _) {},
                      onMoveEnd: () {},
                      onMoveCancel: () {},
                      shiftFrom: () => (row: row, frame: 2),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tapAt(const Offset(150, 12), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(cleared, 1, reason: '⛔전제: a plain press lets it go');

    cleared = 0;
    // Out of the press before's double-tap window.
    await tester.pump(const Duration(milliseconds: 500));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.tapAt(const Offset(150, 12), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);

    expect(cleared, 0);
  });
}
