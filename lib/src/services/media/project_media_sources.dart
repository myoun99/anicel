import 'dart:io';
import 'dart:math' show min;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show immutable, visibleForTesting;

import '../../models/media_asset.dart'
    show KeptFrom, MediaAsset, MediaCarry, mediaCarryName;
import '../audio/wav16_header.dart';
import '../persistence/anicel_incremental_writer.dart';
import '../persistence/anicel_project_archive.dart';
import '../persistence/asked_of_the_disk.dart' show FileWeight, fileWeighedHere;
import '../persistence/media_blob_codec.dart';
import '../persistence/media_staging_store.dart';
import 'media_byte_source.dart';

/// Where a medium's bytes were found ([storedMediaBytesFor]).
enum MediaBytesAt {
  /// An entry of the project file.
  archive,

  /// The copy 품기 staged in the app container, not yet absorbed.
  staged,

  /// The file it was imported from.
  original,
}

/// Where [carry]'s STORED bytes are right now — THE order every reader and
/// the save look in: its entry in the project file's [layout], then the
/// copy [staging] holds, then the file it came from.
///
/// 🚨★★★**ONE ORDER, WRITTEN ONCE.** The save's walk ([projectMediaSources])
/// and the readers' question (`ProjectFile.holdMediaBytes`) each spelled
/// this out, and they had drifted: only the save recovered a torn tail, so
/// after a crash a reader fell back to an original the save knew better
/// than to trust (audit 2026-09-24, `carried-bytes-audit-0924`).
///
/// 🚨★★★**ASKED BY CARRY, NOT BY PATH.** Both places are named from the
/// carry ([mediaCarryName]), so the bytes of an earlier carry of the same
/// path — still in the file, or still staged, for an undo to bring back —
/// are not an answer to this one (card `recarry-after-remove-reads-the-old`).
///
/// ⚠️[layout] is what the caller knows of the file. The save passes the
/// file's own directory (a byte it holds is never left behind); a reader
/// passes it only when the file's record says it holds the carry
/// ([mediaEntryNameIn] over `ProjectFile.mediaInFile`) — a row must not
/// parse a ZIP to draw itself — and so do the questions beside the reads:
/// the size shown, and whether the project has the bytes at all.
///
/// STORED, not readable: a framed entry comes back framed — the save
/// streams it forward as it is, and a reader decodes it
/// ([mediaSourceDecodingFrames]). Either spelling of the entry answers:
/// whether it compressed is a property of the bytes.
({MediaByteSource stored, MediaBytesAt at}) storedMediaBytesFor(
  MediaCarry carry, {
  required AnicelZipLayout? layout,
  required String? archivePath,
  required MediaStagingStore? staging,
}) {
  if (layout != null && archivePath != null) {
    for (final name in anicelMediaEntryNames(carry)) {
      final entry = layout.entryNamed(name);
      if (entry != null) {
        return (
          stored: MediaArchiveBytes.ofEntry(
            archivePath: archivePath,
            entry: entry,
          ),
          at: MediaBytesAt.archive,
        );
      }
    }
  }
  // Staged at 품기: the bytes the project already controls, already
  // compressed when that was worth it.
  final staged = staging?.find(carry);
  if (staged != null) {
    return (
      stored: MediaAppFileBytes(path: staged.path, framed: staged.framed),
      at: MediaBytesAt.staged,
    );
  }
  return (stored: MediaFileBytes(carry.poolPath), at: MediaBytesAt.original);
}

/// Whether [now], what the disk says of a carried asset's original, is still
/// the file its bytes were taken from ([MediaAsset.keptFrom]) — which is what
/// lets it be read for them where they are nowhere else
/// ([MediaBytesAt.original]). What was not recorded is not held against it.
///
/// 🚨★★★**A CARRIED FILE IS READ AS IT WAS CARRIED** (유저 2026-11-04:
/// 「품은거는 항상 뭘하든 품은 데이터를 읽는것임」). ↩️Whatever stood at the
/// path was read, and the next save kept it as what had been carried: an
/// original changed meanwhile came into the project with nothing said (card
/// a-lost-kept-copy-is-read-from-an-original-that-has-changed).
///
/// ⚠️A cloud and a memory card keep a date to the second or to two.
bool stillTheFileKept(FileWeight now, KeptFrom? kept) {
  final (:length, :modified) = kept ?? (length: null, modified: null);
  return (length == null || length == now.bytes) &&
      (modified == null ||
          modified.difference(now.written).abs() <=
              const Duration(seconds: 2));
}

