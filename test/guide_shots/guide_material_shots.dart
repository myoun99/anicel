// The pictures of the guide's correction and key animation pages
// (`workflow-correction` · `workflow-key`): a cut folder received, brought
// in, timed, corrected and sent back; then the corrections received, laid
// over the layout and the keys drawn — each page walked in its own order
// with the buttons its steps name (guide_workflow_steps.dart). And of the
// digital timesheet the media page tells of (`media-pool`): the same cut
// folder with its sheet in it, whose rows stand timed as it says.
//
// 🗣️유저 2026-12-20 (the-guide-shows-a-director-how-material-comes-in):
// 「연출같은 입장에서 소재를 불러오는 순서를 알기쉽게 페이지에 정리 … 폴더열기로
// 컷폴더 열어서 불러오거나, 파일로 여러파일 열어서 불러오거나」, and the key
// page 「LO인 상태의 프로젝트에 수정작업의 그림을 타임라인에 불러와서 배치.
// 어태치레이어같은거 활용하면서」.
//
// 🗣️유저 2026-12-20 (the-work-pages-lean-on-sync-attach-rows), having read
// the first two: 「어태치 싱크 레이어 만들어서 거기에 그림 옮기도록 …
// 기본적으로는 싱크레이어 활용이야. 6 수정보며 원화도 똑같아. 싱크레이어
// 만들어서 원화라벨두고 1,2,3 그린 상태까지. 수정작업은 기본적으로 파일전달은
// 폴더야 … 연출은 타임시트 수정안하면 시트는 출력안해」. ↩️The corrections
// rode A as a free row timed by hand, and the keys went on a row of their
// own. ⛔No picture of a timesheet comes in (유저, the same day): 「보통
// 타임시트png는 임포트 안해 … 앱에 안넣고 그냥 보는게 일반적」.
//
// ⛔What a step moves, attaches, times or names is asked afterwards whether
// it did (`_must`): no picture is taken of a page the app does not follow.
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/app_language.dart';
import 'package:anicel/src/models/attached_mode.dart';
import 'package:anicel/src/models/camera_instruction.dart';
import 'package:anicel/src/models/camera_pose.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_camera.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/export_cel_kind.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/layer_mark.dart';
import 'package:anicel/src/models/layer_process.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/xdts_sheet_half.dart';
import 'package:anicel/src/services/camera_pose_resolver.dart';
import 'package:anicel/src/services/editing/default_cut_helpers.dart';
import 'package:anicel/src/services/export/xdts_builder.dart';
import 'package:anicel/src/services/persistence/folder_grant.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/export/export_cels_board.dart'
    show ExportCelBlock;
import 'package:anicel/src/ui/widgets/app_window.dart' show AppWindow;

import '../helpers/named_finders.dart';
import '../helpers/wait_window.dart';
import '../ui/timeline/timeline_row_chrome_probe.dart';
import 'guide_shots.dart';

/// The cut folders as a studio names them: title, episode, cut, stage —
/// the layout, and the director's corrections of it. The stage is read off
/// the name (`labelOfPickedPicture`).
const _layoutFolder = 'anc_01_012_lo';
const _correctionFolder = 'anc_01_012_le';

/// The cut they are of, by the number in their names.
const _cutNumber = '12';

/// The ball's eight drawings, each held three frames: the cut's one second.
const _hold = 3;
final _ball = [
  for (var i = 0; i < 8; i++)
    Offset(
      0.12 + 0.07 * i,
      0.72 - 0.42 * math.sin(math.pi * (i % 4) / 3.4).abs(),
    ),
];

/// The drawings the director corrects, by their numbers.
const _corrected = [3, 6];

/// The keys drawn by the time the key page's picture is taken.
const _keyed = [1, 2, 3];

/// How long each of the bench's drawings is held.
const _benchHold = 12;


const _layoutInk = Color(0xFF222222);
const _correctionInk = Color(0xFFE0562F);

/// `<folder>/<name>.png`: [draw] on nothing, at the paper's size, as a
/// cleaned scan is.
Future<String> _picture(
  WidgetTester tester,
  String folder,
  String name,
  void Function(Canvas canvas, Size size) draw,
) async {
  final path = '${scratch.path}/$folder/$name.png';
  await tester.runAsync(() async {
    Directory('${scratch.path}/$folder').createSync(recursive: true);
    const size = Size(1920, 1080);
    final recorder = ui.PictureRecorder();
    draw(Canvas(recorder), size);
    final image = await recorder.endRecording().toImage(
      size.width.round(),
      size.height.round(),
    );
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    File(path).writeAsBytesSync(data!.buffer.asUint8List());
  });
  return path;
}

