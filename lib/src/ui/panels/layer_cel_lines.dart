import 'dart:async' show unawaited;

import 'package:flutter/material.dart';

import '../../core/set_toggle.dart';
import '../../models/cel_layers.dart';
import '../../models/cel_layers_edited.dart';
import '../../models/layer.dart';
import '../../models/layer_id.dart';
import '../../models/timeline_row_address.dart'
    show
        CelNodeHeld,
        CelNodeRowAddress,
        LayerRowAddress,
        SelectableRowAddress;
import '../../services/cel_layers_laid.dart' show celEyeShutOver;
import '../editor_session_manager.dart';
import '../session/session_roles.dart' show CelPictureKeys;
import '../text/app_strings.dart' show AppText;
import '../text/model_vocabulary.dart' show CelLayerNodeWords;
import '../timeline/held_row_pin.dart';
import '../timeline/layer_color_window.dart' show openLayerColorWindow;
import '../timeline/layer_controls_row_facts.dart';
import '../timeline/layer_label_controls.dart' show RailSwipeColumn;
import '../timeline/layer_row_drag.dart';
import '../timeline/row_picture.dart' show RowPictures;
import 'inner_layer_carry.dart';
import 'inner_layer_hands.dart';
import 'layer_cel_row.dart';
import 'layer_panel_lines.dart';

/// The lines under the layer panel's rows: what each says of its cel or of
/// what is inside one, what a hand on it does, and how it is taken. Which
/// there are is [LayerPanelList]'s to say, and where they stand the panel's.
final class LayerCelLines {
  const LayerCelLines(
    this.session, {
    required LayerPanelList Function() list,
    required LayerPanelLaid Function() laid,
    required this.carry,
    required this.pin,
    required this.moves,
    required this.innerPictures,
    required this.relist,
    required this.light,
    this.chromeless = false,
  }) : _listNow = list,
       _laidNow = laid;

  final EditorSessionManager session;
  final LayerPanelList Function() _listNow;
  final LayerPanelLaid Function() _laidNow;
  final InnerLayerCarry carry;
  final HeldRowPin pin;

  /// What moves the cel a row stands on.
  final Listenable moves;
  final RowPictures Function(int number)? Function() innerPictures;

  /// Turns what lists other lines, and has them listed.
  final void Function(VoidCallback turn) relist;

  /// Lights the line stood on now.
  final VoidCallback light;

  /// Whether they stand on no ground of their own ([LayerCelLook]).
  final bool chromeless;

  LayerPanelList get _list => _listNow();

  /// What the last build laid: a pointer comes between two.
  LayerPanelLaid get _laid => _laidNow();

  void sweptOver(int lines) =>
      session.rowSelectionVerbs.updateRowSelectionOver([
        for (final line in _laid.lines) _laid.keyOf(line),
      ], lines);

  /// The [index]th line, a cel's or of what is inside one: grabbed as every
  /// row of a rail is ([LayerRowDragTarget]) — all over but on its controls,
  /// by the pen and the mouse, a finger scrolling the list — to be swept, or
  /// carried where it is selected and inside a cel. Where a cel stands is the
  /// timeline's to say.
  Widget row(
    LayerControlsRowGrid grid,
    int index,
    CelFirstShown cel,
    CelNodePlace at,
  ) {
    final line = _laid.lines[index];
    final key = _laid.keyOf(line);
    final held = (row: _laid.rows[line.row].layer.id, cel: cel.cel, at: at);
    final face = _faceOf(_laid.rows[line.row].layer, cel, held);
    final row = LayerCelRow(
      face: face,
      look: _lookOf(grid, switch (face.node) {
        null => grid.hooks.rowPictures,
        CelLayer(:final number) => innerPictures()?.call(number),
        CelFolder() => null,
      }),
      standOf: () => (
        drawn: session.layerStack.celHasContentForLayer(face.layer, cel.at),
        stood: index < _laid.lines.length && index == _list.standLine(_laid),
      ),
      hands: _handsOn(held, cel, face, settled: grid.hooks.onSettledPress),
    );
    return face.node == null
        ? LayerRowDragTarget.selectOnly(
            subject: KeyRowSubject(key),
            rowExtent: _laid.lineEdges.extentOf(0),
            axis: Axis.horizontal,
            hooks: carry.hooks,
            onSelectCrossed: sweptOver,
            onGripTaken: () => pin.take(key),
            onGripReleased: () => pin.release(key),
            grip: () => [LayerCelRow.chipOf(face)],
            child: row,
          )
        : LayerRowDragTarget(
            subject: KeyRowSubject(key),
            slotBefore: null,
            rowExtent: _laid.lineEdges.extentOf(0),
            axis: Axis.horizontal,
            hooks: carry.hooks,
            onGripTaken: () => pin.take(key),
            onGripReleased: () => pin.release(key),
            grip: () => [
              for (final it in carry.carriedBy(held))
                LayerCelRow.chipOf(_faceOf(face.layer, cel, it)),
            ],
            onSelectCrossed: sweptOver,
            onCrossed: (steps, _, inRow) => carry.crossed(
              _laid,
              held,
              from: _laid.lines.indexWhere((line) => _laid.keyOf(line) == key),
              hand: (steps: steps, inRow: inRow),
            ),
            child: row,
          );
  }

