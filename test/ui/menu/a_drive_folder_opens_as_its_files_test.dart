import 'dart:io';

import 'package:anicel/src/core/path_names.dart';
import 'package:anicel/src/services/persistence/folder_grant.dart';
import 'package:anicel/src/services/persistence/provider_documents.dart';
import 'package:anicel/src/ui/menu/opened_files_door.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/fake_drive_tree.dart';
import '../../helpers/temp_dir.dart';

/// 「폴더 열기」 ON A FOLDER WITH NO PATH — a Google Drive folder, which
/// Android's folder window lists — opens the files directly in it, as one
/// on a disk opens (H93, Q1 「그 폴더 바로 안의 파일만」): read through its
/// documents, each going where the one judgement sends it
/// (handing-many-outputs-to-a-drive-folder-is-refused-on-android, 유저
/// 2026-12-04: 「지금은 가능한걸 불가능하다고 닫아버리고있는거같아서」).
///
/// ONE opener lists both kinds (`_filesIn`), so what a folder on a disk
/// does — by name, files only — is what this one does.
void main() {
  late Directory temp;
  late FakeDriveTree drive;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('anicel-drive-open');
    drive = FakeDriveTree(Directory('${temp.path}/drive')..createSync());
    ProviderDocuments.debugChannel = drive.call;
  });

  tearDown(() {
    ProviderDocuments.debugReset();
    deleteTempQuietly(temp);
  });

  FolderGrant pickedFolder(String name) =>
      FolderGrant.providerDocument(drive.folder(name), kind: GrantKind.folder);

  void write(String below) =>
      File('${drive.root.path}/$below').writeAsStringSync('-');

  test('its files go where they would go picked together — a folder inside '
      'it brings nothing — each the document it is, by name', () async {
    drive.folder('C-045/inner');
    for (final below in const [
      'C-045/b2.png',
      'C-045/A1.png',
      'C-045/Pack.abr',
      'C-045/notes.xyz',
      'C-045/inner/C1.png',
    ]) {
      write(below);
    }

    final sorted = await sortOpened([pickedFolder('C-045')]);

    expect([for (final grant in sorted.media) grant.document?.name], [
      'A1.png',
      'b2.png',
    ]);
    expect([for (final grant in sorted.brushes) grant.document?.name], [
      'Pack.abr',
    ]);
    expect(sorted.refused, ['notes.xyz'], reason: 'named by its own name');
    expect(
      intoTheImportWindow(sorted),
      sorted.media,
      reason: 'a document carries no token: the import window would read '
          'the folder itself as a document to copy',
    );
    final folder = foldersIntoTheImportWindow(sorted).single;
    expect(folder.name, 'C-045', reason: 'called by its own name');
    expect(folder.files, sorted.media);
    expect(sorted.unlisted, isEmpty);
  });

  test('a folder its provider will not list is named, by its own '
      'name', () async {
    drive.refusesListing = true;

    final sorted = await sortOpened([pickedFolder('C-045')]);

    expect(sorted.unlisted, ['C-045']);
    expect(sorted.media, isEmpty);
  });

  test('a folder on a disk beside it opens as it did — its grant kept for '
      'its token, its name said where it cannot be listed', () async {
    final disk = Directory('${temp.path}/disk')..createSync();
    File('${disk.path}/D1.png').writeAsStringSync('-');
    write('Out.png');

    final sorted = await sortOpened([
      FolderGrant.granted(path: disk.path),
      FolderGrant.granted(path: '${temp.path}/gone'),
      FolderGrant.providerDocument(drive.top, kind: GrantKind.folder),
    ]);

    expect(
      [
        for (final grant in sorted.media)
          grant.document?.name ?? fileNameOfPath(grant.path!),
      ],
      ['D1.png', 'Out.png'],
    );
    expect(
      [
        for (final grant in intoTheImportWindow(sorted))
          if (grant.kind == GrantKind.folder) grant.path,
      ],
      [disk.path],
    );
    expect(sorted.unlisted, ['gone']);
  });
}
