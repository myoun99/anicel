// Screenshots for the stores (Microsoft Store, Google Play, the App Store),
// drawn by the app's own widgets as the guide's are ([guide_shots.dart]) —
// but of real work: the user's own あるふぁYOU cuts, opened as a person
// opens them (a .tvpp dropped on the window).
//
//   STORE_IN=<folder of the cuts' .tvpp> STORE_OUT=<folder> \
//   STORE_DEVICES=desktop,mac,ipad,tablet,iphone,phone \
//     flutter test --run-skipped -j 1 test/store_shots
//
// writes `<device>/<lang>/<scene>.png` under STORE_OUT (default
// `build/store`) for each screen [storeDevices] names (the desktop alone
// where STORE_DEVICES names none); STORE_SCENES=<scene>,… shoots those only.
//
// 🗣️store-screenshots-from-alphayou (유저 2026-12-01): 「이 스샷은
// 그럴듯한거 써야하니까 앞으로는 개인제작한 あるふぁYOU 데이터 쓰도록.
// 알아서 적절한거 tvpp파일 열어서」 · 「타임라인을 쓸데없이 화면 길게
// 안쓰고 필요한만큼만 패널길이 쓴다던가」 · 「알파유에서는 얼굴
// 나왔다던가 아무튼 쓸만한거 알아서 선정해줘」. The cuts are the user's
// and stay outside the repository: STORE_IN is a folder of copies, named
// as [storeScenes] asks for them. Under the user's
// `あるふぁYOU_MV/` (2026-12-01):
//   AHY_MV_03.tvpp     02_メインプロダクション/00_素材/3/00_作業ファイル/3_s.tvpp
//   AHY_MV_12.tvpp     02_メインプロダクション/00_素材/12/00_作業ファイル/12_s.tvpp
//   AHY_MV_13.tvpp     02_メインプロダクション/00_素材/13/00_作業ファイル/13_s.tvpp
//   AHY_MV_22.tvpp     02_メインプロダクション/00_素材/22/00_作業ファイル/AHY_MV_22.tvpp
//   AHY_MV_23.tvpp     02_メインプロダクション/00_素材/23/00_作業ファイル/AHY_MV_23.tvpp
//   AHY_MV_30.tvpp     02_メインプロダクション/00_素材/30/00_作業ファイル/AHY_MV_30.tvpp
//   AHY_MV_12_BG.psd   02_メインプロダクション/00_素材/12/06_BG上がり（.psd）/12_BG.psd
//   AHY_PV.tvpp        02_メインプロダクション/00_素材/PV/AHY_PV.tvpp
//   AHY_MV_56.tvpp     00_user（各自自由使用可能）/パク/AHY_MV_56.tvpp
//
// 🗣️유저 2026-12-03: the scenes go by process — 「순서 좀 제대로
// 할수없나? 공정별로 확실하게?」: the app as a whole, the conte, the
// animation (「원화/동화/시아게 … 하나로 합침」), many cuts in one project,
// the camera, then the exports, the viewer and the pool. 「아래의
// 타임라인이나 콘티패널은 좌우 끝까지」 · 「왼쪽이 비어있으니 툴설정패널
// 열어두도록」 · 「오른쪽에 타임시트만 있는 스샷같은건 타임시트를 좀 더
// 키우던가」. And the song's name stays off every picture: 「알파유는
// 원곡이 존재하거든? … 이름안나오게」 — the files go to the app named
// without it ([shownName]) and the paper's title is emptied
// ([blankTheTitle]).
import 'dart:io';

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/app_language.dart';
import 'package:anicel/src/models/app_ui_scale.dart';
import 'package:anicel/src/models/attached_layer_mount.dart';
import 'package:anicel/src/models/attached_placement.dart';
import 'package:anicel/src/models/camera_path_settings.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_camera.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/export_format_selection.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/layer_mark.dart';
import 'package:anicel/src/models/layer_process.dart';
import 'package:anicel/src/models/layer_section_defaults.dart';
import 'package:anicel/src/models/property_track.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/models/transform_track.dart';
import 'package:anicel/src/services/canvas_selection_region.dart';
import 'package:anicel/src/services/canvas_selection_shape.dart';
import 'package:anicel/src/services/cel_pixel_overwrite.dart'
    show CelPixelVerb;
import 'package:anicel/src/services/editing/default_cut_helpers.dart';
import 'package:anicel/src/services/import/import_layer_spot.dart'
    show SeCellSpot;
import 'package:anicel/src/ui/brush/brush_canvas_panel.dart'
    show CanvasViewportVerticalScrollbar;
import 'package:anicel/src/ui/brush/sheet_canvas_panel.dart';
import 'package:anicel/src/ui/dialogs/app_progress_dialog.dart';
import 'package:anicel/src/ui/menu/editor_top_strip.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/export/export_preview_panel.dart'
    show ExportPreviewPanel;
import 'package:anicel/src/ui/open_projects.dart';
import 'package:anicel/src/ui/text/se_name_tag_paint.dart'
    show seNameTagExtent;
import 'package:anicel/src/ui/timesheet/timesheet_document_painter.dart'
    show TimesheetDocumentLayout;

import '../guide_shots/guide_shots.dart';
import '../helpers/app_faces.dart';
import '../helpers/export_format_pick.dart';
import '../helpers/export_preview_probe.dart';
import '../helpers/name_tags_laid.dart';
import '../helpers/named_finders.dart';
import '../helpers/os_file_drop.dart';
import '../helpers/panel_finders.dart';
import '../helpers/rail_group_button.dart';
import '../helpers/scaled_test_binding.dart';
import '../helpers/settle_async.dart';
import 'cut_sheets.dart';

final storeIn = Platform.environment['STORE_IN'] ?? '';
final storeOut = Platform.environment['STORE_OUT'] ?? 'build/store';

/// The open projects' tabs.
OpenProjects tabsOf(WidgetTester tester) =>
    tester.widget<EditorTopStrip>(find.byType(EditorTopStrip)).projects;

/// [file] as the app is given it: without the song's name, which is
/// another work's — AHY_MV_03.tvpp opens as MV_03.tvpp, the song as
/// MV.mp3. 🗣️유저 2026-12-03: 「알파유는 원곡이 존재하거든? 개인제작은 그
/// 원곡을 그냥 2차창작으로 만든 뮤비인데, 이 곡의 이름을 앱 설명에서
/// 써도 되는지는 확인해봐야해 … 이름안나오게」.
String shownName(String file) =>
    file.replaceFirst(RegExp('^AHY_'), '').replaceFirst('あるふぁYOU', 'MV');

/// [file] (a .tvpp under [storeIn]) dropped on the window and opened in a
/// tab of its own, the one on screen — dropped as [named] where given, the
/// name its project then goes by.
Future<void> dropInATab(
  WidgetTester tester,
  String file, {
  String? named,
}) async {
  final projects = tabsOf(tester);
  final tabs = projects.sessions.length + 1;
  final copy =
      '${scratch.path}${Platform.pathSeparator}${shownName(named ?? file)}';
  File('$storeIn${Platform.pathSeparator}$file').copySync(copy);
  await osDrop(
    tester,
    [copy],
    at: tester.getCenter(find.byType(EditorWorkspace)),
  );
  expect(
    await settleAsync(
      tester,
      () => projects.sessions.length == tabs &&
          find.byType(AppProgressDialog).evaluate().isEmpty,
      beat: const Duration(milliseconds: 1),
      step: const Duration(milliseconds: 50),
    ),
    isTrue,
    reason: '$file opened',
  );
  await settleReal(tester, 20);
}

/// The tab at [index] closed — once the open before it has let go of the
/// window: a large file's open is still settling when its tab comes up.
/// A cut file opened is a project not yet saved: its ✕ asks, and is told
/// to close it unsaved.
Future<void> closeTab(WidgetTester tester, int index) async {
  final projects = tabsOf(tester);
  final tabs = projects.sessions.length - 1;
  final close = 'project-tab-close-$index';
  for (var tries = 0; projects.sessions.length > tabs && tries < 20; tries++) {
    if (byKey('system-exit-close').evaluate().isNotEmpty) {
      await tester.tap(byKey('system-exit-close'));
    } else if (byKey(close).evaluate().isNotEmpty) {
      await tester.tap(byKey(close));
    }
    await settleReal(tester, 10);
  }
  expect(projects.sessions, hasLength(tabs), reason: 'tab $index closed');
}

/// The cut [file] holds: its number in the MV (AHY_MV_03 → 3)
/// — none for a file of many cuts (AHY_PV), whose clips are named for them.
String? cutNumberOf(String file) {
  final number = RegExp(r'_(\d+)\.tvpp$').firstMatch(file);
  return number == null ? null : '${int.parse(number.group(1)!)}';
}

/// The cut [cutId] named for the cut [file] holds, as its maker numbers it —
/// a .tvpp's clip is named for its template (A1) as often as for its cut.
Future<void> nameCut(WidgetTester tester, CutId cutId, String file) async {
  sessionOf(tester).cutVerbs.renameCut(cutId, cutNumberOf(file)!);
  await settleReal(tester, 4);
}

/// [file] opened as the project the shot is of — as [named] where given —
/// the blank project the app starts with closed behind it.
Future<void> openCut(
  WidgetTester tester,
  String file, {
  String? named,
}) async {
  await dropInATab(tester, file, named: named);
  await closeTab(tester, 0);
  final cuts = sessionOf(tester).repository.requireProject().tracks.first.cuts;
  if (cutNumberOf(file) != null) {
    await nameCut(tester, cuts.single.id, file);
    return;
  }
  // A file of many cuts numbers them in their order: the PV's clips were
  // named (1)_3, 2, 1_(3), 4 — 「콘티용지패널에 컷1이 (1) 3 이런식으로
  // 되있다거나. 이거 1로 변경한다던가」 (유저 2026-12-01).
  for (final (i, cut) in cuts.indexed) {
    sessionOf(tester).cutVerbs.renameCut(cut.id, '${i + 1}');
  }
  await settleReal(tester, 4);
}

/// The cut of [file] brought into the project on screen as a person
/// brings one: the file opened in a tab of its own, its cut copied there
/// (the cut board crosses projects, I-150), put down in the project's
/// conte panel, and the file's tab closed — 「컷 파일들 콘티패널에 여러개
/// 임포트해서 불러와서 … 컷 여러개를 같은파일안에서 작업한다는걸
/// 보여주는 용도야」 (유저 2026-12-01).
Future<void> bringCut(WidgetTester tester, String file) async {
  await dropInATab(tester, file);
  final from = sessionOf(tester).cutClipboard;
  await from.takeAhead((_) {});
  from.copy();
  await tester.tap(byKey('project-tab-0'));
  await settleReal(tester, 10);
  final into = sessionOf(tester);
  List<Cut> cuts() => into.repository.requireProject().tracks.first.cuts;
  final before = {for (final cut in cuts()) cut.id};
  into.selectCut(cuts().last.id);
  await settleReal(tester, 4);
  if (into.cutClipboard.pasteMustHoldMedia) {
    await into.cutClipboard.holdWhatThePasteBrings();
  }
  into.cutClipboard.paste();
  await settleReal(tester, 20);
  final brought = cuts().singleWhere((cut) => !before.contains(cut.id));
  await nameCut(tester, brought.id, file);
  await closeTab(tester, 1);
}

/// The canvas fitted to its panel.
Future<void> fit(WidgetTester tester) async {
  await tester.tap(inMainCanvas(byKey('canvas-viewport-fit')));
  await settleReal(tester, 4);
}

