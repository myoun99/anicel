import '../core/collection_equality.dart';
import '../core/frozen_collections.dart';
import 'camera_instruction.dart';
import 'canvas_size.dart';
import 'label_words.dart';
import 'export_overrides.dart';
import 'layer.dart';
import 'layer_link_registry.dart';
import 'media_asset.dart';
import 'media_folder.dart';
import 'media_viewer_bookmark.dart';
import 'pasteboard_bounds.dart';
import 'project_background.dart';
import 'project_font_file.dart';
import 'project_frame_rate.dart';
import 'project_id.dart';
import 'project_timeline.dart';
import 'ruler_marker.dart';
import 'timeline_id.dart';
import 'timesheet_info.dart';
import 'cut.dart';
import 'cut_id.dart';
import 'track.dart';

const defaultProjectCameraSize = CanvasSize(width: 1920, height: 1080);

/// The default BACKDROP: the app's own floor colour — one step darker than
/// chrome, and NOT pure black (유저, R4 #2).
///
/// It was the filmic ground a fade-out landed on (R3b), which is why it was
/// black. Black turned out to cost more than it bought: with the pasteboard
/// held equal to it (below), ink laid down outside the paper was invisible —
/// "완전블랙이면 페이스트보드에 그려도 안보여서". Lifting both to the value
/// the chrome already sits on keeps the two planes one field, keeps them
/// clearly darker than the app around them, and lets a black line show.
///
/// ↩️F-192 (유저 2026-09-27): a fade no longer lands on it — F.I/F.O clear
/// from and close to their OWN black screen, W.I/W.O a white one, whatever
/// the backdrop is.
///
/// ⚠️This colour REACHES THE EXPORT: `export_frame_renderer` paints it under
/// every non-alpha frame where nothing covers — gap frames, an O.L into a
/// gap, a translucent track. The default is the editor's opinion, not a
/// constraint on the film.
///
/// On screen it is the colour it says in either palette
/// (`stageColorOnScreen`, F-598 — ↩️I-143-Q5 had read it as the floor of the
/// palette worn). ⛔Not the theme's number, though it began as the dark
/// floor's: a project that says nothing of its backdrop MEANS this one, so
/// it stays as the theme moves on (F-750).
const defaultProjectBackdropArgb = 0xFF141517;

/// The default PASTEBOARD: the same as the backdrop (유저, R3 #4, held).
///
/// It must stay in step with `AppWorkspaceColors.defaultPasteboardArgb` — a
/// project omits this key when it matches the default, so the two constants
/// disagreeing would make a saved project change colour on the way back in.
const defaultProjectPasteboardArgb = 0xFF141517;

/// The default audio rate (EXPORT-AUDIO ③): 48 kHz is the film/video
/// production standard (44.1k is the CD/music one) and what the conform
/// pipeline has targeted since 2B.
const defaultProjectAudioSampleRate = 48000;

/// A new project's SE blocks show their lines in kana ([Project.seLinesRead],
/// 🗣️I-223: 「기본값은 읽기표시」).
const defaultProjectSeLinesRead = true;

