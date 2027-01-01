import 'package:flutter/foundation.dart' show ValueNotifier;

import '../../models/bitmap_surface.dart';
import '../../models/brush_frame_key.dart';
import '../../models/cel_layers.dart';
import '../../models/cel_layers_edited.dart';
import '../../models/cel_pictures.dart' show rowWithLayersHung;
import '../../models/cut.dart';
import '../../models/frame.dart';
import '../../models/frame_id.dart';
import '../../models/layer.dart';
import '../../models/layer_id.dart';
import '../../models/timeline_row_address.dart'
    show CelNodeHeld, CelNodeRowAddress;
import '../../services/import/raster_cel_import.dart' show bakeCelSurface;
import '../../services/project_lookup.dart'
    show CelOnRow, requireLayerAnywhere;
import '../timeline/timeline_cell_exposure_state.dart' show timelineOwnCelAt;
import '../timeline/timeline_drag_preview.dart';
import 'render_caches.dart';
import 'session_roles.dart';

/// What a hand makes of a cel's layers, and the layer it is left on where it
/// is handed on ([StandingCelLayers.hangingStepOf]).
typedef CelLayersMade = ({CelLayers layers, int? stoodOn});

/// What a merge down makes of a cel's layers: them with the one the two
/// became, the [pair] whose picture together is its, and its number.
typedef MergedDown = ({CelLayers layers, CelLayers pair, int number});

/// WHAT A HAND DOES TO THE LAYERS INSIDE A CEL (유저 2026-12-29, card
/// a-cel-holds-layers-of-its-own): one is stood on, added, copied, taken
/// out, put in order and in folders, laid and named.
///
/// Each is one undo step, and the cel's wherever it is shown — a linked
/// cut's too, by the one step that hangs other layers in a cel
/// ([StandingCelLayers.hangingStepOf]).
class CelLayerVerbs {
  CelLayerVerbs({
    required ProjectAccess project,
    required ChangeSink changes,
    required RenderCaches renderCaches,
    required ValueNotifier<TimelineDragPreview?> dragPreview,
    required bool Function() strokeInFlight,
  }) : _project = project,
       _changes = changes,
       _renderCaches = renderCaches,
       _dragPreview = dragPreview,
       _strokeInFlight = strokeInFlight;

  final ProjectAccess _project;
  final ChangeSink _changes;
  final RenderCaches _renderCaches;
  final ValueNotifier<TimelineDragPreview?> _dragPreview;
  final bool Function() _strokeInFlight;

  /// Stands on the layer [number] of [row]'s [cel] and says so — a hand's door. One
  /// only picked ([StandingCelLayers.pick]) told nobody.
  ///
  /// Under the pen it stays where it is (`EditorSessionManager.standOnRow`):
  /// F-761's key pressed in a stroke threw the stroke away.
  void standOn(LayerId row, FrameId cel, int number) {
    if (_strokeInFlight()) {
      return;
    }
    _project.standingCelLayers.pick(row, cel, number);
    _changes.notifyChanged();
  }

  /// A new layer over the one stood on in [cel] of [row], stood on.
  void add(LayerId row, FrameId cel) {
    if (_celOf(row, cel) case final held?) {
      final number = held.nextLayerNumber();
      final layers = _withOverTheStood(row, held, CelLayer(number: number));
      _write(
        (row: row, cel: cel),
        layers,
        'Add inner layer',
        stoodOn: number,
      );
    }
  }

  /// An empty folder over the layer stood on in [cel] of [row], laid by
  /// [laying]; the hand stays on the layer — 🗣️F-765 (유저 2027-01-01): 「누른
  /// 폴더는 아무것도 안하는게 기존 규칙에 맞지않나?」, none is stood on.
  void addFolder(LayerId row, FrameId cel, {required CelLaying laying}) {
    if (_celOf(row, cel) case final held?) {
      _write(
        (row: row, cel: cel),
        _withOverTheStood(
          row,
          held,
          CelFolder(nodes: const [], laying: laying),
        ),
        'Add inner folder',
      );
    }
  }

