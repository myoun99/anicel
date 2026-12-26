// The guide's workflow pages (작업 순서), step by step: each step the face
// of the button it starts at, the clicks from there in the app's own words,
// and the feature page that tells the rest — written into the page between
// the step's two markers, as the shortcut tables are
// (guide_shortcut_table.dart).
//
// 유저 2026-12-07 (I-196): 「프로들 하는방식대로 최대한 알기쉽게 모든걸
// 최대한 아이콘 붙여서 설명하는 … 글자가 적은? 낡지않고? 뭔가 코드랑
// 페이지랑 연결되잇다던가?」 — and 「같은설명 두군데 같이하고싶은건
// 아니니」. So a step names nothing by hand: its face is the button's own
// picture (`iconShots`), its words are read where the app's button reads
// them — a word the app drops or renames is a compile error here, not a
// stale page — and its link's words are the linked page's own title, the
// page that holds the explanation once. The step's heading and any line
// around it are the guide's own text, edited by hand.
import 'dart:io';

import 'package:anicel/src/models/app_language.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/export_cel_kind.dart';
import 'package:anicel/src/models/export_spec.dart' show ExportTab;
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/layer_process.dart';
import 'package:anicel/src/services/editing/default_cut_helpers.dart'
    show cameraLayerIdForCut;
import 'package:anicel/src/services/editing/default_layer_helpers.dart'
    show conteRowBornName;
import 'package:anicel/src/ui/brush/brush_tool_state.dart' show CanvasTool;
import 'package:anicel/src/ui/brush/tool_press.dart' show RailToolPress;
import 'package:anicel/src/ui/editor_workspace.dart' show EditorWorkspace;
import 'package:anicel/src/ui/export/export_preset_rail.dart';
import 'package:anicel/src/ui/export/export_settings_modules.dart'
    show exportCelKindLabel;
import 'package:anicel/src/ui/shortcuts/editor_action_registry.dart'
    show EditorActionIds, toolActionIdFor;
import 'package:anicel/src/ui/shortcuts/editor_shortcut_scope.dart'
    show editorActionLabel;
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/text/model_vocabulary.dart';
import 'package:anicel/src/ui/timeline/layer_label_controls.dart'
    show layerKindDisplayName, layerStepLabel;

import '../helpers/rail_group_button.dart';
import 'guide_shortcut_table.dart' show guideHtml;

/// One step of a workflow page: the button whose face heads it ([icon], a
/// widget handle `iconShots` draws as `icon-<handle>.png`), the clicks to
/// make in the app's own words ([paths] — each a run of clicks, one after
/// another), and the feature page that says the rest ([see], a page of every
/// language folder — at its [section] where one is named).
class GuideStep {
  const GuideStep(
    this.id, {
    required this.icon,
    this.under,
    required this.paths,
    required this.see,
    this.section,
  });

  /// The step's name in its page's markers: `<!-- step:<id> -->`.
  final String id;
  final String icon;

  /// The button whose menu holds [icon], pressed for its picture and the
  /// menu shut after — none for a face always on screen.
  final String? under;
  final List<List<String Function()>> paths;
  final String see;

  /// The heading of [see] the link goes to: the one every language's page
  /// gives this id (`## heading :id=<section>`), so the link
  /// lands on it in each — the heading's own words are each language's.
  final String? section;
}

/// A workflow page — `<language>/<page>.md` — and its steps.
class GuideWorkflow {
  const GuideWorkflow(this.page, this.steps);

  final String page;
  final List<GuideStep> steps;
}

String _addLayer() => editorActionLabel(EditorActionIds.layerAdd);

String _layerMark() => AppText.strings.tlLayerMark;

String Function() _stage(LayerProcess stage) =>
    () => stage.labelFor(AppText.language);

String Function() _revise(LayerRevise correction) =>
    () => layerStepLabel(correction);

String Function() _kind(LayerKind kind) => () => layerKindDisplayName(kind);

String _project() => AppText.strings.topStripProject;

String _export() => editorActionLabel(EditorActionIds.fileExport);

/// The three clicks that end in the file window: the project menu's open,
/// and its first row.
final List<String Function()> _openFiles = [
  _project,
  () => editorActionLabel(EditorActionIds.fileOpen),
  () => AppText.strings.menuLabel('file-open', 'Files'),
];

