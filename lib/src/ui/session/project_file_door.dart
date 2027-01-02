// The .anicel door: everything that writes this session into a file, and
// what settles into a session born from one (I-7: a file opens as a session
// of its own — read first, then born with its project).
//
// Its own object since round 8 (G1, 2026-09-06). Like
// [EditorVoiceRecording], it did not come free — its constructor lists the
// session members a save and an open actually touch, and that list IS the
// coupling this block always had. What it no longer does is own the
// FACTS: which file, what it carries, whether anything is unsaved and
// whether the autosave tick may run all live in [ProjectFile], which
// this pushes into.

import 'dart:async' show unawaited;
import 'dart:io';

import 'package:flutter/foundation.dart' show ValueNotifier;

import '../../core/on_a_worker.dart';
import '../../models/brush_frame_key.dart';
import '../../models/cel_owners.dart';
import '../../models/cut_id.dart';
import '../../models/layer_id.dart';
import '../../models/layer_sections.dart' show TimelineSection;
import '../../models/media_asset.dart' show MediaCarry;
import '../../models/playback_mode.dart' show defaultPlaybackMode;
import '../../models/project.dart';
import '../../native/engine_tile_ledger.dart' show EngineTileLedger;
import '../../services/brush_frame_store.dart';
import '../../services/diagnostics/memory_black_box.dart';
import '../../services/dialogue_reader.dart';
import '../../services/editing/rows_emptied_by_a_delete.dart';
import '../../services/editing/sheet_papers.dart' show envelopesPutOnTheirPapers;
import '../../services/media/media_byte_source.dart';
import '../../services/media/media_moves.dart';
import '../../services/media/sheet_photo_edits.dart';
import '../../services/media/project_font_sources.dart'
    show
        ProjectFontsToStore,
        fontEntriesHeldAfter,
        fontNamesStored;
import '../../services/media/project_media_sources.dart'
    show ProjectConforms, mediaEntryNamesFor;
import '../../services/media/save_carries.dart' show asksForTheSame;
import '../../services/persistence/anicel_file_service.dart';
import '../../services/persistence/anicel_incremental_writer.dart'
    show AnicelWrittenSpans;
import '../../services/persistence/anicel_project_archive.dart'
    show AnicelSessionFields, projectDisplayName;
import '../../services/persistence/coordinated_project_swap.dart';
import '../../services/persistence/failed_save_copies.dart';
import '../../services/persistence/folder_grant.dart'
    show FolderPicker, MaterializeCancelled;
import '../../services/persistence/media_staging_store.dart';
import '../../services/persistence/provider_documents.dart';
import '../../services/persistence/save_failure.dart';
import '../../services/persistence/save_stretch.dart';
import '../../services/persistence/session_scratch.dart';
import '../../services/persistence/open_project_file.dart';
import '../../services/persistence/same_file.dart';
import '../../services/project_lookup.dart'
    show cutPositionOf, projectAudioSourcePaths, projectLayerIdValues;
import '../timeline/lane_graph.dart' show LaneGraphsView;
import '../timeline/property_lane_model.dart' show parseLaneGroupKey;
import 'project_resume.dart';
import '../audio/audio_conform_store.dart';
import 'emptied_rows.dart';
import 'media_fingerprint_ledger.dart';
import 'media_file_views.dart';
import 'media_grant_ledger.dart';
import 'media_pool.dart';
import 'panel_view_memory.dart';
import 'playback_rig.dart';
import 'project_file.dart';
import 'rail_view.dart' show StandingLaw;
import 'timeline_zoom_memory.dart';
import 'visibility_solo.dart';
import 'render_caches.dart';
import 'active_cut_controllers.dart';
import 'session_roles.dart';
import 'live_stroke_landing.dart';

/// Who a save tells what it is doing: how far it is, and which
/// [SaveStretch] it is in — the two lines of its window, handed down every
/// road together (F-494) —, which spans of which file it wrote in place,
/// for a working copy's hand-back (PICK-7), and which cels it went without
/// ([_GoneWithout]).
typedef _SaveTold = ({
  void Function(double)? onProgress,
  void Function(SaveStretch stretch)? onStretch,
  void Function(String path, AnicelWrittenSpans wrote)? onWrote,
  CelLeftOut? onLeftOut,
});

/// What a road of a save says of it besides the path it writes: the file the
/// project is named after, whether the session may be bound to what is
/// written — and so leave behind what its file holds
/// ([ProjectFileDoor._keepWhatItLeavesBehind]) — and who the UI said to
/// tell.
typedef _SaveAs = ({String namedAfter, bool bindsHere, _SaveTold told});

/// What a write takes besides its path: THE PROJECT IT IS WRITING, the
/// media the archive stores, the conforms beside them, the fonts registered
/// with it, what becomes of the cels that would not read ([_GoneWithout]),
/// and who the UI said to tell. Made by [ProjectFileDoor._carryFor], the only
/// place that reads either, and handed whole, so the four roads cannot
/// disagree about what a save is.
typedef _SaveCarry = ({
  Project project,
  Map<MediaCarry, MediaByteSource> mediaToStore,
  ProjectConforms conforms,
  ProjectFontsToStore fonts,
  _GoneWithout without,
  _SaveTold told,
});

/// A write that landed: what it took, and the cels it could not.
typedef _Saved = ({Map<BrushFrameKey, CelKeptIn> lost, _SaveCarry carry});

/// What one write does of the cels whose pictures would not read: stops at
/// the first where nobody hears of them, goes on without them and says each
/// where somebody does — and which edits the file it made then holds.
final class _GoneWithout {
  _GoneWithout(this._heard);

  final CelLeftOut? _heard;
  bool _any = false;

  /// What the save is handed ([AnicelFileService.save]'s `onLeftOut`).
  CelLeftOut? get onLeftOut => switch (_heard) {
    final heard? => (miss) {
      _any = true;
      heard(miss);
    },
    null => null,
  };

  /// The edits the file holds, asked once it is written with [settled] of
  /// them landed ([ProjectFileDoor._settleWorkInFlight]): one short where
  /// the write went without a cel. A picture of the project is in no file
  /// then, so the close still asks, and the next save — the clock's too —
  /// tries it again.
  int asOf(int settled) => _any ? settled - 1 : settled;
}

/// What [ProjectFileDoor.writeArchiveCopy] wrote, and everything
/// [ProjectFileDoor.adoptPlacedArchive] needs to make that archive the
/// project: the media entry names it stored, the font entry names it holds,
/// and the edit count it is clean as of ([ProjectFile.bindToSavedFile]).
typedef StagedArchive = ({
  Set<String> mediaInFile,
  Set<String> fontsInFile,
  int cleanAsOf,
});

/// Saves the session into a `.anicel` and opens one back.
/// Who asked for a save — the ONE thing the two entrances disagree about.
///
/// 🚨★★★**IT EXISTS SO THAT NOBODY HAS TO INFER IT.** The distinction was
/// already there and already load-bearing (a manual save puts a window in
/// front of itself, the tick does not), but it was readable only as 「is
/// `onProgress` non-null」 — a flag that means 「somebody wants a progress
/// bar」 being asked a second question it never agreed to answer. Naming it
/// costs one required parameter and makes a new call site state its case
/// instead of inheriting whichever answer the last author happened to get.
enum SaveAsked {
  /// A person pressed Save (the menu, the shortcut, the unsaved-work
  /// prompt). They are waiting, and whatever the pen is holding is part of
  /// what they asked to keep.
  byAPerson,

  /// The autosave clock came due. Nobody is watching, and the user may
  /// have a pen down — see [ProjectFileDoor._settleWorkInFlight].
  byTheClock,
}

class ProjectFileDoor {
  ProjectFileDoor({
    required ProjectFile file,
    required ProjectAccess project,
    required SelectionAccess selection,
    required ChangeSink changes,
    required TimelineAccess timeline,
    required ActiveCutControllers controllers,
    required RenderCaches renderCaches,
    required MediaStagingStore staging,
    required MediaGrantLedger grants,
    required MediaFingerprintLedger fingerprints,
    required AudioConformStore audioConformStore,
    required MediaPool mediaPool,
    required LiveStrokeLanding liveStrokeLanding,
    required VisibilitySolo solo,
    required FailedSaveCopies failedCopies,
    required StandingLaw keepStandingShown,
    required PlaybackRig playback,
    required TimelineZoomMemory timelineZoom,
    required PanelViewMemory panelViews,
    required ValueNotifier<LaneGraphsView> laneGraphs,
    required ValueNotifier<Set<LayerId>> bigRows,
    required ValueNotifier<Set<TimelineSection>> hiddenSections,
    required ValueNotifier<Set<TimelineSection>> pinnedSections,
    required ValueNotifier<bool> conteWordsShown,
    required MediaFileViews mediaFileViews,
  }) : _file = file,
       _playback = playback,
       _timelineZoom = timelineZoom,
       _panelViews = panelViews,
       _laneGraphs = laneGraphs,
       _bigRows = bigRows,
       _hiddenSections = hiddenSections,
       _pinnedSections = pinnedSections,
       _conteWordsShown = conteWordsShown,
       _mediaFileViews = mediaFileViews,
       _failedCopies = failedCopies,
       _project = project,
       _solo = solo,
       _selection = selection,
       _changes = changes,
       _timeline = timeline,
       _controllers = controllers,
       _renderCaches = renderCaches,
       _staging = staging,
       _grants = grants,
       _fingerprints = fingerprints,
       _audioConformStore = audioConformStore,
       _mediaPool = mediaPool,
       _liveStrokeLanding = liveStrokeLanding,
       _keepStandingShown = keepStandingShown;

