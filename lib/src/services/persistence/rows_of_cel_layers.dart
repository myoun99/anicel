import '../../models/attached_layer_resolve.dart';
import '../../models/attached_mode.dart';
import '../../models/attached_placement.dart';
import '../../models/cel_layers.dart';
import '../../models/conte_group.dart';
import '../../models/conte_key.dart';
import '../../models/cut.dart';
import '../../models/frame.dart';
import '../../models/frame_id.dart';
import '../../models/layer.dart';
import '../../models/layer_blend_mode.dart';
import '../../models/layer_color.dart';
import '../../models/layer_id.dart';
import '../../models/timeline_exposure.dart';
import 'cel_names_in_file.dart';

/// Which of the rows made of one row's cels ([rowsOfCelLayersIn]) a picture
/// stands in.
///
/// [place]: how many runs of its cel stand above it, a run being a picture
/// and the ones clipped onto it. [index]: its place in the run, the picture
/// they are clipped onto first. [look]: how the whole run is laid, as one
/// word — a row lays every cel it shows alike.
///
/// 🚨BY PLACE, NEVER BY NAME — unlike a CLIP STUDIO import, which lines up
/// the layers of one name (유저 10-09) and says where that turned two of
/// them over. A file has no one to say it to: counted by place, no cel's
/// pictures are ever laid in another order.
///
/// 🚨A run stands together: an Anicel from before finds what a row clips to
/// by the rows alone — the first under it that does not clip — and another
/// cel's row between the two would cut the picture away whole.
typedef CelLayerLine = ({int place, int index, String look});

/// Lowest first, as a cut lists its rows.
int byHeight(CelLayerLine a, CelLayerLine b) {
  final place = b.place.compareTo(a.place);
  if (place != 0) {
    return place;
  }
  final look = a.look.compareTo(b.look);
  return look != 0 ? look : a.index.compareTo(b.index);
}

/// [line] as what is named after it is — the same in every cut and every
/// save, so a picture is filed anew only where its own cel changed.
String spelledLine(CelLayerLine line) =>
    '-inner-${line.place}-${line.index}-${line.look}';

/// A row made of the layers inside the cels of the row [of]: those standing
/// in [line].
typedef RowOfCelLayers = ({LayerId of, CelLayerLine line, Layer row});

/// The rows an Anicel from before cels held layers reads in [cut] in their
/// place — the lowest first, each row's directly under it.
///
/// The top picture of a cel stands in the row itself where it is laid
/// plainly, and every other in a row below — a synced attach row, or beside
/// the row where that rides another. Kept by the cut: a save asks it of
/// every cut, and only a cut drawn on is another one.
List<RowOfCelLayers> rowsOfCelLayersIn(Cut cut) => _heldIn(cut).rows;

/// Every cel of [cut] holding layers of its own, with the row it is in —
/// kept as [rowsOfCelLayersIn] is.
List<(Layer row, Frame cel)> celsHoldingLayersIn(Cut cut) => _heldIn(cut).cels;

typedef _Held = ({List<RowOfCelLayers> rows, List<(Layer, Frame)> cels});

final Expando<_Held> _held = Expando('the layers inside a cut\'s cels');

_Held _heldIn(Cut cut) => _held[cut] ??= _heldNowIn(cut);

_Held _heldNowIn(Cut cut) {
  final cels = [
    for (final row in cut.layers)
      for (final cel in row.frames)
        if (_holdsLayers(cel)) (row, cel),
  ];
  if (cels.isEmpty) {
    return const (rows: [], cels: []);
  }
  final making = _MakingRows(cut);
  return (
    rows: [for (final row in cut.layers) ...making.madeOf(row)],
    cels: cels,
  );
}

bool _holdsLayers(Frame cel) => !cel.layers.isAsBorn;

/// How one picture of a cel is laid once it stands in no folder and no box:
/// theirs handed down to it, as an import hands down a folder's.
typedef _Look = ({
  double opacity,
  LayerBlendMode blendMode,
  bool isVisible,
  LayerColor? layerColor,
});

const _Look _plainly = (
  opacity: 1.0,
  blendMode: LayerBlendMode.normal,
  isVisible: true,
  layerColor: null,
);

