import '../../core/progress_share.dart';
import '../../models/audio_clip.dart';
import '../../models/brush_frame_key.dart';
import '../../models/cel_pictures.dart';
import '../../models/conte/conte_ink_keys.dart'
    show conteHandwritingOfACopy, conteInkRowKey;
import '../../models/cut.dart';
import '../../models/cut_id.dart';
import '../../models/frame.dart';
import '../../models/frame_id.dart';
import '../../models/layer.dart';
import '../../models/layer_id.dart';
import '../../models/timeline_exposure.dart';
import '../../models/timeline_splice.dart';
import '../../services/brush_frame_store.dart';
import '../../services/command.dart' show WorkAhead;
import '../../services/editing/cut_duplicate_helpers.dart'
    show duplicateFrameContent;
import '../../services/editing/run_id_mint.dart' show mintConteInkId;
import '../../services/project_lookup.dart' show celBankLanesOfRow;
import 'session_roles.dart';

/// A run of cells re-cut as CELS OF ITS OWN: every distinct source cel the
/// run exposes is minted once, copied unnamed into [born], and the run is
/// rebuilt pointing at the new ids.
///
/// ONE kernel for the independent paste and the independent block
/// duplicate. They were the same twenty-five lines under two names, and
/// the second copy was the older one — it authored exposures for cels it
/// could not resolve, and it threw the minted map away, so the picture
/// never followed (see [carryBakedPictures]).
///
/// [from] is the places to look, IN ORDER: a caller with more than one
/// states its priority by the order it lists them. A source cel comes from
/// the FIRST place that holds it, and so do the sounds it carries.
///
/// 🚨One place per cel, not one list per kind (F-115). The places used to be
/// concatenated per kind — every cel, then every sound — and a cel's lookup
/// stopped at its first match while the sounds were collected from ALL of
/// them. A copy leaves its source on the row, so the source's sound was in
/// the row's list AND on the clipboard's: the pasted instance got it twice.
///
/// 🚨IT COMES OUT UNNAMED, and that is the point rather than an omission.
/// A cel's name is its IDENTITY inside the layer — the rename path REFUSES
/// a duplicate and offers to merge instead, which is this app's
/// 「같은 이름 = 같은 그림」 rule. Carrying the source's name would assert
/// the very link this verb exists to avoid, and do it behind that dialog's
/// back. A direction block's drawing is named by what the block says, so
/// its copy says it with neither end named (`linkNameOfWriting` — Q1's
/// note on I-72-direction-link: 「디렉션도 시작이름 끝이름만 없음으로
/// 태어나게」).
///
/// ↩️…where the name IS the row's identity ([namesAreIdentity], the kind's
/// `celNameIsIdentity`). On an SE row it is the entry's dialogue, which the
/// rename lets repeat, so the copy keeps it — and the SOUND linked to the
/// source instance comes along as a sound of the new one (F-115, 유저
/// 2026-09-12: 「내용은 이름/대사/링크된 오디오 등 모든 정보가 똑같음」).
({
  TimelineClipRow clip,
  List<Frame> born,
  List<AudioClip> bornSounds,
  Map<FrameId, FrameId> minted,
})
mintIndependentClip({
  required TimelineClipRow clip,
  required List<({List<Frame> cels, List<AudioClip> sounds})> from,
  required bool namesAreIdentity,
  required FrameId Function() mint,
}) {
  final born = <Frame>[];
  final bornSounds = <AudioClip>[];
  final minted = <FrameId, FrameId>{};
  final exposures = <int, TimelineExposure>{};
  for (final entry in clip.exposures.entries) {
    final sourceId = entry.value.frameId;
    if (sourceId == null) {
      continue;
    }
    final place = from
        .where((place) => place.cels.any((frame) => frame.id == sourceId))
        .firstOrNull;
    final source = place?.cels.firstWhere((frame) => frame.id == sourceId);
    if (place == null || source == null) {
      // ⛔An exposure with no cel behind it is the damage itself. Drop the
      // cell rather than author a reference nothing can resolve — an empty
      // cell is a state the row already knows how to be.
      continue;
    }
    final newId = minted.putIfAbsent(sourceId, () {
      // 🚨Through the MINT. An id formatted without advancing the count
      // (`nextFrameId`, gone since 2026-09-26) made two independent pastes
      // inside one clock tick the SAME cel — which is not "two cels that
      // look alike", it is one cel exposed twice, and the import round
      // already paid for that lesson once. A band paste makes that risk
      // ROUTINE: every swept row mints in the same tick as its neighbours.
      final id = mint();
      final copy = duplicateFrameContent(frame: source, newFrameId: id);
      born.add(namesAreIdentity ? copy.copyWith(name: null) : copy);
      for (final sound in place.sounds) {
        if (sound.frameId == sourceId) {
          bornSounds.add(sound.copyWith(frameId: id));
        }
      }
      return id;
    });
    exposures[entry.key] = entry.value.copyWith(
      frameId: newId,
      instruction: namesAreIdentity
          ? () => entry.value.instruction?.unnamed
          : null,
    );
  }
  return (
    clip: clip.withExposures(exposures),
    born: born,
    bornSounds: bornSounds,
    // 🚨★★★WHICH CEL CAME FROM WHICH — the picture needs it.
    //
    // ⛔`duplicateFrameContent` deep-copies `strokes`, and for a while that
    // read like 「the copy owes the source nothing」. It does not copy the
    // PICTURE: pixels live in `brushFrameStore` under a key that carries
    // the frame ID, so a minted cel resolves to an empty surface.
    // 유저 (F-62): 「프레임 복사후 독립붙여넣기시, **그림이 복제되지않음**」.
    //
    // The caller carries the baked surfaces across it after the splice.
    minted: minted,
  );
}

