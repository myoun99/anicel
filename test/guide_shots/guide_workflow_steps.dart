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
import 'package:anicel/src/models/export_spec.dart' show ExportTab;
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/layer_process.dart';
import 'package:anicel/src/services/editing/default_cut_helpers.dart'
    show cameraLayerIdForCut;
import 'package:anicel/src/services/editing/default_layer_helpers.dart'
    show conteRowBornName;
import 'package:anicel/src/ui/export/export_preset_rail.dart';
import 'package:anicel/src/ui/shortcuts/editor_action_registry.dart'
    show EditorActionIds;
import 'package:anicel/src/ui/shortcuts/editor_shortcut_scope.dart'
    show editorActionLabel;
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/text/model_vocabulary.dart';
import 'package:anicel/src/ui/timeline/layer_label_controls.dart'
    show layerKindDisplayName;

import 'guide_shortcut_table.dart' show guideHtml;

/// One step of a workflow page: the button whose face heads it ([icon], a
/// widget handle `iconShots` draws as `icon-<handle>.png`), the clicks to
/// make in the app's own words ([paths] — each a run of clicks, one after
/// another), and the feature page that says the rest ([see], a page of every
/// language folder).
class GuideStep {
  const GuideStep(
    this.id, {
    required this.icon,
    this.under,
    required this.paths,
    required this.see,
  });

  /// The step's name in its page's markers: `<!-- step:<id> -->`.
  final String id;
  final String icon;

  /// The button whose menu holds [icon], pressed for its picture and the
  /// menu shut after — none for a face always on screen.
  final String? under;
  final List<List<String Function()>> paths;
  final String see;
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

String Function() _kind(LayerKind kind) => () => layerKindDisplayName(kind);

String _project() => AppText.strings.topStripProject;

String _export() => editorActionLabel(EditorActionIds.fileExport);

String Function() _exportTab(ExportTab tab) =>
    () => ExportPresetRail.tabLabel(tab);

/// The face of every add button (`Icons.add`): no word to read, in any
/// language.
const _plus = '＋';

/// The sample's first row — guide_shots' ball layer — whose label chip
/// stands for every row's.
const _labelChip = 'timeline-layer-mark-default-layer-1';

/// The kind button of the sample's first cut's camera row — the glyph the
/// storyboard's Camera row wears too.
final _cameraKind =
    'timeline-layer-type-button-${cameraLayerIdForCut(_firstCut).value}';

const _firstCut = CutId('default-cut-1');

/// The workflow pages, in the guide's order.
///
/// 🗣️I-196-Q1 (유저 2026-12-09): 「큰 항목 기능설명/작업순서 이렇게 나누고
/// 작업순서안에 원화작업/콘티작업 이렇게 두는식」. The key-animation steps
/// are the user's own list (I-196, 12-07: 「일반셀레이어는 뭘로하고, 북
/// 레이어는 이걸로 만들고, 용지레이어 이렇게 설정하고, 그리고, 셀출력
/// 이렇게하면 된다」), checked against the code by the layers' owner
/// (공통, I-196 12-09 02시): the Key label is a step of its own — an
/// animation layer is born a Layout one, and a cel export takes only the
/// rows that wear its label —, the book is an image layer, born Art and so
/// a book with no label step, and the paper is laid under the cels of the
/// stage it is the paper of. The conte steps are the user's list too
/// (12-07: 「콘티레이어를 어떻게 만들고 … 컷별로 카메라 지정해서
/// 콘티용지패널에서 어떻게 되고? 거기서 출력까지?」), checked by the
/// storyboard's owner (타임라인/콘티, I-196 12-09 02시): the conte is made
/// from the Conte row's ＋ on the storyboard — the layer pill's kinds are
/// the timeline's alone —, a cut's camera is moved on the canvas with the
/// storyboard's Camera row stood on, and the conte sheet takes a stroke
/// only with its brush allowed.
final guideWorkflows = [
  GuideWorkflow('workflow-key', [
    GuideStep(
      'cel-layer',
      icon: 'timeline-toolbar-add-layer-button',
      paths: [
        [_addLayer],
        [_layerMark, _stage(LayerProcess.key)],
      ],
      see: 'animation-layers',
    ),
    GuideStep(
      'book-layer',
      icon: 'add-layer-kind-image',
      under: 'timeline-toolbar-add-layer-menu',
      paths: [
        [_addLayer, _kind(LayerKind.image)],
      ],
      see: 'image-layers',
    ),
    GuideStep(
      'paper-layer',
      icon: _labelChip,
      paths: [
        [_addLayer],
        [_layerMark, _stage(LayerProcess.paper), _stage(LayerProcess.key)],
      ],
      see: 'layer-labels',
    ),
    GuideStep(
      'cel-export',
      icon: 'top-strip-project-button',
      paths: [
        [_project, _export, _exportTab(ExportTab.cels)],
        [() => AppText.strings.exLabel, _stage(LayerProcess.key)],
        [() => AppText.strings.exApply, () => AppText.strings.exPaperLabel],
      ],
      see: 'export',
    ),
  ]),
  GuideWorkflow('workflow-conte', [
    GuideStep(
      'conte-layer',
      icon: 'timeline-mode-storyboard-button',
      paths: [
        [() => AppText.strings.panelStoryboard],
        [() => conteRowBornName, () => _plus],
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
    ),
    GuideStep(
      'conte-paper',
      icon: 'timeline-mode-conte-button',
      paths: [
        [() => AppText.strings.panelConte],
        [() => AppText.strings.sheetBrushAllow],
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
/// by its own title.
String _stepLine(GuideStep step, String guideRoot, AppLanguage language) {
  final runs = [
    for (final path in step.paths)
      path.map((word) => '**${guideHtml(word())}**').join(' › '),
  ].join(' · ');
  final lang = language.name;
  return "![](img/icon-${step.icon}.png ':class=icon :no-zoom') $runs "
      '→ [${_titleOf(guideRoot, lang, step.see)}](/$lang/${step.see})';
}

/// The first heading of `<lang>/<page>.md` — the words its own menu entry
/// reads.
String _titleOf(String guideRoot, String lang, String page) {
  final file = File('$guideRoot/$lang/$page.md');
  if (!file.existsSync()) {
    throw StateError('${file.path}: a step links to a page that is not there');
  }
  for (final line in file.readAsLinesSync()) {
    if (line.startsWith('# ')) {
      return line.substring(2).trim();
    }
  }
  throw StateError('${file.path}: no heading to name the link by');
}
