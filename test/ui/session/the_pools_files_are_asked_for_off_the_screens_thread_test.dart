import 'dart:io';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/core/on_a_worker.dart';
import 'package:anicel/src/models/media_asset.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/session/project_file_door.dart' show SaveAsked;
import 'package:anicel/src/ui/widgets/panel_flyout.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/opened_session.dart';
import '../../helpers/rail_group_button.dart';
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

  testWidgets('🚨a line\'s menu that opens says of its file what the last '
      'look found, and has a worker look again', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1600, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final path = planted('here.png');
    await tester.pumpWidget(
      MaterialApp(
        home: HomePage(
          initialProject: createDefaultProject().copyWith(
            mediaAssets: [linked(path)],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      railGroupButton(EditorWorkspace.railGroupId(right: true, slot: 3)),
    );
    await tester.pumpAndSettle();
    final line = find.byKey(ValueKey<String>('media-asset-menu-$path'));
    await tester.ensureVisible(line);
    await tester.pumpAndSettle();
    Future<bool> lit() async {
      await tester.tap(line);
      await tester.pumpAndSettle();
      final row = tester
          .widgetList<PopupMenuItem<PanelFlyoutItem>>(
            find.byType(PopupMenuItem<PanelFlyoutItem>),
          )
          .singleWhere(
            (it) => it.value?.keyValue == 'media-asset-menu-read-again',
          );
      await tester.tapAt(Offset.zero);
      await tester.pumpAndSettle();
      return row.enabled;
    }

    // The project was handed in, not opened: this is the first look.
    await lit();
    File(path).deleteSync();
    expect(await lit(), isTrue, reason: 'there when it was last looked for');
    expect(await lit(), isFalse, reason: 'looked for as the menu opened');
    File(path).writeAsBytesSync(const [1]);
    expect(await lit(), isFalse);
    expect(await lit(), isTrue, reason: 'put back');
  });

  test('an original that went is told of though the file is not missing: the '
      'project carries it, and it is not to be read again', () async {
    final here = planted('here.png');
    final session = holding(const []);
    addTearDown(session.dispose);
    await session.mediaPool.importMediaFiles([here], copyIntoProject: true);
    await session.mediaPool.refreshMediaExistence();
    expect(session.mediaPool.readsAgain(here), isTrue, reason: 'premise');
    var told = 0;
    session.addListener(() => told += 1);

    File(here).deleteSync();
    await session.mediaPool.refreshMediaExistence();

    expect(session.mediaPool.missingMediaPaths, isEmpty);
    expect(session.mediaPool.readsAgain(here), isFalse);
    expect(told, 1);
  });

  test('a piece the app wrote in its own room is no original to read again, '
      'though a look finds it there', () async {
    final session = holding(const []);
    addTearDown(session.dispose);
    final room = Directory(session.mediaStagingStore.directoryPath)
      ..createSync(recursive: true);
    final piece = normalizedMediaPath('${room.path}/pages_2-3.png');
    File(piece).writeAsBytesSync(List.filled(16, 5));
    addTearDown(() => File(piece).deleteSync());
    await session.mediaPool.importMediaFiles([piece], copyIntoProject: true);
    await session.mediaPool.refreshMediaExistence();

    expect(session.mediaPool.mediaAssets.single.path, piece, reason: '⛔premise');
    expect(session.mediaPool.readsAgain(piece), isFalse);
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
