import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/media_asset.dart';
import 'package:anicel/src/models/media_folder.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';

/// I-221: the pool's folders, as the session makes and keeps them — each
/// verb one undo step.
void main() {
  const one = 'C:/pool/one.wav';
  const two = 'C:/pool/two.wav';

  EditorSessionManager poolOf(List<String> paths) {
    final session = EditorSessionManager(
      initialProject: createDefaultProject().copyWith(
        mediaAssets: [
          for (final path in paths)
            MediaAsset(path: path, name: path.split('/').last),
        ],
      ),
    );
    addTearDown(session.dispose);
    return session;
  }

  /// Each folder as `name<parent`, the parent's name or `-` at the top.
  List<String> folders(EditorSessionManager session) {
    final all = session.mediaPool.mediaFolders;
    return [
      for (final folder in all)
        '${folder.name}<${all.byId(folder.folderId)?.name ?? '-'}',
    ];
  }

  /// Each file as `name<folder`.
  List<String> files(EditorSessionManager session) {
    final all = session.mediaPool.mediaFolders;
    return [
      for (final asset in session.mediaPool.mediaAssets)
        '${asset.name}<${all.byId(asset.folderId)?.name ?? '-'}',
    ];
  }

  test('a folder made from nothing stands at the top, named as a layer '
      'folder is born — and goes with one undo', () {
    final session = poolOf([one]);
    session.mediaPool.addMediaFolder();
    session.mediaPool.addMediaFolder();
    expect(folders(session), ['Folder 1<-', 'Folder 2<-']);

    session.undo();
    expect(folders(session), ['Folder 1<-']);
  });

  test('a folder made on a file is born where the file stood and holds it '
      '— one undo takes both back', () {
    final session = poolOf([one, two]);
    final outer = session.mediaPool.addMediaFolder();
    session.mediaPool.moveIntoMediaFolder(paths: {one}, into: outer);

    session.mediaPool.addMediaFolder(holdingFile: one);
    expect(folders(session), ['Folder 1<-', 'Folder 2<Folder 1']);
    expect(files(session), ['one.wav<Folder 2', 'two.wav<-']);

    session.undo();
    expect(folders(session), ['Folder 1<-']);
    expect(files(session), ['one.wav<Folder 1', 'two.wav<-']);
  });

  test('a folder made on a folder is born where it stood and holds it', () {
    final session = poolOf([one]);
    final inner = session.mediaPool.addMediaFolder();
    session.mediaPool.addMediaFolder(holdingFolder: inner);
    expect(folders(session), ['Folder 1<Folder 2', 'Folder 2<-']);
  });

  test('a rename names the one it names — a folder among folders, a file '
      'among files', () {
    final session = poolOf([one, two]);
    final pool = session.mediaPool;
    final first = pool.addMediaFolder();
    pool.addMediaFolder();
    pool.renameMediaFolder(first, 'Doors');
    expect(folders(session), ['Doors<-', 'Folder 2<-']);

    pool.renameMediaAsset(two, 'steps');
    expect(files(session), ['one.wav<-', 'steps<-']);
  });

  test('a folder made from nothing is born where the pool stands — and a '
      'line pressed still says where, wherever the pool stands (I-221-Q1)', () {
    final session = poolOf([one, two]);
    final pool = session.mediaPool;
    final here = pool.addMediaFolder();
    pool.moveIntoMediaFolder(paths: {one}, into: here);

    pool.addMediaFolder(into: here);
    expect(folders(session), ['Folder 1<-', 'Folder 2<Folder 1']);

    pool.addMediaFolder(holdingFile: two, into: here);
    expect(folders(session).last, 'Folder 3<-', reason: 'where two stood');
    pool.addMediaFolder(holdingFile: one, into: null);
    expect(folders(session).last, 'Folder 4<Folder 1', reason: 'where one');
    pool.addMediaFolder(holdingFolder: here, into: here);
    expect(folders(session).last, 'Folder 5<-', reason: 'where it stood');

    pool.addMediaFolder(into: const MediaFolderId('gone'));
    expect(folders(session).last, 'Folder 6<-', reason: 'gone is the top');
  });

  test('a drag puts files and folders in a folder, or back at the top', () {
    final session = poolOf([one, two]);
    final a = session.mediaPool.addMediaFolder();
    final b = session.mediaPool.addMediaFolder();
    session.mediaPool.moveIntoMediaFolder(paths: {one}, folders: {b}, into: a);
    expect(folders(session), ['Folder 1<-', 'Folder 2<Folder 1']);
    expect(files(session), ['one.wav<Folder 1', 'two.wav<-']);

    session.mediaPool.moveIntoMediaFolder(paths: {one}, into: null);
    expect(files(session), ['one.wav<-', 'two.wav<-']);
  });

  test('a folder is never put in itself or in one it holds — and what else '
      'went with it still goes', () {
    final session = poolOf([one]);
    final a = session.mediaPool.addMediaFolder();
    final b = session.mediaPool.addMediaFolder();
    session.mediaPool.moveIntoMediaFolder(folders: {b}, into: a);

    session.mediaPool.moveIntoMediaFolder(
      paths: {one},
      folders: {a},
      into: b,
    );
    expect(folders(session), ['Folder 1<-', 'Folder 2<Folder 1']);
    expect(files(session), ['one.wav<Folder 2']);

    session.mediaPool.moveIntoMediaFolder(folders: {a}, into: a);
    expect(folders(session), ['Folder 1<-', 'Folder 2<Folder 1']);
  });

  test('a fold is undone as a layer folder\'s is', () {
    final session = poolOf([one]);
    final a = session.mediaPool.addMediaFolder();
    session.mediaPool.toggleMediaFolderCollapsed(a);
    expect(session.mediaPool.mediaFolders.single.collapsed, isTrue);

    session.undo();
    expect(session.mediaPool.mediaFolders.single.collapsed, isFalse);
  });

  test('a folder deleted takes the folders in it and their files, and one '
      'undo brings them all back', () {
    final session = poolOf([one, two]);
    final a = session.mediaPool.addMediaFolder();
    final b = session.mediaPool.addMediaFolder();
    session.mediaPool.moveIntoMediaFolder(folders: {b}, into: a);
    session.mediaPool.moveIntoMediaFolder(paths: {one}, into: b);
    expect(
      [
        for (final asset in session.mediaPool.mediaAssetsInFolder(a))
          asset.name,
      ],
      ['one.wav'],
    );

    session.mediaPool.removeMedia(folders: {a});
    expect(folders(session), isEmpty);
    expect(files(session), ['two.wav<-']);

    session.undo();
    expect(folders(session), ['Folder 1<-', 'Folder 2<Folder 1']);
    expect(files(session), ['one.wav<Folder 2', 'two.wav<-']);
  });

  test('a folder renamed keeps what it holds', () {
    final session = poolOf([one]);
    final a = session.mediaPool.addMediaFolder();
    session.mediaPool.moveIntoMediaFolder(paths: {one}, into: a);
    session.mediaPool.renameMediaFolder(a, 'SE');
    expect(files(session), ['one.wav<SE']);
  });
}