/// [laying] with what lies [over] it: the strengths multiplied, shown where
/// both are, in its colour through the other's, and the outermost blend that
/// is one — a group laid normally, or passed through, leaves its members'
/// own.
_Look _laidUnder(_Look over, _Look laying) => (
  opacity: over.opacity * laying.opacity,
  blendMode: switch (over.blendMode) {
    LayerBlendMode.normal || LayerBlendMode.passThrough => laying.blendMode,
    final outer => outer,
  },
  isVisible: over.isVisible && laying.isVisible,
  layerColor: switch ((over.layerColor, laying.layerColor)) {
    (final outer?, final own?) => own.shownIn(outer),
    (final outer, final own) => outer ?? own,
  },
);

_Look _lookOf(CelLaying laying) => (
  opacity: laying.opacity,
  blendMode: laying.blendMode,
  isVisible: laying.isVisible,
  layerColor: _on(laying.layerColor),
);

LayerColor? _on(LayerColor? color) => color?.isOn ?? false ? color : null;

typedef _Picture = ({int number, _Look look});

/// The pictures of [layers], the lowest first, each with the ones clipped
/// onto it.
///
/// ⚠️What cannot be said is said LESS CLIPPED, never cut away: a layer
/// clipped onto a folder, one inside a clipped folder, and one with nothing
/// under it stand alone, uncut. And under a row that clips itself every one
/// of them clips as the row does ([_MakingRows._rowOf]).
List<List<_Picture>> _runsOf(CelLayers layers) {
  final runs = <List<_Picture>>[];
  void lay(List<CelLayerNode> nodes, _Look over) {
    var takesClipped = false;
    for (final node in nodes) {
      final look = _laidUnder(over, _lookOf(node.laying));
      switch (node) {
        case CelFolder(:final nodes):
          lay(nodes, look);
          takesClipped = false;
        case CelLayer(:final number):
          final picture = (number: number, look: look);
          final clips = node.laying.clipsToBelow;
          if (clips && takesClipped) {
            runs.last.add(picture);
          } else {
            runs.add([picture]);
            takesClipped = !clips;
          }
      }
    }
  }

  lay(layers.nodes, _lookOf(layers.laying));
  return runs;
}

/// The pictures of one line: how they are laid, and which of its layers each
/// cel shows in it.
typedef _Lined = ({_Look look, Map<FrameId, PictureId> shown});

/// [row]'s cels' pictures in lines, the lowest first — short of each that
/// stands in the row itself.
Map<CelLayerLine, _Lined> _linesOf(Layer row) {
  final lines = <CelLayerLine, _Lined>{};
  for (final cel in row.frames.where(_holdsLayers)) {
    final runs = _runsOf(cel.layers);
    for (final (place, run) in runs.reversed.indexed) {
      if (place == 0 && run.length == 1 && run.single.look == _plainly) {
        continue;
      }
      final look = [for (final picture in run) _spelledLook(picture.look)]
          .join('+');
      for (final (index, picture) in run.indexed) {
        lines
            .putIfAbsent(
              (place: place, index: index, look: look),
              () => (look: picture.look, shown: {}),
            )
            .shown[cel.id] = PictureId.at(
          cel.id,
          picture.number,
        );
      }
    }
  }
  return {
    for (final line in lines.keys.toList()..sort(byHeight)) line: lines[line]!,
  };
}

String _spelledLook(_Look look) => [
  '${look.opacity}.${look.blendMode.name}',
  if (!look.isVisible) 'off',
  if (look.layerColor case final color?)
    '${color.main.toRadixString(16)}.${color.sub.toRadixString(16)}',
].join('.');

/// [rowsOfCelLayersIn] on its way through [_cut].
final class _MakingRows {
  _MakingRows(this._cut);

  final Cut _cut;
  late final Set<String> _names = {for (final row in _cut.layers) row.name};
  late final Set<LayerId> _ids = {for (final row in _cut.layers) row.id};

  /// The rows made of [row]'s cels, the lowest first — named from the
  /// highest down, as the app would have named them attached one by one.
  List<RowOfCelLayers> madeOf(Layer row) => [
    for (final MapEntry(key: line, value: lined)
        in _linesOf(row).entries.toList().reversed)
      (of: row.id, line: line, row: _rowOf(row, line, lined)),
  ].reversed.toList();