class Project {
  Project({
    required this.id,
    required this.name,
    List<Track>? tracks,
    required this.createdAt,
    this.frameRate = ProjectFrameRate.fps24,
    this.cameraSize = defaultProjectCameraSize,
    this.background = ProjectBackground.defaultBackground,
    this.backdropArgb = defaultProjectBackdropArgb,
    this.backdropNone = false,
    this.pasteboardArgb = defaultProjectPasteboardArgb,
    this.pasteboardNone = false,
    this.pasteboardSize = PasteboardSize.three,
    this.pasteboardInUse = true,
    this.seLinesRead = defaultProjectSeLinesRead,
    this.timesheetInfo = TimesheetInfo.empty,
    CameraInstructionSet? cameraInstructions,
    this.labelWords = LabelWords.none,
    List<MediaAsset> mediaAssets = const [],
    int trailingFrames = 0,
    List<ProjectTimeline>? timelines,
    TimelineId? currentTimelineId,
    LayerLinkRegistry? linkRegistry,
    int audioSampleRate = defaultProjectAudioSampleRate,
    int audioSpeedNumerator = 1,
    int audioSpeedDenominator = 1,
    ExportProjectOverrides? exportOverrides,
    MediaViewerBookmarks mediaViewerBookmarks = const {},
    List<ProjectFontFile> fonts = const [],
    List<MediaFolder> mediaFolders = const [],
  }) : mediaViewerBookmarks = frozenMap(mediaViewerBookmarks),
       fonts = frozenList(fonts),
       mediaFolders = frozenList(mediaFolders),
       // A project is given its timelines, or the tracks of its one.
       assert(timelines == null || (tracks == null && trailingFrames == 0)),
       assert(timelines?.isNotEmpty ?? tracks != null),
       timelines = frozenList(
         timelines ??
             [
               ProjectTimeline(
                 id: firstProjectTimelineId,
                 number: 1,
                 tracks: tracks!,
                 trailingFrames: trailingFrames,
               ),
             ],
       ),
       _currentTimelineId = currentTimelineId,
       exportOverrides = exportOverrides ?? ExportProjectOverrides.empty,
       cameraInstructions = cameraInstructions ?? CameraInstructionSet.standard,
       mediaAssets = immutableMediaAssetList(mediaAssets),
       linkRegistry = linkRegistry ?? LayerLinkRegistry.empty,
       audioSampleRate = audioSampleRate < 1
           ? defaultProjectAudioSampleRate
           : audioSampleRate,
       audioSpeedNumerator = audioSpeedNumerator < 1 ? 1 : audioSpeedNumerator,
       audioSpeedDenominator = audioSpeedDenominator < 1
           ? 1
           : audioSpeedDenominator;

  final ProjectId id;
  final String name;

  /// Every timeline the project holds, in the order its list shows them
  /// (I-150).
  final List<ProjectTimeline> timelines;

  final TimelineId? _currentTimelineId;

  /// The timeline open — the first where none is named, or the one named
  /// is gone.
  late final ProjectTimeline currentTimeline = timelines.firstWhere(
    (timeline) => timeline.id == _currentTimelineId,
    orElse: () => timelines.first,
  );

  TimelineId get currentTimelineId => currentTimeline.id;

  /// The CURRENT timeline's tracks — what the panels, the conte, the sheets
  /// and the export read (🗣️I-150: 「앞으로는 출력되는 것이던 모두
  /// 현재트랙을 기반으로. 콘티던 뭐던」 · 「타임라인패널도 현재트랙을
  /// 기반으로 읽도록」).
  ///
  /// ⛔Not what the PROJECT holds. A walk asking that — an id free in it,
  /// a file it uses, a cut its ink names — reads [tracksOfEveryTimeline],
  /// and a write addressed by id reaches every timeline
  /// ([withTracksOfEveryTimeline]): an id names one thing wherever it is.
  List<Track> get tracks => currentTimeline.tracks;

  /// The current timeline's trailing gap ([ProjectTimeline.trailingFrames]).
  int get trailingFrames => currentTimeline.trailingFrames;

  /// The markers on the current timeline's ruler
  /// ([ProjectTimeline.rulerMarkers]).
  RulerMarkers get rulerMarkers => currentTimeline.rulerMarkers;

  /// The tracks of every timeline, the current one's among them.
  Iterable<Track> get tracksOfEveryTimeline =>
      timelines.expand((timeline) => timeline.tracks);

  /// This project with each timeline's tracks rebuilt by [update] — itself
  /// where [update] hands every list back as it was.
  Project withTracksOfEveryTimeline(
    List<Track> Function(List<Track> tracks) update,
  ) {
    final rebuilt = [
      for (final timeline in timelines)
        switch (update(timeline.tracks)) {
          final tracks when identical(tracks, timeline.tracks) => timeline,
          final tracks => timeline.copyWith(tracks: tracks),
        },
    ];
    return listsMatch(rebuilt, timelines, identical)
        ? this
        : copyWith(timelines: rebuilt);
  }

  final DateTime createdAt;

  /// The exact rate, fraction and all (23.976 = 24000/1001).
  final ProjectFrameRate frameRate;

  /// The integer rate the sheet, the grid and every frame index count
  /// with. Timing lives in [frameRate]; counting lives here, and the two
  /// differ only for the NTSC pulldown rates.
  int get fps => frameRate.countingBase;

  final CanvasSize cameraSize;

  /// The PAPER (R10-⑥ / R3b): the sheet under the artwork, alpha-capable
  /// — one plane of the four-plane stage this project displays and
  /// prints with (backdrop → pasteboard → paper → pictures).
  final ProjectBackground background;