/// The media entries of the project file at [projectFilePath] that a write
/// storing [mediaToStore] does not carry forward — those its record
/// ([mediaInFile]) holds under a carry the write does not store — and
/// where each lies in that file now.
///
/// What a save hands to the room before it writes
/// ([MediaStagingStore.keepLeftBehind]): the file its session reads carries
/// from will not hold them afterwards, and an undo can bring their carries
/// back (board `undo-after-save-reads-the-original`).
///
/// ⚠️[mediaInFile] is what the DOCUMENT says the file holds, and a document
/// comes from anywhere: a name it lists that is not under the media folder
/// is not a media entry, and is left out here rather than cut at a length
/// it may not have (card `a-name-read-from-a-file-becomes-a-path`). What is
/// left of a name is the room's to judge ([MediaStagingStore.keepLeftBehind]).
List<MediaLeftBehind> mediaLeftBehind({
  required String? projectFilePath,
  required Set<String> mediaInFile,
  required Map<MediaCarry, MediaByteSource> mediaToStore,
}) {
  return entriesLeftBehind(
    projectFilePath,
    mediaInFile.difference({
      for (final carry in mediaToStore.keys) ...anicelMediaEntryNames(carry),
    }),
    under: anicelMediaEntryPrefix,
  );
}

/// Where each of [left] — entries of the project file at [projectFilePath],
/// named WITH their folder, [under] — lies in that file now, under the name
/// it wears without it. One the file does not hold is left out; so is every
/// one, when there is nothing to read.
///
/// ⛔A name that is not [under] the folder is not one of these entries, and
/// is left out rather than cut at a length it may not have (the ⚠️ on
/// [mediaLeftBehind]): the folder is asked for and stripped in this one
/// place, so no kind of entry can be walked without saying which it is.
///
/// ↩️This was the body of [mediaLeftBehind]. The fonts a project carries
/// leave their file by the same law (`fontsLeftBehind`, 2026-10-06), and
/// what differs between the two is WHICH entries those are — said by each
/// — not how one is found.
List<MediaLeftBehind> entriesLeftBehind(
  String? projectFilePath,
  Set<String> left, {
  required String under,
}) {
  final layout = left.isEmpty ? null : carriedAnicelLayout(projectFilePath);
  if (layout == null) {
    return const [];
  }
  return [
    for (final name in left)
      if (name.startsWith(under))
        if (layout.entryNamed(name) case final entry?)
          (
            name: name.substring(under.length),
            offset: entry.dataOffset,
            length: entry.length,
          ),
  ];
}

/// Which of [carry]'s names [entryNames] — the media entries a project file
/// is known to hold — includes, under either spelling; null when neither.
String? mediaEntryNameIn(Set<String> entryNames, MediaCarry carry) {
  for (final name in anicelMediaEntryNames(carry)) {
    if (entryNames.contains(name)) {
      return name;
    }
  }
  return null;
}

/// Whether [entryNames] include [carry]'s ([mediaEntryNameIn]).
bool mediaEntryHeld(Set<String> entryNames, MediaCarry carry) =>
    mediaEntryNameIn(entryNames, carry) != null;

/// Where what the project file at [projectFilePath] carries lies in it
/// ([readAnicelCarriedLayoutFile] — its media, conforms and fonts, and no
/// cel) as a reader should
/// see it — its tail's directory, or the last one that committed when a
/// crash tore the tail — or null when there is nothing to read.
///
/// 🚨 A torn tail is NOT "nothing is inside". The crash contract says a
/// crashed save leaves the last committed directory and everything it names
/// intact — the media entries' bytes are still in the body — and the very
/// next save is the HEAL that consumes this answer to decide what streams
/// forward. Answering "nothing" here made that healing save rename a
/// media-less archive over the file that still physically held the bytes:
/// for an asset whose import original was gone (the whole reason carrying
/// exists), that was silent, permanent loss. The recovery finds what the
/// torn tail no longer names ([readAnicelCarriedLayoutFile] — the open reads the
/// file the same way).
AnicelZipLayout? carriedAnicelLayout(String? projectFilePath) {
  if (projectFilePath == null || !File(projectFilePath).existsSync()) {
    return null;
  }
  debugLayoutReadsOnThisIsolate += 1;
  try {
    return readAnicelCarriedLayoutFile(projectFilePath);
  } on Object {
    return null;
  }
}