  CelLayers _withOverTheStood(LayerId row, Frame cel, CelLayerNode made) =>
      cel.layers.withOver(
        cel.layers.placeOf(_project.standingCelLayers.numberIn(row, cel))!,
        made,
      );

  /// What each of [helds] holds once more over it, pictures and all, and the
  /// topmost copy in a cel stood on. [nameOf] names a copy.
  void duplicate(
    Iterable<CelNodeHeld> helds, {
    required String? Function(CelLayerNode node) nameOf,
  }) {
    final cut = _project.activeCutOrNull;
    if (cut == null) {
      return;
    }
    _editEach(helds, 'Duplicate inner layer', (row, cel, taken) {
      var layers = cel.layers;
      int? top;
      // From the top: a copy over one moves none that stands under it.
      for (final place in taken.reversed) {
        final twice = layers.duplicated(
          place,
          numbered: cel.nextLayerNumber,
          nameOf: nameOf,
        );
        final here = (row: row, cel: cel.id);
        _copyPictures(cut, twice.copyOf, from: here, to: here);
        top ??= twice.copyOf.keys.lastOrNull;
        layers = twice.layers;
      }
      return (layers: layers, stoodOn: top);
    });
  }

  /// The pictures of the cel [from] under the numbers [copyOf] gives, kept
  /// in the cel [to] under those it gives them by.
  void _copyPictures(
    Cut cut,
    Map<int, int> copyOf, {
    required ({LayerId row, FrameId cel}) from,
    required ({LayerId row, FrameId cel}) to,
  }) {
    for (final MapEntry(key: copy, value: number) in copyOf.entries) {
      _renderCaches.brushFrameStore.copyCel(
        _keyOf(cut, from.row, from.cel, number),
        _keyOf(cut, to.row, to.cel, copy),
        canvasSize: cut.canvasSize,
      ).forGood();
    }
  }

  /// Whether any of what [helds] hold can be taken out: a cel keeps a layer.
  bool deletes(Iterable<CelNodeHeld> helds) => _byCel(helds).any(
    (of) => _celOf(of.row, of.cel)?.layers.without(of.taken) != null,
  );

  /// What each of [helds] holds taken out of its cel, and the one that stood
  /// under the one stood on stood on — the lowest where none did. A picture
  /// stays under its number for the undo to find.
  void delete(Iterable<CelNodeHeld> helds) =>
      _editEach(helds, 'Delete inner layer', (row, cel, taken) {
        final left = cel.layers.without(taken);
        if (left == null) {
          return (layers: cel.layers, stoodOn: null);
        }
        return (layers: left, stoodOn: _stoodOnIn(row, cel, left));
      });

  /// The layer the hand is left on in [row]'s [cel] once [left] is what stays of it:
  /// the one stood on, or the one that stood under it, or the lowest.
  int _stoodOnIn(LayerId row, Frame cel, CelLayers left) {
    final stood = _project.standingCelLayers.numberIn(row, cel);
    final before = [for (final layer in cel.layers.layers) layer.number];
    final under = before
        .take(before.indexOf(stood) + 1)
        .where((number) => left.placeOf(number) != null);
    return under.lastOrNull ?? left.layers.first.number;
  }

  /// Whether [held] stands on something to be made one with.
  bool mergesDown(CelNodeHeld held) =>
      _celOf(held.row, held.cel)?.layers.mergesDown(held.at) ?? false;

  /// What merging [held] down makes of its cel, and the number of the one
  /// layer ([CelLayersEdited.mergedDown]) — null where it stands on nothing.
  MergedDown? mergeDownOf(CelNodeHeld held) {
    final cel = _celOf(held.row, held.cel);
    if (cel == null || !cel.layers.mergesDown(held.at)) {
      return null;
    }
    final number = cel.nextLayerNumber();
    final (:layers, :pair) = cel.layers.mergedDown(held.at, number: number)!;
    return (layers: layers, pair: pair, number: number);
  }