  /// The BACKDROP: the panel-wide floor behind everything — what a
  /// translucent picture reveals (never a fade's screen, F-192), and what an
  /// opaque export bakes where nothing covers.
  ///
  /// 🚨It was opaque by contract (it is the stage's final answer; an alpha
  /// here would only re-ask the question — user 2026-07-29), the constructor
  /// forcing the alpha byte. F-114 (유저 2026-09-15) gave it the opacity the
  /// paper and the pasteboard have: 「페이스트보드, 백그라운드 설정에도
  /// 동일적용」. The byte is kept as written.
  final int backdropArgb;

  /// Whether the backdrop is ABSENT (F-114) — a checkerboard where it would
  /// be, nothing painted for it — rather than thinned. [backdropArgb] stays
  /// kept for the next pick. The paper's own is [ProjectBackground.none].
  final bool backdropNone;

  /// The PASTEBOARD: the apron around the paper, RGBA — thinning it
  /// reveals the backdrop. PROJECT data now, not app state: a camera
  /// reaching past the paper prints it, and what prints travels with the
  /// project (R28 #9 reversed by the user, 2026-07-29 — the app-level
  /// value demoted to a new-project default).
  final int pasteboardArgb;

  /// Whether the pasteboard is ABSENT (F-114), as [backdropNone] is for the
  /// backdrop.
  ///
  /// ⚠️What is SHOWN where the pasteboard is — a checkerboard in place of
  /// its colour. It moves no wall: a pasteboard not in use is
  /// [pasteboardInUse].
  final bool pasteboardNone;

  /// How big the pasteboard is: the whole stage's side as a multiple of
  /// the paper's (I-109) — kept while the pasteboard is not in use, so
  /// turning it back on finds the size it had.
  final PasteboardSize pasteboardSize;

  /// Whether this project has a pasteboard at all (I-109, 유저 2026-10-18:
  /// 「페이스트보드 사용안함시 근본/구조적으로 사용 안하도록」): off, the wall
  /// every tool and every picture stops at is the paper itself.
  final bool pasteboardInUse;

  /// Whether this project's SE blocks on the timeline and the conte panel
  /// show their lines as the timesheet writes them — in kana — rather than
  /// as written; the conte paper and the timesheet are not this.
  ///
  /// 🗣️I-223 (유저 2026-12-14): 「어딘가 설정에서 대사를 표시할지 읽기를
  /// 표시할지 정하게하고싶음」 · 「기본값은 읽기표시」; -Q3 「읽기
  /// 표시전환은 프로젝트설정에.」 — kept with the project, every S row of it
  /// alike. ↩️A ⋮ on the S row turned one value for the app (-Q1 · Q2, never
  /// landed): 「이럴거면 오디오행에 두는거 말고 프로젝트 설정에 버튼두자」.
  final bool seLinesRead;

  /// How far past the paper this project's pictures reach — the one value
  /// every wall in it is drawn from ([PasteboardReach.of]).
  PasteboardReach get pasteboardReach =>
      PasteboardReach.of(size: pasteboardSize, inUse: pasteboardInUse);

  /// Sheet-header text (title/episode/artist) the timesheet document reads.
  final TimesheetInfo timesheetInfo;

  /// The instruction vocabulary instruction rows pick from; seeds with the
  /// standard 撮影 terms and is user-editable.
  final CameraInstructionSet cameraInstructions;

  /// The colour labels' short forms and suffix letters where this work
  /// writes its own (each-labels-short-form-and-suffix-are-set-from-its-
  /// list) — none where it goes by the app's.
  final LabelWords labelWords;

  /// The media pool the browser panel lists, keyed by absolute path.
  /// Loading reconciles it against every clip reference, so a project
  /// always opens with a complete pool.
  final List<MediaAsset> mediaAssets;

  /// The media pool's folders ([MediaFolder]), in the order the pool lists
  /// them — what each file's `MediaAsset.folderId` points at.
  final List<MediaFolder> mediaFolders;