Paint _line(Color ink) => Paint()
  ..style = PaintingStyle.stroke
  ..strokeWidth = 8
  ..strokeCap = StrokeCap.round
  ..color = ink;

void Function(Canvas, Size) _ballAt(
  Offset at,
  Color ink, {
  double radius = 96,
}) => (canvas, size) {
  final centre = Offset(at.dx * size.width, at.dy * size.height);
  canvas
    ..drawCircle(centre, radius, _line(ink))
    ..drawArc(
      Rect.fromCircle(center: centre, radius: radius * 0.68),
      -2.5,
      1,
      false,
      _line(ink),
    );
};

/// A bench at the right of the field — the cel B, with a bird on it from
/// its second drawing on.
void Function(Canvas canvas, Size size) _bench({
  required bool withTheBird,
}) => (canvas, size) {
  final left = size.width * 0.74;
  final top = size.height * 0.7;
  final ink = _line(_layoutInk);
  canvas.drawRect(Rect.fromLTWH(left, top, 340, 34), ink);
  for (final leg in [left + 40, left + 300]) {
    canvas.drawLine(Offset(leg, top + 34), Offset(leg, top + 150), ink);
  }
  if (withTheBird) {
    final body = Offset(left + 170, top - 44);
    canvas
      ..drawOval(Rect.fromCenter(center: body, width: 92, height: 60), ink)
      ..drawLine(
        body + const Offset(-44, -8),
        body + const Offset(-70, 0),
        ink,
      )
      ..drawLine(body + const Offset(0, 30), body + const Offset(0, 44), ink);
  }
};

/// The layout's cut folder: the ball's drawings A1–A8, the bench's B1 · B2
/// and the background.
Future<String> _writeLayout(WidgetTester tester) async {
  for (final (index, at) in _ball.indexed) {
    await _picture(
      tester,
      _layoutFolder,
      'A${index + 1}',
      _ballAt(at, _layoutInk),
    );
  }
  for (final number in [1, 2]) {
    await _picture(
      tester,
      _layoutFolder,
      'B$number',
      _bench(withTheBird: number == 2),
    );
  }
  final field = await writeBackground(tester, 'field');
  File(field).renameSync('${scratch.path}/$_layoutFolder/_BG.png');
  return '${scratch.path}/$_layoutFolder';
}

/// Two cuts' folders, numbered by their names: a bundle each in
/// the import window (the news of 1.0.2).
Future<List<String>> writeCutFolders(WidgetTester tester) async {
  final folders = <String>[];
  for (final (cut, balls) in const [('012', 5), ('013', 3)]) {
    final folder = 'anc_01_$cut';
    for (var i = 0; i < balls; i++) {
      await _picture(
        tester,
        folder,
        'A${i + 1}',
        _ballAt(_ball[i], _layoutInk),
      );
    }
    await _picture(tester, folder, 'B1', _bench(withTheBird: cut == '013'));
    folders.add('${scratch.path}/$folder');
  }
  return folders;
}

/// The director's corrections of it: A3e and A6e, the ball higher.
Future<List<String>> _writeCorrections(WidgetTester tester) async => [
  for (final number in _corrected)
    await _picture(
      tester,
      _correctionFolder,
      'A${number}e',
      _ballAt(
        _ball[number - 1] - const Offset(0, 0.07),
        _correctionInk,
        radius: 112,
      ),
    ),
];

void _must(bool did, String what) {
  if (!did) {
    throw StateError('the page says it and the app did not: $what');
  }
}

Layer _row(EditorSessionManager s, String name) =>
    s.requireActiveCut.layers.singleWhere((layer) => layer.name == name);

/// [row]'s blocks: where each starts, and the number of its drawing.
Map<int, String?> _blocks(Layer row) => {
  for (final MapEntry(key: at, value: block) in row.timeline.entries)
    at: row.frames.where((frame) => frame.id == block.frameId).first.name,
};

Future<void> _press(WidgetTester tester, String key) async {
  await bringIn(tester, byKey(key));
  await tester.tap(byKey(key));
  await settleReal(tester, 4);
}

