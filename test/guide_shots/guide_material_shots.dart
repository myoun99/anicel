// The pictures of the guide's correction and key animation pages
// (`workflow-correction` · `workflow-key`): a cut folder received, brought
// in, timed, corrected and sent back; then the corrections received, laid
// over the layout and the keys drawn — each page walked in its own order
// with the buttons its steps name (guide_workflow_steps.dart).
//
// 🗣️유저 2026-12-20 (the-guide-shows-a-director-how-material-comes-in):
// 「연출같은 입장에서 소재를 불러오는 순서를 알기쉽게 페이지에 정리 … 폴더열기로
// 컷폴더 열어서 불러오거나, 파일로 여러파일 열어서 불러오거나」, and the key
// page 「LO인 상태의 프로젝트에 수정작업의 그림을 타임라인에 불러와서 배치.
// 어태치레이어같은거 활용하면서」.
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
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/layer_mark.dart';
import 'package:anicel/src/models/layer_process.dart';
import 'package:anicel/src/services/persistence/folder_grant.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/export/export_cels_board.dart'
    show ExportCelBlock;
import 'package:anicel/src/ui/widgets/app_window.dart' show AppWindow;

import '../helpers/home_page_probes.dart' show tapToolbarButton;
import '../helpers/named_finders.dart';
import '../helpers/wait_window.dart';
import '../ui/timeline/timeline_row_chrome_probe.dart';
import 'guide_shots.dart';

/// The cut folders as a studio names them: title, episode, cut, stage —
/// the layout, and the director's corrections of it. The stage is read off
/// the name (`labelOfPickedPicture`).
const _layoutFolder = 'anc_01_012_lo';
const _correctionFolder = 'anc_01_012_le';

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

/// A bench at the right of the field.
void _bench(Canvas canvas, Size size) {
  final left = size.width * 0.74;
  final top = size.height * 0.7;
  final ink = _line(_layoutInk);
  canvas.drawRect(Rect.fromLTWH(left, top, 340, 34), ink);
  for (final leg in [left + 40, left + 300]) {
    canvas.drawLine(Offset(leg, top + 34), Offset(leg, top + 150), ink);
  }
}

