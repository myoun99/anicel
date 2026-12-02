@Tags(['benchmark'])
library;

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/core/on_a_worker.dart';
import 'package:anicel/src/models/bitmap_surface.dart' show defaultCelTileSize;
import 'package:anicel/src/models/brush_dab.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/brush_history_policy.dart';
import 'package:anicel/src/models/brush_tip_shape.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/storyboard_timeline_layout.dart';
import 'package:anicel/src/services/brush_frame_edit_session_store.dart';
import 'package:anicel/src/services/brush_frame_editing_coordinator.dart';
import 'package:anicel/src/services/persistence/anicel_incremental_writer.dart'
    show AnicelZipLayout, parseAnicelZipLayoutFile;
import 'package:anicel/src/services/persistence/anicel_payload_codec.dart';
import 'package:anicel/src/services/persistence/anicel_project_archive.dart'
    show anicelCelKeyOfEntryName, isAnicelCelEntryName;
import 'package:anicel/src/services/persistence/brush_drawing_binary_codec.dart'
    show encodeCelEntryFromSurface;
import 'package:anicel/src/services/persistence/provider_documents.dart';
import 'package:anicel/src/services/persistence/save_stretch.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/session/project_file_door.dart' show SaveAsked;
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/opened_session.dart';
import '../../helpers/project_scratch_folder.dart';