  /// The font files REGISTERED with this project — the ones it carries
  /// inside its own file, so that its texts are set in the same letters on
  /// a machine that was never brought those fonts ([ProjectFontFile]).
  ///
  /// 🗣️유저 2026-10-06: 「뺄때까지 두는게 맞지않나 싶은데. 글꼴을 사실상
  /// 등록하는거잖아」 — it grows when a font is registered and shrinks when
  /// a person takes one out, and by nothing else. ⛔Never set right on the
  /// way in: a list tidied as a project opens is a project that is edited
  /// by being opened.
  final List<ProjectFontFile> fonts;

  /// The film's layer link table ("이름이 같으면 같은 그림"): groups of
  /// layers sharing one cel bank. Empty on projects that never link.
  final LayerLinkRegistry linkRegistry;

  /// The project's audio rate: what every sound conforms to at import and
  /// what the mixer runs at (EXPORT-AUDIO ③). PROJECT state — unlike the
  /// A/V offset (a property of one machine's output path), the rate is a
  /// property of the film.
  final int audioSampleRate;

  /// The project's audio speed as an exact rational (EXPORT-AUDIO ④):
  /// 1001/1000 after choosing the "0.1% pull" on a 23.976→24 change, so
  /// every sound keeps its exact frame span. Unity everywhere else.
  /// Applied at conform time; accumulates (and cancels) across repeated
  /// rate changes.
  final int audioSpeedNumerator;
  final int audioSpeedDenominator;

  /// The pull as ONE value. Four places paired these two fields into
  /// exactly this record by hand — the conform store, the import window's
  /// preview, the movie hydrator and the door that places a movie — and a
  /// pair carried by hand is a pair that can be carried inverted.
  ({int numerator, int denominator}) get audioSpeed =>
      (numerator: audioSpeedNumerator, denominator: audioSpeedDenominator);

  /// PROJECT-side export state (출력 UI): the cut checks the Cels/Timesheet
  /// project scope excludes and each cut's Cels manual delta. Travels with
  /// the film; written through the repository with no history entry.
  final ExportProjectOverrides exportOverrides;

  /// What each viewer was looking at, keyed by its panel id (유저 확정 ⑤
  /// ㉑) — see [MediaViewerBookmark] for why it lives here and why
  /// writing it is not a document edit.
  final MediaViewerBookmarks mediaViewerBookmarks;

  /// The pool's entry for [path], in whichever spelling it is asked
  /// ([normalizedMediaPath]).
  MediaAsset? mediaAssetByPath(String path) {
    final key = normalizedMediaPath(path);
    for (final asset in mediaAssets) {
      if (asset.path == key) {
        return asset;
      }
    }
    return null;
  }

  /// How the file at [path] is shown to a person ([mediaFileShownName]):
  /// as its entry in this pool has it, or by its file name.
  String shownNameOfMedia(String path) =>
      mediaFileShownName(mediaAssetByPath(path), path);

