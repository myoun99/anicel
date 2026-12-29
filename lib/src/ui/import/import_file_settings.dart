import '../../models/import/import_destination.dart';
import '../../models/kept_span.dart';
import '../../models/layer_kind.dart';
import '../../models/layer_mark.dart';
import '../../models/media_asset.dart';
import '../../services/import/import_layer_spot.dart';
import '../text/app_strings.dart';

/// What one FILE in the import window is set to.
///
/// The window used to hold one setting for the whole batch, and it lied
/// about whichever file the batch did not describe: a sound cannot be
/// rasterized, and an expanded PSD is baked by definition. A row per file
/// with a column per question tells the truth by construction — the cell
/// shows what THIS file will do.
///
/// The kind decides no answer about keeping: it was a ceiling until
/// 2026-08-14 and a default until 2026-09-16, and now every file starts
/// where the settings start and can be kept or linked at any size — the
/// decisions are on [seedImportSettings].
///
/// Everything here is pure so the rules can be tested without a window: the
/// table renders these answers, it does not compute them.

/// How a file is KEPT — the pool's question: a pointer to where the file
/// lives, or its bytes inside the project file.
///
/// ↩️It had a third answer, `rasterize`, from 2026-08-14 (`0154b50e`: 「they
/// were always one — what does the project end up holding」). The user split
/// the two again on 2026-09-11 (미디어 배치 라운드 5: 「플레이스에 따라서
/// 제대로 나누도록」). Once every placement's material is a pool entry,
/// baking stopped answering 「what does the project hold」 and started
/// answering 「what does the LAYER become」 — and a pooled file dropped on a
/// frame area answers both at once, which one cell cannot say. Baking is
/// [ImportFileSettings.bake] now.
enum ImportFileMode {
  /// A pointer to where the file lives. Dies if the original moves.
  reference,

  /// The bytes travel inside the `.anicel`.
  keepInside,
}

/// A Photoshop document arrives one of two ways.
enum PsdPlaceMode {
  /// The composite: one picture, adjustments and effects already applied.
  merge,

  /// The stack: layers in a folder named after the file. Always baked.
  expand,
}

/// What of a MOVIE comes in — the 「소리」 column (라운드 6): its picture, its
/// picture with its sound on the SE rows beside it, or its sound alone.
///
/// 🗣️유저 2026-09-27: 「소리만 임포트 영상만 임포트도 고를수있게」. The
/// picture alone was already the column's 「끔」; the sound alone is the
/// third answer, and it goes through a SOUND's own door
/// ([importLandsAsSound]).
///
/// ⛔One field with three answers, not a picture flag beside a sound flag:
/// two flags could both be off, which is a row that brings nothing.
enum MovieParts {
  /// The picture only — the column's 「끔」.
  picture,

  /// The picture, and its sound on the SE rows from where the picture
  /// starts — the column's 「켬」.
  pictureAndSound,

  /// The sound only, on the SE rows, the way a sound file lands.
  sound,
}

/// One row's answers.
class ImportFileSettings {
  const ImportFileSettings({
    this.mode = ImportFileMode.keepInside,
    this.bake = false,
    this.into = ImportDestination.activeCutLayer,
    this.fit = MediaFitMode.born,
    // ↩️F-306-Q1 (유저 2026-10-07: 「psd는 기본값 펼치기. 합치기 남김」) —
    // MERGE was the default from 08-14. The import brings everything the
    // file holds, so a PSD comes in as its stack unless the row says merge.
    this.psd = PsdPlaceMode.expand,
    this.pictureKind = LayerKind.bornOfOnePicture,
    this.mark = LayerMark.none,
    this.inFrame = 0,
    this.outFrame,
    this.movieParts = MovieParts.pictureAndSound,
    this.runIn = 0,
    this.runOut,
    this.intoPool = false,
    this.fillsBlankCels = true,
    this.imports = true,
  });

  final ImportFileMode mode;

  /// Whether the file only REGISTERS — the 넣을 곳 column's 「미디어」: it
  /// goes into the media pool and is placed nowhere. [into] answers where
  /// a placed file goes, a separate question.
  ///
  /// 🗣️F-282 (유저 2026-10-09): 「그냥 풀/타임라인 이걸 하나로 합치는게
  /// 통일일거같아서. 넣을곳을 그래서 새 레이어/컷/미디어 이런식?」 — ↩️it was
  /// the window's ONE batch-wide answer, a 「배치 — 풀 / 타임라인」 strip
  /// above the table, so one window could not place one file and register
  /// another.
  final bool intoPool;

