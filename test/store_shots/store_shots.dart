// Screenshots for the stores (Microsoft Store, Google Play, the App Store),
// drawn by the app's own widgets as the guide's are ([guide_shots.dart]) —
// but of real work: the user's own あるふぁYOU cuts, opened as a person
// opens them (a .tvpp dropped on the window).
//
//   STORE_IN=<folder of the cuts' .tvpp> STORE_OUT=<folder> \
//     flutter test --run-skipped -j 1 test/store_shots
//
// writes `<lang>/<scene>.png` under STORE_OUT (default `build/store`).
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
//   AHY_MV_03_LO.tvpp  00_user（各自自由使用可能）/はる/３/3_LO.tvpp
//   AHY_MV_56.tvpp     00_user（各自自由使用可能）/パク/AHY_MV_56.tvpp
import 'dart:io';

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/app_language.dart';
import 'package:anicel/src/models/attached_mode.dart';
import 'package:anicel/src/models/attached_placement.dart';
import 'package:anicel/src/models/camera_path_settings.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/layer_mark.dart';
import 'package:anicel/src/models/layer_process.dart';
import 'package:anicel/src/services/editing/default_cut_helpers.dart';
import 'package:anicel/src/ui/dialogs/app_progress_dialog.dart';
import 'package:anicel/src/ui/menu/editor_top_strip.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/open_projects.dart';

import '../guide_shots/guide_shots.dart';
import '../helpers/app_faces.dart';
import '../helpers/os_file_drop.dart';
import '../helpers/panel_finders.dart';
import '../helpers/settle_async.dart';

final storeIn = Platform.environment['STORE_IN'] ?? '';
final storeOut = Platform.environment['STORE_OUT'] ?? 'build/store';

