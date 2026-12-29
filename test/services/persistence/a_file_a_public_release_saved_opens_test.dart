import 'dart:convert';
import 'dart:io';

import 'package:anicel/src/services/persistence/anicel_project_archive.dart';
import 'package:anicel/src/services/persistence/app_support_path.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/a_file_a_public_release_saved.dart';
import '../../helpers/a_project_of_every_kind_a_public_release_saved.dart';
import '../../helpers/a_settings_file_a_public_release_saved.dart';
import '../../helpers/project_scratch_folder.dart';
import '../../helpers/public_settings_kind.dart';
import '../../helpers/the_files_a_public_release_handed_on.dart';

/// Every format a public release saved in keeps one file here, and every
/// build after it opens that file holding what it held.
const publicFilesFolder = 'test/fixtures/public_files';

/// The projects a public release leaves a sample of, one per format in the
/// folder of each.
const _projects = [
  (
    name: 'file',
    folder: publicFilesFolder,
    write: writePublicSample,
    read: factsOfFile,
  ),
  (
    name: 'file of every kind of row',
    folder: 'test/fixtures/public_files/every_kind',
    write: writePublicSampleOfEveryKind,
    read: everyKindFactsOfFile,
  ),
];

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
/// What a release saved in its settings room is kept the same way, each
/// kind by its own store's version ([publicSettingsKinds]): a new version's
/// first launch copies the last one's room and reads it (-Q1 「판마다
/// 폴더」, 유저 12-09). The brush library is read as the defaults when its
/// version is not this build's — the brushes someone made, gone at their
/// first update — and a palette whose old shape no longer reads is too.
/// And so is what a person handed on as a file ([publicHandedOnKinds]).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final kinds = [...publicSettingsKinds, ...publicHandedOnKinds];

  const release = int.fromEnvironment('ANICEL_PUBLIC_RELEASE');
  if (release != 0) {
    test('a public release leaves the samples of its formats', () async {
      expect(
        release,
        anicelFormatVersion,
        reason: 'the sample is of the format this build writes',
      );
      for (final project in _projects) {
        final held = publicSamplesIn(project.folder).map(formatSavedIn);
        if (!held.contains(release)) {
          await project.write(project.folder);
        }
      }
      for (final kind in kinds) {
        final versions = publicSettingsSamplesIn(
          publicFilesFolder,
          kind,
        ).map((sample) => sample.version);
        if (!versions.contains(kind.version)) {
          await writePublicSettingsSample(publicFilesFolder, kind);
        }
      }
    });
    return;
  }

  for (final project in _projects) {
    // ⚠️This is also what keeps the floor: a floor raised past a sample's
    // format refuses it by its number (AnicelFormatRefused), here.
    for (final sample in publicSamplesIn(project.folder)) {
      test('a ${project.name} saved in format ${formatSavedIn(sample)} by a '
          'public release opens holding what it held', () async {
        expect(
          await _factsRead(project.read, sample),
          jsonDecode(factsBeside(sample).readAsStringSync()),
        );
      });
    }

    test('a ${project.name} this build writes opens holding what its save '
        'was handed', () async {
      final folder = await Directory.systemTemp.createTemp('qa-public');
      deleteAfterSessionEnds(folder);

      final sample = await project.write(folder.path);

      expect(
        publicSamplesIn(folder.path).map((file) => file.uri.pathSegments.last),
        ['anicel_v$anicelFormatVersion.anicel'],
      );
      expect(formatSavedIn(sample), anicelFormatVersion);
      expect(
        await _factsRead(project.read, sample),
        jsonDecode(factsBeside(sample).readAsStringSync()),
      );
    });
  }

  for (final kind in kinds) {
    // ⚠️This is also what keeps a public sample from being read as the
    // defaults: a version bump with nothing to carry the last one forward
    // loads it as a machine with nothing saved, here.
    for (final sample in publicSettingsSamplesIn(publicFilesFolder, kind)) {
      test('a ${kind.name} saved in version ${sample.version} by a public '
          'release reads holding what it held', () async {
        expect(
          await _settingsFactsRead(kind, sample),
          jsonDecode(sample.facts.readAsStringSync()),
        );
      });
    }

    test('a ${kind.name} this build writes reads holding what its save '
        'was handed', () async {
      final folder = await Directory.systemTemp.createTemp('qa-public-room');
      deleteAfterSessionEnds(folder);

      final sample = await writePublicSettingsSample(folder.path, kind);

      expect(
        publicSettingsSamplesIn(folder.path, kind).map((held) => held.name),
        [sample.name],
      );
      expect(sample.version, kind.version);
      expect(
        await _settingsFactsRead(kind, sample),
        jsonDecode(sample.facts.readAsStringSync()),
      );
    });
  }

  test('every file of the settings room either leaves a sample or is said '
      'to leave none', () {
    final sampled = {for (final kind in publicSettingsKinds) kind.entry};
    expect(sampled.intersection(settingsWithNoSample), isEmpty);
    expect(
      sampled.union(settingsWithNoSample),
      appSettingsEntries.toSet(),
      reason: 'a store the room gained: what a person made there leaves a '
          'sample (publicSettingsKinds), a setting they pick does not '
          '(settingsWithNoSample)',
    );
  });
}

/// [sample]'s facts as the app reads a [kind], in the JSON's own types.
Future<Object?> _settingsFactsRead(
  PublicSettingsKind kind,
  PublicSettingsSample sample,
) async => jsonDecode(jsonEncode(await kind.read(sample.path)));

/// [sample]'s facts as the app reads them, in the JSON's own types.
Future<Object?> _factsRead(
  Future<Map<String, Object?>> Function(String path) read,
  File sample,
) async => jsonDecode(jsonEncode(await read(sample.path)));
