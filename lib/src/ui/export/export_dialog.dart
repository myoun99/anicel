import 'dart:async';
import '../timesheet/timesheet_ink_layer.dart' show timesheetInkWindows;
import 'dart:convert' show utf8;
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data' show Int16List;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show setEquals;
import 'package:flutter/material.dart';
import 'package:gpu_engine/gpu_engine.dart' show GpuRefused, GpuShown;

import '../../core/path_names.dart';
import '../../core/set_toggle.dart';
import '../../native/share_sheet.dart';
import '../../models/kept_span.dart';
import '../../models/canvas_size.dart';
import '../../models/cut.dart';
import '../../models/export_format_selection.dart';
import '../../models/export_preset.dart';
import '../../core/display_filter.dart' show PictureLanding;
import '../../models/export_spec.dart';
import '../../models/import/import_warning.dart'
    show ImportWarning, tdtsHandedOverLacks;
import '../../services/brush_frame_store.dart' show CelRead;
import '../../services/camera_path.dart' show CameraPath;
import '../../services/export/tdts_builder.dart'
    show tdtsFileContent, tdtsSheetsCalled;
import '../../services/export/ae_script.dart' show AeScript, writeAeScript;
import '../../services/export/xdts_viewer_ink.dart';
import '../../models/timesheet_sheet_kind.dart';
import '../../models/xdts_sheet_form.dart';
import '../../models/xdts_sheet_half.dart';
import '../../models/xdts_viewer_sheet.dart';
import '../sheet/sheet_image_cache.dart' show SheetImageRun, readSheetImage;
import '../../services/persistence/app_export_settings.dart';
import '../../services/persistence/app_export_settings_store.dart';
import '../../services/persistence/folder_grant.dart' show FolderGrant;
import '../../services/persistence/provider_documents.dart'
    show ProviderDocument;
import '../../services/persistence/session_scratch.dart';
import '../editor_session_manager.dart';
import '../ui_scaled_outbound.dart' show placeOnThePlatform;
import '../frame_shots.dart' show pictureOfLaid;
import '../panel_pictures.dart';
import '../text/place_lines.dart' show cutNameWritten, refusedPlaceLine;
import '../../models/export_overrides.dart';
import '../../models/held_blocks.dart' show FrameSpan;
import '../../models/layer.dart';
import '../../models/layer_id.dart';
import '../../models/project.dart';
import '../../models/storyboard_timeline_layout.dart';
import '../../models/app_language.dart';
import '../../models/bitmap_surface.dart';
import '../../models/brush_frame_key.dart';
import '../../models/cel_photo.dart';
import '../../models/conte/conte_ink_windows.dart';
import '../../models/conte/conte_words.dart';
import '../../models/conte/conte_page_marks.dart'
    show contePictureOf, contePictureRenderWidth;
import '../../models/conte/conte_sheet_layout.dart';
import '../../models/sheet_marks.dart' show SheetPictureKey;
import '../../models/sheet_paint_layer.dart';
import '../../models/conte/conte_sheet_source.dart';
import '../envelope/cut_envelope_ink.dart';
import '../../models/envelope/cut_envelope_layout.dart';
import '../../models/envelope/cut_envelope_presets.dart';
import '../canvas/flip_hud_controller.dart';
import '../canvas/guide_overlay.dart' show guideColorOf;
import '../import/import_warnings_notice.dart';
import '../conte/conte_picture_ink.dart' show contePicturesOverInkIn;
import '../conte/conte_sheet_builder.dart';
import '../conte/conte_words_in.dart';
import '../envelope/cut_envelope_builder.dart';
import '../widgets/ellipsis_text.dart';
import '../widgets/overflow_scrollers.dart';
import '../widgets/preview_beside_or_above.dart';
import '../widgets/quiet_line.dart';
import 'export_envelope_render.dart';
import 'conte_pdf_pictures.dart';
import 'conte_pdf_writer.dart';
import 'ae_script_plan.dart';
import 'export_audio_mix.dart';
import 'export_cel_group_plan.dart';
import 'export_document_sheet.dart' show ExportSheetPage, xdtsHalfWord;
import 'export_cels_board.dart';
import 'export_cels_stack.dart';
import 'export_cels_standing.dart';
import 'export_conte_render.dart';
import 'export_cels_selection.dart';
import '../../models/layer_kind.dart';
import '../../models/layer_mark.dart';
import '../../services/commands/link_mirror.dart'
    show linkedCutSiblings;
import '../brush/sheet_canvas_panel.dart' show sheetBrushSwitch;
import '../sheet/paper_editing.dart';
import '../shortcuts/editor_action_registry.dart'
    show EditorActionIds, sheetMoveOf;
import '../shortcuts/editor_key_funnel.dart';
import '../shortcuts/sheet_arrow.dart' show SheetArrowTurn;
import '../sliced_value_listenable_builder.dart';
import '../timeline/layer_label_controls.dart';
import '../timeline/memo_token.dart' show ByIdentity;
import '../timeline/timeline_cell_style.dart' show timelineTextOnColor;
import 'export_paper_panel.dart';
import '../widgets/page_turn_bar.dart' show viewerPage;
import '../widgets/panel_flyout.dart';
import '../widgets/settings_rows.dart';
import 'export_cut_grid.dart';
import 'export_format_availability.dart';
import 'export_frame_renderer.dart';
import 'frame_image_file.dart';
import 'frames_of_pictures.dart';
import 'export_job.dart';
import 'export_plan.dart';
import 'export_preset_rail.dart';
import 'export_preview_document.dart';
import 'export_preview_panel.dart';
import 'export_queue_column.dart';
import 'export_settings_modules.dart';
import 'export_simple_cels_plan.dart';
import 'export_timesheet_render.dart';
import 'png_sequence_export_service.dart';
import 'sheet_ink_picture.dart';
import 'sheet_strata_rows.dart';
import 'still_image_encoders.dart';
import 'video_export_service.dart';
import '../../models/cut_id.dart';
import '../../models/cut_position.dart';
import '../../models/timesheet_document.dart';
import '../../models/timesheet_words.dart';
import '../timesheet/timesheet_document_painter.dart'
    show TimesheetDocumentLayout;
import '../timesheet/cut_sheet_document.dart';
import '../timesheet/timesheet_words_in.dart';
import '../widgets/app_window.dart';
import '../dialogs/app_confirm_dialog.dart';
import '../dialogs/display_settings_section.dart' show CameraLookRow;
import '../dialogs/folder_pick_flow.dart';
import '../dialogs/refused_frame_window.dart';
import '../dialogs/unread_cel_window.dart'
    show askOfAnUnreadCel, unreadCelWhyWords;
import 'tdts_handed_over.dart';
import '../../native/engine_refusals.dart' show RefusedPlace;
import 'refused_frames_of_a_run.dart';
import 'unread_cels_of_a_run.dart';
import '../text/app_face.dart';
import '../text/app_strings.dart';
import '../text/label_words_scope.dart';
import '../text/model_vocabulary.dart' show LayerMarkWords;
import '../text/imported_fonts.dart' show ImportedFonts, LetterFaceFile;
import '../text/printed_letter_faces.dart' show leftOutOfPrint;
import '../input/control_press_claim.dart';
import '../theme/app_theme.dart' show AppColors, AppCursors, AppShapes;
import '../widgets/cursor_notice.dart';
import '../widgets/pill_strip.dart';
import '../widgets/transport_bar.dart' show TransportRange;

/// A test's stand-in for the system window that asks where outputs go: the
/// folder a person picks there; `null` when they back out.
typedef ExportDirectoryPicker = Future<String?> Function();

/// The v10 export window: presets | preview | settings | queue over a
/// footer, four tabs. Where the outputs go is asked when Export is pressed
/// (F-221) — there is no location to choose ahead.
///
/// EX2 ships the shell with today's capabilities behind the new grammar
/// (MP4·H.264 / PNG / XDTS); the format lineup, the live preview and the
/// queue runner widen it in later rounds.
class ExportDialog extends StatefulWidget {
  const ExportDialog({
    super.key,
    required this.session,
    this.exportDirectoryPicker,
    this.videoExportService = const VideoExportService(),
    this.settingsStore,
    this.formatAvailability,
    this.keys,
    this.paperEditing,
    this.fonts,
  });

  final EditorSessionManager session;

  /// The shell's keys ([EditorKeyRoad]) — the window's route is no child of
  /// the shell, so it lays them round itself. Null hears none (most tests).
  final EditorKeyRoad? keys;

  /// What the Cels tab's timesheet pages and cut envelopes are written on
  /// with — the panels' own ink and switches, and the tool in hand (I-127).
  /// Null shows them as the pictures their files are.
  final PaperEditing? paperEditing;

  /// The faces brought and carried — the conte's PDF prints the work's
  /// family from them (I-215). Null prints the app's own.
  final ImportedFonts? fonts;

  /// Injectable for tests: stands in for whichever system window the door
  /// opens — the folder window, or the save window of a lone file.
  final ExportDirectoryPicker? exportDirectoryPicker;

  /// Injectable for tests; the real one prefers the OS encoder and falls
  /// back to ffmpeg.
  final VideoExportService videoExportService;

  /// Persists presets/last-used state. Null (the test default) keeps the
  /// state in memory only — no test may write the user's real settings.
  final AppExportSettingsStore? settingsStore;

  /// What this machine can write; null builds the real probe. Tests
  /// inject [ExportFormatAvailability.permissive] so the fake ffmpeg can
  /// carry any pair.
  final ExportFormatAvailability? formatAvailability;

  @override
  State<ExportDialog> createState() => ExportDialogState();
}

class ExportDialogState extends State<ExportDialog> {
  static const _exportService = PngSequenceExportService();

  late ExportTab _tab;
  late ExportTabSpecs _specs;

  /// Where the outputs of the run under way go — asked when Export is
  /// pressed ([_askWhere]), and of a queued job when it was queued; null
  /// until then. A run asked a folder writes into it ([_location]); a lone
  /// file asked a place of its own is written at it ([_placedFile]). A run
  /// asked its place afterwards (drive-folder-windows-Q1) writes into an
  /// outbox of its own ([_runOutbox]) and [handOverFilesForUser] takes it
  /// from there.
  ///
  /// ⚠️ONE value on purpose: which kind of place it is, and the place, were
  /// fields kept together by hand — a path, the token beside it, and
  /// 「끝나면 고르기」 as a third to keep apart from them. As one value, no
  /// code can leave half of a destination behind.
  ExportDestination? _destination;

  /// The folder the run under way writes into — the one it was asked, or
  /// the one its lone file was asked a place in; null while its outputs are
  /// handed over afterwards.
  String? get _location => switch (_destination) {
    ExportPlace(:final folderPath) => folderPath,
    _ => null,
  };

  /// Whether the run under way keeps nothing when it is stopped: its outputs
  /// are made in an outbox, which goes with it ([_runIntoDestination]).
  bool get _stoppedKeepsNothing => _destination is ExportHandOver;

  /// The path the run under way WRITES its one file at, when it was asked a
  /// place for one ([ExportToFile]); null for every other run. The place
  /// itself, on every platform that asks one (H112-Q5,
  /// [outputsAskedTheirPlaceFirst]) — and nothing is made around it
  /// ([_folderReadyFor]).
  ///
  /// ⛔READ ONLY WHERE A RUN WRITES ([_joinLocation], [_runImageExport],
  /// [_exportCurrentFrame]). [_destination] stays after its run ends, so a
  /// name field or a preview plate that read this would go on showing the
  /// last run's name — they say what the form names ([_singleFileName]).
  String? get _placedFile => switch (_destination) {
    ExportToFile(:final path) => path,
    _ => null,
  };

  /// The name [_placedFile] gives the run's lone file — the one the window
  /// answered with, which a person may have changed there.
  String? get _placedName => switch (_placedFile) {
    final file? => fileNameOfPath(file),
    null => null,
  };

  /// [_placedName] for a run of [files]: the lone file of a run asked a
  /// place of its own wears the name it was given there, whatever its rule
  /// calls it.
  ///
  /// ⛔A file's place holds ONE file. Written on regardless, every file of
  /// the run would land on that one name, each over the last — so a run
  /// that reaches here with more is stopped before it writes (the queue
  /// asks such a job its place again, [_placesStillFit]).
  String? _placedNameOfARunOf(int files) {
    final name = _placedName;
    if (name != null && files > 1) {
      throw StateError(
        'A place asked for one file cannot take the $files this run writes.',
      );
    }
    return name;
  }

  bool _presetsOpen = true;
  bool _queueOpen = true;

  /// The drawer a hand opened last: the window does not fold it for want of
  /// room ([_windowMetrics]).
  _Drawer? _pressedOpen;

  final Map<_Drawer, GlobalKey> _drawerPlaces = {
    for (final drawer in _Drawer.values) drawer: GlobalKey(),
  };

  /// The parts that stand in another place once the preview is above
  /// ([_previewAboveTheRest]), each as it was left on a device that is
  /// turned: the preview's zoom, the field being typed in, where the list
  /// was scrolled to.
  final GlobalKey _previewKept = GlobalKey();
  final GlobalKey _settingsKept = GlobalKey();
  final GlobalKey _celsListKept = GlobalKey();

  /// Where the run under way writes when what it makes is handed over
  /// afterwards: a folder of its own in this run's room
  /// ([SessionScratch.outboxFolder]). Null for a run that writes where it
  /// was told.
  String? _runOutbox;

  /// Where the run under way writes: its room when it has one, the chosen
  /// folder otherwise.
  String get _outputDirectory => _runOutbox ?? _location!;

  final Map<String, bool> _expanded = {};
  final ExportQueueModel _queue = ExportQueueModel();

  // The name typed for a lone file, or for a sequence's stills — empty
  // until it is, and what they are called meanwhile shows behind it
  // ([_nameFieldOf], F-404).
  final TextEditingController _sequenceFileController = TextEditingController();
  final TextEditingController _imageFileController = TextEditingController();
  final TextEditingController _conteFileController = TextEditingController();
  late final TextEditingController _celSuffixController;

  /// The naming module's prefix fields, one a kind.
  late final Map<ExportCelKind, TextEditingController> _celPrefixControllers = {
    for (final kind in ExportCelKind.values) kind: TextEditingController(),
  };

  /// The naming module's folder-name fields: the project's, the cut's.
  final ExportAffixFields _celProjectFolderFields = ExportAffixFields();
  final ExportAffixFields _celCutFolderFields = ExportAffixFields();

  bool _isExporting = false;
  bool _cancelRequested = false;
  String? _statusMessage;

  /// The files the last run left, each where it can be read from now — its
  /// path, or the URI of a document that has none: what the share window is
  /// opened with ([_shareAction]). A run that starts lets go of them
  /// ([_letGoOfTheMade]), and one that keeps nothing — stopped before its
  /// files were handed over ([_stoppedKeepsNothing]), or let go at its
  /// window — leaves none.
  final Set<String> _made = {};

  /// The outboxes some of [_made] stand in still ([_discardOutboxes]).
  final List<String> _outboxesMadeIn = [];

  /// What the files of the run under way left out of them — said when it
  /// ends ([_sayWhatWasLeftOut]), each once: a cut's two XDTS say the same.
  final Set<ImportWarning> _leftOut = {};

  /// The pictures the run under way met that would not read, and what the
  /// person said of them — every run's renderers leave out its
  /// [UnreadCelsOfARun.leftOut], and every file of it is drawn past them
  /// ([_pastUnread]). A new one each run: the next asks again (-Q2).
  UnreadCelsOfARun _unread = UnreadCelsOfARun();

  /// The frames of the run under way the graphics device refused, as
  /// [_unread] is of the pictures that would not read ([_pastRefused]).
  RefusedFramesOfARun _refused = RefusedFramesOfARun();

  /// What a run met and was told to leave out is its own (-Q2): each run —
  /// Export's, a queue's — starts with none.
  ///
  /// ↩️A queue went on with the last run's: what that had been told to
  /// leave out went out of the queue's files too, unasked.
  void _leaveOutNothing() {
    _unread = UnreadCelsOfARun();
    _refused = RefusedFramesOfARun();
  }

  /// The pictures the files of the run under way go without, as the person
  /// said of them ([UnreadCelsOfARun.leftOut]) — none between runs: a
  /// preview draws what the next run reads, as the image tab's renderer
  /// does, and that run asks again (-Q2). What a sheet's render and a
  /// page's panels leave out ([_renderSheetInk], [PanelPictures.leavingOut]).
  Set<BrushFrameKey> get _goingWithout =>
      _isExporting ? _unread.leftOut : const {};

  /// Where the end of the footer's bar stands for the run under way, in the
  /// bar's own pixels ([_barPixels]) — null when no run is. The bar is all
  /// that hears it ([_footerBetween]).
  ///
  /// 🚨IN PIXELS, SO THAT A FRAME WHICH DOES NOT MOVE THE BAR IS NOT HEARD.
  /// A notifier says nothing when its value is the one it had, and a film
  /// of two thousand frames moves a bar of three hundred pixels three
  /// hundred times. ↩️Counted in frames, every frame that went out asked
  /// the window to draw itself again, to move the bar by less than can be
  /// seen.
  ///
  /// ↩️Before that it was the window's own state, and every frame of a run
  /// rebuilt the whole window — and wrote a sentence counting the frames
  /// into the status line, which a run keeps out of sight.
  ///
  /// Measured 2026-10-07 in the app's own binding, over the user's film of
  /// 1,857 frames (F-289): the window's frames took 7.3 s of the UI thread
  /// rebuilt whole, 2.1 s with the bar alone hearing every frame, and 1.6 s
  /// hearing the frames that move it — 738, 749 and 546 frames drawn.
  /// ⚠️Not under the test binding: it draws a frame after every frame it is
  /// not pumping for, and a count of window frames taken there is the
  /// binding's own.
  final ValueNotifier<({int end, int of})?> _progress = ValueNotifier(null);

  /// How many device pixels long the footer's bar was last laid out — none
  /// until it has been.
  int _barPixels = 0;

  // The preview's renderers key on (FX, camera look, ground, rows kept
  // apart): each changes what a frame looks like (EX4; a PSD's — I-117-Q2;
  // the camera's look — F-652-Q3).
  final Map<(ExportLayerFx, PictureLanding, int, bool), ExportFrameRenderer>
  _previewRenderers = {};
  late ExportFormatAvailability _availability;
  bool _ownsAvailability = false;
  int _sequencePosition = 0;

  /// The frame a cut's film on the Cels list stands on ([_filmShown]).
  int _filmPosition = 0;

  /// The page turned to of a digital sheet file on the Cels list
  /// ([_digitalSheetShown]), and the cut the file is of: another cut's file
  /// opens at its first, the other half of one cut's stays where it is.
  ({CutId of, int page})? _sheetTurnedTo;

  /// The last cut a film was drawn of ([_filmCutOf]), kept while the cut
  /// and the rows it holds are the same: a running preview is asked of ONE
  /// cut, and the renderer keeps what it made by the cut it was made of.
  ({Cut of, Set<LayerId> holds, Cut film})? _filmCut;
  late int _imageFrame;
  /// The cut the Cels list shows — the picker's pick; null shows the cut
  /// the window opened on ([_celCutShown]).
  CutId? _celListCut;

  /// Where the Cels list stands ([ExportCelsStanding]).
  ExportCelsStanding _celStanding = const ExportCelsStanding();

  /// The sheet in front of the user while the window is up — the Cels
  /// list, laid as the timeline lays it whatever the editor shows behind
  /// the window: what the window's keys turn by (F-28: the keys and the
  /// flip follow the sheet the user reads) and what its flip steps and
  /// ticks by (I-153-Q2).
  final FlipHudController _celFlip = FlipHudController();

  /// The sheet the editor's keys turned by before the window took them.
  SheetArrowTurn? _editorSheet;

  /// Why a press in this window did nothing, said at the pointer — the
  /// window's own channel: the editor's overlay lies under this window's
  /// barrier, where a notice would be said to nobody.
  final CursorNoticeController _notices = CursorNoticeController();
  int _contePosition = 0;

  /// The file of the Simple Cels tab its preview stands on.
  int _simpleCelPosition = 0;
  // Sheet documents are chunky to derive — memoized per cut, on the
  // project's IDENTITY too: a sheet reads where its cut starts on the track.
  final Map<
    CutId,
    (Object, Cut, TimesheetDocument, TimesheetDocumentLayout)
  >
  _sheetDocs = {};
  // The conte sheet reads the WHOLE project — memoized on its identity.
  (Object, ConteSheetSource, List<ContePageLayout>)? _conteSheetCache;

  EditorSessionManager get _session => widget.session;

  /// The film every page, plan and file of this window is read off: the
  /// project as the file has it (`VisibilitySolo.projectAsSaved`) — the
  /// eyes from before the solo, as a save writes them.
  ///
  /// 🗣️a-solo-redraws-the-conte-panel-pictures-Q2 (유저 2026-12-02:
  /// 「내보내기는 솔로를 안 본다 (전부)」). ↩️Each read took the project as
  /// it stood, so a film, a conte PDF or a paper's image written during the
  /// solo drew the solo's eyes.
  Project get _project => _session.visibilitySolo.projectAsSaved;

  /// R27 #31: the cut this window is built around — read again by its id
  /// whenever the film changes under the window ([_heardFilm]). Null = the
  /// project has no cuts at all, and the window degrades to an empty state
  /// instead of taking the app down with a `requireActiveCut` throw.
  ///
  /// ↩️Resolved once, on 「the film cannot change under a modal dialog」 —
  /// until the window took the editor's undo and the papers' typing
  /// (I-127, 유저 2026-10-25: 「물론 언두도 가능」).
  Cut? _anchorCut;

  /// The film as this window hears it: a project that is another one.
  late final SlicedListenable<Object> _filmNews = SlicedListenable(
    _session,
    () => ByIdentity(_project),
  );

  /// The film changed under the window: the cut it is built around is
  /// read again — the one under the playhead where it is gone — and every
  /// page and plan is read off the project that is now.
  void _heardFilm() => setState(() {
    final anchor = _anchorCut;
    _anchorCut =
        (anchor == null ? null : cutPositionOf(_project, anchor.id)?.cut) ??
        frameUnderThePlayhead(_session)?.cut;
  });

  /// A cel crossed between empty and drawn under the window — the editor's
  /// undo is the window's (I-127) and the project stays the same one — so
  /// the Cels list asks again which cels hold a picture ([_celGroupPlan]).
  void _heardCels() => setState(() {});

  @override
  void initState() {
    super.initState();
    final underThePlayhead = frameUnderThePlayhead(_session);
    _anchorCut = underThePlayhead?.cut;
    final restored = AppExport.settings.value;
    _tab = restored.lastTab;
    _specs = restored.lastSpecs;
    _presetsOpen = restored.presetsDrawerOpen;
    _queueOpen = restored.queueDrawerOpen;
    _celSuffixController = TextEditingController(
      text: _specs.cels.naming.suffix,
    );
    _availability = widget.formatAvailability ?? ExportFormatAvailability();
    _ownsAvailability = widget.formatAvailability == null;
    // Grayed pairs re-enable when the async ffmpeg answer lands.
    _availability.addListener(_onAvailabilityChanged);
    _imageFrame = underThePlayhead?.frameIndex ?? 0;
    if (_session.activeCutSpan.exportAnchorIsFallback) {
      // Standing in a gap: "active cut" would name a cut the user is not
      // on, so the window opens project-scoped.
      _specs = _specs
          .withSpec(_specs.sequence.copyWith(scope: ExportScopeKind.project))
          .withSpec(_specs.cels.copyWith(scope: ExportScopeKind.project))
          .withSpec(
            _specs.aeScript.copyWith(
              cels: _specs.aeScript.cels.copyWith(
                scope: ExportScopeKind.project,
              ),
            ),
          );
    }
    _syncControllersFromSpecs();
    _filmNews.addListener(_heardFilm);
    _session.layerStack.celTintRevision.addListener(_heardCels);
    _celFlip.bind(this, (_) {
      final (plan: _, cut: _, :rows, :standing) = _celsList();
      return exportCelsFlipSnapshot(rows, standing);
    });
    if (widget.keys case final keys?) {
      _editorSheet = keys.bindings.sheet;
      keys.bindings.sheet = _celFlip;
    }
    unawaited(_restoreFromStore());
  }

  Future<void> _restoreFromStore() async {
    final store = widget.settingsStore;
    if (store == null) {
      return;
    }
    final loaded = await store.load();
    if (loaded == null || !mounted) {
      return;
    }
    AppExport.settings.value = loaded;
    setState(() {
      _tab = loaded.lastTab;
      _specs = loaded.lastSpecs;
      _presetsOpen = loaded.presetsDrawerOpen;
      _queueOpen = loaded.queueDrawerOpen;
      _syncControllersFromSpecs();
    });
  }

  @override
  void dispose() {
    if (widget.keys case final keys?
        when identical(keys.bindings.sheet, _celFlip)) {
      keys.bindings.sheet = _editorSheet;
    }
    _celFlip
      ..unbind(this)
      ..dispose();
    _filmNews.dispose();
    _session.layerStack.celTintRevision.removeListener(_heardCels);
    _progress.dispose();
    _sequenceFileController.dispose();
    _imageFileController.dispose();
    _conteFileController.dispose();
    _celSuffixController.dispose();
    for (final controller in _celPrefixControllers.values) {
      controller.dispose();
    }
    _celProjectFolderFields.dispose();
    _celCutFolderFields.dispose();
    // The pictures a film's preview held from one frame to the next
    // ([ExportFrameRenderer.renderVideoFrame]).
    for (final renderer in _previewRenderers.values) {
      renderer.dispose();
    }
    _queue.dispose();
    _notices.dispose();
    _letGoOfTheMade();
    _availability.removeListener(_onAvailabilityChanged);
    if (_ownsAvailability) {
      _availability.dispose();
    }
    super.dispose();
  }

  void _onAvailabilityChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  /// The renderer a preview of what is written in [format] draws with — the
  /// one the file is written with ([_writeFilm]), on its ground.
  ///
  /// ↩️It laid the format's background colour under a film as well, where
  /// the film lays white (export-film-preview-is-not-the-film).
  ExportFrameRenderer _previewRendererFor({
    required ExportLayerFx layerFx,
    required PictureLanding cameraLook,
    required ExportFormatSelection format,
  }) => _previewRenderers.putIfAbsent(
    (layerFx, cameraLook, _groundKeyOf(format), format.keepsRowsApart),
    () => ExportFrameRenderer.forFormat(
      session: _session,
      layerFx: layerFx,
      cameraLook: cameraLook,
      format: format,
      alphaVideo: format.wantsAlpha,
    ),
  );

  /// What stands under a picture written in [format], as one number: the
  /// ground its file is made on ([ExportFrameRenderer.groundFor]) — clear
  /// where its alpha stays open.
  static int _groundKeyOf(ExportFormatSelection format) =>
      ExportFrameRenderer.groundFor(
        format,
        alphaVideo: format.wantsAlpha,
      ).toARGB32();

  // --- state plumbing -------------------------------------------------------

  void _persist() {
    final next = AppExport.settings.value.copyWith(
      lastSpecs: _specs,
      lastTab: _tab,
      presetsDrawerOpen: _presetsOpen,
      queueDrawerOpen: _queueOpen,
    );
    AppExport.settings.value = next;
    final store = widget.settingsStore;
    if (store != null) {
      unawaited(store.save(next));
    }
  }

  void _updateSpec(ExportTabSpec spec) {
    // The Cels list writes the picking it shows — on the AE Script tab,
    // that tab's ([_celsSpec]).
    final written = spec is CelsExportSpec && _tab == ExportTab.aeScript
        ? _specs.aeScript.copyWith(cels: spec)
        : spec;
    setState(() => _specs = _specs.withSpec(written));
    _persist();
    _settleStanding();
  }

  void _syncControllersFromSpecs() {
    _celSuffixController.text = _celNaming.suffix;
    _syncCelNameFields();
  }

  /// The cel naming the tab stood on names its files by — the Simple Cels
  /// tab's own, else the Cels list's ([_celsSpec]): the one the naming
  /// module's fields show.
  ExportCelNaming get _celNaming => _tab == ExportTab.simpleCels
      ? _specs.simpleCels.naming
      : _celsSpec.naming;

  /// The prefix and folder-name fields read what the spec says — a restore,
  /// a preset, a reset. ⛔Not on every spec write: the field being typed in
  /// would have its caret thrown to the end.
  void _syncCelNameFields() {
    final naming = _celNaming;
    for (final MapEntry(key: kind, value: controller)
        in _celPrefixControllers.entries) {
      controller.text = naming.prefixOf(kind);
    }
    _celProjectFolderFields.show(naming.projectFolderName);
    _celCutFolderFields.show(naming.cutFolderName);
  }

  /// One panel's expansion, read and toggled from ONE key. Twenty-four
  /// accordions wrote the key twice — once each way — which is two chances
  /// to disagree about which panel is being opened.
  ///
  /// 🗣️F-618 ② (유저 2026-11-19 01:2x): 「다른 탭도 포함해서 그냥 펼친걸
  /// 기본값으로? 번복하는거같아서 미안하지만」 — every accordion of every
  /// tab stands open until the person folds it. ↩️Each had a default of its
  /// own: the Cels tab's format and size, naming, audio, the layer fx and
  /// most tabs' scope stood folded (the F-289 mock), the rest open.
  ({bool expanded, VoidCallback onToggle}) _expansion(String stateKey) {
    final key = '${_tab.jsonValue}:$stateKey';
    bool expanded() => _expanded[key] ?? true;
    return (
      expanded: expanded(),
      onToggle: () => setState(() => _expanded[key] = !expanded()),
    );
  }

  /// A format/scale chip that is DEAD while an export runs. Thirteen sites
  /// wrote that guard out; it is the same law each time — a run in flight
  /// owns the spec — so one place says it.
  /// One segment of a module's pill strip; the strip is the window's one
  /// grouped-choice control ([PillStrip]).
  PillItem _pill({
    required String keyValue,
    required String label,
    required bool selected,
    required VoidCallback onPick,
  }) => PillItem(
    keyValue: keyValue,
    label: label,
    selected: selected,
    onTap: _isExporting ? null : onPick,
  );

