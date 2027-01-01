import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:collection/collection.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/attached_layer_resolve.dart';
import 'package:anicel/src/models/attached_mode.dart';
import 'package:anicel/src/models/attached_placement.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/brush_dab.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/brush_tip_shape.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_resize_anchor.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cel_layers.dart';
import 'package:anicel/src/models/cel_pictures.dart';
import 'package:anicel/src/models/conte_group.dart' show conteGroupOf;
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/import/import_destination.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_blend_mode.dart';
import 'package:anicel/src/models/layer_folder.dart'
    show folderStructureProblem;
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/layer_sections.dart'
    show TimelineSection, timelineSectionForLayerKind;
import 'package:anicel/src/models/pixel_clipboard_verb.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/storyboard_timeline_layout.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/models/timeline_coverage.dart'
    show TimelineBlockEdge;
import 'package:anicel/src/models/timeline_coverage.dart' show exposedFrameIdAt;
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/models/track_conte_row.dart';
import 'package:anicel/src/models/track_frame_range.dart';
import 'package:anicel/src/services/brush_frame_store.dart';
import 'package:anicel/src/services/brush_stroke_commit_data.dart';
import 'package:anicel/src/services/cel_pixel_overwrite.dart';
import 'package:anicel/src/services/commands/brush_stroke_history_command.dart';
import 'package:anicel/src/services/commands/link_mirror.dart'
    show linkedCutSiblings;
import 'package:anicel/src/services/editing/layer_merge_plan.dart'
    show LayerMergePlan;
import 'package:anicel/src/services/persistence/anicel_incremental_writer.dart';
import 'package:anicel/src/services/reference_move_carried.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/session/app_clipboard.dart';
import 'package:anicel/src/ui/session/cel_layer_verbs.dart';
import 'package:anicel/src/ui/session/project_file_door.dart';
import 'package:anicel/src/ui/session/session_row_button_presses.dart';
import 'package:anicel/src/ui/storyboard_layer_policy.dart'
    show conteRowGlobalFrameOf;
import 'package:anicel/src/ui/timeline/layer_row_drag.dart'
    show LayerRowSubject;
import 'package:anicel/src/ui/timeline/toolbar_panel_context.dart';
import 'package:flutter/foundation.dart' show listEquals, mapEquals, setEquals;

import '../../helpers/a_cel_of_one_tile.dart';
import '../../helpers/a_folder_made_by_hand.dart';
import '../../helpers/a_session_of_painted_rows.dart';
import '../../helpers/attached_run.dart';
import '../../helpers/opened_session.dart';
import '../../helpers/pill_row_clipboard.dart';
import '../../helpers/save_crash_replay.dart';
import '../../helpers/project_scratch_folder.dart';
import '../../helpers/solid_png_fixture.dart';

/// A cut's conte on its track: where the cut is, the row itself, and the
/// seats of the rows riding it.
typedef _Conte = ({
  StoryboardTimelineLayoutEntry entry,
  Layer conte,
  List<int> seats,
});

/// What a project holds: itself as a file writes it, and what each picture
/// of it shows — by the cel's name in the store, so a linked cel once.
typedef Held = ({String project, Map<String, int> pictures});

/// A cel to do something to: where the playhead stands on it.
typedef Spot = ({CutId cut, LayerId row, FrameId cel, int frame});

/// What was done, as a hand says it, whether every picture there was before
/// is still somewhere after it, and what every row there still is shows of
/// what it showed.
typedef Verb = ({
  String name,
  bool keeps,
  Stays stays,
  bool moves,
  bool Function(_Hand hand) act,
});

/// What of a row's blocks shows what it showed: all, all but those of
/// another cut's cel that is one with a cel of the cut stood in — by its
/// name, or its id: made a linked one, that cut's takes its place — those
/// that show the cel they did, whichever cut they are in, with no cel more
/// that is shown nowhere (F-136) — or none that is said.
enum Stays { all, itsOwn, itsCel, unsaid }

/// 🗣️유저 2026-12-31 (card inner-layers-are-proven-from-every-side ②):
/// 「이너레이어는 … 절대 버그 안나도록 최대한 다방면으로 검증하고 철저하게
/// 하자」 — a hand that draws, copies, links, carries, deletes and takes
/// back in any order, over cels that hold layers of their own, loses none of
/// them: not to the verb after it, not to an undo, not to a save, a save
/// under another name, a save that dies, a memory let go of, or the project
/// it was pasted from closing.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory folder;
  setUp(() {
    folder = Directory.systemTemp.createTempSync('any-order');
    deleteAfterSessionEnds(folder);
  });

  for (var seed = _from; seed < _from + _seeds; seed += 1) {
    test('🎯any order of work, saved and opened again ($seed)', () async {
      final hand = _Hand(seed, folder);
      addTearDown(() => hand.s.dispose());
      try {
        for (var step = 0; step < _steps; step += 1) {
          await hand.work();
        }
        await hand.openAgain();
        await hand.pasteIntoAnother();
      } on Object {
        // ignore: avoid_print
        print('seed $seed did ${hand.did.join(' · ')}');
        rethrow;
      }
    }, timeout: const Timeout(Duration(minutes: 10)));
  }
}

/// How many hands there are, from which on, and how much each does.
final int _from = int.parse(Platform.environment['ANY_ORDER_FROM'] ?? '1');
final int _seeds = int.parse(Platform.environment['ANY_ORDER_SEEDS'] ?? '6');
final int _steps = int.parse(Platform.environment['ANY_ORDER_STEPS'] ?? '70');

const _paper = CanvasSize(width: 320, height: 180);

class _Hand {
  _Hand(int seed, this.folder) : chance = Random(seed) {
    s = _session(createDefaultProject());
    s.cutVerbs.resizeActiveCutCanvas(_paper);
    final row = drawingRow(s, const [2, 4]);
    mirrorsOn(s, row, 1);
    s.selectLayer(row);
    drawingRow(s, const [3]);
    final withAConte = seed % 8 != 0;
    if (withAConte) {
      mirrorsOn(s, conteRow(s, const [2, 4]), 1);
    }
    for (final spot in spots()) {
      _draw(spot);
    }
    // What seldom comes about by chance: one cut in two timelines — linked
    // with another beside, and with a row of no cel that may become the
    // conte — or two linked cuts whose folders hold other rows, or two that
    // are linked with none, with a conte in each: what one files on its, the
    // other is given.
    if (seed % 4 == 0) {
      s.layerStack.addLayerOfKind(LayerKind.animation);
      if (!withAConte) {
        s.layerStack.addLayerOfKind(LayerKind.animation);
      }
    }
    if (seed.isEven) {
      final linkedFirst = seed % 4 == 0 && oneIn(2);
      if (linkedFirst) {
        s.cutVerbs.createLinkedCutFromActiveCut();
      }
      s.cutClipboard.copy();
      s.timelineVerbs.addTimeline();
      s.cutClipboard.pasteLinked();
      if (seed % 4 == 0 && !linkedFirst) {
        s.cutVerbs.createLinkedCutFromActiveCut();
      }
    } else if (seed % 4 == 3) {
      s.selectLayer(
        s.layers
            .firstWhere(
              (row) =>
                  row.kind == LayerKind.storyboard &&
                  row.attachedToLayerId != null,
            )
            .id,
      );
      groupTheActiveAttachIntoAFolder(s);
      s.cutVerbs.createCut();
      conteRow(s, const [2]);
      for (final spot in spots()) {
        if (spot.cut == s.requireActiveCut.id) {
          _draw(spot);
        }
      }
    } else {
      final first = s.requireActiveCut.id;
      for (var twice = 0; twice < 2; twice += 1) {
        s.selectLayer(pick(_ofTheDrawings()).id);
        groupTheActiveRowIntoAFolder(s);
      }
      s.cutClipboard
        ..copy()
        ..paste();
      for (var twice = 0; twice < 2; twice += 1) {
        _dragOntoAnother(pick(_ofTheDrawings()).id);
      }
      s.cutVerbs.convertActiveCutToLinked(first);
    }
    _begin();
  }

  final Directory folder;
  final Random chance;
  final clipboard = AppClipboard();
  late EditorSessionManager s;

  /// What was done so far, for one who has to find out why.
  final did = <String>[];

  /// What the project held after each step, by how many the undo has up.
  final _held = <int, Held>{};

  /// What the project held at each moment of the save under way, if one is.
  List<Held>? _through;

  /// Whether the verb pressed made two cels of one name one, as it was asked.
  bool _madeOne = false;

  /// Whether the verb wrote the cels of rows riding synced, which have no
  /// block of their own to lose or to take: emptied by a delete (H101-Q1),
  /// hung with the picture pasted there (F-330).
  bool _writesRiders = false;

  /// The rows a press was made on, whose blocks it may change, with those of
  /// the rows riding them — none where no one says: every other row, of any
  /// cut, has the blocks it had.
  Set<LayerId>? _chosen;

  /// What each file was last saved as.
  final _files = <String, Held>{};
  int _named = 0;
  int _ink = 0;

  EditorSessionManager _session(Project project) =>
      EditorSessionManager(initialProject: project, appClipboard: clipboard);

  void _begin() {
    _held
      ..clear()
      ..[s.historyManager.undoCount] = heldBy(s);
  }

  T pick<T>(List<T> of) => of[chance.nextInt(of.length)];
  bool oneIn(int of) => chance.nextInt(of) == 0;

  List<Cut> get cuts => [
    for (final track in s.repository.requireProject().tracks) ...track.cuts,
  ];

  /// Every cel a hand can stand on, a synced row's by the block of its base.
  List<Spot> spots() => [
    for (final cut in cuts)
      for (final row in cut.layers)
        if (row.kind.acceptsBrushInput) ..._spotsOf(cut, row),
  ];

  Iterable<Spot> _spotsOf(Cut cut, Layer row) sync* {
    final base = row.attachedMode == AttachedMode.synced
        ? cut.layers.where((each) => each.id == row.attachedToLayerId)
              .firstOrNull
        : null;
    for (final MapEntry(key: frame, value: block)
        in (base ?? row).timeline.entries) {
      final shown = block.frameId;
      if (block.ghost || shown == null || frame >= cut.duration) {
        continue;
      }
      final cel = base == null ? shown : row.baseFrameLinks[shown];
      if (cel != null && row.frameById(cel) != null) {
        yield (cut: cut.id, row: row.id, cel: cel, frame: frame);
      }
    }
  }

  void stand(Spot spot) {
    did.add('@${spot.cut}/${spot.row}/${spot.cel}+${spot.frame}');
    s
      ..selectCut(spot.cut)
      ..selectLayer(spot.row)
      ..selectFrameIndex(spot.frame);
    _canvasFollows();
  }

  Frame celOf(Spot spot) => cuts
      .firstWhere((cut) => cut.id == spot.cut)
      .layers
      .firstWhere((row) => row.id == spot.row)
      .frameById(spot.cel)!;

  /// One thing done, picked by chance, and everything it left whole held
  /// against what there was.
  Future<void> work() async {
    if (spots().isEmpty) {
      // Every cel was deleted: nothing to stand on but what an undo brings.
      did.add('nothing left');
      s.historyManager.canUndo ? _takeBack() : await _save();
      return;
    }
    switch (chance.nextInt(27)) {
      case 0 when s.projectFile.path != null && oneIn(2):
        await _workThroughASave();
      case 0 || 1:
        await _save();
      case 2:
        await openAgain();
      case 3:
        did.add('let go of memory');
        await letGoOfMemory(s);
        _expectHeld(_held[s.historyManager.undoCount]!);
      case 20:
        _carryHome();
      case 21:
        _goAndComeBack();
      case 22:
        await _bringAPictureIn();
      case 23:
        await _letAPictureGo();
      case 24 || 25:
        await _changePixels();
      case 26:
        await _pointAPictureElsewhere();
      case final which:
        _workOfTheHand(which - 4);
    }
  }

  /// [which] of the sixteen a hand does without a wait — an undo, where
  /// every cel was deleted and there is none to stand on.
  void _workOfTheHand(int which) {
    switch (spots().isEmpty ? 0 : which) {
      case 0 || 1 || 2:
        _takeBack();
      case 3 || 4 || 5 || 6:
        _stroke();
      case _:
        _press(pick(_verbs));
    }
  }

  void _expectHeld(Held was, [EditorSessionManager? by]) =>
      _expectHeldBy(heldBy(by ?? s), was);

  void _expectHeldBy(Held now, Held was) {
    expectSamePictures(now.pictures, was.pictures);
    expectSameProject(now.project, was.project);
  }

  Held get _now => _held[s.historyManager.undoCount]!;

