import '../../services/import/import_layer_spot.dart' show DroppedFiles;
import 'media_pool_picks.dart';

/// Drag payload for media-browser assets: the browser's list rows are
/// draggable and SE blocks accept drops of exactly this type (a dedicated
/// class so panel-tab drags and any future string payloads never collide).
class MediaAssetDragData {
  const MediaAssetDragData({
    required this.path,
    required this.name,
    this.lifted = const [],
  });

  /// The pool key ([MediaAsset.path]) the drop links to the block's frame.
  final String path;

  /// Display name for the drag feedback chip.
  final String name;

  /// Every pick the drag lifts, in the pool's order, this file among them —
  /// lifted from a pick, it carries them all (🗣️F-702-Q5, 「추천대로
  /// 레일처럼」); empty for a drag of this file alone. The viewer and the
  /// sheet take the file held (F-702-Q4 「잡은 파일 하나만」), as a reference
  /// row does (Q9).
  final List<MediaPoolItem> lifted;

  /// The picks carried with this file — what the pool's own moves take
  /// beside it.
  Set<MediaPoolItem> get withIt => {
    for (final item in lifted)
      if (item != MediaPoolFileItem(path)) item,
  };

  /// The files the drag lays on the timeline, in the pool's order, this one
  /// among them — its folders are not files to lay (🗣️F-702-Q3 「고른 것
  /// 전부를 풀의 순서대로 이어 놓기」, Q10 「받을 수 있는 파일만」).
  List<String> get files => lifted.isEmpty
      ? [path]
      : [
          for (final item in lifted)
            if (item case MediaPoolFileItem(:final path)) path,
        ];

  /// [files] and the one held, as a drop on the timeline takes them.
  DroppedFiles get dropped => (held: path, files: files);
}
