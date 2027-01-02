import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/attached_mode.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/services/command.dart';
import 'package:anicel/src/services/commands/update_layer_timeline_command.dart';
import 'package:anicel/src/services/project_lookup.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/session/session_row_button_presses.dart';
import 'package:anicel/src/ui/timeline/toolbar_panel_context.dart';

import '../../helpers/a_session_of_painted_rows.dart';
import '../../helpers/conte_track_fixture.dart';
import '../../helpers/pill_row_clipboard.dart';

/// Who still shows a cel, and who holds its bank, is ONE question
/// ([rowsOfItsBankBeside]): the rows linked with its own, in its cut and in
/// the 겸용 ones, a cut shown in several timelines counted once, a row riding
/// its base in time by what it shows. ↩️The door a row is written through
/// counted for itself: a cut that was both a 동기컷 and a 겸용 was covered
/// twice as its row was made the conte, and a block was left showing a cel
/// its bank had not (상담 2027-01-01).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const first = CutId('cut-1');
  const row = conteCelId;

  Project projectOf(EditorSessionManager s) => s.repository.requireProject();

  /// Every row that uses [layer]'s cels, in whichever timeline.
  List<({CutId cutId, Layer layer})> usesOf(
    EditorSessionManager s,
    LayerId layer,
  ) {
    final project = projectOf(s);
    return [
      for (final member in project.linkRegistry
          .groupOf(cutId: first, layerId: layer)!
          .members)
        (
          cutId: member.cutId,
          layer: requireLayer(
            project,
            cutId: member.cutId,
            layerId: member.layerId,
          ),
        ),
    ];
  }

  Set<FrameId> shownOn(Layer row) => {
    for (final block in row.timeline.values) ?block.frameId,
  };

  /// One bank on every row, holding each cel once and every one a block
  /// shows.
  void expectOneBank(List<({CutId cutId, Layer layer})> uses) {
    for (final (:cutId, :layer) in uses) {
      expect(layer.frames, uses.first.layer.frames, reason: '$cutId');
      final bank = [for (final cel in layer.frames) cel.id];
      expect(bank.toSet(), hasLength(bank.length), reason: '$cutId');
      expect(bank, containsAll(shownOn(layer)), reason: '$cutId');
    }
  }

  void open(EditorSessionManager s, int timeline) {
    s.timelineVerbs.openTimeline(projectOf(s).timelines[timeline].id);
    s.clearFrameRangeSelection();
  }

  /// cut-1 alone with its one row, shown in two timelines and linked with a
  /// second cut of its own — the sync made first, or the 겸용.
  ({EditorSessionManager s, CutId synced, CutId linked}) bothWays({
    required bool syncFirst,
    void Function(EditorSessionManager s)? prepared,
  }) {
    final project = conteTrackProject();
    final s = EditorSessionManager(
      initialProject: project.copyWith(
        tracks: [
          for (final track in project.tracks)
            track.copyWith(
              cuts: [
                for (final cut in track.cuts)
                  cut.copyWith(
                    layers: [
                      for (final layer in cut.layers)
                        if (layer.kind != LayerKind.storyboard) layer,
                    ],
                  ),
              ],
            ),
        ],
      ),
    );
    addTearDown(s.dispose);
    prepared?.call(s);
    void copyTheCut() {
      s.selectGlobalFrame(1);
      s.selectTrackRow(conteTrackId);
      StoryboardToolbarPanelContext(s).copyFrame();
    }

    CutId pasted(Set<CutId> before) => projectOf(s).tracks.single.cuts
        .map((cut) => cut.id)
        .singleWhere((id) => !before.contains(id));
    Set<CutId> here() => {
      for (final cut in projectOf(s).tracks.single.cuts) cut.id,
    };
    CutId syncs() {
      copyTheCut();
      s.timelineVerbs.addTimeline();
      final before = here();
      StoryboardToolbarPanelContext(s).pasteLinkedFrame();
      final made = pasted(before);
      open(s, 0);
      return made;
    }

    CutId links() {
      copyTheCut();
      final before = here();
      StoryboardToolbarPanelContext(s).pasteLinkedFrame();
      return pasted(before);
    }

    late CutId synced;
    late CutId linked;
    if (syncFirst) {
      synced = syncs();
      linked = links();
    } else {
      linked = links();
      synced = syncs();
    }
    final registry = projectOf(s).linkRegistry;
    expect(registry.syncOf(first)?.cuts, [first, synced], reason: '⛔premise');
    expect(
      {for (final (:cutId, layer: _) in usesOf(s, row)) cutId},
      {first, synced, linked},
      reason: '⛔premise',
    );
    return (s: s, synced: synced, linked: linked);
  }

  Cut cutOf(EditorSessionManager s, CutId id) =>
      requireCut(projectOf(s), id);

  for (final syncFirst in [true, false]) {
    final order = syncFirst ? 'sync first' : '겸용 first';

    for (final pressed in [0, 1]) {
      test('🚨an empty row made the conte of a cut in two timelines and of one '
          'linked with it, $order, from ${pressed == 0 ? 'the one' : 'the '
                    'other'}: one bank, and a cel in it for every block', () {
        final (:s, :synced, :linked) = bothWays(syncFirst: syncFirst);
        final at = [first, linked][pressed];
        final there = usesOf(s, row)
            .firstWhere((use) => use.cutId == at)
            .layer
            .id;
        final was = [for (final (cutId: _, :layer) in usesOf(s, row)) layer];
        expect(was.map(shownOn), everyElement(isEmpty), reason: '⛔premise');
        s.selectCut(at);

        s.layerSwitches.changeLayerKind(there, LayerKind.storyboard);

        void turned() {
          final uses = usesOf(s, row);
          expectOneBank(uses);
          for (final (:cutId, :layer) in uses) {
            expect(layer.kind, LayerKind.storyboard, reason: '$cutId');
            expect(shownOn(layer), hasLength(1), reason: '$cutId');
          }
          expect(
            uses.first.layer.frames,
            hasLength(2),
            reason: 'a panel a cut, the one in two timelines one',
          );
        }

        turned();
        s.historyManager.undo();
        expect([for (final (cutId: _, :layer) in usesOf(s, row)) layer], was);
        s.historyManager.redo();
        turned();
      });
    }

    for (final goes in ['both', 'the one', 'the other']) {
      test('🚨a cel shown in a cut in two timelines and in one linked with it, '
          '$order, let go of in $goes: in the bank while a row shows it', () {
        final (:s, :synced, :linked) = bothWays(syncFirst: syncFirst);
        s.selectCut(first);
        s.selectLayer(row);
        s.selectFrameIndex(0);
        s.createDrawingAtCurrentFrame();
        final block = cutOf(s, first).layers.byId(row)!.timeline[0]!;
        final there = usesOf(s, row)
            .firstWhere((use) => use.cutId == linked)
            .layer;
        s.repository.replaceLayer(layer: there.copyWith(timeline: {0: block}));
        final cel = block.frameId!;
        final was = [for (final (cutId: _, :layer) in usesOf(s, row)) layer];
        expect(was.map(shownOn), everyElement({cel}), reason: '⛔premise');
        expectOneBank(usesOf(s, row));

        final edits = [
          for (final (cutId, id) in [(first, row), (linked, there.id)])
            if (goes == 'both' || (goes == 'the one') == (cutId == first))
              (
                before: requireLayer(projectOf(s), cutId: cutId, layerId: id),
                after: requireLayer(
                  projectOf(s),
                  cutId: cutId,
                  layerId: id,
                ).copyWith(timeline: {}),
              ),
        ];
        s.historyManager.execute(
          oneStepOf('let go', [
            for (final (:before, :after) in leavingWhatTheyOrphaned(
              projectOf(s),
              edits,
              standing: first,
            ))
              UpdateLayerTimelineCommand(
                repository: s.repository,
                before: before,
                after: after,
              ),
          ])!,
        );

        void gone() {
          final uses = usesOf(s, row);
          expectOneBank(uses);
          expect(
            uses.first.layer.frames.map((held) => held.id),
            goes == 'both' ? isNot(contains(cel)) : contains(cel),
          );
          for (final (:cutId, :layer) in uses) {
            final left = goes == 'both' ||
                (goes == 'the one') == (cutId != linked);
            expect(shownOn(layer), left ? isEmpty : {cel}, reason: '$cutId');
          }
        }

        gone();
        s.historyManager.undo();
        expect([for (final (cutId: _, :layer) in usesOf(s, row)) layer], was);
        s.historyManager.redo();
        gone();
      });
    }
  }

  test('🚨a cut in two timelines is asked as the one stood in, the one in the '
      'timeline open, or the first of them', () {
    for (final syncFirst in [true, false]) {
      final (:s, :synced, :linked) = bothWays(syncFirst: syncFirst);
      s.timelineVerbs.addTimeline();
      const none = CutId('none');
      for (final (timeline, standing, once) in [
        (0, none, first),
        (0, synced, synced),
        (1, none, synced),
        (1, first, first),
        (2, none, first),
        (2, synced, synced),
      ]) {
        open(s, timeline);
        for (final cuts in [
          [first, synced, linked],
          [linked, synced, first],
        ]) {
          expect(
            eachSyncOnce(projectOf(s), cuts, standing: standing),
            {once, linked},
            reason: '$timeline open, in $standing',
          );
        }
      }
    }
  });

  /// A row riding its base in time, and a free one linked with it: both show
  /// two cels.
  ({EditorSessionManager s, LayerId synced, LayerId free}) syncedAndFree() {
    late LayerId synced;
    late LayerId free;
    final s = sessionOf((s) {
      final base = drawingRow(s, const [2]);
      synced = mirrorsOn(s, base, 1).single;
      s.selectLayer(base);
      copyRowsWithThePill(s);
      pasteLinkedWithThePill(s);
      free = s.layers
          .lastWhere((row) => row.attachedToLayerId != null && row.id != synced)
          .id;
      SessionRowButtonPresses(s).toggleAttachSynced(free);
    });
    expect(
      shownRow(s, free).attachedMode,
      AttachedMode.free,
      reason: '⛔premise',
    );
    expect(
      shownRow(s, synced).attachedMode,
      AttachedMode.synced,
      reason: '⛔premise',
    );
    return (s: s, synced: synced, free: free);
  }

  test('🚨a cel a row riding its base in time shows is shared with the free '
      'row linked with it, and is on a frame', () {
    final (:s, :synced, :free) = syncedAndFree();
    final there = s.layerById(free)!;
    final cel = there.timeline[2]!.frameId!;
    // The free row shows it here alone; the synced one by its base's block.
    s
      ..selectLayer(free)
      ..selectFrameIndex(2);
    expect(s.cells.canUnlinkCells, isTrue);
    expect(s.cells.celsUnlinked, [(free, cel)]);

    s.repository.replaceLayer(
      layer: there.copyWith(timeline: {0: there.timeline[0]!}),
    );
    final cut = s.requireActiveCut.id;
    expect(shownOn(s.layerById(free)!), isNot(contains(cel)));
    expect(
      s.digitalSheets.picturesOnNoFrame(cut, [(row: free, cels: {cel})]),
      isEmpty,
      reason: 'the synced row shows it',
    );
    expect(shownRow(s, synced).timeline[2]!.frameId, cel, reason: '⛔premise');
  });

  for (final syncFirst in [true, false]) {
    for (final goes in [2, 1]) {
      test('🚨two rows linked in a cut in two timelines, '
          '${syncFirst ? 'sync first' : '겸용 first'}, $goes of them letting go '
          'of a cel: in the bank while a row shows it', () {
        late LayerId twin;
        final (:s, :synced, :linked) = bothWays(
          syncFirst: syncFirst,
          prepared: (s) {
            s
              ..selectCut(first)
              ..selectLayer(row)
              ..selectFrameIndex(0)
              ..createDrawingAtCurrentFrame();
            copyRowsWithThePill(s);
            pasteLinkedWithThePill(s);
            twin = projectOf(s).linkRegistry
                .groupOf(cutId: first, layerId: row)!
                .members
                .singleWhere((member) => member.layerId != row)
                .layerId;
          },
        );
        s.selectCut(first);
        final cel = s.layerById(row)!.timeline[0]!.frameId!;
        final mine = {first, synced};
        for (final (:cutId, :layer) in usesOf(s, row)) {
          if (cutId == linked) {
            s.repository.replaceLayer(layer: layer.copyWith(timeline: {}));
          }
        }
        final was = [for (final (cutId: _, :layer) in usesOf(s, row)) layer];
        expect(usesOf(s, row), hasLength(6), reason: '⛔premise');
        for (final (:cutId, :layer) in usesOf(s, row)) {
          expect(
            shownOn(layer),
            mine.contains(cutId) ? {cel} : isEmpty,
            reason: '⛔premise',
          );
        }

        s.historyManager.execute(
          oneStepOf('let go', [
            for (final (:before, :after) in leavingWhatTheyOrphaned(
              projectOf(s),
              [
                for (final id in [row, twin].take(goes))
                  (
                    before: s.layerById(id)!,
                    after: s.layerById(id)!.copyWith(timeline: {}),
                  ),
              ],
              standing: first,
            ))
              UpdateLayerTimelineCommand(
                repository: s.repository,
                before: before,
                after: after,
              ),
          ])!,
        );

        final uses = usesOf(s, row);
        expectOneBank(uses);
        expect(
          uses.first.layer.frames.map((held) => held.id),
          goes == 2 ? isNot(contains(cel)) : contains(cel),
        );
        s.historyManager.undo();
        expect([for (final (cutId: _, :layer) in usesOf(s, row)) layer], was);
      });
    }
  }

  test('🚨a cel a row riding its base in time shows stays as the free row '
      'linked with it is written without it', () {
    final (:s, :synced, :free) = syncedAndFree();
    final was = [for (final frame in [0, 2]) redAt(s, synced, frame)];
    expect(was, everyElement(isPositive), reason: '⛔premise');
    final before = s.layerById(free)!;
    final cel = before.timeline[2]!.frameId!;
    expect(shownRow(s, synced).timeline[2]!.frameId, cel, reason: '⛔premise');

    s.historyManager.execute(
      UpdateLayerTimelineCommand(
        repository: s.repository,
        before: before,
        after: before.copyWith(
          timeline: {0: before.timeline[0]!},
          frames: [
            for (final held in before.frames)
              if (held.id != cel) held,
          ],
        ),
      ),
    );

    expect([for (final frame in [0, 2]) redAt(s, synced, frame)], was);
    expect(shownRow(s, free).timeline.keys, [0]);
    expect(shownRow(s, free).frameById(cel), isNotNull);
  });
}
