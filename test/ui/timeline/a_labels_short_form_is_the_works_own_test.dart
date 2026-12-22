import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/label_words.dart';
import 'package:anicel/src/models/layer_mark.dart';
import 'package:anicel/src/models/layer_process.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/timeline/layer_label_controls.dart';
import 'package:anicel/src/ui/timeline/layer_plate_words.dart'
    show RenderLabelPlate;

/// 🗣️each-labels-short-form-and-suffix-are-set-from-its-list (유저
/// 2026-12-20: 「라벨마다 축약어,접미사 설정가능」): a short form the work
/// writes its own is what every chip of its rows writes — at once, and back
/// with one undo.
void main() {
  testWidgets('a short form the work sets is written on its rows\' chips, '
      'and one undo takes it back', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1600, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(const MaterialApp(home: HomePage()));
    await tester.pumpAndSettle();
    final session = tester
        .widget<EditorWorkspace>(find.byType(EditorWorkspace))
        .session;
    final layout = layerStepAbbrev(LayerProcess.layout);
    List<String> written() => [
      for (final plate in tester.renderObjectList<RenderLabelPlate>(
        find.byType(LayerMarkPlate),
      ))
        ...plate.words.map((word) => word.text),
    ];
    expect(
      session.layers.map((layer) => layer.mark),
      contains(const LayerMark(process: LayerProcess.layout)),
      reason: '⛔premise: a row of the layout',
    );
    expect(written(), contains(layout), reason: '⛔premise: the app\'s word');

    session.projectSettings.setLabelWords(
      LabelWords.none.withShortForm(
        AppText.language,
        LayerProcess.layout,
        'LYT',
      ),
    );
    await tester.pump();
    expect(written(), contains('LYT'));
    expect(written(), isNot(contains(layout)));

    session.undo();
    await tester.pumpAndSettle();
    expect(written(), contains(layout));
    expect(written(), isNot(contains('LYT')));
  });
}
