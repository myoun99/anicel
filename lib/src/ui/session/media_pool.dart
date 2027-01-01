// The project's MEDIA POOL: which files this project names, what it knows
// about each one, and every verb that changes that list.
//
// Its own object since round 8 (G3, 2026-09-07). The ledgers beside the
// pool left in G1 — the content fingerprints
// (session/media_fingerprint_ledger.dart) and the OS grants
// (session/media_grant_ledger.dart) — and this is the surface that stayed
// on the host: the list itself, the import that registers a file, the
// relink that points an entry somewhere else, the sweep that says what is
// still on disk, and the promotion that makes the project carry the bytes.
//
// It is one object because those verbs are one conversation: every one of
// them either reads the pool or rewrites it, and three of them have to
// tell the fingerprints, the staged bytes and the conform cache in the
// same breath — which is exactly the coupling that made "the fingerprints
// follow" a comment instead of a call once already.

import 'dart:async' show StreamController, unawaited;

import 'package:flutter/foundation.dart';

import '../../controllers/timeline_controller.dart' show TimelineController;
import '../../core/first_unused.dart';
import '../../core/mapped_or_same.dart';
import '../../core/names_by_value.dart' show compareNamesByValue;
import '../../core/one_pass_at_a_time.dart';
import '../../models/audio_clip.dart';
import '../../models/cut_id.dart';
import '../../models/frame_id.dart';
import '../../models/layer.dart';
import '../../models/layer_id.dart';
import '../../models/layer_kind.dart';
import '../../models/media_asset.dart';
import '../../models/media_folder.dart';
import '../../models/timeline_coverage.dart';
import '../../models/timesheet_sheet_kind.dart';
import '../../models/track_id.dart';
import '../../services/commands/update_cut_sheet_kind_command.dart';
import '../../services/import/media_identity_reader.dart';
import '../../services/import/media_import_planner.dart'
    show importedMediaAsset;
import '../../services/media/media_asset_uses.dart';
import '../../services/media/media_preset_sync.dart';
import '../../services/media/sheet_photo_edits.dart';
import '../../services/media/media_byte_source.dart';
import '../../services/media/media_facts.dart';
import '../../services/media/project_media_sources.dart' show stillTheFileKept;
import '../../services/persistence/asked_of_the_disk.dart'
    show FileWeight, filesThere, filesWeighed, lastWrittenHere;
import '../../services/persistence/media_staging_store.dart';
import '../../services/project_lookup.dart'
    show mediaKindCanCarrySound, requireLayer, requireLayerAnywhere;
import '../audio/audio_conform_store.dart';
import 'media_fingerprint_ledger.dart';
import 'project_file.dart';
import 'session_roles.dart';
import 'what_a_copy_brings.dart' show MediaCrossing;

/// One kind of the pool's — its files, or its folders — seen at one level
/// of it, with those a drag [carried] (F-702 ④).
final class _AtLevel<T> {
  _AtLevel(this.items, {required this.carried, required this.inLevel});

  final List<T> items;
  final bool Function(T item) carried;
  final bool Function(T item) inLevel;

  /// How many of the level's own that stay stand before a gap: those before
  /// the one [at] answers for, and it too when the gap is [after] it and it
  /// stays; with none answering, none — or all of them, [last].
  int onesBefore(
    bool Function(T item) at, {
    required bool after,
    required bool last,
  }) {
    var before = 0;
    for (final item in items) {
      if (at(item)) {
        return before + (after && !carried(item) ? 1 : 0);
      }
      if (inLevel(item) && !carried(item)) {
        before += 1;
      }
    }
    return last ? before : 0;
  }

  /// [items] with the carried taken out and put back [moved] into the level,
  /// together in the order they stood, past [before] of the level's own
  /// that stay.
  List<T> placed(int before, T Function(T item) moved) {
    final going = [
      for (final item in items)
        if (carried(item)) moved(item),
    ];
    final staying = [
      for (final item in items)
        if (!carried(item)) item,
    ];
    final level = [
      for (var index = 0; index < staying.length; index += 1)
        if (inLevel(staying[index])) index,
    ];
    // Only a level's own order is shown, so the gap before all of them is
    // the front of the list.
    final place = before == 0 ? 0 : level[before - 1] + 1;
    return [...staying]..insertAll(place, going);
  }
}

/// The pool the media browser draws, and the verbs the browser, the import
/// window and the relink hunt call on it.
///
/// It OWNS the existence sweep's two answers ([missingMediaPaths] and
/// [mediaModifiedTimes]) — the only host fields the pool ever wrote, and
/// the reason the sweep came with it rather than staying behind.
class MediaPool {
  MediaPool({
    required ProjectAccess project,
    required ChangeSink changes,
    required ProjectFile file,
    required MediaStagingStore staging,
    required MediaCrossing crossing,
    required AudioConformStore conforms,
    required MediaFingerprintLedger fingerprints,
    required SheetPhotoEdits sheetPhotos,
    required void Function(void Function() edit) followTheBand,
    required StreamController<Set<String>> readAgain,
  }) : _project = project,
       _changes = changes,
       _file = file,
       _staging = staging,
       _crossing = crossing,
       _conforms = conforms,
       _fingerprints = fingerprints,
       _sheetPhotos = sheetPhotos,
       _followTheBand = followTheBand,
       _readAgain = readAgain;

  final ProjectAccess _project;
  final ChangeSink _changes;
  final ProjectFile _file;
  final MediaStagingStore _staging;
  final MediaCrossing _crossing;
  final AudioConformStore _conforms;
  final MediaFingerprintLedger _fingerprints;

  /// The photos the sheets keep of the pool's files (I-97): uses the project
  /// does not hold, and the pool's edits of them.
  final SheetPhotoEdits _sheetPhotos;

  /// Runs an edit that can push the blocks a band holds with the band
  /// following them (`RangeSelections.followTheBandThrough`, F-619-Q1).
  final void Function(void Function() edit) _followTheBand;

  /// The project's media pool, in pool order (the browser panel's list).
  List<MediaAsset> get mediaAssets =>
      _project.repository.requireProject().mediaAssets;

  /// Every use the project has of the [path] asset — the rows placed from
  /// it, the frames that carry it and the sheets' photos of it
  /// ([mediaAssetUsesOf]): what the pool row's in-use mark lists, and what
  /// removing the asset takes with it (F-118).
  Iterable<MediaAssetUse> mediaAssetUses(String path) => mediaAssetUsesOf(
    _project.repository.requireProject(),
    path,
    sheetPhotos: _sheetPhotos.pathsByCel,
  );

  /// Ticks when a sheet's ink is written — what [mediaAssetUses] answers
  /// off besides the project (I-97). A photo dropped on a sheet, or the
  /// undo of one, says nothing to the session: an undo that moves no row
  /// stays silent (`EditorSessionManager._stepHistory`).
  Listenable get sheetPhotoWrites => _sheetPhotos.writes;

  /// The paths each press reads from their files again ([readAgain]):
  /// every reader that keeps what it read of a file by its path and the
  /// carry the pool names there lets go of those paths' and reads them
  /// anew.
  ///
  /// 🗣️I-205 (유저 2026-12-09 「갱신버튼」): a file the pool points at has no
  /// carry, so the readers' own law — another carry is other bytes — never
  /// tells them its file is not what they read. One the pool carries is
  /// carried anew first ([carryAnew]); what was read of the carry before is
  /// let go of the same way.
  Stream<Set<String>> get readAgainPaths => _readAgain.stream;

  final StreamController<Set<String>> _readAgain;

  /// Tells every reader of [paths] to read them from their files again
  /// ([readAgainPaths]) — the pool's own columns too ([mediaFactsOf]), and
  /// whether its files are there and when they were written
  /// ([refreshMediaExistence]). ↩️A file put back and read again was drawn
  /// and played, and the pool said it was missing till the project was
  /// opened anew (검증/서피스 2026-12-23).
  void readAgain(Set<String> paths) {
    if (paths.isEmpty) {
      return;
    }
    paths.forEach(_forgetMediaFacts);
    _readAgain.add(paths);
    // Once its readers let go: a change heard before they have reads the
    // files by what they kept — a movie, by the one still open.
    unawaited(refreshMediaExistence());
    _changes.notifyChanged();
  }