/// 🗣️keep-every-save-light-and-every-file-small (유저 2026-11-30): 「저장이
/// 무거워지지않는다던가 용량이 이상한 규격데이터때문에 많아지지 않는다던가」.
///
/// ⛔NOT a correctness test — it prints numbers. Run it with
/// `--run-skipped --tags benchmark` and `SAVE_FILE=<a heavy .anicel>`: the
/// file is COPIED into a folder of its own and only the copy is opened and
/// saved. `SAVE_ROUNDS` (default 3) is how many times one cel is drawn on
/// and saved.
///
/// Each save reads its total, the longest stretch the main isolate could
/// not answer a timer that asks every 2 ms (the screen standing still), the
/// time of each stretch it reported ([SaveStretch]), and the file's size
/// after — then a save to a new file says how big the same project is
/// written whole.
///
/// The copy is worked on as a Drive document's working copy is
/// ([ProviderDocuments.adoptAsWorkingCopy]), its provider a stand-in that
/// takes what it is handed and counts it: each save also reads how many
/// bytes went back to the document — the spans it wrote (PICK-7), or the
/// whole file where `SAVE_WHOLE_HANDBACK` is set, as every save did before.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => debugWorkersRunHere = false);
  tearDown(() {
    debugWorkersRunHere = true;
    ProviderDocuments.debugReset();
  });

  test('READING: what saving a real heavy file costs', () async {
    final source = Platform.environment['SAVE_FILE'];
    if (source == null) {
      markTestSkipped('SAVE_FILE names no file');
      return;
    }
    final rounds = int.parse(Platform.environment['SAVE_ROUNDS'] ?? '3');
    final folder = Directory.systemTemp.createTempSync('light-save');
    deleteAfterSessionEnds(folder);
    final staged = '${folder.path.replaceAll(r'\', '/')}/copy.anicel';
    File(source).copySync(staged);
    final pourWhole = Platform.environment['SAVE_WHOLE_HANDBACK'] != null;
    ProviderDocuments.debugChannel = (method, arguments) async {
      switch (method) {
        case 'writeDocumentSpans':
          if (pourWhole) {
            return {'status': 'unavailable'};
          }
          final spans = arguments['spans']! as List<int>;
          for (var at = 0; at < spans.length; at += 2) {
            _handedBack += spans[at + 1] - spans[at];
          }
          return {'status': 'granted'};
        case 'writeDocument':
          _handedBack += File(arguments['sourcePath']! as String).lengthSync();
          return {'status': 'granted'};
      }
      return null;
    };
    final copy = ProviderDocuments.adoptAsWorkingCopy(
      const ProviderDocument(uri: 'content://bench/copy', name: 'copy.anicel'),
      staged,
    );
    addTearDown(() => ProviderDocuments.letGo(copy));

    // A small project saved first, twice, so what the heavy saves read is
    // not the VM compiling the save's road.
    final small = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(small.dispose);
    final smallPath = '${folder.path.replaceAll(r'\', '/')}/small.anicel';
    await _save(small, smallPath, 'warm-small');
    await _save(small, smallPath, 'warm-small-again');

    final s = await _open(copy, 'open');
    _sayUnowned(s, copy, 'open');
    final asOpened = parseAnicelZipLayoutFile(copy);
    await _save(s, copy, 'unchanged');
    _sayWritten(asOpened, parseAnicelZipLayoutFile(copy), 'unchanged');
    await _save(s, copy, 'unchanged-again');
    final cel = _aCelOf(s);
    for (var round = 1; round <= rounds; round += 1) {
      _strokeAcross(s, cel, round);
      _sayPressed(s, cel);
      final before = parseAnicelZipLayoutFile(copy);
      await _save(s, copy, 'drawn#$round');
      _sayWritten(before, parseAnicelZipLayoutFile(copy), 'drawn#$round');
    }
    s.dispose();

    // The file this run saved, opened again: what its first save writes is
    // what every open of it costs.
    final again = await _open(copy, 'reopen');
    final asReopened = parseAnicelZipLayoutFile(copy);
    await _save(again, copy, 'reopened-unchanged');
    _sayWritten(
      asReopened,
      parseAnicelZipLayoutFile(copy),
      'reopened-unchanged',
    );
    _duplicateDeleteUndo(again);
    final beforeUndone = parseAnicelZipLayoutFile(copy);
    await _save(again, copy, 'dup-del-undo');
    _sayWritten(beforeUndone, parseAnicelZipLayoutFile(copy), 'dup-del-undo');
    _sayUnowned(again, copy, 'dup-del-undo');
    final whole = '${folder.path.replaceAll(r'\', '/')}/whole.anicel';
    await _save(again, whole, 'whole');
    _sayUnowned(again, whole, 'whole');
    again.dispose();

    // A run after it, with no undo to keep anything for: what the file
    // brings back of the cels no cut names, and what its saves write of
    // them.
    final next = await _open(copy, 'next-run');
    addTearDown(next.dispose);
    _sayUnowned(next, copy, 'next-run');
    await _save(next, copy, 'next-run-unchanged');
    _sayUnowned(next, copy, 'next-run-unchanged');
    final wholeAgain = '${folder.path.replaceAll(r'\', '/')}/whole-again.anicel';
    await _save(next, wholeAgain, 'next-run-whole');
    _sayUnowned(next, wholeAgain, 'next-run-whole');
  }, timeout: const Timeout(Duration(minutes: 30)));
}

/// How much of [path], and of [s]'s cel store, is cels no cut of the
/// project names — by the cut each key carries.
void _sayUnowned(EditorSessionManager s, String path, String label) {
  final project = s.repository.requireProject();
  final cuts = {
    for (final track in project.tracksOfEveryTimeline)
      for (final cut in track.cuts) cut.id,
  };
  final cels = [
    for (final entry in parseAnicelZipLayoutFile(path).entries)
      if (isAnicelCelEntryName(entry.name)) entry,
  ];
  final unowned = [
    for (final entry in cels)
      if (!cuts.contains(anicelCelKeyOfEntryName(entry.name).cutId)) entry,
  ];
  final held = s.renderCaches.brushFrameStore.bakedSnapshotForSave();
  final keys = {...held.hot.keys, ...held.cold.keys, ...held.fileRefs.keys};
  final unownedBytes = unowned.fold<int>(0, (sum, e) => sum + e.length);
  _say(
    '$label unowned: file ${unowned.length}/${cels.length} cels '
    '${(unownedBytes / (1024 * 1024)).toStringAsFixed(1)}MB · store '
    '${keys.where((key) => !cuts.contains(key.cutId)).length}/${keys.length}',
  );
}