  final ProjectFile _file;
  final ProjectAccess _project;

  /// Whose playback mode a save keeps and an open puts back
  /// ([ProjectResume.playbackMode]).
  final PlaybackRig _playback;

  /// Whose cuts' zooms a save keeps and an open puts back
  /// ([ProjectResume.timelineZoom]).
  final TimelineZoomMemory _timelineZoom;

  /// Whose conte zoom, panel scrolls and frames display a save keeps and an
  /// open puts back ([ProjectResume.conteZooms],
  /// [ProjectResume.frameAxisOffsets], [ProjectResume.rulerView]).
  final PanelViewMemory _panelViews;

  /// Whose header graphs and pinned lanes a save keeps and an open puts
  /// back ([ProjectResume.laneGraphs]) — the rail's (`RailView.laneGraphs`).
  final ValueNotifier<LaneGraphsView> _laneGraphs;

  /// Whose big rows a save keeps and an open puts back
  /// ([ProjectResume.bigRows], I-187) — the rail's (`RailView.bigRowIds`).
  final ValueNotifier<Set<LayerId>> _bigRows;

  /// Whose hidden SE and camera sections a save keeps and an open puts
  /// back ([ProjectResume.hiddenSections], H77) — the rail's
  /// (`RailView.hiddenSections`).
  final ValueNotifier<Set<TimelineSection>> _hiddenSections;

  /// Whose pinned sections a save keeps and an open puts back
  /// ([ProjectResume.pinnedSections], F-689) — the rail's
  /// (`RailView.pinnedSections`).
  final ValueNotifier<Set<TimelineSection>> _pinnedSections;

  /// Whose words row's show a save keeps and an open puts back
  /// ([ProjectResume.conteWordsHidden], I-219) — the rail's
  /// (`RailView.conteWordsShown`).
  final ValueNotifier<bool> _conteWordsShown;

  /// Whose files' pages and framings in the viewers a save keeps and an
  /// open puts back ([ProjectResume.mediaFileViews], F-382).
  final MediaFileViews _mediaFileViews;

  /// 🚨Here for ONE question — what the eyes said before the solo — asked
  /// in [_carryFor]. See the law there.
  final VisibilitySolo _solo;

  /// The standing law, asked once the opened cut has seated its row.
  final StandingLaw _keepStandingShown;

  final SelectionAccess _selection;
  final ChangeSink _changes;
  final TimelineAccess _timeline;
  final ActiveCutControllers _controllers;
  final RenderCaches _renderCaches;
  final MediaStagingStore _staging;
  final MediaGrantLedger _grants;
  final MediaFingerprintLedger _fingerprints;
  final AudioConformStore _audioConformStore;
  final LiveStrokeLanding _liveStrokeLanding;
  final MediaPool _mediaPool;

  /// Every failed copy this run holds — where [_writeFailedCopy] records
  /// one and a save the file took lets one go.
  final FailedSaveCopies _failedCopies;

  static const AnicelFileService _anicelFileService = AnicelFileService();

  /// The rows a delete emptied in the file this session was born for, until
  /// the person says what becomes of their pictures.
  late final EmptiedRows emptiedRows = EmptiedRows(
    project: _project,
    store: () => _renderCaches.brushFrameStore,
    told: () => _renderCaches.cacheInvalidationHub,
  );

  /// The cel stores an archive holds beside the drawings': every sheet's
  /// ink ([RenderCaches.sheetInkStores]).
  List<BrushFrameStore> get _auxCelStores => _renderCaches.sheetInkStores;

  /// Cels the last save could not write because the file their only copy
  /// lived in had been deleted.
  ///
  /// 🚨★★★**EMPTY IS THE ONLY ANSWER ANYBODY EXPECTED** until 유저 hit it
  /// on an iPad (2026-08-30): open a project, delete the file in the Files
  /// app, draw a stroke, press Save. A save turns every cel into a file ref
  /// and drops its cold blob as「redundant with the file」, so once that
  /// file is gone the untouched cels have their bytes nowhere — and the
  /// save used to come apart with a raw `PathNotFoundException` carrying a
  /// path.
  ///
  /// It now writes everything it can still reach and says what it could
  /// not. ⛔The UI has to SHOW this: a save that quietly wrote fewer cels
  /// than it holds is the shape this repo refuses for media, and a cel is
  /// the picture itself.
  Map<BrushFrameKey, CelKeptIn> celsLostToAMissingFile = const {};

  /// Saves the project + every drawn frame into ONE .anicel file (atomic
  /// temp-then-rename write; media stays external with relative paths
  /// recorded for Drive portability).
  ///
  /// 🚨★★★**THE ONE WRITER, AND THE AUTOSAVE TICK IS NOW ONE OF ITS
  /// CALLERS** (유저 2026-09-07). There is no second path that writes the
  /// user's work to disk any more — the tick calls this, minus the window.
  ///
  /// [onProgress] is called with 0..1 as the write proceeds, for the window
  /// a manual save puts in front of itself. Omitted by the autosave tick,
  /// which nobody is watching.
  /// **EVERYTHING IN FLIGHT LANDS HERE, AND THIS IS THE ONLY PLACE THAT
  /// LIST EXISTS.** The first statement of every writer.
  ///
  /// 🚨★★★**BEFORE THE STORE SNAPSHOTS, AND THAT ORDER IS THE POINT.** The
  /// snapshot records each cel's edit tick, and
  /// `BrushFrameStore.adoptSavedFile` refuses to mark clean anything whose
  /// tick moved past it — so work that lands one line later is correctly
  /// kept dirty for the NEXT save, and correctly missing from the file the
  /// user just asked for. Landing it first is what puts it in this one.
  ///
  /// ⛔**IT IS ONE VERB BECAUSE IT WAS ONE LAW WRITTEN TWICE.** The text
  /// bake flush stood at the head of both writers, and the pen landing was
  /// about to stand beside it in both — four call sites for 「settle what
  /// is in flight」, and the fifth kind of in-flight work would have had to
  /// find all four. It finds this instead.
  ///
  /// **The pen** — 유저 2026-09-10: 「그냥 스트로크 커밋시키고 저장로직
  /// 발동시키면 되는거아닌가?」. Press Ctrl+S with the pen down and the
  /// stroke used to reach the cel after the snapshot, so the file the user
  /// asked for did not have the line they were drawing when they asked.
  ///
  /// ⛔**ONLY WHEN A PERSON ASKED.** The autosave tick runs with no window
  /// and nobody watching, so the user may be mid-stroke when it fires;
  /// ending their stroke under their hand would split one line into two,
  /// with two undo entries. [AutosaveClock] already answers that case the
  /// right way — it HOLDS the fire until the pen lifts — and the residual
  /// race (a stroke that starts after the fire) costs nothing, because a
  /// save is clean only as of the edits it captured before reading the
  /// project ([ProjectFile.bindToSavedFile]'s `cleanAsOf`): the stroke stays
  /// unsaved, for the next save and for the close. 🪦Until F-128 this
  /// sentence was false — the save cleared the mark at its end, stroke or
  /// no stroke.
  ///
  /// ⚠️[SaveAsked] is required rather than derived so a new caller has to
  /// answer the question. ⛔It must never be read off `onProgress`, which
  /// happens to be non-null for exactly the manual saves today: that would
  /// be one flag answering two questions, and the day a tick wanted
  /// progress the pen would start landing under it.
  ///
  /// ⚠️The pen goes FIRST and synchronously. Its landing is the pointer-up
  /// path's own four-step sequence, which finishes inside one event;
  /// putting an await in front of it would reopen the window this closes.
  /// What is waited for is what the hand let go of and the engine still
  /// works out ([LiveStrokeLanding.landAll]).
  ///
  /// Returns the edit count the save is clean as of — counted once what was
  /// in flight has landed and before anything reads the project. Counted
  /// HERE and nowhere else, so a writer that settles cannot forget to count
  /// ([ProjectFile.bindToSavedFile]).
  Future<int> _settleWorkInFlight(SaveAsked asked) async {
    if (asked == SaveAsked.byAPerson) {
      await _liveStrokeLanding.landAll();
    }
    return _file.editCount;
  }

