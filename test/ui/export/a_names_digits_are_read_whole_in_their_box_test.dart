import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/export_cel_naming.dart';
import 'package:anicel/src/models/export_spec.dart';
import 'package:anicel/src/ui/export/export_settings_modules.dart';
import 'package:anicel/src/ui/theme/app_theme.dart' show buildAppTheme;

import '../../helpers/app_faces.dart';
import '../../helpers/number_box.dart';

/// F-746 (검증/메인PC 12-24): the pencil beside a number took its width out
/// of the cels' digits box, whose seat was not widened for it as the
/// stills' was, and 「10」 was cut. The box has its width itself.
///
/// In the app's own faces: the test font is far wider.
void main() {
  setUpAll(loadTheAppFaces);

  final typed = TextEditingController();
  final folder = ExportAffixFields();
  final prefixes = {
    for (final kind in ExportCelKind.values) kind: TextEditingController(),
  };
  tearDownAll(() {
    typed.dispose();
    folder.dispose();
    for (final prefix in prefixes.values) {
      prefix.dispose();
    }
  });

  for (final (keyValue, module) in [
    (
      'export-naming-digits-field',
      ExportSequenceNamingModule(
        naming: const ExportSequenceNaming(),
        ghost: 'C001',
        enabled: true,
        onChanged: (_) {},
        onNamed: () {},
        baseNameController: typed,
      ),
    ),
    (
      'export-cel-digits-field',
      ExportCelNamingModule(
        naming: const ExportCelNaming(),
        enabled: true,
        onChanged: (_) {},
        suffixController: typed,
        prefixControllers: prefixes,
        projectFolderFields: folder,
        cutFolderFields: folder,
      ),
    ),
  ]) {
    testWidgets('two digits stand whole in $keyValue', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(),
          home: Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(width: 280, child: module),
            ),
          ),
        ),
      );
      await typeInTheBox(tester, keyValue, '10');
      final written = tester.state<EditableTextState>(
        find.descendant(
          of: find.byKey(ValueKey<String>(keyValue)),
          matching: find.byType(EditableText),
        ),
      );
      expect(written.renderEditable.maxScrollExtent, 0);
      expect(tester.takeException(), isNull);
    });
  }
}
