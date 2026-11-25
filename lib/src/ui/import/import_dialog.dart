import 'dart:async' show Completer, Timer, unawaited;
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart'
    show ValueListenable, visibleForTesting;
import 'package:flutter/material.dart';

import '../text/app_strings.dart';
import '../../controllers/default_project_helpers.dart'
    show newProjectToImportInto;
import '../../core/progress_share.dart';
import '../../models/attached_placement.dart';
import '../../models/import/cut_folder_edits.dart';
import '../../models/import/cut_folder_parse.dart';
import '../../models/import/import_warning.dart';
import '../../models/import/picture_run.dart';
import '../../services/import/cut_folder_listing.dart';
import '../../models/layer_id.dart';
import '../../models/kept_span.dart';
import '../../models/layer_kind.dart';
import '../../models/layer_mark.dart';
import '../../models/media_asset.dart';
import '../../models/movie_clock.dart'
    show ProjectClock, clockPulledBy, framePullOf, movieClockFor;
import '../../models/project_frame_rate.dart';
import '../../native/qa_video_decoder.dart' show QaVideoInfo;
import '../../services/import/import_layer_spot.dart';
import '../../services/import/media_import_planner.dart';
import '../../services/media/media_byte_source.dart'
    show HeldMediaBytes, HoldMediaBytes;
import '../../services/media/media_facts.dart';
import '../../services/media/movie_bytes.dart' show readHeldMovieInfo;
import '../audio/audio_conform_store.dart';
import '../media/viewer_sound.dart';
import '../../services/media/video_decode_worker.dart'
    show videoDecodeBackend;
import '../../services/pdf/pdf_render_service.dart';
import '../../services/persistence/file_type_groups.dart'
    show OpenedAs, openedAs;
import '../../services/persistence/folder_grant.dart'
    show FolderGrant, FolderPicker, MaterializeCancelled;
import '../../services/persistence/provider_documents.dart';
import '../../services/persistence/settings_file.dart';
import '../dialogs/app_progress_dialog.dart';
import '../dialogs/cloud_wait.dart';
import '../editor_session_manager.dart';
import '../open_projects.dart';
import '../session/trimmed_pieces.dart' show TrimmedPieces;
import '../timeline/layer_label_controls.dart'
    show
        LayerAttachArrowCell,
        LayerMarkChip,
        LayerMarkEdit,
        layerKindDisplayName,
        layerKindIcon,
        railGlyphOffInk;
import '../timeline/layer_rail_columns.dart'
    show
        LayerRailLeadingSlot,
        LayerTypeButton,
        layerRailLeadingCells,
        layerRailLeadingWidthTo;
import '../widgets/ellipsis_text.dart';
import 'import_file_settings.dart';
import 'import_file_table.dart';
import 'import_preview.dart';
import 'import_warnings_notice.dart';
import 'movie_rate_dialog.dart';
import 'reference_swap_words.dart';
import 'settings_rows.dart';
import '../text/byte_size_label.dart';
import '../text/pixel_size_label.dart';
import '../widgets/app_window.dart';
import '../widgets/dock_edge_splitter.dart';
import '../widgets/panel_flyout.dart'
    show PanelFlyoutChoice, PanelFlyoutValueChoices, showPanelFlyout;
import '../widgets/pill_strip.dart' show PillItem, PillStrip;
import '../text/model_vocabulary.dart';
import '../text/typed_text.dart';

part 'import_settings_rows.dart';

/// The import window (§6-z21): ONE window for every import, defaults
/// filled so the simple case is a single Enter. It picks nothing itself:
/// what the one door hands it comes in ([picked] — the menu's 「파일
/// 열기」 and 「폴더 열기」, a drop on the window, the media panel's ＋,
/// the viewer's 「미디어에 등록」), and so do files the app already holds
/// ([initialPaths]). Its table says what each source becomes, a row a
/// thing: a file, or a layer of the cut a cut FOLDER lands as — and a row
/// for what a folder leaves out, so nothing exits silently.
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
  Future<void> Function(List<FolderGrant> picked)? _window;

  /// [picked] taken into the window that stands, answering once it has
  /// closed, as a window the door opens does — null when none stands.
  Future<void>? takeIn(List<FolderGrant> picked) => _window?.call(picked);
}