  /// THE save — every button, the clock and the close prompt come here.
  ///
  /// Throws a [SaveFailure] when [filePath] would not take it: why, and the
  /// FAILED COPY the work went to instead ([_saveSomewhere]).
  ///
  /// 🚨Throws [CelUnreadableNow] of the first cel whose picture would not
  /// read, nothing written: no file refused, and a failed copy would meet
  /// the same cel. Made with an ear for them ([onLeftOut]) the rest is
  /// saved, and the project stays UNSAVED — a picture of it is in no file
  /// ([_GoneWithout.asOf]). ↩️It was a [SaveFailure] that blamed the file,
  /// and one such cel kept every other from being saved (card
  /// a-cel-pasted-into-another-project-loses-its-picture-once-its-source-
  /// closes, -Q1 유저 2026-12-23: 「창으로 묻는다(내보내기와 같은 창)」).
  Future<void> saveProjectToFile(
    String filePath, {
    required SaveAsked asked,
    CelLeftOut? onLeftOut,
    void Function(double)? onProgress,
    void Function(SaveStretch stretch)? onStretch,
  }) async {
    if (asked == SaveAsked.byTheClock && _file.failedCopyIsCurrent) {
      // The failed copy already holds every edit: nothing to write, and no
      // point asking a file that refused this session again on a timer.
      return;
    }
    _refuseAFileOpenElsewhere(filePath);
    // Raised for the WHOLE save, so a tick that comes due inside one stands
    // down instead of starting a SECOND write of the same file — an
    // incremental append reads the tail it is about to extend, and two of
    // them interleaving is a torn archive rather than a lost edit. And a
    // press that comes while a save runs WAITS for it: the tick is not the
    // only writer ([ProjectFile.beginSaveWhenSettled]).
    await _file.beginSaveWhenSettled();
    // The breadcrumb a silent kill cannot erase. A save is the work this
    // app is most likely to die inside — and when iOS kills for memory
    // there is no exception, no crash report, and nothing in App Store
    // Connect (실기 08-27: three kills, an iPad that survived the same
    // press, and not one line of evidence anywhere). An entry with no END
    // at the next launch is the only thing that says otherwise.
    await MemoryBlackBox.during('save', () async {
      try {
        await _saveAndHandBack(
          filePath,
          asked: asked,
          onProgress: onProgress,
          onStretch: onStretch,
          onLeftOut: onLeftOut,
        );
      } finally {
        _file.endSave();
      }
    });
  }

  /// A working copy's save is half the save: the document behind it takes
  /// the other half — what this save wrote of the copy, or the whole copy.
  Future<void> _saveAndHandBack(
    String filePath, {
    required SaveAsked asked,
    required void Function(double)? onProgress,
    required void Function(SaveStretch stretch)? onStretch,
    required CelLeftOut? onLeftOut,
  }) async {
    final handBack = await ProviderDocuments.handBackOf(filePath);
    AnicelWrittenSpans? wrote;
    await _saveSomewhere(
      filePath,
      asked: asked,
      told: (
        onLeftOut: onLeftOut,
        onProgress: handBack == null || onProgress == null
            ? onProgress
            : (done) => onProgress(done / 2),
        onStretch: onStretch,
        onWrote: handBack == null
            ? null
            : (path, spans) {
                if (namesTheSameFile(path, filePath)) {
                  wrote = spans;
                }
              },
      ),
    );
    if (handBack != null) {
      await _handBackToItsDocument(handBack, wrote, (
        onProgress: onProgress == null
            ? null
            : (done) => onProgress(0.5 + done / 2),
        onStretch: onStretch,
        onWrote: null,
        onLeftOut: null,
      ));
    }
  }

  /// 🚨★★★**A PROJECT FROM A PROVIDER DOCUMENT IS SAVED WHEN THE DOCUMENT
  /// HAS IT** (PICK-7, 유저 2026-09-27: 「저장은 통째로 다시 쓴다」). The
  /// save before this wrote the working copy — incrementally, like any
  /// local file — and this hands it back to the document it was opened
  /// from ([DocumentHandBack.publish]): the spans the save [wrote] in
  /// place, when it says, or the whole file (「통째로 다시쓸수밖에
  /// 없는건가? 증분저장못하고」).
  ///
  /// A provider that will not take it leaves the work in the working copy,
  /// in this run's room, and the session UNSAVED: the document does not
  /// hold these edits, so the close still asks and the next save — the
  /// clock's too — tries again. It is said the way any refused save is
  /// said: why, and where the work is. The working copy IS the failed copy
  /// here — the one place these edits are, gone when the run is — so it is
  /// offered for backup, and a hand-back that lands withdraws the offer.
  /// ⛔It is never retired the way a failed copy is: the session reads from
  /// it.
  Future<void> _handBackToItsDocument(
    DocumentHandBack handBack,
    AnicelWrittenSpans? wrote,
    _SaveTold told,
  ) async {
    if (_file.failedCopy != null) {
      // The save went to a failed copy, not here: nothing new to hand on.
      return;
    }
    final workingCopy = handBack.workingCopy;
    told.onStretch?.call(SaveStretch.handingBack);
    try {
      await handBack.publish(wrote: wrote, onProgress: told.onProgress);
    } on Object catch (error) {
      _file.markDirty();
      _failedCopies.record(workingCopy, workingCopy);
      throw SaveFailure(
        cause: SaveFailureCause.replaceRefused,
        error: error,
        failedCopy: workingCopy,
      );
    }
    _failedCopies.forget(workingCopy);
  }

  /// Throws before anything is written when [filePath] is another open
  /// project's file — see [ProjectFile.isOpenElsewhere]. The Save As window
  /// asks first and says so in words; this is the wall behind it, for
  /// every save that did not come through that window.
  void _refuseAFileOpenElsewhere(String filePath) {
    if (_file.isOpenElsewhere(filePath)) {
      throw FileOpenInAnotherProject(filePath);
    }
  }

  /// 🚨★★★**A SAVE THE FILE REFUSES STILL LANDS — IN THE FAILED COPY.**
  ///
  /// 🗣️유저 2026-09-23 (whole-write-temp-beside-the-file): Q1 「지금대로 +
  /// 실패 시 앱 룸으로 옮겨 보관」, Q2 「이번 실행 동안만 — 앱을 닫으면
  /// 사라진다」, and then 「실패하면 앱컨테이너에 같은파일로 계속
  /// 증분저장? … 해당파일 지정해서 백업할수있게 … 이 실패본은 프로그램 닫으면
  /// 사라진다고 안내」.
  ///
  /// So when [filePath] will not take the save, the work goes to ONE file in
  /// this run's room — the failed copy — and every later save it will not
  /// take appends to that same file ([ProjectFile.failedCopy]). The clock
  /// stops asking the file and keeps the failed copy current; a person's
  /// save asks the file first, every time, and the first one it takes lets
  /// the failed copy go. What the refused save wrote beside the file goes
  /// only once the work is safe in the failed copy — never before.
  ///
  /// ⚠️The clock not asking the file again is this code's call, not the
  /// user's: a file that refused is asked by the next person's save, and
  /// the notice says so. Asking it on every tick would write the whole
  /// project beside a file that is still refusing, every few minutes.
  Future<void> _saveSomewhere(
    String filePath, {
    required SaveAsked asked,
    required _SaveTold told,
  }) async {
    final failedCopy = _file.failedCopy;
    if (failedCopy != null && asked == SaveAsked.byTheClock) {
      try {
        await _writeFailedCopy(failedCopy, filePath, told: told);
      } on CelUnreadableNow {
        rethrow;
      } on Object catch (error) {
        throw SaveFailure(
          cause: saveFailureCauseOf(error, projectPath: failedCopy),
          error: error,
          failedCopy: failedCopy,
          copyError: error,
        );
      }
      return;
    }
    // Every complete archive this save writes and cannot land — beside the
    // file, or in the room on the way to a coordinated replace.
    final leftBehind = <String>[];
    try {
      await _writeProjectToFile(
        filePath,
        asked: asked,
        told: told,
        leftBehind: leftBehind,
      );
    } on CelUnreadableNow {
      rethrow;
    } on Object catch (error) {
      if (error is SaveNotSwappedIn) {
        leftBehind.add(error.archive);
      }
      throw await _keptInTheFailedCopy(error, filePath, told, leftBehind);
    }
    if (failedCopy != null) {
      // The file took this save: the failed copy is superseded, and goes
      // the moment no ref reads from it.
      _failedCopies.forget(failedCopy);
      AnicelFileService.retireWhenUnread(failedCopy, _stores);
    }
  }

  /// [error] kept [filePath] from taking a save; the work goes to this
  /// session's failed copy, and the answer is what the person is told.
  /// What the refused save wrote — [leftBehind] — goes only once the work is
  /// safe there, on every road alike.
  Future<SaveFailure> _keptInTheFailedCopy(
    Object error,
    String filePath,
    _SaveTold told,
    List<String> leftBehind,
  ) async {
    final cause = saveFailureCauseOf(error, projectPath: filePath);
    // The failed copy asks the engine for the same bytes, and could only
    // say the same — with a file in the room to show for it.
    if (cause == SaveFailureCause.engineRead) {
      return SaveFailure(cause: cause, error: error);
    }
    final copy = _file.failedCopy ?? FailedSaveCopies.addressFor(filePath);
    try {
      await _writeFailedCopy(copy, filePath, told: told);
    } on CelUnreadableNow {
      rethrow;
    } on Object catch (copyError) {
      // Whatever the refused save wrote stays where it is: it may be the
      // only complete copy of this work left.
      return SaveFailure(cause: cause, error: error, copyError: copyError);
    }
    // Safe in the failed copy, so what the refused save wrote goes — out of
    // the user's folder (Q1), once nothing reads from it.
    for (final archive in leftBehind) {
      AnicelFileService.retireWhenUnread(archive, _stores);
    }
    return SaveFailure(cause: cause, error: error, failedCopy: copy);
  }

  /// The session's work, written into [copy] — appended when [copy]
  /// already holds its cels, whole the first time — and noted as this
  /// binding's failed copy of [projectPath].
  ///
  /// ⚠️Adopts: the cels read from [copy] afterwards, so the next save into
  /// it only appends. The binding does NOT move — the project file is still
  /// where the work belongs, and it is still unsaved there.
  Future<void> _writeFailedCopy(
    String copy,
    String projectPath, {
    required _SaveTold told,
  }) async {
    final settled = _file.editCount;
    final (:lost, :carry) = await _saveArchive(copy, (
      namedAfter: projectPath,
      bindsHere: false,
      told: told,
    ));
    celsLostToAMissingFile = lost;
    _file.keptInFailedCopy(copy, asOf: carry.without.asOf(settled));
    _failedCopies.record(copy, projectPath);
  }