/// The song's name emptied from the paper of the cut on screen, as a person
/// empties it: its place marqueed and 픽셀 비우기 pressed on each paper row
/// (TAP · FRAME) at each cel it holds, the row stood on before stood on
/// again. 🗣️유저 2026-12-03: 「se블록이나 캔버스의 용지에 알파유라고
/// 용지레이어에 써진거 지운다던가 알아서 해줘. 이름안나오게」. Both rows:
/// the name was on TAP in cut 56 (each row switched off in turn), and
/// which of the two another cut writes it on is not assumed.
///
/// The paper is 2340 wide and lies at the canvas's top right — cut 56's
/// 5370-wide pan as well as the 2340-wide cuts — and the name sits at
/// 438..707 × 230..277 of it, between 「Title」 (to 400) and 「C.」
/// (measured on the shots, 2026-12-03); the marquee stops at 281, above
/// cut 03's handwritten note (from 284).
Future<void> blankTheTitle(WidgetTester tester) async {
  final s = sessionOf(tester);
  final cut = s.activeCutOrNull!;
  final paperRows = [
    for (final row in cut.layers)
      if (_isPaper(row.name)) row,
  ];
  // Cut 03 keeps no paper row: its background was painted over the layout
  // paper, the title with it (its rows, 12-03: _BG · A1 · A · A_KAKI).
  final rows = paperRows.isNotEmpty
      ? paperRows
      : [
          for (final row in cut.layers)
            if (_isArt(row.name)) row,
        ];
  if (rows.isEmpty) {
    return;
  }
  final stood = s.activeLayerId;
  final paper = (cut.canvasSize.width - 2340).toDouble();
  final marquee = tester
      .widget<EditorWorkspace>(find.byType(EditorWorkspace))
      .canvasSelectionCommands!;
  var emptied = 0;
  for (final row in rows) {
    // A pixel verb acts on what you can see, and cuts 23, 30 and 56 keep
    // the paper switched off in their files, cut 03 its background —
    // [dress] switches both on.
    if (!row.isVisible) {
      s.layerSwitches.toggleLayerVisibility(row.id);
    }
    s.selectLayer(row.id);
    for (final MapEntry(key: at, value: exposure) in row.timeline.entries) {
      if (exposure.frameId == null) {
        continue;
      }
      s.selectFrameIndex(at);
      marquee.setRegion(
        CanvasSelectionRegion.shape(
          CanvasSelectionShape.rect(
            left: paper + 420,
            top: 215,
            right: paper + 740,
            bottom: 281,
          ),
        ),
      );
      await settleReal(tester, 4);
      final cels = s.pixelVerbs.pixelVerbCellKeys();
      if (cels.isNotEmpty) {
        s.pixelVerbs.pixelVerbStep(CelPixelVerb.clearPixels).step();
        emptied += cels.length;
      }
    }
  }
  marquee.setRegion(null);
  expect(emptied, isPositive, reason: 'a paper cel emptied of the name');
  if (stood != null) {
    s.selectLayer(stood);
  }
  await settleReal(tester, 10);
}

/// The bottom dock out to both of the window's side edges — its two side
/// grips are one number (아래 패널은 좌우 대칭), so the left one taken to
/// the window's edge takes both. 🗣️유저 2026-12-03: 「아래의 타임라인이나
/// 콘티패널은 좌우 끝까지 늘리도록」.
Future<void> dockEdgeToEdge(WidgetTester tester) async {
  final at = tester.getCenter(byKey('bottom-inset-left'));
  final gesture = await tester.startGesture(at, kind: PointerDeviceKind.mouse);
  for (var i = 1; i <= 10; i++) {
    await gesture.moveTo(Offset(at.dx * (1 - i / 10), at.dy));
    await tester.pump(const Duration(milliseconds: 16));
  }
  await gesture.up();
  await settleReal(tester, 4);
}

/// The tool settings open on the left, under the brush library — the side
/// the canvas leaves empty. 🗣️유저 2026-12-03: 「왼쪽이 비어있으니
/// 툴설정패널 열어두도록」.
Future<void> toolSettingsOpen(WidgetTester tester) async {
  if (byKey('rail-group-body-rail-L2').evaluate().isEmpty) {
    await tester.tap(byKey(railGroupButtonKey('rail-L2')));
    await settleReal(tester, 4);
  }
}

/// The bottom dock lowered until it is as tall as [rows] need.
Future<void> dockTo(WidgetTester tester, Rect rows) async {
  final spare = bottomDock(tester).bottom - rows.bottom - 24;
  if (spare > 0) {
    await dragGrip(tester, 'bottom', Offset(0, spare));
  }
}

// ─────────────────────────────── dressing

/// A cel row in TVPaint's naming: one capital, maybe primed (A, B', B‘).
final _celRow = RegExp("^[A-Z]['‘’]?\$");

/// A row that belongs to a cel row: its line, fill, shadow … (A_KAKI, A_F,
/// A_KAKI_F).
final _partRow = RegExp(
  "^([A-Z]['‘’]?)(?:_(?:KAKI|F|N|W|SAN|CTG|KUMI|3D))+\$",
  caseSensitive: false,
);

/// The label a row of the user's naming wears, a cel row and its parts
/// [stage]'s.
LayerMark? _labelOf(String name, LayerProcess stage) {
  final upper = name.toUpperCase();
  if (_celRow.hasMatch(name) || _partRow.hasMatch(name)) {
    return LayerMark(process: stage);
  }
  if (upper.startsWith('LO')) {
    return const LayerMark(process: LayerProcess.layout);
  }
  if (_isConte(name)) {
    return const LayerMark(process: LayerProcess.conte);
  }
  if (_isArt(name)) {
    return const LayerMark(process: LayerProcess.art);
  }
  if (upper == 'FRAME' || upper == 'TAP') {
    return const LayerMark.paper(LayerProcess.layout);
  }
  return null;
}

/// A background row: the art (BG, _BG, BG_KAKI, BOOK1 …).
bool _isArt(String name) {
  final upper = name.toUpperCase();
  return upper.startsWith('BG') ||
      upper.startsWith('_BG') ||
      upper.startsWith('BOOK');
}

/// A conte row: the storyboard drawn in the cut (CON, AHY_vCONTE …) — a
/// conte layer, which the conte sheet writes and the timesheet does not
/// (「애초에 콘티라고 써있는거보니 콘티용 레이어같은데 콘티레이어로
/// 변경한다던가」).
bool _isConte(String name) {
  final upper = name.toUpperCase();
  return upper.startsWith('CON') || upper.contains('CONTE');
}

/// The names of [layer]'s cels as the animator wrote them. The converter
/// tells a second instance of one name from the first as `1-1`, `1-2` …
/// (`tvp_import_planner.dart`, `_celNameFor`, board
/// tvpp-repeats-of-one-name-come-in-as-1-1); the sheet then shows them.
/// 🗣️유저 2026-12-01: 「일단 알파유는 변환기가 그렇게 만들어도 이름
/// 같은거로 하도록해줘」.
List<Frame> _namesAsWritten(Layer layer) {
  final names = {for (final frame in layer.frames) frame.name};
  return [
    for (final frame in layer.frames)
      switch (_splitName.firstMatch(frame.name ?? '')?.group(1)) {
        final written? when names.contains(written) =>
          frame.copyWith(name: written),
        _ => frame,
      },
  ];
}

/// A name the converter split off another (`1-1` of `1`).
final _splitName = RegExp(r'^(.+)-\d+$');

/// How strong the background shows under [stage]'s drawings: whole under
/// a finished cel, faint under line art, so the lines stay readable
/// (「선화랑 너무 겹치면 불투명도 낮춰놓는다던가」).
double _artOpacity(LayerProcess stage) =>
    stage == LayerProcess.finish ? 1 : 0.35;

/// The cel a row belongs to — its own name (A) or its part's (A_KAKI) —
/// or null for a row of no cel.
String? _celOf(String name) => _celRow.hasMatch(name)
    ? name.toUpperCase()
    : _partRow.firstMatch(name)?.group(1)?.toUpperCase();

/// A paper row — the tap holes, the layout frame.
bool _isPaper(String name) => const {'FRAME', 'TAP'}.contains(
  name.toUpperCase(),
);

/// How surely the cel's row at [index] of [layers] is the one the others
/// ride — the row the cut's sheet writes: the more of [track] its drawings
/// stand where the sheet writes them, by name and timing ([agreement]);
/// the higher in the stack where two agree as well, and where the cut has
/// no sheet. Only a cel's own row is weighed (A, not A_KAKI): TVPaint
/// keeps a row whose name carries `_` off its sheet.
///
/// 🗣️유저 2026-12-01: 「기본적으로 시트랑 동일한 레이어를 기준으로 하면되.
/// 타이밍이랑 셀이름이라던가 같은거. 아마 tvp는 _가 붙은 레이어는 시트에
/// 안올리도록 설정해서 _가 붙어있으면 기준으로 안하면 될거야. 다만 8번스샷은
/// 테스트용이라서 시트 없을텐데 그 컷만 아까 말한대로 제일위거를 기준으로」.
/// ↩️The row shown came first, then the most drawings: a one-drawing colour
/// row carried 8-character's twelve (「왜 기준레이어가 이상하지?」).
int _weightOf(List<Layer> layers, int index, List<SheetEntry>? track) =>
    (track == null ? 0 : agreement(layers[index], track) << 16) + index;

/// A picture row the sheet prints no cel of: not a cel (A, B') nor a cel's
/// part (A_KAKI) — the user's references (A1, AB, LO, SAN), the art (BG,
/// BOOK1), the paper. 「LO는 아마 시트에 올리진 않을 레이어일것임. 셀은
/// 다시말하지만 A,B,C 이런식이니까」; the cuts' own sheets (TDTS) have a
/// column for their cels alone — cut 56's has A, where its file keeps BG,
/// BG_KAKI and BOOK1 too. Not a conte row, whose head the track's conte
/// wears. Only a picture row: the camera, the sound, the transition and
/// the directions keep the sheet their file gave them —
/// 🗣️유저 2026-12-01 (6-timesheet, now 5-camera): 「카메라레이어 시트on해서 고정텍스트
/// 보여주고, 시트의 카메라쪽도 그렇게하면 지시 찍히니까」 (↩️every row of
/// no cel left the sheet, the camera's too, and its CAM column stood
/// blank).
bool _offTheSheet(Layer layer) =>
    (layer.kind == LayerKind.animation || layer.kind == LayerKind.image) &&
    _celOf(layer.name) == null &&
    !_isConte(layer.name);

/// Whether [layer] is the camera of [cut] that never moves — one key at
/// most: its row is off the sheet, whose CAM column would print that key
/// alone. 🗣️유저 2026-12-03 (1-workspace, 3-animation): 「카메라 시트on한거
/// 필요없어. 이 경우는 시트에 1f같은거 안찍어. 카메라는 레이아웃용지에
/// 맞춰서 존재하는게 보통이라. 우리 앱만 카메라 이동하려고 키가 찍힐뿐」.
bool _stillCamera(Cut cut, Layer layer) =>
    layer.kind == LayerKind.camera && cut.camera.keyframes.length < 2;

/// A run of rows of one [cel] — its repeats and its parts, in a row — and
/// the one of them the others ride ([base], null where none is the cel's
/// own row), weighing [weight] ([_weightOf]).
typedef _Run = ({String? cel, int start, int end, int? base, int weight});

