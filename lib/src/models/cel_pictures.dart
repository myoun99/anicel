import '../core/mapped_or_same.dart';
import 'cel_layers.dart';
import 'cut.dart';
import 'frame.dart';
import 'frame_id.dart';
import 'layer.dart';
import 'layer_id.dart';

/// Every picture [cel] holds, shown or not: what is copied, moved, cleared,
/// kept and saved with it, and whether it holds any.
///
/// 🚨Of the CEL, never of its id: how many it holds is the cel's to say
/// ([Frame.layers]), and an id alone would answer with the first of them.
Iterable<PictureId> picturesOf(Frame cel) => [
  for (final layer in cel.layers.layers) PictureId.at(cel.id, layer.number),
];

/// Every picture of [row]'s cel [cel] ([picturesOf]) — the one it is named
/// by for a cel no row lists, a movie's at a position (`movieCelFrameId`).
Iterable<PictureId> picturesOfCelOn(Layer? row, FrameId cel) =>
    switch (row?.frameById(cel)) {
      final listed? => picturesOf(listed),
      null => [PictureId.first(cel)],
    };

/// The layers the cel [cel] of [cut]'s row [row] holds — one plain one for a
/// cel no row lists ([picturesOfCelOn]).
CelLayers celLayersOf(Cut cut, LayerId row, FrameId cel) =>
    cut.layers.byId(row)?.frameById(cel)?.layers ?? CelLayers.plain;

/// [row] with each cel [hung] names holding the layers it gives: what a
/// picture hung in a cel that stays brings with it — which layers there
/// are, their names, their order and how each is laid, and no pixels.
///
/// 🚨A cel numbers its next layer past every one it ever held, its own and
/// the ones hung in it: the pictures it held stay under its numbers for an
/// undo to find.
Layer rowWithLayersHung(Layer row, Map<FrameId, CelLayers> hung) {
  final frames = mappedOrSame(
    row.frames,
    (cel) => switch (hung[cel.id]?.numberedPast(cel.layers)) {
      final layers? when layers != cel.layers => cel.copyWith(layers: layers),
      _ => cel,
    },
  );
  return identical(frames, row.frames) ? row : row.copyWith(frames: frames);
}

/// [cut] with its row [row] so ([rowWithLayersHung]).
Cut cutWithLayersHung(Cut cut, LayerId row, Map<FrameId, CelLayers> hung) =>
    cut.copyWith(
      layers: [
        for (final layer in cut.layers)
          if (layer.id == row) rowWithLayersHung(layer, hung) else layer,
      ],
    );
