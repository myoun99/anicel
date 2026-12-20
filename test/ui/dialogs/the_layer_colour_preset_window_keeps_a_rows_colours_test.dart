import 'dart:io';

import 'package:anicel/src/models/layer_color.dart';
import 'package:anicel/src/services/layer_color_preset_library.dart';
import 'package:anicel/src/ui/dialogs/layer_color_preset_window.dart';
import 'package:anicel/src/ui/widgets/swatch_dot.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/settle_async.dart';
import '../../helpers/temp_dir.dart';

/// THE ONE WINDOW the layer colour presets are kept in (card
/// a-row-shows-in-one-colour) — the fx presets' window over another kind
/// (`the_fx_preset_window_keeps_the_presets_test` holds its buttons and
/// order): what its add keeps and what its rows show.
void main() {
  late Directory room;
  late LayerColorPresetLibrary presets;

  setUp(() {
    room = Directory.systemTemp.createTempSync('anicel_layer_colour_window_');
    presets = LayerColorPresetLibrary(filePath: '${room.path}/presets.json');
  });
  tearDown(() {
    presets.dispose();
    deleteTempQuietly(room);
  });

  const shadow = LayerColor(main: 0xFF1030C0, sub: 0xFFD0E0FF);

  Finder keyed(String part) =>
      find.byKey(ValueKey<String>('layer-color-preset-$part'));

  Future<void> open(WidgetTester tester, {required LayerColor? shown}) async {
    await tester.binding.setSurfaceSize(const Size(900, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Center(
            child: TextButton(
              onPressed: () => showLayerColorPresetWindow(
                context,
                presets: presets,
                shown: shown,
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(keyed('window'), findsOneWidget);
  }

  testWidgets('🎯added, the row\'s two colours join the list under the name '
      'given, its row showing both before it', (tester) async {
    await open(tester, shown: shadow);
    await tester.tap(keyed('add'));
    await tester.pumpAndSettle();
    await tester.enterText(keyed('name-text-field'), '그림자');
    await tester.tap(keyed('name-ok-button'));
    await tester.pump();
    expect(
      await settleAsync(tester, () => presets.presets.isNotEmpty),
      isTrue,
    );
    await tester.pumpAndSettle();

    final saved = presets.presets.single;
    expect((saved.name, saved.color), ('그림자', shadow));
    expect(find.text('그림자'), findsOneWidget);
    final dots = find.descendant(
      of: keyed(saved.id),
      matching: find.byType(SwatchDot),
    );
    expect(
      [for (final dot in tester.widgetList<SwatchDot>(dots)) dot.color],
      [Color(shadow.main), Color(shadow.sub)],
    );
    final name = tester.getRect(find.text('그림자'));
    final row = tester.getRect(keyed(saved.id));
    expect(tester.getRect(dots.last).right, lessThan(name.left));
    expect(name.center.dy, moreOrLessEquals(row.center.dy, epsilon: 1));
  });

  testWidgets('with no row that takes a colour there is nothing to add', (
    tester,
  ) async {
    await open(tester, shown: null);
    expect(tester.widget<TextButton>(keyed('add')).onPressed, isNull);
  });
}