/// [layers]' runs of one cel, bottom to top; a row of no cel a run alone,
/// and so is each row [without] names — the other block's, which ends a
/// run it stands in. A run's base is weighed by its cel's track of
/// [tracks], the sheet's block the run prints in — null where the cut has
/// no sheet.
List<_Run> _runsOf(
  List<Layer> layers, {
  Set<LayerId> without = const {},
  Map<String, List<SheetEntry>>? tracks,
}) {
  String? celAt(int i) =>
      without.contains(layers[i].id) ? null : _celOf(layers[i].name);
  final runs = <_Run>[];
  for (var start = 0, end = 1; start < layers.length; start = end++) {
    final cel = celAt(start);
    while (cel != null && end < layers.length && celAt(end) == cel) {
      end++;
    }
    final track = cel == null ? null : tracks?[cel];
    int weight(int i) => _weightOf(layers, i, track);
    final bases = [
      if (cel != null)
        for (var i = start; i < end; i++)
          if (_celRow.hasMatch(layers[i].name)) i,
    ];
    final base = bases.isEmpty
        ? null
        : bases.reduce((a, b) => weight(b) > weight(a) ? b : a);
    runs.add((
      cel: cel,
      start: start,
      end: end,
      base: base,
      weight: base == null ? -1 : weight(base),
    ));
  }
  return runs;
}

/// The run each cel prints from: the one whose base weighs most — a cel
/// has one column on the sheet (「셀은 기본적으로 같은이름 없으니까」), and
/// the PV's first cut kept three runs of A apart.
Set<_Run> _printedRuns(List<_Run> runs) {
  final best = <String, _Run>{};
  for (final run in runs) {
    final cel = run.cel;
    if (cel != null &&
        run.base != null &&
        run.weight > (best[cel]?.weight ?? -1)) {
      best[cel] = run;
    }
  }
  return best.values.toSet();
}

/// The key animator's row of [run] where its cut keeps one and [sheet]
/// says what it is: of the run's own rows but its [_Run.base], the one
/// that already shows most of the ACTION track as the sheet writes it —
/// more of it than of the CELL track, and at least half. Only where the
/// inbetweens are the picture ([stage] fills the CELL block): a key
/// row there takes the ACTION column its numbers and marks are for.
int? _keyRowOf(
  List<Layer> layers,
  _Run run,
  CutSheet? sheet,
  LayerProcess stage,
) {
  final action = sheet?.action[run.cel];
  final cells = sheet?.cells[run.cel];
  if (action == null || cells == null || run.base == null) return null;
  if (stage != LayerProcess.inbetween && stage != LayerProcess.finish) {
    return null;
  }
  final written = action.where((e) => e.cel != null).length;
  int? best;
  var bestScore = 0;
  for (var i = run.start; i < run.end; i++) {
    if (i == run.base || !_celRow.hasMatch(layers[i].name)) continue;
    final score = agreement(layers[i], action);
    if (score > bestScore &&
        score > agreement(layers[i], cells) &&
        score * 2 >= written) {
      best = i;
      bestScore = score;
    }
  }
  return best;
}

/// A row of a cut to ride another, as a drop on a base asks it.
typedef _Mount = ({
  LayerId layerId,
  LayerId baseId,
  AttachedPlacement placement,
});

/// [cut] as the work it is would be set up in the app, and the rows of it
/// to attach ([dress] mounts them).
///
/// * Every run of rows of one cel — its repeats (A, A, A) and its parts
///   (A_KAKI, A_F) — rides one of them: a cel has one name, and one column
///   on the sheet — another run of it, and every picture row that is no
///   cel ([_offTheSheet]), leaves the sheet.
/// * Where the cut's own [sheet] is at hand, its rows stand as it says
///   ([_laidBySheet]): the cut runs its length, its memo is the sheet's
///   (unless [memo] is false), and a key row the file kept beside the
///   inbetweens stands apart in the ACTION block ([_keyRowOf]).
/// * The CAM rows go: they are the user's PAN notes, written where TVPaint
///   had no camera instruction, and the cut's camera says them.
/// * Every row wears its process label; the paper (FRAME, TAP) is an image
///   row labelled as the layout's paper, and shown with the background —
///   the background faint under line art.
/// * A conte row is a conte layer, and every cel goes by the name its
///   animator wrote ([_namesAsWritten]).
///
/// 🗣️store-screenshots-from-alphayou (유저 2026-12-01): 「어태치로 하는거라고
/// 생각되면 어태치시키고 스샷찍어줘」 · 「알아서 LO라는 색라벨 단다던가.
/// 레이아웃용지 알아서 적용시킨다던가」 · 「배경레이어 같은거 알아서 켜서
/// 선화랑 너무 겹치면 불투명도 낮춰놓는다던가 알아서해줘」 · 「CAM레이어는
/// 내가 tvp한계상 pan지시같은걸 쓰기위한 레이어를 만든거라 삭제해도되.
/// 카메라지시면 삭제하고 아니면 디렉션레이어에 넣고. TAP같은 용지레이어는
/// 이미지레이어로해버리고」 · 「셀은 기본적으로 같은이름 없으니까 방금식처럼
/// A가 여러개인건 어태치로 묶어줘」.
({Cut cut, List<_Mount> mounts}) dressCut(
  Cut cut,
  LayerProcess stage, {
  CutSheet? sheet,
  bool memo = true,
}) {
  var layers = [
    for (final layer in cut.layers)
      if (layer.name.toUpperCase() != 'CAM')
        layer.copyWith(frames: _namesAsWritten(layer)),
  ];
  // The rows of the ACTION block where the picture's rows fill the CELL
  // block: rows brought from an earlier process keep it (a layout brought
  // into a finished cut), and a key row the file kept among the
  // inbetweens moves to the foot of its run — hidden there, so the picture
  // keeps its order — and joins them.
  final apart = {
    if (_fillsTheCells(stage))
      for (final layer in layers)
        if (_actionStages.contains(layer.mark.process)) layer.id,
  };
  // The sheet's block each side prints in: the CELL block's track where
  // the picture's rows fill it, the ACTION block's for the rows apart.
  final cellTracks = sheet == null
      ? null
      : _fillsTheCells(stage)
      ? sheet.cells
      : sheet.action;
  final actionTracks = sheet?.action;
  final keyIds = <LayerId>{};
  for (final run in _printedRuns(
    _runsOf(layers, without: apart, tracks: cellTracks),
  )) {
    if (_keyRowOf(layers, run, sheet, stage) case final key?) {
      // The key's own parts — its fill under it, as the file keeps every
      // row's (cut 30's B_F under its key B) — go with it: left among the
      // inbetweens, the sheet's numbers would pick their drawings.
      var foot = key;
      while (foot > run.start && _partRow.hasMatch(layers[foot - 1].name)) {
        foot--;
      }
      final rows = layers.sublist(foot, key + 1);
      layers
        ..removeRange(foot, key + 1)
        ..insertAll(run.start, rows);
      keyIds.addAll([for (final row in rows) row.id]);
    }
  }
  apart.addAll(keyIds);
  final cells = _runsOf(layers, without: apart, tracks: cellTracks);
  final actions = _runsOf(
    layers,
    without: {
      for (final layer in layers)
        if (!apart.contains(layer.id)) layer.id,
    },
    tracks: actionTracks,
  );
  final printed = {..._printedRuns(cells), ..._printedRuns(actions)};
  if (sheet != null) {
    final tracks = {
      for (final run in _printedRuns(cells))
        run: _fillsTheCells(stage) ? cellsAsWritten(sheet) : cellTracks!,
      for (final run in _printedRuns(actions)) run: actionTracks!,
    };
    layers = _laidBySheet(layers, tracks, sheet.duration);
  }
  final mounts = <_Mount>[];
  final unprinted = <int>{};
  for (final run in [...cells, ...actions]) {
    if (run.cel != null && !printed.contains(run)) {
      unprinted.addAll([for (var i = run.start; i < run.end; i++) i]);
      continue;
    }
    final base = run.base;
    if (base == null || run.end - run.start < 2) continue;
    for (var i = run.start; i < run.end; i++) {
      if (i != base) {
        mounts.add((
          layerId: layers[i].id,
          baseId: layers[base].id,
          // The list runs bottom to top.
          placement: i > base
              ? AttachedPlacement.above
              : AttachedPlacement.below,
        ));
      }
    }
  }
  final laid = sheet == null || !memo ? cut : withSheetMemo(cut, sheet);
  return (
    cut: laid.copyWith(
      layers: [
        for (final (i, layer) in layers.indexed)
          layer.copyWith(
            mark: keyIds.contains(layer.id)
                ? const LayerMark(process: LayerProcess.key)
                : apart.contains(layer.id)
                ? layer.mark
                : _labelOf(layer.name, stage) ?? layer.mark,
            onTimesheet:
                unprinted.contains(i) ||
                    _offTheSheet(layer) ||
                    _stillCamera(cut, layer)
                ? false
                : null,
            kind: _isPaper(layer.name) && layer.frames.length == 1
                ? LayerKind.image
                : _isConte(layer.name)
                ? LayerKind.storyboard
                : null,
            isVisible: _isPaper(layer.name) || _isArt(layer.name)
                ? true
                : null,
            opacity: _isArt(layer.name) ? _artOpacity(stage) : null,
          ),
      ],
    ),
    mounts: mounts,
  );
}

/// Whether [stage]'s rows are the inbetweener's — the CELL block's.
bool _fillsTheCells(LayerProcess stage) =>
    stage == LayerProcess.inbetween || stage == LayerProcess.finish;

/// The processes whose rows the ACTION block prints (F-406).
const _actionStages = {
  LayerProcess.layout,
  LayerProcess.roughKey,
  LayerProcess.key,
};

/// [layers] standing as their sheet says: each printed run's rows laid by
/// its cel's track in [tracks] (the CELL block's or the ACTION block's), to
/// [duration] — a track that cycles as one cycle repeating ([repeating]);
/// every other row held to the sheet's end ([fitTo]).
List<Layer> _laidBySheet(
  List<Layer> layers,
  Map<_Run, Map<String, List<SheetEntry>>> tracks,
  int duration,
) {
  final laid = <int, Layer>{};
  for (final MapEntry(key: run, value: byCel) in tracks.entries) {
    final track = byCel[run.cel];
    if (track == null) continue;
    final starts = numberStarts(layers[run.base!]);
    for (var i = run.start; i < run.end; i++) {
      laid[i] = repeating(
        layBy(layers[i], track, duration, starts),
        track,
        duration,
      );
    }
  }
  return [
    for (final (i, layer) in layers.indexed)
      laid[i] ?? fitTo(layer, duration),
  ];
}

/// The sheet of the cut named [name] — its number in the MV — where
/// STORE_IN holds one, as `<number>.tdts`.
CutSheet? sheetOf(String name) {
  final file = File('$storeIn${Platform.pathSeparator}$name.tdts');
  return file.existsSync() ? readCutSheet(file) : null;
}

/// Every cut of the project on screen put through [change].
Future<void> changeCuts(
  WidgetTester tester,
  Cut Function(Cut cut) change,
) async {
  final s = sessionOf(tester);
  s.repository.updateProject(
    (project) => project.copyWith(
      tracks: [
        for (final track in project.tracks)
          track.copyWith(cuts: [for (final cut in track.cuts) change(cut)]),
      ],
    ),
  );
  s.notifyChanged();
  await settleReal(tester, 10);
}