/// How the drawings of a clip placed on a row relate to the ones it was
/// copied from ([placedClipFor]).
enum ClipLanding {
  /// The SAME drawings, exposed again — 「링크」 on the row they belong to.
  sameDrawings,

  /// Drawings of the row's own that keep their NAMES — 「링크」 on any other
  /// row (I-71, [placedClipFor]).
  sameNames,

  /// Drawings of the row's own, and of no name — 「독립」.
  ownDrawings,
}

/// The drawings [layer] already holds under the names [row]'s drawings
/// carry — each of the clip's named drawings, to the one of [layer]'s that
/// answers to its name. What a [ClipLanding.sameNames] placing JOINS, and
/// what the linked paste asks about before it writes (I-71).
///
/// The names are compared as the rename compares them
/// ([TimelineController.nameConflicts] — a stored name, whole), and a
/// drawing of no name joins nothing: 「이름없으면 독립적인거니까」.
Map<FrameId, FrameId> drawingsHeldUnderTheNamesOf(
  Layer layer,
  ({TimelineClipRow clip, List<Frame> cels}) row,
) => celsHeldUnderTheirNames(layer.frames, celsShownIn(row));

/// The cels of [row] its clip shows.
List<Frame> celsShownIn(({TimelineClipRow clip, List<Frame> cels}) row) {
  final shown = {
    for (final exposure in row.clip.exposures.values) ?exposure.frameId,
  };
  return [
    for (final cel in row.cels)
      if (shown.contains(cel.id)) cel,
  ];
}

/// Whether [row] wears the names [cels] carry: a direction row the names
/// its blocks write ([isWrittenDrawingName]), every other row the names a
/// hand gives. A name worn elsewhere means no drawing there — a direction
/// copy's on a drawing row, a drawing copy's on a direction row.
bool wearsNamesOf(Layer row, Iterable<Frame> cels) => cels.every(
  (cel) =>
      cel.name == null ||
      isWrittenDrawingName(cel.name) == row.kind.spansRideBlocks,
);