/// 검증/서피스 12-02 (F-534 넷째 판): on the 1500-cut file a Ctrl+S after
/// this hand took 34.5 s to first change the file. The first three cuts
/// dragged over on the cut row, 「複製」, the selection deleted, Ctrl+Z
/// twice — the project is as it was, and what the save takes for changed
/// is what is read.
void _duplicateDeleteUndo(EditorSessionManager s) {
  final cuts = buildStoryboardTimelineLayout(s.repository.requireProject());
  final watch = Stopwatch()..start();
  s.selectCut(cuts[0].cutId);
  s.updateStoryboardCutSelectionByFrame(
    anchorGlobalFrame: cuts[0].startFrame,
    headGlobalFrame: cuts[2].startFrame,
  );
  final selected = s.storyboardRows.storyboardSelectedCutIds.length;
  s.cutVerbs.duplicateActiveCut();
  final duplicated = watch.elapsedMilliseconds;
  s.cutVerbs.deleteActiveCut();
  final deleted = watch.elapsedMilliseconds;
  s.historyManager
    ..undo()
    ..undo();
  final store = s.renderCaches.brushFrameStore;
  _say(
    'dup-del-undo selected=$selected duplicate=${duplicated}ms '
    'delete=${deleted - duplicated}ms '
    'undo-twice=${watch.elapsedMilliseconds - deleted}ms '
    'cuts=${buildStoryboardTimelineLayout(s.repository.requireProject()).length}'
    '/${cuts.length} dirty-cels=${store.dirtyCelKeysSinceSave.length}',
  );
}

/// What pressing [key]'s cel as a save does costs, here: its stream off
/// the surface, then its compression.
void _sayPressed(EditorSessionManager s, BrushFrameKey key) {
  final surface = s.renderCaches.brushFrameStore.hotBakedSurfaceOrNull(key);
  if (surface == null) {
    _say('pressed: the cel is not in RAM');
    return;
  }
  final watch = Stopwatch()..start();
  final payload = encodeCelEntryFromSurface(key, surface);
  final streamed = watch.elapsedMilliseconds;
  watch.reset();
  final pressed = compressAnicelPayload(payload);
  _say(
    'pressed canvas=${surface.canvasSize.width}x${surface.canvasSize.height} '
    'tiles=${surface.keptTileCount}/${surface.tileCount} '
    'stream=${payload.length}B ${streamed}ms '
    'compress=${pressed.bytes.length}B ${watch.elapsedMilliseconds}ms '
    'codec=${pressed.codec == anicelCodecZstd ? 'zstd' : 'deflate'}',
  );
}

/// The session [path] opens as, and how still the main isolate stands in
/// the four seconds after.
Future<EditorSessionManager> _open(String path, String label) async {
  final opening = Stopwatch()..start();
  final s = await openedSession(path);
  _say('$label ${opening.elapsedMilliseconds}ms size=${_mb(path)}');
  await _idle(const Duration(seconds: 4), 'idle-after-$label');
  return s;
}

/// Every entry other than a cel that [after] holds and [before] did not
/// hold the same — by name, length and checksum: what a save wrote beside
/// its cels.
void _sayWritten(AnicelZipLayout before, AnicelZipLayout after, String label) {
  final held = {
    for (final entry in before.entries)
      entry.name: (entry.length, entry.crc32),
  };
  final written = [
    for (final entry in after.entries)
      if (!entry.name.startsWith('cels/') &&
          held[entry.name] != (entry.length, entry.crc32))
        entry,
  ];
  final gone = {
    for (final entry in before.entries) entry.name,
  }.difference({for (final entry in after.entries) entry.name});
  _say(
    '$label wrote ${written.length} entries beside its cels, '
    '${written.fold<int>(0, (sum, entry) => sum + entry.length)} bytes: '
    '${[for (final entry in written) '${entry.name}(${entry.length}'
            '${held.containsKey(entry.name) ? ' was ${held[entry.name]!.$1}' : ' new'})'].join(' ')}'
    ' · gone: ${gone.join(' ')}',
  );
}