  /// Whether its pictures go in the blank cels that are waiting for them
  /// (`rowOfTheBlankCelsOf`), where the open cut has any, or in the ones a
  /// timesheet coming in with them has (`PiecesOfARow`), rather than in a
  /// layer of their own: 🗣️(판단 = 관제 2026-12-22) 「창에서 「새 레이어」로
  /// 바꿀 수 있다」. Read only where [into] is the open cut.
  final bool fillsBlankCels;

  /// Whether the file's row comes in at all when Import is pressed — the
  /// switch before its name (🗣️F-595 ②, 유저 2026-11-16: 「해제되있으면
  /// 임포트버튼 눌렀을때 임포트안하도록」). A row answers it for the pictures
  /// it brings, as it answers every question for them.
  final bool imports;

  /// Whether the placed layer is BAKED into cels instead of drawing from the
  /// file — the layer's question, asked only where something is placed.
  ///
  /// A baked placement registers nothing, so its file column says 「—」
  /// (`placementRegisters`, F-282-Q6). ↩️Baking still registered the file
  /// (user 2026-09-11: 「구워도 풀에 남음」).
  final bool bake;

  /// Where a PLACED file lands. Ignored when the window is registering
  /// into the pool.
  final ImportDestination into;

  final MediaFitMode fit;
  final PsdPlaceMode psd;

  /// The kind of layer a row of ONE picture comes in as — 이미지 or
  /// 애니메이션, an image until someone picks another
  /// ([LayerKind.bornOfOnePicture]). A row of more pictures takes it as far
  /// as its cels allow, as a cut folder's row does (F-429).
  final LayerKind pictureKind;

  /// The colour label every row the file makes comes in wearing — no label
  /// unless the row picks one, as an imported row always came in; the
  /// window seeds an untouched row with what its name says
  /// ([labelOfPickedPicture]).
  ///
  /// 🗣️H96 (유저 2026-11-26): 「임포트창에 색라벨 만들어서 레이어로 생성될때
  /// 활성화해서 정해서 임포트할수있게 … 생 기본은 라벨없음 그대로」.
  final LayerMark mark;

  /// The trim, in source frames/pages. [outFrame] null means "to the end",
  /// which is what an un-trimmed source is — storing the last index would
  /// go stale the moment the count is read.
  final int inFrame;
  final int? outFrame;

  /// What of a MOVIE comes in (the 「소리」 column) — asked only of a movie
  /// that has a sound ([importSoundAllowed]).
  final MovieParts movieParts;

  /// Which pictures of a NUMBERED RUN come in — the run's IN/OUT, picked on
  /// the preview's transport as a movie's span is, the run's pictures its
  /// pages; [runOut] null means to the run's last picture. Read only of a
  /// picture that is part of a run (`PictureRunsAmong`). Two or more come in as
  /// one layer's frames; one comes in alone.
  ///
  /// 🗣️F-282 (유저 2026-10-09, 시안 ③ · ④): 「연번은 들어갈 범위만(A2–A3) —
  /// 미리보기의 IN/OUT, 동영상과 같은 법」 · 한 장만 = IN 과 OUT 이 같은 장.
  /// ↩️「함께 / 이 파일만」 (I-76-Q1, 10-08).
  ///
  /// ⛔Not [inFrame]/[outFrame]: those trim the FILE — a trimmed file is
  /// kept inside and comes in as its piece — and a run's span trims no
  /// file. One pair answering both would be two questions in one field.
  final int runIn;
  final int? runOut;

  bool get isTrimmed => inFrame > 0 || outFrame != null;

  ImportFileSettings copyWith({
    ImportFileMode? mode,
    bool? bake,
    ImportDestination? into,
    MediaFitMode? fit,
    PsdPlaceMode? psd,
    LayerKind? pictureKind,
    LayerMark? mark,
    int? inFrame,
    int? outFrame,
    bool clearOut = false,
    MovieParts? movieParts,
    int? runIn,
    int? runOut,
    bool clearRunOut = false,
    bool? intoPool,
    bool? fillsBlankCels,
    bool? imports,
  }) => ImportFileSettings(
    mode: mode ?? this.mode,
    bake: bake ?? this.bake,
    into: into ?? this.into,
    fit: fit ?? this.fit,
    psd: psd ?? this.psd,
    pictureKind: pictureKind ?? this.pictureKind,
    mark: mark ?? this.mark,
    inFrame: inFrame ?? this.inFrame,
    outFrame: clearOut ? null : (outFrame ?? this.outFrame),
    movieParts: movieParts ?? this.movieParts,
    runIn: runIn ?? this.runIn,
    runOut: clearRunOut ? null : (runOut ?? this.runOut),
    intoPool: intoPool ?? this.intoPool,
    fillsBlankCels: fillsBlankCels ?? this.fillsBlankCels,
    imports: imports ?? this.imports,
  );