/// The drawings of [bank] already answering to the names [cels] carry —
/// each named cel to the one of [bank]'s that holds its name. The question
/// a cel arriving on a row asks, pasted ([drawingsHeldUnderTheNamesOf]) or
/// moved there (F-413).
Map<FrameId, FrameId> celsHeldUnderTheirNames(
  Iterable<Frame> bank,
  Iterable<Frame> cels,
) {
  // A name is held ONCE on a row whose names are identities, so which
  // holder a second would be is not a question this has to answer.
  final holders = <String, FrameId>{
    for (final frame in bank) ?frame.name: frame.id,
  };
  return {for (final cel in cels) cel.id: ?holders[cel.name]};
}

/// What one step brings to each row's bank, told row by row as it goes: a
/// row's names are its bank's, which the rows linked with it share, so a cel
/// come to one of them stands under its name for the next.
///
/// ↩️Each row was asked for what it held before the step alone: two drawings
/// of one name moved onto two linked rows, or pasted there, were both taken
/// in, and the bank had two of the name (서피스 01-02).
class BanksAsTheyFill {
  BanksAsTheyFill(this._project);

  final ProjectAccess _project;
  final Map<LayerId, List<Frame>> _came = {};

  /// [cels] came to [row] — but those [joining] one already there.
  void came(
    LayerId row,
    Iterable<Frame> cels, {
    Map<FrameId, FrameId> joining = const {},
  }) => (_came[row] ??= []).addAll([
    for (final cel in cels)
      if (!joining.containsKey(cel.id)) cel,
  ]);

  /// What came to [row]'s bank on the rows linked with it — a step asks a
  /// row once, before its own come.
  List<Frame> cameTo(LayerId row) => _came.isEmpty
      ? const []
      : [
          for (final linked in celBankLanesOfRow(
            _project.repository.requireProject(),
            row,
            standing: _project.activeCutId,
          ).rows)
            ...?_came[linked],
        ];

  /// [row] as the next cel to come finds it.
  Layer filled(Layer row) => switch (cameTo(row.id)) {
    [] => row,
    final came => row.copyWith(frames: [...row.frames, ...came]),
  };
}

/// WHAT A CLIP BECOMES WHEN IT LANDS ON [layer] — the linked branch and
/// the independent one, side by side, so a paste asks once per row, and a
/// block duplicate — a paste of the block beside itself — asks the same.
///
/// Split out of `FrameClipboard._pasteRun` when the paste learned the band:
/// the independent branch mints PER LAYER, so the arithmetic stopped being
/// something one row could keep inline. It sits HERE rather than on the
/// clipboard because it holds no clipboard state — [row] is the board's
/// row, [ids] is the caller's id source — and because the two functions
/// it is the sibling of already live in this file.
///
/// [row] is the clip AND the cels and sounds it carries as ONE argument,
/// because a board row that lost them is not a row this can place.
///
/// 🚨EVERY BLOCK IT PLACES WRITES ON THE CONTE UNDER AN ID OF ITS OWN,
/// linked or not ([conteHandwritingOfACopy]; [handwriting] says which
/// handwriting each starts as a copy of): a link shares a drawing, and the
/// handwriting is the block's (유저 2026-09-25, conte-drawing-target: blocks
/// of the same name are not linked).
({
  TimelineClipRow clip,
  List<Frame> born,
  List<AudioClip> bornSounds,
  Map<FrameId, FrameId> minted,
  Map<String, String> handwriting,
})
placedClipFor({
  required Layer layer,
  required ({TimelineClipRow clip, List<Frame> cels, List<AudioClip> sounds})
  row,
  required ClipLanding landing,
  required FrameIds ids,
}) {
  FrameId mint() => ids.mintFrameId(layer.id);
  final placed = switch (landing) {
    ClipLanding.ownDrawings => _independentClipOf(layer, row, mint),
    ClipLanding.sameNames => _namedClipOf(layer, row, mint),
    ClipLanding.sameDrawings => (
      clip: row.clip,
      born: [
        // A 잘라내기 orphaned the cels it lifted, so the layer no longer
        // holds them; the clipboard does. Bringing back the SAME id is
        // what makes cut-then-paste-back a move rather than a deletion —
        // and re-adding only what is missing keeps a plain copy from
        // duplicating anything.
        for (final cel in row.cels)
          if (!layer.frames.any((frame) => frame.id == cel.id)) cel,
      ],
      bornSounds: const <AudioClip>[],
      minted: const <FrameId, FrameId>{},
    ),
  };
  final written = conteHandwritingOfACopy(
    placed.clip.exposures,
    mintConteInkId,
  );
  return (
    clip: placed.clip.withExposures(written.exposures),
    born: placed.born,
    bornSounds: placed.bornSounds,
    minted: placed.minted,
    handwriting: written.copies,
  );
}

