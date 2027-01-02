import 'dart:async' show Completer, Timer, scheduleMicrotask, unawaited;
import 'dart:io';
import 'dart:math' as math;

import 'package:collection/collection.dart' show IterableIntegerExtension;
import 'package:flutter/foundation.dart'
    show ValueListenable, visibleForTesting;
import 'package:flutter/material.dart';

import '../text/app_strings.dart';
import '../../controllers/default_project_helpers.dart'
    show newProjectToImportInto;
import '../../core/names_alike.dart' show sameRowName;
import '../../core/one_pass_at_a_time.dart';
import '../../core/progress_share.dart';
import '../../models/attached_layer_resolve.dart'
    show attachedGroupMembers, layerTakesPlacedFrames;
import '../../models/canvas_size.dart';
import '../../models/cut.dart';
import '../../models/cut_id.dart';
import '../../models/import/cut_folder_parse.dart' show correctionLettersIn;
import '../../models/import/digital_sheet.dart';
import '../../models/import/import_warning.dart';
import '../../models/import/picture_run.dart';
import '../../models/kept_span.dart';
import '../../models/layer_id.dart';
import '../../models/layer_kind.dart';
import '../../models/layer_kind_choices.dart'
    show layerKindHolding, layerKindHolds;
import '../../models/layer_mark.dart' show LayerMark;
import '../../models/media_asset.dart';
import '../../models/revise_letters.dart';
import '../../models/movie_clock.dart'
    show ProjectClock, clockPulledBy, framePullOf, movieClockFor;
import '../../models/project_frame_rate.dart';
import '../../models/reference_swap.dart' show ReferenceRedraw;
import '../../models/sheet_laying_settings.dart';
import '../../models/xdts_sheet_half.dart';
import '../../native/qa_video_decoder.dart' show QaVideoInfo;
import '../../services/commands/cut_command_coordinator.dart';
import '../../services/editing/default_cut_helpers.dart'
    show defaultCutCanvasSize;
import '../../services/import/blank_cels.dart';
import '../../services/import/digital_sheet_cuts.dart';
import '../../services/import/digital_sheet_reader.dart';
import '../../services/import/digital_sheet_rows.dart'
    show BlocksOfRuns, DigitalSheetBlock, framesOnColumn;
import '../../services/import/import_bundles.dart';
import '../../services/import/import_layer_spot.dart';
import '../../services/import/media_import_planner.dart';
import '../../services/import/picked_file_names.dart';
import '../../services/media/media_byte_source.dart'
    show HeldMediaBytes, HoldMediaBytes;
import '../../services/media/media_facts.dart';
import '../../services/media/movie_bytes.dart' show readHeldMovieInfo;
import '../audio/audio_conform_store.dart';
import '../media/viewer_sound.dart';
import '../../services/media/video_decode_worker.dart'
    show videoDecodeBackend;
import '../../services/pdf/pdf_render_service.dart';
import '../../services/persistence/asked_of_the_disk.dart';
import '../../services/persistence/file_type_groups.dart'
    show OpenedAs, openedAs;
import '../../services/persistence/folder_grant.dart'
    show
        FolderGrant,
        FolderPicker,
        GrantKind,
        MaterializeCancelled,
        OpenedFolder,
        StorageNotGranted;
import '../../services/persistence/provider_documents.dart';
import '../../services/persistence/session_scratch.dart';
import '../../services/persistence/settings_file.dart';
import '../dialogs/app_progress_dialog.dart';
import '../dialogs/app_prompt_dialog.dart';
import '../dialogs/canvas_size_dialog.dart' show SizeWindow;
import '../dialogs/cloud_wait.dart';
import '../dialogs/dialog_verb.dart' show askThenCommit;
import '../dialogs/size_fields_row.dart' show canvasSizePresetGroups;
import '../dialogs/unread_cel_window.dart' show takePastAnUnreadPicture;
import '../editor_session_manager.dart';
import '../open_projects.dart';
import '../session/digital_sheet_laying.dart' show DigitalSheetLaid, RowsLeftOver;
import '../session/project_import_doors.dart' show ProjectImportDoors;
import '../session/row_span_selection.dart' show RowSpanSelection;
import '../session/trimmed_pieces.dart' show TrimmedPieces;
import '../timeline/layer_label_controls.dart'
    show LayerMarkEdit, layerKindDisplayName;
import '../widgets/ellipsis_text.dart';
import 'import_file_settings.dart';
import 'import_file_table.dart';
import 'import_preview.dart';
import 'import_warnings_notice.dart';
import 'movie_rate_dialog.dart';
import 'own_row_texts.dart';
import 'reference_swap_words.dart';
import 'settings_rows.dart';
import 'suffix_memory_row.dart';
import '../text/byte_size_label.dart';
import '../text/pixel_size_label.dart';
import '../widgets/app_window.dart';
import '../widgets/dock_edge_splitter.dart';
import '../widgets/preview_beside_or_above.dart';
import '../widgets/panel_flyout.dart' show PanelFlyoutEntry, showPanelFlyout;
import '../media/media_asset_kind_icon.dart';
import '../widgets/drag_chip.dart' show DragChipItem;
import '../widgets/pill_strip.dart' show PillItem, PillStrip, TogglePill;
import '../menu/open_from_rows.dart';
import '../text/model_vocabulary.dart';
import '../widgets/drawn_icons.dart';

part 'import_bundle_rows.dart';
part 'import_own_rows.dart';
part 'import_settings_rows.dart';
part 'import_sheet_press.dart';
part 'import_sheet_rows.dart';
part 'import_sheets_read.dart';

/// The import window (§6-z21): ONE window for every import, defaults
/// filled so the simple case is a single Enter. It picks nothing itself:
/// what the one door hands it comes in ([picked] — the menu's 「파일
/// 열기」 and 「폴더 열기」, a drop on the window, the media panel's ＋,
/// the viewer's 「미디어에 등록」), and so do files the app already holds
/// ([initialPaths]). Its table says what each file becomes, a row a file —
/// a FOLDER's as the files directly inside it, picked together — the
/// door's sorting hands them in, and the folder's grant only for its token
/// ([_ImportDialogState._takeIn], H93).
///
/// Its 「파일 추가」 · 「폴더 추가」 are the open entrance's two picks, not
/// pickers of its own ([openFiles] · [openFolder]): what they bring goes
/// through the one door, and its import part comes into this window
/// ([ImportWindowInbox]). 🗣️H81 (유저 2026-11-24): 「애초에 임포트창
/// 떠있을때 밖 누르면 창닫혀서 추가임포트못해. 그러니 동일한 코드로
/// 부르도록. 파일 폴더 둘다두는게 좋을듯」. ↩️It had a 「파일…」 and a
/// 「컷 폴더…」 of its own, and the menu's 「가져오기/배치…」 opened it on
/// nothing to press them (F-282, 유저 2026-10-09: 「열기랑 임포트랑 되도록
/// 하나로」) — and from then on nothing could be added to a window that
/// stood.
///
/// v1 zones: source line → table | preview → action bar. The preset rail
/// and queue drawers of the export skeleton join when parser presets get
/// their store.
/// Where the one door's import part comes in while an import window stands
/// (H81): into that window, rather than a second one over it.
final class ImportWindowInbox {
  Future<void> Function(
    List<FolderGrant> picked,
    List<OpenedFolder> folders,
    OwnRowTexts ownRowTexts,
  )?
  _window;

  /// [picked], the files of each of [folders] among them and what those of
  /// them that are rows of their own hold ([ownRowTexts]), taken into the
  /// window that stands, answering once it has closed, as a window the door
  /// opens does — null when none stands.
  Future<void>? takeIn(
    List<FolderGrant> picked, [
    List<OpenedFolder> folders = const [],
    OwnRowTexts ownRowTexts = const {},
  ]) => _window?.call(picked, folders, ownRowTexts);
}

class ImportDialog extends StatefulWidget {
  const ImportDialog({
    super.key,
    required this.session,
    this.initialPaths = const [],
    this.picked = const [],
    this.folders = const [],
    this.ownRowTexts = const {},
    this.poolOnly = false,
    this.placeOnly = false,
    this.spot,
    this.putSettingsInPlace,
    this.projects,
    this.inbox,
    this.openFiles,
    this.openPhotos,
    this.openCamera,
    this.openClipboard,
    this.openFolder,
  });

  final EditorSessionManager session;

  /// Where the one door hands this window what it brings while it stands
  /// — null where nothing can bring more.
  final ImportWindowInbox? inbox;

  /// The open entrance's 「파일 열기」 and 「폴더 열기」 — the window's
  /// 「파일 추가」 and 「폴더 추가」, which bring what they pick through the
  /// one door into [inbox]. Null where there is no entrance to call: the
  /// buttons stand, shut.
  ///
  /// 「파일 추가」 opens the entrance's list over it — files, [openPhotos],
  /// [openCamera], [openClipboard] — as 「파일 열기 ▸」 does (I-189-Q1: the menu's list, by
  /// the same code).
  final VoidCallback? openFiles;
  final VoidCallback? openPhotos;
  final VoidCallback? openCamera;
  final VoidCallback? openClipboard;
  final VoidCallback? openFolder;

  /// Test seam: how a listed file's facts are read ([readMediaFacts]) — for
  /// a test that holds them back, to ask a row before they are in (board
  /// a-three-frame-gif-reads-as-one-picture-in-the-wide-check: a row asked
  /// before its pictures were counted answered for one).
  @visibleForTesting
  static Future<MediaFacts?> Function(
    MediaAssetKind kind,
    String path,
    HoldMediaBytes hold,
  )
  readFacts = readMediaFacts;

  /// Test seam: how the size of a picture a listed file runs with is read
  /// ([readPictureSize]) — for a test that holds the run's whole reads back.
  @visibleForTesting
  static Future<CanvasSize?> Function(String path, HoldMediaBytes hold)
  readSize = readPictureSize;

  /// How many times a row's settings were worked out, for a test of that.
  @visibleForTesting
  static int debugSettingsWorkedOut = 0;

  /// How many times a picture was asked whether its size is read, for a test
  /// of that.
  @visibleForTesting
  static int debugSizesAskedFor = 0;

  /// Files the app already holds, handed in by path (files or folders) — a
  /// media row placed, a drag from the pool.
  final List<String> initialPaths;

  /// What the one door handed in (F-282): a pick's grants — the token that
  /// reopens a referenced file next launch, a document with no filesystem
  /// path (PICK-7) — a drop's and the viewer's paths, or a folder. Taken in
  /// as [initialPaths] are, the documents through copies of this window's.
  final List<FolderGrant> picked;

  /// The folders the door opened, their files among [picked]: each a bundle
  /// of its own ([_ImportDialogState._bundlesOf]).
  final List<OpenedFolder> folders;

  /// What those of [picked] that come in as rows of their own hold, which the
  /// door read before it opened the window ([ownRowTextsOf]): their rows
  /// stand in its first frame, and the pictures beside a sheet with them.
  /// One it was not read is read once the window stands
  /// ([_ImportDialogState._takeLate]).
  final OwnRowTexts ownRowTexts;

  /// Opened through a pool's door — the media panel's ＋, the viewer's
  /// 「미디어에 등록」 — whose job is to REGISTER a file for later rather
  /// than place it now: the window stands on the pool, and the timeline is
  /// shown but shut (08-14, 유저가 시안을 보고 확정: 「＋도 같은 창을 열고
  /// Place=Pool 고정, Timeline 비활성」).
  final bool poolOnly;

  /// Opened from a pool ROW: the source is decided, so the source bar is
  /// gone and the window is called what it is doing. Everything else —
  /// the columns, the preview, the range — is the import window's, because
  /// placing an asset asks the same questions as bringing one in.
  final bool placeOnly;

  /// Where a DROP put the file ([ImportLayerSpot]). The drop answered it,
  /// so the Into column shows that answer locked instead of asking (유저
  /// 2026-09-11: 「드래그앤드롭으로 넣을곳 지정했으면 그거 따라서
  /// 고정해두고 비활성화된상태로」). Null for every entrance that is not a
  /// drop.
  final ImportLayerSpot? spot;

  /// Puts what a settings file holds of its [rows] in place of this
  /// device's, and has the app read them again — what the rows answered
  /// 「설정」 do ([_SettingsRowsOfTheWindow]). Null where nothing hands the
  /// window a settings file; one that comes anyway is left out.
  final Future<void> Function(SettingsFile file, List<SettingsRow> rows)?
  putSettingsInPlace;

  /// The window's tabs, which a row answered 「새 프로젝트」 opens its
  /// project in (I-156). Null where nothing hands the window the tabs; such
  /// a window has no new project to offer.
  final OpenProjects? projects;

  @override
  State<ImportDialog> createState() => _ImportDialogState();
}

/// Where a row's file lands — the project [session] holds, at [spot]: this
/// window's, at its drop's, or a new project's, at none (I-156) — and as
/// what: the row's answers, [settings]. It comes in through [doors].
typedef _Landing = ({
  EditorSessionManager session,
  ProjectImportDoors doors,
  ImportLayerSpot? spot,
  ImportFileSettings settings,
});

/// Why a file the pool keeps did not come across to a new project — said of
/// it as every read's reason is ([ImportWarning.fileUnreadable]).
final class _DidNotCome implements Exception {
  const _DidNotCome(this.why);

  final String why;

  @override
  String toString() => why;
}

/// The rows one press of Import places, one after another: what they are
/// placed with, and each one's share of the bar.
final class _RowsBeingPlaced {
  _RowsBeingPlaced(
    this.tally, {
    required this.cels,
    required this.count,
    required this.report,
  });

  final _ImportTally tally;

  /// The cels a row's pictures are the drawings of, where it makes no row of
  /// its own, by its path.
  final Map<String, ImportLayerSpot> cels;

  /// The rows others are cels of ([CelsBesideSpot]), each by the one that is to
  /// bring it.
  final Map<String, LayerId> brought = {};

  /// Which of [brought] the row at [path] brings, or is of — null where no
  /// other is of its row.
  String? pieceOf(String path) => switch (cels[path]) {
    CelsBesideSpot(:final bringer) => bringer,
    _ when _bringers.contains(path) => path,
    _ => null,
  };
  late final Set<String> _bringers = {
    for (final spot in cels.values)
      if (spot case CelsBesideSpot(:final bringer)) bringer,
  };

  final int count;
  final void Function(double fraction) report;

  int _begun = 0;

  /// The next row begun: what it tells how far it is.
  void Function(double fraction) next() {
    final index = _begun;
    _begun += 1;
    void within(double fraction) =>
        report(pieceShare(fraction, index: index, count: count));
    within(0);
    return within;
  }
}

/// What an import run has come to so far.
///
/// ⛔MUTABLE on purpose: a batch that throws part-way must keep what
/// already landed, and `done` is what gets removed from the list so that
/// pressing Import again never re-imports a file that succeeded.
class _ImportTally {
  int imported = 0;

  /// What the run could not do, each as its notice lists it.
  final List<WarningLine> warnings = [];
  final List<String> done = [];

  /// [sentence], said of the file [name].
  void warnOf(String name, String sentence) =>
      warnings.add(partsOf(sentence, about: name));

  /// [sentence], said of no one file.
  void warn(String sentence) => warnings.add((about: null, says: sentence));

  /// The warnings a door raised, in the reader's language.
  void warnAll(Iterable<ImportWarning> raised) => warnings.addAll(
    raised.map((warning) => warning.partsFor(AppText.language)),
  );
}

/// What the window last had to say on its status line: a sentence, or the
/// warnings a run or a pick left — said as the button their notice opens
/// from (F-370-Q1) — and never both.
sealed class _Said {
  const _Said();
}

final class _Sentence extends _Said {
  const _Sentence(this.words);

  final String words;
}

final class _Warnings extends _Said {
  const _Warnings(this.lines);

  final List<WarningLine> lines;
}

/// What one file's door tells back while it runs: how far it is, what it is
/// doing, and the pages or frames it could not render. They go down the
/// same doors together, so they are handed down as one.
///
/// 🗣️F-494 (유저 2026-10-28: 「하고있는 과정을 투명하게 … 퍼센테이지에
/// 반영하면서」): the file's share is split among the [_Stretch]es it goes
/// through, in the order they run, each named on the window's line while
/// it reports. Which of them a file goes through is its door's to find out
/// — a pool that already holds the file carries nothing — so each takes an
/// even share of what is left among the stretches that can still come
/// ([pieceShare]'s law, for pieces not known ahead), and one that never
/// starts leaves its share to the next.
class _FileReport {
  _FileReport(this._within, this._say);

  final void Function(double) _within;
  final void Function(String step) _say;

  /// The pages (a PDF) or frames (a movie) that would not render.
  final List<int> failed = [];

  _Stretch? _now;
  double _from = 0;
  double _to = 0;

  /// [fraction] of the file's piece cut ([TrimmedPieces.cut]).
  void cutting(double fraction, MediaAssetKind kind) =>
      _in(_Stretch.cut, _cuttingStep(kind), fraction);

  /// [fraction] of the file read in ([readHeldMediaBytes]) — a picture from
  /// the cloud comes down inside this read (F-608-Q2) — or read by its
  /// decoder: a sound's or a movie's by its conform's
  /// ([AudioConformStore.ensurePeaksFor], decoder-reads-skip-the-percent-Q2),
  /// a PDF by PDFium as it opens ([PdfOpeningReads]). What reads after
  /// [readAgain] fills what is left of the stretch.
  void reading(double fraction) => _in(
    _Stretch.read,
    AppText.strings.imStepReading,
    runShare(fraction, from: _readFrom, to: 1),
  );

  /// Where in the reading stretch a read begins — past what an earlier
  /// read of the same file took ([readAgain]).
  double _readFrom = 0;

  /// The file is read again, from [from] of the reading stretch on: a
  /// run's pictures are waited for, then read for its fold, or by a
  /// picture's door where one stands alone ([_ImportDialogState._placeRun]).
  void readAgain(double from) => _readFrom = from;

  /// [fraction] of the file's bytes held ([MediaPool.holdCarriedBytes]).
  void carrying(double fraction) =>
      _in(_Stretch.carry, AppText.strings.imStepCarrying, fraction);

  /// [done] of the file's [total] cels rasterized.
  void rendered(int done, int total) => _in(
    _Stretch.rasterize,
    AppText.strings.imStepRasterizing,
    doneShare(done, total),
  );

  void _in(_Stretch stretch, String step, double fraction) {
    if (stretch != _now) {
      _now = stretch;
      _from = _to;
      _to = _from + (1 - _from) / (_Stretch.values.length - stretch.index);
      _say(step);
    }
    _within(runShare(fraction, from: _from, to: _to));
  }
}

/// What a placed file goes through that takes long enough to name, in the
/// order its door runs them ([_FileReport]).
enum _Stretch { cut, read, carry, rasterize }

/// What the pool's batches tell back while they run ([_registerFiles]).
///
/// F-282-Q1 (유저 2026-10-08: 「파일 수와 각 파일의 진행 … 으로 %를 센다」):
/// the kept files hold their count's share of the pool's, the linked ones
/// the rest. 🗣️F-494: within the kept share, each piece cut and then the
/// holding are even stretches, each named on the window's line while it
/// reports — the pieces known ahead, as [_FileReport]'s stretches are not.
class _PoolReport {
  _PoolReport(
    this._report,
    this._say, {
    required double keptShare,
    required int cuts,
  }) : _keptShare = keptShare,
       _stretches = cuts + 1;

  final void Function(double) _report;
  final void Function(String step) _say;
  final double _keptShare;
  final int _stretches;

  /// How far the [index]th piece, a [kind]'s, is cut.
  void Function(double fraction) cut(int index, MediaAssetKind kind) =>
      _stretch(_cuttingStep(kind), index);

  /// How far the kept files are held.
  void Function(double fraction) get holding =>
      _stretch(AppText.strings.imStepCarrying, _stretches - 1);

  /// The kept files are in — said outright, for a batch the pool already
  /// held, which holds nothing and says nothing.
  void kept() => _report(_keptShare);

  void Function(double fraction) _stretch(String step, int index) =>
      (fraction) {
        _say(step);
        _report(
          runShare(
            pieceShare(fraction, index: index, count: _stretches),
            from: 0,
            to: _keptShare,
          ),
        );
      };
}

/// What cutting a [kind]'s piece is called ([TrimmedPieces.cut]): a movie's
/// encoded again, another kind's span written out.
String _cuttingStep(MediaAssetKind kind) => kind == MediaAssetKind.video
    ? AppText.strings.imStepRecoding
    : AppText.strings.imStepWritingSpan;

/// The wait window's running line for a run: the cloud's word while a file
/// is on its way ([CloudWait]), the stretch under way's otherwise.
class _RunningLine implements ValueListenable<String> {
  _RunningLine(this._cloud, this._step)
    : _either = Listenable.merge([_cloud, _step]);

  final ValueListenable<String> _cloud;
  final ValueListenable<String> _step;
  final Listenable _either;

  @override
  String get value => _cloud.value.isEmpty ? _step.value : _cloud.value;

  @override
  void addListener(VoidCallback listener) => _either.addListener(listener);

  @override
  void removeListener(VoidCallback listener) =>
      _either.removeListener(listener);
}

/// What a row has been answered: its [settings], and what was done to the
/// colour label its name says ([_ImportDialogState._labelOf]).
///
/// The label is kept as what was DONE to it, so letters the work comes to
/// read another way are read anew on every row — one answered in another
/// column too — and a label picked by hand stays what was picked
/// (a-correction-is-known-by-more-than-one-suffix). ↩️A row's first answer
/// in any column froze the label its name had said until then.
typedef _RowAnswers = ({ImportFileSettings settings, LayerMarkEdit label});

/// What the names of the files handed in say: a picture's run by its names
/// alone, before a size has been asked of it, with where each picture beside
/// it stands — a run's pictures are read at the paths its names were found
/// at — and, as they are measured, what their sizes leave of it.
final class _NamesRead {
  _NamesRead(this.names, {required this.moves});

  final NamesByBundle names;

  /// The [ImportBundles.moves] they were read at.
  final int moves;

  /// Each listed picture's run once every picture of it is measured, by its
  /// pool key.
  final Map<String, PictureRun?> measuredRuns = {};
}

/// Which question the 「옵션」 column asks a row.
enum _OptionAsked {
  /// A Photoshop document's: its layers kept, or merged.
  psd,

  /// A movie's with a sound: picture and sound, picture, or sound.
  sound,

  /// A picture's (F-429): what kind of layer it comes in as — an image for
  /// ONE picture until someone picks another ([LayerKind.bornOfOnePicture]),
  /// and as far as its pictures allow.
  kind,
}

/// The Into answer a SOUND gives: the track's SE rows, by their own rule.
final class _SoundOnSeRows {
  const _SoundOnSeRows();

  /// What its popup row is keyed by.
  @override
  String toString() => 'se-rows';
}

/// The Into answer of pictures a row that is there has blank cels for: those
/// cels ([BlankCelsSpot]).
final class _IntoBlankCels {
  const _IntoBlankCels();

  /// What its popup row is keyed by.
  @override
  String toString() => 'blank-cels';
}

/// The Into answer of a file that only registers: the media pool, placed
/// nowhere ([ImportFileSettings.intoPool]).
final class _IntoThePool {
  const _IntoThePool();

  /// What its popup row is keyed by.
  @override
  String toString() => 'pool';
}

/// The Into answer of a settings row answered 「제외」: nowhere
/// ([_SettingsRowsOfTheWindow]).
final class _LeftOut {
  const _LeftOut();

