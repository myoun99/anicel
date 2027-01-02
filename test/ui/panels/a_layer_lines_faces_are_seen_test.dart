import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/layer.dart' show celsFirstShownIn;
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/panels/layer_cel_row.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';
import 'package:anicel/src/ui/timeline/layer_label_controls.dart'
    show LayerBlendModeChip;

import '../../helpers/a_session_of_painted_rows.dart' show drawingRow;
import '../../helpers/looks_hidden.dart';
import '../../helpers/test_window.dart';
import '../../helpers/the_layer_panel.dart';

/// The faces of the layer panel's lines — a row's, a cel's and a layer
/// inside one, which the page as it opens lists none of — are seen where
/// they stand: nothing opaque between one and the sheet it lays its look on
/// ([hiddenLooks]). Of everything the page does show,
/// `pointer_sweep.dart` says it.
const _capture = ValueKey<String>('layer-lines-capture');
const _size = Size(1600, 1000);

void main() {
  Future<void> pumpApp(WidgetTester tester) async {
    openTestWindow(tester, _size);
    await tester.pumpWidget(
      RepaintBoundary(
        key: _capture,
        // The app's own colours: a plate and the line on it are seen, or
        // not, by them.
        child: MaterialApp(theme: buildAppTheme(), home: const HomePage()),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('🎯nothing opaque stands between a face of the layer panel and '
      'its sheet, on a line stood on or not, and a blend\'s edge is seen on '
      'every one (F-768)', (tester) async {
    await pumpApp(tester);
    final session = tester
        .widget<EditorWorkspace>(find.byType(EditorWorkspace))
        .session;
    final row = drawingRow(session, const [2]);
    session
      ..selectFrameIndex(0)
      ..celLayers.add(
        row,
        celsFirstShownIn(session.layerById(row)!).first.cel,
      );
    await tester.pumpAndSettle();
    await openTheLayerPanel(tester);
    expect(hiddenLooks(), isEmpty);

    List<LayerCelRow> listed() => [
      ...tester.widgetList<LayerCelRow>(find.byType(LayerCelRow)),
    ];
    Finder chipOf(LayerCelRow line) => find.descendant(
      of: find.byWidget(line),
      matching: find.byType(LayerBlendModeChip),
    );
    // Past the panel's right side, where it is too narrow for its rows.
    await Scrollable.ensureVisible(
      tester.element(
        chipOf(listed().firstWhere((line) => line.standOf().stood)),
      ),
      alignment: 0.5,
    );
    await tester.pumpAndSettle();
    final lines = [
      for (final line in listed())
        if (line.face.cel != null &&
            chipOf(line).hitTestable().evaluate().isNotEmpty)
          line,
    ];
    expect(
      {for (final line in lines) line.standOf().stood},
      {true, false},
      reason: '⛔전제: one stood on in sight, others not',
    );

    late ByteData shot;
    await tester.runAsync(() async {
      final image = await tester
          .renderObject<RenderRepaintBoundary>(find.byKey(_capture))
          .toImage();
      shot = (await image.toByteData())!;
      image.dispose();
    });
    int lightAt(int x, int y) {
      final i = (y * _size.width.toInt() + x) * 4;
      return shot.getUint8(i) + shot.getUint8(i + 1) + shot.getUint8(i + 2);
    }

    final edges = {
      for (final line in lines)
        '${line.face.at}': () {
          final chip = tester.getRect(chipOf(line));
          // In past its left edge, short of its word: how far that is from
          // the ground outside it, in whichever pixels it lies.
          final y = chip.center.dy.round();
          final left = chip.left.floor();
          final ground = lightAt(left - 2, y);
          return [
            for (var x = left - 1; x <= left + 1; x += 1)
              (lightAt(x, y) - ground).abs(),
          ].reduce((a, b) => a + b);
        }(),
    };
    for (final MapEntry(:key, :value) in edges.entries) {
      expect(value, greaterThan(24), reason: '$key of $edges');
    }
  });
}
