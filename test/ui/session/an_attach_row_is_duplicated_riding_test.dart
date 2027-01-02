import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/attached_layer_resolve.dart';
import 'package:anicel/src/models/attached_mode.dart';
import 'package:anicel/src/models/attached_placement.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';

import '../../helpers/attached_run.dart';

/// 🗣️F-681 (유저 2026-12-09): 「어태치 레이어도 복제 가능하게」 — an attach
/// row is copied riding: on the base it rides, its side of the links its
/// own copies' cels; on the copy of its base where the base is copied in
/// the same step. ↩️W5's v1 stood the duplicate down for it.
void main() {
  /// A base with cels at frames 0 and 2, and a synced attach row above it
  /// mirroring both — stood on.
  (EditorSessionManager, LayerId base, LayerId rider) aBaseAndItsRider() {
    final s = EditorSessionManager(initialProject: createDefaultProject());
    final base = s.activeLayer!.id;
    s.createDrawingAtCurrentFrame();
    s.selectFrameIndex(2);
    s.createDrawingAtCurrentFrame();
    s.selectFrameIndex(0);
    s.folders.addAttachedLayer(AttachedPlacement.above);
    final rider = s.activeLayer!.id;
    return (s, base, rider);
  }

  List<Layer> rows(EditorSessionManager s) => s.requireActiveCut.layers;
  Layer row(EditorSessionManager s, LayerId id) => rows(s).byId(id)!;

  test('the gate: a duplicate takes an attach row, a linked copy of it '
      'alone still does not — it goes with its base', () {
    final (s, _, rider) = aBaseAndItsRider();
    final attach = row(s, rider);
    expect(layerTakesACopyBesideIt(attach), isTrue);
    expect(layerTakesALinkedCopyBesideIt(attach), isFalse);
    expect(s.layerVerbs.canDuplicateActiveLayer, isTrue);
  });

  test('🎯stood on, its copy rides the same base, in its run right above '
      'it, linked to cels of its own — the source as it was — and one undo '
      'takes it back', () {
    final (s, base, rider) = aBaseAndItsRider();
    final source = row(s, rider);
    final before = rows(s).map((layer) => layer.id).toList();
    expect(source.baseFrameLinks, hasLength(2), reason: '⛔premise: synced');

    s.layerVerbs.duplicateActiveLayer();

    final copy = s.activeLayer!;
    expect(copy.id, isNot(rider));
    expect(copy.attachedToLayerId, base);
    expect(copy.attachedPlacement, AttachedPlacement.above);
    expect(copy.attachedMode, AttachedMode.synced);
    expect(
      rows(s).indexWhere((layer) => layer.id == copy.id),
      rows(s).indexWhere((layer) => layer.id == rider) + 1,
    );
    expect(
      attachedLayersOf(base, rows(s)).map((layer) => layer.id),
      containsAll([rider, copy.id]),
      reason: 'both ride the base',
    );
    expect(copy.baseFrameLinks.keys, source.baseFrameLinks.keys);
    final cels = copy.frames.map((frame) => frame.id).toSet();
    expect(copy.baseFrameLinks.values.toSet(), cels, reason: 'its own cels');
    expect(
      cels.intersection(source.frames.map((frame) => frame.id).toSet()),
      isEmpty,
    );
    expect(row(s, rider).baseFrameLinks, source.baseFrameLinks);

    s.undo();
    expect(rows(s).map((layer) => layer.id), before);
  });

  test('🎯one filed in a folder of its group: its copy is filed there too', () {
    final (s, _, rider) = aBaseAndItsRider();
    s.layerStack.addLayerOfKind(LayerKind.folder);
    final folder = s.activeLayer!;
    s.repository.setCutLayers(
      cutId: s.requireActiveCut.id,
      layers: [
        for (final each in rows(s))
          if (each.id == rider) ...[
            each.copyWith(folderId: folder.id),
            folder.copyWith(attachedToLayerId: null),
          ] else if (each.id != folder.id)
            each,
      ],
    );
    expect(rowsStandWhole(rows(s)), isTrue, reason: '⛔premise');
    s.selectLayer(rider);

    s.layerVerbs.duplicateActiveLayer();

    expect(s.activeLayer!.id, isNot(rider));
    expect(s.activeLayer!.folderId, folder.id);
    expect(rowsStandWhole(rows(s)), isTrue);
  });

  test('🎯copied with its base, it rides the base\'s copy — linked to the '
      'copy\'s cels, in the copy\'s run — and the source group stands as it '
      'was', () {
    final (s, base, rider) = aBaseAndItsRider();
    final source = row(s, rider);
    final standing = rows(s).map((layer) => layer.id).toSet();
    s.rowSelection.value = [LayerRowAddress(base), LayerRowAddress(rider)];
    expect(
      s.layerVerbs.duplicatableSelectedLayerIds(),
      containsAll([base, rider]),
      reason: '⛔premise: both selected may be copied',
    );

    s.layerVerbs.duplicateSelectedLayers();

    final copies = rows(s).where((layer) => !standing.contains(layer.id));
    expect(copies, hasLength(2));
    final baseCopy = copies.singleWhere((layer) => !isAttachedLayer(layer));
    final riderCopy = copies.singleWhere(isAttachedLayer);
    expect(riderCopy.attachedToLayerId, baseCopy.id);
    expect(
      riderCopy.baseFrameLinks.keys.toSet(),
      baseCopy.frames.map((frame) => frame.id).toSet(),
      reason: "the base copy's cels",
    );
    expect(
      riderCopy.baseFrameLinks.values.toSet(),
      riderCopy.frames.map((frame) => frame.id).toSet(),
    );
    final at = rows(s).indexWhere((layer) => layer.id == baseCopy.id);
    expect(rows(s)[at + 1].id, riderCopy.id, reason: 'in its run, above');
    expect(attachedLayersOf(base, rows(s)).map((layer) => layer.id), [rider]);
    expect(row(s, rider).baseFrameLinks, source.baseFrameLinks);
  });
}