/// The open projects' tabs.
OpenProjects tabsOf(WidgetTester tester) =>
    tester.widget<EditorTopStrip>(find.byType(EditorTopStrip)).projects;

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
  final copy = '${scratch.path}${Platform.pathSeparator}${named ?? file}';
  File('$storeIn${Platform.pathSeparator}$file').copySync(copy);
  await osDrop(
    tester,
    [copy],
    at: tester.getCenter(find.byType(EditorWorkspace)),
  );
  // A whole storyboard is hundreds of megabytes: a minute is not enough.
  expect(
    await settleAsync(
      tester,
      () => projects.sessions.length == tabs &&
          find.byType(AppProgressDialog).evaluate().isEmpty,
      patience: const Duration(minutes: 15),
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

/// The cut [file] holds: its number in the MV (AHY_MV_03, AHY_MV_03_LO → 3).
String cutNumberOf(String file) {
  final number = RegExp(r'_(\d+)(?:_LO)?\.tvpp$').firstMatch(file)!;
  return '${int.parse(number.group(1)!)}';
}

/// The cut [cutId] named for the cut [file] holds, as its maker numbers it —
/// a .tvpp's clip is named for its template (A1) as often as for its cut.
Future<void> nameCut(WidgetTester tester, CutId cutId, String file) async {
  sessionOf(tester).cutVerbs.renameCut(cutId, cutNumberOf(file));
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
  await nameCut(tester, cuts.single.id, file);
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
  if (upper.startsWith('CON')) {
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

/// Which of a cel's rows the others ride: the one shown, with the most
/// drawings.
int _weightOf(Layer layer) =>
    (layer.isVisible ? 1 << 20 : 0) + layer.frames.length;

/// [cut] as the work it is would be set up in the app.
///
/// * Every run of rows of one cel — its repeats (A, A, A) and its parts
///   (A_KAKI, A_F) — rides one of them as free attach rows: a cel has one
///   name.
/// * The CAM rows go: they are the user's PAN notes, written where TVPaint
///   had no camera instruction, and the cut's camera says them.
/// * Every row wears its process label; the paper (FRAME, TAP) is an image
///   row labelled as the layout's paper, and shown with the background —
///   the background faint under line art.
///
/// 🗣️store-screenshots-from-alphayou (유저 2026-12-01): 「어태치로 하는거라고
/// 생각되면 어태치시키고 스샷찍어줘」 · 「알아서 LO라는 색라벨 단다던가.
/// 레이아웃용지 알아서 적용시킨다던가」 · 「배경레이어 같은거 알아서 켜서
/// 선화랑 너무 겹치면 불투명도 낮춰놓는다던가 알아서해줘」 · 「CAM레이어는
/// 내가 tvp한계상 pan지시같은걸 쓰기위한 레이어를 만든거라 삭제해도되.
/// 카메라지시면 삭제하고 아니면 디렉션레이어에 넣고. TAP같은 용지레이어는
/// 이미지레이어로해버리고」 · 「셀은 기본적으로 같은이름 없으니까 방금식처럼
/// A가 여러개인건 어태치로 묶어줘」.
Cut dressCut(Cut cut, LayerProcess stage) {
  final layers = [
    for (final layer in cut.layers)
      if (layer.name.toUpperCase() != 'CAM') layer,
  ];
  final attach = <int, (LayerId, AttachedPlacement)>{};
  for (var start = 0, end = 1; start < layers.length; start = end++) {
    final cel = _celOf(layers[start].name);
    while (cel != null &&
        end < layers.length &&
        _celOf(layers[end].name) == cel) {
      end++;
    }
    final bases = [
      for (var i = start; i < end; i++)
        if (_celRow.hasMatch(layers[i].name)) i,
    ];
    if (bases.isEmpty || end - start < 2) continue;
    final base = bases.reduce(
      (a, b) => _weightOf(layers[b]) > _weightOf(layers[a]) ? b : a,
    );
    for (var i = start; i < end; i++) {
      if (i != base) {
        // The list runs bottom to top.
        attach[i] = (
          layers[base].id,
          i > base ? AttachedPlacement.above : AttachedPlacement.below,
        );
      }
    }
  }
  return cut.copyWith(
    layers: [
      for (final (i, layer) in layers.indexed)
        layer.copyWith(
          mark: _labelOf(layer.name, stage) ?? layer.mark,
          kind: _isPaper(layer.name) && layer.frames.length == 1
              ? LayerKind.image
              : null,
          isVisible: _isPaper(layer.name) || _isArt(layer.name) ? true : null,
          opacity: _isArt(layer.name) ? _artOpacity(stage) : null,
          attachedToLayerId: attach[i]?.$1,
          attachedPlacement: attach[i]?.$2,
          attachedMode: attach.containsKey(i) ? AttachedMode.free : null,
        ),
    ],
  );
}

Future<void> dress(WidgetTester tester, LayerProcess stage) async {
  final s = sessionOf(tester);
  s.repository.updateProject(
    (project) => project.copyWith(
      tracks: [
        for (final track in project.tracks)
          track.copyWith(
            cuts: [for (final cut in track.cuts) dressCut(cut, stage)],
          ),
      ],
    ),
  );
  s.notifyChanged();
  await settleReal(tester, 10);
}

/// The visible row named [name] of the cut on screen, stood on.
Future<void> standOn(WidgetTester tester, String name) async {
  final s = sessionOf(tester);
  final layer = s.activeCutOrNull!.layers.lastWhere(
    (layer) => layer.name == name && layer.isVisible,
  );
  s.selectLayer(layer.id);
  await settleReal(tester, 4);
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
  Future<void> Function(WidgetTester tester)? arrange,
});

/// The sheet made big the way a person would (as the guide's `timesheet`
/// scene): the timeline lower, the sheet's rail wider and taller — and the
/// timeline's rows rolled on to the drawing rows the sheet writes, past
/// the camera and sound rows above them.
Future<void> bigSheet(WidgetTester tester) async {
  await dragGrip(tester, 'bottom', const Offset(0, 300));
  await dragGrip(tester, 'rail-R2', const Offset(-560, 0));
  await dragGrip(tester, 'rail-R2-height', const Offset(0, 860));
  await settleReal(tester);
  final wheel = TestPointer(1, PointerDeviceKind.mouse);
  await tester.sendEventToBinding(
    wheel.hover(timelineRows(tester).center),
  );
  await tester.sendEventToBinding(wheel.scroll(const Offset(0, 140)));
  await settleReal(tester);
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
/// the dock no taller than they need.
Future<void> cutsInARow(WidgetTester tester) async {
  await tester.tap(byKey('timeline-mode-storyboard-button'));
  await settleReal(tester);
  await tester.tap(byKey('timeline-zoom-fit-button'));
  await settleReal(tester);
  await dockTo(tester, keyed(tester, ['storyboard-track-label-row-']));
}

final List<StoreScene> storeScenes = [
  (
    name: '1-finish',
    file: 'AHY_MV_03.tvpp',
    project: null,
    others: const [],
    cut: 0,
    stage: LayerProcess.finish,
    frame: 10,
    row: 'A',
    arrange: null,
  ),
  (
    name: '2-cuts',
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
    frame: 10,
    row: null,
    arrange: cutsInARow,
  ),
  (
    name: '3-layout',
    file: 'AHY_MV_03_LO.tvpp',
    project: null,
    others: const [],
    cut: 0,
    stage: LayerProcess.layout,
    frame: 10,
    row: null,
    arrange: null,
  ),
  (
    name: '4-inbetween',
    file: 'AHY_MV_23.tvpp',
    project: null,
    others: const [],
    cut: 0,
    stage: LayerProcess.inbetween,
    frame: 12,
    row: 'D',
    arrange: null,
  ),
  (
    name: '5-timesheet',
    file: 'AHY_MV_23.tvpp',
    project: null,
    others: const [],
    cut: 0,
    stage: LayerProcess.inbetween,
    frame: 12,
    row: 'D',
    arrange: bigSheet,
  ),
  (
    name: '6-camera',
    file: 'AHY_MV_56.tvpp',
    project: null,
    others: const [],
    cut: 0,
    stage: LayerProcess.finish,
    frame: 48,
    row: null,
    arrange: cameraPath,
  ),
];

void storeShots(AppLanguage language) {
  setUpAll(() async {
    await loadTheAppFaces();
    await loadMonospace();
    await loadIcons();
  });

  final only = (Platform.environment['STORE_SCENES'] ?? '').split(',');
  for (final scene in storeScenes) {
    if (only.first.isNotEmpty && !only.contains(scene.name)) continue;
    testWidgets(
      'store shot ${scene.name}, ${language.name}',
      (tester) async {
        outDir = '$storeOut/${language.name}';
        Directory(outDir).createSync(recursive: true);
        await pumpApp(tester, createDefaultProject(), language);
        await openCut(tester, scene.file, named: scene.project);
        for (final other in scene.others) {
          await bringCut(tester, other);
        }
        await dress(tester, scene.stage);
        final s = sessionOf(tester);
        final cut = s.repository.requireProject().tracks.first.cuts[scene.cut];
        s.selectCut(cut.id);
        await settleReal(tester, 4);
        if (scene.row case final row?) {
          await standOn(tester, row);
        }
        s.selectFrameIndex(scene.frame);
        await settleReal(tester, 4);
        await dockTo(tester, timelineRows(tester));
        if (scene.arrange case final arrange?) {
          await arrange(tester);
        }
        await fit(tester);
        await settleReal(tester, 10);
        await shot(tester, scene.name);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.windows),
    );
  }
}