  /// What its popup row is keyed by.
  @override
  String toString() => 'left-out';
}

/// What the preview shows of a row: the file, the pictures it pages through
/// when it brings several, whether it opens as a sound, and the span —
/// which the preview's IN/OUT change only where [editable].
typedef _Shown = ({
  String? path,
  List<String>? run,
  bool sound,
  int inFrame,
  int? outFrame,
  bool editable,
});

class _ImportDialogState extends State<ImportDialog> {
  final List<String> _files = [];

  /// The pictures of the numbered runs set apart ([_setApart]), each by
  /// its pool key, to the row its run stood as.
  final Map<String, String> _apartFrom = {};

  /// The pictures set apart that were not handed in: listed for their run,
  /// and gone from the list again with it ([_setTogether]).
  final Set<String> _listedForApart = {};

  /// What a run's row answered when its run was set apart — its span, its
  /// fit, its label — answered again when it is set together.
  final Map<String, _RowAnswers?> _answeredTogether = {};

  /// Whether [path]'s row only REGISTERS — its 넣을 곳 is 「미디어」 — as
  /// its row answers ([ImportFileSettings.intoPool]), unless the context
  /// answered: a pool's door registers every row ([ImportDialog.poolOnly],
  /// 08-14), and a file the pool already holds has nothing left to
  /// register, so it is placed (유저 2026-09-11: 「미디어풀에 있던걸 타임라인
  /// 등 드래그앤드롭할때는 플레이스의 풀을 비활성화」).
  ///
  /// Read from the row's own answer, not from [_settingsFor]: what a row
  /// resolves to depends on this ([_runOf] among it).
  ///
  /// ⚠️The planner's [ImportDestination] still answers only WHERE a
  /// placement goes — registering without placing is not a place, and a
  /// third value there would be one every switch over the enum had to
  /// learn to ignore (08-12). So the row holds the two questions apart.
  ///
  /// A bundle has said it for the rows in it: the media pool's registers them
  /// all, held already or not, and no other's does (I-233).
  bool _registersOnly(String path) =>
      widget.poolOnly ||
      _answersFor(path).intoPool &&
          (_bundles.of(path) != null || _poolAnswers(path));

  /// Whether 「미디어」 is still an answer for [path]: a file the pool does
  /// not hold — one it holds has nothing left to register, so it is placed
  /// (09-11, above).
  bool _poolAnswers(String path) => _poolEntryFor(path) == null;

  /// Whether [path]'s row is placed somewhere — every question but the
  /// pool's changes meaning with it, per row.
  bool _placing(String path) => !_registersOnly(path);

  /// Whether [path]'s row goes in the cut of the timesheet that came with it
  /// ([_SheetRowsOfTheWindow.cutOfPictures]): a picture that comes in as a
  /// new layer, where no drop and no bundle said which cut's.
  bool _followsItsSheet(String path) =>
      _bundles.of(path) == null &&
      _placing(path) &&
      _placesPicture(path) &&
      _answeredSpot == null &&
      _settingsFor(path).into == ImportDestination.activeCutLayer;

  /// Whether a placement has a cut to land a new layer in: the open one.
  bool get _hasCutToPlaceIn => widget.session.activeCutOrNull != null;

  /// One answer set per FILE. The window used to hold one for the whole
  /// batch and be wrong about at least one file most of the time.
  final Map<String, _RowAnswers> _settings = {};

  /// The colour label [path]'s row wears: what its name says, with what was
  /// done to that by hand.
  LayerMark _labelOf(String path) {
    final named = _labelSaidOf(path);
    return _settings[path]?.label(named) ?? named;
  }

  /// The rows selected — a cell press inside them speaks for all of them —
  /// swept as the layer rail's are ([ImportFileTable]; 🗣️H91).
  final RowSpanSelection<String> _picked = RowSpanSelection<String>(
    ValueNotifier<List<String>>(const []),
  );

  /// The row stood on: the one the preview shows (H91: 「선 줄 하나만
  /// 미리보기」).
  String? _standing;

  /// How wide the list is once the splitter has moved it — null until then,
  /// which means 「wide enough for its columns and a readable name」.
  ///
  /// It was a fixed 420px, and the fixed columns took 368 of it: the name
  /// got 20px and did not show at all (유저 2026-09-11: 「이름은
  /// 표시도안되고. 제대로 효율좋게 하자」).
  double? _tableWidth;

  /// The copies in this run's room this window reads ([SessionScratch.
  /// isOpenedCopy]) — the ones it read documents through, files the picker
  /// handed over with no filesystem path (PICK-7, Drive on Android), each
  /// brought in under the document's own name; and the photos a phone's
  /// photo library or camera handed over (I-189), moved in as such copies
  /// before the door ([PhotoPicker]).
  ///
  /// 🗣️유저 2026-09-27: 「안한것 다 해줘. 임포트 드라이브로 할때라던가」.
  /// Such a file is CARRIED — its copy goes with the run, so there is
  /// nothing lasting to point at ([importModeAllowed]) — and the copy is let
  /// go of when a pick replaces it or the window closes: by then the staged
  /// bytes are the project's, and a second copy that stays is what 유저
  /// 08-27 refused (「사본 남으면 진짜 용서안할게」).
  final Set<String> _intakeCopies = {};

  /// Whether [path] will still be where it is when the project opens next:
  /// no copy in this run's room will.
  bool _lasting(String path) => !SessionScratch.isOpenedCopy(path);

  /// Where [path]'s pictures land in the cut they go in, when that is
  /// answered: in the blank cels they fill, or where the drop said — which
  /// says nothing of what stands in a bundle.
  ImportLayerSpot? _spotOf(String path) {
    final drop = _bundles.of(path) == null ? widget.spot : null;
    return _celsItDraws(path) ?? drop;
  }

  /// The cels [path]'s pictures come in as the drawings of, where they make no
  /// row of their own.
  ImportLayerSpot? _celsItDraws(String path) =>
      _answersFor(path).fillsBlankCels ? _celsFor(path) : null;

  /// The cels [path]'s pictures would be the drawings of: blank ones that are
  /// there, or a timesheet's that comes in with them.
  ImportLayerSpot? _celsFor(String path) =>
      _blankCelsFor(path) ?? (_besideOthers ??= _piecesBesideOthers())[path];

  /// The answers [path]'s row was given, but for its label ([_labelOf]) — an
  /// untouched one's its seed's ([_seedFor]).
  ImportFileSettings _givenTo(String path) =>
      _settings[path]?.settings ?? _seedFor(path);

  /// The answers [path]'s row holds — [_givenTo] it, but for what its bundle
  /// has said for it — not yet as they stand ([_settingsFor]).
  ImportFileSettings _answersFor(String path) {
    final given = _givenTo(path);
    return switch (_bundles.of(path)?.kind) {
      null => given,
      ImportBundleKind.media => given.copyWith(intoPool: true),
      ImportBundleKind.newProject => given.copyWith(
        into: ImportDestination.newProject,
        intoPool: false,
      ),
      ImportBundleKind.cut || ImportBundleKind.folder => given.copyWith(
        into: ImportDestination.activeCutLayer,
        intoPool: false,
      ),
    };
  }

  /// The bundles, and which rows stand in which.
  ImportBundles get _bundles => _bundleRows.bundles;

  /// The bundles' own lines.
  late final _BundleRowsOfTheWindow _bundleRows = _BundleRowsOfTheWindow(this);

  /// The cut [path]'s row goes in, of those there are: its bundle's, or the
  /// open one — null for one that is made for it.
  Cut? _cutItGoesIn(String path) => switch (_bundles.of(path)) {
    final bundle? when bundle.kind == ImportBundleKind.cut =>
      _sheetRows.seats.cutOfBundle(bundle).own,
    ImportBundle(kind: ImportBundleKind.newProject || ImportBundleKind.media) =>
      null,
    _ => widget.session.activeCutOrNull,
  };

  /// The blank cels of the open cut [path]'s pictures fill
  /// ([_wouldFill]) — where no others that come in do. Asked wherever they
  /// go: a row sent to a new cut may be sent back.
  BlankCelsSpot? _blankCelsFor(String path) =>
      (_wantingBlankCels ??= BlankCelsWanted(
        {for (final each in _listedFiles) each: ?_wouldFill(each)},
        comesToFill: (each) =>
            _fileComesIn(each) && _answersFor(each).fillsBlankCels,
      )).spotOf(path);

  /// Who fills what ([_blankCelsFor]), as the rows stand — read once a look,
  /// for every row of the table asks it.
  BlankCelsWanted<String>? _wantingBlankCels;

  /// The rows whose pictures are more cels of one another piece of their run
  /// brings ([PiecesOfARow]) — read once a look, as [_wantingBlankCels] is.
  Map<String, CelsBesideSpot>? _besideOthers;

  Map<String, CelsBesideSpot> _piecesBesideOthers() {
    final runs = <List<RunPicture>, Map<String, PicturesOfARow>>{};
    for (final path in _listedFiles) {
      if (_namedRunOf(path) case final run?) {
        if (_onColumnsOfASheet(path) case final pictures?) {
          (runs[run.pictures] ??= {})[path] = pictures;
        }
      }
    }
    final beside = <String, CelsBesideSpot>{};
    for (final run in runs.values) {
      final pieces = PiecesOfARow(
        {for (final MapEntry(:key, :value) in run.entries) key: value.frames},
        comesIn: _fileComesIn,
        joins: (piece) => _answersFor(piece).fillsBlankCels,
      );
      for (final piece in run.keys) {
        if (pieces.bringerOf(piece) case final bringer?) {
          beside[piece] = CelsBesideSpot(bringer, row: run[bringer]!.row);
        }
      }
    }
    return beside;
  }

  /// [path]'s pictures as they are named ([_framesNamedBy]), where they come in
  /// as the frames of a row in a cut that is there or its bundle's, and a
  /// timesheet that comes in with them has any of them on a column — by the
  /// name the files say, as [_onAColumn] asks it.
  ///
  /// ⚠️By the answers the row was given ([_answersFor]): as it stands
  /// ([_settingsFor]) asks in turn whose cels it draws.
  PicturesOfARow? _onColumnsOfASheet(String path) {
    final run = _bringsCels(path) && !_answersFor(path).into.makesItsCut
        ? _runOf(path)
        : null;
    if (run == null) {
      return null;
    }
    final pictures = _framesNamedBy(path);
    final name = _namesOf(path).rowOf(run);
    return _sheetRows.written.drawsSomeOf(path, name, pictures.frames)
        ? pictures
        : null;
  }

  /// Whether [path]'s pictures may be the cels of a row: placed, where no drop
  /// says, and not as the layers of a stack.
  bool _bringsCels(String path) =>
      _placing(path) &&
      _answeredSpot == null &&
      mediaAssetKindForPath(path) == MediaAssetKind.image &&
      !(importPathIsPsd(path) && _answersFor(path).psd == PsdPlaceMode.expand);

  /// Lets go of what was read of who draws whose cels.
  void _readTheCelsAnew() {
    _wantingBlankCels = null;
    _besideOthers = null;
  }

  /// The row of the cut they go in whose blank cels [path]'s pictures are the
  /// drawings of ([rowOfTheBlankCelsOf]), and what they are there — where
  /// they are a run or a picture that says its number, no drop put them
  /// elsewhere, and no timesheet comes in with them to be laid on a row of
  /// theirs.
  PicturesOfBlankCels? _wouldFill(String path) {
    final cut = _cutItGoesIn(path);
    if (cut == null || !_bringsCels(path) || _sheetRows.anyToLayWith(path)) {
      return null;
    }
    final pictures = _framesNamedBy(path);
    final said = _namesOf(path).label;
    final row = pictures.frames.isEmpty
        ? null
        : rowOfTheBlankCelsOf(
            pictures,
            said: said,
            rows: cut.layers.where(layerTakesPlacedFrames),
            holdsAPicture: (layer, cel) =>
                widget.session.layerStack.celHoldsAPicture(cut, layer, cel),
          );
    return row == null
        ? null
        : (row: row, pictures: (frames: pictures.frames, said: said));
  }

  /// The row [path]'s pictures are called as, and the frame each one it
  /// brings is there — none for a picture whose name says no number.
  PicturesOfARow _framesNamedBy(String path) {
    final answers = _answersFor(path);
    final run = _runOf(path);
    if (run == null) {
      final names = _namesOf(path);
      final (:row, :frame) = names.inWork(names.work, mark: _labelOf(path));
      return (row: row, frames: [?frame]);
    }
    final span = importRunSpan(answers, run.pictures.length);
    return (
      row: _rowNameOf(
        path,
        run: run,
        mark: _labelOf(path),
        letters: _letters,
      ),
      frames: [
        for (final picture in run.pictures.sublist(span.first, span.last + 1))
          picture.frame,
      ],
    );
  }

  /// What each row answers while [_asTheyStand] runs, by its key.
  Map<String, ImportFileSettings>? _settled;

  /// What [read] makes of the rows, each row's settings worked out once in
  /// it: a column is as wide as its widest cell, so measuring the table asks
  /// every row by every column.
  ///
  /// ⛔Kept no longer than that: an import changes the project under the
  /// window as it goes, and what a row answers with it ([_keepingEntryOf]).
  T _asTheyStand<T>(T Function() read) {
    _settled = {};
    try {
      return read();
    } finally {
      _settled = null;
    }
  }

  /// The answers [path]'s row holds as they stand.
  ImportFileSettings _settingsFor(String path) => switch (_settled) {
    final settled? => settled[path] ??= _settingsOf(path),
    null => _settingsOf(path),
  };

  ImportFileSettings _settingsOf(String path) {
    ImportDialog.debugSettingsWorkedOut += 1;
    final kind = mediaAssetKindForPath(path);
    final resolved = resolvedImportSettings(
      _answersFor(path),
      kind: kind,
      isPsd: importPathIsPsd(path),
      placing: _placing(path),
      hasActiveCut:
          _hasCutToPlaceIn ||
          _bundles.of(path)?.kind == ImportBundleKind.cut,
      lasting: _lasting(path),
      spot: _spotOf(path),
      runLength: _runOf(path)?.pictures.length,
      inABundle: _bundles.of(path) != null,
    ).copyWith(intoPool: _registersOnly(path), mark: _labelOf(path));
    // A file the pool already holds has answered the pool's question: the
    // window does not ask it again, and no answer pressed here stands in
    // for the pool's (유저 2026-09-11, 미디어 배치 라운드: 「풀에서
    // 가져올때는 가 로 하자」 — 다시 묻지 않는다).
    final pooled = _keepingEntryOf(path, resolved);
    return pooled == null
        ? resolved
        : resolved.copyWith(
            mode: pooled.carried
                ? ImportFileMode.keepInside
                : ImportFileMode.reference,
          );
  }

  /// The pool's entry for [path], or null for a file the pool has not seen.
  MediaAsset? _poolEntryFor(String path) => _poolEntryIn(widget.session, path);

  /// [session]'s pool entry for [path] — null for a file it has not seen.
  static MediaAsset? _poolEntryIn(EditorSessionManager session, String path) =>
      session.repository.requireProject().mediaAssetByPath(path);

  /// The pool entry that has answered how [path] is kept, by [settings]:
  /// this project's — for a file the door handed in, bound for a new
  /// project, none: that pool holds nothing yet (I-156). A row of the
  /// pool's own takes what the pool keeps of it wherever it goes
  /// ([_isThePools]): kept inside, it is kept inside the new project too,
  /// and a reference points at the same file from there (유저 2026-12-29:
  /// 「품은파일로 새 프로젝트 만들때 참조로 만드는건 불가능하게」).
  MediaAsset? _keepingEntryOf(String path, ImportFileSettings settings) =>
      _landsInANewProjectBy(path, settings) && !_isThePools(path)
      ? null
      : _poolEntryFor(path);

  /// Whether [path] is a row the pool handed in ([ImportDialog.
  /// initialPaths]): what comes in of it is what the pool keeps, whether it
  /// lands here (유저 2026-09-11: 「풀에서 가져올때는 가 로 하자」) or in a
  /// new project (🗣️I-156-Q5, 유저 2026-11-04: 「품은 데이터를 옮겨 품는다」,
  /// 「품은거는 항상 뭘하든 품은 데이터를 읽는것임」).
  ///
  /// ↩️Bound for a new project, a row was the file at its path, whoever
  /// handed it in — so one whose original was gone showed nothing and made
  /// nothing, and one whose original had changed since brought the change
  /// (a-pool-file-goes-into-a-new-project, 2026-12-29).
  bool _isThePools(String path) =>
      _heldByTheApp.contains(path) && _poolEntryFor(path) != null;

  /// [ImportDialog.initialPaths], to be asked of by every row.
  late final Set<String> _heldByTheApp = {...widget.initialPaths};

  /// The pool entry that has answered how [path] is kept, as its row stands
  /// ([_keepingEntryOf]).
  MediaAsset? _keepingEntryFor(String path) =>
      _keepingEntryOf(path, _settingsFor(path));

  /// Whether [path]'s row lands its file in a NEW PROJECT — one of its own
  /// ([importLandsInANewProject], I-156), or its bundle's (I-233), where a
  /// sound lands as the pictures it came with do.
  bool _landsInANewProject(String path) =>
      _landsInANewProjectBy(path, _settingsFor(path));

  bool _landsInANewProjectBy(String path, ImportFileSettings settings) =>
      _bundles.of(path)?.kind == ImportBundleKind.newProject ||
      importLandsInANewProject(
        kind: mediaAssetKindForPath(path),
        settings: settings,
        placing: _placing(path),
      );

  /// Whether the press carries [path] anew ([MediaPool.carryAnew]): a file
  /// the door handed in — picked or dropped, not a pool row
  /// ([ImportDialog.initialPaths]) — at a path the pool carries, and placed
  /// in THIS project: a new project takes its own (I-156). Until the press,
  /// the window reads the file itself, so what it shows is what comes in
  /// ([_readsTheFileItself]).
  ///
  /// 🗣️F-550-Q3 (유저 2026-11-04: 「새로 받는다」 — 「미리보기는 고른 파일을
  /// 보인다」). A pool row stays the pool's (유저 2026-09-11: 「풀에서
  /// 가져올때는 가 로 하자」).
  ///
  /// [row] is the row that brings it, where [path] is another picture of
  /// that row's run: picked with it, as the one that was pointed at is.
  bool _takesAnew(String path, {String? row}) =>
      !_heldByTheApp.contains(row ?? path) &&
      (_poolEntryFor(path)?.carried ?? false) &&
      !_landsInANewProject(row ?? path);

  /// Whether what comes in of [path] is the file itself rather than this
  /// project's copy: a file the press takes anew ([_takesAnew]), and one
  /// the door handed in that lands in a new project, which holds no copy
  /// (I-156). What a row of the pool's own brings is the pool's
  /// ([_isThePools]).
  ///
  /// [row] is the row that brings it, where [path] is another picture of
  /// that row's run.
  bool _readsTheFileItself(String path, {String? row}) =>
      !_isThePools(row ?? path) &&
      (_takesAnew(path, row: row) || _landsInANewProject(row ?? path));

  /// Where the window reads the bytes of [path], a file [row] brings: the
  /// file itself where that is what comes in ([_readsTheFileItself]), the
  /// project's copy first otherwise.
  HoldMediaBytes _holdBytesFor(String? row) =>
      (path) => _readsTheFileItself(path, row: row)
      ? widget.session.projectFile.holdFileBytes(path)
      : widget.session.projectFile.holdMediaBytes(path);

  /// Where the window reads the bytes of [path], a row's own file.
  Future<HeldMediaBytes> _holdBytes(String path) => _holdBytesFor(null)(path);

  /// The window's own conforms of the files it reads themselves
  /// ([AudioConformStore.ofTheFilesThemselves]) — made at the first one.
  AudioConformStore? _filesOwnSounds;

  /// The conforms [path]'s sound is read from, as [_holdBytes] reads its
  /// bytes.
  AudioConformStore _soundsOf(String path) => _readsTheFileItself(path)
      ? (_filesOwnSounds ??= widget.session.audioConformStore
            .ofTheFilesThemselves())
      : widget.session.audioConformStore;

  /// How this window names [path] — in its title, its rows and the
  /// warnings it gives about the file: as the pool shows it (F-376).
  String _shownName(String path) =>
      widget.session.repository.requireProject().shownNameOfMedia(path);

  /// What [says] of the file at [path], put on [tally] — the file named
  /// as this window names it ([_shownName]).
  void _warnOf(
    _ImportTally tally,
    String path,
    String Function(String name) says,
  ) {
    final name = _shownName(path);
    tally.warnOf(name, says(name));
  }

  void _setSettings(
    Iterable<String> paths,
    ImportFileSettings Function(ImportFileSettings) change, {
    LayerMarkEdit? label,
  }) {
    // A row answers for the files it brings ([_fileRows]): sent to the
    // pool, each of them is a file of the pool's again, and a row of its
    // own — as it was handed in.
    final rows = _fileRows;
    final answering = {
      for (final path in paths) ...[path, ...?rows[path]],
    };
    _answering(answering, () {
      for (final path in answering) {
        final before = _settings[path]?.label ?? (read) => read;
        _settings[path] = (
          settings: change(_givenTo(path)),
          label: label == null ? before : (read) => label(before(read)),
        );
      }
    });
  }

  /// [change] made to what the rows at [keys] answer.
  ///
  /// An answer that moves where the window reads a row — this project's
  /// copy, or the file itself for a row bound for a new project (I-156) —
  /// has its size read again from there: what it shows is what comes in.
  void _answering(Iterable<String> keys, VoidCallback change) {
    final readItself = {
      for (final key in keys)
        if (_ownKindOf(key) == null) key: _readsTheFileItself(key),
    };
    setState(change);
    _bundleRows.look();
    for (final MapEntry(key: path, value: itself) in readItself.entries) {
      if (_readsTheFileItself(path) != itself) {
        _facts.remove(normalizedMediaPath(path));
        _readFacts(path);
      }
    }
  }

  /// 🐛ONE SEED FOR READING AND WRITING ([seedImportSettings]). A row's
  /// first answer used to start from the class's blank default instead, so
  /// pressing Bake on a movie also turned its Link into Keep — one column
  /// changed under a press in another.
  ImportFileSettings _seedOf(String path) => seedImportSettings(
    kind: mediaAssetKindForPath(path),
    spot: widget.spot,
  );

  /// What an untouched row of [path] answers: [_seedOf], with the span, the
  /// fit and the kind of one picture the pool entry's PRESET says when the
  /// pool holds [path] ([MediaPreset]) — a placement copies its file's
  /// preset as it is made, and the row is where the window asks what the
  /// placement is.
  ImportFileSettings _seedFor(String path) {
    final seed = _seedOf(path);
    final preset = _poolEntryFor(path)?.preset;
    return preset == null
        ? seed
        : seed.copyWith(
            inFrame: preset.inFrame,
            outFrame: preset.outFrame,
            fit: preset.fit,
            pictureKind: preset.pictureKind,
          );
  }

  /// The colour label [path]'s row starts with: the one its names say
  /// (🗣️H96: 「s를 작감으로 한다던가 우리가 알아낸 규칙으로 기본값」 —
  /// [PickedFileNames.label]) — and where they say none, a run's that a
  /// timesheet coming in with it has on its 동화 column more than on its 원화
  /// one ([_SheetRowsOfTheWindow.blockOf]), 동화.
  ///
  /// The label is what its sheet is laid by ([RowsUnderASheet]), so where a
  /// run is to go is said here, on its row, and changed here.
  LayerMark _labelSaidOf(String path) {
    final names = _namesOf(path);
    // By its names: whether it is placed is the row's own answer. A
    // picture set apart from its run is a picture of its own.
    final run = names.label != LayerMark.none || _isApart(path)
        ? null
        : names.run ?? _columnsOnePictureOf(path);
    if (run == null) {
      return names.label;
    }
    return switch (_sheetRows.written.blockOf(
      path,
      names.rowOf(run),
      run.pictures,
    )) {
      final DigitalSheetBlock block when block == DigitalSheetBlock.cell =>
        block.bornLabel,
      _ => names.labelInARun,
    };
  }

