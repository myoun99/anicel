import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/cel_owners.dart';
import 'package:anicel/src/models/conte/conte_ink_keys.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/timesheet_ink_keys.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/editing/default_cut_helpers.dart'
    show createBareCut;
import 'package:flutter_test/flutter_test.dart';

import '../helpers/a_row_of_a_kind_unread.dart';
import '../helpers/a_track_of_a_kind_unread.dart';

/// 🗣️keep-every-save-light-and-every-file-small-Q3 (유저 2026-12-03,
/// 「행 · 그림도 같은 법으로」 — 「지우고 저장한건 사라져야 정상임」): a
/// drawing is held while the row its key names, in its cut, lists it
/// ([CelOwners]) — what an open prunes by and a save asks.
void main() {
  Frame picture(String id) =>
      Frame(id: FrameId(id), duration: 1);

  Layer row(String id, List<String> pictures, {bool shown = true}) => Layer(
    id: LayerId(id),
    name: id,
    frames: [for (final id in pictures) picture(id)],
    timeline: shown ? null : const {},
  );

  /// The default project, its first cut holding [rows] and a second cut
  /// [other] holding [otherRows]; its first track's S rows [seRows].
  Project projectOf(
    List<Layer> rows, {
    List<Layer> otherRows = const [],
    List<Layer> seRows = const [],
  }) {
    final project = createDefaultProject();
    final track = project.tracks.first;
    final cut = track.cuts.first;
    return project.copyWith(
      tracks: [
        track.copyWith(
          cuts: [
            cut.copyWith(layers: rows),
            createBareCut(
              cutId: const CutId('other'),
              name: 'other',
            ).copyWith(layers: otherRows),
          ],
          seLayers: seRows,
        ),
        ...project.tracks.skip(1),
      ],
    );
  }

  Track trackOf(Project project) => project.tracks.first;
  Cut cutOf(Project project) => trackOf(project).cuts.first;

  BrushFrameKey keyOf(
    Project project,
    String layer,
    String frame, {
    CutId? cut,
  }) => BrushFrameKey(
    projectId: project.id,
    trackId: trackOf(project).id,
    cutId: cut ?? cutOf(project).id,
    layerId: LayerId(layer),
    frameId: FrameId(frame),
  );

  test('🎯a picture its row lists is held; one the row let go of is not',
      () {
    final project = projectOf([
      row('a', ['f1']),
    ]);
    final owners = CelOwners(project);

    expect(owners.stillHold(keyOf(project, 'a', 'f1')), isTrue);
    expect(
      owners.stillHold(keyOf(project, 'a', 'f2')),
      isFalse,
      reason: 'its last block deleted, the row lists it no more (F-136)',
    );
  });

  test('🎯a picture of a row gone from its cut is not held — though its '
      'cut stands', () {
    final project = projectOf([
      row('a', ['f1']),
    ]);

    expect(
      CelOwners(project).stillHold(keyOf(project, 'gone', 'f1')),
      isFalse,
    );
  });

  test('a row is asked in its own cut — the same row and picture in '
      'another cut do not hold it', () {
    final project = projectOf(
      [row('a', const [])],
      otherRows: [
        row('a', ['f1']),
      ],
    );
    final owners = CelOwners(project);

    expect(owners.stillHold(keyOf(project, 'a', 'f1')), isFalse);
    expect(
      owners.stillHold(keyOf(project, 'a', 'f1', cut: const CutId('other'))),
      isTrue,
    );
  });

  test('a picture its row lists and no block shows is the row\'s still — '
      'held', () {
    final project = projectOf([
      row('a', ['still'], shown: false),
    ]);

    expect(
      cutOf(project).layers.single.timeline,
      isEmpty,
      reason: '⛔premise: no block shows it',
    );
    expect(CelOwners(project).stillHold(keyOf(project, 'a', 'still')), isTrue);
  });

  test('a cut\'s track rows are its rows: a picture its track\'s S row or '
      'transition row lists, keyed in the cut, is held', () {
    final base = projectOf(
      const [],
      seRows: [
        row('se', ['s1']),
      ],
    );
    final track = trackOf(base);
    final transition = track.transitionLayer.copyWith(frames: [picture('t1')]);
    final project = base.copyWith(
      tracks: [
        track.copyWith(transitionLayer: transition),
        ...base.tracks.skip(1),
      ],
    );
    final owners = CelOwners(project);

    expect(owners.stillHold(keyOf(project, 'se', 's1')), isTrue);
    expect(owners.stillHold(keyOf(project, 'se', 's2')), isFalse);
    expect(owners.stillHold(keyOf(project, transition.id.value, 't1')), isTrue);
    expect(
      owners.stillHold(keyOf(project, transition.id.value, 't2')),
      isFalse,
    );
  });

  test('🎯a row of a kind this build has no word for holds every picture '
      'under its name — which it lists is in what the file wrote, and the '
      'row goes back as it came', () {
    final project = projectOf(
      [aRowOfAKindUnread(id: 'holo'), row('a', ['f1'])],
      seRows: [aRowOfAKindUnread(id: 'holo-s')],
    );
    final owners = CelOwners(project);

    expect(owners.stillHold(keyOf(project, 'holo', 'h1')), isTrue);
    expect(owners.stillHold(keyOf(project, 'holo', 'h2')), isTrue);
    expect(owners.stillHold(keyOf(project, 'holo-s', 's1')), isTrue);
    expect(owners.stillHold(keyOf(project, 'a', 'h1')), isFalse);
    expect(
      owners.stillHold(
        keyOf(project, 'holo', 'h1', cut: const CutId('other')),
      ),
      isFalse,
    );
  });

  test('🎯a track of a kind this build has no word for holds every picture '
      'under its name, and a sheet\'s ink of a cut no track read holds — its '
      'cuts are in what its file wrote', () {
    final read = projectOf([
      row('a', ['f1']),
    ]);
    final project = read.copyWith(
      tracks: [...read.tracks, aTrackOfAKindUnread(id: 'holo-track')],
    );
    final owners = CelOwners(project);

    expect(
      owners.stillHold(
        BrushFrameKey(
          projectId: project.id,
          trackId: const TrackId('holo-track'),
          cutId: const CutId('holo-cut'),
          layerId: const LayerId('h'),
          frameId: const FrameId('h1'),
        ),
      ),
      isTrue,
    );
    expect(
      owners.stillHold(timesheetInkPageKey(const CutId('holo-cut'), 0)),
      isTrue,
    );
    expect(
      owners.stillHold(conteInkRowKey(const CutId('holo-cut'), 'ink')),
      isTrue,
    );
    // What the tracks this build reads hold is asked as ever.
    expect(owners.stillHold(keyOf(project, 'a', 'f2')), isFalse);
    expect(
      owners.stillHold(conteInkRowKey(cutOf(project).id, 'no block')),
      isFalse,
    );
    expect(
      CelOwners(read).stillHold(
        timesheetInkPageKey(const CutId('holo-cut'), 0),
      ),
      isFalse,
    );
  });

  test('a cut gone takes its rows\' pictures', () {
    final project = projectOf([
      row('a', ['f1']),
    ]);

    expect(
      CelOwners(project).stillHold(
        keyOf(project, 'a', 'f1', cut: const CutId('gone')),
      ),
      isFalse,
    );
  });

  test('a sheet\'s ink is the cut\'s, whatever its row and picture name', () {
    final project = projectOf(const []);
    final owners = CelOwners(project);

    expect(owners.stillHold(timesheetInkPageKey(cutOf(project).id, 0)), isTrue);
    expect(
      owners.stillHold(timesheetInkPageKey(const CutId('gone'), 0)),
      isFalse,
    );
  });
}