  /// Copies the failed copy at [copy] to [destination] whole, with no save
  /// writing it meanwhile — brought up to date first when it is this
  /// session's own, since the clock may be minutes behind the pen.
  ///
  /// 🗣️유저 2026-09-23: 「해당파일 지정해서 백업할수있게」. The session is
  /// not moved to [destination]: a backup is a copy the person keeps, and
  /// the project file is still where this session's saves belong.
  ///
  /// Throws [CelUnreadableNow], and goes without the cels it says to
  /// [onLeftOut], as [saveProjectToFile] does.
  Future<void> backUpFailedCopy(
    String copy,
    String destination, {
    CelLeftOut? onLeftOut,
  }) async {
    await _file.beginSaveWhenSettled();
    try {
      // The project it belongs to from the list, not the binding: a
      // project whose very first save was refused has no path bound.
      final projectPath = _failedCopies.projectOf(copy);
      if (copy == _file.failedCopy &&
          !_file.failedCopyIsCurrent &&
          projectPath != null) {
        await _settleWorkInFlight(SaveAsked.byAPerson);
        await _writeFailedCopy(
          copy,
          projectPath,
          told: (
            onProgress: null,
            onStretch: null,
            onWrote: null,
            onLeftOut: onLeftOut,
          ),
        );
      }
      await FailedSaveCopies.copyWhole(copy, destination);
    } finally {
      _file.endSave();
    }
  }

  /// Every store a cel ref can live in.
  List<BrushFrameStore> get _stores => _renderCaches.celStores;

  /// How many tiles a save of this session would write as the picture they
  /// landed on, their last strokes gone with a device
  /// ([EngineTileLedger.lostItsLanding]) — once what went with a device is
  /// read here as the save would read it
  /// ([EngineTileLedger.readHereWhatWentWithItsDevice]).
  ///
  /// 🗣️Q9 (유저 2026-12-01): 「프로젝트 파일은 두고 따로 남긴 뒤 알린다」 —
  /// what a restart after the screen went asks before it saves
  /// (`lost_screen_restart.dart`).
  int tilesItsSaveWouldLose() {
    EngineTileLedger.readHereWhatWentWithItsDevice();
    return _stores.fold(
      0,
      (lost, store) => lost + store.tilesThatLostTheirLanding(),
    );
  }

  /// Writes the CURRENT state to [path] as a complete, standalone archive
  /// and changes NOTHING about this session — no path adoption, no ref
  /// adoption, no dirty-flag movement. The Save As STAGING
  /// writer on scoped platforms: the file this produces is about to be
  /// MOVED by a document picker, so anything the session learned from it
  /// would name a path that stops existing moments later.
  ///
  /// It does REPORT what it could not carry, in [celsLostToAMissingFile] —
  /// the one thing the person must hear either way (F-72: a copy one cel
  /// short said nothing, and the previous save's answer stood in for it).
  /// And it hands the room what it leaves behind of the bound file
  /// ([_keepWhatItLeavesBehind]) — before the picker, which may place it
  /// over that very file.
  ///
  /// 🚨 Exists because of the 22-byte placeholder this replaces (실측
  /// iPhone+Drive, 08-26): a provider that refuses in-place writes made
  /// the post-placement save fail, and what the picker had placed was the
  /// EMPTY placeholder — an unopenable husk where the user meant to put
  /// their project. A complete archive staged up front costs the same
  /// move and can never strand a husk.
  /// Returns what [adoptPlacedArchive] needs if this copy becomes the
  /// project: the media entry names it was written with, and the edit count
  /// it is clean as of.
  ///
  /// Throws [CelUnreadableNow], and goes without the cels it says to
  /// [onLeftOut], as [saveProjectToFile] does.
  Future<StagedArchive> writeArchiveCopy(
    String path, {
    required SaveAsked asked,
    CelLeftOut? onLeftOut,
    void Function(double)? onProgress,
    void Function(SaveStretch stretch)? onStretch,
  }) async {
    final settled = await _settleWorkInFlight(asked);
    final (:lost, :carry) = await _saveArchive(path, (
      namedAfter: path,
      bindsHere: true,
      told: (
        onProgress: onProgress,
        onStretch: onStretch,
        onWrote: null,
        onLeftOut: onLeftOut,
      ),
    ), adoptRefs: false);
    celsLostToAMissingFile = lost;
    return (
      mediaInFile: {...mediaEntryNamesFor(carry.mediaToStore).values},
      fontsInFile: _fontsHeldAfter(carry),
      cleanAsOf: carry.without.asOf(settled),
    );
  }

  /// The font entries the file a save handed [carry] wrote holds
  /// ([ProjectFile.fontsInFile]).
  Set<String> _fontsHeldAfter(_SaveCarry carry) =>
      fontEntriesHeldAfter(carry.fonts, before: _file.fontsInFile);

  /// The archive at [placedPath] IS this project now — no second write.
  ///
  /// iOS has no save panel: the export picker MOVES a file the app wrote
  /// and reports where it landed, so by the time Save As knows the
  /// destination, [writeArchiveCopy]'s bytes are already sitting there and
  /// the picker's modality means nothing could have edited them since.
  ///
  /// 🚨Saving AGAIN over that path was the old shape and it is not merely
  /// wasteful. A destination the picker moved a file INTO is not one the
  /// app may keep writing to: Save As died with 「the location refused
  /// both a direct write and a coordinated replace」 on a path it had just
  /// successfully filled (실기 08-27, iPhone). Adoption cannot be refused,
  /// because there is nothing left to write.
  ///
  /// ⚠️Cel refs are NOT repointed into the placed file. [writeArchiveCopy]
  /// writes with `adoptRefs: false` precisely because a file about to be
  /// MOVED cannot back a ref, and the destination may be somewhere the app
  /// cannot read back on demand either. The pixels stay where they were —
  /// in RAM — which is what a never-saved session was already doing.
  void adoptPlacedArchive(
    String placedPath, {
    required StagedArchive staged,
  }) {
    _refuseAFileOpenElsewhere(placedPath);
    final left = _file.path;
    _file.bindToSavedFile(
      placedPath,
      mediaInFile: staged.mediaInFile,
      fontsInFile: staged.fontsInFile,
      cleanAsOf: staged.cleanAsOf,
    );
    _letGoOfTheFileItLeft(left, placedPath);
    _changes.notifyChanged();
  }

  /// The provider-refusal fallback: a complete archive written into THIS
  /// RUN'S 이사대기 room, then swapped over [filePath] by the platform's
  /// file coordinator.
  ///
  /// 🚨**THE ROOM IS THE LIFETIME THIS NEEDS.** The refs the staging save
  /// adopts are valid only while the staging file is there, and a session
  /// holds them until it ends — which is exactly when the room goes. It
  /// used to be written into the Recovery folder and left for that
  /// folder's 30-day sweep, which outlived the need by a month and, once
  /// the snapshots were deleted, named a folder nothing else wrote to.
  ///
  /// The staging save ADOPTS normally. After a
  /// successful replace the copy at [filePath] is byte-identical, so the
  /// same offsets hold there and every ref is repointed, its cel as unsaved
  /// as it was (`replaceProjectFileCoordinated`).
  ///
  /// A replace that also fails rethrows the file-system refusal: the
  /// notice names the real problem, and Q-drive-resave owns what the app
  /// should offer instead.
  ///
  /// Answers what the staging save could not carry, as the direct save
  /// does — this path used to drop the answer (F-72).
  Future<_Saved> _saveViaCoordinatedReplace(
    String filePath,
    _SaveAs asked,
  ) async {
    final stagingDirectory = Directory(SessionScratch.stagedFolder())
      ..createSync(recursive: true);
    final staging =
        '${stagingDirectory.path.replaceAll('\\', '/')}'
        '/replace.tmp-${DateTime.now().microsecondsSinceEpoch}';
    final saved = await _saveArchive(staging, asked);
    await _swapIn(from: staging, to: filePath);
    return saved;
  }

  /// Every save where the platform has a file coordinator: the ordinary
  /// save — an append in place, or a whole archive — with the coordinator
  /// told what happened. An append is followed by a coordinated touch; a
  /// whole write is left BESIDE the file by the service and swapped in
  /// through the coordinator (`.forReplacing`, a move on the same volume —
  /// what a plain rename cost), then the refs are repointed.
  ///
  /// A location that refuses even the temp beside the file (a file-scoped
  /// grant reaches the item and nothing next to it) throws out of the
  /// service, and the staging road takes over — the same swap, from this
  /// run's own room.
  Future<_Saved> _saveCoordinated(
    String filePath,
    _SaveAs asked, {
    required bool rewriteWhole,
  }) async {
    String? leftBeside;
    final _Saved saved;
    try {
      saved = await _saveArchive(
        filePath,
        asked,
        rewriteWhole: rewriteWhole,
        onFullWriteLeftAt: (tempPath) => leftBeside = tempPath,
      );
    } on FileSystemException {
      return _saveViaCoordinatedReplace(filePath, asked);
    }
    final temp = leftBeside;
    if (temp == null) {
      // Appended in place: the item's content changed — said through the
      // coordinator, the one voice a provider hears. Best-effort by nature:
      // the append has landed whatever the answer, and there is nothing
      // else to do with a refusal but carry on.
      await FolderPicker.touchFileCoordinated(filePath);
      return saved;
    }
    await _swapIn(from: temp, to: filePath);
    return saved;
  }