  /// What the row of [path]'s [run] is called, wearing [mark], in a work that
  /// reads a correction by [letters].
  String _rowNameOf(
    String path, {
    required PictureRun run,
    required LayerMark mark,
    required ReviseLetters letters,
  }) => _namesOf(path).inWork(letters, mark: mark, run: run).row;

  /// The file names of each folder a picked picture lives in, read ONCE.
  final Map<String, List<String>?> _folderNames = {};

  /// What the names of the files handed in say ([_NamesRead]). Null, to be
  /// read anew, when a file is handed in ([_handIn]) or what they are read by
  /// has changed ([_readRunsAgain]).
  _NamesRead? _namesRead;

  /// [_namesRead], by the letters the work reads a correction by now —
  /// settings that come in with the files can change them — and by the bundle
  /// each file stands in now.
  _NamesRead get _names {
    final read = _namesRead;
    final work = _letters;
    return read != null &&
            read.names.work == work &&
            read.moves == _bundles.moves
        ? read
        : _namesRead = _NamesRead(
            NamesByBundle(
              _files,
              bundleOf: (path) => _bundles.of(path)?.id,
              work: work,
              listedIn: _onlyPicked ? (_) => null : _namesIn,
            ),
            moves: _bundles.moves,
          );
  }

  /// [path]'s run as the pictures beside it name it
  /// ([PickedFileNames.run]).
  PictureRun? _namedRunOf(String path) => _namesOf(path).run;

  /// Where [picture] of [path]'s run stands.
  String _runPicturePath(String path, RunPicture picture) =>
      _namesOf(path).among.at[picture.file]!;

  /// What [path]'s names say ([_names]).
  PickedFileNames _namesOf(String path) => _names.names.of(path);

  /// The names of the files [folder]'s rows can run with, read once
  /// ([_folderNames]): what lies there — and, for a row of the pool's own
  /// that the project keeps inside ([_comesFromInside]), what it keeps from
  /// there, whatever lies there now (🗣️유저 2026-11-04: 「품은파일인데
  /// 원본경로로 무언가를 판단하는게있다면 싹다개선」). ↩️The folder was listed
  /// for those too: a kept picture's run was gone with its folder.
  List<String>? _namesIn(String folder) =>
      _folderNames.putIfAbsent(folder, () {
        final from = normalizedMediaPath(folder);
        final kept = _keptInside();
        final rows = _files.where((row) => _folderOf(row) == from).toList();
        bool isInside(String row) => _comesFromInside(row, kept);
        return {
          if (!rows.every(isInside))
            ...?filesListedHere(folder)?.map(mediaFileName),
          if (rows.any(isInside))
            for (final path in kept.keys)
              if (_folderOf(path) == from) mediaFileName(path),
        }.toList();
      });

  static String _folderOf(String path) =>
      normalizedMediaPath(File(path).parent.path);

  /// The files this project keeps inside, by their pool paths.
  Map<String, MediaAsset> _keptInside() => {
    for (final asset in widget.session.mediaPool.mediaAssets)
      if (asset.carried) asset.path: asset,
  };

  /// Whether [row] is one of the pool's own ([_isThePools]) that the project
  /// keeps inside — one of [kept] ([_keptInside]).
  bool _comesFromInside(String row, Map<String, MediaAsset> kept) =>
      _heldByTheApp.contains(row) &&
      kept.containsKey(normalizedMediaPath(row));

  /// [paths] listed as files handed in, each asked of ([_probe]) once all
  /// of them are: a picture runs with the ones handed in beside it
  /// ([NamesByBundle]), so the runs read before them are read again. They stand
  /// in the bundle [into] — one that is listed already, where it does.
  void _handIn(Iterable<String> paths, {int? into}) {
    _bundles.put(paths.where((path) => !_files.contains(path)).toList(), into);
    _files.addAll(paths);
    _namesRead = null;
    paths.forEach(_probe);
  }

  /// Every listed picture's run read again after [change] to what they are
  /// read by, as files handed in have theirs ([_handIn]) — its sizes are
  /// already read, but for the ones a run grown back takes in.
  void _readRunsAgain(VoidCallback change) {
    setState(() {
      change();
      _namesRead = null;
    });
    _files.forEach(_probeRun);
  }

  /// The numbered run [path] is part of, when its row is placed — null for
  /// a file in none: the run stops where the size changes
  /// ([sameSizeRunOf]). While its pictures are still being measured
  /// ([_probeRun]) it is the run their names say ([_namedRunOf]), and the
  /// row says it is being read ([_rowReading]).
  ///
  /// 🗣️I-76 (유저 2026-10-06): 「A1 임포트하면 A2,A3같은 파일들 인식해서」 ·
  /// F-392 (10-17): 「그냥 A면 이라는거 없이 숫자면 연속되도록」 · 「중간에
  /// 해상도 다른거만나면 항목으로서 독립시키도록」.
  ///
  /// 🗣️F-678 (유저 2026-12-09): 「묶음이 아직 들어오기 전이면 그 줄에
  /// 로딩창 표시하는게 투명한듯. 지금은 다 들어오기 전까지 항목 비어잇고
  /// 미리보기창만 로딩창돌아감」. ↩️Null while measured, and its row stood
  /// as none (F-637): a row that stood as one picture and again as its run
  /// stood twice — standing as its names say from the first, it stands once
  /// unless a size cuts the run.
  ///
  /// A picture in none is a run of its own where a digital timesheet that
  /// comes in with it has it on a column ([_SheetRowsOfTheWindow.draws]) —
  /// the column's one drawing.
  PictureRun? _runOf(String path) {
    if (!_placing(path) || _isApart(path)) {
      return null;
    }
    return _numberedRunOf(path) ?? _columnsOnePictureOf(path);
  }

  PictureRun? _columnsOnePictureOf(String path) {
    final alone = _namesOf(path).alone;
    return alone != null && _onAColumn(path, alone, alone.pictures)
        ? alone
        : null;
  }

  /// Whether a timesheet that comes in with [path] has [pictures], of its
  /// [run], on a column — by the name the FILES say, the letters of a
  /// correction in it: a column's A is drawn on A1 · A2, and A1s · A2s
  /// correct them.
  bool _onAColumn(String path, PictureRun run, List<RunPicture> pictures) =>
      _sheetRows.written.draws(
        path,
        _namesOf(path).rowOf(run),
        pictures,
      );

  /// The letters the work these files come into reads a correction by.
  ReviseLetters get _letters =>
      widget.session.projectSettings.labelWords.letters;

  /// [_letters] as the rows on screen were read by them — taken as the
  /// window opens ([initState]): read at the first change instead, it would
  /// be the letters changed to.
  late ReviseLetters _lettersShown;

  /// The work changed: the rows are read again where its letters did — from
  /// 「색 라벨 설정」, over this window, or a suffix kept here. Their runs
  /// too: letters that say a correction are not a cel's slipped in.
  void _workChanged() {
    if (_letters != _lettersShown) {
      _readRunsAgain(() => _lettersShown = _letters);
    }
  }

  /// The suffix the next correction picked is to be known by, while the
  /// open label list's switch says so ([suffixMemoryRow]).
  final ValueNotifier<String?> _suffixKept = ValueNotifier<String?>(null);

  /// What the label list of [path]'s row asks with the label — its switch
  /// off as the list opens.
  List<PanelFlyoutEntry> _labelListHead(String path) {
    _suffixKept.value = null;
    return [
      suffixMemoryRow(
        said: correctionLettersIn(mediaFileName(path), _letters),
        kept: _suffixKept,
      ),
    ];
  }

  /// The run [path] is part of by the names around its number, as far as
  /// its pictures' sizes hold ([sameSizeRunOf]).
  PictureRun? _numberedRunOf(String path) {
    final key = normalizedMediaPath(path);
    final measured = _names.measuredRuns;
    if (measured.containsKey(key)) {
      return measured[key];
    }
    final named = _namedRunOf(path);
    if (named == null) {
      return null;
    }
    final among = _namesOf(path).among;
    // From the last: they are read in this order ([_probeRun]), so it is the
    // one that says at once that a run is not measured yet.
    if (!among.keysOf(named).reversed.every(_pictureSizeRead)) {
      return named;
    }
    return measured[key] = sameSizeRunOf(
      named,
      mediaFileName(path),
      (file) => _pictureSizeOf(normalizedMediaPath(among.at[file]!)),
    );
  }

  /// The pictures of [path]'s run its span keeps — the run's IN/OUT,
  /// picked on the preview ([ImportFileSettings.runIn]) — or null for a
  /// file in none.
  List<RunPicture>? _runKeptOf(String path) {
    final run = _runOf(path);
    if (run == null) {
      return null;
    }
    final span = importRunSpan(_settingsFor(path), run.pictures.length);
    return run.pictures.sublist(span.first, span.last + 1);
  }

  /// The files [path]'s row brings: the pictures its span keeps of a
  /// numbered run ([_runKeptOf]), or its own alone.
  List<String> _filesOf(String path) => switch (_runKeptOf(path)) {
    final kept? => [
      for (final picture in kept) _runPicturePath(path, picture),
    ],
    null => [path],
  };

  /// [path]'s run when its span keeps two pictures or more, or the one
  /// picture of a timesheet's column: they come in as one layer's frames.
  /// Any other one comes in alone ([_placeRun]).
  PictureRun? _togetherRunOf(String path) {
    final run = _runOf(path);
    final kept = _runKeptOf(path);
    return run == null || kept == null
        ? null
        : kept.length > 1 || _onAColumn(path, run, kept)
        ? run
        : null;
  }

  /// Every picture of [path]'s run, in order — what the preview pages
  /// through — or null for a file in none.
  List<String>? _runFilesOf(String path) {
    final run = _runOf(path);
    return run == null
        ? null
        : [
            for (final picture in run.pictures)
              _runPicturePath(path, picture),
          ];
  }

  /// What the window asks of a file the moment it is listed: whether its
  /// movie has a sound ([_movieSound]), its size in pixels and how many
  /// pictures it holds ([_facts]), and the sizes of the pictures it runs
  /// with ([_probeRun]).
  void _probe(String path) {
    _probeMovieSound(path);
    _readFacts(path);
    _probeRun(path);
  }

  /// The size of every picture [path] runs with by name ([_namedRunOf]),
  /// asked in the one line of reads — its run stops where the size changes
  /// ([_runOf]), and a press of Import waits for them ([_placeFiles]).
  ///
  /// ⚠️Once a run, for whichever of its pictures are listed: 🐛each of 800
  /// asked for all 800, a wait in the line for every one (2026-12-23).
  void _probeRun(String path) {
    final run = _namedRunOf(path);
    if (run == null) {
      return;
    }
    if (_askedFor[run] case final listed?) {
      listed.add(path);
      return;
    }
    final listed = _askedFor[run] = [path];
    for (final picture in run.pictures) {
      _readRunSize(
        _runPicturePath(path, picture),
        row: path,
        wanted: () => listed.any(_files.contains),
      );
    }
  }

  /// The pictures handed in that each run's sizes were asked for by
  /// ([_probeRun]).
  final Expando<List<String>> _askedFor = Expando();

  /// The size of each picture a run is measured by ([_probeRun]), read
  /// alone off the front of its file ([ImportDialog.readSize]), by pool key
  /// — null for one that could not be read. A listed file's own size is
  /// its [_facts] too.
  ///
  /// 🗣️F-637 (2026-12-02): the run's row stands once these are in, so they
  /// are never the whole-file reads [_facts] are — the count of pictures
  /// those read is the listed file's alone to need.
  final Map<String, CanvasSize?> _runSizes = {};

  /// The size of [path], a picture [row] runs with, read in its turn in the
  /// line of reads, while [wanted].
  void _readRunSize(
    String path, {
    required String row,
    required bool Function() wanted,
  }) {
    final key = normalizedMediaPath(path);
    _inLine(() async {
      if (!mounted || _pictureSizeRead(key) || !wanted()) {
        return;
      }
      final size = await ImportDialog.readSize(path, _holdBytesFor(row));
      if (mounted) {
        _runSizes[key] = size;
        _showFactsSoon();
      }
    });
  }

  /// Whether the size of the picture at pool key [key] is read — alone
  /// ([_runSizes]) or with its file's facts ([_facts]).
  bool _pictureSizeRead(String key) {
    ImportDialog.debugSizesAskedFor += 1;
    return _facts.containsKey(key) || _runSizes.containsKey(key);
  }

  /// The size read of the picture at pool key [key] ([_pictureSizeRead]).
  CanvasSize? _pictureSizeOf(String key) => _facts[key]?.size ?? _runSizes[key];

  /// The row at [key] as the cut of its bundle is measured by it — null for
  /// one that brings no picture. A run is numbered by the names of its files,
  /// one picture alone by its own.
  BundledPictures? _bundledPicturesOf(String key) {
    if (_ownKindOf(key) != null ||
        !_fileComesIn(key) ||
        !_placesPicture(key)) {
      return null;
    }
    final names = _namesOf(key);
    final run = _runOf(key) ?? names.alone;
    return (
      numbered: run?.pictures.length ?? 0,
      onASheet:
          run != null &&
          _sheetRows.written.drawsSomeOf(key, names.rowOf(run), [
            for (final picture in run.pictures) picture.frame,
          ]),
      size: _pictureSizeOf(normalizedMediaPath(key)),
    );
  }

  /// Whether each MOVIE in the batch has a sound, by its pool key — the
  /// conform answers, and the 「소리」 column asks only of a movie with one.
  final Map<String, bool> _movieSound = {};

  void _probeMovieSound(String path) {
    if (mediaAssetKindForPath(path) != MediaAssetKind.video) {
      return;
    }
    final key = normalizedMediaPath(path);
    if (_movieSound.containsKey(key)) {
      return;
    }
    unawaited(
      _soundsOf(key).ensurePeaksFor(key).then((peaks) {
        if (mounted) {
          setState(() => _movieSound[key] = peaks != null);
        }
      }),
    );
  }

  /// Each listed file's facts once they are read ([readMediaFacts]) — its
  /// size at 1:1 and how many pictures it holds — by pool key: null for one
  /// that has none, a sound, or that could not be read. A file not here is
  /// still waiting its turn (F-375). The pictures it runs with are measured
  /// by their size alone ([_runSizes]).
  final Map<String, MediaFacts?> _facts = {};

  /// The reads, ONE AT A TIME in the order the files were listed: a
  /// picture's header is read off its whole file in memory, so a batch read
  /// at once would hold every file of it together.
  Future<void> _factReads = Future<void>.value();

  /// How many reads the line was handed ([_inLine]), and how many of them
  /// are over — what a press that waits for the line counts
  /// ([_placeFiles]).
  int _readsHanded = 0;
  int _readsOver = 0;

  /// Told as each read of the line is over, while a press waits for it.
  VoidCallback? _readEnded;

  /// [read] in its turn in the line of reads ([_factReads]), counted.
  void _inLine(Future<void> Function() read) {
    _readsHanded += 1;
    _factReads = _factReads.then((_) async {
      try {
        await read();
      } finally {
        _readsOver += 1;
        _readEnded?.call();
      }
    });
  }

  /// [path]'s facts read in its turn, while [wanted] — while it is listed,
  /// unless a caller says otherwise.
  void _readFacts(String path, {bool Function()? wanted}) {
    final key = normalizedMediaPath(path);
    _inLine(() async {
      if (!mounted ||
          _facts.containsKey(key) ||
          !(wanted?.call() ?? _files.contains(path))) {
        return;
      }
      final kind = mediaAssetKindForPath(path);
      final facts = kind == null
          ? null
          : await ImportDialog.readFacts(kind, path, _holdBytes);
      if (mounted) {
        _facts[key] = facts;
        _showFactsSoon();
      }
    });
  }

  /// The facts read since the rows last showed them come up together, at
  /// most every [_factsShownEvery]: a batch read one by one would
  /// otherwise rebuild the whole window once a file — the window whose
  /// every press was late (F-373).
  Timer? _factsShowing;
  static const _factsShownEvery = Duration(milliseconds: 200);

  void _showFactsSoon() {
    _factsShowing ??= Timer(_factsShownEvery, () {
      _factsShowing = null;
      if (mounted) {
        setState(() {});
      }
    });
  }

  /// [path]'s row word for its size: nothing until it is read, a dash for
  /// a file with none.
  String _resolutionOf(String path) {
    final key = normalizedMediaPath(path);
    if (!_facts.containsKey(key)) {
      return '';
    }
    final size = _facts[key]?.size;
    return size == null ? '—' : pixelSizeLabel(size.width, size.height);
  }

  /// The project's accumulated audio pull — a movie's preview counts its
  /// frames on the sound's clock, as its placement does.
  ({int numerator, int denominator}) get _projectAudioSpeed =>
      widget.session.repository.requireProject().audioSpeed;

  /// What the settings files handed in bring: a row a setting.
  late final _SettingsRowsOfTheWindow _settingsRows = _SettingsRowsOfTheWindow(
    setState,
  );

  /// What the digital timesheets handed in bring: a row a sheet.
  late final _SheetRowsOfTheWindow _sheetRows = _SheetRowsOfTheWindow(
    setState,
    session: widget.session,
    spot: widget.spot,
    bundles: _bundles,
    pictures: () => [
      for (final path in _comingIn)
        if (_bundles.of(path) == null &&
            _placing(path) &&
            _placesPicture(path))
          (path: path, here: !_landsInANewProject(path)),
    ],
    cutSizeOf: _bundleRows.cutSizeOf,
    registering: widget.poolOnly,
  );

  /// The rows that are no file's, kind by kind, in the table's order.
  late final List<_RowsOfTheirOwn> _ownRows = [
    _bundleRows,
    _sheetRows,
    _settingsRows,
  ];

  /// The kind of [key]'s row, where it is no file's.
  _RowsOfTheirOwn? _ownKindOf(String key) =>
      _ownRows.where((rows) => rows.holds(key)).firstOrNull;

  /// Every row that brings something, by its key: the files, then the sheets
  /// and the settings.
  List<String> get _keysOfRows => [
    ..._listedFiles,
    ..._sheetRows.keys,
    ..._settingsRows.keys,
  ];

  /// Every line of the table by its key, in its order
  /// ([_BundleRowsOfTheWindow.lines]).
  List<String> get _rowKeys => _bundleRows.lines;

  /// The files handed in that stand as rows ([_fileRows]), in their order.
  List<String> get _listedFiles => [..._fileRows.keys];

  /// The files handed in as the table lists them: a row each — and, by
  /// each row, the files handed in that it brings: the other pictures of
  /// the numbered run it is placed with ([_runOf]), which stand as no row
  /// of their own.
  ///
  /// 🗣️F-595 ① (유저 2026-11-15: 「A1부터 A8까지 … 8개 선택해서 드롭해서
  /// 스샷과 같은 동일한것이 생기는 상황이 발생. 그러니 이 경우 하나로
  /// 합쳐지도록. 여러개 중복으로 안생기고」) — a row is its run: A1–A8
  /// handed in together are A1's row, as A1 handed in alone is. A file that
  /// only registers is a file of the pool's, a row of its own whatever run
  /// it is in. ↩️A row each file, and two rows of one run brought one layer
  /// where their cells agreed (`4687d94cb`, 10-10 — a run's rows could
  /// answer apart then).
  ///
  /// 🗣️F-637 (유저 2026-12-02: 「사진1장 임포트시 일단 임포트되고 등록되고
  /// 연결된거 찾고 다시 그에따라 갱신되는데, 등록되는것 자체가 두번일어남.
  /// 그래서 마지막으로 연결된거 찾고 등록되도록. 전플랫폼.」) — a picture its
  /// folder names a run for stands ONCE, as its run: as the run its names
  /// say while that run's pictures are measured ([_runOf]), the row saying
  /// it is being read (🗣️F-678 — [_rowReading]). ↩️It stood at once as
  /// one picture, and stood again as the sizes said — A1 alone, then
  /// 「A1–A5」 a dozen frames on; ↩️then as no row until they were measured.
  Map<String, List<String>> get _fileRows {
    final rows = <String, List<String>>{};
    final bringer = <String, String>{};
    for (final path in _files) {
      if (bringer[normalizedMediaPath(path)] case final row?
          when _placing(path)) {
        rows[row]!.add(path);
        continue;
      }
      final run = _runOf(path);
      rows[path] = [];
      if (run != null) {
        for (final picture in _namesOf(path).among.keysOf(run)) {
          bringer.putIfAbsent(picture, () => path);
        }
      }
    }
    return rows;
  }

  bool _running = false;
  _Said _status = const _Sentence('');

  @override
  void initState() {
    super.initState();
    _wait.status.addListener(_waitChanged);
    _wait.waiting.addListener(_waitChanged);
    _picked.rows.addListener(_pickedChanged);
    _lettersShown = _letters;
    widget.session.addListener(_workChanged);
    _takeIn(
      widget.initialPaths,
      widget.picked,
      widget.folders,
      widget.ownRowTexts,
    );
    widget.inbox?._window = _takenFromTheDoor;
  }

  /// What the one door brings while this window stands ([ImportWindowInbox])
  /// — taken in as what it opened on was.
  Future<void> _takenFromTheDoor(
    List<FolderGrant> picked,
    List<OpenedFolder> folders,
    OwnRowTexts ownRowTexts,
  ) {
    setState(() => _takeIn(const [], picked, folders, ownRowTexts));
    return _closed.future;
  }

  /// Done when the window has gone.
  final Completer<void> _closed = Completer<void>();

  /// The selection moved: its rows and the cells they speak for redraw.
  void _pickedChanged() => setState(() {});

  /// Whether what a folder brings comes in as a bundle of its own — where no
  /// drop said what every file becomes. One on the storyboard's frames says a
  /// new cut and where, which a folder's bundle makes one of.
  bool get _bundlesStand => _answeredSpot == null || widget.spot is NewCutSpot;

  /// Whether what the file at [path] brings is listed.
  bool _alreadyIn(String? path) =>
      _files.contains(path) ||
      _ownRows.any((rows) => rows.files.contains(path));

  /// A bundle for each of [folders], and which of them the files of each go
  /// in — the media pool's, in a window that only registers.
  ///
  /// 🗣️I-233 (유저 2026-12-21): 「폴더열기는 폴더 하나를 폴더타입 컷으로서
  /// 만들어서 들이도록」.
  Map<FolderGrant, int> _bundlesOf(List<OpenedFolder> folders) {
    final into = Map<FolderGrant, int>.identity();
    if (_bundlesStand) {
      for (final (:name, :files, grant: _) in folders) {
        // Opened again, it brings nothing that is not here.
        if (files.every((file) => _alreadyIn(file.path))) {
          continue;
        }
        final bundle = _bundleRows.add(folder: name);
        for (final file in files) {
          into[file] = bundle.id;
        }
      }
    }
    return into;
  }