/// [row] landing on [layer] — a row it was NOT copied from — with its
/// drawings' names kept: the linked paste across rows.
///
/// 🗣️I-71 (유저 2026-10-05): 「그 외에도 그냥 다른레이어에 붙여넣을때
/// 독립붙여넣기밖에 안되는데, 링크붙여넣기 가능하게. 동작은 말한대로 이름
/// 유지되는붙여넣기. 해당행동시 기존에 이름 존재한다면 링크시킬지 묻는것도
/// 띄우고」.
///
/// A link is 「the same drawing exposed again」, and a drawing belongs to its
/// row — on another row there is no same drawing to expose. What crosses is
/// the NAME, a drawing's identity inside a row (「같은 이름 = 같은 그림」):
///
/// • a name [layer] already holds — the block shows the drawing [layer] HAS
///   under it ([drawingsHeldUnderTheNamesOf]); nothing is born, and the
///   copied picture is not brought. The caller asked first.
/// • a name it does not — a drawing of [layer]'s own is born wearing it.
/// • no name — a drawing of its own and of no name, as 독립 lays it: with no
///   identity there is nothing to carry.
({
  TimelineClipRow clip,
  List<Frame> born,
  List<AudioClip> bornSounds,
  Map<FrameId, FrameId> minted,
})
_namedClipOf(
  Layer layer,
  ({TimelineClipRow clip, List<Frame> cels, List<AudioClip> sounds}) row,
  FrameId Function() mint,
) {
  final held = drawingsHeldUnderTheNamesOf(layer, (
    clip: row.clip,
    cels: row.cels,
  ));
  final own = mintIndependentClip(
    clip: row.clip.withExposures({
      for (final MapEntry(key: index, value: exposure)
          in row.clip.exposures.entries)
        if (!held.containsKey(exposure.frameId)) index: exposure,
    }),
    from: [(cels: row.cels, sounds: row.sounds)],
    // The names are what this landing keeps.
    namesAreIdentity: false,
    mint: mint,
  );
  return (
    clip: row.clip.withExposures({
      for (final MapEntry(key: index, value: exposure)
          in row.clip.exposures.entries)
        if (held[exposure.frameId] case final holder?)
          index: exposure.copyWith(frameId: holder),
      ...own.clip.exposures,
    }),
    born: own.born,
    bornSounds: own.bornSounds,
    minted: own.minted,
  );
}

/// [row] minted as cels of [layer]'s own ([mintIndependentClip]).
({
  TimelineClipRow clip,
  List<Frame> born,
  List<AudioClip> bornSounds,
  Map<FrameId, FrameId> minted,
})
_independentClipOf(
  Layer layer,
  ({TimelineClipRow clip, List<Frame> cels, List<AudioClip> sounds}) row,
  FrameId Function() mint,
) {
  // 🚨[row]'S CELS ARE THE PLACE TO LOOK — the only one: the board's for a
  // paste, the row's own for a duplicate, whose source stands beside it.
  //
  // For a paste the board was the SECOND place, after the row, and after a
  // 잘라내기 already the only one (유저 #3, 2026-08-14): a cut orphans the
  // cels it lifted,
  // so they are gone from `layer.frames` by the time this runs. Reading
  // only the layer found nothing, minted an id anyway, and authored an
  // exposure pointing at a cel that does not exist: a white block, `?`
  // where the name goes, and every verb that resolves the cel refusing —
  // 「완전한 버그상태」. A band paste then reached rows the clip never came
  // from, where the row misses the source every time.
  //
  // ↩️And a copy from ANOTHER PROJECT (I-7) made the row-first order WRONG
  // rather than empty: that project's ids were minted there, so a cel of
  // THIS row can carry the very id that was copied — and asked first, the
  // row answered with its own drawing, its own name and its own sound for
  // the one on the board. The board holds every cel its clip points at, as
  // they were when copied (F-161), so it is the whole answer.
  return mintIndependentClip(
    clip: row.clip,
    from: [(cels: row.cels, sounds: row.sounds)],
    namesAreIdentity: layer.kind.celNameIsIdentity,
    mint: mint,
  );
}

