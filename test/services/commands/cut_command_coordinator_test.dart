import 'package:flutter_test/flutter_test.dart';
import '../../helpers/run_edge_fixtures.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/services/editing/editing_session_state.dart';
import 'package:anicel/src/models/audio_clip.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/services/brush_frame_store.dart';
import 'package:anicel/src/services/commands/update_layer_timeline_command.dart';
import 'package:anicel/src/models/camera_instruction.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/transform_track.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/cut_metadata.dart';
import 'package:anicel/src/models/sheet_memo_side.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_folder.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/layer_mark.dart';
import 'package:anicel/src/models/layer_process.dart';
import 'package:anicel/src/models/media_asset.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/exposure_memo.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/timesheet_info.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/clipboard/layer_copy_payload.dart';
import 'package:anicel/src/services/commands/cut_command_coordinator.dart';
import 'package:anicel/src/services/history_manager.dart';
import 'package:anicel/src/services/project_lookup.dart';
import 'package:anicel/src/services/project_repository.dart';

/// The stack seat directly above [layerId] in `cut-1` — where a linked copy
/// made standing on that row is aimed (I-77: the copy is a PASTE's, and
/// lands where it is asked to).
int seatAbove(Project project, String layerId) =>
    requireCut(
      project,
      const CutId('cut-1'),
    ).layers.indexWhere((layer) => layer.id.value == layerId) +
    1;