  /// Whether a Reset that is [offered] — something under it has left its
  /// default — takes a press: not while an export runs, as no control that
  /// writes the spec does ([_pill]). Two of the window's three Resets went
  /// on writing it through a run.
  bool _canReset(bool offered) => offered && !_isExporting;

  /// The Cels list as it stands now: the plan, the cut the list shows, its
  /// rows, and where the list stands on them — settled, so a row that left
  /// the list or a drawing that can be no file is not what is stood on.
  ///
  /// ONE reading for the board, the preview and the line under it: each
  /// working the standing out for itself is three places to disagree about
  /// which drawing is up.
  ({
    ExportCelGroupPlan plan,
    Cut cut,
    List<ExportCelsBoardRow> rows,
    ExportCelsStanding standing,
  })
  _celsList() {
    final plan = _celGroupPlan();
    final cut = _celCutShown(plan);
    final rows = _celRowsOf(plan, cut);
    return (
      plan: plan,
      cut: cut,
      rows: rows,
      standing: _celStanding.settledOn(rows),
    );
  }

  /// The Cels list's rows for [cut] under [plan] — memoized on the two, the
  /// rows' only inputs: the plan is made again whenever the project or the
  /// spec moves ([_celGroupPlan]), so a new plan is new rows, and the board,
  /// the preview, the label button and the settle share one reading a
  /// build.
  List<ExportCelsBoardRow> _celRowsOf(ExportCelGroupPlan plan, Cut cut) {
    final cached = _celRowsCache;
    if (cached != null &&
        identical(cached.$1, plan) &&
        identical(cached.$2, cut)) {
      return cached.$3;
    }
    final rows = ExportCelsListing(cut, _celsSpec).rows(plan);
    _celRowsCache = (plan, cut, rows);
    return rows;
  }

  (ExportCelGroupPlan, Cut, List<ExportCelsBoardRow>)? _celRowsCache;

  /// The Cels tab's list, under its preview ([ExportCelsBoard]): the rules
  /// that pick the rows, the band, and the cut's rows with a block a
  /// drawing.
  ///
  /// ↩️Two lists stood here: the cels that would be written beside the
  /// preview, one row a BUNDLE with a tick, and the cut's rows in the
  /// settings column with a tick of their own (유저 2026-10-06: 「이렇게까지
  /// 출력리스트에도 셀 on off 넣으면 사실 오른쪽의 셀 리스트랑 많은게
  /// 겹쳐서 … 어떻게 하나로 직관적으로 합칠수있나 싶어」).
  Widget _celsBoard() {
    final (:plan, :cut, :rows, :standing) = _celsList();
    final row = standing.rowIn(rows);
    final (cut: _, :pages, :at) = _celPages();
    final naming = _celsSpec.namingInForce;
    return ExportCelsBoard(
      key: _celsListKept,
      rules: _celRules(cut),
      rulesNeed: _celRulesNeed,
      stack: _celStack(cut, row),
      folderColumns: _celFolderColumns(plan, cut),
      layerFolderOf: naming.layerFolder
          ? (row) => switch (row) {
              // The folder its files are named into: the stack base's
              // ([ExportCelFileNamer.uniqueFileName]'s layerName).
              ExportCelsLayerRow(:final layer) => naming.layerFolderOf(
                layer.name,
              ),
              ExportCelsDocumentRow() => null,
            }
          : null,
      band: ExportCelsBand(
        cutPicker: naming.cutFolder ? null : _celCutPicker(plan, cut),
        count: AppText.strings.exWrittenCount(plan.length),
        onStep: _isExporting ? null : _stepCel,
        canStepBack: at > 0,
        canStepOn: at >= 0 && at < pages.length - 1,
        directions: _celDirections(cut, standing.sheetIn(rows)),
        camera: _celCamera(cut, standing.sheetIn(rows)),
        guides: _celGuides(cut, standing.sheetIn(rows)),
        laysOver: _laysOverCels,
      ),
      rows: rows,
      standing: row?.idValue,
      shown: standing.shown,
      enabled: !_isExporting,
      onRowSwitched: (row, on) => _switchCelRow(cut, row, on),
      onStoodOn: (row) => _standCels(
        (standing, rows) => standing.standingOn(row.idValue, rows),
      ),
      onSheetSwitched: _switchCelSheet,
      onSheetShown: (row, sheet) => _standCels(
        (standing, rows) => standing.showing(row.idValue, sheet.idValue, rows),
      ),
      sheetNow: _celSheetNow,
    );
  }

  /// [rowId]'s file [sheetId] as the list stands now — read again after a
  /// switch wrote, where the board's rows are still the ones it was built
  /// with ([ExportCelsBoard.sheetNow]).
  ExportListSheet? _celSheetNow(String rowId, String sheetId) {
    for (final row in _celsList().rows) {
      if (row.idValue == rowId) {
        return row.sheets
            .where((sheet) => sheet.idValue == sheetId)
            .firstOrNull;
      }
    }
    return null;
  }

  /// The attach column of [row] — the row the list stands on
  /// ([ExportCelsStack]): what its files can hold, each line switched as the
  /// rules and the hand say ([_celsSelectionOf]) — the film's, its own
  /// ([_filmStack]).
  Widget _celStack(Cut cut, ExportCelsBoardRow? row) {
    if (row case ExportCelsDocumentRow(
      kind: ExportCelKind.video,
      :final sheets,
    ) when sheets.isNotEmpty) {
      return _filmStack(sheets.first.of, row);
    }
    final selection = _celsSelectionOf(cut);
    return ExportCelsStack(
      row: row,
      lines: [
        if (row != null)
          for (final layer in ExportCelsListing(
            cut,
            _celsSpec,
          ).stackOf(row, _celsSelectionOf(cut, withDelta: false)))
            (layer: layer, on: selection.includes(layer)),
      ],
      onSwitched: _isExporting
          ? null
          : (layer, on) => _toggleCelRow(cut, layer, on),
      onAxisPicked: switch (row) {
        final ExportCelsLayerRow stack when !_isExporting =>
          (layer) => _pickCelAxis(cut, stack, layer),
        _ => null,
      },
    );
  }

  /// [layer] picked to number the cels of the stack [row] is — kept as the
  /// hand's answer only where it is not the rules'
  /// ([exportCelsAxisByTheRules]), as a row's switch is ([_toggleCelRow]).
  void _pickCelAxis(Cut cut, ExportCelsLayerRow row, Layer layer) {
    final base = row.layer;
    final ruled = exportCelsAxisByTheRules(
      exportCelsStackPictures(cut, base, {
        for (final held in _celsSelectionOf(cut).celLayers) held.id,
      }),
      base,
    );
    _editCelDelta(
      cut.id,
      (delta) =>
          delta.withAxisPick(base.id, layer.id == ruled.id ? null : layer.id),
    );
  }

  /// The film's 출력할 레이어 ([ExportCelsListing.stackOf]): each row it
  /// offers, on while the film holds it ([exportFilmLayersOf]) — the film's
  /// own checks, which no answer of the cels' moves (F-618 ①).
  Widget _filmStack(Cut cut, ExportCelsBoardRow row) {
    final holds = _filmLayersOf(cut, _celsSpec);
    return ExportCelsStack(
      row: row,
      lines: [
        for (final layer in ExportCelsListing(
          cut,
          _celsSpec,
        ).stackOf(row, _celsSelectionOf(cut, withDelta: false)))
          (layer: layer, on: holds.contains(layer.id)),
      ],
      onSwitched: _isExporting
          ? null
          : (layer, on) => _toggleFilmLayer(cut, layer, on),
    );
  }

  /// [layer] put into [cut]'s film, or taken out — kept as the hand's
  /// answer only where it is not the rules', as a row of the cels is
  /// ([_toggleCelRow]).
  void _toggleFilmLayer(Cut cut, Layer layer, bool include) {
    final rule = exportFilmLayersOf(cut: cut, spec: _celsSpec);
    _editCelDelta(
      cut.id,
      (delta) => delta.withFilmLayer(
        layer.id,
        include == rule.contains(layer.id) ? null : include,
      ),
    );
  }

  /// A row's switch ([exportRowSwitched]). On one the files hold nothing of,
  /// its BASE is put back in first ([exportRowPutIn] — ⓑ, 유저 2026-10-09:
  /// 「가」), the row's own switch on with it.
  void _switchCelRow(Cut cut, ExportCelsBoardRow row, bool on) =>
      _editCelRow(
        cut,
        row,
        off: !on,
        (overrides) => exportRowSwitched(overrides, row.sheets, on: on),
      );

  /// Rewrites what the hand did to [row] of [cut] — put into the files
  /// first where they hold nothing of it, its own switch [off] or on
  /// ([exportRowPutIn]).
  void _editCelRow(
    Cut cut,
    ExportCelsBoardRow row,
    ExportProjectOverrides Function(ExportProjectOverrides overrides) edit, {
    required bool off,
  }) {
    final rules = _celsSelectionOf(cut, withDelta: false);
    _editCelOverrides(
      (overrides) => edit(
        overrides.withCelsDelta(
          cut.id,
          exportRowPutIn(
            overrides.deltaFor(cut.id) ?? ExportCelsCutDelta(),
            row,
            rules: rules,
            off: off,
          ),
        ),
      ),
    );
  }

  /// Moves where the Cels list stands, and shows it.
  void _standCels(
    ExportCelsStanding Function(
      ExportCelsStanding standing,
      List<ExportCelsBoardRow> rows,
    )
    move,
  ) {
    final (plan: _, cut: _, :rows, :standing) = _celsList();
    setState(() => _celStanding = move(standing, rows));
    _settleStanding();
  }

  void _stepCel(int steps) =>
      _standCels((standing, rows) => standing.stepped(steps, rows));

  void _stepCelRow(int steps) =>
      _standCels((standing, rows) => standing.rowStepped(steps, rows));

  /// What a move on the sheet does on the Cels list — the canvas's keys
  /// and its flip, read by the same bindings and the same gesture
  /// (I-153-Q2, 유저 2026-11-04: 「셀 탭에 키 + 손가락 플립」): a step along
  /// the frames walks the drawings of the row stood on, as ◀ ▶ do, and a
  /// row's stands on the row above or below. None on another tab, nor for
  /// any other move.
  ///
  /// 🗣️I-153-Q4 (유저 2026-11-04: 「프레임 키도 그림을 넘긴다」): the list
  /// has drawings and no frames, so the one-frame step — the preset's bare
  /// ← →, the extra finger on the flip — walks the drawings as the block's
  /// step does. Read off the move ([sheetMoveOf]): ↩️a list of the block
  /// and row moves' ids left the frame steps doing nothing here.
  VoidCallback? _celMoveOf(String actionId) {
    if (_tab != ExportTab.cels) {
      return null;
    }
    final arrow = sheetMoveOf(actionId)?.arrow;
    if (arrow == null) {
      return null;
    }
    final steps = arrow.forward ? 1 : -1;
    return arrow.horizontal
        ? () => _stepCel(steps)
        : () => _stepCelRow(steps);
  }

  /// A flip step on the Cels tab's preview — none while a run is under
  /// way, which owns the film it writes as it owns the keys.
  void _flipCel(String actionId) {
    if (!_isExporting) {
      _celMoveOf(actionId)?.call();
    }
  }

  /// A block's switch, pressed or swept: a file the export would write is
  /// turned off, or back on — and one it would not says why, where the
  /// pointer is (유저 2026-10-06: 「나갈 수 없는 그림은 작동하려하면 이유
  /// 띄우자」). ↩️The block's own press, till F-688 gave it the switch over
  /// it.
  void _switchCelSheet(ExportCelsBoardRow built, ExportListSheet sheet) {
    final refused = sheet.refused;
    if (refused != null) {
      final strings = AppText.strings;
      _notices.show(switch (refused) {
        ExportCelRefusal.noPicture => strings.noticeExportNoPicture,
        ExportCelRefusal.notPlaced => strings.noticeExportNotPlaced,
        ExportCelRefusal.sameName => strings.noticeExportSameName,
      });
      return;
    }
    // The row as it stands now, as [sheet] is ([_celSheetNow]): a sweep's
    // first block has put it in by its second.
    final (plan: _, :cut, :rows, standing: _) = _celsList();
    final row = rows.firstWhere((row) => row.idValue == built.idValue);
    _editCelRow(
      cut,
      row,
      off: true,
      (overrides) => exportFileSwitched(
        overrides,
        row.sheets,
        sheet,
        off: !sheet.skipped,
      ),
    );
  }

  /// The direction drawings of [cut] the band offers to lay over the
  /// drawing shown, a pill each ([_celLaying]). Nothing is laid over a
  /// direction row's own drawing: there its pills take no press.
  List<ExportCelsDirection> _celDirections(Cut cut, ExportListSheet? sheet) {
    final onADirection =
        sheet is ExportCelSheet && sheet.row.kind == LayerKind.instruction;
    final directions = <ExportCelsDirection>[];
    for (final direction in exportDirectionDrawingsOf(
      cut,
      _project.cameraInstructions,
      strengthWords: sheetStrengthWords(_session),
    )) {
      final (:laid, :onPressed) = _celLaying(
        cut,
        sheet,
        offered: !onADirection,
        laidOver: (delta, cel) =>
            delta.directionsOver(cel).contains(direction.ref),
        lay: (delta, cel, laid) =>
            delta.withDirectionOver(cel, direction.ref, laid),
      );
      directions.add((
        keyValue:
            'export-cels-direction-${direction.ref.row.value}-'
            '${direction.ref.cel.spelling}',
        name: direction.name,
        fullName: direction.fullName,
        laid: laid,
        onPressed: onPressed,
      ));
    }
    return directions;
  }

  /// [cut]'s camera's work as the band offers to lay it over the drawing
  /// shown ([_celLaying]). There is none to lay where the camera moves
  /// nothing: the canvas draws no path there ([CameraPath.of]).
  ExportCelsLaying _celCamera(Cut cut, ExportListSheet? sheet) => _celLaying(
    cut,
    sheet,
    offered: CameraPath.of(cut, _session.camera.cameraFrameSize) != null,
    laidOver: (delta, cel) => delta.cameraOver.contains(cel),
    lay: (delta, cel, laid) => delta.withCameraOver(cel, laid),
  );

  /// [cut]'s guides as the band offers to lay them over the drawing shown
  /// ([_celLaying]) — the ones [exportLaidGuidesOf] names. There are none
  /// to lay where the cut shows no perspective guide.
  ExportCelsLaying _celGuides(Cut cut, ExportListSheet? sheet) => _celLaying(
    cut,
    sheet,
    offered: exportLaidGuidesOf(cut).isNotEmpty,
    laidOver: (delta, cel) => delta.guidesOver.contains(cel),
    lay: (delta, cel, laid) => delta.withGuidesOver(cel, laid),
  );

  /// What the band offers to lay over [sheet] with one pill: lit while
  /// [laidOver] says the hand laid it there, pressed to [lay] it on or take
  /// it off. It is laid over a DRAWING — not over a document's page, and
  /// not while none is shown — where it is [offered], and not while an
  /// export runs: elsewhere the pill keeps its place and takes no press.
  ExportCelsLaying _celLaying(
    Cut cut,
    ExportListSheet? sheet, {
    required bool offered,
    required bool Function(ExportCelsCutDelta delta, ExportCelRef cel)
    laidOver,
    required ExportCelsCutDelta Function(
      ExportCelsCutDelta delta,
      ExportCelRef cel,
      bool laid,
    )
    lay,
  }) {
    final shown = sheet is ExportCelSheet ? sheet : null;
    if (shown == null) {
      return const (laid: false, onPressed: null);
    }
    final delta = _overrides.deltaFor(cut.id);
    final laid = delta != null && laidOver(delta, shown.ref);
    return (
      laid: laid,
      onPressed: offered && !_isExporting
          ? () => _editCelDelta(cut.id, (delta) => lay(delta, shown.ref, !laid))
          : null,
    );
  }

  /// The cut the list shows, as a popover of the cuts the plan lists
  /// drawings for.
  ///
  /// 🗣️유저 2026-09-22 (F-177): 「범위를 프로젝트로 설정시 미리보기 셀 출력
  /// 리스트가 모든 컷 합쳐서 레이어들 보여주는데, 그게아니라 컷 리스트가 있고,
  /// 팝오버로 컷 선택하면 밑에 셀 리스트? 보여주게하도록」 — and the shape
  /// chosen on the board (cel-export-project-list, 09-23): a button at the
  /// head of the list, the list showing the picked cut alone.
  ///
  /// Present under the cut scope too, shut: one cut has nothing to pick,
  /// and a button that appeared with the scope would be UI that pops into
  /// existence. Labelled the way the scope grid labels a cut (a 겸용 group
  /// by its joined name — it exports once, as one cut).
  Widget _celCutPicker(ExportCelGroupPlan plan, Cut shown) {
    final project = _project;
    final cuts = _celListCuts(plan);
    return PanelFlyoutButton(
      key: const ValueKey<String>('export-cels-cut-picker'),
      label: celGroupCutName(project, shown),
      enabled: cuts.length > 1 && !_isExporting,
      entriesBuilder: () => cuts.asFlyoutValueChoices(
        current: cuts.where((cut) => cut.id == shown.id).firstOrNull,
        choiceOf: (cut) => PanelFlyoutChoice(
          key: 'export-cels-cut-${cut.id.value}',
          label: celGroupCutName(project, cut),
        ),
        onPicked: _showCelCut,
      ),
    );
  }

  /// Stands the list on [cut] — picked from the band's list, or pressed in
  /// the cut column.
  void _showCelCut(Cut cut) {
    setState(() => _celListCut = cut.id);
    _settleStanding();
  }

  /// The folders the Cels tab's rule makes above a layer's, a column a
  /// depth ([ExportCelsBoard.folderColumns]): the project's; and the
  /// cut's, a folder a cut the list can show — the one shown stood in, each
  /// pressed to show it as the band's list would.
  List<ExportCelsFolderColumn> _celFolderColumns(
    ExportCelGroupPlan plan,
    Cut shown,
  ) {
    final naming = _celsSpec.namingInForce;
    final project = _project;
    final strings = AppText.strings;
    final listed = _celListCuts(plan);
    // The cut shown is a folder whether or not the plan lists it, as the
    // band's list names it on its button either way.
    final cuts = listed.any((cut) => cut.id == shown.id)
        ? listed
        : [shown, ...listed];
    return [
      if (naming.projectFolderOf(project.name) case final folder?)
        (
          keyValue: 'project',
          title: strings.exProject,
          folders: [
            (
              keyValue: 'export-cels-folder-project',
              name: folder,
              stood: true,
              onPressed: null,
            ),
          ],
        ),
      if (naming.cutFolder)
        (
          keyValue: 'cut',
          title: '${strings.exCut} ${cuts.length}',
          folders: [
            for (final cut in cuts)
              (
                keyValue: 'export-cels-folder-cut-${cut.id.value}',
                name: naming.cutFolderOf(celGroupCutName(project, cut))!,
                stood: cut.id == shown.id,
                // A run under way is the board's to refuse ([enabled]).
                onPressed: cut.id == shown.id ? null : () => _showCelCut(cut),
              ),
          ],
        ),
    ];
  }

  /// The cuts [plan]'s list can show ([ExportCelGroupPlan.listedCuts]), in
  /// the order the export walks them.
  List<Cut> _celListCuts(ExportCelGroupPlan plan) => [
    for (final cut in resolveExportCuts(
      project: _project,
      activeCutId: _activeCut.id,
      range: ExportRange.allCuts,
    ))
      if (plan.listedCuts.contains(cut.id)) cut,
  ];

  /// The cut the list shows: the one picked while the plan still lists it,
  /// the cut the window opened on while it does, and the first the plan
  /// lists otherwise (the project scope walks a 겸용 group from its first
  /// cut, which need not be the one stood on).
  Cut _celCutShown(ExportCelGroupPlan plan) {
    final cuts = _celListCuts(plan);
    for (final wanted in [_celListCut, _activeCut.id]) {
      for (final cut in cuts) {
        if (cut.id == wanted) {
          return cut;
        }
      }
    }
    return cuts.firstOrNull ?? _activeCut;
  }

  // --- plans ----------------------------------------------------------------

  Cut get _activeCut => _anchorCut!;

  /// The frames a second the project counts in (`Project.fps`).
  int get _projectFps => _project.fps;

  /// The FULL sequence axis (untrimmed, gapless): what the transport runs
  /// over and the in/out marks live on (cut-local frames under the cut
  /// scope, whole-track positions under the project scope).
  ///
  /// Memoized on what it reads — the project and the scope: the preview's
  /// document, its range and its name plate each ask for it every build,
  /// and a preview that runs builds a frame at a time.
  List<ExportFrameTask> _sequenceAxisPlan() {
    final project = _project;
    final scope = _specs.sequence.scope;
    final cached = _sequenceAxisCache;
    if (cached != null && identical(cached.$1, project) && cached.$2 == scope) {
      return cached.$3;
    }
    final plan = buildExportFramePlan(
      project: project,
      activeCutId: _activeCut.id,
      range: scope == ExportScopeKind.project
          ? ExportRange.allCuts
          : ExportRange.activeCut,
    );
    _sequenceAxisCache = (project, scope, plan);
    return plan;
  }

  (Object, ExportScopeKind, List<ExportFrameTask>)? _sequenceAxisCache;

  /// The frames an export actually renders: the axis sliced by in/out. An
  /// UNTRIMMED project-scope video keeps the gap black frames (full-track
  /// sync, the old behavior); a trimmed range is content-only.
  List<ExportFrameTask> _sequencePlanForRun({required bool video}) {
    if (video &&
        _trim == untrimmedExport &&
        _specs.sequence.scope == ExportScopeKind.project) {
      return buildExportFramePlan(
        project: _project,
        activeCutId: _activeCut.id,
        range: ExportRange.allCuts,
        includeGaps: true,
      );
    }
    final axis = _sequenceAxisPlan();
    if (axis.isEmpty) {
      return axis;
    }
    final kept = _keptOf(axis.length);
    return axis.sublist(kept.first, kept.last + 1);
  }

  /// What IN/OUT keep of the Sequence tab's frames — this window's alone,
  /// and each queued job's.
  ExportTrim _trim = untrimmedExport;

  /// Test seam: what IN/OUT keep.
  @visibleForTesting
  ExportTrim get debugTrim => _trim;

  /// [_trim] on an axis of [length] frames.
  KeptSpan _keptOf(int length) => KeptSpan(
    length: length,
    inFrame: _trim.inFrame,
    outFrame: _trim.outFrame,
  );

  ExportProjectOverrides get _overrides =>
      _project.exportOverrides;

  /// The cel picking the window shows and plans with: the Cels tab's, or
  /// the AE Script tab's as it writes its cels (ae-script-export-Q1: 「셀부분
  /// 선택하는 동작은 셀 탭 그대로 사용하되」 — one list, each tab its own
  /// picking).
  CelsExportSpec get _celsSpec => _tab == ExportTab.aeScript
      ? _specs.aeScript.written
      : _specs.cels;

  /// Whether the tab stood on lays what the hand laid over a cel in its
  /// file — the band's directions, camera and guides. Not the AE Script's:
  /// there a direction and the camera's path are guide layers of their own,
  /// never in a cel (ae-script-export-Q3 「AE 가이드 레이어로 따로」), and
  /// the guides, of the Cels list's band alone, are not laid.
  bool get _laysOverCels => _tab == ExportTab.cels;

  /// Whether the tab stood on writes the cels the Cels list picks.
  bool get _picksCels =>
      _tab == ExportTab.cels || _tab == ExportTab.aeScript;

  /// The Cels tab's label-group plan (v10: 파일 = 라벨×셀번호 1장,
  /// 기준+어태치 합성) — rules, then the per-cut manual delta, then the
  /// project-side cut checks.
  ///
  /// Memoized on what it reads — the project (what the hand did to a cut's
  /// list is the project's), the spec, and which cels hold a picture (the
  /// timeline tint's number, [_heardCels]): the board, the preview, the
  /// headline and the lines under the picture each ask for it every build.
  ExportCelGroupPlan _celGroupPlan() {
    final spec = _celsSpec;
    final project = _project;
    final drawnAt = _session.layerStack.celTintRevision.value;
    // The language a direction cel's strength is written in names its file.
    final language = _notationLanguage;
    final cached = _celPlanCache;
    if (cached != null &&
        identical(cached.$1, project) &&
        cached.$2 == spec &&
        cached.$3 == drawnAt &&
        cached.$4 == language) {
      return cached.$5;
    }
    final plan = buildExportCelGroupPlan(
      project: project,
      activeCutId: _activeCut.id,
      spec: spec,
      drawn: _session.layerStack.celHoldsAPicture,
      // ↩️What was laid over a cel in the Cels tab went into the AE Script
      // tab's file of it as well, where no pill said so (2026-12-23).
      overrides: _laysOverCels ? _overrides : _overrides.withNothingLaidOver(),
      fileExtension: spec.format.stillFormat.fileExtension,
      sheetPagesOf: _sheetPagesOf,
      strengthWords: sheetStrengthWords(_session),
    );
    _celPlanCache = (project, spec, drawnAt, language, plan);
    return plan;
  }

  (Object, CelsExportSpec, int, AppLanguage, ExportCelGroupPlan)?
  _celPlanCache;

  AppLanguage get _notationLanguage =>
      _session.languageSettings.value.notationLanguage;

  TimesheetWords get _sheetWords => timesheetWordsIn(_notationLanguage);

  ConteWords get _conteWords => conteWordsIn(_notationLanguage);

  /// The app's face the documents export in — this window's, which is the
  /// panels' (documents-in-which-face-Q1). Read before a render is queued:
  /// the render may run after the window has closed.
  TextStyle get _documentFace => appFaceOf(DefaultTextStyle.of(context).style);

  /// The cut's start on the TRACK axis (gaps included) — the SE column
  /// reads track-global spans, so the sheet needs the true origin.
  int _trackStartOf(Cut target) {
    for (final placed in cutSpansOfCuts(
      resolveExportCuts(
        project: _project,
        activeCutId: _activeCut.id,
        range: ExportRange.allCuts,
      ),
    )) {
      if (placed.cut.id == target.id) {
        return placed.startFrame;
      }
    }
    return 0;
  }

  (TimesheetDocument, TimesheetDocumentLayout) _sheetDocFor(Cut cut) {
    final project = _project;
    final cached = _sheetDocs[cut.id];
    if (cached != null &&
        identical(cached.$1, project) &&
        identical(cached.$2, cut)) {
      return (cached.$3, cached.$4);
    }
    final document = cutSheetDocument(
      _session,
      cut: cut,
      cutStartFrame: _trackStartOf(cut),
    );
    final layout = TimesheetDocumentLayout(document: document);
    _sheetDocs[cut.id] = (project, cut, document, layout);
    return (document, layout);
  }

  /// How many pages [cut]'s timesheet stands on — the plan lists a file a
  /// page ([buildExportCelGroupPlan]).
  int _sheetPagesOf(Cut cut) => _sheetDocFor(cut).$1.pages.length;

  /// Page [shown] of a timesheet, as the page renderer takes it.
  ExportTimesheetPageTask _sheetPageTask(
    ExportSheetPage shown, {
    required String fileName,
  }) => ExportTimesheetPageTask(
    cut: shown.of,
    cutLabel: shown.of.name,
    cutStartFrame: _trackStartOf(shown.of),
    pageIndex: shown.page,
    pageCount: _sheetPagesOf(shown.of),
    fileName: fileName,
  );

  /// The conte sheet, laid out — pages the plan/preview/nav all read.
  (ConteSheetSource, List<ContePageLayout>) _conteSheet() {
    final project = _project;
    final cached = _conteSheetCache;
    if (cached != null && identical(cached.$1, project)) {
      return (cached.$2, cached.$3);
    }
    final source = buildConteSheetSource(
      project,
      words: paperWords(_session),
    );
    final pages = layoutConteBook(
      source,
      metrics: ConteSheetMetrics.ofWork(
        project.timesheetInfo,
        cameraAspect: _session.camera.cameraFrameAspect,
      ),
    );
    _conteSheetCache = (project, source, pages);
    return (source, pages);
  }

  String _contePageFileName(int index, int pageCount) {
    final extension = _specs.conte.image.stillFormat.fileExtension;
    final name = _typedName(ExportTab.conte);
    return pageCount == 1
        ? '$name.$extension'
        : '${name}_${_contePageToken(index)}.$extension';
  }

  /// The cut envelope [sheet] is, laid out on the paper the tab's format
  /// names ([CelsExportSpec.envelopePaper]): the sheet belongs to its
  /// owner, whose canvas sizes the cut-fitted paper.
  ExportEnvelopeTask _envelopeTask(ExportDocumentSheet sheet) {
    final project = _project;
    final paper = cutEnvelopePaperSize(
      mode: _specs.cels.envelopePaper,
      cut: sheet.of,
    );
    return ExportEnvelopeTask(
      owner: sheet.of,
      layout: CutEnvelopeLayout.fit(
        // The work's form, the one the panel shows (유저 답
        // envelope-form-in-export: the export follows it).
        form: CutEnvelopePresets.byId(project.timesheetInfo.envelopeFormId),
        paperWidth: paper.width.toDouble(),
        paperHeight: paper.height.toDouble(),
      ),
      source: buildCutEnvelopeSource(project: project, cut: sheet.of),
    );
  }

  /// Every sheet's saved ink for [keys], each read from the session store
  /// its namespace names ([RenderCaches.sheetInkStoreFor]): its picture
  /// ([sheetInkPictureOf]), and the photos laid on it (I-97) — whose files
  /// a render asks for as it paints them ([_sheetImageRun]). Caller
  /// disposes it ([_disposeSheetInk]).
  ///
  /// ⛔ONE for the three sheets: the conte and the envelope each composed
  /// their own, and the timesheet's would have been the third.
  ///
  /// The ink is read as a LOOK, like every render's cel ([CelRead.look]):
  /// a sheet nobody has open keeps its ink parked.
  ///
  /// None is read for a render whose [layers] draw no ink — a Photoshop
  /// document's other rows (I-117).
  ///
  /// 🚨READ AS A FILE READS ITS CELS (`CelLooks.forAFile`): ink whose
  /// bytes would not read this moment stops the render with why
  /// (`CelUnreadableNow`) — the run asks of it
  /// (an-export-goes-out-without-a-cel-it-could-not-read-a-moment-Q1) — and
  /// what the run goes without ([_goingWithout]) is not read. What was read
  /// before it is let go of. ↩️Read as none till 2026-12-17: the sheet went
  /// out without its handwriting, telling no one.
  Future<_SheetInkRun> _renderSheetInk(
    Iterable<BrushFrameKey> keys, {
    Set<SheetPaintLayer>? layers,
  }) async {
    final ink = (
      rasters: <BrushFrameKey, ui.Image>{},
      photos: <BrushFrameKey, List<CelPhoto>>{},
    );
    if (!drawsSheetLayer(layers, SheetPaintLayer.ink)) {
      return ink;
    }
    try {
      await _forEachSheetInk(
        keys,
        take: (key, surface) async {
          ink.rasters[key] = await sheetInkPictureOf(surface);
          if (surface.photos.isNotEmpty) {
            ink.photos[key] = surface.photos;
          }
        },
      );
    } on Object {
      _disposeSheetInk(ink);
      rethrow;
    }
    return ink;
  }