  /// 🚨★★★**THE FILE NEVER SEES A VIEW STATE.** What this save is writing,
  /// decided ONCE — and the only place the door reads the project for a
  /// write at all, so no road can reach past it.
  ///
  /// 🗣️유저 2026-09-18 (F-153): 「활성레이어 솔로는 **저장시 저장안되도록**.
  /// 지금 솔로 on한상태로 저장하고 열면 **적용된채로 모드는 off**되있는
  /// 상태」 — answered on `solo-and-the-saved-file` with 「**저장이 솔로
  /// 이전의 눈을 기록한다**」.
  ///
  /// The solo really does flip the rows' eyes — 유저's own rule (「REAL eye
  /// flips」, 2026-08-29) — so a save cannot just decline to look at them.
  /// It asks the thing that already knows what they were:
  /// [VisibilitySolo.projectAsSaved], which is the project itself when no
  /// solo is up.
  ///
  /// ⛔ONE place it is read, not one per road. The media sources are resolved
  /// from the SAME project, and [_saveArchive] writes it — three roads
  /// answered「which project」 for themselves before this, and each was a
  /// place that could have kept the solo's eyes.
  ///
  /// 🚨★★★**A WORKER FINDS WHAT IT CARRIES, AND THE PROJECT IS READ AFTER**
  /// (card a-save-asks-the-drive-on-the-screens-thread-as-it-begins,
  /// 2026-12-25): where the bytes are is the disk's to say, and a drive may
  /// take seconds over it — with the app going on meanwhile. The cels are
  /// taken as [_saveArchive] calls the write, so the project is read in that
  /// same turn, after everything waited for: read before, a cel moved in
  /// between was in the file by neither name — its old one with no picture,
  /// its picture shown by nobody. So what was found is asked for again if
  /// the project carries something else by then, and kept if it does not.
  ///
  /// The media is resolved against the CURRENT project path, before it
  /// moves. On a save-as that makes each source point into the file being
  /// left behind, and the writer streams from there into the new one —
  /// which is how a copy carries its media without a copy step of its own.
  ///
  /// ⚠️Call it AFTER `_settleWorkInFlight`: what is still in flight is not
  /// in the project yet.
  ///
  /// The project goes in named as [_SaveAs.namedAfter] — the file it is the
  /// project of (유저 10-09: 「애초에 프로젝트이름=파일이름아닌가? 애니셀이든
  /// 뭐든」): the name it holds is its file's from the write on, and the
  /// session takes the same once bound ([ProjectFile.bindToSavedFile]).
  /// ↩️Named only by the binding, after the write, the file held the name
  /// it was saved FROM — and a Save As back onto the first file rewrote it
  /// with another name, moving every entry behind it.
  Future<_SaveCarry> _carryFor(String filePath, _SaveAs saving) async {
    while (true) {
      final asked = _file.asksToCarry(_solo.projectAsSaved);
      final (:media, :conforms, :fonts, :leftBehind) =
          await ProjectFile.carriesToStore(asked);
      final told = saving.bindsHere
          ? await _keepWhatItLeavesBehind(leftBehind, saving.told)
          : saving.told;
      // What the write waits for before it takes the cels
      // ([AnicelFileService.save]'s own gate), waited for before the
      // project is read.
      var comingOut = BrushFrameStore.comingOutOf(filePath);
      while (comingOut != null) {
        await comingOut;
        comingOut = BrushFrameStore.comingOutOf(filePath);
      }
      final saved = _solo.projectAsSaved;
      if (!asksForTheSame(asked, _file.asksToCarry(saved))) {
        continue;
      }
      final name = projectDisplayName(saving.namedAfter);
      return (
        project: saved.name == name ? saved : saved.copyWith(name: name),
        mediaToStore: media,
        conforms: conforms,
        fonts: fonts,
        without: _GoneWithout(told.onLeftOut),
        told: told,
      );
    }
  }

  /// Every entry of the bound file a save does not carry forward — [left] —
  /// into this run's room ([MediaStagingStore.keepLeftBehind]): answers who
  /// the write is to tell, its bar running through that copy first.
  ///
  /// 🚨★★★**A SAVE THAT TAKES A CARRY OUT OF THE FILE HANDS ITS BYTES TO THE
  /// ROOM FIRST** (유저 2026-09-25 「이번 실행의 앱 룸으로 옮겨 둔다」, board
  /// `undo-after-save-reads-the-original`): an undo can bring the carry
  /// back, and the file will not hold it. 🪦Its undo read the original —
  /// the edited file, or nothing.
  ///
  /// ⚠️BEFORE the write, on both roads that can bind the session somewhere
  /// new ([_SaveAs.bindsHere]) — [_writeProjectToFile] and
  /// [writeArchiveCopy]: a save onto the
  /// bound file moves and overwrites those bytes, and a picker placing a
  /// Save As can put its copy over the very file they lie in. A failed copy
  /// ([_writeFailedCopy]) moves no binding, so it leaves nothing behind.
  ///
  /// The bar is shared by bytes, as the write shares it within an entry:
  /// the copy is its part of the file it reads from, and the write runs the
  /// rest.
  ///
  /// 🚨AND A FONT A PERSON TOOK OUT OF THE PROJECT leaves its file by the
  /// same law, into the same room, under its own name (R9-rest): taking one
  /// out is a step of history, and on a machine that was never brought the
  /// font the file was the only place its bytes were (`fontsLeftBehind`).
  Future<_SaveTold> _keepWhatItLeavesBehind(
    List<MediaLeftBehind> left,
    _SaveTold told,
  ) async {
    final boundFile = _file.path;
    if (boundFile == null || left.isEmpty) {
      return told;
    }
    final copying = left.fold(0, (sum, entry) => sum + entry.length);
    final whole = await onAWorker(_lengthOf(boundFile));
    final share = copying / (whole > copying ? whole : copying);
    final (:onProgress, :onStretch, :onWrote, :onLeftOut) = told;
    onStretch?.call(SaveStretch.keepingLeftBehind);
    await _staging.keepLeftBehind(
      boundFile,
      left,
      onProgress: onProgress == null
          ? null
          : (done) => onProgress(done * share),
    );
    return (
      onProgress: onProgress == null
          ? null
          : (done) => onProgress(share + (1 - share) * done),
      onStretch: onStretch,
      onWrote: onWrote,
      onLeftOut: onLeftOut,
    );
  }

  static int Function() _lengthOf(String path) =>
      () => File(path).lengthSync();

  /// THE save call, once. Four sites used to build it — the direct save,
  /// the staging road, the coordinated road and the door's own writer —
  /// and the clone gate counted the fourth (2026-09-13). What differs per
  /// road is the path, whether a Save As forces a whole write, whether the
  /// caller takes the swap, and whether the session adopts what was
  /// written; everything else is this session's.
  ///
  /// The Save As staging copy was a fifth, still spelling the call for
  /// itself to say `adoptRefs: false`. It goes through here now (F-123,
  /// 2026-09-15): a field the session adds to every save would otherwise
  /// have had to be remembered there as well.
  Future<_Saved> _saveArchive(
    String filePath,
    _SaveAs saving, {
    bool rewriteWhole = false,
    bool adoptRefs = true,
    void Function(String tempPath)? onFullWriteLeftAt,
  }) async {
    // ⛔Nothing waited for between the two: the project is of the turn the
    // write takes the cels in ([_carryFor]).
    final carry = await _carryFor(filePath, saving);
    final lost = await _warmingStandsDownWhilePressing(
      carry.told.onStretch,
      (onStretch) => _anicelFileService.save(
        project: carry.project,
        brushFrameStore: _renderCaches.brushFrameStore,
        auxCelStores: _auxCelStores,
        filePath: filePath,
        mediaToStore: carry.mediaToStore,
        conforms: carry.conforms,
        fonts: carry.fonts,
        sessionFields: AnicelSessionFields(
          grants: _grants.grantsToStore(),
          mediaCrcs: _fingerprints.crcsToStore(),
          resume: _whereTheWorkStands().toJson(),
        ),
        onProgress: carry.told.onProgress,
        onStretch: onStretch,
        onWrote: switch (carry.told.onWrote) {
          final heard? => (wrote) => heard(filePath, wrote),
          null => null,
        },
        heldEntries: _file.heldArchiveEntries,
        conformsInUse: _audioConformStore,
        onLeftOut: carry.without.onLeftOut,
        lastSavedIn: _file.path,
        adoptRefs: adoptRefs,
        rewriteWhole: rewriteWhole,
        onFullWriteLeftAt: onFullWriteLeftAt,
        beforeReplacing: () => _file.readersLetGoOf(filePath),
      ),
    );
    return (lost: lost, carry: carry);
  }

