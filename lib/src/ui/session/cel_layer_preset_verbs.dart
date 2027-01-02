import '../../models/attached_layer_resolve.dart' show attachedRowAsShown;
import '../../models/cel_layer_preset.dart';
import '../../models/cel_layers.dart';
import '../../models/cel_layers_from_a_preset.dart';
import '../../models/cut.dart';
import '../../models/frame.dart';
import '../../models/frame_id.dart';
import '../../models/layer.dart';
import '../../models/layer_id.dart';
import '../../services/project_lookup.dart'
    show cutHoldingTheWriteOf, requireLayerAnywhere;
import 'active_cut_controllers.dart';
import 'cel_layer_verbs.dart';
import 'cell_instances.dart';
import 'render_caches.dart';
import 'session_roles.dart';

/// A row's frames, in that row's own keys.
typedef _Span = ({int start, int endExclusive});

/// A PRESET OF INNER LAYERS PUT ON THE CELS A HAND NAMES (🗣️유저
/// 2026-12-30, card a-cel-holds-layers-of-its-own-Q9: 「여러 프레임
/// 선택해서 생성하는등 선택범위 동작도 최대한 지원하고」): every cel the band
/// covers, or the one stood on where there is none — by one road, the cell
/// stood on being a band of one frame.
///
/// A cell with no cel gets one first, the ＋'s own ([CellInstances
/// .blankCelsFor]) — 🗣️유저 2026-12-31: 「셀까지 만든다」 — and the whole
/// press is one undo step.
class CelLayerPresetVerbs {
  CelLayerPresetVerbs({
    required ProjectAccess project,
    required SelectionAccess selection,
    required ChangeSink changes,
    required ActiveCutControllers controllers,
    required RenderCaches renderCaches,
    required CellInstances instances,
    required CelLayerVerbs layers,
  }) : _project = project,
       _selection = selection,
       _changes = changes,
       _controllers = controllers,
       _renderCaches = renderCaches,
       _instances = instances,
       _layers = layers;

  final ProjectAccess _project;
  final SelectionAccess _selection;
  final ChangeSink _changes;
  final ActiveCutControllers _controllers;
  final RenderCaches _renderCaches;
  final CellInstances _instances;
  final CelLayerVerbs _layers;

  /// Whether a press reaches a cel, or a cell one can be made in.
  bool get canPutOn => _reached().entries.any(
    (row) =>
        _celsIn(_rowOf(row.key), row.value).isNotEmpty ||
        _instances.blankCelsFor(_rowOf(row.key), row.value).isNotEmpty,
  );

  /// [preset]'s layers in every cel the press reaches, each with those it
  /// does not have yet ([CelLayersFromAPreset.withThoseOf]). [nameOf] is
  /// what a layer reads as.
  void putOn(
    CelLayerPreset preset, {
    required String Function(CelLayerNode node) nameOf,
  }) {
    const description = 'Put an inner layer preset on';
    final rows = _reached();
    _project.historyManager.runAsOneStep(description, () {
      final blanks = {
        for (final MapEntry(key: row, value: span) in rows.entries)
          row: _instances.blankCelsFor(_rowOf(row), span),
      };
      _controllers.timelineController
          .drawingFramesCommandsForLayers(blanks)
          .forEach(_project.historyManager.execute);
      for (final MapEntry(key: row, value: span) in rows.entries) {
        final cels = [
          for (final cel in _celsIn(_rowOf(row), span))
            ?_rowOf(row).frameById(cel),
        ];
        final asBorn = {
          for (final cel in cels)
            if (_isAsBorn(row, cel)) cel.id,
        };
        _layers.writeRow(
          row,
          {
            for (final cel in cels)
              cel.id: cel.layers.withThoseOf(
                preset.layers,
                asBorn: asBorn.contains(cel.id),
                numbered: cel.nextLayerNumber,
                nameOf: nameOf,
              ),
          },
          description,
          handedOn: {for (final cel in asBorn) cel: null},
        );
      }
    });
    _changes.notifyChanged();
  }

  /// Whether [cel] holds the one layer it was born with, and nothing in it.
  bool _isAsBorn(LayerId row, Frame cel) =>
      cel.layers.nodes.length == 1 &&
      cel.layers.nodes.single == CelLayer.first &&
      !_isDrawnOn(row, cel);

  /// Whether the picture [cel] was born with holds anything, the store's
  /// answer to a block's tint.
  bool _isDrawnOn(LayerId row, Frame cel) {
    final cut = _cutOf(row);
    return cut != null &&
        _renderCaches.brushFrameStore.celHasRenderableContent(
          _project.brushFrameKeyForCut(cut, row, PictureId.first(cel.id)),
        );
  }

  /// The rows a press reaches, each with its frames: the band's that hold
  /// drawings, or the row stood on at the playhead — and none where a band
  /// is up over other rows, whose cels a hand would think it reached.
  Map<LayerId, _Span> _reached() {
    final band = _selection.bandRowsForSelection<_Span>(
      _holdsInnerLayers,
      (rows, span) => {for (final row in rows) row.id: span},
    );
    final row = _stoodOnAlone;
    final at = _selection.currentFrameIndex;
    return band.isNotEmpty || row == null || at < 0 || !_holdsInnerLayers(row)
        ? band
        : {row.id: (start: at, endExclusive: at + 1)};
  }

  /// The row stood on, where no band names what a press reaches.
  Layer? get _stoodOnAlone =>
      _selection.bandRowsForSelection<_Span>(
            (_) => true,
            (rows, span) => {for (final row in rows) row.id: span},
          ).isNotEmpty ||
          _selection.bandNamesRowsThisPressWouldMiss
      ? null
      : _selection.activeLayer;

  /// The row stood on alone, where it shows a file: it holds other layers
  /// once it is rasterized, which the layer panel's ＋ asks first too.
  Layer? get fileRowStoodOn => switch (_stoodOnAlone) {
    final row? when row.kind.acceptsBrushInput && !_holdsInnerLayers(row) =>
      row,
    _ => null,
  };

  /// A row a hand draws on, as a pixel verb asks it: one that shows a file
  /// is passed over.
  static bool _holdsInnerLayers(Layer row) => layerAcceptsBrushInput(row);

  /// The cels [row] shows over [span], each once.
  Set<FrameId> _celsIn(Layer row, _Span span) {
    final cut = _cutOf(row.id);
    final shown = cut == null ? row : attachedRowAsShown(row, cut.layers);
    return {
      for (var at = span.start; at < span.endExclusive; at += 1)
        ?_controllers.timelineController.resolveFrameIdForLayer(
          layer: shown,
          frameIndex: at,
        ),
    };
  }

  Layer _rowOf(LayerId row) =>
      requireLayerAnywhere(_project.repository.requireProject(), row);

  /// A band over the conte reaches other cuts than the one stood in.
  Cut? _cutOf(LayerId row) => cutHoldingTheWriteOf(
    _project.repository.requireProject(),
    row,
    standing: _project.activeCutOrNull?.id,
  );
}