  /// [merged] landed on [held]'s cel in one step, [picture] what its pair
  /// showed, stood on.
  void landMergeDown(
    CelNodeHeld held,
    MergedDown merged,
    BitmapSurface picture,
  ) {
    final cut = _project.activeCutOrNull;
    if (cut == null) {
      return;
    }
    bakeCelSurface(
      _renderCaches.brushFrameStore,
      _keyOf(cut, held.row, held.cel, merged.number),
      picture,
    );
    _write(
      (row: held.row, cel: held.cel),
      merged.layers,
      'Merge inner layer down',
      stoodOn: merged.number,
    );
  }

  /// What [helds], all of one cel, hold standing at [to] instead, a place of
  /// the cel without them.
  void move(Iterable<CelNodeHeld> helds, CelNodePlace to) => _editEach(
    helds,
    'Move inner layer',
    (_, cel, taken) => (layers: cel.layers.moved(taken, to), stoodOn: null),
  );

  /// Whether [helds] carried to [to] stay in the cel they are in.
  bool staysInItsCel(Iterable<CelNodeHeld> helds, CelNodeHeld to) =>
      helds.every((held) => _project.celOf(held) == _project.celOf(to));

  /// What [helds], all of one cel, hold standing at [to]: a gap of that cel
  /// without them ([move]), or one of another cel — of whichever row — whose
  /// layers they are from then on, their pictures with them, in one step.
  ///
  /// 🗣️F-766 (유저 2027-01-01): 「가능했으면 하는데」. A picture goes as
  /// [duplicate]'s copy does and is left as [delete] leaves one: under its
  /// number in the cel it was of, for the undo to find. It keeps its place
  /// on the cel, as a block carried to another row does.
  ///
  /// [nameOf] says what each was called, which it is called from then on: one
  /// with no name is called by its number in a cel, and is under another in
  /// the other's (검증/서피스 2027-01-02: 「レイヤー 2」 stood there as
  /// 「レイヤー 4」, and as 「レイヤー 6」 undone and carried again).
  ///
  /// What landed in another cel, where it stands there; nothing of what stayed
  /// in its own.
  List<CelNodeHeld> carry(
    Iterable<CelNodeHeld> helds,
    CelNodeHeld to, {
    required String? Function(CelLayerNode node) nameOf,
  }) {
    if (staysInItsCel(helds, to)) {
      move(helds, to.at);
      return const [];
    }
    final cut = _project.activeCutOrNull;
    if (cut == null) {
      return const [];
    }
    const step = 'Move inner layer to another cel';
    final into = (row: to.row, cel: to.cel);
    var landed = 0;
    _editEach(helds, step, (row, cel, taken) {
      final target = _celOf(into.row, into.cel);
      final held = [for (final place in taken) ?cel.layers.nodeAt(place)];
      if (target == null || held.isEmpty) {
        return (layers: cel.layers, stoodOn: null);
      }
      final (:layers, :copyOf) = target.layers.takingIn(
        held,
        to.at,
        numbered: target.nextLayerNumber,
        nameOf: nameOf,
      );
      _copyPictures(cut, copyOf, from: (row: row, cel: cel.id), to: into);
      _write(into, layers, step, stoodOn: copyOf.keys.lastOrNull);
      landed += held.length;
      final left = cel.layers.leftBy(taken, numbered: cel.nextLayerNumber);
      return (layers: left, stoodOn: _stoodOnIn(row, cel, left));
    });
    // What each cel brought went in at the one gap, one run of them.
    final [...inside, first] = to.at;
    return [
      for (var place = first; place < first + landed; place += 1)
        (row: to.row, cel: to.cel, at: [...inside, place]),
    ];
  }

  /// [helds] laid as [laid] has it of how each is laid now: its eye,
  /// strength, blend, clip or colour — the cel's own where one is at no
  /// place in it.
  void lay(
    Iterable<CelNodeHeld> helds,
    CelLaying Function(CelLaying now) laid,
  ) {
    if (_dragPreview.value is LaneEditPreview) {
      _dragPreview.value = null;
    }
    _project.historyManager.runAsOneStep('Lay inner layer', () {
      for (final MapEntry(key: row, value: ofRow) in _byRow(helds).entries) {
        writeRow(row, _laidIn(_rowOf(row), ofRow, laid), 'Lay inner layer');
      }
    });
    _changes.notifyChanged();
  }

