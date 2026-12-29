import 'dart:math' as math;

import '../core/copy_with_sentinel.dart';
import '../core/frozen_collections.dart';
import '../core/path_names.dart' show fileNameOfPath, pathHash;
import 'kept_span.dart';
import 'layer_kind.dart';
import 'media_identity.dart';
import 'media_folder.dart';

export 'media_identity.dart' show MediaIdentity, MediaIdentityMatch;

/// One 품기 of a file: the pool path it is at now, and WHICH carry
/// ([MediaAsset.carriedAs]).
///
/// Everything that keeps a carried file's bytes — the staged copy, the
/// project file's entry — is named from this ([mediaCarryName]), never from
/// the path alone.
typedef MediaCarry = ({String poolPath, String token});

/// What an asset records of its 품기 ([MediaAsset.carriedAs]): the name its
/// bytes are stored under, minted when it was carried ([mintMediaCarry]),
/// and when the file they were taken from had last changed — read at that
/// moment, null where nothing could be read.
///
/// 🗣️F-589-Q1 (유저 2026-11-14: 「품을 때의 날짜를 적어 두고 그것을
/// 띄운다」): the pool row's date. ↩️It read the original's modification
/// time now — so editing the original changed the date of bytes that had
/// not changed, and deleting it took the date away.
///
/// ⛔ONE value with the name, not a field beside it: two fields could say a
/// date for an asset nothing carries. A piece cut from a file, or a sound
/// taken out of a movie, has the date of the file it came from — when its
/// bytes were written is not when the file is from.
typedef MediaCarriedAs = ({String token, DateTime? modified});

/// The file a carried asset's bytes were taken from, as it was then: how
/// long, and when it had last changed — null for what was not recorded.
typedef KeptFrom = ({int? length, DateTime? modified});

/// A fresh [MediaAsset.carriedAs] for carrying [poolPath], one per 품기 —
/// the NAME its bytes are stored under for good,
/// `<path hash>-<random>-<file name>` ([mediaCarryName]).
///
/// ⚠️Minted, not derived. Not from the path — two carries of one path are
/// the whole reason this exists — and not from the content either: the
/// staged copy is written UNDER this name, so it has to exist before the
/// bytes are read, and hashing them first would read a multi-gigabyte
/// movie once more just to learn what to call it.
///
/// 🚨★★★**THE WHOLE NAME IS MINTED, NOT ONLY ITS RANDOM PART.** Until
/// 09-25 only the middle was, and the rest was derived from the path each
/// time it was asked for — so a relink, which moves an asset's path and
/// keeps its carry, gave the same bytes a new name: the staged copy was
/// RENAMED after it, an undo of the relink looked for the old name and
/// found nothing, and a save wrote the entry again under the new one
/// (audit 09-25). Minted whole, the name goes where the carry goes, and an
/// undo finds its bytes before a save and after one. The path's parts stay
/// in it so a person looking in the staging room, or inside a `.anicel`,
/// can tell what they are looking at.
String mintMediaCarry(String poolPath) => mediaCarryNamed(
  poolPath,
  _carryTokens.nextInt(1 << 32).toRadixString(16).padLeft(8, '0'),
);

final math.Random _carryTokens = math.Random.secure();

/// The name [carry]'s bytes are stored under — the staged copy's, and the
/// project file entry's behind `media/`: its token, minted whole
/// ([mintMediaCarry]).
///
/// ↩️A carry from before names were minted whole — `''` for the one a
/// project had before carries had names, a bare token for one minted
/// before 09-25 — was named here from the path it was at. Those projects
/// are refused by their format number now (the save law, 유저 2026-10-06).
String mediaCarryName(MediaCarry carry) => carry.token;

/// The whole name a carry of [poolPath] wears with [token] for its middle —
/// what [mintMediaCarry] mints, with a random one.
String mediaCarryNamed(String poolPath, String token) {
  final (:hash, :safe) = mediaNameParts(poolPath);
  return '$hash-$token-$safe';
}

/// A pool path's two halves of every name its bytes are stored under: the
/// path's hash ([pathHash]) and its file name made safe for any file
/// system.
///
/// 🚨★★★**ONE DERIVATION FOR THE PROJECT FILE AND THE STAGING ROOM.** The
/// staged copy's name and the archive entry's were the same algorithm
/// written twice — the same hash, the same sanitising, the same token rule
/// — and were fixed side by side when carries got names (audit 09-25,
/// connascence). Carries ([mintMediaCarry]), conforms and the room's walk
/// for a path nobody holds all ask here.
({String hash, String safe}) mediaNameParts(String poolPath) {
  final normalized = normalizedMediaPath(poolPath);
  return (
    hash: pathHash(normalized).toRadixString(16).padLeft(8, '0'),
    safe: fileNameOfPath(
      normalized,
    ).replaceAll(RegExp('[^A-Za-z0-9._-]'), '_'),
  );
}