/// The import window's answer for pictures that go on the timeline.
final List<String Function()> _intoNewLayer = [
  () => AppText.strings.imInto,
  () => AppText.strings.imIntoNewLayer,
];

String Function() _exportTab(ExportTab tab) =>
    () => ExportPresetRail.tabLabel(tab);

/// The face of every add button (`Icons.add`): no word to read, in any
/// language.
const _plus = '＋';

/// The kind button of the sample's first cut's camera row — the glyph the
/// storyboard's Camera row wears too.
final _cameraKind =
    'timeline-layer-type-button-${cameraLayerIdForCut(_firstCut).value}';

const _firstCut = CutId('default-cut-1');

/// The words of the cut pill's head, whose menu holds the cut's length.
String _cut() => AppText.strings.tlCut;

/// The words of the frame pill's ＋, which makes an empty block.
String _newFrame() => editorActionLabel(EditorActionIds.frameNewDrawing);

/// The words of the shared Edit, which opens a block's window.
String _edit() => editorActionLabel(EditorActionIds.editInstance);

/// The brush's button on the tool rail, by the name its tooltip reads.
String _brush() =>
    editorActionLabel(toolActionIdFor(const RailToolPress(CanvasTool.brush)));

/// The cut tool's button on the tool rail, likewise.
String _cutTool() =>
    editorActionLabel(toolActionIdFor(const RailToolPress(CanvasTool.cut)));

/// The SE kind's row of the add-layer menu — the face both pages' SE step
/// wears: the storyboard's bar is the timeline's, with only that kind lit.
const _seKind = 'add-layer-kind-se';
const _addLayerMenu = 'timeline-toolbar-add-layer-button';

/// The sub viewer's words, and its button on the right strip — where a
/// reference opens beside the drawing (its group ships under the media
/// pool's).
String _subViewer() => AppText.strings.panelMediaViewerSub;
final _subViewerButton = railGroupButtonKey(
  EditorWorkspace.railGroupId(right: true, slot: 5),
);

/// A picture or a sheet looked at beside the drawing, in the sub viewer.
GuideStep _inTheSubViewer(String id) => GuideStep(
  id,
  icon: _subViewerButton,
  paths: [
    [_subViewer, () => AppText.strings.mediaViewerOpenFile],
  ],
  see: 'media-pool',
);

/// A correction's label — the stage's own correction, on a row or in the
/// export window's filter.
List<String Function()> _labelOf(LayerProcess stage, LayerRevise by) => [
  _stage(stage),
  _revise(by),
];

/// The cut's length, from the cut pill.
final _cutLength = GuideStep(
  'cut-length',
  icon: 'cut-menu-button',
  paths: [
    [_cut, () => editorActionLabel(EditorActionIds.cutEndLine)],
  ],
  see: 'timeline',
);

/// Every block of the row stood on, selected.
final _wholeRow = <String Function()>[
  () => AppText.strings.tlFrame,
  () => editorActionLabel(EditorActionIds.frameSelectRowSpan),
];

/// Every block of the row stood on, set to one length.
GuideStep _wholeRowOnThrees(String id) => GuideStep(
  id,
  icon: 'set-comma-3-button',
  paths: [
    _wholeRow,
    [() => editorActionLabel(EditorActionIds.timelineComma3)],
  ],
  see: 'timeline',
);

/// A synced attach layer over the row stood on, wearing [label]: the
/// corrections' and the keys' alike.
///
/// 🗣️유저 2026-12-20 (the-work-pages-lean-on-sync-attach-rows): 「어태치
/// 싱크 레이어 만들어서 거기에 그림 옮기도록 … 기본적으로는 싱크레이어
/// 활용이야. 6 수정보며 원화도 똑같아」.
GuideStep _syncedAbove(String id, List<String Function()> label) => GuideStep(
  id,
  icon: 'add-layer-attach-above',
  under: _addLayerMenu,
  paths: [
    [
      _addLayer,
      () => editorActionLabel(EditorActionIds.layerAttachSyncedAbove),
    ],
    [_layerMark, ...label],
  ],
  see: 'attach-layers',
);