  /// [helds] shown laid as [lay] would leave them, nothing written: a bar the
  /// hand is still on, let go by the [lay] its release makes. A preview is of
  /// one row — the first's.
  void showLaid(
    Iterable<CelNodeHeld> helds,
    CelLaying Function(CelLaying now) laid,
  ) {
    if (_byRow(helds).entries.firstOrNull case final first?) {
      _dragPreview.value = LaneEditPreview.row(
        row: rowWithLayersHung(
          _rowOf(first.key),
          _laidIn(_rowOf(first.key), first.value, laid),
        ),
      );
    }
  }

  Map<LayerId, List<CelNodeHeld>> _byRow(Iterable<CelNodeHeld> helds) {
    final byRow = <LayerId, List<CelNodeHeld>>{};
    for (final held in _eachOnce(helds)) {
      (byRow[held.row] ??= []).add(held);
    }
    return byRow;
  }

  /// The cels of [row] that [helds], all of it, are in, laid by [laid].
  static Map<FrameId, CelLayers> _laidIn(
    Layer row,
    List<CelNodeHeld> helds,
    CelLaying Function(CelLaying now) laid,
  ) {
    final made = <FrameId, CelLayers>{};
    for (final (row: _, :cel, :at) in helds) {
      final layers = made[cel] ?? row.frameById(cel)?.layers;
      if (layers == null) {
        continue;
      }
      made[cel] = switch ((at, layers.nodeAt(at))) {
        // A cel clips to nothing: no line of one has the switch, and one
        // pressed on a layer in it with the cel in the same hand left it on
        // in the cel, unseen (상담 2027-01-01, F-759).
        ([], _) => layers.laidBy(
          laid(layers.laying).withClip(clips: layers.laying.clipsToBelow),
        ),
        (_, final node?) => layers.relaid(at, laid(node.laying)),
        (_, null) => layers,
      };
    }
    return made;
  }

  /// The folder [held] shut or open.
  void turn(CelNodeHeld held, {required bool collapsed}) => _edit(
    held,
    collapsed ? 'Shut inner folder' : 'Open inner folder',
    (layers) => layers.turned(held.at, collapsed: collapsed),
  );

  /// [helds] named [name], by their numbers where that is empty.
  void rename(Iterable<CelNodeHeld> helds, String name) {
    final trimmed = name.trim();
    final each = _eachOnce(helds);
    _editEach(
      helds,
      'Rename inner layer',
      (row, cel, _) => (
        layers: each
            .where(
              (held) =>
                  held.row == row && held.cel == cel.id && held.at.isNotEmpty,
            )
            .fold(
              cel.layers,
              (layers, held) =>
                  layers.renamed(held.at, trimmed.isEmpty ? null : trimmed),
            ),
        stoodOn: null,
      ),
    );
  }

  /// What [helds] hold of a cel in one folder there.
  void folder(Iterable<CelNodeHeld> helds, {required CelLaying laying}) =>
      _editEach(
        helds,
        'Put inner layer in a folder',
        (_, cel, taken) => (
          layers: cel.layers.foldered(taken, name: null, laying: laying),
          stoodOn: null,
        ),
      );

  /// The folder [held] gone, what it held in its place.
  void unfolder(CelNodeHeld held) => _edit(
    held,
    'Dissolve inner folder',
    (layers) => layers.unfoldered(held.at),
  );

  void _edit(
    CelNodeHeld held,
    String description,
    CelLayers Function(CelLayers layers) edited,
  ) {
    final cel = _celOf(held.row, held.cel);
    if (cel != null) {
      _write(
        (row: held.row, cel: held.cel),
        edited(cel.layers),
        description,
      );
    }
  }

  /// [helds], each once: what two rows of the cut show of a cel they share
  /// ([CelPictureKeys.celOf]) is one thing, and a second hand on it is on what
  /// the first made of it — another layer, where one was taken out (F-759,
  /// 상담 2027-01-01).
  List<CelNodeHeld> _eachOnce(Iterable<CelNodeHeld> helds) {
    final rowOf = <CelOnRow, LayerId>{};
    return {
      for (final held in helds)
        CelNodeRowAddress((
          row: rowOf[_project.celOf(held)] ??= held.row,
          cel: held.cel,
          at: held.at,
        )),
    }.map((it) => it.held).toList();
  }