/// The longest the main isolate could not answer a 2 ms timer over [span]
/// with nothing asked of it.
Future<void> _idle(Duration span, String label) async {
  final watch = Stopwatch()..start();
  var last = 0;
  var longest = 0;
  final ticker = Timer.periodic(const Duration(milliseconds: 2), (_) {
    final now = watch.elapsedMilliseconds;
    longest = math.max(longest, now - last);
    last = now;
  });
  await Future<void>.delayed(span);
  ticker.cancel();
  _say('$label ${span.inMilliseconds}ms longest=${longest}ms');
}

/// Bytes handed back to the stand-in document since the last save began.
var _handedBack = 0;

Future<void> _save(EditorSessionManager s, String path, String label) async {
  _handedBack = 0;
  final watch = Stopwatch()..start();
  var last = 0;
  var longest = 0;
  final ticker = Timer.periodic(const Duration(milliseconds: 2), (_) {
    final now = watch.elapsedMilliseconds;
    longest = math.max(longest, now - last);
    last = now;
  });
  final stretches = <String>[];
  var stretchAt = 0;
  SaveStretch? stretch;
  void close() {
    stretches.add(
      '${stretch?.name ?? 'before'}=${watch.elapsedMilliseconds - stretchAt}',
    );
  }

  await s.projectDoor.saveProjectToFile(
    path,
    asked: SaveAsked.byAPerson,
    onStretch: (next) {
      close();
      stretch = next;
      stretchAt = watch.elapsedMilliseconds;
    },
  );
  close();
  ticker.cancel();
  final total = watch.elapsedMilliseconds;
  longest = math.max(longest, total - last);
  _say(
    '$label total=${total}ms longest=${longest}ms size=${_mb(path)} '
    'handedBack=${(_handedBack / (1024 * 1024)).toStringAsFixed(2)}MB '
    '${stretches.join(' ')}',
  );
}

/// The first cel of a drawing row in the active cut.
BrushFrameKey _aCelOf(EditorSessionManager s) {
  final cut = s.requireActiveCut;
  final layer = cut.layers.firstWhere(
    (layer) => layer.kind.holdsDrawings && layer.frames.isNotEmpty,
  );
  return s.brushFrameKeyForCut(cut, layer.id, layer.frames.first.id);
}

/// One stroke across [key]'s canvas — the touched tiles are what the next
/// save writes.
void _strokeAcross(EditorSessionManager s, BrushFrameKey key, int round) {
  final size = s.requireActiveCut.canvasSize;
  var sequence = 0;
  BrushFrameEditingCoordinator(
    initialFrameKey: key,
    frameStore: s.renderCaches.brushFrameStore,
    sessionStore: BrushFrameEditSessionStore(
      canvasSize: size,
      tileSize: defaultCelTileSize,
    ),
    historyPolicy: const BrushHistoryPolicy(),
  ).commitSourceStroke(
    sourceDabs: [
      for (var x = 0; x < size.width; x += 24)
        BrushDab(
          center: CanvasPoint(
            x: x.toDouble(),
            y: size.height * (0.2 + 0.1 * round) % size.height,
          ),
          color: 0xFF000000 | ((round * 53) & 0xFF) << 16,
          size: 12,
          opacity: 1,
          flow: 1,
          hardness: 1,
          tipShape: BrushTipShape.round,
          pressure: 1,
          sequence: sequence++,
        ),
    ],
  );
}

String _mb(String path) =>
    '${(File(path).lengthSync() / (1024 * 1024)).toStringAsFixed(1)}MB';

// ignore: avoid_print — a benchmark's reading IS its output.
void _say(String line) => print('[light-save] $line');
