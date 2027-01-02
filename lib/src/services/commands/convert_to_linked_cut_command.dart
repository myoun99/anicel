import '../../models/attached_layer_resolve.dart'
    show
        attachGroupBaseOf,
        attachGroupSideOf,
        isAttachedLayer,
        newAttachedRowIndex;
import '../../models/attached_placement.dart';
import '../../models/cel_pictures.dart';
import '../../models/cut.dart';
import '../../models/cut_id.dart';
import '../../models/frame_id.dart';
import '../../models/layer.dart';
import '../../models/layer_folder.dart' show LayerFolderQueries;
import '../../models/layer_id.dart';
import '../../models/layer_link_registry.dart';
import '../../models/project.dart';
import '../brush_frame_store.dart';
import '../command.dart';
import '../editing/default_layer_helpers.dart';
import '../editing/rows_being_linked.dart';
import '../project_lookup.dart';
import '../project_tree_editor.dart';
import '../project_repository.dart';
import 'convert_to_linked_cut_plan.dart';
import 'link_group_parts.dart' show LinkPartCopies, LinkPartCopy;
import 'link_mirror.dart' show linkedCutSiblings, mirroredSeat;
import 'linked_cut_field_command.dart' show withLinkedCutFieldsOf;
import 'one_key_a_name.dart' show withOneKeyAName;

/// The cut a union copy's row comes from, and the one it goes into.
typedef _Sides = ({LinkingSide from, LinkingSide into});

/// The ids planned for a union copy: its own, and the fresh panel of one
/// born covering its cut (F-99).
typedef _PlannedCopy = ({LayerId copyId, FrameId? panel});

/// 겸용 변경 (L2b): links [targetCutId] to [originCutId] AFTER both were
/// drawn — the "타이밍까지 통째 겸용 = 복제→변경" path and the standalone
/// convert. Matches drawing layers by name and merges their banks with
/// **원본 승리**: conflicting target cels are superseded by the origin's;
/// unique target cels JOIN the shared bank; one-side-only layers UNION
/// into the other with empty timelines (완전 미러). The target's timeline
/// numbers stay put — only the pictures link ("겸용 설정은 그림만 잇는다").
///
/// The origin's other 겸용 siblings take the rows the origin takes in from
/// the target the same way, each its own copy linked with them, and the
/// target's siblings the rows the target takes in; a target 겸용 already
/// brings its family into the origin's (F-398).
///
/// The family it makes is one answer for the fields a 겸용 pair shares —
/// the guides, the colour label, the sheet, the conte room, the fixed lines
/// and the staff — and the answer is the origin's, as a 겸용 made of it
/// starts with them ([withLinkedCutFieldsOf]). 🗣️유저 2026-12-17 04:37
/// (a-duplicated-or-pasted-cut-drops-its-drawing-guides-Q1 = a): 「원본
/// 것으로 (그림처럼 원본 승리)」. ↩️Each cut kept its own until the next edit
/// of one of them wrote them all.
///
/// Undo is snapshot-based: every changed layer's before-state, the
/// registry, the joined-cel rekeys, and the union-copy ids — restored in
/// reverse. One undo step for the whole conversion.
class ConvertToLinkedCutCommand implements Command {
  ConvertToLinkedCutCommand({
    required this.repository,
    required this.brushFrameStore,
    required this.originCutId,
    required this.targetCutId,
    this.known = const {},
    required this.unionLayerIdMap,
    required this.newGroupIdBySource,
    required this.coveringFrameIdBySource,
    this.siblingUnionLayerIdMap = const {},
    this.siblingCoveringFrameIds = const {},
  });

  final ProjectRepository repository;
  final BrushFrameStore brushFrameStore;
  final CutId originCutId;
  final CutId targetCutId;

  /// By a row of the origin the one of the target known to be one with it
  /// ([KnownOfTwoCuts]).
  final Map<LayerId, LayerId> known;

  /// Planned ids for the union copies: source (cut, layer) → new layer id
  /// in the OTHER cut. Keyed by the owning cut so origin-only and
  /// target-only copies never collide.
  final Map<(CutId, LayerId), LayerId> unionLayerIdMap;

  /// Planned registry group ids for pairs/unions not linked yet, keyed by
  /// the origin-side (or origin-only / target-only) source layer id.
  final Map<LayerId, String> newGroupIdBySource;