  /// [act] done as one press: what it left is what its undo and its redo
  /// come back to.
  (Held, Held) _step(void Function() act) {
    final before = _now;
    final from = s.historyManager.undoCount;
    act();
    return _stepped(before, from);
  }

  /// What a press left, made where [before] was with [from] up on the undo
  /// — once it is over: one that reads a file is a while at it.
  (Held, Held) _stepped(Held before, int from) {
    _canvasFollows();
    if (_aPanelIsPastItsCut) {
      return _takenAtOnceBack(before, from);
    }
    _expectRidersOnTheirBases();
    for (final cut in cuts) {
      expect(folderStructureProblem(cut.layers), isNull, reason: '${cut.id}');
      for (final row in cut.layers) {
        for (final MapEntry(key: at, value: block) in row.timeline.entries) {
          if (block.frameId case final cel?) {
            expect(row.frameById(cel), isNotNull, reason: '${row.id} at $at');
          }
        }
      }
    }
    _expectOneBankOfLinkedRows();
    final up = s.historyManager.undoCount;
    final after = heldBy(s);
    if (up == from) {
      expect(after.project, before.project, reason: 'no step, no change');
      expectSamePictures(after.pictures, before.pictures);
    }
    _held
      ..removeWhere((steps, _) => steps > from)
      ..[up] = after;
    _through?.add(after);
    return (before, after);
  }

  /// Rows linked with each other that named the same cels do after a press
  /// too, whichever cuts they are in. One riding a base names those its own
  /// cut has shown, and goes on so once it is let go of it: a group that had
  /// one such row is asked from the next press it stands as one on.
  void _expectOneBankOfLinkedRows() {
    final all = _cutsOf(s);
    final were = {..._ofOneBank};
    _ofOneBank.clear();
    for (final group in s.repository.requireProject().linkRegistry.groups) {
      final rows = [
        for (final member in group.members)
          ?all[member.cutId]?.layers.byId(member.layerId),
      ];
      final banks = {
        for (final row in rows) row.id: {for (final cel in row.frames) cel.id},
      };
      if (rows.any((row) => row.attachedToLayerId != null)) {
        continue;
      }
      if (rows.any((row) => were.contains(row.id))) {
        for (final MapEntry(key: row, value: cels) in banks.entries) {
          expect(cels, banks.values.first, reason: '$row of ${banks.keys}');
        }
      }
      if (banks.values.every((cels) => setEquals(cels, banks.values.first))) {
        _ofOneBank.addAll(banks.keys);
      }
    }
  }

  /// The rows that named the same cels as those linked with them, as the
  /// last press left them.
  final _ofOneBank = <LayerId>{};

  /// ⚠️A panel left past its cut's end by a drawing's block carried onto the
  /// conte and away again: a file opens with it laid inside, so what is
  /// saved is not what was there (card a-conte-panel-is-left-past-its-cuts-
  /// end, 1.0.1 too — no picture is lost). Once that is closed, this goes.
  bool get _aPanelIsPastItsCut => cuts.any(
    (cut) => cut.layers.any(
      (row) =>
          row.kind == LayerKind.storyboard &&
          row.timeline.keys.any((start) => start >= cut.duration),
    ),
  );

  /// A row riding another rides one of its cut, and in each cut it is linked
  /// into the row that one is there — but for a folder, which rides by the
  /// rows it holds where it holds any (F-139): each cut's are its own. And
  /// but for a cut one of the two links a row more than: what is done in
  /// that one is not done in the other ([linkedCutSiblings]).
  void _expectRidersOnTheirBases() {
    final project = s.repository.requireProject();
    final links = project.linkRegistry;
    final siblings = {
      for (final Cut(:id) in cuts) id: linkedCutSiblings(project, cutId: id),
    };
    for (final cut in cuts) {
      final others = [
        for (final other in cuts)
          if (siblings[cut.id]!.contains(other.id) &&
              siblings[other.id]!.contains(cut.id))
            other,
      ];
      for (final Layer(:id, :kind, attachedToLayerId: base) in cut.layers) {
        if (base == null) {
          continue;
        }
        expect(cut.layers.byId(base), isNotNull, reason: '$id rides $base');
        if (kind.groupsLayers) {
          continue;
        }
        for (final other in others) {
          LayerId? there(LayerId row) => links.counterpartIn(
            cutId: cut.id,
            layerId: row,
            targetCutId: other.id,
          );
          if ((there(id), there(base)) case (final rider?, final itsBase?)) {
            expect(
              other.layers.byId(rider)!.attachedToLayerId,
              itsBase,
              reason: '$id rides $base; in ${other.id} it is $rider',
            );
          }
        }
      }
    }
  }

  /// The step just done undone, and drawn over, that no redo is of it — said
  /// by the two being one.
  (Held, Held) _takenAtOnceBack(Held before, int from) {
    did.add('(taken back)');
    while (s.historyManager.undoCount > from) {
      s.undo();
    }
    _canvasFollows();
    _expectHeld(before);
    _held.removeWhere((steps, _) => steps > from);
    while (s.historyManager.canRedo) {
      _stroke();
    }
    return (before, before);
  }

  void _takeBack() {
    // Pressed one after another before a frame is built, the canvas stands
    // at the paper of the cut it was on till the last of them.
    final quick = oneIn(3);
    final back = 1 + chance.nextInt(6);
    did.add('undo $back of ${s.historyManager.undoCount}'
        '${quick ? ' quick' : ''}');
    for (var i = 0; i < back && s.historyManager.canUndo; i += 1) {
      s.undo();
      if (!quick) {
        _canvasFollows();
      }
      _expectStep();
    }
    final again = chance.nextInt(back + 1);
    did.add('redo $again');
    for (var i = 0; i < again && s.historyManager.canRedo; i += 1) {
      s.redo();
      if (!quick) {
        _canvasFollows();
      }
      _expectStep();
    }
    _canvasFollows();
    _expectStep();
  }

  void _expectStep() {
    final up = s.historyManager.undoCount;
    if (_held[up] case final was?) {
      _expectHeld(was);
    } else {
      // Between two steps one press made, or before the hand began.
      _held[up] = heldBy(s);
    }
    _through?.add(_held[up]!);
  }

  /// A press of the colour edit list: pixels cut, copied, laid over or under
  /// what is there, cleared or recoloured — on the cel stood on, or on those
  /// of a band — and no picture but those changes.
  Future<void> _changePixels() async {
    final spot = pick(spots());
    stand(spot);
    if (oneIn(3)) {
      final to = spot.frame + chance.nextInt(4);
      sweep(s, spot.row, from: spot.frame, to: to, over: spot.row);
    }
    final verbs = s.pixelVerbs;
    final (name, cels, press) = switch (pick<Enum>([
      ...PixelClipboardVerb.values,
      CelPixelVerb.clearPixels,
      CelPixelVerb.replaceColour,
    ])) {
      final PixelClipboardVerb verb => (
        verb.name,
        verbs.pixelClipboardVerbCels(verb).toList(),
        verbs.pixelClipboardVerbStep(verb),
      ),
      final verb => (
        verb.name,
        verbs.pixelVerbCellKeys(),
        verbs.pixelVerbStep(verb as CelPixelVerb),
      ),
    };
    final named = {for (final cel in cels) _nameOf(s, cel)};
    final before = _now;
    final from = s.historyManager.undoCount;
    await press.ahead?.call((_) {});
    press.step();
    did.add('$name on ${named.length}');
    final (_, after) = _stepped(before, from);
    s.clearFrameRangeSelection();
    expect(after.project, before.project);
    Map<String, int> others(Held held) => {
      ...held.pictures,
    }..removeWhere((name, _) => named.contains(name));
    expect(others(after), others(before), reason: '$name changed another');
  }

  /// A picture's file brought in as a row of the cut stood in — one that
  /// shows the file, or one of cels of its own.
  Future<void> _bringAPictureIn() async {
    stand(pick(spots()));
    final before = _now;
    final from = s.historyManager.undoCount;
    final drawn = oneIn(3);
    final kept = oneIn(2);
    final path = await _aPicturesFile();
    final taken = await s.importDoors.importImageFile(
      path: path,
      destination: ImportDestination.activeCutLayer,
      copyIntoProject: kept,
      rasterize: drawn,
      pictureKind: pick([LayerKind.image, LayerKind.animation]),
    );
    did.add('bring a picture in${drawn ? ' drawn' : ''}${kept ? ' kept' : ''}'
        '${taken ? '' : ' (nothing)'}');
    final (_, after) = _stepped(before, from);
    expect(_newIn(before, after), isEmpty, reason: 'a picture took another');
  }

  Future<String> _aPicturesFile() {
    _ink += 1;
    return writeSolidPng(
      folder,
      'picture${_ink % 4}.png',
      width: 64,
      height: 36,
      rgba: (_ink % 4 * 50 + 60) << 24 | 0xFF,
    );
  }

  /// A file of the pool pointed at another by hand: every row that shows it
  /// shows that one, and no drawn picture is another's.
  Future<void> _pointAPictureElsewhere() async {
    final files = [for (final asset in s.mediaPool.mediaAssets) asset.path];
    if (files.isEmpty) {
      return _bringAPictureIn();
    }
    final before = _now;
    final shown = _shownBy(s);
    final from = s.historyManager.undoCount;
    await s.mediaPool.relinkMediaAsset(pick(files), await _aPicturesFile());
    final (_, after) = _stepped(before, from);
    did.add('point a picture elsewhere'
        '${after.project == before.project ? ' (nothing)' : ''}');
    expect(after.pictures, before.pictures);
    expect(_shownBy(s), shown);
  }

  /// A row that shows a file let go of it, as the press in the rail does:
  /// its cels are drawn ones from then on.
  Future<void> _letAPictureGo() async {
    final rows = [
      for (final cut in cuts)
        for (final row in cut.layers)
          if (row.mediaReference != null) (cut: cut.id, row: row.id),
    ];
    if (rows.isEmpty) {
      return _bringAPictureIn();
    }
    final (:cut, :row) = pick(rows);
    did.add('@$cut/$row');
    s
      ..selectCut(cut)
      ..selectLayer(row);
    final before = _now;
    final from = s.historyManager.undoCount;
    final way = s.cutCommandCoordinator.referenceLetGoOf(
      cutId: cut,
      layerId: row,
    );
    if (way case ReferenceMoveCarried(bakes: false, framed: false)) {
      s.editingCanvas.rasterizeLayerReferences([row]);
    } else if (way case ReferenceMoveCarried(framed: true)) {
      await s.importDoors.rasterizeReferenceFrames(cutId: cut, layerId: row);
    } else {
      await s.importDoors.bakeReferenceAsSeen(cutId: cut, layerId: row);
    }
    did.add('let a picture go');
    final (_, after) = _stepped(before, from);
    expect(
      s.layerById(row)?.mediaReference,
      isNull,
      reason: 'the row lets go of its file',
    );
    expect(_newIn(before, after), isEmpty, reason: 'letting go of a file');
  }

  /// A stroke on a layer of a cel, as the canvas lands one on pen up: that
  /// picture and no other.
  void _stroke() {
    final spot = pick(spots());
    final layers = celOf(spot).layers.layers;
    String? key;
    final (before, after) = _step(() {
      s.celLayers.standOn(
        spot.row,
        spot.cel,
        pick(layers.toList()).number,
      );
      key = _draw(spot);
    });
    did.add('stroke${key == null ? ' (nothing)' : ''}');
    if (key == null) {
      return;
    }
    expect(after.project, before.project);
    expect({...after.pictures}..remove(key), {...before.pictures}..remove(key));
    expect(after.pictures[key], isNot(before.pictures[key]));
  }

  /// Draws on [spot], and says which picture took it — none where the canvas
  /// takes no stroke: what is stood on is hidden.
  String? _draw(Spot spot) {
    stand(spot);
    final key = s.editingCanvas.activeBrushEditorSelection?.toBrushFrameKey();
    if (key == null) {
      return null;
    }
    _ink += 1;
    // The paper as it is now: an undo may stand before the session's own
    // first sizing of it, and a dab beside the paper draws nothing.
    final paper = s.requireActiveCut.canvasSize;
    s.historyManager.executeAsOneStep(BrushStrokeHistoryCommand.label, [
      ?BrushStrokeHistoryCommand.of(
        coordinator: s.pixelEditing.coordinator!,
        strokeData: BrushStrokeCommitData(
          sourceDabs: [
            BrushDab(
              center: CanvasPoint(
                x: chance.nextDouble() * paper.width,
                y: chance.nextDouble() * paper.height,
              ),
              color: 0xFF000000 | (_ink * 7919 & 0xFFFFFF),
              size: 14,
              opacity: 1,
              flow: 1,
              hardness: 1,
              tipShape: BrushTipShape.round,
              pressure: 1,
              sequence: 0,
            ),
          ],
        ),
        cacheInvalidationSink: s.renderCaches.cacheInvalidationHub,
      ),
    ]);
    return _nameOf(s, key);
  }

