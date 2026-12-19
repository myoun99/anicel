import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_folder.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/models/track_matte.dart';
import 'package:anicel/src/models/track_matte_resolve.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/timeline/layer_row_drag.dart';

/// 🗣️fx-masks-and-mattes-Q1 (유저 2026-12): a row's track matte is a fact of
/// the row — kept in the file, taken along by a copy, let go of where the
/// row it names is not there, as After Effects lets go of it.
void main() {
  Layer row(
    String id, {
    TrackMatte? matte,
    LayerKind kind = LayerKind.animation,
  }) => Layer(
    id: LayerId(id),
    name: id,
    frames: const [],
    timeline: const {},
    kind: kind,
    matte: matte,
  );
  TrackMatte through(String id) => TrackMatte(row: LayerId(id));

  EditorSessionManager open(List<Layer> layers) {
    final session = EditorSessionManager(
      initialProject: Project(
        id: const ProjectId('p'),
        name: 'p',
        createdAt: DateTime.utc(2026, 12, 19),
        tracks: [
          Track(
            id: const TrackId('t'),
            name: 'V',
            cuts: [
              Cut(
                id: const CutId('c'),
                name: 'c',
                duration: 8,
                canvasSize: const CanvasSize(width: 64, height: 36),
                layers: layers,
              ),
            ],
          ),
        ],
      ),
    );
    addTearDown(session.dispose);
    return session;
  }

  Layer layerOf(EditorSessionManager session, String id) =>
      session.requireActiveCut.layers.firstWhere(
        (layer) => layer.id == LayerId(id),
      );

  group('the row keeps it', () {
    test('through its file, read as it was set', () {
      for (final matte in const [
        null,
        TrackMatte(row: LayerId('m')),
        TrackMatte(row: LayerId('m'), byLuminance: true),
        TrackMatte(row: LayerId('m'), inverted: true),
        TrackMatte(row: LayerId('m'), byLuminance: true, inverted: true),
      ]) {
        final kept = row('a', matte: matte);
        final back = Layer.fromJson(kept.toJson());
        expect(back.matte, matte);
        expect(back, kept);
      }
      expect(row('a').toJson(), isNot(contains('matte')));
    });

    test('through a copy that says nothing of it, and off by null', () {
      final kept = row('a', matte: through('m'));
      expect(kept.copyWith(name: 'b').matte, through('m'));
      expect(kept.copyWith(matte: null).matte, isNull);
      expect(kept, isNot(row('a')));
      expect(kept, isNot(row('a', matte: through('n'))));
    });

    test('named again where the rows are: the one it names renamed, or let '
        'go of', () {
      final kept = row(
        'a',
        matte: const TrackMatte(
          row: LayerId('m'),
          byLuminance: true,
          inverted: true,
        ),
      );
      expect(
        kept.namingRows((id) => LayerId('${id.value}2')).matte,
        const TrackMatte(
          row: LayerId('m2'),
          byLuminance: true,
          inverted: true,
        ),
      );
      expect(kept.namingRows((_) => null).matte, isNull);
    });
  });

  group('which rows can lend one', () {
    test('every other row with a picture, as the stack has them', () {
      final a = row('a');
      final rows = [
        row('s', kind: LayerKind.se),
        row('c', kind: LayerKind.storyboard),
        a,
        row('i', kind: LayerKind.image),
        createFolderLayer(id: const LayerId('f'), name: 'f'),
        row('d', kind: LayerKind.instruction),
        row('cam', kind: LayerKind.camera),
      ];
      expect(
        [for (final lent in matteRowsOf(rows, a)) lent.id.value],
        ['c', 'i', 'f'],
      );
    });

    test('a matte naming one that cannot is none', () {
      TrackMatte? seen(String named) {
        final a = row('a', matte: through(named));
        return trackMatteOf([
          a,
          row('m'),
          row('cam', kind: LayerKind.camera),
        ], a);
      }

      expect(seen('m'), through('m'));
      expect(seen('a'), isNull, reason: 'itself');
      expect(seen('cam'), isNull, reason: 'no picture');
      expect(seen('gone'), isNull);
    });
  });

  group('the verbs', () {
    test('set to the row and the way it is, they bank nothing', () {
      final session = open([row('m'), row('a', matte: through('m'))]);
      final steps = session.historyManager.undoCount;
      const a = LayerId('a');
      session.layerSwitches.setLayerMatteRow(a, const LayerId('m'));
      session.layerSwitches.setLayerMatteRow(const LayerId('m'), null);
      session.layerSwitches.setLayerMatteRow(a, a);
      session.layerSwitches.setLayerMatteRow(a, const LayerId('gone'));
      session.layerSwitches.setLayerMatteReading(
        const LayerId('m'),
        inverted: true,
      );
      expect(session.historyManager.undoCount, steps);
      expect(layerOf(session, 'a').matte, through('m'));
    });

    test('the row lent goes out of the picture with the link, and back with '
        'its undo — one already out is left so', () {
      final session = open([row('m'), row('n'), row('a')]);
      const a = LayerId('a');
      session.layerSwitches.setLayerMatteRow(a, const LayerId('m'));
      expect(layerOf(session, 'm').isVisible, isFalse);
      expect(layerOf(session, 'a').isVisible, isTrue);
      expect(layerOf(session, 'n').isVisible, isTrue);

      session.layerSwitches.toggleLayerVisibility(const LayerId('m'));
      expect(
        (layerOf(session, 'm').isVisible, layerOf(session, 'a').matte),
        (true, through('m')),
        reason: 'a press turns it back on, the link as it is',
      );
      session.undo();
      session.undo();
      expect(layerOf(session, 'm').isVisible, isTrue);
      expect(layerOf(session, 'a').matte, isNull);

      session.layerSwitches.toggleLayerVisibility(const LayerId('m'));
      session.layerSwitches.setLayerMatteRow(a, const LayerId('m'));
      session.undo();
      expect(layerOf(session, 'm').isVisible, isFalse);
    });

    test('a deleted row\'s matte is none, and its undo has it back', () {
      final session = open([row('m'), row('a', matte: through('m'))]);
      const a = LayerId('a');
      session.layerSwitches.setLayerMatteReading(a, inverted: true);
      final inverted = through('m').copyWith(inverted: true);
      expect(session.layerSwitches.layerMatteOf(a), inverted);

      session.selectLayer(const LayerId('m'));
      session.layerVerbs.deleteActiveLayer();
      expect(
        session.requireActiveCut.layers.map((layer) => layer.id.value),
        ['a'],
        reason: '⛔premise: the row went',
      );
      expect(session.layerSwitches.layerMatteOf(a), isNull);
      session.undo();
      expect(session.layerSwitches.layerMatteOf(a), inverted);
    });

    test('the sweep takes every one off in ONE undo', () {
      final session = open([
        row('m'),
        row('a', matte: through('m')),
        row('b', matte: through('a')).copyWith(isVisible: false),
      ]);
      final steps = session.historyManager.undoCount;
      session.layerSwitches.clearAllMattes();
      expect(
        session.requireActiveCut.layers.every((layer) => layer.matte == null),
        isTrue,
      );
      expect(session.historyManager.undoCount, steps + 1);
      session.layerSwitches.clearAllMattes();
      expect(session.historyManager.undoCount, steps + 1);
      session.undo();
      expect(layerOf(session, 'a').matte, through('m'));
      expect(layerOf(session, 'b').matte, through('a'));
    });
  });

  test('the light a matte\'s drag raises goes with it, and what another drag '
      'raised is left to that one', () {
    final drags = open([row('m'), row('a')]).layerRowDragVerbs;
    drags.showMatteRow(const LayerId('m'));
    expect(drags.inFlight.value!.onRowTarget, const LayerId('m'));
    drags.clearPlacementCaret();
    expect(drags.inFlight.value, isNotNull, reason: 'a file\'s went, not it');
    drags.showMatteRow(null);
    expect(drags.inFlight.value, isNull);

    const moved = LayerRowDragState(
      subject: LayerRowSubject(LayerId('a')),
      caretSlot: 0,
      legal: true,
    );
    drags.inFlight.value = moved;
    drags.showMatteRow(null);
    expect(drags.inFlight.value, same(moved));
  });
}
