import 'dart:convert';
import 'dart:io';

import 'package:anicel/src/services/brush_preset_file_service.dart';
import 'package:anicel/src/services/persistence/anicel_project_archive.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/a_brush_library_a_public_release_saved.dart';
import '../../helpers/a_file_a_public_release_saved.dart';
import '../../helpers/project_scratch_folder.dart';

/// Every format a public release saved in keeps one file here, and every
/// build after it opens that file holding what it held.
const publicFilesFolder = 'test/fixtures/public_files';

/// A file a public release saved opens in every later build, the way the
/// app opens one (card files-open-across-versions-from-the-public-release).
///
/// 🗣️유저 2026-12-09 (관제 채팅): 「파일 호환은 프로들 하는방식대로.
/// 공개하면 마이그레이션 해야하긴하겟지.」 — keeping files begins at the
/// public release. Before it the format breaks freely and the floor rises
/// with it ([anicelOldestReadFormatVersion], the save law), and the folder
/// is empty; from it, every format that went public keeps a sample in
/// [publicFilesFolder], and the floor stays at or under the oldest.
///
/// A public release adds its sample at the commit it is cut from:
///
///     flutter test --dart-define=ANICEL_PUBLIC_RELEASE=<format> \
///       test/services/persistence/a_file_a_public_release_saved_opens_test.dart
///
/// with `<format>` the [anicelFormatVersion] it writes, and commits the
/// files and their `.facts.json` that run leaves in the folder. A format
/// a release before it already sampled is left as it is.
///
/// The brush library a release saved is kept the same way, by its own
/// version ([BrushPresetFileService.libraryVersion]): a new version's first
/// launch copies the last one's settings room and reads it (-Q1 「판마다
/// 폴더」, 유저 12-09), and the library is the one file of the room read
/// as the defaults when its version is not this build's — the brushes
/// someone made, gone at their first update.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const release = int.fromEnvironment('ANICEL_PUBLIC_RELEASE');
  if (release != 0) {
    test('a public release leaves the samples of its formats', () async {
      expect(
        release,
        anicelFormatVersion,
        reason: 'the sample is of the format this build writes',
      );
      final held = publicSamplesIn(publicFilesFolder).map(formatSavedIn);
      if (!held.contains(release)) {
        await writePublicSample(publicFilesFolder);
      }
      final libraries = publicBrushLibrariesIn(
        publicFilesFolder,
      ).map(brushLibraryVersionSavedIn);
      if (!libraries.contains(BrushPresetFileService.libraryVersion)) {
        await writePublicBrushLibrary(publicFilesFolder);
      }
    });
    return;
  }

  // ⚠️This is also what keeps the floor: a floor raised past a sample's
  // format refuses it by its number (AnicelFormatRefused), here.
  for (final sample in publicSamplesIn(publicFilesFolder)) {
    test('a file saved in format ${formatSavedIn(sample)} by a public '
        'release opens holding what it held', () async {
      expect(
        await _factsRead(sample),
        jsonDecode(factsBeside(sample).readAsStringSync()),
      );
    });
  }

  test('a sample this build writes opens holding what its save was '
      'handed', () async {
    final folder = await Directory.systemTemp.createTemp('qa-public');
    deleteAfterSessionEnds(folder);

    final sample = await writePublicSample(folder.path);

    expect(
      publicSamplesIn(folder.path).map((file) => file.uri.pathSegments.last),
      ['anicel_v$anicelFormatVersion.anicel'],
    );
    expect(formatSavedIn(sample), anicelFormatVersion);
    expect(
      await _factsRead(sample),
      jsonDecode(factsBeside(sample).readAsStringSync()),
    );
  });

  // ⚠️This is also what keeps a public library from being read as the
  // defaults: a version bump with nothing to carry the last one forward
  // loads it as the built-ins, here.
  for (final sample in publicBrushLibrariesIn(publicFilesFolder)) {
    test('a brush library saved in version '
        '${brushLibraryVersionSavedIn(sample)} by a public release loads '
        'holding the brushes it held', () async {
      expect(
        await _libraryFactsRead(sample),
        jsonDecode(brushLibraryFactsBeside(sample).readAsStringSync()),
      );
    });
  }

  test('a brush library this build writes loads holding what its save '
      'was handed', () async {
    final folder = await Directory.systemTemp.createTemp('qa-public-brush');
    deleteAfterSessionEnds(folder);

    final sample = await writePublicBrushLibrary(folder.path);

    expect(
      publicBrushLibrariesIn(
        folder.path,
      ).map((file) => file.uri.pathSegments.last),
      ['brush_presets_v${BrushPresetFileService.libraryVersion}.json'],
    );
    expect(
      brushLibraryVersionSavedIn(sample),
      BrushPresetFileService.libraryVersion,
    );
    expect(
      await _libraryFactsRead(sample),
      jsonDecode(brushLibraryFactsBeside(sample).readAsStringSync()),
    );
  });
}

/// [sample]'s brush library facts as the app reads them, in the JSON's own
/// types.
Future<Object?> _libraryFactsRead(File sample) async =>
    jsonDecode(jsonEncode(await brushLibraryFactsOfFile(sample.path)));

/// [sample]'s facts as the app reads them, in the JSON's own types.
Future<Object?> _factsRead(File sample) async =>
    jsonDecode(jsonEncode(await factsOfFile(sample.path)));