  /// A block carried onto another row and home again: every row of the cut
  /// shows what it did, the synced ones riding the two as well (F-276).
  void _carryHome() {
    final spot = pick(spots());
    stand(spot);
    final others = [
      for (final row in s.requireActiveCut.layers)
        if (row.id != spot.row && row.kind.acceptsBrushInput) row.id,
    ];
    if (others.isEmpty) {
      return;
    }
    final was = _shownByPlace();
    final home = (row: spot.row, frame: spot.frame);
    var came = false;
    final (before, after) = _step(() {
      final away = _carried(
        home,
        onto: pick(others),
        frames: chance.nextInt(5) - 2,
      );
      came =
          away != null &&
          _carried(away, onto: home.row, frames: home.frame - away.frame) ==
              home;
    });
    did.add('carry a block home${came ? '' : ' (it stayed)'}');
    if (identical(before, after)) {
      return;
    }
    final now = _shownByPlace();
    if (came && setEquals({...now.keys}, {...was.keys})) {
      expect(now, was, reason: 'the blocks are home, and so is what they show');
    }
  }

  /// Cels that come to two rows linked with each other in one press, one to
  /// each: [carried] there from two rows in hand, or pasted or made there.
  /// Each row shows its own (공통 2027-01-01). Where the cut has no two such
  /// rows, one is pasted linked beside itself.
  void _comeToOneBank({required bool carried}) {
    final rows = [
      for (final row in _ofTheDrawings())
        if (row.kind.acceptsBrushInput && !_rides(row.id)) row,
    ];
    final links = s.repository.requireProject().linkRegistry;
    final cut = s.requireActiveCut.id;
    String? bankOf(int at) =>
        links.groupOf(cutId: cut, layerId: rows[at].id)?.id;
    final pairs = [
      for (var one = 0; one < rows.length; one += 1)
        for (var other = one + 1; other < rows.length; other += 1)
          // A row that shows a file takes no cel made by a hand.
          if (rows[one].mediaReference == null &&
              bankOf(one) != null &&
              bankOf(one) == bankOf(other))
            (one, other),
    ];
    if (pairs.isEmpty) {
      if (rows.isNotEmpty && spots().length < 40) {
        did.add('(pasted beside)');
        copyRowsWithThePill(s, [pick(rows).id]);
        pasteLinkedWithThePill(s);
      }
      return;
    }
    final (one, other) = pick(pairs);
    final onto = [rows[one].id, rows[other].id];
    final empty = [
      for (var at = 0; at < s.requireActiveCut.duration; at += 1)
        if ([one, other].every(
          (row) => exposedFrameIdAt(rows[row].timeline, at) == null,
        ))
          at,
    ];
    if (empty.isEmpty) {
      return;
    }
    final at = pick(empty);
    // Two rows as far from each other, and a frame each has a block on.
    final hands = [
      for (var row = 0; row + other - one < rows.length; row += 1)
        for (final frame in rows[row].timeline.keys)
          if (!{one, other}.contains(row) &&
              !{one, other}.contains(row + other - one) &&
              [rows[row], rows[row + other - one]].every(
                (row) =>
                    frame < s.requireActiveCut.duration &&
                    row.timeline[frame]?.ghost == false &&
                    row.timeline[frame]?.frameId != null,
              ))
            (rows: [rows[row].id, rows[row + other - one].id], frame: frame),
    ];
    if (carried && hands.isEmpty) {
      return;
    }
    final from = hands.isEmpty ? null : pick(hands);
    final was = _shownByPlace();
    // A band over an image row is as long as its picture.
    var chosenFrom = at;
    switch (carried ? 0 : from == null ? 2 : 1 + chance.nextInt(2)) {
      case 0:
        sweep(
          s,
          from!.rows.first,
          from: from.frame,
          to: from.frame,
          over: from.rows.last,
        );
        chosenFrom = s.frameRangeSelection.value!.startIndex;
        final move = s.rangeMove;
        if (!move.beginFrameRangeMoveDrag(from.rows.first)) {
          return;
        }
        move.updateFrameRangeMoveDrag(
          frameDelta: at - from.frame,
          targetLayerId: onto.first,
        );
        if (move.endFrameRangeMoveDrag() != null) {
          move.cancelFrameRangeMoveDrag();
          return;
        }
        did.add('carried to $onto+$at');
      case 1:
        sweep(
          s,
          from!.rows.first,
          from: from.frame,
          to: from.frame,
          over: from.rows.last,
        );
        chosenFrom = s.frameRangeSelection.value!.startIndex;
        TimelineToolbarPanelContext(s).copyFrame();
        s.clearFrameRangeSelection();
        sweep(s, onto.first, from: at, to: at, over: onto.last);
        TimelineToolbarPanelContext(s).pasteIndependentFrame();
        did.add('pasted on $onto+$at');
      case _:
        sweep(s, onto.first, from: at, to: at, over: onto.last);
        final made = s.cellInstances.createInstancesForSelection();
        s.clearFrameRangeSelection();
        if (!made) {
          return;
        }
        did.add('made on $onto+$at');
        // A row with nothing before it is filled from its start.
        final cels = {
          for (final row in onto)
            ?exposedFrameIdAt(
              s.requireActiveCut.layers.byId(row)!.timeline,
              at,
            ),
        };
        expect(cels, hasLength(2), reason: 'a cel to each row');
        return;
    }
    final landed = s.frameRangeSelection.value;
    s.clearFrameRangeSelection();
    if (landed == null || !onto.every(landed.layerIds.contains)) {
      return;
    }
    final now = _shownByPlace();
    final cameTo = landed.startIndex + from.frame - chosenFrom;
    if (onto.any((row) => now[(row, cameTo)] == null)) {
      return;
    }
    expect(
      [for (final row in onto) now[(row, cameTo)]],
      [for (final row in from.rows) was[(row, from.frame)]],
      reason: 'each row shows the one that came to it',
    );
  }

  /// The blocks of two rows linked with each other in one cut, let go on
  /// each other: one bank under both, so each shows the two cels where the
  /// other did — with every layer they hold (상담 2027-01-01). Where the cut
  /// has no two such rows, a synced row and its base are pasted linked
  /// beside themselves.
  void _tradeInOneBank() {
    final cut = s.requireActiveCut;
    final links = s.repository.requireProject().linkRegistry;
    String? bankOf(LayerId row) =>
        links.groupOf(cutId: cut.id, layerId: row)?.id;
    final riding = [
      for (final spot in spots())
        if (spot.cut == cut.id && _rides(spot.row)) spot,
    ];
    final pairs = [
      for (final from in riding)
        for (final onto in riding)
          if (from.row != onto.row &&
              from.cel != onto.cel &&
              bankOf(from.row) != null &&
              bankOf(from.row) == bankOf(onto.row))
            (from: from, onto: onto),
    ];
    if (pairs.isEmpty) {
      final riders = [for (final spot in riding) spot.row];
      if (riders.isNotEmpty && spots().length < 40) {
        did.add('(pasted beside)');
        copyRowsWithThePill(s, [
          cut.layers.byId(pick(riders))!.attachedToLayerId!,
        ]);
        pasteLinkedWithThePill(s);
      }
      return;
    }
    final (:from, :onto) = pick(pairs);
    if (oneIn(2)) {
      s.celLayers.add(from.row, from.cel);
    }
    final was = _shownByPlace();
    final landed = _carried(
      (row: from.row, frame: from.frame),
      onto: onto.row,
      frames: onto.frame - from.frame,
    );
    did.add(landed == null ? '(it stayed)' : 'onto ${onto.row}/${onto.cel}');
    final places = [(from.row, from.frame), (onto.row, onto.frame)];
    final now = _shownByPlace();
    expect(
      [for (final place in places) now[place]],
      [
        for (final place in landed == null ? places : places.reversed)
          was[place],
      ],
      reason: 'each shows what the other did',
    );
  }

  /// Rows linked with each other give each other their blocks: one of one row
  /// let go of on a block of the other, or those of both carried a row along.
  void _giveEachOther() {
    final rows = _rowsOfTheirOwn();
    final pairs = _pairsOfOneBank();
    if (pairs.isEmpty) {
      return;
    }
    final (one, other) = pick(pairs);
    final (from, onto) = (_blocksOf(one), _blocksOf(other));
    if (from.isEmpty || onto.isEmpty) {
      return;
    }
    final start = pick(from);
    if (oneIn(2)) {
      final was = _shownByPlace();
      final to = pick(onto);
      final landed = _carried(
        (row: one.id, frame: start),
        onto: other.id,
        frames: to - start,
      );
      did.add(landed == null ? '(it stayed)' : 'onto ${other.id}+$to');
      if (landed != null) {
        expect(
          _shownByPlace()[(landed.row, landed.frame)],
          was[(one.id, start)],
          reason: 'it shows what it did',
        );
      }
      return;
    }
    sweep(
      s,
      one.id,
      from: start,
      to: start + chance.nextInt(6),
      over: other.id,
    );
    final move = s.rangeMove;
    if (!move.beginFrameRangeMoveDrag(one.id)) {
      return;
    }
    move.updateFrameRangeMoveDrag(
      frameDelta: chance.nextInt(5) - 2,
      targetLayerId: pick(rows).id,
    );
    if (move.endFrameRangeMoveDrag() != null) {
      move.cancelFrameRangeMoveDrag();
    }
  }

  /// The drawing rows of the cut stood in that show by their own blocks.
  List<Layer> _rowsOfTheirOwn() => [
    for (final row in _ofTheDrawings())
      if (row.kind.acceptsBrushInput && !_rides(row.id)) row,
  ];

  /// Two of them linked with each other, either one first.
  List<(Layer, Layer)> _pairsOfOneBank() {
    final links = s.repository.requireProject().linkRegistry;
    final cut = s.requireActiveCut.id;
    final rows = _rowsOfTheirOwn();
    return [
      for (final one in rows)
        if (links.groupOf(cutId: cut, layerId: one.id) case final bank?)
          for (final other in rows)
            if (one.id != other.id &&
                links.groupOf(cutId: cut, layerId: other.id)?.id == bank.id)
              (one, other),
    ];
  }

  List<int> _blocksOf(Layer row) => [
    for (final MapEntry(:key, :value) in row.timeline.entries)
      if (value.frameId != null && !value.ghost) key,
  ];

  /// What is chosen on two rows linked with each other, and the rows between
  /// them, let go of in one press: deleted, cut, pasted over, passed by an
  /// edge or named (공통 2027-01-01). One is pasted linked beside itself
  /// where the cut has no two such rows.
  void _letGoOfByBoth() {
    final pairs = _pairsOfOneBank();
    if (pairs.isEmpty) {
      if (_rowsOfTheirOwn() case final rows
          when rows.isNotEmpty && spots().length < 40) {
        did.add('(pasted beside)');
        copyRowsWithThePill(s, [pick(rows).id]);
        pasteLinkedWithThePill(s);
      }
      return;
    }
    final (one, other) = pick(pairs);
    final blocks = _blocksOf(one);
    if (blocks.isEmpty) {
      return;
    }
    final layers = s.requireActiveCut.layers;
    final (from, to) = (layers.indexOf(one), layers.indexOf(other));
    _chosen = {
      for (final row in layers.getRange(min(from, to), max(from, to) + 1))
        row.id,
    };
    final at = pick(blocks);
    final reach = chance.nextInt(4);
    void chooseFrom(int frame) => sweep(
      s,
      one.id,
      from: frame,
      to: frame + reach,
      over: other.id,
    );
    chooseFrom(at);
    _letGoOf(
      TimelineToolbarPanelContext(s),
      chooseAnother: () => chooseFrom(
        oneIn(2) ? pick(blocks) : chance.nextInt(s.requireActiveCut.duration),
      ),
      anEdge: () {
        final drag = s.edgeDrag;
        if (drag.beginExposureEdgeDrag(
          layerId: one.id,
          blockStartIndex: at,
          edge: pick(TimelineBlockEdge.values),
        )) {
          drag
            ..updateExposureEdgeDrag(chance.nextInt(9) - 4)
            ..endExposureEdgeDrag();
        }
      },
    );
  }