  @override
  bool operator ==(Object other) =>
      other is ImportFileSettings &&
      other.mode == mode &&
      other.bake == bake &&
      other.into == into &&
      other.fit == fit &&
      other.psd == psd &&
      other.pictureKind == pictureKind &&
      other.mark == mark &&
      other.inFrame == inFrame &&
      other.outFrame == outFrame &&
      other.movieParts == movieParts &&
      other.runIn == runIn &&
      other.runOut == runOut &&
      other.intoPool == intoPool &&
      other.fillsBlankCels == fillsBlankCels &&
      other.imports == imports;

  @override
  int get hashCode => Object.hash(
    mode,
    bake,
    into,
    fit,
    psd,
    pictureKind,
    mark,
    inFrame,
    outFrame,
    movieParts,
    runIn,
    runOut,
    intoPool,
    fillsBlankCels,
    imports,
  );
}

/// Whether [path] is a Photoshop document — the only kind with a second
/// way in.
bool importPathIsPsd(String path) {
  final dot = path.lastIndexOf('.');
  if (dot < 0) {
    return false;
  }
  final extension = path.substring(dot + 1).toLowerCase();
  return extension == 'psd' || extension == 'psb';
}

/// Whether [mode] may be answered. Every kind may be carried, at any size
/// ([seedImportSettings] has the decisions).
///
/// ⏳A trim keeps only part of the source and a pointer is refused for it.
/// The user decided on 2026-09-11 to lift this (「구간 잘라도 참조 그대로:
/// 푼다 … 빈틈없이」) — it goes when every reader of a layer's reference
/// honours its start frame, not before.
///
/// A pointer is refused, too, for a file that is not [lasting] — one that
/// will not be where it is when the project opens next: a document with no
/// filesystem path (PICK-7, Drive on Android) is read through a copy in
/// this run's room, which goes with the run.
bool importModeAllowed({
  required ImportFileMode mode,
  required bool trimmed,
  required bool lasting,
}) => switch (mode) {
  ImportFileMode.keepInside => true,
  ImportFileMode.reference => !trimmed && lasting,
};

/// Whether the BAKE question is asked of a file of [kind] at all: only where
/// something is placed, and only of what has pictures. Sound has none; a
/// movie does, and for a movie the answer is whether it stays a reference
/// (「참조 여부 = 배치 창의 굽기 열」, 라운드 6).
bool importBakeAllowed({required MediaAssetKind? kind, required bool placing}) =>
    placing &&
    (kind == MediaAssetKind.image ||
        kind == MediaAssetKind.pdf ||
        kind == MediaAssetKind.video);

/// Whether the 「소리」 question is asked: of a MOVIE that has a sound (라운드
/// 6 확인: 「소리열: 추천대로」 — 소리가 있는 동영상 행에만), placed or only
/// put in the pool.
///
/// 🗣️I-171-Q1 (유저 2026-11-14: 「그 부분만 새 파일로 품는다」): in the pool
/// it says what is CARRIED — the part alone, as a file of its own
/// ([importCutsAPart]). ↩️Asked only of a placed movie (`fbbb2f17d`,
/// 2026-09-12): the column asked then whether the SE rows got the sound,
/// and a row that only registers places nothing.
bool importSoundAllowed({
  required MediaAssetKind? kind,
  required bool hasSound,
}) => kind == MediaAssetKind.video && hasSound;

/// Whether the PLACE answers for a movie's sound: a movie let go on an SE
/// row's empty cell IS its sound (「SE 행 드롭은 켬으로 잠김」) — and what
/// that drop landed was always the sound ALONE, through a sound's own door,
/// so that is the answer the row shows now ([importMovieParts]).
bool importSoundLocked(ImportLayerSpot? spot) => spot is SeCellSpot;

/// Whether the PLACE keeps a movie's picture in: frames dropped on a row
/// are that row's own pixels (「셀에 떨어뜨리면 항상 굽기」) — the sound
/// alone would leave the row nothing, so it is not an answer there.
bool importPictureLocked(ImportLayerSpot? spot) => spot is RowFramesSpot;

