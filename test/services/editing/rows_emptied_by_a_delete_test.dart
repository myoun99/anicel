import 'package:collection/collection.dart' show IterableExtension;
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cel_owners.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/editing/rows_emptied_by_a_delete.dart';

/// Which rows are asked about, of files nobody has made with the app here:
/// the ones 1.0.1 did make are
/// `a_file_that_kept_a_deleted_rows_pictures_offers_them_back_test.dart`'s.
void main() {
  Layer row(String id, List<String> cels) => Layer(
    id: LayerId(id),
    name: id,
    frames: [for (final cel in cels) Frame(id: FrameId(cel), duration: 1)],
    timeline: const {},
  );

  BrushFrameKey key(String row, String cel) => BrushFrameKey(
    projectId: const ProjectId('p'),
    trackId: const TrackId('t'),
    cutId: const CutId('c'),
    layerId: LayerId(row),
    pictureId: PictureId.first(FrameId(cel)),
  );

  /// What is asked of a cut of [rows] whose file holds [cels].
  List<EmptiedRow> asked(List<Layer> rows, List<BrushFrameKey> cels) {
    final project = Project(
      id: const ProjectId('p'),
      name: 'p',
      tracks: [
        Track(
          id: const TrackId('t'),
          name: 't',
          cuts: [
            Cut(
              id: const CutId('c'),
              name: 'c',
              layers: rows,
              duration: 24,
              canvasSize: const CanvasSize(width: 64, height: 36),
            ),
          ],
        ),
      ],
      createdAt: DateTime(2027),
    );
    final owners = CelOwners(project);
    return rowsEmptiedByADelete(
      project,
      owners: owners,
      kept: cels.where(owners.stillHold),
      unowned: cels.whereNot(owners.stillHold),
    );
  }

  test('a row with nothing on it is given what a deleted row left of its '
      'cels', () {
    final [found] = asked([row('b', ['1', '2'])], [key('a', '1')]);
    expect(found.row.id, const LayerId('b'));
    expect(found.pictures, [(key('a', '1'), key('b', '1'))]);
  });

  test('🎯a picture taken off a row that is still there is not brought back '
      'to another', () {
    // Unlinked from one another once, the two name their cels alike.
    expect(
      asked([row('a', ['2']), row('b', ['1'])], [key('a', '1')]),
      isEmpty,
    );
  });

  test('of two deleted rows, the one that left more of its cels', () {
    final fewer = [key('x', '1')];
    final more = [key('y', '1'), key('y', '2')];
    for (final left in [[...fewer, ...more], [...more, ...fewer]]) {
      final [found] = asked([row('b', ['1', '2'])], left);
      expect(found.pictures, [
        (key('y', '1'), key('b', '1')),
        (key('y', '2'), key('b', '2')),
      ]);
    }
  });

  test('🎯two rows that lost one picture each ask for it', () {
    expect(
      asked([row('b', ['1']), row('c', ['1'])], [key('a', '1')]),
      [
        isA<EmptiedRow>().having((it) => it.pictures, 'its picture', [
          (key('a', '1'), key('b', '1')),
        ]),
        isA<EmptiedRow>().having((it) => it.pictures, 'its picture', [
          (key('a', '1'), key('c', '1')),
        ]),
      ],
    );
  });

  test('🎯some of its cels, where it shows none the deleted row left', () {
    final [found] = asked(
      [row('b', ['1', '2'])],
      [key('b', '1'), key('a', '2')],
    );
    expect(found.pictures, [(key('a', '2'), key('b', '2'))]);
    expect(
      asked(
        [row('b', ['1', '2'])],
        [key('b', '1'), key('a', '1'), key('a', '2')],
      ),
      isEmpty,
      reason: 'they were let go of one another before: 2 was rubbed out',
    );
  });

  test('none of a deleted row whose cels no row names', () {
    expect(asked([row('b', ['1'])], [key('a', '7')]), isEmpty);
  });
}