  /// Adds [paths] to the pool (skipping known ones) without linking them
  /// anywhere — import-to-browse, one undo step.
  ///
  /// [carried] defaults to referencing, for the callers that are not an
  /// import and so have no answer to give: linking a file that was already
  /// on disk registers it as what it is, and only a picker the user
  /// answered can say the project should own the bytes.
  /// Registers [paths] in the pool. When [carried], the bytes are COPIED
  /// into the app container on the spot.
  ///
  /// 🚨★★★**That copy is what「품기」means now.** It used to be a promise
  /// kept only at SAVE time — the flag said the file travels with the
  /// project while the bytes were still the ones on disk, so editing or
  /// deleting the original before the first save changed or emptied what
  /// got saved. 유저 2026-08-30: 「품은 순간 데이터를 가지고있고 **불변**
  /// 이었으면좋겠어서」.
  ///
  /// ⚠️Async because that copy runs in an isolate now, and the pool must
  /// not record an asset before its bytes are secured. A caller that
  /// forgets to await gets the pre-carry behaviour back without a word.
  ///
  /// ⚠️SOUNDS: every caller registers one — a clip's file, a take, a
  /// .tvpp's sounds — and the entry says so, as the model's default always
  /// did. The pool's import of any kind is [importMediaFiles].
  ///
  /// [from]: the file [paths] were taken out of — a .clip's sounds — which
  /// they say they were copied from ([MediaAsset.sourcePath]), and whose
  /// date a carry of them records (🗣️F-589-Q1, [importedMediaAsset]): when
  /// a copy was taken out is not when the file is from.
  Future<void> addMediaAssets(
    List<String> paths, {
    bool carried = false,
    String? from,
  }) => _admit([
    for (final path in paths)
      importedMediaAsset(
        path: path,
        kind: MediaAssetKind.audio,
        sourcePath: from,
        identity: readMediaIdentity(path),
        carried: carried,
      ),
  ]);

  /// Records the [entries] the pool does not have yet — once the bytes of
  /// every one that is CARRIED are held.
  ///
  /// 🚨★★★**THE ONE WAY AN IMPORT ENTERS THE POOL.** [importMediaFiles] — the
  /// import window's pool and the viewer's register button — built its own
  /// entries and recorded them carried without holding a byte, from the day
  /// staging landed until 2026-09-24, while [addMediaAssets] beside it held
  /// them (card `a-registered-carry-holds-its-bytes`). Two ways in, and only
  /// one of them kept 「품은 순간 데이터를 가지고있고 불변」 (유저 08-30).
  ///
  /// [onCarrying] hears the holding as 0–1
  /// ([MediaStagingStore.stageCarriedBytes]), and only when there is some.
  Future<void> _admit(
    List<MediaAsset> entries, {
    void Function(double fraction)? onCarrying,
  }) async {
    final seen = {for (final asset in mediaAssets) asset.path};
    final fresh = [
      for (final entry in entries)
        if (seen.add(entry.path)) entry,
    ];
    final toHold = _carriesToHold(fresh);
    // ⚠️Waited for ONLY when there is something to hold. Nothing carried,
    // the entries are recorded in the same breath as the call — the order
    // an unawaited caller counts on: `AudioClips` registers the sound and
    // places its clip right after, and a wait here moved the registration
    // behind the clip, onto the undo the clip should have had
    // (`audio_import_test`).
    if (toHold.isNotEmpty) {
      await _staging.stageCarriedBytes(toHold, onProgress: onCarrying);
    }
    // Read after the wait: what landed meanwhile is kept, not written over.
    final pool = mediaAssets;
    final known = {for (final asset in pool) asset.path};
    final added = [
      for (final entry in fresh)
        if (known.add(entry.path)) entry,
    ];
    if (added.isEmpty) {
      return;
    }
    _project.cutCommandCoordinator.updateMediaAssets([
      ...pool,
      ...added,
    ], description: 'Import media');
    _changes.notifyChanged();
  }

  /// Holds the bytes of every CARRIED one among [arriving] that the pool
  /// does not have yet — the ones a landing will record, since a landing
  /// keeps the pool's own entry for a path it already has.
  ///
  /// 🚨★★★**EVERY DOOR THAT RECORDS AN ASSET ASKS THIS, BEFORE IT RECORDS**
  /// (the order is [MediaStagingStore.stageCarriedBytes]'s law). The pool's
  /// own verbs ([_admit]), the placement doors and the cut folder each
  /// spelled the question; the doors asked whether the project already
  /// held the PATH — which, after a removal, an earlier carry of that path
  /// answered yes to, so the new carry's bytes were never taken (card
  /// `recarry-after-remove-reads-the-old`). Each carry is its own now
  /// ([MediaAsset.carriedAs]), and one that arrives is new by definition.
  /// 🪦Before the doors asked this (2026-09-23), a placed file kept inside
  /// was read from where it lay at the first save — edited or deleted in
  /// between, the save carried that instead.
  ///
  /// A landing that fails after this leaves a staged copy no asset names:
  /// the orphan the run's room takes when the run ends, the same as any.
  ///
  /// ⚠️A file the pool already has is left alone: the landing keeps the
  /// pool's entry, whose bytes are the ones the user asked to keep, and the
  /// file on disk may have moved on since. 🪦So placing a carried file from
  /// the pool copied its original AGAIN once a save had absorbed the first
  /// copy — the edited original, when it had been edited.
  ///
  /// [onProgress] hears the holding as 0–1, as [_admit]'s does.
  Future<void> holdCarriedBytes(
    Iterable<MediaAsset> arriving, {
    void Function(double fraction)? onProgress,
  }) => _staging.stageCarriedBytes(
    _carriesToHold(arriving),
    onProgress: onProgress,
  );

  /// Where a medium's bytes are — the project's own copy first
  /// (`ProjectFile.holdMediaBytes`).
  Future<HeldMediaBytes> holdBytes(String path) => _file.holdMediaBytes(path);

  /// The entries [from] lists at [paths] recorded in this pool, as a cut
  /// split out into a project of its own brings its media ([MediaCrossing]):
  /// what [from] carries comes as this project's own carry, its bytes read
  /// where [from] keeps them, whatever became of the file it was imported
  /// from; what [from] points at, as the same file. What this pool lists
  /// already stays its own.
  ///
  /// 🗣️I-156-Q5 (유저 2026-11-04: 「품은 데이터를 옮겨 품는다 … 품은거는
  /// 항상 뭘하든 품은 데이터를 읽는것임」; 2026-12-29: 「참조된 파일을 새
  /// 프로젝트하면 같은파일 참조하게 독립적으로 만들면되니」).
  ///
  /// [onCarrying] hears the bytes as they come; [refused] is told of a
  /// carried one that did not, and why.
  Future<void> takeFrom(
    MediaPool from,
    Iterable<String> paths, {
    void Function(double fraction)? onCarrying,
    void Function(String poolPath, String why)? refused,
  }) async {
    final names = from._crossing.namesOf(
      media: paths.map(normalizedMediaPath),
    );
    final arrival = _crossing.arrivalOf(
      names,
      held: await _crossing.holdCarried(
        names,
        onProgress: onCarrying,
        refused: refused,
      ),
    );
    _crossing.land(arrival);
    _changes.notifyChanged();
  }

  /// What a company's [paper] needs to print in this project (🗣️I-197-Q1:
  /// 「쓰는 프로젝트에 사본」): the paper on its picture as the pool spells
  /// it, and the entry to record for that picture — CARRIED, its bytes held
  /// before it is recorded, as every door holds them ([holdCarriedBytes]) —
  /// or none where the pool lists the picture already: then the pool's
  /// bytes are the ones this project keeps, as a landing keeps its pool's
  /// entry. Null where the picture's file is gone and nothing was held.
  ///
  /// The picture is the file a paper of this device's library was fitted
  /// on (`SheetFormLibrary.paperOf`), so cuts on one paper share one copy.
  Future<({CompanySheet paper, MediaAsset? record})?> carryPaper(
    CompanySheet paper,
  ) async {
    final path = normalizedMediaPath(paper.form.picture);
    final carried = CompanySheet(paper.form.withPicture(path));
    if (mediaAssets.any((asset) => asset.path == path)) {
      return (paper: carried, record: null);
    }
    final record = importedMediaAsset(
      path: path,
      kind: MediaAssetKind.image,
      identity: readMediaIdentity(path),
      carried: true,
    ).copyWith(name: paper.form.name);
    final held = await _staging.stageCarriedBytes(_carriesToHold([record]));
    return held.isEmpty ? null : (paper: carried, record: record);
  }

  /// The carries among [arriving] whose bytes a landing needs held — the
  /// question [holdCarriedBytes] and [_admit] both ask.
  List<MediaCarry> _carriesToHold(Iterable<MediaAsset> arriving) {
    final known = {for (final asset in mediaAssets) asset.path};
    return [
      for (final asset in arriving)
        // The first of a path only — the one a landing records.
        if (known.add(asset.path))
          ?asset.carry,
    ];
  }

  /// Renames the [path] asset's display name; one undo step.
  void renameMediaAsset(String path, String name) => _editAsset(
    path,
    (asset) => asset.copyWith(name: name),
    description: 'Rename media',
  );