  /// What is chosen deleted, cut, pasted over — from there, or there from
  /// what [chooseAnother] chooses — passed by [anEdge], or named.
  void _letGoOf(
    ToolbarPanelContext pill, {
    required void Function() chooseAnother,
    required void Function() anEdge,
  }) {
    final way = pick(['deleted', 'cut', 'pasted', 'linked', 'edge', 'named']);
    did.add('($way)');
    switch (way) {
      case 'deleted':
        _writesRiders = true;
        s.cells.deleteCellAtCurrentFrame();
      case 'cut' when pill.canCutRun:
        _writesRiders = true;
        pill.cutRun();
      case 'pasted' || 'linked' when pill.canCopyFrame:
        _writesRiders = true;
        pill.copyFrame();
        chooseAnother();
        if (way == 'linked' && pill.canPasteLinkedFrame) {
          pill.pasteLinkedFrame();
        } else if (way == 'pasted' && pill.canPasteIndependentFrame) {
          pill.pasteIndependentFrame();
        }
      case 'edge':
        anEdge();
      case 'named':
        if (s.blockNaming.timelineTargets case final targets?) {
          s.blockNaming.apply(
            s.blockNaming.plan(targets, from: 1 + chance.nextInt(3)),
          );
        }
    }
  }

  /// The same of the conte's panels under the track's band, in a cut that is
  /// not the one stood in where there is another — and of the rows riding
  /// the conte along with them. A cut linked with another shows one of that
  /// one's panels first, where the two show none together.
  void _letGoOfOnTheTrack() {
    final track = s.activeTrack.id;
    final axis = s.projectSettings.axisForTrack(track);
    final contes = [
      for (final entry in axis.entries)
        if (conteGroupOf(entry.cut) case final group when group.isNotEmpty)
          if (group.firstWhere((each) => each.seat == 0).row case final conte
              when _blocksOf(conte).isNotEmpty)
            (
              entry: entry,
              conte: conte,
              seats: [for (final each in group) each.seat]..sort(),
            ),
    ];
    final elsewhere = [
      for (final conte in contes)
        if (conte.entry.cut.id != s.requireActiveCut.id) conte,
    ];
    if (contes.isEmpty) {
      return;
    }
    final chosen = pick(elsewhere.isEmpty ? contes : elsewhere);
    final (:entry, :conte, :seats) = chosen;
    LayerRowAddress rowAt(int seat) =>
        LayerRowAddress(trackConteRowId(track, seat: seat));
    final head = pick(seats);
    final changing = <LayerId>{};
    void chooseFrom(int panel) {
      s.frameRangeSelection.value = null;
      final from = conteRowGlobalFrameOf(entry, panel);
      final end =
          from +
          (oneIn(2)
              ? conte.timeline[panel]!.length!
              : 1 + chance.nextInt(entry.cut.duration));
      changing.addAll([
        for (final each in axis.entries)
          if (each.startFrame < end && each.endFrame > from)
            for (final seat in conteGroupOf(each.cut)) seat.row.id,
      ]);
      s.trackFrameRangeSelection.value = TrackFrameRangeSelection(
        trackId: track,
        anchorRow: rowAt(0),
        rows: [
          for (final seat in seats)
            if (seat >= min(0, head) && seat <= max(0, head)) rowAt(seat),
        ],
        startFrame: from,
        endFrameExclusive: end,
      );
    }

    final pill = StoryboardToolbarPanelContext(s);
    final panels = _blocksOf(conte);
    final links = s.repository.requireProject().linkRegistry;
    Set<FrameId> celsOf(Layer conte) => {
      for (final at in _blocksOf(conte)) conte.timeline[at]!.frameId!,
    };
    final bank = links.groupOf(cutId: entry.cut.id, layerId: conte.id);
    final linked = [
      for (final each in contes)
        if (each.conte.id != conte.id &&
            (bank?.members.any((row) => row.layerId == each.conte.id) ?? false))
          each,
    ];
    if (linked.isNotEmpty &&
        linked.every(
          (each) => celsOf(each.conte).intersection(celsOf(conte)).isEmpty,
        )) {
      void standOn(_Conte cut) {
        final at = pick(_blocksOf(cut.conte));
        stand((
          cut: cut.entry.cut.id,
          row: cut.conte.id,
          cel: cut.conte.timeline[at]!.frameId!,
          frame: at,
        ));
      }

      // ⛔By its name: a cel of none is pasted linked on its own row alone.
      final from = pick(linked);
      standOn(from);
      s.frameVerbs.renameSelectedFrame('p${did.length}');
      s.copyFrameAtCurrentFrame();
      standOn(chosen);
      s.clipboard.pasteLinkedFrameAtCurrentFrame(joinTakenNames: true);
      did.add('(a panel of ${from.entry.cut.id} in ${entry.cut.id})');
      return;
    }
    _chosen = changing;
    final at = pick(panels);
    chooseFrom(at);
    did.add('of ${entry.cut.id}');
    _letGoOf(
      pill,
      chooseAnother: () => chooseFrom(pick(panels)),
      anEdge: () {
        final drag = s.edgeDrag;
        final edge = pick(TimelineBlockEdge.values);
        // The cut's own end goes with it, and what stands beside the cut.
        final cuts = [for (final each in axis.entries) each.cut];
        final on = cuts.indexWhere((cut) => cut.id == entry.cut.id);
        changing.addAll([
          for (final cut in cuts.sublist(
            max(0, on - 1),
            min(cuts.length, on + 2),
          ))
            for (final row in cut.layers) row.id,
        ]);
        if (oneIn(2)
            ? drag.beginStripRowEdgeDrag(
                cutId: entry.cut.id,
                layerId: conte.id,
                blockStartIndex: at,
                edge: edge,
              )
            : drag.beginCutEdgeDrag(cutId: entry.cut.id, edge: edge)) {
          drag
            ..updateCutEdgeDrag(chance.nextInt(9) - 4)
            ..endCutEdgeDrag();
        }
      },
    );
    s.trackFrameRangeSelection.value = null;
  }

  /// The rows of drawings that show none, each in its cut.
  List<({CutId cut, LayerId row})> _emptyRows() => [
    for (final cut in cuts)
      for (final row in cut.layers)
        if (row.kind.acceptsBrushInput &&
            row.attachedToLayerId == null &&
            row.timeline.isEmpty)
          (cut: cut.id, row: row.id),
  ];

  /// [row] made another kind, of those its menu offers — in one step.
  void _turn(LayerId row) {
    final menu = SessionRowButtonPresses(s).kindMenu;
    if ([
          for (final kind in LayerKind.values)
            if (menu.takes(row, kind)) kind,
        ]
        case final kinds when kinds.isNotEmpty) {
      final steps = s.historyManager.undoCount;
      final kind = pick(kinds);
      did.add('into ${kind.name}');
      menu.pick(row, kind);
      expect(s.historyManager.undoCount - steps, lessThan(2));
    }
  }

  /// The rows a press of the keyboard is made on: those chosen, else the one
  /// stood on.
  Set<LayerId> _rowsStoodOn() => {
    s.activeLayer!.id,
    ...?s.frameRangeSelection.value?.layerIds,
  };

  /// Whether [row] of the cut stood in rides a base and shows by its blocks.
  bool _rides(LayerId row) {
    final layer = s.requireActiveCut.layers.byId(row)!;
    return layer.attachedToLayerId != null &&
        layer.attachedMode == AttachedMode.synced;
  }

  /// The block of [from] carried [frames] along onto the row [onto]: where
  /// it landed, or null where it stayed.
  ({LayerId row, int frame})? _carried(
    ({LayerId row, int frame}) from, {
    required LayerId onto,
    required int frames,
  }) {
    sweep(s, from.row, from: from.frame, to: from.frame);
    final move = s.rangeMove;
    if (!move.beginFrameRangeMoveDrag(from.row)) {
      return null;
    }
    move.updateFrameRangeMoveDrag(frameDelta: frames, targetLayerId: onto);
    if (move.endFrameRangeMoveDrag() != null) {
      move.cancelFrameRangeMoveDrag();
      return null;
    }
    final landed = s.frameRangeSelection.value;
    return landed == null || landed.layerId != onto
        ? null
        : (row: onto, frame: landed.startIndex);
  }

  /// A panel of the conte stood on carried along its track — into another
  /// cut where it goes that far, of any paper.
  void _carryAPanel() {
    final cut = s.requireActiveCut;
    final conte = cut.layers.firstWhere(
      (row) => row.kind == LayerKind.storyboard,
    );
    final panels = [
      for (final MapEntry(key: start, value: panel) in conte.timeline.entries)
        if (!panel.ghost && panel.frameId != null)
          (start: start, length: panel.length!),
    ];
    if (panels.isEmpty) {
      return;
    }
    final (:start, :length) = pick(panels);
    final track = s.activeTrack.id;
    final row = LayerRowAddress(trackConteRowId(track, seat: 0));
    final from = conteRowGlobalFrameOf(
      s.projectSettings
          .axisForTrack(track)
          .entries
          .firstWhere((entry) => entry.cut.id == cut.id),
      start,
    );
    s.trackFrameRangeSelection.value = TrackFrameRangeSelection(
      trackId: track,
      anchorRow: row,
      rows: [row],
      startFrame: from,
      endFrameExclusive: from + length,
    );
    final move = s.rangeMove;
    if (!move.beginTrackRangeMoveDrag(row.layerId)) {
      return;
    }
    final reach = cut.duration + 4;
    for (var step = chance.nextInt(3); step >= 0; step -= 1) {
      move.updateFrameRangeMoveDrag(
        frameDelta: chance.nextInt(2 * reach + 1) - reach,
        targetLayerId: row.layerId,
      );
    }
    if (move.endFrameRangeMoveDrag() != null) {
      move.cancelFrameRangeMoveDrag();
    }
  }

  /// What every block of the cut stood on shows, by its row and its frame.
  Map<(LayerId, int), List<int>> _shownByPlace() {
    final cut = s.requireActiveCut;
    return {
      for (final spot in spots())
        if (spot.cut == cut.id)
          (spot.row, spot.frame): [
            for (final picture in picturesOf(celOf(spot)))
              _inkOf(
                s.renderCaches.brushFrameStore.bakedSurfaceOrNull(
                  s.brushFrameKeyForCut(cut, spot.row, picture),
                  read: CelRead.look,
                ),
              ),
          ],
    };
  }

  /// The cut made much smaller than what is drawn on it — unlinked too, at
  /// times — then left for another and come back to, and all of it undone:
  /// nothing past the small paper's wall is gone, not even of a picture no
  /// row shows for now.
  void _goAndComeBack() {
    final spot = pick(spots());
    stand(spot);
    final unlink = oneIn(2);
    _step(() {
      final steps = s.historyManager.undoCount;
      s.cutVerbs.resizeActiveCutCanvas(
        const CanvasSize(width: 32, height: 18),
        anchor: CanvasResizeAnchor.topLeft,
      );
      _canvasFollows();
      if (unlink) {
        s.cutVerbs.unlinkCuts([spot.cut]);
        _canvasFollows();
      }
      for (final each in cuts) {
        s.selectCut(each.id);
        _canvasFollows();
      }
      s.selectCut(spot.cut);
      _canvasFollows();
      while (s.historyManager.undoCount > steps) {
        s.undo();
        _canvasFollows();
      }
    });
    did.add('go and come back');
    // Something done, so that no redo stands on the small paper.
    _stroke();
  }

  /// The rows and folders that stand among the drawings of the cut stood in.
  List<Layer> _ofTheDrawings() => [
    for (final row in s.requireActiveCut.layers)
      if (timelineSectionForLayerKind(row.kind) == TimelineSection.drawing)
        row,
  ];

  List<Layer> _folders() => [
    for (final row in s.requireActiveCut.layers)
      if (row.kind.groupsLayers) row,
  ];

  /// Drags [held], with what is chosen beside it, onto a row of its section.
  ///
  /// ⚠️A row let go on one of another section rides it, and the two stand
  /// apart once a row comes between the sections (card
  /// a-row-rides-a-base-of-another-section). Once that is closed, any row
  /// will do.
  void _dragOntoAnother(LayerId held) {
    final rows = s.layers;
    final section = timelineSectionForLayerKind(rows.byId(held)!.kind);
    final onto = pick([
      for (final Layer(:id, :kind) in rows)
        if (timelineSectionForLayerKind(kind) == section) id,
    ]);
    s.layerRowDragVerbs
      ..beginLayerRowDrag(LayerRowSubject(held))
      ..updateLayerRowDropOnRow(
        rows,
        rows.indexWhere((row) => row.id == onto),
        onto,
      )
      ..endLayerRowDrag();
  }

