import 'package:flutter/material.dart';

import '../../models/media_asset.dart';
import '../../models/media_folder.dart';
import '../text/app_strings.dart';
import '../timeline/layer_row_drag.dart'
    show layerRowCaretThickness, layerRowSwallowDecoration, rowBandUnder;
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
    required this.moveBeside,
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

  /// The files and folders a drag carried, let go on the gap [after] or
  /// before a file or a folder of [into] — or, beside neither, first in it
  /// (`MediaPool.moveMediaBeside`).
  final void Function({
    Set<String> paths,
    Set<MediaFolderId> folders,
    required MediaFolderId? into,
    String? besideFile,
    MediaFolderId? besideFolder,
    bool after,
  })
  moveBeside;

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
  return lifted == null ? null : mediaPoolItemsApart({lifted, ...withIt});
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

/// Where on a line of the pool a drag would land: in the folder it is, or
/// the gap at its leading edge or past its trailing one.
enum MediaPoolDropPlace { into, before, after }

/// [child] — a line of the pool, or a box — taking what a drag lets go on
/// it as a layer row takes a row let go on it (🗣️F-702 ④, 「레이어처럼
/// 똑같은 법으로 파일끼리 위치이동」): the rail's bands ([rowBandUnder]) read
/// along [axis] — the middle of a folder's goes [MediaPoolDropPlace.into]
/// it, lit as the rail's swallow is; anywhere else, the nearer edge's gap,
/// drawn as the rail's caret. A list's line reads down, a box across
/// (🗣️F-702-Q7, 「두 보기 다 — 아이콘 보기는 박스 사이 세로선」).
///
/// The gap is [item]'s, in [level]; past an open folder's line whose lines
/// follow it, the gap is the first in that folder ([opensOnto]), where the
/// line under it stands. What lands where is the session's
/// (`MediaPool.moveMediaBeside`, -Q6).
class MediaPoolDropBeside extends StatefulWidget {
  const MediaPoolDropBeside({
    super.key,
    required this.item,
    required this.level,
    required this.axis,
    required this.verbs,
    this.opensOnto = false,
    required this.child,
  });

  /// The file or the folder this is.
  final MediaPoolItem item;

  /// The folder [item] stands in — null at the top of the pool.
  final MediaFolderId? level;

  /// Which way the bands are read: down a list's line, across a box.
  final Axis axis;

  final MediaPoolFolderVerbs verbs;

  /// Whether the gap past [item] — an open folder's line, its own lines
  /// under it — is the first in that folder.
  final bool opensOnto;

  final Widget child;

  @override
  State<MediaPoolDropBeside> createState() => _MediaPoolDropBesideState();
}

class _MediaPoolDropBesideState extends State<MediaPoolDropBeside> {
  MediaPoolDropPlace? _place;

  /// Where a drag over [globalPosition] lands on this one.
  MediaPoolDropPlace _placeAt(Offset globalPosition) {
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.hasSize) {
      return MediaPoolDropPlace.before;
    }
    final local = box.globalToLocal(globalPosition);
    final along = widget.axis == Axis.vertical
        ? local.dy / box.size.height
        : local.dx / box.size.width;
    final band = rowBandUnder(along.clamp(0.0, 0.999));
    if (band.onRow != null && widget.item is MediaPoolFolderItem) {
      return MediaPoolDropPlace.into;
    }
    return along < 0.5 ? MediaPoolDropPlace.before : MediaPoolDropPlace.after;
  }

  /// The folder a drop at [place] lands in.
  MediaFolderId? _landsIn(MediaPoolDropPlace place) => switch ((
    place,
    widget.item,
  )) {
    (MediaPoolDropPlace.into, MediaPoolFolderItem(:final id)) => id,
    (MediaPoolDropPlace.after, MediaPoolFolderItem(:final id))
        when widget.opensOnto =>
      id,
    _ => widget.level,
  };

  /// Whether what a drag carries lands at [place]: no folder in itself or in
  /// a folder it holds ([MediaPoolDropInto] asks the same).
  bool _takes(Object? data, MediaPoolDropPlace place) =>
      switch (_carriedBy(data)) {
        null => false,
        (:final folders, paths: _) => !folders.any(
          (id) => widget.verbs.holds(id, _landsIn(place)),
        ),
      };

  void _land(Object? data, MediaPoolDropPlace place) {
    final carried = _carriedBy(data);
    if (carried == null) {
      return;
    }
    final (:paths, :folders) = carried;
    final into = _landsIn(place);
    final verbs = widget.verbs;
    if (place == MediaPoolDropPlace.into) {
      verbs.move(paths: paths, folders: folders, into: into);
      return;
    }
    final first = place == MediaPoolDropPlace.after && widget.opensOnto;
    verbs.moveBeside(
      paths: paths,
      folders: folders,
      into: into,
      besideFile: first
          ? null
          : switch (widget.item) {
              MediaPoolFileItem(:final path) => path,
              MediaPoolFolderItem() => null,
            },
      besideFolder: first
          ? null
          : switch (widget.item) {
              MediaPoolFolderItem(:final id) => id,
              MediaPoolFileItem() => null,
            },
      after: place == MediaPoolDropPlace.after,
    );
  }

  void _over(MediaPoolDropPlace? place) {
    if (place != _place) {
      setState(() => _place = place);
    }
  }

  @override
  Widget build(BuildContext context) {
    final verdict = MediaDropVerdictScope.maybeOf(context);
    final colorScheme = Theme.of(context).colorScheme;
    return DragTarget<Object>(
      onWillAcceptWithDetails: (details) =>
          _takes(details.data, _placeAt(details.offset)),
      onMove: (details) {
        final place = _placeAt(details.offset);
        final takes = _takes(details.data, place);
        verdict?.value = takes;
        _over(takes ? place : null);
      },
      // Leaving and being let go both end the answer, as the timeline's
      // entrances end theirs.
      onLeave: (_) {
        verdict?.value = null;
        _over(null);
      },
      onAcceptWithDetails: (details) {
        verdict?.value = null;
        _over(null);
        final place = _placeAt(details.offset);
        if (_takes(details.data, place)) {
          _land(details.data, place);
        }
      },
      builder: (context, _, _) => Stack(
        children: [
          Positioned.fill(child: widget.child),
          Positioned.fill(
            child: IgnorePointer(child: _marked(colorScheme, _place)),
          ),
        ],
      ),
    );
  }

  /// What a drag over this one would do, drawn over it — nothing without
  /// one.
  Widget _marked(ColorScheme colorScheme, MediaPoolDropPlace? place) {
    final key = ValueKey<String>('media-pool-drop-${place?.name}-${widget.item}');
    final vertical = widget.axis == Axis.vertical;
    final leading = place == MediaPoolDropPlace.before;
    return switch (place) {
      null => const SizedBox.shrink(),
      MediaPoolDropPlace.into => DecoratedBox(
        key: key,
        decoration: layerRowSwallowDecoration(colorScheme),
      ),
      _ => Align(
        alignment: vertical
            ? (leading ? Alignment.topCenter : Alignment.bottomCenter)
            : (leading ? Alignment.centerLeft : Alignment.centerRight),
        child: SizedBox(
          key: key,
          width: vertical ? double.infinity : layerRowCaretThickness,
          height: vertical ? layerRowCaretThickness : double.infinity,
          child: ColoredBox(color: colorScheme.primary),
        ),
      ),
    };
  }
}