/// Every block of the row stood on, selected from the frame pill.
Future<void> _wholeRow(WidgetTester tester) async {
  await _press(tester, 'timeline-frame-menu-button');
  await tester.tap(byKey('select-row-span-button'));
  await settleReal(tester, 4);
}

/// The project menu's 「폴더 열기」, the system's window answered with
/// [folder] — the import window stands after it.
Future<void> openFolder(WidgetTester tester, String folder) async {
  FolderPicker.debugFolderPicker = ({String? initialDirectory}) async =>
      FolderGrant.granted(path: folder);
  await tester.tap(byKey('top-strip-project-button'));
  await settleReal(tester, 4);
  await tester.tap(byKey('menu-file-open-folder'));
  await settleReal(tester, 40);
}

/// 「파일 열기 › 파일」, answered with [files].
Future<void> _openFiles(WidgetTester tester, List<String> files) async {
  FolderPicker.debugFilePicker =
      ({required acceptedTypeGroups, required bool allowMultiple}) async => [
        for (final file in files)
          FolderGrant.granted(path: file, kind: GrantKind.file),
      ];
  await tester.tap(byKey('top-strip-project-button'));
  await settleReal(tester, 4);
  await tester.tap(byKey('menu-file-open-from'));
  await settleReal(tester, 4);
  await tester.tap(byKey('menu-file-open'));
  await settleReal(tester, 40);
}

Future<void> _windowShot(WidgetTester tester, String name) => shot(
  tester,
  name,
  rect: windowBody(tester, find.byType(AppWindow).last),
);

Future<void> _import(WidgetTester tester) async {
  await tester.tap(byKey('import-run-button'));
  await pumpPastTheWaitWindow(tester);
  await settleReal(tester, 20);
  _must(find.byType(AppWindow).evaluate().isEmpty, 'the import closes');
}

/// A drag of [by] from [from], the hand let go at its end unless [held].
Future<TestGesture?> _drag(
  WidgetTester tester,
  Offset from,
  Offset by, {
  bool held = false,
}) async {
  final hand = await tester.startGesture(from, kind: PointerDeviceKind.mouse);
  for (var i = 1; i <= 12; i++) {
    await hand.moveTo(from + by * (i / 12));
    await tester.pump(const Duration(milliseconds: 16));
  }
  await settleReal(tester, 4);
  if (held) {
    return hand;
  }
  await hand.up();
  await settleReal(tester, 4);
  return null;
}

Offset _nameOf(WidgetTester tester, Layer row) => tester.getCenter(
  find
      .descendant(
        of: byHandle('timeline-layer-row-${row.id}').first,
        matching: find.text(row.name),
      )
      .first,
);

/// [row] selected as a person does: the first drag on its name.
Future<void> _selectRow(WidgetTester tester, Layer row) async {
  await _drag(tester, _nameOf(tester, row), const Offset(26, 3));
}

/// Where the folder came in: the cut of the number its name says, made at
/// its cels' size and holding nothing but what was in it — so the page has
/// no canvas to size and no empty row to delete where a folder is opened.
void _onTheFoldersCut(EditorSessionManager s) {
  final cut = s.requireActiveCut;
  _must(cut.name == _cutNumber, 'the folder is cut $_cutNumber: ${cut.name}');
  _must(
    cut.canvasSize == const CanvasSize(width: 1920, height: 1080),
    'the cut is as large as its cels: ${cut.canvasSize}',
  );
  _must(
    !cut.layers.any(
      (layer) =>
          layer.kind == LayerKind.animation && layer.timeline.isEmpty,
    ),
    'no row of the cut is empty',
  );
}

/// The layout folder in its cut and the ball on [_hold]s — the correction
/// page's first steps, and what the key page starts from.
Future<void> _layoutInTheCut(
  WidgetTester tester, {
  bool shots = false,
}) async {
  final s = sessionOf(tester);
  await openFolder(tester, await _writeLayout(tester));
  if (shots) {
    await _windowShot(tester, 'import-folder');
  }
  await _import(tester);
  _onTheFoldersCut(s);
  await fitCanvas(tester);

  final ball = _row(s, 'A');
  _must(ball.mark.process == LayerProcess.layout, 'A is read as layout');
  s.selectLayer(ball.id);
  s.selectFrameIndex(0);
  await settleReal(tester, 4);
  await _wholeRow(tester);
  await _press(tester, 'set-comma-$_hold-button');
  final blocks = _blocks(_row(s, 'A'));
  _must(
    blocks.length == _ball.length &&
        blocks.keys.every((at) => at % _hold == 0) &&
        blocks.containsKey((_ball.length - 1) * _hold),
    'every block of A is $_hold frames: $blocks',
  );
  await _benchHeld(tester);
  await barToItsStart(tester);
}