  /// What a merge makes of two rows of the cut stood in, any two it takes —
  /// null where it takes none.
  ///
  /// ⚠️Two of one section: a drawing merged up into a direction row leaves
  /// its riders on a base of another section, which come apart from it (card
  /// a-row-rides-a-base-of-another-section). Once that is closed, any two.
  LayerMergePlan? _aMergeHere() {
    final rows = [
      for (final Layer(:id, :kind) in s.requireActiveCut.layers)
        if (kind.acceptsBrushInput &&
            timelineSectionForLayerKind(kind) == TimelineSection.drawing)
          id,
    ]..shuffle(chance);
    for (final (at, one) in rows.indexed) {
      for (final other in rows.skip(at + 1)) {
        s.rowSelection.value = [LayerRowAddress(one), LayerRowAddress(other)];
        final plan = s.layerMerging.planOfSelection();
        s.rowSelection.value = const [];
        if (plan != null) {
          return plan;
        }
      }
    }
    return null;
  }

  /// Lands a merge with [land], a picture of its own laid for each of
  /// [pictures], those it draws (⛔not what the rows show: that is drawn on a
  /// canvas, and has tests of its own). A row of any cut that keeps its cels
  /// shows what it showed, and one with cels made for it shows something
  /// wherever it did — and where [ofRows] it is made of others did.
  void _merge(
    Iterable<({Cut into, LayerId rowId, FrameId frameId})> pictures,
    bool Function() land, {
    required bool ofRows,
  }) {
    final cutsBefore = _cutsOf(s);
    final shown = _shownBy(s);
    final drawn = _framesDrawnBy(s);
    for (final (:into, :rowId, :frameId) in pictures) {
      _ink += 1;
      s.layerMerging.layPicture(
        into,
        rowId,
        frameId,
        aCelOfManyColours(into.canvasSize, _ink),
      );
    }
    expect(land(), isTrue);
    final now = _shownBy(s);
    for (final (:cut, :row) in now.keys) {
      final was = cutsBefore[cut]!.layers.byId(row);
      final still = _cutsOf(s)[cut]!.layers.byId(row)!;
      if (listEquals(was?.frames, still.frames)) {
        expect(
          mapEquals(
            now[(cut: cut, row: row)]!.map(
              (start, ink) => MapEntry(start, '$ink'),
            ),
            shown[(cut: cut, row: row)]!.map(
              (start, ink) => MapEntry(start, '$ink'),
            ),
          ),
          isTrue,
          reason: 'a merge left $row of $cut showing another',
        );
      } else {
        // A synced rider's cels part wherever the result's do: one of them
        // is blank where the rider showed nothing.
        final place = (cut: cut, row: row);
        expect([
          for (final MapEntry(key: at, value: ink) in now[place]!.entries)
            if (ink.every((each) => each == 0) &&
                (ofRows && still.attachedToLayerId == null ||
                    (drawn[place]?.contains(at) ?? false)))
              at,
        ], isEmpty, reason: 'a merge left $row of $cut blank');
      }
    }
  }

  void _press(Verb verb) {
    final was = _now;
    var pressed = false;
    _madeOne = false;
    _writesRiders = false;
    _chosen = null;
    final cutsBefore = _cutsOf(s);
    final shown = switch (verb.stays) {
      Stays.all || Stays.itsOwn => _shownBy(s),
      Stays.itsCel || Stays.unsaid => null,
    };
    final cels = verb.stays == Stays.itsCel ? (_shownBy(s), _celsBy(s)) : null;
    final (before, after) = _step(() => pressed = verb.act(this));
    did.add('${verb.name}${pressed ? '' : ' (nothing)'}');
    expect(identical(was, before), isTrue);
    if (identical(before, after)) {
      return;
    }
    // No verb here draws: what is in a picture after it was in one before —
    // but where pictures move on their paper, each tile of them is another.
    if (!verb.moves) {
      expect(_newIn(after, before), isEmpty, reason: '${verb.name} drew');
    }
    if (verb.keeps && !_madeOne) {
      expect(_newIn(before, after), isEmpty, reason: '${verb.name} lost');
    }
    if (cels case (final shown, final were)?) {
      final now = _shownBy(s);
      final are = _celsBy(s);
      expect([
        for (final MapEntry(key: place, value: blocks) in were.blocks.entries)
          for (final MapEntry(key: start, value: cel) in blocks.entries)
            if (!(_writesRiders && were.riding.contains(place)) &&
                are.blocks[place]?[start] == cel &&
                !listEquals(now[place]?[start], shown[place]?[start]))
              '$place at $start showed ${shown[place]?[start]}, shows '
                  '${now[place]?[start]}',
      ], isEmpty, reason: '${verb.name} took a picture from under its cel');
      if (_chosen case final chosen?) {
        final syncs = s.repository.requireProject().linkRegistry.syncs;
        final changing = {
          for (final cut in cutsBefore.values)
            if (cut.layers.any((row) => chosen.contains(row.id))) cut.id,
        };
        expect([
          for (final MapEntry(key: place, value: blocks) in were.blocks.entries)
            if (!chosen.contains(place.row) &&
                !chosen.contains(
                  cutsBefore[place.cut]!.layers
                      .byId(place.row)
                      ?.attachedToLayerId,
                ) &&
                !syncs.any(
                  (sync) =>
                      sync.cuts.contains(place.cut) &&
                      sync.cuts.any(changing.contains),
                ) &&
                !mapEquals(are.blocks[place] ?? const {}, blocks))
              '$place showed $blocks, shows ${are.blocks[place]}',
        ], isEmpty, reason: '${verb.name} changed a row it was not made on');
      }
      expect(
        are.nowhere
            .where((each) => were.banks.contains(each.$1))
            .toSet()
            .difference(were.nowhere),
        isEmpty,
        reason: '${verb.name} left a cel that is shown nowhere',
      );
    }
    if (shown != null) {
      final now = _shownBy(s);
      final cutsNow = _cutsOf(s);
      // An image row shows its one picture from its cut's first frame on, and
      // a conte leaves none of the cut's without a panel.
      List<int>? shows(({CutId cut, LayerId row}) place, int start) =>
          now[place]![switch (cutsNow[place.cut]?.layers
              .byId(place.row)
              ?.kind) {
            LayerKind.image || LayerKind.storyboard =>
              now[place]!.keys.where((at) => at <= start).maxOrNull,
            _ => start,
          }];
      final here = cutsBefore[s.activeCutOrNull?.id];
      expect([
        for (final MapEntry(key: place, value: blocks) in shown.entries)
          if (now.containsKey(place))
            for (final MapEntry(key: start, value: ink) in blocks.entries)
              if (!listEquals(shows(place, start), ink) &&
                  (verb.stays == Stays.all ||
                      place.cut == here!.id ||
                      _isItsOwnAt(
                        cutsBefore[place.cut]!,
                        place.row,
                        start,
                        here,
                      )))
                '$place at $start showed $ink, shows ${shows(place, start)}',
      ], isEmpty, reason: '${verb.name} left a row showing another');
    }
    for (final cut in s.repository.requireProject().tracks.expand(
      (track) => track.cuts,
    )) {
      expect(
        ridersStandOnTheirSides(cut.layers),
        isTrue,
        reason: '${verb.name} left a row of ${cut.id} on the other side',
      );
      for (final row in cut.layers) {
        expect(
          attachedRun(row.id, cut.layers).length,
          attachedGroupMembers(row.id, cut.layers).length,
          reason: '${verb.name} left a row of ${row.id}\'s group apart from it',
        );
      }
    }
  }

  Set<int> _inks(Held held) => {...held.pictures.values};

  /// The pictures of [held] none of [other]'s shows, by name — and what each
  /// name shows there.
  static List<String> _newIn(Held held, Held other) {
    final inks = {...other.pictures.values};
    return [
      for (final MapEntry(key: name, value: ink) in held.pictures.entries)
        if (!inks.contains(ink)) '$name shows $ink · ${other.pictures[name]}',
    ];
  }

  /// The one canvas a project is drawn on, at the paper and the cel stood
  /// on — as its host stands it with the frame after every press
  /// (`MainCanvasBrushHost.didUpdateWidget`).
  void _canvasFollows() {
    final cut = s.activeCutOrNull;
    final shown = s.editingCanvas.activeBrushEditorSelection?.toBrushFrameKey();
    if (cut == null) {
      return;
    }
    if (s.pixelEditing.coordinator case final canvas?) {
      canvas.adoptCanvasSize(cut.canvasSize);
      if (shown != null) {
        canvas.selectFrame(shown);
      }
    } else if (shown != null) {
      standUpTheCanvasOn(s, shown);
    }
  }

  Future<void> _save() async {
    final elsewhere = _files.isEmpty || oneIn(4);
    final path = elsewhere
        ? '${folder.path.replaceAll(r'\', '/')}/${_named += 1}.anicel'
        : s.projectFile.path ?? _files.keys.last;
    did.add(elsewhere ? 'save as' : 'save');
    final file = File(path);
    final was = file.existsSync() ? file.readAsBytesSync() : null;
    final heard = SaveRecording();
    anicelDebugWriteWatcher = heard;
    try {
      await s.projectDoor.saveProjectToFile(path, asked: SaveAsked.byAPerson);
    } finally {
      anicelDebugWriteWatcher = null;
    }
    _expectHeld(_now);
    if (was != null && _files[path] != null) {
      await _dieIn(heard, was, _files[path]!);
    }
    _files[path] = _now;
    for (final MapEntry(:key, :value) in _files.entries.toList()) {
      if (key == path || oneIn(4)) {
        await _expectFile(key, value);
      }
    }
  }

  /// The clock's save, and a hand that works on through it: the file opens
  /// as the project stood at one moment of the save, and what was done past
  /// that one is in the next.
  Future<void> _workThroughASave() async {
    final path = s.projectFile.path!;
    did.add('the clock saves (');
    final through = _through = [_now];
    final saving = s.projectDoor.saveProjectToFile(
      path,
      asked: SaveAsked.byTheClock,
    );
    for (var left = 1 + chance.nextInt(5); left > 0; left -= 1) {
      await Future<void>.delayed(Duration(milliseconds: chance.nextInt(6)));
      _workOfTheHand(chance.nextInt(16));
    }
    await saving;
    _through = null;
    did.add(')');
    final opened = await openedSession(path);
    final held = heldBy(opened);
    opened.dispose();
    if (!through.any((was) => _same(was, held))) {
      _expectHeldBy(held, through.last);
    }
    _files[path] = held;
    if (oneIn(2)) {
      await _save();
    }
  }

  static bool _same(Held a, Held b) =>
      a.project == b.project && mapEquals(a.pictures, b.pictures);

  Future<void> _expectFile(String path, Held was) async {
    final opened = await openedSession(path);
    try {
      _expectHeld(was, opened);
    } finally {
      opened.dispose();
    }
  }

  /// The save just heard, stopped at two places of it: the file opens as it
  /// was before the save or as it is after it.
  Future<void> _dieIn(SaveRecording heard, List<int> was, Held before) async {
    for (final at in [chance.nextDouble(), chance.nextDouble()]) {
      final torn = heard.stoppedAt(was, at);
      if (torn == null) {
        return;
      }
      final path = '${folder.path.replaceAll(r'\', '/')}/torn.anicel';
      File(path).writeAsBytesSync(torn);
      final opened = await openedSession(path);
      final held = heldBy(opened);
      opened.dispose();
      final either = held.project == before.project ? before : _now;
      expectSameProject(held.project, either.project);
      expectSamePictures(held.pictures, either.pictures);
    }
  }

  /// Saved, closed and opened again — and worked on from there.
  Future<void> openAgain() async {
    await _save();
    final path = s.projectFile.path!;
    final was = _now;
    did.add('open again');
    s.dispose();
    s = await openedSession(path, make: _session);
    _canvasFollows();
    _expectHeld(was);
    _begin();
  }

  /// The rows, the blocks and the cuts of it pasted into a project of their
  /// own, and this one closed: what was pasted stays, in the file too.
  Future<void> pasteIntoAnother() async {
    if (spots().isEmpty) {
      return;
    }
    final had = _inks(_now);
    final other = _session(createDefaultProject());
    addTearDown(other.dispose);
    // ⛔On a paper of the size it comes from: past the pasteboard of a
    // smaller one there is no room for what was drawn there.
    stand(pick(spots()));
    other.cutVerbs.resizeActiveCutCanvas(s.requireActiveCut.canvasSize);
    drawingRow(other, const [2]);

    copyRowsWithThePill(s);
    pasteWithThePill(other);
    final beside = s.requireActiveCut.id;
    stand(pick([for (final spot in spots()) if (spot.cut == beside) spot]));
    s.copyFrameAtCurrentFrame();
    other.selectFrameIndex(1);
    other.pasteIndependentFrameAtCurrentFrame();
    s.cutClipboard.copy();
    other.cutClipboard.paste();
    final pasted = heldBy(other);
    expect(
      {..._picturesOf(other, [other.requireActiveCut]).values},
      {..._picturesOf(s, [s.requireActiveCut]).values},
      reason: 'the cut shows there what it shows here',
    );
    expect(_inks(pasted).difference(had), isEmpty);

    did.add('close the one it came from');
    s.dispose();
    _expectHeld(pasted, other);
    final path = '${folder.path.replaceAll(r'\', '/')}/other.anicel';
    await other.projectDoor.saveProjectToFile(
      path,
      asked: SaveAsked.byAPerson,
    );
    _expectHeld(pasted, other);
    s = await openedSession(path, make: _session);
    _expectHeld(pasted);
  }

