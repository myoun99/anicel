import 'package:flutter/foundation.dart' show ValueNotifier;

import '../../models/bitmap_surface.dart';
import '../../models/brush_frame_key.dart';
import '../../models/cel_layers.dart';
import '../../models/cel_layers_edited.dart';
import '../../models/cut.dart';
import '../../models/frame.dart';
import '../../models/frame_id.dart';
import '../../models/layer.dart';
import '../../models/layer_id.dart';
import '../../services/import/raster_cel_import.dart' show bakeCelSurface;
import '../../services/commands/update_layer_timeline_command.dart';
import '../../services/project_lookup.dart' show requireLayerAnywhere;
import '../timeline/timeline_cell_exposure_state.dart' show timelineOwnCelAt;
import '../timeline/timeline_drag_preview.dart';
import 'render_caches.dart';
import 'session_roles.dart';

/// A cel's node a hand is on: its row, the cel, and where in the cel it
/// stands.
typedef CelNodeHeld = ({LayerId row, FrameId cel, CelNodePlace at});

/// What a merge down makes of a cel's layers: them with the one the two
/// became, the [pair] whose picture together is its, and its number.
typedef MergedDown = ({CelLayers layers, CelLayers pair, int number});

/// WHAT A HAND DOES TO THE LAYERS INSIDE A CEL (유저 2026-12-29, card
/// a-cel-holds-layers-of-its-own): one is stood on, added, copied, taken
/// out, put in order and in folders, laid and named.
///
/// Each is one undo step, and the cel's wherever it is shown — a linked
/// cut's too, by the funnel every change of a row's cels goes through
/// ([UpdateLayerTimelineCommand]).
class CelLayerVerbs {
  CelLayerVerbs({
    required ProjectAccess project,
    required ChangeSink changes,
    required RenderCaches renderCaches,
    required ValueNotifier<TimelineDragPreview?> dragPreview,
  }) : _project = project,
       _changes = changes,
       _renderCaches = renderCaches,
       _dragPreview = dragPreview;

  final ProjectAccess _project;
  final ChangeSink _changes;
  final RenderCaches _renderCaches;
  final ValueNotifier<TimelineDragPreview?> _dragPreview;

  /// Stands on the layer [number] of [cel] and says so — a hand's door. One
  /// only picked ([StandingCelLayers.pick]) told nobody.
  void standOn(FrameId cel, int number) {
    _project.standingCelLayers.pick(cel, number);
    _changes.notifyChanged();
  }

  /// A new layer over the one stood on in [cel] of [row], stood on.
  void add(LayerId row, FrameId cel) {
    final held = _celOf(row, cel);
    if (held == null) {
      return;
    }
    final over = held.layers.placeOf(
      _project.standingCelLayers.numberIn(held),
    );
    if (over == null) {
      return;
    }
    final number = held.nextLayerNumber();
    _write(
      (row: row, cel: cel),
      held.layers.withLayerOver(over, number: number),
      'Add inner layer',
      stoodOn: number,
    );
  }

  /// What [held] holds once more over it, pictures and all, its topmost
  /// layer stood on. [nameOf] names the copy.
  void duplicate(
    CelNodeHeld held, {
    required String? Function(CelLayerNode node) nameOf,
  }) {
    final cel = _celOf(held.row, held.cel);
    final cut = _project.activeCutOrNull;
    if (cel == null || cut == null || cel.layers.nodeAt(held.at) == null) {
      return;
    }
    final (:layers, :copyOf) = cel.layers.duplicated(
      held.at,
      numbered: cel.nextLayerNumber,
      nameOf: nameOf,
    );
    for (final MapEntry(key: copy, value: from) in copyOf.entries) {
      _renderCaches.brushFrameStore.copyCel(
        _keyOf(cut, held, from),
        _keyOf(cut, held, copy),
        canvasSize: cut.canvasSize,
      ).forGood();
    }
    _write(
      (row: held.row, cel: held.cel),
      layers,
      'Duplicate inner layer',
      stoodOn: copyOf.keys.lastOrNull,
    );
  }

  /// Whether what [held] holds can be taken out: the cel keeps a layer.
  bool deletes(CelNodeHeld held) =>
      _celOf(held.row, held.cel)?.layers.without(held.at) != null;

