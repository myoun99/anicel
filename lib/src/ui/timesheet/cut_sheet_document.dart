import '../../models/app_frame_grid_settings.dart';
import '../../models/cut.dart';
import '../../models/cut_edges.dart';
import '../../models/import/import_warning.dart' show ImportWarning;
import '../../models/layer.dart' show Layer;
import '../../models/project.dart';
import '../../models/sheet_sources.dart';
import '../../models/camera_instruction.dart' show CameraInstructionSet;
import '../../models/exposure_instruction.dart' show StrengthWords;
import '../../models/sheet_form_sample.dart';
import '../../models/timesheet_document.dart';
import '../../models/user_sheet_form.dart';
import '../../models/xdts_viewer_sheet.dart' show xdtsViewerFps;
import '../../models/xdts_sheet_half.dart';
import '../../services/commands/link_mirror.dart';
import '../../services/export/digital_sheet_terms.dart'
    show digitalSheetMissesOf;
import '../../services/export/tdts_builder.dart';
import '../../services/export/xdts_builder.dart';
import '../conte/conte_sheet_builder.dart';
import '../conte/conte_words_in.dart';
import '../editor_session_manager.dart';
import '../text/app_strings.dart';

/// The word an O.L prints as on a sheet: the NOTATION language's (F-229).
String sheetOlWord(EditorSessionManager session) => AppStrings.of(
  session.languageSettings.value.notationLanguage,
).tlTransitionCutOl;

/// The words a direction block's strength prints as on a sheet — the
/// NOTATION language's (🗣️I-225-Q3: 「이름 뒤 괄호, 시트 표기 언어로」).
StrengthWords sheetStrengthWords(EditorSessionManager session) =>
    AppStrings.of(
      session.languageSettings.value.notationLanguage,
    ).instructionStrengthWord;

/// The words every paper form writes its fixed lines in — the conte's and
/// the timesheet's alike — in the NOTATION language.
PaperWords paperWords(EditorSessionManager session) => (
  ol: sheetOlWord(session),
  wholeCut: AppStrings.of(
    session.languageSettings.value.notationLanguage,
  ).cnWholeCut,
);

/// THE sheet [cut] prints, wherever it prints — the timesheet panel and the
/// export alike. [cutStartFrame] is where its conte starts on the active
/// track, the axis the track's SE rows and transitions are read on.
///
/// 🚨One function because the two gathered their inputs apart, and the
/// export's gathering stopped short: its sheets printed no O.L and no
/// のりしろ length while the panel printed both
/// (export-sheet-lacks-transitions, 2026-09-30).
TimesheetDocument cutSheetDocument(
  EditorSessionManager session, {
  required Cut cut,
  required int cutStartFrame,
  bool dataSheet = false,
}) {
  final track = session.activeTrack;
  return TimesheetDocument.fromCut(
    cut: cut,
    projectName: session.repository.requireProject().name,
    fps: session.projectSettings.projectFps,
    info: session.timesheetInfo,
    instructionDefById: session.camera.cameraInstructionSet.defById,
    strengthWords: sheetStrengthWords(session),
    trackSeLayers: track.seLayers,
    cutStartFrame: cutStartFrame,
    cutEdges: CutEdges.of(track.cuts),
    transitionSpans: session.transitions.activeTrackTransitionSpans,
    transitionLayer: _transitionRowOn(
      session,
      cut,
      cutStartFrame,
      olWord: sheetOlWord(session),
    ),
    dataSheet: dataSheet,
    unnamedMark: AppFrameGridSettings.settings.value.unnamedMark,
    fixedLinesOfPages: (pages) {
      final words = conteWordsIn(
        session.languageSettings.value.notationLanguage,
      );
      return [
        for (final lines in sheetPageFixedLines(
          session.repository.requireProject(),
          cut,
          pages: pages,
          words: paperWords(session),
        ))
          lines.runOnIn(words),
      ];
    },
    linkedCuts: sheetLinkedCutNames(session.repository.requireProject(), cut),
  );
}

