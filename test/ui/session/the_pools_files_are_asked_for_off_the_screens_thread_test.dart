import 'dart:io';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/core/on_a_worker.dart';
import 'package:anicel/src/models/media_asset.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/session/project_file_door.dart' show SaveAsked;
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/opened_session.dart';
import '../../helpers/temp_dir.dart';

/// Card a-file-on-a-machine-that-does-not-answer-stands-the-app: a project's
/// files may lie on a machine that is off, and the pool asked for each of
/// them on the thread that draws as the project opened — the originals of
/// what it carries itself among them.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory dir;
  late bool corpus;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('anicel-pool-asked');
    corpus = debugWorkersRunHere;
  });

  tearDown(() {
    debugWorkersRunHere = corpus;
    deleteTempQuietly(dir);
  });

  String at(String name) => normalizedMediaPath('${dir.path}/$name');

  String planted(String name) {
    File(at(name)).writeAsBytesSync(List.filled(16, 5));
    return at(name);
  }

  EditorSessionManager holding(List<MediaAsset> assets) => EditorSessionManager(
    initialProject: createDefaultProject().copyWith(mediaAssets: assets),
  );

  MediaAsset linked(String path) => MediaAsset(
    path: path,
    name: mediaFileName(path),
    kind: MediaAssetKind.image,
  );

  /// [run], hearing what of [paths] this isolate stood waiting for.
  Future<List<String>> askedForHere(
    Set<String> paths,
    Future<void> Function() run,
  ) async {
    final asked = <String>[];
    await IOOverrides.runWithIOOverrides(run, _Hears(paths, asked));
    return asked;
  }

  test('🚨a project opened asks for none of its files here, and says of each '
      'what a worker found', () async {
    final here = planted('here.png');
    final gone = at('gone.png');
    final first = holding([linked(here), linked(gone)]);
    await first.projectDoor.saveProjectToFile(
      at('p.anicel'),
      asked: SaveAsked.byAPerson,
    );
    first.dispose();
    debugWorkersRunHere = false;

    late final EditorSessionManager session;
    final asked = await askedForHere({here, gone}, () async {
      session = await openedSession(at('p.anicel'));
      await session.mediaPool.refreshMediaExistence();
    });
    addTearDown(session.dispose);

    expect(asked, isEmpty);
    expect(session.mediaPool.missingMediaPaths, {gone});
    expect(session.mediaPool.mediaModifiedTimes, {
      here: File(here).lastModifiedSync(),
    });
  });

  test('🚨a carried file read again from its original is looked for there',
      () async {
    final gone = at('gone.png');
    final session = holding([
      linked(gone).copyWith(
        carriedAs: (
          token: mediaCarryNamed(gone, 'c1'),
          modified: DateTime(2026, 9, 2),
        ),
      ),
    ]);
    addTearDown(session.dispose);
    debugWorkersRunHere = false;

    late final Set<String> anew;
    expect(
      await askedForHere(
        {gone},
        () async => anew = await session.mediaPool.carryAnew([gone]),
      ),
      isEmpty,
    );
    expect(anew, isEmpty);
  });

  test('🎯the pool changed while a sweep waits: what it finds is not said, '
      'and the next one\'s is', () async {
    final here = planted('here.png');
    final gone = at('gone.png');
    final session = holding([linked(gone)]);
    addTearDown(session.dispose);
    final said = <Set<String>>[];
    session.addListener(() => said.add(session.mediaPool.missingMediaPaths));

    final first = session.mediaPool.refreshMediaExistence();
    session.cutCommandCoordinator.updateMediaAssets([
      linked(here),
    ], description: 'Paste media');
    await first;

    expect(said, everyElement(isEmpty));
    expect(session.mediaPool.missingMediaPaths, isEmpty);
    expect(session.mediaPool.mediaModifiedTimes.keys, [here]);
  });

  test('a session let go of while a sweep waits hears nothing of it',
      () async {
    final session = holding([linked(at('gone.png'))]);
    final sweep = session.mediaPool.refreshMediaExistence();
    session.dispose();
    await sweep;
    expect(session.mediaPool.missingMediaPaths, isEmpty);
  });
}

/// Every file as it is, and what of [paths] was stood for here — not what
/// was asked with nothing standing for the answer.
final class _Hears extends IOOverrides {
  _Hears(this.paths, this.asked);

  final Set<String> paths;
  final List<String> asked;

  @override
  File createFile(String path) => paths.contains(normalizedMediaPath(path))
      ? _Heard(super.createFile(path), asked)
      : super.createFile(path);
}

class _Heard extends Fake implements File {
  _Heard(this._file, this._asked);

  final File _file;
  final List<String> _asked;

  @override
  String get path => _file.path;

  @override
  Future<bool> exists() => _file.exists();

  @override
  bool existsSync() {
    _asked.add('existsSync $path');
    return _file.existsSync();
  }

  @override
  DateTime lastModifiedSync() {
    _asked.add('lastModifiedSync $path');
    return _file.lastModifiedSync();
  }
}