  /// [save], its stretches told to [heard] — and playback's warming
  /// standing down while it presses the cels it takes from RAM, from
  /// [SaveStretch.pressing] till the stretch after it or the save's end
  /// (`PlaybackPrerenderScheduler.beginEngineRead`: each picture warming
  /// hands the GPU meanwhile is one the next batch read waits behind).
  ///
  /// ⚠️Every save is told its stretches here, a clock's that no one
  /// watches too: the service names [SaveStretch.pressing] only to a save
  /// that listens.
  Future<T> _warmingStandsDownWhilePressing<T>(
    void Function(SaveStretch stretch)? heard,
    Future<T> Function(void Function(SaveStretch stretch) onStretch) save,
  ) async {
    final warming = _playback.prerenderScheduler;
    var pressing = false;
    void onStretch(SaveStretch stretch) {
      if ((stretch == SaveStretch.pressing) != pressing) {
        pressing = !pressing;
        if (pressing) {
          warming.beginEngineRead();
        } else {
          warming.endEngineRead();
        }
      }
      heard?.call(stretch);
    }

    try {
      return await save(onStretch);
    } finally {
      if (pressing) {
        warming.endEngineRead();
      }
    }
  }

  /// What the tools are holding — read at each save and put back on open by
  /// whoever holds them: the shell's tool notifier and the workspace's
  /// preset library, neither of which the door can reach. Null until the
  /// workspace installs it; a session with no workspace carries no tools.
  ///
  /// 🚨A file opens into a session NO WINDOW SHOWS YET (I-7: it is read
  /// before its tab is added, so a read that fails leaves the tabs alone),
  /// and the workspace installs this when the tab comes on screen. So what
  /// the file saved waits here and is put back THEN — once: a tab brought
  /// forward again later is not an open.
  ToolChoiceBridge? get toolChoice => _toolChoice;
  set toolChoice(ToolChoiceBridge? bridge) {
    _toolChoice = bridge;
    final waiting = _toolsToResume;
    if (bridge != null && waiting != null) {
      _toolsToResume = null;
      bridge.resume(waiting);
    }
  }

  ToolChoiceBridge? _toolChoice;

  /// What an open read while no bridge was installed ([toolChoice]).
  Map<String, Object?>? _toolsToResume;

  void _resumeTools(Map<String, Object?> tools) {
    final bridge = _toolChoice;
    if (bridge == null) {
      _toolsToResume = tools;
      return;
    }
    bridge.resume(tools);
  }

  /// Where the work stands right now, as every save writes it beside the
  /// project (F-123) — read as the save is made, so the file holds the place
  /// the person pressed Save from.
  ProjectResume _whereTheWorkStands() => ProjectResume(
    cutId: _timeline.editingSession.activeCutId,
    layerId: _selection.activeLayerId,
    frameIndex: _selection.currentFrameIndex,
    tools: toolChoice?.read() ?? const {},
    playbackMode: _playback.playbackMode,
    timelineZoom: _timelineZoom.byCut,
    conteZooms: _panelViews.conteZooms,
    frameAxisOffsets: _panelViews.frameAxisOffsets.awayFromRest,
    layerAxisOffsets: _panelViews.layerAxisOffsets.awayFromRest,
    rulerView: _panelViews.rulerView.value,
    laneGraphs: _laneGraphs.value,
    bigRows: _bigRows.value,
    hiddenSections: _hiddenSections.value,
    pinnedSections: _pinnedSections.value,
    conteWordsHidden: !_conteWordsShown.value,
    mediaFileViews: _mediaFileViews.views,
  );

  /// [from] swapped in as [to] through the coordinator — after the readers
  /// holding [to] open have let go of it, as on the direct road
  /// ([ProjectFile.readersLetGoOf]): a replace under a held descriptor
  /// leaves the reader on the file that is gone.
  Future<void> _swapIn({required String from, required String to}) async {
    await _file.readersLetGoOf(to);
    await replaceProjectFileCoordinated(
      from: from,
      to: to,
      stores: _stores,
      conformsInUse: _audioConformStore,
    );
  }

  Future<void> _writeProjectToFile(
    String filePath, {
    required SaveAsked asked,
    required List<String> leftBehind,
    required _SaveTold told,
  }) async {
    final settled = await _settleWorkInFlight(asked);
    // Captured BEFORE the save moves the project path — it is what tells a
    // Save As from an ordinary save, which decides `rewriteWhole` below.
    // 🪦The comment here said 「a Save As has to retire the sidecars of the
    // file it was saved FROM as well」; the retirement is gone and the
    // capture stayed, for the reason further down.
    final previousPath = _file.path;
    final saving = (namedAfter: filePath, bindsHere: true, told: told);
    // 🚨A Save As is「writing somewhere else」and nothing more subtle: the
    // target is not the file this session has been saving to. 유저
    // 2026-08-31 asked for it to be a full write every time — 「기존 파일에
    // 저장 덮어씌우기를 하더라도 고치기위해 풀저장」 — and the case that was
    // NOT already whole is exactly this one, an overwrite onto an older copy
    // of the same project.
    final saveAs =
        previousPath != null && !namesTheSameFile(previousPath, filePath);
    // 🎯ONE LAW FOR A GRANTED PATH: where the platform has a file
    // coordinator, every write ends in it — an append is followed by a
    // coordinated touch, a whole write is swapped in through a coordinated
    // `.forReplacing` move. A rename the provider happens to allow but is
    // never told about changes the file on disk and uploads nothing: the
    // iPad's saves「landed」and Drive's modified date never moved (M-1,
    // 2026-09-11). ⛔Not by what the path is:「provider item or not」was the
    // first draft and it was two rules for one write (유저 2026-09-13); a
    // local file pays nothing for coordination, so nothing is asked.
    _Saved saved;
    if (FolderPicker.hasFileCoordinator) {
      saved = await _saveCoordinated(filePath, saving, rewriteWhole: saveAs);
    } else {
      try {
        saved = await _saveArchive(filePath, saving, rewriteWhole: saveAs);
      } on FileSystemException catch (refusal) {
        // A scoped platform WITHOUT a coordinator (Android) still reaches
        // the staging road, where the coordinated replace answers false
        // and the refusal is reported in full; a desktop refusal (locked
        // file, dead drive) has nothing to appeal to and stays loud.
        if (!FolderPicker.grantsAreScoped) {
          rethrow;
        }
        // What the direct write left beside the file goes once the work is
        // safe: swept when the replace lands, retired with the failed copy
        // when it does not — never before either (Q1).
        if (refusal is SaveNotSwappedIn) {
          leftBehind.add(refusal.archive);
        }
        saved = await _saveViaCoordinatedReplace(filePath, saving);
      }
    }
    final (:lost, :carry) = saved;
    celsLostToAMissingFile = lost;
    // 🚨The save ABSORBED the staged bytes, so the staged copy stops being
    // anything — 유저 08-27: 「사본 남으면 진짜 용서안할게」. Retired HERE
    // rather than on close or on import-undo, because this is the one
    // moment the bytes provably live somewhere else. The save's own step,
    // so it stays here rather than joining the binding below.
    carry.mediaToStore.keys.forEach(_staging.retire);
    // And the room's copy of a font goes the same way, for the same
    // sentence: one a save took out of the file and an undo brought back is
    // in the file again, and the copy that waited for that undo is a second
    // one from here on.
    fontNamesStored(carry.fonts).forEach(_staging.retireNamed);
    final left = _file.path;
    _file.bindToSavedFile(
      filePath,
      mediaInFile: {...mediaEntryNamesFor(carry.mediaToStore).values},
      fontsInFile: _fontsHeldAfter(carry),
      cleanAsOf: carry.without.asOf(settled),
    );
    _letGoOfTheFileItLeft(left, filePath);
    _changes.notifyChanged();
  }

  /// Lets go of [left] — the file this session was bound to before a save
  /// bound it to [filePath] — once no cel still reads from it.
  ///
  /// 🚨The handles are per FILE since I-7 (a project per tab), so binding
  /// to another file no longer lets the last one go by itself. A Save As
  /// moves every clean cel onto the new file; a cel edited while it wrote
  /// keeps its old ref, and the old file stays held while anything reads it.
  void _letGoOfTheFileItLeft(String? left, String filePath) {
    if (left == null || namesTheSameFile(left, filePath)) {
      return;
    }
    if (SessionScratch.isLeftSave(left)) {
      // The app's own copy of what is saved now: asked about by no launch,
      // and gone once nothing reads it.
      SessionScratch.leftSaveIsPlaced(left);
      AnicelFileService.retireWhenUnread(left, _stores);
      return;
    }
    for (final store in _stores) {
      for (final path in store.filesReadFrom) {
        if (namesTheSameFile(path, left)) {
          return;
        }
      }
    }
    OpenProjectFile.instance.releaseFor(left);
  }

  /// Every audio path the project references (SE clips + the SOUND entries
  /// of the media pool) — what a project open warms so waveforms and
  /// playback PCM are ready before the first play.
  ///
  /// Asked for together, they are answered of one read of the file
  /// ([ProjectFile.soundBytesFor]).
  void warmAudioConforms() => _audioConformStore.warmPaths(
    projectAudioSourcePaths(_project.repository.requireProject()),
  );

