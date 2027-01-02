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
Layer rowWithLayersHung(Layer row, Map<FrameId, CelLayers> hung) {
  final frames = mappedOrSame(
    row.frames,
    (cel) => switch (hung[cel.id]) {
      final layers? when layers != cel.layers => cel.copyWith(layers: layers),
      _ => cel,
    },
  );
  return identical(frames, row.frames) ? row : row.copyWith(frames: frames);
}

/// [row] naming the cels the rows of [family] name too — the rows linked
/// with it, which keep theirs in one bank with its own — after its own: the
/// row a write of the bank, or a merge of it into another
/// (`resolveLayerMerge`), is worked out on.
///
/// ⚠️They are its own but for a row riding a base, which names the mirrors
/// of the cels its own cut has shown. ↩️The cut picked to be linked to
/// another handed on the cels of its rows, and a drawing on the row riding
/// the conte in a cut linked with it was gone (12-31, 1.0.1 too).
Layer rowNamingItsFamilysCels(Layer row, Iterable<Layer> family) {
  final own = {for (final cel in row.frames) cel.id};
  final others = {
    for (final other in family)
      for (final cel in other.frames)
        if (!own.contains(cel.id)) cel.id: cel,
  };
  return others.isEmpty
      ? row
      : row.copyWith(frames: [...row.frames, ...others.values]);
}

/// [cut] with its row [row] so ([rowWithLayersHung]).
Cut cutWithLayersHung(Cut cut, LayerId row, Map<FrameId, CelLayers> hung) =>
    cut.copyWith(
      layers: [
        for (final layer in cut.layers)
          if (layer.id == row) rowWithLayersHung(layer, hung) else layer,
      ],
    );
