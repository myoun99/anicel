import 'package:flutter/material.dart';

import '../../models/media_asset.dart';
import '../../models/media_folder.dart';
import '../text/app_strings.dart';
import '../widgets/app_icon_button.dart';
import 'media_asset_drag_data.dart';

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
  });

  /// A new folder, holding the file or the folder pressed — or neither.
  final void Function({String? holdingFile, MediaFolderId? holdingFolder})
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
}

/// A folder of the pool, carried by a drag of its line.
final class MediaFolderDragData {
  const MediaFolderDragData({required this.id, required this.name});

  final MediaFolderId id;
  final String name;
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

  @override
  Widget build(BuildContext context) => DragTarget<Object>(
    onWillAcceptWithDetails: (details) => switch (details.data) {
      MediaAssetDragData() => true,
      // A folder let go on its own line goes nowhere.
      MediaFolderDragData(:final id) => id != into,
      _ => false,
    },
    onAcceptWithDetails: (details) => switch (details.data) {
      MediaAssetDragData(:final path) => verbs.move(
        paths: {path},
        into: into,
      ),
      MediaFolderDragData(:final id) => verbs.move(folders: {id}, into: into),
      _ => null,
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