/// A project file as it is read NOW: where it is, and the layout its
/// entries lie in. One thing, because neither means anything without the
/// other — an entry's place is a place in THAT file, as it stood at THAT
/// read.
typedef ProjectFileAsRead = ({String path, AnicelZipLayout layout});

/// The project file at [path] as it reads now — null when there is none to
/// read ([carriedAnicelLayout]).
ProjectFileAsRead? projectFileAsRead(String? path) {
  final layout = carriedAnicelLayout(path);
  return layout == null ? null : (path: path!, layout: layout);
}

/// What a sound is conformed from, as one answer of one moment: the carry
/// the pool names there (null: it points at the file), where the bytes of it
/// are, and the conform the project file carries of them — null when it
/// carries none.
typedef SoundBytes = ({
  MediaCarry? carry,
  MediaByteSource source,
  MediaByteSource? conform,
});

/// How many directories [carriedAnicelLayout] has read on THIS isolate —
/// an instrument because a static does not cross an isolate, as
/// `debugIdentityReadsOnThisIsolate` is: what the questions asked together
/// cost in reads of the file (`ProjectFile.soundBytesFor`).
@visibleForTesting
int debugLayoutReadsOnThisIsolate = 0;

/// Where each piece of media the project should CARRY — [carries],
/// `projectMediaCarries` of it — can be read from right now.
///
/// The answer moves. An asset just imported is a file on disk; the same
/// asset after one save is a range inside the `.anicel`; and during a
/// save-as it is a range inside the OLD `.anicel` while the new one is
/// being written. One walk answers all three, which is what lets save-as
/// carry media without a copy step of its own — the writer streams from
/// wherever each source happens to point.
///
/// 🔑 Resolved fresh at every save rather than remembered. Offsets belong
/// to one layout and a compaction rewrites the file; a source kept from
/// before would read a window of whatever moved into those bytes, which is
/// a project that opens fine and plays the wrong sound.
///
/// An asset that is neither in the archive nor on disk — or whose file on
/// disk is another by now ([stillTheFileKept]) — is LEFT OUT rather
/// than guessed at. It is already missing, the relink flow exists for
/// exactly that, and writing a zero-length entry over its name would turn
/// a findable absence into a permanent one.
///
/// Keyed by the CARRY: each one's entry is named from it
/// ([anicelMediaEntryName]), and [mediaInFile] is the entries the project
/// file is known to hold.
Map<MediaCarry, MediaByteSource> projectMediaSources({
  required Map<MediaCarry, KeptFrom> carries,
  required ProjectFileAsRead? Function() projectFile,
  required Set<String> mediaInFile,
  MediaStagingStore? staging,
}) {
  if (carries.isEmpty) {
    return const {};
  }
  // The archive as it reads now, read once for the whole walk — and not at
  // all for a project that carries nothing.
  final archive = projectFile();
  final sources = <MediaCarry, MediaByteSource>{};
  for (final MapEntry(key: carry, value: kept) in carries.entries) {
    final (:stored, :at) = storedMediaBytesFor(
      carry,
      layout: archive?.layout,
      archivePath: archive?.path,
      staging: staging,
    );
    // The staged copy goes in AS IT IS; the original only while it is there,
    // and the file it was.
    final now = at == MediaBytesAt.original
        ? fileWeighedHere(carry.poolPath)
        : null;
    if (at != MediaBytesAt.original ||
        now != null && stillTheFileKept(now, kept)) {
      sources[carry] = stored;
      continue;
    }
    // Recorded as INSIDE the project and found nowhere: refusing beats
    // certifying the loss. A save that proceeded here would write an
    // archive without the asset and rename it over whatever still held
    // the bytes — and the session would then forget the asset was ever
    // embedded. (An asset that was never carried in simply stays LEFT
    // OUT, per the doc above — that one is a findable absence the relink
    // flow exists for.)
    if (mediaEntryHeld(mediaInFile, carry)) {
      throw StateError(
        'media "${carry.poolPath}" is recorded inside the project, but '
        'neither the archive nor the original file holds its bytes — '
        'saving now would make that loss permanent',
      );
    }
  }
  return sources;
}

