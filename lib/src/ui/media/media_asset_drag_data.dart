import 'media_pool_picks.dart';

/// Drag payload for media-browser assets: the browser's list rows are
/// draggable and SE blocks accept drops of exactly this type (a dedicated
/// class so panel-tab drags and any future string payloads never collide).
class MediaAssetDragData {
  const MediaAssetDragData({
    required this.path,
    required this.name,
    this.withIt = const {},
  });

  /// The pool key ([MediaAsset.path]) the drop links to the block's frame.
  final String path;

  /// Display name for the drag feedback chip.
  final String name;

  /// The pool's other picks the drag carries with this file — lifted from
  /// a pick, it carries them all (🗣️F-702-Q5, 「추천대로 레일처럼」). Only
  /// the pool's own doors take them; the viewer and the sheet take the file
  /// held (F-702-Q4 「잡은 파일 하나만」).
  final Set<MediaPoolItem> withIt;
}
