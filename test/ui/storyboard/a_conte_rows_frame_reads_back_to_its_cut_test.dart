import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/storyboard_timeline_layout.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/services/cut_frame_composite_plan.dart'
    show exposedCelIdAt;
import 'package:anicel/src/ui/storyboard_layer_policy.dart';

import '../../helpers/conte_track_fixture.dart';

/// A block of a track's conte row shows its picture by asking the cut it
/// lies in at the frame of that cut's rows it was laid from
/// ([conteOwnFrameAt], F-639) — the laying ([trackConteRowShown]) read
/// back, a cut an O.L arrives into included: its conte starts that many
/// frames in (F-227), and its panels are laid from the cut's start.
void main() {
  test('🚨every block of the row reads back to the cel its cut\'s conte '
      'shows there — a conte that starts 3 frames in included', () {
    final base = conteTrackProject();
    final track = base.tracks.single;
    final cut1 = track.cuts[0];
    final project = base.copyWith(
      tracks: [
        track.copyWith(
          cuts: [
            cut1.copyWith(
              layers: [
                for (final layer in cut1.layers)
                  if (layer.id == const LayerId('cut-1-conte'))
                    layer.copyWith(
                      timeline: {
                        3: const TimelineExposure.drawing(
                          FrameId('p1'),
                          length: 3,
                        ),
                        6: const TimelineExposure.drawing(
                          FrameId('p2'),
                          length: 3,
                        ),
                        9: const TimelineExposure.drawing(
                          FrameId('p3'),
                          length: 3,
                        ),
                      },
                    )
                  else
                    layer,
              ],
            ),
            ...track.cuts.skip(1),
          ],
        ),
      ],
    );
    final entries = buildStoryboardTimelineLayout(project);
    final row = trackConteRowShown(conteTrackId, entries);
    expect(row.timeline, isNotEmpty, reason: '⛔전제: the row lays blocks');
    expect(
      row.timeline.keys.first,
      entries.first.startFrame,
      reason: '⛔전제: the first panel is laid from the cut\'s start',
    );
    for (final MapEntry(key: at, value: block) in row.timeline.entries) {
      final entry = entries.firstWhere(
        (entry) => at >= entry.startFrame && at < entry.endFrame,
      );
      final own = conteOwnFrameAt(entry.cut, at - entry.startFrame);
      expect(own, isNotNull);
      expect(
        exposedCelIdAt(
          cut: entry.cut,
          layerId: const LayerId('cut-1-conte'),
          frameIndex: own!,
        ),
        block.frameId,
        reason: 'the block at film frame $at',
      );
    }
    expect(
      conteOwnFrameAt(entries.last.cut, 0),
      isNull,
      reason: 'a cut with no conte',
    );
  });
}