/// B's two drawings held half the cut each, by a drag of their blocks'
/// ends: they came in a frame long.
Future<void> _benchHeld(WidgetTester tester) async {
  final s = sessionOf(tester);
  final cell = _cellWidth(tester, _row(s, 'A'));
  final bench = _row(s, 'B').id;
  for (final block in [0, 1]) {
    await _drag(
      tester,
      timelineRowChromeCenter(
        tester,
        '$bench',
        'block-edge-grip-end-$bench-$block',
      ),
      Offset(cell * (_benchHold - 1), 0),
    );
  }
  final held = [
    for (final block in _row(s, 'B').timeline.entries)
      (block.key, block.value.length),
  ];
  _must(
    '$held' == '${[(0, _benchHold), (_benchHold, _benchHold)]}',
    'each drawing of B is $_benchHold frames: $held',
  );
}

/// [row] seen through: its opacity bar dragged down to about a third.
Future<void> _fade(WidgetTester tester, LayerId row) async {
  final bar = tester.getRect(find.named('timeline-layer-opacity-$row'));
  await _drag(
    tester,
    bar.centerRight - const Offset(3, 0),
    Offset(-bar.width * 0.62, 0),
  );
  final opacity = sessionOf(tester).requireActiveCut.layers
      .singleWhere((layer) => layer.id == row)
      .opacity;
  _must(opacity > 0.2 && opacity < 0.5, 'the row is seen through: $opacity');
}

/// [row]'s colour label picked from its chip.
Future<void> _label(WidgetTester tester, LayerId row, LayerMark mark) async {
  await tester.tap(find.named('timeline-layer-mark-$row'));
  await settleReal(tester, 4);
  await tester.tap(byKey('layer-mark-stage-${mark.process!.jsonValue}'));
  await settleReal(tester, 4);
  await tester.tap(byKey('layer-mark-option-${mark.keySlug}'));
  await settleReal(tester, 4);
}

/// The export window on its Cels tab, listing what wears [mark] and showing
/// the first cel of it — the cut's timesheet left out unless
/// [withTheSheet]. Answers the cels' files.
Future<List<String>> _exportOf(
  WidgetTester tester,
  LayerMark mark, {
  bool withTheSheet = true,
}) async {
  await tester.tap(byKey('top-strip-project-button'));
  await settleReal(tester, 4);
  await tester.tap(byKey('menu-file-export'));
  await settleReal(tester, 10);
  await tester.tap(byKey('export-tab-cels'));
  await settleReal(tester, 10);
  await tester.tap(byKey('export-cels-label-picker'));
  await settleReal(tester, 4);
  await tester.tap(byKey('layer-mark-stage-${mark.process!.jsonValue}'));
  await settleReal(tester, 4);
  await tester.tap(byKey('layer-mark-option-${mark.keySlug}'));
  await settleReal(tester, 10);
  Finder written({required bool documents}) => find.byWidgetPredicate(
    (widget) =>
        widget is ExportCelBlock &&
        widget.sheet.written &&
        widget.rowId.startsWith('document-') == documents,
  );
  bool theSheetGoes() => written(documents: true).evaluate().isNotEmpty;
  // Pressed where it stands otherwise: the window remembers the last pick.
  if (theSheetGoes() != withTheSheet) {
    await tester.tap(
      byKey('export-cels-kind-${ExportCelKind.timesheet.jsonValue}'),
    );
    await settleReal(tester, 10);
  }
  _must(
    theSheetGoes() == withTheSheet,
    'the timesheet goes out only where it is asked for',
  );
  final cels = written(documents: false);
  final named = [
    for (final block in tester.widgetList<ExportCelBlock>(cels))
      block.sheet.fileName,
  ];
  await tester.tap(cels.first);
  await settleReal(tester, 10);
  return named;
}

/// The pen in [ink], drawing a ball of [radius] (of the paper's width) at
/// [at] on the frame [frame] of the row stood on.
Future<void> _drawBall(
  WidgetTester tester,
  int frame,
  Offset at,
  double radius,
  Color ink,
) async {
  final brush = tester
      .widget<EditorWorkspace>(find.byType(EditorWorkspace))
      .brushTool!;
  brush.value = brush.value.copyWith(color: ink.toARGB32(), size: 8);
  sessionOf(tester).selectFrameIndex(frame);
  await settleReal(tester, 4);
  await penStroke(tester, ellipse(at, radius, radius * 16 / 9));
  await settleReal(tester, 4);
}