  /// Hands [take] the ink of each of [keys] that has some, once, but for
  /// what the run goes without ([_goingWithout]) and what the caller already
  /// holds ([have]).
  Future<void> _forEachSheetInk(
    Iterable<BrushFrameKey> keys, {
    required Future<void> Function(BrushFrameKey key, BitmapSurface surface)
    take,
    bool Function(BrushFrameKey key)? have,
  }) async {
    final caches = _session.renderCaches;
    final read = <BrushFrameKey>{..._goingWithout};
    for (final key in keys) {
      if (!read.add(key) || (have?.call(key) ?? false)) {
        continue;
      }
      final surface = caches
          .sheetInkStoreFor(key)
          ?.bakedSurfaceOrNone(key, read: CelRead.look);
      if (surface != null) {
        _sheetPartsMade += 1;
        await take(key, surface);
      }
    }
  }

  /// The media images ONE render prints — the logos, the photos' files —
  /// read through the project, its carried copy first ([readSheetImage]),
  /// as the sheets on screen read them. Caller disposes it.
  SheetImageRun _sheetImageRun() => SheetImageRun(
    (path, width) =>
        readSheetImage(_session.projectFile.holdMediaBytes, path, width),
  );

  /// One envelope image — every stratum of the sheet, or the [layers] a
  /// Photoshop document's row is (I-117) — with the ink composed and freed
  /// around it where it is drawn.
  ///
  /// ⛔THE EXPORT AND THE PREVIEW RENDER THROUGH HERE. They differ only in
  /// [outputSize] (the preview fits its pane); rendered separately, the
  /// preview showed a picture the file would not have been.
  Future<ui.Image> _renderEnvelope(
    ExportEnvelopeTask task, {
    required TextStyle face,
    ({int width, int height})? outputSize,
    Set<SheetPaintLayer>? layers,
  }) async {
    final ink = await _renderSheetInk([
      for (final window in envelopeInkWindows(task.layout, task.owner.id))
        window.key,
    ], layers: layers);
    final images = _sheetImageRun();
    try {
      return await renderCutEnvelopeImage(
        layout: task.layout,
        source: task.source,
        face: face,
        images: images,
        inkOwner: task.owner.id,
        inkImageFor: (key) => ink.rasters[key],
        inkPhotosFor: (key) => ink.photos[key] ?? const [],
        outputSize: outputSize,
        layers: layers,
      );
    } finally {
      images.dispose();
      _disposeSheetInk(ink);
    }
  }

  /// One timesheet page with its saved ink composed and freed around it —
  /// the preview's and the page-image export's one routine; they differ
  /// only in [outputSize] (the preview fits its pane, the file is the page
  /// at its paper's own pixels). [layers] draws a Photoshop document's row
  /// (I-117), with the ink composed only where it is drawn; [contentParts]
  /// those of the values alone — an XDTS Viewer's ink page.
  ///
  /// The ink is the page's windows of the panel's own walk
  /// ([timesheetInkWindows]) — until 2026-09-26 the timesheet exported no
  /// ink at all (유저: 「다 통일해줘. 기능은 어차피 생길수있어」).
  Future<ui.Image> _renderSheetPage(
    ExportTimesheetPageTask task, {
    required TextStyle face,
    CanvasSize? outputSize,
    Set<SheetPaintLayer>? layers,
    Set<TimesheetContentPart>? contentParts,
  }) async {
    final (document, layout) = _sheetDocFor(task.cut);
    final page = layout.pageRect(task.pageIndex);
    final windows = [
      for (final window in timesheetInkWindows(
        layout: layout,
        cutId: task.cut.id,
      ))
        if (window.documentRect.overlaps(page)) window.mark,
    ];
    final ink = await _renderSheetInk([
      for (final w in windows) w.key,
    ], layers: layers);
    final images = _sheetImageRun();
    try {
      return await renderTimesheetPageImage(
        document: document,
        layout: layout,
        pageIndex: task.pageIndex,
        words: _sheetWords,
        face: face,
        outputSize: outputSize,
        ink: (
          windows: windows,
          rasterFor: (key) => ink.rasters[key],
          photosFor: (key) => ink.photos[key] ?? const [],
        ),
        images: images,
        layers: layers,
        contentParts: contentParts,
      );
    } finally {
      images.dispose();
      _disposeSheetInk(ink);
    }
  }

  /// The conte ink for [pages] (R5): the page plane plus each cell's row
  /// band — the windows the page prints them through ([conteInkMarks]),
  /// which this used to walk once more for itself. Caller disposes it.
  Future<_SheetInkRun> _renderConteInk(
    List<ContePageLayout> pages, {
    Set<SheetPaintLayer>? layers,
  }) => _renderSheetInk(_conteInkKeys(pages), layers: layers);

  static List<BrushFrameKey> _conteInkKeys(List<ContePageLayout> pages) => [
    for (final page in pages)
      for (final ink in conteInkMarks(page, page.metrics)) ink.key,
  ];

  Cut? _conteCutById(String cutId) =>
      cutPositionOnCurrentTimeline(_project, CutId(cutId))?.cut;

  /// Renders each cell picture the conte [pages] name, once — a window's
  /// [width] wide ([contePictureRenderWidth]) — cut from the frame's one
  /// picture as the conte tab's are ([PanelPictures]; the tab holds them at
  /// its cells' size, a page's are cut again). [have] says which keys the
  /// caller already holds, and [take] receives each as the engine keeps it
  /// ([PanelPictures.frame]) and frees it: each export reads it back as it
  /// takes it, once — a page as a picture to draw, the PDF as its file
  /// keeps it ([ContePdfPictures.takeCell]).
  ///
  /// 🚨A PAGE BEGUN IS DRAWN WHOLE, the run told to stop or not: it is written
  /// where it is a file of its own, and a preview's is no run's at all. Only
  /// the PDF, which writes nothing once it is stopped, holds the rest for
  /// made ([have]). ↩️The walk itself stopped: a page of a run cancelled
  /// while it was drawn went out with its other cells blank, and the preview
  /// drew no picture till the next run began.
  ///
  /// ⛔ONE WALK FOR BOTH CONTE EXPORTS. The sheets and the PDF each wrote
  /// out the page/cell nesting, the (cut, frame) dedupe key and the
  /// missing-cut skip; the picture a cell names is one
  /// question, and asking it twice is how one exporter starts framing a
  /// different picture than the other.
  Future<void> _forEachContePicture(
    List<ContePageLayout> pages, {
    required int width,
    required bool Function(SheetPictureKey key) have,
    required Future<void> Function(SheetPictureKey key, GpuShown frame) take,
  }) async {
    _contePictureSize = _session.camera.cameraFrameSize.scaledToWidth(width);
    // A cell lands as the conte tab's 「카메라 품질」 says (F-652-Q3), its
    // rows as a file writes them ([PanelPictures.leavingOut]).
    final panels = PanelPictures(
      session: _session,
      landing: () => _specs.conte.cameraLook,
      leavingOut: _goingWithout,
    );
    for (final page in pages) {
      for (final cell in page.cells) {
        final picture = contePictureOf(cell, page.metrics);
        final key = picture.key;
        if (have(key)) {
          continue;
        }
        final cut = _conteCutById(cell.cutId);
        if (cut == null) {
          continue;
        }
        _sheetPartsMade += 1;
        Future<GpuShown?> made() => panels.frame(
          cut,
          picture.pictureFrame,
          width: contePictureRenderWidth(picture, page.metrics, width),
          region: picture.canvasRegion,
        );
        // A panel the graphics device refuses is left blank on its page, the
        // book's others as they are. ⛔Asked of a run alone: a preview says
        // it on the panel (`ExportPreviewPanel`).
        final frame = _isExporting
            ? await _pastRefused(
                made,
                place: (
                  of: cutNameWritten(cut.name),
                  frame: picture.pictureFrame,
                ),
                without: () async => null,
              )
            : await made();
        if (frame != null) {
          await take(key, frame);
        }
      }
    }
  }


  /// One conte page rendered with its cell pictures and sheet ink alive
  /// for exactly that render and disposed after — the preview's and the
  /// page-image export's one routine; they differ only in the values they
  /// pass ([pictureWidth], and [outputSize] for a fitted preview against
  /// [scale] for a run — both already [renderContePageImage]'s own).
  /// [layers] draws a Photoshop document's row (I-117), with the pictures
  /// and the ink made only where they are drawn.
  Future<ui.Image> _renderContePage(
    ContePageLayout page,
    ConteSheetSource source, {
    required int pictureWidth,
    CanvasSize? outputSize,
    required ConteWords words,
    Set<SheetPaintLayer>? layers,
  }) async {
    final pictures = drawsSheetLayer(layers, SheetPaintLayer.picture)
        ? await _renderContePictures([page], width: pictureWidth)
        : <SheetPictureKey, ui.Image>{};
    final _SheetInkRun ink;
    try {
      ink = await _renderConteInk([page], layers: layers);
    } on Object {
      for (final image in pictures.values) {
        image.dispose();
      }
      rethrow;
    }
    final images = _sheetImageRun();
    try {
      return await renderContePageImage(
        page: page,
        source: source,
        pictureFor: (picture, _) => pictures[picture.key],
        images: images,
        inkImageFor: (key) => ink.rasters[key],
        inkPhotosFor: (key) => ink.photos[key] ?? const [],
        picturesOverInk: contePicturesOverInkIn(_session, page),
        outputSize: outputSize,
        words: words,
        layers: layers,
      );
    } finally {
      for (final image in pictures.values) {
        image.dispose();
      }
      images.dispose();
      _disposeSheetInk(ink);
    }
  }

  /// Renders every cell's picture once, a window's [width] wide.
  Future<Map<SheetPictureKey, ui.Image>> _renderContePictures(
    List<ContePageLayout> pages, {
    required int width,
  }) async {
    final images = <SheetPictureKey, ui.Image>{};
    try {
      await _forEachContePicture(
        pages,
        width: width,
        have: images.containsKey,
        take: (key, frame) async {
          try {
            images[key] = await pictureOfLaid(frame);
          } finally {
            frame.free();
          }
        },
      );
    } on Object {
      // A failed render must not strand the ones already made.
      for (final image in images.values) {
        image.dispose();
      }
      rethrow;
    }
    return images;
  }

  Set<CanvasSize> _scopeCanvasSizes(ExportScopeKind scope) {
    return resolveExportCuts(
      project: _project,
      activeCutId: _activeCut.id,
      range: scope == ExportScopeKind.project
          ? ExportRange.allCuts
          : ExportRange.activeCut,
    ).map((cut) => cut.canvasSize).toSet();
  }

  /// The Image tab's frame: the transport owns it (seeded from the editing
  /// playhead on open) — what the preview shows IS what exports.
  int _currentImageFrame() {
    final duration = math.max(1, _activeCut.duration);
    return _imageFrame.clamp(0, duration - 1);
  }

  @visibleForTesting
  int get debugImageFrame => _currentImageFrame();

  /// Test seam: the live tab specs (scope defaults, formats).
  @visibleForTesting
  ExportTabSpecs get debugSpecs => _specs;

  /// Test seam: the size the conte's cell pictures were last rendered at —
  /// what a page-image run asks, which its PNG files cannot tell a test.
  @visibleForTesting
  CanvasSize? get debugContePictureSize => _contePictureSize;
  CanvasSize? _contePictureSize;

  /// Test seam: how many of a sheet's costly parts — a conte cell's
  /// picture, a window of saved ink — the runs have made, which no file
  /// can tell a test: a Photoshop document's row makes only the parts it
  /// draws (I-117).
  @visibleForTesting
  int get debugSheetPartsMade => _sheetPartsMade;
  int _sheetPartsMade = 0;

  String _sequenceFileNameFor(int index) {
    final number = '${index + 1}'.padLeft(
      _specs.sequence.naming.digits,
      '0',
    );
    final extension = _specs.sequence.format.stillFormat.fileExtension;
    return '${_typedName(ExportTab.sequence)}_$number.$extension';
  }

  /// The two sentences EVERY export ends with. Six routines wrote the
  /// cancelled one out and four the finished one, which is how one of them
  /// came to count files while it named frames — so the wording, and the
  /// pluralisation that goes with it, lives here once.
  ///
  /// ↩️The wording lives in the string tables now (F-124, 2026-09-16), and a
  /// count arrives already said with its noun: the `_plural` that stood here
  /// glued an English `s` onto every noun, which no other language can say.
  String _exportCancelled(String kept) =>
      AppText.strings.exCancelledAfter(kept);

  String _exportDone(String written, {int skipped = 0}) => skipped > 0
      ? AppText.strings.exDoneSkipped(written, skipped)
      : AppText.strings.exDone(written);

  // --- preview: the file each tab would write, as a document ----------------

  /// The file the tab stood on would write, as the document its preview
  /// shows ([ExportPreviewPanel]) — or null while it has nothing to write.
  ///
  /// ⚠️THE SWITCH STAYS A SWITCH. Several questions in this window dispatch
  /// on [_tab] and a tab-shaped object would gather them — but the set of
  /// tabs is the product's closed list, and Dart's exhaustive switch already
  /// refuses to compile until a new one is answered EVERYWHERE.
  ExportPreviewDocument? _previewDocument() => switch (_tab) {
    ExportTab.sequence => _sequencePreview(),
    ExportTab.image => _imagePreview(),
    ExportTab.cels || ExportTab.aeScript => _celsPreview(),
    ExportTab.simpleCels => _simpleCelsPreview(),
    ExportTab.conte => _contePreview(),
  };

  /// What the file the tab stood on is — the band its preview wears, with a
  /// file to show or none yet ([ExportPreviewShape]): frames that run (the
  /// Sequence and Image tabs, and a cut's film the Cels list stands on),
  /// pages a book turns, or one picture (a cel) — with pages of its own, on
  /// a digital sheet file.
  ExportPreviewShape _previewShape() => switch (_tab) {
    ExportTab.sequence || ExportTab.image => ExportPreviewShape.runs,
    ExportTab.cels || ExportTab.aeScript =>
      _filmShown() != null
          ? ExportPreviewShape.runs
          : _digitalSheetShown() != null
          ? ExportPreviewShape.turned
          : ExportPreviewShape.single,
    ExportTab.simpleCels || ExportTab.conte => ExportPreviewShape.book,
  };

  /// The page of it the window stands on — on a cut's film, its frame; on a
  /// digital sheet file, the page of it.
  int _previewPage() => switch (_tab) {
    ExportTab.sequence => _sequencePosition,
    ExportTab.image => _currentImageFrame(),
    ExportTab.cels || ExportTab.aeScript =>
      _filmShown() != null
          ? _filmPosition
          : _digitalSheetShown()?.at ?? math.max(0, _celPages().at),
    ExportTab.simpleCels => _simpleCelShown(_simpleCelsPlan().length),
    ExportTab.conte => _contePosition,
  };

  /// The preview moved to [page] — a hand on its transport or its page
  /// cluster, or its run. (A row's drawings are turned by the list's band:
  /// [_stepCel]; a film's frames run on its transport, and a digital sheet
  /// file's pages are turned under the preview.)
  void _turnPreviewTo(int page) => setState(() {
    switch (_tab) {
      case ExportTab.sequence:
        _sequencePosition = page;
      case ExportTab.image:
        _imageFrame = page;
      case ExportTab.conte:
        _contePosition = page;
      case ExportTab.simpleCels:
        _simpleCelPosition = page;
      case ExportTab.cels || ExportTab.aeScript:
        if (_filmShown() != null) {
          _filmPosition = page;
        } else if (_digitalSheetShown() case final shown?) {
          _sheetTurnedTo = (of: shown.sheet.of.id, page: page);
        }
    }
  });

  /// The pixels a frame of [cut] is written at under [mode].
  CanvasSize _frameSizeOf(Cut cut, ExportSizeMode mode) =>
      mode == ExportSizeMode.camera
      ? _session.camera.cameraFrameSize
      : cut.canvasSize;

  /// The project's rate, for a preview that runs.
  double get _previewRate => _session.projectSettings.projectFps.toDouble();

  ExportPreviewDocument? _sequencePreview() {
    final spec = _specs.sequence;
    final axis = _sequenceAxisPlan();
    if (axis.isEmpty) {
      return null;
    }
    return _runningPreview(
      (ExportTab.sequence, spec.scope),
      axis,
      _sequenceRun,
    );
  }

  /// The Sequence tab's run, as its preview shows it and its movie writes it.
  _FrameRun get _sequenceRun {
    final spec = _specs.sequence;
    return (
      format: spec.format,
      sizeMode: spec.sizeMode,
      layerFx: spec.layerFx,
      cameraLook: spec.cameraLook,
      withSound: spec.includeAudio,
    );
  }

  /// [plan]'s frames as a preview that RUNS, each the picture [run] writes
  /// it as — the Sequence tab's, and a cut's film on the Cels list (I-151:
  /// 「누르면 미리보기창이 영상 미리보기로 바뀌는등」).
  ExportPreviewDocument _runningPreview(
    Object subject,
    List<ExportFrameTask> plan,
    _FrameRun run,
  ) {
    final (:format, :sizeMode, :layerFx, :cameraLook, withSound: _) = run;
    final renderer = _previewRendererFor(
      layerFx: layerFx,
      cameraLook: cameraLook,
      format: format,
    );
    // A film's frame is the one its file holds ([_writeFilm]): the stage
    // and its paper, the tracks over it, the pose and the fade, and the
    // ground of a frame nothing plays in (export-film-preview-is-not-the-
    // film). A picture sequence's is the still its run writes — clean, a
    // compositing source.
    final film = format.isVideo;
    return ExportPreviewDocument(
      subject: subject,
      look: (sizeMode, layerFx, cameraLook, _groundKeyOf(format), film),
      framesPerSecond: _previewRate,
      pageCount: plan.length,
      opensAlpha: format.wantsAlpha,
      sizeOf: (page) => _frameSizeOf(plan[page].cut, sizeMode),
      renderAt: (page, size) async => film
          ? await renderer.renderVideoFrame(
              plan[page],
              sizeMode,
              preserveAlpha: format.wantsAlpha,
              outputSize: size,
            )
          : plan[page].isGap
          ? null
          : await renderer.renderComposite(
              plan[page],
              sizeMode,
              outputSize: size,
            ),
    );
  }

  /// The document the Cels list stands on, or null while it stands on a
  /// drawing or on nothing.
  ExportDocumentSheet? _documentShown() {
    final (cut: _, :pages, :at) = _celPages();
    return pages.isEmpty
        ? null
        : switch (pages[math.max(0, at)]) {
            final ExportDocumentSheet sheet => sheet,
            _ => null,
          };
  }

  /// The cut's film the Cels list stands on, or null while it stands on
  /// something else.
  ExportDocumentSheet? _filmShown() => switch (_documentShown()) {
    final sheet? when sheet.kind == ExportCelKind.video => sheet,
    _ => null,
  };

  /// The digital sheet file the Cels list stands on — the pages of the
  /// sheets it holds and the one turned to — or null while it stands on
  /// something else.
  ({ExportDocumentSheet sheet, List<ExportSheetPage> pages, int at})?
  _digitalSheetShown() {
    final sheet = _documentShown();
    if (sheet == null || !sheet.digital) {
      return null;
    }
    final pages = sheet.pagesShown(_sheetPagesOf);
    final turned = _sheetTurnedTo;
    return (
      sheet: sheet,
      pages: pages,
      at: turned?.of == sheet.of.id
          ? math.min(turned!.page, pages.length - 1)
          : 0,
    );
  }

  /// The Image tab's cut, frame by frame: what the transport stands on IS
  /// the frame that is written.
  ExportPreviewDocument _imagePreview() {
    final spec = _specs.image;
    final cut = _activeCut;
    final asShown = _asShownPageOf(spec);
    return ExportPreviewDocument(
      subject: ExportTab.image,
      look: (
        spec.sizeMode,
        spec.layerFx,
        spec.cameraLook,
        _groundKeyOf(spec.format),
        spec.format.keepsRowsApart,
      ),
      framesPerSecond: _previewRate,
      pageCount: math.max(1, cut.duration),
      opensAlpha: spec.format.wantsAlpha,
      sizeOf: (_) => _frameSizeOf(cut, spec.sizeMode),
      renderAt: (page, size) =>
          asShown(ExportFrameTask(cut: cut, frameIndex: page), size),
    );
  }

  /// How a page that is a frame as shown is drawn — the image tab's frame
  /// and a Simple Cels file (I-220) alike: the ONE render the file written
  /// of it is read back through (F-547, `renderAsShown`).
  Future<ui.Image?> Function(ExportFrameTask task, CanvasSize size)
  _asShownPageOf(ImageExportSpec spec) {
    final renderer = _previewRendererFor(
      layerFx: spec.layerFx,
      cameraLook: spec.cameraLook,
      format: spec.format,
    );
    final guideInk = guideColorOf(context);
    return (task, size) => renderer.renderAsShown(
      task,
      spec.sizeMode,
      guideInk: guideInk,
      outputSize: size,
    );
  }

  // --- the Simple Cels tab (I-220) -----------------------------------------

  /// The layer the Simple Cels tab writes the drawings of: the one in hand,
  /// in the cut the window stands on — none where it is no row of that cut.
  /// 🗣️I-220-Q1 (유저 2026-12-12): 「지금 레이어 하나(스크립트 그대로)」.
  Layer? _simpleCelsRow() => switch (_session.activeLayerId) {
    final id? => _activeCut.layers.byId(id),
    null => null,
  };

  /// Where on [row] the tab reads its drawings: the timeline's selection
  /// where it holds [row], and the row whole where none does — 🗣️I-220-Q2
  /// (유저 2026-12-12): 「타임라인의 선택 범위(스크립트 그대로)」. The band's
  /// rows as its owner answers them to every band verb
  /// (`RangeSelections.cellBandRows`).
  FrameSpan? _simpleCelsSpan(Layer row) {
    for (final band in _session.rangeSelections.cellBandRows()) {
      if (band.layer.id == row.id) {
        return (start: band.start, endExclusive: band.endExclusive);
      }
    }
    return null;
  }

  /// The Simple Cels tab's files ([buildExportSimpleCelsPlan]).
  List<ExportSimpleCel> _simpleCelsPlan() {
    final row = _simpleCelsRow();
    if (row == null) {
      return const [];
    }
    final spec = _specs.simpleCels;
    return buildExportSimpleCelsPlan(
      project: _project,
      cut: _activeCut,
      row: row,
      span: _simpleCelsSpan(row),
      naming: spec.naming,
      fileExtension: spec.format.stillFormat.fileExtension,
      drawn: _session.layerStack.celHoldsAPicture,
    );
  }

  /// The file of a run of [count] the preview stands on.
  int _simpleCelShown(int count) =>
      _simpleCelPosition.clamp(0, math.max(0, count - 1));

  /// The Simple Cels tab's files, a page each: the screen of the frame its
  /// drawing first shows at, as the image tab draws its one — the very
  /// render the run writes it through ([_exportSimpleCels]).
  ExportPreviewDocument? _simpleCelsPreview() {
    final plan = _simpleCelsPlan();
    if (plan.isEmpty) {
      return null;
    }
    final spec = _specs.simpleCels.picture;
    final asShown = _asShownPageOf(spec);
    return ExportPreviewDocument(
      subject: (ExportTab.simpleCels, _activeCut.id),
      // Which frame each page is the screen of is part of how it looks:
      // another layer or another selection is another book.
      look: (
        _groundKeyOf(spec.format),
        spec.format.keepsRowsApart,
        [for (final file in plan) file.task.frameIndex].join(','),
      ),
      pageCount: plan.length,
      opensAlpha: spec.format.wantsAlpha,
      sizeOf: (page) => _frameSizeOf(plan[page].task.cut, spec.sizeMode),
      renderAt: (page, size) => asShown(plan[page].task, size),
    );
  }

  /// The row the Cels list stands on, as the drawings it turns through —
  /// each of them ONE picture ([ExportPreviewShape.single]): a cel is a file
  /// of its own, and the list's band is what turns from one to the next.
  ExportPreviewDocument? _celsPreview() {
    final (:cut, :pages, at: _) = _celPages();
    if (pages.isEmpty) {
      return null;
    }
    // A film runs: its frames, as the run writes them ([_cutFilmFile]).
    final film = _filmShown();
    if (film != null) {
      final plan = _cutFilmPlan(film.of, _celsSpec);
      // The rows it holds are part of what a film is: another set of them
      // is another film to draw (F-618 ①).
      final holds = [
        for (final id in _filmLayersOf(film.of, _celsSpec)) id.value,
      ]..sort();
      return plan.isEmpty
          ? null
          : _runningPreview(
              (_tab, film.idValue, holds.join('\u0000')),
              plan,
              _cutFilmRun(_celsSpec),
            );
    }
    final face = _documentFace;
    final digital = _digitalSheetShown();
    if (digital != null) {
      final pictures = [
        for (final page in digital.pages) _timesheetPicture(page, face),
      ];
      return ExportPreviewDocument(
        subject: (_tab, 'sheet file', digital.sheet.of.id),
        look: [for (final picture in pictures) picture.look].join('\n'),
        pageCount: pictures.length,
        sizeOf: (page) => pictures[page].size,
        renderAt: (page, size) => pictures[page].render(size),
      );
    }
    final guideInk = guideColorOf(context);
    final pictures = [
      for (final sheet in pages) _sheetPicture(sheet, face, guideInk),
    ];
    return ExportPreviewDocument(
      subject: (_tab, cut.id),
      // Every setting that changes a picture is in its look: two papers of
      // the same cut must not share a render.
      look: [for (final picture in pictures) picture.look].join('\n'),
      pageCount: pages.length,
      // A cel is open where its format says; a document is its paper.
      opensAlpha:
          _celsSpec.format.wantsAlpha && pages.first is ExportCelSheet,
      sizeOf: (page) => pictures[page].size,
      renderAt: (page, size) => pictures[page].render(size),
    );
  }

  /// The drawings the row stood on turns through, where the one shown
  /// stands among them (-1 while none is), and the cut the list shows.
  ({Cut cut, List<ExportListSheet> pages, int at}) _celPages() {
    final (plan: _, :cut, :rows, :standing) = _celsList();
    final row = standing.rowIn(rows);
    final pages = row == null
        ? const <ExportListSheet>[]
        : exportCelsPagesShowing(row, standing.shown);
    return (
      cut: cut,
      pages: pages,
      at: pages.indexWhere((sheet) => sheet.idValue == standing.shown),
    );
  }

  /// [sheet] as a picture: the pixels its file is written at, what decides
  /// how it looks, and its render at a size — the very render the run
  /// writes it through, the guides laid over a drawing in [guideInk].
  ///
  /// ONE place tells a cel from a timesheet's page from a cut envelope: the
  /// three answers were each a walk over the same question.
  _ListedPicture _sheetPicture(
    ExportListSheet sheet,
    TextStyle face,
    Color guideInk,
  ) {
    final spec = _celsSpec;
    if (sheet is ExportCelSheet) {
      final renderer = _previewRendererFor(
        // The preview shows what the export writes — same switches.
        layerFx: spec.layerFx,
        cameraLook: spec.cameraLook,
        format: spec.format,
      );
      return (
        size: _frameSizeOf(sheet.look.cut, spec.sizeMode),
        look: celGroupPreviewKey(
          sheet.look,
          spec,
          backgroundKey: _groundKeyOf(spec.format),
        ),
        render: (size) => renderer.renderCelGroup(
          sheet.look,
          spec.sizeMode,
          outputSize: size,
          guideColor: guideInk,
        ),
      );
    }
    // What the list holds that is no drawing is a page of a document.
    final page = sheet as ExportDocumentSheet;
    final owner = page.of.id.value;
    if (page.kind == ExportCelKind.envelope) {
      final paper = cutEnvelopePaperSize(
        mode: spec.envelopePaper,
        cut: page.of,
      );
      final form = _project.timesheetInfo.envelopeFormId;
      return (
        size: CanvasSize(width: paper.width, height: paper.height),
        look:
            'envelope:$owner:$form:${spec.envelopePaper.toJson()}:'
            '${face.fontFamily}',
        render: (size) => _renderEnvelope(
          _envelopeTask(page),
          face: face,
          outputSize: (width: size.width, height: size.height),
        ),
      );
    }
    return _timesheetPicture(page.pagesShown(_sheetPagesOf).first, face);
  }

  /// Page [shown] of a timesheet as a picture ([_sheetPicture]).
  _ListedPicture _timesheetPicture(ExportSheetPage shown, TextStyle face) => (
    size: _sheetDocFor(shown.of).$2.paperPixelSize,
    look: 'sheet:${shown.of.id.value}:${shown.page}:${face.fontFamily}',
    render: (size) => _renderSheetPage(
      _sheetPageTask(shown, fileName: ''),
      face: face,
      outputSize: size,
    ),
  );

  /// The conte book, a page a page.
  ExportPreviewDocument? _contePreview() {
    final (source, pages) = _conteSheet();
    if (pages.isEmpty) {
      return null;
    }
    // The printed words are part of the look: switching the notation
    // language must not show the other language's page.
    final language = _notationLanguage;
    final words = conteWordsIn(language);
    final camera = _session.camera.cameraFrameSize;
    return ExportPreviewDocument(
      subject: ExportTab.conte,
      look: (language, _specs.conte.cameraLook),
      pageCount: pages.length,
      sizeOf: (page) => pages[page].metrics.paperPixelSize,
      renderAt: (page, size) => _renderContePage(
        pages[page],
        source,
        // A cell's picture at the share of its own pixels the page is drawn
        // at — the run's are the camera's, on a page at its paper's pixels.
        pictureWidth: math.max(
          1,
          (camera.width *
                  size.width /
                  pages[page].metrics.paperPixelSize.width)
              .round(),
        ),
        outputSize: size,
        words: words,
      ),
    );
  }