  /// The [index]th line, of the cel its row shows where it shows none: the
  /// row's own to a hand — a press stands on it, a drag sweeps from it — with
  /// nothing on it to turn.
  Widget noCelRow(LayerControlsRowGrid grid, int index) {
    final layer = _laid.rows[_laid.lines[index].row].layer;
    final LayerCelFace face = (
      layer: layer,
      cel: null,
      at: const [],
      node: null,
      nameOf: () => '',
      laying: laidPlain,
      hiddenAbove: false,
      passes: false,
      twirl: null,
    );
    return LayerRowDragTarget.selectOnly(
      subject: KeyRowSubject(_laid.keyOf(_laid.lines[index])),
      rowExtent: _laid.lineEdges.extentOf(0),
      axis: Axis.horizontal,
      hooks: carry.hooks,
      // Counted from the line of the row, the one over this.
      onSelectCrossed: (lines) => sweptOver(lines + 1),
      grip: () => [LayerCelRow.chipOf(face)],
      child: LayerCelRow(
        face: face,
        look: _lookOf(grid, grid.hooks.rowPictures),
        standOf: () => (drawn: false, stood: false),
        hands: (
          pick: () => session.standOnRow(LayerRowAddress(layer.id)),
          settled: grid.hooks.onSettledPress,
          menu: (_, _) => false,
          doubleClick: (_) => () {},
          openColor: (_, _) {},
          show: (_) {},
          lay: (_) {},
        ),
      ),
    );
  }

  /// How a line under a row stands, [pictures] beside its name.
  LayerCelLook _lookOf(LayerControlsRowGrid grid, RowPictures? pictures) => (
    pictures: pictures,
    pictureHeight: _list.view.pictures.height,
    twoLines: _list.view.pictures.twoLines,
    size: Size(grid.metrics.railRowExtent, _laid.lineEdges.extentOf(0)),
    columns: grid.metrics.railColumns,
    optionalColumns: grid.hooks.optionalRailColumns,
    moves: moves,
    chromeless: chromeless,
  );

  /// What a press on the line of [held], in [cel], does.
  LayerCelHands _handsOn(
    CelNodeHeld held,
    CelFirstShown cel,
    LayerCelFace face, {
    required VoidCallback? settled,
  }) {
    final node = face.node;
    final verbs = session.celLayers;
    List<CelNodeHeld> actedOn() =>
        session.rowSelectionVerbs.celNodesActedOnBy(held);
    // 🗣️F-765-Q2 (유저 2027-01-01): 「누른 폴더는 아무것도 안하는게 기존
    // 규칙에 맞지않나?」 — a folder's line is pressed for nothing. ↩️It took
    // the playhead to its cel.
    void pick() {
      if (node is CelFolder) return;
      // The layer first: what stands on the cel stands on it.
      if (node case CelLayer(:final number)) {
        verbs.standOn(held.row, cel.cel, number);
      }
      _goTo(held, cel);
      light();
    }

    return (
      pick: pick,
      settled: node is CelFolder ? null : settled,
      // After the very pick its tap makes, as a layer's row opens its own.
      menu: (context, press) {
        // What is held with it before the press stands anywhere: a stand
        // lets the selection go.
        final all = actedOn();
        pick();
        return node == null
            ? openCelMenu(
                context,
                press,
                session,
                on: (laying: face.laying, held: all),
              )
            : openInnerLayerMenu(
                context,
                press,
                session,
                on: (pressed: held, held: all, node: node),
              );
      },
      openColor: (anchor, ofThePair) => openLayerColorWindow(
        anchor,
        innerLayerColorHand(verbs, laying: face.laying, held: actedOn()),
        ofThePair,
      ),
      doubleClick: (context) {
        if (node == null) {
          return () => unawaited(nameCelStoodOn(context, session));
        }
        final on = (pressed: held, held: actedOn(), node: node);
        return () => unawaited(renameInnerLayer(context, session, on: on));
      },
      show: (laid) => verbs.showLaid(actedOn(), laid),
      lay: (laid) => verbs.lay(actedOn(), laid),
    );
  }

