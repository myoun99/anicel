import 'frame_id.dart';
import 'layer_id.dart';
import 'tile_coord.dart';

class LayerTileCacheKey {
  const LayerTileCacheKey({
    required this.layerId,
    required this.pictureId,
    required this.tileCoord,
  });

  final LayerId layerId;
  final PictureId pictureId;
  final TileCoord tileCoord;

  LayerTileCacheKey copyWith({
    LayerId? layerId,
    PictureId? pictureId,
    TileCoord? tileCoord,
  }) {
    return LayerTileCacheKey(
      layerId: layerId ?? this.layerId,
      pictureId: pictureId ?? this.pictureId,
      tileCoord: tileCoord ?? this.tileCoord,
    );
  }

  Map<String, dynamic> toJson() => {
    'layerId': layerId.toJson(),
    'pictureId': pictureId.spelling,
    'tileCoord': tileCoord.toJson(),
  };

  factory LayerTileCacheKey.fromJson(Map<String, dynamic> json) {
    return LayerTileCacheKey(
      layerId: LayerId.fromJson(json['layerId'] as Map<String, dynamic>),
      pictureId: PictureId.read(json['pictureId']),
      tileCoord: TileCoord.fromJson(json['tileCoord'] as Map<String, dynamic>),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LayerTileCacheKey &&
          other.layerId == layerId &&
          other.pictureId == pictureId &&
          other.tileCoord == tileCoord;

  @override
  int get hashCode => Object.hash(layerId, pictureId, tileCoord);

  @override
  String toString() =>
      'LayerTileCacheKey(layerId: $layerId, pictureId: $pictureId, '
      'tileCoord: $tileCoord)';
}