/// The transition row as [cut]'s sheets have it, printed or digital — D31: it
/// prints when its own timesheet flag is on, through the SESSION'S cut-view
/// projection (one walk for the sheet and the cut timeline's row; spans
/// re-keyed to this cut's local axis), MINUS the D26-refused crossing fades
/// (the sheet prints only what applies — the row keeps them for the warning
/// to sit on). Off = the slot stays blank form space, the camera column's
/// own precedent.
Layer? _transitionRowOn(
  EditorSessionManager session,
  Cut cut,
  int cutStartFrame, {
  String? olWord,
}) => session.activeTrack.transitionLayer.onTimesheet
    ? session.transitions.trackTransitionSheetLayerFor(
        cutStart: cutStartFrame,
        duration: cut.duration,
        olWord: olWord,
      )
    : null;

/// THE sheet a company's paper is fitted under: its sample cut
/// ([sheetFormSample], 🗣️I-197-Q4) — a cut of no project, so no track's
/// rows, transitions or work words, headed by the paper's name at the
/// viewer's frame rate, its camera writings the standard set's.
TimesheetDocument sampleSheetDocument(
  UserSheetForm form, {
  required SheetSampleWords words,
}) {
  final sample = sheetFormSample(form, words: words);
  return TimesheetDocument.fromCut(
    cut: sample.cut,
    projectName: form.name,
    fps: xdtsViewerFps,
    trackSeLayers: sample.seLayers,
    instructionDefById: CameraInstructionSet.standard.defById,
  );
}

/// The cuts [cut] is 겸용 with, by name, as its sheet's header writes them
/// (F-558) — what [cutSheetDocument] prints, and what the timesheet panel
/// reprints on: a rename of one on another track leaves [cut] and its
/// track the very objects they were.
///
/// Bare names, as the cut's own number above them — never `writtenCutName`'s
/// `c265`: 유저's F-558 sketch wrote 312 · 265 · 266 under the box's カット,
/// which already says they are cuts. A line has no such box, so the conte's
/// cell writes `겸용 c98,c102` (F-531 · F-229).
List<String> sheetLinkedCutNames(Project project, Cut cut) => [
  for (final other in LinkedCutGroups(project).of(cut))
    if (other.id != cut.id) other.name,
];

/// THE XDTS [cut] exports: the digital rendering of the projection its
/// printed sheet reads (`SheetSources`), handed the same track rows on the
/// same axis as [cutSheetDocument] hands it — the two sheets must read one
/// story. In a cut an O.L arrives into, that is the のりしろ before its
/// conte: the DIALOG tracks count from its own frame 0, as its cel tracks
/// do (I-73-ol-sheet-columns). It is two files, its sheet's two blocks
/// ([half]).
String cutXdtsContent(
  EditorSessionManager session, {
  required Cut cut,
  required XdtsSheetHalf half,
  required int cutStartFrame,
}) => buildXdtsContent(
  cut: _asDigitalSheetsHaveIt(session, cut),
  half: half,
  cutLabel: cut.name,
  unnamedMark: AppFrameGridSettings.settings.value.unnamedMark,
  instructionDefById: session.camera.cameraInstructionSet.defById,
  strengthWords: sheetStrengthWords(session),
  trackSeLayers: session.activeTrack.seLayers,
  cutStartFrame: cutStartFrame,
  transitionSpans: session.transitions.activeTrackTransitionSpans,
  transitionRow: _transitionRowOn(session, cut, cutStartFrame),
  cameraSize: session.repository.requireProject().cameraSize,
);

/// [cut] short of the drawings its digital sheets have nothing to say of
/// ([withoutUnsaidDrawings]).
Cut _asDigitalSheetsHaveIt(EditorSessionManager session, Cut cut) =>
    cut.copyWith(
      layers: [
        for (final row in cut.layers)
          withoutUnsaidDrawings(
            row,
            holdsAPicture: (cel) =>
                session.layerStack.celHoldsAPicture(cut, row.id, cel),
          ),
      ],
    );

