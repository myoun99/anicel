import '../../models/brush_frame_key.dart';
import '../../models/cut_id.dart';
import '../../models/frame.dart';
import '../../models/frame_id.dart';
import '../../models/layer.dart';
import '../../models/layer_kind.dart';
import '../../models/layer_link_registry.dart';
import '../../models/project.dart';
import '../commands/convert_to_linked_cut_plan.dart'
    show LayerMergeResolution, partnersByOrigin;
import '../commands/link_mirror.dart' show linkedSiblingsOf;
import '../editing/links_without_cuts.dart' show CelRekey;
import '../editing/rows_being_linked.dart';
import '../editing/run_id_mint.dart' show mintFrameId;

/// A project whose direction rows were linked as it opened
/// ([projectWithItsDirectionRowsLinked]): the project, the cels that move
/// to the bank their row joined, and the cels of pictures another cut's row
/// holds already.
typedef DirectionRowsLinked = ({
  Project project,
  List<CelRekey> rekeys,
  Set<BrushFrameKey> superseded,
});

/// [project], read from a file of a format before 43, with the direction
/// rows of its 겸용 cuts linked as every other row of theirs is — and null
/// where there is none to link.
///
/// 🗣️F-744 (유저 2026-12-22): 「겸용컷 디렉션레이어가 링크안되있음.」 Until
/// v43 a direction row was made anew in each 겸용 cut and linked nowhere, so
/// a file from before holds its 겸용 cuts with the rows apart. ⚠️Once, by
/// the file's format: a row a person has made independent since stays so.
///
/// Rows pair as a 겸용 변경 pairs them ([partnersByOrigin]: by name) and are
/// linked by its own code ([RowsBeingLinked]), the first of the cuts in the
/// track's order the origin. A direction row one of the cuts lacks is not
/// made there: 겸용 변경 does that, pressed.
///
/// 🚨NOTHING DRAWN IS LET GO OF — a 겸용 변경 says which of the target's
/// drawings the origin's replace, and nobody is asked here. Of two drawings
/// that say the same ([Frame.name] — what their blocks say names them), a
/// picture either cut alone holds is the one drawing's; two that hold the
/// very same picture are one ([samePicture] — a 겸용 pasted with its timing
/// copied them); and two that hold different ones stay two.
DirectionRowsLinked? projectWithItsDirectionRowsLinked(
  Project project, {
  required bool Function(BrushFrameKey cel) shows,
  required bool Function(BrushFrameKey a, BrushFrameKey b) samePicture,
}) {
  if (project.linkRegistry.groups.isEmpty) {
    return null;
  }
  final linking = _DirectionRows(project, shows, samePicture);
  final seen = <CutId>{};
  for (final track in project.tracksOfEveryTimeline) {
    for (final cut in track.cuts) {
      if (!seen.add(cut.id)) {
        continue;
      }
      for (final sibling in linkedSiblingsOf(cut, project)) {
        if (seen.add(sibling)) {
          linking.link(cut.id, sibling);
        }
      }
    }
  }
  return linking.done();
}

class _DirectionRows {
  _DirectionRows(this._project, this._shows, this._samePicture);

  final Project _project;
  final bool Function(BrushFrameKey cel) _shows;
  final bool Function(BrushFrameKey a, BrushFrameKey b) _samePicture;

  late final RowsBeingLinked _rows = RowsBeingLinked(_project);

  /// The link table with every pair linked so far.
  late LayerLinkRegistry _linked = _project.linkRegistry;
  final _superseded = <BrushFrameKey>{};

  /// The cel each picture moved so far lies under in the file, by where it
  /// is moved to.
  final _movedFrom = <BrushFrameKey, BrushFrameKey>{};

  /// Links the direction rows of [into] to those of [from] they pair with.
  void link(CutId from, CutId into) {
    // Asked of the table as it is by now: a pair brings its rows' whole
    // families, and a twin beside one of them came with it.
    bool linked(Layer origin, Layer target) =>
        _linked
            .groupOf(cutId: into, layerId: target.id)
            ?.contains(cutId: from, layerId: origin.id) ??
        false;
    final origins = _directionRowsOf(from);
    final partners = partnersByOrigin(
      origins: origins,
      targets: _directionRowsOf(into),
      alreadyLinked: linked,
    );
    for (final Layer(:id) in origins) {
      final origin = _rows.of(from).byId(id)!;
      final target = partners[id];
      if (target == null || linked(origin, target)) {
        continue;
      }
      _linked = _linked.copyWith(
        groups: _rows.linkPair(
          _linked.groups,
          origin: (from: from, origin: origin),
          target: (into: into, target: target),
          resolution: _losingNothing(from, origin, into, target),
          // A name of the row's own, so the file opens to the same links
          // each time until it is saved.
          plannedGroupId: 'link-${id.value}',
        ),
      );
    }
  }

