import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_folder.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/ui/canvas/canvas_layer_stack_view.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/session/editing_canvas.dart';
import 'package:anicel/src/ui/session/onion_skin.dart';
import 'package:anicel/src/models/composite_tree.dart';
import '../helpers/dart_sources.dart';
import '../helpers/a_folder_made_by_hand.dart';

/// HIDING A FOLDER HIDES WHAT IS INSIDE IT — EVERYWHERE, NOT JUST WHERE THE
/// COMPOSITE LOOKS.
///
/// The composite plan always knew this: it walks the folder chain and a
/// hidden ancestor drops the subtree. Nothing else did. Seven other places
/// asked `layer.isVisible` — the row's OWN eye — and got a different answer
/// from the one on screen, so a row inside a folder the user had switched
/// off went on ghosting in onion skin, went on being counted by the bulk
/// sweep, and went on being written out by cel export.
///
/// ⚠️Cel export has since LEFT this law on purpose (유저 2026-09-09: 「타임
/// 라인에서 비지블off면 출력에 off인채로 있는데, 그게아니라 상태에 따라
/// 안바뀌도록」): the eye is view state there and the export's own filters
/// decide — `export_cels_selection.dart` says so. It is not an offender
/// below because it no longer asks the question at all.
///
/// The predicate for the whole question existed the entire time
/// ([LayerFolderQueries.rowVisible]'s neighbour `subtreeVisible`) and had
/// tests — and zero callers in `lib`. That is the failure this file is
/// really about: a law nobody can reach is not a law, so these tests drive
/// the SESSION and the EXPORT rather than the predicate.
void main() {
  /// A session whose active row sits inside a folder, with a cel drawn.
  (EditorSessionManager, LayerId member, LayerId folder) sessionWithFolder() {
    final s = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(s.dispose);
    s.createDrawingAtCurrentFrame();
    final member = s.activeLayer!.id;
    groupTheActiveRowIntoAFolder(s);
    final folder = s.activeCutOrNull!.layers.folderLayers.single.id;
    s.selectLayer(member);
    return (s, member, folder);
  }

  /// The onion skin, held BY ITS OWN TYPE (2026-09-08).
  ///
  /// 🚨`tool/mutation_run.dart` picks a file's witnesses by which tests
  /// IMPORT it. A collaborator only ever spelled `s.onionSkin` is one the
  /// campaign reports UNNAMED and never runs a mutant against — 「a ghost
  /// is shown exactly when its row is」 lives in that file, and these two
  /// tests are what hold it.
  OnionSkin onionOf(EditorSessionManager s) => s.onionSkin;

  void hideFolder(EditorSessionManager s, LayerId folder) {
    if (s.activeCutOrNull!.layers.byId(folder)!.isVisible) {
      s.layerSwitches.toggleLayerVisibility(folder);
    }
    expect(
      s.activeCutOrNull!.layers.byId(folder)!.isVisible,
      isFalse,
      reason: 'the fixture needs the folder actually off',
    );
  }

  group('the onion skin', () {
    test('a ghost stops when its FOLDER is hidden, not only when its own eye '
        'is', () {
      final (s, member, folder) = sessionWithFolder();
      final onion = onionOf(s);
      onion.toggleLayerOnionSkin(member);
      // Something to ghost: a second drawing so the plan has a neighbour.
      s.selectFrameIndex(1);
      s.createDrawingAtCurrentFrame();
      s.selectFrameIndex(2);

      expect(
        onion.ghostsAt(s.requireActiveCut, s.currentFrameIndex, null),
        isNotEmpty,
        reason: 'the CONTROL — with everything visible there ARE ghosts',
      );

      hideFolder(s, folder);

      expect(
        onion.ghostsAt(s.requireActiveCut, s.currentFrameIndex, null),
        isEmpty,
        reason:
            'A ghost is that row\'s artwork. Hiding the folder used to leave '
            'its members\' onion skins floating on screen with nothing under '
            'them, because this asked the row\'s own eye and the composite '
            'asked the folder chain.',
      );
    });

    test('the bulk sweep does not count a row inside a hidden folder', () {
      final (s, member, folder) = sessionWithFolder();
      final onion = onionOf(s);
      // 🆕R27 #16 made the DIRECTION row a drawing row, so the default
      // project now offers the sweep two rows rather than one. The law under
      // test is unchanged — 「every DISPLAYED layer」 may not count a row the
      // user cannot see — but it has to be shown with the member as the ONE
      // that disagrees, which is what makes the answer move when it is
      // folded away.
      for (final layer in s.activeCutOrNull!.layers) {
        if (layer.id != member && !onion.isLayerOnionSkinEnabled(layer.id)) {
          onion.toggleLayerOnionSkin(layer.id);
        }
      }
      expect(
        onion.displayedLayersOnionSkinEnabled,
        isFalse,
        reason:
            'the CONTROL — every displayed drawing row but the folder\'s '
            'member is ghosting, so "every" is not yet true',
      );

      hideFolder(s, folder);

      expect(
        onion.displayedLayersOnionSkinEnabled,
        isTrue,
        reason:
            'the row that disagreed is inside a folder that is off, and '
            'a row the user cannot see is not a DISPLAYED layer',
      );
    });
  });

  group('visibility solo', () {
    test('soloing a row inside a folder leaves its folder ON — otherwise it '
        'hides the very row it is soloing', () {
      final (s, member, folder) = sessionWithFolder();

      s.visibilitySolo.toggleLayerVisibilitySolo();

      final stack = s.activeCutOrNull!.layers;
      expect(
        stack.byId(member)!.isVisible,
        isTrue,
        reason: 'the soloed row itself, obviously',
      );
      expect(
        stack.byId(folder)!.isVisible,
        isTrue,
        reason:
            'Solo turned every OTHER row off, and the row\'s own folder is an '
            '"other row". On the editing canvas that read as "nothing '
            'happened"; through the composite it came out EMPTY.',
      );
      expect(
        stack.rowVisible(stack.byId(member)!),
        isTrue,
        reason: 'and this is the question the composite actually asks',
      );
    });

    test('leaving solo restores the folder too', () {
      final (s, member, folder) = sessionWithFolder();
      s.visibilitySolo.toggleLayerVisibilitySolo();
      s.visibilitySolo.toggleLayerVisibilitySolo();

      final stack = s.activeCutOrNull!.layers;
      expect(stack.byId(folder)!.isVisible, isTrue);
      expect(stack.byId(member)!.isVisible, isTrue);
    });
  });

  group('the row you are standing on', () {
    test('takes no strokes when its FOLDER is hidden', () {
      final (s, member, folder) = sessionWithFolder();
      expect(
        editingCanvasOf(s).activeBrushEditorSelection,
        isNotNull,
        reason: 'the CONTROL — a visible row is drawable',
      );

      hideFolder(s, folder);

      expect(
        editingCanvasOf(s).activeBrushEditorSelection,
        isNull,
        reason:
            'R4 #1 refuses a hidden row because you would be drawing into '
            'something the canvas does not show. That reason is the same one '
            'folder up (유저 2026-08-13: 「숨긴 폴더는 안에 있는 레이어들도 '
            '숨김상태인거일거잖아. 그러면 브러시 막는거지」).',
      );
    });

    test('is not drawn on the editing canvas either — even with nothing '
        'exposed at this frame', () {
      final s = EditorSessionManager(initialProject: createDefaultProject());
      addTearDown(s.dispose);
      // A row with NO cel at this frame is the one that takes the hand-built
      // fallback path instead of the composite tree — the path that skipped
      // the folder walk.
      s.layerStack.addLayer();
      groupTheActiveRowIntoAFolder(s);
      final folder = s.activeCutOrNull!.layers.folderLayers.single.id;

      bool holdsActive(List<CompositeNode<CanvasStackRow>> nodes) => nodes.any(
        (node) =>
            (node is CompositeLeaf<CanvasStackRow> &&
                node.payload is CanvasActiveLayerRow) ||
            (node is CompositeGroup<CanvasStackRow> &&
                holdsActive(node.children)),
      );

      expect(
        holdsActive(editingCanvasOf(s).stack.nodes),
        isTrue,
        reason: 'the CONTROL — the live surface needs a slot to draw into',
      );

      if (s.activeCutOrNull!.layers.byId(folder)!.isVisible) {
        s.layerSwitches.toggleLayerVisibility(folder);
      }

      expect(
        holdsActive(editingCanvasOf(s).stack.nodes),
        isFalse,
        reason:
            'A row WITH a cel is dropped by the tree walk, which honours the '
            'folder chain. A row with nothing exposed was appended by hand '
            'AFTER that walk, so it went on painting out of a folder the user '
            'had switched off — visible on the editing canvas and nowhere '
            'else, which is the worst shape a difference can take.',
      );
    });
  });

  group('the standalone draw (ruler scrub)', () {
    test('the active row carries its FOLDER\'s opacity too', () {
      final (s, member, folder) = sessionWithFolder();
      s.opacityVerbs.setLayerOpacity(layerId: folder, opacity: 0.5);

      expect(
        editingCanvasOf(s).stack.activeLayerOpacity,
        closeTo(0.5, 1e-9),
        reason:
            'During a ruler scrub the interactive view draws the active row '
            'ALONE — no folder node stands above it — so this value has to '
            'be the whole chain. It stopped at the row\'s own opacity, so a '
            'row inside a half-opacity folder scrubbed at full strength '
            'while every other row honoured the folder.',
      );
    });

    test('and still multiplies its own', () {
      final (s, member, folder) = sessionWithFolder();
      s.opacityVerbs.setLayerOpacity(layerId: folder, opacity: 0.5);
      s.opacityVerbs.setLayerOpacity(layerId: member, opacity: 0.4);

      expect(editingCanvasOf(s).stack.activeLayerOpacity, closeTo(0.2, 1e-9));
    });
  });

  group('the law itself', () {
    test('"is this row shown" is asked in ONE place, and the number of '
        'places that re-derive it only goes down', () {
      final offenders = <String>[];
      for (final entity in dartFilesUnder('lib')) {
        final path = entity.path.replaceAll(r'\', '/');
        if (_mayAnswerVisibilityItself.containsKey(path)) {
          continue;
        }
        final lines = entity.readAsLinesSync();
        for (var i = 0; i < lines.length; i += 1) {
          final line = lines[i];
          // A WRITE (`isVisible:` in a copyWith, `isVisible ==` in a guard)
          // A WRITE (`isVisible:` in a copyWith, `isVisible ==` in a guard)
          // is not the offence — re-deriving the ANSWER is.
          //
          // ⚠️AND NEITHER IS THE ONE LIVE READER. `isLayerEyeOn` exists so
          // that everything asking 「what does this row's eye show RIGHT
          // NOW」 asks in ONE place: a caller holding a captured `Layer`
          // reads what the last frame had, which is wrong for the whole
          // length of a gesture that already toggled it (유저 2026-08-30 —
          // a button fires on the press and the bulk-drag spreads what it
          // set). Counting it as an offender would push the rails back to
          // reading the flag themselves, which is the thing this test is
          // for.
          if (!line.contains('.isVisible') ||
              line.contains('isVisible:') ||
              line.contains('isVisible ==') ||
              line.contains('isVisible !=') ||
              line.contains('bool isLayerEyeOn') ||
              line.contains('.isVisible;') && lines[i - 1].contains('=>') ||
              line.contains('this.isVisible')) {
            continue;
          }
          offenders.add('$path:${i + 1}  ${line.trim()}');
        }
      }

      // A RATCHET, in the shape `app_shapes_coverage_test` already uses here.
      // The remaining reads are known and listed in the round's plan; each
      // one is a place that answers "is this row shown" for itself and can
      // therefore disagree with the composite. The number may only go DOWN —
      // a new one fails immediately, and every batch that converts a few
      // lowers the bound. At zero this becomes `expect(offenders, isEmpty)`.
      expect(
        offenders.length,
        lessThanOrEqualTo(_knownOffenders),
        reason:
            'Something new answers "is this row shown" for itself. Ask '
            '`layers.rowVisible(layer)` instead — the row\'s own eye is only '
            'half the question, and the half that was missing is how a '
            'hidden folder kept drawing, ghosting and exporting its members.\n'
            '${offenders.join('\n')}',
      );
    });
  });
}

/// Files that are ALLOWED to read the raw flag, with the reason.
const _mayAnswerVisibilityItself = <String, String>{
  'lib/src/models/layer.dart': 'the stored field itself',
  'lib/src/models/cel_layers.dart':
      'the stored field of a layer in a cel, and the word a file has for it',
  'lib/src/ui/panels/layer_cel_row.dart':
      'a line of the layer panel under a row: the eye of a cel or of a layer '
      'in one, no row\'s — the eyes over it are asked beside it '
      '(celEyeShutOver), and the row\'s by what the panel is handed',
  'lib/src/services/persistence/rows_of_cel_layers.dart':
      'a layer in a cel said as a row for an older Anicel: its eye is copied '
      'to that row and spelled in its line, and no picture is shown by it',
  'lib/src/ui/export/export_cel_layer_rows.dart':
      'a layer in a cel said as a layer of a Photoshop file: its eye is '
      'copied to that layer, which the file asks for itself',
  'lib/src/models/layer_folder.dart': 'the predicate\'s implementation',
  'lib/src/services/cut_frame_composite_plan.dart':
      'THE definition — the composite walk is what "shown" means, and every '
      'other caller is supposed to agree with this file',
  'lib/src/controllers/layer_controller.dart': 'the WRITE side (the toggle)',
  'lib/src/services/cel_layers_laid.dart':
      'the eyes inside a cel, which no row answers for — THE definition of '
      'them, as the plan is of the rows\'',
};

/// How many raw reads remained when this contract was written.
///
/// The round that added it converted six: the onion ghosts, the onion sweep,
/// the solo, cel export, the brush gate, and the editing canvas's own
/// hand-built node for a row with nothing exposed.
///
/// What is left, and why each is still here rather than fixed: the SE
/// name-tag plan, the stroke painter, the colour sampler, the thumbnail
/// store's cache key, the timeline grid, a dead export function, the camera
/// backdrop, `activeLayerOpacity`'s pair (being deleted), and the visibility
/// solo's SNAPSHOT — that last one reads the raw flag on purpose, because
/// what it saves and restores IS the raw flag. ↩️It read it twice until
/// 2026-10-15 (F-363-Q2) — a snapshot taken on entering, then its pass —
/// and the pass alone fills it now.
///
/// ⚠️Only ever lower this. Raising it is the change this test exists to stop.
const _knownOffenders = 10;

/// The collaborator that owns the laws above, under its OWN name.
///
/// 🚨`tool/mutation_run.dart` picks the tests that will witness a mutation by
/// asking which tests IMPORT the file. Round 8 carved ~50 collaborators out of
/// `EditorSessionManager` and every pin still arrived through the session, so
/// 63 of the 71 files under `lib/src/ui/session/` reported UNNAMED and the
/// campaign skipped exactly the code that round wrote. ⛔Widening the runner to
/// transitive reachability was tried and reverted (one small file drew 390
/// namers); a collaborator that holds a law gets a test that names it instead.
EditingCanvas editingCanvasOf(EditorSessionManager session) => session.editingCanvas;