  /// [paths] and [picked] taken in — what the window opens on, and what the
  /// door brings it after ([_takenFromTheDoor]), by the one law: the files of
  /// each of [folders] in a bundle of its own.
  void _takeIn(
    List<String> paths,
    List<FolderGrant> picked,
    List<OpenedFolder> folders,
    OwnRowTexts texts,
  ) {
    final into = _bundlesOf(folders);
    // A grant's path is taken now, as a path handed in is — the first frame
    // shows the files, not an empty window that fills a frame later. Its
    // token is kept for the run ([_pickedGrants]); a document's bytes come
    // after, under the wait a pick's always came under. A FOLDER's grant is
    // its token alone: the door handed its files in beside it
    // (the one door's `sortOpened`, H93).
    final granted = <int?, List<String>>{};
    for (final grant in picked) {
      if (grant.path case final path? when grant.kind != GrantKind.folder) {
        (granted[into[grant]] ??= []).add(path);
        // A photo the door handed in is a copy in this run's room already
        // (I-189): this window lets go of it, as of a document's copy.
        if (SessionScratch.isOpenedCopy(path)) {
          _intakeCopies.add(path);
        }
      }
    }
    _pickedGrants.addAll([
      for (final grant in picked)
        if (grant.path != null) grant,
    ]);
    final documents = [
      for (final grant in picked)
        if (grant.document != null) grant,
    ];
    final late = <({String path, int? into})>[];
    _handIn(_takeOwnRows(paths, texts, late: late));
    for (final MapEntry(key: bundle, value: files) in granted.entries) {
      _handIn(
        _takeOwnRows(files, texts, late: late, into: bundle),
        into: bundle,
      );
    }
    if (documents.isNotEmpty || late.isNotEmpty) {
      // Once this build is done: the wait they come under redraws.
      unawaited(
        Future<void>.microtask(() async {
          await _takeDocuments(documents, into);
          await _takeLate(late);
        }),
      );
    }
  }

  @override
  void dispose() {
    if (widget.inbox?._window == _takenFromTheDoor) {
      widget.inbox?._window = null;
    }
    _closed.complete();
    widget.session.removeListener(_workChanged);
    _suffixKept.dispose();
    _factsShowing?.cancel();
    // A copy still on its way is stopped: nothing is left to take it.
    _wait.cancel();
    _wait.status.removeListener(_waitChanged);
    _wait.waiting.removeListener(_waitChanged);
    _wait.dispose();
    _picked.rows
      ..removeListener(_pickedChanged)
      ..dispose();
    _step.dispose();
    _intakeCopies.forEach(ProviderDocuments.letGo);
    _filesOwnSounds?.dispose();
    super.dispose();
  }

  /// What the door handed in with the files in [_files] — a pick's grants
  /// — kept until Import runs so the session can record them.
  ///
  /// 🚨 The whole point of PICK-5 arrives here. On Apple a referenced path
  /// is refused after a relaunch unless the app kept the security-scoped
  /// token, and the token exists only for as long as this window holds it
  /// — nothing else in the app ever sees the picker's answer.
  final List<FolderGrant> _pickedGrants = [];

  /// The documents the door handed in, listed once their copies have come
  /// ([_readablePathsOf]) — each in the bundle it goes in, [into].
  Future<void> _takeDocuments(
    List<FolderGrant> documents,
    Map<FolderGrant, int> into,
  ) async {
    final copies = await _readablePathsOf(documents);
    final texts = await ownRowTextsOf([for (final copy in copies) copy.path]);
    if (copies.isEmpty || !mounted) {
      return;
    }
    final byBundle = <int?, List<String>>{};
    for (final (:grant, :path) in copies) {
      (byBundle[into[grant]] ??= []).add(path);
    }
    setState(() {
      for (final MapEntry(key: bundle, value: paths) in byBundle.entries) {
        _handIn(_takeOwnRows(paths, texts, into: bundle), into: bundle);
      }
    });
  }

  /// The files of [late] — ones that come in as rows of their own and had
  /// nothing in them, or were not read yet — each taken once its bytes are
  /// here, under the wait a placement's file comes under
  /// ([_readableForImport]).
  ///
  /// 🗣️(판단 = 관제 2026-12-22, 검증/서피스): a Drive folder's timesheet
  /// still in the cloud is a file of no bytes, and was called unreadable on
  /// the spot where a picture beside it was waited for.
  Future<void> _takeLate(List<({String path, int? into})> late) async {
    for (final (:path, :into) in late) {
      final (path: here, :why) = await _readableForImport(path);
      final texts = await ownRowTextsOf([?here]);
      if (!mounted) {
        return;
      }
      setState(() {
        if (here == null) {
          _warnUnread([_unreadLine(mediaFileName(path), why)]);
        } else {
          _takeOwnRows([here], texts, into: into);
        }
      });
    }
  }

  /// [paths] with the files that come in as rows of their own taken — a
  /// settings file's, left out where nothing puts settings in place
  /// ([ImportDialog.putSettingsInPlace]), and a digital timesheet's — and
  /// the rest of them handed back. What each holds is in [texts]
  /// ([ownRowTextsOf]). One of either that does not read as what it is named
  /// is named in the warnings the status line opens; one with nothing in it,
  /// or not read yet, is put in [late], where that is given, to be taken
  /// when it has ([_takeLate]). A timesheet's rows go in the bundle [into].
  List<String> _takeOwnRows(
    Iterable<String> paths,
    OwnRowTexts texts, {
    List<({String path, int? into})>? late,
    int? into,
  }) {
    final files = <String>[];
    final unread = <WarningLine>[];
    for (final path in paths) {
      final bool Function(String text) take;
      switch (openedAs(path)) {
        case OpenedAs.settings when widget.putSettingsInPlace == null:
          continue;
        case OpenedAs.settings:
          take = (text) => _settingsRows.take(path, text);
        case OpenedAs.timesheet:
          take = (text) => _sheetRows.take(path, text, into: into);
        case _:
          files.add(path);
          continue;
      }
      final text = texts[path] ?? '';
      if (text.isEmpty && late != null) {
        late.add((path: path, into: into));
      } else if (!take(text)) {
        final name = mediaFileName(path);
        unread.add(partsOf(AppText.strings.imUnreadable(name), about: name));
      }
    }
    _warnUnread(unread);
    return files;
  }

  /// [lines] said on the status line, after the warnings it has already.
  void _warnUnread(List<WarningLine> lines) {
    if (lines.isNotEmpty) {
      _status = _Warnings([
        if (_status case _Warnings(lines: final before)) ...before,
        ...lines,
      ]);
    }
  }

  /// What each of [picked] is read from: its own path, or — a document with
  /// no filesystem path (PICK-7) — a copy brought into this run's room
  /// ([_intakeCopies]) under the wait, the clock and the Stop a cloud file's
  /// placement waits with ([_readableForImport]). A document that does not
  /// come is left out and named in the warnings the status line opens.
  Future<List<({FolderGrant grant, String path})>> _readablePathsOf(
    List<FolderGrant> picked,
  ) async {
    final paths = <({FolderGrant grant, String path})>[];
    final missed = <WarningLine>[];
    for (final grant in picked) {
      if (grant.document case final document?) {
        final (path: copy, :why) = await _readableForImport(document.uri);
        if (!mounted) {
          // The window went while the copy came: nothing will let go of it.
          if (copy != null) {
            ProviderDocuments.letGo(copy);
          }
          return const [];
        }
        if (copy == null) {
          missed.add(_unreadLine(document.name, why));
        } else {
          _intakeCopies.add(copy);
          paths.add((grant: grant, path: copy));
        }
      } else if (grant.path case final path?) {
        paths.add((grant: grant, path: path));
      }
    }
    if (picked.any((grant) => grant.document != null)) {
      setState(
        () => _status = _Warnings(missed),
      );
    }
    return paths;
  }

  bool get _canImport =>
      !_busy &&
      (_comingIn.isNotEmpty ||
          _ownRows.any((rows) => rows.comingIn.isNotEmpty));

  /// The listed rows the press brings in: every one not switched off
  /// ([_fileComesIn]).
  Iterable<String> get _comingIn => _listedFiles.where(_fileComesIn);

  /// Whether the file row at [path] comes in — its own answer
  /// ([ImportFileSettings.imports]), given for the pictures it brings too
  /// ([_setSettings]).
  bool _fileComesIn(String path) => _answersFor(path).imports;

  /// [key]'s switch ([ImportFileTable.switchOf]) — by the answer each kind
  /// of row already keeps of whether it comes in: a file's own
  /// ([_fileComesIn]), a row's of its own its 「제외」
  /// ([_RowsOfTheirOwn.switchOf]), which its switch and its 넣을 곳
  /// both say.
  ImportRowSwitch _rowSwitch(String key) =>
      _ownKindOf(key)?.switchOf(key) ??
      (on: _fileComesIn(key), locked: false);

  /// The rows [keys] switched [on], each in the answer its kind keeps
  /// ([_rowSwitch]).
  void _switchRows(Iterable<String> keys, bool on) {
    final files = [
      for (final key in keys)
        if (_ownKindOf(key) == null) key,
    ];
    if (files.isNotEmpty) {
      _setSettings(files, (settings) => settings.copyWith(imports: on));
    }
    for (final rows in _ownRows) {
      rows.switchRows(keys.where(rows.holds), on);
    }
  }

  /// [key]'s colour label ([ImportFileTable.labelOf]) — a file's answer,
  /// asked where its row makes a row of pictures; a row of its own says none.
  ImportRowLabel? _rowLabel(String key) => _ownKindOf(key) != null
      ? null
      : (mark: _settingsFor(key).mark, asked: _asksLabel(key));

  /// Whether [path]'s row makes a row to wear a colour label: a placed
  /// picture's — a sound lands on the SE rows, a file only registered lands
  /// nowhere, and pictures that become a row's cels make none.
  bool _asksLabel(String path) =>
      _placing(path) &&
      _placesPicture(path) &&
      !(_spotOf(path)?.makesNoRow ?? false);

  /// [edit] made to the colour label of the rows [keys] that are asked one,
  /// each on its own ([LayerMarkEdit]) — and, where the list's switch keeps
  /// the pressed row's suffix, the correction picked known by it from now
  /// on: the work's own word, one undo step, which reads every row again
  /// ([_workChanged]).
  void _editRowLabels(Iterable<String> keys, LayerMarkEdit edit) {
    _setSettings(keys.where(_asksLabel), (settings) => settings, label: edit);
    final letters = _suffixKept.value;
    final correction = edit(LayerMark.none).revise;
    if (letters != null && correction != null) {
      final settings = widget.session.projectSettings;
      settings.setLabelWords(
        settings.labelWords.knownAlsoBy(correction, letters),
      );
    }
  }

  /// Importing, or waiting on a document's bytes after a pick — either way
  /// the sources are not to be changed or run from under it.
  bool get _busy => _running || _wait.waiting.value;

  /// The wait for somebody else's bytes ([_readableForImport]) — after a
  /// pick, said on this window's status line with its Cancel as the stop;
  /// during a run, said on the wait window the run stands behind, with
  /// ITS Cancel (F-282-Q1). Waiting is the only stretch of a run that can
  /// honestly be stopped, and a stop gives up the one file waited for.
  final CloudWait _wait = CloudWait();

  /// The stretch of the run under way, as the wait window's line names it
  /// (🗣️F-494, 유저 2026-10-28: 「하고있는 과정을 투명하게 보여줬으면함」) —
  /// empty between stretches, where the window says 「임포트하는 중」.
  final ValueNotifier<String> _step = ValueNotifier<String>('');

  /// ⛔Not during a run: the wait window it stands behind says it then, and a
  /// redraw of every row for each file read was most of what a run of many
  /// took (card the-import-window-reads-every-name-again-for-every-row).
  void _waitChanged() {
    if (mounted && !_running) {
      setState(() {});
    }
  }

  /// The window's status line: a wait's own while there is one, else what
  /// the window last had to say — and, where it has nothing to say, that
  /// what goes into the settings replaces what is there (🗣️I-142-Q7:
  /// 「남기지 않는다」, warned 「지금 것은 사라집니다」).
  _Said get _statusLine => _wait.status.value.isNotEmpty
      ? _Sentence(_wait.status.value)
      : _saysNothing(_status) && _settingsRows.comingIn.isNotEmpty
      ? _Sentence(AppText.strings.imSettingsGoInPlace)
      : _status;

  static bool _saysNothing(_Said said) => switch (said) {
    _Sentence(:final words) => words.isEmpty,
    _Warnings(:final lines) => lines.isEmpty,
  };

  /// The ONE law, applied where a picked file is about to be READ.
  ///
  /// ⚠️Registering media is a REFERENCE and stays untouched: forcing a
  /// download for a movie somebody only registered would be the app
  /// spending their line for them, for bytes it does not need. A
  /// placement reads, so a placement waits.
  ///
  /// ↩️It was said on this window's own status line during a run too, on
  /// the premise that a second window over it would be two answers to one
  /// question — until the whole run stood behind the app's wait window
  /// (유저 2026-10-08, F-282-Q1: 「클라우드 파일을 기다리는 줄과 「그만」도
  /// 이 창으로 옮긴다」), which is then the one answer.
  ///
  /// ⛔The staged copy is refused here even though the materialiser can
  /// still produce one: an import names the asset after its file, so a
  /// temp name would land in the project as the drawing's name. Waiting
  /// for the PICK to read is the only outcome this door can use.
  /// Answers no path when the file never arrives — and why, where the read
  /// said — or the user stops it.
  Future<({String? path, String? why})> _readableForImport(
    String path,
  ) async {
    _wait.begin();
    try {
      final source = await FolderPicker.materializeOpenedFile(
        path,
        within: null,
        onWaiting: (waited, {required fromTheCloud}) {
          if (mounted) {
            _wait.report(waited, fromTheCloud: fromTheCloud);
          }
        },
        isCancelled: _wait.isCancelled,
      );
      if (source.staged) {
        unawaited(FolderPicker.letGoOfStagedCopy(source));
        return (path: null, why: null);
      }
      return (path: source.path, why: null);
    } on MaterializeCancelled {
      return (path: null, why: null);
    } on StorageNotGranted {
      return (path: null, why: AppText.strings.fileStorageOffNotice);
    } on FileSystemException catch (error) {
      return (path: null, why: error.message);
    } finally {
      if (mounted) {
        _wait.ended();
      }
    }
  }

  Future<void> _runImport() async {
    if (!_canImport) {
      return;
    }
    // 🗣️F-405 (유저 2026-10-19: 「여러파일 임포트/배치시 레이어 하나당
    // 한번언두인데 임포트한거 한번에 언두하도록」): what one press of Import
    // writes is ONE undo step — every file it registers or places, and the
    // project rate it took for a movie when it asked. The doors write a
    // file at a time across many events, so the press writes them into ONE
    // line and puts it up once it is over, as a sweep across rows does
    // ([HistoryGestures.open]) — however the run ended: a batch that
    // stopped part-way is still one press.
    final line = widget.session.historyManager.gestures.open('Import');
    final tally = _ImportTally();
    final bool finished;
    try {
      if (!await _answerMovieRates() || !mounted) {
        return;
      }
      setState(() {
        _running = true;
        _status = _Sentence(AppText.strings.imStatusImporting);
      });
      // Before anything registers: the session has to be holding the
      // tokens by the time a save writes them down, and this is the only
      // moment they exist outside the picker. Harmless when the list is
      // empty, which is every desktop import and every drop.
      widget.session.mediaGrants.rememberMediaGrants(_pickedGrants);
      finished = await _importBehindTheWaitWindow(tally);
    } finally {
      line.close();
    }
    if (!finished || !mounted) {
      return; // the dialog went away part-way through the batch
    }
    if (tally.imported > 0 && tally.warnings.isEmpty) {
      Navigator.of(context).pop();
      return;
    }
    setState(() {
      _running = false;
      // What SUCCEEDED leaves the list — pressing Import again after
      // fixing a problem must never duplicate what already landed — a row
      // with the files it brought ([_fileRows]).
      final landed = {
        for (final MapEntry(key: row, value: brought) in _fileRows.entries)
          if (tally.done.contains(row)) ...[row, ...brought],
      };
      _files.removeWhere(landed.contains);
      for (final rows in _ownRows) {
        rows.landed(tally.done.where(rows.holds).toList());
      }
      _bundles.landed([...landed, ...tally.done]);
      _status = tally.warnings.isEmpty
          ? _Sentence(AppText.strings.imStatusNothing)
          : _Warnings(tally.warnings);
    });
  }

  /// Every file of the press, imported into [tally] — false when this
  /// window went away part-way ([_importAll]).
  ///
  /// 🗣️유저 2026-10-08 (F-282-Q1, 「굽기 · 저장과 같은 기다림 창에」): the
  /// whole run stands behind the app's one wait window. Its % counts the
  /// files, and the one being placed as far as that one says (a movie's
  /// frames, a PDF's pages); a cloud file's wait is its
  /// status line, and its Cancel gives that file up. ↩️Only a movie that
  /// baked stood behind one — a window of its own for every movie — and
  /// the rest said 「임포트하는 중…」 on this window's status line.
  Future<bool> _importBehindTheWaitWindow(_ImportTally tally) {
    final window = AppWaitWindow.importing();
    return runWithAppProgress<bool>(
      context: context,
      title: window.title,
      titleIcon: window.titleIcon,
      runningLabel: window.runningLabel,
      windowKey: window.windowKey,
      runningStatus: _RunningLine(_wait.status, _step),
      onCancel: _wait.cancel,
      cancelLive: _wait.waiting,
      task: (report) => _importAll(tally, report),
    );
  }

  /// 🗣️import-movie-fps-mismatch-notice (유저 10-06: 「알리는게 좋겠어」 ·
  /// 「셋다 맞고」, 10-10 「1번」 — asked when Import is pressed): a movie
  /// about to be PLACED whose rate is the project's pulldown partner
  /// ([pulldownPartnerOf]) is named before it lands, and the project may
  /// take its rate, the sound keeping its real time (「오디오 타이밍 유지」,
  /// the plain rate change). A row that only registers places nothing — it
  /// is asked when it is placed, through this window — and a row bound for
  /// a new project places it in a project at its own rate (I-156-Q2). False
  /// when the person backed out of the import.
  ///
  /// 🗣️F-588 (유저 2026-11-14: 「이 영상만」): or the project keeps its rate
  /// and each such movie is carried in rewritten at its speed ([_fitted]) —
  /// offered where every one of them is carried in as a piece of its own
  /// ([_carriesItsOwnPiece]), as no other bytes are the import's to
  /// rewrite.
  Future<bool> _answerMovieRates() async {
    _fitted.clear();
    final project = widget.session.projectSettings.projectFrameRate;
    final clock = (rate: project, speed: _projectAudioSpeed);
    final partners = await _pulldownPartnersAmongPlaced(project);
    if (partners.isEmpty) {
      return true;
    }
    if (!mounted) {
      return false;
    }
    final pulls = {
      for (final row in partners) row.path: framePullOf(clock, row.movie),
    };
    final answer = await showMovieRateDialog(
      context,
      project: clock,
      movie: partners.first.partner,
      fit: (
        can: pulls.entries.every(
          (pull) =>
              pull.value != null &&
              _carriesItsOwnPiece(
                pull.key,
                _settingsFor(pull.key),
                session: widget.session,
              ),
        ),
        brings: _partsAllBring([
          for (final row in partners)
            if (_asksSound(row.path))
              _settingsFor(row.path).movieParts
            else
              MovieParts.picture,
        ]),
      ),
    );
    if (answer == MovieRateAnswer.fit) {
      _fitted.addAll({
        for (final pull in pulls.entries) pull.key: pull.value!,
      });
    }
    if (answer == MovieRateAnswer.take && mounted) {
      final movie = partners.first.partner;
      await _respanFor(from: project, to: movie);
      widget.session.projectSettings.setProjectFrameRate(movie);
    }
    return answer != null && mounted;
  }

  /// The pull each movie of this press is carried in at, rewritten at the
  /// project's speed (🗣️F-588, [framePullOf]) — empty unless the rate
  /// question was answered so. Asked anew at each press: its span stays the
  /// one the person stood on, moved to that clock only as it is cut
  /// ([_placeCarryingOnlyTheSpan]), so a press that did not land leaves
  /// nothing to undo.
  final Map<String, ({int numerator, int denominator})> _fitted = {};

  /// What of their movies [parts] bring between them — the one part they
  /// all bring, or both; a movie with no sound brings its picture.
  static MovieParts _partsAllBring(List<MovieParts> parts) =>
      parts.every((part) => part == parts.first)
      ? parts.first
      : MovieParts.pictureAndSound;

  /// Every movie this press places in THIS project that runs at
  /// [project]'s pulldown partner, with what it says of itself and that
  /// partner.
  ///
  /// 🗣️H97 (유저 2026-11-26: 「체크해제해서 결국 임포트되지않게했는데 동영상
  /// 프레임 다르니 바꾸겟냐고 뜸」): asked of the rows the press brings in
  /// ([_comingIn]) — a row switched off places nothing.
  Future<List<({String path, QaVideoInfo movie, ProjectFrameRate partner})>>
  _pulldownPartnersAmongPlaced(ProjectFrameRate project) async {
    final found =
        <({String path, QaVideoInfo movie, ProjectFrameRate partner})>[];
    for (final path in _comingIn.where(
      (path) => _placing(path) && !_landsInANewProject(path),
    )) {
      if (mediaAssetKindForPath(path) != MediaAssetKind.video) {
        continue;
      }
      final movie = await _movieInfoOf(path);
      final partner = movie == null
          ? null
          : pulldownPartnerOf(project, (
              numerator: movie.fpsNumerator,
              denominator: movie.fpsDenominator,
            ));
      if (movie != null && partner != null) {
        found.add((path: path, movie: movie, partner: partner));
      }
    }
    return found;
  }

  /// What [path]'s movie says of itself, read as its door will read it
  /// ([readHeldMovieInfo]) — null when it does not open.
  Future<QaVideoInfo?> _movieInfoOf(String path) =>
      readHeldMovieInfo(videoDecodeBackend, _holdBytes, path);

  /// Every span counted in PROJECT frames — a movie's and a sound's, whose
  /// IN/OUT run on the sound's clock (`ProjectImportDoors.importVideoFile`)
  /// — moved from [from]'s frames to [to]'s, so what the person stood IN
  /// and OUT on before the rate changed is what comes in.
  Future<void> _respanFor({
    required ProjectFrameRate from,
    required ProjectFrameRate to,
  }) async {
    final speed = _projectAudioSpeed;
    for (final path in _listedFiles) {
      final settings = _settings[path]?.settings;
      if (settings == null || !settings.isTrimmed) {
        continue;
      }
      final moved = await _spanMoved(
        path,
        settings,
        (rate: from, speed: speed),
        (rate: to, speed: speed),
      );
      if (moved != null && mounted) {
        _setSettings([path], (_) => moved);
      }
    }
  }

  /// [settings]' span counted on [to]'s clock instead of [from]'s — a
  /// movie's on its PICTURES ([_movieSpanAt]), a sound's at the same
  /// moments — or null for a span no project clock counts (a picture's
  /// length, a page range) or a movie that does not open.
  Future<ImportFileSettings?> _spanMoved(
    String path,
    ImportFileSettings settings,
    ProjectClock from,
    ProjectClock to,
  ) async => switch (mediaAssetKindForPath(path)) {
    MediaAssetKind.video => await _movieSpanAt(path, settings, from, to),
    MediaAssetKind.audio => _spanAt(
      settings,
      (frame) => frameAtSameTime(frame, from: from.rate, to: to.rate),
      (frame) => frameAtSameTime(frame, from: from.rate, to: to.rate),
    ),
    _ => null,
  };