  List<Layer> _directionRowsOf(CutId cut) => [
    for (final layer in _rows.of(cut))
      if (layer.kind == LayerKind.instruction) layer,
  ];

  /// How [target]'s drawings join [origin]'s bank with every picture kept.
  LayerMergeResolution _losingNothing(
    CutId from,
    Layer origin,
    CutId into,
    Layer target,
  ) {
    final registry = _project.linkRegistry;
    final originSide = _rows.sideOf(from);
    final targetSide = _rows.sideOf(into);
    BrushFrameKey inBank(FrameId drawing) => registry.canonicalCelKey(
      _rows.celKeyOf(originSide, origin.id, drawing),
    );
    final retargeted = <FrameId, FrameId>{};
    final joining = <FrameId>[];
    final joiningUnder = <FrameId, FrameId>{};
    final handedOver = <FrameId, FrameId>{};
    void takesOver(BrushFrameKey picture, FrameId drawing, FrameId into) {
      handedOver[drawing] = into;
      _movedFrom[inBank(into)] = picture;
    }

    for (final Frame(id: drawing, :name) in target.frames) {
      final key = registry.canonicalCelKey(
        _rows.celKeyOf(targetSide, target.id, drawing),
      );
      final picture = _shows(key) ? key : null;
      final self = origin.frameById(drawing) != null;
      final alike = [
        if (self)
          drawing
        else if (name != null)
          for (final frame in origin.frames)
            if (frame.name == name) frame.id,
      ];
      final one = _theOneOf(alike, picture, inBank);
      if (one != null) {
        if (!self) {
          retargeted[drawing] = one;
        }
        if (picture != null) {
          if (_pictureAt(inBank(one)) == null) {
            takesOver(picture, drawing, one);
          } else {
            _superseded.add(picture);
          }
        }
        continue;
      }
      joining.add(drawing);
      var under = drawing;
      if (self) {
        // One id on both sides — a 동기컷's rows were copied whole — and a
        // picture drawn on each: the second takes an id of its own.
        under = retargeted[drawing] = joiningUnder[drawing] = mintFrameId(
          origin.id,
        );
      }
      if (picture != null) {
        _movedFrom[inBank(under)] = picture;
      }
    }
    return LayerMergeResolution(
      originLayerId: origin.id,
      targetLayerId: target.id,
      retargetedFrameIds: retargeted,
      joiningFrameIds: joining,
      joiningUnder: joiningUnder,
      picturesHandedOver: handedOver,
    );
  }

  /// Which of [alike], the origin's drawings that say what one of the
  /// target's does, that one IS: the one holding its very [picture], else
  /// one holding none — any of them where it holds none itself. Null where
  /// each holds another picture.
  FrameId? _theOneOf(
    List<FrameId> alike,
    BrushFrameKey? picture,
    BrushFrameKey Function(FrameId drawing) inBank,
  ) {
    if (picture == null) {
      return alike.firstOrNull;
    }
    FrameId? bare;
    for (final drawing in alike) {
      final held = _pictureAt(inBank(drawing));
      if (held == null) {
        bare ??= drawing;
      } else if (_samePicture(held, picture)) {
        return drawing;
      }
    }
    return bare;
  }

  /// The cel of the file that holds what [bank]'s address holds by now —
  /// null for none.
  BrushFrameKey? _pictureAt(BrushFrameKey bank) =>
      _movedFrom[bank] ?? (_shows(bank) ? bank : null);

  DirectionRowsLinked? done() {
    if (identical(_linked, _project.linkRegistry)) {
      return null;
    }
    return (
      project: _project
          .withTracksOfEveryTimeline(
            (tracks) => [
              for (final track in tracks)
                track.copyWith(
                  cuts: [
                    for (final cut in track.cuts)
                      switch (_rows.layersByCut[cut.id]) {
                        final layers? => cut.copyWith(layers: layers),
                        null => cut,
                      },
                  ],
                ),
            ],
          )
          .copyWith(linkRegistry: _linked),
      // A drawing nobody drew on has no cel to move: a file that holds only
      // those opens as it was saved.
      rekeys: [
        for (final move in _rows.rekeys)
          if (_shows(move.$1)) move,
      ],
      superseded: _superseded,
    );
  }
}