/// Every cut of the project on screen dressed ([dressCut]) by its own
/// sheet — its memo too where [memo] — and as long as that sheet runs.
///
/// Its rows ride their cel's as a drop on the base mounts them — the app's
/// own command decides SYNCED where a row's timing is its base's and FREE
/// where it is not. 🗣️유저 2026-12-01: 「타이밍 똑같아보이는데 왜 싱크가
/// 아니라 프리로 하냔말이야. 싱크로 해서 우리 앱 기능 강조해야지. 타이밍
/// 다른게 있는거만 프리로하고」 (↩️every row rode FREE).
Future<void> dress(
  WidgetTester tester,
  LayerProcess stage, {
  bool memo = true,
}) async {
  final mounts = <CutId, List<_Mount>>{};
  await changeCuts(tester, (cut) {
    final dressed = dressCut(
      cut,
      stage,
      sheet: sheetOf(cut.name),
      memo: memo,
    );
    mounts[cut.id] = dressed.mounts;
    return dressed.cut;
  });
  final s = sessionOf(tester);
  for (final MapEntry(key: cutId, value: rides) in mounts.entries) {
    if (rides.isNotEmpty) {
      s.cutCommandCoordinator.setLayerAttachment(
        cutId: cutId,
        attach: LayerAttachDrop(mounts: rides),
      );
    }
  }
  for (final cut in s.repository.requireProject().tracks.first.cuts) {
    if (sheetOf(cut.name) case final sheet?) {
      s.repository.updateCutDuration(cutId: cut.id, duration: sheet.duration);
    }
  }
  s.notifyChanged();
  await settleReal(tester, 10);
  if (_fillsTheCells(stage)) {
    await keysAsTheSheetWrites(tester);
  }
}

/// The ACTION block of the cut on screen as its sheet writes it: each cel
/// the sheet's ACTION block writes that no row prints there takes one — its
/// row duplicated as a person duplicates a row, the copy its key, hidden
/// at the foot of the cel's rows and laid by that block's track. The sheet
/// beside the canvas is that cut's.
///
/// 🗣️유저 2026-12-03 (3-animation, cut 23 — its file keeps the keys of B
/// and C alone): 「시트에서 아직도 액션이랑 셀이랑 다른데 … 소재가 없으면
/// 셀란에 찍히는 A,D 레이어를 액션에도 보여주기위해 LO라벨로도 복사해서
/// 두던가. 동화 찍는거라던가 알아서. 아니 애초에 이 컷 타임시트
/// 있을거아냐. 그거대로 임의로 만들어서 둬줘」 — the copy wears the key's
/// label, as the keys of B and C beside it do.
Future<void> keysAsTheSheetWrites(WidgetTester tester) async {
  final s = sessionOf(tester);
  final sheet = sheetOf(s.activeCutOrNull!.name);
  if (sheet == null) return;
  bool inTheAction(Layer layer) =>
      layer.onTimesheet && _actionStages.contains(layer.mark.process);
  for (final MapEntry(key: cel, value: track) in sheet.action.entries) {
    final cut = s.activeCutOrNull!;
    if (track.every((entry) => entry.cel == null) ||
        cut.layers.any((row) => inTheAction(row) && _celOf(row.name) == cel)) {
      continue;
    }
    final base = cut.layers.where(
      (row) =>
          row.name.toUpperCase() == cel &&
          row.onTimesheet &&
          row.attachedToLayerId == null &&
          !inTheAction(row),
    );
    if (base.length != 1) {
      fail('cut ${cut.name}: the cel $cel has ${base.length} rows to copy');
    }
    final source = base.single;
    final before = {for (final row in cut.layers) row.id};
    // The row picked on its rail, as a press picks it, and duplicated —
    // the rows riding it come along, as a base's copy brings them, and go.
    s.selectLayer(source.id);
    s.rowSelectionVerbs
      ..beginRowSelection(LayerRowAddress(source.id))
      ..endRowSelection();
    s.layerVerbs.duplicateSelectedLayers();
    await settleReal(tester, 4);
    final copies = [
      for (final row in s.activeCutOrNull!.layers)
        if (!before.contains(row.id)) row,
    ];
    final copy = copies.singleWhere((row) => row.attachedToLayerId == null);
    final along = {
      for (final row in copies)
        if (row.id != copy.id) row.id,
    };
    final laid = repeating(
      layBy(copy, track, sheet.duration, numberStarts(source)),
      track,
      sheet.duration,
    ).copyWith(
      name: source.name,
      isVisible: false,
      mark: const LayerMark(process: LayerProcess.key),
    );
    await changeRows(tester, cut, (rows) {
      final rest = [
        for (final row in rows)
          if (row.id != copy.id && !along.contains(row.id)) row,
      ];
      final foot = rest.indexWhere(
        (row) => row.id == source.id || row.attachedToLayerId == source.id,
      );
      return rest..insert(foot, laid);
    });
  }
}

/// The visible row named [name] of the cut on screen, stood on.
Future<void> standOn(WidgetTester tester, String name) async {
  final s = sessionOf(tester);
  final cut = s.activeCutOrNull!;
  final layer = cut.layers.lastWhere(
    (layer) => layer.name == name && layer.isVisible,
    orElse: () => fail(
      'cut ${cut.name} shows no row named $name — its rows: '
      '${[for (final row in cut.layers) '${row.name}${row.isVisible ? '' : ' (hidden)'}']}',
    ),
  );
  s.selectLayer(layer.id);
  await settleReal(tester, 4);
}

// ─────────────────────────────── devices

/// A screen a store asks pictures of: [size] × [ratio] its pixels, the
/// platform it runs as — and so the UI scale a new install starts on there
/// ([uiScaleOf]) unless [scale] says the picture's own. The picture is the
/// screen's own pixels.
typedef StoreDevice = ({
  String name,
  Size size,
  double ratio,
  TargetPlatform platform,
  double? scale,
});

/// The screens the stores ask for (2026-12-01, each store's help page): the
/// Microsoft Store takes 1366 × 768 to 3840 × 2160; the App Store an iPad
/// 13" (2752 × 2064) and an iPhone 6.9" (2868 × 1320); Google Play a phone
/// and a tablet, each side 320 to 3840 and the long one at most 2.3 times
/// the short. 「태블릿이나 폰이나 어차피 같은코드라 태블릿용 스샷이라던가
/// 같이 찍을수있나」 · 「콘솔페이지든 뭐던 다양한 크기 요구될테니 그거에
/// 맞게」 (유저 2026-12-01). The phones stand upright: 「폰용은 클튜
/// 확인하니 세로로했거든? 그래서 세로로 한번 해줘」 (유저 2026-12-03).
/// The Mac App Store takes 16:10 only — 1280 × 800, 1440 × 900, 2560 × 1600
/// or 2880 × 1800 (2026-12-11, App Store Connect's screenshot
/// specifications); the Mac joined the first day (release-readiness-Q3).
const List<StoreDevice> storeDevices = [
  (
    name: 'desktop',
    size: Size(1920, 1080),
    ratio: 2,
    platform: TargetPlatform.windows,
    scale: null,
  ),
  (
    name: 'mac',
    size: Size(1440, 900),
    ratio: 2,
    platform: TargetPlatform.macOS,
    scale: null,
  ),
  (
    name: 'ipad',
    size: Size(1376, 1032),
    ratio: 2,
    platform: TargetPlatform.iOS,
    scale: null,
  ),
  (
    name: 'tablet',
    size: Size(1280, 800),
    ratio: 2,
    platform: TargetPlatform.android,
    scale: null,
  ),
  (
    name: 'iphone',
    size: Size(440, 956),
    ratio: 3,
    platform: TargetPlatform.iOS,
    scale: phoneScale,
  ),
  (
    name: 'phone',
    size: Size(432, 960),
    ratio: 2.5,
    platform: TargetPlatform.android,
    scale: phoneScale,
  ),
];

/// The UI scale a phone's pictures are at, below the 80% a new install
/// starts on there: 「폰은 ui배율 좀 더 낮추자 … 80이나 70? 그부분은 알아서
/// 판단해줘」 (유저 2026-12-03) — 70%, the next stop down the ladder.
const double phoneScale = 0.7;

/// The UI scale [device]'s pictures are at: its own [StoreDevice.scale],
/// else the one the app starts on there the first time it runs — the app's
/// own rule ([AppUiScale.firstRunScaleFor]: 80% on Android and on a ratio of
/// 2.5 and up, I-144-Q2).
double uiScaleOf(StoreDevice device) =>
    device.scale ??
    AppUiScale.firstRunScaleFor(
      device.ratio,
      android: device.platform == TargetPlatform.android,
    );

/// [by], a drag in the guide's [window], as long in this one.
Offset scaled(WidgetTester tester, Offset by) {
  final size = windowOf(tester);
  return Offset(
    by.dx * size.width / window.width,
    by.dy * size.height / window.height,
  );
}

/// A phone's screen: Material's compact window, its shortest side under
/// 600 dp. The panels laid out for a desktop's cover its canvas.
bool isPhone(StoreDevice device) => device.size.shortestSide < 600;

/// The rail groups shut but [keeps] — as a person on a phone shuts what
/// covers the canvas, and keeps what the picture is of — and the dock
/// lowered to the window's bottom 45%: room to work in, made before the
/// work (a file let go on the canvas lands on what covers it).
Future<void> roomOnAPhone(WidgetTester tester, List<String> keeps) async {
  for (final id in railIds) {
    if (!keeps.contains(id) &&
        byKey('rail-group-body-$id').evaluate().isNotEmpty) {
      await tester.tap(byKey(railGroupButtonKey(id)));
      await tester.pump();
    }
  }
  await settleReal(tester);
  final lower = windowOf(tester).height * 0.55 - bottomDock(tester).top;
  if (lower > 0) {
    await dragGrip(tester, 'bottom', Offset(0, lower));
  }
  await narrowerLayerRail(tester);
}

/// The bottom dock's layer rail — the cut's timeline's, or the track's
/// (the storyboard's) — cut back by its splitter to just past the rows'
/// eyes, the frames given the rest: 「아래쪽패널, 레이어 영역 너무 길어서
/// 줄일수있거든? 세로스크롤바 왼쪽에 스플리터있으니 그걸로 좀
/// 줄여놔도되」 (유저 2026-12-03, of the phones).
Future<void> narrowerLayerRail(WidgetTester tester) async {
  for (final panel in const ['timeline', 'storyboard']) {
    await _railCutToTheEyes(tester, panel);
  }
}

/// [panel]'s rail ([narrowerLayerRail]), where it stands on screen.
Future<void> _railCutToTheEyes(WidgetTester tester, String panel) async {
  final splitter = byKey('$panel-rail-splitter').hitTestable();
  final eyes = find
      .namedWhere((name) => name.startsWith('$panel-layer-visibility-'))
      .hitTestable();
  if (splitter.evaluate().isEmpty || eyes.evaluate().isEmpty) {
    return;
  }
  final at = tester.getCenter(splitter.first);
  final by = Offset(
    tester.getRect(eyes.first).right + 4 - tester.getRect(splitter.first).left,
    0,
  );
  if (by.dx >= 0) {
    return;
  }
  final gesture = await tester.startGesture(at, kind: PointerDeviceKind.mouse);
  for (var i = 1; i <= 10; i++) {
    await gesture.moveTo(at + by * (i / 10));
    await tester.pump(const Duration(milliseconds: 16));
  }
  await gesture.up();
  await settleReal(tester);
}

/// A phone's short dock shows two rows, and the timeline opens on the
/// camera's: the app's own "bring the selection back into view" puts the
/// row stood on there instead, as any walk to it would.
Future<void> revealTheRow(WidgetTester tester) async {
  sessionOf(tester).revealSelection();
  await settleReal(tester);
}