  /// The span IN/OUT keep on the sequence axis, as the transport's range row
  /// holds it. An end at its own end of the axis is no trim at all — the
  /// untrimmed run is the one that keeps a project's gaps
  /// ([_sequencePlanForRun]).
  TransportRange _sequenceRange() {
    final length = _sequenceAxisPlan().length;
    final kept = _keptOf(math.max(1, length));
    return TransportRange(
      inFrame: kept.first,
      outFrame: kept.last,
      onChanged: length > 1 && !_isExporting
          ? (start, end) => setState(
              () => _trim = (
                inFrame: start <= 0 ? null : start,
                outFrame: end >= length - 1 ? null : end,
              ),
            )
          : null,
    );
  }

  /// The name the page under preview is written under — and whether it
  /// names a picture the run does NOT write, which the plate says in the
  /// ink of what is off ([ExportPreviewPanel.fileAbsent]).
  ({String? name, bool absent}) _previewFile() {
    switch (_tab) {
      case ExportTab.sequence:
        final spec = _specs.sequence;
        if (spec.format.isVideo) {
          return (name: _firstOutputFile(), absent: false);
        }
        final length = _sequenceAxisPlan().length;
        if (length == 0) {
          return (name: null, absent: false);
        }
        final page = _sequencePosition.clamp(0, length - 1);
        final kept = _keptOf(length);
        // Stills are numbered through the frames IN/OUT keep. A frame
        // outside them is no file: it says which frame it is.
        return page < kept.first || page > kept.last
            ? (name: 'F${page + 1}', absent: true)
            : (name: _sequenceFileNameFor(page - kept.first), absent: false);
      case ExportTab.image:
        return (name: _firstOutputFile(), absent: false);
      case ExportTab.cels || ExportTab.aeScript:
        final (cut: _, :pages, :at) = _celPages();
        if (at < 0) {
          return (name: null, absent: false);
        }
        // The file exactly as the naming rule will write it, extension
        // included (유저 2026-09-09: 「이름 규칙같은거에서 적용된걸 그대로 …
        // A0001.png 이런식으로 확장자까지」) — a file turned off by the name
        // it keeps. ↩️A drawing that could be no file was turned through
        // too, on a row that was off, and named by its whole name
        // (export-four-tabs).
        final sheet = pages[at];
        return (name: sheet.fileName, absent: !sheet.written);
      case ExportTab.simpleCels:
        final plan = _simpleCelsPlan();
        final page = plan.isEmpty ? null : plan[_simpleCelShown(plan.length)];
        return (name: page?.fileName, absent: false);
      case ExportTab.conte:
        final (_, pages) = _conteSheet();
        if (pages.isEmpty) {
          return (name: null, absent: false);
        }
        return (
          name:
              _loneFileName() ??
              _contePageFileName(
                _contePosition.clamp(0, pages.length - 1),
                pages.length,
              ),
          absent: false,
        );
    }
  }

  /// Settles where the window stands after a change: a row that left the
  /// Cels list, or a drawing that can be no file, is not kept stood on
  /// behind the board's back — the nearest one left is, and it STAYS stood
  /// on (유저 2026-10-06: 「서있는 상태나 마찬가지지」). A drawing turned off
  /// stays shown (F-688-Q1, [exportCelsPagesShowing]).
  void _settleStanding() {
    if (_picksCels) {
      _celStanding = _celsList().standing;
    }
  }

  // --- summaries ------------------------------------------------------------

  /// THE FIRST FILE THIS TAB WRITES.
  ///
  /// 🚨ONE ANSWER FOR TWO SURFACES (감사 2026-09-09). The preview's name
  /// plate and the naming accordion's summary both say 「what comes out」,
  /// and each used to work it out for itself — the same walk over the
  /// same plan, written twice. They had already drifted apart in three
  /// places, and one of them was a LIE: the summary printed a hardcoded
  /// `CUT1.xdts` for every project, whatever the cut was called. (The other
  /// two: the summary showed nothing at all on the Image tab, and showed
  /// the numbered still name while the Sequence tab was set to video.)
  ///
  /// ⛔The SHAPING stays with each caller — the arrow, the ellipsis, the
  /// empty word. Only the question 「which file」 is answered here.
  ///
  /// ↩️It said whether more follow until 2026-11-30. Nothing had read that
  /// since 57dabaf71 (10-06), and it answered 「several?」 apart from
  /// [_onlyOutputName] — which a lone digital sheet's ink folder showed.
  String? _firstOutputFile() {
    if (_tab == ExportTab.conte && _conteSheet().$2.isEmpty) {
      return null;
    }
    final lone = _loneFileName();
    if (lone != null) {
      return lone;
    }
    switch (_tab) {
      case ExportTab.cels || ExportTab.aeScript:
        return _celGroupPlan().writtenFileNames.firstOrNull;
      case ExportTab.simpleCels:
        return _simpleCelsPlan().firstOrNull?.fileName;
      case ExportTab.conte:
        return _contePageFileName(0, _conteSheet().$2.length);
      case ExportTab.sequence || ExportTab.image:
        // What is left once the lone files are answered: numbered stills.
        return _sequenceFileNameFor(0);
    }
  }

  /// What the two surfaces say when the tab writes nothing — the tabs that
  /// write cels count cels, every other tab counts cuts.
  String _nothingToWriteText() => switch (_tab) {
    ExportTab.cels || ExportTab.aeScript || ExportTab.simpleCels =>
      AppText.strings.exNoCels,
    ExportTab.sequence || ExportTab.image || ExportTab.conte =>
      AppText.strings.exNoCuts,
  };

  /// Every extension a format of the window writes — read off the lineups,
  /// so a format that joins them swaps here too. ↩️Spelled out by hand, it
  /// knew PNG · JPG · PSD and none of the four that joined in I-117.
  static final List<String> _knownExtensions = [
    for (final container in ExportVideoContainer.values)
      '.${container.fileExtension}',
    for (final still in ExportStillFormat.values) '.${still.fileExtension}',
    '.pdf',
  ];

  /// [name] less a format's extension written after it.
  static String _withoutKnownExtension(String name) {
    final lower = name.toLowerCase();
    for (final known in _knownExtensions) {
      if (lower.endsWith(known)) {
        return name.substring(0, name.length - known.length);
      }
    }
    return name;
  }

  /// The name typed for [tab]'s files — or, while its field is empty,
  /// what they are called meanwhile, the name shown behind the field
  /// ([_nameFieldOf]). An extension typed after it is not part of it: the
  /// format names the extension, so a stale one swaps instead of stacking
  /// (`name.mp4` + MOV → `name.mov`, never `name.mp4.mov`).
  String _typedName(ExportTab tab) {
    final field = _nameFieldOf(tab)!;
    final typed = field.controller.text.trim();
    return _withoutKnownExtension(typed.isEmpty ? field.unnamed : typed);
  }

  /// A lone file's name with the CURRENT format's extension.
  String _singleFileName(ExportTab tab, String extension) =>
      '${_typedName(tab)}.$extension';

  bool get _canExport => !_isExporting && _writesAnything;

  /// Whether this tab's run writes any file at all.
  bool get _writesAnything {
    switch (_tab) {
      case ExportTab.sequence:
        return _sequencePlanForRun(
          video: _specs.sequence.format.isVideo,
        ).isNotEmpty;
      case ExportTab.image:
        return true;
      case ExportTab.cels || ExportTab.aeScript:
        return _celGroupPlan().length > 0;
      case ExportTab.simpleCels:
        return _simpleCelsPlan().isNotEmpty;
      case ExportTab.conte:
        return _conteSheet().$2.isNotEmpty;
    }
  }

  // --- export runners -------------------------------------------------------

  /// Where the run writes the file a rule or a field calls [name]: under
  /// that name in [_outputDirectory] — or, for the lone file of a run asked
  /// a place of its own, at that place whatever it was to be called.
  String _joinLocation(String name) =>
      _placedFile ?? '$_outputDirectory${Platform.pathSeparator}$name';

  /// Makes the folder [path] is written in — one its name carries, a cut's
  /// (I-153) — save for the place a save window answered ([_placedFile]):
  /// that folder stands, and on macOS the answer is all the sandbox lets
  /// the app touch, so nothing is made or looked for around it (H112-Q5,
  /// [outputsAskedTheirPlaceFirst]).
  Future<void> _folderReadyFor(String path) async {
    if (path != _placedFile) {
      await File(path).parent.create(recursive: true);
    }
  }

  /// Writes [bytes] whole as the run's file [path].
  Future<void> _writeWhole(String path, List<int> bytes) async {
    await _folderReadyFor(path);
    await File(path).writeAsBytes(bytes, flush: true);
    _wrote(path);
  }

  /// [path], a file of the run under way, is written: one of those it leaves
  /// ([_made]) — where it was asked. One made in a room is not there to
  /// stay, and the hand-over says where it went ([_handOverOutboxes]).
  void _wrote(String path) {
    if (_runOutbox == null) {
      _made.add(path);
    }
  }

  /// Lets go of what the run before left ([_made]), and of the rooms it was
  /// kept in.
  void _letGoOfTheMade() {
    _made.clear();
    final outboxes = [..._outboxesMadeIn];
    _outboxesMadeIn.clear();
    _discardOutboxes(outboxes);
  }

  /// Test seam: hears every step a run reports, which the bar — counted in
  /// its own pixels, and laid out only when a frame is drawn — cannot show
  /// a test while the run is under way.
  @visibleForTesting
  void Function(int completed, int total)? debugOnProgress;

  /// Test seam: holds every run where it starts — under way, its Cancel and
  /// its bar standing, nothing written yet — until what it answers is done.
  /// A test that reads the window while a run is in flight holds it here.
  ///
  /// ↩️Such a test held its run at iOS's hand-over, which every export took
  /// there; since H112-Q1 several outputs are asked a folder first on iOS
  /// too, and a road is no hold — which window opens, and when, is the
  /// door's.
  @visibleForTesting
  Future<void> Function()? debugHoldEachRun;

  void _reportProgress(int completed, int total) {
    debugOnProgress?.call(completed, total);
    if (mounted) {
      _progress.value = (
        end: total <= 0 ? 0 : completed * _barPixels ~/ total,
        of: _barPixels,
      );
    }
    final jobId = _activeJobId;
    if (jobId != null) {
      _queue.update(
        jobId,
        (job) => job.copyWith(completed: completed, total: total),
      );
    }
  }

  Future<void> _runGuarded(Future<String> Function() run) async {
    _leaveOutNothing();
    _letGoOfTheMade();
    setState(() {
      _isExporting = true;
      _cancelRequested = false;
    });
    try {
      final message = await run();
      if (mounted) {
        setState(() => _statusMessage = message);
      }
    } on Object catch (error) {
      if (mounted) {
        setState(
          () => _statusMessage = AppText.strings.exFailed(_saidOf(error)),
        );
      }
    } finally {
      if (mounted) {
        _progress.value = null;
        setState(() => _isExporting = false);
        _sayWhatWasLeftOut();
      }
    }
  }

  /// What ended a run, as the window says it: the error's own words — but a
  /// refusal of the graphics device, whose words are the engine's.
  static Object _saidOf(Object error) =>
      error is GpuRefused ? refusedFrameWhyWords(error) : error;

  /// What the files of the run just ended left out of them ([_leftOut]),
  /// in the notice a reader of a file says what it could not bring in —
  /// 🗣️I-117-Q2 (유저 2026-10-22): 「내보내기가 끝나면 무엇이 빠졌는지
  /// 알린다(PSD 를 읽을 때 못 담은 것을 알리듯이)」 — the one notice
  /// 「다른 이름으로 저장」's picture says it in too ([showWhatTheFileLeftOut]).
  void _sayWhatWasLeftOut() {
    final leftOut = [
      ..._leftOut,
      // The pictures the person said to go on without (-Q1).
      ..._unread.leftOutSaid(_session.unreadPictures),
      ..._refused.leftOutSaid(_session.framePlaceLabel),
    ];
    _leftOut.clear();
    unawaited(showWhatTheFileLeftOut(context, leftOut));
  }

  /// 🚨[render], a frame or a file of the run under way, drawn past each
  /// picture that would not read this moment ([UnreadCelsOfARun.past]): the
  /// window over this one asks of it — 다시 읽기, or 뺀 채로 내보내기.
  ///
  /// 🗣️an-export-goes-out-without-a-cel-it-could-not-read-a-moment-Q1
  /// (유저 2026-12-16): 「투명하게 공개하고 선택지 주는게 중요… 해당 상황
  /// 메시지로 알리고, 거기에 다시 읽기 시도하는 버튼 두고, 뺀 채로 내보내는
  /// 버튼 둠」. A window closed under it asks nothing, and the run stops
  /// with why.
  Future<T> _pastUnread<T>(Future<T> Function() render) => _unread.past(
    render,
    ask: (miss, ways) async {
      if (mounted) {
        await askOfAnUnreadCel(
          context,
          what: [..._session.unreadPictures.namesOf([miss.cel]).values],
          why: unreadCelWhyWords([miss]),
          ways: ways,
        );
      }
    },
    // From the store that keeps it: a sheet's ink is read again from its
    // sheet's (`EditorSessionManager.unreadPictures`).
    readAgain: _session.unreadPictures.readAgain,
  );

  /// 🚨[render], a frame or a file of the run under way, drawn past each
  /// picture that would not read ([_pastUnread]) and past the graphics
  /// device's refusal of it ([RefusedFramesOfARun.past]): the window over
  /// this one asks — 다시 그리기, or 뺀 채로 내보내기, [without] going out in
  /// the place of [place].
  Future<T> _pastRefused<T>(
    Future<T> Function() render, {
    required RefusedPlace place,
    required Future<T> Function() without,
  }) => _refused.past(
    () => _pastUnread(render),
    place: place,
    without: without,
    ask: (why, ways) async {
      if (mounted) {
        await askOfARefusedFrame(
          context,
          why: why,
          what: [
            refusedPlaceLine(
              place.of,
              from: place.frame,
              to: place.frame,
              framePlace: _session.framePlaceLabel,
            ),
          ],
          ways: ways,
        );
      }
    },
  );


  /// [run] where the destination sends it: into [_location] — its lone file
  /// at the place it was asked ([_placedFile]) — or, handing over, into
  /// an outbox of its own, answered with the run's sentence so the caller
  /// hands the outbox over when its time comes (at once for Export, after
  /// the last job for the queue). A run that was stopped or failed leaves
  /// nothing to hand over.
  ///
  /// A hand-over INTO a folder asked before the run ([ExportHandOver.into],
  /// a Drive folder) waits for no window: its outbox goes there the moment
  /// the run is done, and nothing is left for the caller to hand over.
  Future<({String message, String? outbox})> _runIntoDestination(
    Future<String> Function() run,
  ) async {
    await debugHoldEachRun?.call();
    final destination = _destination;
    if (destination is! ExportHandOver) {
      return (message: await run(), outbox: null);
    }
    final outbox = _freshOutbox();
    _runOutbox = outbox;
    try {
      final message = await run();
      // [_stoppedKeepsNothing].
      if (_cancelRequested) {
        _discardOutboxes([outbox]);
        return (message: message, outbox: null);
      }
      if (destination.into case final folder?) {
        final said = await _handOverOutboxes(
          [outbox],
          sentence: message,
          into: folder,
        );
        return (message: said ?? message, outbox: null);
      }
      return (message: message, outbox: outbox);
    } on Object {
      _discardOutboxes([outbox]);
      rethrow;
    } finally {
      _runOutbox = null;
    }
  }

  String _freshOutbox() {
    final outbox =
        '${SessionScratch.outboxFolder()}${Platform.pathSeparator}'
        '${DateTime.now().microsecondsSinceEpoch}';
    Directory(outbox).createSync(recursive: true);
    return outbox;
  }

  /// Hands everything the [outboxes] hold to the user in ONE window
  /// ([handOverFilesForUser]), and answers the sentence the run ends on
  /// when the hand-over changed it — declined, or failed on the way — or
  /// null when the run's own sentence stands. Export and the queue end
  /// their runs through it alike.
  ///
  /// What was handed over is gone from the room afterwards — and so is
  /// what the user let go — save for a file read from there still, which
  /// is there for the share window ([_made]). Backing out of the window is
  /// neither, and nor
  /// is a hand-over that failed half way (F-221-Q7): the hand-over asks
  /// about it, and opens the window again for what is left, before it
  /// answers here ([placedOrLetGo]). Only a failure with nothing left to
  /// place still ends the run on the failure.
  ///
  /// [sentence] is what the run said of its outputs. A lone file the window
  /// placed under a name of its own is named as it landed there
  /// ([HandOverPlaced.loneFileName]) — the name it was made
  /// under, which the sentence carries, swapped for it (H112, the Galaxy
  /// Tab: 「1.png (1)」 stood in the folder and the line said 「1.png」).
  ///
  /// [into] is the folder they were asked before the run, where they go
  /// with no window ([handOverFilesForUser]).
  Future<String?> _handOverOutboxes(
    List<String> outboxes, {
    String? sentence,
    ProviderDocument? into,
  }) async {
    try {
      final outputs = _outputsUnderNamesOfTheirOwn(outboxes);
      if (outputs.isEmpty || !mounted) {
        return null;
      }
      final handed = await handOverFilesForUser(
        context,
        paths: outputs,
        into: into,
      );
      if (handed is! HandOverPlaced) {
        return AppText.strings.exHandOverDeclined;
      }
      _made.addAll(handed.files);
      final made = fileNameOfPath(outputs.first);
      return switch ((sentence, handed.loneFileName)) {
        (final said?, final landed?) when landed != made => said.replaceAll(
          made,
          landed,
        ),
        _ => null,
      };
    } on Object catch (error) {
      return AppText.strings.exFailed(error);
    } finally {
      _discardOutboxes(outboxes);
    }
  }

  /// What the [outboxes] hold — every output of every job — each under a
  /// name no other of them wears.
  ///
  /// ONE window takes them all to ONE place, and each job of a queue made
  /// its own in a room of its own, so two jobs can each have made a
  /// `Project.png`. Side by side where the user puts them, the later would
  /// land on the earlier and the earlier would be gone — unasked, and with
  /// no window that could have asked (a desktop's save window asks about
  /// the name it is given; nothing here does). So the later one is renamed
  /// where it stands, by the bump a run gives a name it has already handed
  /// out ([bumpedOutputName]).
  ///
  /// By its WHOLE top-level name, file or folder alike: a folder that is
  /// bumped keeps its job's tree together, where two folders of one name
  /// would pour two jobs' cels into each other. And blind to case, as the
  /// disks these land on are.
  List<String> _outputsUnderNamesOfTheirOwn(List<String> outboxes) {
    final taken = <String>{};
    final outputs = <String>[];
    for (final outbox in outboxes) {
      final made = Directory(outbox).listSync()
        ..sort((a, b) => a.path.compareTo(b.path));
      for (final output in made) {
        final name = fileNameOfPath(output.path);
        final own = claimedOutputName(
          name,
          taken,
          keyOf: (name) => name.toLowerCase(),
          isFolder: output is Directory,
        );
        outputs.add(
          own == name
              ? output.path
              : output.renameSync('$outbox${Platform.pathSeparator}$own').path,
        );
      }
    }
    return outputs;
  }

  /// Deletes the [outboxes] — but one a file the run left is read from
  /// ([_made]), which goes when that file does ([_letGoOfTheMade]).
  void _discardOutboxes(List<String> outboxes) {
    for (final outbox in outboxes) {
      if (_made.any(
        (file) => file.startsWith('$outbox${Platform.pathSeparator}'),
      )) {
        _outboxesMadeIn.add(outbox);
        continue;
      }
      try {
        Directory(outbox).deleteSync(recursive: true);
      } on FileSystemException {
        // The room goes with the run.
      }
    }
  }

  /// The CURRENT tab's export, as one message-returning run — the Export
  /// button wraps it in the guard, the queue runner drives it per job.
  Future<String> _runCurrentTabExport() {
    switch (_tab) {
      case ExportTab.sequence:
        return _specs.sequence.format.isVideo
            ? _exportVideo()
            : _exportPngSequence();
      case ExportTab.image:
        return _exportCurrentFrame();
      case ExportTab.cels:
        return _exportCels();
      case ExportTab.simpleCels:
        return _exportSimpleCels();
      case ExportTab.conte:
        return _exportConte();
      case ExportTab.aeScript:
        return _exportAeScript();
    }
  }

  /// Public for tests; the Export button is the production entry point.
  ///
  /// 🗣️F-221 (유저 2026-10-06): the place is asked when the button is
  /// pressed — 「어차피 내보내기누르면 OS창 뜨게하는 최종통일안으로 통일할거니
  /// 문제없어보임」 — before the files are made where the platform can ask
  /// then, and once they are made where it cannot ([_askWhere]).
  Future<void> export() async {
    if (!_canExport) {
      return;
    }
    final destination = await _askIntoAndWhere();
    if (destination == null || !mounted) {
      return;
    }
    _takeDestination(destination);
    await _runGuarded(() async {
      final ran = await _runIntoDestination(_runCurrentTabExport);
      final outbox = ran.outbox;
      if (outbox == null) {
        return ran.message;
      }
      return await _handOverOutboxes([outbox], sentence: ran.message) ??
          ran.message;
    });
  }

  // --- the render queue (EX7) -----------------------------------------------

  /// The field [tab]'s files are named in, and what they are called while
  /// it is empty — the name shown behind it: what the export covers
  /// ([unnamedExportName]). The sequence covers the cut or the project, as
  /// its scope says; the image, the cut it is a frame of; the conte, the
  /// project. Null for the cels tab and the AE Script tab, whose files a
  /// rule names.
  ({TextEditingController controller, String unnamed})? _nameFieldOf(
    ExportTab tab,
  ) {
    final project = _project;
    return switch (tab) {
      ExportTab.sequence => (
        controller: _sequenceFileController,
        unnamed: unnamedExportName(
          project,
          cut: _specs.sequence.scope == ExportScopeKind.project
              ? null
              : _activeCut,
        ),
      ),
      ExportTab.image => (
        controller: _imageFileController,
        unnamed: unnamedExportName(project, cut: _activeCut),
      ),
      ExportTab.conte => (
        controller: _conteFileController,
        unnamed: unnamedExportName(project),
      ),
      ExportTab.cels || ExportTab.aeScript || ExportTab.simpleCels => null,
    };
  }

  /// The name of the LONE FILE this tab writes under a name typed for it —
  /// its field's, with the extension its format gives it — or null for a
  /// tab that writes files a rule names.
  ///
  /// ONE answer to "is this a single named file": the first file's name,
  /// the name a queued job carries and whether a place is asked with one
  /// file in mind each worked it out for themselves.
  String? _loneFileName() => switch (_tab) {
    ExportTab.image => _singleFileName(
      ExportTab.image,
      _specs.image.format.stillFormat.fileExtension,
    ),
    ExportTab.sequence when _specs.sequence.format.isVideo => _singleFileName(
      ExportTab.sequence,
      _specs.sequence.format.container.fileExtension,
    ),
    ExportTab.conte => switch (_specs.conte.documentExtension) {
      final extension? => _singleFileName(ExportTab.conte, extension),
      null => null,
    },
    _ => null,
  };

  /// Add to Queue: the current tab's spec and where it goes, frozen as a
  /// job. The picture renders at RUN time — the spec is the restorable part.
  ///
  /// The place is asked HERE, as Export asks it ([_askWhere]): a job that
  /// can be asked before its files are made is asked when it is queued, and
  /// one that cannot hands its outputs over once the queue has run
  /// ([runQueue]) — 🗣️유저 2026-10-06: 「ios처럼 퍼센테이지 이후에
  /// 위치저장하는 플랫폼만 큐가 끝날때 한번 위치 묻는건 어떻지?」.
  Future<void> addToQueue() async {
    if (!_canExport) {
      return;
    }
    final destination = await _askIntoAndWhere();
    if (destination == null || !mounted) {
      return;
    }
    _queue.enqueue(
      spec: _specs.specFor(_tab),
      destination: destination,
      tdtsInto: _tdtsInto,
      // What was typed, not what it makes: a field left empty comes back
      // empty, its file still called what the export covers.
      ofFilm: (
        typedName: _nameFieldOf(_tab)?.controller.text.trim(),
        trim: _trim,
      ),
    );
    _takeDestination(destination);
  }

  /// Puts [job]'s setup into the live form, so the window honestly shows
  /// what is about to render (or what is being edited).
  ///
  /// ⛔THE ONE PLACE A JOB BECOMES THE FORM. Editing a queued job and
  /// running the queue both land here; when they each wrote this out, a
  /// field added to a job reached one of them and silently rendered the
  /// other's stale value.
  void _loadJobIntoForm(ExportJob job) {
    setState(() {
      _tab = job.tab;
      _specs = _specs.withSpec(job.spec);
      _destination = job.destination;
      _tdtsInto = job.tdtsInto;
      _trim = job.ofFilm.trim;
      final field = _nameFieldOf(job.tab);
      final typed = job.ofFilm.typedName;
      if (field != null && typed != null) {
        field.controller.text = typed;
      }
      _syncControllersFromSpecs();
    });
  }

  /// A queued job clicked: its setup returns to the window for editing
  /// and the job leaves the queue (수정 후 재등록 — the v10 flow).
  void _restoreJob(ExportJob job) {
    if (job.status != ExportJobStatus.queued || _isExporting) {
      return;
    }
    _loadJobIntoForm(job);
    _queue.remove(job.id);
    _persist();
    _settleStanding();
  }

  void _removeJob(ExportJob job) {
    _queue.remove(job.id);
    setState(() {});
  }

  int? _activeJobId;

  /// Runs every queued job in order, loading each job's setup into the
  /// live state (the window honestly shows what renders). A failure marks
  /// the job and the runner CONTINUES (부분 실패); Cancel stops the
  /// current job and leaves the rest queued. The user's own setup returns
  /// when the queue rests ([_setupNow]).
  Future<void> runQueue() async {
    if (_isExporting || _queue.nextQueued == null) {
      return;
    }
    final setup = _setupNow();
    _leaveOutNothing();
    setState(() {
      _isExporting = true;
      _cancelRequested = false;
    });
    var succeeded = 0;
    var failed = 0;
    // Every job that hands over leaves its outbox here, and they go to the
    // user in ONE window once the last job is done — a queue of five does
    // not ask five times where its outputs go.
    final outboxes = <String>[];
    String? handOverSaid;
    // Whether the queue ran at all: backing out of a window that asks a
    // place runs nothing, and says nothing — as it does for Export.
    var ran = false;
    try {
      ran = await _placesStillFit();
      _letGoOfTheMade();
      while (ran && !_cancelRequested) {
        final job = _queue.nextQueued;
        if (job == null) {
          break;
        }
        final status = await _runQueuedJob(job, outboxes);
        if (status == ExportJobStatus.succeeded) {
          succeeded += 1;
        } else if (status == ExportJobStatus.failed) {
          failed += 1;
        }
      }
      if (outboxes.isNotEmpty) {
        handOverSaid = await _handOverOutboxes(outboxes);
      }
    } finally {
      _activeJobId = null;
      if (mounted) {
        _progress.value = null;
        setState(() {
          _isExporting = false;
          _putSetup(setup);
          if (ran) {
            _statusMessage =
                handOverSaid ?? _queueRestSentence(succeeded, failed);
          }
        });
        _persist();
        _settleStanding();
        _sayWhatWasLeftOut();
      }
    }
  }

  /// The user's own setup on the window now, for a run of the queue to hand
  /// back when it rests ([runQueue]).
  ///
  /// The names typed are the user's setup as much as the specs: each job
  /// puts its own into its field while it runs ([_loadJobIntoForm]), and a
  /// field left empty must come back empty, its name shown behind it.
  _Setup _setupNow() => (
    tab: _tab,
    specs: _specs,
    destination: _destination,
    trim: _trim,
    names: {
      for (final field in ExportTab.values.map(_nameFieldOf).nonNulls)
        field.controller: field.controller.text,
    },
  );

  /// [setup] back on the window — inside the caller's `setState`.
  void _putSetup(_Setup setup) {
    _tab = setup.tab;
    _specs = setup.specs;
    _destination = setup.destination;
    _trim = setup.trim;
    for (final MapEntry(key: controller, value: text) in setup.names.entries) {
      controller.text = text;
    }
    _syncControllersFromSpecs();
  }

  /// [모두 렌더] IS WHERE A QUEUED PLACE IS HELD AGAINST WHAT ITS JOB WRITES
  /// NOW (F-221, 저장 세션의 제안을 유저가 2026-10-06 「ok 문제없음」으로
  /// 받음: 「받아 둔 자리가 지금 장수와 안 맞게 된 작업만 그 자리에서 다시
  /// 묻는다」).
  ///
  /// A job is asked its place when it is queued and renders the project as
  /// it stands when it RUNS — and the cut and layer ticks are the
  /// project's, not the job's, so a job queued while it wrote one file can
  /// have come to write several. A file's place holds one. Those jobs, and
  /// only those, are asked again — each with its setup in the form, so the
  /// window shows which job is asking — before anything runs. A folder
  /// asked for several holds the one they became.
  ///
  /// False when the user backed out of a window: nothing runs, and a place
  /// already answered in this pass is kept.
  Future<bool> _placesStillFit() async {
    for (final job in _queue.jobs) {
      if (job.status != ExportJobStatus.queued ||
          job.destination is! ExportToFile) {
        continue;
      }
      _loadJobIntoForm(job);
      if (!_writesAnything || _loneOutputName() != null) {
        continue;
      }
      final destination = await _askWhere();
      if (destination == null || !mounted) {
        return false;
      }
      _queue.update(
        job.id,
        (current) => current.copyWith(destination: destination),
      );
      _takeDestination(destination);
    }
    return true;
  }

