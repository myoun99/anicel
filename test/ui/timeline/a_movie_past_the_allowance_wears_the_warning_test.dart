import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/ui/timeline/timeline_grid_metrics.dart';
import 'package:anicel/src/ui/timeline/timeline_layer_controls_row.dart';
import 'package:anicel/src/ui/widgets/warning_glyph.dart';

import '../../helpers/reference_to.dart';

/// 🗣️유저 12-10 (a-session-opens-at-most-eight-movies-Q2 = 1): a movie row
/// the memory allowance had no room to open wears the warning after its
/// name — the one every warned row wears ([WarningGlyph]). Its place is kept
/// on every movie row, lit or not: the allowance moves, the name does not.
void main() {
  Layer layer(String id, {String? file}) {
    final row = Layer(
      id: LayerId(id),
      name: id,
      frames: const [],
      timeline: const {},
    );
    return file == null
        ? row
        : row.copyWith(mediaReference: referenceTo(file));
  }

  Widget row(Layer layer, {bool pastAllowance = false}) => MaterialApp(
    home: Material(
      child: TimelineLayerControlsRow(
        layer: layer,
        active: false,
        metrics: TimelineGridMetrics.defaults,
        onSelectLayer: (_) {},
        onToggleLayerVisibility: (_) {},
        onLayerOpacityChanged: (_, _) {},
        onToggleLayerTimesheet: (_) {},
        onLayerMarkSelected: (_, _) {},
        isMoviePastAllowance: pastAllowance,
      ),
    ),
  );

  Finder warning(String id) =>
      find.byKey(ValueKey<String>('layer-past-allowance-$id'));

  Color? inkOf(WidgetTester tester, String id) =>
      tester.widget<Icon>(warning(id)).color;

  testWidgets('a movie past the allowance wears the warning lit', (
    tester,
  ) async {
    await tester.pumpWidget(
      row(layer('clip', file: 'clip.mp4'), pastAllowance: true),
    );
    final error = Theme.of(tester.element(warning('clip'))).colorScheme.error;
    expect(inkOf(tester, 'clip'), error);
  });

  testWidgets('one within it keeps the place, unlit', (tester) async {
    await tester.pumpWidget(row(layer('clip', file: 'clip.mp4')));
    expect(warning('clip'), findsOneWidget);
    expect(inkOf(tester, 'clip'), Colors.transparent);
  });

  testWidgets('a row of no movie has no such place', (tester) async {
    await tester.pumpWidget(row(layer('still', file: 'bg.png')));
    expect(warning('still'), findsNothing);
    await tester.pumpWidget(row(layer('drawing')));
    expect(warning('drawing'), findsNothing);
  });
}