/// Whether a row takes its movie WHOLE: one that only puts the file in the
/// pool by pointing at it — there is nothing to cut a part into, and
/// nothing placed to choose one (I-171-Q1: 「참조로 넣을 때는 떼어 낼 파일이
/// 없어 옵션이 안 선다」).
bool importTakesTheWholeFile({
  required bool placing,
  required ImportFileMode mode,
}) => !placing && mode == ImportFileMode.reference;

/// [parts] as the row can take it: a row that takes the whole file
/// ([wholeFile], [importTakesTheWholeFile]) takes both parts; an SE row's
/// cell takes the sound alone ([importSoundLocked]), and a
/// picture row's frames keep the picture in, with the sound if it was asked
/// for ([importPictureLocked]).
MovieParts importMovieParts(
  MovieParts parts,
  ImportLayerSpot? spot, {
  bool wholeFile = false,
}) {
  if (wholeFile) {
    return MovieParts.pictureAndSound;
  }
  if (importSoundLocked(spot)) {
    return MovieParts.sound;
  }
  if (parts == MovieParts.sound && importPictureLocked(spot)) {
    return MovieParts.pictureAndSound;
  }
  return parts;
}

/// Whether a row brings PART of its movie — the picture alone or the sound
/// alone, of a movie the 「소리」 question is asked of
/// ([importSoundAllowed]): carried, that part comes in as a file of its own,
/// the way a trimmed file comes in as its span (`TrimmedPieces`, 🗣️I-171-Q1:
/// 「그 부분만 새 파일로 품는다」 — 「소리만 = WAV 로 떼어, 그림만 = 소리를 뺀
/// MP4」).
bool importCutsAPart({
  required MediaAssetKind? kind,
  required bool hasSound,
  required ImportFileSettings settings,
}) =>
    importSoundAllowed(kind: kind, hasSound: hasSound) &&
    settings.movieParts != MovieParts.pictureAndSound;

/// Whether a row of [kind] lands as a SOUND on the SE rows — a sound file,
/// or a movie that brings its sound alone (MovieParts.sound): one door
/// for both, the sound's.
bool importLandsAsSound({
  required MediaAssetKind? kind,
  required ImportFileSettings settings,
}) =>
    kind == MediaAssetKind.audio ||
    (kind == MediaAssetKind.video && settings.movieParts == MovieParts.sound);

/// Whether a row lands in a NEW PROJECT of its own (I-156): a placement
/// answered 「새 프로젝트」 — of a picture; one that lands as a sound goes
/// to the SE rows, the one place a sound has.
bool importLandsInANewProject({
  required MediaAssetKind? kind,
  required ImportFileSettings settings,
  required bool placing,
}) =>
    placing &&
    settings.into == ImportDestination.newProject &&
    !importLandsAsSound(kind: kind, settings: settings);

/// What a row answers before anyone has answered for it — the settings' own
/// starting answers, and its PLACE's: a movie dropped on a picture row's
/// frames starts without its sound, which can be turned on (「프레임 영역
/// 드롭은 끔(켤 수 있음)」).
///
/// 🗣️I-233 (유저 2026-12-21): 「그리고 래스터라이즈 기본값 켬으로」, and of a
/// movie, whose every frame would be a cel (I-233-Q3, 유저 2026-12-22):
/// 「그림은 켬, 동영상은 지금처럼 끔」 — a picture is placed as the row's own
/// pixels until the person says otherwise, a movie as a reference. ↩️Every
/// file started as a reference.
///
/// 🚨THE KIND HAS NO SAY in how a file is kept, and neither has its size:
/// every file starts on Keep inside, the settings' own default (유저
/// 2026-09-16: 「파일 크기 어떻든 품기/참조가능으로 바꿨으니 기본값이든
/// 경고줄이든 싹 다 삭제 잔존제거」). How it got here, so nobody re-derives
/// the old rules:
///  * 2026-08-13 — Blender's rule as a CEILING (user decision): images and
///    sounds pack, video does not; a reference movie can be three gigabytes,
///    while a sound the project does not carry goes missing the first time
///    someone moves a folder.
///  * 2026-08-14 — a DEFAULT only (user decision, same round as the video
///    decoder): *"비디오도 그냥 유저가 선택하게 하면 좋을거같은데. 참조만
///    강요하는게아니라."* A movie someone deliberately wanted inside the
///    file had been refused by a rule that could not hear them. What the
///    ceiling protected against moved into a 100 MB size warning in the
///    import window — a WARNING and never a refusal (user direction: their
///    file, their disk).
///  * 2026-09-16 — the movie default and the size warning both went, by the
///    answer above.
///
/// Why KEEP INSIDE is where every file starts — it was Reference, for a
/// reason since answered: the pool copied whatever it was handed, so
/// dropping a 3GB 참고영상 meant a 3GB copy the user never asked for and
/// could not decline. What is left is which failure a person meets by not
/// choosing. A reference dies when the original moves, and a project that
/// has to be mailed with a folder beside it is the shape Pencil2D abandoned
/// after its users kept sending the file alone. Apple already started here
/// because a recorded path there stops working at the next launch; the rest
/// follows, now that carrying costs bytes inside a ZIP rather than a second
/// copy on disk. Reference stays one click away, for an original shared
/// with another tool — a deliberate choice, which is exactly what it should
/// be. (Said of the cut folder's one carry answer until F-429 made its
/// media rows of their own, 2026-10-21.)
ImportFileSettings seedImportSettings({
  required MediaAssetKind? kind,
  ImportLayerSpot? spot,
}) =>
    ImportFileSettings(
      bake: kind != MediaAssetKind.video,
      movieParts: spot is RowFramesSpot
          ? MovieParts.picture
          : MovieParts.pictureAndSound,
    );