  /// The planned fresh panel of each union copy born covering the cut it
  /// lands in (F-99), keyed like [unionLayerIdMap].
  final Map<(CutId, LayerId), FrameId> coveringFrameIdBySource;

  /// Planned ids for the copies the two cuts' other 겸용 siblings take of
  /// the rows only the other side holds: (sibling, source layer) → copy id.
  final Map<(CutId, LayerId), LayerId> siblingUnionLayerIdMap;

  /// The planned fresh panel of each sibling copy born covering its cut,
  /// keyed like [siblingUnionLayerIdMap].
  final Map<(CutId, LayerId), FrameId> siblingCoveringFrameIds;

  /// The siblings this conversion copies into, in plan order.
  List<CutId> get _siblings => [
    ...{for (final (sibling, _) in siblingUnionLayerIdMap.keys) sibling},
  ];

  LayerLinkRegistry? _registryBefore;
  /// The cels that joined the origin's banks, moved there.
  CelsLaid? _joined;
  bool _hasExecuted = false;

  /// The pictures the copies' panels are born with (I-120-Q24), named as
  /// the copies are made and copied once the table links them
  /// ([_pictures]).
  final List<LinkPartCopy> _pictured = [];
  late final LinkPartCopies _pictures = LinkPartCopies(brushFrameStore);

  @override
  String get description => 'Convert cut $targetCutId to link $originCutId';

  @override
  void execute() {
    final project = repository.requireProject();
    final plan = planConvertToLinkedCut(
      project: project,
      originCut: requireCut(project, originCutId),
      targetCut: requireCut(project, targetCutId),
      known: (rows: known, showOnePicture: null),
    );

    final rows = RowsBeingLinked(project);
    _pictured.clear();

    // 1. Matched pairs: merge banks (origin wins) and link — a base before
    // the rows on it, whose drawings go by its cels ([mirrorsHungOn]).
    final target = rows.of(targetCutId);
    for (final riding in [false, true]) {
      for (final pair in plan.layerPairs) {
        if (isAttachedLayer(target.byId(pair.targetLayerId)!) == riding) {
          _linkPair(pair, rows);
        }
      }
    }
    rows.rehangTheRowsLeft();
    _unionOneSided(rows, plan);
    rows.setTheRowsAsTheOriginsAre();

    // Move the joining cels to canonical keys BEFORE the resolver links
    // them (raw rekey).
    _joined = brushFrameStore.rekeyFrames(rows.rekeys);

    final linked = _withCuts(
      project,
      rows.layersByCut.keys,
      (cut) => cut.copyWith(layers: rows.layersByCut[cut.id]),
    ).copyWith(linkRegistry: rows.linked);
    final family = linkedCutSiblings(linked, cutId: originCutId);
    _registryBefore = project.linkRegistry;
    _cutsBefore = {
      for (final cutId in {...rows.layersByCut.keys, ...family})
        cutId: requireCut(project, cutId),
    };
    repository.updateProject(
      (_) => _withTheOriginsNamedKeys(
        _withTheOriginsFields(linked, family),
        plan,
      ),
    );
    _pictures.keep(_pictured);
    _hasExecuted = true;
  }

  /// Step 2 of [execute]: a layer on ONE side only gets a linked copy on the
  /// other (empty timeline — the bank is shared, the rhythm is fresh).
  ///
  /// ↩️F-99 (유저 2026-09-12): 「콘티레이어 생성시 기본적으로 프레임
  /// 생성되는데 그 법 그대로 재사용/통일」 — a row BORN WITH A FRAME, the
  /// conte row and (F-98) the image row, is born covering the cut it lands
  /// in with a fresh panel instead, and the panel joins the bank of the row
  /// it came from (`_unionCopyOf`) — in every cut that row is in. ↩️The cut
  /// converted to alone had it, and those linked with that one did not
  /// (01-01, the save's random hands).
  ///
  /// Every copy is linked before any is seated: what it rides, and what it
  /// stands beside, are found by the links ([_seated]).
  void _unionOneSided(RowsBeingLinked rows, ConvertToLinkedCutPlan plan) {
    final originSide = rows.sideOf(originCutId);
    final targetSide = rows.sideOf(targetCutId);
    final unions = [
      (from: originSide, into: targetSide, onlyIds: plan.originOnlyLayerIds),
      (from: targetSide, into: originSide, onlyIds: plan.targetOnlyLayerIds),
      // Each sibling takes the rows planned for it: the origin's what the
      // origin takes in, the target's what the target does (F-398 ④⑤).
      for (final sibling in _siblings)
        for (final (from, onlyIds) in [
          (targetSide, plan.targetOnlyLayerIds),
          (originSide, plan.originOnlyLayerIds),
        ])
          (
            from: from,
            into: rows.sideOf(sibling),
            onlyIds: [
              for (final id in onlyIds)
                if (siblingUnionLayerIdMap.containsKey((sibling, id))) id,
            ],
          ),
    ];
    for (final (:from, :into, :onlyIds) in unions) {
      for (final id in onlyIds) {
        rows.link(
          origin: rows.memberOf(from, id),
          joiner: rows.memberOf(into, _plannedCopy(from, into, id).copyId),
          plannedGroupId: newGroupIdBySource[id],
        );
      }
    }
    for (final (:from, :into, :onlyIds) in unions) {
      _unionInto(rows, from: from, into: into, onlyIds: onlyIds);
    }
    for (final (:from, :into, :onlyIds) in unions) {
      for (final id in onlyIds) {
        if (_plannedCopy(from, into, id).panel != null) {
          rows.holdOneBank(rows.memberOf(from, id));
        }
      }
    }
  }