  // What a hand does, but for drawing.

  CelNodeHeld? _nodeIn(Spot spot) {
    // A row that shows a file is asked to let go of it first
    // (`_onceDrawnOn`).
    if (s.layerById(spot.row)?.mediaReference != null) {
      return null;
    }
    final layers = celOf(spot).layers;
    final places = _placesIn(layers.nodes);
    return (row: spot.row, cel: spot.cel, at: pick(places));
  }

  static List<List<int>> _placesIn(List<CelLayerNode> nodes) => [
    for (final (i, node) in nodes.indexed) ...[
      [i],
      if (node case CelFolder(:final nodes))
        for (final under in _placesIn(nodes)) [i, ...under],
    ],
  ];

  /// The other cuts, of this one's paper or of another.
  List<CutId> _cutsBeside({required bool ofThisPaper}) => [
    for (final cut in cuts)
      if (cut.id != s.requireActiveCut.id &&
          (cut.canvasSize == s.requireActiveCut.canvasSize) == ofThisPaper)
        cut.id,
  ];

  CanvasSize _anotherPaper() => CanvasSize(
    width: _paper.width + 64 * chance.nextInt(4),
    height: _paper.height + 32 * chance.nextInt(4),
  );

  /// How many spots there are on no row of [row]'s: not its own, and not of
  /// one riding it.
  int _spotsBeside(LayerId row) {
    final riding = {
      row,
      for (final each in s.requireActiveCut.layers)
        if (each.attachedToLayerId == row) each.id,
    };
    return spots().where((spot) => !riding.contains(spot.row)).length;
  }

  /// The row stood on, or it and others of its cut.
  List<LayerId> _someRows() => {
    s.activeLayer!.id,
    for (final row in s.requireActiveCut.layers)
      if (row.kind.acceptsBrushInput && oneIn(3)) row.id,
  }.toList();

  /// [act] on the row stood on and others of its cut, chosen in the rail —
  /// where some of what is drawn is on none of them.
  void _onSomeRows(void Function() act) {
    final rows = _someRows().toSet();
    final layers = s.requireActiveCut.layers;
    if (spots().where((spot) {
          final row = layers.byId(spot.row);
          return spot.cut == s.requireActiveCut.id &&
              !rows.contains(spot.row) &&
              !rows.contains(row?.attachedToLayerId);
        }).length <
        4) {
      return;
    }
    s.rowSelection.value = [for (final row in rows) LayerRowAddress(row)];
    act();
    s.rowSelection.value = const [];
  }

  static Verb _inner(
    String name,
    void Function(_Hand hand, CelNodeHeld held) act, {
    bool keeps = true,
  }) => (
    name: name,
    keeps: keeps,
    stays: Stays.unsaid,
    moves: false,
    act: (hand) {
      final spot = hand.pick(hand.spots());
      hand.stand(spot);
      final held = hand._nodeIn(spot);
      if (held == null) {
        return false;
      }
      act(hand, held);
      return true;
    },
  );

  static Verb _outer(
    String name,
    void Function(_Hand hand) act, {
    bool keeps = false,
    Stays stays = Stays.unsaid,
    bool moves = false,
    bool Function(_Hand hand)? where,
  }) => (
    name: name,
    keeps: keeps,
    stays: stays,
    moves: moves,
    act: (hand) {
      hand.stand(hand.pick(hand.spots()));
      if (where != null && !where(hand)) {
        return false;
      }
      act(hand);
      return true;
    },
  );