/// The correction page: the folder in, timed, corrected on an attach layer
/// and sent back.
Future<void> correctionShots(WidgetTester tester) async {
  final s = sessionOf(tester);
  await _layoutInTheCut(tester, shots: true);
  s.selectFrameIndex(0);
  await settleReal(tester, 4);
  await shot(tester, 'material-timed', rect: timelineRows(tester), ratio: 2);

  const mark = _directionMark;
  await _syncedAbove(tester, _row(s, 'A').id, mark);
  for (final number in _corrected) {
    await _drawBall(
      tester,
      (number - 1) * _hold,
      _ball[number - 1] - const Offset(0, 0.07),
      0.058,
      _correctionInk,
    );
  }
  await barToItsStart(tester);
  s.selectFrameIndex((_corrected.first - 1) * _hold);
  await settleReal(tester);
  await shot(tester, 'correction-drawn');

  final named = await _exportOf(tester, mark, withTheSheet: false);
  _must(
    named.join(' ') ==
        [for (final number in _corrected) 'A$number.png'].join(' '),
    'the corrections alone go out: $named',
  );
  await _windowShot(tester, 'export-correction');
  await _closeTheExport(tester);
}

const _directionMark = LayerMark(
  process: LayerProcess.layout,
  revise: LayerRevise.direction,
);

/// A synced attach layer made over [row] and labelled [mark], stood on.
Future<LayerId> _syncedAbove(
  WidgetTester tester,
  LayerId row,
  LayerMark mark,
) async {
  final s = sessionOf(tester);
  s.selectLayer(row);
  await settleReal(tester, 4);
  await _press(tester, 'timeline-toolbar-add-layer-button');
  await tester.tap(byKey('add-layer-attach-above'));
  await settleReal(tester, 4);
  final made = s.activeLayer!;
  _must(
    made.attachedToLayerId != null &&
        made.attachedMode == AttachedMode.synced,
    'a synced attach layer stands over the row',
  );
  await _label(tester, made.id, mark);
  s.selectLayer(made.id);
  await settleReal(tester, 4);
  return made.id;
}

Future<void> _closeTheExport(WidgetTester tester) async {
  await tester.tap(byKey('app-window-close'));
  for (var i = 0; i < 20 && find.byType(AppWindow).evaluate().isNotEmpty; i++) {
    await settleReal(tester, 4);
  }
  _must(find.byType(AppWindow).evaluate().isEmpty, 'the export window shuts');
}

/// The middle of frame [frame]'s cell on [row].
Offset _cellOf(WidgetTester tester, LayerId row, double cell, num frame) {
  final cells = tester.getRect(byHandle('timeline-row-$row-cells').first);
  return Offset(cells.left + cell * (frame + 0.5), cells.center.dy);
}

