import 'package:flutter_test/flutter_test.dart';
import '../helpers/run_edge_fixtures.dart';
import 'package:anicel/src/models/attached_layer_resolve.dart';
import 'package:anicel/src/models/attached_mode.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';

Layer baseLayer(Map<int, (String, int)> blocks, {bool ghostAt1 = false}) {
  final frameIds = <String>{for (final b in blocks.values) b.$1};
  return Layer(
    id: const LayerId('base'),
    name: 'base',
    frames: [
      for (final id in frameIds)
        Frame(id: FrameId(id), duration: 1),
    ],
    timeline: {
      for (final entry in blocks.entries)
        entry.key: TimelineExposure.drawing(
          FrameId(entry.value.$1),
          length: entry.value.$2,
        ),
      if (ghostAt1)
        1: TimelineExposure.drawing(
          FrameId(blocks.values.first.$1),
          length: 1,
          ghostOf: endHoldGhost,
        ),
    },
  );
}

Layer syncedAttach({
  Map<FrameId, FrameId> links = const {},
  List<Frame> frames = const [],
}) {
  return Layer(
    id: const LayerId('mirror'),
    name: '+1',
    frames: frames,
    timeline: const {},
    attachedToLayerId: const LayerId('base'),
    attachedMode: AttachedMode.synced,
    baseFrameLinks: links,
  );
}

Cut cutOf(List<Layer> layers) => Cut(
  id: const CutId('cut'),
  name: 'cut',
  duration: 24,
  canvasSize: const CanvasSize(width: 100, height: 100),
  layers: layers,
);

void main() {
  test('adds one deterministic cel + link per unlinked base cel', () {
    final cut = cutOf([baseLayer({0: ('a', 1), 2: ('b', 2)}), syncedAttach()]);
    final next = cutWithReconciledAttachedMirrors(cut);
    final mirror = next.layers.last;
    expect(mirror.frames, hasLength(2));
    expect(mirror.baseFrameLinks, hasLength(2));
    expect(
      mirror.baseFrameLinks[const FrameId('a')],
      attachedMirrorCelId(const LayerId('mirror'), const FrameId('a')),
    );
    // Deterministic: reconciling an equal input mints the identical ids.
    final again = cutWithReconciledAttachedMirrors(cut);
    expect(again.layers.last.baseFrameLinks, mirror.baseFrameLinks);
    // The base row itself is untouched.
    expect(identical(next.layers.first, cut.layers.first), isTrue);
  });

  // A cel that left the base by another name has its picture kept for it
  // under the id its old name would mint ([mirrorKeepingCelsBy]) — on the
  // rows that showed it, which this one may not be.
  test('a new cel takes no id another use of the row keeps a picture under',
      () {
    final next = cutWithReconciledAttachedMirrors(
      cutOf([baseLayer({0: ('a', 1)}), syncedAttach()]),
      mirrorGroupOf: (_) => (
        mintedUnder: const LayerId('first'),
        others: [
          syncedAttach(
            links: {
              const FrameId('a-by-now'): attachedMirrorCelId(
                const LayerId('first'),
                const FrameId('a'),
              ),
            },
          ),
        ],
      ),
    );

    expect(
      next.layers.last.baseFrameLinks[const FrameId('a')],
      attachedMirrorCelId(
        const LayerId('first'),
        attachedMirrorCelId(const LayerId('first'), const FrameId('a')),
      ),
    );
  });

  test('a complete cut passes through IDENTICALLY (no-op identity)', () {
    final once = cutWithReconciledAttachedMirrors(
      cutOf([baseLayer({0: ('a', 1)}), syncedAttach()]),
    );
    final twice = cutWithReconciledAttachedMirrors(once);
    expect(identical(twice, once), isTrue);
  });

  test('orphan links stay untouched; ghost entries never mint links', () {
    final orphanLink = {
      const FrameId('gone'): const FrameId('mirror-gone'),
    };
    final cut = cutOf([
      baseLayer({0: ('a', 1)}, ghostAt1: true),
      syncedAttach(links: orphanLink),
    ]);
    final next = cutWithReconciledAttachedMirrors(cut);
    final mirror = next.layers.last;
    // 'gone' orphan kept; 'a' added; the ghost minted nothing extra.
    expect(mirror.baseFrameLinks.keys.toSet(), {
      const FrameId('gone'),
      const FrameId('a'),
    });
    // No cel resurrected for the orphan (no base cel needs it).
    expect(
      mirror.frames.map((f) => f.id),
      isNot(contains(const FrameId('mirror-gone'))),
    );
  });

  test('re-materializes a MISSING cel under its existing link id', () {
    final cut = cutOf([
      baseLayer({0: ('a', 1)}),
      // Link exists but the Frame object is missing.
      syncedAttach(links: {const FrameId('a'): const FrameId('m-a')}),
    ]);
    final next = cutWithReconciledAttachedMirrors(cut);
    final mirror = next.layers.last;
    expect(mirror.frames.single.id, const FrameId('m-a'));
    expect(mirror.baseFrameLinks[const FrameId('a')], const FrameId('m-a'));
  });

  test('FREE attach rows and plain layers are never touched', () {
    final free = Layer(
      id: const LayerId('free'),
      name: 'f',
      frames: const [],
      attachedToLayerId: const LayerId('base'),
      attachedMode: AttachedMode.free,
    );
    final cut = cutOf([baseLayer({0: ('a', 1)}), free]);
    expect(identical(cutWithReconciledAttachedMirrors(cut), cut), isTrue);
  });

  test('🚨what a write gave a synced attach row is what its undo takes back '
      '— each link, and a cel only where it came with one '
      '(undo-leaves-empty-mirror-cels-on-a-synced-attach-row)', () {
    Project projectOf(Cut cut) => Project(
      id: const ProjectId('project'),
      name: 'project',
      tracks: [
        Track(id: const TrackId('track'), name: 'track', cuts: [cut]),
      ],
      createdAt: DateTime.utc(2026),
    );
    Frame cel(String id) =>
        Frame(id: FrameId(id), duration: 1);
    final before = cutOf([
      baseLayer({0: ('a', 1)}),
      syncedAttach(frames: [cel('kept')]),
    ]);
    final written = {
      const FrameId('a'): const FrameId('kept'),
      const FrameId('b'): const FrameId('m-b'),
    };
    final after = cutOf([
      baseLayer({0: ('a', 1), 2: ('b', 1)}),
      syncedAttach(links: written, frames: [cel('kept'), cel('m-b')]),
    ]);

    final given = attachedMirrorsGiven(projectOf(before), projectOf(after));
    expect({for (final link in given) link.baseCel: link.celCame}, {
      const FrameId('a'): false,
      const FrameId('b'): true,
    });

    // The step's own undo put the base back; the row kept what it was given.
    final undone = cutOf([
      baseLayer({0: ('a', 1)}),
      syncedAttach(links: written, frames: [cel('kept'), cel('m-b')]),
    ]);
    final row = cutWithoutAttachedMirrors(undone, given).layers.last;
    expect(row.baseFrameLinks, isEmpty);
    expect(
      [for (final frame in row.frames) frame.id],
      [const FrameId('kept')],
      reason: 'a cel the row held before the write is not the write\'s',
    );
  });
}