/// 🚨★★★A COPY BRINGS ITS PICTURES: each of [sources] that shows one has
/// it stored under the key its copy is kept by ([keyOfCopy]) — a cel's
/// picture, a block's handwriting on a sheet — with what is told of it
/// ([BrushFrameStore.storeCopiedPicture]), and one without is skipped.
///
/// ⚠️Surfaces are IMMUTABLE with structural tile sharing, so storing the
/// same object under the new key IS the copy — the same reasoning
/// `UnlinkLayerCommand` states where it forks a linked member's cels.
///
/// ⛔ONE law for every copy: the pictures a pasted or duplicated cel shows
/// ([carryBakedPictures]), the handwriting a copied block writes under an
/// id of its own ([carryConteHandwriting]) and a duplicated cut's sheets'
/// writing (`CutVerbs`) were three loops saying it when the third arrived
/// (2026-09-26).
///
/// [sourceKey] is the key a source has in [store], where it has one: a copy
/// that stores the very surface that key holds shows its source's pictures
/// from the frame it is made (F-275).
void carryPictures<S>({
  required BrushFrameStore store,
  required Iterable<S> sources,
  required CopiedPicture? Function(S source) pictureOf,
  required BrushFrameKey? Function(S source) keyOfCopy,
  BrushFrameKey? Function(S source)? sourceKey,
}) {
  for (final source in sources) {
    final picture = pictureOf(source);
    final key = keyOfCopy(source);
    if (picture != null && key != null) {
      store.storeCopiedPicture(key, picture, source: sourceKey?.call(source));
    }
  }
}

/// 🚨★★★AND THE PICTURES COME WITH THEM (F-62) — [carryPictures], said of
/// the cels a copy minted.
///
/// ⛔A LINKED paste or duplicate copies nothing on purpose: it points the
/// new exposures at the cels that already exist, which is what 「링크」
/// means. [minted] is empty there, so this loop is the independent branch
/// only without a second flag saying so.
///
/// ⚠️AFTER the splice, not before: the born cels have to be in the layer
/// for the key to name something the app will read back.
///
/// [pictureOf] is a paste's own snapshot (F-161): its source may be in
/// another cut, drawn over since, or cut away. A copy made beside its source
/// takes the picture through the store instead ([copyBakedPictures]).
void carryBakedPictures({
  required ProjectAccess project,
  required BrushFrameStore store,
  required Cut cut,
  required LayerId to,
  required Map<FrameId, FrameId> minted,
  required CopiedPicture? Function(PictureId source) pictureOf,
}) => carryPictures(
  store: store,
  sources: [
    for (final MapEntry(key: source, value: copy) in minted.entries)
      for (final picture in _picturesCopiedTo(project, cut, to, copy))
        (picture.of(source), picture),
  ],
  // 🚨A picture is kept at ITS CUT's canvas size, or its cel opens BLANK
  // and the first stroke saves the blank over it — the D5 loss the load
  // heal exists for (`_healStaleCelSizes`). A copy can come from a cut,
  // or a project (I-7), of another size. It keeps its canvas numbers,
  // as a pasted layer's transform does (`LayerCopyPayload.transformTrack`
  // — 「the numbers travel」).
  pictureOf: (minted) => pictureOf(minted.$1)?.laidOn(cut.canvasSize),
  keyOfCopy: (minted) => project.brushFrameKeyForCut(cut, to, minted.$2),
  // A cel pasted on its own row, its source not drawn over since, is its
  // source's picture as it stands; one pasted from anywhere else is only
  // stored.
  sourceKey: (minted) => project.brushFrameKeyForCut(cut, to, minted.$1),
);