// ─────────────────────────────── scenes

typedef StoreScene = ({
  String name,
  String file,
  String? project,
  List<String> others,
  int cut,
  LayerProcess stage,
  int frame,
  String? row,
  // The rows the scene's cut takes in before it is dressed — what its file
  // lacks (its layout, its background).
  Future<void> Function(WidgetTester tester)? bring,
  Future<void> Function(WidgetTester tester)? arrange,
  List<String> keeps,
  // Whether the cut's memo is its sheet's (false: the camera writes what
  // the memo said — 「메모란에 내가 써넣은 텍스트 없애고」, 유저 2026-12-01).
  bool memo,
  // The canvas's view moved after it is fitted, last.
  Future<void> Function(WidgetTester tester)? view,
});

/// The sheet, where it stands open on the right, wider and as tall as its
/// rail lets it — 「오른쪽에 타임시트만 있는 스샷같은건 타임시트를 좀 더
/// 키우던가」 · of the first: 「지금 1번 그대로에서 타임시트만 좀 더
/// 펼치는식」 · of the animation: 「타임시트 어느정도 확대해서」 (유저
/// 2026-12-03). Shut, as a phone keeps it, it stays shut.
Future<void> widerSheet(WidgetTester tester) async {
  if (byKey('rail-group-body-rail-R2').evaluate().isEmpty) {
    return;
  }
  await dragGrip(tester, 'rail-R2', scaled(tester, const Offset(-300, 0)));
  await dragGrip(
    tester,
    'rail-R2-height',
    scaled(tester, const Offset(0, 860)),
  );
  await settleReal(tester);
}

/// The cuts in a row in the conte panel ([cutsInARow]), the sheet beside
/// them wider ([widerSheet]) and rolled down to where cut 12's cels come
/// in (B at 33, A at 42): 「4번사진은 타임시트에서 x부분만 보이니
/// 타임시트패널 스크롤내려서 밑에 움직이는곳 보이도록」 (유저 2026-12-03).
Future<void> cutsBesideTheSheet(WidgetTester tester) async {
  await cutsInARow(tester);
  await widerSheet(tester);
  await sheetDownTo(tester, 26);
}

/// The rows of a frame's height the sheet's page holds above its first
/// frame — its head and memo band (measured on the desktop's 12-03
/// picture: frame 1 stood 16 frames' height under the panel's top).
const _rowsAboveTheFirstFrame = 16;

/// The open sheet's view slid up, as two fingers on a trackpad slide it,
/// until the row of frame [frame] stands at the panel's top: a row is its
/// units ([TimesheetDocumentLayout.rowHeight]) at the paper's pixels a unit
/// takes ([SheetCanvasPanel.paperScale]) at the view's zoom of those
/// (12-03 test shot: read as units alone, the slide came short by the
/// paper's scale — frame 12 at the top for 26).
Future<void> sheetDownTo(WidgetTester tester, int frame) async {
  final bars = find.descendant(
    of: timesheetPanel(),
    matching: find.byType(CanvasViewportVerticalScrollbar),
  );
  if (bars.evaluate().isEmpty) return;
  final zoom = tester
      .widget<CanvasViewportVerticalScrollbar>(bars.first)
      .viewport
      .zoom;
  final paperScale = tester
      .widget<SheetCanvasPanel>(
        find.descendant(
          of: timesheetPanel(),
          matching: find.byType(SheetCanvasPanel),
        ),
      )
      .paperScale;
  final rows = _rowsAboveTheFirstFrame + frame - 1;
  final row = TimesheetDocumentLayout.rowHeight * paperScale * zoom;
  await slideTheView(
    tester,
    tester.getRect(timesheetPanel()),
    Offset(0, -row * rows),
  );
}

/// The view of the panel over [panel] slid [by], as two fingers on a
/// trackpad slide it.
Future<void> slideTheView(WidgetTester tester, Rect panel, Offset by) async {
  final pad = TestPointer(7, PointerDeviceKind.trackpad);
  final at = panel.center;
  await tester.sendEventToBinding(pad.panZoomStart(at));
  const steps = 8;
  for (var step = 1; step <= steps; step++) {
    await tester.sendEventToBinding(
      pad.panZoomUpdate(at, pan: by * (step / steps)),
    );
    await tester.pump();
  }
  await tester.sendEventToBinding(pad.panZoomEnd());
  await settleReal(tester);
}

/// The cut on screen as its key animator left it: the rows its CELL block
/// prints gone, its key rows shown. 🗣️유저 2026-12-03 (5-camera): 「지금 다
/// 셀란에 셀 표시 해줘서, 그건 동화 이후작업만 그렇거든? 그래서 무조건
/// 셀란에 셀 표기되는게 아니다. 라는걸 보여주기위해. 즉 원화작업당시다
/// 라는걸 보여주기위해 5번사진에선 지금이랑 같은데 셀 란 레이어 그냥
/// 없애서 원화쪽 레이어만 남게해서 시트에서 셀란 A셀 없어지도록하자」.
Future<void> keysAlone(WidgetTester tester) async {
  await changeRows(
    tester,
    sessionOf(tester).activeCutOrNull!,
    (rows) => [
      for (final row in rows)
        if (_celOf(row.name) == null)
          row
        else if (row.mark.process == LayerProcess.key)
          row.copyWith(isVisible: true, opacity: 1),
    ],
  );
}

/// The camera at work: 「타임시트를 보여주면서 카메라레이어 보여주면서
/// 캔버스에서 카메라 궤도 on해서 궤도 살짝 비추는 그런식」 · 「카메라 기능
/// 강점만 전달될수있으면됨」 (유저 2026-12-03). The sheet made big the way
/// a person would — the timeline lower, the sheet's rail wider and taller —
/// so its CAM column shows the move, and the camera row stood on with its
/// path in space ([cameraPath]).
Future<void> cameraAtWork(WidgetTester tester) async {
  await keysAlone(tester);
  await cameraKeysLettered(tester);
  await dragGrip(tester, 'bottom', scaled(tester, const Offset(0, 300)));
  await dragGrip(tester, 'rail-R2', scaled(tester, const Offset(-560, 0)));
  await dragGrip(
    tester,
    'rail-R2-height',
    scaled(tester, const Offset(0, 860)),
  );
  await settleReal(tester);
  await cameraPath(tester);
}

/// The fitted view drawn back two notches of the wheel, held near the
/// canvas's right — short of the sheet — so the camera it frames and the
/// last frames of the path round it clear the panels on the left, their
/// names with them (12-03 test shot: the fit set the frame's corner and its
/// names under the brush's sliders).
Future<void> roomRoundTheCamera(WidgetTester tester) async {
  final canvas = tester.getRect(mainCanvasPanel());
  final right = timesheetPanel().evaluate().isEmpty
      ? canvas.right
      : tester.getRect(timesheetPanel()).left;
  final wheel = TestPointer(3, PointerDeviceKind.mouse);
  await tester.sendEventToBinding(
    wheel.hover(
      Offset(
        canvas.left + (right - canvas.left) * 0.85,
        (canvas.top + bottomDock(tester).top) / 2,
      ),
    ),
  );
  for (var notch = 0; notch < 2; notch++) {
    await tester.sendEventToBinding(wheel.scroll(const Offset(0, 120)));
  }
  await settleReal(tester);
}

/// The camera keys of the cut on screen named A, B, C … in their order —
/// every lane of a key the one name, which the sheet and the path then
/// write. 🗣️유저 2026-12-03 (5-camera): 「같은 5번사진 카메라 키에 영어로
/// 이름넣어줘. 순서대로 A부터」.
Future<void> cameraKeysLettered(WidgetTester tester) async {
  final on = sessionOf(tester).activeCutOrNull!.id;
  await changeCuts(tester, (cut) {
    if (cut.id != on) return cut;
    final track = cut.camera.track;
    final letters = [
      for (final (i, frame) in track.keyedFrames.indexed)
        (frame, String.fromCharCode(0x41 + i)),
    ];
    PropertyTrack<T> named<T>(PropertyTrack<T> lane) => letters.fold(
      lane,
      (lane, key) => lane.withKeyName(key.$1, key.$2),
    );
    return cut.copyWith(
      camera: CutCamera.fromTrack(
        track.copyWith(
          anchorPoint: named(track.writtenAnchorPoint),
          position: named(track.writtenPosition),
          scale: named(track.scale),
          rotation: named(track.rotation),
          opacity: named(track.opacity),
        ),
      ),
    );
  });
}

/// The camera's path in space (「카메라 있는컷은 카메라 경로 공간으로
/// 보여준다던가」), stood on the camera row.
Future<void> cameraPath(WidgetTester tester) async {
  final settings = CameraPathSettings.settings;
  final was = settings.value;
  settings.value = was.copyWith(show: CameraPathShow.space);
  addTearDown(() => settings.value = was);
  final s = sessionOf(tester);
  s.selectLayer(cameraLayerIdForCut(s.activeCutOrNull!.id));
  await settleReal(tester, 10);
}

/// The project's cuts in a row in its conte panel, every one in view, and
/// the dock as tall as they and their conte row need — raised when the
/// timeline left it too short, for the conte layer is what the panel
/// works in: 「콘티패널에서 콘티레이어 만들어서 콘티작업 가능하다 이런거」
/// (유저 2026-12-01).
Future<void> cutsInARow(WidgetTester tester) async {
  await tester.tap(byKey('timeline-mode-storyboard-button'));
  await settleReal(tester);
  // A phone's rail is cut first: fitted beside the whole rail, the cuts
  // took the 1% its sliver of frames held (12-03).
  if (isPhone(shotDevice)) {
    await narrowerLayerRail(tester);
  }
  await tester.tap(byKey('timeline-zoom-fit-button'));
  await settleReal(tester);
  final rows = keyed(tester, [
    'storyboard-track-label-row-',
    'storyboard-conte-row-',
  ]);
  // The rows end above the dock's foot (its timeline · storyboard buttons;
  // the sheets' buttons, also `timeline-mode-…`, head the rail) and the
  // scrollbar over it.
  final foot = keyed(tester, ['timeline-mode-storyboard-button']).top;
  await dragGrip(tester, 'bottom', Offset(0, foot - 20 - rows.bottom));
}

/// The storyboard at work (as the guide's `overview-conte`): the cuts in a
/// row in the conte panel, and the conte sheet beside the canvas, read
/// from the top of its page — 「콘티화면같은 스샷은 어떻게됫지?」
/// (유저 2026-12-01).
Future<void> conteAtWork(WidgetTester tester) async {
  await typeTheConte(tester);
  await cutsInARow(tester);
  // The PV's first cut keeps its conte hidden, and the head every cut's
  // conte wears is one: shown, the cut on screen shows its own.
  await showRows(tester, const ['CON']);
  await standOn(tester, 'CON');
  await dragGrip(tester, 'rail-R2', scaled(tester, const Offset(-240, 0)));
  await dragGrip(
    tester,
    'rail-R2-height',
    scaled(tester, const Offset(0, 860)),
  );
  await settleReal(tester);
  final panel = tester.getRect(timesheetPanel());
  await tester.tap(byKey('timeline-mode-conte-button'));
  await settleReal(tester, 20);
  // The wheel near the panel's top, as far down as the guide's window has
  // it: an unscaled 190 fell below a phone's 184-tall panel and rolled the
  // timeline under it (the 12-03 night set — the sheet stayed unzoomed).
  final down = scaled(tester, const Offset(0, 190)).dy;
  final wheel = TestPointer(1, PointerDeviceKind.mouse);
  await tester.sendEventToBinding(
    wheel.hover(Offset(panel.center.dx, panel.top + down)),
  );
  for (var tick = 0; tick < 4; tick++) {
    await tester.sendEventToBinding(wheel.scroll(const Offset(0, -120)));
  }
  await settleReal(tester);
}