  /// Lands in THIS session everything [read] says besides its project —
  /// the drawings, the grants and fingerprints, the place the work stood,
  /// the tools, the file it is bound to.
  ///
  /// 🚨★★★ONLY THE SESSION BORN FOR [read] — made with its project
  /// (`OpenProjects.prepare(read.project)`) and nothing else before this.
  /// There is no open INTO a session any more (I-7): a file opens as a
  /// session of its own, so nothing here is replaced and nothing is reset.
  /// See [ProjectFileRead] for what the replace used to cost.
  ///
  /// The session is BOUND to [ProjectFileRead.bindTo] when the bytes came
  /// from somewhere other than the project's own address — a local staged
  /// copy of a cloud file that refused a direct read, where saves still
  /// have to go back to the real one.
  ///
  /// [placeless] binds it to [ProjectFileRead.path] with no place a save
  /// goes back to ([ProjectFile.holdNoPlace]) — a save a run that ended
  /// left behind (-Q2 유저 2026-11-26: 「저장 안 된 새 프로젝트처럼 연다」).
  ///
  /// 🚨A session bound elsewhere counts as UNSAVED. The archive it is
  /// reading its cels out of is a temp the app made, so a save is what puts
  /// those pixels back at the address the user knows.
  ///
  /// 🪦Two parameters stood beside `bindTo` until 2026-09-08 — `recoverAs`,
  /// which is what `bindTo` used to be called when the autosave recovery
  /// flow was its main caller, and `overlayPath`, which laid a snapshot
  /// over the base. Both are gone with the sidecars, and so is the
  /// FormatException that refused an overlay fed through the
  /// whole-archive arm. ⛔The rename is the point: one name was answering
  /// 「which file do I save back to」 and 「is this a recovery」 at once.
  void settle(ProjectFileRead read, {bool placeless = false}) {
    assert(
      _file.path == null && !_project.historyManager.canUndo,
      'a file settles only into the session born for it — see '
      'ProjectFileRead',
    );
    final result = read._result;
    _grants.hold(read._grants);
    // Through the bookmark move as well. The service already narrowed these
    // against the RELATIVE-path remap it can see; this second move happens
    // out here, after a bookmark resolved to a file the user renamed, and
    // the service never learns about it. Two movers, both of which have to
    // be followed — miss one and the next save deletes the fact.
    _fingerprints.restoreFromFile(
      result.session.mediaFingerprints.moved(read._grants.moved),
    );
    final healed = _landCels(read);
    // Held since before it was read ([readProjectFile]), not from the first
    // cel read — see [OpenProjectFile.hold] for the gap that left. Taken
    // here where that did not come off, and the read then did.
    OpenProjectFile.instance.hold(read.path);
    _standWhereItWasSaved(
      ProjectResume.fromJson(result.session.resume),
      read.project,
    );
    _file.bindToOpenedFile(
      read.bindTo ?? read.path,
      // The media entries the file holds, as its directory says. Whether an
      // asset is carried is its own `carriedAs`, not whether it is here: a
      // carry the file does not hold reads its staged copy, or its original.
      mediaInFile: {...result.mediaEntryNames.values},
      // And the font entries, the same way.
      fontsInFile: result.fontEntryNames,
      // Dirty when the cels are being read out of a staged copy rather than
      // the project's own address — and when the load just HEALED
      // mismatched cels, where memory no longer matches the file (R7q2), or
      // moved a sheet's photos onto a file it found moved (I-97), or moved a
      // direction row's cels to the bank it was linked into (F-744), or gave
      // a carry a name of its own, whose bytes the next save takes
      // (F-550-Q2).
      unsaved: read.bindTo != null || healed || result.carriesNamedAnew,
    );
    // 🗣️유저 2026-12-09 (files-open-across-versions-from-the-public-release):
    // a newer Anicel's file opens — as a CSP file with data an older one
    // cannot use opens read-only — with no place to save back to: Save asks
    // where, so what this build passed over is never written over.
    if (placeless || result.savedByANewerAnicel) {
      _file.holdNoPlace();
    }
    warmAudioConforms();
    // RELINK-2: the first of the three refresh moments. A project opened
    // on a machine that does not have its referenced media has to SAY so —
    // that is the whole point of the banner, and it is the one moment the
    // user has not done anything to prompt it.
    unawaited(_mediaPool.refreshMediaExistence());
    _changes.warmActiveCut();
    _changes.notifyChanged();
  }

  /// Every cel [read] holds, into the store that owns it — and whether any
  /// had to be HEALED to its cut's size on the way (R7q2), moved to the bank
  /// its row was linked into as the file opened
  /// ([AnicelOpenResult.celsMoved]), put on its envelope's paper
  /// ([envelopesPutOnTheirPapers]), or had its photos follow a file the open
  /// found moved (I-97).
  ///
  /// R22-C: opens land every cel FILE-BACKED — pixels stay in the .anicel
  /// until a cel is first shown (near-zero RAM for 1500-cut projects).
  /// Every sheet's ink routes to its own store (R5), and an entry whose
  /// owner no longer exists in the loaded project is pruned HERE
  /// ([_sortLoadedCels]).
  bool _landCels(ProjectFileRead read) {
    final cels = _sortLoadedCels(read._result, _renderCaches);
    emptiedRows.found(cels.emptied);
    // The canvas's cels stand behind the project's pasteboard (I-109); a
    // sheet's ink keeps the whole wall — it sets no size.
    _renderCaches.brushFrameStore.restoreFromFile(
      cels.main,
      pasteboardReach: read.project.pasteboardReach,
      from: (path: read.path, names: read._result.celNames),
    );
    final healed = _healStaleCelSizes(
      cels.main,
      project: read.project,
      store: _renderCaches.brushFrameStore,
    );
    final moved = read._result.celsMoved;
    _renderCaches.brushFrameStore.rekeyFrames(moved).forGood();
    for (final store in _renderCaches.sheetInkStores) {
      store.restoreFromFile(cels.ink[store] ?? const {});
    }
    final found = envelopesPutOnTheirPapers(
      _renderCaches.envelopeInkStore,
      read.project,
    );
    // The sheets' photos follow the files the open found moved, as the
    // project's references just did — the relative-path remap first, then
    // the bookmarks' — in the order [readProjectFile] applied them.
    final photos = SheetPhotoEdits(() => _renderCaches.sheetInkStores);
    final remapped = photos.followOpened(read._result.mediaMoved);
    final rebound = photos.followOpened(read._grants.moved);
    return healed || moved.isNotEmpty || found || remapped || rebound;
  }

  /// Where the work stood when it was saved (F-123) — each part only if
  /// [project] still has it: a cut that is gone opens on the first cut,
  /// where the session was born standing; a row that is gone lands on the
  /// top row, the rebuild's own fallback; the frame lands inside the cut
  /// through the rebuild's own clamp. And the tools, as they were.
  void _standWhereItWasSaved(ProjectResume resume, Project project) {
    final savedCut = resume.cutId;
    // On the open timeline: the cut stood on is one of its (I-150).
    if (savedCut != null &&
        project.tracks.any(
          (track) => track.cuts.any((cut) => cut.id == savedCut),
        )) {
      _timeline.editingSession.setActiveCutId(savedCut);
    }
    _controllers.rebuild(
      preferredActiveLayerId: resume.layerId,
      preferredFrameIndex: resume.frameIndex,
    );
    // F-169: the resume seats a row outside the session's own rebuild, so
    // the standing law is asked here. 🪦It asked with `reveal` while an open
    // came INTO a session whose rail view could be folding the saved row
    // away (F-169 ②); a session born for its file has nothing folded, and
    // what a file itself shuts — a folder — is not the view's to open.
    // The sections the panels hid are hidden again BEFORE it is asked
    // (H77), so the row it seats is one the panels show; a section the file
    // hid is the file's, not the view's to open, as a folder is.
    _hiddenSections.value = resume.hiddenSections;
    _pinnedSections.value = resume.pinnedSections;
    _conteWordsShown.value = !resume.conteWordsHidden;
    _keepStandingShown();
    _resumeTools(resume.tools);
    // A file that says nothing plays as a new project does.
    _playback.setPlaybackMode(resume.playbackMode ?? defaultPlaybackMode);
    // Each cut at the zoom it was left at — a cut that is gone is no cut to
    // show at one.
    for (final MapEntry(key: cut, value: zoom)
        in resume.timelineZoom.entries) {
      if (cutPositionOf(project, cut) != null) {
        _timelineZoom.of(cut).value = zoom;
      }
    }
    // The conte at the zoom each timeline was left at, and each panel
    // scrolled where it was along both axes (F-267) — for each cut and each
    // timeline (H78) — and writing frames as it was (F-354) — set before any
    // panel is built, so each is born there.
    _panelViews.standAtConteZooms(resume.conteZooms);
    _panelViews.frameAxisOffsets.standAt(resume.frameAxisOffsets);
    _panelViews.layerAxisOffsets.standAt(resume.layerAxisOffsets);
    _panelViews.rulerView.value = resume.rulerView;
    // The header graphs and their pins as they stood (F-360-Q1) — each on a
    // row the project still has: a new row's id is minted afresh every
    // session, skipping only the ids in use, so a graph kept for a row
    // deleted since would open on the next row minted with its id.
    _laneGraphs.value = _graphsOnRowsOf(project, resume.laneGraphs);
    // The big rows as they stood (I-187) — each a row the project still
    // has, for the graphs' reason.
    final rows = projectLayerIdValues(project);
    _bigRows.value = {
      for (final row in resume.bigRows)
        if (rows.contains(row.value)) row,
    };
    // Each file the viewers showed, at the page and the framing it was left
    // at (F-382) — set before a viewer is seeded from the project.
    _mediaFileViews.standAt(resume.mediaFileViews);
  }
}

/// [graphs] less every graph and pin of a row [project] does not hold.
LaneGraphsView _graphsOnRowsOf(Project project, LaneGraphsView graphs) {
  final rows = projectLayerIdValues(project);
  bool onARow(String key) =>
      rows.contains(parseLaneGroupKey(key)?.layerId.value);
  return LaneGraphsView(
    open: {
      for (final MapEntry(:key, :value) in graphs.open.entries)
        if (onARow(key)) key: value,
    },
    pinned: graphs.pinned.where(onARow).toSet(),
  );
}