/// Whether [name] is ONE NAME bytes can be stored under: of the shape every
/// such name is minted in ([mintMediaCarry], and the names carries had
/// before it — [mediaCarryName]) — a word, a dash, and more, in the letters
/// [mediaNameParts] leaves a name — with nothing of a path in it.
///
/// 🚨★★★**ASKED WHERE A NAME BECOMES A PATH.** A stored name is minted
/// here, written into a project file, and read back — and a project file
/// comes from anywhere. Read back, it is made a FILE'S name in this run's
/// room (`MediaStagingStore`). A name saying `../..` was looked for,
/// written and DELETED outside the room, by opening that file and saving it
/// (read off the code 2026-10-06 by the brush and the save sessions; card
/// `a-name-read-from-a-file-becomes-a-path`; 유저 그날: 「그건만
/// 지금고치자」). So whoever makes a path of a name asks this first, and a
/// name that is not one is a name nothing is kept under.
///
/// The dash is in the rule and not only in the habit: a name with one
/// before its first dot is never one the system reads as a device (`nul`,
/// `con.z`).
///
/// ⚠️No longest name: a carry's ends in the file's own, which is as long as
/// a file's name can be.
bool isOneStoredName(String name) => _oneStoredName.hasMatch(name);

final RegExp _oneStoredName = RegExp(r'^[A-Za-z0-9_]+-[A-Za-z0-9._-]*$');

/// What a media pool entry holds.
enum MediaAssetKind {
  audio('audio'),
  image('image'),
  video('video'),
  pdf('pdf');

  const MediaAssetKind(this.jsonValue);

  final String jsonValue;

  String toJson() => jsonValue;

  /// Unknown or absent values decode to [audio] so files stay open-able
  /// across versions.
  static MediaAssetKind fromJson(Object? json) {
    for (final value in values) {
      if (value.jsonValue == json) {
        return value;
      }
    }
    return audio;
  }
}

/// How a placed picture meets the cut's canvas (§6-q: fit is a PLACEMENT
/// decision, not a registration one).
enum MediaFitMode {
  /// Stretch to the canvas, ignoring aspect (Premiere's Scale to Frame).
  stretch,

  /// Fit inside the canvas keeping aspect (Set to Frame Size).
  contain,

  /// 1:1, centered — the pasteboard keeps the overflow alive.
  none;

  /// The fit a picture comes in with until someone answers another — the
  /// ONE starting answer of the import window's 「맞춤」, for a file's row
  /// and a cut folder's alike, and of the doors a row's answer is handed to.
  ///
  /// 🗣️유저 2026-11-10 (F-581): 「파일 임포트시, 기본값 지금 비율유지 늘림
  /// 이건거같은데 기본값은 원본크기로」. ↩️[contain], written in three places
  /// with no decision behind any: the window's rows (2026-08-14), the doors'
  /// own defaults (07-30), and the cut folder's (07-30 — 「the one the folder
  /// import always laid its scans with」, each row's since F-429).
  ///
  /// ↩️It stood beside a second starting answer, the one a pool entry kept
  /// for itself and a project file spelled `fit` — [contain] where the file
  /// said none. Nothing read that one, and it went with the entry's other
  /// placement defaults ([MediaAsset]); a fit is in no file now.
  static const MediaFitMode born = none;
}

/// What a pool entry is PLACED with until a placement answers otherwise —
/// the file's placement preset (배치 프리셋). A placement copies it as it is
/// made and never follows it after: a preset changed later shows a badge
/// and a sync, and moves nothing by itself.
///
/// 🗣️7월 29일 상담 (유저안 채택, memory `import-system-design.md` §6-l ·
/// §6-z10): 「에셋 = 배치 기본값 / 인스턴스 = 실제 값」. 🗣️유저 2026-11-17
/// (card 「파일마다 배치 기본값」-Q4): the end is never past the file's
/// last frame — a span is a [KeptSpan], as every trim is.
///
/// Every field at its default is the answer every placement started with
/// before presets: the whole file, [MediaFitMode.born], a sound's block
/// named [placedSoundNameTag] with the entry's name for its words.
///
/// ⛔WHAT A PLACED THING KEEPS FOR ITSELF IS NOT HERE: a sound's gain,
/// fades and volume keys are the clip's (§6-z10's boundary) — one truth.
final class MediaPreset {
  const MediaPreset({
    this.inFrame = 0,
    this.outFrame,
    this.fit = MediaFitMode.born,
    this.pictureKind = LayerKind.bornOfOnePicture,
    this.seName,
    this.dialogue,
  });