/// The director's corrections' layer over the layout — drawn on by the one
/// who corrects, filled with what came by the one who draws the keys.
final _correctionLayer = _syncedAbove(
  'correction-layer',
  _labelOf(LayerProcess.layout, LayerRevise.direction),
);

/// A row left with nothing on it, deleted.
final _emptyRow = GuideStep(
  'empty-row',
  icon: 'shared-delete-button',
  paths: [
    [() => editorActionLabel(EditorActionIds.editDelete)],
  ],
  see: 'layers',
);

/// Every drawing of the row stood on, named by its number — what a cel
/// export asks of it: a drawing with no name is the in-between mark.
GuideStep _wholeRowNamed(String id) => GuideStep(
  id,
  icon: 'shared-auto-name-button',
  paths: [
    _wholeRow,
    [() => editorActionLabel(EditorActionIds.editAutoName)],
  ],
  see: 'timeline',
);

/// The conte made from the Conte row's ＋ on the storyboard — the same step
/// on both pages.
final _conteLayer = GuideStep(
  'conte-layer',
  icon: 'timeline-mode-storyboard-button',
  paths: [
    [() => AppText.strings.panelStoryboard],
    [() => conteRowBornName, () => _plus],
  ],
  see: 'conte-layer',
);

/// The workflow pages, in the guide's order — the order the work goes.
///
/// 🗣️유저 2026-12-20 (the-guide-shows-a-director-how-material-comes-in):
/// 「작업순서항목 개편해서 그냥 원화작업도 나눠서 레이아웃작업으로 지정하고,
/// 작업을 위에서부터 순서대로. 맨위에 콘티작업. 다음 레이아웃작업(지금이랑 같은
/// 내용으로 문제없음). 다음 수정작업(방금말한 소재 불러와서 타임라인 배치), 다음
/// 원화작업(LO인 상태의 프로젝트에 수정작업의 그림을 타임라인에 불러와서 배치.
/// 어태치레이어같은거 활용하면서.)」. ↩️Key animation · conte: the key page's
/// steps are the layout page's now — with one more, the drawings' names,
/// without which none of them went out as a cel — and the key page holds
/// new ones under its old address.
///
/// 🗣️I-196-Q1 (유저 2026-12-09): 「큰 항목 기능설명/작업순서 이렇게 나누고
/// 작업순서안에 원화작업/콘티작업 이렇게 두는식」.
///
/// 🗣️I-196 (유저 2026-12-10) — both lists re-ordered as the work goes:
/// 「원화는 용지를 불러와서 배치 후 용지레이어로 설정, 컷 길이 조정, se 대사
/// 프레임 생성해서 배치, 애니메이션 레이어 LO라벨로 만들어서 작업, 북 레이어
/// 이미지로 만들어서 색라벨 BG인거만 확인하고 이거로 작업, 타임시트 용지패널
/// 다루기, 셀 출력 이 흐름이 맞아보여. 콘티작업은 순서만 조정. 2.
/// 콘티레이어에 그리기, 3. 카메라 조정(콘티패널의 카메라쪽은 또 느낌이
/// 다르니 이거도 다뤄야할거같음 설명서페이지에), 4. se 대사 배치, 5.
/// 콘티용지 확인, 내용칸 입력, 6. 출력 이 순서.」 — the storyboard's camera
/// gets a section of its own on the camera page ([GuideStep.section]).
/// ↩️12-07 lists (I-196): key = cel layer · book · paper · cel export; conte
/// = conte layer · camera · drawing on the conte sheet · export.
///
/// What stayed from the owners' check of the 12-07 lists (공통 ·
/// 타임라인/콘티, I-196 12-09 02시): an animation layer is born a Layout one
/// and an image layer an Art one — so the label steps confirm the chip
/// rather than change it —, a cel export takes only the rows that wear its
/// label, the paper is laid under the cels of the stage it is the paper of,
/// the conte is made from the Conte row's ＋ on the storyboard (the layer
/// pill's kinds are the timeline's alone), and a cut's camera is moved on
/// the canvas with the storyboard's Camera row stood on. Checked again on
/// the 12-10 lists (I-196 12-10 23시): 공통 — the paper a cel export
/// applies follows its filter's stage (`paperOfLabel`), so Paper › Layout
/// pairs with the Layout filter, which takes the book's Art rows along
/// (`artLabelPickedBy`), and one picture comes in as an image layer with no
/// label to change; 타임라인/콘티 — the storyboard bar's ＋ adds an SE row
/// alone, a Conte cell stood on picks that cut's conte layer for the brush,
/// and the conte sheet's ACTION cell takes text with its brush off.
final guideWorkflows = [
  GuideWorkflow('workflow-conte', [
    _conteLayer,
    GuideStep(
      'conte-draw',
      icon: 'tool-brush-button',
      paths: [
        [() => AppText.strings.panelStoryboard, () => conteRowBornName],
        [_brush],
      ],
      see: 'conte-layer',
    ),
    GuideStep(
      'cut-camera',
      icon: _cameraKind,
      paths: [
        [() => AppText.strings.panelStoryboard, _kind(LayerKind.camera)],
      ],
      see: 'camera-section',
      section: 'storyboard-camera',
    ),
    GuideStep(
      'conte-se',
      icon: _seKind,
      under: _addLayerMenu,
      paths: [
        [() => AppText.strings.panelStoryboard, _addLayer],
        [_newFrame],
        [_edit, () => AppText.strings.seDialogueLabel],
      ],
      see: 'sound-layers',
    ),
    GuideStep(
      'conte-sheet',
      icon: 'timeline-mode-conte-button',
      paths: [
        [() => AppText.strings.panelConte, () => AppText.strings.cnHeadAction],
      ],
      see: 'sheets',
    ),
    GuideStep(
      'conte-export',
      icon: 'top-strip-project-button',
      paths: [
        [_project, _export, _exportTab(ExportTab.conte)],
      ],
      see: 'export',
    ),
  ]),
  GuideWorkflow('workflow-layout', [
    GuideStep(
      'paper-layer',
      icon: 'top-strip-project-button',
      paths: [
        _openFiles,
        [..._intoNewLayer, () => AppText.strings.imImport],
        [
          _layerMark,
          _stage(LayerProcess.paper),
          _stage(LayerProcess.layout),
        ],
      ],
      see: 'layer-labels',
    ),
    // 🗣️the-key-workflow-page-starts-from-the-conte (유저 2026-12-15): 「1
    // 용지불러오기 2. 작업할 콘티를 뷰어에서 확인 / 콘티레이어 만들어서
    // 뷰어에서 콘티 코마 잘라내서 배치 3. 컷 길이 조정 … 2번을 항목 나누는건
    // 문제없어. 저런 내용만 들어가면되」. The koma is cut in the viewer at its
    // own size and stamped on the canvas (I-14 — 「그걸 캔버스에 배치하는
    // 용도」), so the sub viewer, beside the drawing, is the one it opens in.
    _inTheSubViewer('conte-viewer'),
    _conteLayer,
    GuideStep(
      'conte-koma',
      icon: 'tool-cut-button',
      paths: [
        [() => AppText.strings.panelStoryboard, () => conteRowBornName],
        [_cutTool, _subViewer],
        [() => AppText.strings.panelCanvas],
      ],
      see: 'tools',
    ),
    _cutLength,
    GuideStep(
      'se-line',
      icon: _seKind,
      under: _addLayerMenu,
      paths: [
        [_addLayer, _kind(LayerKind.se)],
        [_newFrame],
        [_edit, () => AppText.strings.seDialogueLabel],
      ],
      see: 'sound-layers',
    ),
    GuideStep(
      'cel-layer',
      icon: 'add-layer-kind-animation',
      under: _addLayerMenu,
      paths: [
        [_addLayer, _kind(LayerKind.animation)],
        [_layerMark, _stage(LayerProcess.layout)],
      ],
      see: 'animation-layers',
    ),
    GuideStep(
      'book-layer',
      icon: 'add-layer-kind-image',
      under: _addLayerMenu,
      paths: [
        [_addLayer, _kind(LayerKind.image)],
        [_layerMark, _stage(LayerProcess.art)],
      ],
      see: 'image-layers',
    ),
    GuideStep(
      'sheet-panel',
      icon: 'panel-tab-timesheet',
      paths: [
        [() => AppText.strings.panelTimesheet],
        [() => AppText.strings.sheetBrushAllow],
      ],
      see: 'sheets',
    ),
    _wholeRowNamed('cel-names'),
    GuideStep(
      'cel-export',
      icon: 'top-strip-project-button',
      paths: [
        [_project, _export, _exportTab(ExportTab.cels)],
        [() => AppText.strings.exLabel, _stage(LayerProcess.layout)],
        [() => AppText.strings.exApply, () => AppText.strings.exPaperLabel],
      ],
      see: 'export',
    ),
  ]),
  GuideWorkflow('workflow-correction', [
    GuideStep(
      'cut-size',
      icon: 'cut-menu-button',
      paths: [
        [_cut, () => editorActionLabel(EditorActionIds.cutCanvasSize)],
      ],
      see: 'canvas-size',
    ),
    // 🗣️유저 2026-12-22: 「수정작업의 임포트쪽, 클립이나 tvpp있으면 그거로
    // 직접 연다고도 써주고」 — first of the three ways the material comes in.
    GuideStep(
      'program-file',
      icon: 'top-strip-project-button',
      paths: [_openFiles],
      see: 'files',
      section: 'other-apps',
    ),
    GuideStep(
      'material-folder',
      icon: 'top-strip-project-button',
      paths: [
        [_project, () => editorActionLabel(EditorActionIds.fileOpenFolder)],
      ],
      see: 'media-pool',
      section: 'import-bundles',
    ),
    GuideStep(
      'material-files',
      icon: 'top-strip-project-button',
      paths: [_openFiles],
      see: 'media-pool',
    ),
    GuideStep(
      'import-window',
      icon: 'top-strip-project-button',
      paths: [
        _intoNewLayer,
        [_layerMark],
        [() => AppText.strings.imImport],
      ],
      see: 'media-pool',
    ),
    _emptyRow,
    _wholeRowOnThrees('timing'),
    _cutLength,
    GuideStep(
      'play',
      icon: 'playback-play-button',
      paths: [
        [() => editorActionLabel(EditorActionIds.playbackToggle)],
      ],
      see: 'playback',
    ),
    _correctionLayer,
    const GuideStep(
      'correction-draw',
      icon: 'tool-brush-button',
      paths: [
        [_brush],
      ],
      see: 'brushes',
    ),
    GuideStep(
      'correction-export',
      icon: 'top-strip-project-button',
      paths: [
        [_project, _export, _exportTab(ExportTab.cels)],
        [
          () => AppText.strings.exLabel,
          ..._labelOf(LayerProcess.layout, LayerRevise.direction),
        ],
        [
          () => AppText.strings.exKinds,
          () => exportCelKindLabel(ExportCelKind.timesheet),
        ],
      ],
      see: 'export',
    ),
  ]),
  GuideWorkflow('workflow-key', [
    GuideStep(
      'open-project',
      icon: 'top-strip-project-button',
      paths: [_openFiles],
      see: 'files',
    ),
    GuideStep(
      'corrections-in',
      icon: 'top-strip-project-button',
      paths: [
        _openFiles,
        [..._intoNewLayer, () => AppText.strings.imImport],
      ],
      see: 'media-pool',
    ),
    _correctionLayer,
    _emptyRow,
    _syncedAbove('key-layer', [_stage(LayerProcess.key)]),
    GuideStep(
      'key-onion',
      icon: 'rail-onion-skin-button',
      paths: [
        [() => editorActionLabel(EditorActionIds.onionSkinToggle)],
      ],
      see: 'onion-skin',
    ),
    const GuideStep(
      'key-draw',
      icon: 'tool-brush-button',
      paths: [
        [_brush],
      ],
      see: 'brushes',
    ),
    GuideStep(
      'key-export',
      icon: 'top-strip-project-button',
      paths: [
        [_project, _export, _exportTab(ExportTab.cels)],
        [() => AppText.strings.exLabel, _stage(LayerProcess.key)],
      ],
      see: 'export',
    ),
  ]),
];

