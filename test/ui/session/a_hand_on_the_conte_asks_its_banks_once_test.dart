import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/attached_mode.dart';
import 'package:anicel/src/models/attached_placement.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_conte_row.dart';
import 'package:anicel/src/models/track_frame_range.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/project_repository.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/session/drags/conte_line_ride.dart';
import 'package:anicel/src/ui/session/session_roles.dart';

/// 🚨A HAND ON THE TRACK'S CONTE ASKS WHO HOLDS ITS ROWS' CELS ONCE (관제
/// 2027-01-01, card a-hand-on-the-conte-asks-every-cuts-bank-each-step): the
/// project is written as it lets go, so a step asks nothing of each cut.
/// ↩️Every step asked every cut of the track.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const track = TrackId('t');
  const row = 'over';

  Layer conteRow(int cut, String name, {required bool rides}) => Layer(
    id: LayerId('$name-$cut'),
    name: name,
    kind: LayerKind.storyboard,
    attachedToLayerId: rides ? LayerId('conte-$cut') : null,
    attachedPlacement: AttachedPlacement.above,
    attachedMode: rides ? AttachedMode.free : AttachedMode.synced,
    frames: [Frame(id: FrameId('$name-$cut-cel'), duration: 24)],
    timeline: {
      0: TimelineExposure.drawing(FrameId('$name-$cut-cel'), length: 24),
    },
  );

  /// How often the project is asked for by each of four steps of a hand on
  /// the row riding the conte of [cuts] cuts.
  List<int> askedAStep(int cuts) {
    final project = Project(
      id: const ProjectId('p'),
      name: 'p',
      createdAt: DateTime.utc(2027),
      tracks: [
        Track(
          id: track,
          name: 'V',
          cuts: [
            for (var i = 0; i < cuts; i += 1)
              Cut(
                id: CutId('c$i'),
                name: '$i',
                duration: 24,
                canvasSize: const CanvasSize(width: 32, height: 32),
                layers: [
                  conteRow(i, 'conte', rides: false),
                  conteRow(i, row, rides: true),
                ],
              ),
          ],
        ),
      ],
    );
    final s = EditorSessionManager(initialProject: project);
    addTearDown(s.dispose);
    final over = LayerRowAddress(trackConteRowId(track, seat: 1));
    final repository = _Counted(s.repository.requireProject());
    final ride = ConteLineRide.of(
      TrackFrameRangeSelection(
        trackId: track,
        anchorRow: over,
        rows: [over],
        startFrame: 24,
        endFrameExclusive: 48,
      ),
      project: _ProjectOnly(repository),
      axis: s.projectSettings.axisForTrack(track),
      grab: (row: over.layerId, frame: 24),
    );
    expect(ride, isNotNull, reason: '⛔premise: the row takes the hand');
    return [
      for (final delta in [1, 2, 24, 3])
        () {
          final was = repository.asked;
          ride!.step(delta, hand: delta);
          return repository.asked - was;
        }(),
    ];
  }

  test('🎯a step after the first asks as little of a track of many cuts as '
      'of a few', () {
    final few = askedAStep(3);
    final many = askedAStep(12);

    expect(
      many.first,
      greaterThan(few.first),
      reason: '⛔premise: the first asks of every cut, and is counted',
    );
    expect(many.skip(1), few.skip(1));
  });
}

class _Counted extends ProjectRepository {
  _Counted(Project project) : super(initialProject: project);

  int asked = 0;

  @override
  Project requireProject() {
    asked += 1;
    return super.requireProject();
  }
}

/// A [ProjectAccess] of a repository alone: the ride asks no more of it.
class _ProjectOnly implements ProjectAccess {
  _ProjectOnly(this.repository);

  @override
  final ProjectRepository repository;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      super.noSuchMethod(invocation);
}