void main() {
  group('CutCommandCoordinator', () {
    test('🚨a cut made after one was UNDONE takes an id of its own — an id '
        'free in the project is not free in the session', () {
      // An undone or deleted cut gives its id back to the project while the
      // session keeps its sheets' handwriting under it (card
      // `undone-paste-reuses-ids`). ↩️Pinned on the create-cut plan, asked
      // twice of one project; the plan held this one id once F-211 took
      // its layer id, and went with it.
      final fixture = _oneCutFixture();
      const track = TrackId('track-1');
      fixture.coordinator.createCut(trackId: track);
      final undone = fixture.cutsFor(track).last.id;
      fixture.historyManager.undo();
      expect(
        [for (final cut in fixture.cutsFor(track)) cut.id],
        isNot(contains(undone)),
        reason: '⛔전제: the id is free in the project again',
      );

      fixture.coordinator.createCut(trackId: track);

      expect(fixture.cutsFor(track).last.id, isNot(undone));
    });

    test('a cut id named AHEAD is the id the cut takes (H44: the conte\'s '
        'next cut is drawn into before it exists)', () {
      final fixture = _oneCutFixture();
      const track = TrackId('track-1');

      fixture.coordinator.createCut(
        trackId: track,
        cutId: const CutId('named-ahead'),
      );

      expect(fixture.cutsFor(track).last.id, const CutId('named-ahead'));
    });

    test('createCut mints a cut id of its own, makes the cut BARE, and '
        'records undo/redo — the redo bringing back the SAME cut', () {
      final existingCut = _cut(
        id: 'cut-2',
        name: 'Existing',
        layers: [_layer(id: 'layer-2')],
      );
      final fixture = _fixture(
        _project(
          tracks: [
            _track(id: 'track-1', name: 'Video', cuts: [existingCut]),
          ],
        ),
        activeCutId: existingCut.id,
      );

      final name = CutCommandCoordinator.nextCutNameAfter(
        fixture.project,
        existingCut.name,
      );

      fixture.coordinator.createCut(trackId: const TrackId('track-1'));

      var cuts = fixture.cutsFor(const TrackId('track-1'));
      final created = cuts.last.id;
      expect(cuts.first, existingCut);
      expect(created, isNot(existingCut.id));
      expect(cuts.last.name, name, reason: 'named after the cut it follows');
      expect(
        [for (final layer in cuts.last.layers) layer.kind],
        [LayerKind.instruction, LayerKind.camera],
        reason: 'F-211: a new cut is bare — ↩️it was born with a blank '
            'layer under the first free layer id',
      );
      expect(fixture.editingSession.activeCutId, created);
      expect(fixture.historyManager.undoCount, 1);
      expect(fixture.historyManager.redoCount, 0);

      fixture.historyManager.undo();

      cuts = fixture.cutsFor(const TrackId('track-1'));
      expect(cuts, [existingCut]);
      expect(fixture.editingSession.activeCutId, existingCut.id);
      expect(fixture.historyManager.undoCount, 0);
      expect(fixture.historyManager.redoCount, 1);

      fixture.historyManager.redo();

      cuts = fixture.cutsFor(const TrackId('track-1'));
      expect(
        cuts.map((cut) => cut.id),
        [existingCut.id, created],
        reason: 'what the session kept under the cut\'s id is its again',
      );
      expect(fixture.editingSession.activeCutId, created);
      expect(fixture.historyManager.undoCount, 1);
      expect(fixture.historyManager.redoCount, 0);
    });

    group('linkDuplicateLayer (L2)', () {
      Cut linkFixtureCut() => _cut(
        id: 'cut-1',
        layers: [
          _layer(id: 'base', frames: [_frame(id: 'frame-a')]).copyWith(
            timeline: {
              0: const TimelineExposure.drawing(FrameId('frame-a'), length: 1),
            },
          ),
          _layer(id: 'color').copyWith(
            attachedToLayerId: const LayerId('base'),
          ),
          _layer(id: 'unrelated'),
        ],
      );

      /// [linkFixtureCut] with its attach group in a folder, as a drop
      /// leaves one (R5 #14): the folder row right above the run it holds.
      /// ↩️These tests made it with the coordinator's old folder-from-layer
      /// verb (layer-menu-strings-outlive-their-entries-Q3).
      const folderId = LayerId('folder-1');
      Cut folderedLinkFixtureCut() => _cut(
        id: 'cut-1',
        layers: [
          for (final layer in linkFixtureCut().layers)
            if (layer.id.value == 'unrelated') ...[
              createFolderLayer(id: folderId, name: 'Folder 1'),
              layer,
            ] else
              layer.copyWith(folderId: folderId),
        ],
      );

      test('duplicates the WHOLE attach group as a FREE group with the '
          'same FrameIds and names, and registers link pairs', () {
        final fixture = _fixture(
          _project(
            tracks: [
              _track(id: 'track-1', name: 'V', cuts: [linkFixtureCut()]),
            ],
          ),
          activeCutId: const CutId('cut-1'),
        );

        fixture.coordinator.linkDuplicateLayer(
          cutId: const CutId('cut-1'),
          // Selecting the ATTACH member resolves to the whole group.
          layerId: const LayerId('color'),
          insertionIndex: seatAbove(fixture.project, 'color'),
        );

        final cut = requireCut(fixture.project, const CutId('cut-1'));
        expect(cut.layers.map((layer) => layer.name), [
          'base',
          'color',
          'base',
          'color',
          'unrelated',
        ]);
        expect(
          {for (final layer in cut.layers) layer.id},
          hasLength(5),
          reason: 'each row an id of its own',
        );
        final baseCopy = cut.layers[2];
        final colorCopy = cut.layers[3];
        // Free group: the copy attaches internally, never to the source.
        expect(baseCopy.attachedToLayerId, isNull);
        expect(colorCopy.attachedToLayerId, baseCopy.id);
        // Linked ⇒ same name, same FrameIds (the link mechanism).
        expect(baseCopy.name, 'base');
        expect(baseCopy.frames.single.id, const FrameId('frame-a'));
        expect(
          baseCopy.timeline[0]!.frameId,
          const FrameId('frame-a'),
          reason: 'the copied timeline exposes the SHARED cel',
        );
        // Registry: one pair per member.
        final registry = fixture.project.linkRegistry;
        expect(registry.groups, hasLength(2));
        expect(
          registry.useCountOf(
            cutId: const CutId('cut-1'),
            layerId: const LayerId('base'),
          ),
          2,
        );
        expect(
          registry
              .groupOf(cutId: const CutId('cut-1'), layerId: baseCopy.id)
              ?.canonical
              .layerId,
          const LayerId('base'),
          reason: 'the source stays canonical',
        );

        fixture.historyManager.undo();
        expect(
          requireCut(fixture.project, const CutId('cut-1')).layers.length,
          3,
        );
        expect(fixture.project.linkRegistry.isEmpty, isTrue);

        fixture.historyManager.redo();
        expect(
          requireCut(fixture.project, const CutId('cut-1')).layers.length,
          5,
        );
        expect(fixture.project.linkRegistry.groups, hasLength(2));
      });

      test('createLinkedCut: the new cut links the drawing layers with '
          'EMPTY timelines, fresh fixture rows, and registry pairs', () {
        final fixture = _fixture(
          _project(
            tracks: [
              _track(id: 'track-1', name: 'V', cuts: [linkFixtureCut()]),
            ],
          ),
          activeCutId: const CutId('cut-1'),
        );

        fixture.coordinator.createLinkedCut(
          sourceCutId: const CutId('cut-1'),
          name: 'reuse',
        );

        final track = fixture.project.tracks.single;
        expect(track.cuts.map((cut) => cut.name), ['Cut', 'reuse']);
        final linkedCut = track.cuts[1];
        expect(fixture.editingSession.activeCutId, linkedCut.id);

        // Drawing layers linked (same FrameIds, same names), timelines
        // EMPTY — the bank re-exposes to a new rhythm.
        final animationCopies = linkedCut.layers
            .where((layer) => layer.kind == LayerKind.animation)
            .toList();
        // EVERY drawing layer links — 겸용컷 = the whole picture stack.
        expect(animationCopies.map((layer) => layer.name), [
          'base',
          'color',
          'unrelated',
        ]);
        expect(
          animationCopies.first.frames.single.id,
          const FrameId('frame-a'),
        );
        expect(animationCopies.first.timeline, isEmpty);
        expect(
          animationCopies[1].attachedToLayerId,
          animationCopies.first.id,
          reason: 'the attach glue re-targets inside the linked cut',
        );
        // Fresh fixture rows exist (per-use SE/instruction floors).
        expect(
          linkedCut.layers.any(
            (layer) => layer.kind == LayerKind.instruction,
          ),
          isTrue,
        );

        final registry = fixture.project.linkRegistry;
        expect(registry.groups, hasLength(3));
        expect(
          registry
              .groupOf(
                cutId: linkedCut.id,
                layerId: animationCopies.first.id,
              )
              ?.canonical
              .cutId,
          const CutId('cut-1'),
          reason: 'the source cut stays canonical',
        );

        fixture.historyManager.undo();
        expect(fixture.project.tracks.single.cuts, hasLength(1));
        expect(fixture.project.linkRegistry.isEmpty, isTrue);
        expect(
          fixture.editingSession.activeCutId,
          const CutId('cut-1'),
        );

        fixture.historyManager.redo();
        expect(fixture.project.tracks.single.cuts, hasLength(2));
        expect(fixture.project.linkRegistry.groups, hasLength(3));
      });

      test('unlinkLayer FORKS the pixels and leaves the group; undo '
          're-links back to the shared cel', () {
        final fixture = _fixture(
          _project(
            tracks: [
              _track(id: 'track-1', name: 'V', cuts: [linkFixtureCut()]),
            ],
          ),
          activeCutId: const CutId('cut-1'),
        );
        final store = BrushFrameStore()
          ..setLinkResolver(
            (key) =>
                fixture.repository.currentProject?.linkRegistry
                    .canonicalCelKey(key) ??
                key,
          );
        final coordinator = CutCommandCoordinator(
          repository: fixture.repository,
          editingSession: fixture.editingSession,
          historyManager: fixture.historyManager,
          brushFrameStore: store,
        );

        coordinator.linkDuplicateLayer(
          cutId: const CutId('cut-1'),
          layerId: const LayerId('base'),
          insertionIndex: seatAbove(fixture.project, 'base'),
        );
        final copyId = fixture.project.linkRegistry.groups
            .firstWhere(
              (group) => group.contains(
                cutId: const CutId('cut-1'),
                layerId: const LayerId('base'),
              ),
            )
            .members
            .last
            .layerId;

        BrushFrameKey celKey(LayerId layerId) => BrushFrameKey(
          projectId: const ProjectId('project-1'),
          trackId: const TrackId('track-1'),
          cutId: const CutId('cut-1'),
          layerId: layerId,
          pictureId: const PictureId.first(FrameId('frame-a')),
        );
        final ink = BitmapSurface(
          canvasSize: const CanvasSize(width: 1280, height: 720),
          tileSize: 256,
        ).putTiles([
          (coord: TileCoord(x: 0, y: 0), tile: BitmapTile.blank(size: 256)),
        ]);
        // Draw through the COPY: lands under the canonical (base) key.
        store.storeBakedSurface(celKey(copyId), ink);
        expect(
          identical(
            store.bakedSurfaceOrNull(celKey(const LayerId('base'))),
            store.bakedSurfaceOrNull(celKey(copyId)),
          ),
          isTrue,
        );

        coordinator.unlinkLayer(
          cutId: const CutId('cut-1'),
          layerId: copyId,
        );

        // Group dissolved (singleton leftovers are meaningless).
        expect(
          fixture.project.linkRegistry.groupOf(
            cutId: const CutId('cut-1'),
            layerId: const LayerId('base'),
          ),
          isNull,
        );
        // The copy owns its cel now: editing the ORIGINAL no longer
        // touches it.
        final repainted = BitmapSurface(
          canvasSize: const CanvasSize(width: 1280, height: 720),
          tileSize: 256,
        ).putTiles([
          (coord: TileCoord(x: 0, y: 0), tile: BitmapTile.blank(size: 256)),
        ]);
        store.storeBakedSurface(celKey(const LayerId('base')), repainted);
        expect(
          identical(store.bakedSurfaceOrNull(celKey(copyId)), ink),
          isTrue,
          reason: 'the fork keeps the shared picture as its own',
        );

        // Undo (of the unlink, after undoing the base repaint is out of
        // scope here — the store edit above is not a history command):
        fixture.historyManager.undo();
        // BOTH pairs restore — the unlink unit is the whole attach group
        // (base pair AND color pair).
        expect(fixture.project.linkRegistry.groups, hasLength(2));
        expect(
          identical(
            store.bakedSurfaceOrNull(celKey(copyId)),
            store.bakedSurfaceOrNull(celKey(const LayerId('base'))),
          ),
          isTrue,
          reason: 're-linked: the member reads the canonical cel again',
        );
      });

      test('renaming a linked layer PROPAGATES to every member — the link '
          'survives and "linked means same name" stays true', () {
        final fixture = _fixture(
          _project(
            tracks: [
              _track(id: 'track-1', name: 'V', cuts: [linkFixtureCut()]),
            ],
          ),
          activeCutId: const CutId('cut-1'),
        );

        fixture.coordinator.linkDuplicateLayer(
          cutId: const CutId('cut-1'),
          layerId: const LayerId('base'),
          insertionIndex: seatAbove(fixture.project, 'base'),
        );
        final copy = requireCut(
          fixture.project,
          const CutId('cut-1'),
        ).layers[2].id;
        fixture.coordinator.renameLayer(
          cutId: const CutId('cut-1'),
          layerId: const LayerId('base'),
          name: 'flower',
        );

        final cut = requireCut(fixture.project, const CutId('cut-1'));
        final baseNames = [
          for (final layer in cut.layers)
            if (layer.id == const LayerId('base') || layer.id == copy)
              layer.name,
        ];
        expect(baseNames, ['flower', 'flower']);
        expect(
          fixture.project.linkRegistry.useCountOf(
            cutId: const CutId('cut-1'),
            layerId: const LayerId('base'),
          ),
          2,
          reason: 'renaming never breaks the link',
        );

        fixture.historyManager.undo();
        final reverted = requireCut(fixture.project, const CutId('cut-1'));
        expect(
          [
            for (final layer in reverted.layers)
              if (layer.id == const LayerId('base') || layer.id == copy)
                layer.name,
          ],
          ['base', 'base'],
          reason: 'one undo restores every member',
        );
      });

      test('a frame-bank edit MIRRORS onto linked members (adopt the '
          'bank); lane edits stay local', () {
        final fixture = _fixture(
          _project(
            tracks: [
              _track(id: 'track-1', name: 'V', cuts: [linkFixtureCut()]),
            ],
          ),
          activeCutId: const CutId('cut-1'),
        );
        fixture.coordinator.createLinkedCut(
          sourceCutId: const CutId('cut-1'),
          name: 'reuse',
        );
        final linkedCut = fixture.project.tracks.single.cuts[1];
        final memberId = fixture.project.linkRegistry
            .groupOf(cutId: const CutId('cut-1'), layerId: const LayerId('base'))!
            .members
            .last
            .layerId;

        // The member exposes the shared cel on ITS own lane.
        final member = fixture.project.tracks.single.cuts[1].layers
            .firstWhere((layer) => layer.id == memberId);
        fixture.repository.replaceLayer(
          layer: member.copyWith(
            timeline: {
              0: const TimelineExposure.drawing(FrameId('frame-a'), length: 2),
            },
          ),
        );

        // 1. RENAME the cel in the SOURCE bank → the member's bank
        //    follows; its lane stays untouched.
        final source = requireCut(
          fixture.project,
          const CutId('cut-1'),
        ).layers.firstWhere((layer) => layer.id == const LayerId('base'));
        fixture.historyManager.execute(
          UpdateLayerTimelineCommand(
            repository: fixture.repository,
            before: source,
            after: source.copyWith(
              frames: [source.frames.single.copyWith(name: 'mouth-A')],
            ),
          ),
        );

        Layer memberNow() => requireCut(fixture.project, linkedCut.id).layers
            .firstWhere((layer) => layer.id == memberId);
        expect(memberNow().frames.single.name, 'mouth-A');
        expect(memberNow().timeline[0]!.frameId, const FrameId('frame-a'));

        // 2. REMOVE the cel from the source bank → it goes from the
        //    source's lane, and stays in the bank for the member's.
        //    ↩️It ceased to exist everywhere, the member's block swept: a
        //    step that had asked its own row alone took the pictures of a
        //    cut nobody was in (01-01).
        final renamedSource = requireCut(
          fixture.project,
          const CutId('cut-1'),
        ).layers.firstWhere((layer) => layer.id == const LayerId('base'));
        fixture.historyManager.execute(
          UpdateLayerTimelineCommand(
            repository: fixture.repository,
            before: renamedSource,
            after: renamedSource.copyWith(frames: [], timeline: const {}),
          ),
        );
        expect(memberNow().frames.single.name, 'mouth-A');
        expect(memberNow().timeline[0]!.frameId, const FrameId('frame-a'));
        final emptied = requireCut(
          fixture.project,
          const CutId('cut-1'),
        ).layers.firstWhere((layer) => layer.id == const LayerId('base'));
        expect(emptied.frames, memberNow().frames);
        expect(emptied.timeline, isEmpty);

        // One undo per step restores every member exactly.
        fixture.historyManager.undo();
        expect(memberNow().frames.single.name, 'mouth-A');
        expect(memberNow().timeline[0]!.frameId, const FrameId('frame-a'));
        fixture.historyManager.undo();
        expect(memberNow().frames.single.name, isNull);
      });

      test('deleting a linked layer deletes EVERY member and dissolves '
          'the group; one undo reinserts them all', () {
        final fixture = _fixture(
          _project(
            tracks: [
              _track(id: 'track-1', name: 'V', cuts: [linkFixtureCut()]),
            ],
          ),
          activeCutId: const CutId('cut-1'),
        );
        fixture.coordinator.createLinkedCut(
          sourceCutId: const CutId('cut-1'),
          name: 'reuse',
        );
        final linkedCutId = fixture.project.tracks.single.cuts[1].id;
        final memberId = fixture.project.linkRegistry
            .groupOf(
              cutId: const CutId('cut-1'),
              layerId: const LayerId('unrelated'),
            )!
            .members
            .last
            .layerId;

        fixture.coordinator.deleteLayer(
          cutId: const CutId('cut-1'),
          layerId: const LayerId('unrelated'),
        );

        expect(
          requireCut(fixture.project, const CutId('cut-1')).layers.any(
            (layer) => layer.id == const LayerId('unrelated'),
          ),
          isFalse,
        );
        expect(
          requireCut(fixture.project, linkedCutId).layers.any(
            (layer) => layer.id == memberId,
          ),
          isFalse,
          reason: 'the deletion propagates to the linked cut',
        );
        expect(
          fixture.project.linkRegistry.groupOf(
            cutId: linkedCutId,
            layerId: memberId,
          ),
          isNull,
          reason: 'the emptied group dissolves',
        );

        fixture.historyManager.undo();
        expect(
          requireCut(fixture.project, const CutId('cut-1')).layers.any(
            (layer) => layer.id == const LayerId('unrelated'),
          ),
          isTrue,
        );
        expect(
          requireCut(fixture.project, linkedCutId).layers.any(
            (layer) => layer.id == memberId,
          ),
          isTrue,
        );
        expect(
          fixture.project.linkRegistry.useCountOf(
            cutId: const CutId('cut-1'),
            layerId: const LayerId('unrelated'),
          ),
          2,
        );
      });

      // 🗣️a-row-pasted-linked-takes-its-source-when-deleted-Q1 (유저
      // 2026-11-23): 「그 줄만 지운다 — 겸용 컷 사이는 지금대로」.
      group('a row duplicated linked into its own cut', () {
        ({_Fixture fixture, LayerId copy}) duplicated({bool reused = false}) {
          final fixture = _fixture(
            _project(
              tracks: [
                _track(id: 'track-1', name: 'V', cuts: [linkFixtureCut()]),
              ],
            ),
            activeCutId: const CutId('cut-1'),
          );
          final before = {
            for (final layer
                in requireCut(fixture.project, const CutId('cut-1')).layers)
              layer.id,
          };
          fixture.coordinator.linkDuplicateLayer(
            cutId: const CutId('cut-1'),
            layerId: const LayerId('unrelated'),
            insertionIndex: seatAbove(fixture.project, 'unrelated'),
          );
          final copy = requireCut(fixture.project, const CutId('cut-1'))
              .layers
              .singleWhere((layer) => !before.contains(layer.id))
              .id;
          if (reused) {
            fixture.coordinator.createLinkedCut(
              sourceCutId: const CutId('cut-1'),
              name: 'reuse',
            );
          }
          return (fixture: fixture, copy: copy);
        }

        Set<LayerId> rowsOf(_Fixture fixture, CutId cutId) => {
          for (final layer in requireCut(fixture.project, cutId).layers)
            layer.id,
        };

        test('deleted, it goes alone — the row it was duplicated from stays',
            () {
          final (:fixture, :copy) = duplicated();
          expect(
            fixture.project.linkRegistry.useCountOf(
              cutId: const CutId('cut-1'),
              layerId: copy,
            ),
            2,
            reason: '⛔전제: the copy is linked to its source',
          );

          fixture.coordinator.deleteLayer(
            cutId: const CutId('cut-1'),
            layerId: copy,
          );

          final left = rowsOf(fixture, const CutId('cut-1'));
          expect(left, isNot(contains(copy)));
          expect(left, contains(const LayerId('unrelated')));

          fixture.historyManager.undo();
          expect(
            rowsOf(fixture, const CutId('cut-1')),
            containsAll([copy, const LayerId('unrelated')]),
          );
          expect(
            fixture.project.linkRegistry.useCountOf(
              cutId: const CutId('cut-1'),
              layerId: copy,
            ),
            2,
            reason: 'one undo links them again',
          );
        });

        test('in a 겸용 cut too, its own self there goes with it and the '
            'source\'s stays — the n-th of a cut is the n-th of the other',
            () {
          final (:fixture, :copy) = duplicated(reused: true);
          final reuse = fixture.project.tracks.single.cuts[1].id;
          final registry = fixture.project.linkRegistry;
          final copyThere = registry.counterpartIn(
            cutId: const CutId('cut-1'),
            layerId: copy,
            targetCutId: reuse,
          )!;
          final sourceThere = registry.counterpartIn(
            cutId: const CutId('cut-1'),
            layerId: const LayerId('unrelated'),
            targetCutId: reuse,
          )!;
          expect(copyThere, isNot(sourceThere), reason: '⛔전제: two there');

          fixture.coordinator.deleteLayer(
            cutId: const CutId('cut-1'),
            layerId: copy,
          );

          expect(rowsOf(fixture, const CutId('cut-1')), {
            for (final layer in linkFixtureCut().layers) layer.id,
          }, reason: 'the copy went, the source stayed');
          final there = rowsOf(fixture, reuse);
          expect(there, isNot(contains(copyThere)));
          expect(there, contains(sourceThere));
          expect(
            fixture.project.linkRegistry.counterpartIn(
              cutId: const CutId('cut-1'),
              layerId: const LayerId('unrelated'),
              targetCutId: reuse,
            ),
            sourceThere,
            reason: 'the source is still one row in both cuts',
          );
        });
      });

      test('convertCutToLinked (겸용 변경): name-matches, links, 원본 승리 '
          'retargets conflicts, unions one-side-only layers; one undo', () {
        // Origin cel "cel" has frame "1" = f-o1; target's "cel" has
        // frame "1" = f-t1 (CONFLICT → origin wins) and "2" = f-t2
        // (JOINS). Origin also has "only-o"; target has "only-t".
        Cut originCut() => _cut(
          id: 'origin',
          layers: [
            _layer(id: 'o-cel', frames: [_frame(id: 'f-o1', name: '1')])
                .copyWith(
                  name: 'cel',
                  timeline: {
                    0: const TimelineExposure.drawing(
                      FrameId('f-o1'),
                      length: 1,
                    ),
                  },
                ),
            _layer(id: 'o-only').copyWith(name: 'only-o'),
          ],
        );
        Cut targetCut() => _cut(
          id: 'target',
          layers: [
            _layer(
              id: 't-cel',
              frames: [
                _frame(id: 'f-t1', name: '1'),
                _frame(id: 'f-t2', name: '2'),
              ],
            ).copyWith(
              name: 'cel',
              timeline: {
                0: const TimelineExposure.drawing(FrameId('f-t1'), length: 1),
                3: const TimelineExposure.drawing(FrameId('f-t2'), length: 1),
              },
            ),
            _layer(id: 't-only').copyWith(name: 'only-t'),
          ],
        );
        final fixture = _fixture(
          _project(
            tracks: [
              _track(
                id: 'track-1',
                name: 'V',
                cuts: [originCut(), targetCut()],
              ),
            ],
          ),
          activeCutId: const CutId('origin'),
        );
        final store = BrushFrameStore()
          ..setLinkResolver(
            (key) =>
                fixture.repository.currentProject?.linkRegistry
                    .canonicalCelKey(key) ??
                key,
          );
        final coordinator = CutCommandCoordinator(
          repository: fixture.repository,
          editingSession: fixture.editingSession,
          historyManager: fixture.historyManager,
          brushFrameStore: store,
        );

        // Preview (dialog data) reports the effect before executing.
        final preview = coordinator.convertToLinkedCutPreview(
          originCutId: const CutId('origin'),
          targetCutId: const CutId('target'),
        );
        expect(preview.replacedFrameCount, 1, reason: 'name "1" conflicts');
        expect(preview.joiningFrameCount, 1, reason: 'name "2" joins');
        expect(preview.originOnlyLayerIds, [const LayerId('o-only')]);
        expect(preview.targetOnlyLayerIds, [const LayerId('t-only')]);

        coordinator.convertCutToLinked(
          originCutId: const CutId('origin'),
          targetCutId: const CutId('target'),
        );

        // The target's "cel" now shares the origin's bank; its conflicting
        // exposure retargets to the origin's frame, timing untouched.
        final target = requireCut(fixture.project, const CutId('target'));
        final targetCel = target.layers.firstWhere(
          (layer) => layer.id == const LayerId('t-cel'),
        );
        expect(targetCel.frames.map((frame) => frame.id.value), [
          'f-o1',
          'f-t2',
        ], reason: 'merged bank = origin frames + joiners');
        expect(targetCel.timeline[0]!.frameId, const FrameId('f-o1'));
        expect(targetCel.timeline[3]!.frameId, const FrameId('f-t2'));

        // Union: the origin gained a linked copy of "only-t", the target a
        // copy of "only-o" — both with empty timelines.
        expect(
          target.layers.any((layer) => layer.name == 'only-o'),
          isTrue,
        );
        expect(
          requireCut(fixture.project, const CutId('origin')).layers.any(
            (layer) => layer.name == 'only-t',
          ),
          isTrue,
        );

        // The registry links every drawing layer.
        expect(
          fixture.project.linkRegistry.useCountOf(
            cutId: const CutId('origin'),
            layerId: const LayerId('o-cel'),
          ),
          2,
        );

        // One undo restores both cuts exactly.
        fixture.historyManager.undo();
        expect(fixture.project.linkRegistry.isEmpty, isTrue);
        expect(
          requireCut(fixture.project, const CutId('origin')).layers,
          originCut().layers,
        );
        expect(
          requireCut(fixture.project, const CutId('target')).layers,
          targetCut().layers,
        );
      });

      test('convertCutToLinked RE-RUN is a no-op: already-linked pairs are '
          'neither pairs nor one-side-only (no duplicate copies)', () {
        final fixture = _fixture(
          _project(
            tracks: [
              _track(
                id: 'track-1',
                name: 'V',
                cuts: [
                  _cut(
                    id: 'origin',
                    layers: [
                      _layer(
                        id: 'o-cel',
                        frames: [_frame(id: 'f-o1', name: '1')],
                      ).copyWith(name: 'cel'),
                    ],
                  ),
                  _cut(
                    id: 'target',
                    layers: [
                      _layer(
                        id: 't-cel',
                        frames: [_frame(id: 'f-t1', name: '1')],
                      ).copyWith(name: 'cel'),
                    ],
                  ),
                ],
              ),
            ],
          ),
          activeCutId: const CutId('origin'),
        );
        final store = BrushFrameStore()
          ..setLinkResolver(
            (key) =>
                fixture.repository.currentProject?.linkRegistry
                    .canonicalCelKey(key) ??
                key,
          );
        final coordinator = CutCommandCoordinator(
          repository: fixture.repository,
          editingSession: fixture.editingSession,
          historyManager: fixture.historyManager,
          brushFrameStore: store,
        );
        coordinator.convertCutToLinked(
          originCutId: const CutId('origin'),
          targetCutId: const CutId('target'),
        );
        final layerCountAfterFirst = requireCut(
          fixture.project,
          const CutId('target'),
        ).layers.length;

        final rerunPreview = coordinator.convertToLinkedCutPreview(
          originCutId: const CutId('origin'),
          targetCutId: const CutId('target'),
        );
        expect(rerunPreview.linksAnything, isFalse);
        expect(rerunPreview.originOnlyLayerIds, isEmpty,
            reason: 'already-linked layers must not leak into "only"');

        coordinator.convertCutToLinked(
          originCutId: const CutId('origin'),
          targetCutId: const CutId('target'),
        );
        expect(
          requireCut(fixture.project, const CutId('target')).layers.length,
          layerCountAfterFirst,
          reason: 're-running must not insert duplicate linked copies',
        );
      });

      test('updateLayerKind MIRRORS over the link group (shared property '
          'like name/mark); one undo restores every member', () {
        final fixture = _fixture(
          _project(
            tracks: [
              _track(id: 'track-1', name: 'V', cuts: [linkFixtureCut()]),
            ],
          ),
          activeCutId: const CutId('cut-1'),
        );
        fixture.coordinator.linkDuplicateLayer(
          cutId: const CutId('cut-1'),
          layerId: const LayerId('base'),
          insertionIndex: seatAbove(fixture.project, 'base'),
        );
        final cut = requireCut(fixture.project, const CutId('cut-1'));
        final baseCopyId = cut.layers[2].id;

        fixture.coordinator.updateLayerKind(
          cutId: const CutId('cut-1'),
          layerId: const LayerId('base'),
          kind: LayerKind.image,
        );

        Layer layerOf(LayerId id) => requireCut(
          fixture.project,
          const CutId('cut-1'),
        ).layers.firstWhere((layer) => layer.id == id);
        expect(layerOf(const LayerId('base')).kind, LayerKind.image);
        expect(layerOf(baseCopyId).kind, LayerKind.image,
            reason: 'kind mirrors to every link member');
        expect(layerOf(const LayerId('unrelated')).kind, LayerKind.animation);

        fixture.historyManager.undo();
        expect(layerOf(const LayerId('base')).kind, LayerKind.animation);
        expect(layerOf(baseCopyId).kind, LayerKind.animation);
      });

      test('dissolve releases a folder\'s whole attach group; undo brings '
          'the folder back around it', () {
        final fixture = _fixture(
          _project(
            tracks: [
              _track(
                id: 'track-1',
                name: 'V',
                cuts: [folderedLinkFixtureCut()],
              ),
            ],
          ),
          activeCutId: const CutId('cut-1'),
        );

        Cut cut() => requireCut(fixture.project, const CutId('cut-1'));
        Layer layerOf(String id) =>
            cut().layers.firstWhere((layer) => layer.id.value == id);
        expect(folderStructureProblem(cut().layers), isNull, reason: '⛔전제');

        fixture.coordinator.dissolveFolder(
          cutId: const CutId('cut-1'),
          folderId: folderId,
        );
        expect(cut().layers.folderLayers, isEmpty);
        expect(layerOf('base').folderId, isNull);
        expect(layerOf('color').folderId, isNull);

        fixture.historyManager.undo();
        expect(cut().layers.folderLayers.single.id, folderId);
        expect(layerOf('base').folderId, folderId);
        expect(layerOf('color').folderId, folderId);
        expect(layerOf('unrelated').folderId, isNull);
        expect(folderStructureProblem(cut().layers), isNull);
      });

      test('folder structure MIRRORS over 겸용 cuts: the linked cut holds '
          'its own folder around the counterparts, rename follows, dissolve '
          'follows — each one undo', () {
        final fixture = _fixture(
          _project(
            tracks: [
              _track(
                id: 'track-1',
                name: 'V',
                cuts: [folderedLinkFixtureCut()],
              ),
            ],
          ),
          activeCutId: const CutId('cut-1'),
        );
        fixture.coordinator.createLinkedCut(
          sourceCutId: const CutId('cut-1'),
          name: 'linked',
        );
        final linkedCutId = fixture
            .cutsFor(const TrackId('track-1'))
            .firstWhere((cut) => cut.name == 'linked')
            .id;

        Cut origin() => requireCut(fixture.project, const CutId('cut-1'));
        Cut linked() => requireCut(fixture.project, linkedCutId);
        Layer linkedBase() =>
            linked().layers.firstWhere((layer) => layer.name == 'base');
        expect(origin().layers.folderLayers.single.id, folderId);
        final mirrored = linked().layers.folderLayers.single;
        expect(mirrored.id, isNot(folderId), reason: 'folder ids are per-cut');
        expect(mirrored.name, 'Folder 1');
        expect(linkedBase().folderId, mirrored.id,
            reason: 'the counterpart member sits in the mirrored folder');
        expect(folderStructureProblem(linked().layers), isNull);

        // Renaming a folder is renaming a LAYER — no folder-shaped command
        // survives, and the mirror rides the folder rows' link group.
        fixture.coordinator.renameLayer(
          cutId: const CutId('cut-1'),
          layerId: folderId,
          name: 'Cel A',
        );
        expect(origin().layers.folderLayers.single.name, 'Cel A');
        expect(linked().layers.folderLayers.single.name, 'Cel A');
        fixture.historyManager.undo();
        expect(linked().layers.folderLayers.single.name, 'Folder 1');
        fixture.historyManager.redo();

        fixture.coordinator.dissolveFolder(
          cutId: const CutId('cut-1'),
          folderId: folderId,
        );
        expect(origin().layers.folderLayers, isEmpty);
        expect(linked().layers.folderLayers, isEmpty);
        expect(linkedBase().folderId, isNull);

        fixture.historyManager.undo();
        expect(origin().layers.folderLayers.single.name, 'Cel A');
        expect(linked().layers.folderLayers.single.name, 'Cel A');
        expect(
          linkedBase().folderId,
          linked().layers.folderLayers.single.id,
        );
      });

      test('F-305: deleting a folder deletes what it holds, in every 겸용 '
          'cut — the base with its attach row — and one undo brings both '
          'cuts back', () {
        final fixture = _fixture(
          _project(
            tracks: [
              _track(
                id: 'track-1',
                name: 'V',
                cuts: [folderedLinkFixtureCut()],
              ),
            ],
          ),
          activeCutId: const CutId('cut-1'),
        );
        fixture.coordinator.createLinkedCut(
          sourceCutId: const CutId('cut-1'),
          name: 'linked',
        );
        final linkedCutId = fixture
            .cutsFor(const TrackId('track-1'))
            .firstWhere((cut) => cut.name == 'linked')
            .id;
        Cut origin() => requireCut(fixture.project, const CutId('cut-1'));
        Cut linked() => requireCut(fixture.project, linkedCutId);
        List<String> names(Cut cut) => [
          for (final layer in cut.layers) layer.name,
        ];
        expect(names(origin()), ['base', 'color', 'Folder 1', 'unrelated']);
        // The linked cut carries a direction row of its own beside them.
        const mirrored = [
          'base',
          'color',
          'Folder 1',
          'unrelated',
          'Direction 1',
        ];
        expect(names(linked()), mirrored, reason: 'fixture');
        final steps = fixture.historyManager.undoCount;

        expect(
          () => fixture.coordinator.deleteLayer(
            cutId: const CutId('cut-1'),
            layerId: folderId,
          ),
          returnsNormally,
          reason: 'the base takes its attach row along, and the walk must '
              'not then reach for a row that is gone',
        );

        expect(
          names(origin()),
          ['unrelated'],
          reason: 'the folder went and took the base and its attach row — '
              'it used to dissolve and leave them standing',
        );
        expect(names(linked()), ['unrelated', 'Direction 1']);
        expect(fixture.historyManager.undoCount, steps + 1, reason: 'ONE');

        fixture.historyManager.undo();
        expect(names(origin()), ['base', 'color', 'Folder 1', 'unrelated']);
        expect(names(linked()), mirrored);
        expect(folderStructureProblem(origin().layers), isNull);
        expect(folderStructureProblem(linked().layers), isNull);
        expect(
          origin().layers.firstWhere((layer) => layer.name == 'base').folderId,
          folderId,
        );
      });

      test('a folder FX track rides updateLayerTransformTrack in one undo '
          '(per-use — the 겸용 counterpart keeps its own)', () {
        final fixture = _fixture(
          _project(
            tracks: [
              _track(
                id: 'track-1',
                name: 'V',
                cuts: [folderedLinkFixtureCut()],
              ),
            ],
          ),
          activeCutId: const CutId('cut-1'),
        );
        fixture.coordinator.createLinkedCut(
          sourceCutId: const CutId('cut-1'),
          name: 'linked',
        );
        final linkedCutId = fixture
            .cutsFor(const TrackId('track-1'))
            .firstWhere((cut) => cut.name == 'linked')
            .id;

        final track = TransformTrack(
          keyframes: {
            0: TransformPose.uniform(center: CanvasPoint(x: 5, y: 5), zoom: 2),
          },
        );
        fixture.coordinator.updateLayerTransformTrack(
          cutId: const CutId('cut-1'),
          layerId: folderId,
          transformTrack: track,
        );

        Layer folderOf(CutId cutId) =>
            requireCut(fixture.project, cutId).layers.folderLayers.single;
        expect(folderOf(const CutId('cut-1')).transformTrack, track);
        expect(
          folderOf(linkedCutId).transformTrack.isNotEmpty,
          isFalse,
          reason: 'FX lanes are per-use ("레인만 각자") — never mirrored',
        );

        fixture.historyManager.undo();
        expect(
          folderOf(const CutId('cut-1')).transformTrack.isNotEmpty,
          isFalse,
        );
      });

      test('deleting the CANONICAL cut promotes the survivor: registry '
          'sweeps, cels re-key onto it, and undo restores everything', () {
        final fixture = _fixture(
          _project(
            tracks: [
              _track(id: 'track-1', name: 'V', cuts: [linkFixtureCut()]),
            ],
          ),
          activeCutId: const CutId('cut-1'),
        );
        final store = BrushFrameStore()
          ..setLinkResolver(
            (key) =>
                fixture.repository.currentProject?.linkRegistry
                    .canonicalCelKey(key) ??
                key,
          );
        final coordinator = CutCommandCoordinator(
          repository: fixture.repository,
          editingSession: fixture.editingSession,
          historyManager: fixture.historyManager,
          brushFrameStore: store,
        );
        coordinator.createLinkedCut(
          sourceCutId: const CutId('cut-1'),
          name: 'reuse',
        );
        final linkedCut = fixture.project.tracks.single.cuts[1];
        final survivorId = fixture.project.linkRegistry
            .groupOf(cutId: const CutId('cut-1'), layerId: const LayerId('base'))!
            .members
            .last
            .layerId;

        final ink = BitmapSurface(
          canvasSize: const CanvasSize(width: 1280, height: 720),
          tileSize: 256,
        ).putTiles([
          (coord: TileCoord(x: 0, y: 0), tile: BitmapTile.blank(size: 256)),
        ]);
        BrushFrameKey survivorKey() => BrushFrameKey(
          projectId: const ProjectId('project-1'),
          trackId: const TrackId('track-1'),
          cutId: linkedCut.id,
          layerId: survivorId,
          pictureId: const PictureId.first(FrameId('frame-a')),
        );
        store.storeBakedSurface(survivorKey(), ink); // → canonical (cut-1)

        coordinator.deleteCut(cutId: const CutId('cut-1'));

        // The group dissolved (lone survivor) and the survivor now READS
        // ITS OWN key — the cels re-keyed onto it.
        expect(fixture.project.linkRegistry.isEmpty, isTrue);
        expect(
          identical(store.bakedSurfaceOrNull(survivorKey()), ink),
          isTrue,
          reason: 'pixels keep routing after the canonical cut died',
        );

        fixture.historyManager.undo();
        expect(fixture.project.tracks.single.cuts, hasLength(2));
        expect(
          fixture.project.linkRegistry.useCountOf(
            cutId: const CutId('cut-1'),
            layerId: const LayerId('base'),
          ),
          2,
        );
        expect(
          identical(store.bakedSurfaceOrNull(survivorKey()), ink),
          isTrue,
          reason: 're-linked: the survivor resolves back to the canonical',
        );
      });

      test('link-duplicating an already-linked layer EXTENDS its group '
          'instead of nesting a new one', () {
        final fixture = _fixture(
          _project(
            tracks: [
              _track(id: 'track-1', name: 'V', cuts: [linkFixtureCut()]),
            ],
          ),
          activeCutId: const CutId('cut-1'),
        );

        fixture.coordinator.linkDuplicateLayer(
          cutId: const CutId('cut-1'),
          layerId: const LayerId('base'),
          insertionIndex: seatAbove(fixture.project, 'base'),
        );
        final copy = requireCut(
          fixture.project,
          const CutId('cut-1'),
        ).layers[2].id;
        fixture.coordinator.linkDuplicateLayer(
          cutId: const CutId('cut-1'),
          layerId: copy,
          insertionIndex: seatAbove(fixture.project, copy.value),
        );

        final registry = fixture.project.linkRegistry;
        expect(registry.groups, hasLength(2));
        expect(
          registry.useCountOf(
            cutId: const CutId('cut-1'),
            layerId: const LayerId('base'),
          ),
          3,
          reason: 'base, first copy and second copy share one group',
        );
      });
    });

    test(
      'renameCut renames by ID, allows duplicate names, and records history',
      () {
        final cutA = _cut(id: 'cut-1', name: 'Cut A');
        final cutB = _cut(id: 'cut-2', name: 'Cut B');
        final fixture = _fixture(
          _project(
            tracks: [
              _track(id: 'track-1', name: 'Video', cuts: [cutA, cutB]),
            ],
          ),
          activeCutId: cutA.id,
        );

        fixture.coordinator.renameCuts({cutB.id: 'Cut A'});

        expect(requireCut(fixture.project, cutA.id).name, 'Cut A');
        expect(requireCut(fixture.project, cutB.id).name, 'Cut A');
        expect(requireCut(fixture.project, cutB.id).id, cutB.id);
        expect(fixture.historyManager.undoCount, 1);

        fixture.historyManager.undo();

        expect(requireCut(fixture.project, cutB.id).name, 'Cut B');
        expect(fixture.historyManager.redoCount, 1);

        fixture.historyManager.redo();

        expect(requireCut(fixture.project, cutB.id).name, 'Cut A');
        expect(fixture.historyManager.undoCount, 1);
      },
    );

    test('updateCutNote updates note through history with undo/redo', () {
      final cutA = _cut(id: 'cut-1', name: 'Cut A');
      final fixture = _fixture(
        _project(
          tracks: [
            _track(id: 'track-1', name: 'Video', cuts: [cutA]),
          ],
        ),
        activeCutId: cutA.id,
      );

      fixture.coordinator.updateCutNote(cutId: cutA.id, note: 'General note');

      expect(requireCut(fixture.project, cutA.id).metadata.memo, 'General note');
      expect(fixture.editingSession.activeCutId, cutA.id);
      expect(fixture.historyManager.undoCount, 1);
      expect(fixture.historyManager.redoCount, 0);

      fixture.historyManager.undo();

      expect(requireCut(fixture.project, cutA.id).metadata.memo, '');
      expect(fixture.editingSession.activeCutId, cutA.id);
      expect(fixture.historyManager.undoCount, 0);
      expect(fixture.historyManager.redoCount, 1);

      fixture.historyManager.redo();

      expect(requireCut(fixture.project, cutA.id).metadata.memo, 'General note');
      expect(fixture.editingSession.activeCutId, cutA.id);
      expect(fixture.historyManager.undoCount, 1);
      expect(fixture.historyManager.redoCount, 0);
    });

    test('updateCutNote writes the side it is told, one step, and asks '
        'that side whether anything changed', () {
      const right = SheetMemoSide.right;
      final cutA = _cut(
        id: 'cut-1',
        name: 'Cut A',
        metadata: const CutMetadata(memo: 'Same note'),
      );
      final fixture = _fixture(
        _project(
          tracks: [
            _track(id: 'track-1', name: 'Video', cuts: [cutA]),
          ],
        ),
        activeCutId: cutA.id,
      );

      fixture.coordinator.updateCutNote(
        cutId: cutA.id,
        note: 'Same note',
        side: right,
      );

      final written = requireCut(fixture.project, cutA.id).metadata;
      expect(written.memoOn(right), 'Same note');
      expect(fixture.historyManager.undoCount, 1, reason: 'the left said it');

      fixture.coordinator.updateCutNote(
        cutId: cutA.id,
        note: 'Same note',
        side: right,
      );
      expect(fixture.historyManager.undoCount, 1, reason: 'no change now');

      fixture.historyManager.undo();
      final undone = requireCut(fixture.project, cutA.id).metadata;
      expect(undone.memoOn(right), '');
      expect(undone.memo, 'Same note');
    });

    test('updateCutNote skips unchanged note without history entry', () {
      final cutA = _cut(
        id: 'cut-1',
        name: 'Cut A',
        metadata: const CutMetadata(memo: 'Same note'),
      );
      final fixture = _fixture(
        _project(
          tracks: [
            _track(id: 'track-1', name: 'Video', cuts: [cutA]),
          ],
        ),
        activeCutId: cutA.id,
      );
      final beforeJson = fixture.project.toJson();

      fixture.coordinator.updateCutNote(cutId: cutA.id, note: 'Same note');

      expect(fixture.project.toJson(), beforeJson);
      expect(requireCut(fixture.project, cutA.id).metadata.memo, 'Same note');
      expect(fixture.editingSession.activeCutId, cutA.id);
      expect(fixture.historyManager.undoCount, 0);
      expect(fixture.historyManager.redoCount, 0);
    });

    test('updateCutNote throws StateError when target cut is missing', () {
      final cutA = _cut(id: 'cut-1', name: 'Cut A');
      final fixture = _fixture(
        _project(
          tracks: [
            _track(id: 'track-1', name: 'Video', cuts: [cutA]),
          ],
        ),
        activeCutId: cutA.id,
      );
      final beforeJson = fixture.project.toJson();

      expect(
        () => fixture.coordinator.updateCutNote(
          cutId: const CutId('cut-missing'),
          note: 'General note',
        ),
        throwsA(
          isA<StateError>().having(
            (error) => error.toString(),
            'message',
            contains('Cut not found: cut-missing'),
          ),
        ),
      );

      expect(fixture.project.toJson(), beforeJson);
      expect(fixture.editingSession.activeCutId, cutA.id);
      expect(fixture.historyManager.undoCount, 0);
      expect(fixture.historyManager.redoCount, 0);
    });

    test('updateExposureMemo routes through history with undo/redo', () {
      final frame = _frame(id: 'frame-1');
      final layer = _layer(
        id: 'layer-1',
        kind: LayerKind.storyboard,
        frames: [frame],
      );
      final cutA = _cut(id: 'cut-1', name: 'Cut A', layers: [layer]);
      final fixture = _fixture(
        _project(
          tracks: [
            _track(id: 'track-1', name: 'Video', cuts: [cutA]),
          ],
        ),
        activeCutId: cutA.id,
      );
      const memo = ExposureMemo(actionMemo: 'Action', note: 'Note');

      ExposureMemo? memoAt(int index) => fixture
          .project
          .tracks
          .single
          .cuts
          .single
          .layers
          .single
          .timeline[index]
          ?.memo;

      fixture.coordinator.updateExposureMemo(
        cutId: cutA.id,
        layerId: layer.id,
        blockStartIndex: 0,
        memo: memo,
      );

      expect(memoAt(0), memo);
      expect(fixture.editingSession.activeCutId, cutA.id);
      expect(fixture.historyManager.undoCount, 1);
      expect(fixture.historyManager.redoCount, 0);

      fixture.historyManager.undo();

      expect(memoAt(0), isNull);
      expect(fixture.historyManager.undoCount, 0);
      expect(fixture.historyManager.redoCount, 1);

      fixture.historyManager.redo();

      expect(memoAt(0), memo);
      expect(fixture.historyManager.undoCount, 1);
      expect(fixture.historyManager.redoCount, 0);
    });

    test('updateExposureMemo skips an unchanged memo', () {
      final frame = _frame(id: 'frame-1');
      final layer = _layer(
        id: 'layer-1',
        kind: LayerKind.storyboard,
        frames: [frame],
      );
      final cutA = _cut(id: 'cut-1', name: 'Cut A', layers: [layer]);
      final fixture = _fixture(
        _project(
          tracks: [
            _track(id: 'track-1', name: 'Video', cuts: [cutA]),
          ],
        ),
        activeCutId: cutA.id,
      );
      // An EMPTY memo is what "no memo" already is, so writing one is a
      // no-op rather than an undo step over nothing.
      final beforeJson = fixture.project.toJson();

      fixture.coordinator.updateExposureMemo(
        cutId: cutA.id,
        layerId: layer.id,
        blockStartIndex: 0,
        memo: const ExposureMemo.empty(),
      );

      expect(fixture.project.toJson(), beforeJson);
      expect(fixture.historyManager.undoCount, 0);
      expect(fixture.historyManager.redoCount, 0);
    });

    test('updateExposureMemo refuses an index that starts no block', () {
      final frame = _frame(id: 'frame-1');
      final layer = _layer(
        id: 'layer-1',
        kind: LayerKind.storyboard,
        frames: [frame],
      );
      final cutA = _cut(id: 'cut-1', name: 'Cut A', layers: [layer]);
      final fixture = _fixture(
        _project(
          tracks: [
            _track(id: 'track-1', name: 'Video', cuts: [cutA]),
          ],
        ),
        activeCutId: cutA.id,
      );
      final beforeJson = fixture.project.toJson();

      expect(
        () => fixture.coordinator.updateExposureMemo(
          cutId: cutA.id,
          layerId: layer.id,
          blockStartIndex: 7,
          memo: const ExposureMemo(note: 'New'),
        ),
        throwsA(
          isA<StateError>().having(
            (error) => error.message,
            'message',
            'No exposure block starts at 7 on layer-1.',
          ),
        ),
      );

      expect(fixture.project.toJson(), beforeJson);
      expect(fixture.editingSession.activeCutId, cutA.id);
      expect(fixture.historyManager.undoCount, 0);
      expect(fixture.historyManager.redoCount, 0);
    });

    test('updateExposureMemo refuses a GHOST cell before it opens history — '
        'the same sentence the repository says', () {
      final frame = _frame(id: 'frame-1');
      final layer = Layer(
        id: const LayerId('layer-1'),
        name: 'layer-1',
        kind: LayerKind.animation,
        frames: [frame],
        // The block at 0 holds: frame 1 is its ghost (derived — the
        // repository settles run edges on every write, F-227 — so the cut
        // is two frames long, room for one).
        timeline: {
          0: TimelineExposure.drawing(frame.id, length: 1, endEdge: holdMark),
        },
      );
      final cutA = Cut(
        id: const CutId('cut-1'),
        name: 'Cut A',
        layers: [layer],
        duration: 2,
        canvasSize: const CanvasSize(width: 1280, height: 720),
      );
      final fixture = _fixture(
        _project(
          tracks: [
            _track(id: 'track-1', name: 'Video', cuts: [cutA]),
          ],
        ),
        activeCutId: cutA.id,
      );
      final beforeJson = fixture.project.toJson();

      expect(
        () => fixture.coordinator.updateExposureMemo(
          cutId: cutA.id,
          layerId: layer.id,
          blockStartIndex: 1,
          memo: const ExposureMemo(note: 'New'),
        ),
        throwsA(
          isA<StateError>().having(
            (error) => error.message,
            'message',
            'A ghost exposure is rederived, so it cannot hold a memo '
                '(layer-1 at 1).',
          ),
        ),
      );

      expect(fixture.project.toJson(), beforeJson);
      expect(fixture.historyManager.undoCount, 0);
      expect(fixture.historyManager.redoCount, 0);
    });

    test(
      'a move drag\'s reorder executes through history without changing '
      'activeCutId',
      () {
        final cutA = _cut(id: 'cut-1', name: 'Cut A');
        final cutB = _cut(id: 'cut-2', name: 'Cut B');
        final cutC = _cut(id: 'cut-3', name: 'Cut C');
        final fixture = _fixture(
          _project(
            tracks: [
              _track(id: 'track-1', name: 'Video', cuts: [cutA, cutB, cutC]),
            ],
          ),
          activeCutId: cutB.id,
        );

        fixture.coordinator.commitCutMoveReorder(
          trackId: const TrackId('track-1'),
          order: [cutB.id, cutC.id, cutA.id],
          beforeGaps: const {},
          afterGaps: const {},
        );

        expect(fixture.cutsFor(const TrackId('track-1')), [cutB, cutC, cutA]);
        expect(fixture.editingSession.activeCutId, cutB.id);
        expect(fixture.historyManager.undoCount, 1);
        expect(fixture.historyManager.redoCount, 0);

        fixture.historyManager.undo();

        expect(fixture.cutsFor(const TrackId('track-1')), [cutA, cutB, cutC]);
        expect(fixture.editingSession.activeCutId, cutB.id);
        expect(fixture.historyManager.undoCount, 0);
        expect(fixture.historyManager.redoCount, 1);

        fixture.historyManager.redo();

        expect(fixture.cutsFor(const TrackId('track-1')), [cutB, cutC, cutA]);
        expect(fixture.editingSession.activeCutId, cutB.id);
        expect(fixture.historyManager.undoCount, 1);
        expect(fixture.historyManager.redoCount, 0);
      },
    );


    test(
      'deleteCut deletes an active cut and lets the command select fallback',
      () {
        final cutA = _cut(id: 'cut-1', name: 'Cut A');
        final cutB = _cut(id: 'cut-2', name: 'Cut B');
        final fixture = _fixture(
          _project(
            tracks: [
              _track(id: 'track-1', name: 'Video', cuts: [cutA, cutB]),
            ],
          ),
          activeCutId: cutA.id,
        );

        // ⑱: the survivor keeps its FRAME, so it is no longer the same
        // value — its leading gap now carries the deleted cut's frames.
        // This oracle is about WHICH cuts remain, so it reads ids; the gap
        // itself is pinned in delete_cut_command_test.
        List<String> cutIds() => [
          for (final cut in fixture.cutsFor(const TrackId('track-1')))
            cut.id.value,
        ];

        fixture.coordinator.deleteCut(cutId: cutA.id);

        expect(cutIds(), ['cut-2']);
        expect(fixture.editingSession.activeCutId, cutB.id);
        expect(fixture.historyManager.undoCount, 1);

        fixture.historyManager.undo();

        expect(fixture.cutsFor(const TrackId('track-1')), [cutA, cutB]);
        expect(fixture.editingSession.activeCutId, cutA.id);
        expect(fixture.historyManager.redoCount, 1);

        fixture.historyManager.redo();

        expect(cutIds(), ['cut-2']);
        expect(fixture.editingSession.activeCutId, cutB.id);
        expect(fixture.historyManager.undoCount, 1);
      },
    );

    test('deleteCut removes a non-active cut without changing activeCutId', () {
      final activeCut = _cut(id: 'cut-1', name: 'Active');
      final deletedCut = _cut(id: 'cut-2', name: 'Deleted');
      final fixture = _fixture(
        _project(
          tracks: [
            _track(id: 'track-1', name: 'Video', cuts: [activeCut, deletedCut]),
          ],
        ),
        activeCutId: activeCut.id,
      );

      fixture.coordinator.deleteCut(cutId: deletedCut.id);

      expect(fixture.cutsFor(const TrackId('track-1')), [activeCut]);
      expect(fixture.editingSession.activeCutId, activeCut.id);
      expect(fixture.historyManager.undoCount, 1);

      fixture.historyManager.undo();

      expect(fixture.cutsFor(const TrackId('track-1')), [
        activeCut,
        deletedCut,
      ]);
      expect(fixture.editingSession.activeCutId, activeCut.id);
      expect(fixture.historyManager.redoCount, 1);

      fixture.historyManager.redo();

      expect(fixture.cutsFor(const TrackId('track-1')), [activeCut]);
      expect(fixture.editingSession.activeCutId, activeCut.id);
      expect(fixture.historyManager.undoCount, 1);
    });

    test('R28 #14: deleting the LAST cut empties the track — no replacement '
        'is conjured, and undo brings the real cut back', () {
      final onlyCut = _cut(
        id: 'cut-1',
        name: 'Only',
        layers: [_layer(id: 'layer-1')],
      );
      final fixture = _fixture(
        _project(
          tracks: [
            _track(id: 'track-1', name: 'Video', cuts: [onlyCut]),
          ],
        ),
        activeCutId: onlyCut.id,
      );

      fixture.coordinator.deleteCut(cutId: onlyCut.id);

      expect(
        fixture.cutsFor(const TrackId('track-1')),
        isEmpty,
        reason: 'R28 #14: "컷도 1개도 없는 상황 허용" — a delete must actually '
            'be able to clear the track',
      );
      expect(
        fixture.editingSession.activeCutId,
        isNull,
        reason: 'the empty track is the no-active-cut state the editor '
            'already shows over a storyboard gap',
      );
      expect(fixture.historyManager.undoCount, 1);

      fixture.historyManager.undo();

      expect(fixture.cutsFor(const TrackId('track-1')), [onlyCut]);
      expect(fixture.editingSession.activeCutId, onlyCut.id);
      expect(fixture.historyManager.redoCount, 1);

      fixture.historyManager.redo();

      expect(fixture.cutsFor(const TrackId('track-1')), isEmpty);
      expect(fixture.editingSession.activeCutId, isNull);
    });

    test(
      'copyCut mints a cut of its own, uses the default copy name, and '
      'records undo/redo',
      () {
        final sourceCut = _cut(
          id: 'cut-1',
          name: 'Source',
          layers: [
            _layer(
              id: 'layer-1',
              frames: [
                _frame(id: 'frame-1'),
                _frame(id: 'frame-3'),
              ],
            ),
          ],
        );
        final targetCut = _cut(
          id: 'cut-3',
          name: 'Target Existing',
          layers: [
            _layer(
              id: 'layer-3',
              frames: [_frame(id: 'frame-2')],
            ),
          ],
        );
        final fixture = _fixture(
          _project(
            tracks: [
              _track(
                id: 'track-source',
                name: 'Source Track',
                cuts: [sourceCut],
              ),
              _track(
                id: 'track-target',
                name: 'Target Track',
                cuts: [targetCut],
              ),
            ],
          ),
          activeCutId: sourceCut.id,
        );

        fixture.coordinator.copyCut(
          fixture.coordinator.copied(sourceCut),
          placed: (
            landing: (
              trackId: const TrackId('track-target'),
              index: null,
              leadingGapFrames: 0,
            ),
            roomAfter: 0,
          ),
        );

        var targetCuts = fixture.cutsFor(const TrackId('track-target'));
        expect(targetCuts, hasLength(2));
        final duplicate = targetCuts.last;
        final existing = [sourceCut.id, targetCut.id];
        expect(existing, isNot(contains(duplicate.id)));
        expect(duplicate.name, 'Source Copy');
        expect(
          [
            for (final cut in [sourceCut, targetCut])
              for (final layer in cut.layers) layer.id,
          ],
          isNot(contains(duplicate.layers.single.id)),
        );
        final cels = [
          for (final frame in duplicate.layers.single.frames) frame.id,
        ];
        expect(cels, hasLength(2));
        expect(cels.toSet(), hasLength(2), reason: 'two cels, two ids');
        expect(
          cels,
          everyElement(
            isNot(
              anyOf(
                const FrameId('frame-1'),
                const FrameId('frame-2'),
                const FrameId('frame-3'),
              ),
            ),
          ),
        );
        expect(fixture.cutsFor(const TrackId('track-source')), [sourceCut]);
        expect(fixture.editingSession.activeCutId, duplicate.id);
        expect(fixture.historyManager.undoCount, 1);

        fixture.historyManager.undo();

        expect(fixture.cutsFor(const TrackId('track-target')), [targetCut]);
        expect(fixture.editingSession.activeCutId, sourceCut.id);
        expect(fixture.historyManager.redoCount, 1);

        fixture.historyManager.redo();

        targetCuts = fixture.cutsFor(const TrackId('track-target'));
        expect(targetCuts.last, duplicate);
        expect(fixture.editingSession.activeCutId, duplicate.id);
        expect(fixture.historyManager.undoCount, 1);
      },
    );

    test('updateLayerKind routes through history with undo/redo', () {
      final layer = _layer(id: 'layer-1');
      final cutA = _cut(id: 'cut-1', name: 'Cut A', layers: [layer]);
      final fixture = _fixture(
        _project(
          tracks: [
            _track(id: 'track-1', name: 'Video', cuts: [cutA]),
          ],
        ),
        activeCutId: cutA.id,
      );

      fixture.coordinator.updateLayerKind(
        cutId: cutA.id,
        layerId: layer.id,
        kind: LayerKind.storyboard,
      );

      expect(requireLayerAnywhere(fixture.project, layer.id).kind, LayerKind.storyboard);
      expect(fixture.editingSession.activeCutId, cutA.id);
      expect(fixture.historyManager.undoCount, 1);
      expect(fixture.historyManager.redoCount, 0);

      fixture.historyManager.undo();

      expect(requireLayerAnywhere(fixture.project, layer.id).kind, LayerKind.animation);
      expect(fixture.editingSession.activeCutId, cutA.id);
      expect(fixture.historyManager.undoCount, 0);
      expect(fixture.historyManager.redoCount, 1);

      fixture.historyManager.redo();

      expect(requireLayerAnywhere(fixture.project, layer.id).kind, LayerKind.storyboard);
      expect(fixture.editingSession.activeCutId, cutA.id);
      expect(fixture.historyManager.undoCount, 1);
      expect(fixture.historyManager.redoCount, 0);
    });

    test('updateLayerKind skips unchanged kind without history entry', () {
      final layer = _layer(id: 'layer-1', kind: LayerKind.storyboard);
      final cutA = _cut(id: 'cut-1', name: 'Cut A', layers: [layer]);
      final fixture = _fixture(
        _project(
          tracks: [
            _track(id: 'track-1', name: 'Video', cuts: [cutA]),
          ],
        ),
        activeCutId: cutA.id,
      );
      final beforeJson = fixture.project.toJson();

      fixture.coordinator.updateLayerKind(
        cutId: cutA.id,
        layerId: layer.id,
        kind: LayerKind.storyboard,
      );

      expect(fixture.project.toJson(), beforeJson);
      expect(fixture.editingSession.activeCutId, cutA.id);
      expect(fixture.historyManager.undoCount, 0);
      expect(fixture.historyManager.redoCount, 0);
    });

    test('updateLayerKind refuses instruction on either side', () {
      final cel = _layer(id: 'layer-1');
      final instruction = _layer(id: 'layer-2', kind: LayerKind.instruction);
      final cutA = _cut(id: 'cut-1', name: 'Cut A', layers: [cel, instruction]);
      final fixture = _fixture(
        _project(
          tracks: [
            _track(id: 'track-1', name: 'Video', cuts: [cutA]),
          ],
        ),
        activeCutId: cutA.id,
      );

      expect(
        () => fixture.coordinator.updateLayerKind(
          cutId: cutA.id,
          layerId: cel.id,
          kind: LayerKind.instruction,
        ),
        throwsStateError,
      );
      expect(
        () => fixture.coordinator.updateLayerKind(
          cutId: cutA.id,
          layerId: instruction.id,
          kind: LayerKind.animation,
        ),
        throwsStateError,
      );
      expect(fixture.historyManager.undoCount, 0);
    });

    test('updateLayerKind keeps the SE floor of two', () {
      final se1 = _layer(id: 'layer-1', kind: LayerKind.se);
      final se2 = _layer(id: 'layer-2', kind: LayerKind.se);
      final se3 = _layer(id: 'layer-3', kind: LayerKind.se);
      final cutA = _cut(id: 'cut-1', name: 'Cut A', layers: [se1, se2, se3]);
      final fixture = _fixture(
        _project(
          tracks: [
            _track(id: 'track-1', name: 'Video', cuts: [cutA]),
          ],
        ),
        activeCutId: cutA.id,
      );

      // Three SE rows: converting one away is fine.
      fixture.coordinator.updateLayerKind(
        cutId: cutA.id,
        layerId: se3.id,
        kind: LayerKind.animation,
      );
      expect(requireLayerAnywhere(fixture.project, se3.id).kind, LayerKind.animation);
      expect(fixture.historyManager.undoCount, 1);

      // Down at the floor: silently refused, no history entry.
      fixture.coordinator.updateLayerKind(
        cutId: cutA.id,
        layerId: se2.id,
        kind: LayerKind.animation,
      );
      expect(requireLayerAnywhere(fixture.project, se2.id).kind, LayerKind.se);
      expect(fixture.historyManager.undoCount, 1);
    });

    test("updateDirectionSpans writes a direction row's blocks through "
        'history and dedupes', () {
      final instruction = _layer(id: 'layer-1', kind: LayerKind.instruction);
      final cel = _layer(id: 'layer-2');
      final cutA = _cut(id: 'cut-1', name: 'Cut A', layers: [instruction, cel]);
      final fixture = _fixture(
        _project(
          tracks: [
            _track(id: 'track-1', name: 'Video', cuts: [cutA]),
          ],
        ),
        activeCutId: cutA.id,
      );
      const span = InstructionEvent(
        instructionId: 'fi',
        length: 12,
        valueA: 'A',
        valueB: 'B',
      );
      // A span IS a block (R27): the edit lays one, on a cel of its own.
      Layer laid(Layer row) => row.copyWith(
        frames: [...row.frames, _frame(id: 'span-cel')],
        timeline: {
          0: TimelineExposure.drawing(
            const FrameId('span-cel'),
            length: 12,
            instruction: span.writing,
          ),
        },
      );

      fixture.coordinator.updateDirectionSpans(
        cutId: cutA.id,
        layerId: instruction.id,
        spans: laid,
      );
      expect(
        requireLayerAnywhere(fixture.project, instruction.id).instructions[0],
        span,
      );
      expect(fixture.historyManager.undoCount, 1);

      // An edit that changes nothing: no new history entry.
      fixture.coordinator.updateDirectionSpans(
        cutId: cutA.id,
        layerId: instruction.id,
        spans: (row) => row,
      );
      expect(fixture.historyManager.undoCount, 1);

      fixture.historyManager.undo();
      expect(
        requireLayerAnywhere(fixture.project, instruction.id).instructions,
        isEmpty,
      );
      fixture.historyManager.redo();
      expect(
        requireLayerAnywhere(fixture.project, instruction.id).instructions[0],
        span,
      );

      // Only a direction row's spans ride its blocks.
      expect(
        () => fixture.coordinator.updateDirectionSpans(
          cutId: cutA.id,
          layerId: cel.id,
          spans: laid,
        ),
        throwsStateError,
      );
    });

    test('updateCameraInstructionSet edits the vocabulary through history '
        'and dedupes', () {
      final cutA = _cut(id: 'cut-1', name: 'Cut A');
      final fixture = _fixture(
        _project(
          tracks: [
            _track(id: 'track-1', name: 'Video', cuts: [cutA]),
          ],
        ),
        activeCutId: cutA.id,
      );
      final custom = CameraInstructionSet(
        defs: [
          ...CameraInstructionSet.standard.defs,
          const CameraInstructionDef(
            id: 'custom-blur',
            name: 'ブレ',
            iconKey: 'shake',
          ),
        ],
      );

      fixture.coordinator.updateCameraInstructionSet(custom);
      expect(fixture.project.cameraInstructions, custom);
      expect(fixture.historyManager.undoCount, 1);

      fixture.coordinator.updateCameraInstructionSet(custom);
      expect(fixture.historyManager.undoCount, 1);

      fixture.historyManager.undo();
      expect(fixture.project.cameraInstructions, CameraInstructionSet.standard);
    });

    test('updateMediaAssets edits the pool through history and dedupes', () {
      final cutA = _cut(id: 'cut-1', name: 'Cut A');
      final fixture = _fixture(
        _project(
          tracks: [
            _track(id: 'track-1', name: 'Video', cuts: [cutA]),
          ],
        ),
        activeCutId: cutA.id,
      );
      final pool = [MediaAsset(path: '/snd/foot.wav', name: '발소리')];

      fixture.coordinator.updateMediaAssets(pool);
      expect(fixture.project.mediaAssets, pool);
      expect(fixture.historyManager.undoCount, 1);

      // Unchanged pool is a no-op.
      fixture.coordinator.updateMediaAssets(pool);
      expect(fixture.historyManager.undoCount, 1);

      fixture.historyManager.undo();
      expect(fixture.project.mediaAssets, isEmpty);
    });

    test('relinkMediaAsset rewrites the pool entry AND every referencing '
        'clip in one undo step; clip identity elsewhere survives', () {
      const oldPath = '/snd/old/foot.wav';
      const newPath = '/snd/new/foot.wav';
      final seLayer = Layer(
        id: const LayerId('se-1'),
        name: 'S1',
        kind: LayerKind.se,
        frames: [
          Frame(id: const FrameId('f1'), duration: 1),
          Frame(id: const FrameId('f2'), duration: 1),
        ],
        timeline: {
          0: const TimelineExposure.drawing(FrameId('f1'), length: 2),
          2: const TimelineExposure.drawing(FrameId('f2'), length: 2),
        },
        audioClips: [
          AudioClip(filePath: oldPath, frameId: const FrameId('f1')),
          AudioClip(filePath: '/snd/other.wav', frameId: const FrameId('f2')),
        ],
      );
      final cutA = _cut(id: 'cut-1', name: 'Cut A', layers: [seLayer]);
      final untouchedCut = _cut(id: 'cut-2', name: 'Cut B');
      final fixture = _fixture(
        _project(
          tracks: [
            _track(id: 'track-1', name: 'Video', cuts: [cutA, untouchedCut]),
          ],
        ),
        activeCutId: cutA.id,
      );
      fixture.coordinator.updateMediaAssets([
        MediaAsset(path: oldPath, name: '발소리'),
        MediaAsset(path: '/snd/other.wav', name: 'other.wav'),
      ]);
      final untouchedBefore = fixture.project.tracks.single.cuts[1];

      fixture.coordinator.relinkMediaAsset(oldPath: oldPath, newPath: newPath);

      expect(fixture.project.mediaAssetByPath(newPath)?.name, '발소리');
      expect(fixture.project.mediaAssetByPath(oldPath), isNull);
      final clips =
          fixture.project.tracks.single.cuts.first.layers.single.audioClips;
      expect(clips.first.filePath, newPath);
      expect(clips.first.frameId, const FrameId('f1'));
      expect(clips.last.filePath, '/snd/other.wav');
      // Untouched subtrees keep their identity (cache warmth).
      expect(
        identical(fixture.project.tracks.single.cuts[1], untouchedBefore),
        isTrue,
      );

      fixture.historyManager.undo();
      expect(fixture.project.mediaAssetByPath(oldPath)?.name, '발소리');
      expect(
        fixture
            .project
            .tracks
            .single
            .cuts
            .first
            .layers
            .single
            .audioClips
            .first
            .filePath,
        oldPath,
      );

      // Guards: same path, unknown asset, or occupied target are no-ops.
      final undoCountBefore = fixture.historyManager.undoCount;
      fixture.coordinator.relinkMediaAsset(oldPath: oldPath, newPath: oldPath);
      fixture.coordinator.relinkMediaAsset(
        oldPath: '/missing.wav',
        newPath: newPath,
      );
      fixture.coordinator.relinkMediaAsset(
        oldPath: oldPath,
        newPath: '/snd/other.wav',
      );
      expect(fixture.historyManager.undoCount, undoCountBefore);
    });

    test('duplicateLayer carries instruction spans to the copy', () {
      final instruction = Layer(
        id: const LayerId('layer-1'),
        name: 'CAM 1',
        kind: LayerKind.instruction,
        frames: const [],
        timeline: const {},
        instructions: {
          3: const InstructionEvent(instructionId: 'pan', length: 6),
        },
      );
      final cutA = _cut(id: 'cut-1', name: 'Cut A', layers: [instruction]);
      final fixture = _fixture(
        _project(
          tracks: [
            _track(id: 'track-1', name: 'Video', cuts: [cutA]),
          ],
        ),
        activeCutId: cutA.id,
      );

      final copyId = fixture.coordinator.duplicateLayer(
        cutId: cutA.id,
        sourceLayerId: instruction.id,
      ).layerId;

      final copy = requireLayerAnywhere(fixture.project, copyId);
      expect(copy.kind, LayerKind.instruction);
      expect(
        copy.instructions[3],
        const InstructionEvent(instructionId: 'pan', length: 6),
      );
    });

    test('updateLayerAudioClips edits SE rows through history, dedupes and '
        'guards the kind', () {
      final se = _layer(id: 'layer-1', kind: LayerKind.se);
      final cel = _layer(id: 'layer-2');
      final cutA = _cut(id: 'cut-1', name: 'Cut A', layers: [se, cel]);
      final fixture = _fixture(
        _project(
          tracks: [
            _track(id: 'track-1', name: 'Video', cuts: [cutA]),
          ],
        ),
        activeCutId: cutA.id,
      );
      final clips = [
        AudioClip(filePath: 'voice.wav', frameId: const FrameId('se-voice')),
      ];

      fixture.coordinator.updateLayerAudioClips(
        cutId: cutA.id,
        layerId: se.id,
        audioClips: clips,
      );
      expect(requireLayerAnywhere(fixture.project, se.id).audioClips, clips);
      expect(fixture.historyManager.undoCount, 1);

      // Unchanged list: no new history entry.
      fixture.coordinator.updateLayerAudioClips(
        cutId: cutA.id,
        layerId: se.id,
        audioClips: clips,
      );
      expect(fixture.historyManager.undoCount, 1);

      fixture.historyManager.undo();
      expect(requireLayerAnywhere(fixture.project, se.id).audioClips, isEmpty);
      fixture.historyManager.redo();
      expect(requireLayerAnywhere(fixture.project, se.id).audioClips, clips);

      expect(
        () => fixture.coordinator.updateLayerAudioClips(
          cutId: cutA.id,
          layerId: cel.id,
          audioClips: clips,
        ),
        throwsStateError,
      );
    });

    test('updateLayerAudioClips reaches TRACK-owned SE rows (UI-R7 #4: media '
        'drops used to dead-end in the cut-scoped lookup)', () {
      final trackSe = _layer(id: 'track-se-1', kind: LayerKind.se);
      final cutA = _cut(id: 'cut-1', name: 'Cut A');
      final fixture = _fixture(
        _project(
          tracks: [
            _track(
              id: 'track-1',
              name: 'Video',
              cuts: [cutA],
              seLayers: [trackSe],
            ),
          ],
        ),
        activeCutId: cutA.id,
      );
      final clips = [
        AudioClip(filePath: 'foot.wav', frameId: const FrameId('se-foot')),
      ];

      fixture.coordinator.updateLayerAudioClips(
        cutId: cutA.id,
        layerId: trackSe.id,
        audioClips: clips,
      );
      expect(requireLayerAnywhere(fixture.project, trackSe.id).audioClips, clips);

      fixture.historyManager.undo();
      expect(requireLayerAnywhere(fixture.project, trackSe.id).audioClips, isEmpty);
      fixture.historyManager.redo();
      expect(requireLayerAnywhere(fixture.project, trackSe.id).audioClips, clips);
    });

    test('duplicateLayer carries audio clips to the SE copy', () {
      final se = Layer(
        id: const LayerId('layer-1'),
        name: 'S1',
        kind: LayerKind.se,
        frames: const [],
        timeline: const {},
        audioClips: [
          AudioClip(filePath: 'voice.wav', frameId: const FrameId('se-voice')),
        ],
      );
      final cutA = _cut(id: 'cut-1', name: 'Cut A', layers: [se]);
      final fixture = _fixture(
        _project(
          tracks: [
            _track(id: 'track-1', name: 'Video', cuts: [cutA]),
          ],
        ),
        activeCutId: cutA.id,
      );

      final copyId = fixture.coordinator.duplicateLayer(
        cutId: cutA.id,
        sourceLayerId: se.id,
      ).layerId;

      final copy = requireLayerAnywhere(fixture.project, copyId);
      expect(copy.kind, LayerKind.se);
      expect(copy.audioClips.single.filePath, 'voice.wav');
    });

    test('R28 #14: deleteLayer keeps the SE and instruction floors, but the '
        'DRAWING floor is gone — the action section may empty out', () {
      final cel = _layer(id: 'layer-1');
      final se1 = _layer(id: 'layer-2', kind: LayerKind.se);
      final se2 = _layer(id: 'layer-3', kind: LayerKind.se);
      final se3 = _layer(id: 'layer-4', kind: LayerKind.se);
      final instruction = _layer(id: 'layer-5', kind: LayerKind.instruction);
      final cutA = _cut(
        id: 'cut-1',
        name: 'Cut A',
        layers: [cel, se1, se2, se3, instruction],
      );
      final fixture = _fixture(
        _project(
          tracks: [
            _track(id: 'track-1', name: 'Video', cuts: [cutA]),
          ],
        ),
        activeCutId: cutA.id,
      );

      // The third SE row deletes; the floor pair does not.
      fixture.coordinator.deleteLayer(cutId: cutA.id, layerId: se3.id);
      expect(fixture.historyManager.undoCount, 1);
      fixture.coordinator.deleteLayer(cutId: cutA.id, layerId: se2.id);
      expect(fixture.historyManager.undoCount, 1);

      // The only instruction row does not delete.
      fixture.coordinator.deleteLayer(cutId: cutA.id, layerId: instruction.id);
      expect(fixture.historyManager.undoCount, 1);

      // R28 #14: the LAST drawing-section layer DOES delete now — "액션
      // 레이어가 1개도 없는상황 허용". The sheet fixtures (SE pair,
      // instruction row) keep their floors; the action section does not.
      fixture.coordinator.deleteLayer(cutId: cutA.id, layerId: cel.id);
      expect(fixture.historyManager.undoCount, 2);
      final remaining = fixture.project.tracks.single.cuts.single.layers;
      expect(remaining, hasLength(3));
      expect(
        remaining.where((layer) => layer.kind == LayerKind.animation),
        isEmpty,
      );

      // ...and it comes back.
      fixture.historyManager.undo();
      expect(
        fixture.project.tracks.single.cuts.single.layers.map((l) => l.id),
        contains(cel.id),
      );
    });

    test('setLayerTimesheet flips the flag through history', () {
      final layer = _layer(id: 'layer-1');
      final cutA = _cut(id: 'cut-1', name: 'Cut A', layers: [layer]);
      final fixture = _fixture(
        _project(
          tracks: [
            _track(id: 'track-1', name: 'Video', cuts: [cutA]),
          ],
        ),
        activeCutId: cutA.id,
      );

      fixture.coordinator.setLayerTimesheet(
        cutId: cutA.id,
        layerId: layer.id,
        onTimesheet: false,
      );

      expect(requireLayerAnywhere(fixture.project, layer.id).onTimesheet, isFalse);
      expect(fixture.historyManager.undoCount, 1);

      fixture.historyManager.undo();

      expect(requireLayerAnywhere(fixture.project, layer.id).onTimesheet, isTrue);
      expect(fixture.historyManager.redoCount, 1);

      fixture.historyManager.redo();

      expect(requireLayerAnywhere(fixture.project, layer.id).onTimesheet, isFalse);
      expect(fixture.historyManager.undoCount, 1);
    });

    test('setLayerTimesheet skips unchanged flag without history entry', () {
      final layer = _layer(id: 'layer-1');
      final cutA = _cut(id: 'cut-1', name: 'Cut A', layers: [layer]);
      final fixture = _fixture(
        _project(
          tracks: [
            _track(id: 'track-1', name: 'Video', cuts: [cutA]),
          ],
        ),
        activeCutId: cutA.id,
      );
      final beforeJson = fixture.project.toJson();

      fixture.coordinator.setLayerTimesheet(
        cutId: cutA.id,
        layerId: layer.id,
        onTimesheet: true,
      );

      expect(fixture.project.toJson(), beforeJson);
      expect(fixture.historyManager.undoCount, 0);
    });

    test('setLayerTimesheet toggles the camera layer too (unified layer '
        'controls — it gates the printed CAM column)', () {
      final cameraLayer = _layer(id: 'camera-1', kind: LayerKind.camera);
      final cutA = _cut(id: 'cut-1', name: 'Cut A', layers: [cameraLayer]);
      final fixture = _fixture(
        _project(
          tracks: [
            _track(id: 'track-1', name: 'Video', cuts: [cutA]),
          ],
        ),
        activeCutId: cutA.id,
      );

      fixture.coordinator.setLayerTimesheet(
        cutId: cutA.id,
        layerId: cameraLayer.id,
        onTimesheet: false,
      );

      expect(requireLayerAnywhere(fixture.project, cameraLayer.id).onTimesheet, isFalse);
      expect(fixture.historyManager.undoCount, 1);
      fixture.historyManager.undo();
      expect(requireLayerAnywhere(fixture.project, cameraLayer.id).onTimesheet, isTrue);
    });

    test('setTimesheetInfo updates through history and dedupes', () {
      final cutA = _cut(id: 'cut-1', name: 'Cut A');
      final fixture = _fixture(
        _project(
          tracks: [
            _track(id: 'track-1', name: 'Video', cuts: [cutA]),
          ],
        ),
        activeCutId: cutA.id,
      );
      const info = TimesheetInfo(
        title: 'YOASOBI',
        episode: 'MV',
      );

      fixture.coordinator.setTimesheetInfo(info);

      expect(fixture.project.timesheetInfo, info);
      expect(fixture.historyManager.undoCount, 1);

      fixture.coordinator.setTimesheetInfo(info);
      expect(fixture.historyManager.undoCount, 1, reason: 'no-op dedupe');

      fixture.historyManager.undo();
      expect(fixture.project.timesheetInfo, TimesheetInfo.empty);

      fixture.historyManager.redo();
      expect(fixture.project.timesheetInfo, info);
    });

    test('setLayerMark sets the mark through history and dedupes', () {
      final layer = _layer(id: 'layer-1');
      final cutA = _cut(id: 'cut-1', name: 'Cut A', layers: [layer]);
      final fixture = _fixture(
        _project(
          tracks: [
            _track(id: 'track-1', name: 'Video', cuts: [cutA]),
          ],
        ),
        activeCutId: cutA.id,
      );

      fixture.coordinator.setLayerMark(
        cutId: cutA.id,
        layerId: layer.id,
        mark: const LayerMark(process: LayerProcess.key),
      );

      expect(requireLayerAnywhere(fixture.project, layer.id).mark, const LayerMark(process: LayerProcess.key));
      expect(fixture.historyManager.undoCount, 1);

      fixture.coordinator.setLayerMark(
        cutId: cutA.id,
        layerId: layer.id,
        mark: const LayerMark(process: LayerProcess.key),
      );

      expect(fixture.historyManager.undoCount, 1);

      fixture.historyManager.undo();

      expect(requireLayerAnywhere(fixture.project, layer.id).mark, LayerMark.none);
      expect(fixture.historyManager.redoCount, 1);

      fixture.historyManager.redo();

      expect(requireLayerAnywhere(fixture.project, layer.id).mark, const LayerMark(process: LayerProcess.key));
    });

    test(
      'updateLayerKind rejects duplicate storyboard without history entry',
      () {
        final storyboard = _layer(
          id: 'layer-storyboard',
          kind: LayerKind.storyboard,
        );
        final animation = _layer(id: 'layer-animation');
        final cutA = _cut(
          id: 'cut-1',
          name: 'Cut A',
          layers: [storyboard, animation],
        );
        final fixture = _fixture(
          _project(
            tracks: [
              _track(id: 'track-1', name: 'Video', cuts: [cutA]),
            ],
          ),
          activeCutId: cutA.id,
        );
        final beforeJson = fixture.project.toJson();

        expect(
          () => fixture.coordinator.updateLayerKind(
            cutId: cutA.id,
            layerId: animation.id,
            kind: LayerKind.storyboard,
          ),
          throwsStateError,
        );

        expect(fixture.project.toJson(), beforeJson);
        expect(fixture.historyManager.undoCount, 0);
        expect(fixture.historyManager.redoCount, 0);
      },
    );

    test(
      'pasteLayer inserts payload after requested raw index and is undoable',
      () {
        final layerA = _layer(id: 'A');
        final layerB = _layer(id: 'B');
        final layerC = _layer(id: 'C');
        final cut = _cut(id: 'cut-1', layers: [layerA, layerB, layerC]);
        final fixture = _fixture(
          _project(
            tracks: [
              _track(id: 'track-1', name: 'Video', cuts: [cut]),
            ],
          ),
          activeCutId: cut.id,
        );

        final pastedLayerId = fixture.coordinator.pasteLayer(
          cutId: cut.id,
          payload: copyLayerToPayload(layerA),
          insertionIndex: 2,
        ).layerId;

        expect(
          requireCut(fixture.project, cut.id).layers.map((layer) => layer.name),
          ['A', 'B', 'A', 'C'],
        );
        expect(requireLayerAnywhere(fixture.project, pastedLayerId).id, pastedLayerId);
        expect(fixture.historyManager.undoCount, 1);

        fixture.historyManager.undo();
        expect(
          requireCut(fixture.project, cut.id).layers.map((layer) => layer.name),
          ['A', 'B', 'C'],
        );

        fixture.historyManager.redo();
        expect(
          requireCut(fixture.project, cut.id).layers.map((layer) => layer.name),
          ['A', 'B', 'A', 'C'],
        );
      },
    );

    test('createCut lands to the RIGHT of the active cut and counts from it '
        '(UI-R7 #3: the cut name IS the cut number)', () {
      final cutA = _cut(id: 'cut-1', name: '1');
      final cutB = _cut(id: 'cut-2', name: 'Opening');
      final fixture = _fixture(
        _project(
          tracks: [
            _track(id: 'track-1', name: 'Video', cuts: [cutA, cutB]),
          ],
        ),
        activeCutId: cutA.id,
      );

      fixture.coordinator.createCut(trackId: const TrackId('track-1'));

      // The new cut lands to the RIGHT of the active one and counts from
      // it: '1' → '2', inserted between '1' and 'Opening'.
      expect(
        fixture.project.tracks.single.cuts.map((cut) => cut.name),
        ['1', '2', 'Opening'],
      );
    });

    test('createCut splits when the next number is spoken for', () {
      final cutA = _cut(id: 'cut-1', name: '39');
      final cutB = _cut(id: 'cut-2', name: '40');
      final fixture = _fixture(
        _project(
          tracks: [
            _track(id: 'track-1', name: 'Video', cuts: [cutA, cutB]),
          ],
        ),
        activeCutId: cutA.id,
      );

      fixture.coordinator.createCut(trackId: const TrackId('track-1'));

      expect(
        fixture.project.tracks.single.cuts.map((cut) => cut.name),
        ['39', '39A', '40'],
      );
    });

    test('the default project cut is named "1" — bare numbers, no prefix '
        '(UI-R7 #3)', () {
      final project = createDefaultProject();
      expect(project.tracks.single.cuts.single.name, '1');
    });

    test('copyCut uses caller-provided duplicate name when supplied', () {
      final sourceCut = _cut(id: 'cut-1', name: 'Source');
      final fixture = _fixture(
        _project(
          tracks: [
            _track(id: 'track-1', name: 'Video', cuts: [sourceCut]),
          ],
        ),
        activeCutId: sourceCut.id,
      );

      fixture.coordinator.copyCut(
        fixture.coordinator.copied(sourceCut),
        placed: (
          landing: (
            trackId: const TrackId('track-1'),
            index: null,
            leadingGapFrames: 0,
          ),
          roomAfter: 0,
        ),
        newName: 'Custom Duplicate',
      );

      expect(
        fixture.cutsFor(const TrackId('track-1')).last.name,
        'Custom Duplicate',
      );
    });
  });
}