/// [cut] with [change] made to each of its rows.
Future<void> changeRows(
  WidgetTester tester,
  Cut cut,
  List<Layer> Function(List<Layer> rows) change,
) => changeCuts(
  tester,
  (each) =>
      each.id == cut.id ? each.copyWith(layers: change(each.layers)) : each,
);

/// The hidden rows named [names] of the cut on screen shown by their eyes —
/// what its maker had hidden that the picture should show. A conte row's
/// eye is its head's, worn by the conte of every cut of the track.
Future<void> showRows(WidgetTester tester, List<String> names) async {
  final s = sessionOf(tester);
  for (final row in s.activeCutOrNull!.layers) {
    if (names.contains(row.name) && !row.isVisible) {
      s.layerSwitches.toggleLayerVisibility(row.id);
    }
  }
  await settleReal(tester, 10);
}

/// The background [psd] (under [storeIn]) brought into the cut on screen as
/// a person brings it: stood on the cut's lowest row and let go on the
/// canvas — the import window takes it in, merged, as a row above the one
/// stood on — run, and laid under every row as a background is. 「배경 psd
/// 있는 버전도 써본다던가 해도되. 알아서 배경찾아서 넣는다던가」 (유저
/// 2026-12-01). Merged: the picture Photoshop stores is the background as
/// its painter finished it — its clipping and dodge layers applied, which
/// its layers kept apart would not show.
Future<void> bringArt(WidgetTester tester, String psd) async {
  final cut = sessionOf(tester).activeCutOrNull!;
  final copy = '${scratch.path}${Platform.pathSeparator}BG.psd';
  File('$storeIn${Platform.pathSeparator}$psd').copySync(copy);
  final before = await _letGoOnTheCanvas(tester, [copy], psd);
  // The file's own row's cell: on a narrow window the column's header sits
  // under a column's resize grip.
  final cell = find.byWidgetPredicate(
    (widget) => switch (widget.key) {
      ValueKey<String>(:final value) => value.startsWith(
        'import-cell-option-',
      ),
      _ => false,
    },
  );
  await tester.ensureVisible(cell);
  await settleReal(tester, 4);
  await tester.tap(cell);
  await settleReal(tester, 4);
  await tester.tap(byKey('import-option-option-merge'));
  await settleReal(tester, 4);
  await _previewed(tester, psd);
  final brought = await _runTheImport(tester, before, psd);
  await changeRows(
    tester,
    cut,
    (rows) => [
      for (final row in rows)
        if (brought.contains(row.id)) row,
      for (final row in rows)
        if (!brought.contains(row.id)) row,
    ],
  );
}

/// The layout of the cut on screen brought as a person brings it: one
/// picture of each of its cels' numbered runs ([picks], of the pictures
/// in [folder] under [storeIn]) let go on the canvas, each run a row of
/// that cel's numbers (`A1` … `A21` → A), and the import window run. The
/// rows are the layout's — hidden, for the picture shows the finished
/// cels, and labelled LO, so the sheet's ACTION block prints their
/// numbers by the CELL block's. The rows named [instead] go: the
/// file drew those cels as one row (cut 12's AB), where the layout keeps
/// a row for each.
///
/// 🗣️store-screenshots-from-alphayou (유저 2026-12-01): 「LO데이터같은건
/// 유저의 하루에 3번폴더있으니까 여기서 연다던가」 · 「AB라는건 보통안씀.
/// A,B,C 이런식으로 하나만임. 그래서 AB가있으면 레이어 나눠서 소재 나눠서
/// A,B 이런식으로 보이게」.
Future<void> bringLayout(
  WidgetTester tester,
  String folder,
  List<String> picks, {
  List<String> instead = const [],
}) async {
  final cut = sessionOf(tester).activeCutOrNull!;
  final into = Directory('${scratch.path}${Platform.pathSeparator}$folder')
    ..createSync(recursive: true);
  for (final picture
      in Directory('$storeIn${Platform.pathSeparator}$folder')
          .listSync()
          .whereType<File>()) {
    picture.copySync(
      '${into.path}${Platform.pathSeparator}${picture.uri.pathSegments.last}',
    );
  }
  final before = await _letGoOnTheCanvas(tester, [
    for (final pick in picks) '${into.path}${Platform.pathSeparator}$pick',
  ], folder);
  final brought = await _runTheImport(tester, before, folder);
  await changeRows(
    tester,
    cut,
    (rows) => [
      for (final row in rows)
        if (brought.contains(row.id))
          row.copyWith(
            isVisible: false,
            mark: const LayerMark(process: LayerProcess.layout),
          )
        else if (!instead.contains(row.name))
          row,
    ],
  );
}

/// [files] let go on the canvas of the cut on screen, stood on its lowest
/// row, and the import window done reading them ([what]); the rows the
/// cut held before.
Future<Set<LayerId>> _letGoOnTheCanvas(
  WidgetTester tester,
  List<String> files,
  String what,
) async {
  final s = sessionOf(tester);
  final rows = s.activeCutOrNull!.layers;
  s.selectLayer(rows.first.id);
  await settleReal(tester, 4);
  await osDrop(tester, files, at: visibleCanvasRect(tester).center);
  await _previewed(tester, what);
  return {for (final layer in rows) layer.id};
}

/// The import window done reading what it took in ([what]): its preview
/// drawn and its run button there and live.
Future<void> _previewed(WidgetTester tester, String what) async => expect(
  await settleAsync(
    tester,
    () =>
        byKey('import-run-button').evaluate().isNotEmpty &&
        byKey('import-preview-loading').evaluate().isEmpty &&
        // A numbered run (12_LO) stands its row — and the button
        // lives — once its pictures are measured (F-637, 12-02): a press
        // before that is a press on a dead button.
        tester.widget<ButtonStyleButton>(byKey('import-run-button')).enabled,
    beat: const Duration(milliseconds: 1),
    step: const Duration(milliseconds: 50),
  ),
  isTrue,
  reason: 'the import window took $what in',
);

/// The import window run on [what], and the rows it brought into the cut
/// on screen — those [before] did not hold — once they have landed.
Future<Set<LayerId>> _runTheImport(
  WidgetTester tester,
  Set<LayerId> before,
  String what,
) async {
  final s = sessionOf(tester);
  await tester.tap(byKey('import-run-button'));
  Set<LayerId> brought() => {
    for (final layer in s.activeCutOrNull!.layers)
      if (!before.contains(layer.id)) layer.id,
  };
  expect(
    await settleAsync(
      tester,
      () =>
          byKey('import-dialog').evaluate().isEmpty &&
          find.byType(AppProgressDialog).evaluate().isEmpty &&
          brought().isNotEmpty,
      beat: const Duration(milliseconds: 1),
      step: const Duration(milliseconds: 50),
    ),
    isTrue,
    reason: '$what landed',
  );
  await settleReal(tester, 20);
  return brought();
}

/// The cut the many-cut project shows on its canvas, as it was finished:
/// its background put under it, its character (hidden in the file) shown,
/// and its layout brought in — A and B, where the file drew them as AB.
Future<void> cutTwelveFinished(WidgetTester tester) async {
  await bringArt(tester, 'AHY_MV_12_BG.psd');
  await showRows(tester, const ['A']);
  await bringLayout(
    tester,
    '12_LO',
    const ['A1.png', 'B1.png'],
    instead: const ['AB'],
  );
}

// ─────────────────────────────── the app's other panels
//
// 「셀출력탭, 콘티출력탭, 뷰어패널, 미디어풀패널 이정도?」 · 「뷰어패널엔
// 알파유 시너지로서 설정이나 콘티 중심으로 보여주도록 … 미디어풀엔 콘티
// 넣거나 사운드파일 넣거나 해서 언제든 뷰어패널에서 보게할수있고,
// 타임라인에 배치가능하다 이런거」 (유저 2026-12-01).

/// The export window over the cut on screen, on its [tab] (`cels`,
/// `conte`), opened as the guide's `export-cels` opens it. The canvas is
/// fitted first: the window covers it.
Future<void> exportOn(WidgetTester tester, String tab) async {
  await fit(tester);
  await tester.tap(byKey('top-strip-project-button'));
  await settleReal(tester, 4);
  await tester.tap(byKey('menu-file-export'));
  await settleReal(tester, 10);
  await tester.tap(byKey('export-tab-$tab'));
  await settleReal(tester, 20);
}

/// The export window on its cels tab, set to the cut's own stage — a fresh
/// window exports 원화, which a finished cut's cels do not wear — writing
/// TGA, and standing on its first row, so the preview shows a cel.
///
/// TGA: 「셀출력탭은 파일형식 TGA로하자. 업계 기본 시아게 출력형식이
/// 그거야」 (유저 2026-12-03).
Future<void> exportCels(WidgetTester tester) async {
  await exportOn(tester, 'cels');
  await tester.tap(byKey('export-cels-label-picker'));
  await settleReal(tester, 4);
  await tester.tap(byKey('layer-mark-stage-${LayerProcess.finish.jsonValue}'));
  await settleReal(tester, 4);
  await tester.tap(
    byKey('layer-mark-option-${labelsOf(LayerProcess.finish).first.keySlug}'),
  );
  await settleReal(tester, 10);
  final stand = find
      .byWidgetPredicate(
        (widget) => switch (widget.key) {
          ValueKey<String>(:final value) => value.startsWith(
            'export-cels-stand-',
          ),
          _ => false,
        },
      )
      .first;
  // A phone's window reaches past the screen, the rows' stands with it.
  if (stand.hitTestable().evaluate().isEmpty) {
    await tester.ensureVisible(stand);
    await settleReal(tester, 4);
  }
  await tester.tap(stand);
  await settleReal(tester, 20);
  await theCelsWriteRgbTga(tester);
}

/// TGA picked from the cels tab's list of formats, written RGB on white —
/// 「TGA 채널 RGBA말고 RGB로(배경흰색맞음)」 (유저 2026-12-03) — last: on a
/// phone the list's button lies past the settings shown, and bringing it
/// into view puts the label's button out of it. Where the button already
/// shows it is pressed where it stands: bringing it into view rolls the
/// settings column under its 「セル形式」 heading (12-03, the desktop's).
Future<void> theCelsWriteRgbTga(WidgetTester tester) async {
  final button = byKey('export-format-file');
  if (button.hitTestable().evaluate().isEmpty) {
    await pickExportStill(tester, ExportStillFormat.tga);
  } else {
    await tester.tap(button);
    await settleReal(tester, 4);
    await tester.tap(
      byKey('export-format-still-${ExportStillFormat.tga.jsonValue}'),
    );
  }
  await settleReal(tester, 4);
  final rgb = byKey('export-format-channels-${ExportChannels.rgb.jsonValue}');
  if (rgb.hitTestable().evaluate().isEmpty) {
    await tester.ensureVisible(rgb);
    await settleReal(tester, 4);
  }
  await tester.tap(rgb);
  await settleReal(tester, 10);
  await thePreviewInTheMiddle(tester);
}