/// The layout's cut folder: the ball's drawings A1–A8, the bench B1 and
/// the background.
Future<String> _writeLayout(WidgetTester tester) async {
  for (final (index, at) in _ball.indexed) {
    await _picture(
      tester,
      _layoutFolder,
      'A${index + 1}',
      _ballAt(at, _layoutInk),
    );
  }
  await _picture(tester, _layoutFolder, 'B1', _bench);
  final field = await writeBackground(tester, 'field');
  File(field).renameSync('${scratch.path}/$_layoutFolder/_BG.png');
  return '${scratch.path}/$_layoutFolder';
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

/// The cut's canvas made the material's size, by its own window — while the
/// paper is still white, so the pen finds it.
Future<void> _sizeTheCut(WidgetTester tester) async {
  await tapToolbarButton(
    tester,
    const ValueKey<String>('resize-cut-canvas-button'),
  );
  await settleReal(tester, 4);
  await tester.tap(byKey('canvas-size-presets'));
  await settleReal(tester, 4);
  await tester.tap(byKey('canvas-size-preset-1920x1080'));
  await settleReal(tester, 4);
  await tester.tap(byKey('canvas-size-confirm-button'));
  await settleReal(tester);
  await fitCanvas(tester);
}

/// The project menu's 「폴더 열기」, the system's window answered with
/// [folder] — the import window stands after it.
Future<void> _openFolder(WidgetTester tester, String folder) async {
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

/// The layout folder in the cut, its empty first row gone and the ball on
/// [_hold]s — the correction page's first steps, and what the key page
/// starts from.
Future<void> _layoutInTheCut(
  WidgetTester tester, {
  bool shots = false,
}) async {
  final s = sessionOf(tester);
  final folder = await _writeLayout(tester);
  await _sizeTheCut(tester);
  await _openFolder(tester, folder);
  if (shots) {
    await _windowShot(tester, 'import-folder');
  }
  await _import(tester);

  final empty = s.requireActiveCut.layers.singleWhere(
    (layer) => layer.kind == LayerKind.animation && layer.timeline.isEmpty,
  );
  await _selectRow(tester, empty);
  await _press(tester, 'shared-delete-button');
  await tester.tap(byKey('delete-layer-confirm-button'));
  await settleReal(tester, 4);
  _must(
    s.requireActiveCut.layers.every((layer) => layer.id != empty.id),
    'the empty row is deleted',
  );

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
  await barToItsStart(tester);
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
/// the first cel of it.
Future<void> _exportOf(WidgetTester tester, LayerMark mark) async {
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
  await tester.tap(
    find
        .byWidgetPredicate(
          (widget) =>
              widget is ExportCelBlock &&
              widget.sheet.written &&
              !widget.rowId.startsWith('document-'),
        )
        .first,
  );
  await settleReal(tester, 10);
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

  s.selectLayer(_row(s, 'A').id);
  await settleReal(tester, 4);
  await _press(tester, 'timeline-toolbar-add-layer-menu');
  await tester.tap(byKey('add-layer-attach-above'));
  await settleReal(tester, 4);
  const mark = LayerMark(
    process: LayerProcess.layout,
    revise: LayerRevise.direction,
  );
  final correction = s.activeLayer!;
  await _label(tester, correction.id, mark);
  s.selectLayer(correction.id);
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

  await _exportOf(tester, mark);
  await _windowShot(tester, 'export-correction');
  await closeWindow(tester);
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
  // Let go ON the base's row — its middle, where a drop attaches.
  await _selectRow(tester, correction());
  final from = _nameOf(tester, correction());
  final base = _row(s, 'A');
  await _drag(
    tester,
    from,
    Offset(
      8,
      tester
              .getCenter(byHandle('timeline-layer-row-${base.id}').first)
              .dy -
          from.dy,
    ),
  );
  _must(
    correction().attachedToLayerId == base.id,
    'the corrections ride A',
  );

  // Each block to the number it corrects, the last first: a drag over it
  // selects it, and a drag on what is selected moves it. The whole row's
  // selection let go before — with it standing, every block goes along.
  s.selectLayer(correction().id);
  s.selectFrameIndex(0);
  await settleReal(tester, 4);
  await _wholeRow(tester);
  await _press(tester, 'set-comma-$_hold-button');
  final cells = tester.getRect(
    byHandle('timeline-row-${correction().id}-cells').first,
  );
  final cell = _cellWidth(tester, base);
  Offset cellAt(double frame) =>
      Offset(cells.left + cell * (frame + 0.5), cells.center.dy);
  await tester.tapAt(cellAt(_corrected.length * _hold + 1));
  await settleReal(tester, 4);
  for (final (index, number) in _corrected.indexed.toList().reversed) {
    final start = index * _hold;
    await _drag(tester, cellAt(start + 0.0), Offset(cell * (_hold - 1), 0));
    await _drag(
      tester,
      cellAt(start + 1.0),
      Offset(cell * ((number - 1) * _hold - start), 0),
    );
  }
  _must(
    [
      for (final number in _corrected) (number - 1) * _hold,
    ].every(_blocks(correction()).containsKey),
    'each correction stands on its drawing: ${_blocks(correction())}',
  );
  await barToItsStart(tester);
  s.selectFrameIndex((_corrected.first - 1) * _hold);
  await settleReal(tester, 4);
  await shot(
    tester,
    'corrections-attached',
    rect: timelineRows(tester),
    ratio: 2,
  );

  s.selectLayer(base.id);
  await settleReal(tester, 4);
  await _press(tester, 'timeline-toolbar-add-layer-button');
  const mark = LayerMark(process: LayerProcess.key);
  final key = s.activeLayer!;
  await _label(tester, key.id, mark);
  // The keys' row goes by the cel's name — its files are named after it —
  // and the sheet keeps that row alone.
  await _selectRow(tester, key);
  await _press(tester, 'shared-edit-button');
  await tester.enterText(byKey('rename-layer-text-field'), base.name);
  await tester.tap(byKey('rename-layer-ok-button'));
  await settleReal(tester, 4);
  await tester.tap(find.named('timeline-layer-timesheet-${base.id}'));
  await settleReal(tester, 4);
  _must(
    [
      for (final layer in s.requireActiveCut.layers)
        if (layer.name == base.name && layer.onTimesheet) layer.id,
    ].join() == '${key.id}',
    'the sheet has the keys for ${base.name}, not the layout',
  );

  for (final row in [base.id, correction().id]) {
    await _fade(tester, row);
  }

  s.selectLayer(key.id);
  for (final (index, at) in [
    _ball.first,
    _ball[_corrected.first - 1] - const Offset(0, 0.07),
  ].indexed) {
    final frame = index * (_corrected.first - 1) * _hold;
    if (index > 0) {
      s.selectFrameIndex(frame);
      await settleReal(tester, 4);
      await _press(tester, 'new-frame-button');
    }
    await _drawBall(tester, frame, at, 0.056, const Color(0xFF1B1B1B));
  }
  // Named before they go out: a drawing with no name is the in-between
  // mark, and writes no file (`_fileCelName`).
  await _wholeRow(tester);
  await _press(tester, 'shared-auto-name-button');
  await tester.tap(byKey('auto-name-apply-button'));
  await settleReal(tester, 4);
  final keyed = s.requireActiveCut.layers.singleWhere(
    (layer) => layer.id == key.id,
  );
  _must(
    keyed.frames.every((frame) => frame.name?.isNotEmpty ?? false),
    'the keys are named',
  );
  s.selectFrameIndex((_corrected.first - 1) * _hold);
  await barToItsStart(tester);
  await settleReal(tester);
  await shot(tester, 'key-drawn');

  await _exportOf(tester, mark);
  await _windowShot(tester, 'export-key');
  await closeWindow(tester);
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

/// The two pages' scenes in [language], each on an app of its own.
void guideMaterialShots(AppLanguage language) {
  for (final (name, scene) in [
    ('the corrections at work', correctionShots),
    ('the keys at work', keyShots),
  ]) {
    testWidgets(
      '$name, ${language.name}',
      (tester) async {
        outDir = '$outRoot/${language.name}/img';
        Directory(outDir).createSync(recursive: true);
        await pumpApp(tester, createDefaultProject(), language);
        await scene(tester);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.windows),
    );
  }
}
