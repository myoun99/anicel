import '../../models/camera_instruction.dart';
import '../../models/exposure_instruction.dart';
import '../../models/media_asset.dart';
import '../../models/media_folder.dart';
import '../../models/project.dart';
import '../../models/timeline_exposure.dart';
import '../../services/media/media_byte_source.dart';
import '../../services/persistence/media_staging_store.dart';
import 'media_grant_ledger.dart';
import 'session_roles.dart';

/// 🚨I-7 — WHAT A COPY NAMES in the project it came from, besides its own
/// ids: the pool entries of the media it plays or shows (an SE block's
/// sound, a reference row's movie), the instruction terms its blocks and
/// spans spell — and where that project keeps those media's bytes.
///
/// A paste brings what the project it lands in LACKS ([HeldArrival]) — at
/// home, as a rule, nothing. Into ANOTHER project (유저 2026-09-26: 「탭사이에
/// 복사나 붙여넣기 뭐든 가능」) it brings them, or the pasted row names a
/// medium the pool does not list, and a term that sheet cannot print or,
/// worse, prints as another word: custom terms are numbered per project
/// (`custom-1`, …), so one id in two vocabularies can be two different
/// terms.
///
/// Read at the COPY ([MediaCrossing.namesOf]), for the board's reason
/// (F-161): the paste may come after the source was edited, or closed.
class CopiedNames {
  const CopiedNames._({
    required this.assets,
    required this.folders,
    required this.grants,
    required this.terms,
    required this.holdBytes,
  });

  /// The pool entries of the media the copy names, by pool path.
  final Map<String, MediaAsset> assets;

  /// The pool's folders where the copy was made — the ones the entries say
  /// they are in.
  final List<MediaFolder> folders;

  /// The OS's permission to read the files the entries came from.
  final MediaGrants grants;

  /// The terms the copy spells, by id — as the source spells them.
  final Map<String, CameraInstructionDef> terms;

  /// Where the source keeps a medium's bytes NOW
  /// (`ProjectFile.holdMediaBytes`), held while a paste copies them: a save
  /// of the source meanwhile would move them ([HeldMediaBytes]).
  final HoldMediaBytes holdBytes;
}

/// The term ids [exposures] and [spans] spell.
Set<String> termsSpelledBy(
  Iterable<TimelineExposure> exposures, [
  Iterable<InstructionEvent> spans = const [],
]) => {
  for (final exposure in exposures) ?exposure.instruction?.instructionId,
  for (final span in spans) ?span.instructionId,
};

/// What a paste of a copy lands WITH in a project: the pool entries it
/// records, with the permission to read the files they point at, the
/// vocabulary it leaves (null when it needs no word the project lacks), and
/// how the copy's term ids are spelled there.
typedef Arrival = ({
  List<MediaAsset> assets,
  MediaGrants grants,
  CameraInstructionSet? vocabulary,
  Map<String, String> respell,
});

/// The [Arrival] of [names] in [project].
///
/// A medium the pool already lists stays the pool's (the landings' law —
/// its bytes are the ones this project keeps). A referenced one arrives as
/// it is. A CARRIED one arrives only as [held] brought it — a carry of this
/// project's own, its bytes already staged ([MediaCrossing.holdCarried]);
/// without that it is not recorded, because a pool entry that says 「carried」
/// is the promise that the project holds the bytes.
///
/// A term the vocabulary lacks is added. One it has under the same id is
/// the same term when the id is a STANDARD one — the id is the term, the
/// name only its label (「never renamed」) — and, for a custom id, when it
/// reads the same; a custom id that reads otherwise here is another term,
/// added under a free `custom-<n>` and respelled on the way in.
Arrival _arrivalOf(
  CopiedNames names,
  Project project,
  List<MediaAsset> held,
) {
  final known = {for (final asset in project.mediaAssets) asset.path};
  final heldByPath = {for (final asset in held) asset.path: asset};
  final assets = <MediaAsset>[
    for (final asset in names.assets.values)
      if (!known.contains(asset.path))
        if (asset.carried ? heldByPath[asset.path] : asset case final came?)
          _filedIn(project, came, names.folders),
  ];
  var vocabulary = project.cameraInstructions;
  var grew = false;
  final respell = <String, String>{};
  for (final term in names.terms.values) {
    final mine = vocabulary.defById(term.id);
    if (mine != null && _sameTerm(mine, term)) {
      continue;
    }
    final id = mine == null ? term.id : vocabulary.freeCustomId();
    vocabulary = CameraInstructionSet(
      defs: [...vocabulary.defs, _spelledAs(term, id)],
    );
    grew = true;
    if (id != term.id) {
      respell[term.id] = id;
    }
  }
  return (
    assets: assets,
    grants: names.grants,
    vocabulary: grew ? vocabulary : null,
    respell: respell,
  );
}