  /// [settings]' span with its IN through [first] and its OUT through
  /// [last] — an OUT left at the end stays there.
  ImportFileSettings _spanAt(
    ImportFileSettings settings,
    int Function(int frame) first,
    int Function(int frame) last,
  ) => settings.copyWith(
    inFrame: first(settings.inFrame),
    outFrame: switch (settings.outFrame) {
      final out? => last(out),
      null => null,
    },
  );

  /// A movie's span kept on the same PICTURES: the movie frame each end
  /// showed on [from]'s clock, found again on [to]'s ([movieClockFor]) —
  /// IN at the first frame that shows its picture, OUT at the last. Null
  /// when the movie does not open.
  Future<ImportFileSettings?> _movieSpanAt(
    String path,
    ImportFileSettings settings,
    ProjectClock from,
    ProjectClock to,
  ) async {
    final movie = await _movieInfoOf(path);
    if (movie == null) {
      return null;
    }
    final before = movieClockFor(
      projectRate: from.rate,
      audioSpeed: from.speed,
      movie: movie,
    );
    final after = movieClockFor(
      projectRate: to.rate,
      audioSpeed: to.speed,
      movie: movie,
    );
    return _spanAt(
      settings,
      (frame) => after.projectFramesCovering(before.movieFrameAt(frame)),
      (frame) =>
          after.projectFramesCovering(before.movieFrameAt(frame) + 1) - 1,
    );
  }

  /// Runs the picked import, whichever door it goes through, telling
  /// [report] how far it is (0–1). Answers FALSE when the dialog went away
  /// part-way.
  ///
  /// ⛔ONE catch for the whole run: a batch that throws part-way KEEPS
  /// what already landed (the tally fills as it goes) and the error
  /// becomes a warning, so the dialog says what happened rather than
  /// leaving a dead spinner behind an unhandled error.
  Future<bool> _importAll(
    _ImportTally tally,
    void Function(double) report,
  ) async {
    try {
      final press = _sheetRows.press;
      // The settings rows before everything: put in place in no time the %
      // has to count.
      if (widget.putSettingsInPlace case final put?) {
        await _settingsRows.putInPlace(put, tally);
      }
      await _carryAnew(tally);
      // Each row as its 넣을 곳 says: the files that only register, then the
      // ones that are placed. One count over all of it: a file each.
      final registering = _comingIn.where(_registersOnly).toList();
      // Every file placed: which of them are rows is known once their runs
      // are measured ([_placeFiles]).
      final placing = _files.where(_placing).toList();
      final registered = doneShare(registering.length, _comingIn.length);
      void Function(double) stretch(double from, double to) =>
          (fraction) => report(runShare(fraction, from: from, to: to));
      if (registering.isNotEmpty) {
        // The pool: every kind registers, movies included. Two batches
        // rather than one, because carrying is a per-file answer and the
        // registration verb takes one flag for the batch it is given.
        final handed = await _registerFiles(
          registering,
          tally,
          stretch(0, registered),
        );
        _putInTheirFolders(handed);
      }
      if (placing.isNotEmpty || _newProjects.isNotEmpty) {
        // ⛔The `await` is NOT redundant: handing the future to the caller
        // means this try never sees it fail, so a throw part-way through
        // the batch would escape as an unhandled async error and leave the
        // spinner running forever.
        if (!await _placeFiles(
          placing,
          press,
          tally,
          stretch(registered, 1),
        )) {
          return false;
        }
      }
      press.lay(tally);
    } on Object catch (error) {
      tally.warn('$error');
    }
    return true;
  }

  /// The files the press takes anew ([_takesAnew]) — a run's row each of
  /// the pictures it brings —, carried anew before anything of the press
  /// reads the pool, and the rows that show
  /// them drawn from them again — a row that was not said in [tally], as a
  /// file let go on a row is ([referenceSwapWords]).
  ///
  /// 🗣️F-550-Q3 (유저 2026-11-04: 「새로 받는다」 — 「되돌리기 한 번. 타임라인에
  /// 놓인 것도 새 데이터를 쓴다」): the press is one undo step ([_runImport]).
  ///
  /// 🚨A cel picture of a row that would not read this moment stops the
  /// drawing before any row is drawn, and is asked of
  /// ([takePastAnUnreadPicture] — -Q3 a: 취소 leaves the rows as they were,
  /// 다시 읽기 draws them once it reads); the import goes on either way.
  /// ↩️It became a warning of the exception's own words, the rows before
  /// it drawn and the rest of the import left undone.
  Future<void> _carryAnew(_ImportTally tally) async {
    final session = widget.session;
    final anew = await session.mediaPool.carryAnew([
      for (final row in _comingIn)
        ..._filesOf(row).where((path) => _takesAnew(path, row: row)),
    ]);
    if (!mounted) {
      return;
    }
    var undrawn = const <String, ReferenceRedraw>{};
    await takePastAnUnreadPicture(
      context,
      () async => undrawn = await session.importDoors.drawAgainFrom(anew),
      unread: session.unreadPictures,
    );
    final project = session.repository.requireProject();
    for (final MapEntry(key: path, value: answer) in undrawn.entries) {
      if (referenceSwapWords(answer, path, project) case final words?) {
        tally.warnOf(_shownName(path), words);
      }
    }
  }

  /// Whether the file at [path] reads for a placement — said in [tally],
  /// of its name, when it does not.
  ///
  /// A PLACEMENT reads the file, so this is where the picked path has to
  /// become a path that reads — the same law the two open doors go
  /// through. A cloud file arrives here as a placeholder and would
  /// otherwise fail as if it were corrupt.
  ///
  /// 🐞F-282 ④ (유저 2026-10-04: 「동영상을 잘라내서 임포트시,
  /// 미디어풀에 등록되는데, 그걸 다시 타임라인에 배치하려하면 파일을
  /// 읽지 못했다고 뜸」): bytes the PROJECT holds are not read from the
  /// file — every door reads the carry first — so there is no file to wait
  /// for. A piece cut on import and a voice take never had one; a carried
  /// file's original may be gone. A new project is brought what the pool
  /// holds of the pool's own rows ([_isThePools]), and of a file the door
  /// handed in it holds nothing (I-156).
  ///
  /// [row] is the row that brings it, where [path] is another picture of
  /// that row's run.
  Future<bool> _readsForPlacement(
    String path,
    _ImportTally tally, {
    String? row,
  }) async {
    final by = row ?? path;
    final held =
        (_isThePools(by) || !_landsInANewProject(by)) &&
        widget.session.projectFile.projectHoldsMediaBytes(path);
    if (held) {
      return true;
    }
    final (path: read, :why) = await _readableForImport(path);
    if (read != null) {
      return true;
    }
    tally.warnings.add(_unreadLine(_shownName(path), why));
    return false;
  }

  /// [name] not reading, as a warning says it — and why, where the read
  /// said (H72, 유저 2026-11-24: 「갤탭 psd임포트 경고뜨면서 안됨.
  /// 읽을수없다면서」): the provider's refusal, or how far the file came.
  /// A wait the user stopped says no why.
  static WarningLine _unreadLine(String name, String? why) => why == null
      ? partsOf(AppText.strings.imUnreadable(name), about: name)
      : ImportWarning.fileUnreadable(name, why).partsFor(AppText.language);

  /// Places the rows of [placing] — every file handed in that is placed:
  /// a picture where the window says, a sound on the track's SE rows —
  /// telling [report] the rows before the one being placed and that one as
  /// far as it says — each in the cut [press] says. The bundles after the
  /// rows in none, one after another. Answers FALSE when the dialog went away
  /// part-way — the caller must not touch its state after that.
  Future<bool> _placeFiles(
    List<String> placing,
    _Press press,
    _ImportTally tally,
    void Function(double) report,
  ) async {
    // The window counts from its first frame (F-282-Q1) — the wait below
    // included, for nothing is placed until it is over.
    report(0);
    // A run is what its measured pictures say ([_runOf]), so the press
    // waits out the reads the rows asked for ([_probeRun]) — and places the
    // rows those runs make: a picture another row brings is that row's
    // ([_fileRows]). The wait is a piece of the bar, as each row is.
    final waitShare = 1 / (1 + _rowsPlaced(placing).length);
    final waited = await _waitForTheReads(
      (fraction) => report(runShare(fraction, from: 0, to: waitShare)),
    );
    if (!mounted) {
      return false;
    }
    final paths = _rowsPlaced(placing);
    // Who fills what is said before any is placed: one placed first is a row
    // of the name, drawn, and the next would be none of the blank one's. By
    // the runs as they are measured now, no frame shown since.
    _readTheCelsAnew();
    _bundleRows.look();
    final from = waited ? waitShare : 0.0;
    final batch = _RowsBeingPlaced(
      tally,
      cels: {for (final path in paths) path: ?_celsItDraws(path)},
      count: paths.length,
      report: (fraction) => report(runShare(fraction, from: from, to: 1)),
    );
    for (final (:bundle, :rows) in _bundles.laidOut(paths)) {
      // A sound makes no cut, so what makes a bundle's comes in first: the
      // cut is as long as that is.
      final inOrder = [
        ...rows.where((path) => !_landsAsSound(path)),
        ...rows.where(_landsAsSound),
      ];
      final there = bundle != null && _newProjects.contains(bundle)
          ? await _inAProjectOfItsOwn(
              bundle,
              rows,
              tally,
              (own) => _placeRows(own, inOrder, batch),
            )
          : await _placeRows(press, bundle == null ? rows : inOrder, batch);
      if (!there) {
        return false;
      }
      press.makeTheCutsIn(bundle);
    }
    report(1);
    return true;
  }

  /// [rows] placed where [press] says, one after another — false where the
  /// window went away part-way.
  Future<bool> _placeRows(
    _Press press,
    Iterable<String> rows,
    _RowsBeingPlaced placing,
  ) async {
    for (final path in rows) {
      final within = placing.next();
      if (!await _readsForPlacement(path, placing.tally)) {
        continue;
      }
      if (!mounted) {
        return false;
      }
      await _placeRow(press, path, placing, within);
    }
    return mounted;
  }

  /// The bundles that come in as a new project each, with something in them
  /// that comes in.
  List<ImportBundle> get _newProjects => [
    for (final bundle in _bundles.all)
      if (bundle.kind == ImportBundleKind.newProject &&
          _bundleRows.rowsIn(bundle).any((key) => _rowSwitch(key).on))
        bundle,
  ];

  /// [bundle] into a new project of its own, one for all of it (I-233): made
  /// at its first movie's rate as a file's is ([_placeInANewProject]), what
  /// [place] puts there with the bundle's press and its sheets laid after —
  /// shown in a tab once anything of it is in, and let go of where nothing
  /// is.
  Future<bool> _inAProjectOfItsOwn(
    ImportBundle bundle,
    List<String> rows,
    _ImportTally tally,
    Future<bool> Function(_Press press) place,
  ) async {
    final before = tally.imported;
    var there = false;
    await _inANewProject(
      rows
          .where((p) => mediaAssetKindForPath(p) == MediaAssetKind.video)
          .firstOrNull,
      (session) async {
        final press = _sheetRows.pressOf(bundle, session);
        there = await place(press);
        if (there) {
          press.lay(tally);
        }
      },
      landed: () => tally.imported > before,
    );
    return there;
  }

  /// What [place] puts in a project made for it, at the rate of the [movie]
  /// it is for ([_projectFor]) — ONE step there, and shown in a tab of its
  /// own once it [landed]: what does not come in leaves no tab behind.
  Future<void> _inANewProject(
    String? movie,
    Future<void> Function(EditorSessionManager session) place, {
    required bool Function() landed,
  }) async {
    final session = await _projectFor(movie);
    final line = session.historyManager.gestures.open('Import');
    try {
      await place(session);
    } finally {
      line.close();
      if (landed()) {
        widget.projects!.adoptNew(session);
      } else {
        widget.projects!.discard(session);
      }
    }
  }

  /// The row of [path] placed where [press] has it go ([_Press.homeOf]) — or
  /// as cels of a row there, where [placing] has it be some — telling [within]
  /// how far it is.
  Future<void> _placeRow(
    _Press press,
    String path,
    _RowsBeingPlaced placing,
    void Function(double) within,
  ) async {
    final settings = _settingsFor(path);
    final home = press.homeOf(
      path,
      settings,
      bundle: _bundles.of(path),
      followsItsSheet: _followsItsSheet(path),
    );
    var at = press.open(home);
    if (at.makesTheCut && _landsAsSound(path)) {
      press.makeTheCutOf(home);
      at = press.open(home);
    }
    // The one that was to bring its row may not have come: it does then.
    final piece = placing.pieceOf(path);
    final before = press.rowsNow;
    final cels = switch (placing.cels[path]) {
      CelsBesideSpot() => switch (placing.brought[piece]) {
        // Wherever on it: the timesheet they came with times it anew.
        final row? => RowFramesSpot(layerId: row, frameIndex: 0),
        null => null,
      },
      final there => there,
    };
    final drop = press.spot;
    await _placeOneFile(
      path,
      placing.tally,
      within,
      landing: home is! _InItsBundle && _landsInANewProject(path)
          ? null
          : (
              session: press.session,
              doors: _doorsInto(press.session, path),
              spot:
                  cels ??
                  (at.makesTheCut ? press.spotOfTheCutOf(home) : at.spot),
              settings: home is! _InItsBundle
                  ? settings
                  : (await _onTheClockOf(press.session, path, settings))
                        .copyWith(
                          into: at.makesTheCut
                              ? ImportDestination.newCut
                              : ImportDestination.activeCutLayer,
                        ),
            ),
    );
    press.landed(home);
    if (piece != null && cels == null) {
      if (press.rowOfPicturesSince(before) case final row?) {
        placing.brought[piece] = row;
      }
    }
    // The next file lands where this one ended (🗣️F-702-Q3 「고른 것 전부를
    // 풀의 순서대로 이어 놓기」).
    if (drop != null && cels == null && at.spot == drop) {
      press.spot = press.session.importLanding.spotAfter(drop);
    }
  }

  /// The line of reads waited out ([_factReads]) — each read still in it
  /// counted to [report] as it ends, the window's line saying the files are
  /// being read until the first row names its own. Answers whether there
  /// was anything to wait for.
  ///
  /// 🗣️F-679 (유저 2026-12-09): 「처음 임포트하는중의 0%가 김 … 그런
  /// 바이트갱신도 퍼센테이지 오를수있으면 좋고」 — ↩️the press stood at 0%
  /// through it, a run's pictures read one by one for their sizes.
  Future<bool> _waitForTheReads(void Function(double) report) async {
    final from = _readsOver;
    final waiting = _readsHanded - from;
    if (waiting == 0) {
      return false;
    }
    _step.value = AppText.strings.imStepReading;
    _readEnded = () => report(doneShare(_readsOver - from, waiting));
    try {
      await _factReads;
    } finally {
      _readEnded = null;
    }
    return true;
  }

  /// The rows of [placing] the press places, as they stand ([_fileRows]) —
  /// a numbered run's one row, as its names say it while its pictures are
  /// measured — and each switched on ([_fileComesIn]). What a bundle that
  /// registers holds is not placed.
  List<String> _rowsPlaced(List<String> placing) {
    final rows = _fileRows;
    return [
      for (final path in placing)
        if (rows.containsKey(path) && _fileComesIn(path)) path,
    ];
  }

  /// One file through its door to [landing] — null, into a new project of its
  /// own — telling [within] how far it is.
  /// ⛔A file that fails does NOT abort the batch: it leaves a named warning
  /// and the loop moves on (the image path's per-file contract).
  Future<void> _placeOneFile(
    String path,
    _ImportTally tally,
    void Function(double) within, {
    required _Landing? landing,
  }) async {
    final kind = mediaAssetKindForPath(path);
    final fileReport = _FileReport(within, (step) => _step.value = step);
    final bool ok;
    try {
      ok = landing == null
          ? await _placeInANewProject(path, kind, tally, fileReport)
          : await _placeCarryingOnlyTheSpan(landing, path, tally, fileReport);
    } on Object catch (error) {
      // H72-R3: what kept it, said. ↩️It said 「can't be opened — damaged or
      // locked with a password」 of whatever threw, a guess about the file.
      tally.warnAll([ImportWarning.fileUnreadable(_shownName(path), '$error')]);
      return;
    } finally {
      _step.value = '';
    }
    final failed = fileReport.failed.length;
    if (failed > 0) {
      // A PDF's are pages; a movie's — and a numbered run's — are frames.
      _warnOf(
        tally,
        path,
        (name) => kind == MediaAssetKind.pdf
            ? AppText.strings.imPagesFailed(name, failed)
            : AppText.strings.imFramesFailed(name, failed),
      );
    }
    if (ok) {
      tally.imported += 1;
      tally.done.add(path);
      return;
    }
    _warnOf(tally, path, (name) => _placementFailure(name, kind));
  }

  /// [path] into a NEW PROJECT of its own (🗣️I-156-Q1, 유저 2026-11-04:
  /// 「파일마다 프로젝트 하나」): a project prepared for it — at its movie's
  /// rate (Q2: 「그 동영상의 fps」), a new project's own for a picture — its
  /// file landed there as a NEW cut, the cut every file is made at its own
  /// size and length by, and only then shown in a tab of its own: a file
  /// that does not come in leaves no tab behind.
  ///
  /// Its span is counted on THIS project's clock, as the preview counts it,
  /// so it is moved onto the new project's — on the same pictures.
  Future<bool> _placeInANewProject(
    String path,
    MediaAssetKind? kind,
    _ImportTally tally,
    _FileReport fileReport,
  ) async {
    var landed = false;
    await _inANewProject(
      kind == MediaAssetKind.video ? path : null,
      (session) async => landed = await _placeCarryingOnlyTheSpan(
        (
          session: session,
          doors: _doorsInto(session, path),
          spot: null,
          settings: (await _onTheClockOf(session, path, _settingsFor(path)))
              .copyWith(into: ImportDestination.newCut),
        ),
        path,
        tally,
        fileReport,
      ),
      landed: () => landed,
    );
    return landed;
  }

  /// Whether [path]'s row lands what this project's pool keeps in
  /// [session], another project's: a row of the pool's own bound for a new
  /// one ([_isThePools]).
  bool _crosses(EditorSessionManager session, String path) =>
      !identical(session, widget.session) && _isThePools(path);

  /// The doors [path]'s row comes into [session] through: its own — reading
  /// what this project's pool keeps where the row takes it across
  /// ([_crosses]).
  ProjectImportDoors _doorsInto(EditorSessionManager session, String path) =>
      _crosses(session, path)
      ? session.importDoors.readingFrom(widget.session.mediaPool)
      : session.importDoors;

  /// [place], [path]'s row through its door into [session] — whose pool is
  /// given, where the row takes it across ([_crosses]) and leaves an entry
  /// there ([_keepsAPoolEntry]), the entry this project's pool has: as a cut
  /// split out into a project brings its media ([MediaPool.takeFrom]), so
  /// that there it is placed from the pool as it would be here. What does
  /// not land goes with the project made for it ([_inANewProject]).
  Future<bool> _asThePoolKeeps(
    EditorSessionManager session,
    String path,
    _FileReport fileReport,
    Future<bool> Function() place,
  ) async {
    if (_crosses(session, path) && _keepsAPoolEntry(path)) {
      await session.mediaPool.takeFrom(
        widget.session.mediaPool,
        _filesOf(path),
        onCarrying: fileReport.carrying,
        refused: (_, why) => throw _DidNotCome(why),
      );
    }
    return place();
  }

  /// A project made for an import to come into — at the rate of the [movie]
  /// it is for, where there is one — shown in no tab yet.
  Future<EditorSessionManager> _projectFor(String? movie) async {
    final info = movie == null ? null : await _movieInfoOf(movie);
    return widget.projects!.prepare(
      newProjectToImportInto(
        frameRate: info == null
            ? null
            : projectRateOfMovie((
                numerator: info.fpsNumerator,
                denominator: info.fpsDenominator,
              )),
      ),
    )..mediaGrants.rememberMediaGrants(_pickedGrants);
  }

  /// [settings], [path]'s, with its span on [session]'s clock: the preview
  /// counts it on this project's.
  Future<ImportFileSettings> _onTheClockOf(
    EditorSessionManager session,
    String path,
    ImportFileSettings settings,
  ) async {
    if (!settings.isTrimmed || identical(session, widget.session)) {
      return settings;
    }
    final project = session.repository.requireProject();
    return await _spanMoved(
          path,
          settings,
          (
            rate: widget.session.projectSettings.projectFrameRate,
            speed: _projectAudioSpeed,
          ),
          (rate: project.frameRate, speed: project.audioSpeed),
        ) ??
        settings;
  }

  /// Whether [path] comes in as its PIECE ([TrimmedPieces]) — trimmed, or
  /// bringing part of its movie ([importCutsAPart]), and carried in —
  /// whether it is placed or only registered.
  ///
  /// 🗣️유저 2026-09-23: 「비디오든 이미지든 오디오든 관계없이 법 하나로」 —
  /// ONE answer, here, for every kind and both of the window's modes. A
  /// movie's part is the same law along its other edge (🗣️I-171-Q1, 유저
  /// 2026-11-14: 「그 부분만 새 파일로 품는다」): what is not brought in is
  /// not carried, placed or only registered — the same answer means the same
  /// file wherever the row lands. ↩️A placed movie's sound alone carried the
  /// whole movie, and the pool asked no part at all.
  ///
  /// ⚠️Not a file the pool already holds, and not an exception of this
  /// round's making — two standing answers meet here. The pool's answer
  /// stands for a file it holds (유저 2026-09-11: 「풀에서 가져올때는 가 로
  /// 하자」, [_settingsFor]), so its Keep is the pool's, not this window's;
  /// and a file the pool carries is inside already, every byte of it — a
  /// piece of it would be a second copy (유저 08-27: 「사본 남으면 진짜
  /// 용서안할게」). Placing a stretch of it takes the pooled file as it is.
  ///
  /// A piece is a pool entry's to be: a row that leaves none (baked,
  /// F-282-Q6) bakes its span from the file through its door's IN/OUT.
  ///
  /// The pool is the one of the project [session] holds — the project the
  /// file comes into: a new project's holds nothing yet (I-156).
  ///
  /// A movie rewritten at the project's speed is a piece of it too
  /// (🗣️F-588, [_fitted]): the bytes carried are no longer the file's.
  bool _comesInAsAPiece(
    String path,
    ImportFileSettings settings, {
    required EditorSessionManager session,
  }) =>
      (settings.isTrimmed ||
          _cutsAPart(path, settings) ||
          _fitted.containsKey(path)) &&
      _carriesItsOwnPiece(path, settings, session: session);

  /// Whether [path] would come in as a piece of its own, were there one to
  /// cut ([_comesInAsAPiece]): carried in, not held by [session]'s pool
  /// already, and leaving an entry there.
  bool _carriesItsOwnPiece(
    String path,
    ImportFileSettings settings, {
    required EditorSessionManager session,
  }) =>
      settings.mode == ImportFileMode.keepInside &&
      _poolEntryIn(session, path) == null &&
      _keepsAPoolEntry(path);

  /// Whether [path]'s row leaves its file in the media pool: a row that
  /// only registers, and a placement that does by [placementRegisters] —
  /// one the layer draws from, or a movie whose sound lands beside its
  /// baked picture.
  bool _keepsAPoolEntry(String path) {
    final settings = _settingsFor(path);
    return settings.intoPool ||
        placementRegisters(
          baked: settings.bake,
          soundReadsIt:
              _asksSound(path) &&
              settings.movieParts == MovieParts.pictureAndSound,
        );
  }