/// 🚨★★★A COPY MADE BESIDE ITS SOURCE TAKES THE PICTURE THROUGH THE STORE
/// ([BrushFrameStore.copyCel]): each cel [minted] names, from [from]'s row
/// to [to]'s, laid to [to]'s canvas — in the tier the store keeps the
/// source in. A duplicated block, row, cut and timeline, and 링크 독립's
/// fork of a cel and of its attach rows' mirrors.
///
/// 🗣️Card `timeline-copy-thaws-every-cel` (유저 2026-11-04: 「FU파일에서
/// 타임라인복제해서 사용하려하는데, 메모리가 3000mb까지 폭증」): these read
/// the store's picture as a use and stored it ([carryBakedPictures]), so
/// every cel kept in the saved file or parked in the room thawed hot to be
/// copied.
///
/// ⚠️AFTER the splice, as [carryBakedPictures] is.
void copyBakedPictures({
  required ProjectAccess project,
  required BrushFrameStore store,
  required Map<FrameId, FrameId> minted,
  required ({Cut cut, LayerId row}) from,
  required ({Cut cut, LayerId row}) to,
}) {
  for (final MapEntry(key: source, value: copy) in minted.entries) {
    for (final picture in _picturesCopiedTo(project, to.cut, to.row, copy)) {
      store.copyCel(
        project.brushFrameKeyForCut(from.cut, from.row, picture.of(source)),
        project.brushFrameKeyForCut(to.cut, to.row, picture),
        canvasSize: to.cut.canvasSize,
      ).forGood();
    }
  }
}

/// The pictures the cel [copy] of [row] in [cut] holds, as many as its
/// source did when it was copied — read off the copy as the project lists
/// it by now: the splice put it there, and its source may be gone.
Iterable<PictureId> _picturesCopiedTo(
  ProjectAccess project,
  Cut cut,
  LayerId row,
  FrameId copy,
) => picturesOfCelOn((project.cutById(cut.id) ?? cut).layers.byId(row), copy);

/// The panels [row]'s 겸용 copies were born showing its pictures in
/// ([panels]: each panel, and the cel of [row] whose picture it is —
/// `AddLayerCommand.picturedPanels`), given those pictures — once the door
/// has laid them, a copy beside its source ([copyBakedPictures]). Every
/// panel is a cel of the bank [row] holds in its cut, the first of its link
/// group. 🗣️I-120-Q29: an import bakes a row's pictures, and a paste copies
/// them, after the row and its copies are in.
void givePanelsTheirPictures({
  required ProjectAccess project,
  required BrushFrameStore store,
  required ({Cut cut, LayerId row}) row,
  required Map<FrameId, FrameId> panels,
}) {
  for (final MapEntry(key: panel, value: picture) in panels.entries) {
    copyBakedPictures(
      project: project,
      store: store,
      minted: {picture: panel},
      from: row,
      to: row,
    );
  }
}

/// The pictures [cels] show as they are NOW, each under the key [keyOf]
/// names — what a copy takes BY VALUE (F-161): a paste may land in another
/// cut, or another project (I-7), whose store has no picture under the
/// source's key, and a source drawn over or cut away after the copy is not
/// what was copied.
///
/// ⚠️Surfaces are immutable with structural tile sharing, so holding one is
/// holding a reference, not a second set of pixels — until the source is
/// drawn over, when the copy keeps the tiles it took.
///
/// 🚨★A CEL WHOSE PICTURE WOULD NOT READ STOPS THE COPY
/// ([BrushFrameStore.pictureForACopy] throws [CelUnreadableNow]) — a
/// 잘라내기 before it lifts a cel. ↩️Taken for none till 2026-12-16, it was
/// left out of the clip, and pasted as an empty cel; a 잘라내기 then
/// lifted the original — the picture nowhere but in the undo (card
/// an-edit-can-start-from-an-empty-cel-when-its-room-file-misses-a-read,
/// 검증/메인PC's reading, 관제: 「③에서 잘라내기를 맨 앞에」).
Map<PictureId, CopiedPicture> picturesShownBy({
  required BrushFrameStore store,
  required Iterable<Frame> cels,
  required BrushFrameKey Function(PictureId picture) keyOf,
}) => {
  for (final cel in cels)
    for (final picture in picturesOf(cel))
      picture: ?store.pictureForACopy(keyOf(picture)),
};