  Project copyWith({
    ProjectId? id,
    String? name,
    List<Track>? tracks,
    DateTime? createdAt,
    ProjectFrameRate? frameRate,
    CanvasSize? cameraSize,
    ProjectBackground? background,
    int? backdropArgb,
    bool? backdropNone,
    int? pasteboardArgb,
    bool? pasteboardNone,
    PasteboardSize? pasteboardSize,
    bool? pasteboardInUse,
    bool? seLinesRead,
    TimesheetInfo? timesheetInfo,
    CameraInstructionSet? cameraInstructions,
    LabelWords? labelWords,
    List<MediaAsset>? mediaAssets,
    List<MediaFolder>? mediaFolders,
    MediaViewerBookmarks? mediaViewerBookmarks,
    int? trailingFrames,
    RulerMarkers? rulerMarkers,
    List<ProjectTimeline>? timelines,
    TimelineId? currentTimelineId,
    LayerLinkRegistry? linkRegistry,
    int? audioSampleRate,
    int? audioSpeedNumerator,
    int? audioSpeedDenominator,
    ExportProjectOverrides? exportOverrides,
    List<ProjectFontFile>? fonts,
  }) {
    final current = currentTimelineId ?? this.currentTimelineId;
    final standing = timelines ?? this.timelines;
    return Project(
      id: id ?? this.id,
      name: name ?? this.name,
      // The tracks, the trailing gap and the ruler's markers given are the
      // current timeline's.
      timelines:
          tracks == null && trailingFrames == null && rulerMarkers == null
          ? standing
          : [
              for (final timeline in standing)
                if (timeline.id == current)
                  timeline.copyWith(
                    tracks: tracks,
                    trailingFrames: trailingFrames,
                    rulerMarkers: rulerMarkers,
                  )
                else
                  timeline,
            ],
      currentTimelineId: current,
      createdAt: createdAt ?? this.createdAt,
      frameRate: frameRate ?? this.frameRate,
      cameraSize: cameraSize ?? this.cameraSize,
      background: background ?? this.background,
      backdropArgb: backdropArgb ?? this.backdropArgb,
      backdropNone: backdropNone ?? this.backdropNone,
      pasteboardArgb: pasteboardArgb ?? this.pasteboardArgb,
      pasteboardNone: pasteboardNone ?? this.pasteboardNone,
      pasteboardSize: pasteboardSize ?? this.pasteboardSize,
      pasteboardInUse: pasteboardInUse ?? this.pasteboardInUse,
      seLinesRead: seLinesRead ?? this.seLinesRead,
      timesheetInfo: timesheetInfo ?? this.timesheetInfo,
      cameraInstructions: cameraInstructions ?? this.cameraInstructions,
      labelWords: labelWords ?? this.labelWords,
      mediaAssets: mediaAssets ?? this.mediaAssets,
      mediaFolders: mediaFolders ?? this.mediaFolders,
      linkRegistry: linkRegistry ?? this.linkRegistry,
      audioSampleRate: audioSampleRate ?? this.audioSampleRate,
      audioSpeedNumerator: audioSpeedNumerator ?? this.audioSpeedNumerator,
      audioSpeedDenominator:
          audioSpeedDenominator ?? this.audioSpeedDenominator,
      exportOverrides: exportOverrides ?? this.exportOverrides,
      mediaViewerBookmarks:
          mediaViewerBookmarks ?? this.mediaViewerBookmarks,
      fonts: fonts ?? this.fonts,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id.toJson(),
    'name': name,
    'timelines': [for (final timeline in timelines) timeline.toJson()],
    'currentTimeline': currentTimelineId.toJson(),
    'createdAt': createdAt.toIso8601String(),
    // ↩️`fps` rode beside this so a build that predated the fraction could
    // still open the file. Every build that opens this format reads the
    // fraction, and an older one refuses it by number.
    'frameRate': frameRate.toJson(),
    'cameraSize': cameraSize.toJson(),
    if (background != ProjectBackground.defaultBackground)
      'background': background.toJson(),
    // Omitted at the defaults: pre-stage projects keep their exact JSON.
    if (backdropArgb != defaultProjectBackdropArgb)
      'backdropArgb': backdropArgb,
    if (backdropNone) 'backdropNone': true,
    if (pasteboardArgb != defaultProjectPasteboardArgb)
      'pasteboardArgb': pasteboardArgb,
    if (pasteboardNone) 'pasteboardNone': true,
    if (pasteboardSize != PasteboardSize.three)
      'pasteboardSize': pasteboardSize.name,
    if (!pasteboardInUse) 'pasteboardOff': true,
    if (!seLinesRead) 'seLinesAsWritten': true,
    'timesheetInfo': timesheetInfo.toJson(),
    'cameraInstructions': cameraInstructions.toJson(),
    if (!labelWords.isNone) 'labelWords': labelWords.toJson(),
    'mediaAssets': mediaAssets.map((asset) => asset.toJson()).toList(),
    // Omitted when empty: a pool of no folder keeps the JSON it had before
    // the pool had folders.
    if (mediaFolders.isNotEmpty)
      'mediaFolders': [for (final folder in mediaFolders) folder.toJson()],
    // Omitted when empty: a project that carries no font keeps the JSON it
    // had before fonts could be carried.
    if (fonts.isNotEmpty)
      'fonts': [for (final font in fonts) font.toJson()],
    // Omitted when empty: unlinked projects keep their exact legacy JSON.
    if (linkRegistry.isNotEmpty) 'linkRegistry': linkRegistry.toJson(),
    // Omitted at the default: 48k projects keep their exact legacy JSON.
    if (audioSampleRate != defaultProjectAudioSampleRate)
      'audioSampleRate': audioSampleRate,
    if (audioSpeedNumerator != audioSpeedDenominator) ...{
      'audioSpeedNumerator': audioSpeedNumerator,
      'audioSpeedDenominator': audioSpeedDenominator,
    },
    // Omitted when empty: projects that never touched the export scope
    // keep their exact legacy JSON.
    if (exportOverrides.isNotEmpty) 'exportOverrides': exportOverrides.toJson(),
    // Omitted when empty: a project nobody opened a reference in keeps
    // its exact legacy JSON.
    if (mediaViewerBookmarks.isNotEmpty)
      'mediaViewerBookmarks': {
        for (final entry in mediaViewerBookmarks.entries)
          entry.key: entry.value.toJson(),
      },
  };

  factory Project.fromJson(Map<String, dynamic> json) {
    final timelines = [
      for (final timeline in json['timelines'] as List<dynamic>)
        ProjectTimeline.fromJson(timeline as Map<String, dynamic>),
    ];
    final storedAssets = json['mediaAssets'] == null
        ? const <MediaAsset>[]
        : (json['mediaAssets'] as List<dynamic>)
              .map(
                (asset) => MediaAsset.fromJson(asset as Map<String, dynamic>),
              )
              .toList();
    return Project(
      id: ProjectId.fromJson(json['id'] as Map<String, dynamic>),
      name: json['name'] as String,
      timelines: timelines,
      currentTimelineId: TimelineId.fromJson(
        json['currentTimeline'] as Map<String, dynamic>,
      ),
      createdAt: DateTime.parse(json['createdAt'] as String),
      frameRate: ProjectFrameRate.fromJson(
        json['frameRate'] as Map<String, dynamic>,
      ),
      cameraSize: json['cameraSize'] == null
          ? defaultProjectCameraSize
          : CanvasSize.fromJson(json['cameraSize'] as Map<String, dynamic>),
      background: json['background'] == null
          ? ProjectBackground.defaultBackground
          : ProjectBackground.fromJson(
              json['background'] as Map<String, dynamic>,
            ),
      backdropArgb:
          (json['backdropArgb'] as int?) ?? defaultProjectBackdropArgb,
      backdropNone: json['backdropNone'] == true,
      pasteboardArgb:
          (json['pasteboardArgb'] as int?) ?? defaultProjectPasteboardArgb,
      pasteboardNone: json['pasteboardNone'] == true,
      // An unknown size reads as none written (ⓒ2 — an unknown value of a
      // field is that field's default).
      pasteboardSize:
          PasteboardSize.values.asNameMap()[json['pasteboardSize']] ??
          PasteboardSize.three,
      pasteboardInUse: json['pasteboardOff'] != true,
      seLinesRead: json['seLinesAsWritten'] != true,
      timesheetInfo: json['timesheetInfo'] == null
          ? TimesheetInfo.empty
          : TimesheetInfo.fromJson(
              json['timesheetInfo'] as Map<String, dynamic>,
            ),
      cameraInstructions: json['cameraInstructions'] == null
          ? null
          : CameraInstructionSet.fromJson(
              json['cameraInstructions'] as Map<String, dynamic>,
            ),
      labelWords: LabelWords.fromJson(json['labelWords']),
      mediaAssets: reconciledMediaAssets(storedAssets, [
        for (final timeline in timelines) ...timeline.tracks,
      ]),
      mediaFolders: [
        for (final folder in json['mediaFolders'] as List<dynamic>? ?? const [])
          MediaFolder.fromJson(folder as Map<String, dynamic>),
      ],
      linkRegistry: json['linkRegistry'] == null
          ? null
          : LayerLinkRegistry.fromJson(
              json['linkRegistry'] as Map<String, dynamic>,
            ),
      audioSampleRate:
          (json['audioSampleRate'] as int?) ?? defaultProjectAudioSampleRate,
      audioSpeedNumerator: (json['audioSpeedNumerator'] as int?) ?? 1,
      audioSpeedDenominator: (json['audioSpeedDenominator'] as int?) ?? 1,
      exportOverrides: json['exportOverrides'] == null
          ? null
          : ExportProjectOverrides.fromJson(
              json['exportOverrides'] as Map<String, dynamic>,
            ),
      mediaViewerBookmarks: mediaViewerBookmarksFromJson(
        json['mediaViewerBookmarks'],
      ),
      // As written. ⛔Not reconciled against anything — see [fonts].
      fonts: [
        for (final font in json['fonts'] as List<dynamic>? ?? const [])
          ProjectFontFile.fromJson(font as Map<String, dynamic>),
      ],
    );
  }

  /// 🚨Every field, the stage's six among them. ↩️The backdrop and the
  /// pasteboard came in (2ec7b9d59, 07-29) and grew (47aa1fc26 ·
  /// 1e2500696) without a word here, by no one's decision: a project
  /// compared by value did not hear them change, and the conte heard the
  /// project by its identity for it — rebuilt for a twirl it does not print
  /// (card a-twirl-rebuilds-the-open-conte-on-the-next-notice, 2026-11-20).
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is Project &&
          other.id == id &&
          other.name == name &&
          listEquals(other.timelines, timelines) &&
          other.currentTimelineId == currentTimelineId &&
          other.createdAt == createdAt &&
          other.frameRate == frameRate &&
          other.cameraSize == cameraSize &&
          other.background == background &&
          other._stage == _stage &&
          other.seLinesRead == seLinesRead &&
          other.timesheetInfo == timesheetInfo &&
          other.cameraInstructions == cameraInstructions &&
          other.labelWords == labelWords &&
          listEquals(other.mediaAssets, mediaAssets) &&
          listEquals(other.mediaFolders, mediaFolders) &&
          other.linkRegistry == linkRegistry &&
          other.audioSampleRate == audioSampleRate &&
          other.audioSpeedNumerator == audioSpeedNumerator &&
          other.audioSpeedDenominator == audioSpeedDenominator &&
          other.exportOverrides == exportOverrides &&
          mapEquals(other.mediaViewerBookmarks, mediaViewerBookmarks) &&
          listEquals(other.fonts, fonts);

  @override
  int get hashCode => Object.hash(
    id,
    name,
    Object.hashAll(timelines),
    currentTimelineId,
    createdAt,
    frameRate,
    cameraSize,
    background,
    _stage,
    timesheetInfo,
    (cameraInstructions, labelWords),
    Object.hashAll(mediaAssets),
    Object.hashAll(mediaFolders),
    linkRegistry,
    audioSampleRate,
    audioSpeedNumerator,
    audioSpeedDenominator,
    exportOverrides,
    Object.hashAll(fonts),
    Object.hashAll([
      for (final entry in mediaViewerBookmarks.entries) (entry.key, entry.value),
    ]),
  );

  /// The stage's planes behind the paper, as one value for [==].
  Object get _stage => (
    backdropArgb,
    backdropNone,
    pasteboardArgb,
    pasteboardNone,
    pasteboardSize,
    pasteboardInUse,
  );

  @override
  String toString() =>
      'Project(id: $id, name: $name, tracks: $tracks, '
      'createdAt: $createdAt, frameRate: $frameRate, '
      'cameraSize: $cameraSize)';
}

/// Every cut of [project] by its id, every timeline's — none for no project.
/// A cut another timeline opened on is no cut a write made (I-150). What a
/// write gave the cuts is read against it: the conte's rows
/// (`conteFillsGiven`) and the attach rows' mirrors (`attachedMirrorsGiven`).
Map<CutId, Cut> cutsOfEveryTimelineById(Project? project) => {
  for (final track in project?.tracksOfEveryTimeline ?? const <Track>[])
    for (final cut in track.cuts) cut.id: cut,
};

/// [stored] plus a synthesized entry (file-name display name) for every
/// clip-referenced path the pool does not know yet, in first-reference
/// order. Legacy projects predate the pool entirely; newer files can also
/// arrive with pool/clips out of sync (hand edits, merges) — loading always
/// reconciles rather than trusting the stored list.
List<MediaAsset> reconciledMediaAssets(
  List<MediaAsset> stored,
  List<Track> tracks,
) {
  final known = {for (final asset in stored) asset.path};
  final synthesized = <MediaAsset>[];
  void addFromLayer(Layer layer) {
    for (final clip in layer.audioClips) {
      if (known.add(clip.filePath)) {
        synthesized.add(
          MediaAsset(
            path: clip.filePath,
            name: mediaAssetDefaultName(clip.filePath),
          ),
        );
      }
    }
  }

  for (final track in tracks) {
    for (final layer in track.seLayers) {
      addFromLayer(layer);
    }
    for (final cut in track.cuts) {
      for (final layer in cut.layers) {
        addFromLayer(layer);
      }
    }
  }
  return synthesized.isEmpty ? stored : [...stored, ...synthesized];
}