  /// [path]'s entry named [name] and placed by [preset] from now on — the
  /// 배치 프리셋 window's answer, one undo step. What is placed already
  /// stays as it was placed: a placement copies its preset and never
  /// follows it (asset-placement-presets, 「놓을 때 복사」).
  void editMediaPreset(
    String path, {
    required String name,
    required MediaPreset preset,
  }) => _editAsset(
    path,
    (asset) => asset.copyWith(name: name, preset: preset),
    description: 'Edit placement preset',
  );

  /// The [path] entry as [edit] makes it; one undo step — a file's
  /// [_editFolder].
  void _editAsset(
    String path,
    MediaAsset Function(MediaAsset asset) edit, {
    required String description,
  }) {
    _project.cutCommandCoordinator.updateMediaAssets(
      mappedOrSame(
        mediaAssets,
        (asset) => asset.path == path ? edit(asset) : asset,
      ),
      description: description,
    );
    _changes.notifyChanged();
  }

  /// The pool's folders, in the order it lists them (I-221).
  List<MediaFolder> get mediaFolders =>
      _project.repository.requireProject().mediaFolders;

  /// A new folder of the pool, at once — 🗣️I-221 (유저 2026-12-12):
  /// 「폴더아이콘 버튼 둬서 누르면 폴더생김」 · 「미디어풀 빈 공간이나 항목
  /// 클릭해도 폴더 생성 존재하게」. Named as a layer folder is born
  /// ([firstFreeFolderName]); one undo step. Its id, for the caller that
  /// stands on it.
  ///
  /// [holdingFile] or [holdingFolder] is the line the press that made it
  /// was on: as F-563's layer folder holds the rows selected (「선택한
  /// 레이어들 폴더안에」), the folder is born where that line stood and
  /// takes it in — the pool's press menu lists only what acts on the line
  /// pressed (its Q1). [withFiles] and [withFolders] are what was picked
  /// with it, which go in too; a folder the new one is born inside stays
  /// where it is. Holding none, it is born [into] where the pool
  /// stands — the folder the big pictures are inside (I-221-Q1), or the top
  /// of the pool for none.
  MediaFolderId addMediaFolder({
    String? holdingFile,
    MediaFolderId? holdingFolder,
    Set<String> withFiles = const {},
    Set<MediaFolderId> withFolders = const {},
    MediaFolderId? into,
  }) {
    final folders = mediaFolders;
    final taken = {for (final folder in folders) folder.id.value};
    final id = MediaFolderId(
      'media-folder-'
      '${firstUnusedIndex((n) => taken.contains('media-folder-$n'))}',
    );
    final file = holdingFile == null
        ? null
        : _project.repository.requireProject().mediaAssetByPath(holdingFile);
    final folder = folders.byId(holdingFolder);
    final where = switch ((file, folder)) {
      (final held?, _) => held.folderId,
      (_, final held?) => held.folderId,
      _ => into,
    };
    _project.cutCommandCoordinator.updateMediaAssets(
      [
        for (final asset in mediaAssets)
          if (identical(asset, file) || withFiles.contains(asset.path))
            asset.copyWith(folderId: id)
          else
            asset,
      ],
      folders: [
        for (final each in folders)
          if (identical(each, folder) ||
              withFolders.contains(each.id) &&
                  !folders.holds(each.id, folders.standing(where)))
            each.copyWith(folderId: id)
          else
            each,
        MediaFolder(
          id: id,
          name: firstFreeFolderName([for (final f in folders) f.name]),
          folderId: folders.standing(where),
        ),
      ],
      description: 'Add folder',
    );
    _changes.notifyChanged();
    return id;
  }

  /// Renames the [id] folder; one undo step.
  void renameMediaFolder(MediaFolderId id, String name) => _editFolder(
    id,
    (folder) => folder.copyWith(name: name),
    description: 'Rename folder',
  );

  /// Folds the [id] folder shut, or opens it — undoable, as a layer
  /// folder's fold is (유저 2026-08-29: 「접기도 마찬가지야. 폴더든
  /// 어태치든」).
  void toggleMediaFolderCollapsed(MediaFolderId id) => _editFolder(
    id,
    (folder) => folder.copyWith(collapsed: !folder.collapsed),
    description: 'Fold folder',
  );

  /// The [id] folder as [edit] makes it; one undo step.
  void _editFolder(
    MediaFolderId id,
    MediaFolder Function(MediaFolder folder) edit, {
    required String description,
  }) {
    _project.cutCommandCoordinator.updateMediaAssets(
      mediaAssets,
      folders: mappedOrSame(
        mediaFolders,
        (folder) => folder.id == id ? edit(folder) : folder,
      ),
      description: description,
    );
    _changes.notifyChanged();
  }

  /// Puts the files at [paths] and the [folders] in [into] — null for the
  /// top of the pool — as one undo step: what a drag of them let go on a
  /// folder does, as a layer row let go on a layer folder goes in it.
  ///
  /// A folder is never put in itself or in a folder it holds — a chain
  /// that loops is a folder no line can show — so such a folder stays
  /// where it was, and the rest still go.
  void moveIntoMediaFolder({
    Set<String> paths = const {},
    Set<MediaFolderId> folders = const {},
    required MediaFolderId? into,
  }) {
    final all = mediaFolders;
    final target = all.standing(into);
    _project.cutCommandCoordinator.updateMediaAssets(
      [
        for (final asset in mediaAssets)
          if (paths.contains(asset.path))
            asset.copyWith(folderId: target)
          else
            asset,
      ],
      folders: [
        for (final folder in all)
          // [MediaFolderQueries.holds] counts the folder itself.
          if (folders.contains(folder.id) && !all.holds(folder.id, target))
            folder.copyWith(folderId: target)
          else
            folder,
      ],
      description: 'Move into folder',
    );
    _changes.notifyChanged();
  }

  /// Puts the files at [paths] and the [folders] in the [gap] a drag of them
  /// was let go on — the one a line's edge shows — as one undo step, as a
  /// layer row let go between two goes there (🗣️F-702 ④ 「레이어처럼 똑같은
  /// 법으로 파일끼리 위치이동」).
  ///
  /// 🗣️F-702-Q6 (유저 2026-12-13, 「각자 제 종류가 설 수 있는 가장 가까운
  /// 자리로」): a level's folders stand over its files (I-221), so each kind
  /// goes to the nearest place its kind may stand — files let go beside a
  /// folder first among the level's files, folders let go beside a file last
  /// among its folders. A folder is never put in itself or in a folder it
  /// holds; such a folder stays where it was, and the rest still go.
  void moveMediaBeside({
    Set<String> paths = const {},
    Set<MediaFolderId> folders = const {},
    required MediaPoolGap gap,
  }) {
    final all = mediaFolders;
    final target = all.standing(gap.into);
    final files = _AtLevel(
      mediaAssets,
      carried: (asset) => paths.contains(asset.path),
      inLevel: (asset) => all.standing(asset.folderId) == target,
    );
    final kept = _AtLevel(
      all,
      // [MediaFolderQueries.holds] counts the folder itself.
      carried: (folder) =>
          folders.contains(folder.id) && !all.holds(folder.id, target),
      inLevel: (folder) => all.standing(folder.folderId) == target,
    );
    _project.cutCommandCoordinator.updateMediaAssets(
      files.placed(
        files.onesBefore(
          (asset) => asset.path == gap.besideFile,
          after: gap.after,
          last: false,
        ),
        (asset) => asset.copyWith(folderId: target),
      ),
      folders: kept.placed(
        kept.onesBefore(
          (folder) => folder.id == gap.besideFolder,
          after: gap.after,
          last: gap.besideFile != null,
        ),
        (folder) => folder.copyWith(folderId: target),
      ),
      description: 'Move in the pool',
    );
    _changes.notifyChanged();
  }

  /// Puts the pool's files and folders in the order of their names, read as
  /// a person reads them ([compareNamesByValue]) — as one undo step.
  ///
  /// 🗣️F-702-Q1 (유저 2026-12-12, 「이름순 · 안 골랐으면 폴더 안까지 전부 ·
  /// 골랐으면 고른 것만 · 선택은 남김」): with none given, every file and
  /// folder at every level; given [paths] and [folders], those alone, each
  /// level's in the places that level's took — the rest stay where they
  /// are. A file's name first, its path where two names are alike.
  void sortMediaByName({
    Set<String> paths = const {},
    Set<MediaFolderId> folders = const {},
  }) {
    final everything = paths.isEmpty && folders.isEmpty;
    final all = mediaFolders;
    final assets = mediaAssets;
    final sortedAssets = _inTheirPlaces(
      assets,
      chosen: (asset) => everything || paths.contains(asset.path),
      levelOf: (asset) => all.standing(asset.folderId),
      compare: (a, b) {
        final byName = compareNamesByValue(a.name, b.name);
        return byName != 0 ? byName : a.path.compareTo(b.path);
      },
    );
    final sortedFolders = _inTheirPlaces(
      all,
      chosen: (folder) => everything || folders.contains(folder.id),
      levelOf: (folder) => all.standing(folder.folderId),
      compare: (a, b) {
        final byName = compareNamesByValue(a.name, b.name);
        return byName != 0 ? byName : a.id.value.compareTo(b.id.value);
      },
    );
    // A sort that moves nothing is no step: the coordinator keeps none.
    _project.cutCommandCoordinator.updateMediaAssets(
      sortedAssets,
      folders: sortedFolders,
      description: 'Sort by name',
    );
    _changes.notifyChanged();
  }