  /// [path] through its door, as [into] says — or, when it comes in as its
  /// PIECE ([_comesInAsAPiece]), the span cut into a file of its own and
  /// placed whole, with [path] as where it came from, then held like every
  /// carried file once it has landed. The doors behind it are the ones an
  /// untrimmed file goes through.
  Future<bool> _placeCarryingOnlyTheSpan(
    _Landing into,
    String path,
    _ImportTally tally,
    _FileReport fileReport,
  ) async {
    final kind = mediaAssetKindForPath(path);
    final settings = into.settings;
    if (kind == null ||
        !_comesInAsAPiece(path, settings, session: into.session)) {
      return _asThePoolKeeps(
        into.session,
        path,
        fileReport,
        () => _placeThrough(into, path, kind, tally, fileReport),
      );
    }
    final pieces = into.session.trimmedPieces;
    // Named from its start, as what the piece is (F-494).
    final cut = TrimmedPieces.pieceKindOf(kind, settings.movieParts);
    fileReport.cutting(0, cut);
    final pull = _fitted[path] ?? noPull;
    final span = await _spanRewrittenAt(path, settings, pull);
    final piece = await pieces.cut(
      path,
      kind,
      inFrame: span.inFrame,
      outFrame: span.outFrame,
      parts: settings.movieParts,
      pull: pull,
      // Read here, whichever project the piece is for.
      from: (hold: _holdBytes, soundPeaks: _soundsOf(path).ensurePeaksFor),
      onProgress: (fraction) => fileReport.cutting(fraction, cut),
    );
    if (piece == null) {
      return false;
    }
    var landed = false;
    try {
      landed = await _placeThrough(
        (
          session: into.session,
          doors: into.doors,
          spot: into.spot,
          settings: settings.copyWith(inFrame: 0, outFrame: piece.frames - 1),
        ),
        piece.path,
        // A movie's sound alone is a sound's piece, placed as a sound is.
        piece.kind,
        tally,
        fileReport,
        sourcePath: path,
      );
    } finally {
      if (landed) {
        pieces.secure(piece.path);
      } else {
        pieces.discard(piece.path);
      }
    }
    return landed;
  }

  /// [settings]' span as the piece [pull] rewrites [path] into counts it —
  /// the same pictures, on the clock it is read on ([clockPulledBy]); as it
  /// stands without a pull, or for a movie that does not open.
  Future<ImportFileSettings> _spanRewrittenAt(
    String path,
    ImportFileSettings settings,
    ({int numerator, int denominator}) pull,
  ) async {
    if (pull == noPull) {
      return settings;
    }
    final clock = (
      rate: widget.session.projectSettings.projectFrameRate,
      speed: _projectAudioSpeed,
    );
    return await _spanMoved(
          path,
          settings,
          clock,
          clockPulledBy(clock, pull),
        ) ??
        settings;
  }

  /// Which door this file goes through, as [into] says: an expanded PSD,
  /// the PDF renderer, or the ordinary image path — the doors that count
  /// their work telling [fileReport] how far it is.
  Future<bool> _placeThrough(
    _Landing into,
    String path,
    MediaAssetKind? kind,
    _ImportTally tally,
    _FileReport fileReport, {
    String? sourcePath,
  }) {
    final settings = into.settings;
    final carry = settings.mode == ImportFileMode.keepInside;
    final bake = settings.bake;
    if (kind == MediaAssetKind.audio) {
      return into.doors.importSoundFile(
        path: path,
        copyIntoProject: carry,
        inFrame: settings.inFrame,
        outFrame: settings.outFrame,
        spot: into.spot,
        sourcePath: sourcePath,
        onCarrying: fileReport.carrying,
        onReading: fileReport.reading,
      );
    }
    if (kind == MediaAssetKind.video) {
      return _placeMovie(into, path, fileReport, sourcePath: sourcePath);
    }
    if (importPathIsPsd(path) && settings.psd == PsdPlaceMode.expand) {
      return _expandSheets(into, path, tally, fileReport);
    }
    if (into.spot is BlankCelsSpot) {
      return _fillBlankCels(into, path, tally, fileReport);
    }
    if (_runKeptOf(path) != null) {
      return _placeRun(into, path, tally, fileReport);
    }
    if (kind == MediaAssetKind.pdf) {
      return into.doors.importPdfFile(
        path: path,
        destination: settings.into,
        rasterize: bake,
        fit: settings.fit,
        pictureKind: settings.pictureKind,
        mark: settings.mark,
        copyIntoProject: carry,
        inFrame: settings.inFrame,
        outFrame: settings.outFrame,
        // A 100-page conte renders for seconds — the wait window's % says
        // where it is instead of looking hung.
        onRenderProgress: fileReport.rendered,
        onPageRenderFailed: fileReport.failed.add,
        spot: into.spot,
        sourcePath: sourcePath,
        onCarrying: fileReport.carrying,
        onReading: fileReport.reading,
      );
    }
    return _placePicture(
      into,
      path,
      fileReport,
      row: path,
      sourcePath: sourcePath,
    );
  }

  /// A picture through a picture's door, as [into] says — the ordinary
  /// image path, and a run's span that keeps one picture ([_placeRun]) —
  /// its name read as those [row] brings are.
  Future<bool> _placePicture(
    _Landing into,
    String picture,
    _FileReport fileReport, {
    required String row,
    String? sourcePath,
  }) => into.doors.importImageFile(
    path: picture,
    destination: into.settings.into,
    rasterize: into.settings.bake,
    fit: into.settings.fit,
    pictureKind: into.settings.pictureKind,
    mark: into.settings.mark,
    letters: _namesOf(row).among.lettersOf(
      mediaFileName(picture),
      into.session.projectSettings.labelWords.letters,
    ),
    copyIntoProject: into.settings.mode == ImportFileMode.keepInside,
    inFrame: into.settings.inFrame,
    outFrame: into.settings.outFrame,
    spot: into.spot,
    sourcePath: sourcePath,
    onCarrying: fileReport.carrying,
    onReading: fileReport.reading,
  );

  /// [path]'s numbered run as its span keeps it ([_runKeptOf]): two
  /// pictures or more through the run's door
  /// (`ProjectImportDoors.importPictureRun`) as one layer's frames, one
  /// through a picture's ([_placePicture]) — alone, as a picture always
  /// came in, whichever picture IN and OUT stood on.
  Future<bool> _placeRun(
    _Landing into,
    String path,
    _ImportTally tally,
    _FileReport fileReport,
  ) async {
    final files = await _runThatReads(path, tally, fileReport);
    if (files == null) {
      return false;
    }
    if (files.length == 1 && _togetherRunOf(path) == null) {
      return _placePicture(into, files.single.path, fileReport, row: path);
    }
    final name = _rowNameOf(
      path,
      run: _runOf(path)!,
      mark: into.settings.mark,
      letters: into.session.projectSettings.labelWords.letters,
    );
    return into.doors.importPictureRun(
      files: files,
      name: name,
      settings: into.settings,
      eachItsOwn: _sheetRows.written.hasAColumn(path, name),
      spot: into.spot,
      onReadProgress: (done, total) =>
          fileReport.reading(doneShare(done, total)),
      onRenderProgress: fileReport.rendered,
      onCelFailed: fileReport.failed.add,
    );
  }

  /// [path]'s pictures drawn on the blank cels of the row [into]'s spot says
  /// (`ProjectImportDoors.fillBlankCels`): its run's, as its span keeps it,
  /// or its own. The ones the row has no cel for are named: they are in the
  /// row, on no frame.
  Future<bool> _fillBlankCels(
    _Landing into,
    String path,
    _ImportTally tally,
    _FileReport fileReport,
  ) async {
    final files = _runKeptOf(path) == null
        ? [(path: path, label: _framesNamedBy(path).frames.single)]
        : await _runThatReads(path, tally, fileReport);
    if (files == null) {
      return false;
    }
    final spot = into.spot! as BlankCelsSpot;
    final filled = await into.doors.fillBlankCels(
      files: files,
      spot: spot,
      fit: into.settings.fit,
      onRenderProgress: fileReport.rendered,
    );
    if (filled == null) {
      return false;
    }
    fileReport.failed.addAll(filled.failed);
    if (filled.onNoFrame.isNotEmpty) {
      _warnOf(
        tally,
        path,
        (name) => AppText.strings.imCelsOnNoFrame(
          name,
          into.session.layerById(spot.layerId)?.name ?? '',
          filled.onNoFrame.join(', '),
        ),
      );
    }
    return true;
  }

  /// [path]'s run as its span keeps it, each picture waited for as the picked
  /// one is: one that never arrives is named and left out. Null once the
  /// window is gone.
  ///
  /// Each picture is read twice before it is baked — waited for, then read
  /// for the fold, or by a picture's door where it stands alone — and both
  /// count in the reading stretch, a half each (🗣️F-679: 「처음
  /// 임포트하는중의 0%가 김」).
  Future<List<({String path, String label})>?> _runThatReads(
    String path,
    _ImportTally tally,
    _FileReport fileReport,
  ) async {
    final files = <({String path, String label})>[];
    final kept = _runKeptOf(path)!;
    for (final (index, picture) in kept.indexed) {
      final file = _runPicturePath(path, picture);
      // Every picture of the run reads before it is placed, the law the
      // picked one already went through ([_readsForPlacement]).
      if (!mounted) {
        return null;
      }
      final reads =
          mediaFileName(file) == mediaFileName(path) ||
          await _readsForPlacement(file, tally, row: path);
      fileReport.reading(doneShare(index + 1, kept.length) / 2);
      if (reads) {
        files.add((path: file, label: picture.frame));
      }
    }
    fileReport.readAgain(1 / 2);
    return files;
  }

  /// A MOVIE's door (미디어 배치 라운드 6). What lands is the 「소리」
  /// answer — the picture, the picture with its sound on the SE rows, or
  /// the sound alone, which is also what an SE row's empty cell takes
  /// (「SE 행은 소리만 담으므로 영상의 소리만 블록이 된다」,
  /// [importMovieParts] — the cell used to be answered HERE, straight to a
  /// sound's door). A picture that bakes is hundreds of cels (「이런 무거움이
  /// 예상되는 로직은 로딩 ui 띄우도록」), so its frames are what [fileReport]
  /// counts for it — under the run's one wait window ([_runImport]).
  /// ↩️It stood behind a wait window of its own, one for every movie.
  Future<bool> _placeMovie(
    _Landing into,
    String path,
    _FileReport fileReport, {
    String? sourcePath,
  }) => into.doors.importVideoFile(
    path: path,
    settings: into.settings,
    onRenderProgress: fileReport.rendered,
    onFrameRenderFailed: fileReport.failed.add,
    spot: into.spot,
    sourcePath: sourcePath,
    onCarrying: fileReport.carrying,
    onReading: fileReport.reading,
  );

  /// Why a placement of the file [name] that ran and answered `false` did
  /// not land: a build with no PDF renderer says so, anything else could
  /// not be imported.
  String _placementFailure(String name, MediaAssetKind? kind) {
    if (kind == MediaAssetKind.pdf && PdfRenderService.availability != true) {
      return AppText.strings.imNoPdfRenderer(name);
    }
    return AppText.strings.imCouldNotImport(name);
  }

  /// Registers every picked file in as few undo steps as their answers
  /// allow — one batch for the carried, one for the referenced — a file
  /// that comes in as its PIECE ([_comesInAsAPiece]) as that piece, with the
  /// file as where it was cut from.
  ///
  /// 🗣️The same step a placement takes (유저 2026-09-11 「자른것만 안으로
  /// 들어가도록」). The pool's trim was designed with the placement's
  /// (import-place round, 2026-08-14 — 「In/Out 잘라 넣기 = 실제로 잘라서
  /// 품기」) and waited for a trimmer, which the placements got on
  /// 2026-09-23.
  ///
  /// [report] counts the files the batches have landed, the kept ones as
  /// they go: each piece cut, then the holding, named on the window's line
  /// while it reports (F-494: a trimmed movie's two minutes stood a minute
  /// at 0% here).
  ///
  /// Answers the file the pool was handed for each that came in, by the one
  /// picked: itself, or the piece cut from it.
  Future<Map<String, String>> _registerFiles(
    List<String> paths,
    _ImportTally tally,
    void Function(double) report,
  ) async {
    report(0);
    // The files the pool keeps, and those of them cut into a piece first.
    final keeping = [
      for (final path in paths)
        if (_keepsInside(path)) path,
    ];
    final cutting = [
      for (final path in keeping)
        if (mediaAssetKindForPath(path) != null &&
            _comesInAsAPiece(
              path,
              _settingsFor(path),
              session: widget.session,
            ))
          path,
    ];
    final told = _PoolReport(
      report,
      (step) => _step.value = step,
      keptShare: doneShare(keeping.length, paths.length),
      cuts: cutting.length,
    );
    final (:carried, :referenced) = await _handedToThePool(
      paths,
      cutting: cutting,
      told: told,
      tally: tally,
    );
    await _holdInThePool(carried, told);
    tally
      ..imported += carried.length
      ..done.addAll(carried.values);
    told.kept();
    await widget.session.mediaPool.importMediaFiles(
      referenced,
      copyIntoProject: false,
    );
    tally
      ..imported += referenced.length
      ..done.addAll(referenced);
    report(1);
    return {
      for (final MapEntry(key: handed, value: picked) in carried.entries)
        picked: handed,
      for (final path in referenced) path: path,
    };
  }

  /// What the pool was [handed] for the files of each of its bundles, put in
  /// a folder there of the bundle's name — the one of that name at its top,
  /// or a new one (🗣️I-233, 유저 2026-12-21: 「대신 임포트될때 미디어풀 지금
  /// 폴더기능 있으니까 그거대로 정리되서 들어가는」). A window opened to
  /// register into the pool bundles its folders so.
  void _putInTheirFolders(Map<String, String> handed) {
    final pool = widget.session.mediaPool;
    for (final (:bundle, :rows) in _bundles.laidOut(handed.keys)) {
      if (bundle == null || rows.isEmpty) {
        continue;
      }
      final there = pool.mediaFolders.where(
        (folder) => folder.folderId == null && folder.name == bundle.name,
      );
      final into = there.firstOrNull?.id ?? pool.addMediaFolder();
      if (there.isEmpty && bundle.name.isNotEmpty) {
        pool.renameMediaFolder(into, bundle.name);
      }
      pool.moveIntoMediaFolder(
        paths: {for (final row in rows) normalizedMediaPath(handed[row]!)},
        into: into,
      );
    }
  }

  /// Whether the pool keeps the picked file [path] inside the project, as
  /// its settings say.
  bool _keepsInside(String path) =>
      _settingsFor(path).mode == ImportFileMode.keepInside;

  /// What the pool is handed of [paths] — a piece in place of each of
  /// [cutting] it was cut from, the rest it keeps as they are, the others
  /// referenced — the [carried] by the picked file each stands for. A piece
  /// that will not cut is told in [tally], and handed nothing.
  Future<({Map<String, String> carried, List<String> referenced})>
  _handedToThePool(
    List<String> paths, {
    required List<String> cutting,
    required _PoolReport told,
    required _ImportTally tally,
  }) async {
    final carried = <String, String>{};
    final referenced = <String>[];
    for (final path in paths) {
      final kind = mediaAssetKindForPath(path);
      if (kind != null && cutting.contains(path)) {
        final piece = await _cutForThePool(
          path,
          kind,
          told.cut(
            cutting.indexOf(path),
            TrimmedPieces.pieceKindOf(kind, _settingsFor(path).movieParts),
          ),
        );
        if (piece == null) {
          _warnOf(tally, path, (name) => _placementFailure(name, kind));
        } else {
          carried[piece] = path;
        }
      } else if (_keepsInside(path)) {
        carried[path] = path;
      } else {
        referenced.add(path);
      }
    }
    return (carried: carried, referenced: referenced);
  }

  /// [carried] — what the pool is handed, by the picked file each stands
  /// for — held in the pool as ONE batch, each piece with the file it was
  /// cut from, and each piece kept or let go of as the batch went.
  Future<void> _holdInThePool(
    Map<String, String> carried,
    _PoolReport told,
  ) async {
    final pieces = widget.session.trimmedPieces;
    final cutFrom = {
      for (final MapEntry(key: handed, value: picked) in carried.entries)
        if (handed != picked) handed: picked,
    };
    var held = false;
    try {
      await widget.session.mediaPool.importMediaFiles(
        carried.keys.toList(),
        copyIntoProject: true,
        cutFrom: cutFrom,
        onCarrying: told.holding,
      );
      held = true;
    } finally {
      _step.value = '';
      for (final piece in cutFrom.keys) {
        held ? pieces.secure(piece) : pieces.discard(piece);
      }
    }
  }

  /// [path] cut into its piece for the pool, [told] how far from the cut's
  /// start on — named from its start (F-494): a sound's tells the frames it
  /// has decoded of those to decode, a page range's and a picture's how far
  /// the file is read ([TrimmedPieces.cut]). The piece's path, or null when
  /// it would not cut.
  Future<String?> _cutForThePool(
    String path,
    MediaAssetKind kind,
    void Function(double fraction) told,
  ) async {
    final settings = _settingsFor(path);
    told(0);
    try {
      final piece = await widget.session.trimmedPieces.cut(
        path,
        kind,
        inFrame: settings.inFrame,
        outFrame: settings.outFrame,
        parts: settings.movieParts,
        onProgress: told,
      );
      return piece?.path;
    } finally {
      _step.value = '';
    }
  }

  /// [path] EXPANDED, and every other sheet of its numbered run its span
  /// keeps ([_runKeptOf]) — each through the door it takes alone
  /// ([_expandSheet]), as Photoshop files of other names picked together come
  /// in. Every sheet is waited for as the picked one is; one that never
  /// arrives is named and left out.
  ///
  /// 🗣️F-690 (유저 2026-12-10): 「묶어진 psd파일 새 컷으로 4장정도 임포트시
  /// 컷 하나 만들어지고 … 다른장 아예 임포트 안되는게 맞는듯」. ↩️The expand
  /// door stood before the run's (I-76 put the run's after it and said
  /// nothing of a run of stacks), so only the picked sheet came in and the
  /// others went missing without a word. 🗣️F-690-Q1 = 3 (유저 2026-12-10
  /// 「장마다 따로 펼친다」): each sheet a stack of its own, a folder named by
  /// its file — not one layer's frames, nor merged into one row.
  Future<bool> _expandSheets(
    _Landing into,
    String path,
    _ImportTally tally,
    _FileReport fileReport,
  ) async {
    final kept = _runKeptOf(path);
    if (kept == null) {
      return _expandSheet(into, (sheet: path, row: path), tally, fileReport);
    }
    var landed = false;
    for (final picture in kept) {
      final sheet = _runPicturePath(path, picture);
      if (!mounted) {
        return landed;
      }
      if (mediaFileName(sheet) != mediaFileName(path) &&
          !await _readsForPlacement(sheet, tally, row: path)) {
        continue;
      }
      final came = await _expandSheet(
        into,
        (sheet: sheet, row: path),
        tally,
        fileReport,
      );
      landed = came || landed;
    }
    return landed;
  }

  /// [at]'s sheet EXPANDED, one of those its row brings. A document that could
  /// not be read says why, as every door that reads pictures does
  /// ([ImportWarning.celUnreadable]).
  ///
  /// A flattened one has no stack and is one picture, so it comes in as that
  /// ([_placePicture]), with nothing said. ↩️It was refused, told that it
  /// had no layers to expand and to be asked for merged (검증/메인PC
  /// 2027-01-02, H72; 1.0.1 too): there is one thing in it to bring in.
  Future<bool> _expandSheet(
    _Landing into,
    ({String sheet, String row}) at,
    _ImportTally tally,
    _FileReport fileReport,
  ) async {
    try {
      final expanded = await into.doors.importPsdExpanded(
        path: at.sheet,
        destination: into.settings.into,
        fit: into.settings.fit,
        mark: into.settings.mark,
        spot: into.spot,
        onReading: fileReport.reading,
      );
      if (expanded == null) {
        return await _placePicture(into, at.sheet, fileReport, row: at.row);
      }
      tally.warnAll(expanded);
      return true;
    } on Object catch (error) {
      tally.warnAll([
        ImportWarning.celUnreadable(_shownName(at.sheet), '$error'),
      ]);
      return false;
    }
  }

  /// Sized as the export window is: its share of the app screen by area
  /// ([AppWindow.screenShare] — F-337, 유저 2026-10-10: 「익스포트/임포트 창이
  /// 너무 큼. 앱 화면의 절반정도로」, then 2/3). ↩️All the room the screen leaves
  /// (F-282-Q7, 유저 2026-10-09: 「출력창과 같은 법 — 화면이 남긴 자리
  /// 전체」), and before that 760 × 520, whatever the screen. The
  /// LayoutBuilder stands OUTSIDE the window: the window owns its dialog, so
  /// the screen it halves is the app's, not the dialog's.
  @override
  Widget build(BuildContext context) {
    // What it shows of the sheets, and of the cels there are to fill, is read
    // anew, once ([_plan], [_readTheCelsAnew]).
    _sheetRows.look();
    _bundleRows.look();
    _readTheCelsAnew();
    return _inItsRoom(context);
  }

  Widget _inItsRoom(BuildContext context) => LayoutBuilder(
    builder: (context, screen) =>
        _window(context, AppWindow.screenShare(screen)),
  );

  /// The status line — a sentence, or the warnings a run or a pick left as
  /// the button their notice opens from, the Open door's
  /// ([showImportWarnings]).
  ///
  /// 🗣️F-370-Q1 (유저 2026-10-17: 「끝 줄을 「경고 N가지」 버튼으로 — 누르면
  /// 같은 묶음 알림」). ↩️The line said the first three warnings joined by
  /// 「 · 」, and the rest were never seen.
  ///
  /// ⛔Its PLACE is always the button's (「없다가 생기는 UI 금지」): laid out
  /// whether or not there are warnings, so the line that turns into it — or
  /// back — moves nothing. ↩️It was mounted when there was something to say.
  Widget _statusLineOf(BuildContext context) {
    final said = _statusLine;
    final warnings = said is _Warnings ? said.lines : const <WarningLine>[];
    final button = AppWindowActionButton(
      AppWindowAction(
        label: AppText.strings.imWarningCount(warnings.length),
        actionKey: const ValueKey<String>('import-warnings-button'),
        onPressed: warnings.isEmpty
            ? null
            : () => unawaited(
                showImportWarnings(
                  context,
                  windowKey: const ValueKey<String>('import-warnings-notice'),
                  warnings: warnings,
                ),
              ),
      ),
    );
    return Stack(
      key: const ValueKey<String>('import-status-line'),
      alignment: AlignmentDirectional.centerStart,
      children: [
        if (warnings.isEmpty)
          // Held for its height only: laid out, never painted, pressed or
          // read out. ⛔Not a `Visibility`, which takes a slot away
          // (the_slot_is_reserved_test) — an `Opacity` at nought paints
          // nothing and composites nothing, and the shown button wears
          // none.
          IgnorePointer(
            child: ExcludeSemantics(
              child: Opacity(opacity: 0, child: button),
            ),
          )
        else
          button,
        if (said case _Sentence(:final words))
          EllipsisText(
            words,
            key: const ValueKey<String>('import-status'),
            style: Theme.of(context).textTheme.labelSmall,
          ),
      ],
    );
  }