  /// Runs ONE queued job and returns the status it ended in — the same
  /// status the job itself now wears, so the runner counts what the queue
  /// shows. The job's setup goes into the live form first (the window
  /// honestly shows what renders).
  ///
  /// ⚠️A failure is caught HERE, which is what 부분 실패 means: the runner
  /// above never sees a throw and carries on to the next job. Cancel ends
  /// the job as cancelled, and the runner counts it as neither.
  ///
  /// A job that hands over leaves its outbox in [outboxes] for the runner.
  Future<ExportJobStatus> _runQueuedJob(
    ExportJob job,
    List<String> outboxes,
  ) async {
    _activeJobId = job.id;
    _queue.update(
      job.id,
      (current) => current.copyWith(status: ExportJobStatus.running),
    );
    _loadJobIntoForm(job);
    _settleStanding();
    try {
      final ran = await _runIntoDestination(_runCurrentTabExport);
      if (ran.outbox case final outbox?) {
        outboxes.add(outbox);
      }
      final message = ran.message;
      final status = _cancelRequested
          ? ExportJobStatus.cancelled
          : ExportJobStatus.succeeded;
      _queue.update(
        job.id,
        (current) => current.copyWith(status: status, message: message),
      );
      return status;
    } on Object catch (error) {
      // 🗣️The row says the error's own words, a path in them the real one
      // whole — the user reads it to judge (유저 2026-12-16, card
      // the-failed-copy-picker-and-file-errors-show-the-users-folder).
      // ↩️It wrote the user's home `~` (2026-12-15) — the fold is the debug
      // window's alone now (`homeFolded`).
      _queue.update(
        job.id,
        (current) => current.copyWith(
          status: ExportJobStatus.failed,
          message: '${_saidOf(error)}',
        ),
      );
      return ExportJobStatus.failed;
    } finally {
      _activeJobId = null;
    }
  }

  /// What the status bar says when the queue rests: how many jobs are done,
  /// how many failed (부분 실패), and whether Cancel left any queued.
  String _queueRestSentence(int succeeded, int failed) =>
      AppText.strings.exQueueRest(
        AppText.strings.exJobCount(succeeded),
        failed: failed,
        kept: _queue.nextQueued != null,
      );

  /// Runs an image export over [count] items and reports it the one way:
  /// cancelled when fewer landed than were asked for, done otherwise.
  ///
  /// ⛔THE FIXED ARGUMENTS ARE THE POINT. Every image export writes into
  /// the picked location, watches the same cancel flag and feeds the same
  /// progress bar; written out per export, the one that forgets
  /// `isCancelled` keeps rendering after the user pressed Cancel.
  ///
  /// A null render or a null encode answer skips that file (the service's
  /// rule); the finished sentence counts the skips, and says so only when
  /// there were any — ⛔not a file the graphics device refused, which is not
  /// blank: the end's notice names those ([_sayWhatWasLeftOut]). ↩️They were
  /// counted among the blank ones (검증/서피스 2026-12-25).
  ///
  /// [thenWrite] are the files of the run that are no picture — a digital
  /// sheet, a cut's film — written after the pictures, a file each, counted
  /// with them and stopped where they are stopped. The bar counts a film's
  /// frames as it goes ([_AfterFile.steps]); the sentence counts files.
  Future<String> _runImageExport({
    required int count,
    required Future<GpuShown?> Function(int index) renderImage,
    required String Function(int index) fileNameFor,
    required _Tally says,
    ExportImageEncoder? Function(int index)? encoderFor,
    RefusedPlace Function(int index)? placeOf,
    List<_AfterFile> thenWrite = const [],
  }) async {
    final files = count + thenWrite.length;
    final placedName = _placedNameOfARunOf(files);
    final steps = thenWrite.fold(count, (sum, file) => sum + file.steps);
    final refusedBefore = _refused.count;
    var (:written, :processed) = await _exportService.exportImages(
      count: count,
      renderImage: (index) => _pastRefused(
        () => renderImage(index),
        place: placeOf?.call(index) ?? (of: fileNameFor(index), frame: null),
        without: () async => null,
      ),
      fileNameFor: placedName == null ? fileNameFor : (_) => placedName,
      directoryPath: _outputDirectory,
      encoderFor: encoderFor,
      isCancelled: () => _cancelRequested,
      onProgress: (completed, _) => _reportProgress(completed, steps),
      onFile: _wrote,
    );
    final skipped = processed - written - (_refused.count - refusedBefore);
    assert(skipped >= 0, 'a run counts its own refused frames, no others');
    var stepsDone = processed;
    // Nothing more is written once the pictures were stopped short.
    final picturesDone = processed == count;
    for (final file in thenWrite) {
      if (!picturesDone || _cancelRequested) {
        break;
      }
      final from = stepsDone;
      final whole = await file.write(
        (done) => _reportProgress(from + done, steps),
      );
      // A film stopped short keeps the frames it got to: a file, not done.
      written += 1;
      if (!whole) {
        break;
      }
      processed += 1;
      stepsDone += file.steps;
      _reportProgress(stepsDone, steps);
    }
    final strings = AppText.strings;
    if (processed < files) {
      return _exportCancelled(says.kept(strings, written));
    }
    return _exportDone(
      says.done(strings, written),
      skipped: skipped,
    );
  }

  Future<String> _exportConte() async {
    final (source, pages) = _conteSheet();
    final spec = _specs.conte;
    final words = _conteWords;
    // Every cell's picture at its ORIGINAL, the camera frame, in both
    // formats (유저 2026-09-25 conte-picture-resolution-Q1: 「내보내기는
    // 원본」 · 「내보낼땐 용지가 실제크기가 꽤 크니까 그에 맞춰서 해상도
    // 높기만하면됨」). ↩️320px a sheet-scale step for pages and 640px for
    // the PDF — about 170dpi on the printed sheet.
    final cameraSize = _session.camera.cameraFrameSize;
    if (spec.format == ExportConteFormat.pageImage) {
      if (spec.image.keepsRowsApart) {
        return _exportContePsd(
          pages,
          source,
          pictureWidth: cameraSize.width,
          words: words,
        );
      }
      // Streamed like every image export: ONE page's cell pictures live
      // at a time (a cut spanning two pages re-renders once per page —
      // cheaper than holding the whole film's cells).
      final drawn = FramesOfPictures();
      try {
        return await _runImageExport(
          count: pages.length,
          renderImage: (index) => drawn.of(
            _renderContePage(
              pages[index],
              source,
              pictureWidth: cameraSize.width,
              words: words,
            ),
          ),
          fileNameFor: (index) => _contePageFileName(index, pages.length),
          encoderFor: (_) => stillEncoderFor(spec.image),
          says: _Tally.contePages,
        );
      } finally {
        drawn.dispose();
      }
    }
    // Vector PDF: one document, the layout's own points as page geometry.
    // Each picture of it is pressed as it is read, and let go of before the
    // next is made — only the pressed ones (the document's own material)
    // live to the end ([ContePdfPictures]).
    _reportProgress(0, pages.length + 1);
    final pictures = ContePdfPictures();
    bool made(Object key) => _cancelRequested || pictures.has(key);
    // Asked past each picture that would not read, as every file of a run
    // is ([_pastUnread]): made again from the cell it stopped at, those
    // taken kept.
    await _pastUnread(
      () => _forEachContePicture(
        pages,
        width: cameraSize.width,
        have: made,
        take: (key, frame) async {
          try {
            await pictures.takeCell(key, frame);
          } finally {
            frame.free();
          }
        },
      ),
    );
    // The sheet ink (R5), a window at a time.
    await _pastUnread(
      () => _forEachSheetInk(
        _conteInkKeys(pages),
        have: made,
        take: pictures.takeInk,
      ),
    );
    if (_cancelRequested) {
      return AppText.strings.exCancelled;
    }
    // The media images the pages print (the logo, the cover's picture) and
    // the files the ink's photos are drawn from (I-97), by asset path —
    // WHOLE: the PDF is looked at closer than the page it prints.
    final hold = _session.projectFile.holdMediaBytes;
    for (final path in {
      ...contePageImagePaths(pages, source, words),
      for (final photos in pictures.inkPhotos.values)
        for (final photo in photos) photo.reference.assetPath,
    }) {
      final image = await readSheetImage(hold, path, null);
      if (image == null) {
        continue;
      }
      try {
        await pictures.takeImage(path, image);
      } finally {
        image.dispose();
      }
    }
    await pictures.allIn();
    final family = source.fontFamily;
    final fonts = await ContePdfFonts.load(
      family: family,
      files: _filesOf(family),
    );
    _reportProgress(pages.length, pages.length + 1);
    final bytes = await writeContePdf(
      source: source,
      pages: pages,
      fonts: fonts,
      pictures: pictures.cells,
      images: pictures.images,
      inkPictures: pictures.ink,
      inkPhotos: pictures.inkPhotos,
      picturesOverInkOf: (page) => contePicturesOverInkIn(_session, page),
      words: words,
    );
    final path = _joinLocation(_singleFileName(ExportTab.conte, 'pdf'));
    await _writeWhole(path, bytes);
    _reportProgress(pages.length + 1, pages.length + 1);
    // Named as written: the sentence once said 'conte.pdf' whatever was
    // typed, true only while the field came filled with 'conte' (F-404).
    return AppText.strings.exDoneConteDocument(
      fileNameOfPath(path),
      AppText.strings.exPageCount(pages.length),
    );
  }

  /// The conte's pages as ONE Photoshop document — 🗣️I-117 (유저
  /// 2026-10-21): 「콘티용지탭 psd 출력시 페이지별로 하나의 그룹으로
  /// 묶어서 … 한 파일안에 여러 페이지 그룹」: a folder a page, each holding
  /// its page's strata, over the first page whole. The first page lies at
  /// the bottom and alone is shown — I-117-Q4 (유저 2026-10-22): 「1페이지가
  /// 맨 아래, 눈 1페이지만 켬」. ↩️It lay on top, every page shown, until
  /// that answer came. Laid a page at a time, as the PDF is, and stopped
  /// between pages.
  Future<String> _exportContePsd(
    List<ContePageLayout> pages,
    ConteSheetSource source, {
    required int pictureWidth,
    required ConteWords words,
  }) async {
    // Asked past each picture that would not read, as every file of a run
    // is ([_pastUnread]).
    Future<ui.Image> render(int index, [Set<SheetPaintLayer>? layers]) =>
        _pastUnread(
          () => _renderContePage(
            pages[index],
            source,
            pictureWidth: pictureWidth,
            words: words,
            layers: layers,
          ),
        );
    final paper = pages.first.metrics.paperPixelSize;
    final document = LayeredPsd(width: paper.width, height: paper.height);
    final total = pages.length + 1;
    _reportProgress(0, total);
    for (var index = 0; index < pages.length; index += 1) {
      final folder = ExportLayerFolder(
        name: _contePageToken(index),
        visible: index == 0,
        children: sheetStrataRows(
          SheetPaintLayer.values,
          (layers) => render(index, layers),
        ),
      );
      await document.add([folder]);
      if (_cancelRequested) {
        return AppText.strings.exCancelled;
      }
      _reportProgress(index + 1, total);
    }
    final drawn = FramesOfPictures();
    final List<int>? bytes;
    try {
      final composite = await drawn.of(render(0));
      bytes = composite == null
          ? null
          : await (await document.encode(composite, _specs.conte.image))();
    } finally {
      drawn.dispose();
    }
    if (bytes == null) {
      return _exportDone(AppText.strings.exFileCount(0), skipped: 1);
    }
    final path = _joinLocation(
      _singleFileName(ExportTab.conte, ExportStillFormat.psd.fileExtension),
    );
    await _writeWhole(path, bytes);
    _reportProgress(total, total);
    return AppText.strings.exDoneConteDocument(
      fileNameOfPath(path),
      AppText.strings.exPageCount(pages.length),
    );
  }

  Future<String> _exportVideo() async {
    final spec = _specs.sequence;
    final plan = _sequencePlanForRun(video: true);
    final summary = await _writeFilm(
      plan,
      _sequenceRun,
      path: _joinLocation(
        _singleFileName(ExportTab.sequence, spec.format.container.fileExtension),
      ),
      onProgress: _reportProgress,
    );
    if (summary.processed < plan.length) {
      final written = AppText.strings.exFrameCount(summary.written);
      return summary.written == 0
          ? AppText.strings.exCancelled
          : _stoppedKeepsNothing
          ? _exportCancelled(written)
          : AppText.strings.exCancelledVideo(written);
    }
    return AppText.strings.exDoneVideo(
      AppText.strings.exFrameCount(summary.written),
    );
  }

  /// [plan]'s frames as ONE movie at [path], as [film] writes them — with
  /// the sound of those frames when it asks for it and its format has room
  /// for it ([ExportFormatSelection.carriesSound]).
  ///
  /// ⛔ONE FILM WRITER. The Sequence tab's movie and the Cels tab's film a
  /// cut are this call (I-151, 유저 2026-11-03: 「동영상 출력이랑 똑같이
  /// 재사용할것들 재사용」) — what each hands in is all that differs.
  Future<ExportWriteSummary> _writeFilm(
    List<ExportFrameTask> plan,
    _FrameRun film, {
    required String path,
    required void Function(int completed, int total) onProgress,
  }) async {
    // A cut's film stands in its cut's folder as its cels do — a folder no
    // file of the run has made yet (I-153: the project scope always has
    // one). ↩️A film into a folder wrote nothing.
    await _folderReadyFor(path);
    final (:format, :sizeMode, :layerFx, :cameraLook, :withSound) = film;
    final alphaVideo = format.wantsAlpha;
    final renderer = ExportFrameRenderer.forFormat(
      session: _session,
      layerFx: layerFx,
      cameraLook: cameraLook,
      format: format,
      alphaVideo: alphaVideo,
      leaveOut: _unread.leftOut,
    );
    final audioMixPath = withSound && format.carriesSound
        ? await _renderAudioMix(plan)
        : null;
    // Opaque codecs bake the cut fade/pose into RGB; ProRes 4444 and a GIF
    // asked for RGBA keep the channel (transparent ground, fade still
    // paints).
    final run = renderer.videoRun(plan, sizeMode, preserveAlpha: alphaVideo);
    try {
      final summary = await widget.videoExportService.exportVideo(
        count: plan.length,
        renderFrame: (index) => _pastRefused(
          () => run.frame(index),
          place: refusedPlaceOf(plan[index]),
          without: () => renderer.bareFilmFrame(
            plan[index],
            sizeMode,
            preserveAlpha: alphaVideo,
          ),
        ),
        outputFilePath: path,
        frameRate: _session.projectSettings.projectFrameRate,
        audioMixPath: audioMixPath,
        soundBefore: (samples) => _soundBefore(plan, samples),
        container: format.container,
        codec: format.videoCodec,
        alpha: alphaVideo,
        bitrateBps: format.videoBitrateMbps * 1000000,
        gif: format.gif,
        isCancelled: () => _cancelRequested,
        onProgress: onProgress,
      );
      if (summary.written > 0) {
        _wrote(path);
      }
      return summary;
    } finally {
      // The pictures the run held from one frame to the next.
      renderer.dispose();
      if (audioMixPath != null) {
        _dropTempMix(audioMixPath);
      }
    }
  }

  /// The sound just before [plan]'s first frame — [samples] of it, off the
  /// mixer the film's own sound comes from ([_renderAudioMix], of the frames
  /// the timeline holds before the plan's) — or null where nothing there is
  /// audible.
  ///
  /// What a writer that puts a frame of sound before the mix asks for
  /// (`SoundBefore`: 유저 2026-11-10, 「무음, 범위 앞에 소리가 있으면 그 소리」).
  Future<Int16List?> _soundBefore(
    List<ExportFrameTask> plan,
    int samples,
  ) async {
    final frames = _session.projectSettings.projectFrameRate
        .framesCoveringExactSeconds(
          samples,
          _session.audioConformStore.projectSampleRate,
        );
    final path = await _renderAudioMix(
      exportFramesBefore(
        plan,
        frames,
        project: _project,
      ),
    );
    if (path == null) {
      return null;
    }
    try {
      return exportAudioMixTail(path, samples);
    } finally {
      _dropTempMix(path);
    }
  }

  /// Deletes a temp mix [_renderAudioMix] wrote, once what read it is done.
  static void _dropTempMix(String path) {
    try {
      File(path).deleteSync();
    } on Object {
      // A leftover temp mix is untidy, not an export failure.
    }
  }

  /// The frames of [cut]'s film under [spec], first to last — the plan the
  /// Sequence tab writes a cut by ([ExportRange.activeCut]), of this cut —
  /// each drawn of the rows the film holds ([_filmCutOf]).
  List<ExportFrameTask> _cutFilmPlan(Cut cut, CelsExportSpec spec) {
    final film = _filmCutOf(cut, spec);
    return [
      for (final task in buildExportFramePlan(
        project: _project,
        activeCutId: cut.id,
        range: ExportRange.activeCut,
      ))
        ExportFrameTask(cut: film, frameIndex: task.frameIndex),
    ];
  }

  /// The rows [cut]'s film holds under [spec] ([exportFilmLayersOf]).
  Set<LayerId> _filmLayersOf(Cut cut, CelsExportSpec spec) =>
      exportFilmLayersOf(
        cut: cut,
        spec: spec,
        delta: _overrides.deltaFor(cut.id),
      );

  /// [cut] as its film draws it: the rows it holds shown and the other rows
  /// it offers hidden, whatever the canvas shows — and a folder shown, so
  /// that what it holds is drawn. The choice as DATA, as the layer FX's is
  /// ([ExportFrameRenderer]): the plan renders exactly the cut it is given.
  Cut _filmCutOf(Cut cut, CelsExportSpec spec) {
    final holds = _filmLayersOf(cut, spec);
    final kept = _filmCut;
    if (kept != null &&
        identical(kept.of, cut) &&
        setEquals(kept.holds, holds)) {
      return kept.film;
    }
    final film = cut.copyWith(
      layers: [
        for (final layer in cut.layers)
          if (exportFilmOffers(layer))
            layer.copyWith(isVisible: holds.contains(layer.id))
          else if (layer.kind.groupsLayers)
            layer.copyWith(isVisible: true)
          else
            layer,
      ],
    );
    _filmCut = (of: cut, holds: holds, film: film);
    return film;
  }

  /// A cut's film on the list of [spec], as its preview shows it and its
  /// file is written: at its own size ([CelsExportSpec.videoSizeMode]),
  /// through the tab's layer FX and camera look, in the film's own format
  /// and with its sound. The FX is the tab's: my call, not the user's
  /// (I-151); the look is the tab's one row (F-652-Q3).
  _FrameRun _cutFilmRun(CelsExportSpec spec) => (
    format: spec.videoFormat,
    sizeMode: spec.videoSizeMode,
    layerFx: spec.layerFx,
    cameraLook: spec.cameraLook,
    withSound: spec.videoAudio,
  );

  /// [sheet]'s film, a file after the run's pictures: its cut's frames as
  /// the Sequence tab writes a cut ([_writeFilm]), as [_cutFilmRun] says.
  _AfterFile _cutFilmFile(ExportDocumentSheet sheet) {
    final plan = _cutFilmPlan(sheet.of, _specs.cels);
    return _AfterFile(
      steps: math.max(1, plan.length),
      write: (step) async {
        final summary = await _writeFilm(
          plan,
          _cutFilmRun(_specs.cels),
          path: _joinLocation(sheet.fileName),
          onProgress: (completed, _) => step(completed),
        );
        return summary.processed == plan.length;
      },
    );
  }

  Future<String> _exportPngSequence() async {
    final spec = _specs.sequence;
    final plan = _sequencePlanForRun(video: false);
    final renderer = ExportFrameRenderer.forFormat(
      session: _session,
      layerFx: spec.layerFx,
      cameraLook: spec.cameraLook,
      format: spec.format,
      leaveOut: _unread.leftOut,
    );
    final run = renderer.stillRun(plan, spec.sizeMode);
    // ONE encoder for every frame: a frame that is the picture before it is
    // written as the bytes before it only when the same encoder made them
    // ([PngSequenceExportService.exportImages]).
    final encoder = stillEncoderFor(spec.format);
    try {
      return await _runImageExport(
        count: plan.length,
        renderImage: run.frame,
        placeOf: (index) => refusedPlaceOf(plan[index]),
        fileNameFor: _sequenceFileNameFor,
        encoderFor: (_) => encoder,
        says: _Tally.frames,
      );
    } finally {
      renderer.dispose();
    }
  }

  Future<String> _exportCurrentFrame() async {
    final spec = _specs.image;
    final task = ExportFrameTask(
      cut: _activeCut,
      frameIndex: _currentImageFrame(),
    );
    // Under the name it was given where its place was asked, when it was
    // ([_placedName]) — the sentence below names the file that was written.
    final fileName =
        _placedName ??
        _singleFileName(ExportTab.image, spec.format.stillFormat.fileExtension);
    final written = await writeFrameImage(
      _session,
      task,
      spec,
      (
        directory: _outputDirectory,
        name: fileName,
        isCancelled: () => _cancelRequested,
        onProgress: _reportProgress,
        onLeftOut: _leftOut.addAll,
      ),
      guideInk: guideColorOf(context),
      run: (
        leaveOut: _unread.leftOut,
        past: (render) => _pastRefused(
          render,
          place: refusedPlaceOf(task),
          without: () async => null,
        ),
      ),
    );
    if (!written) {
      return AppText.strings.exNothingInFrame;
    }
    return AppText.strings.exDoneFile(fileName);
  }

  /// The Simple Cels tab's run: each file of its plan, the screen of the
  /// frame its drawing first shows at, drawn and encoded as the image tab's
  /// one file is ([frameAsShownFile]) — and what a file that keeps the rows
  /// apart left out of them, said once the run is over, as that tab says it.
  Future<String> _exportSimpleCels() async {
    final spec = _specs.simpleCels.picture;
    final plan = _simpleCelsPlan();
    final renderer = ExportFrameRenderer.forFormat(
      session: _session,
      layerFx: spec.layerFx,
      cameraLook: spec.cameraLook,
      format: spec.format,
      leaveOut: _unread.leftOut,
    );
    final guideInk = guideColorOf(context);
    final files = [
      for (final file in plan)
        frameAsShownFile(renderer, file.task, spec, guideInk: guideInk),
    ];
    try {
      final said = await _runImageExport(
        count: plan.length,
        renderImage: (index) => files[index].render(),
        fileNameFor: (index) => plan[index].fileName,
        encoderFor: (index) => files[index].encoder,
        says: _Tally.cels,
      );
      _leftOut.addAll({
        for (final file in plan) ...renderer.leftOutOfRows(file.task),
      });
      return said;
    } finally {
      renderer.dispose();
    }
  }

  /// The Cels tab's run: every file the list shows bright — the cels, and
  /// beside them the documents of the cuts in scope — one after another,
  /// each written as its own format says (유저 2026-10-05: 「타임시트 탭을
  /// 그냥 셀 탭의 내부로 편입. 컷봉투탭도 셀 내부로 편입」).
  Future<String> _exportCels() async {
    final spec = _specs.cels;
    final plan = _celGroupPlan();
    // Cels stay raw artwork (no FX) — the renderer carries the paper
    // color for the RGB channel choice; the group render composites the
    // label's members at their static opacities.
    // ✅유저 2026-08-27: 「셀 출력 강제도 래스터라이즈시키고 출력하면
    // 되는거니까 멋대로 판단하지말고」. It is the tab's switch now, the same
    // one every other tab has carried since R4-new1 — the hardcoded false
    // was the asymmetry, and its stated reason (blur in delivery line art)
    // is a position an artist can choose rather than a law.
    final renderer = ExportFrameRenderer.forFormat(
      session: _session,
      layerFx: spec.layerFx,
      cameraLook: spec.cameraLook,
      format: spec.format,
      leaveOut: _unread.leftOut,
    );
    final face = _documentFace;
    final guideInk = guideColorOf(context);
    ExportTimesheetPageTask pageOf(ExportDocumentSheet sheet) =>
        _sheetPageTask((of: sheet.of, page: sheet.page), fileName: sheet.fileName);
    final inkingSheets = plan.inkingSheets;
    // 🚨THE FILES THAT ARE ON, not every planned one. ↩️The run walked the
    // list the window PREVIEWS, so a cel whose switch was off was counted
    // out of the headline and written all the same (found reading the run
    // for F-289, 2026-10-06).
    final drawn = FramesOfPictures();
    final pictures = <_PictureFile>[
      for (final task in plan.writtenCels)
        (
          fileName: task.fileName,
          render: () => renderer.celGroupFrame(
            task,
            spec.sizeMode,
            guideColor: guideInk,
          ),
          // A cel's PSD is a document of the rows its picture lays into
          // one (I-117), drawn after that picture.
          encoder: layeredEncoderFor(
            spec.format,
            () => renderer.celGroupRows(
              task,
              spec.sizeMode,
              guideColor: guideInk,
            ),
          ),
        ),
      // A sheet's PSD is a document of its strata (I-117).
      for (final sheet in plan.writtenDocuments)
        if (sheet.kind == ExportCelKind.envelope)
          (
            fileName: sheet.fileName,
            render: () =>
                drawn.of(_renderEnvelope(_envelopeTask(sheet), face: face)),
            encoder: layeredEncoderFor(
              spec.envelopeImage,
              () => sheetStrataRows(
                paperSheetStrata,
                (layers) => _renderEnvelope(
                  _envelopeTask(sheet),
                  face: face,
                  layers: layers,
                ),
              ),
            ),
          )
        else if (sheet.kind == ExportCelKind.timesheet && !sheet.digital)
          (
            fileName: sheet.fileName,
            render: () => drawn.of(
              _renderSheetPage(pageOf(sheet), face: face),
            ),
            encoder: layeredEncoderFor(
              spec.sheetImage,
              () => sheetStrataRows(
                paperSheetStrata,
                (layers) => _renderSheetPage(
                  pageOf(sheet),
                  face: face,
                  layers: layers,
                ),
              ),
            ),
          ),
    ];
    try {
      return await _runImageExport(
        count: pictures.length,
        renderImage: (index) => pictures[index].render(),
        fileNameFor: (index) => pictures[index].fileName,
        encoderFor: (index) => pictures[index].encoder,
        thenWrite: [
          for (final sheet in plan.writtenDocuments)
            if (sheet.digital)
              _AfterFile.whole(
                () => switch (spec.sheetFormat) {
                  ExportTimesheetFormat.tdts => _writeTdts(sheet),
                  _ => _writeXdts(
                    sheet,
                    inkFace: inkingSheets.contains(sheet) ? face : null,
                    viewerSheetFor: spec.viewerSheetFor,
                  ),
                },
              )
            else if (sheet.kind == ExportCelKind.video)
              _cutFilmFile(sheet),
        ],
        says: plan.writtenDocuments.isEmpty ? _Tally.cels : _Tally.files,
      );
    } finally {
      drawn.dispose();
      renderer.dispose();
    }
  }

  /// The AE Script tab's run: the cels the list shows bright, written as
  /// the tab writes them ([AeScriptExportSpec.written]), each row's colour
  /// left to the script ([AeCelPlan]), the camera's path
  /// of each cut it lays as a guide ([AeScriptExportSpec.guideCamera]), then
  /// the script that lays them out in After Effects beside them
  /// ([aeCompsOf]).
  Future<String> _exportAeScript() async {
    final ae = _specs.aeScript;
    final spec = ae.written;
    final plan = AeCelPlan.of(_project, _celGroupPlan());
    final renderer = ExportFrameRenderer.forFormat(
      session: _session,
      layerFx: spec.layerFx,
      cameraLook: spec.cameraLook,
      format: spec.format,
      leaveOut: _unread.leftOut,
    );
    final guideInk = guideColorOf(context);
    final cels = plan.writtenCels;
    final cuts = aeCutsOf(_project, plan);
    // What goes beside the cels is named by its cut, bumped past the cels'
    // names and each other's — as the disk tells names apart.
    final taken = {for (final cel in cels) cel.fileName.toLowerCase()};
    String claim(String name) =>
        claimedOutputName(name, taken, keyOf: (name) => name.toLowerCase());
    final paths = ae.guideCamera
        ? _aeCameraPaths(cuts, claim)
        : const <({Cut cut, String fileName})>[];
    String fileNameFor(int index) => index < cels.length
        ? cels[index].fileName
        : paths[index - cels.length].fileName;
    // The script lays what the run wrote ([AeCelPlan.laid]).
    final wrote = <String>{};
    try {
      return await _runImageExport(
        count: cels.length + paths.length,
        renderImage: (index) async {
          final frame = await (index < cels.length
              ? renderer.celGroupFrame(
                  cels[index],
                  spec.sizeMode,
                  guideColor: guideInk,
                )
              : renderer.cameraPathOf(paths[index - cels.length].cut) ??
                    Future.value());
          if (frame != null) {
            wrote.add(fileNameFor(index));
          }
          return frame;
        },
        fileNameFor: fileNameFor,
        thenWrite: [
          _AfterFile.whole(
            () => _writeAeScript(
              plan.laid(wrote),
              scope: spec.scope,
              cameraPaths: {
                for (final (:cut, :fileName) in paths)
                  if (wrote.contains(fileName)) cut.id: fileName,
              },
              claim: claim,
            ),
          ),
        ],
        says: _Tally.files,
      );
    } finally {
      renderer.dispose();
    }
  }

  /// The camera's path of each of [cuts] whose camera moves, a file named
  /// by its cut ([claim]).
  List<({Cut cut, String fileName})> _aeCameraPaths(
    Iterable<Cut> cuts,
    String Function(String name) claim,
  ) => [
    for (final cut in cuts)
      if (CameraPath.of(cut, _session.camera.cameraFrameSize) != null)
        (
          cut: cut,
          fileName: claim('${sanitizeExportFileComponent(cut.name)}_camera.png'),
        ),
  ];