/// What [cut]'s XDTS says in words the Toei's program does not know
/// ([xdtsMissesOf]) — its two halves write the same directions.
Set<ImportWarning> cutXdtsMisses(
  EditorSessionManager session, {
  required Cut cut,
  required int cutStartFrame,
}) {
  final sources = _cutSheetSources(session, cut, cutStartFrame);
  return digitalSheetMissesOf(
    [
      ?_transitionRowOn(session, cut, cutStartFrame),
      ...sources.instructionLayers,
    ],
    duration: sources.drawnFrameCount,
    defById: session.camera.cameraInstructionSet.defById,
    says: xdtsMissesOf(cut.name),
  );
}

/// What [cut]'s sheet is projected off, with the same track rows on the same
/// axis as its XDTS is handed them ([cutXdtsContent]).
SheetSources _cutSheetSources(
  EditorSessionManager session,
  Cut cut,
  int cutStartFrame,
) => SheetSources.of(
  cut: cut,
  trackSeLayers: session.activeTrack.seLayers,
  cutStartFrame: cutStartFrame,
  transitionSpans: session.transitions.activeTrackTransitionSpans,
);

/// THE TDTS [cuts] export — a cut's, or its 겸용 group's in track order: one
/// file of a sheet each ([tdtsFileContent]), both its blocks read off the
/// projection its XDTS reads ([cutXdtsContent]), with the episode, the title
/// and the books its printed sheet's header and columns write
/// ([cutSheetDocument]).
/// [onLeftOut] is told what of them the format has no place for.
String cutsTdtsContent(
  EditorSessionManager session, {
  required List<Cut> cuts,
  required int Function(Cut cut) cutStartFrameOf,
  void Function(Iterable<ImportWarning> leftOut)? onLeftOut,
}) => tdtsFileContent(
  cutsTdtsSheets(
    session,
    cuts: cuts,
    cutStartFrameOf: cutStartFrameOf,
    onLeftOut: onLeftOut,
  ),
);

/// The sheets [cutsTdtsContent] writes a file of — what goes into a file
/// handed over, each as a tab (`TdtsHandedOver`).
List<Map<String, dynamic>> cutsTdtsSheets(
  EditorSessionManager session, {
  required List<Cut> cuts,
  required int Function(Cut cut) cutStartFrameOf,
  void Function(Iterable<ImportWarning> leftOut)? onLeftOut,
}) => [
  for (final cut in cuts)
    tdtsTimeSheet(
      cut: _asDigitalSheetsHaveIt(session, cut),
      cutLabel: cut.name,
      episode: session.timesheetInfo.episode,
      title: session.timesheetInfo.titleOr(
        session.repository.requireProject().name,
      ),
      unnamedMark: AppFrameGridSettings.settings.value.unnamedMark,
      bookNamesShortened: session.timesheetInfo.sheetBookNamesShortened,
      instructionDefById: session.camera.cameraInstructionSet.defById,
      trackSeLayers: session.activeTrack.seLayers,
      cutStartFrame: cutStartFrameOf(cut),
      transitionSpans: session.transitions.activeTrackTransitionSpans,
      transitionRow: _transitionRowOn(session, cut, cutStartFrameOf(cut)),
      cameraSize: session.repository.requireProject().cameraSize,
      onLeftOut: onLeftOut,
    ),
];

/// How many rows [cut]'s sheet runs — its XDTS's duration, read off the
/// same projection with the same track rows ([cutXdtsContent]): the conte
/// 尺 and the のりしろ an O.L asks of either side. What a cut's AE comps run
/// (ae-script-export).
int cutSheetFrameCount(
  EditorSessionManager session, {
  required Cut cut,
  required int cutStartFrame,
}) => _cutSheetSources(session, cut, cutStartFrame).drawnFrameCount;