/// Whether the bake question has one answer: pictures that become a row's
/// cels ([ImportLayerSpot.makesNoRow]) are that row's own pixels (08-14 「셀에
/// 떨어뜨리면 항상 굽기」), and an
/// expanded PSD IS its pixels — 「one of them baked means all of them are」
/// (the user's rule). So is a numbered run whose span keeps two pictures
/// or more ([together]): a layer's reference names one file, and a run is
/// many — the cut folder those files come from always bakes.
bool importBakeLocked({
  required bool isPsd,
  required bool placing,
  required PsdPlaceMode psd,
  ImportLayerSpot? spot,
  bool together = false,
}) =>
    (spot?.makesNoRow ?? false) ||
    (isPsd && placing && psd == PsdPlaceMode.expand) ||
    (placing && together);

/// Whether the PSD question has one answer: a row's frames take the merged
/// picture — expanding makes layers, and a row takes frames.
bool importPsdLocked(ImportLayerSpot? spot) => spot is RowFramesSpot;

/// Whether the fit has one answer: a NEW cut is made at the file's own size,
/// so 1:1 is the only fit that means anything there (user 2026-09-11:
/// 「넣을곳이 새 컷이면 맞춤 1:1외의 항목이 불필요해보임. 그러니 1:1로
/// 고정시켜서 노출시키도록. 비활성화된상태로」) — and so is a new project's
/// cut ([ImportDestination.makesItsCut]). ⛔Not that of a row [inABundle]:
/// its cut is the bundle's, of a size the bundle has (`cutSizeOf`).
bool importFitLocked(
  ImportFileSettings settings, {
  required bool placing,
  bool inABundle = false,
}) => placing && !inABundle && settings.into.makesItsCut;

/// [settings] with every answer this file can actually give.
///
/// The window never has to remember which combinations are impossible: it
/// stores what the user pressed and asks here what that MEANS for this
/// file. A trimmed file set to Link comes back Keep, and the row says
/// Keep — the same answer the save would have reached anyway, arrived at
/// before the user is surprised by it. So does one that is not [lasting]
/// ([importModeAllowed]).
ImportFileSettings resolvedImportSettings(
  ImportFileSettings settings, {
  required MediaAssetKind? kind,
  required bool isPsd,
  required bool placing,
  required bool hasActiveCut,
  required bool lasting,
  ImportLayerSpot? spot,

  /// How many pictures the numbered run [settings]' file is part of holds
  /// (`PictureRunsAmong`) — null for a file in none.
  int? runLength,

  /// Whether the row stands in a bundle, whose cut it goes in.
  bool inABundle = false,
}) {
  final psd = importPsdLocked(spot) ? PsdPlaceMode.merge : settings.psd;
  final mode = importModeAllowed(
    mode: settings.mode,
    trimmed: settings.isTrimmed,
    lasting: lasting,
  )
      ? settings.mode
      // Carrying is never refused, so a refused pointer lands there.
      : ImportFileMode.keepInside;
  final movieParts = importMovieParts(
    settings.movieParts,
    spot,
    wholeFile: importTakesTheWholeFile(placing: placing, mode: mode),
  );
  // A bake is a PICTURE's answer: a movie that brings its sound alone
  // places none, so a bake pressed before 「소리만」 does not stand.
  final bake =
      importBakeAllowed(kind: kind, placing: placing) &&
      !importLandsAsSound(
        kind: kind,
        settings: settings.copyWith(movieParts: movieParts),
      ) &&
      (settings.bake ||
          importBakeLocked(
            isPsd: isPsd,
            placing: placing,
            psd: psd,
            spot: spot,
            together:
                runLength != null &&
                importRunSpan(settings, runLength).count > 1,
          ));
  // The destination the settings hold is ONE answer: the drop's, when it
  // answered the cut (a row it was let go on is in the active cut, whatever
  // was pressed before); a new cut when there is no cut to put a layer in
  // (유저 2026-09-12: 「액티브 컷이 없는 상태에서 캔버스 떨구면 새 컷
  // 고정」); else what the row was answered.
  final into =
      spot?.answeredDestination ??
      importDestinationGiven(settings.into, hasOpenCut: hasActiveCut);
  final fitLocked = importFitLocked(
    settings.copyWith(into: into),
    placing: placing,
    inABundle: inABundle,
  );
  final fit = fitLocked ? MediaFitMode.none : settings.fit;
  return settings.copyWith(
    mode: mode,
    bake: bake,
    into: into,
    fit: fit,
    psd: psd,
    movieParts: movieParts,
  );
}

