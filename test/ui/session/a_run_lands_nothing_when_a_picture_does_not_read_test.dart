import 'dart:io';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/import/import_file_settings.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/solid_png_fixture.dart';
import '../../helpers/temp_dir.dart';

/// A numbered run is folded before its row is planned
/// (`ProjectImportDoors.importPictureRun`): one of its pictures that does
/// not read answers no run — whichever turn reads it (F-679: they are read
/// four at a time) — and nothing lands.
void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('anicel-run-unread');
  });

  tearDown(() => deleteTempQuietly(tempDir));

  testWidgets('a run one of whose pictures does not read lands nothing', (
    tester,
  ) async {
    final s = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(s.dispose);
    final paths = (await tester.runAsync(() async {
      final good = await writeSolidPng(tempDir, 'A1.png');
      // A PNG's signature and header — the size it says — and no picture.
      final head = (await File(good).readAsBytes()).sublist(0, 33);
      final broken = File('${tempDir.path}${Platform.pathSeparator}A2.png');
      await broken.writeAsBytes(head);
      return [good, broken.path];
    }))!;
    final layersBefore = s.requireActiveCut.layers.length;

    final landed = await tester.runAsync(
      () => s.importDoors.importPictureRun(
        files: [(path: paths[0], label: '1'), (path: paths[1], label: '2')],
        name: 'A',
        settings: const ImportFileSettings(),
      ),
    );

    expect(landed, isFalse);
    expect(s.requireActiveCut.layers, hasLength(layersBefore));
  });
}