/// The export window rolled sideways so its preview's middle — where the
/// cel stands — is the screen's: a phone's window reaches past the screen,
/// and picking from the list of formats rolled it to the list. Rolled back
/// to its start, the preview still ran past the edge, the face cut there
/// (12-03). ⛔Not the preview's own view slid: a sideways slide on it turns
/// to another cel (12-03: 「(セルなし)」).
Future<void> thePreviewInTheMiddle(WidgetTester tester) async {
  final preview = find.byType(ExportPreviewPanel);
  final rolls = tester
      .stateList<ScrollableState>(
        find.ancestor(of: preview, matching: find.byType(Scrollable)),
      )
      .where((roll) => roll.position.axis == Axis.horizontal);
  for (final roll in rolls) {
    roll.position.jumpTo(roll.position.minScrollExtent);
  }
  await settleReal(tester, 4);
  if (rolls.isEmpty) {
    return;
  }
  final rect = tester.getRect(preview);
  final screen = Offset.zero & windowOf(tester);
  final position = rolls.last.position;
  position.jumpTo(
    (position.pixels + rect.center.dx - screen.center.dx).clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    ),
  );
  await settleReal(tester, 10);
}

/// The export window on its conte tab, the PV's conte shown as in 2-conte,
/// turned past its cover to the first page of the sheet.
Future<void> exportConte(WidgetTester tester) async {
  await typeTheConte(tester);
  await showRows(tester, const ['CON']);
  await exportOn(tester, 'conte');
  // Page 2 is the cover's blank back (no ink, measured 12-01); page 3 is
  // the sheet's first page.
  for (var turn = 0; turn < 2; turn++) {
    await tester.tap(byKey('export-preview-next-page-button'));
    await settleReal(tester, 4);
  }
  // The page lands once its cells' pictures are drawn.
  await tester.settleExportPreview();
  await settleReal(tester, 10);
}

/// The MV's preproduction (STORE_IN's `media/`: the character's design
/// sheets, the conte, the song) registered in the media pool, left where
/// they are — and the paths the pool holds them at, by file name.
Future<Map<String, String>> registerTheMedia(WidgetTester tester) async {
  final into = Directory('${scratch.path}${Platform.pathSeparator}media')
    ..createSync(recursive: true);
  final copies = [
    for (final file
        in Directory('$storeIn${Platform.pathSeparator}media')
            .listSync()
            .whereType<File>())
      file
          .copySync(
            '${into.path}${Platform.pathSeparator}'
            '${shownName(file.uri.pathSegments.last)}',
          )
          .path,
  ];
  final pool = sessionOf(tester).mediaPool;
  await tester.runAsync(
    () => pool.importMediaFiles(copies, copyIntoProject: false),
  );
  await settleReal(tester, 10);
  return {
    for (final asset in pool.mediaAssets)
      asset.path.split(RegExp(r'[\\/]')).last: asset.path,
  };
}

/// The media pool's panel opened from its rail button.
Future<void> openThePool(WidgetTester tester) async {
  await tester.tap(byKey(railGroupButtonKey('rail-R3')));
  await settleReal(tester, 10);
}

/// The menu of the pool's line for [path] open.
/// The pool rolled by the wheel until [path]'s line is in it — under a tall
/// timeline the panel holds three lines — and that line's menu open.
///
/// The wheel rests on the first line the pool shows, not on the panel's
/// middle: on the iPad the lines are a strip 54 px high at the panel's top
/// (measured 12-02), and the middle is no line, so the wheel rolled nothing.
/// A drag would not do either — a drag that starts on a line is the line's.
Future<void> lineMenuOf(WidgetTester tester, String path) async {
  final menu = byKey('media-asset-menu-$path');
  if (menu.evaluate().isEmpty) {
    final line = find
        .byWidgetPredicate(
          (widget) =>
              widget.key is ValueKey<String> &&
              (widget.key! as ValueKey<String>).value.startsWith(
                'media-asset-row-',
              ),
        )
        .first;
    final wheel = TestPointer(2, PointerDeviceKind.mouse);
    await tester.sendEventToBinding(wheel.hover(tester.getCenter(line)));
    for (var tick = 0; tick < 12 && menu.evaluate().isEmpty; tick++) {
      await tester.sendEventToBinding(wheel.scroll(const Offset(0, 40)));
      await settleReal(tester, 2);
    }
    // The wheel's mouse taken away: left resting, it lights the menu's
    // line under it.
    await tester.sendEventToBinding(wheel.removePointer());
  }
  await tester.ensureVisible(menu);
  await settleReal(tester, 4);
  await tester.tap(menu);
  await settleReal(tester, 4);
}

/// The panels folded away for a small screen: every rail group shut and
/// the dock folded to its one row by its own chevron, the canvas the
/// screen. 🗣️유저 2026-12-03: 「스샷처럼 패널을 접어서 컴팩트하게
/// 작업할수있다. 폰이나 화면이 작은 기기를 위함? 뭐 그런 스샷도 넣고싶어」.
Future<void> compactAtWork(WidgetTester tester) async {
  for (final id in railIds) {
    await shutRail(tester, id);
  }
  await tester.tap(byKey('floating-bottom-collapse'));
  await settleReal(tester, 10);
}

/// The rail group [id] shut, where it is open.
Future<void> shutRail(WidgetTester tester, String id) async {
  if (byKey('rail-group-body-$id').evaluate().isNotEmpty) {
    await tester.tap(byKey(railGroupButtonKey(id)));
    await settleReal(tester, 10);
  }
}

/// The character's expression sheet open in the sub viewer beside the
/// drawing, opened from its line in the pool — the pool and the sheets
/// shut again, so the viewer has the side to itself, and the timeline
/// lowered to give it the height.
Future<void> designBeside(WidgetTester tester) async {
  final media = await registerTheMedia(tester);
  await openThePool(tester);
  await lineMenuOf(tester, media['人間_表情.png']!);
  await tester.tap(byKey('media-asset-menu-open-sub'));
  await settleReal(tester, 20);
  await shutRail(tester, 'rail-R3');
  await shutRail(tester, 'rail-R2');
  await dragGrip(tester, 'bottom', scaled(tester, const Offset(0, 160)));
  await dragGrip(tester, 'rail-R5', scaled(tester, const Offset(-160, 0)));
  await dragGrip(
    tester,
    'rail-R5-height',
    scaled(tester, const Offset(0, 360)),
  );
  await settleReal(tester, 10);
  // The sheet fitted to the viewer it grew into, by the viewer's own fit.
  await tester.tap(
    find.descendant(
      of: byKey('rail-group-body-rail-R5'),
      matching: byKey('canvas-viewport-fit'),
    ),
  );
  await settleReal(tester, 10);
}

/// The name tags of the SE [rows] moved into the shot's top left, a margin
/// in from both edges — the 6% a tag's width budget keeps each side
/// (`seNameTagWidthBudget`) — each under the one before it. A tag stands at
/// the shot's centre until its row's position moves it, and there it
/// covers the picture. 🗣️유저 2026-12-02: 「se블록 화면에 비출때는 화면
/// 왼쪽위에 두도록」 — the store card's 「SE 이름표는 왼쪽 위」.
Future<void> tagsInTheTopLeft(WidgetTester tester, List<LayerId> rows) async {
  final s = sessionOf(tester);
  final margin = s.camera.cameraFrameSize.width * 0.06;
  var top = margin;
  for (final row in rows) {
    final tag = nameTagsLaidBy(
      tester,
      theCanvasOwnPictures(),
    ).firstWhere((tag) => tag.layerId == row.value);
    final drawn = seNameTagExtent(
      tag,
      canvasSize: s.requireActiveCut.canvasSize,
    );
    final anchor = tag.content.position!;
    s.laneVerbs.updateLayerTransformTrack(
      row,
      TransformTrack.empty().copyWith(
        position: PropertyTrack<CanvasPoint>.empty().withKey(
          0,
          CanvasPoint(
            x: anchor.dx + margin - drawn.left,
            y: anchor.dy + top - drawn.top,
          ),
        ),
      ),
    );
    await settleReal(tester, 10);
    top += drawn.height + margin / 3;
  }
}

// ─────────────────────────────── the words the pictures type

/// The language the scene on screen is shot in.
AppLanguage shotLanguage = AppLanguage.ja;

/// The screen the scene on screen is shot on.
StoreDevice shotDevice = storeDevices.first;

/// The speaker of the lines said on S2 ([lineOnS2]) — a name's stand-in.
/// 🗣️유저 2026-12-03: 「9번사진은 s2레이어에 임의로 대사 넣자 … 7f부터
/// 18f까지 블록 하나 만들어서 이름은 名前 대사는 おはよう 번역 알아서. 이름은
/// 그냥 name 이런식으로 한거야. 대사는 인삿말이고」.
const _speaker = {
  AppLanguage.ja: '名前',
  AppLanguage.ko: '이름',
  AppLanguage.en: 'Name',
  AppLanguage.fr: 'Nom',
  AppLanguage.zhHans: '名字',
};

/// The pool's line: a greeting.
const _goodMorning = {
  AppLanguage.ja: 'おはよう',
  AppLanguage.ko: '안녕',
  AppLanguage.en: 'Good morning',
  AppLanguage.fr: 'Bonjour',
  AppLanguage.zhHans: '早上好',
};

/// The animation's line: 「대사 내용만 見える 이렇게. 한국어론 보여
/// 이런식. 뭐 도시가 보인다던가 그런컨셉」 (유저 2026-12-03).
const _iSeeIt = {
  AppLanguage.ja: '見える',
  AppLanguage.ko: '보여',
  AppLanguage.en: 'I can see it',
  AppLanguage.fr: 'Je la vois',
  AppLanguage.zhHans: '看得见',
};

/// The S2 row of the track on screen.
LayerId s2Of(WidgetTester tester) => seLayerIdForTrack(
  sessionOf(tester).repository.requireProject().tracks.first.id,
  2,
);

/// [line] said by [_speaker] on S2 of the track on screen, from 7f to 18f
/// of its first cut — which the sheet's SE column writes and the canvas
/// tags.
Future<void> lineOnS2(
  WidgetTester tester,
  Map<AppLanguage, String> line,
) async {
  final s = sessionOf(tester);
  final words = (speaker: _speaker[shotLanguage]!, line: line[shotLanguage]!);
  final s2 = s2Of(tester);
  const id = FrameId('store-line');
  s.repository.updateProject(
    (project) => project.copyWith(
      tracks: [
        for (final track in project.tracks)
          track.copyWith(
            seLayers: [
              for (final row in track.seLayers)
                if (row.id != s2)
                  row
                else
                  row.copyWith(
                    frames: [
                      Frame(
                        id: id,
                        duration: 1,
                        name: words.line,
                        seName: words.speaker,
                      ),
                    ],
                    timeline: {
                      6: const TimelineExposure.drawing(id, length: 12),
                    },
                  ),
            ],
          ),
      ],
    ),
  );
  s.notifyChanged();
  await settleReal(tester, 10);
}

/// What the conte's ACTION column says of the PV's first panels — the
/// first cut's, and the second cut's first and third — typed in as a
/// person types into it. 🗣️유저 2026-12-03: 「2는 액션란에 텍스트 넣자.
/// 수동입력해서. 1번컷엔 歩いてる 2번컷 첫코마엔 足の寄り, 3코마째에 止まる.
/// 번역은 알아서」.
const _conteActions = {
  AppLanguage.ja: ['歩いてる', '足の寄り', '止まる'],
  AppLanguage.ko: ['걷고 있다', '발 클로즈업', '멈춘다'],
  AppLanguage.en: ['Walking', 'Close on the feet', 'Stops'],
  AppLanguage.fr: ['Elle marche', 'Gros plan sur les pieds', "Elle s'arrête"],
  AppLanguage.zhHans: ['走着', '脚部特写', '停下'],
};