/// [asset] in the folder of [project]'s pool it was in where [theirs] are
/// the folders — at the top of the pool where [project] has none so named.
///
/// ⚠️Folders are numbered per project (`media-folder-1`, …), as terms are:
/// the id alone put a file in whatever folder this project numbers so — or
/// numbers so later, so that a folder made in a new project was born
/// holding the files that came with it (2026-12-29).
MediaAsset _filedIn(
  Project project,
  MediaAsset asset,
  List<MediaFolder> theirs,
) {
  final was = theirs.byId(asset.folderId);
  final mine = project.mediaFolders.byId(asset.folderId);
  return was != null && mine?.name == was.name
      ? asset
      : asset.copyWith(folderId: null);
}

final Set<String> _standardTermIds = {
  for (final term in CameraInstructionSet.standard.defs) term.id,
};

bool _sameTerm(CameraInstructionDef mine, CameraInstructionDef theirs) =>
    _standardTermIds.contains(theirs.id) ||
    (mine.name == theirs.name &&
        mine.iconKey == theirs.iconKey &&
        mine.colorValue == theirs.colorValue &&
        mine.markType == theirs.markType);

CameraInstructionDef _spelledAs(CameraInstructionDef term, String id) =>
    CameraInstructionDef(
      id: id,
      name: term.name,
      iconKey: term.iconKey,
      colorValue: term.colorValue,
      markType: term.markType,
    );

/// ONE ROAD for media between projects: what a copy made in this project
/// names ([namesOf]), and what a paste — or a file its pool brings in as a
/// new project (🗣️I-156-Q5, 유저 2026-11-04: 「품은 데이터를 옮겨 품는다」) —
/// lands with in it: the carried media held as its own ([holdCarried]), then
/// recorded with the rest ([land]).
class MediaCrossing {
  const MediaCrossing({
    required ProjectAccess project,
    required HoldMediaBytes holdBytes,
    required MediaStagingStore staging,
    required MediaGrantLedger grants,
  }) : _project = project,
       _holdBytes = holdBytes,
       _staging = staging,
       _grants = grants;

  final ProjectAccess _project;

  /// Where this project keeps a medium's bytes ([CopiedNames.holdBytes]).
  final HoldMediaBytes _holdBytes;

  /// Where what comes from another project is staged.
  final MediaStagingStore _staging;
  final MediaGrantLedger _grants;

  /// What this project's pool lacks of [assets] by path.
  Iterable<MediaAsset> _lackedOf(Iterable<MediaAsset> assets) {
    final known = {
      for (final asset in _project.repository.requireProject().mediaAssets)
        asset.path,
    };
    return assets.where((asset) => !known.contains(asset.path));
  }

  /// The names a copy of [media] (pool paths) and [terms] (term ids) makes
  /// in this project.
  CopiedNames namesOf({
    required Iterable<String> media,
    Iterable<String> terms = const [],
  }) {
    final project = _project.repository.requireProject();
    final pool = {for (final asset in project.mediaAssets) asset.path: asset};
    final vocabulary = project.cameraInstructions;
    final assets = {for (final path in media) path: ?pool[path]};
    return CopiedNames._(
      assets: assets,
      folders: project.mediaFolders,
      grants: _grants.covering(assets.keys),
      terms: {for (final id in terms) id: ?vocabulary.defById(id)},
      holdBytes: _holdBytes,
    );
  }

  /// Whether [names] has carried media this project's pool lacks — what a
  /// landing holds first ([holdCarried]).
  bool mustHold(CopiedNames names) =>
      _lackedOf(names.assets.values).any((asset) => asset.carried);

  /// ONE DOOR for the bytes that come from another project: each carried
  /// medium [names] has that this project's pool lacks becomes a carry of
  /// THIS project's own — minted here, 「one that arrives is new by
  /// definition」 — staged from where the source keeps it now, [onProgress]
  /// told how far. Answers the pool entries whose bytes came; a medium that
  /// would not read is left out ([arrivalOf] then records nothing for it),
  /// [refused] told why.
  ///
  /// Before a landing records anything, as every door that records a carry
  /// holds its bytes first ([MediaStagingStore.stageCarriedBytes]'s law).
  Future<List<MediaAsset>> holdCarried(
    CopiedNames names, {
    void Function(double fraction)? onProgress,
    void Function(String poolPath, String why)? refused,
  }) async {
    final arriving = [
      for (final asset in _lackedOf(names.assets.values))
        if (asset.carriedAs case final carried?)
          // Bytes of its own under a name of its own, from the same file.
          asset.copyWith(
            carriedAs: (
              token: mintMediaCarry(asset.path),
              modified: carried.modified,
            ),
          ),
    ];
    if (arriving.isEmpty) {
      return const [];
    }
    final held = <MediaCarry, HeldMediaBytes>{};
    try {
      for (final asset in arriving) {
        held[asset.carry!] = await names.holdBytes(asset.path);
      }
      final staged = await _staging.stageCarriedBytesFrom(
        held.map((carry, bytes) => MapEntry(carry, bytes.source)),
        onProgress: onProgress,
        refused: (carry, why) => refused?.call(carry.poolPath, why),
      );
      final came = {for (final one in staged) one.carry};
      return [
        for (final asset in arriving)
          if (came.contains(asset.carry)) asset,
      ];
    } finally {
      for (final bytes in held.values) {
        bytes.release();
      }
    }
  }