  static final _verbs = <Verb>[
    for (var twice = 0; twice < 3; twice += 1)
      _inner('add', (hand, held) => hand.s.celLayers.add(held.row, held.cel)),
    _inner(
      'copy',
      (hand, held) => hand.s.celLayers.duplicate(
        [held],
        nameOf: (node) => '${node.name ?? ''}+',
      ),
    ),
    _inner(
      'delete',
      (hand, held) => hand.s.celLayers.delete([held]),
      keeps: false,
    ),
    _inner('move', (hand, held) {
      final layers = hand.celOf(
        hand.spots().firstWhere((spot) => spot.cel == held.cel),
      ).layers;
      hand.s.celLayers.move([held], hand.pick(_placesIn(layers.nodes)));
    }),
    _inner(
      'lay',
      (hand, held) => hand.s.celLayers.lay(
        [held],
        (now) => (
          opacity: hand.chance.nextInt(101) / 100,
          blendMode: hand.pick(LayerBlendMode.values),
          isVisible: hand.chance.nextBool(),
          clipsToBelow: hand.chance.nextBool(),
          layerColor: now.layerColor,
        ),
      ),
    ),
    _inner(
      'rename',
      (hand, held) =>
          hand.s.celLayers.rename([held], hand.pick(['', 'hair', 'shadow'])),
    ),
    _inner(
      'folder',
      (hand, held) => hand.s.celLayers.folder([held], laying: laidPlain),
    ),
    _inner('unfolder', (hand, held) => hand.s.celLayers.unfolder(held)),
    _inner(
      'turn',
      (hand, held) =>
          hand.s.celLayers.turn(held, collapsed: hand.chance.nextBool()),
    ),
    _inner('merge down', keeps: false, (hand, held) {
      final merged = hand.s.celLayers.mergeDownOf(held);
      if (merged == null) {
        return;
      }
      // ⛔Not what the two show — that is drawn on a canvas, and has tests
      // of its own: the picture under them, to know again.
      final cut = hand.s.requireActiveCut;
      final under = merged.pair.layers.first.number;
      hand.s.celLayers.landMergeDown(
        held,
        merged,
        hand.s.renderCaches.brushFrameStore.bakedSurfaceOrNull(
              hand.s.brushFrameKeyForCut(
                cut,
                held.row,
                PictureId.at(held.cel, under),
              ),
            ) ??
            BitmapSurface(canvasSize: cut.canvasSize),
      );
    }),
    _outer(
      'copy a block',
      (hand) => hand.s.frameVerbs.duplicateActiveBlock(linked: false),
      keeps: true,
    ),
    _outer(
      'show a block again',
      (hand) => hand.s.frameVerbs.duplicateActiveBlock(linked: true),
      keeps: true,
    ),
    _outer('unlink a block', keeps: true, (hand) => hand.s.cells.unlinkCells(),
        where: (hand) => hand.s.cells.canUnlinkCells),
    _outer(
      'delete a block',
      (hand) {
        hand
          .._writesRiders = true
          .._chosen = hand._rowsStoodOn()
          ..s.cells.deleteCellAtCurrentFrame();
      },
      stays: Stays.itsCel,
      where: (hand) =>
          hand.spots().length > 4 &&
          hand.s.cells.canDeleteCellAtCurrentFrame,
    ),
    _outer('paste a block', (hand) {
      hand.s.copyFrameAtCurrentFrame();
      hand.stand(hand.pick(hand.spots()));
      hand.s.pasteIndependentFrameAtCurrentFrame();
    }),
    _outer('paste a block linked', (hand) {
      hand.s.copyFrameAtCurrentFrame();
      hand.stand(hand.pick(hand.spots()));
      hand.s.pasteLinkedFrameAtCurrentFrame();
    }),
    for (var twice = 0; twice < 2; twice += 1)
      _outer('carry blocks', (hand) {
        final row = hand.s.activeLayer!.id;
        final frame = hand.s.currentFrameIndex;
        LayerId another({bool orAFolder = false}) => hand.pick([
          for (final row in hand.s.requireActiveCut.layers)
            if (row.kind.acceptsBrushInput ||
                orAFolder && row.kind.groupsLayers)
              row.id,
        ]);
        // A folder's row takes the blocks of the rows it holds along (F-311).
        sweep(
          hand.s,
          row,
          from: frame,
          to: frame + hand.chance.nextInt(4),
          over: hand.oneIn(2) ? another(orAFolder: true) : null,
        );
        final move = hand.s.rangeMove;
        if (!move.beginFrameRangeMoveDrag(row)) {
          return;
        }
        for (var step = hand.chance.nextInt(3); step >= 0; step -= 1) {
          move.updateFrameRangeMoveDrag(
            frameDelta: hand.chance.nextInt(7) - 3,
            targetLayerId: another(),
          );
        }
        // Where one of a name would land beside another: the two made one,
        // or let go of.
        if (move.endFrameRangeMoveDrag() != null) {
          if (hand._madeOne = hand.oneIn(2)) {
            move.endFrameRangeMoveDrag(joinTakenNames: true);
          } else {
            move.cancelFrameRangeMoveDrag();
          }
        }
      }, keeps: true),
    for (var twice = 0; twice < 2; twice += 1)
      _outer(
        'trade blocks in one bank',
        (hand) => hand._tradeInOneBank(),
        keeps: true,
      ),
    for (var twice = 0; twice < 2; twice += 1)
      _outer(
        'give a linked row a block',
        (hand) => hand._giveEachOther(),
        keeps: true,
      ),
    for (var twice = 0; twice < 2; twice += 1)
      _outer(
        'let go of what two rows of one bank show',
        (hand) => hand._letGoOfByBoth(),
        stays: Stays.itsCel,
        where: (hand) => hand.spots().length > 12,
      ),
    for (var twice = 0; twice < 2; twice += 1)
      _outer(
        'let go of panels on the track',
        (hand) => hand._letGoOfOnTheTrack(),
        stays: Stays.itsCel,
        where: (hand) => hand.spots().length > 12,
      ),
    for (var twice = 0; twice < 2; twice += 1)
      _outer(
        'carry cels to one bank',
        (hand) => hand._comeToOneBank(carried: true),
        keeps: true,
      ),
    _outer(
      'paste or make cels in one bank',
      (hand) => hand._comeToOneBank(carried: false),
    ),
    for (var twice = 0; twice < 2; twice += 1)
      _outer(
        'carry a panel along the track',
        (hand) => hand._carryAPanel(),
        keeps: true,
        where: (hand) => hand.s.requireActiveCut.layers.any(
          (row) => row.kind == LayerKind.storyboard,
        ),
      ),
    _outer('delete blocks', (hand) {
      final frame = hand.s.currentFrameIndex;
      sweep(hand.s, hand.s.activeLayer!.id, from: frame, to: frame + 2);
      hand
        .._writesRiders = true
        .._chosen = hand._rowsStoodOn()
        ..s.cells.deleteCellAtCurrentFrame();
    }, stays: Stays.itsCel, where: (hand) => hand.spots().length > 12),
    _outer(
      'copy a row',
      (hand) => hand.s.layerVerbs.duplicateActiveLayer(),
      keeps: true,
      stays: Stays.all,
      where: (hand) =>
          hand.spots().length < 40 && hand.s.layerVerbs.canDuplicateActiveLayer,
    ),
    _outer(
      'paste a row',
      (hand) {
        copyRowsWithThePill(hand.s, hand._someRows());
        hand.stand(hand.pick(hand.spots()));
        pasteWithThePill(hand.s);
      },
      keeps: true,
      stays: Stays.all,
      where: (hand) => hand.spots().length < 40,
    ),
    _outer(
      'paste a row linked',
      (hand) {
        copyRowsWithThePill(hand.s, hand._someRows());
        hand.stand(hand.pick(hand.spots()));
        pasteLinkedWithThePill(hand.s);
      },
      keeps: true,
      stays: Stays.all,
      where: (hand) => hand.spots().length < 40,
    ),
    _outer(
      'attach a row',
      (hand) => hand.s.folders.addAttachedLayer(
        hand.pick(AttachedPlacement.values),
      ),
      keeps: true,
      stays: Stays.all,
      where: (hand) =>
          hand.spots().length < 40 &&
          hand.s.activeLayer!.attachedToLayerId == null,
    ),
    _outer(
      'unlink a row',
      (hand) => hand.s.layerVerbs.unlinkLayers([hand.s.activeLayer!.id]),
      keeps: true,
      stays: Stays.all,
    ),
    _outer(
      'delete a row',
      (hand) => hand.s.layerVerbs.deleteActiveLayer(),
      stays: Stays.all,
      where: (hand) =>
          hand._spotsBeside(hand.s.activeLayer!.id) > 8 &&
          hand.s.layerVerbs.canDeleteActiveLayer,
    ),
    // …to the board, and with the folder it stands in, whose other rows go
    // with it.
    _outer(
      'cut a row to the board',
      (hand) {
        hand.s.rowSelection.value = [
          LayerRowAddress(hand.s.activeLayer!.id),
        ];
        hand.s.layerClipboard.cutSelectedRows();
        hand.s.rowSelection.value = const [];
        if (hand.oneIn(2) && hand.spots().isNotEmpty) {
          hand.stand(hand.pick(hand.spots()));
          pasteWithThePill(hand.s);
        }
      },
      stays: Stays.all,
      where: (hand) =>
          hand._spotsBeside(hand.s.activeLayer!.id) > 8 &&
          hand.s.layerVerbs.canDeleteActiveLayer,
    ),
    _outer(
      'delete a row with a folder around it',
      (hand) {
        final row = hand.s.activeLayer!.id;
        final folder = groupTheActiveRowIntoAFolder(hand.s);
        if (hand.s.requireActiveCut.layers.byId(row)!.folderId != folder) {
          return;
        }
        hand.s.selectLayer(folder);
        hand.s.layerVerbs.deleteActiveLayer();
      },
      stays: Stays.all,
      where: (hand) =>
          hand._spotsBeside(hand.s.activeLayer!.id) > 8 &&
          hand.s.activeLayer!.kind == LayerKind.animation &&
          hand.s.activeLayer!.attachedToLayerId == null,
    ),
    _outer(
      'copy a cut',
      (hand) => hand.s.cutVerbs.duplicateActiveCut(),
      keeps: true,
      stays: Stays.all,
      where: (hand) => hand.cuts.length < 4,
    ),
    _outer(
      'link a cut',
      (hand) => hand.s.cutVerbs.createLinkedCutFromActiveCut(),
      keeps: true,
      stays: Stays.all,
      where: (hand) => hand.cuts.length < 4,
    ),
    _outer(
      'paste a cut',
      (hand) {
        hand.s.cutClipboard.copy();
        hand.oneIn(2)
            ? hand.s.cutClipboard.paste()
            : hand.s.cutClipboard.pasteLinked();
      },
      keeps: true,
      stays: Stays.all,
      where: (hand) => hand.cuts.length < 4,
    ),
    _outer(
      'make a cut a linked one',
      (hand) => hand.s.cutVerbs.convertActiveCutToLinked(
        hand.pick(hand._cutsBeside(ofThisPaper: true)),
      ),
      stays: Stays.itsOwn,
      where: (hand) => hand._cutsBeside(ofThisPaper: true).isNotEmpty,
    ),
    // It takes this one's paper, and its pictures lie elsewhere on it.
    _outer(
      'make a cut of another paper a linked one',
      (hand) => hand.s.cutVerbs.convertActiveCutToLinked(
        hand.pick(hand._cutsBeside(ofThisPaper: false)),
      ),
      moves: true,
      where: (hand) => hand._cutsBeside(ofThisPaper: false).isNotEmpty,
    ),
    // Grown and shrunk from its corner, which leaves the tiles where they
    // lie; what stands past the paper stays, on the pasteboard.
    _outer(
      'size the paper',
      (hand) => hand.s.cutVerbs.resizeActiveCutCanvas(
        hand._anotherPaper(),
        anchor: CanvasResizeAnchor.topLeft,
      ),
      keeps: true,
      stays: Stays.all,
    ),
    _outer('size the paper from another side', moves: true, (hand) {
      final were = hand._now.pictures.keys.toSet();
      hand.s.cutVerbs.resizeActiveCutCanvas(
        hand._anotherPaper(),
        anchor: hand.pick(CanvasResizeAnchor.values),
      );
      expect(heldBy(hand.s).pictures.keys.toSet(), were);
    }),
    _outer('name a cel', (hand) {
      final verbs = hand.s.frameVerbs;
      // Where the name is another's, the two made one or let be.
      if (verbs.renameSelectedFrame(hand.pick(['1', '2', 'a', '']))
          case final held? when hand.oneIn(2)) {
        verbs.linkSelectedFrame(held);
      }
    }, where: (hand) => hand.spots().length > 6),
    _outer('cut a block and paste it', (hand) {
      hand.s.clipboard.cutRunAtCurrentFrame();
      // What was swept went with it, and that may have been every cel.
      if (hand.spots() case final left when left.isNotEmpty) {
        hand.stand(hand.pick(left));
      }
      hand.oneIn(2)
          ? hand.s.pasteIndependentFrameAtCurrentFrame()
          : hand.s.pasteLinkedFrameAtCurrentFrame();
    }, where: (hand) =>
        hand.spots().length > 6 &&
        switch (hand.s.clipboard.timelinePlace) {
          final place? => hand.s.clipboard.canCutAt(place),
          null => false,
        }),
    for (var twice = 0; twice < 4; twice += 1)
      _outer(
        'merge rows',
        (hand) {
          if (hand._aMergeHere() case final plan?) {
            hand._merge([
              for (final (:into, :rowId, :frameId, from: _, frameIndex: _)
                  in plan.pictures)
                (into: into, rowId: rowId, frameId: frameId),
            ], () => hand.s.layerMerging.land(plan), ofRows: true);
          }
        },
        moves: true,
        where: (hand) => hand.spots().length > 12,
      ),
    for (var twice = 0; twice < 2; twice += 1)
      _outer(
        'merge blocks',
        (hand) {
          final layers = hand.s.requireActiveCut.layers;
          sweep(
            hand.s,
            hand.s.activeLayer!.id,
            from: hand.chance.nextInt(4),
            to: 4 + hand.chance.nextInt(8),
            over: hand.oneIn(2) ? hand.pick(layers).id : null,
          );
          final plans = hand.s.layerMerging.planOfBand();
          if (plans.isNotEmpty) {
            hand._merge([
              for (final plan in plans)
                for (final (:rowId, :frameId, cels: _) in plan.pictures)
                  (into: plan.cut, rowId: rowId, frameId: frameId),
            ], () => hand.s.layerMerging.landBlocks(plans), ofRows: false);
          }
        },
        moves: true,
        where: (hand) => hand.spots().length > 12,
      ),
    _outer(
      'name a row',
      (hand) =>
          hand.s.layerVerbs.renameActiveLayer(hand.pick(['A', 'B', 'C'])),
      keeps: true,
      stays: Stays.all,
    ),
    _outer(
      'let a row go of its base',
      (hand) => hand.s.folders.detachRows(),
      keeps: true,
      where: (hand) => hand.s.folders.canDetachRows,
    ),
    // It rides the one it is let go of on, where that one takes it.
    _outer(
      'drag a row onto another',
      (hand) {
        // One in three times with another row chosen beside it.
        if (hand.oneIn(3)) {
          hand.s.rowSelection.value = [
            LayerRowAddress(hand.s.activeLayer!.id),
            LayerRowAddress(hand.pick(hand.s.requireActiveCut.layers).id),
          ];
        }
        hand._dragOntoAnother(hand.s.activeLayer!.id);
        hand.s.rowSelection.value = const [];
      },
      keeps: true,
    ),
    _outer(
      'put a row in a folder',
      (hand) => groupTheActiveRowIntoAFolder(hand.s),
      keeps: true,
      stays: Stays.all,
    ),
    _outer(
      'drag a folder onto a row',
      (hand) => hand._dragOntoAnother(hand.pick(hand._folders()).id),
      keeps: true,
      where: (hand) => hand._folders().isNotEmpty,
    ),
    _outer(
      'turn a row synced or free',
      (hand) => SessionRowButtonPresses(
        hand.s,
      ).toggleAttachSynced(hand.s.activeLayer!.id),
      keeps: true,
      where: (hand) => hand.s.activeLayer!.attachedToLayerId != null,
    ),
    _outer(
      'copy the timeline',
      (hand) => hand.s.timelineVerbs.duplicateTimeline(
        hand.s.timelineVerbs.currentTimelineId,
        '',
      ),
      keeps: true,
      stays: Stays.all,
      where: (hand) => hand.s.timelineVerbs.timelines.length < 3,
    ),
    for (var twice = 0; twice < 2; twice += 1)
      _outer(
        'open a timeline',
        (hand) => hand.s.timelineVerbs.openTimeline(
          hand.pick(hand.s.timelineVerbs.timelines).id,
        ),
        keeps: true,
        where: (hand) => hand.s.timelineVerbs.timelines.length > 1,
      ),
    _outer(
      'delete a timeline',
      (hand) => hand.s.timelineVerbs.deleteTimeline(
        hand.pick(hand.s.timelineVerbs.timelines).id,
      ),
      stays: Stays.all,
      where: (hand) => hand.s.timelineVerbs.timelines.length > 1,
    ),
    _outer(
      'show a cut in another timeline',
      (hand) {
        hand.s.cutClipboard.copy();
        hand.s.timelineVerbs.openTimeline(
          hand.pick(hand.s.timelineVerbs.timelines).id,
        );
        hand.s.cutClipboard.pasteLinked();
      },
      keeps: true,
      stays: Stays.all,
      where: (hand) =>
          hand.s.timelineVerbs.timelines.length > 1 && hand.cuts.length < 4,
    ),
    _outer(
      'let a cut go of its other timelines',
      (hand) => hand.s.cutVerbs.unsyncCut(hand.s.requireActiveCut.id),
      keeps: true,
      stays: Stays.all,
    ),
    _outer(
      'unlink a cut',
      (hand) => hand.s.cutVerbs.unlinkCuts([hand.s.requireActiveCut.id]),
      keeps: true,
      stays: Stays.all,
    ),
    _outer(
      'delete rows',
      (hand) =>
          hand._onSomeRows(() => hand.s.layerVerbs.deleteSelectedLayers()),
      stays: Stays.all,
      where: (hand) => hand.spots().length > 16,
    ),
    _outer(
      'copy rows',
      (hand) =>
          hand._onSomeRows(() => hand.s.layerVerbs.duplicateSelectedLayers()),
      keeps: true,
      stays: Stays.all,
      where: (hand) => hand.spots().length < 30,
    ),
    _outer(
      'unlink rows',
      (hand) =>
          hand._onSomeRows(() => hand.s.layerVerbs.unlinkSelectedLayers()),
      keeps: true,
      stays: Stays.all,
    ),
    _outer(
      'take a folder away',
      (hand) => hand.s.folders.dissolveFolder(hand.pick(hand._folders()).id),
      keeps: true,
      stays: Stays.all,
      where: (hand) => hand._folders().isNotEmpty,
    ),
    _outer(
      'add a row',
      (hand) => hand.s.layerStack.addLayerOfKind(
        hand.pick([LayerKind.animation, LayerKind.folder, LayerKind.image]),
      ),
      keeps: true,
      stays: Stays.all,
      where: (hand) => hand.spots().length < 40,
    ),
    _outer(
      'give a cut a conte',
      (hand) => hand.s.layerStack.giveTheCutAConte(),
      keeps: true,
      stays: Stays.all,
      where: (hand) => hand.s.layerStack.cutTakesAConte,
    ),
    _outer(
      'make a row another kind',
      (hand) => hand._turn(hand.s.activeLayer!.id),
      keeps: true,
      stays: Stays.all,
    ),
    // One no hand stands on, for it shows nothing.
    _outer(
      'make an empty row another kind',
      (hand) {
        final (:cut, :row) = hand.pick(hand._emptyRows());
        hand.s
          ..selectCut(cut)
          ..selectLayer(row);
        hand._canvasFollows();
        hand.did.add('$cut/$row');
        hand._turn(row);
      },
      keeps: true,
      stays: Stays.all,
      where: (hand) => hand._emptyRows().isNotEmpty,
    ),
    // From the block stood on to the row's last; two that come to one name
    // are one cel from then on.
    _outer('number the cels', (hand) {
      if (hand.s.blockNaming.timelineTargets case final targets?) {
        final plan = hand.s.blockNaming.plan(
          targets,
          from: 1 + hand.chance.nextInt(3),
        );
        hand._madeOne = plan.joinLines.isNotEmpty;
        hand.s.blockNaming.apply(plan);
      }
    }, keeps: true),
    // An edge deletes what it passes whole (I-179 · I-237): a block, and a
    // cut.
    _outer('drag a block\'s end', (hand) {
      final row = hand.s.activeLayer!;
      final at = hand.pick([
        for (final MapEntry(:key, :value) in row.timeline.entries)
          if (value.frameId != null && !value.ghost) key,
        -1,
      ]);
      if (at < 0) {
        return;
      }
      final drag = hand.s.edgeDrag;
      if (drag.beginExposureEdgeDrag(
        layerId: row.id,
        blockStartIndex: at,
        edge: hand.pick(TimelineBlockEdge.values),
      )) {
        drag
          ..updateExposureEdgeDrag(hand.chance.nextInt(9) - 4)
          ..endExposureEdgeDrag();
      }
    }),
    _outer('push or pull the blocks', (hand) {
      final count = 1 + hand.chance.nextInt(4);
      hand.oneIn(2)
          ? hand.s.blockShift.pushBlocks(count)
          : hand.s.blockShift.pullBlocks(count);
    }, keeps: true),
    _outer('add frames at a run\'s end', (hand) {
      final drag = hand.s.runFramesAdd;
      if (drag.beginRunFramesAddDrag(
        layerId: hand.s.activeLayer!.id,
        blockStartIndex: hand.s.currentFrameIndex,
        atEnd: hand.oneIn(2),
      )) {
        drag
          ..updateRunFramesAddDrag(1 + hand.chance.nextInt(3))
          ..endRunFramesAddDrag();
      }
    }, keeps: true),
    _outer('drag a cut\'s end', (hand) {
      final drag = hand.s.edgeDrag;
      if (drag.beginCutEdgeDrag(
        cutId: hand.s.requireActiveCut.id,
        edge: hand.pick(TimelineBlockEdge.values),
      )) {
        drag
          ..updateCutEdgeDrag(hand.chance.nextInt(25) - 12)
          ..endCutEdgeDrag();
      }
    }),
    _outer(
      'move a cut',
      (hand) {
        final drag = hand.s.cutMove;
        if (drag.beginCutMoveDrag(hand.s.requireActiveCut.id)) {
          drag
            ..updateCutMoveDrag(hand.chance.nextInt(97) - 48)
            ..endCutMoveDrag();
        }
      },
      keeps: true,
      stays: Stays.all,
    ),
    _outer(
      'cut a cut to the board',
      (hand) {
        hand.s.cutClipboard.cut();
        if (hand.oneIn(2)) {
          hand.oneIn(2)
              ? hand.s.cutClipboard.paste()
              : hand.s.cutClipboard.pasteLinked();
        }
      },
      stays: Stays.all,
      where: (hand) =>
          hand.spots().any((spot) => spot.cut != hand.s.requireActiveCut.id),
    ),
    _outer(
      'delete cuts',
      (hand) {
        // Two that stand side by side, where a third has what is drawn.
        final cuts = hand.cuts;
        final at = hand.chance.nextInt(cuts.length - 1);
        final gone = {cuts[at].id, cuts[at + 1].id};
        if (hand.spots().every((spot) => gone.contains(spot.cut))) {
          return;
        }
        final starts = {
          for (final entry in buildStoryboardTimelineLayout(
            hand.s.repository.requireProject(),
          ))
            entry.cutId: entry.startFrame,
        };
        hand.s.updateStoryboardCutSelectionByFrame(
          anchorGlobalFrame: starts[cuts[at].id]!,
          headGlobalFrame: starts[cuts[at + 1].id]!,
        );
        hand.s.cutVerbs.deleteSelectedCuts();
        hand.s.clearStoryboardCutSelection();
      },
      stays: Stays.all,
      where: (hand) => hand.cuts.length > 2,
    ),
    _outer(
      'delete a cut',
      (hand) => hand.s.cutVerbs.deleteActiveCut(),
      stays: Stays.all,
      where: (hand) =>
          hand.spots().any((spot) => spot.cut != hand.s.requireActiveCut.id),
    ),
  ];
}

