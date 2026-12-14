import 'package:flutter/foundation.dart' show immutable;

import '../core/chain_upward.dart';
import '../core/copy_with_sentinel.dart';
import '../core/read_each_once.dart';
import 'string_id.dart';

final class MediaFolderId extends StringId {
  const MediaFolderId(super.value);

  factory MediaFolderId.fromJson(Map<String, dynamic> json) =>
      theOne(MediaFolderId(json['value'] as String));

  /// [json] as a folder pointer — null for none, and for one that is not a
  /// folder's id at all (an unknown value of a field is that field's
  /// default).
  static MediaFolderId? pointerFromJson(Object? json) => switch (json) {
    {'value': final String value} => theOne(MediaFolderId(value)),
    _ => null,
  };
}

/// A gap among the media pool's files and folders (F-702 ④, 「레이어처럼
/// 똑같은 법으로 파일끼리 위치이동」): the one [after] or before the file at
/// [besideFile], or the folder [besideFolder], in [into] — null for the top
/// of the pool; beside neither, the first of [into], the gap under an open
/// folder's line.
typedef MediaPoolGap = ({
  MediaFolderId? into,
  String? besideFile,
  MediaFolderId? besideFolder,
  bool after,
});

/// A folder of the media pool — 🗣️I-221 (유저 2026-12-12): 「미디어풀패널에
/// 폴더기능 추가」.
///
/// AN ENTRY OF ITS OWN THAT WHAT IT HOLDS POINTS AT: each file's
/// `MediaAsset.folderId`, and each folder's [folderId] — the pointer law of
/// the layer folders (`LayerFolderQueries`) and of the brush groups
/// (`BrushGroup`), so renaming one rewrites nothing it holds and a folder
/// can stand empty. A pointer at a folder that is not there reads as the
/// top of the pool, as a layer's does.
///
/// Folders nest, as the layer folders do: the pool's list is the rail's
/// (🗣️asset-placement-presets Q4: 「리스트뷰는 레이어처럼」) — the brush
/// groups, which do not, are a dock's tabs.
@immutable
final class MediaFolder {
  const MediaFolder({
    required this.id,
    required this.name,
    this.folderId,
    this.collapsed = false,
  });

  final MediaFolderId id;
  final String name;

  /// The folder this one sits in; null at the top of the pool.
  final MediaFolderId? folderId;

  /// Folded shut, what it holds hidden under its line — in the file, as a
  /// layer folder's fold is (`Layer.collapsed`).
  final bool collapsed;

  MediaFolder copyWith({
    String? name,
    // Out to the top of the pool has to WRITE null, which `?? this` cannot.
    Object? folderId = copyWithSentinel,
    bool? collapsed,
  }) => MediaFolder(
    id: id,
    name: name ?? this.name,
    folderId: identical(folderId, copyWithSentinel)
        ? this.folderId
        : folderId as MediaFolderId?,
    collapsed: collapsed ?? this.collapsed,
  );

  Map<String, dynamic> toJson() => {
    'id': id.toJson(),
    'name': name,
    if (folderId case final folder?) 'folderId': folder.toJson(),
    if (collapsed) 'collapsed': true,
  };

  factory MediaFolder.fromJson(Map<String, dynamic> json) => MediaFolder(
    id: MediaFolderId.fromJson(json['id'] as Map<String, dynamic>),
    name: json['name'] as String,
    folderId: MediaFolderId.pointerFromJson(json['folderId']),
    collapsed: json['collapsed'] == true,
  );

  @override
  bool operator ==(Object other) =>
      other is MediaFolder &&
      other.id == id &&
      other.name == name &&
      other.folderId == folderId &&
      other.collapsed == collapsed;

  @override
  int get hashCode => Object.hash(id, name, folderId, collapsed);
}

/// The media pool's folders, asked about what holds what.
extension MediaFolderQueries on List<MediaFolder> {
  /// The folder [id] names, or null — null too for a pointer at a folder
  /// that is no longer there, which reads as the top of the pool.
  MediaFolder? byId(MediaFolderId? id) {
    if (id == null) {
      return null;
    }
    for (final folder in this) {
      if (folder.id == id) {
        return folder;
      }
    }
    return null;
  }

  /// The folders [pointer] stands in, NEAREST FIRST — empty at the top of
  /// the pool ([chainUpward]).
  List<MediaFolder> chainAbove(MediaFolderId? pointer) => chainUpward(
    byId(pointer),
    keyOf: (folder) => folder.id,
    above: (folder) => byId(folder.folderId),
  );

  /// Whether what [pointer] puts in a folder stands inside [folder], at
  /// any depth.
  bool holds(MediaFolderId folder, MediaFolderId? pointer) =>
      chainAbove(pointer).any((link) => link.id == folder);

  /// Where [pointer] really puts what points with it: the folder, or null
  /// at the top of the pool for a folder that is not there.
  MediaFolderId? standing(MediaFolderId? pointer) => byId(pointer)?.id;
}