  /// The span placed, as the import window's IN/OUT says one — source
  /// frames or pages, a sound's in project frames on its own clock
  /// (`ImportFileSettings.inFrame`); [outFrame] null is the last.
  final int inFrame;
  final int? outFrame;

  /// How a placed picture meets the cut's canvas.
  final MediaFitMode fit;

  /// The kind of layer the file comes in as when it is ONE picture — 이미지
  /// or 애니메이션 (🗣️유저 2026-11-17, Q4: 「그림한장은 애초에 길이
  /// 필요없어보이는데. 타입을 애니메이션으로할지 이미지로할지 정하게하는게
  /// 좋을듯」; [LayerKind.bornOfOnePicture]).
  final LayerKind pictureKind;

  /// A placed sound's block: its name tag — [placedSoundNameTag] when null
  /// — and its words, the entry's name when null ([placedSoundBlockOf]).
  final String? seName;
  final String? dialogue;

  /// The span this preset places of a file [length] frames or pages long —
  /// clamped into the file as every trim is ([KeptSpan]): never past its
  /// last frame (🗣️유저 2026-11-17, Q4: 「아웃을 원래파일보다 크게 허용할
  /// 이유가없어보이는데」).
  KeptSpan spanOf(int length) =>
      KeptSpan(length: length, inFrame: inFrame, outFrame: outFrame);

  MediaPreset copyWith({
    int? inFrame,
    Object? outFrame = copyWithSentinel,
    MediaFitMode? fit,
    LayerKind? pictureKind,
    Object? seName = copyWithSentinel,
    Object? dialogue = copyWithSentinel,
  }) => MediaPreset(
    inFrame: inFrame ?? this.inFrame,
    outFrame: identical(outFrame, copyWithSentinel)
        ? this.outFrame
        : outFrame as int?,
    fit: fit ?? this.fit,
    pictureKind: pictureKind ?? this.pictureKind,
    seName: identical(seName, copyWithSentinel)
        ? this.seName
        : seName as String?,
    dialogue: identical(dialogue, copyWithSentinel)
        ? this.dialogue
        : dialogue as String?,
  );

  /// Only what differs from the start — an entry nobody set a preset for
  /// writes none.
  Map<String, Object> toJson() => {
    if (inFrame != 0) 'in': inFrame,
    'out': ?outFrame,
    if (fit != MediaFitMode.born) 'fit': fit.name,
    if (pictureKind != LayerKind.bornOfOnePicture)
      'kind': pictureKind.toJson(),
    'seName': ?seName,
    'dialogue': ?dialogue,
  };