class ImportDialog extends StatefulWidget {
  const ImportDialog({
    super.key,
    required this.session,
    this.initialPaths = const [],
    this.picked = const [],
    this.poolOnly = false,
    this.placeOnly = false,
    this.spot,
    this.putSettingsInPlace,
    this.projects,
    this.inbox,
    this.openFiles,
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
  final VoidCallback? openFiles;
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

  /// Files the app already holds, handed in by path (files or one folder) —
  /// a media row placed, a drag from the pool.
  final List<String> initialPaths;

  /// What the one door handed in (F-282): a pick's grants — the token that
  /// reopens a referenced file next launch, a document with no filesystem
  /// path (PICK-7) — a drop's and the viewer's paths, or a folder. Taken in
  /// as [initialPaths] are, the documents through copies of this window's.
  final List<FolderGrant> picked;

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
  /// window a settings file; one that comes anyway is left out, as a file
  /// beside a folder is.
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
/// what: the row's answers, [settings].
typedef _Landing = ({
  EditorSessionManager session,
  ImportLayerSpot? spot,
  ImportFileSettings settings,
});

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
  /// a PDF by PDFium as it opens ([PdfOpeningReads]).
  void reading(double fraction) =>
      _in(_Stretch.read, AppText.strings.imStepReading, fraction);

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

/// Which question the 「옵션」 column asks a row.
enum _OptionAsked {
  /// A Photoshop document's: its layers kept, or merged.
  psd,

  /// A movie's with a sound: picture and sound, picture, or sound.
  sound,

  /// A picture's, as a cut folder's picture is asked it (F-429): what kind
  /// of layer it comes in as — an image for ONE picture until someone picks
  /// another ([LayerKind.bornOfOnePicture]), and as far as its pictures
  /// allow.
  kind,
}

/// The Into answer a SOUND gives: the track's SE rows, by their own rule.
final class _SoundOnSeRows {
  const _SoundOnSeRows();

  /// What its popup row is keyed by.
  @override
  String toString() => 'se-rows';
}

/// The 「옵션」 answer of a cut folder's layer: the cels it brings, only
/// shown here — one answer, so the cell stands locked and says the span
/// ([_folderOption]). A numbered run's file row says its span by its name
/// instead (🗣️H95, [_runSpanWord]).
final class _RunSpan {
  const _RunSpan();

  /// What its popup row would be keyed by.
  @override
  String toString() => 'run';
}

/// The Into answer of a file that only registers: the media pool, placed
/// nowhere ([ImportFileSettings.intoPool]).
final class _IntoThePool {
  const _IntoThePool();

  /// What its popup row is keyed by.
  @override
  String toString() => 'pool';
}

/// The Into answer of what a cut folder leaves out: nowhere — said on its
/// row ([_FolderLeftOutRow]), so nothing goes silently.
final class _LeftOut {
  const _LeftOut();

  /// What its popup row would be keyed by.
  @override
  String toString() => 'left-out';
}

/// The Into answer of a cut folder's correction riding its symbol's own
/// layer: wherever that goes, as its attach row (🗣️F-429-Q5: 「기준
/// 행(A)을 따라감」 · 「기본값 따라가고 넣을곳 컷일때도 기본값대로 따라가게.
/// 물론 넣을곳 변경가능」) — worded on its row as the timeline's drag words
/// an attach ([_ImportDialogState._attachWord]).
final class _WithItsBase {
  const _WithItsBase();

  /// What its popup row is keyed by.
  @override
  String toString() => 'with-its-base';
}

/// A row of the table that stands for no one file of its own: what a cut
/// FOLDER brings ([CutFolderParseResult]) — a symbol's layer or a picture,
/// each a layer it lands — and the row naming what it leaves out.
///
/// 🗣️F-429 (유저 2026-10-21): 「일반 임포트창 거의 그대로」 — a folder's
/// layers are rows of the window every file comes in through, asked its
/// columns. ↩️A folder had a table of its own that read the parse out, and
/// a column of knobs answering for the whole folder at once.
sealed class _FolderRow {
  const _FolderRow();
}

/// A symbol's own layer, or a correction riding it ([ParsedCelLayer]).
final class _FolderLayerRow extends _FolderRow {
  const _FolderLayerRow(this.layer);

  final ParsedCelLayer layer;
}

/// A `_BG`/`_BOOK` picture ([ParsedPicture]).
final class _FolderPictureRow extends _FolderRow {
  const _FolderPictureRow(this.picture);

  final ParsedPicture picture;
}

/// What the folder leaves out, named on one row: what its parse excluded,
/// the sheets and work files the import does not read, and what was handed
/// in beside it.
final class _FolderLeftOutRow extends _FolderRow {
  const _FolderLeftOutRow(this.names);

  final List<String> names;
}

/// What a column asks the rows a cut folder brings ([_FolderRow]) where the
/// [ImportColumn] it rides asks a file: the answers a row is asked — none,
/// and its cell is a dash; one it can give, and it stands locked — the one
/// it gives, and what a pick changes.
class _FolderColumn {
  const _FolderColumn({
    required this.answers,
    required this.valueOf,
    this.enabledFor,
    this.wordOf,
    this.onPick,
  });

  final List<Object?> Function(_FolderRow row) answers;
  final Object? Function(_FolderRow row) valueOf;

  /// Whether [row] can give an answer it is asked — every one, when null.
  final bool Function(_FolderRow row, Object? value)? enabledFor;
  final String? Function(_FolderRow row, Object? value)? wordOf;
  final void Function(Iterable<_FolderRow> rows, Object? value)? onPick;
}

/// The left-out row's key in the table.
const _leftOutKey = 'folder-left-out';

/// The table's key for the folder's row kept by [rowKey] — no file's path
/// begins so.
String _folderRowKey(String rowKey) => 'folder:$rowKey';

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
  String? _folder;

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
  bool _registersOnly(String path) =>
      widget.poolOnly ||
      ((_settings[path] ?? _seedFor(path)).intoPool && _poolAnswers(path));

  /// Whether 「미디어」 is still an answer for [path]: a file the pool does
  /// not hold — one it holds has nothing left to register, so it is placed
  /// (09-11, above) — or a file a cut folder lists, which stays where the
  /// pool has it: a folder brought in again places nothing it was not asked
  /// to (F-429-Q4: its media rows start on 「미디어」), and the pool takes no
  /// file twice ([MediaPool.importMediaFiles]).
  bool _poolAnswers(String path) =>
      _folder != null || _poolEntryFor(path) == null;

  /// Whether [path]'s row is placed somewhere — every question but the
  /// pool's changes meaning with it, per row.
  bool _placing(String path) => !_registersOnly(path);

  /// Whether a placement has a cut to land a new layer in: the cut a folder
  /// lands as — made, and opened, before anything else of the press is
  /// placed ([_importAll]) — or the open one.
  bool get _hasCutToPlaceIn =>
      _folderLandsAsOneCut || widget.session.activeCutOrNull != null;

  /// Whether the folder lands as ONE cut — 넣을 곳 「컷」, every row of it a
  /// new layer there — rather than each row where 「커스텀」 sends it
  /// ([CutFolderEdits.custom]).
  bool get _folderLandsAsOneCut => _folder != null && !_folderEdits.custom;

  /// One answer set per FILE. The window used to hold one for the whole
  /// batch and be wrong about at least one file most of the time.
  final Map<String, ImportFileSettings> _settings = {};

  /// Rows a cell press speaks for. Empty means "the row you pressed".
  final Set<String> _selected = {};

  /// How wide the list is once the splitter has moved it — null until then,
  /// which means 「wide enough for its columns and a readable name」.
  ///
  /// It was a fixed 420px, and the fixed columns took 368 of it: the name
  /// got 20px and did not show at all (유저 2026-09-11: 「이름은
  /// 표시도안되고. 제대로 효율좋게 하자」).
  double? _tableWidth;

  /// The copies this window read documents through — files the picker
  /// handed over with no filesystem path (PICK-7, Drive on Android), each
  /// brought into this run's room under the document's own name.
  ///
  /// 🗣️유저 2026-09-27: 「안한것 다 해줘. 임포트 드라이브로 할때라던가」.
  /// Such a file is CARRIED — its copy goes with the run, so there is
  /// nothing lasting to point at ([importModeAllowed]) — and the copy is let
  /// go of when a pick replaces it or the window closes: by then the staged
  /// bytes are the project's, and a second copy that stays is what 유저
  /// 08-27 refused (「사본 남으면 진짜 용서안할게」).
  final Set<String> _intakeCopies = {};

  /// Whether [path] will still be where it is when the project opens next.
  bool _lasting(String path) => !_intakeCopies.contains(path);

  ImportFileSettings _settingsFor(String path) {
    final kind = mediaAssetKindForPath(path);
    final resolved = resolvedImportSettings(
      // Untouched rows answer with their seed ([_seedFor]) — without a movie's
      // sound on a picture row's frames.
      _settings[path] ?? _seedFor(path),
      kind: kind,
      isPsd: importPathIsPsd(path),
      placing: _placing(path),
      hasActiveCut: _hasCutToPlaceIn,
      lasting: _lasting(path),
      spot: widget.spot,
      runLength: _runOf(path)?.pictures.length,
    ).copyWith(
      intoPool: _registersOnly(path),
      // While a cut folder lands as one cut, every placement is a new layer
      // of it — a media row's too (F-429-Q4: 「새 레이어 · 미디어 중에서
      // 고릅니다」); under 「커스텀」 a media row is asked what every file is.
      into: _folderLandsAsOneCut ? ImportDestination.activeCutLayer : null,
    );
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
  /// the entry of the pool the row lands its file in — this project's, or
  /// none for a row bound for a new project, whose pool holds nothing yet
  /// (I-156).
  MediaAsset? _keepingEntryOf(String path, ImportFileSettings settings) =>
      importLandsInANewProject(
        kind: mediaAssetKindForPath(path),
        settings: settings,
        placing: _placing(path),
      )
      ? null
      : _poolEntryFor(path);

  /// The pool entry that has answered how [path] is kept, as its row stands
  /// ([_keepingEntryOf]).
  MediaAsset? _keepingEntryFor(String path) =>
      _keepingEntryOf(path, _settingsFor(path));

  /// Whether [path]'s row lands its file in a NEW PROJECT of its own
  /// ([importLandsInANewProject], I-156).
  bool _landsInANewProject(String path) => importLandsInANewProject(
    kind: mediaAssetKindForPath(path),
    settings: _settingsFor(path),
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
  bool _takesAnew(String path) =>
      !widget.initialPaths.contains(path) &&
      (_poolEntryFor(path)?.carried ?? false) &&
      !_landsInANewProject(path);

  /// Whether what comes in of [path] is the file itself rather than this
  /// project's copy: a file the press takes anew ([_takesAnew]), and one a
  /// row lands in a new project, which holds no copy (I-156).
  bool _readsTheFileItself(String path) =>
      _takesAnew(path) || _landsInANewProject(path);

  /// Where the window reads [path]'s bytes: the file itself where that is
  /// what comes in ([_readsTheFileItself]), the project's copy first
  /// otherwise.
  Future<HeldMediaBytes> _holdBytes(String path) => _readsTheFileItself(path)
      ? widget.session.projectFile.holdFileBytes(path)
      : widget.session.projectFile.holdMediaBytes(path);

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
    ImportFileSettings Function(ImportFileSettings) change,
  ) {
    // A row answers for the files it brings ([_fileRows]): sent to the
    // pool, each of them is a file of the pool's again, and a row of its
    // own — as it was handed in.
    final rows = _fileRows;
    final readItself = {
      for (final path in paths)
        for (final each in [path, ...?rows[path]])
          each: _readsTheFileItself(each),
    };
    setState(() {
      for (final path in readItself.keys) {
        _settings[path] = change(_settings[path] ?? _seedFor(path));
      }
    });
    // An answer that moves where the window reads a row — this project's
    // copy, or the file itself for a row bound for a new project (I-156) —
    // has its size read again from there: what it shows is what comes in.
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
  ImportFileSettings get _seed => seedImportSettings(spot: widget.spot);

  /// What an untouched row of [path] answers: [_seed], with the span, the
  /// fit and the kind of one picture the pool entry's PRESET says when the
  /// pool holds [path] ([MediaPreset]) — a placement copies its file's
  /// preset as it is made, and the row is where the window asks what the
  /// placement is.
  ImportFileSettings _seedFor(String path) {
    final preset = _poolEntryFor(path)?.preset;
    return preset == null
        ? _seed
        : _seed.copyWith(
            inFrame: preset.inFrame,
            outFrame: preset.outFrame,
            fit: preset.fit,
            pictureKind: preset.pictureKind,
          );
  }

  /// The file names of each folder a picked picture lives in, read ONCE.
  final Map<String, List<String>?> _folderNames = {};

  /// Each listed picture's run by its names alone ([pictureRunOf]), by its
  /// pool key — before a size has been asked of it — with where each
  /// picture beside it stands, by name ([_besideOf]). One cache for both:
  /// a run's pictures are read at the paths its names were found at.
  final Map<String, ({PictureRun? run, Map<String, String> at})> _namedRuns =
      {};

  /// Each listed picture's run once every picture of it is measured — by
  /// its pool key, as [_namedRuns] — which nothing changes after but a
  /// file handed in ([_handIn]).
  final Map<String, PictureRun?> _measuredRuns = {};

  /// [path]'s run as the pictures beside it name it ([pictureRunOf]) —
  /// null for a file that is no picture, or runs with none.
  PictureRun? _namedRunOf(String path) => _named(path).run;

  /// Where [picture] of [path]'s run stands.
  String _runPicturePath(String path, RunPicture picture) =>
      _named(path).at[picture.file]!;

  ({PictureRun? run, Map<String, String> at}) _named(String path) {
    if (mediaAssetKindForPath(path) != MediaAssetKind.image) {
      return (run: null, at: const {});
    }
    return _namedRuns.putIfAbsent(normalizedMediaPath(path), () {
      final at = _besideOf(path);
      return (
        run: pictureRunOf(
          mediaFileName(path),
          at.keys,
          folderName: mediaParentFolderName(path),
        ),
        at: at,
      );
    });
  }

  /// The pictures [path] can run with, each at its path by its name: the
  /// files of its folder, and the files handed in with it whose name its
  /// folder has none of.
  ///
  /// 🗣️H71 (유저 2026-11-24): 「안드 파일임포트시 a1만열리고 그 뒤
  /// a2부터 a18까지 연결임포트가 안됨 … 이는 전플랫폼 통일」 — a document
  /// a provider hands over (Drive on Android) is read through a copy of
  /// its own, each in a folder of its own ([ProviderDocuments.copyIn]), so
  /// its folder lists it alone: the pictures picked with it are its run's
  /// as a folder's are. The files a folder's walk lists are not handed in.
  Map<String, String> _besideOf(String path) {
    final folder = File(path).parent.path;
    final names = _folderNames.putIfAbsent(folder, () {
      try {
        return [
          for (final entry in Directory(folder).listSync())
            if (entry is File) mediaFileName(entry.path),
        ];
      } on FileSystemException {
        return null;
      }
    });
    final at = {
      for (final name in names ?? const <String>[]) name: '$folder/$name',
    };
    if (_folder == null) {
      for (final handed in _files) {
        at.putIfAbsent(mediaFileName(handed), () => handed);
      }
    }
    return at;
  }

  /// [paths] listed as files handed in, each asked of ([_probe]) once all
  /// of them are: a picture runs with the ones handed in beside it
  /// ([_besideOf]), so the runs read before them are read again.
  void _handIn(Iterable<String> paths) {
    _files.addAll(paths);
    _namedRuns.clear();
    _measuredRuns.clear();
    paths.forEach(_probe);
  }

  /// The numbered run [path] is part of, when its row is placed — null for
  /// a file in none, and for one whose pictures are still being measured
  /// ([_probeRun]): the run stops where the size changes ([sameSizeRunOf]).
  ///
  /// 🗣️I-76 (유저 2026-10-06): 「A1 임포트하면 A2,A3같은 파일들 인식해서」 ·
  /// F-392 (10-17): 「그냥 A면 이라는거 없이 숫자면 연속되도록」 · 「중간에
  /// 해상도 다른거만나면 항목으로서 독립시키도록」.
  PictureRun? _runOf(String path) {
    if (!_placing(path)) {
      return null;
    }
    final key = normalizedMediaPath(path);
    if (_measuredRuns.containsKey(key)) {
      return _measuredRuns[key];
    }
    final named = _namedRunOf(path);
    if (named == null) {
      return null;
    }
    final sizeKeys = {
      for (final picture in named.pictures)
        picture.file: normalizedMediaPath(_runPicturePath(path, picture)),
    };
    if (!sizeKeys.values.every(_facts.containsKey)) {
      return null;
    }
    return _measuredRuns[key] = sameSizeRunOf(
      named,
      mediaFileName(path),
      (file) => _facts[sizeKeys[file]]?.size,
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

  /// [path]'s run when its span keeps two pictures or more: they come in as
  /// one layer's frames. One comes in alone ([_placeRun]).
  PictureRun? _togetherRunOf(String path) =>
      (_runKeptOf(path)?.length ?? 0) > 1 ? _runOf(path) : null;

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
  void _probeRun(String path) {
    for (final picture in _namedRunOf(path)?.pictures ?? const <RunPicture>[]) {
      _readFacts(
        _runPicturePath(path, picture),
        wanted: () => _files.contains(path),
      );
    }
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
  /// size at 1:1 and how many pictures it holds — and each picture's it
  /// runs with ([_probeRun]), by pool key: null for one that has none, a
  /// sound, or that could not be read. A file not here is still waiting its
  /// turn (F-375).
  final Map<String, MediaFacts?> _facts = {};

  /// The reads, ONE AT A TIME in the order the files were listed: a
  /// picture's header is read off its whole file in memory, so a batch read
  /// at once would hold every file of it together.
  Future<void> _factReads = Future<void>.value();

  /// [path]'s facts read in its turn, while [wanted] — while it is listed,
  /// unless a caller says otherwise.
  void _readFacts(String path, {bool Function()? wanted}) {
    final key = normalizedMediaPath(path);
    _factReads = _factReads.then((_) async {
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

  CutFolderParseResult? _parsed;

  /// What the window changed of a cut folder's own answers — each row's
  /// colour label, kind and fit ([CutFolderEdits]); the cut's name is
  /// [_cutName]'s.
  ///
  /// ↩️The folder's fit and its media's carry were one answer each for the
  /// whole folder, in a column of their own; the fit is each row's now, and
  /// the media are rows asked what every file is asked (F-429-Q4).
  CutFolderEdits _folderEdits = const CutFolderEdits();

  /// The cut's name: filled with the one the folder gives and changed as
  /// typed (🗣️F-429: 「컷 이름 읽어오는 거 등 규칙에 맞춰서 입력은 해두되 그거
  /// 사용자가 변경할수있게」) — left empty, the folder's own again.
  final TextEditingController _cutName = TextEditingController();

  /// The rows a cut folder brings that are no file of their own
  /// ([_FolderRow]), by their key in the table, in the TIMELINE's order —
  /// the top layer first (유저 F-429: 「순서도 타임라인에맞춰서 일반적으로
  /// A레이어가 밑이고 B가 위니」).
  Map<String, _FolderRow> _folderRows = const {};

  /// What the folder leaves out, said on the table's last row — null when it
  /// leaves nothing out.
  _FolderLeftOutRow? _leftOut;

  /// Whether the folder's cut has landed: its rows leave the table as a file
  /// that landed leaves it ([_runImport]), and a second press brings in only
  /// what is still listed.
  bool _folderLanded = false;

  /// The folder's row at [key] — null for a file's.
  _FolderRow? _folderRowAt(String key) =>
      _folderRows[key] ?? (key == _leftOutKey ? _leftOut : null);

  /// What the settings files handed in bring: a row a setting.
  late final _SettingsRowsOfTheWindow _settingsRows = _SettingsRowsOfTheWindow(
    setState,
  );

  /// Every row of the table by its key, in its order: the folder's layers,
  /// the files, the settings, and what the folder leaves out.
  List<String> get _rowKeys => [
    ..._folderRows.keys,
    ..._listedFiles,
    ..._settingsRows.keys,
    if (_leftOut != null) _leftOutKey,
  ];

  /// The files handed in that stand as rows ([_fileRows]), in their order.
  List<String> get _listedFiles => [..._fileRows.keys];

  /// The files handed in as the table lists them: a row each — and, by
  /// each row, the files handed in that it brings: the other pictures of
  /// the numbered run it is placed with ([_broughtRunOf]), which stand as
  /// no row of their own.
  ///
  /// 🗣️F-595 ① (유저 2026-11-15: 「A1부터 A8까지 … 8개 선택해서 드롭해서
  /// 스샷과 같은 동일한것이 생기는 상황이 발생. 그러니 이 경우 하나로
  /// 합쳐지도록. 여러개 중복으로 안생기고」) — a row is its run: A1–A8
  /// handed in together are A1's row, as A1 handed in alone is. A file that
  /// only registers is a file of the pool's, a row of its own whatever run
  /// it is in. ↩️A row each file, and two rows of one run brought one layer
  /// where their cells agreed (`4687d94cb`, 10-10 — a run's rows could
  /// answer apart then).
  Map<String, List<String>> get _fileRows {
    final rows = <String, List<String>>{};
    final bringer = <String, String>{};
    for (final path in _files) {
      if (bringer[normalizedMediaPath(path)] case final row?
          when _placing(path)) {
        rows[row]!.add(path);
        continue;
      }
      rows[path] = [];
      for (final picture
          in _broughtRunOf(path)?.pictures ?? const <RunPicture>[]) {
        bringer.putIfAbsent(
          normalizedMediaPath(_runPicturePath(path, picture)),
          () => path,
        );
      }
    }
    return rows;
  }

  /// The run [path]'s row is placed with: as its sizes say once they are
  /// read ([_runOf]), and by its names till then ([_namedRunOf]) — so eight
  /// pictures of one run handed in stand as one row from the first frame,
  /// and a picture of another size among them stands as its own once read.
  PictureRun? _broughtRunOf(String path) {
    if (!_placing(path)) {
      return null;
    }
    final measured = _runOf(path);
    return measured != null ||
            _measuredRuns.containsKey(normalizedMediaPath(path))
        ? measured
        : _namedRunOf(path);
  }
  bool _running = false;
  _Said _status = const _Sentence('');

  /// Sources the drop carried but this window cannot act on (the folder
  /// path wins when a folder is among them) — listed so nothing exits
  /// silently.
  final List<String> _ignoredSources = [];

  /// One stat per file for the size warning, kept because `build` asks and
  /// `build` runs on every chip tap.
  final Map<String, int> _fileSizes = {};

  @override
  void initState() {
    super.initState();
    _wait.status.addListener(_waitChanged);
    _wait.waiting.addListener(_waitChanged);
    _takeIn(widget.initialPaths, widget.picked);
    widget.inbox?._window = _takenFromTheDoor;
  }

  /// What the one door brings while this window stands ([ImportWindowInbox])
  /// — taken in as what it opened on was.
  Future<void> _takenFromTheDoor(List<FolderGrant> picked) {
    setState(() => _takeIn(const [], picked));
    return _closed.future;
  }

  /// Done when the window has gone.
  final Completer<void> _closed = Completer<void>();

  /// [paths] and [picked] taken in — what the window opens on, and what the
  /// door brings it after ([_takenFromTheDoor]), by the one law.
  void _takeIn(List<String> paths, List<FolderGrant> picked) {
    // A grant's path is taken now, as a path handed in is — the first frame
    // shows the files, not an empty window that fills a frame later. Its
    // token is kept for the run ([_pickedGrants]); a document's bytes come
    // after, under the wait a pick's always came under.
    final grantedPaths = [for (final grant in picked) ?grant.path];
    _pickedGrants.addAll([
      for (final grant in picked)
        if (grant.path != null) grant,
    ]);
    final documents = [
      for (final grant in picked)
        if (grant.document != null) grant,
    ];
    if (documents.isNotEmpty) {
      // Once this build is done: the wait the copies go under redraws.
      unawaited(Future<void>.microtask(() => _takeDocuments(documents)));
    }
    final hadFolder = _folder != null;
    final settingsFiles = <String>[];
    final handed = <String>[];
    for (final path in [...paths, ...grantedPaths]) {
      if (Directory(path).existsSync()) {
        if (_folder == null) {
          _folder = path;
        } else {
          _ignoredSources.add(path);
        }
      } else if (_isSettingsFile(path)) {
        settingsFiles.add(path);
      } else {
        handed.add(path);
      }
    }
    _takeSettingsFiles(settingsFiles);
    if (_folder == null) {
      _handIn(handed);
    } else {
      // A folder came with loose files: the folder is the import, the
      // files are listed as ignored (one window, one source shape).
      _ignoredSources.addAll([...handed, if (!hadFolder) ..._files]);
      if (!hadFolder) {
        _files.clear();
        _readFolder();
      }
    }
  }

  @override
  void dispose() {
    if (widget.inbox?._window == _takenFromTheDoor) {
      widget.inbox?._window = null;
    }
    _closed.complete();
    _factsShowing?.cancel();
    // A copy still on its way is stopped: nothing is left to take it.
    _wait.cancel();
    _wait.status.removeListener(_waitChanged);
    _wait.waiting.removeListener(_waitChanged);
    _wait.dispose();
    _step.dispose();
    _cutName.dispose();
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
  /// ([_readablePathsOf]) — beside a folder they are left out, as a file
  /// handed in with one is.
  Future<void> _takeDocuments(List<FolderGrant> documents) async {
    final paths = await _readablePathsOf(documents);
    if (paths.isEmpty || !mounted) {
      return;
    }
    final files = [
      for (final path in paths)
        if (!_isSettingsFile(path)) path,
    ];
    final beside = _folder != null;
    setState(() {
      _takeSettingsFiles(paths.where(_isSettingsFile));
      if (beside) {
        _ignoredSources.addAll(files);
        if (_parsed case final parsed?) {
          _leftOut = _leftOutOf(parsed);
        }
      }
    });
    if (beside) {
      files.forEach(_probe);
    } else {
      _handIn(files);
    }
  }

  /// Whether [path] is a settings file, which comes in as its rows
  /// ([_settingsRows]).
  static bool _isSettingsFile(String path) =>
      openedAs(path) == OpenedAs.settings;

  /// The settings files at [paths], each taken as its rows — or left out,
  /// beside a folder and where nothing puts settings in place
  /// ([ImportDialog.putSettingsInPlace]). One that is no settings file this
  /// build reads is named in the warnings the status line opens.
  void _takeSettingsFiles(Iterable<String> paths) {
    final unread = <WarningLine>[];
    for (final path in paths) {
      if (_folder != null || widget.putSettingsInPlace == null) {
        _ignoredSources.add(path);
      } else if (!_settingsRows.take(path, _textOf(path))) {
        final name = mediaFileName(path);
        unread.add(partsOf(AppText.strings.imUnreadable(name), about: name));
      }
    }
    if (unread.isNotEmpty) {
      _status = _Warnings([
        if (_status case _Warnings(:final lines)) ...lines,
        ...unread,
      ]);
    }
  }

  /// What the file at [path] holds as text — none where it does not read.
  static String _textOf(String path) {
    try {
      return File(path).readAsStringSync();
    } on Object {
      return '';
    }
  }

  /// What each of [picked] is read from: its own path, or — a document with
  /// no filesystem path (PICK-7) — a copy brought into this run's room
  /// ([_intakeCopies]) under the wait, the clock and the Stop a cloud file's
  /// placement waits with ([_readableForImport]). A document that does not
  /// come is left out and named in the warnings the status line opens.
  Future<List<String>> _readablePathsOf(List<FolderGrant> picked) async {
    final paths = <String>[];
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
          paths.add(copy);
        }
      } else if (grant.path case final path?) {
        paths.add(path);
      }
    }
    if (picked.any((grant) => grant.document != null)) {
      setState(
        () => _status = _Warnings(missed),
      );
    }
    return paths;
  }

  void _readFolder() {
    final folder = _folder;
    if (folder == null) {
      _parsed = null;
      return;
    }
    final directory = Directory(folder);
    if (!directory.existsSync()) {
      _parsed = null;
      _status = _Sentence(AppText.strings.imFolderGone);
      return;
    }
    final List<CutFolderEntry> entries;
    try {
      // SYNCHRONOUS where the import door's walk is asynchronous: the pick
      // that names the folder reads it inside its own frame. The walk is
      // each caller's; what a listed entity MEANS is shared.
      entries = cutFolderEntriesFrom(
        folder,
        directory.listSync(recursive: true),
      );
    } on FileSystemException catch (error) {
      _parsed = null;
      _status = _Sentence(AppText.strings.imFolderUnreadable(error.message));
      return;
    }
    final parsed = _parsed = parseCutFolderAt(folder, entries: entries);
    _takeFolderRows(folder, parsed);
  }

  /// [parsed] as the table lists it: its layers in the timeline's order
  /// ([_folderRows]); its timesheet scans and reference movie as FILES,
  /// asked what every file is asked and starting on the pool, where the
  /// folder import always put them (🗣️F-429-Q4: 「미디어 행만 넣을 곳을 고를
  /// 수 있게」 — 처음엔 미디어); and what it leaves out ([_leftOut]). What it
  /// said of itself is the status line's, as a run's warnings are.
  void _takeFolderRows(String folder, CutFolderParseResult parsed) {
    _cutName.text = _folderEdits.nameOf(parsed);
    _folderRows = {
      // The planner stands a folder's pictures at the bottom and its layers
      // over them in the parse's order — read top-down, as the timeline is.
      for (final layer in parsed.layers.reversed)
        _folderRowKey(layer.rowKey): _FolderLayerRow(layer),
      for (final picture in parsed.pictures.reversed)
        _folderRowKey(picture.rowKey): _FolderPictureRow(picture),
    };
    for (final MapEntry(:key, value: row) in _folderRows.entries) {
      _readFacts(
        _folderFilesOf(row).first,
        wanted: () => _folderRows.containsKey(key),
      );
    }
    // By name, as a file dialog lists them: the walk's order is the
    // platform's, and the same folder reads the same on every machine.
    final media = [
      for (final reference in parsed.references)
        if (_isMediaRow(reference.kind)) reference.file,
    ]..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    for (final file in media) {
      final path = cutFolderFilePath(folder, file);
      _files.add(path);
      _settings[path] = _seedFor(path).copyWith(intoPool: true);
      _probe(path);
    }
    _leftOut = _leftOutOf(parsed);
    if (parsed.warnings.isNotEmpty) {
      _status = _Warnings([
        for (final warning in parsed.warnings)
          warning.partsFor(AppText.language),
      ]);
    }
  }

  /// Whether a folder's reference of [kind] is a FILE of the window's —
  /// a timesheet scan or the reference movie, which the folder import always
  /// registered; the timing sheets and work files it never read are left
  /// out.
  static bool _isMediaRow(ParsedReferenceKind kind) =>
      kind == ParsedReferenceKind.timesheetScan ||
      kind == ParsedReferenceKind.movie;

  /// The row naming what [parsed] leaves out, each once — null when it
  /// leaves nothing: a file by its name, what lies inside a folder by the
  /// folder's (「_old/」) — a folder left out whole is its files' folder —
  /// the sheets and work files the import does not read, and what was handed
  /// in beside the folder.
  _FolderLeftOutRow? _leftOutOf(CutFolderParseResult parsed) {
    final names = {
      for (final exclusion in parsed.excluded) _topNameOf(exclusion.path),
      for (final reference in parsed.references)
        if (!_isMediaRow(reference.kind)) _topNameOf(reference.file),
      for (final source in _ignoredSources) mediaFileName(source),
    };
    final shown = [
      for (final name in names)
        if (!names.contains('$name/')) name,
    ];
    return shown.isEmpty ? null : _FolderLeftOutRow(shown);
  }

  /// [relativePath]'s first name — with its slash when it is a folder's.
  static String _topNameOf(String relativePath) {
    final slash = relativePath.indexOf('/');
    return slash < 0 ? relativePath : relativePath.substring(0, slash + 1);
  }

  bool get _canImport =>
      !_busy &&
      (_comingIn.isNotEmpty ||
          (_folderToLand != null && _folderComesIn) ||
          _settingsRows.inPlace.isNotEmpty);

  /// The listed rows the press brings in: every one not switched off
  /// ([_fileComesIn]).
  Iterable<String> get _comingIn => _listedFiles.where(_fileComesIn);

  /// Whether the file row at [path] comes in — its own answer
  /// ([ImportFileSettings.imports]), given for the pictures it brings too
  /// ([_setSettings]).
  bool _fileComesIn(String path) =>
      (_settings[path] ?? _seedFor(path)).imports;

  /// Whether the folder's cut lands on the press — unless every row of it
  /// that brings something is switched off, which leaves nothing of it to
  /// land.
  bool get _folderComesIn {
    final layers = [
      for (final row in _folderRows.values) ?_folderLayerOf(row),
    ];
    return layers.isEmpty ||
        layers.any((layer) => _folderEdits.comesIn(layer.key));
  }

  /// [key]'s switch ([ImportFileTable.switchOf]) — by the answer each kind
  /// of row already keeps of whether it comes in: a file's own
  /// ([_fileComesIn]), a folder row's the folder's ([CutFolderEdits.comesIn]),
  /// a settings row's its 「제외」 ([_SettingsRowsOfTheWindow.switchOf]),
  /// which its switch and its 넣을 곳 both say. None for what a folder
  /// leaves out: nothing of it comes in to switch.
  ImportRowSwitch? _rowSwitch(String key) => switch (_folderRowAt(key)) {
    final row? => switch (_folderLayerOf(row)) {
      final layer? => (on: _folderEdits.comesIn(layer.key), locked: false),
      null => null,
    },
    null when _settingsRows.holds(key) => _settingsRows.switchOf(key),
    null => (on: _fileComesIn(key), locked: false),
  };

  /// The rows [keys] switched [on], each in the answer its kind keeps
  /// ([_rowSwitch]).
  void _switchRows(Iterable<String> keys, bool on) {
    final files = <String>[];
    final settings = <String>[];
    final folderKeys = <String>{};
    for (final key in keys) {
      switch (_folderRowAt(key)) {
        case final row?:
          if (_folderLayerOf(row) case final layer?) {
            folderKeys.add(layer.key);
          }
        case _ when _settingsRows.holds(key):
          settings.add(key);
        default:
          files.add(key);
      }
    }
    if (files.isNotEmpty) {
      _setSettings(files, (settings) => settings.copyWith(imports: on));
    }
    _settingsRows.switchRows(settings, on);
    if (folderKeys.isNotEmpty) {
      final off = _folderEdits.switchedOff;
      setState(
        () => _folderEdits = _folderEdits.copyWith(
          switchedOff: on ? off.difference(folderKeys) : off.union(folderKeys),
        ),
      );
    }
  }

  /// The folder whose cut the press lands — null when there is none, it
  /// could not be read, or its cut has landed already ([_folderLanded]).
  String? get _folderToLand =>
      _parsed == null || _folderLanded ? null : _folder;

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

  void _waitChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  /// The window's status line: a wait's own while there is one, else what
  /// the window last had to say — and, where it has nothing to say, that
  /// what goes into the settings replaces what is there (🗣️I-142-Q7:
  /// 「남기지 않는다」, warned 「지금 것은 사라집니다」).
  _Said get _statusLine => _wait.status.value.isNotEmpty
      ? _Sentence(_wait.status.value)
      : _saysNothing(_status) && _settingsRows.inPlace.isNotEmpty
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
      final settingsDone = tally.done.where(_settingsRows.holds).toList();
      _selected.removeAll(settingsDone);
      _settingsRows.landed(settingsDone);
      if (tally.done.contains(_folder)) {
        _folderHasLanded();
      }
      _status = tally.warnings.isEmpty
          ? _Sentence(AppText.strings.imStatusNothing)
          : _Warnings(tally.warnings);
    });
  }

  /// The folder's rows leave the table once its cut has landed, as a file
  /// that landed leaves it.
  void _folderHasLanded() {
    _folderLanded = true;
    _selected.removeWhere((key) => _folderRowAt(key) != null);
    _folderRows = const {};
    _leftOut = null;
  }

  /// Every file of the press, imported into [tally] — false when this
  /// window went away part-way ([_importAll]).
  ///
  /// 🗣️유저 2026-10-08 (F-282-Q1, 「굽기 · 저장과 같은 기다림 창에」): the
  /// whole run stands behind the app's one wait window. Its % counts the
  /// files, and the one being placed as far as that one says (a movie's
  /// frames, a PDF's pages, a folder's scans); a cloud file's wait is its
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
      final settings = _settings[path];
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
      // The settings rows before everything: put in place in no time the %
      // has to count.
      if (widget.putSettingsInPlace case final put?) {
        await _settingsRows.putInPlace(put, tally);
      }
      await _carryAnew(tally);
      // Each row as its 넣을 곳 says: a folder's cut first — what its media
      // rows place lands in it, the cut its landing opens — then the files
      // that only register, then the ones that are placed. One count over
      // all of it: a folder's scans, and a file each.
      final folder = _folderComesIn ? _folderToLand : null;
      final registering = _comingIn.where(_registersOnly).toList();
      // Every file placed: which of them are rows is known once their runs
      // are measured ([_placeFiles]).
      final placing = _files.where(_placing).toList();
      final scans = folder == null ? 0 : _folderScanCount;
      final total = scans + _comingIn.length;
      final landed = doneShare(scans, total);
      final registered = doneShare(scans + registering.length, total);
      void Function(double) stretch(double from, double to) =>
          (fraction) => report(runShare(fraction, from: from, to: to));
      if (folder != null &&
          !await _importCutFolder(folder, tally, stretch(0, landed))) {
        // Its media rows place into the cut it would have made.
        return true;
      }
      if (registering.isNotEmpty) {
        // The pool: every kind registers, movies included. Two batches
        // rather than one, because carrying is a per-file answer and the
        // registration verb takes one flag for the batch it is given.
        await _registerFiles(registering, tally, stretch(landed, registered));
      }
      if (placing.isNotEmpty) {
        // ⛔The `await` is NOT redundant: `return _placeFiles(tally)`
        // hands the future to the caller and this try never sees it
        // fail, so a throw part-way through the batch would escape as an
        // unhandled async error and leave the spinner running forever.
        return await _placeFiles(placing, tally, stretch(registered, 1));
      }
    } on Object catch (error) {
      tally.warn('$error');
    }
    return true;
  }

  /// The listed files the press takes anew ([_takesAnew]), carried anew
  /// before anything of the press reads the pool, and the rows that show
  /// them drawn from them again — a row that was not said in [tally], as a
  /// file let go on a row is ([referenceSwapWords]).
  ///
  /// 🗣️F-550-Q3 (유저 2026-11-04: 「새로 받는다」 — 「되돌리기 한 번. 타임라인에
  /// 놓인 것도 새 데이터를 쓴다」): the press is one undo step ([_runImport]).
  Future<void> _carryAnew(_ImportTally tally) async {
    final session = widget.session;
    final anew = await session.mediaPool.carryAnew(
      _comingIn.where(_takesAnew),
    );
    final undrawn = await session.importDoors.drawAgainFrom(anew);
    final project = session.repository.requireProject();
    for (final MapEntry(key: path, value: answer) in undrawn.entries) {
      if (referenceSwapWords(answer, path, project) case final words?) {
        tally.warnOf(_shownName(path), words);
      }
    }
  }

  /// The folder's cut, landed as the window answered it — false when the
  /// folder could not be read. [report] counts its scans.
  Future<bool> _importCutFolder(
    String folder,
    _ImportTally tally,
    void Function(double) report,
  ) async {
    final folderWarnings = await widget.session.cutFolderDoor.importCutFolder(
      folderPath: folder,
      edits: _folderEditsToRun,
      onProgress: report,
    );
    if (folderWarnings == null) {
      tally.warn(AppText.strings.imCutFolderUnreadable);
      return false;
    }
    tally
      ..imported += 1
      ..done.add(folder)
      ..warnAll(folderWarnings);
    return true;
  }

  /// The folder's answers as the window holds them now — the cut named as
  /// typed, or as the folder names it when the field is left empty.
  CutFolderEdits get _folderEditsToRun {
    final typed = _cutName.text.trim();
    return _folderEdits.copyWith(cutName: typed.isEmpty ? null : typed);
  }

  /// How many files the folder's cut bakes — its share of the run's %, as
  /// its door counts them going ([CutFolderImportDoor.importCutFolder]):
  /// none of a row switched off.
  int get _folderScanCount => _folderRows.values.fold(
    0,
    (count, row) => switch (_folderLayerOf(row)) {
      final layer? when !_folderEdits.comesIn(layer.key) => count,
      _ => count + _folderFilesOf(row).length,
    },
  );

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
  /// file's original may be gone. A new project holds none of them (I-156).
  Future<bool> _readsForPlacement(String path, _ImportTally tally) async {
    final held =
        !_landsInANewProject(path) &&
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
  /// far as it says. Answers FALSE when the dialog went away part-way — the
  /// caller must not touch its state after that.
  Future<bool> _placeFiles(
    List<String> placing,
    _ImportTally tally,
    void Function(double) report,
  ) async {
    // The window counts from its first frame (F-282-Q1) — the wait below
    // included, for nothing is placed until it is over.
    report(0);
    // A run is what its measured pictures say ([_runOf]), so the press
    // waits out the reads the rows asked for ([_probeRun]) — and places the
    // rows those runs make: a picture another row brings is that row's
    // ([_fileRows]).
    await _factReads;
    if (!mounted) {
      return false;
    }
    final rows = _fileRows;
    final paths = [
      for (final path in placing)
        if (rows.containsKey(path) && _fileComesIn(path)) path,
    ];
    final count = paths.length;
    for (final (index, path) in paths.indexed) {
      void within(double fraction) =>
          report(pieceShare(fraction, index: index, count: count));
      within(0);
      final kind = mediaAssetKindForPath(path);
      if (!await _readsForPlacement(path, tally)) {
        continue;
      }
      if (!mounted) {
        return false;
      }
      await _placeOneFile(path, kind, tally, within);
    }
    report(1);
    return true;
  }

  /// One file through its door, telling [within] how far it is. ⛔A file
  /// that fails does NOT abort the batch: it leaves a named warning and the
  /// loop moves on (the image path's per-file contract).
  Future<void> _placeOneFile(
    String path,
    MediaAssetKind? kind,
    _ImportTally tally,
    void Function(double) within,
  ) async {
    final fileReport = _FileReport(within, (step) => _step.value = step);
    final bool ok;
    try {
      ok = _landsInANewProject(path)
          ? await _placeInANewProject(path, kind, tally, fileReport)
          : await _placeCarryingOnlyTheSpan(
              (
                session: widget.session,
                spot: widget.spot,
                settings: _settingsFor(path),
              ),
              path,
              tally,
              fileReport,
            );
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
    final projects = widget.projects!;
    final movie = kind == MediaAssetKind.video
        ? await _movieInfoOf(path)
        : null;
    final project = newProjectToImportInto(
      frameRate: movie == null
          ? null
          : projectRateOfMovie((
              numerator: movie.fpsNumerator,
              denominator: movie.fpsDenominator,
            )),
    );
    final settings = _settingsFor(path);
    final spanned = settings.isTrimmed
        ? await _spanMoved(
            path,
            settings,
            (
              rate: widget.session.projectSettings.projectFrameRate,
              speed: _projectAudioSpeed,
            ),
            (rate: project.frameRate, speed: project.audioSpeed),
          )
        : null;
    final session = projects.prepare(project)
      ..mediaGrants.rememberMediaGrants(_pickedGrants);
    var landed = false;
    try {
      landed = await _placeCarryingOnlyTheSpan(
        (
          session: session,
          spot: null,
          settings: (spanned ?? settings).copyWith(
            into: ImportDestination.newCut,
          ),
        ),
        path,
        tally,
        fileReport,
      );
    } finally {
      if (landed) {
        projects.adoptNew(session);
      } else {
        projects.discard(session);
      }
    }
    return landed;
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
      return _placeThrough(into, path, kind, tally, fileReport);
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
      return into.session.importDoors.importSoundFile(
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
      return _expandPsd(into, path, tally, fileReport);
    }
    if (_runKeptOf(path) != null) {
      return _placeRun(into, path, tally, fileReport);
    }
    if (kind == MediaAssetKind.pdf) {
      return into.session.importDoors.importPdfFile(
        path: path,
        destination: settings.into,
        rasterize: bake,
        fit: settings.fit,
        pictureKind: settings.pictureKind,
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
    return _placePicture(into, path, fileReport, sourcePath: sourcePath);
  }

  /// A picture through a picture's door, as [into] says — the ordinary
  /// image path, and a run's span that keeps one picture ([_placeRun]).
  Future<bool> _placePicture(
    _Landing into,
    String picture,
    _FileReport fileReport, {
    String? sourcePath,
  }) => into.session.importDoors.importImageFile(
    path: picture,
    destination: into.settings.into,
    rasterize: into.settings.bake,
    fit: into.settings.fit,
    pictureKind: into.settings.pictureKind,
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
  /// came in, whichever picture IN and OUT stood on. Every picture is
  /// waited for as the picked one is: one that never arrives is named and
  /// left out.
  Future<bool> _placeRun(
    _Landing into,
    String path,
    _ImportTally tally,
    _FileReport fileReport,
  ) async {
    final files = <({String path, String label})>[];
    for (final picture in _runKeptOf(path)!) {
      final file = _runPicturePath(path, picture);
      // Every picture of the run reads before it is placed, the law the
      // picked one already went through ([_readsForPlacement]).
      if (!mounted) {
        return false;
      }
      if (mediaFileName(file) != mediaFileName(path) &&
          !await _readsForPlacement(file, tally)) {
        continue;
      }
      files.add((path: file, label: picture.number));
    }
    if (files.length == 1) {
      return _placePicture(into, files.single.path, fileReport);
    }
    return into.session.importDoors.importPictureRun(
      files: files,
      name: _runOf(path)!.name,
      settings: into.settings,
      spot: into.spot,
      onRenderProgress: fileReport.rendered,
      onCelFailed: fileReport.failed.add,
    );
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
  }) => into.session.importDoors.importVideoFile(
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
  Future<void> _registerFiles(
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

  /// EXPAND, which reports its outcome as warnings-or-null rather than a
  /// bool: a flattened PSD has no stack, and that is not a failure worth
  /// the word "could not". A document that could not be read says why, as
  /// every door that reads pictures does ([ImportWarning.celUnreadable]).
  Future<bool> _expandPsd(
    _Landing into,
    String path,
    _ImportTally tally,
    _FileReport fileReport,
  ) async {
    final List<ImportWarning>? expanded;
    try {
      expanded = await into.session.importDoors.importPsdExpanded(
        path: path,
        destination: into.settings.into,
        fit: into.settings.fit,
        spot: into.spot,
        onReading: fileReport.reading,
      );
    } on Object catch (error) {
      tally.warnAll([ImportWarning.celUnreadable(_shownName(path), '$error')]);
      return false;
    }
    if (expanded == null) {
      _warnOf(tally, path, AppText.strings.imPsdNoLayers);
      return false;
    }
    tally.warnAll(expanded);
    return true;
  }

  /// Sized as the export window is: its share of the app screen by area
  /// ([AppWindow.screenShare] — F-337, 유저 2026-10-10: 「익스포트/임포트 창이
  /// 너무 큼. 앱 화면의 절반정도로」, then 2/3). ↩️All the room the screen leaves
  /// (F-282-Q7, 유저 2026-10-09: 「출력창과 같은 법 — 화면이 남긴 자리
  /// 전체」), and before that 760 × 520, whatever the screen. The
  /// LayoutBuilder stands OUTSIDE the window: the window owns its dialog, so
  /// the screen it halves is the app's, not the dialog's.
  @override
  Widget build(BuildContext context) => LayoutBuilder(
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
  /// landing has no room for two more. A pool row's window has its source
  /// decided — none.
  List<AppWindowAction> get _adds => [
    if (!widget.placeOnly)
      for (final (key, label, open) in [
        ('import-add-files', AppText.strings.imAddFiles, widget.openFiles),
        ('import-add-folder', AppText.strings.imAddFolder, widget.openFolder),
      ])
        AppWindowAction(
          label: label,
          actionKey: ValueKey<String>(key),
          emphasis: AppWindowActionEmphasis.quiet,
          onPressed: _busy ? null : open,
        ),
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
          // Every source answers per row — a cut folder's layers too, as the
          // rows of the cut it lands as (F-429). ↩️A folder kept a list that
          // read its parse out, and a column of knobs answering for all of
          // it at once.
          Expanded(child: _twoZones(context)),
        ],
      ),
    );
  }

  /// The list and the picture, with a grip between them.
  ///
  /// The split is draggable because the two halves are wanted in different
  /// amounts by different work: eight option columns want the room when a
  /// batch is being set up, and the picture wants it when one file is being
  /// looked at. Until it is dragged the list takes what its columns and a
  /// readable name need; where the window cannot give it that, the list
  /// scrolls sideways at that width instead of squeezing the name.
  Widget _twoZones(BuildContext context) {
    final rows = [for (final key in _rowKeys) _tableRowOf(key)];
    final columns = _tableColumns();
    final preview = _preview();
    final leadWidth = _leadWidth;
    return LayoutBuilder(
      builder: (context, constraints) {
        final minTable = ImportFileTable.minimumWidth(
          context,
          rows: rows,
          columns: columns,
          leadWidth: leadWidth,
        );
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
        final narrowest = math.min(minTable, maxTable);
        final tableWidth =
            (_tableWidth ??
                    ImportFileTable.preferredWidth(
                      context,
                      rows: rows,
                      columns: columns,
                      leadWidth: leadWidth,
                    ))
                .clamp(narrowest, maxTable);
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              width: tableWidth,
              child: _fileTable(rows, columns, leadWidth),
            ),
            DockEdgeSplitter(
              axis: Axis.horizontal,
              tooltip: AppText.strings.commonResize,
              onDragDelta: (delta) {
                setState(() => _tableWidth = tableWidth + delta);
                return delta;
              },
            ),
            Expanded(child: preview),
          ],
        );
      },
    );
  }

  /// The picture zone: the file picked last — the first, before any is —
  /// with the ends of its span wherever they act. A picture in a numbered
  /// run is previewed as its run, and the transport's IN/OUT are the run's
  /// (F-282, 시안 ④).
  Widget _preview() {
    final key = _selected.isNotEmpty ? _selected.last : _rowKeys.firstOrNull;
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
      holdBytes: _holdBytes,
      sound: anew
          ? ViewerSound.ofSession(
              widget.session,
              conformStore: _soundsOf(shown.path!),
            )
          : null,
      frameRate: widget.session.projectSettings.projectFrameRate,
      audioSpeed: _projectAudioSpeed,
      onRangeChanged: (start, end) {
        if (key != null && _folderRowAt(key) == null) {
          _keepSpan(key, start, end);
        }
      },
    );
  }

  /// What the preview shows of the row at [key] ([_Shown]) — nothing, with
  /// no row.
  _Shown _shownOf(String? key) {
    final folderRow = key == null ? null : _folderRowAt(key);
    if (key == null || folderRow != null || _settingsRows.holds(key)) {
      // A folder's row pages through the pictures it brings — every one of
      // them comes in, so its span is no question of the preview's. A
      // setting's shows nothing.
      final files = folderRow == null
          ? const <String>[]
          : _folderFilesOf(folderRow);
      return (
        path: files.firstOrNull,
        run: files.length > 1 ? files : null,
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
      modified: _modifiedOf([path]),
      size: byteSizeLabel(_sizeOf(path)),
      resolution: _resolutionOf(path),
    );
  }

  /// The table's row at [key]: a file's, a row of the folder's, or a
  /// setting's — of its file's day.
  ImportFileRow _tableRowOf(String key) => switch (_folderRowAt(key)) {
    final row? => _folderTableRow(key, row),
    null when _settingsRows.holds(key) => _settingsRows.tableRow(
      key,
      _modifiedOf([_settingsRows.fileOf(key)]),
    ),
    null => _tableRow(key),
  };

  /// A folder's row as the table lists it: its name, the newest of its
  /// files' days, their size together and the first's in pixels — what a
  /// fit is chosen by — and the timeline row's own cells before its name
  /// ([_folderLead]).
  ImportFileRow _folderTableRow(String key, _FolderRow row) {
    final files = _folderFilesOf(row);
    return ImportFileRow(
      path: key,
      name: _folderRowName(row),
      extension: '',
      modified: _modifiedOf(files),
      size: files.isEmpty
          ? ''
          : byteSizeLabel(files.fold(0, (total, file) => total + _sizeOf(file))),
      resolution: files.isEmpty ? '' : _resolutionOf(files.first),
      lead: _folderLead(key, row),
    );
  }

  /// [row]'s files where they lie — a layer's cels in their order, a
  /// picture's one; none for what the folder leaves out.
  List<String> _folderFilesOf(_FolderRow row) {
    final folder = _folder!;
    return switch (row) {
      _FolderLayerRow(:final layer) => [
        for (final cel in layer.cells) cutFolderFilePath(folder, cel.file),
      ],
      _FolderPictureRow(:final picture) => [
        cutFolderFilePath(folder, picture.file),
      ],
      _FolderLeftOutRow() => const [],
    };
  }

  /// [row]'s name: a layer by its symbol alone — a correction's too, which
  /// its colour label tells apart (🗣️F-429-Q2: 「A1s인경우 A만
  /// 레이어이름으로 남김. 구분은 색라벨로 되기때문」) — a picture by its own,
  /// and what is left out by every name it holds.
  static String _folderRowName(_FolderRow row) => switch (row) {
    _FolderLayerRow(:final layer) => layer.symbol,
    _FolderPictureRow(:final picture) => picture.name,
    _FolderLeftOutRow(:final names) => names.join(' · '),
  };

  /// [row] as the layer it lands: the key its answers are kept by
  /// ([CutFolderEdits]), and its kind and colour label as the folder's
  /// rules give them until someone picks others — null for what the folder
  /// leaves out.
  ({String key, LayerKind kind, LayerMark mark})? _folderLayerOf(
    _FolderRow row,
  ) {
    final parsed = _parsed!;
    return switch (row) {
      _FolderLayerRow(:final layer) => (
        key: layer.rowKey,
        kind: _folderEdits.kindOfLayer(parsed, layer),
        mark: _folderEdits.markOfLayer(parsed, layer),
      ),
      _FolderPictureRow(:final picture) => (
        key: picture.rowKey,
        kind: _folderEdits.kindOfPicture(picture),
        mark: _folderEdits.markOfPicture(picture),
      ),
      _FolderLeftOutRow() => null,
    };
  }

  /// [row]'s cells before its name: the TIMELINE RAIL's own
  /// ([layerRailLeadingCells]) — its colour label and take, a correction's
  /// attach arrow, its kind — as the row will stand in the timeline
  /// (🗣️F-429: 「타임라인 레이어처럼 최대한 기존 로직/디자인 재사용. 출력창 셀
  /// 탭에서 재사용한것처럼」). The label opens the timeline's own picker, the
  /// kind 이미지 · 애니메이션, each for every selected row when the pressed
  /// one is among them (F-429-Q1). Null for what the folder leaves out.
  ///
  /// A row switched off (F-595 ②) wears the rail's off on them as a hidden
  /// layer does — each dims its own ink, which a layer over them would not
  /// be allowed to (`disabled_ink.dart`).
  Widget? _folderLead(String key, _FolderRow row) {
    final layer = _folderLayerOf(row);
    if (layer == null) {
      return null;
    }
    final on = _folderEdits.comesIn(layer.key);
    final attached =
        row is _FolderLayerRow &&
        _folderEdits.ridesItsBase(_parsed!, row.layer);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: layerRailLeadingCells(
        includeSectionSlot: false,
        mark: LayerMarkChip(
          keyPrefix: 'import',
          layerId: LayerId(key),
          mark: layer.mark,
          isVisible: on,
          onMarkSelected: (_, edit) => _editFolderMarks(key, edit),
        ),
        timesheet: attached
            ? LayerAttachArrowCell(
                keyPrefix: 'import',
                idValue: key,
                placement: AttachedPlacement.above,
              )
            : null,
        typeButton: LayoutBuilder(
          builder: (context, room) => IconTheme.merge(
            data: IconThemeData(color: on ? null : railGlyphOffInk(context)),
            child: LayerTypeButton(
              keyPrefix: 'import',
              idValue: key,
              kind: layer.kind,
              height: room.maxHeight,
              // A correction is its symbol's kind, as an attach row made in
              // the timeline is ([CutFolderEdits.kindOfLayer]) — the glyph
              // alone, nothing to press.
              onTap: attached ? null : () => _pickFolderKind(context, key),
            ),
          ),
        ),
      ),
    );
  }

  /// The folder's rows a press on [pressed] speaks for — the selection's,
  /// when it is among them ([importRowsPressedWith]) — as the layers they
  /// land.
  Iterable<({String key, LayerKind kind, LayerMark mark})>
  _folderLayersPressedWith(String pressed) => [
    for (final key in importRowsPressedWith(_selected, pressed))
      if (_folderRowAt(key) case final row?) ?_folderLayerOf(row),
  ];

  /// [edit] made to the colour label of every row a press on [pressed]
  /// speaks for — a label picked, or a take.
  void _editFolderMarks(String pressed, LayerMarkEdit edit) {
    final marks = {..._folderEdits.marks};
    for (final layer in _folderLayersPressedWith(pressed)) {
      marks[layer.key] = edit(layer.mark);
    }
    setState(() => _folderEdits = _folderEdits.copyWith(marks: marks));
  }

  /// The kinds a press on a row's kind offers — 이미지 · 애니메이션, an image
  /// only for a row of one cel ([CutFolderEdits.holds]) — the pick going to
  /// every row the press speaks for, each taking it as far as its cels
  /// allow (🗣️F-429: 「1장짜리 그림을 기본 이미지레이어로 자동지정해두지만
  /// 같은창에서 애니메이션레이어로 변경가능」).
  void _pickFolderKind(BuildContext anchor, String pressed) {
    final row = _folderRowAt(pressed)!;
    final cels = _folderFilesOf(row).length;
    unawaited(
      showPanelFlyout(
        anchor,
        entries: const [LayerKind.image, LayerKind.animation]
            .asFlyoutValueChoices(
              current: _folderLayerOf(row)?.kind,
              choiceOf: (kind) => PanelFlyoutChoice(
                key: 'import-kind-${kind.jsonValue}',
                label: layerKindDisplayName(kind),
                icon: layerKindIcon(kind),
                enabled: CutFolderEdits.holds(kind, cels),
              ),
              onPicked: (kind) => _setFolderKinds(pressed, kind),
            ),
      ),
    );
  }

  void _setFolderKinds(String pressed, LayerKind kind) {
    final kinds = {..._folderEdits.kinds};
    for (final layer in _folderLayersPressedWith(pressed)) {
      kinds[layer.key] = kind;
    }
    setState(() => _folderEdits = _folderEdits.copyWith(kinds: kinds));
  }

  /// The room before every row's name while a folder's rows are listed:
  /// the timeline rail's cells up to its name, as the export window's cels
  /// list wears them.
  double get _leadWidth => _folderRows.isEmpty
      ? 0
      : layerRailLeadingWidthTo(
          to: LayerRailLeadingSlot.name,
          includeSectionSlot: false,
        );

  /// One row per file, one column per question (§3 of the round).
  Widget _fileTable(
    List<ImportFileRow> rows,
    List<ImportColumn<Object?>> columns,
    double leadWidth,
  ) => ImportFileTable(
    key: const ValueKey<String>('import-file-table'),
    enabled: !_running,
    leadWidth: leadWidth,
    selected: _selected,
    switchOf: _rowSwitch,
    onSwitched: _switchRows,
    onRowTap: (path) => setState(() {
      if (!_selected.remove(path)) {
        _selected.add(path);
      }
    }),
    rows: rows,
    columns: columns,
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
      _settingsRows.alsoOfThem(
        _alsoOfTheFolder(_intoColumn(), _folderInto),
        asked: true,
      ),
      for (final column in [
        // The layer's question, wherever something is placed (「플레이스가
        // 타임라인이면 굽기열 만들기」).
        if (placementAsked) _alsoOfTheFolder(_bakeColumn(), _folderBake),
        // The pool's question, asked only of a file the pool has not
        // answered (「플레이스가 타임라인일땐 그냥 품기/참조인 그 열 자체를
        // 삭제」 for pooled files, 「프로젝트의 임포트 버튼 … 품기/참조열
        // 존재하도록」 for new ones).
        if (any((path) => _keepingEntryFor(path) == null))
          _alsoOfTheFolder(_fileColumn(), _folderFile),
        if (placementAsked) _alsoOfTheFolder(_fitColumn(), _folderFit),
        // A run's, a Photoshop document's, a movie-with-sound's own
        // question — one column, each row its own (F-282) — in every
        // window, a pool's door's too (I-171-Q2).
        _alsoOfTheFolder(_optionColumn(), _folderOption),
      ])
        _settingsRows.alsoOfThem(column),
    ];
  }

  /// [files] as a cut folder's rows answer it too ([_FolderColumn]): a row
  /// of the folder is asked [folder], a file's row [files] — ONE column, so
  /// its header answers for both, and a press on a row of either kind
  /// speaks for the selection of both.
  ImportColumn<Object?> _alsoOfTheFolder(
    ImportColumn<Object?> files,
    _FolderColumn folder,
  ) => ImportColumn<Object?>(
    id: files.id,
    label: files.label,
    help: files.help,
    style: files.style,
    values: files.values,
    labelOf: files.labelOf,
    valuesFor: (key) => switch (_folderRowAt(key)) {
      final row? => folder.answers(row),
      null => files.answersFor(key),
    },
    wordOf: (key, value) => switch (_folderRowAt(key)) {
      final row? => folder.wordOf?.call(row, value),
      null => files.wordOf?.call(key, value),
    },
    keepsRoomFor: files.keepsRoomFor,
    valueOf: (key) => switch (_folderRowAt(key)) {
      final row? => folder.valueOf(row),
      null => files.valueOf(key),
    },
    appliesTo: (key) => switch (_folderRowAt(key)) {
      final row? => folder.answers(row).isNotEmpty,
      null => files.appliesTo(key),
    },
    enabledFor: (key, value) => switch (_folderRowAt(key)) {
      final row? =>
        folder.answers(row).contains(value) &&
            (folder.enabledFor?.call(row, value) ?? true),
      null => files.enabledFor(key, value),
    },
    onPick: (keys, value) {
      // An answer the files are never asked — a folder row's own — is not
      // theirs to take.
      if (files.values.contains(value)) {
        files.onPick([
          for (final key in keys)
            if (_folderRowAt(key) == null) key,
        ], value);
      }
      // A row that cannot give the answer lets it pass, as a file's resolves
      // it away.
      folder.onPick?.call([
        for (final key in keys)
          if (_folderRowAt(key) case final row?)
            if (folder.answers(row).contains(value)) row,
      ], value);
    },
  );

  /// Where a folder's row goes. Under 「컷」, a new layer of the cut the
  /// folder lands as — the one answer, locked (🗣️F-429-Q1: 「컷 누르면 …
  /// 임포트하는 항목들 새 레이어로 해두고 비활성화색」); under 「커스텀」, a
  /// new layer of the open cut or a new cut (「커스텀하면 레이어당 하나하나
  /// 새 컷 만들어서 넣는다거나 새 레이어 정한다거나 가능」) — the places
  /// in THIS project; a new project is a file's answer (I-156-Q1: 「파일마다
  /// 프로젝트 하나」). A correction rides its symbol under both until
  /// 「커스텀」 sends it elsewhere ([CutFolderEdits.ridesItsBase]); what the
  /// folder leaves out goes nowhere.
  _FolderColumn get _folderInto => _FolderColumn(
    answers: _folderIntoAnswers,
    valueOf: _folderIntoOf,
    enabledFor: (row, value) =>
        value != ImportDestination.activeCutLayer || _hasCutToPlaceIn,
    wordOf: (row, value) => value is _WithItsBase ? _attachWord(row) : null,
    onPick: _pickFolderInto,
  );

  List<Object> _folderIntoAnswers(_FolderRow row) => switch (row) {
    _FolderLeftOutRow() => const [_LeftOut()],
    _ when !_folderEdits.custom => [_folderIntoOf(row)],
    _FolderLayerRow(:final layer) when _parsed!.baseOf(layer) != null =>
      const [_WithItsBase(), ...ImportDestination.inThisProject],
    _ => ImportDestination.inThisProject,
  };

  Object _folderIntoOf(_FolderRow row) {
    final layer = _folderLayerOf(row);
    if (layer == null) {
      return const _LeftOut();
    }
    if (row is _FolderLayerRow &&
        _folderEdits.ridesItsBase(_parsed!, row.layer)) {
      return const _WithItsBase();
    }
    return _folderEdits.custom
        ? _folderEdits.intoOf(
            layer.key,
            hasOpenCut: widget.session.activeCutOrNull != null,
          )
        : ImportDestination.activeCutLayer;
  }

  /// [row]'s ride in words — the timeline's own, as its drag names an
  /// attach: the symbol, and whether it rides SYNCED or FREE
  /// ([CutFolderParseResult.correctsOnlyItsBaseCels]).
  String? _attachWord(_FolderRow row) {
    if (row is! _FolderLayerRow) {
      return null;
    }
    return AppText.strings.tlDropAttach(
      row.layer.symbol,
      synced: _parsed!.correctsOnlyItsBaseCels(row.layer),
    );
  }

  /// [value] as the 넣을 곳 of [rows]: a destination kept for each, or —
  /// riding its symbol — none of its own.
  void _pickFolderInto(Iterable<_FolderRow> rows, Object? value) {
    final into = {..._folderEdits.into};
    for (final row in rows) {
      final key = _folderLayerOf(row)!.key;
      if (value case final ImportDestination destination) {
        into[key] = destination;
      } else {
        into.remove(key);
      }
    }
    setState(() => _folderEdits = _folderEdits.copyWith(into: into));
  }

  /// A folder's cels bake, every one — they are what is drawn on next
  /// (§6-z22) — the one answer, locked.
  _FolderColumn get _folderBake => _FolderColumn(
    answers: (row) => row is _FolderLeftOutRow ? const [] : const [true],
    valueOf: (row) => true,
  );

  /// What a baked row leaves in the pool: nothing, so the pool's question
  /// is not its (F-282-Q6: 「굽는 줄의 「파일」은 「—」」).
  _FolderColumn get _folderFile =>
      _FolderColumn(answers: (row) => const [], valueOf: (row) => null);

  /// How a folder's row lays its cels on the cut's canvas — the cut is the
  /// project's size, not the scans', so every fit is an answer
  /// ([CutFolderEdits.fitOf]).
  _FolderColumn get _folderFit => _FolderColumn(
    answers: (row) => row is _FolderLeftOutRow ? const [] : MediaFitMode.values,
    valueOf: (row) => _folderEdits.fitOf(_folderLayerOf(row)!.key),
    onPick: (rows, value) => setState(
      () => _folderEdits = _folderEdits.copyWith(
        fits: {
          ..._folderEdits.fits,
          for (final row in rows) _folderLayerOf(row)!.key: value! as MediaFitMode,
        },
      ),
    ),
  );

  /// A folder's layer as its 「옵션」 cell says it: the cels it brings, as a
  /// numbered run's cell says its span (「A1–A21 (22장)」).
  _FolderColumn get _folderOption => _FolderColumn(
    answers: (row) => row is _FolderLayerRow ? const [_RunSpan()] : const [],
    valueOf: (row) => const _RunSpan(),
    wordOf: (row, value) => _spanWord([
      for (final file in _folderFilesOf(row)) mediaFileNameParts(file).name,
    ]),
  );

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
          spot: widget.spot,
          together: _togetherRunOf(path) != null,
        ),
    onPick: (paths, value) => _setSettings(
      paths,
      (settings) => settings.copyWith(bake: value == true),
    ),
  );