  /// The script of [plan]'s cuts, named after what [scope] covers, over
  /// the [cameraPaths] already written — and the sound of each cut beside
  /// it ([_writeAeSounds]), named by [claim].
  Future<void> _writeAeScript(
    AeCelPlan plan, {
    required ExportScopeKind scope,
    required Map<CutId, String> cameraPaths,
    required String Function(String name) claim,
  }) async {
    final project = _project;
    final name = unnamedExportName(
      project,
      cut: scope == ExportScopeKind.cut ? _activeCut : null,
    );
    int framesOf(Cut cut) => cutSheetFrameCount(
      _session,
      cut: cut,
      cutStartFrame: _trackStartOf(cut),
    );
    final sounds = await _writeAeSounds(
      aeCutsOf(project, plan),
      framesOf: framesOf,
      claim: claim,
    );
    final script = AeScript(
      name: name,
      rate: project.frameRate,
      comps: aeCompsOf(
        project: project,
        plan: plan,
        // The camera as the screen holds it: the comp IS the camera's
        // work, whatever the cels were written through.
        camera: (
          poseOf: _session.camera.cameraPoseForCut,
          frameSize: _session.camera.cameraFrameSize,
        ),
        runOf: (cut) => (
          frames: framesOf(cut),
          sound: sounds[cut.id],
          cameraPath: cameraPaths[cut.id],
        ),
      ),
    );
    await _writeWhole(
      _joinLocation('$name.jsx'),
      utf8.encode(writeAeScript(script)),
    );
    _leftOut.addAll(aeLeftOutOf(script.comps));
  }

  /// Each of [cuts]' sound as the app plays it over the frames its comps
  /// run ([framesOf]), a WAV beside the script by the cut's name ([claim])
  /// — keyed by the cut. A cut that sounds nothing has none.
  Future<Map<CutId, String>> _writeAeSounds(
    Iterable<Cut> cuts, {
    required int Function(Cut cut) framesOf,
    required String Function(String name) claim,
  }) async {
    final sounds = <CutId, String>{};
    for (final cut in cuts) {
      final fileName = claim('${sanitizeExportFileComponent(cut.name)}.wav');
      final run = [
        for (var frame = 0; frame < framesOf(cut); frame += 1)
          ExportFrameTask(cut: cut, frameIndex: frame),
      ];
      final path = _joinLocation(fileName);
      if (await _writeAudioMix(run, path)) {
        _wrote(path);
        sounds[cut.id] = fileName;
      }
    }
    return sounds;
  }

  /// One of the digital sheet files of a cut's timesheet ([sheet]'s half),
  /// at its file — and, given the [inkFace] its words are set in
  /// ([CelsExportSpec.writesSheetInk]), its pages' handwriting beside it as
  /// the XDTS Viewer reads it, laid on the viewer sheet [viewerSheetFor]
  /// gives the cut's.
  Future<void> _writeXdts(
    ExportDocumentSheet sheet, {
    required TextStyle? inkFace,
    required XdtsViewerSheet Function(TimesheetSheet kind) viewerSheetFor,
  }) async {
    final cut = sheet.of;
    final content = cutXdtsContent(
      _session,
      cut: cut,
      half: sheet.half!,
      cutStartFrame: _trackStartOf(cut),
    );
    final file = File(_joinLocation(sheet.fileName));
    await _writeWhole(file.path, utf8.encode(content));
    _leftOut.addAll(
      cutXdtsMisses(
        _session,
        cut: cut,
        cutStartFrame: _trackStartOf(cut),
      ),
    );
    if (inkFace != null) {
      await _writeXdtsInk(
        cut,
        beside: file,
        face: inkFace,
        viewerSheetFor: viewerSheetFor,
      );
    }
  }

  /// A cut's TDTS ([sheet]): one file of its 겸용 group's sheets, both
  /// blocks of each, at its file — no ink beside it, which is the XDTS
  /// Viewer's.
  ///
  /// Where the export puts it into a file handed over ([_tdtsInto]), that
  /// file with a tab more, at a place of its own — or the file it would have
  /// been, and that said, where none of them holds its cut.
  Future<void> _writeTdts(ExportDocumentSheet sheet) async {
    final into = _tdtsInto;
    final sheets = tdtsSheetsCalled(
      into?.tab ?? _tdtsTab,
      cutsTdtsSheets(
        _session,
        cuts: sheet.holds,
        cutStartFrameOf: _trackStartOf,
        onLeftOut: _leftOut.addAll,
      ),
    );
    final withTab = into?.contentWith(sheets);
    if (into != null && withTab == null) {
      _leftOut.add(tdtsHandedOverLacks(sheet.named));
    }
    final placed = _joinLocation(sheet.fileName);
    final path = into?.besideThem(placed) ?? placed;
    await _writeWhole(path, utf8.encode(withTab ?? tdtsFileContent(sheets)));
  }

  /// What a timesheet's tab is called: the label picked, in the sheet's own
  /// language — empty for none ([tdtsSheetsCalled]).
  String get _tdtsTab =>
      _specs.cels.label.abbreviationFor(
        _notationLanguage,
        LabelWordsScope.onScreen,
      );

  /// The TDTS files the timesheets of the run under way go into — asked as
  /// its export was pressed ([_askIntoAndWhere]), or with its job.
  TdtsHandedOver? _tdtsInto;

  /// What an export is asked as it is pressed: the TDTS files its timesheets
  /// go into as a tab, where they do ([CelsExportSpec.tdtsAsTab]), then
  /// where its outputs go ([_askWhere]). Null = backed out of either.
  Future<ExportDestination?> _askIntoAndWhere() async {
    final groups = _tab == ExportTab.cels && _specs.cels.writesTdtsTabs
        ? [
            for (final sheet in _celGroupPlan().writtenDocuments)
              if (sheet.digital) [for (final cut in sheet.holds) cut.name],
          ]
        : const <List<String>>[];
    _tdtsInto = null;
    if (groups.isNotEmpty) {
      final into = await askTdtsHandedOver(
        context,
        tab: _tdtsTab,
        groups: groups,
        initialDirectory: AppExport.settings.value.lastFolder,
      );
      if (into == null || !mounted) {
        return null;
      }
      _tdtsInto = into;
    }
    return _askWhere();
  }

  /// [cut]'s ink folder [beside] its digital sheet (`xdts_viewer_ink.dart`):
  /// each page of its timesheet with the handwriting and the values the
  /// viewer does not print ([xdtsViewerUnprintedParts]), the page laid
  /// whole onto the viewer's paper — 🗣️I-161-Q2 (유저 2026-11-05): 「우리
  /// 용지를 뷰어 용지 크기에 맞춰 통째로 늘린다」 — the paper as wide as the
  /// viewer widens it for the cut's wider block ([TimesheetDocument
  /// .xdtsColumns]) — and the viewer's settings for that paper. A folder
  /// already there is written over, page by page, as every export writes
  /// over its files — 🗣️I-161-Q10 (유저 2026-11-05): 「덮어쓴다」.
  Future<void> _writeXdtsInk(
    Cut cut, {
    required File beside,
    required TextStyle face,
    required XdtsViewerSheet Function(TimesheetSheet kind) viewerSheetFor,
  }) async {
    final (document, _) = _sheetDocFor(cut);
    final viewer = viewerSheetFor(document.sheetKind);
    final folder =
        '${beside.parent.path}${Platform.pathSeparator}'
        '${xdtsInkFolderName(beside.uri.pathSegments.last)}';
    final paper = XdtsSheetForm(viewer, columns: document.xdtsColumns);
    final pageCount = document.pages.length;
    for (var page = 0; page < pageCount; page += 1) {
      // Asked past ink that would not read, as every file of a run is
      // ([_pastUnread]).
      final image = await _pastUnread(
        () => _renderSheetPage(
          _sheetPageTask(
            (of: cut, page: page),
            fileName: xdtsInkPageFileName(page),
          ),
          face: face,
          outputSize: CanvasSize(
            width: paper.pageWidth,
            height: paper.pageHeight,
          ),
          layers: const {SheetPaintLayer.content, SheetPaintLayer.ink},
          contentParts: xdtsViewerUnprintedParts,
        ),
      );
      try {
        final png = await image.toByteData(format: ui.ImageByteFormat.png);
        await _writeWhole(
          '$folder${Platform.pathSeparator}${xdtsInkPageFileName(page)}',
          png!.buffer.asUint8List(),
        );
      } finally {
        image.dispose();
      }
    }
    await _writeWhole(
      '$folder${Platform.pathSeparator}config.ini',
      utf8.encode(
        xdtsViewerConfig(sheet: viewer, handles: document.transitionHandles),
      ),
    );
  }

  /// Renders the SE mix to a temp WAV through the same mixer playback
  /// uses; null = nothing audible (video-only encode).
  Future<String?> _renderAudioMix(List<ExportFrameTask> videoPlan) async {
    final path =
        '${Directory.systemTemp.path}${Platform.pathSeparator}'
        'qa_export_mix_${DateTime.now().microsecondsSinceEpoch}.wav';
    return await _writeAudioMix(videoPlan, path) ? path : null;
  }

  /// The SE mix of [plan]'s frames, written to [path] as a WAV through the
  /// same mixer playback uses — false, and nothing written, when nothing
  /// there is audible.
  Future<bool> _writeAudioMix(List<ExportFrameTask> plan, String path) async {
    final schedule = buildExportAudioPlan(
      plan: plan,
      project: _project,
    );
    if (schedule.isEmpty) {
      return false;
    }
    final store = _session.audioConformStore;
    for (final clip in schedule) {
      await store.ensureFor(clip.filePath);
    }
    await _folderReadyFor(path);
    return writeExportAudioMixWav(
      schedule: schedule,
      rate: _session.projectSettings.projectFrameRate,
      totalFrames: plan.length,
      sampleRate: store.projectSampleRate,
      resolveSource: exportSourcesOf(store),
      resolveStreamReader: exportStreamsOf(store),
      outputPath: path,
      log: debugPrint,
      onLeftOut: (path) => _leftOut.add(
        ImportWarning.soundLeftOutUnread(_project.shownNameOfMedia(path)),
      ),
    );
  }

  void cancelExport() {
    _cancelRequested = true;
  }


  // --- presets --------------------------------------------------------------

  List<ExportPreset> get _tabPresets =>
      AppExport.settings.value.presetsFor(_tab);

  void _applyPreset(ExportPreset preset) {
    setState(() {
      _specs = _specs.withSpec(preset.spec);
      _syncControllersFromSpecs();
    });
    _persist();
    _settleStanding();
  }

  Future<void> _saveCurrentPreset() async {
    final name = await showExportPresetNameDialog(context);
    if (name == null || name.isEmpty || !mounted) {
      return;
    }
    final preset = ExportPreset(
      id: ExportPresetId('preset-${DateTime.now().microsecondsSinceEpoch}'),
      name: name,
      spec: _specs.specFor(_tab),
    );
    final settings = AppExport.settings.value;
    AppExport.settings.value = settings.copyWith(
      presets: [...settings.presets, preset],
    );
    setState(() {});
    _persist();
  }

  void _deletePreset(ExportPreset preset) {
    final settings = AppExport.settings.value;
    AppExport.settings.value = settings.copyWith(
      presets: [
        for (final entry in settings.presets)
          if (entry.id != preset.id) entry,
      ],
    );
    setState(() {});
    _persist();
  }

  // --- build ----------------------------------------------------------------

  /// THE DOOR — where this tab's outputs go, asked at the one door every
  /// export asks at ([askWhereOutputsGo]): a lone file is asked a save
  /// window with its name in it, several a folder — before they are made
  /// where the platform lets that be asked, and otherwise once the run
  /// hands them over ([ExportHandOver]). Null = the user backed out of the
  /// window that asks first, and nothing runs.
  ///
  /// The window opens where the last export was asked a place
  /// ([AppExportSettings.lastFolder]).
  Future<ExportDestination?> _askWhere() => askWhereOutputsGo(
    context,
    loneFileName: _loneOutputName(),
    initialDirectory: AppExport.settings.value.lastFolder,
    windows: _standInWindows(),
  );

  /// The test seam's windows: the folder [ExportDialog.exportDirectoryPicker]
  /// answers stands for what a person picks in WHICHEVER window the door
  /// opens — that folder, or the lone file under its offered name in it.
  /// Null in production: the door opens the system's own.
  OutputPlaceWindows? _standInWindows() {
    final picker = widget.exportDirectoryPicker;
    if (picker == null) {
      return null;
    }
    return (
      folder: (_) async => switch (await picker()) {
        final directory? => FolderGrant.granted(path: directory),
        null => null,
      },
      file: (suggestedName, _) async => switch (await picker()) {
        final directory? => '$directory/$suggestedName',
        null => null,
      },
    );
  }

  /// The order line's sentence: whether this tab's run is asked its place
  /// before it makes its files — and, where several are asked a folder
  /// whose window cannot reach Google Drive, that they cannot go there
  /// (H112-Q2, 유저 2026-11-30: 「위치 지정하고 내보냅니다 이 메시지 있는쪽에
  /// 추가로 … 드라이브에 못내보냅니다 이런식으로? 메시지는 맡길게」). One
  /// sentence the line swaps for another, never a line of its own that
  /// comes and goes.
  String get _orderSentence {
    final strings = AppText.strings;
    final oneFile = _loneOutputName() != null;
    if (!outputsAskedTheirPlaceFirstHere(oneFile: oneFile)) {
      return strings.exOrderAsksAfter;
    }
    return !oneFile && aFolderWindowMissesGoogleDriveHere
        ? strings.exOrderAsksFirstOffDrive
        : strings.exOrderAsksFirst;
  }

  /// The ONE file this tab's run hands over, by the name a field or a rule
  /// gives it — or null when it hands over several, or a folder, or
  /// nothing.
  ///
  /// With the platform, what decides which window asks its place and when
  /// ([askWhereOutputsGo]). The count that is actually written decides, not
  /// the format (F-221-Q3, 유저 2026-10-06: 「한 장이면 파일 저장 창, 두
  /// 장부터 폴더 창」): a sheet of one page is one file.
  ///
  /// ⚠️ONE FILE BEHIND FOLDERS IS A FOLDER. A naming rule that files a cel
  /// under its cut and its layer makes `CUT1/A/A0001.png` of the only cel
  /// there is — and what leaves the run then is `CUT1`, which a save window
  /// cannot name. The hand-over reads a run's outbox the same way
  /// ([handOverFilesForUser]: one FILE at its top is one file), so the two
  /// ends of a run cannot disagree about which window it is owed.
  String? _loneOutputName() {
    final name = _onlyOutputName();
    return name == null || fileNameOfPath(name) != name ? null : name;
  }

  /// The name of the only file this tab's run writes, folders of its rule's
  /// making included — or null when it writes several, or none.
  String? _onlyOutputName() {
    final lone = _loneFileName();
    if (lone != null) {
      return lone;
    }
    switch (_tab) {
      case ExportTab.sequence:
        return _sequencePlanForRun(video: false).length == 1
            ? _sequenceFileNameFor(0)
            : null;
      case ExportTab.cels:
        // A digital sheet's ink folder goes out beside it, in no list.
        final plan = _celGroupPlan();
        final written = plan.writtenFileNames;
        return written.length == 1 && plan.inkingSheets.isEmpty
            ? written.single
            : null;
      case ExportTab.conte:
        return _conteSheet().$2.length == 1 ? _contePageFileName(0, 1) : null;
      case ExportTab.simpleCels:
        return switch (_simpleCelsPlan()) {
          [final lone] => lone.fileName,
          _ => null,
        };
      case ExportTab.image:
        // A lone file by its format, answered above.
        return null;
      case ExportTab.aeScript:
        // Never one: the script goes with the cels it names.
        return null;
    }
  }

  /// The run about to start, or the job just queued, goes to [destination]
  /// — and where it was asked a place is remembered, as where the next
  /// window opens. A run that hands over was asked none, and leaves what
  /// was remembered as it was.
  void _takeDestination(ExportDestination destination) {
    setState(() => _destination = destination);
    if (destination is ExportPlace) {
      AppExport.settings.value = AppExport.settings.value.copyWith(
        lastFolder: destination.folderPath,
      );
    }
    _persist();
  }

  @override
  Widget build(BuildContext context) {
    final keys = widget.keys;
    final window = _window(context);
    return keys == null
        ? window
        : EditorKeyFunnel(
            // The Cels list's moves are the window's own; every other key
            // runs where the editor runs it.
            road: (
              bindings: keys.bindings,
              onHoldKey: keys.onHoldKey,
              invoke: (actionId) =>
                  (_celMoveOf(actionId) ?? () => keys.invoke(actionId))(),
            ),
            // The run under way owns the film it writes.
            enabled: !_isExporting,
            admits: (actionId) => _keyAdmitted(keys, actionId),
            // The window's own scope, under the funnel: with nothing in it
            // focused, the scope is the focus a key starts from — and a
            // field let go of hands it back here, not to the route's.
            child: FocusScope(autofocus: true, child: window),
          );
  }

  /// Which of the shell's keys reach the window: a tool or a brush pressed,
  /// undo and redo — what the papers are edited under (I-127, 유저
  /// 2026-10-25: 「도구 단축키 통해서 변경하든 변경가능하게 … 물론 언두도
  /// 가능」) — and the held keys, which press a tool for as long as they are
  /// held — and, on the Cels tab, the moves on its list ([_celMoveOf]). A
  /// key of the editor's panels or menus stands behind the window.
  bool _keyAdmitted(EditorKeyRoad keys, String actionId) {
    final definition = keys.bindings.definitionFor(actionId);
    return definition?.toolPress != null ||
        definition?.brushPress != null ||
        actionId == EditorActionIds.undo ||
        actionId == EditorActionIds.redo ||
        _celMoveOf(actionId) != null;
  }

  Widget _window(BuildContext context) {
    final theme = Theme.of(context);
    if (_anchorCut == null) {
      return _noCutsDialog(context);
    }
    // LayoutBuilder sits OUTSIDE the window now: AppWindow owns the Dialog,
    // so the room the drawers negotiate over is the screen's half, not the
    // dialog's interior.
    return LayoutBuilder(
      builder: (context, constraints) {
        final room = _windowMetrics(constraints);
        return AppWindow(
          windowKey: const ValueKey<String>('export-dialog'),
          title: AppText.strings.exExport,
          titleIcon: Icons.upload_file_outlined,
          onClose: _isExporting ? null : () => Navigator.of(context).pop(),
          width: room.width,
          height: room.height,
          scrollBody: false,
          bodyPadding: EdgeInsets.zero,
          tabs: _tabStrip(),
          selectedTab: ExportTab.values.indexOf(_tab),
          body: CursorNoticeOverlay(
            controller: _notices,
            // 🗣️I-153-Q3 (유저 2026-11-04: 「창 전체가 가로로 스크롤」): a
            // screen narrower than the columns with what still fits of the
            // drawers stands them at their width and scrolls the body
            // sideways — nothing is cut or folded for it. ↩️The columns
            // overflowed and were cut where the window, which never grows
            // past the screen ([AppWindow.screenShare]), ended.
            child: OverflowScrollers(
              minWidth: _columnsWidth(
                presetsOpen: room.presetsOpen,
                queueOpen: room.queueOpen,
                previewAbove: room.previewAbove,
              ),
              child: room.previewAbove
                  ? _previewAboveTheRest(theme, room)
                  : _fourColumns(theme, room),
            ),
          ),
          leadingActions: [
            AppWindowAction(
              label: AppText.strings.exAddToQueue,
              actionKey: const ValueKey<String>('export-queue-add-button'),
              onPressed: _canExport ? () => unawaited(addToQueue()) : null,
            ),
          ],
          footerBetween: _footerBetween(theme),
          footerBetweenLeast: _sentenceLeastWidth,
          actions: _windowActions(context),
        );
      },
    );
  }

  /// R27 #31: nothing to export. An empty state, never a throw.
  Widget _noCutsDialog(BuildContext context) {
    final strings = _session.uiStrings;
    return AppConfirmDialog(
      windowKey: const ValueKey<String>('export-dialog-no-cuts'),
      title: AppText.strings.exExport,
      titleIcon: Icons.upload_file_outlined,
      message: strings.exportNoCuts,
      actions: [
        AppWindowAction(
          label: strings.commonClose,
          emphasis: AppWindowActionEmphasis.primary,
          onPressed: () => Navigator.of(context).pop(),
        ),
      ],
    );
  }

  /// The four columns' widths. ⚠️The collapse rule and the row that lays
  /// the columns out must agree on these to the pixel, so they are read
  /// from here by both instead of typed twice.
  static const double _presetsDrawerWidth = 152;
  static const double _queueDrawerWidth = 200;
  static const double _collapsedDrawerWidth = 22;

  /// The least the preview column is given before a drawer folds for it:
  /// what the Cels list under the preview lays out at — its rules, its rail
  /// and five blocks ([ExportCelsBoard.minimumWidthFor]) — inside the
  /// column's padding. ↩️330, while the list stood beside the preview at 132.
  ///
  /// The same on every tab: the window does not change its width as the
  /// tab it shows does.
  ///
  /// The Cels list's folder columns widen it where the rule makes them
  /// (I-153-Q1 「고를 때 생긴다」) — the Cels tab's rule, whichever tab is
  /// shown.
  double get _previewColumnWidth => _celsBoardWidth + 2 * _zoneInset;

  double get _celsBoardWidth {
    final naming = _celsSpec.namingInForce;
    return ExportCelsBoard.minimumWidthFor(
      _celRulesNeed,
      folderColumns: [
        naming.projectFolder,
        naming.cutFolder,
      ].where((made) => made).length,
    );
  }

  static const double _settingsColumnWidth = 272;

  /// What the preview's column and the settings' stand clear of their edges
  /// by.
  static const double _zoneInset = 8;

  /// The window's size and whether each drawer still fits: its share of the
  /// app screen ([AppWindow.screenShare]), never narrower than the four
  /// columns with both drawers folded — the share yields before the preview
  /// does, as the drawers do.
  ///
  /// The drawers yield before the preview does (v10: 전개 ~1020 / 최소
  /// ~700): a tight surface collapses the queue, then the presets, to
  /// presentational strips — the STORED preference stays untouched, so the
  /// drawer comes back the moment the room does.
  ///
  /// A strip that is pressed opens its drawer, whatever the room: the other
  /// one yields to it, and where that is not enough the columns scroll
  /// sideways as in any window too narrow for them. ↩️The press set the
  /// stored preference alone, which was on already under a drawer folded
  /// for the room: nothing opened, and on a screen 1600 wide what was added
  /// to the queue could not be seen (card
  /// the-export-queue-strip-opens-nothing-on-a-narrower-screen, 2026-12-24).
  ///
  /// With the preview above ([PreviewBesideOrAbove.standsAbove]) the columns
  /// under it are the other three.
  _WindowRoom _windowMetrics(BoxConstraints constraints) {
    final room = AppWindow.screenShare(
      constraints,
      least: Size(_columnsWidth(presetsOpen: false, queueOpen: false), 0),
    );
    final previewAbove = PreviewBesideOrAbove.standsAbove(room);
    var presetsOpen = _presetsOpen;
    var queueOpen = _queueOpen;
    double widthFor() => _columnsWidth(
      presetsOpen: presetsOpen,
      queueOpen: queueOpen,
      previewAbove: previewAbove,
    );
    if (widthFor() > room.width && _pressedOpen != _Drawer.queue) {
      queueOpen = false;
    }
    if (widthFor() > room.width && _pressedOpen != _Drawer.presets) {
      presetsOpen = false;
    }
    // 🗣️유저 2026-09-16: 「미리보기 셀 리스트 가로길이가 길어서 미리보기
    // 프리뷰창이 너무 작아지거든? … 그냥 출력 공용창 크기 자체를 더 크게
    // 키우는게 날거같기도? … 어차피 창은 이제 비율기준이니까 앱 전체 채워도
    // 문제는없잖아」.
    //
    // The window used to be exactly the four columns' sum, so the preview —
    // the only column that stretches — got whatever the fixed three left,
    // and the cel list ate into that. It takes its share of the app screen
    // now (F-337 — ↩️all the room the screen leaves, from that day); [widthFor]
    // stays because it answers a different question: whether a drawer
    // still fits.
    return (
      width: room.width,
      height: room.height,
      previewAbove: previewAbove,
      presetsOpen: presetsOpen,
      queueOpen: queueOpen,
    );
  }

  /// The four columns side by side, each drawer open or folded — or the
  /// three that stand under the preview, with it above.
  double _columnsWidth({
    required bool presetsOpen,
    required bool queueOpen,
    bool previewAbove = false,
  }) =>
      _drawerWidth(presetsOpen, _presetsDrawerWidth) +
      (previewAbove ? 0 : _previewColumnWidth) +
      _settingsColumnWidth +
      _drawerWidth(queueOpen, _queueDrawerWidth) +
      4;

  static double _drawerWidth(bool open, double openWidth) =>
      open ? openWidth : _collapsedDrawerWidth;

