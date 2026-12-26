import 'dart:io';

import 'package:anicel/src/services/persistence/move_into_folder.dart';
import 'package:anicel/src/services/persistence/provider_documents.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/fake_drive_tree.dart';
import '../../helpers/temp_dir.dart';

/// A FOLDER WITH NO PATH IS WORKED THROUGH ITS DOCUMENTS — Google Drive's,
/// which Android's folder window lists (handing-many-outputs-to-a-drive-
/// folder-is-refused-on-android, the Galaxy Tab, 유저 2026-12-04:
/// 「제대로 진짜 폴더경로 못받는거만 메시지 뜨게하고있는거맞나? … 지금은
/// 가능한걸 불가능하다고 닫아버리고있는거같아서」).
///
/// Outputs go into one as they go into a folder on a disk
/// ([moveIntoFolder]) — ONE law a folder takes them by — and its files are
/// read as a folder on a disk opens: those directly in it.
void main() {
  late Directory temp;
  late Directory here;
  late FakeDriveTree drive;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('anicel-drive-folder');
    here = Directory('${temp.path}/here')..createSync();
    drive = FakeDriveTree(Directory('${temp.path}/drive')..createSync());
    ProviderDocuments.debugChannel = drive.call;
  });

  tearDown(() {
    ProviderDocuments.debugReset();
    deleteTempQuietly(temp);
  });

  String made(String below, String bytes) {
    final file = File('${here.path}/$below')
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(bytes);
    return file.path;
  }

  group('poured into', () {
    test('a file goes in under its own name and is gone from here, as a '
        'move leaves it', () async {
      final source = made('Cut_0001.png', 'one');

      await ProviderDocuments.pourIntoFolder(source, drive.top);

      expect(drive.holds, ['Cut_0001.png']);
      expect(drive.read('Cut_0001.png'), 'one');
      expect(File(source).existsSync(), isFalse);
    });

    test('a folder goes in with everything in it, as it stood', () async {
      made('C-045/A/0001.png', 'a1');
      made('C-045/A/0002.png', 'a2');
      made('C-045/sheet.xdts', 'sheet');

      final landed = <ProviderDocument>[];
      await ProviderDocuments.pourIntoFolder(
        '${here.path}/C-045',
        drive.top,
        onFile: landed.add,
      );

      expect([for (final file in landed) file.name], [
        '0001.png',
        '0002.png',
        'sheet.xdts',
      ], reason: 'the document each file stands in now, and no folder\'s');
      expect(drive.holds, [
        'C-045/A/0001.png',
        'C-045/A/0002.png',
        'C-045/sheet.xdts',
      ]);
      expect(drive.read('C-045/A/0002.png'), 'a2');
      expect(here.listSync(), isEmpty);
    });

    test('🎯a file of its name there is written over, and a folder of its '
        'name takes what the moved one held — as a move into a folder on a '
        'disk does (move_into_folder.dart)', () async {
      drive.folder('C-045');
      File('${drive.root.path}/C-045/old.png').writeAsStringSync('old');
      File('${drive.root.path}/C-045/0001.png').writeAsStringSync('before');
      made('C-045/0001.png', 'after');

      await ProviderDocuments.pourIntoFolder('${here.path}/C-045', drive.top);

      expect(drive.holds, ['C-045/0001.png', 'C-045/old.png']);
      expect(drive.read('C-045/0001.png'), 'after');
    });

    test('a refusal throws, naming what was refused — what went in before '
        'it stays there, and the rest stays here', () async {
      made('C-045/0001.png', 'one');
      made('C-045/0002.png', 'two');
      drive.refused.add('0002.png');

      await expectLater(
        ProviderDocuments.pourIntoFolder('${here.path}/C-045', drive.top),
        throwsA(
          isA<ProviderDocumentRefused>().having(
            (refused) => refused.document.name,
            'name',
            '0002.png',
          ),
        ),
      );

      expect(drive.holds, ['C-045/0001.png']);
      expect(File('${here.path}/C-045/0002.png').existsSync(), isTrue);
    });

    test('a folder where a file of its name stands is refused, as a move '
        'is', () async {
      File('${drive.root.path}/C-045').writeAsStringSync('a file');
      made('C-045/0001.png', 'one');

      await expectLater(
        ProviderDocuments.pourIntoFolder('${here.path}/C-045', drive.top),
        throwsA(isA<ProviderDocumentRefused>()),
      );
      expect(drive.read('C-045'), 'a file');
    });

    test('a write the provider refuses throws too', () async {
      final source = made('A.png', 'a');
      drive.refusesWrites = true;

      await expectLater(
        ProviderDocuments.pourIntoFolder(source, drive.top),
        throwsA(isA<ProviderDocumentRefused>()),
      );
      expect(File(source).existsSync(), isTrue);
    });
  });

  group('its files', () {
    test('those directly in it — a folder in it brings nothing (H93-Q1) — '
        'each remembered by its own name', () async {
      final folder = drive.folder('C-045');
      File('${drive.root.path}/C-045/A1.png').writeAsStringSync('a');
      File('${drive.root.path}/C-045/b.mp4').writeAsStringSync('bb');
      drive.folder('C-045/inner');
      File('${drive.root.path}/C-045/inner/C1.png').writeAsStringSync('c');

      final files = await ProviderDocuments.filesIn(folder);

      expect([for (final file in files!) file.name]..sort(), [
        'A1.png',
        'b.mp4',
      ]);
      for (final file in files) {
        expect(ProviderDocuments.nameOf(file.uri), file.name);
        expect(file.length, file.name == 'b.mp4' ? 2 : 1);
      }
    });

    test('null where the provider will not list them', () async {
      drive.refusesListing = true;
      expect(await ProviderDocuments.filesIn(drive.top), isNull);
    });
  });
}