/// Which of the project's media have a CONFORM to carry, and where its
/// bytes are right now.
///
/// 🚨★★★**TWO PLACES, IN THIS ORDER: THE CACHE, THEN THE ARCHIVE.** The
/// cache holds a conform this machine has built; the archive holds one the
/// project carried here from somewhere else. Asking only the cache — the
/// first shape of this — meant a machine that had just OPENED the project
/// answered「nothing」for every sound, and the save then swept every
/// conform the file was carrying. The journey carrying them exists to
/// serve was the one that destroyed them.
///
/// 🔑The settings live in the ENTRY NAME ([anicelConformEntryName]), so
///「built at other settings」and「not built here yet」stop being the same
/// answer: a stale conform is under a name this walk never asks for, and a
/// current one is under the name it does. What comes back IS the keep set
/// — the sweep is everything under `conform/` that is not a key of it.
///
/// ⛔Bytes are taken AS THEY ARE, framed or not — the same rule staged
/// media follows. Decompressing a conform to re-compress it into the
/// archive would burn the whole reason it was compressed.
///
/// ⚠️A conform whose source has since been replaced can still be carried
/// here; it is the pipeline that validates the fingerprint on read and
/// rebuilds. Deciding that twice is how two answers drift apart.
///
/// ⛔**CARRIED MEDIA ONLY**, which is why this walks [carries]
/// (`projectMediaCarries`) rather than every audio path the project
/// touches. A conform IS the audio — decoded, but every sample of it — so
/// carrying the conform of a REFERENCED sound would put that sound inside
/// the project after the user said to leave it linked. That the copy
/// would be in another format changes nothing about what it is.
///
/// ⛔**NOR A SOUND THAT IS ITS OWN CONFORM** ([conformIsItsSound]), read
/// from where the save takes its carry's bytes ([sounds] —
/// `projectMediaSources`):
/// the file already carries that sound, and its conform would be the same
/// samples again. A sound with no bytes to read keeps its conform — then
/// the conform may be the only copy of it the project has.
ProjectConforms projectConformSources({
  required Set<MediaCarry> carries,
  required String? Function(String poolPath) conformBasePathFor,
  required Map<MediaCarry, MediaByteSource> sounds,
  required int sampleRate,
  required int speedNumerator,
  required int speedDenominator,
  required ProjectFileAsRead? Function() projectFile,
}) {
  bool keepsItsConform(MediaCarry carry) => switch (sounds[carry]) {
    final stored? => !conformIsItsSound(
      stored,
      sampleRate: sampleRate,
      speedNumerator: speedNumerator,
      speedDenominator: speedDenominator,
    ),
    null => true,
  };
  if (carries.isEmpty) {
    return const ProjectConforms.none();
  }
  // The archive as it reads now, read once and the way every reader reads it
  // ([carriedAnicelLayout]): a conform already inside is where its bytes
  // are — a torn tail's last committed ones included. 🪦This parsed the
  // tail alone, so after a crash every carried conform was rebuilt while
  // the media beside it were carried forward (audit 09-25).
  final archive = projectFile();

  MapEntry<String, MediaByteSource>? conformOf(String path) {
    final names = anicelConformEntryNames(
      path,
      sampleRate: sampleRate,
      speedNumerator: speedNumerator,
      speedDenominator: speedDenominator,
    );
    String nameFor({required bool framed}) => anicelConformEntryName(
      path,
      sampleRate: sampleRate,
      speedNumerator: speedNumerator,
      speedDenominator: speedDenominator,
      framed: framed,
    );

    final base = conformBasePathFor(path);
    if (base != null) {
      final cached = mediaFramedOrPlainPaths(
        base,
      ).where((candidate) => File(candidate).existsSync()).firstOrNull;
      if (cached != null) {
        final framed = mediaEntryIsFramed(cached);
        return MapEntry(
          nameFor(framed: framed),
          MediaAppFileBytes(path: cached, framed: framed),
        );
      }
    }
    // 🚨Not in the cache, but the project may already be carrying it —
    // which is the ORDINARY state on a machine that just opened the file,
    // and on one whose cache was emptied. Handing the archive's own bytes
    // back is what lets a full rewrite (Save As, a compaction) keep them
    // instead of dropping what it was not given.
    if (archive != null) {
      for (final name in names) {
        final entry = archive.layout.entryNamed(name);
        if (entry != null) {
          return MapEntry(
            name,
            MediaArchiveBytes.ofEntry(
              archivePath: archive.path,
              entry: entry,
            ),
          );
        }
      }
    }
    return null;
  }

  // ⚠️The sound is read only where a conform was found: reading the head of
  // every carried file on every save — pictures and movies too — would be
  // the weight Q4 was asked to take off.
  return ProjectConforms({
    for (final carry in carries)
      if (conformOf(carry.poolPath) case final found?
          when keepsItsConform(carry))
        found.key: found.value,
  });
}