  /// [items] with those [chosen] put in order by [compare], level by level
  /// ([levelOf]), in the places that level's chosen took; the rest where
  /// they were.
  static List<T> _inTheirPlaces<T>(
    List<T> items, {
    required bool Function(T item) chosen,
    required Object? Function(T item) levelOf,
    required Comparator<T> compare,
  }) {
    final places = <Object?, List<int>>{};
    for (var index = 0; index < items.length; index += 1) {
      if (chosen(items[index])) {
        (places[levelOf(items[index])] ??= []).add(index);
      }
    }
    final sorted = [...items];
    for (final level in places.values) {
      final inOrder = [for (final index in level) items[index]]..sort(compare);
      for (var place = 0; place < level.length; place += 1) {
        sorted[level[place]] = inOrder[place];
      }
    }
    return sorted;
  }

  /// Whether the [folder] folder is [into] or holds it, at any depth —
  /// where [moveIntoMediaFolder] leaves that folder where it was, which the
  /// panel says before the drop.
  bool mediaFolderHolds(MediaFolderId folder, MediaFolderId? into) =>
      mediaFolders.holds(folder, into);

  /// The files of the [id] folder, and of every folder in it — what
  /// deleting it takes ([removeMedia]), and what the panel asks
  /// about first when any of them is in use.
  List<MediaAsset> mediaAssetsInFolder(MediaFolderId id) {
    final folders = mediaFolders;
    return [
      for (final asset in mediaAssets)
        if (folders.holds(id, asset.folderId)) asset,
    ];
  }

  /// Takes the files at [paths] out of the pool, each with every use of it
  /// ([removeMediaAsset]), and the [folders] with every folder in them and
  /// every file in those — ONE undo step. The layer folder's delete takes
  /// every row it holds (「Deletes [folder] and every row it holds」) and the
  /// brush group's every preset; the pool's is the same law, and the panel
  /// asks first when anything uses a file that goes.
  void removeMedia({
    Set<String> paths = const {},
    Set<MediaFolderId> folders = const {},
  }) {
    final all = mediaFolders;
    bool goes(MediaFolderId? standing) =>
        folders.any((id) => all.holds(id, standing));
    final files = [
      for (final asset in mediaAssets)
        if (paths.contains(asset.path) || goes(asset.folderId)) asset.path,
    ];
    final kept = [
      for (final folder in all)
        // [MediaFolderQueries.holds] counts the folder itself.
        if (!goes(folder.id)) folder,
    ];
    final takesFolders = kept.length != all.length;
    if (files.isEmpty && !takesFolders) {
      return;
    }
    final description = takesFolders ? 'Delete folder' : 'Remove media';
    _project.historyManager.runAsOneStep(description, () {
      files.forEach(removeMediaAsset);
      if (takesFolders) {
        _project.cutCommandCoordinator.updateMediaAssets(
          mediaAssets,
          folders: kept,
          description: description,
        );
      }
    });
    _changes.notifyChanged();
  }

  /// Removes the [path] asset from the pool, and every use of it with it
  /// ([mediaAssetUses]) — ONE undo step. False when the pool holds no such
  /// asset.
  ///
  /// 🚨★★★유저 2026-09-12 (F-118): 「풀에서 그냥 제거버튼 누르면 사용중인데
  /// 제거하겠습니까? 배치한 레이어/프레임이 삭제됩니다. 라고 표시해서
  /// 강제삭제할수있게」. This REFUSED while anything used the asset, and the
  /// refusal only said to take it off the timeline first — with no way to
  /// see where. The question is the pool panel's to ask; this is what a yes
  /// does.
  ///
  /// ⛔**It does NOT retire the staged copy, and that is deliberate.** This
  /// is UNDOABLE — the description above makes an undo entry — so throwing
  /// the bytes away here would mean an undo brings the asset back empty
  /// whenever the original file is also gone, which is precisely the case
  /// 품기 exists for. The RUN'S ROOM owns them instead
  /// ([SessionScratch]): they go when this run ends normally, which is
  /// after every undo that could have wanted them. Waiting costs a file in
  /// the container until then, and not waiting costs the picture.
  bool removeMediaAsset(String path) {
    final next = mediaAssets.where((asset) => asset.path != path).toList();
    if (next.length == mediaAssets.length) {
      return false;
    }
    final uses = mediaAssetUses(path).toList();
    _project.historyManager.runAsOneStep('Remove media', () {
      _removeUses(path, uses);
      _letGoOfWorkPictures(uses);
      _letGoOfCutPapers(uses);
      // A sheet's photo of it, off the ink that carries it (I-97).
      _sheetPhotos.takeOff(
        path,
        {for (final use in uses.whereType<SheetPhotoMediaUse>()) use.key},
        _project.historyManager,
      );
      _project.cutCommandCoordinator.updateMediaAssets(
        next,
        description: 'Remove media',
      );
    });
    if (uses.isNotEmpty) {
      // A row the stack no longer holds may be the one in hand.
      _changes.refreshAfterCutCommand();
    }
    _changes.notifyChanged();
    return true;
  }

  /// Takes [uses] of [path] out of the project through the verbs a person
  /// uses on each kind: a row is deleted, the blocks that show a frame are
  /// deleted — which takes the frame and its sound with it (REC1-A) — and a
  /// link on a frame no block shows is cut.
  void _removeUses(String path, List<MediaAssetUse> uses) {
    // A row already gone went with the base it rode: a base's delete takes
    // its attach rows along.
    for (final row in uses.whereType<RowMediaUse>()) {
      final cut = _project.cutById(row.cutId);
      if (cut == null || !cut.layers.any((layer) => layer.id == row.layerId)) {
        continue;
      }
      _project.cutCommandCoordinator.deleteLayer(
        cutId: row.cutId,
        layerId: row.layerId,
      );
    }
    // Blocks through the TIMELINE's own delete, through the lens a person's
    // own delete would use ([_lensOf]).
    final project = _project.repository.requireProject();
    final blocks = <(TrackId, CutId?), Map<LayerId, List<int>>>{};
    for (final use in uses.whereType<FrameMediaUse>()) {
      final byLayer = blocks[(use.trackId, _lensOf(use))] ??= {};
      (byLayer[use.layerId] ??= []).addAll([
        for (final exposure
            in requireLayerAnywhere(project, use.layerId).timeline.entries)
          if (exposure.value.frameId == use.frameId) exposure.key,
      ]);
    }
    for (final MapEntry(key: (trackId, lens), value: byLayer)
        in blocks.entries) {
      _timelineThrough(trackId, lens).deleteBlocksForLayers(byLayer);
    }
    // What no block took along: a link on a frame no block shows.
    for (final use in mediaAssetUses(path).whereType<FrameMediaUse>()) {
      final layer = requireLayerAnywhere(
        _project.repository.requireProject(),
        use.layerId,
      );
      _project.cutCommandCoordinator.updateLayerAudioClips(
        cutId: use.cutId,
        layerId: use.layerId,
        audioClips: [
          for (final clip in layer.audioClips)
            if (clip.filePath != path) clip,
        ],
        description: 'Remove media',
      );
    }
  }

  /// The cut a person's own edit of [use]'s row goes through: a row of a
  /// cut through its cut, a row of a track through the cut in hand when
  /// that cut is on the track — the lens the session's timeline gives it, so
  /// a hold on a neighbouring block is re-derived over the same cut either
  /// way.
  CutId? _lensOf(FrameMediaUse use) {
    if (use.cutId case final cutId?) {
      return cutId;
    }
    final activeCutId = _project.activeCutId;
    final onTheTrack =
        activeCutId != null &&
        _project.trackOwningCut(activeCutId)?.id == use.trackId;
    return onTheTrack ? activeCutId : null;
  }

  /// The timeline's own verbs over [trackId]'s rows, through [lens]
  /// ([_lensOf]).
  TimelineController _timelineThrough(TrackId trackId, CutId? lens) =>
      TimelineController(
        repository: _project.repository,
        historyManager: _project.historyManager,
        cutId: lens,
        trackSeLayers: () => _project.trackById(trackId)?.seLayers ?? const [],
      );

