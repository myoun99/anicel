import 'package:flutter/foundation.dart' show immutable;

import '../../core/copy_with_sentinel.dart';
import '../../models/media_folder.dart';

/// How the media pool shows its files — the two buttons right of its ＋
/// (🗣️asset-placement-presets Q4 · Q6, 유저 2026-11-17: 「프리미어처럼」 ·
/// 「시안대로 — 위 툴바(＋ 줄 오른쪽)」): a line each or big pictures, and
/// each file as it is or as its preset would place it.
///
/// ⛔Two buttons, two fields: the SHAPE (a line · a picture) and the FACE
/// (the file · its preset) are separate answers and mix freely — one flag
/// answering both would be a flag answering two questions.
@immutable
final class MediaPoolView {
  const MediaPoolView({this.icons = false, this.presets = false, this.inside});

  /// Big pictures rather than a line each.
  final bool icons;

  /// Each file as its preset would place it rather than as it is.
  final bool presets;

  /// The folder the pool shows the inside of, in either view — null for the
  /// top of the pool (🗣️I-221-Q1, 유저 2026-12-12 B: 「폴더 타일 + 들어가기
  /// (프리미어처럼)」). In the list each folder under it is laid as the rail
  /// lays its rows, folded or not.
  ///
  /// 🗣️F-702 (유저 2026-12-12): 「리스트보기에서도 똑같이 위에 폴더 줄 …
  /// 폴더 더블클릭하면 아이콘보기처럼 폴더 내부로 이동하니까 그거
  /// 리스트보기에서도 통일」. ↩️The list kept it and did not ask: it laid
  /// the whole pool, always from its top.
  final MediaFolderId? inside;

  /// Where the pool stands — what is made or let go there with no folder
  /// named goes in: the folder it shows the inside of.
  MediaFolderId? get where => inside;

  MediaPoolView copyWith({
    bool? icons,
    bool? presets,
    // Out to the top of the pool has to WRITE null, which `?? this` cannot.
    Object? inside = copyWithSentinel,
  }) => MediaPoolView(
    icons: icons ?? this.icons,
    presets: presets ?? this.presets,
    inside: identical(inside, copyWithSentinel)
        ? this.inside
        : inside as MediaFolderId?,
  );

  @override
  bool operator ==(Object other) =>
      other is MediaPoolView &&
      other.icons == icons &&
      other.presets == presets &&
      other.inside == inside;

  @override
  int get hashCode => Object.hash(icons, presets, inside);
}
