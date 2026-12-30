import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/canvas_viewport.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/services/paint_gaps.dart';
import 'package:anicel/src/services/pixel_marks.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/shiage/shiage_gap_marks.dart';
import 'package:anicel/src/ui/shiage/shiage_view.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';
import 'package:anicel/src/ui/widgets/field_slider.dart';

import '../../helpers/a_canvas_standing_on_a_frame.dart'
    show opensTheEnginesScreens;
import '../../helpers/a_fill_on_the_engine.dart' show celOfPixels;
import '../../helpers/rail_group_button.dart';

/// 🗣️I-213 ③ (유저 2026-12-10, 「빈 틈 … 표시를 벡터 UI 빨간 사각형으로」):
/// switched on in the finishing panel, the holes left unpainted in the
/// cels its checks look at — none thicker than its thickness (-Q5 2,
/// `paintGapsOf`) — are boxed red over the canvas, a line the screen's
/// own width at any zoom.
void main() {
  opensTheEnginesScreens();
  Finder key(String keyValue) => find.byKey(ValueKey<String>(keyValue));
  const black = [0, 0, 0, 255];

  /// A cel painted where [art] is `#`, its top left at ([left], [top]).
  BitmapSurface drawn(
    CanvasSize canvas,
    List<String> art, {
    int left = 0,
    int top = 0,
  }) => celOfPixels(canvas, {
    for (var y = 0; y < art.length; y += 1)
      for (var x = 0; x < art[y].length; x += 1)
        if (art[y][x] == '#') (left + x, top + y): black,
  });

  List<PaintGap>? marked(WidgetTester tester) {
    final marks = find.byKey(const ValueKey<String>('shiage-gap-marks'));
    if (marks.evaluate().isEmpty) {
      return null;
    }
    final paint = tester.widget<CustomPaint>(marks);
    return (paint.painter! as ShiageGapMarksPainter).gaps;
  }

  /// The marks built again, and what they found let land: a read gives way
  /// between its slices, past the frame that asked it.
  Future<void> foundAgain(WidgetTester tester) async {
    await tester.pump();
    await tester.pumpAndSettle();
  }

  for (final zoom in [1.0, 4.0]) {
    test('a box stands ${ShiageGapMarksPainter.room} of the screen\'s '
        'pixels off its hole, its line as wide, at zoom $zoom', () {
      final viewport = CanvasViewport(zoom: zoom, panX: 10, panY: 20);
      final painter = ShiageGapMarksPainter(
        gaps: [(left: 3, top: 2, right: 4, bottom: 3)],
        viewport: viewport,
      );
      const room = ShiageGapMarksPainter.room;
      // The hole's edges on the screen, and its middle.
      final (left, right) = (3 * zoom + 10, 4 * zoom + 10);
      final (top, bottom) = (2 * zoom + 20, 3 * zoom + 20);
      final (across, down) = ((left + right) / 2, (top + bottom) / 2);

      expect(
        (Canvas canvas) => painter.paint(canvas, const Size(200, 200)),
        paints..path(
          includes: [
            Offset(left - room + 0.1, down),
            Offset(right + room - 0.1, down),
            Offset(across, top - room + 0.1),
            Offset(across, bottom + room - 0.1),
          ],
          excludes: [
            Offset(left - room - 0.1, down),
            Offset(right + room + 0.1, down),
            Offset(across, top - room - 0.1),
            Offset(across, bottom + room + 0.1),
          ],
          strokeWidth: ShiageGapMarksPainter.line,
          color: Color(semiTransparentMark.argb),
        ),
      );
    });
  }

  testWidgets('the marks are found again as the thickness is set, and as '
      'the cel is drawn on', (tester) async {
    const canvas = CanvasSize(width: 9, height: 7);
    final cels = ValueNotifier([
      drawn(canvas, [
        '#######',
        '#.#...#',
        '#.#...#',
        '#.#...#',
        '#######',
      ], left: 1, top: 1),
    ]);
    final view = ValueNotifier(const ShiageView(gaps: true));
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: ValueListenableBuilder(
          valueListenable: view,
          builder: (context, view, _) => ShiageGapMarks(
            view: view,
            cels: (moves: cels, of: (_) => cels.value, giveWay: () async {}),
            canvas: canvas,
            viewport: CanvasViewport(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    const band = (left: 2, top: 2, right: 3, bottom: 5);
    const square = (left: 4, top: 2, right: 7, bottom: 5);

    expect(marked(tester), [band]);

    view.value = view.value.copyWith(gapThickness: 3);
    await foundAgain(tester);

    expect(marked(tester), [band, square]);

    cels.value = [
      drawn(canvas, [
        '#######',
        '###...#',
        '###...#',
        '###...#',
        '#######',
      ], left: 1, top: 1),
    ];
    await foundAgain(tester);

    expect(marked(tester), [square]);
  });

  testWidgets('in the app, switched on in the panel, the canvas boxes the '
      'hole in the cel stood on, and off, none', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1600, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(theme: buildAppTheme(), home: const HomePage()),
    );
    await tester.pumpAndSettle();
    final session = tester
        .widget<EditorWorkspace>(find.byType(EditorWorkspace))
        .session;
    await tester.tap(railGroupButton('rail-L5'));
    await tester.pumpAndSettle();
    await tester.tap(key('panel-tab-${EditorWorkspace.shiageTabId}'));
    await tester.pumpAndSettle();

    final cut = session.requireActiveCut;
    final row = session.activeLayer!;
    final cel = session.brushFrameKeyForCut(
      cut,
      row.id,
      PictureId.first(row.frames.first.id),
    );
    final store = session.renderCaches.brushFrameStore;
    store.storeBakedSurface(
      cel,
      drawn(cut.canvasSize, ['###', '#.#', '###'], left: 10, top: 20),
    );
    store.markCelEdited(cel);
    await tester.pumpAndSettle();

    expect(marked(tester), isNull);

    await tester.ensureVisible(key('shiage-gaps-ring'));
    await tester.pumpAndSettle();
    await tester.tap(key('shiage-gaps-ring'));
    await foundAgain(tester);

    expect(session.shiageView.value.gaps, isTrue);
    expect(marked(tester), [(left: 11, top: 21, right: 12, bottom: 22)]);

    final thickness = tester.widget<FieldSlider>(key('shiage-gap-thickness'));
    expect(thickness.value, ShiageView.defaultGapThickness);
    thickness.onChanged!(5);
    expect(session.shiageView.value.gapThickness, 5);

    await tester.tap(key('shiage-gaps-ring'));
    await tester.pumpAndSettle();

    expect(marked(tester), isNull);
  });
}