  /// Sets [fields] of each of [places] of the file at [path] to what its
  /// preset places there ([MediaSyncPlace.placed]) — ONE undo step, through
  /// the verbs a person uses on each: the SE window's words and name tag, a
  /// sound clip's slide and a movie row's offset into its file, the comma
  /// edge that lengthens or shortens a block, ripple and all, a placed
  /// picture's size and the layer kind switch. A field the preset cannot
  /// count yet stays as it is.
  ///
  /// 🗣️유저 2026-11-17 (card 「파일마다 배치 기본값」-Q5): the sync window
  /// picks the fields and the places, and 「모두 적용」 takes every place that
  /// parts from the preset.
  void syncPlaces(
    String path, {
    required Set<MediaSyncField> fields,
    required Iterable<MediaSyncPlace> places,
  }) {
    final chosen = places.toList();
    if (chosen.isEmpty || fields.isEmpty) {
      return;
    }
    final file = normalizedMediaPath(path);
    // A block a sync lengthens pushes the ones glued after it.
    _followTheBand(() {
      _project.historyManager.runAsOneStep('Sync to placement preset', () {
        for (final place in chosen) {
          switch (place.use) {
            case final FrameMediaUse use:
              _syncSoundPlace(file, use, place.placed, fields);
            case final RowMediaUse use:
              _syncPictureRow(use, place, fields);
            default:
            // No other use is a place a sync sets (`syncPlacesOf`).
          }
        }
      });
      _changes.refreshAfterCutCommand();
    });
    _changes.notifyChanged();
  }

  void _syncSoundPlace(
    String file,
    FrameMediaUse use,
    MediaSyncPreset placed,
    Set<MediaSyncField> fields,
  ) {
    final timeline = _timelineThrough(use.trackId, _lensOf(use));
    Layer row() =>
        requireLayerAnywhere(_project.repository.requireProject(), use.layerId);
    _syncSoundBlockWords(timeline, use, placed, fields);
    if (placed.start case final start?
        when fields.contains(MediaSyncField.start)) {
      final clips = row().audioClips;
      final slid = [
        for (final clip in clips)
          if (clip.frameId == use.frameId && clip.filePath == file)
            clip.copyWith(offsetFrames: start)
          else
            clip,
      ];
      if (!listEquals(slid, clips)) {
        _project.cutCommandCoordinator.updateLayerAudioClips(
          cutId: use.cutId,
          layerId: use.layerId,
          audioClips: slid,
          description: 'Sync to placement preset',
        );
      }
    }
    if (placed.length case final length?
        when fields.contains(MediaSyncField.length)) {
      _lengthenBlocks(timeline, row, [
        for (final MapEntry(key: at) in blocksShowing(row(), use.frameId)) at,
      ], length);
    }
  }

  /// A row showing the file ([RowMediaUse]): a movie's start in its file
  /// and the picture's placed size, in one write of its reference
  /// ([resizedTo]); a movie's blocks' length; the row's kind, through
  /// the command the layer menu's conte switch writes with (Q8
  /// same-switch); and its name, through the layer's own rename
  /// (F-705-Q1).
  void _syncPictureRow(
    RowMediaUse use,
    MediaSyncPlace place,
    Set<MediaSyncField> fields,
  ) {
    final placed = place.placed;
    Layer row() => requireLayer(
      _project.repository.requireProject(),
      cutId: use.cutId,
      layerId: use.layerId,
    );
    final start = place.starts != null && fields.contains(MediaSyncField.start)
        ? placed.start
        : null;
    final size = fields.contains(MediaSyncField.fit)
        ? place.size?.placed
        : null;
    _project.cutCommandCoordinator.updateLayerReference(
      layerId: use.layerId,
      change: (reference) {
        final started = reference.copyWith(frameOffset: start);
        return size == null ? started : resizedTo(started, size);
      },
      description: 'Sync to placement preset',
    );
    if (placed.length case final length?
        when place.lengths != null && fields.contains(MediaSyncField.length)) {
      _lengthenBlocks(
        _timelineThrough(_project.trackOwningCut(use.cutId)!.id, use.cutId),
        row,
        [for (final MapEntry(key: at) in heldBlocksOf(row())) at],
        length,
      );
    }
    if (place.kind != null &&
        fields.contains(MediaSyncField.kind) &&
        place.canSetAt(fields)) {
      _project.cutCommandCoordinator.updateLayerKind(
        cutId: use.cutId,
        layerId: use.layerId,
        kind: placed.kind,
      );
    }
    if (place.partsFrom(fields).contains(MediaSyncField.layerName)) {
      _project.cutCommandCoordinator.renameLayer(
        cutId: use.cutId,
        layerId: use.layerId,
        name: placed.layerName,
      );
    }
  }

  /// The blocks of [row] starting at [starts] made [length] long through
  /// the comma edge a person drags — the end, rippling what follows. Right
  /// to left: a block lengthened pushes those after it, never one before,
  /// so each start read here still holds when it is shifted.
  void _lengthenBlocks(
    TimelineController timeline,
    Layer Function() row,
    List<int> starts,
    int length,
  ) {
    for (final at in starts..sort((a, b) => b.compareTo(a))) {
      timeline.shiftExposureEdge(
        layerId: row().id,
        blockStartIndex: at,
        edge: TimelineBlockEdge.end,
        delta: length - row().timeline[at]!.length!,
      );
    }
  }

  /// [use]'s block's name tag and words as [placed] names them, where
  /// [fields] ask for either — the SE window's own commit, the rest of its
  /// fields kept.
  void _syncSoundBlockWords(
    TimelineController timeline,
    FrameMediaUse use,
    MediaSyncPreset placed,
    Set<MediaSyncField> fields,
  ) {
    final frame = requireLayerAnywhere(
      _project.repository.requireProject(),
      use.layerId,
    ).frameById(use.frameId)!;
    final words = fields.contains(MediaSyncField.words)
        ? placed.words
        : frame.name;
    final nameTag = fields.contains(MediaSyncField.nameTag)
        ? placed.nameTag
        : frame.seName;
    if (words == frame.name && nameTag == frame.seName) {
      return;
    }
    timeline.renameFrameForLayer(
      layerId: use.layerId,
      frameId: use.frameId,
      name: words,
      allowDuplicateName: true,
      seEntry: (
        seName: nameTag,
        seTypes: frame.seTypes,
        spacing: frame.seSpacing,
        reading: frame.seReading,
      ),
    );
  }

  /// The pictures of the work among [uses], let go as the window's 「없음」
  /// lets them go.
  void _letGoOfWorkPictures(List<MediaAssetUse> uses) {
    final pictures = uses.whereType<WorkPictureMediaUse>().toList();
    if (pictures.isEmpty) {
      return;
    }
    var info = _project.repository.requireProject().timesheetInfo;
    for (final use in pictures) {
      info = use.picture.withPath(info, null);
    }
    _project.cutCommandCoordinator.setTimesheetInfo(info);
  }

  /// The cuts among [uses] that print on a company's paper drawn from the
  /// file, back on the paper a cut prints on where none was picked — the
  /// six-second sheet, as the work's pictures go to 「없음」.
  void _letGoOfCutPapers(List<MediaAssetUse> uses) {
    final cuts = [for (final use in uses.whereType<CutPaperMediaUse>()) use];
    if (cuts.isEmpty) {
      return;
    }
    _project.historyManager.execute(
      UpdateCutSheetKindCommand(
        repository: _project.repository,
        cutIds: [...{for (final use in cuts) use.cutId}],
        kind: TimesheetSheetKind.sixSeconds,
      ),
    );
  }