/// Every workflow step, page after page.
Iterable<GuideStep> get workflowSteps =>
    guideWorkflows.expand((workflow) => workflow.steps);

const _stepOpen = '<!-- step:';
const _stepClose = '<!-- /step -->';

/// Re-writes every step of every workflow page in [language] under
/// [guideRoot]. ⛔A page, a step's markers or a linked page that is missing
/// is an error, as is a marker no step answers: a step that silently stops
/// being written is the stale page this exists to end.
void writeWorkflowSteps(String guideRoot, AppLanguage language) {
  final before = AppText.settings.value;
  AppText.settings.value = AppLanguageSettings(
    programLanguage: language,
    notationLanguage: language,
  );
  try {
    for (final workflow in guideWorkflows) {
      final page = File('$guideRoot/${language.name}/${workflow.page}.md');
      if (!page.existsSync()) {
        throw StateError('${page.path}: no workflow page to write');
      }
      page.writeAsStringSync(
        _withSteps(page, workflow, guideRoot, language),
      );
    }
  } finally {
    AppText.settings.value = before;
  }
}

String _withSteps(
  File page,
  GuideWorkflow workflow,
  String guideRoot,
  AppLanguage language,
) {
  final text = page.readAsStringSync();
  final steps = {for (final step in workflow.steps) step.id: step};
  final out = StringBuffer();
  final written = <String>{};
  var at = 0;
  while (true) {
    final open = text.indexOf(_stepOpen, at);
    if (open < 0) {
      break;
    }
    final openEnd = text.indexOf('-->', open);
    final close = text.indexOf(_stepClose, open);
    if (openEnd < 0 || close < 0) {
      throw StateError('${page.path}: a step marker at $open is not closed');
    }
    final id = text.substring(open + _stepOpen.length, openEnd).trim();
    final step = steps[id];
    if (step == null) {
      throw StateError('${page.path}: no step $id in ${workflow.page}');
    }
    out
      ..write(text.substring(at, openEnd + '-->'.length))
      ..write('\n${_stepLine(step, guideRoot, language)}\n');
    written.add(id);
    at = close;
  }
  out.write(text.substring(at));
  final missing = steps.keys.where((id) => !written.contains(id));
  if (missing.isNotEmpty) {
    throw StateError('${page.path}: no markers for the steps $missing');
  }
  return out.toString();
}