/// A drawing a copy reads the picture of ([picturesShownBy]): the cut it is
/// read in, its row there, and its cel.
typedef DrawingShown = ({Cut cut, LayerId row, FrameId cel});

/// The pictures [drawings] show, each under the key [keyOf] names, thawed
/// AHEAD on a worker ([BrushFrameStore.thawAhead]) and each telling its
/// share as it lands (🗣️F-615) — so the copy that reads them
/// ([picturesShownBy]) finds them thawed, and stands behind the wait window
/// where it froze on the UI thread.
///
/// 🔬S5_BA: a copy of a range of 346 drawings read them on the UI thread in
/// 1.3 s, and a 잘라내기 in 1.7 s; the second press found them thawed
/// (12 ms).
WorkAhead picturesShownAhead({
  required BrushFrameStore store,
  required Iterable<DrawingShown> drawings,
  required BrushFrameKey Function(Cut cut, LayerId row, PictureId picture)
  keyOf,
}) {
  final shown = drawings.toList();
  return (report) async {
    final thawed = [
      for (final (:cut, :row, :cel) in shown)
        for (final picture in picturesOfCelOn(cut.layers.byId(row), cel))
          store.thawAhead(
            keyOf(cut, row, picture),
            canvasSize: cut.canvasSize,
          ),
    ];
    for (final (index, thaw) in thawed.indexed) {
      await thaw;
      report(doneShare(index + 1, thawed.length));
    }
  };
}

/// 🚨AND THE HANDWRITING COMES WITH THEM: a copied block starts with the
/// handwriting its source had on the conte, under the id it was given
/// ([placedClipFor]'s `handwriting`), in [cut] — 유저 2026-09-26 (cut-
/// duplicate-sheet-ink-Q1) 「복제는 전부 복사」: the same, and from there
/// on apart. [carryPictures], said of the blocks a copy wrote anew.
///
/// ⚠️Stored as it is: a row plane's surface is the sheet body's whatever
/// the cut's canvas, so there is nothing to fit, unlike a picture.
void carryConteHandwriting({
  required BrushFrameStore store,
  required CutId cut,
  required Map<String, String> copies,
  required CopiedPicture? Function(String inkId) handwritingOf,
}) => carryPictures(
  store: store,
  sources: copies.entries,
  pictureOf: (copy) => handwritingOf(copy.value),
  keyOfCopy: (copy) => conteInkRowKey(cut, copy.key),
);

/// [carryConteHandwriting] for a copy made beside its source — a duplicated
/// block or row: each copied block's handwriting through the store
/// ([BrushFrameStore.copyCel]) at the size it is kept at, so none kept
/// thaws ([copyBakedPictures]'s reason).
void copyConteHandwriting({
  required BrushFrameStore store,
  required CutId cut,
  required Map<String, String> copies,
}) {
  for (final MapEntry(key: copy, value: source) in copies.entries) {
    store
        .copyCel(conteInkRowKey(cut, source), conteInkRowKey(cut, copy))
        .forGood();
  }
}

/// The handwriting the blocks of [exposures] show on [cut]'s conte as it is
/// NOW, by each block's id — what a copy takes BY VALUE, for
/// [picturesShownBy]'s reason, and stopped as it is by one that would not
/// read.
Map<String, CopiedPicture> conteHandwritingShownBy({
  required BrushFrameStore store,
  required CutId cut,
  required Iterable<TimelineExposure> exposures,
}) => {
  for (final exposure in exposures)
    if (exposure.memo?.inkId case final inkId? when inkId.isNotEmpty)
      inkId: ?store.pictureForACopy(conteInkRowKey(cut, inkId)),
};