  /// What the row of [held], in [cel] of [layer], says.
  LayerCelFace _faceOf(Layer layer, CelFirstShown cel, CelNodeHeld held) {
    final layers = layer.frameById(cel.cel)?.layers ?? CelLayers.plain;
    final node = held.at.isEmpty ? null : layers.nodeAt(held.at);
    return (
      layer: layer,
      cel: cel,
      at: held.at,
      node: node,
      nameOf: () =>
          node?.labelIn(AppText.strings) ?? _list.nameOf(layer, cel),
      laying: node?.laying ?? layers.laying,
      hiddenAbove: celEyeShutOver(layers, held.at),
      passes: node == null && _list.passesAt(layer, cel.at),
      twirl: _twirlOf(held, node),
    );
  }

  /// The twirl of a cel, over its layers, and of a folder inside one.
  ({bool open, VoidCallback turn})? _twirlOf(
    CelNodeHeld held,
    CelLayerNode? node,
  ) {
    final shut = session.panelViews.shutInnerLayers;
    return switch (node) {
      CelLayer() => null,
      CelFolder(:final collapsed) => (
        open: !collapsed,
        turn: () {
          session.celLayers.turn(held, collapsed: !collapsed);
          _foldInto(
            CelNodeRowAddress(held),
            (it) =>
                it.row == held.row &&
                it.cel == held.cel &&
                it.at.length > held.at.length &&
                celPlaceIsIn(it.at, held.at),
          );
        },
      ),
      null => (
        open: !shut.value.contains(session.celOf(held)),
        turn: () {
          final cel = session.celOf(held);
          relist(() => shut.value = toggledSet(shut.value, cel));
          _foldInto(
            CelNodeRowAddress(held),
            (it) => it.at.isNotEmpty && session.celOf(it) == cel,
          );
        },
      ),
    };
  }

  void turnCels(LayerId layer) {
    final shut = session.panelViews.shutCels;
    relist(() => shut.value = toggledSet(shut.value, layer));
    _foldInto(LayerRowAddress(layer), (held) => held.row == layer);
  }

  /// What a fold has put away goes from the selection into [swallower], as on
  /// the timeline (`RowSelection.foldRowSelection`). An opened one put
  /// nothing away: none of what is in it was selected.
  void _foldInto(
    SelectableRowAddress swallower,
    bool Function(CelNodeHeld held) within,
  ) => session.rowSelectionVerbs.foldRowSelection(
    vanished: (row) => row is CelNodeRowAddress && within(row.held),
    swallower: swallower,
  );

  /// Stands on what is [held] in [cel]: the playhead goes to
  /// where it first shows, and stays where it is if it already shows it.
  void _goTo(CelNodeHeld held, CelFirstShown cel) => session.standOnRow(
    CelNodeRowAddress(held),
    frameIndex: _list.standsOn(held.row, cel) ? null : cel.at,
  );

  /// The button [line] has in [column], as the document has it now: a sweep
  /// asks before the panel is built again.
  ({bool on, VoidCallback turn})? buttonOf(
    LayerPanelLine line,
    Object column,
  ) {
    final layer = session.layerById(_laid.rows[line.row].layer.id);
    final (row: _, :cel, :at) = line;
    if (layer == null ||
        cel == null ||
        at == null ||
        column is! RailSwipeColumn) {
      return null;
    }
    final held = (row: layer.id, cel: cel.cel, at: at);
    return layerCelButtonIn(
      column,
      _faceOf(layer, cel, held),
      (laid) => session.celLayers.lay([held], laid),
    );
  }
}
