import '../../models/media_asset.dart';
import '../../models/media_folder.dart';

/// One line of the pool: a folder's or a file's, at the [depth] of the
/// folders it stands in (I-221).
sealed class MediaPoolLine {
  const MediaPoolLine(this.depth);

  /// How many folders the line stands in — 0 at the top of the pool.
  final int depth;
}

final class MediaPoolFolderLine extends MediaPoolLine {
  const MediaPoolFolderLine(this.folder, super.depth);

  final MediaFolder folder;
}

final class MediaPoolFileLine extends MediaPoolLine {
  const MediaPoolFileLine(this.asset, super.depth);

  final MediaAsset asset;
}

/// The pool's lines, top to bottom: at each level its folders, in the
/// order the pool keeps them, each followed by what it holds unless it is
/// folded — then that level's files, in pool order.
///
/// A folder's line before the files beside it is MY call (I-221 note): the
/// layer rail keeps one order for rows and folders because that order is
/// the stack's, and the pool's order says nothing but when a file came.
///
/// What points at a folder that is not there stands at the top, as a
/// layer's stale pointer does; so does a folder whose chain loops back to
/// itself — no line could show it inside ([MediaFolderQueries.holds]).
List<MediaPoolLine> mediaPoolLines(
  List<MediaAsset> assets,
  List<MediaFolder> folders,
) {
  MediaFolderId? home(MediaFolderId self, MediaFolderId? pointer) =>
      folders.holds(self, pointer) ? null : folders.standing(pointer);
  final foldersIn = <MediaFolderId?, List<MediaFolder>>{};
  for (final folder in folders) {
    (foldersIn[home(folder.id, folder.folderId)] ??= []).add(folder);
  }
  final filesIn = <MediaFolderId?, List<MediaAsset>>{};
  for (final asset in assets) {
    (filesIn[folders.standing(asset.folderId)] ??= []).add(asset);
  }
  final lines = <MediaPoolLine>[];
  void lay(MediaFolderId? level, int depth) {
    for (final folder in foldersIn[level] ?? const <MediaFolder>[]) {
      lines.add(MediaPoolFolderLine(folder, depth));
      if (!folder.collapsed) {
        lay(folder.id, depth + 1);
      }
    }
    for (final asset in filesIn[level] ?? const <MediaAsset>[]) {
      lines.add(MediaPoolFileLine(asset, depth));
    }
  }

  lay(null, 0);
  return lines;
}