  factory MediaPreset.fromJson(Object? json) {
    if (json is! Map<String, dynamic>) {
      return const MediaPreset();
    }
    return MediaPreset(
      inFrame: json['in'] as int? ?? 0,
      outFrame: json['out'] as int?,
      fit: MediaFitMode.values.asNameMap()[json['fit']] ?? MediaFitMode.born,
      // A kind this build has no word for is the default's (the field law,
      // 12-10).
      pictureKind:
          LayerKind.fromJson(json['kind']) ?? LayerKind.bornOfOnePicture,
      seName: json['seName'] as String?,
      dialogue: json['dialogue'] as String?,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is MediaPreset &&
      other.inFrame == inFrame &&
      other.outFrame == outFrame &&
      other.fit == fit &&
      other.pictureKind == pictureKind &&
      other.seName == seName &&
      other.dialogue == dialogue;

  @override
  int get hashCode =>
      Object.hash(inFrame, outFrame, fit, pictureKind, seName, dialogue);
}

/// One entry of the project's media pool (the Premiere/Resolve-style
/// browser): a file the project references, under a user-facing display
/// name.
///
/// The pool is keyed by the ABSOLUTE file path — clips reference sounds by
/// path ([AudioClip.filePath]), so an asset is that path's metadata plus
/// the browse/reuse surface. Relinking a moved file rewrites the path here
/// AND on every referencing clip in one undo step (the Resolve offline →
/// relink flow); nothing else about the link model changes.
///
/// [preset] is what the entry is PLACED with ([MediaPreset]) — the
/// placement preset the user adopted on 07-29. ↩️From 07-30 (`98f529fc1`)
/// an entry held three placement defaults — `offsetFrames`, `lengthFrames`,
/// `fitMode` (JSON `offset` · `length` · `fit`) — and only the fields were
/// built: no placement was seeded from one, nothing wrote the offset or the
/// length, and the fit, read by nobody after I-68 (10-10, `23ac00114`),
/// was a second 「default fit」 beside [MediaFitMode.born], waiting to come
/// alive the day somebody read it. 🗣️유저 2026-11-10 (card
/// `the-fit-stored-on-an-asset-is-read-by-nobody`-Q1): 「지금은 지운다 —
/// 프리셋은 고치는 화면을 만들 때 같이 만든다」 · 「나중에 만들예정이긴함」.
/// So it came back WHOLE, with its readers, the screen that edits it and
/// the badge that says a placement differs (card 「파일마다 배치 기본값」)
/// — ⛔not one field at a time. The old words are not read back: a span is
/// the import window's IN/OUT now, not an offset and a length.
///
/// [sourcePath] says where a COPY came from (§6-g).
///
/// [identity] is the one that looks like source-tracking and is not. It
/// describes the file at [path] rather than the origin, it is recorded for
/// REFERENCES as much as copies, and it answers "which file is this?" so
/// relink can recognize one that moved. A modification time cannot do that
/// job — it notices a touched file, the opposite requirement; the one an
/// asset keeps is its carry's date ([MediaCarriedAs]). Detection-only
/// metadata ([sourceFps], [frameCount], [pageCount]) is recorded at
/// registration and never forces a policy (§6-x).
///
/// ↩️A `sourceStamp` (mtime + size of the original, JSON `sourceStamp`)
/// stood beside [sourcePath] for an 「original changed」 badge. Nothing
/// wrote it from 08-13 (`a34926a79`, the day carrying stopped copying a
/// file) and nothing read it; it went with F-589, when the carry took a
/// date of its own.
class MediaAsset {
  MediaAsset({
    required String path,
    required this.name,
    this.kind = MediaAssetKind.audio,
    this.sourcePath,
    this.carriedAs,
    this.identity,
    this.sourceFps,
    this.frameCount,
    this.pageCount,
    this.preset = const MediaPreset(),
    this.folderId,
  }) : path = normalizedMediaPath(path);

  /// Absolute file path — the pool key clips reference — in the one
  /// spelling [normalizedMediaPath] gives it, whatever door it came by.
  final String path;

  /// Display name WITHOUT the extension — the path keeps that; seeds with
  /// [mediaAssetDefaultName] and is user-editable. What a placement names
  /// the rows it makes with ([mediaAssetNameFor]).
  final String name;

  final MediaAssetKind kind;

  /// The ORIGINAL path this asset was copied from (null = the asset was
  /// referenced in place, or predates tracking). Copies keep remembering
  /// their origin so the "original changed → re-import" badge works
  /// (§6-g) without giving up the copy's portability.
  ///
  /// 🚨★★★**ONLY A COPY HAS ONE, AND A RELINK NEVER WRITES ONE.** Source
  /// tracking is what a COPY carries so the badge has two paths to
  /// compare; a relink of a file that MOVED has only ever had one path,
  /// and the new location is not an origin.
  ///
  /// 🪦That used to be said by a `recordSource` flag on the relink command
  /// — and the flag answered two questions at once (「is this a copy?」 and
  /// 「write the origin?」), which is the shape this codebase treats as an
  /// invention. Nothing in `lib/` ever passed it `true`; one test did. The
  /// flag is gone and the answer is structural: `copyWith(path:)` keeps
  /// what it is not given, so a relink leaves whatever tracking was there
  /// and whoever MAKES a copy is the one that writes these two.
  final String? sourcePath;

  /// Whether the project should CARRY this asset's bytes rather than
  /// point at them.
  ///
  /// The import window's copy-or-reference choice, kept as what the user
  /// meant rather than inferred from [sourcePath] — that field records
  /// where an asset CAME FROM, which is a different question and stops
  /// being a usable proxy the moment carrying no longer means copying a
  /// file somewhere first.
  ///
  /// 🔑 This flag is the WHOLE answer at save time. The kind stopped being
  /// a ceiling on 2026-08-14 and stopped picking even the import default on
  /// 2026-09-16, when the size warning that had taken the ceiling's place
  /// went too (user decisions, recorded on `seedImportSettings`): every file
  /// starts carried and can be linked.
  ///
  /// Assets from before this existed fall back to [sourcePath] being set,
  /// which is exactly the ones that WERE copied into the project: the old
  /// meaning of the same choice.
  bool get carried => carriedAs != null;

  /// Which 품기 this asset's bytes are ([mintMediaCarry]), or null when the
  /// project points at the file instead of carrying it ([carried]).
  ///
  /// 🚨★★★**ONE PATH CAN BE CARRIED TWICE, SO EACH CARRY HAS A NAME.**
  /// Remove a carried file from the pool, edit the original, carry the
  /// same path again before saving — and the project knows two sets of
  /// bytes for one path: the new copy, and the old one an undo of the
  /// removal has to bring back. Everything that found the bytes was keyed
  /// by the path, so the project file's OLD entry answered first: readers
  /// showed the old picture, and the save kept it and retired the new copy
  /// (card `recarry-after-remove-reads-the-old`). The staged copy and the
  /// entry are named from [carry] now, and this rides every undo with the
  /// rest of the asset — undoing back to the first carry finds the first
  /// carry's bytes.
  ///
  /// ⛔ONE field, not a second one beside a `carried` flag: a carried asset
  /// without a name for its bytes is the state this replaces, and two
  /// fields could say it.
  ///
  /// It IS the name the bytes are stored under ([mintMediaCarry]), so a
  /// relink — `copyWith(path:)` — takes it along unchanged.
  ///
  /// ⚠️`''` is the carry an asset had before carries had names — its bytes
  /// are under the name the path alone derives, which is what a project
  /// written then holds ([mediaCarryName]).
  ///
  /// And when the file its bytes came from had last changed — the carry's
  /// date ([MediaCarriedAs]).
  final MediaCarriedAs? carriedAs;

  /// [carriedAs] with the path the asset is at now — what the bytes are
  /// found by ([mediaCarryName]).
  MediaCarry? get carry {
    final carried = carriedAs;
    return carried == null ? null : (poolPath: path, token: carried.token);
  }

  /// What the pool wrote down of the file at [path] as it was carried. ⚠️A
  /// piece's date is its source's ([MediaCarriedAs]), and says nothing of the
  /// piece's own file.
  KeptFrom get keptFrom => (
    length: identity?.lengthBytes,
    modified: sourcePath == null ? carriedAs?.modified : null,
  );

  /// What the file at [path] looked like when it was registered — the
  /// evidence relink compares a candidate against.
  ///
  /// Null for assets registered before this existed, and for anything the
  /// app could not stat. Never back-filled: it can only describe a file
  /// that was present at the time, and a missing reference is by definition
  /// no longer there to measure.
  final MediaIdentity? identity;

  /// Detected source frame rate (sequence/video kinds); detection only.
  final double? sourceFps;

  /// Detected source frame count (sequence/video kinds).
  final int? frameCount;

  /// Detected page count (pdf kind).
  final int? pageCount;

  /// How many pictures the file holds, as far as the pool knows — a still's
  /// one, a GIF's or a movie's frames, a PDF's pages; null for a sound, and
  /// for a movie whose count was never read.
  ///
  /// 🚨What a placement places of a picture file is counted from this for
  /// every file but a movie, whose own frames are another clock's — the ONE
  /// count the drag's silhouette, the pool's lengths and the sync window
  /// say is `placedPicturesOf`'s (asset-placement-presets Q4). The
  /// silhouette counted [frameCount] alone, so a pooled PDF drew one cell
  /// over a row its pages filled.
  int? get pictures => switch (kind) {
    MediaAssetKind.image => frameCount ?? 1,
    MediaAssetKind.video => frameCount,
    MediaAssetKind.pdf => pageCount,
    MediaAssetKind.audio => null,
  };

  /// What the entry is placed with until a placement answers otherwise.
  final MediaPreset preset;

  /// The pool folder the file sits in ([MediaFolder]); null at the top of
  /// the pool, and read as there when it names a folder that is not.
  final MediaFolderId? folderId;

  MediaAsset copyWith({
    String? path,
    String? name,
    MediaAssetKind? kind,
    String? sourcePath,
    MediaCarriedAs? carriedAs,
    MediaIdentity? identity,
    double? sourceFps,
    int? frameCount,
    int? pageCount,
    MediaPreset? preset,
    // Out to the top of the pool has to WRITE null.
    Object? folderId = copyWithSentinel,
  }) {
    return MediaAsset(
      path: path ?? this.path,
      name: name ?? this.name,
      kind: kind ?? this.kind,
      sourcePath: sourcePath ?? this.sourcePath,
      carriedAs: carriedAs ?? this.carriedAs,
      identity: identity ?? this.identity,
      sourceFps: sourceFps ?? this.sourceFps,
      frameCount: frameCount ?? this.frameCount,
      pageCount: pageCount ?? this.pageCount,
      preset: preset ?? this.preset,
      folderId: identical(folderId, copyWithSentinel)
          ? this.folderId
          : folderId as MediaFolderId?,
    );
  }

  Map<String, dynamic> toJson() => {
    'path': path,
    'name': name,
    'kind': kind.toJson(),
    if (sourcePath != null) 'sourcePath': sourcePath,
    if (carriedAs case final carried?) ...{
      'carriedAs': carried.token,
      // UTC, so the file says one instant wherever it is opened.
      if (carried.modified case final modified?)
        'carriedModified': modified.toUtc().toIso8601String(),
    },
    if (identity != null) 'identity': identity!.toJson(),
    if (sourceFps != null) 'sourceFps': sourceFps,
    if (frameCount != null) 'frameCount': frameCount,
    if (pageCount != null) 'pageCount': pageCount,
    if (preset.toJson() case final written when written.isNotEmpty)
      'preset': written,
    if (folderId case final folder?) 'folderId': folder.toJson(),
  };

  /// The stored name — except the one a build before 2026-09-12 wrote by
  /// default, the file name WITH its extension: that reads as today's default
  /// ([mediaAssetDefaultName]), and a name somebody typed stays what they
  /// typed.
  static String _storedName(Map<String, dynamic> json) {
    final path = json['path'] as String;
    final name = json['name'] as String;
    return name == mediaFileName(path) ? mediaAssetDefaultName(path) : name;
  }

  factory MediaAsset.fromJson(Map<String, dynamic> json) {
    return MediaAsset(
      path: json['path'] as String,
      name: _storedName(json),
      kind: MediaAssetKind.fromJson(json['kind']),
      sourcePath: json['sourcePath'] as String?,
      // ↩️A project written before carries had names said `carried` — or,
      // before that, only a `sourcePath` — and read here as the carry named
      // by the path alone, 「once no build that wrote them is in use」
      // (audit 09-25). The format's floor made that so.
      carriedAs: switch (json['carriedAs']) {
        final String token => (
          token: token,
          modified: switch (json['carriedModified']) {
            final String at => DateTime.tryParse(at)?.toLocal(),
            _ => null,
          },
        ),
        _ => null,
      },
      identity: MediaIdentity.fromJson(json['identity']),
      sourceFps: (json['sourceFps'] as num?)?.toDouble(),
      frameCount: json['frameCount'] as int?,
      pageCount: json['pageCount'] as int?,
      preset: MediaPreset.fromJson(json['preset']),
      folderId: MediaFolderId.pointerFromJson(json['folderId']),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MediaAsset &&
          other.path == path &&
          other.name == name &&
          other.kind == kind &&
          other.sourcePath == sourcePath &&
          other.carriedAs == carriedAs &&
          other.identity == identity &&
          other.sourceFps == sourceFps &&
          other.frameCount == frameCount &&
          other.pageCount == pageCount &&
          other.preset == preset &&
          other.folderId == folderId;

  @override
  int get hashCode => Object.hash(
    path,
    name,
    kind,
    sourcePath,
    carriedAs,
    identity,
    sourceFps,
    frameCount,
    pageCount,
    preset,
    folderId,
  );

  @override
  String toString() => 'MediaAsset(path: $path, name: $name, kind: $kind)';
}

/// One spelling for every path the project records: forward slashes.
///
/// The media pool is keyed by path, so `C:\a\b.wav` and `C:/a/b.wav`
/// reaching it as written are two assets for one file — two rows, a
/// dedupe that does not, and a usage badge counting half the clips.
/// Paths arrive spelled however the OS handed them over.
///
/// 🚨★★★**THE MODELS SPELL IT, NOT THE DOORS.** Every key the pool is
/// looked up by — [MediaAsset.path], `MediaReference.assetPath`,
/// `AudioClip.filePath` — passes through here in its constructor. It used
/// to be each door's job to pass a path through first, and a door that did
/// not (the cut folder's `C:\…\cut/A1.png`) put a second spelling in the
/// pool: the project's own copy, asked for in the pool's spelling, was not
/// found, and the original was read instead (audit 2026-09-24,
/// `carried-bytes-audit-0924` ②). A question asked with a path from
/// outside — a picker, a drop — still spells it here first.
String normalizedMediaPath(String path) => path.replaceAll('\\', '/');

/// Raster formats the tip/image decoders accept.
///
/// 🗣️유저 2026-12-06 (F-663): 「avif파일 임포트안되는데 임포트되는파일 최대한
/// 확장」. The engine's codec hands what its own decoders do not read to
/// the platform's — Windows Imaging Component, Apple's ImageIO, Android's
/// ImageDecoder (`engine/src/flutter/lib/ui/painting/
/// image_generator_registry.cc`, `android_shell_holder.cc`) — so `avif` to
/// `tiff` below decode where the device's platform reads them, and a device
/// whose platform does not refuses the file as it refuses any it cannot
/// decode. 🔬Surface Pro 11 (Windows 11), 12-08, through the engine: an
/// AVIF (200×200), a HEIC and a TIFF decode, and import. ↩️The list held
/// the formats every platform's engine reads alone until then, and an AVIF
/// was refused on a machine that reads it.
///
/// ⛔NOT `jxl` (유저 F-663-Q2, 2026-12-08 「jxl 을 뺀다」). Windows registers
/// a JPEG XL decoder that fails to start without the Store's extension
/// (🔬0x88982F8B, the Surface), Android reads none, Apple from iOS 17 and
/// macOS 14 — no platform opens one as it comes, and Q1 took only what
/// every platform opens or the app reads. ↩️It was listed that morning on
/// the decoder's registration alone.
///
/// `tga` is the app's to read where the platform's decoders do not
/// (`services/media/package_picture.dart`) — on Windows and Android — as a
/// `tif` is on Android and the Netpbm four are everywhere.
///
/// `psd`/`psb` are in here because the decoders read them THEMSELVES now
/// (`services/photoshop`), not because a platform codec grew a new format.
/// ⚠️`psd` reaches the Apple pickers through the `public.image` umbrella —
/// Apple declares `com.adobe.photoshop-image` and it conforms — but `psb`
/// has no system type, so it is imported in both Info.plists like `flac`.
///
/// A Photoshop document is an image kind: merged it IS one picture, and
/// expanding it into layers is a placement decision the import window
/// makes, not a different kind of asset.
const List<String> imageFileExtensions = [
  'png',
  'jpg',
  'jpeg',
  'webp',
  'bmp',
  'gif',
  'apng',
  'ico',
  'wbmp',
  'psd',
  'psb',
  'avif',
  'heic',
  'heif',
  'tif',
  'tiff',
  'tga',
  'pbm',
  'pgm',
  'ppm',
  'pnm',
];

/// Sound formats the audio conform can decode.
const List<String> audioFileExtensions = [
  'mp3',
  'wav',
  'm4a',
  'aac',
  'flac',
  'ogg',
];

/// Movie containers the media pool will register.
const List<String> videoFileExtensions = ['mp4', 'mov', 'avi', 'mkv', 'webm'];

/// The document format, a kind of its own.
const List<String> pdfFileExtensions = ['pdf'];

/// The asset kind [path]'s extension implies; null for unrecognized
/// extensions (the import sheet asks or refuses).
///
/// 🚨THE ONE SPELLING of which file is which kind: the pickers' lists
/// (`FileTypeGroups.poolMedia`) are these same four, so a file a picker
/// offers is a file this names a kind for. They were two spellings until
/// 2026-10-09 — this switch and the pickers' lists, agreeing by luck.
MediaAssetKind? mediaAssetKindForPath(String path) {
  final dot = path.lastIndexOf('.');
  if (dot == -1) {
    return null;
  }
  final extension = path.substring(dot + 1).toLowerCase();
  for (final (kind, extensions) in const [
    (MediaAssetKind.audio, audioFileExtensions),
    (MediaAssetKind.image, imageFileExtensions),
    (MediaAssetKind.video, videoFileExtensions),
    (MediaAssetKind.pdf, pdfFileExtensions),
  ]) {
    if (extensions.contains(extension)) {
      return kind;
    }
  }
  return null;
}

/// [path]'s file name: its last segment, of either separator style (the
/// model stays dart:io-free). What names a file WHERE IT LIES — a folder,
/// a file to find again or to write. A window, a message or a label about
/// the file shows it as the pool does ([mediaFileShownName]).
String mediaFileName(String path) {
  final segments = path.split(RegExp(r'[\\/]'));
  final name = segments.isEmpty ? path : segments.last;
  return name.isEmpty ? path : name;
}
/// The name of the folder [path] SITS IN: its second-to-last segment,
/// read in the one spelling [normalizedMediaPath] puts every path in. Null
/// when the path names nothing above itself. Or the folder [up] of them over
/// the file: the one that one sits in is 2.
///
/// ⛔Not `Directory(path).parent`, which answers with the PLATFORM's idea of
/// a separator — a path spelled `C:\a\b` read where `/` separates has no
/// parent at all, and the cut folder parse then handed `.` out as the
/// process name (Linux CI, 2026-09-21). One path, one spelling rule.
String? mediaParentFolderName(String path, {int up = 1}) {
  final segments = normalizedMediaPath(path)
      .split('/')
      .where((segment) => segment.isNotEmpty)
      .toList();
  return segments.length <= up ? null : segments[segments.length - 1 - up];
}


/// [path]'s file name split at its extension: the NAME a person reads and
/// renames, and the extension that stays the file's.
///
/// ONE split for every place that shows the two apart — the import window's
/// file table, whose rule this was (the name is what gets cut short when
/// room runs out, the extension never is), and the media pool (유저
/// 2026-09-12: 「풀에서 이름이랑 확장자 나누고 이름변경시 이름만 변경」). A
/// name whose only dot starts it (`.env`) has no extension.
({String name, String extension}) mediaFileNameParts(String path) {
  final file = mediaFileName(path);
  final dot = file.lastIndexOf('.');
  return dot > 0
      ? (name: file.substring(0, dot), extension: file.substring(dot))
      : (name: file, extension: '');
}

/// The name a pool entry starts with: its file's name WITHOUT the extension
/// ([mediaFileNameParts]) — and so the name a placement gives the rows it
/// makes and the dialogue on a sound's block.
///
/// 🚨REVERSES 2026-09-11 (라운드 6 확인 ③ 「대사 = 파일 이름(확장자 포함)」):
/// 유저 2026-09-12 「해당 이름 대로 레이어 이름이나 이름/대사 만들어진다」.
String mediaAssetDefaultName(String path) => mediaFileNameParts(path).name;

/// The name a placement of the file at [path] gives what it makes — the
/// layer, the new cut, a sound's dialogue — when [entry] is that file's pool
/// entry: the entry's own name, which a rename changed; for a file the pool
/// has not seen, the name it would start with. A placed PICTURE's row and
/// frame are what this name says of them (`pictureNamesOf`).
///
/// 🚨ONE answer for the landing and for the silhouette drawn while the file
/// hovers. Both rebuilt the name from the path, so a file renamed in the pool
/// was still placed under its file name.
String mediaAssetNameFor(MediaAsset? entry, String path) =>
    entry?.name ?? mediaAssetDefaultName(path);

/// How the file at [path] is SHOWN to a person — a window about it, a
/// message about it, a label — when [entry] is its pool entry: by the
/// entry's name, as the pool shows it (its extension stands in a column of
/// its own there, and the viewer and the reference popover never showed
/// it); a file the pool has not seen, by its file name.
///
/// 🗣️유저 2026-10-17 (F-376): 「미디어풀에서 이름바꾸고, 파일 타임라인등에
/// 배치할때 파일이름 표시되는게 다 바꾸기 전 이름임 … 법 통일하면서 해결」.
/// The placement named what it made by the pool ([mediaAssetNameFor]), and
/// the windows and messages about the file rebuilt its name from the path.
String mediaFileShownName(MediaAsset? entry, String path) =>
    entry?.name ?? mediaFileName(path);

/// Validates pool uniqueness: one entry per path.
void validateMediaAssetPaths(List<MediaAsset> assets) {
  final paths = <String>{};
  for (final asset in assets) {
    if (!paths.add(asset.path)) {
      throw ArgumentError.value(
        asset.path,
        'mediaAssets',
        'Media asset paths must be unique.',
      );
    }
  }
}

/// Immutable validated copy of [assets].
List<MediaAsset> immutableMediaAssetList(List<MediaAsset> assets) {
  validateMediaAssetPaths(assets);
  return frozenList(assets);
}