  /// THE 「옵션」 COLUMN — what only some kinds of file are asked, each on
  /// its own row: a numbered run's (the span the preview's IN/OUT keep of
  /// it, said and not asked), a Photoshop document's (its layers kept, or
  /// merged), a movie's with a sound (its picture and sound, the picture
  /// alone, the sound alone).
  ///
  /// 🗣️유저 2026-10-09 (F-282): 「psd같은 다 해당안되는것같은건 그냥 psd라는
  /// 항목이 없어지게 하고싶은데 … BG의 해당위치에 레이어 보존 레이어
  /// 합치기 이렇게 두개 두고」 · 「옵션으로. 연번/소리도 같은칸」. ↩️Three
  /// columns — 「PSD」, 「소리」, 「연번」 — each a dash on every row but its
  /// own kind's.
  ///
  /// A run's question is its own when a run's pictures are Photoshop
  /// documents too: the run comes in as its pictures, merged.
  ImportColumn<Object?> _optionColumn() => ImportColumn<Object?>(
    id: 'option',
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
    valuesFor: _optionAnswers,
    labelOf: (value) => switch (value) {
      final PsdPlaceMode psd => importPsdLabel(psd),
      final MovieParts parts => importMoviePartsLabel(parts),
      final LayerKind kind => layerKindDisplayName(kind),
      _ => '',
    },
    // The room a span is said in, whatever the files are named (🗣️F-582,
    // [ImportColumn.keepsRoomFor]) — measured in the language, as the
    // resolution's five digits a side are. ⚠️How long is THIS SESSION'S
    // PICK, not the user's word: a letter and four digits a side and a
    // four-digit count, which a scan's 「A0001」 fills and a folder's
    // 「A1–A21 (22장)」 leaves room in. One line to change.
    keepsRoomFor: [AppText.strings.imRunSpan('A0001', 'A9999', 9999)],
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
      final LayerKind kind => CutFolderEdits.holds(
        kind,
        _picturesKept(path) ?? 1,
      ),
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

  /// Pictures in a row as a cell says them: the first and the last and how
  /// many for two or more, the one's own name for one.
  static String _spanWord(List<String> shown) => shown.length == 1
      ? shown.single
      : AppText.strings.imRunSpan(shown.first, shown.last, shown.length);

  /// Which question the 「옵션」 column asks [path]'s row, if any: a
  /// Photoshop document's only of a placed row — registering brings the
  /// file in as it is — and a movie's sound of both (🗣️I-171-Q1: in the
  /// pool it says which part is carried). A numbered run's row is asked
  /// nothing here: its name says its span (🗣️H95, [_tableRow]).
  _OptionAsked? _optionAsked(String path) {
    // A row its folder names a run for is asked nothing while its pictures
    // are measured ([_runOf]) either — never the kind of one picture it may
    // turn out not to be: a question that changed under the person as the
    // sizes came in would be answered for nothing.
    if (_runOf(path) != null || _runPending(path)) {
      return null;
    }
    if (_placing(path) && importPathIsPsd(path)) {
      return _OptionAsked.psd;
    }
    if (_asksSound(path)) {
      return _OptionAsked.sound;
    }
    return _asksPictureKind(path) ? _OptionAsked.kind : null;
  }

  /// Whether [path]'s row is placed and its folder names a run for it whose
  /// pictures are not all measured yet ([_runOf]).
  bool _runPending(String path) =>
      _placing(path) &&
      _namedRunOf(path) != null &&
      !_measuredRuns.containsKey(normalizedMediaPath(path));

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
      widget.spot is! RowFramesSpot;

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
  /// it keeps allow ([CutFolderEdits.holding]) — the door lays it so
  /// (`placesAStill`), as the cut folder lays its rows (F-429).
  LayerKind _pictureKindOf(String path) => CutFolderEdits.holding(
    _settingsFor(path).pictureKind,
    _picturesKept(path) ?? 1,
  );

  /// The room a place is said in, whatever the layer is named (🗣️F-582-Q1,
  /// 유저 2026-11-10: 「넣을 곳도 같은 법으로 — 고정 길이 · 넘치면 생략 ·
  /// 호버로 전체」; [ImportColumn.keepsRoomFor]). A place carries a name in
  /// two shapes — the row and the cell a drop aimed at ([_spotLabel]), and
  /// the symbol a folder's correction rides ([_attachWord]) — and which is
  /// the widest is the language's to say, so the room is of each.
  ///
  /// ⚠️How long is THIS SESSION'S PICK, not the user's word: an eight-letter
  /// row with a three-digit cell, and a four-letter symbol (「BOOK」). The
  /// app's cut takes a word's END, so a longer name loses its cell or its
  /// 「(싱크)」 first — the cost the answer was given with. One list to
  /// change.
  List<String> get _placeRoom => [
    AppText.strings.imIntoRowCell('ABCDEFGH', 999),
    for (final synced in const [true, false])
      AppText.strings.tlDropAttach('BOOK', synced: synced),
  ];

  /// Where each file goes: a new layer, a new cut, a new project (I-156) —
  /// the SE rows, for a sound — or the media pool alone (「미디어」, F-282:
  /// the window's 「풀 / 타임라인」 strip, one answer for the whole batch,
  /// came down to the row).
  ImportColumn<Object?> _intoColumn() {
    final spot = widget.spot;
    return ImportColumn<Object?>(
      id: 'into',
      label: AppText.strings.imInto,
      values: [
        ...ImportDestination.values,
        const _SoundOnSeRows(),
        const _IntoThePool(),
      ],
      valuesFor: _intoAnswers,
      labelOf: (value) => switch (value) {
        final ImportDestination into => importIntoLabel(into),
        final ImportLayerSpot dropped => _spotLabel(dropped),
        _SoundOnSeRows() => AppText.strings.imIntoSeRow,
        // The pool by its panel's name.
        _IntoThePool() => AppText.strings.panelMedia,
        _LeftOut() => AppText.strings.imExcluded,
        _ => '',
      },
      keepsRoomFor: _placeRoom,
      // A sound's place is the SE rows' own rule (유저 2026-09-11: 「SE1부터
      // … 겹치지 않는 … 기존 SE행 … 없으면 새 SE행」) — the one placement a
      // sound has.
      valueOf: (path) => _registersOnly(path)
          ? const _IntoThePool()
          : _landsAsSound(path)
          ? (spot is SeCellSpot ? spot : const _SoundOnSeRows())
          : _answeredSpot ?? _settingsFor(path).into,
      appliesTo: (path) => true,
      enabledFor: (path, value) => switch (value) {
        // A file the pool already holds has nothing left to register.
        _IntoThePool() => widget.poolOnly || _poolAnswers(path),
        ImportDestination.activeCutLayer => _hasCutToPlaceIn,
        _ => true,
      },
      onPick: (paths, value) => _setSettings(
        paths,
        (settings) => switch (value) {
          _IntoThePool() => settings.copyWith(intoPool: true),
          final ImportDestination into => settings.copyWith(
            into: into,
            intoPool: false,
          ),
          _ => settings.copyWith(intoPool: false),
        },
      ),
    );
  }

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
  /// row there registers. A file a cut folder lists goes into the cut it
  /// lands as, or the pool (🗣️F-429-Q4: 「미디어 행은 새 레이어 · 미디어 중에서
  /// 고릅니다」) — under 「커스텀」, wherever every file goes: a new project
  /// too, where the window has the tabs to open one in
  /// ([ImportDialog.projects]).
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
    if (_folderLandsAsOneCut) {
      return const [ImportDestination.activeCutLayer, _IntoThePool()];
    }
    return [
      ...ImportDestination.inThisProject,
      if (widget.projects != null) ImportDestination.newProject,
      const _IntoThePool(),
    ];
  }