/// [now] is [was] — said by the pictures the two part in.
void expectSamePictures(Map<String, int> now, Map<String, int> was) => expect([
  for (final picture in {...was.keys, ...now.keys})
    if (now[picture] != was[picture])
      '$picture was ${was[picture]} now ${now[picture]}',
], isEmpty);

/// [now] is [was] — said by the stretch where the two part, a project's JSON
/// being pages of it.
void expectSameProject(String now, String was) {
  if (now == was) {
    return;
  }
  var at = 0;
  while (at < now.length && at < was.length && now[at] == was[at]) {
    at += 1;
  }
  String near(String of) =>
      of.substring(max(0, at - 300), min(of.length, at + 200));
  fail('was …${near(was)}…\nnow …${near(now)}…');
}

/// [json] with the link groups in an order of its own, and by no name of
/// theirs: a group of rows the conte's structure gives the cuts comes back
/// with an undo at the end of the list, by the name the laying gives it.
/// (1.0.1 too; nothing is told by either.)
Map<String, dynamic> _itsLinksInOneOrder(Map<String, dynamic> json) => {
  ...json,
  if (json['linkRegistry'] case final Map<String, dynamic> links)
    'linkRegistry': {
      ...links,
      'groups': [
        for (final group in links['groups'] as List<dynamic>)
          (group as Map<String, dynamic>)['members'],
      ].sortedBy(jsonEncode),
    },
};

/// What [s]'s project holds.
Held heldBy(EditorSessionManager s) {
  final project = s.repository.requireProject();
  return (
    // A save under another name renames the project after its file.
    project: jsonEncode(
      _itsLinksInOneOrder(project.toJson()..remove('name')),
    ),
    pictures: _picturesOf(s, [
      for (final track in project.tracksOfEveryTimeline) ...track.cuts,
    ]),
  );
}

/// What each picture of [cuts] shows, by its name — but for the empty ones.
Map<String, int> _picturesOf(EditorSessionManager s, List<Cut> cuts) {
  final pictures = <String, int>{};
  final papers = <String, CanvasSize>{};
  for (final cut in cuts) {
    for (final row in cut.layers) {
      for (final cel in row.frames) {
        for (final picture in picturesOf(cel)) {
          final key = s.brushFrameKeyForCut(cut, row.id, picture);
          final name = _nameOf(s, key);
          if (papers[name] case final paper?) {
            expect(cut.canvasSize, paper, reason: '$name lies on every paper');
            continue;
          }
          final shown = s.renderCaches.brushFrameStore.bakedSurfaceOrNull(
            key,
            read: CelRead.look,
          );
          final ink = _inkOf(shown);
          if (ink != 0) {
            pictures[name] = ink;
            papers[name] = cut.canvasSize;
            expect(
              shown!.canvasSize,
              cut.canvasSize,
              reason: '$name lies on its cut\'s paper',
            );
          }
        }
      }
    }
  }
  return pictures;
}

Map<CutId, Cut> _cutsOf(EditorSessionManager s) => {
  for (final track in s.repository.requireProject().tracksOfEveryTimeline)
    for (final cut in track.cuts) cut.id: cut,
};

/// What each row of each cut shows, by the frame a block of it starts at.
Map<({CutId cut, LayerId row}), Map<int, List<int>>> _shownBy(
  EditorSessionManager s,
) {
  int inkOf(Cut cut, Layer row, PictureId picture) => _inkOf(
    s.renderCaches.brushFrameStore.bakedSurfaceOrNull(
      s.brushFrameKeyForCut(cut, row.id, picture),
      read: CelRead.look,
    ),
  );
  return {
    for (final cut in _cutsOf(s).values)
      for (final row in cut.layers)
        if (row.frames.isNotEmpty)
          (cut: cut.id, row: row.id): {
            for (final MapEntry(key: start, value: block)
                in attachedRowAsShown(row, cut.layers).timeline.entries)
              if (block.isDrawing && !block.ghost)
                if (row.frameById(block.frameId!) case final cel?)
                  start: [
                    for (final picture in picturesOf(cel))
                      inkOf(cut, row, picture),
                  ],
          },
  };
}

/// The cel each row of each cut shows, by the frame a block of it starts at,
/// those of a bank a row [riding] synced is of — whose cels are its base's
/// to show — and the cels of any other of the [banks] no block shows.
({
  Map<({CutId cut, LayerId row}), Map<int, FrameId>> blocks,
  Set<({CutId cut, LayerId row})> riding,
  Set<String> banks,
  Set<(String bank, FrameId cel)> nowhere,
})
_celsBy(EditorSessionManager s) {
  final links = s.repository.requireProject().linkRegistry;
  final blocks = <({CutId cut, LayerId row}), Map<int, FrameId>>{};
  final held = <String, Set<FrameId>>{};
  final shown = <String, Set<FrameId>>{};
  final synced = <String>{};
  final banks = <({CutId cut, LayerId row}), String>{};
  for (final cut in _cutsOf(s).values) {
    for (final row in cut.layers) {
      if (row.frames.isEmpty) {
        continue;
      }
      final bank =
          links.groupOf(cutId: cut.id, layerId: row.id)?.id ?? row.id.value;
      final lane = {
        for (final MapEntry(key: start, value: block)
            in attachedRowAsShown(row, cut.layers).timeline.entries)
          if (block.isDrawing && !block.ghost) start: block.frameId!,
      };
      blocks[(cut: cut.id, row: row.id)] = lane;
      banks[(cut: cut.id, row: row.id)] = bank;
      (held[bank] ??= {}).addAll([for (final cel in row.frames) cel.id]);
      (shown[bank] ??= {}).addAll(lane.values);
      if (isSyncedAttachedLayer(row)) {
        synced.add(bank);
      }
    }
  }
  return (
    blocks: blocks,
    riding: {
      for (final MapEntry(key: place, value: bank) in banks.entries)
        if (synced.contains(bank)) place,
    },
    banks: held.keys.toSet(),
    nowhere: {
      for (final MapEntry(key: bank, value: cels) in held.entries)
        if (!synced.contains(bank))
          for (final cel in cels.difference(shown[bank]!)) (bank, cel),
    },
  );
}

/// The frames at which each row of each cut shows a drawing with ink on it.
Map<({CutId cut, LayerId row}), Set<int>> _framesDrawnBy(
  EditorSessionManager s,
) {
  final store = s.renderCaches.brushFrameStore;
  Set<int> framesOf(Cut cut, Layer row) {
    final inked = {
      for (final cel in row.frames)
        if (picturesOf(cel).any(
          (picture) => store.celHasRenderableContent(
            s.brushFrameKeyForCut(cut, row.id, picture),
          ),
        ))
          cel.id,
    };
    final timeline = attachedRowAsShown(row, cut.layers).timeline;
    return {
      for (var at = 0; at < cut.duration; at += 1)
        if (inked.contains(exposedFrameIdAt(timeline, at))) at,
    };
  }

  return {
    for (final cut in _cutsOf(s).values)
      for (final row in cut.layers)
        if (row.frames.isNotEmpty)
          (cut: cut.id, row: row.id): framesOf(cut, row),
  };
}

/// Whether the cel the row [id] of [cut] shows at [start] is one with none
/// of [here]'s — nor its base's, for a row that follows one.
bool _isItsOwnAt(Cut cut, LayerId id, int start, Cut here) {
  final theirs = [for (final row in here.layers) ...row.frames];
  final row = cut.layers.byId(id)!;
  final timed = isSyncedAttachedLayer(row)
      ? attachedBaseOf(row, cut.layers) ?? row
      : row;
  return [
    ?timed.timeline[start]?.frameId,
    ?attachedRowAsShown(row, cut.layers).timeline[start]?.frameId,
  ].every((id) {
    final name = (timed.frameById(id) ?? row.frameById(id))?.name;
    return name == null && theirs.every((cel) => cel.id != id);
  });
}

String _nameOf(EditorSessionManager s, BrushFrameKey key) =>
    '${s.renderCaches.brushFrameStore.canonicalKeyOf(key)}';

/// What [surface] shows as one number: every inked tile, where it lies and
/// each byte of it — 0 where there is none.
int _inkOf(BitmapSurface? surface) {
  final tiles = [
    for (final MapEntry(key: at, value: tile)
        in surface?.tiles.entries ?? const <TileCoord, BitmapTile>{}.entries)
      if (_tileInk(tile) case final ink when ink != 0) (at.y, at.x, ink),
  ]..sort((a, b) => a.$1 != b.$1 ? a.$1 - b.$1 : a.$2 - b.$2);
  return tiles.isEmpty ? 0 : Object.hashAll(tiles);
}

final _tileInks = Expando<int>();

int _tileInk(BitmapTile tile) =>
    _tileInks[tile] ??= tile.readPixels<int>((_, view) {
  if (!anyInkIn(view)) {
    return 0;
  }
  var ink = 17;
  for (final byte in view) {
    ink = (ink * 31 + byte) & 0x3FFFFFFFFFFFFF;
  }
  return ink | 1;
});
