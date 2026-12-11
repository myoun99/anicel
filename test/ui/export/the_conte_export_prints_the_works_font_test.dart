import 'dart:io';
import 'dart:typed_data';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/services/persistence/app_export_settings.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/export/export_dialog.dart';
import 'package:anicel/src/ui/export/export_format_availability.dart';
import 'package:anicel/src/ui/text/imported_fonts.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/cff_font_fixture.dart';
import '../../helpers/font_file_fixture.dart';
import '../../helpers/font_library_in_memory.dart';
import '../../helpers/pdf_content.dart';
import '../../helpers/temp_dir.dart';
import '../../helpers/the_tree_goes_first.dart';

/// 🗣️I-215-Q1 (유저 2026-12-10): 「①은 글꼴 파일을 통째로 넣고, ②만 앱 글꼴
/// + 경고」 — THE EXPORT WINDOW PRINTS THE CONTE IN THE WORK'S FAMILY, read
/// from the faces this device holds, and says beforehand when the family's
/// maker keeps it out of documents.
void main() {
  late Directory temp;

  setUp(() {
    AppExport.settings.value = AppExportSettings();
    temp = Directory.systemTemp.createTempSync('qa-export-conte-font');
  });

  tearDown(() {
    AppExport.settings.value = AppExportSettings();
    deleteTempQuietly(temp);
  });

  // Every letter and digit a page may print, mapped — so whatever the page
  // says in them is set in this face.
  final mincho = cffFontFileSaying(
    glyphs: [
      for (final letter in [
        for (var c = 0x30; c <= 0x39; c += 1) c,
        for (var c = 0x41; c <= 0x5A; c += 1) c,
        for (var c = 0x61; c <= 0x7A; c += 1) c,
      ])
        (letter: letter, advance: 600, cid: 0),
    ],
  );

  /// The window over a work whose conte is set in [family], on a device
  /// that holds 'Probe Mincho' — a face that rides — and 'Probe Locked',
  /// whose maker keeps it out of documents.
  Future<ExportDialogState> pumpWindow(
    WidgetTester tester,
    String family,
  ) async {
    final session = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(session.dispose);
    final fonts = ImportedFonts(
      service: FontLibraryInMemory(),
      picker: () async => null,
      register: (bytes, {required engineFamily}) async {},
    );
    addTearDown(fonts.dispose);
    for (final bytes in <Uint8List>[
      mincho,
      fontFileSaying(family: 'Probe Locked', fsType: 2),
    ]) {
      final brought = await tester.runAsync(() => fonts.importBytes(bytes));
      expect(brought!.refusal, isNull, reason: '⛔전제: brought');
    }
    session.cutVerbs.saveConteFormat(
      session.timesheetInfo.copyWith(conteFontFamily: () => family),
    );
    await tester.binding.setSurfaceSize(const Size(1120, 660));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    theTreeGoesFirst(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ExportDialog(
            session: session,
            exportDirectoryPicker: () async => temp.path,
            formatAvailability: ExportFormatAvailability.permissive(),
            fonts: fonts,
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey<String>('export-tab-conte')));
    await tester.pump();
    return tester.state<ExportDialogState>(find.byType(ExportDialog));
  }

  /// The one PDF the window wrote, read.
  Future<Uint8List> exported(
    WidgetTester tester,
    ExportDialogState state,
  ) async {
    await tester.runAsync(state.export);
    await tester.pump();
    return temp
        .listSync()
        .whereType<File>()
        .singleWhere((file) => file.path.endsWith('.pdf'))
        .readAsBytesSync();
  }

  final leftOut = find.byKey(
    const ValueKey<String>('export-conte-pdf-font-left-out'),
  );

  testWidgets('a family that rides is printed in, and the window says '
      'nothing of it', (tester) async {
    final state = await pumpWindow(tester, 'Probe Mincho');
    expect(leftOut, findsNothing);
    expect(
      pdfFontsSetIn(await exported(tester, state)),
      contains('ProbeMincho-Regular'),
    );
  });

  testWidgets('a family whose maker keeps it out of documents is said to '
      "print in the app's faces before the export — and is", (tester) async {
    final state = await pumpWindow(tester, 'Probe Locked');
    expect(leftOut, findsOneWidget);
    final faces = pdfFontsSetIn(await exported(tester, state));
    expect(faces, isNotEmpty, reason: '⛔전제: words are set');
    expect(faces.where((name) => name.startsWith('Probe')), isEmpty);
  });
}