/// The (cut, panel) [_conteActions] are typed into, in their order.
const _contePanels = [(0, 0), (1, 0), (1, 2)];

/// [_conteActions] typed into their panels.
Future<void> typeTheConte(WidgetTester tester) async {
  final s = sessionOf(tester);
  final cuts = s.repository.requireProject().tracks.first.cuts;
  for (final (i, (cut, panel)) in _contePanels.indexed) {
    s.storyboardCursor.setStoryboardCellAction(
      cutId: cuts[cut].id,
      cellIndex: panel,
      action: _conteActions[shotLanguage]![i],
    );
  }
  await settleReal(tester, 10);
}

/// The pool at work: the preproduction in it, the song placed from it on
/// S1 of the cut on screen — the track's first, so the cut starts the
/// track — its waveform opened, and the conte's line menu open on the
/// viewer and the timeline. S1's eye is shut, so the canvas tags S2's line
/// alone, where S1's stood: 「MV라는 se블록은 비지블off해서 화면에서
/// 안보이게하고, 그 자리에 다른 se블록 대사 위치 옮김」 (유저 2026-12-03).
Future<void> poolAtWork(WidgetTester tester) async {
  final media = await registerTheMedia(tester);
  final song = media[shownName('あるふぁYOU.mp3')]!;
  final s = sessionOf(tester);
  final s1 = seLayerIdForTrack(s.repository.requireProject().tracks.first.id, 1);
  await tester.runAsync(
    () => s.importDoors.importSoundFile(
      path: song,
      copyIntoProject: false,
      spot: SeCellSpot(layerId: s1, trackFrame: 0, shownCell: 0),
    ),
  );
  // Its sound read through, as playing it would: the waveform draws from it.
  await tester.runAsync(() => s.mediaPool.conformBytesForExport(song));
  await settleReal(tester, 20);
  final toggle = find.named('timeline-lane-toggle-${s1.value}');
  // A phone's two rows are the camera's (12-03: the tap fell off the
  // screen and S1 stayed shut): there S1 is walked to first, and the shot
  // then shows the row stood on — S1, its waveform.
  if (toggle.hitTestable().evaluate().isEmpty) {
    s.selectLayer(s1);
    await revealTheRow(tester);
  }
  await tester.tap(toggle);
  await settleReal(tester, 10);
  s.layerSwitches.toggleLayerVisibility(s1);
  await settleReal(tester, 4);
  await tagsInTheTopLeft(tester, [s2Of(tester)]);
  await fit(tester);
  await openThePool(tester);
  await lineMenuOf(tester, media[shownName('AHY_CONTE_t12.pdf')]!);
}

/// The scenes, by process (유저 2026-12-03 「공정별로 확실하게」).
///
/// 🗣️유저 2026-12-03 (Q11): 「순서는 애니메이션-콘티-여러컷-컴팩트-카메라
/// 순으로 역시 애니앱이라 그냥 애니를 앞에둿고, 컴팩트는 좀 뒤쪽으로
/// 둿어」 — the old first (the app as a whole) went: 「구 1번(작업화면)이랑
/// 구 3번(애니메이션작업)이랑 솔직히 내용 동일하니 1번사진 없앤다던가」.
final List<StoreScene> storeScenes = [
  // Key, inbetween and finish as one: 「원화/동화/시아게 있지만 시아게는
  // 딱히 설명할게 있나 싶고, 동화도 원화랑 설명 다를게 있나 싶으니 하나로
  // 합침」 — the inbetween cut whose line, fill and shadow ride their cel,
  // a line said on S2 ([lineOnS2]): 「애니메이션장면에도 넣자. 대사.
  // 이름/타이밍은 동일하고 대사 내용만 見える 이렇게」.
  (
    name: '1-animation',
    file: 'AHY_MV_23.tvpp',
    project: null,
    others: const [],
    cut: 0,
    stage: LayerProcess.inbetween,
    frame: 12,
    row: 'D',
    bring: (tester) => lineOnS2(tester, _iSeeIt),
    arrange: (tester) async {
      await widerSheet(tester);
      await tagsInTheTopLeft(tester, [s2Of(tester)]);
    },
    keeps: const [],
    memo: true,
    view: null,
  ),
  (
    name: '2-conte',
    file: 'AHY_PV.tvpp',
    project: null,
    others: const [],
    cut: 1,
    stage: LayerProcess.conte,
    frame: 30,
    row: null,
    bring: null,
    arrange: conteAtWork,
    keeps: const ['rail-R2'],
    memo: true,
    view: null,
  ),
  (
    name: '3-cuts',
    file: 'AHY_MV_03.tvpp',
    // The project the cuts gather in, named for the whole MV.
    project: 'AHY_MV.tvpp',
    others: const [
      'AHY_MV_12.tvpp',
      'AHY_MV_13.tvpp',
      'AHY_MV_22.tvpp',
      'AHY_MV_23.tvpp',
      'AHY_MV_56.tvpp',
    ],
    cut: 1,
    stage: LayerProcess.finish,
    // Cut 12's sheet brings B in at 33 and A at 42: both are on by 60.
    frame: 60,
    row: null,
    bring: cutTwelveFinished,
    arrange: cutsBesideTheSheet,
    keeps: const [],
    memo: true,
    view: null,
  ),
  // The panels folded ([compactAtWork]) over the finished cut: 「스샷처럼
  // 패널을 접어서 컴팩트하게 작업할수있다. 폰이나 화면이 작은 기기를
  // 위함?」.
  (
    name: '4-compact',
    file: 'AHY_MV_03.tvpp',
    project: null,
    others: const [],
    cut: 0,
    stage: LayerProcess.finish,
    frame: 10,
    row: 'A',
    bring: null,
    arrange: compactAtWork,
    keeps: const [],
    memo: true,
    view: null,
  ),
  // The camera's strengths, the sheet's and the canvas's in one (the old
  // 6-timesheet and 7-camera): 「6이랑 7이 같은느낌인데 같은 번호로
  // 합쳐버리고 내용도 심플하게」.
  (
    name: '5-camera',
    file: 'AHY_MV_56.tvpp',
    project: null,
    others: const [],
    cut: 0,
    stage: LayerProcess.finish,
    // Its last key, 44f: the fit frames the camera it stands on, the
    // path's last frames round it — 「38f랑 44f? 이쪽 마지막 카메라경로쪽만
    // 보이면되. 카메라 사각형이 보이는게 중요하니까. 44f라는 글자나」 ·
    // 「캔버스에서 전처럼 캐릭터가 보이게」 (유저 2026-12-03).
    frame: 43,
    row: null,
    bring: null,
    arrange: cameraAtWork,
    keeps: const ['rail-R2'],
    memo: false,
    view: roomRoundTheCamera,
  ),
  (
    name: '6-export-cels',
    file: 'AHY_MV_03.tvpp',
    project: null,
    others: const [],
    cut: 0,
    stage: LayerProcess.finish,
    frame: 10,
    row: 'A',
    bring: null,
    arrange: exportCels,
    keeps: const [],
    memo: true,
    view: null,
  ),
  // 「11은 콘티출력에 대한 중요한 정보제공이라 있어야해. 사용자가 이걸
  // 보고 실 작업에 쓸수있겠다 판단할 큰 요소」.
  (
    name: '7-export-conte',
    file: 'AHY_PV.tvpp',
    project: null,
    others: const [],
    cut: 1,
    stage: LayerProcess.conte,
    frame: 30,
    row: null,
    bring: null,
    arrange: exportConte,
    keeps: const [],
    memo: true,
    view: null,
  ),
  (
    name: '8-viewer',
    file: 'AHY_MV_30.tvpp',
    project: null,
    others: const [],
    cut: 0,
    stage: LayerProcess.inbetween,
    frame: 15,
    row: 'B',
    bring: null,
    arrange: designBeside,
    keeps: const [],
    memo: true,
    view: null,
  ),
  (
    name: '9-media-pool',
    file: 'AHY_MV_03.tvpp',
    project: null,
    others: const [],
    cut: 0,
    stage: LayerProcess.finish,
    frame: 10,
    row: 'A',
    bring: (tester) => lineOnS2(tester, _goodMorning),
    arrange: poolAtWork,
    keeps: const [],
    memo: true,
    view: null,
  ),
];
/// Every scene in [language] on every screen named in STORE_DEVICES (the
/// desktop alone where none is), as `<device>/<lang>/<scene>.png`.
void storeShots(AppLanguage language) {
  // The binding that carries the UI scale to the root, as the app's does.
  ScaledTestBinding.ensureInitialized();
  setUpAll(() async {
    await loadTheAppFaces();
    await loadMonospace();
    await loadIcons();
  });

  final only = (Platform.environment['STORE_SCENES'] ?? '').split(',');
  final screens = (Platform.environment['STORE_DEVICES'] ?? 'desktop').split(
    ',',
  );
  for (final device in storeDevices) {
    if (!screens.contains(device.name)) continue;
    for (final scene in storeScenes) {
      if (only.first.isNotEmpty && !only.contains(scene.name)) continue;
      testWidgets(
        'store shot ${scene.name}, ${language.name}, ${device.name}',
        (tester) async {
          outDir = '$storeOut/${device.name}/${language.name}';
          shotLanguage = language;
          shotDevice = device;
          Directory(outDir).createSync(recursive: true);
          AppUiScale.value.value = uiScaleOf(device);
          addTearDown(() => AppUiScale.value.value = AppUiScale.defaultScale);
          await pumpApp(
            tester,
            createDefaultProject(),
            language,
            size: device.size,
            ratio: device.ratio,
          );
          await openCut(tester, scene.file, named: scene.project);
          for (final other in scene.others) {
            await bringCut(tester, other);
          }
          final s = sessionOf(tester);
          final project = s.repository.requireProject();
          s.selectCut(project.tracks.first.cuts[scene.cut].id);
          await settleReal(tester, 4);
          await blankTheTitle(tester);
          if (scene.bring case final bring?) {
            await bring(tester);
          }
          await dress(tester, scene.stage, memo: scene.memo);
          if (scene.row case final row?) {
            await standOn(tester, row);
          }
          s.selectFrameIndex(scene.frame);
          await settleReal(tester, 4);
          await dockTo(tester, timelineRows(tester));
          await dockEdgeToEdge(tester);
          await toolSettingsOpen(tester);
          if (isPhone(device)) {
            await roomOnAPhone(tester, scene.keeps);
          }
          if (scene.arrange case final arrange?) {
            await arrange(tester);
          }
          if (isPhone(device)) {
            await revealTheRow(tester);
          }
          // A scene that ends on a window or a menu fitted the canvas
          // before opening it: a tap now would land on what covers it.
          // A phone's rail is cut again here: the scene may have turned the
          // dock to another timeline (the track's), whose rail is its own.
          if (inMainCanvas(
            byKey('canvas-viewport-fit'),
          ).hitTestable().evaluate().isNotEmpty) {
            if (isPhone(device)) {
              await narrowerLayerRail(tester);
            }
            await fit(tester);
          }
          if (scene.view case final view?) {
            await view(tester);
          }
          await settleReal(tester, 10);
          await shot(
            tester,
            scene.name,
            ratio: device.ratio * uiScaleOf(device),
          );
        },
        variant: TargetPlatformVariant.only(device.platform),
      );
    }
  }
}