  /// A drop's answer in words: 「새 레이어」 for the canvas, 「새 컷」 for the
  /// storyboard's frames, the row and the cell for a row's frames or an SE
  /// cell (「A 원화 · 9번 칸」, 「S1 · 6번 칸」 — the mockup's words).
  String _spotLabel(ImportLayerSpot spot) => switch (spot) {
    AboveActiveLayerSpot() || LayerSlotSpot() => AppText.strings.imIntoNewLayer,
    NewCutSpot() => importIntoLabel(ImportDestination.newCut),
    RowFramesSpot(:final layerId, :final frameIndex) =>
      AppText.strings.imIntoRowCell(
        widget.session.layerById(layerId)?.name ?? '',
        frameIndex + 1,
      ),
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
        !importFitLocked(_settingsFor(path), placing: _placing(path)),
    onPick: (paths, value) => _setSettings(
      paths,
      (settings) => settings.copyWith(fit: value! as MediaFitMode),
    ),
  );

  /// The newest of [paths]' days, `MM-DD` — what a row has space for and
  /// what a person scanning a folder of today's work is actually reading.
  String _modifiedOf(Iterable<String> paths) {
    DateTime? newest;
    for (final path in paths) {
      final stamp = _stampOf(path);
      if (stamp != null && (newest == null || stamp.isAfter(newest))) {
        newest = stamp;
      }
    }
    if (newest == null) {
      return '';
    }
    return '${newest.month.toString().padLeft(2, '0')}-'
        '${newest.day.toString().padLeft(2, '0')}';
  }