  /// [pair] linked — step 1 of [execute] ([RowsBeingLinked.linkPair]) — by
  /// 원본 승리 ([resolveLayerMerge]).
  void _linkPair(
    ({LayerId originLayerId, LayerId targetLayerId}) pair,
    RowsBeingLinked rows,
  ) {
    final origin = rows.namingItsFamilysCels(originCutId, pair.originLayerId);
    final target = rows.namingItsFamilysCels(targetCutId, pair.targetLayerId);
    rows.linkPair(
      origin: (from: originCutId, origin: origin),
      target: (into: targetCutId, target: target),
      resolution: resolveLayerMerge(
        origin: origin,
        target: target,
        mirrors: rows.mirrorsReplacedBy(
          (cutId: originCutId, layerId: origin.id),
          into: (cutId: targetCutId, layerId: target.id),
        ),
      ),
      plannedGroupId: newGroupIdBySource[origin.id],
    );
  }

  @override
  void undo() {
    final registryBefore = _registryBefore;
    if (!_hasExecuted || registryBefore == null) {
      throw StateError('Command has not been executed.');
    }
    // The panels' pictures emptied while the table still links them.
    _pictures.takeBack();
    // Invert the cel moves first (keys self-resolve with the link gone).
    _joined?.takeBack();
    // Restore what the conversion wrote of each cut, and the registry.
    repository.updateProject(
      (current) => _withCuts(current, _cutsBefore.keys, (cut) {
        final before = _cutsBefore[cut.id]!;
        return withLinkedCutFieldsOf(cut, before).copyWith(
          layers: before.layers,
          camera: before.camera,
        );
      }).copyWith(linkRegistry: registryBefore),
    );
  }

  /// Every cut the conversion writes, as it stood before: its rows, its
  /// camera's keys and the fields its family shares.
  Map<CutId, Cut> _cutsBefore = const {};

  /// [linked] — the conversion's rows and links written — with every cut
  /// of [family], the one it made, carrying the origin's shared fields.
  Project _withTheOriginsFields(Project linked, List<CutId> family) {
    final origin = requireCut(linked, originCutId);
    return _withCuts(
      linked,
      family,
      (cut) => withLinkedCutFieldsOf(cut, origin),
    );
  }

  /// [linked] with the rows of each pair [plan] linked holding one key a
  /// name, the origin's ([withOneKeyAName]).
  Project _withTheOriginsNamedKeys(
    Project linked,
    ConvertToLinkedCutPlan plan,
  ) => plan.layerPairs.fold(
    linked,
    (next, pair) => withOneKeyAName(next, (
      cutId: originCutId,
      layerId: pair.originLayerId,
    )),
  );

  /// [current] with each of [cuts] as [written] gives it.
  static Project _withCuts(
    Project current,
    Iterable<CutId> cuts,
    Cut Function(Cut cut) written,
  ) => cuts.fold(
    current,
    (next, cutId) =>
        updateCutAnywhere(next, cutId, written) ??
        (throw StateError('Cut not found: $cutId')),
  );

