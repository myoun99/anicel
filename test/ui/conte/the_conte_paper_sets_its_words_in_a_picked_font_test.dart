import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/canvas_viewport.dart';
import 'package:anicel/src/ui/brush/brush_tool_state.dart';
import 'package:anicel/src/ui/conte/conte_ink.dart';
import 'package:anicel/src/ui/conte/conte_tab_host.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/sheet/sheet_text_edit_layer.dart';
import 'package:anicel/src/ui/text/imported_fonts.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/font_file_fixture.dart';
import '../../helpers/font_library_in_memory.dart';

/// 🗣️I-215 (유저 2026-12-10): 「콘티용지패널의 용지서식설정쪽에서 내용/대사의
/// 글자 크기, 폰트 변경가능하게 … 폰트는 그냥 모든 텍스트에 적용되고」 —
/// the conte paper's format window picks the family every word is set in,
/// from the list the text tool picks from (「그 위젯 그대로」): kept with the
/// work, its files joining the project in the same undo step, and a family
/// whose maker keeps it out of documents saying so on its row (I-215-Q1).
void main() {
  late EditorSessionManager session;
  late ImportedFonts fonts;

  Future<void> pumpHost(WidgetTester tester) async {
    session = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(session.dispose);
    fonts = ImportedFonts(
      service: FontLibraryInMemory(),
      picker: () async => null,
      // The engine is not asked: no letter of these is drawn here.
      register: (bytes, {required engineFamily}) async {},
    );
    addTearDown(fonts.dispose);
    for (final (family, fsType) in [('Probe Gothic', 0), ('Probe Locked', 2)]) {
      final brought = await tester.runAsync(
        () => fonts.importBytes(fontFileSaying(family: family, fsType: fsType)),
      );
      expect(brought!.refusal, isNull, reason: '⛔전제: $family is brought');
    }
    final view = ValueNotifier<CanvasViewport?>(null);
    addTearDown(view.dispose);
    final ink = ConteInkController();
    addTearDown(ink.dispose);
    final tool = ValueNotifier<BrushToolState>(BrushToolState.defaults);
    addTearDown(tool.dispose);
    await tester.binding.setSurfaceSize(const Size(900, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListenableBuilder(
            listenable: session,
            builder: (context, _) => ConteTabHost(
              session: session,
              thumbnails: null,
              viewportController: view,
              inkController: ink,
              brushToolState: tool,
              fonts: fonts,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder key(String value) => find.byKey(ValueKey<String>(value));

  Future<void> tap(WidgetTester tester, String value) async {
    await tester.ensureVisible(key(value));
    await tester.pumpAndSettle();
    await tester.tap(key(value));
    await tester.pumpAndSettle();
  }

  Set<String> carried() => {
    for (final file in session.repository.requireProject().fonts)
      file.facts.family,
  };

  testWidgets('a family picked is the work\'s on save, its files join the '
      'project, and one undo takes both back', (tester) async {
    await pumpHost(tester);
    expect(session.timesheetInfo.conteFontFamily, isNull, reason: '⛔전제');

    await tap(tester, 'conte-format-button');
    await tap(tester, 'conte-format-font');
    await tap(tester, 'conte-format-font-Probe Gothic');
    expect(
      find.descendant(
        of: key('conte-format-font'),
        matching: find.text('Probe Gothic'),
      ),
      findsOneWidget,
      reason: 'the button names the family picked',
    );
    await tap(tester, 'conte-format-save-button');

    expect(session.timesheetInfo.conteFontFamily, 'Probe Gothic');
    expect(carried(), {'Probe Gothic'});

    session.undo();
    await tester.pumpAndSettle();
    expect(session.timesheetInfo.conteFontFamily, isNull);
    expect(carried(), isEmpty);
  });

  testWidgets('a window cancelled keeps the family the work had',
      (tester) async {
    await pumpHost(tester);
    await tap(tester, 'conte-format-button');
    await tap(tester, 'conte-format-font');
    await tap(tester, 'conte-format-font-Probe Gothic');
    await tap(tester, 'conte-format-cancel-button');
    expect(session.timesheetInfo.conteFontFamily, isNull);
    expect(carried(), isEmpty);
  });

  testWidgets('a family whose maker keeps it out of documents says on its '
      'row that the PDF prints in the app\'s faces — one that rides says '
      'nothing', (tester) async {
    await pumpHost(tester);
    await tap(tester, 'conte-format-button');
    await tap(tester, 'conte-format-font');
    Finder warned(String family) => find.descendant(
      of: key('conte-format-font-$family'),
      matching: find.text(AppText.strings.contePdfFontLeftOut),
    );
    expect(warned('Probe Locked'), findsOneWidget);
    expect(warned('Probe Gothic'), findsNothing);
  });

  testWidgets('the window opens on the family the work has', (tester) async {
    await pumpHost(tester);
    await tap(tester, 'conte-format-button');
    await tap(tester, 'conte-format-font');
    await tap(tester, 'conte-format-font-Probe Gothic');
    await tap(tester, 'conte-format-save-button');
    expect(session.timesheetInfo.conteFontFamily, 'Probe Gothic', reason: '⛔전제');

    await tap(tester, 'conte-format-button');
    expect(
      find.descendant(
        of: key('conte-format-font'),
        matching: find.text('Probe Gothic'),
      ),
      findsOneWidget,
    );
    await tap(tester, 'conte-format-save-button');
    expect(session.timesheetInfo.conteFontFamily, 'Probe Gothic');
  });

  testWidgets("the paper's own fields type in the work's face", (tester) async {
    await pumpHost(tester);
    const other = 'Nanum Gothic';
    session.cutVerbs.saveConteFormat(
      session.timesheetInfo.copyWith(conteFontFamily: () => other),
    );
    await tester.pumpAndSettle();
    final targets = [
      for (final layer in tester.widgetList<SheetTextEditLayer>(
        find.byType(SheetTextEditLayer),
      ))
        for (final target in layer.targets)
          if (target.keyValue.startsWith('conte-action-edit-')) target,
    ];
    expect(targets, isNotEmpty, reason: '⛔전제: a cell to type in');
    expect({for (final target in targets) target.style.fontFamily}, {other});
  });
}