  /// Points the [oldPath] asset at [newPath] — the pool entry AND every
  /// reference to it (`projectWithMediaMoved`), one undo step
  /// (Resolve-style relink for moved files). Waveforms re-extract from the
  /// new file.
  ///
  /// ⚠️Async because the re-stage below runs in an isolate — see
  /// [MediaStagingStore.stageCarriedBytes].
  Future<void> relinkMediaAsset(String pickedOld, String picked) async {
    // In the pool's one spelling: the pool, the conforms and the
    // fingerprints are all keyed by it ([normalizedMediaPath]).
    final oldPath = normalizedMediaPath(pickedOld);
    final newPath = normalizedMediaPath(picked);
    // 🚨★★★**A CARRIED ASSET RELINKED BY HAND IS A NEW CARRY; THE BATCH
    // ONE KEEPS ITS OWN. THE DIFFERENCE IS WHAT EACH CALLER KNOWS.**
    //
    // Here the user picked a file by hand and said「this asset is THAT
    // one」. Nothing checked that it holds the same content, so its bytes
    // are taken now, under a name of their own
    // ([RelinkMediaAssetCommand.carriedAs]) — and staged BEFORE the pool
    // records it, like every carry ([MediaStagingStore.stageCarriedBytes]).
    // The batch relink below verified identity before proposing anything,
    // so there the bytes ARE the same and the carry goes with the asset.
    //
    // ⛔The old carry's copy stays where it is. The relink is one undo step
    // away from being taken back, and its bytes are what the undo reads.
    // 🪦It was retired here — even when the relink was then refused — and
    // an undo found only the original, or nothing (audit 09-25).
    //
    // ⛔「Is it carried」 is the asset's own answer, not a hand-rolled
    // `any(... && asset.carried)`: a second spelling of it is how the kind
    // ceiling came to be enforced in two places and disagree with itself.
    final project = _project.repository.requireProject();
    final carry = project.mediaAssetByPath(oldPath)?.carried == true
        ? (poolPath: newPath, token: mintMediaCarry(newPath))
        : null;
    if (carry != null) {
      await _staging.stageCarriedBytes([carry]);
    }
    _conforms.invalidate(newPath);
    final made = _relinkedWithTheSheets(
      () =>
          _project.cutCommandCoordinator.relinkMediaAsset(
            oldPath: oldPath,
            newPath: newPath,
            carriedAs: carry == null
                ? null
                : (token: carry.token, modified: readMediaModified(newPath)),
          )
          ? {oldPath: newPath}
          : const {},
    );
    if (made.isEmpty) {
      // Refused (the path is taken, the asset is gone): nothing moved, so
      // the facts stay where they were and the new copy has no carry.
      if (carry != null) {
        _staging.retire(carry);
      }
      return;
    }
    _fingerprints.moveMediaFingerprints(made);
    unawaited(refreshMediaExistence());
    _changes.notifyChanged();
  }

  /// RELINK-2: the batch form — the media pool's "find them all under
  /// this folder" pass, in one undo step.
  ///
  /// Conforms are invalidated for every destination for the same reason the
  /// single form does it: the file behind the path changed, so a conform
  /// fingerprinted against the old one is stale even though the pool entry
  /// now looks correct.
  void relinkMediaAssets(Map<String, String> picked) {
    final moves = {
      for (final move in picked.entries)
        normalizedMediaPath(move.key): normalizedMediaPath(move.value),
    };
    if (moves.isEmpty) {
      return;
    }
    for (final newPath in moves.values) {
      _conforms.invalidate(newPath);
    }
    // The carries' names go along untouched — the matcher accepts a
    // candidate only when its identity matches the one recorded for the
    // missing asset, so the bytes are the same bytes, under the name they
    // already have ([mintMediaCarry]) — with the date of the file they are
    // read from now ([stillTheFileKept]). The by-hand relink above cannot
    // say that, and carries anew.
    final carriedAs = {
      for (final asset in mediaAssets)
        if ((asset.carriedAs, moves[asset.path]) case (
          final carried?,
          final newPath?,
        ))
          asset.path: (
            token: carried.token,
            modified: readMediaModified(newPath),
          ),
    };
    final made = _relinkedWithTheSheets(
      () => _project.cutCommandCoordinator.relinkMediaAssets(
        moves,
        carriedAs: carriedAs,
      ),
    );
    // 🚨 The fingerprints follow, or the next save erases the very facts
    // this relink was decided by — the store is keyed by path and the save
    // keeps only keys the pool still holds. Left out, the feature works
    // exactly once per asset and only on the machine that imported it.
    // ⛔Only the moves the pool took: a refused one moved nothing, and its
    // destination may be another asset's, whose facts these would replace.
    _fingerprints.moveMediaFingerprints(made);
    unawaited(refreshMediaExistence());
    _changes.notifyChanged();
  }

  /// [relink] — the project's references moved, answering the moves it
  /// made — with the sheets' photos following those moves (I-97), all ONE
  /// undo step: a photo lives in its ink's picture, which the project's walk
  /// (`projectWithMediaMoved`) never reaches.
  Map<String, String> _relinkedWithTheSheets(
    Map<String, String> Function() relink,
  ) {
    var made = const <String, String>{};
    _project.historyManager.runAsOneStep('Relink media', () {
      made = relink();
      _sheetPhotos.follow(made, _project.historyManager);
    });
    return made;
  }

  /// RELINK-2: pool paths that were not on disk as of the last refresh.
  ///
  /// CACHED rather than probed per row. The media pool used to call
  /// `File.existsSync()` while building every row, and the loss banner
  /// would have multiplied that — a banner has to count the WHOLE pool, so
  /// one repaint became one disk hit per asset.
  ///
  /// Nothing polls. This is refreshed when the project opens, after
  /// anything that moves files, when the user asks, and when the pool is
  /// another list ([sweepWhereThePoolMoved]) — the moments where the
  /// answer can actually have changed.
  Set<String> get missingMediaPaths => _missingMediaPaths;
  Set<String> _missingMediaPaths = const <String>{};

  /// Whether [path]'s file was there to be read again when the pool's files
  /// were last looked for — the original a carry was taken from, for a file
  /// the pool carries. What opens to offer it has them looked for anew
  /// ([refreshMediaExistence]): a file put back while the app stood lights
  /// it then.
  ///
  /// ↩️Each asked the disk itself as it was built, on the thread that
  /// draws: 21 s, each time, on a file of a machine that is off — 🔬Windows
  /// has forgotten within 30 s that it does not answer (2026-12-27).
  bool readsAgain(String path) =>
      _onDisk.contains(path) && !_isWrittenByTheApp(path);

  /// Whether [path] names a file the app wrote in its own room — a piece cut
  /// from a file ([TrimmedPieces]), a voice's take: there only till the
  /// project holds its bytes, and no original to read again. A look between
  /// its writing and its going found one (the real app, 2026-12-27).
  bool _isWrittenByTheApp(String path) => path.startsWith(
    '${normalizedMediaPath(_staging.directoryPath)}/',
  );

  /// The pool's paths the last sweep found a file at.
  Set<String> _onDisk = const <String>{};

  /// Test seam for the existence probe. Widget tests must not depend on
  /// what happens to exist on the machine running them.
  @visibleForTesting
  bool Function(String path)? debugMediaFileExists;

  /// When each pool file the project points at was last written, for the
  /// browser's rows — a carried one shows its carry's date
  /// ([MediaCarriedAs]).
  ///
  /// Filled by the same sweep that answers "is it still there", because
  /// the sweep is already touching every file: a row that asked the disk
  /// for its own date would turn one repaint into one stat per asset, and
  /// a panel repaints for reasons that have nothing to do with the file
  /// system (the same argument that moved the existence probe here).
  Map<String, DateTime> get mediaModifiedTimes => _mediaModifiedTimes;
  Map<String, DateTime> _mediaModifiedTimes = const <String, DateTime>{};

  /// What the pool's columns say of each file beyond what its entry keeps —
  /// its picture's size, its sound's rate and channels
  /// (🗣️asset-placement-presets Q4, 유저 2026-11-17: 「프리미어처럼」): read
  /// the first time a line asks, one file after another, and kept for the
  /// session. Null while it is not read.
  ///
  /// The import window's resolution column asks the same of a file it lists
  /// ([readMediaFacts], F-375) — the reading is one, the keeping is each
  /// list's own.
  ///
  /// ⛔Never at registration: a file comes in by many doors, and a fact one
  /// of them forgot to read would be a column some files say and others do
  /// not. Asked by the list, it is asked of every file the list shows.
  MediaPoolFacts? mediaFactsOf(String path) {
    final read = _mediaFacts[path];
    if (read == null && _mediaFactsAsked.add(path)) {
      _mediaFactReads = _mediaFactReads.then((_) => _readMediaFacts(path));
    }
    return read;
  }

  final Map<String, MediaPoolFacts> _mediaFacts = {};
  final Set<String> _mediaFactsAsked = {};
  Future<void> _mediaFactReads = Future<void>.value();

  /// Heard each time a file's facts come in ([mediaFactsOf]) — the pool's
  /// list redraws on it, not the whole session.
  Listenable get mediaFactsRead => _mediaFactsRead;
  final ValueNotifier<int> _mediaFactsRead = ValueNotifier<int>(0);