  /// Each cel [helds] are in, with what is held IN it as a hand takes it all
  /// at once ([celPlacesTaken]): nothing of one held itself.
  List<({LayerId row, FrameId cel, List<CelNodePlace> taken})> _byCel(
    Iterable<CelNodeHeld> helds,
  ) {
    final byCel = <({LayerId row, FrameId cel}), List<CelNodePlace>>{};
    for (final (:row, :cel, :at) in _eachOnce(helds)) {
      if (at.isNotEmpty) {
        (byCel[(row: row, cel: cel)] ??= []).add(at);
      }
    }
    return [
      for (final MapEntry(key: (:row, :cel), value: places) in byCel.entries)
        (row: row, cel: cel, taken: celPlacesTaken(places)),
    ];
  }

  /// Each cel [helds] are in as [edited] makes it, in one step.
  void _editEach(
    Iterable<CelNodeHeld> helds,
    String description,
    CelLayersMade Function(LayerId row, Frame cel, List<CelNodePlace> taken)
    edited,
  ) => _project.historyManager.runAsOneStep(description, () {
    for (final (:row, :cel, :taken) in _byCel(helds)) {
      if (_celOf(row, cel) case final held?) {
        final (:layers, :stoodOn) = edited(row, held, taken);
        _write((row: row, cel: cel), layers, description, stoodOn: stoodOn);
      }
    }
  });

  Frame? _celOf(LayerId row, FrameId cel) => _rowOf(row).frameById(cel);

  BrushFrameKey _keyOf(Cut cut, LayerId row, FrameId cel, int number) =>
      _project.brushFrameKeyForCut(cut, row, PictureId.at(cel, number));

  Layer _rowOf(LayerId row) =>
      requireLayerAnywhere(_project.repository.requireProject(), row);

  /// [stoodOn] is the layer the hand is left on, where it is handed on.
  void _write(
    ({LayerId row, FrameId cel}) of,
    CelLayers layers,
    String description, {
    int? stoodOn,
  }) {
    if (writeRow(
      of.row,
      {of.cel: layers},
      description,
      handedOn: {of.cel: ?stoodOn},
    )) {
      _changes.notifyChanged();
    }
  }

  /// [held], asked again once its row's file is taken apart into drawings:
  /// a movie's one cel becomes one a picture of it, and the hand is then on
  /// the layer drawn in the one that stands where [held] was seen — under
  /// the playhead at [here], or where it is first shown.
  CelNodeHeld? Function() heldPastItsFile(
    CelNodeHeld held, {
    required int here,
  }) {
    final before = _rowOf(held.row);
    final seenAt = timelineOwnCelAt(before, here)?.id == held.cel
        ? here
        : before.timeline.entries
              .where((block) => block.value.frameId == held.cel)
              .firstOrNull
              ?.key;
    return () {
      final row = _rowOf(held.row);
      if (row.frameById(held.cel) != null || seenAt == null) {
        return held;
      }
      return switch (timelineOwnCelAt(row, seenAt)) {
        final cel? => (row: row.id, cel: cel.id, at: const [0]),
        null => null,
      };
    };
  }

  /// [row]'s cels holding what [layers] gives each, one undo step of them
  /// all — whether anything changed — and the hand where [handedOn] leaves
  /// it in them ([StandingCelLayers.hangingStepOf]). Nobody is told: a caller
  /// that writes several rows says so once.
  bool writeRow(
    LayerId row,
    Map<FrameId, CelLayers> layers,
    String description, {
    Map<FrameId, int?> handedOn = const {},
  }) {
    final step = _project.standingCelLayers.hangingStepOf(
      _project.repository,
      _rowOf(row),
      layers,
      handedOn: handedOn,
    );
    if (step == null) {
      return false;
    }
    _project.historyManager.runAsOneStep(
      description,
      () => _project.historyManager.execute(step),
    );
    return true;
  }
}
