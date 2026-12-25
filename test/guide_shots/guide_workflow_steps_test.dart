// The workflow pages' writer (guide_workflow_steps.dart), on a guide folder
// of its own: what it writes between a step's markers, and what it refuses.
// The guide run itself is skipped in the suite (guide_shots.dart); this is
// the part of it a broken writer shows in.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/app_language.dart';
import 'package:anicel/src/ui/text/app_strings.dart';

import '../helpers/project_scratch_folder.dart' show deleteAfterSessionEnds;
import 'guide_workflow_steps.dart';

void main() {
  late Directory guide;

  /// `ko/<name>.md` holding [text].
  void page(String name, String text) =>
      File('${guide.path}/ko/$name.md').writeAsStringSync(text);

  /// The workflow page [name], with a marker for each of [steps] and a word
  /// already where each step's line goes.
  void workflowPage(List<String> steps, {String name = 'workflow-layout'}) =>
      page(name, [
        '# $name',
        for (final step in steps) ...[
          '## $step',
          '<!-- step:$step -->',
          'stale',
          '<!-- /step -->',
        ],
        'kept',
      ].join('\n'));

  const layoutSteps = [
    'paper-layer',
    'conte-viewer',
    'conte-layer',
    'conte-koma',
    'cut-length',
    'se-line',
    'cel-layer',
    'book-layer',
    'sheet-panel',
    'cel-names',
    'cel-export',
  ];
  const correctionSteps = [
    'cut-size',
    'program-file',
    'material-folder',
    'material-files',
    'import-window',
    'empty-row',
    'timing',
    'cut-length',
    'play',
    'correction-layer',
    'correction-draw',
    'correction-export',
  ];
  const keySteps = [
    'open-project',
    'corrections-in',
    'correction-layer',
    'empty-row',
    'key-layer',
    'key-onion',
    'key-draw',
    'key-export',
  ];
  const conteSteps = [
    'conte-layer',
    'conte-draw',
    'cut-camera',
    'conte-se',
    'conte-sheet',
    'conte-export',
  ];

  setUp(() {
    guide = Directory.systemTemp.createTempSync('anicel-guide-steps');
    deleteAfterSessionEnds(guide);
    Directory('${guide.path}/ko').createSync();
    for (final linked in [
      'animation-layers',
      'image-layers',
      'layer-labels',
      'timeline',
      'sound-layers',
      'sheets',
      'export',
      'conte-layer',
      'tools',
      'canvas-size',
      'layers',
      'playback',
      'attach-layers',
      'brushes',
      'onion-skin',
    ]) {
      page(linked, '# $linked title\n\nbody');
    }
    page(
      'media-pool',
      '# media-pool title\n\n## a folder as a bundle :id=import-bundles\n\nbody',
    );
    page(
      'files',
      '# files title\n\n### from other programs :id=other-apps\n\nbody',
    );
    page(
      'camera-section',
      '# camera-section title\n\n## the camera\n\n'
          "## the storyboard's camera :id=storyboard-camera\n\nbody",
    );
    workflowPage(conteSteps, name: 'workflow-conte');
    workflowPage(correctionSteps, name: 'workflow-correction');
    workflowPage(keySteps, name: 'workflow-key');
    final before = AppText.settings.value;
    AppText.settings.value = const AppLanguageSettings(
      programLanguage: AppLanguage.en,
      notationLanguage: AppLanguage.en,
    );
    addTearDown(() => AppText.settings.value = before);
  });

  String written([String name = 'workflow-layout']) =>
      File('${guide.path}/ko/$name.md').readAsStringSync();

  void write() => writeWorkflowSteps(guide.path, AppLanguage.ko);

  /// An error that names the page to mend first, by its whole path: a
  /// release asks for the pages' places before it draws a picture, and
  /// reads the page's name off this line (release_round.sh, guide_places).
  Matcher refusalOf(String name) => throwsA(
    isA<StateError>().having(
      (error) => error.message,
      'message',
      startsWith('${guide.path}/ko/$name.md: '),
    ),
  );

  test('a step is its button face, its clicks in the page language and its '
      'page by that page\'s title, between its markers', () {
    workflowPage(layoutSteps);
    write();
    final ko = AppStrings.of(AppLanguage.ko);
    final text = written();
    expect(text, isNot(contains('stale')));
    expect(text, endsWith('<!-- /step -->\nkept'));
    expect(
      text,
      contains(
        '<!-- step:cel-export -->\n'
        "![](img/icon-top-strip-project-button.png ':class=icon :no-zoom') "
        '**${ko.topStripProject}** › ',
      ),
    );
    expect(text, contains('**${ko.tlLayerMark}** › '));
    // The conte is opened in the SUB viewer, beside the picture: its panel
    // is cut out at the viewer's own size and stamped on the canvas (I-14).
    expect(
      text,
      contains(
        '**${ko.panelMediaViewerSub}** › **${ko.mediaViewerOpenFile}**',
      ),
    );
    expect(
      text,
      contains(' → [export title](/ko/export)\n<!-- /step -->'),
    );
    for (final page in const [
      'workflow-conte',
      'workflow-correction',
      'workflow-key',
    ]) {
      expect(written(page), isNot(contains('stale')), reason: page);
    }
    // A correction is drawn and sent back under its stage's own correction
    // — the label its export filters by.
    expect(
      '› **연출**'.allMatches(written('workflow-correction')),
      hasLength(2),
    );
    // The program language is put back as it was.
    expect(AppText.settings.value.programLanguage, AppLanguage.en);
  });

  test('written twice, the page is the same', () {
    workflowPage(layoutSteps);
    write();
    final once = written();
    write();
    expect(written(), once);
  });

  test('a step with no markers in its page is an error', () {
    workflowPage(layoutSteps.skip(1).toList());
    expect(write, refusalOf('workflow-layout'));
  });

  test('a marker no step answers is an error', () {
    workflowPage([...keySteps, 'no-such-step']);
    expect(write, refusalOf('workflow-layout'));
  });

  test('a workflow page that is not there is an error', () {
    workflowPage(layoutSteps);
    File('${guide.path}/ko/workflow-conte.md').deleteSync();
    expect(write, refusalOf('workflow-conte'));
  });

  test('a step with a section links to that heading by its own words', () {
    workflowPage(layoutSteps);
    write();
    expect(
      written('workflow-conte'),
      contains(
        " → [the storyboard's camera]"
        '(/ko/camera-section?id=storyboard-camera)\n<!-- /step -->',
      ),
    );
  });

  test('a section no heading of its page carries is an error', () {
    workflowPage(layoutSteps);
    page('camera-section', '# camera-section title\n\n## the camera');
    expect(write, refusalOf('camera-section'));
  });

  test('a step linking to a page that is not there is an error', () {
    workflowPage(layoutSteps);
    File('${guide.path}/ko/export.md').deleteSync();
    expect(write, refusalOf('export'));
  });
}