/// The words the file table's cells show — the app's strings, so the window
/// speaks the language it is opened in.
String importModeLabel(ImportFileMode mode) => switch (mode) {
  ImportFileMode.reference => AppText.strings.imModeReference,
  ImportFileMode.keepInside => AppText.strings.imModeKeep,
};

/// ⛔ONE spelling of the fit, for the file table and the cut-folder column
/// alike. The column used to write its own ('Keep aspect') while the table
/// wrote 'Keep' — the very word the file column used for carrying.
///
/// 🗣️유저 2026-10-09 (F-282): 「맞춤은 1:1을 원본크기로 이름 바꾼다던가
/// 비율유지를 비율유지 늘림 이라던가 이름 정확하게 알기쉽게」 — 원본 크기 ·
/// 비율 유지 늘림 · 비율 무시 늘림. ↩️1:1 · 비율 유지 · 늘이기.
String importFitLabel(MediaFitMode fit) => switch (fit) {
  MediaFitMode.stretch => AppText.strings.imFitStretch,
  MediaFitMode.contain => AppText.strings.imFitContain,
  MediaFitMode.none => AppText.strings.imFitOriginal,
};

/// 「새 레이어」 · 「새 컷」 — the pair the user named (2026-09-11: 「넣을곳 뉴
/// 컷에 맞춰서 레이어도 뉴 레이어가 맞을듯」) — and 「새 프로젝트」, the
/// user's word for the third (I-156).
String importIntoLabel(ImportDestination into) => switch (into) {
  ImportDestination.activeCutLayer => AppText.strings.imIntoNewLayer,
  ImportDestination.newCut => AppText.strings.imIntoNewCut,
  ImportDestination.newProject => AppText.strings.imIntoNewProject,
};

String importPsdLabel(PsdPlaceMode mode) => switch (mode) {
  PsdPlaceMode.merge => AppText.strings.imPsdMerge,
  PsdPlaceMode.expand => AppText.strings.imPsdExpand,
};

String importOnOffLabel(bool on) =>
    on ? AppText.strings.commonOn : AppText.strings.commonOff;

/// The pictures of a run [runLength] long that [settings]' span keeps
/// ([ImportFileSettings.runIn] · [ImportFileSettings.runOut]) — the one
/// clamp every IN/OUT reads ([KeptSpan]).
KeptSpan importRunSpan(ImportFileSettings settings, int runLength) => KeptSpan(
  length: runLength,
  inFrame: settings.runIn,
  outFrame: settings.runOut,
);

/// The 「소리」 column's three answers: its 끔 and 켬 as they always read,
/// and the sound alone.
/// 🗣️유저 2026-10-09 (F-282, 시안 ③): 그림 + 소리 / 그림만 / 소리만 — the
/// answers said as what comes in. ↩️켬 / 끔 / 소리만, under a 「소리」 column
/// of its own.
String importMoviePartsLabel(MovieParts parts) => switch (parts) {
  MovieParts.picture => AppText.strings.imPictureOnly,
  MovieParts.pictureAndSound => AppText.strings.imPictureAndSound,
  MovieParts.sound => AppText.strings.imSoundOnly,
};