  Future<void> _readMediaFacts(String path) async {
    final kind = _kindInThePool(path);
    if (kind == null) {
      // Gone before its turn came: asked again if it comes back.
      _mediaFactsAsked.remove(path);
      return;
    }
    final hold = _file.holdMediaBytes;
    final picture = kind == MediaAssetKind.audio
        ? null
        : await readMediaFacts(kind, path, hold);
    final sound = switch (kind) {
      MediaAssetKind.audio || MediaAssetKind.video => await readSoundFacts(
        path,
        hold,
      ),
      MediaAssetKind.image || MediaAssetKind.pdf => null,
    };
    if (!_mediaFactsAsked.contains(path)) {
      // Forgotten while it was read: its file changed under the read.
      return;
    }
    _mediaFacts[path] = (picture: picture, sound: sound);
    _mediaFactsRead.value += 1;
  }

  MediaAssetKind? _kindInThePool(String path) {
    for (final asset in mediaAssets) {
      if (asset.path == path) {
        return asset.kind;
      }
    }
    return null;
  }

  /// [path]'s facts are read again at the next ask — its file was written
  /// since they were read ([refreshMediaExistence]).
  void _forgetMediaFacts(String path) {
    _mediaFacts.remove(path);
    _mediaFactsAsked.remove(path);
  }

  /// The pool the last sweep walked — the list itself, which every change
  /// of the pool replaces.
  List<MediaAsset>? _sweptPool;

  /// [refreshMediaExistence], where the pool is another list than the one
  /// the last sweep walked: a file came in by any door — the pool's own
  /// import, a placement, a paste from another project — or an undo took
  /// one out or brought one back. Heard on every step of the history; a
  /// step that left the pool as it was asks the disk nothing.
  ///
  /// 🚨A FILE LINKED IN SHOWED NO DATE TILL THE PROJECT WAS OPENED AGAIN
  /// (검증 2026-11-15, F-589): the sweep ran on opening, on a relink and on
  /// a .tvpp's import, and none of the doors that put a file in the pool
  /// asked for it — the pool's own import, the placements, the cut folder,
  /// a paste — each a call every new door would have had to remember.
  void sweepWhereThePoolMoved() {
    if (!identical(mediaAssets, _sweptPool)) {
      unawaited(refreshMediaExistence());
    }
  }

  /// Re-probes the pool. Notifies only when the answer changed, so calling
  /// it after an import that touched nothing missing is free. Completes once
  /// what it found is what the pool says.
  ///
  /// 🚨THE FILES ARE ASKED FOR ON A WORKER, and what the pool said stands
  /// till they have answered. ↩️They were asked for on the thread that
  /// draws, one by one, as the project opened and at each change of the
  /// pool — and a project whose files lie on a machine that does not answer
  /// held the app 21 s ([filesThere]), the originals of what it carries
  /// among them.
  Future<void> refreshMediaExistence() {
    _sweptPool = mediaAssets;
    _sweepDue = true;
    unawaited(_sweeps.ask());
    return _sweeps.settled();
  }

  /// The sweeps, one at a time: what is asked while one waits for a disk is
  /// the next one's.
  late final OnePassAtATime _sweeps = OnePassAtATime(
    due: () => _sweepDue,
    pass: _sweep,
  );
  bool _sweepDue = false;

  Future<bool> _sweep() async {
    _sweepDue = false;
    final pool = mediaAssets;
    final paths = [for (final asset in pool) asset.path];
    final there = switch (debugMediaFileExists) {
      _ when paths.isEmpty => const <String, DateTime?>{},
      final probe? => {
        for (final path in paths)
          if (probe(path)) path: lastWrittenHere(path),
      },
      null => await filesThere(paths),
    };
    // The carried ones whose bytes the project has lost, by their paths:
    // read off the file they were taken from, while it is that file.
    final lost = {
      for (final asset in pool)
        if (asset.carried &&
            there.containsKey(asset.path) &&
            !_file.projectHoldsMediaBytes(asset.path))
          asset.path: asset.keptFrom,
    };
    final now = lost.isEmpty
        ? const <String, FileWeight>{}
        : await filesWeighed([...lost.keys]);
    final another = {
      for (final MapEntry(key: path, value: weight) in now.entries)
        if (!stillTheFileKept(weight, lost[path])) path,
    };
    if (_disposed) {
      return false;
    }
    // Asked again meanwhile, the next one's answer is the one that stands.
    if (!_sweepDue) {
      _landSweep(pool, there, another);
    }
    return true;
  }

  /// Nothing a sweep finds is said any more.
  void dispose() => _disposed = true;
  bool _disposed = false;

  /// What the pool says of [pool]'s files, [there] holding those a sweep
  /// found ([filesThere]) and [another] those that are not the file a lost
  /// carry was taken from ([stillTheFileKept]): nothing is left to read it
  /// from.
  void _landSweep(
    List<MediaAsset> pool,
    Map<String, DateTime?> there,
    Set<String> another,
  ) {
    final missing = <String>{};
    final modified = <String, DateTime>{};
    for (final asset in pool) {
      if (!there.containsKey(asset.path) || another.contains(asset.path)) {
        // The import original leaving is NOT "missing" for an asset whose
        // bytes the project holds — deleting the original is the very act
        // carrying exists to survive. Probing only the path put the "File
        // missing — relink it" banner on assets the project already owns
        // and fed them to the relink hunt, whose "success" would re-key
        // the asset and orphan what held its bytes.
        if (!_file.projectHoldsMediaBytes(asset.path)) {
          missing.add(asset.path);
        }
        continue;
      }
      // A carried one's row shows the date its carry recorded (F-589-Q1),
      // and one whose file will not say its date shows none.
      final at = there[asset.path];
      if (at != null && !asset.carried) {
        modified[asset.path] = at;
      }
    }
    // A file written since its facts were read says them again.
    for (final MapEntry(key: path, value: at) in modified.entries) {
      final before = _mediaModifiedTimes[path];
      if (before != null && before != at) {
        _forgetMediaFacts(path);
      }
    }
    final onDisk = there.keys.toSet();
    if (setEquals(missing, _missingMediaPaths) &&
        setEquals(onDisk, _onDisk) &&
        mapEquals(modified, _mediaModifiedTimes)) {
      return;
    }
    // A path that came BACK (the share mounted, the drive returned) may
    // have burned its conform attempt budget while it was gone — three
    // "missing" answers and the clip stayed silent for the whole session
    // even after the file reappeared. Reappearing is the retry signal.
    for (final path in _missingMediaPaths) {
      if (!missing.contains(path)) {
        _conforms.invalidate(path);
      }
    }
    _missingMediaPaths = missing;
    _onDisk = onDisk;
    _mediaModifiedTimes = modified;
    _changes.notifyChanged();
  }

  /// Where [path]'s conformed audio is on disk, building it if this machine
  /// has not yet — or null when the asset has no audio to conform.
  ///
  /// 🔑The pool panel's export asks for this and nothing else. Reading the
  /// conform, swapping the header and placing the file are three different
  /// jobs living in three different places already; what was missing was
  /// only the session saying WHICH file.
  Future<MediaByteSource?> conformBytesForExport(String path) async {
    final result = await _conforms.ensureFor(path);
    if (result == null || !result.isUsable) {
      return null;
    }
    return result.conformBytes;
  }

  /// Marks the assets at [paths] as ones the project CARRIES — the
  /// promotion out of the media pool, and the answer to what a
  /// REFERENCE does when the user decides they want the project to own it
  /// after all.
  ///
  /// One undo step, and nothing on disk moves. Carrying used to mean a
  /// copy under `<project>.assets/Media/`, so this verb relinked every
  /// referencing clip onto the copy's path and invalidated its conform;
  /// it now means the next save writes the bytes INSIDE the `.anicel`,
  /// and the file stays exactly where it was. Same sound, same address —
  /// nothing to relink, nothing to re-conform.
  ///
  /// Returns false when there is nothing to promote: no such asset, one
  /// already carried, or one whose file is not there — of several, the rest
  /// still go in. A promotion that changed nothing must not spend an undo
  /// step saying so. ↩️A file that was not there was marked carried with no
  /// bytes held.
  ///
  /// 🪦It used to add「or a kind that is never carried whatever anyone
  /// picks」. That ceiling died 2026-08-14 — every kind carries now, and
  /// the kind only chooses the import window's default.
  ///
  /// ⛔ONE DIRECTION on purpose. Carrying is always safe; UN-carrying
  /// strands a project whose original has since been moved or deleted, so
  /// the two are not a pair of switches to offer side by side. A reverse
  /// verb needs a "the original is still there" guard of its own first,
  /// and that is a separate decision.
  ///
  /// ⚠️Async because securing the bytes runs in an isolate — see
  /// [MediaStagingStore.stageCarriedBytes]. The answer still means「something changed」, and
  /// it is still decided before any waiting happens.
  Future<bool> promoteMediaAssetsIntoProject(Set<String> paths) async {
    // Any kind: the kind decides the DEFAULT at import, and this verb is
    // the user changing their mind afterwards.
    final asked = {
      for (final asset in mediaAssets)
        if (!asset.carried && paths.contains(asset.path))
          // A carry of its own, even for a path carried once before and
          // removed: that one's bytes are an undo's to bring back
          // ([MediaAsset.carriedAs]).
          asset.path: (
            token: mintMediaCarry(asset.path),
            modified: readMediaModified(asset.path),
          ),
    };
    if (asked.isEmpty) {
      return false;
    }
    await _staging.stageCarriedBytes([
      for (final MapEntry(key: path, value: carriedAs) in asked.entries)
        (poolPath: path, token: carriedAs.token),
    ]);
    final held = {
      for (final MapEntry(key: path, value: carriedAs) in asked.entries)
        if (_staging.find((poolPath: path, token: carriedAs.token)) != null)
          path: carriedAs,
    };
    if (held.isEmpty) {
      return false;
    }
    // Read after the wait, as [_admit] does: what changed meanwhile stays.
    _project.cutCommandCoordinator.updateMediaAssets([
      for (final asset in mediaAssets)
        if (held[asset.path] case final carriedAs? when !asset.carried)
          asset.copyWith(
            carriedAs: carriedAs,
            // Of the file carried now, which may have changed since the pool
            // pointed at it.
            identity: readMediaIdentity(asset.path),
          )
        else
          asset,
    ], description: 'Register media in project');
    _changes.notifyChanged();
    return true;
  }

