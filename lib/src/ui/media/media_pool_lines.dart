import 'dart:ui' show Offset;

import '../../core/chain_upward.dart';
import '../../models/media_asset.dart';
import '../../models/media_folder.dart';
import 'media_pool_picks.dart';

/// How far a sweep from a line or a box has reached (F-702 ①): [pitch] is a
/// line's height — or a row of boxes', gap and all — and [boxesTo], where a
/// view lays its items in rows of more than one, counts them from the swept
/// one to the one under a point on the screen, in reading order
/// (`LayerRowDragTarget.selectRowDeltaAtPoint`). A list has none: its
/// pitch alone says it.
typedef MediaPoolReach = ({
  double pitch,
  int Function(Offset globalPosition)? boxesTo,
});

/// One line of the pool: a folder's or a file's, at the [depth] of the
/// folders it stands in (I-221).
sealed class MediaPoolLine {
  const MediaPoolLine(this.depth);

  /// How many folders the line stands in — 0 at the top of the pool.
  final int depth;

  /// What the line is, as the pool's picks hold it (F-702).
  MediaPoolItem get item;
}

final class MediaPoolFolderLine extends MediaPoolLine {
  const MediaPoolFolderLine(this.folder, super.depth);

  final MediaFolder folder;

  @override
  MediaPoolItem get item => MediaPoolFolderItem(folder.id);
}

final class MediaPoolFileLine extends MediaPoolLine {
  const MediaPoolFileLine(this.asset, super.depth);

  final MediaAsset asset;

  @override
  MediaPoolItem get item => MediaPoolFileItem(asset.path);
}

/// The pool's lines standing in [place], top to bottom: at each level its
/// folders, in the order the pool keeps them, each followed by what it
/// holds unless it is folded — then that level's files, in pool order. A
/// [place] that is not there is the top of the pool, as the icon view's is
/// ([mediaPoolTilesIn]).
///
/// A folder's line before the files beside it is MY call (I-221 note): the
/// layer rail keeps one order for rows and folders because that order is
/// the stack's, and the pool's order says nothing but when a file came.
List<MediaPoolLine> mediaPoolLines(
  List<MediaAsset> assets,
  List<MediaFolder> folders, {
  MediaFolderId? place,
}) {
  final levels = _PoolLevels(assets, folders);
  final lines = <MediaPoolLine>[];
  void lay(MediaFolderId? level, int depth) {
    for (final line in levels.at(level, depth)) {
      lines.add(line);
      if (line case MediaPoolFolderLine(:final folder) when !folder.collapsed) {
        lay(folder.id, depth + 1);
      }
    }
  }

  lay(folders.standing(place), 0);
  return lines;
}

/// What the icon view shows standing in [place] — the level the list lays
/// under that folder's line, a tile each, folded or not (🗣️I-221-Q1, 유저
/// 2026-12-12 B: 「폴더 타일 + 들어가기(프리미어처럼)」). A [place] that is
/// not there is the top of the pool.
List<MediaPoolLine> mediaPoolTilesIn(
  List<MediaAsset> assets,
  List<MediaFolder> folders,
  MediaFolderId? place,
) => [..._PoolLevels(assets, folders).at(folders.standing(place), 0)];

/// The folders down to [place] from the top of the pool, the top's first
/// — what the icon view's place line names. Empty at the top.
List<MediaFolder> mediaPoolPathTo(
  List<MediaFolder> folders,
  MediaFolderId? place,
) => chainUpward(
  folders.byId(place),
  keyOf: (folder) => folder.id,
  above: (folder) => folders.byId(_homeOf(folders, folder)),
).reversed.toList();

/// Where [folder]'s line stands: the folder it points at — or the top of
/// the pool for a pointer at a folder that is not there, as a layer's stale
/// pointer reads, and for a chain that loops back to [folder] itself, which
/// no line could show it inside ([MediaFolderQueries.holds]).
MediaFolderId? _homeOf(List<MediaFolder> folders, MediaFolder folder) =>
    folders.holds(folder.id, folder.folderId)
    ? null
    : folders.standing(folder.folderId);

/// What stands right in each folder of the pool, and at its top.
final class _PoolLevels {
  _PoolLevels(List<MediaAsset> assets, List<MediaFolder> folders) {
    for (final folder in folders) {
      (_folders[_homeOf(folders, folder)] ??= []).add(folder);
    }
    for (final asset in assets) {
      (_files[folders.standing(asset.folderId)] ??= []).add(asset);
    }
  }

  final _folders = <MediaFolderId?, List<MediaFolder>>{};
  final _files = <MediaFolderId?, List<MediaAsset>>{};

  /// [level]'s folders, then its files — each a line at [depth].
  Iterable<MediaPoolLine> at(MediaFolderId? level, int depth) => [
    for (final folder in _folders[level] ?? const <MediaFolder>[])
      MediaPoolFolderLine(folder, depth),
    for (final asset in _files[level] ?? const <MediaAsset>[])
      MediaPoolFileLine(asset, depth),
  ];
}
