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
import '../timeline/timeline_drag_preview.dart';
import 'render_caches.dart';
import 'session_roles.dart';

/// A cel's node a hand is on: its row, the cel, and where in the cel it
/// stands.
typedef CelNodeHeld = ({LayerId row, FrameId cel, CelNodePlace at});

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
    final layers = held.layers.withLayerOver(over);
    _project.standingCelLayers.pick(cel, layers.made);
    _write(row, cel, layers, 'Add inner layer');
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
    final (:layers, :copyOf) = cel.layers.duplicated(held.at, nameOf: nameOf);
    for (final MapEntry(key: copy, value: from) in copyOf.entries) {
      _renderCaches.brushFrameStore.copyCel(
        _keyOf(cut, held, from),
        _keyOf(cut, held, copy),
        canvasSize: cut.canvasSize,
      ).forGood();
    }
    if (copyOf.isNotEmpty) {
      _project.standingCelLayers.pick(held.cel, copyOf.keys.last);
    }
    _write(held.row, held.cel, layers, 'Duplicate inner layer');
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
    if (left.placeOf(stood) == null) {
      final before = [for (final layer in cel.layers.layers) layer.number];
      final under = before
          .take(before.indexOf(stood))
          .where((number) => left.placeOf(number) != null);
      _project.standingCelLayers.pick(
        held.cel,
        under.lastOrNull ?? left.layers.first.number,
      );
    }
    _write(held.row, held.cel, left, 'Delete inner layer');
  }

  /// What merging [held] down makes of its cel ([CelLayersEdited.mergedDown])
  /// — null where nothing stands under it.
  ({CelLayers layers, CelLayers pair})? mergeDownOf(CelNodeHeld held) =>
      _celOf(held.row, held.cel)?.layers.mergedDown(held.at);

  /// [merged] landed on [held]'s cel in one step, [picture] what its pair
  /// showed, stood on.
  void landMergeDown(
    CelNodeHeld held,
    ({CelLayers layers, CelLayers pair}) merged,
    BitmapSurface picture,
  ) {
    final cut = _project.activeCutOrNull;
    if (cut == null) {
      return;
    }
    final one = merged.layers.made;
    bakeCelSurface(
      _renderCaches.brushFrameStore,
      _keyOf(cut, held, one),
      picture,
    );
    _project.standingCelLayers.pick(held.cel, one);
    _write(held.row, held.cel, merged.layers, 'Merge inner layer down');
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
        row: _rowHolding(row, held.cel, _laidIn(cel.layers, held, laid)),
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
      _write(held.row, held.cel, edited(cel.layers), description);
    }
  }

  /// [cel] of [row], its next layer numbered past every picture held in it
  /// ([BrushFrameStore.lastNumberHeld]): a step undone takes its layer back
  /// and leaves its picture under the number for the redo, and a cel that
  /// took another's layers by a link leaves its own there for the undo.
  ///
  /// ↩️The numbers given here were remembered beside the cel, by this run
  /// alone: opened again and linked again, a cel's next layer was made over
  /// the picture of one the undo was to bring back (상담 2026-12-31).
  Frame? _celOf(LayerId row, FrameId cel) {
    final held = _rowOf(row).frameById(cel);
    final cut = _project.activeCutOrNull;
    return held == null || cut == null
        ? held
        : held.copyWith(
            layers: held.layers.madePast(
              _renderCaches.brushFrameStore.lastNumberHeld(
                _project.brushFrameKeyForCut(cut, row, PictureId.first(cel)),
              ),
            ),
          );
  }

  BrushFrameKey _keyOf(Cut cut, CelNodeHeld held, int number) => _project
      .brushFrameKeyForCut(cut, held.row, PictureId.at(held.cel, number));

  static Layer _rowHolding(Layer row, FrameId cel, CelLayers layers) =>
      row.copyWith(
        frames: [
          for (final frame in row.frames)
            if (frame.id == cel) frame.copyWith(layers: layers) else frame,
        ],
      );

  Layer _rowOf(LayerId row) =>
      requireLayerAnywhere(_project.repository.requireProject(), row);

  void _write(LayerId row, FrameId cel, CelLayers layers, String description) {
    final before = _rowOf(row);
    // Nothing but the number its next layer would take is no edit.
    if (before.frameById(cel)?.layers.madePast(layers.made) == layers) {
      return;
    }
    _project.historyManager.runAsOneStep(
      description,
      () => _project.historyManager.execute(
        UpdateLayerTimelineCommand(
          repository: _project.repository,
          before: before,
          after: _rowHolding(before, cel, layers),
        ),
      ),
    );
    _changes.notifyChanged();
  }
}
