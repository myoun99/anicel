import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:gpu_engine/gpu_engine.dart' show GpuEngine;

import '../../models/bitmap_surface.dart';
import '../../models/brush_frame_key.dart';
import '../../models/cel_layers.dart';
import '../../models/cel_pictures.dart' show celLayersOf;
import '../../models/cut.dart';
import '../../models/frame_id.dart';
import '../../models/layer_id.dart';
import '../../models/pasteboard_bounds.dart' show PasteboardWall;
import '../../models/project_background.dart';
import '../../native/app_gpu_engine.dart' show appGpuEngineOpen;
import '../../services/cel_layers_laid.dart' show celLayersShown;
import '../../services/cel_looks.dart';
import '../../services/playback/frame_demand.dart';
import '../canvas/canvas_layer_stack_view.dart' show FramePage, celAsItself;
import '../frame_shots.dart' show shotOfItsWorld;
import '../timeline/baked_frame_ink.dart' show celPictureOf;
import 'playback_rig.dart';
import 'render_caches.dart';
import 'session_roles.dart';

/// Each cel as ONE picture, for who reads a cel and cannot read its layers:
/// a plug-in's layer parameter (`FxPluginRun.rows`), and the picture a copy
/// hands the other programs (`FrameBoard.pictureForOthers`).
///
/// A cel of one layer laid plainly is its surface; any other is made of its
/// layers on the engine ([CelInOne]), as the canvas lays them
/// ([celAsItself]) and a merge does.
class CelsInOne {
  CelsInOne({
    required ProjectAccess project,
    required RenderCaches renderCaches,
    required PlaybackRig Function() rig,
  }) : _project = project,
       _renderCaches = renderCaches,
       _rig = rig;

  final ProjectAccess _project;
  final RenderCaches _renderCaches;
  final PlaybackRig Function() _rig;

  /// What was made of the surfaces that stand now, by the lowest of them:
  /// gone with it. Weakly — what reads one holds it, as a frame's key does
  /// its runs — so a picture made is kept as long as it is shown.
  final Expando<List<WeakReference<CelInOne>>> _made = Expando(
    'the cels made one picture',
  );

  /// [cel] of [cut]'s [row] — null where none of its layers shows anything.
  /// The same object for as long as its layers and their surfaces are.
  FxRowPicture? of(Cut cut, LayerId row, FrameId cel) {
    final layers = celLayersOf(cut, row, cel);
    final parts = _partsOf(cut, row, cel, layers);
    if (parts.values.every((picture) => picture.holdsNothing)) {
      return null;
    }
    if (layers.isPlain) {
      return parts.values.single;
    }
    final made = _made[parts.values.first] ??= [];
    made.removeWhere((one) => one.target?.gone ?? true);
    for (final one in made) {
      if (one.target case final held? when held._isOf(layers, parts)) {
        return held;
      }
    }
    final one = CelInOne._(
      layers,
      parts,
      () => (debugMake ?? _madeOne)(
        cut,
        _project.brushFrameKeyForCut(cut, row, PictureId.first(cel)),
        layers,
        parts,
      ),
    );
    made.add(WeakReference(one));
    return one;
  }

  /// Test seam: how a cel is made one, in place of the engine.
  @visibleForTesting
  static Future<BitmapSurface> Function(
    Cut cut,
    BrushFrameKey key,
    CelLayers layers,
    Map<BrushFrameKey, BitmapSurface> parts,
  )?
  debugMake;

  /// The surfaces of [layers] that show, the lowest first, by their keys.
  Map<BrushFrameKey, BitmapSurface> _partsOf(
    Cut cut,
    LayerId row,
    FrameId cel,
    CelLayers layers,
  ) => {
    for (final number in celLayersShown(layers))
      _project.brushFrameKeyForCut(cut, row, PictureId.at(cel, number)):
          ?_renderCaches.celSurfaceIn(cut, row, PictureId.at(cel, number)),
  };

  /// [layers] of the cel [key] laid on the engine, over all the pasteboard
  /// they reach, and read back where their ink is — of [parts] as they are
  /// handed ([CelLooks.new]), whatever is drawn on the cel meanwhile.
  ///
  /// Out of the store's line of frames: the frame that waits for this one
  /// stands at the front of it.
  Future<BitmapSurface> _madeOne(
    Cut cut,
    BrushFrameKey key,
    CelLayers layers,
    Map<BrushFrameKey, BitmapSurface> parts,
  ) async {
    final rig = _rig();
    final looks = CelLooks(
      _renderCaches.brushFrameStore,
      forAFile: true,
      given: parts,
    );
    final reach = _project.repository.requireProject().pasteboardReach;
    final FramePage page = (
      canvasSize: cut.canvasSize,
      pasteboardReach: reach,
      paintPaper: false,
      paperBackground: ProjectBackground.defaultBackground,
      look: null,
    );
    try {
      return await celPictureOf(
        shotOfItsWorld(
          (
            pictures: rig.framePictures,
            letGoUnwanted: rig.playbackCache.letGoUnwanted,
          ),
          (
            nodes: celAsItself(key, layers: layers),
            frame: (
              cut: cut,
              frameIndex: 0,
              paintPaper: false,
              ghosts: FrameGhosts.none,
            ),
            page: page,
            ground: const ui.Color(0x00000000),
            looks: looks,
          ),
          region: PasteboardWall(cut.canvasSize, reach).rect,
          outOfTheLine: true,
        ),
        cut.canvasSize,
      );
    } finally {
      looks.letGo();
    }
  }
}

/// A cel of several layers made one picture ([CelsInOne]): begun as it is
/// asked for, and the one object from then on.
final class CelInOne implements FxRowPicture {
  CelInOne._(
    this._layers,
    this._parts,
    Future<BitmapSurface> Function() make,
  ) {
    toCome = _make(make);
  }

  final CelLayers _layers;
  final Map<BrushFrameKey, BitmapSurface> _parts;

  @override
  BitmapSurface? surface;

  @override
  Future<void>? toCome;

  /// The engine the making began on.
  final GpuEngine? _madeOn = appGpuEngineOpen.value;

  /// Whether it would not be made, and another engine stands since: the cel
  /// is made one again for whoever asks next.
  ///
  /// 🚨Not while the one that refused it stands (상담 2027-01-01): a frame's
  /// key asks for the cel at every reading and is another key by another
  /// object, so one made again at each ask kept the frame being made for as
  /// long as the engine refused.
  bool get gone =>
      toCome == null &&
      surface == null &&
      !identical(_madeOn, appGpuEngineOpen.value);

  bool _isOf(CelLayers layers, Map<BrushFrameKey, BitmapSurface> parts) =>
      layers == _layers &&
      parts.length == _parts.length &&
      parts.entries.every((part) => identical(_parts[part.key], part.value));

  /// ⛔Nothing thrown out of it: an engine that refused is told by who opened
  /// it (`EngineRefusals`) — the frame that waits is drawn without the row,
  /// as it is without a row that has no cel.
  Future<void> _make(Future<BitmapSurface> Function() make) async {
    try {
      surface = await make();
    } on Object {
      return;
    } finally {
      toCome = null;
    }
  }
}