  /// 「파일 추가」 and 「폴더 추가」, at the footer's left end as the export
  /// window's 「큐에 추가」 (F-289): the source line beside a folder's
  /// landing had no room for two more, while a folder landed as a cut. A
  /// pool row's window has its source decided — none.
  ///
  /// 「파일 추가」 opens the open entrance's list over it — files, the photo
  /// library, the camera, the clipboard ([openFromRows], I-189-Q1) — and the
  /// list says itself which of them the device has.
  List<AppWindowAction> get _adds => [
    if (!widget.placeOnly) ...[
      AppWindowAction(
        label: AppText.strings.imAddFiles,
        actionKey: const ValueKey<String>('import-add-files'),
        emphasis: AppWindowActionEmphasis.quiet,
        onPressed: null,
        onPressedAt: _busy || widget.openFiles == null
            ? null
            : (button) => unawaited(
                showPanelFlyout(
                  button,
                  entries: openFromRows(
                    files: widget.openFiles,
                    photos: widget.openPhotos,
                    camera: widget.openCamera,
                    clipboard: widget.openClipboard,
                  ),
                ),
              ),
      ),
      AppWindowAction(
        label: AppText.strings.imAddFolder,
        actionKey: const ValueKey<String>('import-add-folder'),
        emphasis: AppWindowActionEmphasis.quiet,
        onPressed: _busy ? null : widget.openFolder,
      ),
    ],
  ];