  /// A hand opened [drawer], or folded it. One opened wider than the window
  /// has room for is scrolled into sight.
  void _pressDrawer(_Drawer drawer, {required bool open}) {
    setState(() {
      switch (drawer) {
        case _Drawer.presets:
          _presetsOpen = open;
        case _Drawer.queue:
          _queueOpen = open;
      }
      if (open) {
        _pressedOpen = drawer;
      }
    });
    _persist();
    if (open) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_drawerPlaces[drawer]!.currentContext case final place?) {
          unawaited(Scrollable.ensureVisible(place));
        }
      });
    }
  }

  List<AppWindowTab> _tabStrip() => [
    for (final tab in ExportTab.values)
      AppWindowTab(
        label: ExportPresetRail.tabLabel(tab),
        tabKey: ValueKey<String>('export-tab-${tab.jsonValue}'),
        enabled: !_isExporting,
        onSelected: () {
          setState(() {
            _tab = tab;
            // The naming fields show the picking of the tab stood on.
            _syncControllersFromSpecs();
          });
          _persist();
          _settleStanding();
        },
      ),
  ];

  /// The window's four columns: presets · preview · settings · queue.
  ///
  /// ↩️A bar across their top named the file and where it went. The name is
  /// at the head of the settings column now ([_nameAccordion]) and the place
  /// is asked when Export is pressed ([_askWhere]) — 유저 2026-10-06:
  /// 「이름줄 없는거 맘에들고」.
  Widget _fourColumns(ThemeData theme, _WindowRoom room) => _betweenTheDrawers(
    theme,
    room,
    children: [
      Expanded(child: _previewZone(theme, celsList: true)),
      VerticalDivider(width: 1, color: theme.dividerColor),
      SizedBox(width: _settingsColumnWidth, child: _settingsZone()),
    ],
  );

  /// The preview across the window's whole width, and the other columns
  /// under it: the settings between the drawers, with the Cels list at their
  /// head — wider than the window there, and scrolled sideways by itself.
  ///
  /// 🗣️the-import-windows-list-is-narrow-on-an-upright-phone-Q2 (유저
  /// 2026-12-24: 「미리보기를 위에, 설정을 아래에」), by the law the import
  /// window goes by ([PreviewBesideOrAbove]). ↩️The four columns stood in
  /// any window, and an upright phone showed the preview's left alone.
  Widget _previewAboveTheRest(ThemeData theme, _WindowRoom room) =>
      PreviewBesideOrAbove.above(
        preview: _previewZone(theme, celsList: false),
        rest: _betweenTheDrawers(
          theme,
          room,
          children: [Expanded(child: _settingsZone(celsList: true))],
        ),
      );

  /// [children] between the presets and the queue.
  Widget _betweenTheDrawers(
    ThemeData theme,
    _WindowRoom room, {
    required List<Widget> children,
  }) => Row(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SizedBox(
        key: _drawerPlaces[_Drawer.presets],
        width: _drawerWidth(room.presetsOpen, _presetsDrawerWidth),
        child: _presetsZone(open: room.presetsOpen),
      ),
      VerticalDivider(width: 1, color: theme.dividerColor),
      ...children,
      VerticalDivider(width: 1, color: theme.dividerColor),
      SizedBox(
        key: _drawerPlaces[_Drawer.queue],
        width: _drawerWidth(room.queueOpen, _queueDrawerWidth),
        child: _queueZone(open: room.queueOpen),
      ),
    ],
  );

  /// What stands between the footer's two ends: the sentence the last run
  /// ended on, with all of the room — and until one has ended, against the
  /// Export button, the order this export takes on this machine, beside it
  /// the progress of the run under way, there for the length of an export
  /// and at no other time (유저 2026-10-06: 「진행표시 원래위치대로 넣자.
  /// 출력때만 보이게」).
  ///
  /// ↩️The order line stood beside the ended run's sentence too, until 12-24
  /// — and being laid first left it one letter on an upright phone (card
  /// the-export-windows-result-is-one-letter-on-an-upright-phone).
  ///
  /// ⚠️The order line is the one explanation this window carries. It is
  /// there because the user asked for it by name
  /// ([AppStrings.exOrderAsksFirst]) — not a precedent for a caption under
  /// a control.
  Widget _footerBetween(ThemeData theme) {
    if (!_isExporting && _statusMessage != null) {
      return _statusNote(theme);
    }
    final order = _orderSentence;
    return LayoutBuilder(
      builder: (context, room) => Row(
        children: [
          Expanded(
            child: _isExporting
                ? LayoutBuilder(
                    builder: (context, bar) {
                      // What a run's frames are counted in from here on
                      // ([_progress]).
                      _barPixels =
                          (bar.maxWidth *
                                  MediaQuery.devicePixelRatioOf(context))
                              .floor();
                      return ValueListenableBuilder<({int end, int of})?>(
                        valueListenable: _progress,
                        builder: (context, progress, _) =>
                            LinearProgressIndicator(
                              key: const ValueKey<String>('export-progress'),
                              // Nothing to stand on until a frame has been
                              // counted in a bar that has a length.
                              value: progress != null && progress.of > 0
                                  ? progress.end / progress.of
                                  : null,
                              minHeight: 4,
                            ),
                      );
                    },
                  )
                : _statusNote(theme),
          ),
          const SizedBox(width: _footerGap),
          // The words give way before the bar does: in a narrow window the
          // line is cut short, its whole sentence a hover away.
          ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: math.max(
                0,
                room.maxWidth - _footerGap - _progressLeastWidth,
              ),
            ),
            child: EllipsisText(
              order,
              key: const ValueKey<String>('export-order-line'),
              maxLines: 1,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }

  static const double _footerGap = 12;

  /// The least width the sentence a run ends on is read whole in, on its
  /// two lines ([_statusNote]). 🔬A film's, cancelled, is the longest a run
  /// ends on with no file's name in it: 218 to 433px in the six languages
  /// (2026-12-24, Japanese the most).
  static const double _sentenceLeastWidth = 240;

  /// The least the footer's bar is given — drawn so in the F-289 mock.
  static const double _progressLeastWidth = 24;

  /// On two lines where one does not hold it: both stand within the height
  /// of the buttons beside it.
  Widget _statusNote(ThemeData theme) => EllipsisText(
    _statusMessage ?? '',
    key: const ValueKey<String>('export-status'),
    maxLines: 2,
    style: theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    ),
  );

  /// The footer's right end: Export — and against its left, for the length
  /// of a run, Cancel; between runs, on a phone and a tablet, 「공유」 in
  /// that place ([_shareAction]).
  List<AppWindowAction> _windowActions(BuildContext context) => [
    if (_isExporting)
      AppWindowAction(
        label: AppText.strings.commonCancel,
        actionKey: const ValueKey<String>('export-cancel-button'),
        onPressed: cancelExport,
      )
    else if (ShareSheet.opensHere)
      _shareAction(),
    AppWindowAction(
      label: AppText.strings.exExport,
      actionKey: const ValueKey<String>('export-run-button'),
      emphasis: AppWindowActionEmphasis.primary,
      onPressed: _canExport ? () => unawaited(export()) : null,
    ),
  ];

  /// 「공유」: what the last run left ([_made]), in the device's share window.
  ///
  /// 🗣️a-finished-film-is-handed-to-another-app-Q1 (유저 2026-12-24): 「폰과
  /// 태블릿에만 둔다」 — where the export ends. That is this footer, whose
  /// sentence says how the last run ended; off while that run left nothing.
  AppWindowAction _shareAction() => AppWindowAction(
    label: AppText.strings.exShare,
    actionKey: const ValueKey<String>('export-share-button'),
    onPressed: null,
    onPressedAt: _made.isEmpty ? null : (button) => unawaited(_share(button)),
  );

  Future<void> _share(BuildContext button) async {
    final answer = await ShareSheet.open(
      [..._made],
      from: placeOnThePlatform(button),
    );
    final said = switch (answer) {
      ShareAnswer.opened => null,
      ShareAnswer.tooMany => AppText.strings.noticeShareTooMany,
      ShareAnswer.refused => AppText.strings.noticeShareDidNotOpen,
    };
    if (said != null && mounted) {
      _notices.show(said);
    }
  }

  /// The name of a file a hand names, at the head of the settings column —
  /// where every other name is set: the name typed alone, and beside it the
  /// extension its format gives it ([ExportFileNameModule]).
  ExportAccordion _nameAccordion({
    required ExportTab tab,
    required String extension,
  }) {
    final field = _nameFieldOf(tab)!;
    return ExportAccordion(
      title: AppText.strings.commonNameField,
      summary: _patternPreview(),
      expansion: _expansion('name'),
      child: ExportFileNameModule(
        controller: field.controller,
        ghost: field.unnamed,
        extension: extension,
        enabled: !_isExporting,
        onChanged: () => setState(() {}),
      ),
    );
  }

  /// The first file's name alone — what a naming module says in its head.
  String _patternPreview() => _firstOutputFile() ?? _nothingToWriteText();

  Widget _presetsZone({required bool open}) {
    if (!open) {
      return ExportDrawerStrip(
        key: const ValueKey<String>('export-presets-strip'),
        caption: AppText.strings.exPresets,
        chevron: Icons.chevron_right,
        onTap: () => _pressDrawer(_Drawer.presets, open: true),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: Alignment.centerRight,
          child: ControlPressClaim(
            onPressed: () => _pressDrawer(_Drawer.presets, open: false),
            child: InkWell(
              mouseCursor: AppCursors.press,
              key: const ValueKey<String>('export-presets-collapse'),
              onTap: silentPress(
                () => _pressDrawer(_Drawer.presets, open: false),
              ),
              child: const Padding(
                padding: EdgeInsets.all(2),
                child: Icon(Icons.chevron_left, size: 13),
              ),
            ),
          ),
        ),
        Expanded(
          child: ExportPresetRail(
            tab: _tab,
            presets: _tabPresets,
            currentSpec: _specs.specFor(_tab),
            enabled: !_isExporting,
            onApply: _applyPreset,
            onSaveCurrent: () => unawaited(_saveCurrentPreset()),
            onDelete: _deletePreset,
          ),
        ),
      ],
    );
  }

  /// The preview — the file under the window's hand, in a canvas-base panel
  /// ([ExportPreviewPanel]) — and under it, on the Cels tab, the list, where
  /// it stands with the preview ([celsList]).
  ///
  /// ↩️A scrub bar, a line saying where the playhead stood and a line naming
  /// the first file stood between the picture and the list. The band under
  /// the panel — a player, a book's page turner — turns the picture now,
  /// and the file's name is on the picture (유저 2026-10-06: 「파일이름 위치도 심플해서
  /// 좋아」).
  Widget _previewZone(ThemeData theme, {required bool celsList}) {
    final file = _previewFile();
    final well = AppShapes.container(AppShapes.wellRadius);
    return Padding(
      padding: const EdgeInsets.all(_zoneInset),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: Container(
              clipBehavior: Clip.antiAlias,
              decoration: ShapeDecoration(shape: well),
              foregroundDecoration: ShapeDecoration(
                shape: well.copyWith(
                  side: BorderSide(color: theme.dividerColor),
                ),
              ),
              child: KeyedSubtree(
                key: _previewKept,
                child: _previewPanel(file),
              ),
            ),
          ),
          // The Cels tab's list stands under its preview (유저 2026-10-06:
          // 「가로/아래가 좋고」).
          if (celsList && _picksCels) ...[
            const SizedBox(height: 6),
            _celsBoard(),
          ],
        ],
      ),
    );
  }

  /// The file under the window's hand, in its panel: a page of a cut's
  /// papers as its panel edits it ([ExportPaperPanel], I-127), any other
  /// file as its picture ([ExportPreviewPanel]) — drawn again when the
  /// history moves, which an undo pressed in the window does.
  Widget _previewPanel(({String? name, bool absent}) file) {
    final editing = widget.paperEditing;
    final paper = editing == null ? null : _paperShown();
    if (editing != null && paper != null) {
      return ExportPaperPanel(
        session: _session,
        editing: editing,
        paper: paper,
        onTurnTo: _turnPreviewTo,
        fileName: file.name,
        fileAbsent: file.absent,
        enabled: !_isExporting,
      );
    }
    final history = _session.historyManager;
    return SlicedListenableBuilder<int>(
      listenable: history,
      slice: () => history.revision,
      builder: (context, revision) => ExportPreviewPanel(
        session: _session,
        shape: _previewShape(),
        document: _previewDocument()?.lookingAlso(revision),
        page: _previewPage(),
        onPage: _turnPreviewTo,
        nothingToShow: _nothingToWriteText(),
        // The Sequence tab trims; no other does.
        range: _tab == ExportTab.sequence ? _sequenceRange() : null,
        fileName: file.name,
        fileAbsent: file.absent,
        enabled: !_isExporting,
        flip: _tab == ExportTab.cels
            ? (hud: _celFlip, onInvokeAction: _flipCel)
            : null,
        // A drawing among the papers keeps their brush switch's place,
        // standing off: nothing writes on a cel here.
        bottomBarLeading: [
          if (editing != null && _tab == ExportTab.cels)
            sheetBrushSwitch(
              allowed: false,
              onChanged: null,
              keyPrefix: 'export-cel',
            ),
        ],
      ),
    );
  }

  /// The page of a cut's papers the Cels list stands on, as it is ruled —
  /// null on a drawing, and on every other tab.
  ExportPaper? _paperShown() {
    if (_tab != ExportTab.cels) {
      return null;
    }
    final sheet = _documentShown();
    if (sheet == null) {
      return null;
    }
    switch (sheet.kind) {
      case ExportCelKind.envelope:
        final task = _envelopeTask(sheet);
        return ExportEnvelopePage(
          owner: task.owner.id,
          layout: task.layout,
          source: task.source,
        );
      case ExportCelKind.timesheet:
        final turned = _digitalSheetShown();
        final (:of, :page) = turned == null
            ? (of: sheet.of, page: sheet.page)
            : turned.pages[turned.at];
        return ExportTimesheetPage(
          cutId: of.id,
          layout: _sheetDocFor(of).$2,
          page: page,
          inFile: turned == null
              ? null
              : viewerPage(turned.at, turned.pages.length),
        );
      // A film is no paper: it runs in the preview ([_celsPreview]).
      case ExportCelKind.video ||
          ExportCelKind.cel ||
          ExportCelKind.conte ||
          ExportCelKind.art ||
          ExportCelKind.direction:
        return null;
    }
  }

  /// The tab's settings — under the Cels list, where it stands with them
  /// ([celsList]).
  Widget _settingsZone({bool celsList = false}) {
    final children = switch (_tab) {
      ExportTab.sequence => _sequenceModules(),
      ExportTab.image => _imageModules(),
      ExportTab.cels => _celsModules(),
      ExportTab.simpleCels => _simpleCelsModules(),
      ExportTab.aeScript => _aeScriptModules(),
      ExportTab.conte => _conteModules(),
    };
    // A plain scroll view (not a lazy list): a handful of modules, and
    // collapsed accordions must exist for finders/ensureVisible.
    return SingleChildScrollView(
      key: _settingsKept,
      padding: const EdgeInsets.all(_zoneInset),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (celsList && _picksCels) ...[
            OverflowScrollers(minWidth: _celsBoardWidth, child: _celsBoard()),
            const SizedBox(height: exportModuleGap),
          ],
          for (final child in children) ...[
            child,
            const SizedBox(height: exportModuleGap),
          ],
        ],
      ),
    );
  }

  /// The format accordion an export tab offers: the same title, the same
  /// `format` fold key, and the module fed the tab's own [capabilities].
  ///
  /// ⛔ONE FORMAT ACCORDION. Three tabs wrote out the summarize call, the
  /// fold key and the enabled/onChanged pair; a tab that stopped passing
  /// `enabled` keeps its format pickers live DURING a render, which is
  /// the setting changing under the export it is feeding.
  ///
  /// On the Cels tab it is 「셀 형식」 — one of the formats the tab writes,
  /// beside the timesheet's, the cut envelope's and the film's. ↩️It stood
  /// folded (drawn so in the F-289 mock); it opens like every accordion
  /// now ([_expansion]).
  ExportAccordion _formatAccordion({
    required ExportFormatSelection format,
    required ExportFormatCapabilities capabilities,
    required void Function(ExportFormatSelection format) onChanged,
    ({bool enabled, VoidCallback onTap})? reset,
  }) => ExportAccordion(
    title: _tab == ExportTab.cels
        ? AppText.strings.exCelFormat
        : AppText.strings.exFormat,
    summary: ExportFormatModule.summarize(format),
    expansion: _expansion('format'),
    reset: reset,
    child: ExportFormatModule(
      selection: format,
      capabilities: capabilities,
      enabled: !_isExporting,
      onChanged: onChanged,
    ),
  );

  List<Widget> _sequenceModules() {
    final spec = _specs.sequence;
    final projectScope = spec.scope == ExportScopeKind.project;
    return [
      // The name is always the first module: a video's one name, or the
      // rule its numbered stills are named by.
      if (spec.format.isVideo)
        _nameAccordion(
          tab: ExportTab.sequence,
          extension: spec.format.container.fileExtension,
        )
      else
        _namingAccordion(
          summary: _patternPreview(),
          isDefault:
              spec.naming == const ExportSequenceNaming() &&
              _sequenceFileController.text.isEmpty,
          onReset: () {
            _sequenceFileController.clear();
            _updateSpec(spec.copyWith(naming: const ExportSequenceNaming()));
          },
          child: ExportSequenceNamingModule(
            naming: spec.naming,
            // The stills are the sequence's files as its video is: the one
            // name behind both fields ([_nameFieldOf]).
            ghost: _nameFieldOf(ExportTab.sequence)!.unnamed,
            enabled: !_isExporting,
            baseNameController: _sequenceFileController,
            onNamed: () => setState(() {}),
            onChanged: (naming) => _updateSpec(spec.copyWith(naming: naming)),
          ),
        ),
      _formatAccordion(
        format: spec.format,
        capabilities: ExportFormatCapabilities(
          // Every still but PSD — 유저 2026-10-21 (I-117): 「시퀀스는 psd
          // 지원안하도록」.
          stills: [
            for (final still in ExportStillFormat.values)
              if (still != ExportStillFormat.psd) still,
          ],
          video: _videoLineup,
          videoEnabled: _availability.videoAnswer,
          videoReason: _availability.videoBlockedReason,
        ),
        onChanged: (format) => _updateSpec(spec.copyWith(format: format)),
        reset: (
          enabled: _canReset(spec.format != const ExportFormatSelection()),
          onTap: () =>
              _updateSpec(spec.copyWith(format: const ExportFormatSelection())),
        ),
      ),
      _scopeAccordion(
        scope: spec.scope,
        onChanged: (scope) => _updateSpec(
          spec.copyWith(
            scope: scope,
            // The v10 coupling: a project scope renders through the
            // camera (per-cut canvases cannot make one movie).
            sizeMode: scope == ExportScopeKind.project
                ? ExportSizeMode.camera
                : spec.sizeMode,
          ),
        ),
      ),
      _sizeAccordion(
        sizeMode: spec.sizeMode,
        canvasSizes: _scopeCanvasSizes(spec.scope),
        projectScope: projectScope,
        onChanged: (mode) => _updateSpec(spec.copyWith(sizeMode: mode)),
      ),
      // A movie with nowhere to put sound — a GIF — is not asked it.
      if (spec.format.carriesSound)
        _soundAccordion(
          format: spec.format,
          keyValue: 'export-audio-toggle',
          on: spec.includeAudio,
          write: (value) => spec.copyWith(includeAudio: value),
        ),
      _optionsAccordion(
        tab: ExportTab.sequence,
        fx: (
          keyPrefix: 'export-apply-fx',
          value: spec.layerFx,
          onChanged: (fx) => _updateSpec(spec.copyWith(layerFx: fx)),
        ),
        cameraLook: spec.cameraLook,
        onCameraLook: (look) => _updateSpec(spec.copyWith(cameraLook: look)),
      ),
    ];
  }

  List<Widget> _imageModules() {
    final spec = _specs.image;
    return [
      _nameAccordion(
        tab: ExportTab.image,
        extension: spec.format.stillFormat.fileExtension,
      ),
      _formatAccordion(
        format: spec.format,
        // A frame's PSD keeps the cut's rows ([_exportCurrentFrame]).
        capabilities: _stillOnlyCapabilities(),
        onChanged: (format) => _updateSpec(spec.copyWith(format: format)),
      ),
      _sizeAccordion(
        sizeMode: spec.sizeMode,
        canvasSizes: {_activeCut.canvasSize},
        projectScope: false,
        onChanged: (mode) => _updateSpec(spec.copyWith(sizeMode: mode)),
      ),
      _optionsAccordion(
        tab: ExportTab.image,
        fx: (
          keyPrefix: 'export-image-fx',
          value: spec.layerFx,
          onChanged: (fx) => _updateSpec(spec.copyWith(layerFx: fx)),
        ),
        cameraLook: spec.cameraLook,
        onCameraLook: (look) => _updateSpec(spec.copyWith(cameraLook: look)),
      ),
    ];
  }

  // --- Cels delta plumbing (v10 ⑥: 규칙 적용 후 델타만) ------------------

  /// What the rules — and, unless [withDelta] is off, the hand — say of
  /// [cut]'s rows.
  ExportCelsSelection _celsSelectionOf(Cut cut, {bool withDelta = true}) =>
      resolveExportCelsSelection(
        cut: cut,
        spec: _celsSpec,
        delta: withDelta ? _overrides.deltaFor(cut.id) : null,
      );

  /// Rewrites what the hand did to [cutId]'s list — the project's, saved
  /// with it — and shows the result.
  ///
  /// ⚠️The cut the LIST shows, not the cut the window opened on: under the
  /// project scope the list shows other cuts' rows, and an answer written
  /// into the anchor's delta named a row the anchor does not have — that
  /// cut's plan never read it, so the switch never moved.
  void _editCelDelta(
    CutId cutId,
    ExportCelsCutDelta Function(ExportCelsCutDelta delta) edit,
  ) => _editCelOverrides(
    (overrides) => overrides.withCelsDelta(
      cutId,
      edit(overrides.deltaFor(cutId) ?? ExportCelsCutDelta()),
    ),
  );

  /// Rewrites what the hand did to the project's lists, and shows the
  /// result.
  void _editCelOverrides(
    ExportProjectOverrides Function(ExportProjectOverrides overrides) edit,
  ) {
    _session.repository.updateExportOverrides(edit);
    setState(() {});
    _settleStanding();
  }

  /// Turns [row] of [cut] on or off — storing null where the wish equals
  /// the rule's outcome, so the delta stays exactly the hand exceptions
  /// (Reset = clear, a filter press re-applies the rule): a line of the
  /// attach column ([ExportCelsStack]). ↩️A list row's switch, and a
  /// folder's (every row under it at once).
  void _toggleCelRow(Cut cut, Layer row, bool include) {
    final rule = _celsSelectionOf(cut, withDelta: false);
    _editCelDelta(
      cut.id,
      (delta) => delta.withLayerOverride(
        row.id,
        include == rule.includes(row) ? null : include,
      ),
    );
  }

  /// A filter press — the label, its take, 기준 · 어태치 · 시트만 — drops the
  /// row exceptions of the cut the list shows (the drawings turned off stay
  /// off): the rule changed, so the hand's answers to the old rule go. It
  /// stores the filters in the spec, where presets are saved.
  void _applyCelFilter(CelsExportSpec next) {
    final cutId = _celsList().cut.id;
    _session.repository.updateExportOverrides((overrides) {
      final delta = overrides.deltaFor(cutId);
      return delta == null
          ? overrides
          : overrides.withCelsDelta(cutId, delta.withoutRowExceptions());
    });
    _updateSpec(next);
  }

  /// Scope-grid entries: one per cut, and ONE per 겸용 group — the siblings
  /// share a cell labelled with their joined name and toggle together
  /// (유저 2026-09-09: 「컷 리스트에도 한 칸 … 겸용컷 비포함이란게 불가능하도록」).
  List<ExportCutEntry> _scopeCutEntries() {
    final project = _project;
    final cuts = resolveExportCuts(
      project: project,
      activeCutId: _activeCut.id,
      range: ExportRange.allCuts,
    );
    final seen = <CutId>{};
    final entries = <ExportCutEntry>[];
    for (var i = 0; i < cuts.length; i += 1) {
      final cut = cuts[i];
      if (!seen.add(cut.id)) {
        continue;
      }
      final group = <CutId>{cut.id, ...linkedCutSiblings(project, cutId: cut.id)};
      seen.addAll(group);
      entries.add((
        ids: [
          for (final candidate in cuts)
            if (group.contains(candidate.id)) candidate.id,
        ],
        label: celGroupCutName(project, cut),
        number: i + 1,
      ));
    }
    return entries;
  }

  Widget _scopeCutGrid() {
    final entries = _scopeCutEntries();
    return ExportCutGrid(
      cuts: entries,
      isIncluded: _overrides.cutIncluded,
      enabled: !_isExporting,
      onToggle: (ids, included) {
        _session.repository.updateExportOverrides((overrides) {
          var next = overrides;
          for (final id in ids) {
            next = next.withCutIncluded(id, included);
          }
          return next;
        });
        setState(() {});
        _settleStanding();
      },
      onAllIncluded: () {
        _session.repository.updateExportOverrides(
          (overrides) => overrides.withAllCutsIncluded(),
        );
        setState(() {});
        _settleStanding();
      },
      onRangeSelected: (start, end) {
        _session.repository.updateExportOverrides((overrides) {
          var next = overrides;
          for (final entry in entries) {
            for (final id in entry.ids) {
              next = next.withCutIncluded(
                id,
                entry.number >= start && entry.number <= end,
              );
            }
          }
          return next;
        });
        setState(() {});
        _settleStanding();
      },
    );
  }

  /// The rules that pick the rows, left of the rows they pick and top to
  /// bottom in the order they are asked (F-289, 유저 2026-10-06:
  /// 「내보내기 타입/색라벨/기준 등/적용 용지 이렇게 위에서부터 순차적인
  /// 순서로 되도록」): the kinds — a kind that is off takes its rows OUT of
  /// the list — then the filters over the rows that are left, which stay in
  /// it, off: the label and its take, 기준 · 어태치 · 시트만 — then the paper
  /// that is applied. Reset puts [cut] back on them.
  ///
  /// ↩️They were the 「셀」 module of the settings column, a column away from
  /// the rows they switch.
  Widget _celRules(Cut cut) {
    final spec = _celsSpec;
    final strings = AppText.strings;
    return Padding(
      padding: _celRulesPadding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _celRulesHead(cut),
          const SizedBox(height: 3),
          // A kind that is off takes its rows out of the list, and what the
          // hand did to them stays for when it is back on — so these write
          // the spec alone ([_updateSpec]). The kinds of the cut's rows in
          // one strip, its documents in a strip under them (drawn so in the
          // F-289 mock).
          _celKindStrip(spec, documents: false),
          // The AE Script tab writes no document and lays no paper
          // ([AeScriptExportSpec.written]).
          if (_tab == ExportTab.cels) ...[
            const SizedBox(height: 3),
            _celKindStrip(spec, documents: true),
          ],
          Divider(height: 11, color: Theme.of(context).dividerColor),
          _celRuleCaption(strings.exLabel),
          const SizedBox(height: 3),
          // Both pickers give width up (their text ellipsising) before the
          // row overflows the column.
          Row(
            children: [
              Flexible(child: _celLabelPicker(spec)),
              const SizedBox(width: 5),
              Flexible(child: _celTakePicker(spec)),
            ],
          ),
          const SizedBox(height: 6),
          _celRuleCaption(strings.exLayerFilter),
          const SizedBox(height: 3),
          _celFilters(spec),
          ..._celLayRules(spec),
        ],
      ),
    );
  }

  /// What the tab lays with what it writes: the Cels tab its paper, the AE
  /// Script tab its guides — the camera's path over the canvas comp (Q3);
  /// its directions are a kind above, laid as guides too.
  List<Widget> _celLayRules(CelsExportSpec spec) {
    final strings = AppText.strings;
    final ae = _specs.aeScript;
    final (caption, lay) = switch (_tab) {
      ExportTab.cels => (
        strings.exApply,
        _specSwitch(
          'export-cels-apply-paper',
          strings.exPaperLabel,
          spec.applyPaper,
          () => spec.copyWith(applyPaper: !spec.applyPaper),
        ),
      ),
      ExportTab.aeScript => (
        strings.exLayGuides,
        _pill(
          keyValue: 'export-ae-camera-path',
          label: strings.cameraPath,
          selected: ae.guideCamera,
          onPick: () =>
              _updateSpec(ae.copyWith(guideCamera: !ae.guideCamera)),
        ),
      ),
      ExportTab.sequence ||
      ExportTab.image ||
      ExportTab.simpleCels ||
      ExportTab.conte => (null, null),
    };
    if (caption == null || lay == null) {
      return const [];
    }
    return [
      const SizedBox(height: 6),
      _celRuleCaption(caption),
      const SizedBox(height: 3),
      PillStrip(items: [lay]),
    ];
  }

  static const EdgeInsets _celRulesPadding = EdgeInsets.fromLTRB(8, 5, 8, 5);

  /// How wide the rules need to stand: as wide as their widest strip of
  /// kinds with every word whole (F-486, 유저 2026-10-27: 「출력창 버튼들
  /// 자동맞춤해서 글자에 맞게 되도록」).
  double get _celRulesNeed =>
      _celRulesPadding.horizontal +
      math.max(
        _celKindStripWidth(documents: false),
        _celKindStripWidth(documents: true),
      );

  double _celKindStripWidth({required bool documents}) =>
      PillStrip.naturalWidthIn(context, [
        for (final kind in _celKinds(documents: documents))
          exportCelKindLabel(kind),
      ]);

  /// The kinds of one strip of 「내보낼 종류」: the cut's documents, or its
  /// rows' — of the ones the tab stood on writes.
  Iterable<ExportCelKind> _celKinds({required bool documents}) =>
      (_tab == ExportTab.aeScript
              ? AeScriptExportSpec.rowKinds
              : ExportCelKind.values)
          .where((kind) => kind.isDocument == documents);

  /// One strip of 「내보낼 종류」 ([_celKinds]).
  Widget _celKindStrip(CelsExportSpec spec, {required bool documents}) =>
      PillStrip(
        items: [
          for (final kind in _celKinds(documents: documents))
            _specSwitch(
              'export-cels-kind-${kind.jsonValue}',
              exportCelKindLabel(kind),
              spec.kinds.contains(kind),
              () => spec.withKind(kind, !spec.kinds.contains(kind)),
            ),
        ],
      );

  /// The head of the rules: what the first of them asks, and Reset at its
  /// far end — lit once [cut]'s rows have left the rules.
  Widget _celRulesHead(Cut cut) => Row(
    children: [
      Expanded(child: _celRuleCaption(AppText.strings.exKinds)),
      ExportResetChip(
        key: const ValueKey<String>('export-cels-reset'),
        enabled: _canReset(
          _overrides.deltaFor(cut.id)?.leavesTheRules ?? false,
        ),
        onPressed: () =>
            _editCelDelta(cut.id, (delta) => delta.backOnTheRules()),
      ),
    ],
  );

  /// What a rule of the column is called, over its control.
  Widget _celRuleCaption(String text) =>
      quietLine(context, text, fontSize: 10);

  /// A pill that flips one spec field — lit while [on], writing [write]'s
  /// spec on tap, dead while an export runs ([_pill]).
  PillItem _specSwitch(
    String keyValue,
    String label,
    bool on,
    CelsExportSpec Function() write,
  ) => _pill(
    keyValue: keyValue,
    label: label,
    selected: on,
    onPick: () => _updateSpec(write()),
  );

  /// 레이어: the three FILTERS — each its own switch, stacking (유저
  /// 2026-09-09: 「단일선택이 아니라 중첩가능이야」): 기준 and 어태치 side by
  /// side in one strip, 시트만 in a strip of its own beside them (drawn so in
  /// the F-289 mock).
  ///
  /// 🪦A 「커스텀」 pill stood beside them in a strip of its own, lit while the
  /// cut's rows left the rule. The LABEL says it now ([_celLabelPicker]) —
  /// 유저 2026-10-06: 「색라벨 필터 LO일때에서 작감용지 레이어 추가하면
  /// 색라벨필터 LO인채인데, 그게아니라 커스텀인상태로 필터 바꾸고싶어」.
  Widget _celFilters(CelsExportSpec spec) {
    final strings = AppText.strings;
    PillItem filter(
      String key,
      String label,
      bool on,
      CelsExportSpec Function() flip,
    ) => _pill(
      keyValue: 'export-cels-select-$key',
      label: label,
      selected: on,
      onPick: () => _applyCelFilter(flip()),
    );
    // Side by side while the column has the room for both — and in a
    // language whose words do not leave it, the second strip under the
    // first, each at its own width.
    return Wrap(
      spacing: 6,
      runSpacing: 3,
      children: [
        PillStrip(
          items: [
            filter(
              'base',
              strings.exSelBase,
              spec.base,
              () => spec.copyWith(base: !spec.base),
            ),
            filter(
              'attach',
              strings.exSelAttach,
              spec.attach,
              () => spec.copyWith(attach: !spec.attach),
            ),
          ],
        ),
        PillStrip(
          items: [
            filter(
              'sheet',
              strings.exSelSheet,
              spec.sheetOnly,
              () => spec.copyWith(sheetOnly: !spec.sheetOnly),
            ),
          ],
        ),
      ],
    );
  }

  /// 「원화 작감」 — the timeline's own label flyout behind a button that
  /// wears the picked label's colour (유저: 「그냥 원화작감이라고 심플하게
  /// 텍스트 두고, 버튼 색만 색라벨 색 그대로」).
  ///
  /// While the cut's rows have left the label's rule the button reads
  /// 「커스텀」, on no label's colour — and picking a label, the one it left
  /// included, puts the rows back on that label's rule ([_applyCelFilter]).
  /// 🗣️F-298 (유저 2026-10-05): 「색 라벨 선택하면 사실상 초기화나
  /// 마찬가지인데 커스텀 설정한게 안풀림」.
  ///
  /// ↩️It and [_celTakePicker] were the app's list button drawn by hand, a
  /// ▼ and all; they are that button now, so the ▼ went with everyone
  /// else's (law-패널, 유저 2026-10-18) and they shut while the export runs
  /// as the cut picker over the list does.
  Widget _celLabelPicker(CelsExportSpec spec) {
    // 「커스텀」 is a state of the delta, not a label of its own: the rows
    // of the cut the list shows have left the rule.
    final custom =
        _overrides.deltaFor(_celsList().cut.id)?.hasRowExceptions ??
        false;
    final fill = custom ? null : layerMarkSwatch(spec.label);
    return PanelFlyoutButton(
      key: const ValueKey<String>('export-cels-label-picker'),
      label: custom
          ? AppText.strings.exSelCustom
          : exportCelLabelText(spec.label),
      tooltip: AppText.strings.tlLayerMark,
      fill: fill,
      labelColor: fill == null ? null : timelineTextOnColor(fill),
      enabled: !_isExporting,
      entriesBuilder: () => layerMarkFlyoutList(
        onSelected: (mark) => _applyCelFilter(
          spec.copyWith(label: mark.withTake(LayerMark.firstTake)),
        ),
      ),
    );
  }

  /// 「테이크 최신」 — the timeline's take flyout plus the export's one
  /// added row, 「최신」.
  Widget _celTakePicker(CelsExportSpec spec) {
    final take = spec.take;
    return PanelFlyoutButton(
      key: const ValueKey<String>('export-cels-take-picker'),
      label: take == null
          ? AppText.strings.exTakeLatest
          : AppText.strings.tlLayerTakeNumber(take),
      tooltip: AppText.strings.tlLayerTake,
      enabled: !_isExporting,
      entriesBuilder: () => layerTakeFlyoutEntries(
        selectedTake: take,
        offerLatest: true,
        // The take is the label's other half: a pick is a rule again.
        onSelected: (next) => _applyCelFilter(spec.copyWith(take: next)),
      ),
    );
  }

  List<Widget> _celsModules() {
    final spec = _specs.cels;
    final kinds = spec.kinds;
    return [
      // A format a kind of file the tab writes (유저 2026-10-05: 「형식만
      // 타임시트 형식이라는 항목 만들어서 법 통일해서 고를수있게. 그리고 기존
      // 형식 항목은 구분하기위해 셀 형식. 추가로 컷봉투용으로 컷봉투 형식도
      // 만들기」), and the film's since I-151 — each standing while its kind
      // is written, and gone while it is not.
      // ↩️They stood whatever was written, so that no module would pop into
      // existence. 유저 2026-11-03 (I-151): 「그냥 필요없어진 형식설정
      // 번거로우니 없애서 안보이게」 — over the same day's 「접은상태로 고정해두고
      // 비활성화」.
      if (kinds.any((kind) => !kind.isDocument))
        _formatAccordion(
          format: spec.format,
          // A cel's PSD keeps the rows it is made of ([_exportCels]).
          capabilities: _stillOnlyCapabilities(),
          onChanged: (format) => _updateSpec(spec.copyWith(format: format)),
        ),
      if (kinds.contains(ExportCelKind.timesheet)) _sheetFormatAccordion(spec),
      if (kinds.contains(ExportCelKind.envelope))
        _envelopeFormatAccordion(spec),
      if (kinds.contains(ExportCelKind.video)) ...[
        _filmFormatAccordion(spec),
        if (spec.videoFormat.carriesSound)
          _soundAccordion(
            format: spec.videoFormat,
            keyValue: 'export-cels-film-audio',
            on: spec.videoAudio,
            write: (value) => spec.copyWith(videoAudio: value),
          ),
      ],
      _sizeAccordion(
        // 🗣️F-616 (유저 2026-11-19): 「기존 크기 항목은 셀 크기 라는식으로
        // 이름변경」 — the film has a 크기 of its own now. ↩️「크기」.
        title: AppText.strings.exCelSize,
        sizeMode: spec.sizeMode,
        canvasSizes: {_activeCut.canvasSize},
        projectScope: false,
        onChanged: (mode) => _updateSpec(spec.copyWith(sizeMode: mode)),
      ),
      _celsNamingAccordion(spec),
      _scopeAccordion(
        scope: spec.scope,
        onChanged: (scope) => _updateSpec(spec.copyWith(scope: scope)),
        // The v10 grid (Timesheet와 공용 부품): checks save with the project.
        child: spec.scope == ExportScopeKind.project ? _scopeCutGrid() : null,
      ),
      // ✅THE CHOICE THE OTHER TABS ALREADY HAD. This tab used to force FX
      // off with no way to say otherwise (see [CelsExportSpec.layerFx]);
      // 유저 2026-08-27 made it a choice. Same accordion, same choice row,
      // same key prefix as the Sequence and Image tabs — one control, three
      // places, rather than a fourth idea of what this question looks like.
      _optionsAccordion(
        tab: ExportTab.cels,
        fx: (
          keyPrefix: 'export-cels-apply-fx',
          value: spec.layerFx,
          onChanged: (fx) => _updateSpec(spec.copyWith(layerFx: fx)),
        ),
        cameraLook: spec.cameraLook,
        onCameraLook: (look) => _updateSpec(spec.copyWith(cameraLook: look)),
      ),
    ];
  }

  /// The AE Script tab's column: the cels' names and the scope — the Cels
  /// tab's own modules over this tab's picking ([_celsSpec]). Its format,
  /// size, FX and paper are not asked ([AeScriptExportSpec.written]).
  List<Widget> _aeScriptModules() {
    final spec = _celsSpec;
    return [
      _celsNamingAccordion(spec),
      _scopeAccordion(
        scope: spec.scope,
        onChanged: (scope) => _updateSpec(spec.copyWith(scope: scope)),
        child: spec.scope == ExportScopeKind.project ? _scopeCutGrid() : null,
      ),
    ];
  }

  /// The Simple Cels tab's column — 🗣️I-220 「최대한 심플」: the format,
  /// its ground and transparency among it as the script's, and the files'
  /// names. Its size and its FX are the image tab's picture's
  /// ([SimpleCelsExportSpec.picture]).
  List<Widget> _simpleCelsModules() {
    final spec = _specs.simpleCels;
    return [
      _formatAccordion(
        format: spec.format,
        // A file's PSD keeps the cut's rows ([_exportSimpleCels]).
        capabilities: _stillOnlyCapabilities(),
        onChanged: (format) => _updateSpec(spec.copyWith(format: format)),
      ),
      _celNamingAccordion(
        naming: spec.naming,
        onChanged: (naming) => _updateSpec(spec.copyWith(naming: naming)),
        // No document goes out of it, so no document's prefix is asked.
        prefixKinds: [
          for (final kind in ExportCelKind.values)
            if (!kind.isDocument) kind,
        ],
      ),
    ];
  }

  /// [_celNamingAccordion] over the Cels list's picking.
  ExportAccordion _celsNamingAccordion(CelsExportSpec spec) =>
      _celNamingAccordion(
        naming: spec.naming,
        onChanged: (naming) => _updateSpec(spec.copyWith(naming: naming)),
        cutFolderHeld: spec.cutFolderHeld,
      );

  /// The cel naming module of the tab stood on. Its reset puts the naming
  /// AND the fields that show it back — the suffix's, every kind's prefix
  /// and the folders' names.
  ExportAccordion _celNamingAccordion({
    required ExportCelNaming naming,
    required ValueChanged<ExportCelNaming> onChanged,
    bool cutFolderHeld = false,
    List<ExportCelKind> prefixKinds = ExportCelKind.values,
  }) => _namingAccordion(
    // The collapsed summary IS the first file's name — the one example
    // the user can read (유저: 「미리보기 이름이니까 … 삭제」 of the
    // editable-looking example line).
    summary: _patternPreview(),
    isDefault: naming == const ExportCelNaming(),
    onReset: () {
      onChanged(const ExportCelNaming());
      _celSuffixController.text = '';
      _syncCelNameFields();
    },
    child: ExportCelNamingModule(
      naming: naming,
      enabled: !_isExporting,
      suffixController: _celSuffixController,
      prefixControllers: _celPrefixControllers,
      projectFolderFields: _celProjectFolderFields,
      cutFolderFields: _celCutFolderFields,
      cutFolderHeld: cutFolderHeld,
      prefixKinds: prefixKinds,
      onChanged: onChanged,
    ),
  );

  /// 타임시트 형식: its pages as pictures — PNG or JPG — or the digital sheet,
  /// with or without its handwriting (잉크 출력, I-161) laid on the viewer
  /// sheet picked under it — rows that stand under either, live under the
  /// digital sheet alone, in a project the viewer reads (I-161-Q7), and
  /// saying why where it does not, as the timesheet's own paper does
  /// (I-162-Q3: 「회색일때 툴팁으로 이유 표시」). The TDTS is one file of both
  /// blocks with no ink (I-161-Q12): the XDTS's rows stand under it, off.
  ExportAccordion _sheetFormatAccordion(CelsExportSpec spec) {
    final format = spec.sheetFormat;
    final pictured = format == ExportTimesheetFormat.sheetImage;
    final xdts = format == ExportTimesheetFormat.xdts;
    final read = xdtsViewerReads(_projectFps);
    final inkLive = xdts && read;
    final viewer = spec.viewerSheetFor(_sheetDocFor(_activeCut).$1.sheetKind);
    final strings = AppText.strings;
    final unread = read ? null : strings.xdtsViewerRateRefused;
    PillItem formatPill(ExportTimesheetFormat digital) => _pill(
      keyValue: 'export-tsformat-${digital.jsonValue}',
      label: digital.jsonValue.toUpperCase(),
      selected: format == digital,
      onPick: () => _updateSpec(spec.copyWith(sheetFormat: digital)),
    );
    return ExportAccordion(
      title: strings.exTimesheetFormat,
      summary: switch (format) {
        ExportTimesheetFormat.sheetImage => ExportPaperFormatModule.summarize(
          spec.sheetImage,
        ),
        _ when spec.writesSheetInk(fps: _projectFps) =>
          'XDTS · ${strings.exXdtsInk} · '
              '${strings.xdtsViewerSheetName(viewer)}',
        _ => format.jsonValue.toUpperCase(),
      },
      expansion: _expansion('sheet-format'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ExportPaperFormatModule(
            keyPrefix: 'export-tsformat',
            caption: ExportCaption.format,
            image: spec.sheetImage,
            pictured: pictured,
            onImageChanged: _isExporting
                ? null
                : (image) => _updateSpec(
                    spec.copyWith(
                      sheetFormat: ExportTimesheetFormat.sheetImage,
                      sheetImage: image,
                    ),
                  ),
            after: [
              formatPill(ExportTimesheetFormat.xdts),
              formatPill(ExportTimesheetFormat.tdts),
            ],
          ),
          // Which of the digital sheet's two files go out (F-618 ③): a row
          // that stands under every format and is live under XDTS alone,
          // as its ink is. Neither picked writes none, as a kind turned off.
          ExportModuleRow.strip(
            caption: ExportCaption.target,
            strip: PillStrip(
              items: [
                for (final half in XdtsSheetHalf.values)
                  PillItem(
                    keyValue: 'export-tsformat-xdts-${half.jsonValue}',
                    label: xdtsHalfWord(half),
                    selected: spec.xdtsHalves.contains(half),
                    onTap: _isExporting || !xdts
                        ? null
                        : () => _updateSpec(
                            spec.copyWith(
                              xdtsHalves: toggledSet(spec.xdtsHalves, half),
                            ),
                          ),
                  ),
              ],
            ),
          ),
          // Live under the TDTS alone, as the rows around it are under the
          // XDTS (I-231).
          ExportModuleRow.strip(
            caption: ExportCaption.file,
            strip: PillStrip(
              items: [
                for (final asTab in [false, true])
                  PillItem(
                    keyValue: 'export-tsformat-tdts-${asTab ? 'tab' : 'new'}',
                    label: asTab ? strings.exTdtsAsTab : strings.exTdtsNewFile,
                    selected: spec.tdtsAsTab == asTab,
                    onTap:
                        _isExporting || format != ExportTimesheetFormat.tdts
                        ? null
                        : () => _updateSpec(spec.copyWith(tdtsAsTab: asTab)),
                  ),
              ],
            ),
          ),
          settingsHelpTooltip(
            unread,
            _specToggle(
              keyValue: 'export-tsformat-xdts-ink',
              label: strings.exXdtsInk,
              value: spec.sheetInk,
              write: inkLive
                  ? (value) => spec.copyWith(sheetInk: value)
                  : null,
            ),
          ),
          // A list, not pills: four sheets' names cut each other to an
          // ellipsis in the settings column — the codec's way out
          // (video-export-speed-Q1).
          ExportModuleRow.buttons(
            caption: ExportCaption.paper,
            buttons: [
              PanelFlyoutButton(
                key: const ValueKey<String>('export-tsformat-xdts-sheet'),
                label: strings.xdtsViewerSheetName(viewer),
                tooltip: unread,
                enabled: !_isExporting && inkLive && spec.sheetInk,
                entriesBuilder: () =>
                    XdtsViewerSheet.values.asFlyoutValueChoices(
                      current: viewer,
                      choiceOf: (sheet) => PanelFlyoutChoice(
                        key: 'export-tsformat-xdts-sheet-${sheet.jsonValue}',
                        label: strings.xdtsViewerSheetName(sheet),
                      ),
                      onPicked: (sheet) =>
                          _updateSpec(spec.copyWith(viewerSheet: sheet)),
                    ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// 컷봉투 형식: the picture it is written as, and the paper it is written
  /// on — the cut's own pixels, or the real envelope's paper (유저
  /// 2026-10-05: 「기존의 컷봉투탭에 있던 용지는 컷크기/실측용지 이거는 컷봉투
  /// 형식안에 넣고」).
  ExportAccordion _envelopeFormatAccordion(CelsExportSpec spec) {
    final strings = AppText.strings;
    final cutPaper = spec.envelopePaper == CutEnvelopePaperMode.cut;
    return ExportAccordion(
      title: strings.exEnvelopeFormat,
      summary:
          '${ExportPaperFormatModule.summarize(spec.envelopeImage)} · '
          '${cutPaper ? strings.exCutSize : strings.exRealSheet}',
      expansion: _expansion('envelope-format'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ExportPaperFormatModule(
            keyPrefix: 'export-envelope-format',
            caption: ExportCaption.image,
            image: spec.envelopeImage,
            onImageChanged: _isExporting
                ? null
                : (image) => _updateSpec(spec.copyWith(envelopeImage: image)),
          ),
          ExportModuleRow.strip(
            caption: ExportCaption.paper,
            strip: PillStrip(
              items: [
                _pill(
                  keyValue: 'export-envelope-paper-cut',
                  label: strings.exCutSize,
                  selected: cutPaper,
                  onPick: () => _updateSpec(
                    spec.copyWith(envelopePaper: CutEnvelopePaperMode.cut),
                  ),
                ),
                _pill(
                  keyValue: 'export-envelope-paper-sheet',
                  label: strings.exRealSheet,
                  selected: !cutPaper,
                  onPick: () => _updateSpec(
                    spec.copyWith(envelopePaper: CutEnvelopePaperMode.sheet),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// 동영상 형식: the movie a cut's film is written as — the Sequence tab's
  /// movies, the same lineup (I-151, 유저 2026-11-03: 「오른쪽 옵션에도
  /// 동영상 형식 넣고」) — and the frame it is written at, its own 크기
  /// (F-616, 유저 2026-11-19: 「동영상 형식항목에 크기(카메라or캔버스)도
  /// 넣기」), offered as the cels' is.
  ExportAccordion _filmFormatAccordion(CelsExportSpec spec) => ExportAccordion(
    title: AppText.strings.exVideoFormat,
    summary:
        '${ExportFormatModule.summarize(spec.videoFormat)} · '
        '${ExportSizeModule.summarize(spec.videoSizeMode)}',
    expansion: _expansion('video-format'),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ExportFormatModule(
          keyPrefix: 'export-film-format',
          selection: spec.videoFormat,
          capabilities: ExportFormatCapabilities(
            stills: const [],
            video: _videoLineup,
            videoEnabled: _availability.videoAnswer,
            videoReason: _availability.videoBlockedReason,
          ),
          enabled: !_isExporting,
          onChanged: (format) =>
              _updateSpec(spec.copyWith(videoFormat: format)),
        ),
        ExportModuleRow(
          caption: ExportCaption.size,
          child: ExportSizeModule(
            keyPrefix: 'export-film-size',
            sizeMode: spec.videoSizeMode,
            cameraSize: _session.camera.cameraFrameSize,
            canvasSizes: {_activeCut.canvasSize},
            projectScope: false,
            enabled: !_isExporting,
            onChanged: (mode) =>
                _updateSpec(spec.copyWith(videoSizeMode: mode)),
          ),
        ),
      ],
    ),
  );

  /// The movies every tab that writes one offers: one table, so a format
  /// that joins it — GIF (I-152, 유저 2026-11-03: 「새 형식이니까 다른
  /// 대응하는곳에서도 필요하면 등장하게」) — joins every one.
  static const Map<ExportVideoContainer, List<ExportVideoCodec>> _videoLineup =
      {
        ExportVideoContainer.mp4: [ExportVideoCodec.h264, ExportVideoCodec.h265],
        ExportVideoContainer.mov: [
          ExportVideoCodec.h264,
          ExportVideoCodec.proresProxy,
          ExportVideoCodec.proresLt,
          ExportVideoCodec.prores422,
          ExportVideoCodec.proresHq,
          ExportVideoCodec.prores4444,
        ],
        ExportVideoContainer.gif: [ExportVideoCodec.gif],
      };

  /// 오디오: whether a movie in [format] carries the sound of its frames —
  /// the Sequence tab's movie, and the Cels tab's film (I-151).
  ExportAccordion _soundAccordion({
    required ExportFormatSelection format,
    required String keyValue,
    required bool on,
    required ExportTabSpec Function(bool value) write,
  }) => ExportAccordion(
    title: AppText.strings.exAudio,
    summary: on
        ? AppText.strings.exSeMuxed(format.videoCodec.isProRes ? 'PCM' : 'AAC')
        : AppText.strings.commonOff,
    expansion: _expansion('audio'),
    child: _specToggle(
      keyValue: keyValue,
      label: AppText.strings.exMuxSeMix,
      value: on,
      write: write,
    ),
  );

  /// The conte's two forms: one PDF, or its pages as pictures.
  ExportPaperFormatModule _conteFormatModule(
    ConteExportSpec spec, {
    required bool pictured,
  }) => ExportPaperFormatModule(
    keyPrefix: 'export-conteformat',
    caption: ExportCaption.format,
    image: spec.image,
    pictured: pictured,
    onImageChanged: _isExporting
        ? null
        : (image) => _updateSpec(
            spec.copyWith(format: ExportConteFormat.pageImage, image: image),
          ),
    before: [
      _pill(
        keyValue: 'export-conteformat-pdf',
        label: 'PDF',
        selected: !pictured,
        onPick: () => _updateSpec(spec.copyWith(format: ExportConteFormat.pdf)),
      ),
    ],
  );

  /// The files of [family] this device can read — none for the app's own.
  List<LetterFaceFile> _filesOf(String? family) => family == null
      ? const []
      : widget.fonts?.filesSetWith(family) ?? const [];

  /// The conte's PDF's word on the work's family where it is left out
  /// (`leftOutOfPrint`, I-215-Q1) — in the format module, whichever form
  /// is picked, for as long as the window is open: the family does not
  /// change under it.
  Widget? _contePdfFontWord() =>
      leftOutOfPrint(_filesOf(_session.timesheetInfo.conteFontFamily))
      ? Text(
          AppText.strings.contePdfFontLeftOut,
          key: const ValueKey<String>('export-conte-pdf-font-left-out'),
          style: TextStyle(fontSize: 11, color: AppColors.danger),
        )
      : null;

  /// The conte sheet: one vector PDF, or its pages as pictures — PNG or JPG
  /// (유저 2026-10-05: 「콘티용지도 pdf면 단일파일, 그 외 사진파일이면
  /// 폴더피커. 시트 그리고 png말고 jpg도 추가」).
  List<Widget> _conteModules() {
    final spec = _specs.conte;
    final pictured = spec.format == ExportConteFormat.pageImage;
    return [
      // One name for the book in either format: the PDF's, and the base of
      // its pages' as pictures — the module keeps its place when the format
      // changes.
      _nameAccordion(
        tab: ExportTab.conte,
        extension: pictured ? spec.image.stillFormat.fileExtension : 'pdf',
      ),
      ExportAccordion(
        title: AppText.strings.exFormat,
        summary: pictured
            ? ExportPaperFormatModule.summarize(spec.image)
            : AppText.strings.exVectorPdf,
        expansion: _expansion('format'),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 8,
          children: [
            _conteFormatModule(spec, pictured: pictured),
            ?_contePdfFontWord(),
          ],
        ),
      ),
      // A conte lays no row's FX of its own choosing: its cells are the
      // panels' pictures (`PanelPictures`).
      _optionsAccordion(
        tab: ExportTab.conte,
        cameraLook: spec.cameraLook,
        onCameraLook: (look) => _updateSpec(spec.copyWith(cameraLook: look)),
      ),
    ];
  }

  /// The naming accordion an export tab offers: the same title, the same
  /// `naming` fold key, and a reset that puts BOTH the spec field and its
  /// text controller back.
  ///
  /// ⛔THE RESET IS THE PART THAT DRIFTS. Each tab wrote this out, and the
  /// reset has two halves — the spec's default and the controller's text.
  /// A tab that reset one and not the other shows a field the export no
  /// longer uses, which is the setting that lies.
  ExportAccordion _namingAccordion({
    required String summary,
    required bool isDefault,
    required VoidCallback onReset,
    required Widget child,
  }) => ExportAccordion(
    title: AppText.strings.exNaming,
    summary: summary,
    expansion: _expansion('naming'),
    reset: (enabled: _canReset(!isDefault), onTap: onReset),
    child: child,
  );

  /// The 옵션 accordion every tab that shoots through the camera offers:
  /// the layer FX a raster tab writes through ([fx]), and how the camera's
  /// picture lands in what the tab writes ([cameraLook]).
  ///
  /// The layer-fx choice: 유저 2026-08-27 made it a choice on the Cels tab
  /// too, so it is one control on three tabs. Its key prefix stays each
  /// tab's own: the keys name their tab.
  /// 🗣️I-65-Q3 (유저 2026-10-25): 「출력창 fx 타입 세개 만들자. 켬, 기본만
  /// 켬, 끔」 — what each keeps is [layerAsOutput]'s. ↩️A switch, on or off.
  /// 🗣️F-395 (유저 2026-10-18): 「다른곳에 fx적용있으면 마찬가지인데 글이 너무
  /// 설명적임. 레이어 FX 라는 텍스트만으로 충분」 — ONE word on every tab.
  /// ↩️Two tabs' label carried a help line in brackets.
  ///
  /// 「카메라 품질」 — 🗣️F-652-Q3 (유저 2026-12-05): 「따로로 하자. 둘다
  /// 기본값은 프로방식으로」: each tab keeps its own, its last and its
  /// presets' ([cameraLookUnsaid]), the words the screen's row says
  /// (`CameraLookRow`).
  ExportAccordion _optionsAccordion({
    required ExportTab tab,
    ({
      String keyPrefix,
      ExportLayerFx value,
      ValueChanged<ExportLayerFx> onChanged,
    })?
    fx,
    required PictureLanding cameraLook,
    required ValueChanged<PictureLanding> onCameraLook,
  }) {
    final strings = AppText.strings;
    return ExportAccordion(
      title: strings.exOptions,
      summary: [
        if (fx != null)
          switch (fx.value) {
            ExportLayerFx.on => strings.exFxOn,
            ExportLayerFx.basic => strings.exFxBasic,
            ExportLayerFx.off => strings.exFxOff,
          },
        CameraLookRow.labelOf(cameraLook),
      ].join(' · '),
      expansion: _expansion('options'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (fx != null)
            ExportChoiceRow<ExportLayerFx>(
              caption: ExportCaption.layerFx,
              keyPrefix: fx.keyPrefix,
              values: ExportLayerFx.values,
              selected: fx.value,
              keyOf: (value) => value.jsonValue,
              labelOf: (value) => switch (value) {
                ExportLayerFx.on => strings.commonOn,
                ExportLayerFx.basic => strings.exFxBasicOnly,
                ExportLayerFx.off => strings.commonOff,
              },
              onSelect: fx.onChanged,
              enabledFor: (_) => !_isExporting,
            ),
          ExportChoiceRow<PictureLanding>(
            caption: ExportCaption.cameraLook,
            keyPrefix: 'export-${tab.name}-camera-look',
            values: PictureLanding.values,
            selected: cameraLook,
            keyOf: (landing) => landing.name,
            labelOf: CameraLookRow.labelOf,
            onSelect: onCameraLook,
            enabledFor: (_) => !_isExporting,
          ),
        ],
      ),
    );
  }

  /// A toggle row bound to the tab's spec: DEAD while an export runs — and
  /// with no [write], a row kept for a choice it waits on — and a change
  /// writes the spec [write] answers. Six rows wrote that binding out; a
  /// run in flight owns the spec, so one place says it — the same law
  /// [_pill] states for the pills.
  SettingsSwitchRow _specToggle({
    required String keyValue,
    required String label,
    required bool value,
    required ExportTabSpec Function(bool value)? write,
  }) => SettingsSwitchRow(
    tileKey: ValueKey<String>(keyValue),
    label: label,
    value: value,
    onChanged: _isExporting || write == null
        ? null
        : (value) => _updateSpec(write(value)),
  );

  /// The Size accordion three tabs offer: one title — the Cels tab's says
  /// whose size it is ([title]) — one fold key, one enabled law. What
  /// differs per tab is values — which canvas sizes are on the table,
  /// whether the scope is the project — the same shape [_scopeAccordion]
  /// was extracted for.
  ExportAccordion _sizeAccordion({
    String? title,
    required ExportSizeMode sizeMode,
    required Set<CanvasSize> canvasSizes,
    required bool projectScope,
    required void Function(ExportSizeMode mode) onChanged,
  }) => ExportAccordion(
    title: title ?? AppText.strings.exSize,
    summary: ExportSizeModule.summarize(sizeMode),
    expansion: _expansion('size'),
    child: ExportSizeModule(
      sizeMode: sizeMode,
      cameraSize: _session.camera.cameraFrameSize,
      canvasSizes: canvasSizes,
      projectScope: projectScope,
      enabled: !_isExporting,
      onChanged: onChanged,
    ),
  );

  /// The still-only format lineup the Image and Cels tabs share; the
  /// Sequence tab's table carries video and is its own value. Both lay their
  /// picture out as a PSD's rows (I-117).
  ExportFormatCapabilities _stillOnlyCapabilities() =>
      const ExportFormatCapabilities(stills: ExportStillFormat.values);

  /// The "this cut or the whole film" accordion every tab offers.
  ///
  /// ⛔ONE SCOPE CONTROL. Five tabs wrote out the title, the summarize
  /// call and the enabled pair; what actually differs is what rides
  /// inside it — the cut grid.
  ExportAccordion _scopeAccordion({
    required ExportScopeKind scope,
    required void Function(ExportScopeKind scope) onChanged,
    Widget? child,
  }) => ExportAccordion(
    title: AppText.strings.exScope,
    summary: ExportScopeModule.summarize(scope),
    expansion: _expansion('scope'),
    child: ExportScopeModule(
      scope: scope,
      enabled: !_isExporting,
      onChanged: onChanged,
      child: child,
    ),
  );

  Widget _queueZone({required bool open}) {
    if (!open) {
      return ExportDrawerStrip(
        key: const ValueKey<String>('export-queue-strip'),
        caption: AppText.strings.exQueue,
        chevron: Icons.chevron_left,
        badgeCount: _queue.jobs.length,
        onTap: () => _pressDrawer(_Drawer.queue, open: true),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: ControlPressClaim(
            onPressed: () => _pressDrawer(_Drawer.queue, open: false),
            child: InkWell(
              mouseCursor: AppCursors.press,
              key: const ValueKey<String>('export-queue-collapse'),
              onTap: silentPress(
                () => _pressDrawer(_Drawer.queue, open: false),
              ),
              child: const Padding(
                padding: EdgeInsets.all(2),
                child: Icon(Icons.chevron_right, size: 13),
              ),
            ),
          ),
        ),
        Expanded(
          child: ExportQueueColumn(
            queue: _queue,
            enabled: !_isExporting,
            onRemove: _removeJob,
            onRestore: _restoreJob,
            onRenderAll: _isExporting || _queue.nextQueued == null
                ? null
                : () => unawaited(runQueue()),
          ),
        ),
      ],
    );
  }
}

/// What an image export counts, said in the program language: the finished
/// sentence names the kind (「3 sheet pages」), the stopped one only the noun
/// (「after 3 pages」) — the two shapes the English sentences already had.
enum _Tally {
  frames,
  cels,
  contePages,

  /// A run of more than one kind of file: the Cels tab's cels beside its
  /// documents.
  files;

  String kept(AppStrings strings, int count) => switch (this) {
    _Tally.frames => strings.exFrameCount(count),
    _Tally.cels => strings.exCelCount(count),
    _Tally.contePages => strings.exPageCount(count),
    _Tally.files => strings.exFileCount(count),
  };

  String done(AppStrings strings, int count) => switch (this) {
    _Tally.frames => strings.exFrameCount(count),
    _Tally.cels => strings.exCelCount(count),
    _Tally.contePages => strings.exContePageCount(count),
    _Tally.files => strings.exFileCount(count),
  };
}

/// The window's two columns that fold to a strip.
enum _Drawer { presets, queue }

/// The window's size, and how it stands its columns in it
/// ([ExportDialogState._windowMetrics]).
typedef _WindowRoom = ({
  double width,
  double height,
  bool previewAbove,
  bool presetsOpen,
  bool queueOpen,
});

/// The user's own setup on the window: the tab, the specs, the place, and
/// what is typed in each name field ([ExportDialogState._setupNow]).
typedef _Setup = ({
  ExportTab tab,
  ExportTabSpecs specs,
  ExportDestination? destination,
  ExportTrim trim,
  Map<TextEditingController, String> names,
});

/// A file of a run that is no picture, written after its pictures
/// ([ExportDialogState._runImageExport]): how many steps of the bar it is,
/// and its writing — told how far it has come, answering whether it was
/// written whole.
class _AfterFile {
  const _AfterFile({required this.steps, required this.write});

  /// A file written in one go — a digital sheet, a script.
  _AfterFile.whole(Future<void> Function() write)
    : this(
        steps: 1,
        write: (_) async {
          await write();
          return true;
        },
      );

  final int steps;
  final Future<bool> Function(void Function(int done) step) write;
}

/// How a run of frames is written — the Sequence tab's movie, or a cut's
/// film on the Cels tab: its format, its size, its layer FX, how the
/// camera's picture lands in it, and whether the sound of its frames rides
/// along where the format has room for it.
typedef _FrameRun = ({
  ExportFormatSelection format,
  ExportSizeMode sizeMode,
  ExportLayerFx layerFx,
  PictureLanding cameraLook,
  bool withSound,
});

/// What the Cels list stands on as a picture: the pixels its file is
/// written at, what decides how it looks, and its render at a size.
typedef _ListedPicture = ({
  CanvasSize size,
  String look,
  Future<ui.Image?> Function(CanvasSize size) render,
});

/// One picture file of a run: where it is written, what it is, and the
/// encoder its format asks for (null is the default PNG).
typedef _PictureFile = ({
  String fileName,
  Future<GpuShown?> Function() render,
  ExportImageEncoder? encoder,
});

/// A render's sheet ink, alive for that render and freed after it
/// ([_disposeSheetInk]): each window's raster, and the photos laid on it
/// (I-97).
typedef _SheetInkRun = ({
  Map<BrushFrameKey, ui.Image> rasters,
  Map<BrushFrameKey, List<CelPhoto>> photos,
});

/// Frees the images [ink] holds.
void _disposeSheetInk(_SheetInkRun ink) {
  for (final image in ink.rasters.values) {
    image.dispose();
  }
}

/// What tells the conte page at [index] from the book's others: its file's
/// suffix where each page is a file, its folder where they are one
/// document (I-117).
String _contePageToken(int index) => 'p${index + 1}';
