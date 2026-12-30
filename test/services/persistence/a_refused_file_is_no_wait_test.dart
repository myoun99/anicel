import 'dart:io';
import 'dart:typed_data';

import 'package:anicel/src/services/persistence/app_documents.dart';
import 'package:anicel/src/services/persistence/folder_grant.dart';
import 'package:flutter_test/flutter_test.dart';

const _denied = PathAccessException(
  '/sdcard/Download/cut.anicel',
  OSError('Permission denied', 13),
  'Cannot open file',
);

/// A file that is there and that the OS keeps from the app, as Android
/// keeps one in the shared folders with the All-Files grant off.
class _KeptFromTheApp extends Fake implements File {
  @override
  Future<bool> exists() async => true;

  @override
  Future<RandomAccessFile> open({FileMode mode = FileMode.read}) async =>
      throw _denied;
}

/// A file whose first byte reads and whose last one is refused.
class _FrontAlone extends Fake implements File, RandomAccessFile {
  var _at = 0;

  @override
  Future<RandomAccessFile> open({FileMode mode = FileMode.read}) async => this;

  @override
  Future<int> length() async => 900;

  @override
  Future<RandomAccessFile> setPosition(int position) async {
    _at = position;
    return this;
  }

  @override
  Future<Uint8List> read(int count) async =>
      _at == 0 ? Uint8List(1) : throw _denied;

  @override
  Future<void> close() async {}
}

/// Card `a-file-the-app-may-not-read-waits-as-if-from-the-cloud` (the Galaxy
/// Tab, 2026-12-29): a path handed over with the grant off counted seconds
/// of 「from the cloud」 for good, and never said what was missing.
void main() {
  const path = '/sdcard/Download/cut.anicel';

  tearDown(() {
    AppStorage.debugAllFilesAccessOverride = null;
    FolderPicker.debugArrival = null;
    FolderPicker.debugDownloadRequester = null;
  });

  Future<T> keptFromTheApp<T>(Future<T> Function() body) =>
      IOOverrides.runZoned(body, createFile: (_) => _KeptFromTheApp());

  test('a read the OS refuses is REFUSED, not a file with nothing here '
      'yet', () async {
    expect(
      await keptFromTheApp(() => FolderPicker.arrivalOf(path)),
      FileArrival.refused,
    );
  });

  test('one whose front reads and whose end is refused is coming down', () async {
    expect(
      await IOOverrides.runZoned(
        () => FolderPicker.arrivalOf(path),
        createFile: (_) => _FrontAlone(),
      ),
      FileArrival.partway,
    );
  });

  test('🎯with the grant off the open says so at once — it waits for '
      'nothing, and asks nobody to bring the file down', () async {
    AppStorage.debugAllFilesAccessOverride = false;
    final asked = <String>[];
    FolderPicker.debugDownloadRequester = (path) async => asked.add(path);
    final beats = <Duration>[];

    await expectLater(
      keptFromTheApp(
        () => FolderPicker.materializeOpenedFile(
          path,
          within: null,
          step: const Duration(milliseconds: 1),
          onWaiting: (waited, {required fromTheCloud}) => beats.add(waited),
          // The wait it used to be ends here, so a wrong road fails the
          // test and does not hang it.
          isCancelled: () => asked.isNotEmpty,
        ),
      ),
      throwsA(
        isA<StorageNotGranted>().having((e) => e.path, 'path', path),
      ),
    );
    expect(asked, isEmpty);
    expect(beats, isEmpty);
  });

  test('a refusal with the grant there is waited out, as a file another '
      'program holds is', () async {
    AppStorage.debugAllFilesAccessOverride = true;
    FolderPicker.debugDownloadRequester = (_) async {};
    var probes = 0;
    FolderPicker.debugArrival = (_) async =>
        ++probes < 3 ? FileArrival.refused : FileArrival.whole;

    final source = await keptFromTheApp(
      () => FolderPicker.materializeOpenedFile(
        path,
        within: const Duration(seconds: 5),
        step: const Duration(milliseconds: 1),
      ),
    );

    expect(source, (path: path, staged: false));
    expect(probes, 3);
  });

  test('and with the grant off a file still coming is waited for: only the '
      'OS\'s refusal is the grant\'s', () async {
    AppStorage.debugAllFilesAccessOverride = false;
    FolderPicker.debugDownloadRequester = (_) async {};
    var probes = 0;
    FolderPicker.debugArrival = (_) async =>
        ++probes < 3 ? FileArrival.nothing : FileArrival.whole;

    final source = await keptFromTheApp(
      () => FolderPicker.materializeOpenedFile(
        path,
        within: const Duration(seconds: 5),
        step: const Duration(milliseconds: 1),
      ),
    );

    expect(source, (path: path, staged: false));
  });
}
