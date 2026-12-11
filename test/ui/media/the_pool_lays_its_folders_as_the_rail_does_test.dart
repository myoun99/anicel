import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/media_asset.dart';
import 'package:anicel/src/models/media_folder.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/ui/media/media_pool_lines.dart';

/// I-221: the pool's folders — a folder an entry of its own that what it
/// holds points at, its lines laid folders first at each level, each at its
/// depth, a folded one hiding what it holds — and the file keeping them.
void main() {
  const a = MediaFolderId('a');
  const b = MediaFolderId('b');

  MediaAsset file(String name, {MediaFolderId? folderId}) => MediaAsset(
    path: 'C:/pool/$name.wav',
    name: name,
    folderId: folderId,
  );

  /// Each line as `  ` per depth, then `[folder]` or the file's name.
  List<String> drawn(List<MediaAsset> files, List<MediaFolder> folders) => [
    for (final line in mediaPoolLines(files, folders))
      '${'  ' * line.depth}${switch (line) {
        MediaPoolFolderLine(:final folder) => '[${folder.name}]',
        MediaPoolFileLine(:final asset) => asset.name,
      }}',
  ];

  test('at each level its folders first, each followed by what it holds, '
      'then its files in pool order', () {
    expect(
      drawn(
        [
          file('top1'),
          file('inA', folderId: a),
          file('inB', folderId: b),
          file('top2'),
        ],
        const [
          MediaFolder(id: a, name: 'A'),
          MediaFolder(id: b, name: 'B', folderId: a),
        ],
      ),
      ['[A]', '  [B]', '    inB', '  inA', 'top1', 'top2'],
    );
  });

  test('a folded folder hides all it holds, at any depth', () {
    expect(
      drawn(
        [file('inA', folderId: a), file('inB', folderId: b)],
        const [
          MediaFolder(id: a, name: 'A', collapsed: true),
          MediaFolder(id: b, name: 'B', folderId: a),
        ],
      ),
      ['[A]'],
    );
  });

  test('a pointer at a folder that is not there stands at the top', () {
    expect(
      drawn(
        [file('lost', folderId: const MediaFolderId('gone'))],
        const [
          MediaFolder(id: a, name: 'A', folderId: MediaFolderId('gone')),
        ],
      ),
      ['[A]', 'lost'],
    );
  });

  test('folders whose chain loops back stand at the top, each once', () {
    expect(
      drawn(
        [file('inA', folderId: a)],
        const [
          MediaFolder(id: a, name: 'A', folderId: b),
          MediaFolder(id: b, name: 'B', folderId: a),
        ],
      ),
      ['[A]', '  inA', '[B]'],
    );
  });

  test('a folder is in what holds it at any depth, and in itself', () {
    const folders = [
      MediaFolder(id: a, name: 'A'),
      MediaFolder(id: b, name: 'B', folderId: a),
    ];
    expect(folders.holds(a, b), isTrue);
    expect(folders.holds(a, a), isTrue);
    expect(folders.holds(b, a), isFalse);
    expect(folders.holds(a, null), isFalse);
  });

  test('the project file keeps the folders and where each file sits — and '
      'a pool of no folder writes what it wrote before', () {
    final base = createDefaultProject();
    final kept = base.copyWith(
      mediaAssets: [file('inB', folderId: b), file('top')],
      mediaFolders: const [
        MediaFolder(id: a, name: 'A', collapsed: true),
        MediaFolder(id: b, name: 'B', folderId: a),
      ],
    );
    final read = Project.fromJson(
      jsonDecode(jsonEncode(kept.toJson())) as Map<String, dynamic>,
    );
    expect(read.mediaFolders, kept.mediaFolders);
    expect([for (final asset in read.mediaAssets) asset.folderId], [b, null]);

    final plain = base.copyWith(mediaAssets: [file('top')]).toJson();
    expect(plain.containsKey('mediaFolders'), isFalse);
    expect(
      (plain['mediaAssets'] as List).single as Map,
      isNot(contains('folderId')),
    );
  });
}
