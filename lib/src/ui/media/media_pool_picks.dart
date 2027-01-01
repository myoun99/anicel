import 'package:flutter/foundation.dart'
    show ValueNotifier, VoidCallback, listEquals;

import '../../models/media_folder.dart';
import '../session/row_span_selection.dart';

/// A file or a folder of the media pool, as what the pool picks holds it.
sealed class MediaPoolItem {
  const MediaPoolItem();
}

final class MediaPoolFileItem extends MediaPoolItem {
  const MediaPoolFileItem(this.path);

  final String path;

  @override
  bool operator ==(Object other) =>
      other is MediaPoolFileItem && other.path == path;

  @override
  int get hashCode => Object.hash(MediaPoolFileItem, path);

  @override
  String toString() => 'file $path';
}

final class MediaPoolFolderItem extends MediaPoolItem {
  const MediaPoolFolderItem(this.id);

  final MediaFolderId id;

  @override
  bool operator ==(Object other) =>
      other is MediaPoolFolderItem && other.id == id;

  @override
  int get hashCode => Object.hash(MediaPoolFolderItem, id);

  @override
  String toString() => 'folder ${id.value}';
}

/// Files and folders of the pool, as its verbs take them.
typedef MediaPoolItems = ({Set<String> paths, Set<MediaFolderId> folders});

/// [items] as the pool's verbs take them: the files' paths and the folders'
/// ids — what a drag of them moves, what a sort puts in order, and what a
/// delete takes.
MediaPoolItems mediaPoolItemsApart(
  Iterable<MediaPoolItem> items,
) => (
  paths: {
    for (final item in items)
      if (item case MediaPoolFileItem(:final path)) path,
  },
  folders: {
    for (final item in items)
      if (item case MediaPoolFolderItem(:final id)) id,
  },
);

/// What the media pool has picked — its files and its folders.
///
/// 🗣️F-702 ① (유저 2026-12-12): 「프리미어처럼 파일항목 누르면 선택된상태.
/// 약간 우리 타임라인이랑 똑같이. 드래그해서 여러개 선택, 쉬프트로 범위 선택,
/// 선택상태에서 이동 … 법 통일할수있으면 통일」 — and -Q5 (12-13, 「추천대로
/// 레일처럼」): a drag from an item outside the picks sweeps, a drag from
/// one inside carries them. Swept by the rail's own code
/// ([RowSpanSelection], `LayerRowDragTarget.selectOnly`); a Shift press
/// ranges from where the pool stands, as the rail's from the row you stand
/// on (🗣️I-182).
///
/// What differs from the rail is the user's word: a press picks the item
/// (「누르면 선택된상태」), where the rail's click lets its selection go.
///
/// 🗣️F-702-Q2 (12-12 「파일 항목이 아닌 곳 어디든」): one kind of selection
/// among the app's — it begins by [_claim]ing (「선택한 상태라는건 한
/// 종류만」, `claimSelection`), and another's beginning lets it go.
final class MediaPoolPicks {
  MediaPoolPicks({required VoidCallback claim}) : _claim = claim;

  final VoidCallback _claim;

  /// What is picked, in the order the pool drew it.
  final ValueNotifier<List<MediaPoolItem>> items =
      ValueNotifier<List<MediaPoolItem>>(const []);

  late final RowSpanSelection<MediaPoolItem> _sweep =
      RowSpanSelection<MediaPoolItem>(items);

  /// Where the pool stands — the item last pressed — which a Shift press
  /// ranges from.
  MediaPoolItem? _standing;

  bool contains(MediaPoolItem item) => items.value.contains(item);

  /// A press's DOWN on an item.
  void notePress() => _itemPressed = true;

  /// Whether the press now down came down on an item — asked, and so
  /// forgotten, by the pool under every item, which hears the press after
  /// them ([notePress]).
  bool takeItemPress() {
    final pressed = _itemPressed;
    _itemPressed = false;
    return pressed;
  }

  bool _itemPressed = false;

  /// A press on [item] — its down for a pen or a mouse, its let-go for a
  /// finger: [item] stands, picked alone unless it is picked already, so a
  /// drag from it carries what is picked.
  void press(MediaPoolItem item) {
    _standing = item;
    if (!contains(item)) {
      _pickAlone(item);
    }
  }

  /// A press on [item] let go where it came down: it alone is picked.
  void settle(MediaPoolItem item) {
    _standing = item;
    if (!listEquals(items.value, [item])) {
      _pickAlone(item);
    }
  }

  void _pickAlone(MediaPoolItem item) {
    _claim();
    _sweep
      ..begin(item)
      ..end();
  }

  /// A select drag from [item]: the sweep starts there, where its press
  /// stood.
  void sweepFrom(MediaPoolItem item) {
    _claim();
    _sweep.begin(item);
  }

  /// A Shift press on [item]: the range from where the pool stands, the
  /// hand's travel counted from [item].
  void rangeTo(MediaPoolItem item) {
    _claim();
    _sweep.beginFrom(_standing ?? item, item);
  }

  /// A Shift press on [item] that did not drag: the range from where the
  /// pool stands, over the items the pool [drawn].
  void rangeTapped(MediaPoolItem item, List<MediaPoolItem> drawn) {
    rangeTo(item);
    over(drawn, 0);
    end();
  }

  /// The live drag's reach, [rowDelta] items from the one pressed, over
  /// the items the pool [drawn].
  void over(List<MediaPoolItem> drawn, int rowDelta) =>
      _sweep.over(drawn, rowDelta);

  void end() => _sweep.end();

  /// Nothing picked — where the pool stands stays.
  void clear() => _sweep.clear();

  /// The pool on the screen, and what Delete does there.
  ({Object surface, VoidCallback delete})? _seat;

  /// The pool stands on the screen as [surface]. One moving between docks
  /// has two for a frame: the new one mounts before the old one is gone.
  void sit(Object surface, VoidCallback delete) =>
      _seat = (surface: surface, delete: delete);

  void leave(Object surface) {
    if (identical(_seat?.surface, surface)) {
      _seat = null;
    }
  }

  /// Whether a key that acts on what is selected is the pool's: it picked
  /// something, and it is on the screen — off it, the keys are the panel's
  /// that is still there (유저 2026-09-25 「화면에 남은 쪽이 받는다」).
  ///
  /// What was picked and is in the pool no more still holds them: a second
  /// Delete takes nothing, rather than a block of the timeline.
  bool get holdsKeys => _seat != null && items.value.isNotEmpty;

  void deletePicked() => _seat?.delete();

  void dispose() => items.dispose();
}