/// The key page: the corrections received, laid on the drawings they
/// correct and let go on their layer, and a key drawn over them.
Future<void> keyShots(WidgetTester tester) async {
  final s = sessionOf(tester);
  await _layoutInTheCut(tester);
  await _openFiles(tester, await _writeCorrections(tester));
  await _windowShot(tester, 'import-corrections');
  await _import(tester);

  Layer correction() => s.requireActiveCut.layers.singleWhere(
    (layer) => layer.mark.revise == LayerRevise.direction,
  );
  final came = correction().id;
  // A3e · A6e come in as a row called A that wears the director's label
  // (add558750 — the user 12-20: a row's name carries no Ae, its label tells
  // the correction): the layout's A is the one that corrects nothing.
  final base = s.requireActiveCut.layers.singleWhere(
    (layer) => layer.name == 'A' && layer.mark.revise == null,
  );
  final cell = _cellWidth(tester, base);
  final revised = await _syncedAbove(tester, base.id, _directionMark);

  // Each picture to the number it corrects: a drag inside its one cell,
  // farther than a tap may travel, selects it (F-468), and the block let go
  // on the layer's block hands it the picture — the layer's blocks are A's,
  // and stay.
  await tester.tapAt(_cellOf(tester, came, cell, _corrected.length + 2));
  await settleReal(tester, 4);
  for (final (index, number) in _corrected.indexed) {
    final block = _cellOf(tester, came, cell, index);
    await _drag(
      tester,
      block - Offset(cell * 0.3, 10),
      Offset(cell * 0.6, 20),
    );
    await _drag(
      tester,
      block,
      _cellOf(tester, revised, cell, (number - 1) * _hold + 1) - block,
    );
  }
  // The row they came in, with nothing left on it.
  await _selectRow(
    tester,
    s.requireActiveCut.layers.singleWhere((layer) => layer.id == came),
  );
  await withSharedPill(tester, () async {
    await _press(tester, 'shared-delete-button');
    await tester.tap(byKey('delete-layer-confirm-button'));
    await settleReal(tester, 4);
  });
  _must(
    s.requireActiveCut.layers.every((layer) => layer.id != came),
    'the row they came in is deleted',
  );
  final carried = await _exportOf(tester, _directionMark);
  _must(
    carried.join(' ') ==
        [for (final number in _corrected) 'A$number.png'].join(' '),
    'each correction stands on its drawing: $carried',
  );
  await _closeTheExport(tester);
  s.selectLayer(revised);
  await barToItsStart(tester);
  s.selectFrameIndex((_corrected.first - 1) * _hold);
  await settleReal(tester, 4);
  await shot(
    tester,
    'corrections-attached',
    rect: timelineRows(tester),
    ratio: 2,
  );

  const mark = LayerMark(process: LayerProcess.key);
  final key = await _syncedAbove(tester, revised, mark);
  for (final row in [base.id, revised]) {
    await _fade(tester, row);
  }

  // The keys through them, the layer's own blocks A's: a drawing needs no
  // block made and no name given — its number is A's.
  s.selectLayer(key);
  for (final number in _keyed) {
    await _drawBall(
      tester,
      (number - 1) * _hold,
      _ball[number - 1] -
          (_corrected.contains(number) ? const Offset(0, 0.07) : Offset.zero),
      0.056,
      const Color(0xFF1B1B1B),
    );
  }
  s.selectFrameIndex((_corrected.first - 1) * _hold);
  await barToItsStart(tester);
  await settleReal(tester);
  await shot(tester, 'key-drawn');

  final named = await _exportOf(tester, mark);
  _must(
    named.join(' ') == [for (final number in _keyed) 'A$number.png'].join(' '),
    'the keys go out under A\'s numbers: $named',
  );
  await _windowShot(tester, 'export-key');
  await _closeTheExport(tester);
}

/// What the cut's digital timesheet says: how long each drawing is held, the
/// ball's second landing as a sound that says who and what - at the cut's
/// first frame its name would lie over its line -, and a PAN over the cut.
const _sheetHolds = {
  'A': [4, 2, 2, 4, 4, 2, 2, 4],
  'B': [12, 12],
};
const _bounces = [12];
const _panTo = 1100.0;

Cut _cutOfTheSheet(Words words) {
  Layer cels(String name, List<int> holds) {
    var at = 0;
    return Layer(
      id: LayerId('sheet-$name'),
      name: name,
      mark: const LayerMark(process: LayerProcess.key),
      frames: [
        for (var i = 1; i <= holds.length; i++)
          Frame(id: FrameId('$name-$i'), duration: 1, name: '$i'),
      ],
      timeline: {
        for (final (i, held) in holds.indexed)
          (at += held) - held: TimelineExposure.drawing(
            FrameId('$name-${i + 1}'),
            length: held,
          ),
      },
    );
  }

  const cutId = CutId('sheet');
  return Cut(
    id: cutId,
    name: _cutNumber,
    duration: 24,
    canvasSize: const CanvasSize(width: 1920, height: 1080),
    layers: [
      for (final MapEntry(key: name, value: holds) in _sheetHolds.entries)
        cels(name, holds),
      Layer(
        id: const LayerId('sheet-se'),
        name: 'S1',
        kind: LayerKind.se,
        frames: [
          Frame(
            id: const FrameId('bounce'),
            duration: 1,
            name: words.line,
            seName: words.speaker,
          ),
        ],
        timeline: {
          for (final at in _bounces)
            at: const TimelineExposure.drawing(FrameId('bounce'), length: 6),
        },
      ),
      createCameraLayer(cutId: cutId),
    ],
    camera: CutCamera(
      keyframes: {
        0: CameraPose(center: CanvasPoint(x: 960, y: 540)),
        23: CameraPose(center: CanvasPoint(x: _panTo, y: 540)),
      },
    ),
  );
}