  /// The rows only [from] holds ([onlyIds]), each given a linked copy in
  /// [into] — step 2 of [execute], once for each way round.
  ///
  /// The side a row comes FROM is canonical for it (it holds the pixels);
  /// the other side gets the copy.
  void _unionInto(
    RowsBeingLinked rows, {
    required LinkingSide from,
    required LinkingSide into,
    required List<LayerId> onlyIds,
  }) {
    final sides = (from: from, into: into);
    final copies = <LayerId>{};
    for (final sourceId in _inLandingOrder(from.layers, onlyIds)) {
      final index = from.layers.indexWhere((layer) => layer.id == sourceId);
      final union = _unionCopyOf(
        rows,
        from.layers[index],
        planned: _plannedCopy(from, into, sourceId),
        sides: sides,
      );
      from.layers[index] = union.source;
      final (:row, index: seat) = _seated(
        union.copy,
        above: index,
        sides: sides,
        linked: rows.linked,
      );
      into.layers.insert(seat, row);
      copies.add(row.id);
    }
    // The rows a copy names, at their counterparts in [into] —
    // known once every copy is made, as a copy's base is ([_seated]); one
    // that reaches no row there names none.
    for (final (index, row) in into.layers.indexed) {
      if (copies.contains(row.id)) {
        into.layers[index] = row.namingRows(
          (named) => rows.linked.counterpartIn(
            cutId: from.cutId,
            layerId: named,
            targetCutId: into.cutId,
          ),
        );
      }
    }
  }

  /// The planned id and panel of [into]'s copy of [from]'s row [sourceId]:
  /// the other cut's of the two, keyed by the cut it comes from — a
  /// sibling's, keyed by the sibling.
  _PlannedCopy _plannedCopy(
    LinkingSide from,
    LinkingSide into,
    LayerId sourceId,
  ) {
    if (into.cutId == originCutId || into.cutId == targetCutId) {
      return (
        copyId: unionLayerIdMap[(from.cutId, sourceId)]!,
        panel: coveringFrameIdBySource[(from.cutId, sourceId)],
      );
    }
    return (
      copyId: siblingUnionLayerIdMap[(into.cutId, sourceId)]!,
      panel: siblingCoveringFrameIds[(into.cutId, sourceId)],
    );
  }

  /// [onlyIds] in the order their copies are made: the folders first, an
  /// outer one before those in it, so what stands in one finds it; then a
  /// row that rides a base after every row that rides none — its base among
  /// them — and outward from the base, the rows above it bottom-up and the
  /// rows below it top-down. Each then lands at its group's outer end
  /// ([_seated]), and the group keeps the order it stood in.
  ///
  /// A folder that rides a base itself (F-139) goes with the rows that do,
  /// before the riders in it, and the folders in it after them all. ↩️It was
  /// counted a folder and a rider, and stood in the cut twice (01-01, 1.0.1
  /// too).
  List<LayerId> _inLandingOrder(List<Layer> layers, List<LayerId> onlyIds) {
    final rows = [for (final id in onlyIds) layers.byId(id)!];
    bool ridesBelow(Layer row) =>
        isAttachedLayer(row) &&
        row.attachedPlacement == AttachedPlacement.below;
    bool ridesAbove(Layer row) => isAttachedLayer(row) && !ridesBelow(row);
    Iterable<Layer> ridingOver(Layer row) =>
        layers.ancestryOf(row.folderId).where(isAttachedLayer);
    // A folder stands above all it holds.
    final folders = [
      for (final row in rows.reversed)
        if (row.kind.groupsLayers && !isAttachedLayer(row)) row,
    ];
    return {
      for (final row in folders)
        if (ridingOver(row).isEmpty) row.id,
      for (final row in rows)
        if (!isAttachedLayer(row) && !row.kind.groupsLayers) row.id,
      for (final row in [
        ...rows.where(ridesAbove),
        ...rows.reversed.where(ridesBelow),
      ]) ...[
        for (final folder in ridingOver(row).toList().reversed)
          if (onlyIds.contains(folder.id)) folder.id,
        row.id,
      ],
      for (final row in folders) row.id,
    }.toList();
  }

