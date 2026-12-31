import 'package:flutter/widgets.dart';

import '../widgets/drag_chip.dart';
import 'media_asset_kind_icon.dart';
import 'media_pool_lines.dart';

/// [line] as a drag's chip names it: what it is — a file's kind, a
/// folder's folder — and its name, as the pool draws them.
DragChipItem mediaPoolDragChipOf(MediaPoolLine line) => switch (line) {
  MediaPoolFileLine(:final asset) => (
    icon: Icon(mediaAssetKindIcon(asset.kind, path: asset.path)),
    label: asset.name,
  ),
  MediaPoolFolderLine(:final folder) => (
    icon: const Icon(mediaFolderIcon),
    label: folder.name,
  ),
};
