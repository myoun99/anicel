import '../../models/brush_frame_key.dart';
import '../../models/frame_id.dart';
import '../../models/layer_id.dart';

/// What a project file calls the pictures it holds.
///
/// 🚨A PICTURE IS FILED WHERE AN ANICEL FROM BEFORE CELS HELD LAYERS LOOKS
/// FOR IT (card a-cel-holds-layers-of-its-own). Such a one reads a cel's
/// layers as attach rows ([CelLayersAsRows]) and asks for each picture by
/// its row there and the cel that row shows — so that is the name its entry
/// has, and the picture is in the file once. In the app a picture is its
/// cel's name and its number, wherever its layer stands ([PictureId.at]).
/// The two meet here and nowhere else: a save asks [of], an open asks
/// [read].
///
/// ⛔Never the app's own spelling of it ([PictureId.spelling]): a file saved
/// as another by such an Anicel holds those rows as rows of its own, whose
/// cels a reader of that spelling would take for the layers of a cel that
/// has none.
///
/// Holds the few the file names another way; every other picture is under
/// its own key. A project whose cels hold no layers names nothing anew.
final class CelNamesInFile {
  CelNamesInFile(this._named);

  /// A file that names every picture by its own key.
  static final CelNamesInFile none = CelNamesInFile(const {});

  final Map<BrushFrameKey, BrushFrameKey> _named;

  late final Map<BrushFrameKey, BrushFrameKey> _keys = {
    for (final MapEntry(:key, value: named) in _named.entries) named: key,
  };

  /// The key the file names [key]'s picture by. One no row of the file shows
  /// — a layer deleted since, kept for an undo — is named in its cel's own
  /// row, where no other picture is.
  BrushFrameKey of(BrushFrameKey key) =>
      _named[key] ??
      (key.pictureId.number == 1
          ? key
          : BrushFrameKey(
              projectId: key.projectId,
              trackId: key.trackId,
              cutId: key.cutId,
              layerId: key.layerId,
              pictureId: PictureId.first(celOfLayer(key.pictureId)),
            ));

  /// The key of the picture the file names by [named].
  BrushFrameKey read(BrushFrameKey named) => _keys[named] ?? named;

  /// Adds to [renamed] each picture this names another way than [was] does:
  /// a step for each one asked.
  Iterable<void> tellRenamedSince(
    CelNamesInFile was,
    List<BrushFrameKey> renamed,
  ) sync* {
    final let = was._named.keys.where((key) => !_named.containsKey(key));
    for (final key in _named.keys.followedBy(let)) {
      if (of(key) != was.of(key)) {
        renamed.add(key);
      }
      yield null;
    }
  }

  /// Each picture the file names another way, and how.
  Iterable<MapEntry<BrushFrameKey, BrushFrameKey>> get entries =>
      _named.entries;
}

/// A project file at [path], and what it calls the pictures it holds.
///
/// Together, for a name is one file's: a save the project file refused is in
/// another by now (`ProjectFile.failedCopy`), and the project file still
/// calls each picture what it did.
typedef CelsFile = ({String path, CelNamesInFile names});

/// The cel that shows [picture] alone, in a row made of the layers of cels
/// ([CelLayersAsRows]): a mirror of the cel it is of, as a synced attach
/// row's cels are (`attachedMirrorCelId`) — a name 1.0.0 reads already, and
/// the same in every cut sharing the cel.
FrameId celOfLayer(PictureId picture) => FrameId.mirror(
  under: LayerId('$_under${picture.number}'),
  base: picture.cel,
);

/// The picture [shown] shows, made by [celOfLayer] — null for every other
/// cel.
PictureId? layerShownBy(FrameId shown) => switch (shown.mirror) {
  (:final mirrorUnder, :final base)
      when mirrorUnder.value.startsWith(_under) =>
    switch (int.tryParse(mirrorUnder.value.substring(_under.length))) {
      final number? => PictureId.at(base, number),
      null => null,
    },
  _ => null,
};

const _under = 'inner.';