  /// The name the app gives a row it attaches below [row]
  /// ([attachedLayerNameAmong]).
  String _nameUnder(Layer row) {
    final name = attachedLayerNameAmong(
      row.name,
      _names,
      AttachedPlacement.below,
    );
    _names.add(name);
    return name;
  }

  /// An id no row of the cut has: a row an older Anicel kept of these has
  /// this very one, once its file is saved as another.
  LayerId _idOf(Layer row, CelLayerLine line) {
    var id = LayerId('${row.id.value}${spelledLine(line)}');
    while (!_ids.add(id)) {
      id = LayerId('${id.value}~');
    }
    return id;
  }

  Layer _rowOf(Layer row, CelLayerLine line, _Lined lined) {
    final look = _laidUnder((
      opacity: row.opacity,
      blendMode: row.blendMode,
      isVisible: row.isVisible,
      layerColor: _on(row.layerColor),
    ), lined.look);
    final made = Layer(
      id: _idOf(row, line),
      name: _nameUnder(row),
      frames: const [],
      opacity: look.opacity,
      blendMode: look.blendMode,
      isVisible: look.isVisible,
      clipsToBelow: row.clipsToBelow || line.index > 0,
      matte: row.matte,
      layerColor: look.layerColor,
      // As the app bears an attach row: its base's kind and label, off the
      // sheet (`FoldersAndAttachments.addAttachedLayer`).
      kind: row.kind,
      mark: row.mark,
      onTimesheet: false,
      folderId: row.folderId,
      attachedToLayerId: row.attachedToLayerId ?? row.id,
      attachedPlacement: isAttachedLayer(row)
          ? row.attachedPlacement
          : AttachedPlacement.below,
    );
    return _ridingTheConte(_showing(made, row, lined.shown), row, line);
  }

  /// [made], under [row], where that rides the conte: one of its track's
  /// structure (F-343), with the row's own fx (I-99) — any other wears its
  /// base's.
  Layer _ridingTheConte(Layer made, Layer row, CelLayerLine line) =>
      isConteBase(row) || ridesTheConte(row, _cut.layers)
      ? made.copyWith(
          conteKey: ConteKey(
            '${row.conteKey?.value ?? ''}${spelledLine(line)}',
          ),
          transformTrack: row.transformTrack,
          transformEnabled: row.transformEnabled,
          transformBasis: row.transformBasis,
          effects: row.effects,
        )
      : made;
}

/// [made] with a cel for each picture [lined], shown where [row] shows the
/// cel it is of: by the row's own timing where it has one, else by the cels
/// of the row it goes by.
Layer _showing(Layer made, Layer row, Map<FrameId, PictureId> lined) {
  final free = isAttachedLayer(row) && !isSyncedAttachedLayer(row);
  final shown = {
    for (final MapEntry(key: cel, value: picture) in lined.entries)
      cel: celOfLayer(picture),
    // A row with its own timing shows an empty cel where the line has none:
    // a conte row left with a gap there would draw its neighbour out.
    if (free)
      for (final cel in row.frames)
        if (!lined.containsKey(cel.id))
          cel.id: attachedMirrorCelId(made.id, cel.id),
  };
  return made.copyWith(
    frames: [for (final cel in shown.values) Frame(id: cel, duration: 1)],
    timeline: free ? _timedAs(row, shown) : const {},
    attachedMode: free ? AttachedMode.free : AttachedMode.synced,
    baseFrameLinks: free
        ? const {}
        : isAttachedLayer(row)
        ? {
            for (final MapEntry(key: base, value: cel)
                in row.baseFrameLinks.entries)
              base: ?shown[cel],
          }
        : shown,
  );
}

/// [row]'s blocks on the cels [shown] in their place — the timing alone:
/// what is written on a block stays on the row's own.
Map<int, TimelineExposure> _timedAs(Layer row, Map<FrameId, FrameId> shown) => {
  for (final MapEntry(key: at, value: block) in row.timeline.entries)
    at: switch (shown[block.frameId]) {
      final cel? => block
          .copyWith(
            markers: const {},
            memo: () => null,
            instruction: () => null,
          )
          .withFramesRenamed(cel, const {}),
      null => block,
    },
};