  Widget _window(BuildContext context, Size room) {
    return AppWindow(
      windowKey: const ValueKey<String>('import-dialog'),
      // The file's name goes in the TITLE in place mode: the window is
      // about one file, and the strip below already owns the word "Place"
      // for the question it asks.
      title: widget.placeOnly && _files.isNotEmpty
          ? AppText.strings.imPlaceTitle(_shownName(_files.first))
          : AppText.strings.imImport,
      titleIcon: Icons.download_outlined,
      width: room.width,
      height: room.height,
      scrollBody: false,
      bodyPadding: EdgeInsets.zero,
      onClose: _running ? null : () => Navigator.of(context).pop(),
      footerNote: _statusLineOf(context),
      leadingActions: _adds,
      actions: [
        AppWindowAction(
          label: AppText.strings.commonCancel,
          actionKey: const ValueKey<String>('import-cancel-button'),
          emphasis: AppWindowActionEmphasis.quiet,
          // Dead while the import is doing its OWN work — stopping a
          // half-written import would be the lie the progress window
          // refuses for saves. Alive again while a pick WAITS on somebody
          // else's bytes: nothing has been applied to that file yet, so
          // letting go costs nothing. (A run's wait is stopped from the
          // wait window it stands behind.)
          onPressed: _wait.waiting.value
              ? _wait.cancel
              : (_running ? null : () => Navigator.of(context).pop()),
        ),
        AppWindowAction(
          label: AppText.strings.imImport,
          actionKey: const ValueKey<String>('import-run-button'),
          onPressed: _canImport ? _runImport : null,
        ),
      ],
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!widget.placeOnly) ...[
            _sourceBar(context),
            const Divider(height: 1),
          ],
          Expanded(child: _twoZones(context, room)),
        ],
      ),
    );
  }

  /// The list and the picture, with a grip between them: side by side, or
  /// the picture above, as [window]'s shape has it ([PreviewBesideOrAbove]).
  ///
  /// The split is draggable because the two halves are wanted in different
  /// amounts by different work: eight option columns want the room when a
  /// batch is being set up, and the picture wants it when one file is being
  /// looked at. Until it is dragged the list takes what its columns and a
  /// readable name need; where the window cannot give it that, the list
  /// scrolls sideways at that width instead of squeezing the name.
  Widget _twoZones(BuildContext context, Size window) {
    final rows = [for (final key in _rowKeys) _tableRowOf(key)];
    final columns = _tableColumns();
    final preview = _preview();
    return LayoutBuilder(
      builder: (context, constraints) {
        // Every row by every column: once, for the room and the table in it.
        final metrics = _asTheyStand(
          () => ImportTableMetrics.of(context, rows: rows, columns: columns),
        );
        final minTable = metrics.minimumWidth;
        // The picture keeps 200 while the table can spare it, and never
        // less than its own transport needs. Past that the TABLE yields: it
        // is laid out narrower than its minimum and scrolls sideways inside
        // rather than pushing this row over the window's edge.
        final roomForTable = math.max(
          0.0,
          constraints.maxWidth -
              DockEdgeSplitter.thickness -
              ImportPreview.minimumWidthIn(context),
        );
        final maxTable = math.min(
          math.max(minTable, constraints.maxWidth - 200),
          roomForTable,
        );
        // The hand may give the picture more than that: the list keeps its
        // names, and scrolls sideways to the rest. ↩️It kept every column, so
        // on a window with no room to spare past them the grip stood still:
        // a Japanese one of 1500, a French one of 1850 (검증/메인PC 2026-12-24
        // on I-233).
        final narrowest = math.min(ImportFileTable.namesWidth, maxTable);
        double kept(double width) => width.clamp(narrowest, maxTable);
        double tableWidth() => kept(_tableWidth ?? metrics.preferredWidth);
        return PreviewBesideOrAbove(
          window: window,
          preview: preview,
          rest: _fileTable(rows, columns, metrics),
          restWidth: tableWidth(),
          // ↩️The other axis till 2026-12-24: a grip no pixel wide, which no
          // hand had ever moved.
          edge: DockEdgeSplitter(
            axis: Axis.vertical,
            tooltip: AppText.strings.commonResize,
            onDragDelta: (delta) {
              final from = tableWidth();
              final to = kept(from + delta);
              setState(() => _tableWidth = to);
              return to - from;
            },
          ),
        );
      },
    );
  }

  /// The picture zone: the row stood on — the first that is one, before any
  /// is, for a bundle's line has no picture — with
  /// the ends of its span wherever they act. A picture in a numbered run is
  /// previewed as its run, and the transport's IN/OUT are the run's (F-282,
  /// 시안 ④). 🗣️H91: 「선 줄 하나만 미리보기」. ↩️It showed the row toggled
  /// into the selection last.
  Widget _preview() {
    final rows = _rowKeys;
    final standing = _standing;
    final key = standing != null && rows.contains(standing)
        ? standing
        : rows.where((row) => !_bundleRows.holds(row)).firstOrNull;
    final shown = _shownOf(key);
    // A file read itself plays from its own conforms ([_soundsOf]), and the
    // preview holds its sound for its life: another preview, not this one
    // told another store.
    final anew = shown.path != null && _readsTheFileItself(shown.path!);
    return ImportPreview(
      key: ValueKey<String>(anew ? 'import-preview-anew' : 'import-preview'),
      session: widget.session,
      path: shown.path,
      run: shown.run,
      opensAsSound: shown.sound,
      inFrame: shown.inFrame,
      outFrame: shown.outFrame,
      rangeEditable: shown.editable,
      soundPeaks: (path) => _soundsOf(path).ensurePeaksFor(path),
      holdBytes: _holdBytesFor(shown.path),
      sound: anew
          ? ViewerSound.ofSession(
              widget.session,
              conformStore: _soundsOf(shown.path!),
            )
          : null,
      frameRate: widget.session.projectSettings.projectFrameRate,
      audioSpeed: _projectAudioSpeed,
      onRangeChanged: (start, end) {
        if (key != null) {
          _keepSpan(key, start, end);
        }
      },
    );
  }

  /// What the preview shows of the row at [key] ([_Shown]) — nothing, with
  /// no row or one that is no file's.
  _Shown _shownOf(String? key) {
    if (key == null || _ownKindOf(key) != null) {
      return (
        path: null,
        run: null,
        sound: false,
        inFrame: 0,
        outFrame: null,
        editable: false,
      );
    }
    final settings = _settingsFor(key);
    final run = _runFilesOf(key);
    return (
      path: key,
      run: run,
      sound: _landsAsSound(key),
      inFrame: run != null ? settings.runIn : settings.inFrame,
      outFrame: run != null ? settings.runOut : settings.outFrame,
      // The ends appear wherever they act: on what gets placed, and on what
      // gets registered, which comes in as its piece ([_registerFiles]).
      // 🪦Registrations went without them until a trimmer existed
      // (2026-09-24). ⛔Not on a file the pool already holds when only
      // registering: that adds nothing, so a span there would act on
      // nothing.
      editable: _placing(key) || _poolEntryFor(key) == null,
    );
  }

  /// [path]'s span as the preview's IN/OUT leave it: the pictures of its
  /// numbered run that come in ([ImportFileSettings.runIn]), or the trim
  /// of the file itself.
  void _keepSpan(String path, int start, int? end) => _setSettings(
    [path],
    (current) => _runOf(path) != null
        ? current.copyWith(
            runIn: start,
            runOut: end,
            clearRunOut: end == null,
          )
        : current.copyWith(
            inFrame: start,
            outFrame: end,
            clearOut: end == null,
          ),
  );

  /// A row names its file WITHOUT the extension, which it shows on its own:
  /// the name is what gets cut short when room runs out, the extension never
  /// is. The name is the pool's when the pool holds the file, as the pool's
  /// own row shows it (F-376).
  ///
  /// 🗣️H95 (유저 2026-11-26: 「이름엔 B3이렇게 되있는데 옵션에 B1-B5 이렇게
  /// 되있으니 알기힘듬. 이 묶인걸 옵션행에 두는게아니라 그냥 이름행에서
  /// 대체되도록」): a numbered run's row is named by the span it brings
  /// ([_runSpanWord]) in place of the picked file's name.
  ImportFileRow _tableRow(String path) {
    return ImportFileRow(
      path: path,
      name:
          _runSpanWord(path) ??
          mediaAssetNameFor(_poolEntryFor(path), path),
      extension: mediaFileNameParts(path).extension,
      modified: _modifiedOf(path),
      size: switch (_bytesOf(path)) {
        final bytes? => byteSizeLabel(bytes),
        null => '',
      },
      resolution: _resolutionOf(path),
      reading: _rowReading(path),
    );
  }

  /// The table's row at [key]: a file's, or one of its own — of its file's
  /// day — under the bundle it stands in.
  ImportFileRow _tableRowOf(String key) => switch (_ownKindOf(key)) {
    final rows? => rows.tableRow(key, _modifiedOf(rows.fileOf(key))),
    null => _tableRow(key),
  }.under(_bundleRows.lineOver(key));

  /// One row per file, one column per question (§3 of the round).
  Widget _fileTable(
    List<ImportFileRow> rows,
    List<ImportColumn<Object?>> columns,
    ImportTableMetrics metrics,
  ) => ImportFileTable(
    key: const ValueKey<String>('import-file-table'),
    enabled: !_running,
    picked: _picked,
    standing: _standing,
    onStand: (path) => setState(() => _standing = path),
    switchOf: _rowSwitch,
    onSwitched: _switchRows,
    labelOf: _rowLabel,
    onLabelEdited: _editRowLabels,
    labelListHead: _labelListHead,
    bundles: _bundlesStand ? _bundleRows.verbs : null,
    rows: rows,
    columns: columns,
    metrics: metrics,
  );

  /// The columns this window asks, in the order one answers the next: where
  /// the file goes decides whether it is baked, the bake whether the pool
  /// is asked how to keep it, and only a placed picture is fitted.
  ///
  /// 🚨THE PLACEMENT'S QUESTIONS STAND, every row or none (유저 2026-10-09:
  /// 「굽기/맞춤/옵션 다 보이는채로 ok. 보이게하고 지금처럼 - 이렇게
  /// 표시하면되」): a row they do not ask shows 「—」. ↩️They came and went
  /// with the window's place (09-11: 「즉 필요없는것들 안보이게 삭제해도됨」
  /// · 「이런건 예외야. 필요한 것만 보이게하려고」) — the user's own exception
  /// to the no-disappearing-UI rule, and the reason was the PSD column,
  /// meaningless beside other files (유저 10-09).
  ///
  /// ⛔No bake and no fit in a window a pool's door opened
  /// ([ImportDialog.poolOnly]): every row there registers, so a placement's
  /// questions cannot be asked at all (유저 2026-10-09: 「미디어패널의 경우엔
  /// 굽기 맞춤 옵션안넣어도되 … 임포트는 진짜 존재할일이 없는 구조잖아. 그런건
  /// 예외로」). The 「옵션」 column stands there (🗣️I-171-Q2, 유저 2026-11-14:
  /// 「넣는다 — 옵션 열만(굽기 · 맞춤은 그대로 없음)」): since I-171-Q1 a
  /// movie's picture and sound say what the pool keeps of it, and a row the
  /// column asks nothing of shows 「—」. ↩️From 10-09 it stood out of that
  /// window with the other two — 「옵션은 필요할지도?」 was left for when an
  /// option meant something there (F-282).
  ///
  /// ⚠️A value the CONTEXT answered — a new cut's 1:1, an expanded PSD's
  /// bake, a pooled file's carry in a mixed batch — shows locked
  /// (「1:1로 고정시켜서 노출시키도록. 비활성화된상태로」).
  List<ImportColumn<Object?>> _tableColumns() {
    bool any(bool Function(String path) test) => _listedFiles.any(test);
    final placementAsked = !widget.poolOnly;
    return [
      // The one question a setting's row is asked: the settings, or nowhere.
      _alsoOfOwnRows(_intoColumn()),
      for (final column in [
        // The layer's question, wherever something is placed (「플레이스가
        // 타임라인이면 굽기열 만들기」).
        if (placementAsked) _bakeColumn(),
        // The pool's question, asked only of a file the pool has not
        // answered (「플레이스가 타임라인일땐 그냥 품기/참조인 그 열 자체를
        // 삭제」 for pooled files, 「프로젝트의 임포트 버튼 … 품기/참조열
        // 존재하도록」 for new ones).
        if (any((path) => _keepingEntryFor(path) == null)) _fileColumn(),
        if (placementAsked) _fitColumn(),
        // A run's row's, or a picture's set apart from one (I-216) — and a
        // bundle's, wherever one can be made: a press makes a line that says
        // something there, and no column with it.
        if (_bundlesStand && !widget.placeOnly || any(_bundleAsked))
          _bundleColumn(),
        // A Photoshop document's, a movie-with-sound's, a picture's own
        // question — one column, each row its own (F-282) — in every
        // window, a pool's door's too (I-171-Q2).
        _optionColumn(),
      ])
        _alsoOfOwnRows(column),
    ];
  }

  /// [column] as every row that is no file's answers it too.
  ImportColumn<Object?> _alsoOfOwnRows(ImportColumn<Object?> column) =>
      _askedOfOwnRows(column, _ownRows);

  /// Whether [path] places as a PICTURE — the only thing a fit or a bake
  /// means anything for. A sound goes to the SE rows; a movie is a picture
  /// here, and its sound follows the 「소리」 answer — unless that answer is
  /// the sound alone.
  bool _placesPicture(String path) => !_landsAsSound(path);

  /// Whether the 「소리」 question is this row's: a movie the conform found a
  /// sound in ([_probeMovieSound]), placed or put in the pool.
  bool _asksSound(String path) => importSoundAllowed(
    kind: mediaAssetKindForPath(path),
    hasSound: _hasSound(path),
  );

  /// Whether the conform found a sound in [path]'s movie — false until it
  /// has answered.
  bool _hasSound(String path) =>
      _movieSound[normalizedMediaPath(path)] ?? false;

  /// Whether [path]'s row brings part of its movie ([importCutsAPart]).
  bool _cutsAPart(String path, ImportFileSettings settings) =>
      importCutsAPart(
        kind: mediaAssetKindForPath(path),
        hasSound: _hasSound(path),
        settings: settings,
      );

  /// Whether [path] lands as a SOUND on the SE rows — a sound file, or a
  /// movie whose 「소리」 answer is the sound alone ([importLandsAsSound]).
  bool _landsAsSound(String path) => importLandsAsSound(
    kind: mediaAssetKindForPath(path),
    settings: _settingsFor(path),
  );

  ImportColumn<Object?> _fileColumn() => ImportColumn<Object?>(
    id: 'file',
    label: AppText.strings.imFile,
    // 🗣️유저 2026-08-30: 「품기는 압축된 파일 저장시키는거라고 문장 넣는게
    // 좋을거같아」 — said where an explanation is said, as the header's
    // tooltip (F-366). It also answers a question the size column would
    // otherwise raise: the media pool shows what an asset OCCUPIES, which
    // after carrying is smaller than the file imported. ↩️It was a line
    // under the cut folder's carry chips, the one place the window asked
    // it, until F-429 made the folder's media rows of their own.
    help: [
      for (final (mode, says) in [
        (ImportFileMode.keepInside, AppText.strings.imKeepExplain),
        (ImportFileMode.reference, AppText.strings.imReferenceExplain),
      ])
        '${importModeLabel(mode)} — $says',
    ].join('\n'),
    values: ImportFileMode.values,
    labelOf: (value) => importModeLabel(value! as ImportFileMode),
    valueOf: (path) => _settingsFor(path).mode,
    // Asked only of a row that leaves an entry — a baked one leaves none
    // (F-282-Q6: 「굽는 줄의 「파일」은 「—」」).
    appliesTo: _keepsAPoolEntry,
    enabledFor: (path, value) {
      // A pooled file in a mixed batch shows the pool's answer, locked.
      if (_keepingEntryFor(path) != null) {
        return value == _settingsFor(path).mode;
      }
      return importModeAllowed(
        mode: value! as ImportFileMode,
        trimmed: _settingsFor(path).isTrimmed,
        lasting: _lasting(path),
      );
    },
    whyLocked: (path) =>
        _lasting(path) ? null : AppText.strings.imLinkNeedsAPath,
    onPick: (paths, value) => _setSettings(
      paths,
      (settings) => settings.copyWith(mode: value! as ImportFileMode),
    ),
  );

  ImportColumn<Object?> _bakeColumn() => ImportColumn<Object?>(
    id: 'bake',
    label: AppText.strings.imBake,
    style: ImportColumnStyle.toggle,
    values: const [false, true],
    labelOf: (value) => importOnOffLabel(value == true),
    valueOf: (path) => _settingsFor(path).bake,
    appliesTo: (path) =>
        _placesPicture(path) &&
        importBakeAllowed(
          kind: mediaAssetKindForPath(path),
          placing: _placing(path),
        ),
    enabledFor: (path, value) =>
        value == true ||
        !importBakeLocked(
          isPsd: importPathIsPsd(path),
          placing: _placing(path),
          psd: _settingsFor(path).psd,
          spot: _spotOf(path),
          together: _togetherRunOf(path) != null,
        ),
    onPick: (paths, value) => _setSettings(
      paths,
      (settings) => settings.copyWith(bake: value == true),
    ),
  );

  /// THE 「옵션」 COLUMN — what only some kinds of file are asked, each on
  /// its own row: a Photoshop document's (its layers kept, or merged), a
  /// movie's with a sound (its picture and sound, the picture alone, the
  /// sound alone), a picture's kind of layer. A numbered run's span is its
  /// row's name (🗣️H95, [_runSpanWord]).
  ///
  /// 🗣️유저 2026-10-09 (F-282): 「psd같은 다 해당안되는것같은건 그냥 psd라는
  /// 항목이 없어지게 하고싶은데 … BG의 해당위치에 레이어 보존 레이어
  /// 합치기 이렇게 두개 두고」 · 「옵션으로. 연번/소리도 같은칸」. ↩️Three
  /// columns — 「PSD」, 「소리」, 「연번」 — each a dash on every row but its
  /// own kind's.
  ///
  /// A run of Photoshop documents is asked what one is: its layers kept,
  /// each of its sheets is a stack of its own (🗣️F-690-Q1 = 3 「장마다 따로
  /// 펼친다」); merged, they are one layer's frames, as any run's pictures.
  ImportColumn<Object?> _optionColumn() => ImportColumn<Object?>(
    id: _optionColumnId,
    label: AppText.strings.imOptions,
    values: [
      PsdPlaceMode.expand,
      PsdPlaceMode.merge,
      MovieParts.pictureAndSound,
      MovieParts.picture,
      MovieParts.sound,
      LayerKind.image,
      LayerKind.animation,
    ],
    opensAQuestion: (value) => value == RowsNotOnSheet.values.first,
    valuesFor: _optionAnswers,
    labelOf: (value) => switch (value) {
      final PsdPlaceMode psd => importPsdLabel(psd),
      final MovieParts parts => importMoviePartsLabel(parts),
      final LayerKind kind => layerKindDisplayName(kind),
      _ => '',
    },
    valueOf: _optionAnswerOf,
    appliesTo: (path) => _optionAsked(path) != null,
    enabledFor: (path, value) => switch (value) {
      // A row's frames take the merged picture (expanding makes layers,
      // and a row takes frames).
      final PsdPlaceMode psd =>
        psd == PsdPlaceMode.merge || !importPsdLocked(widget.spot),
      // What the drop's place keeps in is not an answer to take out, and a
      // file only pointed at from the pool is taken whole
      // ([importMovieParts]).
      final MovieParts parts =>
        importMovieParts(
              parts,
              widget.spot,
              wholeFile: importTakesTheWholeFile(
                placing: _placing(path),
                mode: _settingsFor(path).mode,
              ),
            ) ==
            parts,
      // An image holds ONE picture (F-429): a row of more comes in as cels.
      final LayerKind kind => layerKindHolds(kind, _picturesKept(path) ?? 1),
      _ => true,
    },
    // A header press speaks for every row: each takes the answer of its
    // own kind, and the rest let it pass.
    onPick: (paths, value) => _setSettings(
      paths,
      (settings) => switch (value) {
        final PsdPlaceMode psd => settings.copyWith(psd: psd),
        final MovieParts parts => settings.copyWith(movieParts: parts),
        final LayerKind kind => settings.copyWith(pictureKind: kind),
        _ => settings,
      },
    ),
  );

  /// THE 「묶음」 COLUMN — whether a numbered run comes in as its run's one
  /// row, or as a row each of its pictures: set apart ([_setApart]), each
  /// picture is a row of its own — its own answers, its own switch, a
  /// picture of its own (the 「옵션」 column asks its kind) — and any of
  /// them set together again stands as the run's row ([_setTogether]).
  ///
  /// 🗣️I-216 (유저 2026-12-10): 「묶음된 항목에서 묶음말고 단일파일만
  /// 임포트하고싶을때가있음」 — -Q1 = 3 「둘 다」 (this, and the source
  /// line's 「선택한 파일만」, [_onlyPicked]) · -Q2 = 1: a column of its
  /// own, asked only of a run's row or a picture set apart from one.
  /// ↩️-Q1 drew it in the run row's 「옵션」 cell, which a picture
  /// set apart already answers its kind in. ↩️A window with neither had
  /// none: a bundle's line lets its rows out here (I-233).
  ImportColumn<Object?> _bundleColumn() => ImportColumn<Object?>(
    id: importBundleColumnId,
    label: AppText.strings.imBundle,
    style: ImportColumnStyle.toggle,
    values: const [false, true],
    labelOf: (value) => importOnOffLabel(value == true),
    valueOf: (path) => !_isApart(path),
    appliesTo: _bundleAsked,
    enabledFor: (path, value) => true,
    onPick: (paths, value) => setState(() {
      for (final path in paths.toList()) {
        value == true ? _setTogether(path) : _setApart(path);
      }
    }),
  );

  /// Whether the 「묶음」 column is [path]'s row's: a run's of more than one
  /// picture, or a picture's
  /// set apart from one.
  bool _bundleAsked(String path) =>
      _isApart(path) || (_runOf(path)?.pictures.length ?? 0) > 1;

  /// Whether [path] is a picture of a run set apart.
  bool _isApart(String path) =>
      _apartFrom.containsKey(normalizedMediaPath(path));

  /// [row]'s run, set apart: each of its pictures listed as a row of its
  /// own in the run's order where the run's row stood — the ones handed in
  /// already where they are — and the row's answers kept for when it is
  /// set together.
  void _setApart(String row) {
    final run = _runOf(row);
    if (run == null) {
      return;
    }
    final pictures = [
      for (final picture in run.pictures) _runPicturePath(row, picture),
    ];
    final listed = {for (final path in _files) normalizedMediaPath(path)};
    final mine = pictures.indexWhere(
      (picture) => normalizedMediaPath(picture) == normalizedMediaPath(row),
    );
    final added = <({String path, bool before})>[
      for (final (index, picture) in pictures.indexed)
        if (!listed.contains(normalizedMediaPath(picture)))
          (path: picture, before: index < mine),
    ];
    _answeredTogether[row] = _settings.remove(row);
    for (final picture in pictures) {
      _apartFrom[normalizedMediaPath(picture)] = row;
    }
    final at = _files.indexOf(row);
    _files.insertAll(at + 1, [
      for (final each in added)
        if (!each.before) each.path,
    ]);
    _files.insertAll(at, [
      for (final each in added)
        if (each.before) each.path,
    ]);
    _bundles.put(pictures, _bundles.of(row)?.id);
    for (final each in added) {
      _listedForApart.add(each.path);
      _probe(each.path);
    }
  }

  /// The run [picture] was set apart from, together again as the row it
  /// stood as — the pictures listed for it gone from the list, their
  /// answers with them, and the row's own answered again.
  void _setTogether(String picture) {
    final row = _apartFrom[normalizedMediaPath(picture)];
    if (row == null) {
      return;
    }
    final run = {
      for (final MapEntry(key: each, value: from) in _apartFrom.entries)
        if (from == row) each,
    };
    _apartFrom.removeWhere((_, from) => from == row);
    final gone = {
      for (final listed in _listedForApart)
        if (run.contains(normalizedMediaPath(listed))) listed,
    };
    // Together it stands where its row does, wherever each was dragged.
    _bundles
      ..put(
        _files.where((path) => run.contains(normalizedMediaPath(path))),
        _bundles.of(row)?.id,
      )
      ..put(gone, null);
    _listedForApart.removeAll(gone);
    _files.removeWhere(gone.contains);
    _settings.removeWhere((path, _) => run.contains(normalizedMediaPath(path)));
    if (_answeredTogether.remove(row) case final answered?) {
      _settings[row] = answered;
    }
    if (gone.contains(_standing)) {
      _standing = row;
    }
  }

  /// What [path]'s row may answer in the 「옵션」 column: its own kind's.
  List<Object?> _optionAnswers(String path) => switch (_optionAsked(path)) {
    _OptionAsked.psd => const [PsdPlaceMode.expand, PsdPlaceMode.merge],
    _OptionAsked.sound => const [
      MovieParts.pictureAndSound,
      MovieParts.picture,
      MovieParts.sound,
    ],
    _OptionAsked.kind => const [LayerKind.image, LayerKind.animation],
    null => const [],
  };

  /// [path]'s answer in the 「옵션」 column, its own kind's.
  Object? _optionAnswerOf(String path) {
    final settings = _settingsFor(path);
    return switch (_optionAsked(path)) {
      _OptionAsked.psd => settings.psd,
      _OptionAsked.sound => settings.movieParts,
      _OptionAsked.kind => _pictureKindOf(path),
      null => null,
    };
  }

  /// The span a run's row keeps, as its name says it (🗣️H95): 「A2–A3 (2장)」
  /// for two pictures or more, the picture's own name for one — null for a
  /// row in no run.
  ///
  /// 🗣️I-76-Q1: 「「A1–A3 (3장)」 처럼 이어지는 그림의 수가 보이고」 · F-282
  /// 시안 ④: 「연번은 들어갈 범위만(A2–A3)」.
  String? _runSpanWord(String path) {
    final kept = _runKeptOf(path);
    return kept == null
        ? null
        : _spanWord([for (final picture in kept) picture.shown]);
  }

  /// Pictures in a row as its name says them: the first and the last and
  /// how many for two or more, the one's own name for one.
  static String _spanWord(List<String> shown) => shown.length == 1
      ? shown.single
      : AppText.strings.imRunSpan(shown.first, shown.last, shown.length);

  /// Which question the 「옵션」 column asks [path]'s row, if any: a
  /// Photoshop document's only of a placed row — registering brings the
  /// file in as it is — and a movie's sound of both (🗣️I-171-Q1: in the
  /// pool it says which part is carried). A numbered run's row is asked
  /// nothing of its span here: its name says it (🗣️H95, [_tableRow]).
  ///
  /// ↩️A run was asked nothing at all, Photoshop documents' too: it came in
  /// by the answer each starts with, its layers kept, and there was no way to
  /// have its sheets as one layer's frames (검증/서피스 2026-12-27, card
  /// a-numbered-run-of-psds-is-never-asked-to-merge).
  _OptionAsked? _optionAsked(String path) {
    if (_placing(path) && importPathIsPsd(path)) {
      return _OptionAsked.psd;
    }
    // A row its run brings is asked nothing of one picture: the row is the
    // run's, as its names say it while they are measured ([_runOf]).
    if (_runOf(path) != null) {
      return null;
    }
    if (_asksSound(path)) {
      return _OptionAsked.sound;
    }
    return _asksPictureKind(path) ? _OptionAsked.kind : null;
  }

  /// Whether [path]'s row is still being read: it stands as the run its
  /// folder's names say, whose pictures are not all measured yet — asked
  /// of [_runOf], which measures the run the moment the last of its sizes
  /// is read. Its resolution cell turns the app's spinner meanwhile
  /// (🗣️F-678: 「그 줄에 로딩창 표시」).
  bool _rowReading(String path) =>
      _placing(path) &&
      !_isApart(path) &&
      _namedRunOf(path) != null &&
      !_names.measuredRuns.containsKey(normalizedMediaPath(path));

  /// Whether [path]'s row is asked what kind of layer its pictures come in
  /// as: a placed picture — a picture file's or a PDF's — that lands as a
  /// layer of its own. A row's frames take cels whatever the kind; a
  /// Photoshop document and a run are asked their own question first.
  bool _asksPictureKind(String path) =>
      _placing(path) &&
      _placesPicture(path) &&
      switch (mediaAssetKindForPath(path)) {
        MediaAssetKind.image || MediaAssetKind.pdf => true,
        _ => false,
      } &&
      !(_spotOf(path)?.makesNoRow ?? false);

  /// How many pictures [path]'s row places — its file's, as far as its span
  /// keeps them ([KeptSpan]) — or null while they are not read
  /// ([_facts]).
  int? _picturesKept(String path) {
    final pictures = _facts[normalizedMediaPath(path)]?.pictures;
    if (pictures == null || pictures < 1) {
      return null;
    }
    final settings = _settingsFor(path);
    return KeptSpan(
      length: pictures,
      inFrame: settings.inFrame,
      outFrame: settings.outFrame,
    ).count;
  }

  /// The kind [path]'s row comes in as: its answer, as far as the pictures
  /// it keeps allow ([layerKindHolding]) — the door lays it so
  /// (`placesAStill`, F-429).
  LayerKind _pictureKindOf(String path) => layerKindHolding(
    _settingsFor(path).pictureKind,
    _picturesKept(path) ?? 1,
  );

  /// The room a place is said in, whatever the layer is named (🗣️F-582-Q1,
  /// 유저 2026-11-10: 「넣을 곳도 같은 법으로 — 고정 길이 · 넘치면 생략 ·
  /// 호버로 전체」; [ImportColumn.keepsRoomFor]). A place carries a name as
  /// the row and the cell a drop aimed at ([_spotLabel]).
  ///
  /// ⚠️How long is THIS SESSION'S PICK, not the user's word: an eight-letter
  /// row with a three-digit cell — and what a bundle's line says of one: a new
  /// cut of a three-digit number with the size it is made at, and a folder.
  /// All in every window: the column is as wide whatever the window was opened
  /// for. The app's cut takes a word's END, so a longer name loses its cell
  /// first — the cost the answer was given with. One list to change.
  List<String> get _placeRoom => [
    AppText.strings.imIntoRowCell('ABCDEFGH', 999),
    AppText.strings.imIntoBlankCelsOf('ABCDEFGH'),
    _BundleRowsOfTheWindow.madeAt(
      AppText.strings.imIntoNewCutOf('999'),
      const CanvasSize(width: 9999, height: 9999),
    ),
    AppText.strings.imIntoCutsNewFolder,
  ];

  /// Where each file goes: a new layer, a new cut, a new project (I-156) —
  /// the SE rows, for a sound — or the media pool alone (「미디어」, F-282:
  /// the window's 「풀 / 타임라인」 strip, one answer for the whole batch,
  /// came down to the row).
  ImportColumn<Object?> _intoColumn() {
    final spot = widget.spot;
    return ImportColumn<Object?>(
      id: importIntoColumnId,
      label: AppText.strings.imInto,
      values: [
        if (_files.any((path) => _celsFor(path) != null))
          const _IntoBlankCels(),
        ...ImportDestination.values,
        const _SoundOnSeRows(),
        const _IntoThePool(),
      ],
      valuesFor: _intoAnswers,
      labelOf: _placeLabel,
      keepsRoomFor: _placeRoom,
      // The row whose cels they are, and the cut of the sheet a picture came
      // with, by its name: what a new layer is one of there.
      wordOf: (path, value) => switch (value) {
        _IntoBlankCels() => switch (_celsFor(path)) {
          final spot? => _spotLabel(spot),
          null => null,
        },
        ImportDestination.activeCutLayer when _placesPicture(path) =>
          _sheetRows.cutOfPictures(path),
        _ => null,
      },
      // A sound's place is the SE rows' own rule (유저 2026-09-11: 「SE1부터
      // … 겹치지 않는 … 기존 SE행 … 없으면 새 SE행」) — the one placement a
      // sound has.
      valueOf: (path) => _registersOnly(path)
          ? const _IntoThePool()
          : _landsAsSound(path)
          ? (spot is SeCellSpot ? spot : const _SoundOnSeRows())
          : _celsItDraws(path) != null
          ? const _IntoBlankCels()
          : _bundles.of(path) != null
          ? _settingsFor(path).into
          : _answeredSpot ?? _settingsFor(path).into,
      saidByItsBundle: (path) => _bundles.of(path) != null,
      appliesTo: (path) => true,
      enabledFor: (path, value) => switch (value) {
        // A file the pool already holds has nothing left to register.
        _IntoThePool() => widget.poolOnly || _poolAnswers(path),
        ImportDestination.activeCutLayer => _hasCutToPlaceIn,
        // Asked as the gate asks it, as the Create Cut button is lit (H107).
        ImportDestination.newCut =>
          widget.session.importLanding.newCutLanding(widget.spot) != null,
        _ => true,
      },
      onPick: (paths, value) => _setSettings(
        paths.where((path) => _bundles.of(path) == null),
        (settings) => _sentTo(value, settings),
      ),
    );
  }

  String _placeLabel(Object? value) => switch (value) {
    final ImportDestination into => importIntoLabel(into),
    final ImportLayerSpot dropped => _spotLabel(dropped),
    _IntoBlankCels() => AppText.strings.imIntoBlankCels,
    _SoundOnSeRows() => AppText.strings.imIntoSeRow,
    // The pool by its panel's name.
    _IntoThePool() => AppText.strings.panelMedia,
    _LeftOut() => AppText.strings.imExcluded,
    _ => '',
  };

  /// [settings] with their 「넣을 곳」 answered [value].
  static ImportFileSettings _sentTo(
    Object? value,
    ImportFileSettings settings,
  ) => switch (value) {
    _IntoThePool() => settings.copyWith(intoPool: true),
    _IntoBlankCels() => settings.copyWith(
      into: ImportDestination.activeCutLayer,
      intoPool: false,
      fillsBlankCels: true,
    ),
    final ImportDestination into => settings.copyWith(
      into: into,
      intoPool: false,
      fillsBlankCels: false,
    ),
    _ => settings.copyWith(intoPool: false),
  };

  /// The drop's place when it answered the cut, shown locked; the canvas's
  /// spot is a default and leaves the cut to the 「넣을 곳」 column
  /// (pool-drop-picks-layer-or-cut, 유저 2026-09-12).
  ImportLayerSpot? get _answeredSpot {
    final spot = widget.spot;
    return spot?.answeredDestination == null ? null : spot;
  }

  /// What [path]'s row may answer in the 「넣을 곳」 column. A drop's answer
  /// is the ONE value, so the cell shows it and opens nothing — the shape
  /// every locked answer in this table has. So is a pool's door's: every
  /// row there registers. A new project is an answer where the window has
  /// the tabs to open one in ([ImportDialog.projects]).
  List<Object?> _intoAnswers(String path) {
    final spot = widget.spot;
    final answering = _answeredSpot;
    if (widget.poolOnly) {
      return const [_IntoThePool()];
    }
    if (_landsAsSound(path)) {
      return [
        if (spot is SeCellSpot) spot else const _SoundOnSeRows(),
        if (answering == null) const _IntoThePool(),
      ];
    }
    if (answering != null) {
      return [answering];
    }
    return [
      if (_celsFor(path) != null) const _IntoBlankCels(),
      ...ImportDestination.inThisProject,
      if (widget.projects != null) ImportDestination.newProject,
      const _IntoThePool(),
    ];
  }

  /// A drop's answer in words: 「새 레이어」 for the canvas, 「새 컷」 for the
  /// storyboard's frames, the row and the cell for a row's frames or an SE
  /// cell (「A 원화 · 9번 칸」, 「S1 · 6번 칸」 — the mockup's words).
  String _spotLabel(ImportLayerSpot spot) => switch (spot) {
    AboveActiveLayerSpot() ||
    LayerSlotSpot() ||
    InFolderSpot() => AppText.strings.imIntoNewLayer,
    NewCutSpot() ||
    NewCutOfASizeSpot() => importIntoLabel(ImportDestination.newCut),
    RowFramesSpot(:final layerId, :final frameIndex) =>
      AppText.strings.imIntoRowCell(
        widget.session.layerById(layerId)?.name ?? '',
        frameIndex + 1,
      ),
    // Of any cut: a bundle's need not be the open one.
    BlankCelsSpot(:final layerId) => AppText.strings.imIntoBlankCelsOf(
      widget.session.repository
              .requireProject()
              .tracks
              .expand((track) => track.cuts)
              .expand((cut) => cut.layers)
              .where((layer) => layer.id == layerId)
              .firstOrNull
              ?.name ??
          '',
    ),
    CelsBesideSpot(:final row) => AppText.strings.imIntoBlankCelsOf(row),
    SeCellSpot(:final layerId, :final shownCell) =>
      AppText.strings.imIntoRowCell(
        widget.session.activeTrack.seLayers
                .where((layer) => layer.id == layerId)
                .firstOrNull
                ?.name ??
            '',
        shownCell + 1,
      ),
    // Never opens this window — a swap has nothing to ask (I-47) — but a
    // spot is a spot, and this one names its row.
    ReferenceSwapSpot(:final layerId) =>
      widget.session.layerById(layerId)?.name ?? '',
  };

  ImportColumn<Object?> _fitColumn() => ImportColumn<Object?>(
    id: 'fit',
    label: AppText.strings.imFit,
    values: MediaFitMode.values,
    labelOf: (value) => importFitLabel(value! as MediaFitMode),
    valueOf: (path) => _settingsFor(path).fit,
    appliesTo: (path) => _placing(path) && _placesPicture(path),
    enabledFor: (path, value) =>
        value == MediaFitMode.none ||
        !importFitLocked(
          _settingsFor(path),
          placing: _placing(path),
          inABundle: _bundles.of(path) != null,
        ),
    onPick: (paths, value) => _setSettings(
      paths,
      (settings) => settings.copyWith(fit: value! as MediaFitMode),
    ),
  );

  /// [path]'s day, `MM-DD` — what a row has space for and what a person
  /// scanning a folder of today's work is actually reading. Nothing till
  /// the disk has said it ([_weightOf]).
  String _modifiedOf(String path) {
    final stamp = _weightOf(path)?.written;
    if (stamp == null) {
      return '';
    }
    return '${stamp.month.toString().padLeft(2, '0')}-'
        '${stamp.day.toString().padLeft(2, '0')}';
  }

  /// What the disk said of each file a row speaks for, by its pool key — a
  /// run names a picture its own way, and the row it stands alone as another.
  /// Asked once: `build` reads it on every press.
  final Map<String, ({int bytes, DateTime? written})> _weights = {};

  /// The files asked of ([_weightOf]), and those of them no pass has taken
  /// yet, each with the row that brings it.
  final Set<String> _weightsAsked = {};
  final Map<String, String> _toWeigh = {};
  late final OnePassAtATime _weighings = OnePassAtATime(
    due: () => _toWeigh.isNotEmpty,
    pass: _weigh,
  );

  /// What the disk says of the file at [path], or null till it has: a
  /// worker asks it ([filesWeighed]), and every row a pass answers for says
  /// it at once. [row] is the row that brings it, where [path] is another
  /// picture of that row's run.
  ///
  /// 🔬card the-import-window-asks-each-files-size-and-day-on-the-screens-
  /// thread (2026-12-28): ↩️`build` asked the disk itself, twice a file, and
  /// a run's row for every picture of it — a run of 1500 on a shared folder
  /// stood the window still for a second (the Surface).
  ({int bytes, DateTime? written})? _weightOf(String path, {String? row}) {
    final key = normalizedMediaPath(path);
    if (_weightsAsked.add(key)) {
      if (_toWeigh.isEmpty) {
        // After this build: its other rows' files go in the same pass.
        scheduleMicrotask(_weighings.ask);
      }
      _toWeigh[path] = row ?? path;
    }
    return _weights[key];
  }

  Future<bool> _weigh() async {
    final asked = {..._toWeigh};
    _toWeigh.clear();
    final kept = _weighedInside(asked);
    final weighed = {
      ...kept,
      ...await filesWeighed([
        for (final path in asked.keys)
          if (!kept.containsKey(path)) path,
      ]),
    };
    if (!mounted) {
      return false;
    }
    setState(() {
      for (final path in asked.keys) {
        // One that is not there weighs nothing: the import says so of it.
        _weights[normalizedMediaPath(path)] =
            weighed[path] ?? (bytes: 0, written: null);
      }
    });
    return true;
  }

  /// What the pool recorded of those of [asked] that come from inside the
  /// project ([_comesFromInside]), as they were kept: its own length, and
  /// the day its carry wears (🗣️F-589-Q1, 유저 2026-11-14: 「품을 때의 날짜를
  /// 적어 두고 그것을 띄운다」). ↩️The original was asked, gone or changed
  /// since: 0 bytes of no day, or another file's.
  Map<String, ({int bytes, DateTime? written})> _weighedInside(
    Map<String, String> asked,
  ) {
    final kept = _keptInside();
    final file = widget.session.projectFile;
    return {
      for (final MapEntry(key: path, value: row) in asked.entries)
        if (_comesFromInside(row, kept))
          if (kept[normalizedMediaPath(path)] case final asset?)
            path: (
              bytes:
                  asset.identity?.lengthBytes ??
                  file.mediaStoredBytesFor(asset.path) ??
                  0,
              written: asset.carriedAs?.modified,
            ),
    };
  }

  Widget _sourceBar(BuildContext context) {
    final theme = Theme.of(context);
    final sources = [..._files, for (final rows in _ownRows) ...rows.files];
    final bundles = _bundles.all.length;
    final label = bundles > 0
        ? '${AppText.strings.imBundleCount(bundles)} · '
              '${AppText.strings.imFileCount(sources.length)}'
        : sources.isEmpty
        ? AppText.strings.imNoSource
        : sources.length == 1
        // A document's copy lies in this run's room, which is nowhere the
        // person keeps anything — the bar names the document instead.
        ? (_lasting(sources.single)
              ? sources.single
              : mediaFileName(sources.single))
        : AppText.strings.imFileCount(sources.length);
    final said = EllipsisText(
      label,
      key: const ValueKey<String>('import-source-line'),
      style: theme.textTheme.bodySmall,
    );
    final pills = _sourcePills();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      child: LayoutBuilder(
        builder: (context, room) =>
            room.maxWidth >= _sourceRowLeastIn(context)
            ? Row(
                children: [
                  Expanded(child: said),
                  const SizedBox(width: _sourceGap),
                  pills,
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: _sourceGap / 2,
                children: [said, pills],
              ),
      ),
    );
  }

  static const double _sourceGap = 8;

  /// What the source line ends in — on two rows where one does not hold
  /// both.
  Widget _sourcePills() => Wrap(
    alignment: WrapAlignment.end,
    spacing: _sourceGap,
    runSpacing: _sourceGap / 2,
    children: [
      PillStrip(
        items: [
          PillItem(
            keyValue: 'import-empty-bundle',
            label: AppText.strings.imEmptyBundle,
            selected: false,
            onTap: _busy || !_bundlesStand ? null : _bundleRows.addEmpty,
          ),
        ],
      ),
      TogglePill(
        keyValue: 'import-only-picked',
        on: _onlyPicked,
        words: _pickedWords,
        onChanged: _busy ? null : _pickedAlone,
      ),
    ],
  );

  static ({String on, String off}) get _pickedWords => (
    on: AppText.strings.imOnlyPicked,
    off: AppText.strings.imWithTheirRuns,
  );

  /// The least the source line stands on one row in: its two pills at their
  /// words, and a count beside them. Narrower, the line has a row of its own
  /// over them — ↩️the last pill was cut off at the window's edge on an
  /// upright phone (122 px of it on 360, in English).
  static double _sourceRowLeastIn(BuildContext context) {
    double wide(String word) => PillStrip.naturalWidthIn(context, [word]);
    final (:on, :off) = _pickedWords;
    return 80 +
        _sourceGap +
        wide(AppText.strings.imEmptyBundle) +
        _sourceGap +
        math.max(wide(on), wide(off));
  }

  /// Whether a picked picture comes in alone, or with the numbered run its
  /// folder holds it in ([NamesByBundle]).
  ///
  /// 🗣️I-216-Q1 = 3 (유저 2026-12-10 「둘 다」 — 「추가로 선택한 파일만? 버튼있어서
  /// 안묶고 내가 직접 선택해서 넣은거만 존재하게」): a pill of its own place on
  /// the source line. On, a picture runs with the files picked with it and
  /// no others — picked files that number together still run together.
  /// Off — as the window opens — the folder's pictures come along (I-76).
  bool _onlyPicked = false;

  void _pickedAlone(bool alone) =>
      _readRunsAgain(() => _onlyPicked = alone);

  /// How many bytes [path]'s row brings: a numbered run's row the pictures
  /// its span keeps, together ([_runKeptOf]) — the span its name says
  /// (🗣️H95) — and any other row its file. Null till the disk has said it of
  /// every one of them ([_weightOf]).
  ///
  /// 🗣️F-678 (유저 2026-12-09): 「크기는 지금 여러장 묶여도 한 장 크기만
  /// 보이는데 묶음시엔 전체 크기로 하도록」.
  int? _bytesOf(String path) {
    // Every one asked for, whatever the one before it answered.
    final each = [
      for (final file in _filesOf(path)) _weightOf(file, row: path)?.bytes,
    ];
    return each.contains(null) ? null : each.nonNulls.sum;
  }
}