/// A project of one track holding one cut, stood on.
_Fixture _oneCutFixture() {
  final cut = _cut(id: 'cut-2', name: 'Existing', layers: [_layer(id: 'l')]);
  return _fixture(
    _project(
      tracks: [
        _track(id: 'track-1', name: 'Video', cuts: [cut]),
      ],
    ),
    activeCutId: cut.id,
  );
}

_Fixture _fixture(Project project, {required CutId activeCutId}) {
  final repository = ProjectRepository(initialProject: project);
  final editingSession = EditingSessionState(activeCutId: activeCutId);
  final historyManager = HistoryManager();
  return _Fixture(
    repository: repository,
    editingSession: editingSession,
    historyManager: historyManager,
    coordinator: CutCommandCoordinator(
      repository: repository,
      editingSession: editingSession,
      historyManager: historyManager,
    ),
  );
}

class _Fixture {
  const _Fixture({
    required this.repository,
    required this.editingSession,
    required this.historyManager,
    required this.coordinator,
  });

  final ProjectRepository repository;
  final EditingSessionState editingSession;
  final HistoryManager historyManager;
  final CutCommandCoordinator coordinator;

  Project get project => repository.requireProject();

  List<Cut> cutsFor(TrackId trackId) {
    for (final track in project.tracks) {
      if (track.id == trackId) {
        return track.cuts;
      }
    }

    throw StateError('Track not found: $trackId');
  }
}

Project _project({required List<Track> tracks}) {
  return Project(
    id: const ProjectId('project-1'),
    name: 'Project',
    tracks: tracks,
    createdAt: DateTime.utc(2024),
  );
}

Track _track({
  required String id,
  required String name,
  List<Cut> cuts = const [],
  List<Layer> seLayers = const [],
}) {
  return Track(id: TrackId(id), name: name, cuts: cuts, seLayers: seLayers);
}

Cut _cut({
  String id = 'cut-1',
  String name = 'Cut',
  List<Layer>? layers,
  CutMetadata metadata = const CutMetadata.empty(),
}) {
  return Cut(
    id: CutId(id),
    name: name,
    layers: layers ?? [_layer(id: 'layer-$id')],
    duration: 1,
    canvasSize: const CanvasSize(width: 1280, height: 720),
    metadata: metadata,
  );
}

Layer _layer({
  required String id,
  List<Frame> frames = const [],
  LayerKind kind = LayerKind.animation,
}) {
  return Layer(id: LayerId(id), name: id, frames: frames, kind: kind);
}

Frame _frame({required String id, String? name}) {
  return Frame(id: FrameId(id), duration: 1, name: name);
}