  /// What a landing of [names] lands with here, [held] what was held for it
  /// ([holdCarried]).
  Arrival arrivalOf(
    CopiedNames names, {
    List<MediaAsset> held = const [],
  }) => _arrivalOf(names, _project.repository.requireProject(), held);

  /// Records [arrival] in this project — its pool entries, its vocabulary —
  /// as commands of the step the landing runs in, so one undo takes the
  /// landing and what it brought. The permission to read the files is the
  /// OS's, not the project's: no undo gives it back, and none is needed
  /// ([MediaGrantLedger.rememberMediaGrants]).
  void land(Arrival arrival) {
    if (arrival.assets.isNotEmpty) {
      _grants.take(arrival.grants);
      _project.cutCommandCoordinator.updateMediaAssets([
        ..._project.repository.requireProject().mediaAssets,
        ...arrival.assets,
      ], description: 'Paste media');
    }
    if (arrival.vocabulary case final vocabulary?) {
      _project.cutCommandCoordinator.updateCameraInstructionSet(vocabulary);
    }
  }
}

/// What a board holds, as far as bringing it along goes: what it names in
/// the project it was copied in. Both boards' copies are one.
abstract interface class BoardCopy {
  CopiedNames get names;
}

/// A board whose paste can bring media from another project — what the
/// UI's one door for such a paste asks (`independentPasteAhead`): what its
/// wait window waits for before the paste lands.
abstract interface class BringsMedia {
  bool get pasteMustHoldMedia;
  Future<void> holdWhatThePasteBrings();
}

/// A board's arrivals in ONE project: what a paste of a copy lands with
/// there ([arrivalFor]), and what a wait held for the next paste of one
/// copy — the carried media it staged as this project's own
/// ([MediaCrossing.holdCarried]). A board's next copy makes that stale.
///
/// ONE law for every paste, at home or not: it lands with what its copy
/// names and this project LACKS. At home that is nothing, as a rule — the
/// project holds what it copied — and no exception says so: a medium
/// removed from the pool since the copy, or a term deleted, comes back
/// with the paste that needs it, as it would into any other project. The
/// frame board's and the layer board's pastes both land through here.
class HeldArrival {
  HeldArrival(this._crossing);

  final MediaCrossing _crossing;
  BoardCopy? _copy;
  List<MediaAsset> _media = const [];

  /// What a paste of [copy] lands with.
  Arrival arrivalFor(BoardCopy copy) => _crossing.arrivalOf(
    copy.names,
    held: identical(_copy, copy) ? _media : const [],
  );

  /// Whether a paste of [copy] has carried media to hold first — what the
  /// UI puts its wait window up for (F-53).
  bool mustHold(BoardCopy? copy) =>
      copy != null &&
      !identical(_copy, copy) &&
      _crossing.mustHold(copy.names);

  /// Holds them, for the next paste of [copy].
  Future<void> hold(BoardCopy? copy) async {
    if (copy == null) {
      return;
    }
    final media = await _crossing.holdCarried(copy.names);
    _copy = copy;
    _media = media;
  }
}

/// [exposure], its instruction spelled as [respell] says.
TimelineExposure respelledExposure(
  TimelineExposure exposure,
  Map<String, String> respell,
) {
  final instruction = exposure.instruction;
  final id = instruction == null ? null : respell[instruction.instructionId];
  if (instruction == null || id == null) {
    return exposure;
  }
  return exposure.copyWith(
    instruction: () => ExposureInstruction(
      instructionId: id,
      text: instruction.text,
      valueA: instruction.valueA,
      valueB: instruction.valueB,
      strength: instruction.strength,
    ),
  );
}

/// [span], spelled as [respell] says.
InstructionEvent respelledSpan(
  InstructionEvent span,
  Map<String, String> respell,
) => switch (respell[span.instructionId]) {
  final id? => span.copyWith(instructionId: id),
  null => span,
};