  /// [held] taken out of its cel, and the one that stood under it stood on —
  /// the lowest where none did. Its picture stays under its number for the
  /// undo to find.
  void delete(CelNodeHeld held) {
    final cel = _celOf(held.row, held.cel);
    final left = cel?.layers.without(held.at);
    if (cel == null || left == null) {
      return;
    }
    final stood = _project.standingCelLayers.numberIn(cel);
    final before = [for (final layer in cel.layers.layers) layer.number];
    final under = before
        .take(before.indexOf(stood) + 1)
        .where((number) => left.placeOf(number) != null);
    _write(
      (row: held.row, cel: held.cel),
      left,
      'Delete inner layer',
      stoodOn: under.lastOrNull ?? left.layers.first.number,
    );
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
      _keyOf(cut, held, merged.number),
      picture,
    );
    _write(
      (row: held.row, cel: held.cel),
      merged.layers,
      'Merge inner layer down',
      stoodOn: merged.number,
    );
  }

  /// [held] standing at [to] instead, a place of the cel without it.
  void move(CelNodeHeld held, CelNodePlace to) => _edit(
    held,
    'Move inner layer',
    (layers) => layers.moved(held.at, to),
  );

  /// [held] laid as [laid] has it of how it is laid now: its eye, strength,
  /// blend, clip or colour — the cel's own where [held] is at no place in
  /// it.
  void lay(CelNodeHeld held, CelLaying Function(CelLaying now) laid) {
    if (_dragPreview.value is LaneEditPreview) {
      _dragPreview.value = null;
    }
    _edit(held, 'Lay inner layer', (layers) => _laidIn(layers, held, laid));
  }

  /// [held] shown laid as [lay] would leave it, nothing written: a bar the
  /// hand is still on, let go by the [lay] its release makes.
  void showLaid(CelNodeHeld held, CelLaying Function(CelLaying now) laid) {
    final row = _rowOf(held.row);
    final cel = row.frameById(held.cel);
    if (cel != null) {
      _dragPreview.value = LaneEditPreview.row(
        row: _rowHolding(row, {held.cel: _laidIn(cel.layers, held, laid)}),
      );
    }
  }

  static CelLayers _laidIn(
    CelLayers layers,
    CelNodeHeld held,
    CelLaying Function(CelLaying now) laid,
  ) => switch (held.at) {
    [] => layers.laidBy(laid(layers.laying)),
    final at => switch (layers.nodeAt(at)) {
      final node? => layers.relaid(at, laid(node.laying)),
      null => layers,
    },
  };

  /// The folder [held] shut or open.
  void turn(CelNodeHeld held, {required bool collapsed}) => _edit(
    held,
    collapsed ? 'Shut inner folder' : 'Open inner folder',
    (layers) => layers.turned(held.at, collapsed: collapsed),
  );

  /// [held] named [name], by its number where that is empty.
  void rename(CelNodeHeld held, String name) {
    final trimmed = name.trim();
    _edit(
      held,
      'Rename inner layer',
      (layers) => layers.renamed(held.at, trimmed.isEmpty ? null : trimmed),
    );
  }

  /// [held] in a folder of its own.
  void folder(CelNodeHeld held, {required CelLaying laying}) => _edit(
    held,
    'Put inner layer in a folder',
    (layers) => layers.foldered(held.at, name: null, laying: laying),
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

  Frame? _celOf(LayerId row, FrameId cel) => _rowOf(row).frameById(cel);

  BrushFrameKey _keyOf(Cut cut, CelNodeHeld held, int number) => _project
      .brushFrameKeyForCut(cut, held.row, PictureId.at(held.cel, number));

  static Layer _rowHolding(Layer row, Map<FrameId, CelLayers> layers) =>
      row.copyWith(
        frames: [
          for (final frame in row.frames)
            if (layers.containsKey(frame.id))
              frame.copyWith(layers: layers[frame.id])
            else
              frame,
        ],
      );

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
  /// it in them ([StandingCelLayers.stepOf]). Nobody is told: a caller that
  /// writes several rows says so once.
  bool writeRow(
    LayerId row,
    Map<FrameId, CelLayers> layers,
    String description, {
    Map<FrameId, int?> handedOn = const {},
  }) {
    final before = _rowOf(row);
    final changed = {
      for (final MapEntry(key: cel, value: now) in layers.entries)
        if (before.frameById(cel) case final held? when held.layers != now)
          cel: now,
    };
    if (changed.isEmpty) {
      return false;
    }
    _project.historyManager.runAsOneStep(
      description,
      () => _project.historyManager
        ..execute(
          _project.standingCelLayers.stepOf(changed.keys, handedOn: handedOn),
        )
        ..execute(
          UpdateLayerTimelineCommand(
            repository: _project.repository,
            before: before,
            after: _rowHolding(before, changed),
          ),
        ),
    );
    return true;
  }
}