  /// [copy] as it stands in the cut it is copied into, and its seat there:
  /// where the row it was copied from — the one at [above] of the other of
  /// [sides] — stands in its own cut, by the law a row added to a 겸용 cut
  /// finds its place in the twin ([mirroredSeat]), in the folder linked to
  /// that row's.
  ///
  /// ↩️On top of the stack, out of every folder. A folder one cut held
  /// alone arrived empty with its rows loose above it, and where a row
  /// stands is what an adjustment grades, so that kind was kept out of the
  /// conversion altogether (F-744, 유저 2026-12-22: 「글로벌아닌이상
  /// 링크되야하고」).
  ///
  /// One that rides a base rides the row its base is linked to, at the outer
  /// end of that row's group as a new attach row does ([newAttachedRowIndex]).
  /// 「An attach row without its base is not a row at all」 — the add's own
  /// rule (`planAddLayerCommandInput`). ↩️The union copied the row with its
  /// link as it stood, naming the base in the cut it CAME from, so in the cut
  /// it joined it rode nothing: a row the rail and the composite both skip
  /// (found 2026-10-04, measured, with F-278 on the bench). Its base is
  /// always there to ride by now: paired in step 1, linked before this
  /// conversion, or copied a moment ago ([_inLandingOrder]).
  ///
  /// The folder comes with the seat: the group shares its base's folder, and
  /// a row with none inside a folder's run breaks the run
  /// (`FoldersAndAttachments.addAttachedLayer`) — but for a row in a folder
  /// of the group's own, an attach organizer, which stands in that one's.
  ///
  /// ⚠️A row whose base is already gone where it comes from finds no
  /// counterpart and stays the dangling row it was.
  ({Layer row, int index}) _seated(
    Layer copy, {
    required int above,
    required _Sides sides,
    required LayerLinkRegistry linked,
  }) {
    final (:from, :into) = sides;
    LayerId? there(LayerId? row) => row == null
        ? null
        : linked.counterpartIn(
            cutId: from.cutId,
            layerId: row,
            targetCutId: into.cutId,
          );
    final source = from.layers[above];
    final base = switch (attachGroupBaseOf(source, from.layers)) {
      final id? => from.layers.byId(id),
      null => null,
    };
    final rides = switch (there(base?.id)) {
      final id? => into.layers.byId(id),
      null => null,
    };
    final row = isAttachedLayer(source) && rides != null
        ? copy.copyWith(attachedToLayerId: rides.id)
        : copy;
    if (isAttachedLayer(row) &&
        rides != null &&
        source.folderId == base!.folderId) {
      return (
        row: row.copyWith(folderId: rides.folderId),
        index: newAttachedRowIndex(
          rides.id,
          into.layers,
          copy.attachedPlacement,
        ),
      );
    }
    final (:index, :folderId) = mirroredSeat(
      linked,
      source: (cutId: from.cutId, layers: from.layers, index: above),
      sibling: (cutId: into.cutId, layers: into.layers),
      home: (
        folderId: there(source.folderId),
        rides: rides?.id,
        side: attachGroupSideOf(source, from.layers) ?? copy.attachedPlacement,
      ),
    );
    return (row: row.copyWith(folderId: folderId), index: index);
  }

  /// [source]'s union copy as [planned] — an EMPTY timeline, the bank
  /// shared — and [source] itself, copied from one of [sides] into the
  /// other. A row born with a frame is born over its new cut's frames with
  /// the planned panel instead, and the panel joins [source]'s bank too
  /// (F-99) — with the picture of the cel of [source] it is born with, noted
  /// for [_pictures] ([linkedCopyCoveringCelFor]).
  ({Layer source, Layer copy}) _unionCopyOf(
    RowsBeingLinked rows,
    Layer source, {
    required _PlannedCopy planned,
    required _Sides sides,
  }) {
    final (:copyId, :panel) = planned;
    final copy = source.copyWith(
      id: copyId,
      timeline: const {},
      folderId: null,
    );
    if (panel == null) {
      return (source: source, copy: copy);
    }
    final cel = linkedCopyCoveringCelFor(
      source,
      frameId: panel,
      cutDuration: sides.into.duration,
    );
    if (cel.picturedFrom case final from?) {
      final canvasSize = requireCut(
        repository.requireProject(),
        sides.into.cutId,
      ).canvasSize;
      for (final picture in picturesOf(from)) {
        _pictured.add((
          from: rows.celKeyOf(sides.from, source.id, picture),
          to: rows.celKeyOf(sides.into, copyId, picture.of(panel)),
          canvasSize: canvasSize,
        ));
      }
    }
    final bank = [...source.frames, cel.frame];
    return (
      source: source.copyWith(frames: bank),
      copy: copy.copyWith(frames: bank, timeline: cel.timeline),
    );
  }
}