/// Whether the conform of the sound [stored] holds would be its own samples
/// at these settings: a 16-bit PCM WAV at the project's [sampleRate],
/// played at its own speed — nothing to resample, every sample kept as it
/// is ([wav16SamplesIn]).
///
/// 🗣️keep-every-save-light-and-every-file-small-Q4 (유저 2026-12-03, 「같은
/// 소리인 WAV 만 변환본을 안 싣는다」): such a WAV and its conform were the
/// same sound twice in the file (S5_BA's WAV: the conform's samples are the
/// WAV's). The save leaves the conform out ([projectConformSources]); a
/// machine whose cache is empty makes it from the WAV the file carries — a
/// read of the WAV, no resample. Every other sound keeps its conform: what
/// a carried conform saves is a decoder and a resample.
///
/// [stored] is read as the save holds it — its first block decoded where it
/// is framed ([mediaSourceDecodingFrames]). Bytes that cannot be read say
/// no: the conform is carried as before.
bool conformIsItsSound(
  MediaByteSource stored, {
  required int sampleRate,
  required int speedNumerator,
  required int speedDenominator,
}) {
  if (speedNumerator != speedDenominator) {
    return false;
  }
  try {
    final source = mediaSourceDecodingFrames(stored);
    final head = Uint8List(min(source.lengthSync(), _wavHeadBytes));
    final read = source.readIntoSync(head, 0, head.length);
    final wav = wav16SamplesIn(Uint8List.sublistView(head, 0, read));
    return wav != null && wav.sampleRate == sampleRate;
  } on Object {
    return false;
  }
}

/// How much of a sound [conformIsItsSound] reads for its WAV header — room
/// for the chunks a recorder lays before the samples (`bext`, `LIST`,
/// `iXML`).
const int _wavHeadBytes = 64 * 1024;

/// What a save should do about conforms: the entries to hold, and where
/// each one's bytes are right now.
///
/// 🚨★★★**ONE MAP, AND ITS KEYS ARE THE WHOLE ANSWER.** A conform entry
/// survives a save if and only if it is named here; everything else under
/// `conform/` is swept. That works because [entries] is resolved from BOTH
/// places a conform can be — the cache and the archive itself — so
/// "nothing here" really does mean "nothing this project should hold",
/// rather than "this machine has not built it yet".
///
/// 🪦An earlier shape carried a second set, `liveNames`, listing both
/// framed spellings per asset so an un-built conform would not be swept.
/// It was answering a question [entries] already answers, and it leaked:
/// a project saved once by a build WITHOUT zstd and again by one with it
/// would keep both the plain and the framed conform, since both spellings
/// were live. One field cannot disagree with itself.
///
/// ⚠️A separate TYPE rather than a bare map, because the map beside it in
/// every signature ([AnicelFileService.save]'s `mediaToStore`) was keyed by
/// POOL PATH then — by the carry now — and two maps of the same Dart type
/// meaning different things is how a call site gets them the wrong way
/// round.
@immutable
class ProjectConforms {
  const ProjectConforms(this.entries);

  /// Nothing to hold: every conform entry in the file is stale. The
  /// default for callers that do not manage conforms — recovery overlays
  /// and tests — which also never see a conform entry to sweep.
  const ProjectConforms.none() : entries = const {};

  /// **Archive ENTRY NAME** → where those bytes are right now: the cache,
  /// or the entry the project already carries.
  ///
  /// Keyed by the name rather than by the pool path because the name is
  /// what the writer needs, and deriving it there would mean deriving it
  /// again from settings that would have to be handed over separately.
  final Map<String, MediaByteSource> entries;
}

/// What the project should record as living inside it, after a save that
/// stored [sources]: pool path → the entry its carry was written under.
///
/// ⚠️Keyed by the PATH for the manifest, where that is safe — a saved
/// project names one carry per path. The session keeps only the names
/// ([mediaEntryHeld]): within a session one path can have been carried
/// twice.
Map<String, String> mediaEntryNamesFor(
  Map<MediaCarry, MediaByteSource> sources,
) => {
  for (final entry in sources.entries)
    entry.key.poolPath: anicelMediaEntryName(
      entry.key,
      framed: entry.value.storedIsFramed,
    ),
};