  /// Carries [paths] anew: each one the pool CARRIES takes the bytes its
  /// file holds now, under a carry of its own, held before it is recorded
  /// ([MediaStagingStore.stageCarriedBytes]) — one undo step, which brings
  /// the carry before back. A path the pool does not carry, or whose file is
  /// not there, is left as it is. Answers the paths carried anew.
  ///
  /// 🗣️F-550-Q3 (유저 2026-11-04: 「새로 받는다」): a file the pool carries,
  /// imported again, is taken as it is now, and whatever shows the path
  /// reads the carry the pool names. 08-30's 「품은 순간 데이터를 가지고있고
  /// 불변」 stands: a changed original does not change what is carried — an
  /// import of it again does. ↩️An import again kept the pool's entry
  /// ([_admit]), so mending a carry gone wrong that way changed nothing
  /// (F-550).
  ///
  /// 🗣️F-550-Q5 (유저 2026-11-04: 「다시 임포트하는건 바이트 비교하지말고
  /// 애초에 새롭게 임포트하게하도록」): an unchanged file is carried anew
  /// too. ↩️A file whose bytes were the carry's was compared and left as it
  /// was (a folder brought in again staged a second copy of the same bytes —
  /// audit 2026-09-24).
  Future<Set<String>> carryAnew(Iterable<String> paths) async {
    final asked = {for (final path in paths) normalizedMediaPath(path)};
    final carried = [
      for (final asset in mediaAssets)
        if (asset.carried && asked.contains(asset.path)) asset.path,
    ];
    if (carried.isEmpty) {
      return const {};
    }
    final there = await filesThere(carried);
    final anew = {
      for (final asset in mediaAssets)
        if (asset.carried && there.containsKey(asset.path))
          asset.path: (
            token: mintMediaCarry(asset.path),
            modified: readMediaModified(asset.path),
          ),
    };
    if (anew.isEmpty) {
      return const {};
    }
    await _staging.stageCarriedBytes([
      for (final MapEntry(key: path, value: carried) in anew.entries)
        (poolPath: path, token: carried.token),
    ]);
    // Read after the wait, as [_admit] does: what changed meanwhile stays.
    _project.cutCommandCoordinator.updateMediaAssets([
      for (final asset in mediaAssets)
        if (anew[asset.path] case final carriedAs? when asset.carried)
          asset.copyWith(
            carriedAs: carriedAs,
            identity: readMediaIdentity(asset.path),
          )
        else
          asset,
    ], description: 'Import media');
    _changes.notifyChanged();
    return anew.keys.toSet();
  }

  /// Links the pool asset at [path] to the SE block of [layerId] starting
  /// at [blockStartFrame] (the browser's drag-drop target hook). The block
  /// carries the sound exactly like an import at that spot; unknown pool
  /// paths register first (their own undo step, same as import).
  void linkMediaAssetToSeBlock({
    required LayerId layerId,
    required int blockStartFrame,
    required String path,
  }) {
    final layer = _project.layerById(layerId);
    // An SE row holds sounds: a picture's path is no clip to link.
    if (layer == null ||
        layer.kind != LayerKind.se ||
        mediaAssetKindForPath(path) != MediaAssetKind.audio) {
      return;
    }
    FrameId? frameId;
    for (final block in drawingBlocks(layer.timeline)) {
      if (block.startIndex == blockStartFrame) {
        frameId = block.frameId;
        break;
      }
    }
    if (frameId == null) {
      return;
    }
    final resolvedFrameId = frameId;
    // The same frame already carrying this sound is a no-op (a second link
    // would double the playback).
    if (layer.audioClips.any(
      (clip) => clip.filePath == path && clip.frameId == resolvedFrameId,
    )) {
      return;
    }
    unawaited(addMediaAssets([path]));
    _project.cutCommandCoordinator.updateLayerAudioClips(
      cutId: _project.requireActiveCut.id,
      layerId: layerId,
      audioClips: [
        ...layer.audioClips,
        AudioClip(filePath: path, frameId: resolvedFrameId),
      ],
      description: 'Link sound',
    );
    _changes.notifyChanged();
  }

  /// Kicks [sourcePath]'s conform and returns the path the project records
  /// for it — the file where the user keeps it, whichever way the import
  /// window's carry-or-reference switch is set.
  ///
  /// CARRYING used to mean a second copy on disk under
  /// `<project>.assets/Media/`, and that copy was the last thing making a
  /// `.anicel` grow a sibling folder. It now means the save writes the
  /// bytes INSIDE the archive, so the choice is recorded as
  /// [MediaAsset.carried] — where a choice belongs — instead of being
  /// smuggled into the path and read back off it later.
  String importSoundOf(String sourcePath) {
    final effectivePath = normalizedMediaPath(sourcePath);
    // Fresh conform + waveform budget: on a re-import the file may have
    // changed on disk. (A byte-identical reused copy re-fingerprints
    // against the existing conform and lands as `reused` without a
    // decode.)
    _conforms.invalidate(effectivePath);
    _conforms.warmPaths([effectivePath]);
    return effectivePath;
  }

  /// The media pool's import: same carry-or-reference choice as a
  /// timeline import, pool only (no clip link). Non-audio kinds register
  /// with their detected kind (R3b), and the batch is one undo step — held
  /// before it is recorded, like every import ([_admit]).
  ///
  /// A path [cutFrom] names is a trimmed file's PIECE ([TrimmedPieces]),
  /// and the file it names is where the piece was cut from: provenance
  /// only, as a placed piece's is.
  ///
  /// [onCarrying] hears the carried ones held, as 0–1 ([_admit]).
  Future<void> importMediaFiles(
    List<String> paths, {
    required bool copyIntoProject,
    Map<String, String> cutFrom = const {},
    void Function(double fraction)? onCarrying,
  }) {
    final known = {for (final asset in mediaAssets) asset.path};
    final entries = <MediaAsset>[];
    for (final path in paths) {
      final source = normalizedMediaPath(path);
      // A file no kind names is no media, and not the pool's to take: the
      // one door names it and lets it go (F-282). ↩️It registered as a
      // picture — an entry nothing could open (flagged 08-14).
      final kind = mediaAssetKindForPath(source);
      if (kind == null) {
        continue;
      }
      // ⛔It asks [mediaKindCanCarrySound] — what a project's open warms by
      // and what the viewer plays by — so a movie's soundtrack is conformed
      // here as a sound file's is. ↩️It asked for audio alone, from the
      // import's first cut (07-30) before the conform could hear a movie:
      // a movie's first play in the viewer then waited for the whole of its
      // sound (card viewer-first-play-stalls).
      if (mediaKindCanCarrySound(kind)) {
        importSoundOf(source);
      }
      if (!known.add(source)) {
        continue;
      }
      entries.add(
        importedMediaAsset(
          path: source,
          kind: kind,
          sourcePath: cutFrom[path],
          // Answers "which file is this?", so it is stamped for a carried
          // asset and a reference alike — a reference is exactly the one
          // that can go missing and have to be found again, and a carried
          // asset still has an original on disk until the first save.
          identity: readMediaIdentity(source),
          // What the user asked for. The kind still decides whether it CAN
          // be carried, and NEITHER is a path any more: every import
          // records the file where the user keeps it, and the save reads
          // this to decide whose bytes travel inside the archive.
          carried: copyIntoProject,
        ),
      );
    }
    return _admit(entries, onCarrying: onCarrying);
  }
}