/// A .anicel as READ — everything an open needs from the file, before any
/// session holds it.
///
/// 🚨★★★A FILE OPENS AS A SESSION MADE FOR IT (I-7). It is read first, with
/// no session; the session is then born with [project]
/// (`OpenProjects.prepare`), and [ProjectFileDoor.settle] lands the rest of
/// what the file says in it. Nothing is replaced, so nothing is reset.
///
/// 🪦Until 2026-09-26 the door opened a file INTO a session and replaced the
/// project on screen — and so had to take down everything the last project
/// left: its transport and movies, the file it held, its conforms, both
/// undo stacks, its selections, every cel store. Each was a line of its own
/// in that reset, and each piece of session state added since was one
/// more line the reset could miss (the selections were: a band naming the
/// discarded project kept the cell verbs dark). A session that is born for
/// its project has nothing of another to take down, and a tab that closes
/// takes its session with it.
class ProjectFileRead {
  ProjectFileRead._({
    required this.path,
    required this.bindTo,
    required this.project,
    required AnicelOpenResult result,
    required ResolvedGrants grants,
  }) : _result = result,
       _grants = grants;

  /// Where the bytes were read.
  final String path;

  /// Where saves go when it is not [path] — the real file of a staged copy.
  final String? bindTo;

  /// The file's project, with every reference a bookmark followed
  /// elsewhere moved with it — what the session is born with.
  final Project project;

  /// Whether a newer Anicel wrote the file — said to the person once it is
  /// open; [ProjectFileDoor.settle] gives it no place to save back to.
  bool get savedByANewerAnicel => _result.savedByANewerAnicel;

  final AnicelOpenResult _result;
  final ResolvedGrants _grants;
}

/// Reads the .anicel at [filePath] — every byte an open needs, applied to
/// nothing yet ([ProjectFileRead]).
///
/// [bindTo] is where saves go when [filePath] is not the project's own
/// address ([ProjectFileDoor.settle]).
///
/// [onRead] is told how much of what the open reads is in
/// ([AnicelFileService.open]): the window's bar, while the file comes down.
///
/// 🚨★★★THE FILE IS OPENED ONCE, BY A WORKER, AND HELD FROM THEN ON (card
/// opening-a-project-opens-its-file-on-the-screens-thread, 2026-12-27; 유저
/// 「멈칫은 최대한 근본적으로 해결되면 좋겠어」): it is read through what
/// is held, and the session it settles into goes on holding it.
/// ↩️A worker opened it twice, for its directory and for what that names,
/// and [ProjectFileDoor.settle] once more on the thread that draws, to hold
/// it — which a drive slow to open a file makes the app stand for. And
/// between the read and that hold nothing kept the file from being taken
/// away.
///
/// A read that does not come off lets go of the file again, if it was this
/// that took hold of it: a project saved elsewhere since may read from it
/// still.
Future<ProjectFileRead> readProjectFile(
  String filePath, {
  String? bindTo,
  bool Function()? isCancelled,
  void Function(double fraction)? onRead,
}) async {
  final tookHold = await OpenProjectFile.instance.holdApart(filePath);
  try {
    return await _readHeld(filePath, bindTo, isCancelled, onRead);
  } on Object {
    if (tookHold) {
      OpenProjectFile.instance.releaseFor(filePath);
    }
    rethrow;
  }
}

/// [readProjectFile], of a file held where it could be.
Future<ProjectFileRead> _readHeld(
  String filePath,
  String? bindTo,
  bool Function()? isCancelled,
  void Function(double fraction)? onRead,
) async {
  final result = await const AnicelFileService().open(
    filePath: filePath,
    onRead: onRead,
    held: OpenProjectFile.instance.again(filePath)?.handOver(),
  );
  // Part of the read: the sheets and the rows it opens on write the lines in
  // kana, and would draft them as they are built.
  await DialogueReader.draftAhead(dialogueToDraft(result.project));
  // The read is the wait, and nothing has been made of it yet: a press on
  // the wait window's Cancel during it is honoured HERE, before a bookmark
  // is handed back to the OS — past this line the project is resolved and
  // a session is born for it. The same answer the materializer gives for
  // the same press.
  MaterializeCancelled.throwIf(isCancelled);
  // BEFORE the session is born: a bookmark tracks the file rather than the
  // path, so resolving one is how a referenced movie that was renamed or
  // moved is found again — and the project has to be told, or the pool
  // goes on naming an address nothing answers at. This is the same move
  // the relative-path remap in the service makes, for the same reason.
  final grants = await resolveStoredGrants(result.session.grants);
  return ProjectFileRead._(
    path: filePath,
    bindTo: bindTo,
    project: grants.moved.isEmpty
        ? result.project
        : projectWithMediaMoved(result.project, grants.moved),
    result: result,
    grants: grants,
  );
}

/// The loaded cels, split by the store that owns them — the drawings', or
/// a sheet's ink store ([RenderCaches.sheetInkStoreFor]) — and PRUNED of
/// every cel whose owner no longer exists in the project being opened
/// ([CelOwners]).
///
/// The load boundary is where "a picture dies with its owner" becomes
/// permanent: within a session a save keeps the pictures no owner shows
/// whose bytes are in that file alone, so an undone delete still has them
/// (`AnicelFileService.save`); the next open lets them go, and its first
/// save takes their names out of the file. The pictures of a row a
/// delete emptied are loaded all the same, and asked about
/// ([rowsEmptiedByADelete]). 🗣️keep-every-save-light-and-
/// every-file-small-Q1 (유저 2026-12-03, 「열 때 걷고, 세션 중 저장도 안
/// 쓴다」) — ↩️till then the drawings were never pruned and only the ink
/// was (R5, 07-29: 「saving never prunes」).
({
  Map<BrushFrameKey, AnicelCelFileRef> main,
  Map<BrushFrameStore, Map<BrushFrameKey, AnicelCelFileRef>> ink,
  List<EmptiedRow> emptied,
})
_sortLoadedCels(AnicelOpenResult result, RenderCaches caches) {
  final main = <BrushFrameKey, AnicelCelFileRef>{};
  final ink = <BrushFrameStore, Map<BrushFrameKey, AnicelCelFileRef>>{};
  final unowned = <BrushFrameKey, AnicelCelFileRef>{};
  final owners = CelOwners(result.project);
  // A cel the open moves is its owner's where it is moved to.
  final movedTo = {for (final (from, to) in result.celsMoved) from: to};
  for (final MapEntry(:key, value: ref) in result.cels.entries) {
    final held = owners.stillHold(movedTo[key] ?? key);
    switch (caches.sheetInkStoreFor(key)) {
      case final store?:
        if (held) {
          (ink[store] ??= {})[key] = ref;
        }
      case null:
        (held ? main : unowned)[key] = ref;
    }
  }
  final emptied = result.mayHoldEmptiedRows
      ? rowsEmptiedByADelete(
          result.project,
          owners: owners,
          kept: _showing(main),
          unowned: _showing(unowned),
        )
      : const <EmptiedRow>[];
  for (final row in emptied) {
    for (final (from, _) in row.pictures) {
      main[from] = unowned[from]!;
    }
  }
  return (main: main, ink: ink, emptied: emptied);
}

/// The keys of [cels] whose pictures show something.
Iterable<BrushFrameKey> _showing(Map<BrushFrameKey, AnicelCelFileRef> cels) =>
    [
      for (final MapEntry(:key, value: ref) in cels.entries)
        if (ref.showsSomething) key,
    ];

/// R7q2 (유저 08-18: 「치유가 가볍게 가능하다면 해도 됨」): heal cels whose
/// stored canvas size disagrees with their cut.
///
/// Files written while the resize was still split in two could leave
/// 겸용 or unselected cuts' cels at a stale size, which display as EMPTY
/// and turn permanent on the first stroke (the D5 loss, preserved in the
/// save). A healthy file walks this map once and finds nothing; a broken
/// cel gets the same strictly cut-scoped crop the resize itself uses
/// (R27), and the heal marks the project unsaved so the next save writes
/// the repaired truth.
/// Answers whether anything WAS healed — a session whose load repaired
/// a cel is dirty, because the file on disk still holds the broken one.
bool _healStaleCelSizes(
  Map<BrushFrameKey, AnicelCelFileRef> cels, {
  required Project project,
  required BrushFrameStore store,
}) {
  final cutSizes = {
    for (final track in project.tracksOfEveryTimeline)
      for (final cut in track.cuts) cut.id: cut.canvasSize,
  };
  final healedCuts = <CutId>{};
  for (final entry in cels.entries) {
    final cutSize = cutSizes[entry.key.cutId];
    if (cutSize != null && entry.value.canvasSize != cutSize) {
      healedCuts.add(entry.key.cutId);
    }
  }
  for (final cutId in healedCuts) {
    store.resizeBakedSurfaces(cutSizes[cutId]!, cutId: cutId);
  }
  // ⛔One its file refused stops the open, as it always has: read a moment
  // later, at the size its cut no longer has, it would show EMPTY and be
  // lost to the first stroke — the very loss healed here. One torn never
  // reads, and is told so.
  for (final key in store.celsRefusedThisMoment) {
    final miss = store.unreadNow(key);
    if (miss.why != CelReadMiss.torn) {
      throw miss;
    }
  }
  return healedCuts.isNotEmpty;
}
