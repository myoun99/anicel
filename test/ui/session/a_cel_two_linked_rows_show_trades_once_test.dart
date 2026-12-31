import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/cel_layers.dart';
import 'package:anicel/src/models/cel_pictures.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/models/track_conte_row.dart';
import 'package:anicel/src/models/track_frame_range.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/timeline/toolbar_panel_context.dart';

import '../../helpers/a_cel_of_one_tile.dart';
import '../../helpers/a_session_of_painted_rows.dart';
import '../../helpers/pill_row_clipboard.dart';

/// 상담 2027-01-01 (card inner-layers-are-proven-from-every-side): rows
/// linked with each other show ONE bank of cels, and a press that reaches
/// two of them reached the bank twice — each time as it stood before the
/// press. A picture went where another had just been hung, and an undo had
/// neither; a cel come to the one row was gone with the other's write.
void main() {
  // A row copied is laid out for the engine, whose faces come out of the
  // bundle.
  TestWidgetsFlutterBinding.ensureInitialized();

  /// The row [row] as a linked paste lays it beside itself.
  LayerId linkedBeside(EditorSessionManager s, LayerId row) {
    s.selectLayer(row);
    final before = {for (final each in s.requireActiveCut.layers) each.id};
    copyRowsWithThePill(s);
    pasteLinkedWithThePill(s);
    return s.requireActiveCut.layers
        .where((each) => !before.contains(each.id))
        .singleWhere((each) => each.attachedToLayerId == null)
        .id;
  }

  LayerId ridingOn(EditorSessionManager s, LayerId base) => s
      .requireActiveCut
      .layers
      .singleWhere((each) => each.attachedToLayerId == base)
      .id;

  Cut cutOf(EditorSessionManager s, CutId cut) => s.repository
      .requireProject()
      .tracks
      .expand((track) => track.cuts)
      .singleWhere((each) => each.id == cut);

  /// Every picture in the bank of each of [rows], by its red.
  List<List<int>> banks(EditorSessionManager s, List<LayerId> rows) => [
    for (final row in rows)
      [
        for (final cel in s.requireActiveCut.layers.byId(row)!.frames)
          redOfCel(s, row, cel.id),
      ],
  ];

  group('🚨a trade of two rows linked with each other', () {
    /// A base of cels on 0, 1 and 2 with a row synced on it, and the two
    /// pasted linked beside them.
    ({
      EditorSessionManager s,
      LayerId base,
      LayerId mirror,
      LayerId copy,
      LayerId copyMirror,
    })
    rows() {
      late LayerId base;
      late LayerId mirror;
      final s = sessionOf((s) {
        base = drawingRow(s, [1, 2]);
        mirror = mirrorsOn(s, base, 1).single;
      });
      final copy = linkedBeside(s, base);
      s.clearFrameRangeSelection();
      return (
        s: s,
        base: base,
        mirror: mirror,
        copy: copy,
        copyMirror: ridingOn(s, copy),
      );
    }

    /// Both bases' first blocks, onto the rows synced on them.
    void carryBoth(
      EditorSessionManager s, {
      required LayerId from,
      required LayerId over,
      required LayerId onto,
      required int frames,
    }) {
      s.clearFrameRangeSelection();
      sweep(s, from, from: 0, to: 0, over: over);
      drag(s, from, onto: onto, frames: frames);
      s.rangeMove.endFrameRangeMoveDrag();
    }

    for (final turned in [false, true]) {
      for (final frames in [0, 1, 2]) {
        test('${turned ? 'their blocks in another order' : 'as pasted'}, '
            '$frames frames along: every picture is held once, and an undo '
            'has each back', () {
          final (:s, :base, :mirror, :copy, :copyMirror) = rows();
          if (turned) {
            sweep(s, copy, from: 0, to: 0);
            drag(s, copy, onto: copy, frames: 1);
            s.rangeMove.endFrameRangeMoveDrag();
            expect(
              redAt(s, copy, 0),
              redAt(s, base, 1),
              reason: '⛔premise: another order',
            );
          }
          final shown = [base, mirror];
          final before = banks(s, shown);
          final all = [for (final bank in before) ...bank];
          expect(all.toSet(), hasLength(6), reason: '⛔premise');
          final steps = s.historyManager.undoCount;

          carryBoth(s, from: copy, over: base, onto: copyMirror, frames: frames);

          final after = banks(s, shown);
          expect([for (final bank in after) ...bank], unorderedEquals(all));
          expect(banks(s, [copy, copyMirror]), after, reason: 'one bank');
          // Two pictures for the one cel: the drag held, as it holds where
          // one row's cel would give twice.
          final trades = !(turned && frames == 2);
          expect(after, trades ? isNot(before) : before);
          expect(s.historyManager.undoCount, steps + (trades ? 1 : 0));
          if (trades) {
            s.historyManager.undo();
            expect(banks(s, shown), before);
          }
        });
      }
    }
  });

  group('🚨two cels that come to two rows linked with each other', () {
    /// Two rows of one cel each over a row of cels on 0 and 2 and its
    /// linked copy, which stand empty from 4 on.
    ({EditorSessionManager s, List<LayerId> from, List<LayerId> onto})
    rows() {
      late LayerId row;
      late LayerId copy;
      final from = <LayerId>[];
      final s = sessionOf((s) {
        row = drawingRow(s, [2]);
        copy = linkedBeside(s, row);
        s.selectLayer(copy);
        from
          ..add(drawingRow(s, const []))
          ..add(drawingRow(s, const []));
      });
      s.clearFrameRangeSelection();
      final order = [for (final each in s.layers) each.id];
      List<LayerId> asShown(List<LayerId> rows) =>
          [...rows]..sort((a, b) => order.indexOf(a) - order.indexOf(b));
      return (s: s, from: asShown(from), onto: asShown([row, copy]));
    }

    void expectOneBank(EditorSessionManager s, List<LayerId> linked) {
      final [Layer a, Layer b] = [
        for (final row in linked) s.requireActiveCut.layers.byId(row)!,
      ];
      expect(a.frames, b.frames);
      for (final row in [a, b]) {
        for (final block in row.timeline.values) {
          expect(row.frameById(block.frameId!), isNotNull);
        }
      }
    }

    test('carried onto them, each stands in its row with its picture', () {
      final (:s, :from, :onto) = rows();
      final reds = [for (final row in from) redAt(s, row, 0)];
      final before = s.requireActiveCut.layers;
      sweep(s, from.first, from: 0, to: 0, over: from.last);
      drag(s, from.first, onto: onto.first, frames: 6);
      s.rangeMove.endFrameRangeMoveDrag();

      expectOneBank(s, onto);
      expect([for (final row in onto) redAt(s, row, 6)], reds);
      s.historyManager.undo();
      expect(s.requireActiveCut.layers, before);
      expect([for (final row in from) redAt(s, row, 0)], reds);
      s.historyManager.redo();
      expectOneBank(s, onto);
      expect([for (final row in onto) redAt(s, row, 6)], reds);
    });

    test('pasted on them, each stands in its row with its picture', () {
      final (:s, :from, :onto) = rows();
      final reds = [for (final row in from) redAt(s, row, 0)];
      final before = s.requireActiveCut.layers;
      sweep(s, from.first, from: 0, to: 0, over: from.last);
      TimelineToolbarPanelContext(s).copyFrame();
      s.clearFrameRangeSelection();
      sweep(s, onto.first, from: 6, to: 6, over: onto.last);
      TimelineToolbarPanelContext(s).pasteIndependentFrame();

      expectOneBank(s, onto);
      expect([for (final row in onto) redAt(s, row, 6)], reds);
      s.historyManager.undo();
      expect(s.requireActiveCut.layers, before);
    });

    test('made on them, each stands in its row', () {
      final (:s, from: _, :onto) = rows();
      final before = s.requireActiveCut.layers;
      sweep(s, onto.first, from: 6, to: 6, over: onto.last);
      expect(s.cellInstances.createInstancesForSelection(), isTrue, reason: '⛔premise');

      expectOneBank(s, onto);
      final made = {
        for (final row in onto)
          s.requireActiveCut.layers.byId(row)!.timeline[6]?.frameId,
      };
      expect(made, hasLength(2));
      expect(made, isNot(contains(null)));
      s.historyManager.undo();
      expect(s.requireActiveCut.layers, before);
    });
  });

  group('🚨a band over the conte of two cuts linked with each other', () {
    /// The conte's blocks from the first cut's frame [from] to the second's
    /// first, onto the row synced on the conte.
    void trades({required int from, bool oneCel = false}) {
      late LayerId conte;
      late LayerId mirror;
      final s = sessionOf((s) {
        conte = conteRow(s, [2, 4]);
        mirror = mirrorsOn(s, conte, 1).single;
      });
      final first = s.requireActiveCut.id;
      final layers = CelLayers(
        nodes: const [CelLayer.first, CelLayer(number: 2)],
      );
      // The conte's every cel holds two.
      final row = s.requireActiveCut.layers.byId(conte)!;
      s.repository.replaceLayer(
        layer: rowWithLayersHung(row, {
          for (final cel in row.frames) cel.id: layers,
        }),
      );
      for (final (n, cel) in row.frames.indexed) {
        s.pixelEditing.coordinator!.restoreSurfaceSnapshot(
          s.brushFrameKeyForCut(
            s.requireActiveCut,
            conte,
            PictureId.at(cel.id, 2),
          ),
          aCelFilled(s.requireActiveCut.canvasSize, [200 + n, 0, 0, 255]),
        );
      }
      s.cutClipboard.copy();
      s.cutClipboard.pasteLinked();
      final second = s.requireActiveCut.id;
      expect(second, isNot(first), reason: '⛔premise');
      final its = s.requireActiveCut.layers.singleWhere(
        (each) =>
            each.kind == LayerKind.storyboard &&
            each.attachedToLayerId == null,
      );
      if (oneCel) {
        // Its last block shows the first cut's first cel.
        s.repository.replaceLayer(
          layer: its.copyWith(
            timeline: {
              ...its.timeline,
              4: TimelineExposure.drawing(
                row.frames.first.id,
                length: its.timeline[4]!.length!,
              ),
            },
          ),
        );
      }

      /// By cel: how many layers it lists, and the red of each.
      Map<FrameId, List<int>> held(CutId cut) => {
        for (final each in cutOf(s, cut).layers)
          for (final cel in each.frames)
            cel.id: [
              for (final picture in picturesOf(cel))
                redOf(
                  s,
                  s.brushFrameKeyForCut(cutOf(s, cut), each.id, picture),
                ),
            ],
      };
      final before = held(first);
      expect(held(second), before, reason: '⛔premise: one bank');

      final track = s.activeTrack.id;
      final grabbed = LayerRowAddress(trackConteRowId(track, seat: 0));
      final entries = s.projectSettings.axisForTrack(track).entries;
      s.trackFrameRangeSelection.value = TrackFrameRangeSelection(
        trackId: track,
        anchorRow: grabbed,
        rows: [grabbed],
        startFrame: entries.first.startFrame + from,
        endFrameExclusive: oneCel
            ? entries[1].startFrame + entries[1].duration
            : entries[1].startFrame + 2,
      );
      expect(
        s.rangeMove.beginTrackRangeMoveDrag(grabbed.layerId),
        isTrue,
        reason: '⛔premise',
      );
      s.rangeMove.updateFrameRangeMoveDrag(
        frameDelta: 0,
        targetLayerId: trackConteRowId(track, seat: 1),
      );
      s.rangeMove.endFrameRangeMoveDrag();

      final after = held(first);
      expect(after, isNot(before), reason: 'traded');
      expect(held(second), after);
      expect(
        after.values.map((reds) => reds.join(' ')),
        unorderedEquals(before.values.map((reds) => reds.join(' '))),
        reason: 'a cel lists the layers of the picture hung in it',
      );
      expect(cutOf(s, first).layers.byId(mirror), isNotNull);
      s.historyManager.undo();
      expect(held(first), before);
      expect(held(second), before);
    }

    test('trades a cel both show once', () => trades(from: 0, oneCel: true));
    test('and a cel of each', () => trades(from: 4));
  });
}
