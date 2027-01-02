import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/cut_sync.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_link_registry.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/project_timeline.dart';
import 'package:anicel/src/models/timeline_id.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/editing/sheet_papers.dart';
import 'package:flutter_test/flutter_test.dart';

/// The cut each cut's envelope is written under ([SheetPapers.envelopeOf]).
void main() {
  const a = CutId('a');
  const x = CutId('x');
  const y = CutId('y');
  const b = CutId('b');

  LayerId row(String name, CutId cut) => LayerId('${cut.value}-$name');

  /// [cuts] by their timelines, each with a row `A` and those [more] names
  /// its cuts of — each name one layer of them all — and [x] and [y] one
  /// cut, as the pairs of [syncs] are.
  Project project(
    List<List<CutId>> cuts, {
    Map<String, List<CutId>> more = const {},
    List<List<CutId>> syncs = const [
      [x, y],
    ],
  }) {
    final rows = {
      'A': [for (final timeline in cuts) ...timeline],
      ...more,
    };
    final trackOf = {
      for (final (at, timeline) in cuts.indexed)
        for (final cut in timeline) cut: TrackId('track-$at'),
    };
    final timelines = [
      for (final (at, timeline) in cuts.indexed)
        ProjectTimeline(
          id: TimelineId('timeline-$at'),
          number: at + 1,
          name: '',
          tracks: [
            Track(
              id: TrackId('track-$at'),
              name: 'V',
              cuts: [
                for (final cut in timeline)
                  Cut(
                    id: cut,
                    name: cut.value,
                    duration: 10,
                    canvasSize: const CanvasSize(width: 32, height: 32),
                    layers: [
                      for (final MapEntry(key: name, value: holders)
                          in rows.entries)
                        if (holders.contains(cut))
                          Layer(
                            id: row(name, cut),
                            name: name,
                            frames: const [],
                          ),
                    ],
                  ),
              ],
            ),
          ],
        ),
    ];
    return Project(
      id: const ProjectId('papers'),
      name: 'papers',
      createdAt: DateTime.utc(2027),
      tracks: timelines.first.tracks,
    ).copyWith(
      timelines: timelines,
      linkRegistry: LayerLinkRegistry(
        groups: [
          for (final MapEntry(key: name, value: holders) in rows.entries)
            LayerLinkGroup(
              id: name,
              members: [
                for (final cut in holders)
                  LayerLinkMember(
                    trackId: trackOf[cut]!,
                    cutId: cut,
                    layerId: row(name, cut),
                  ),
              ],
            ),
        ],
        syncs: [
          for (final cuts in syncs) CutSync(id: 'sync-$cuts', cuts: cuts),
        ],
      ),
    );
  }

  Map<CutId, CutId> envelopes(Project project) {
    final papers = SheetPapers(project);
    return {for (final cut in papers.cuts) cut: papers.envelopeOf(cut)};
  }

  // ↩️The cut in the other timeline was asked for the cuts IT shares every
  // row with, and wrote under the cut it is one with; that one writes under
  // another. A file opened again had the writing there, and the cuts of the
  // second timeline showed a blank envelope (2027-01-02).
  test('🎯a cut of two timelines has one envelope, where it shares a row more '
      'in one of them', () {
    expect(
      envelopes(project([
        [a, x],
        [y, b],
      ], more: {'B': [y, b]})),
      {a: a, x: a, y: a, b: a},
    );
  });

  test('…whichever stands first, and an envelope is written under a cut whose '
      'own it is', () {
    const all = [a, x, y, b];
    Iterable<List<CutId>> orders(List<CutId> of) => of.isEmpty
        ? [const []]
        : [
            for (final first in of)
              for (final rest in orders([
                for (final cut in of)
                  if (cut != first) cut,
              ]))
                [first, ...rest],
          ];
    Iterable<List<CutId>> some(List<CutId> of) => [
      for (var held = 0; held < 1 << of.length; held += 1)
        [
          for (final (at, cut) in of.indexed)
            if (held & 1 << at != 0) cut,
        ],
    ].where((cuts) => cuts.length > 1);

    for (final order in orders(all)) {
      for (final inTheFirst in [1, 2, 3]) {
        final cuts = [order.sublist(0, inTheFirst), order.sublist(inTheFirst)];
        for (final syncs in [
          [
            [x, y],
          ],
          [
            [x, y],
            [a, b],
          ],
        ]) {
          if (syncs.any(
            (sync) => cuts.any((each) => sync.every(each.contains)),
          )) {
            continue;
          }
          for (final sharers in some(all)) {
            final papers = envelopes(
              project(cuts, more: {'B': sharers}, syncs: syncs),
            );
            final told = '$cuts, $syncs one, $sharers share more: $papers';
            for (final [one, other] in syncs) {
              expect(papers[one], papers[other], reason: told);
            }
            for (final paper in papers.values) {
              expect(papers[paper], paper, reason: told);
            }
          }
        }
      }
    }
  });
}
