import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/core/tree_nodes.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/cel_layers.dart';
import 'package:anicel/src/models/cel_pictures.dart';
import 'package:anicel/src/models/composite_tree.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_blend_mode.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/models/track_conte_row.dart' show trackConteRowId;
import 'package:anicel/src/models/working_panel.dart';
import 'package:anicel/src/services/canvas_color_sampler.dart';
import 'package:anicel/src/services/canvas_read_source.dart';
import 'package:anicel/src/services/playback/playback_scope.dart';
import 'package:anicel/src/ui/canvas/canvas_layer_stack_view.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/session/editing_canvas.dart';
import 'package:anicel/src/ui/session/standing_cel_layers.dart';
import 'package:anicel/src/ui/storyboard_layer_policy.dart'
    show storyboardLayerForCut;
import 'package:anicel/src/ui/timeline/session_lane_callbacks.dart'
    show sessionCellFramePress, sessionCutFramePress;

import '../../helpers/a_cel_of_one_tile.dart';
import '../../helpers/a_session_of_painted_rows.dart';

/// 🗣️유저 2026-12-29 (card a-cel-holds-layers-of-its-own): 「다른셀로가는건
/// 클튜기준으로 … 마지막에 선택했던 레이어려나?」, 「없으면 고른(서있는)
/// 레이어만 맞음」 — one layer of a cel is stood on, the one last picked in
/// that cel, and it is what the hand draws into and reads.
void main() {
  CelLayer layer(int number, {bool shown = true, double opacity = 1}) =>
      CelLayer(
        number: number,
        laying: (
          opacity: opacity,
          blendMode: LayerBlendMode.normal,
          isVisible: shown,
          clipsToBelow: false,
          layerColor: null,
        ),
      );

  /// A cel row whose cels at 0 and 2 each hold [nodes], stood on at 0.
  ({EditorSessionManager s, LayerId row}) stood(List<CelLayerNode> nodes) {
    late LayerId row;
    final s = sessionOf((s) => row = drawingRow(s, [2]));
    final held = s.requireActiveCut.layers.byId(row)!;
    s.repository.replaceLayer(
      layer: rowWithLayersHung(held, {
        for (final cel in held.frames)
          cel.id: CelLayers(nodes: nodes),
      }),
    );
    s.selectLayer(row);
    s.selectFrameIndex(0);
    return (s: s, row: row);
  }

  Frame celAt(EditorSessionManager s, LayerId row, int frame) {
    final held = s.requireActiveCut.layers.byId(row)!;
    return held.frameById(held.timeline[frame]!.frameId!)!;
  }

  PictureId? drawnInto(EditorSessionManager s) =>
      s.editingCanvas.activeBrushEditorSelection?.pictureId;

  CelLayer named(int number, String name) =>
      CelLayer(number: number, name: name, laying: layer(number).laying);

  Frame cel(String id, List<CelLayerNode> nodes) => Frame(
    id: FrameId(id),
    duration: 1,
    layers: CelLayers(nodes: nodes),
  );

  /// [cels] on [row] beside what it holds, each a frame long at its key —
  /// and in place of a block that lies there, as a conte row is born with one.
  void hang(EditorSessionManager s, LayerId row, Map<int, Frame> cels) {
    final held = s.requireActiveCut.layers.byId(row)!;
    s.repository.replaceLayer(
      layer: held.copyWith(
        frames: [...held.frames, ...cels.values],
        timeline: {
          for (final MapEntry(key: start, value: block)
              in held.timeline.entries)
            if (!cels.keys.any(
              (at) => at >= start && at < start + (block.length ?? 1),
            ))
              start: block,
          for (final MapEntry(key: at, value: cel) in cels.entries)
            at: TimelineExposure.drawing(cel.id, length: 1),
        },
      ),
    );
  }

  test('🎯each cel is stood on where it was last picked', () {
    final (:s, :row) = stood([layer(2), layer(1), layer(3)]);
    final (first, second) = (celAt(s, row, 0), celAt(s, row, 2));
    // Both were stood on as they were made, each its one layer then.
    expect(drawnInto(s), PictureId.at(first.id, 1));

    s.standingCelLayers.pick(row, first.id, 3);
    expect(drawnInto(s), PictureId.at(first.id, 3));
    s.selectFrameIndex(2);
    expect(drawnInto(s), PictureId.at(second.id, 1));
    s.standingCelLayers.pick(row, second.id, 2);
    s.selectFrameIndex(0);
    expect(drawnInto(s), PictureId.at(first.id, 3));
    s.selectFrameIndex(2);
    expect(drawnInto(s), PictureId.at(second.id, 2));
  });

  // 🔬Clip Studio Paint EX's own (검증/메인PC 2026-12-30).
  test('🎯a cel come to for the first time is stood on in the layer named as '
      'the one stood on before it, the topmost where none is — and there '
      'from then on', () {
    final (:s, :row) = stood([layer(1)]);
    // The two names in one order here and the other there, so that a place
    // and a name do not say the same.
    final cels = [
      cel('lines-over', [named(1, 'paint'), named(2, 'lines')]),
      cel('paint-over', [named(5, 'lines'), named(6, 'paint'), layer(7)]),
      cel('neither', [named(3, 'sky'), named(4, 'sea')]),
    ];
    hang(s, row, {for (final (at, cel) in cels.indexed) 10 + at: cel});
    int stoodAt(int frame) {
      s.selectFrameIndex(frame);
      return drawnInto(s)!.number;
    }

    expect(stoodAt(10), 2, reason: 'none named so: the topmost');
    expect(stoodAt(11), 5, reason: 'the lines');
    s.standingCelLayers.pick(row, cels.last.id, 3);
    expect(stoodAt(12), 3, reason: 'picked in it');
    expect(stoodAt(11), 5, reason: 'its own by now, whatever was stood on');
    expect(stoodAt(10), 2);
  });

  test('🚨a cel only gone over on the way into a cut is not come to: the cut '
      'opens on its first frame, and the hand goes to another', () {
    final (:s, :row) = stood([layer(1)]);
    hang(s, row, {
      10: cel('lines-over', [named(1, 'paint'), named(2, 'lines')]),
    });
    final here = s.requireActiveCut.id;
    s.cutVerbs.createCut();
    final there = s.requireActiveCut.id;
    expect(there, isNot(here), reason: '⛔premise');
    s.layerStack.addLayerOfKind(LayerKind.animation);
    hang(s, s.activeLayer!.id, {
      0: cel('the first', [named(3, 'sky')]),
      5: cel('gone to', [named(5, 'lines'), layer(7)]),
    });

    s.goToCut(here, 10);
    expect(drawnInto(s), PictureId.at(const FrameId('lines-over'), 2));
    s.goToCut(there, 5);
    expect(drawnInto(s), PictureId.at(const FrameId('gone to'), 5));
  });

  // 상담 2026-12-31 (card a-stroke-goes-to-the-layer-that-is-stood-on-
  // everywhere): a press on a cel of another row, at another frame, stood on
  // that row where the playhead was first.
  test('🚨nor is the one a row shows under the playhead, where the press is '
      'on another of its cels', () {
    final (:s, :row) = stood([layer(1)]);
    hang(s, row, {
      10: cel('lines-over', [named(1, 'paint'), named(2, 'lines')]),
    });
    s.layerStack.addLayerOfKind(LayerKind.animation);
    final other = s.activeLayer!.id;
    expect(other, isNot(row), reason: '⛔premise');
    s.selectLayer(row);
    hang(s, other, {
      10: cel('gone over', [named(3, 'sky')]),
      12: cel('gone to', [named(5, 'lines'), layer(7)]),
    });
    s.selectFrameIndex(10);
    expect(drawnInto(s), PictureId.at(const FrameId('lines-over'), 2));

    s.standOnRow(LayerRowAddress(other), frameIndex: 12);
    expect(drawnInto(s), PictureId.at(const FrameId('gone to'), 5));
    s.selectFrameIndex(10);
    expect(drawnInto(s), PictureId.at(const FrameId('gone over'), 3));
  });

  // 검증/서피스 2027-01-01, pressed in the app: a press on a cell names its
  // frame first, and its row after.
  group('🚨nor is the one the row being left shows at the frame pressed', () {
    /// On the lines of `here`, with `gone over` at 12 on its row and `gone
    /// to` there on [to], its lines under what the one gone over holds.
    ({EditorSessionManager s, LayerId row}) onTheLines(
      LayerId Function(EditorSessionManager s) to,
    ) {
      final (:s, :row) = stood([layer(1)]);
      hang(s, row, {
        10: cel('here', [named(1, 'paint'), named(2, 'lines')]),
        12: cel('gone over', [named(3, 'sky')]),
      });
      hang(s, to(s), {
        12: cel('gone to', [named(5, 'lines'), named(7, 'sky')]),
      });
      s
        ..selectLayer(row)
        ..selectFrameIndex(10);
      expect(drawnInto(s), PictureId.at(const FrameId('here'), 2));
      return (s: s, row: row);
    }

    test('on a cell of another row', () {
      late final LayerId other;
      final (:s, row: _) = onTheLines((s) {
        s.layerStack.addLayerOfKind(LayerKind.animation);
        return other = s.activeLayer!.id;
      });
      sessionCellFramePress(s)(12);
      s.standOnRow(LayerRowAddress(other));
      expect(drawnInto(s), PictureId.at(const FrameId('gone to'), 5));
    });

    // Its stand seats the timeline's row after the frame.
    for (final (:by, :stand)
        in <
          ({
            String by,
            void Function(EditorSessionManager s, LayerRowAddress conte) stand,
          })
        >[
          (
            by: 'a cell',
            stand: (s, conte) => s.standing.standInStoryboard(() {
              s.selectRow(conte);
              s.selectGlobalFrame(12);
            }),
          ),
          (
            by: 'the verb',
            stand: (s, conte) => s.standOnRow(
              conte,
              panel: WorkingPanel.storyboard,
              globalFrameIndex: 12,
            ),
          ),
        ]) {
      test('on the storyboard\'s conte row, by $by', () {
        late final LayerId conte;
        final (:s, row: _) = onTheLines((s) {
          s.layerStack.addLayerOfKind(LayerKind.storyboard);
          return conte = storyboardLayerForCut(s.requireActiveCut)!.id;
        });
        stand(s, LayerRowAddress(trackConteRowId(s.selectedTrackId)));
        expect(
          (s.activeLayerId, s.currentFrameIndex),
          (conte, 12),
          reason: '⛔premise',
        );
        expect(drawnInto(s), PictureId.at(const FrameId('gone to'), 5));
      });
    }
  });

  // A row stood on already says nothing as it is stood on again.
  for (final conte in [false, true]) {
    test('🚨and the one pressed on the row stood on is come to, on the '
        '${conte ? 'storyboard' : 'timeline'}', () {
      final (:s, row: cels) = stood([layer(1)]);
      if (conte) {
        s.layerStack.addLayerOfKind(LayerKind.storyboard);
      }
      final row = conte
          ? storyboardLayerForCut(s.requireActiveCut)!.id
          : cels;
      hang(s, row, {
        10: cel('here', [named(1, 'paint'), named(2, 'lines')]),
        12: cel('pressed', [named(3, 'sky')]),
        14: cel('the next', [named(5, 'sky'), named(7, 'lines')]),
      });
      s
        ..selectLayer(row)
        ..selectFrameIndex(10);
      expect(drawnInto(s), PictureId.at(const FrameId('here'), 2));
      if (conte) {
        s.standing.standInStoryboard(() {
          s.selectRow(LayerRowAddress(trackConteRowId(s.selectedTrackId)));
          s.selectGlobalFrame(12);
        });
      } else {
        sessionCellFramePress(s)(12);
        s.standOnRow(LayerRowAddress(row));
      }
      expect((s.activeLayerId, s.currentFrameIndex), (row, 12));
      s.selectFrameIndex(14);
      expect(drawnInto(s), PictureId.at(const FrameId('the next'), 5));
    });
  }

  // The ruler, and the label after it: two presses, and the hand stood there.
  test('a frame gone to by its ruler is come to, whatever row is pressed '
      'next', () {
    final (:s, :row) = stood([layer(1)]);
    hang(s, row, {
      10: cel('here', [named(1, 'paint'), named(2, 'lines')]),
      12: cel('come to', [named(3, 'sky')]),
    });
    s.layerStack.addLayerOfKind(LayerKind.animation);
    final other = s.activeLayer!.id;
    hang(s, other, {
      12: cel('gone to', [named(5, 'sky'), named(7, 'lines')]),
    });
    s
      ..selectLayer(row)
      ..selectFrameIndex(10);
    sessionCutFramePress(s)(12);
    s.standOnRow(LayerRowAddress(other));
    expect(drawnInto(s), PictureId.at(const FrameId('gone to'), 5));
  });

  test('🚨nor is one after a way within the way: the outer one is not over '
      'as the inner one is', () {
    const row = LayerId('row');
    final project = createDefaultProject();
    final standing = StandingCelLayers(
      project: () => project,
      standing: () => null,
    );
    addTearDown(standing.dispose);
    standing
      ..comeTo(row, cel('left', [named(1, 'lines')]))
      ..passing(() {
        standing
          ..passing(() {})
          ..comeTo(row, cel('gone over', [named(1, 'sky')]));
      });
    expect(
      standing.numberIn(
        row,
        cel('to', [named(1, 'lines'), named(2, 'sky')]),
      ),
      1,
    );
  });

  test('🚨nor is one a run goes over', () {
    final (:s, :row) = stood([layer(1)]);
    hang(s, row, {
      10: cel('lines-over', [named(1, 'paint'), named(2, 'lines')]),
      11: cel('gone over', [named(3, 'sky')]),
      12: cel('gone to', [named(5, 'lines'), layer(7)]),
    });
    s.selectFrameIndex(10);
    expect(drawnInto(s), PictureId.at(const FrameId('lines-over'), 2));

    final playback = s.playbackRig.playback
      ..play(scope: PlaybackScope.activeCut);
    expect(playback.isActive, isTrue, reason: '⛔premise');
    s.frameScrub.followTheRun(11);
    // Whatever is said meanwhile: a run does not still the app.
    s.notifyCrossed();
    s.frameScrub.followTheRun(12);
    expect(drawnInto(s), PictureId.at(const FrameId('gone to'), 5));
    playback.stop();
  });

  test('one picked and no longer there is stood on no more', () {
    final (:s, :row) = stood([layer(1), layer(3)]);
    final cel = celAt(s, row, 0);
    s.standingCelLayers.pick(row, cel.id, 3);
    s.repository.replaceLayer(
      layer: rowWithLayersHung(s.requireActiveCut.layers.byId(row)!, {
        cel.id: CelLayers(nodes: [layer(1)]),
      }),
    );
    expect(drawnInto(s), PictureId.first(cel.id));
  });

  test('🎯the one stood on is the live one of the canvas\'s stack, and the '
      'one a pixel verb takes', () {
    final (:s, :row) = stood([layer(1), layer(3)]);
    final cel = celAt(s, row, 0);
    s.standingCelLayers.pick(row, cel.id, 3);
    expect(
      [
        for (final node in preorderNodes(s.editingCanvas.stack.nodes))
          if (node case CompositeLeaf(
            payload: CanvasActiveLayerRow(:final frameKey?),
          ))
            frameKey.pictureId,
      ],
      [PictureId.at(cel.id, 3)],
    );
    // A pixel verb takes what holds a drawing: each of them does.
    final cut = s.requireActiveCut;
    for (final picture in picturesOf(cel)) {
      s.pixelEditing.coordinator!.restoreSurfaceSnapshot(
        s.brushFrameKeyForCut(cut, row, picture),
        aCelFilled(cut.canvasSize, [255, 0, 0, 255]),
      );
    }
    expect(
      [for (final key in s.pixelVerbs.pixelVerbCellKeys()) key.pictureId],
      [PictureId.at(cel.id, 3)],
    );
  });

  test('🎯one whose eye is shut takes no stroke, and says it is hidden', () {
    final (:s, :row) = stood([layer(1), layer(3, shown: false)]);
    final cel = celAt(s, row, 0);
    expect(s.editingCanvas.activeRowStrokeRefusal, isNull);
    s.standingCelLayers.pick(row, cel.id, 3);
    expect(s.editingCanvas.activeRowStrokeRefusal, StrokeRefusal.hidden);
    expect(drawnInto(s), isNull);
  });

  test('🎯a tool that reads the current layer reads the one stood on', () {
    final (:s, :row) = stood([layer(1), layer(3)]);
    final cut = s.requireActiveCut;
    final cel = celAt(s, row, 0);
    s.pixelEditing.coordinator!
      ..restoreSurfaceSnapshot(
        s.brushFrameKeyForCut(cut, row, PictureId.at(cel.id, 1)),
        aCelFilled(cut.canvasSize, [255, 0, 0, 255]),
      )
      ..restoreSurfaceSnapshot(
        s.brushFrameKeyForCut(cut, row, PictureId.at(cel.id, 3)),
        aCelFilled(cut.canvasSize, [0, 0, 255, 255]),
      );
    int? read(CanvasReadSource source) => sampleCompositeColor(
      cut: s.standingCelLayers.readBy(
        source,
        s.requireActiveCut,
        row: row,
        frameIndex: 0,
      ),
      frameIndex: 0,
      surfaceResolver: s.renderCaches.brushSurfaceOf,
      point: CanvasPoint(x: 3, y: 3),
      source: source,
      activeLayerId: row,
    );
    expect(read(CanvasReadSource.display), 0xFF0000FF);
    expect(read(CanvasReadSource.layer), 0xFFFF0000);
    s.standingCelLayers.pick(row, cel.id, 3);
    expect(read(CanvasReadSource.layer), 0xFF0000FF);
  });
}