/// The cut folder with its digital timesheet in it, opened whole: the rows
/// stand as the sheet says with nothing timed by hand.
Future<void> sheetShots(WidgetTester tester, AppLanguage language) async {
  final words = wordsFor(language);
  final s = sessionOf(tester);
  final folder = await _writeLayout(tester);
  final cut = _cutOfTheSheet(words);
  File('$folder/012.xdts').writeAsStringSync(
    buildXdtsContent(
      cut: cut,
      half: XdtsSheetHalf.genga,
      cutLabel: cut.name,
      unnamedMark: InbetweenMark.two,
      instructionDefById: CameraInstructionSet.standard.defById,
    ),
  );
  await openFolder(tester, folder);
  await _windowShot(tester, 'import-sheet');
  await _import(tester);

  _onTheFoldersCut(s);
  final now = s.requireActiveCut;
  _must(now.duration == 24, 'the cut is as long as the sheet: ${now.duration}');
  for (final MapEntry(key: row, value: holds) in _sheetHolds.entries) {
    var at = 0;
    final says = [
      for (final (i, held) in holds.indexed)
        '${(at += held) - held}+$held ${i + 1}',
    ].join(' · ');
    final rows = now.layers.where(
      (layer) => layer.name == row && layer.timeline.isNotEmpty,
    );
    _must(rows.length == 1, 'one row $row is timed: ${rows.length}');
    final names = {
      for (final frame in rows.single.frames) frame.id: frame.name,
    };
    final held = [
      for (final MapEntry(key: start, value: block)
          in rows.single.timeline.entries)
        if (!block.ghost) '$start+${block.length} ${names[block.frameId]}',
    ].join(' · ');
    _must(held == says, '$row stands as the sheet says: $held, not $says');
    for (final frame in rows.single.frames) {
      _must(
        s.layerStack.celHoldsAPicture(now, rows.single.id, frame.id),
        '$row${frame.name} wears its picture',
      );
    }
  }
  final seen = [
    for (final frame in [0, 23])
      resolveCameraPoseAt(
        camera: now.camera,
        canvasSize: now.canvasSize,
        frameIndex: frame,
      ).center.x.round(),
  ];
  _must(
    '$seen' == '${[960, _panTo.round()]}',
    'the camera moves as the sheet says: $seen',
  );
  // A track's sounds stand on the film's own frames: the cut's are counted
  // from where it starts on it.
  final starts = s.activeCutGlobalStartFrame;
  final sounds = [
    for (final track in s.repository.requireProject().tracks)
      for (final row in track.seLayers)
        for (final at in row.timeline.keys) at - starts,
  ];
  _must('$sounds' == '$_bounces', 'the sounds stand on their frames: $sounds');
  final said = {
    for (final track in s.repository.requireProject().tracks)
      for (final row in track.seLayers)
        for (final block in row.timeline.values)
          if (row.frames.where((frame) => frame.id == block.frameId).firstOrNull
              case final frame?)
            (frame.seName, frame.name),
  };
  _must(
    '$said' == '{(${words.speaker}, ${words.line})}',
    'the sounds say who and what the sheet says: $said',
  );
  await barToItsStart(tester);
  s.selectFrameIndex(0);
  await settleReal(tester);
  await shot(tester, 'sheet-timed', rect: timelineRows(tester), ratio: 2);
}

/// How wide a frame's cell stands: [row]'s second block end to its first's,
/// over the frames between them.
double _cellWidth(WidgetTester tester, Layer row) {
  double endOf(int block) => timelineRowChromeCenter(
    tester,
    '${row.id}',
    'block-edge-grip-end-${row.id}-$block',
  ).dx;
  return (endOf(1) - endOf(0)) / _hold;
}

/// The pages' scenes in [language], each on an app of its own.
void guideMaterialShots(AppLanguage language) {
  for (final (name, scene) in [
    ('the corrections at work', correctionShots),
    ('the keys at work', keyShots),
    ('the sheet at work', (tester) => sheetShots(tester, language)),
  ]) {
    pictureScene(
      '$name, ${language.name}',
      (tester) async {
        outDir = '$outRoot/${language.name}/img';
        Directory(outDir).createSync(recursive: true);
        await pumpApp(tester, createDefaultProject(), language);
        await scene(tester);
      },
    );
  }
}