  /// One stat per file for its day, kept as [_fileSizes] is: `build` asks on
  /// every press, and a folder's row asks for every cel it brings.
  final Map<String, DateTime?> _stamps = {};

  DateTime? _stampOf(String path) => _stamps.putIfAbsent(path, () {
    try {
      return File(path).lastModifiedSync();
    } on Object {
      return null;
    }
  });

  Widget _sourceBar(BuildContext context) {
    final theme = Theme.of(context);
    final sources = [..._files, ..._settingsRows.files];
    final label = _folder != null
        ? _folder!
        : sources.isEmpty
        ? AppText.strings.imNoSource
        : sources.length == 1
        // A document's copy lies in this run's room, which is nowhere the
        // person keeps anything — the bar names the document instead.
        ? (_lasting(sources.single)
              ? sources.single
              : mediaFileName(sources.single))
        : AppText.strings.imFileCount(sources.length);
    final parsed = _parsed;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      child: Row(
        children: [
          Expanded(
            child: EllipsisText(
              label,
              key: const ValueKey<String>('import-source-line'),
              style: theme.textTheme.bodySmall,
            ),
          ),
          if (parsed != null) ..._folderLanding(theme, parsed),
        ],
      ),
    );
  }

  /// Where a folder lands, beside the folder it comes from: as ONE cut —
  /// named in the field beside it, the folder's own cut number until typed
  /// over and the folder's again when left empty — or 「커스텀」, each row
  /// where its own 넣을 곳 says, the name dimmed in its place (🗣️F-429-Q1:
  /// 「컷 이름만 남기고, 그 쪽에 넣을 곳 컷/커스텀 버튼 만들어서, 컷 누르면 컷
  /// 이름 텍스트같은거 활성화되면서」).
  List<Widget> _folderLanding(ThemeData theme, CutFolderParseResult parsed) {
    final open = !_busy && _folderToLand != null;
    PillItem choice(String key, String label, {required bool custom}) =>
        PillItem(
          keyValue: 'import-folder-into-$key',
          label: label,
          selected: _folderEdits.custom == custom,
          onTap: open
              ? () => setState(
                  () => _folderEdits = _folderEdits.copyWith(custom: custom),
                )
              : null,
        );
    final caption = theme.textTheme.labelSmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return [
      const SizedBox(width: 12),
      Text(AppText.strings.imInto, style: caption),
      const SizedBox(width: 6),
      // Its own width, so the path beside it takes the rest.
      IntrinsicWidth(
        child: PillStrip(
          items: [
            choice('cut', AppText.strings.imFolderAsOneCut, custom: false),
            choice('custom', AppText.strings.imFolderPerRow, custom: true),
          ],
        ),
      ),
      const SizedBox(width: 12),
      Text(AppText.strings.renameCutField, style: caption),
      const SizedBox(width: 6),
      SizedBox(
        width: 120,
        child: TextField(
          key: const ValueKey<String>('import-cut-name-field'),
          controller: _cutName,
          enabled: open && !_folderEdits.custom,
          decoration: InputDecoration(
            hintText: const CutFolderEdits().nameOf(parsed),
          ),
          inputFormatters: typedText(),
        ),
      ),
    ];
  }

  int _sizeOf(String path) => _fileSizes.putIfAbsent(path, () {
    try {
      return File(path).lengthSync();
    } on Object {
      return 0; // Unreadable: the import degrades.
    }
  });
}
