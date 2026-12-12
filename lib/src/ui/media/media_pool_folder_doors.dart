import 'package:flutter/material.dart';

import '../../models/media_asset.dart';
import '../../models/media_folder.dart';
import '../text/app_strings.dart';
import '../widgets/app_icon_button.dart';
import 'media_asset_drag_data.dart';
import 'media_drop_verdict.dart';
import 'media_pool_picks.dart';

/// What the media pool's folders can be asked to do (I-221) — the
/// session's verbs (`MediaPool.addMediaFolder` and the rest), handed to the
/// panel as one.
final class MediaPoolFolderVerbs {
  const MediaPoolFolderVerbs({
    required this.add,
    required this.rename,
    required this.toggle,
    required this.move,
    required this.delete,
    required this.filesIn,
    required this.holds,
  });

  /// A new folder, holding the file or the folder pressed — or neither,
  /// [into] where the pool stands.
  final void Function({
    String? holdingFile,
    MediaFolderId? holdingFolder,
    MediaFolderId? into,
  })
  add;
  final void Function(MediaFolderId id, String name) rename;

  /// The folder's fold, shut or open.
  final void Function(MediaFolderId id) toggle;

  /// The files and folders a drag carried, let go in [into] — null for the
  /// top of the pool.
  final void Function({
    Set<String> paths,
    Set<MediaFolderId> folders,
    required MediaFolderId? into,
  })
  move;

  /// Deletes the folder, the folders in it and the files in them.
  final void Function(MediaFolderId id) delete;

  /// The files deleting the folder takes — what its question lists the
  /// uses of.
  final List<MediaAsset> Function(MediaFolderId id) filesIn;

  /// Whether a folder is [into] or holds it — where [move] leaves it where
  /// it was.
  final bool Function(MediaFolderId folder, MediaFolderId? into) holds;
}

/// A folder of the pool, carried by a drag of its line.
final class MediaFolderDragData {
  const MediaFolderDragData({
    required this.id,
    required this.name,
    this.withIt = const {},
  });

  final MediaFolderId id;
  final String name;

  /// The pool's other picks the drag carries with this folder
  /// ([MediaAssetDragData.withIt]).
  final Set<MediaPoolItem> withIt;
}

/// Everything a drag of the pool carries — what it was lifted from and the
/// picks with it — as the move takes it; null for a drag of anything else.
({Set<String> paths, Set<MediaFolderId> folders})? _carriedBy(Object? data) {
  final (lifted, withIt) = switch (data) {
    MediaAssetDragData(:final path, :final withIt) => (
      MediaPoolFileItem(path),
      withIt,
    ),
    MediaFolderDragData(:final id, :final withIt) => (
      MediaPoolFolderItem(id),
      withIt,
    ),
    _ => (null, const <MediaPoolItem>{}),
  };
  if (lifted == null) {
    return null;
  }
  final items = {lifted, ...withIt};
  return (
    paths: {
      for (final item in items)
        if (item case MediaPoolFileItem(:final path)) path,
    },
    folders: {
      for (final item in items)
        if (item case MediaPoolFolderItem(:final id)) id,
    },
  );
}

/// The pool's new folder, on its sill right of its import — 🗣️I-221 (유저
/// 2026-12-12): 「문턱의 임포트버튼 오른쪽에 폴더아이콘 버튼 둬서 누르면
/// 폴더생김」.
Widget mediaPoolFolderButton({required VoidCallback onPressed}) =>
    AppIconButton(
      keyValue: 'media-new-folder-button',
      tooltip: AppText.strings.mediaNewFolder,
      size: AppIconButtonSize.dense,
      icon: const Icon(Icons.create_new_folder_outlined),
      onPressed: onPressed,
    );

/// [child] taking what a drag of a pool line lets go on it into [into] —
/// null, the top of the pool: a folder's line takes it into the folder, a
/// file's into the folder that file stands in, the pool's empty space to
/// its top, as a layer row let go on a layer folder goes in it. Tinted
/// while a drag that would land there is over it.
///
/// It is an entrance like the timeline's: it tells the chip under the
/// pointer whether the line can land here ([MediaDropVerdictScope] — 「불가능
/// = 칩의 금지 표시」), and a chip over no entrance wears the ban (F-372).
class MediaPoolDropInto extends StatelessWidget {
  const MediaPoolDropInto({
    super.key,
    required this.into,
    required this.verbs,
    required this.child,
  });

  final MediaFolderId? into;
  final MediaPoolFolderVerbs verbs;
  final Widget child;

  /// Whether what a drag carries goes in [into]: a file anywhere; a folder
  /// anywhere but in itself or in a folder it holds — the move's own
  /// refusal ([MediaPoolFolderVerbs.holds]), said before the drop, so a
  /// line let go where it would stay put wears the ban. Carrying picks, it
  /// goes in only if all of them do.
  bool _takes(Object? data) => switch (_carriedBy(data)) {
    null => false,
    (:final folders, paths: _) => !folders.any(
      (id) => verbs.holds(id, into),
    ),
  };

  @override
  Widget build(BuildContext context) {
    final verdict = MediaDropVerdictScope.maybeOf(context);
    return DragTarget<Object>(
      onWillAcceptWithDetails: (details) => _takes(details.data),
      onMove: (details) => verdict?.value = _takes(details.data),
      // Leaving and being let go both end the answer, as the timeline's
      // entrances end theirs.
      onLeave: (_) => verdict?.value = null,
      onAcceptWithDetails: (details) {
        verdict?.value = null;
        if (_carriedBy(details.data) case (:final paths, :final folders)) {
          verbs.move(paths: paths, folders: folders, into: into);
        }
      },
      builder: (context, over, _) => DecoratedBox(
        decoration: BoxDecoration(
          color: over.isEmpty
              ? null
              : Theme.of(context).colorScheme.primary.withValues(alpha: 0.12),
        ),
        child: child,
      ),
    );
  }
}