/// One step as the page shows it: the button's face, the clicks in bold —
/// `›` between the clicks of a run, `·` between runs — and the feature page
/// by its own title, or its section by that heading's words.
String _stepLine(GuideStep step, String guideRoot, AppLanguage language) {
  final runs = [
    for (final path in step.paths)
      path.map((word) => '**${guideHtml(word())}**').join(' › '),
  ].join(' · ');
  final lang = language.name;
  final section = step.section;
  final link = section == null
      ? '[${_titleOf(guideRoot, lang, step.see)}](/$lang/${step.see})'
      : '[${_headingOf(guideRoot, lang, step.see, section)}]'
            '(/$lang/${step.see}?id=$section)';
  return "![](img/icon-${step.icon}.png ':class=icon :no-zoom') $runs "
      '→ $link';
}

/// The lines of `<lang>/<page>.md`. ⛔A step that links to a page that is
/// not there is an error.
List<String> _pageLines(String guideRoot, String lang, String page) {
  final file = File('$guideRoot/$lang/$page.md');
  if (!file.existsSync()) {
    throw StateError('${file.path}: a step links to a page that is not there');
  }
  return file.readAsLinesSync();
}

/// The first heading of `<lang>/<page>.md` — the words its own menu entry
/// reads.
String _titleOf(String guideRoot, String lang, String page) {
  for (final line in _pageLines(guideRoot, lang, page)) {
    if (line.startsWith('# ')) {
      return line.substring(2).trim();
    }
  }
  throw StateError(
    '$guideRoot/$lang/$page.md: no heading to name the link by',
  );
}

/// The words of the heading of `<lang>/<page>.md` that carries
/// `:id=<section>`, the id left off.
String _headingOf(String guideRoot, String lang, String page, String section) {
  final id = ':id=$section';
  for (final line in _pageLines(guideRoot, lang, page)) {
    if (line.startsWith('#') && line.trimRight().endsWith(id)) {
      final words = line.trimRight();
      return words
          .substring(0, words.length - id.length)
          .replaceFirst(RegExp('^#+'), '')
          .trim();
    }
  }
  throw StateError('$guideRoot/$lang/$page.md: no heading carries $id');
}
