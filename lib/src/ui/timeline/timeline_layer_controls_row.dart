import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable, setEquals;
import 'package:flutter/material.dart';

import '../input/arena_tap_hold.dart';
import '../input/control_press_claim.dart';
import '../sliced_value_listenable_builder.dart' show SlicedListenableBuilder;
import '../dialogs/link_window.dart' show LinkKind;
import '../widgets/app_icon_button.dart';
import '../widgets/clip_button.dart';
import '../../models/attached_placement.dart';
import '../../models/layer.dart';
import '../../models/layer_blend_mode.dart';
import '../../models/layer_kind.dart';
import '../../models/layer_kind_choices.dart' show turnsBetweenKinds;
import '../../models/layer_id.dart';
import '../../models/movie_cel.dart' show isMovieReference;
import '../../models/timeline_row_address.dart';
import '../../services/cut_frame_composite_plan.dart' show layerColorShownBy;
import '../../models/app_input_settings.dart' show AppInput;
import '../widgets/field_slider.dart';
import '../widgets/handed_over.dart';
import '../widgets/instant_tap_region.dart';
import '../widgets/press_menu_region.dart';
import '../widgets/named.dart';
import 'lane_graph.dart' show LaneGraphVerbs;
import 'lane_graph_seats.dart' show laneGraphHeadedBy;
import 'lane_graph_toggle.dart';
import 'layer_label_controls.dart';
import 'layer_matte_button.dart';
import 'layer_matte_link.dart' show LayerMatteFace, LayerMatteHands;
import 'layer_opacity_field.dart';
import 'axis_turn.dart';
import 'berth_row.dart';
import 'layer_color_dots.dart';
import 'layer_rail_columns.dart';
import 'layer_row_cel.dart';
import 'memo_token.dart' show ByIdentity, Kept, keptWhileSame;
import 'press_menu_scope.dart';
import 'rail_eyes.dart';
import 'rail_stand.dart';
import 'row_picture.dart';
import '../widgets/rail_glyph_button.dart';
import '../widgets/row_plate.dart';
import '../widgets/tick_layer.dart';
import '../widgets/warning_glyph.dart';
import 'timeline_double_tap.dart'
    show TimelineLabelDoubleClick, timelineLabelDoubleTapDetector;
import '../text/app_strings.dart' show AppText;
import 'timeline_grid_metrics.dart';
import '../../models/attached_layer_resolve.dart'
    show
        AttachGroups,
        attachGroupSidesIn,
        groupFoldOpenOn,
        isSyncedAttachedLayer;
import '../widgets/drawn_icons.dart';
import '../widgets/icon_while_on.dart';
import 'property_lane_model.dart' show TimelineDisplayRow;

/// Whether two [Layer] snapshots would make [TimelineLayerControlsRow] look
/// EXACTLY the same — the rail memo's gate.
///
/// The row plate's own chrome before its first cell — the left border.
///
/// 🚨Every leading column therefore sits this much further in than the slot
/// skeleton alone says, which is a whole pixel of drift for anything that
/// LOCATES a column by measuring from the row's edge (I-1's swipe bands).
/// Named rather than left as `BorderSide`'s default so the two readings come
/// from one number. The chromeless row draws no border and no swipe reaches
/// it — the collapsed overlay is a different surface.
const double timelineLayerRowLeadingBorder = 1;

/// What the controls row SHOWS of a [Layer] — the rail row memo's token
/// field for the layer, comparing equal exactly when the row would look
/// the same.
///
/// Layer identity is the wrong question here: a timesheet edit (a drawing
/// landed, an exposure cut, a block moved) hands back a new Layer instance
/// whose every RAIL-visible field is unchanged, and the rail row is ~200
/// Material widgets — measured at 24 layers, rebuilding it was a fifth of a
/// session notify's widget rebuilds for nothing on screen.
///
/// COMPLETENESS CONTRACT: every Layer field this row (or anything it builds)
/// RENDERS must be compared here — miss one and the rail shows stale state
/// until something else invalidates. The row's callbacks are all keyed by
/// [LayerId], never by the Layer value, so a cached row holding an older
/// instance can only be stale in what this function compares.
/// `timeline_rail_row_memo_test.dart` drives one mutation per field.
///
/// 🚨I-57 ㉣ (10-13): and NOT the id. A cut switch puts the next cut's
/// layer in each berth ([RowBerths]), and a row of the same face is the same
/// row on screen — measured on the user's project, rebuilding the rail's
/// rows was 544 of a crossing's widget rebuilds. The row asks WHICH layer it
/// stands for at the moment it acts ([BerthRow]). Of the attach it renders
/// only that there is one (the arrow and the sheet toggle's gate), so the
/// layer it is attached to — another id — is not compared either.
///
/// Deliberately absent (the row renders none of them): `frames`, `timeline`,
/// `instructions`, `audioClips`, `baseFrameLinks`,
/// `transformTrack` (the LANE rows read it, and those are unmemoized),
/// `seSound` past its Total (its 「오디오」 lanes read the rest; the Total is
/// the blend column's bar since F-577), `attachedMode` and `folderId`.
///
/// 🚨And `isVisible`, which the row DOES show — through [RailEyes], not
/// through this token. an-eye-rebuilds-its-whole-row (measured 2026-09-23):
/// a solo flips most rows' eyes in one frame, and with the eye in here every
/// one of those rows rebuilt all twelve slots — 3,051 elements, 55 ms of UI
/// thread on the user's machine (I-19, 「솔로 버벅임」). The eye and the plate
/// that dims with it read [RailEyes] themselves, so a flip rebuilds those
/// two and nothing else.
final class ControlsRowFace {
  const ControlsRowFace(this.layer);

  final Layer layer;

  @override
  bool operator ==(Object other) {
    if (other is! ControlsRowFace) {
      return false;
    }
    final a = layer;
    final b = other.layer;
    return identical(a, b) ||
        (a.name == b.name &&
            a.kind == b.kind &&
            a.opacity == b.opacity &&
            a.muted == b.muted &&
            a.seSound.totalVolume == b.seSound.totalVolume &&
            a.mark == b.mark &&
            a.onTimesheet == b.onTimesheet &&
            a.blendMode == b.blendMode &&
            a.collapsed == b.collapsed &&
            setEquals(a.foldedAttaches, b.foldedAttaches) &&
            a.clipsToBelow == b.clipsToBelow &&
            layerColorShownBy(a) == layerColorShownBy(b) &&
            isAttachedLayer(a) == isAttachedLayer(b) &&
            a.attachedMode == b.attachedMode &&
            a.attachedPlacement == b.attachedPlacement &&
            _isReference(a) == _isReference(b) &&
            a.unreadEntries.isEmpty == b.unreadEntries.isEmpty);
  }

  /// Whether the row stands on a file — what its reference button is
  /// there for. Only THAT is shown; which file and from where is the
  /// popover's to read. F-308 (유저 2026-10-06): 「래스터라이즈누르고 레이어
  /// 이동등 갱신되는행동해야 버튼사라짐」 — left out, a rasterize (and its undo)
  /// changed nothing this compared, and the button stayed as it was.
  static bool _isReference(Layer layer) => layer.mediaReference != null;

  @override
  int get hashCode => Object.hash(
    layer.name,
    layer.kind,
    layer.opacity,
    layer.muted,
    layer.seSound.totalVolume,
    layer.mark,
    layer.onTimesheet,
    layer.blendMode,
    layer.collapsed,
    Object.hashAllUnordered(layer.foldedAttaches),
    layer.clipsToBelow,
    layerColorShownBy(layer),
    isAttachedLayer(layer),
    layer.attachedMode,
    layer.attachedPlacement,
    _isReference(layer),
    layer.unreadEntries.isEmpty,
  );
}

/// A layer's controls — the twelve-slot strip the rail shows along a row and
/// the x-sheet shows down a column.
///
/// 🚨★★★ONE WIDGET, TURNED BY [axis]. 유저 2026-08-24 (F-26): 「x시트가
/// 가로모드랑 **전혀 통일화 안되어있음** … 몇번째인지 모를 통일화 미스가 또
/// 여기서 발견됐네?」, and 2026-08-27: 「x시트 **로직적으로 통일**하는거
/// 절대잊지말고」. The sheet used to carry a private `_LayerHeader` — this
/// widget transposed by hand, cell by cell, which is how it lagged behind on
/// press timing (T10), the name's second selection (F-26), the attach gate
/// (R10 R3), the clip slot (R20-C2, I-92), onion and blend (R10 R6), the
/// nesting guides (2026-08-29)… each round found one more cell that had not
/// been turned with the rest. The differences that remain are the ones with a
/// decision behind them, and every one of them says which.
class TimelineLayerControlsRow extends StatefulWidget {
  const TimelineLayerControlsRow({
    super.key,
    this.axis = Axis.horizontal,
    this.keyPrefix = 'timeline',
    this.mainExtent,
    required this.layer,
    this.active = false,
    required this.metrics,
    required this.onSelectLayer,
    this.onSettledPress,
    this.address,
    this.labelDoubleClick,
    required this.onToggleLayerVisibility,
    required this.onLayerOpacityChanged,
    this.onLayerOpacityChangeEnd,
    this.onToggleLayerTimesheet,
    required this.onLayerMarkSelected,
    this.kindMenu,
    this.onOpenLayerColor,
    this.onToggleAttachSynced,
    this.onToggleLayerClip,
    this.matteFace,
    this.matte,
    this.onToggleLayerMute,
    this.onLayerTotalVolumeChangeEnd,
    this.onOpenLayerReference,
    this.onOpenLayerLinks,
    this.onOpenCameraPath,
    this.isReferenceSourceShort = false,
    this.isMoviePastAllowance = false,
    this.hasLanes = false,
    this.lanesExpanded = false,
    this.onToggleLanes,
    this.big = false,
    this.onToggleBigRow,
    this.pictures,
    this.cel,
    this.depth = 0,
    this.groupFold = noGroupFold,
    this.onToggleGroupFold,
    this.attachArrowPlacement,
    this.wearsBaseComposite = false,
    this.fxState = LayerFxState.on,
    this.onToggleLayerFx,
    this.onionSkinEnabled = false,
    this.onToggleLayerOnionSkin,
    this.opacityDragPreview,
    this.linkPartners = const [],
    this.syncPartners = const [],
    this.onLayerBlendModeSelected,
    this.chromeless = false,
    this.laneGraphVerbs,
    this.headsGraph = false,
    this.graphOpen = false,
  });

  /// The strip's MAIN axis: along a rail row (horizontal) or down an x-sheet
  /// column (vertical). Every slot, box and hairline is stated once and
  /// turned by this — `layerRailLeadingCells`/`layerRailTrailingCells` take
  /// it too, so the slot order and extents come from one list on both
  /// surfaces.
  final Axis axis;

  /// The first word of every key this strip mounts (`timeline-layer-row-…`,
  /// `xsheet-layer-fx-…`): the tests locate one surface's controls by it.
  final String keyPrefix;

  /// The strip's extent along [axis]. Null is the rail row's own width from
  /// [metrics]; the x-sheet passes its column's natural height (the stood-up
  /// slot list — always the whole list, the rail window above decides how
  /// much of it shows).
  final double? mainExtent;

  final Layer layer;

  /// R28 #11: ONE selection — and now there is only one THING that can be
  /// selected. A folder is a layer, so `activeLayerId` answers for both and
  /// two rows can no longer read as selected at once by construction.
  ///
  /// What the row is told where no kept row stands above it; a kept row's
  /// plate asks its grid ([RailStand]).
  final bool active;

  final TimelineGridMetrics metrics;
  final ValueChanged<LayerId> onSelectLayer;

  /// 🚨T10's second half: the press turned out to be a TAP, so whatever was
  /// selected goes (유저: 「클릭하고 떼면 뭐든 비우게」). The SAME callback
  /// the frame cells take, because 「행이든 뭐든 동일하게」.
  final VoidCallback? onSettledPress;

  /// The row this strip is, where that is not the layer it shows: a rail
  /// whose rows are addresses of their own says it — the storyboard's conte
  /// rows stand on a seat. It is what the strip is lit as ([RailStand]) and
  /// what a press menu on it takes (🗣️I-188 — [PressMenuScope]); the layer's
  /// own by default.
  final TimelineRowAddress? address;

  /// A double click on this strip — the LABEL — asked at its first press
  /// (I-48; see [TimelineLabelDoubleClick]). Null mounts none.
  final TimelineLabelDoubleClick? labelDoubleClick;
  final ValueChanged<LayerId> onToggleLayerVisibility;
  final void Function(LayerId layerId, double opacity) onLayerOpacityChanged;

  /// Commit-on-release hook (R4 #4): per-move values ride
  /// [onLayerOpacityChanged] as a cheap preview; the release lands here as
  /// the real write. Null keeps the legacy per-move-write behavior.
  final void Function(LayerId layerId, double opacity)? onLayerOpacityChangeEnd;

  /// The sheet toggle's verb. Null mounts none and keeps its slot — the
  /// storyboard's conte rows, whose head is ONE for every cut while the
  /// sheet flag is each cut's own (I-73); an attach row's arrow stands in
  /// that slot either way.
  final ValueChanged<LayerId>? onToggleLayerTimesheet;
  final void Function(LayerId layerId, LayerMarkEdit edit) onLayerMarkSelected;

  /// What the type button turns a row it [turnsBetweenKinds] with (F-613);
  /// null leaves every row's press a pick of the row.
  final LayerKindMenu? kindMenu;

  /// What a press on one of the row's two colours opens
  /// ([LayerColorDots]); null leaves them pictures.
  final LayerColorOpener? onOpenLayerColor;

  /// What a press on an attach row's arrow turns ([LayerAttachArrowCell]);
  /// null leaves it a picture.
  final ValueChanged<LayerId>? onToggleAttachSynced;

  /// The clip toggle (I-92) of every row that can clip; null hides it.
  final ValueChanged<LayerId>? onToggleLayerClip;

  /// The matte the row is shown through now — null for none — and the hands
  /// of its button ([LayerMatteButton]); null hides it.
  final LayerMatteFace? matteFace;
  final LayerMatteHands? matte;

  /// An S row's speaker, a mute toggle ([_speaker], F-577); null hides
  /// it.
  final ValueChanged<LayerId>? onToggleLayerMute;

  /// An S row's Total bar's release ([layerTotalVolumeField], F-577); null
  /// hides the bar.
  final void Function(LayerId layerId, double share)?
  onLayerTotalVolumeChangeEnd;

  /// A REFERENCE row's file button, which opens the row's reference popover
  /// anchored under itself; null hides it. It takes the BUTTON's context so
  /// the popover lands on the button, which stays lit until the future
  /// completes.
  ///
  /// 🚨THE SLOT EXISTS ONLY ON A REFERENCE ROW — the user's own exception to
  /// 「없다가 생기는 UI 금지」 (2026-09-11: 「참조인게 특수한 상황인거니까
  /// 없다가 생기는 ui 허용. 굽혀진 레이어, 참조가 아닌 레이어는 자리 없애고,
  /// 참조인 레이어만 자리 만들어서 버튼두도록」). ⛔Do not "fix" it into a
  /// reserved slot.
  final Future<void> Function(BuildContext anchorContext, LayerId layerId)?
  onOpenLayerReference;

  /// The link badge's window (I-25): what the row is linked to, and the
  /// button that unlinks it — and the sync badge's, its [LinkKind] the
  /// sync (I-150). Null leaves the badges pictures.
  final Future<void> Function(
    BuildContext anchorContext,
    LayerId layerId,
    LinkKind kind,
  )?
  onOpenLayerLinks;

  /// The camera row's path button ([_cameraBlendCell], I-89 ④): how the
  /// canvas shows the camera's path, opened under the button. Null mounts
  /// none.
  final Future<void> Function(BuildContext anchorContext)? onOpenCameraPath;

  /// Whether this row asks its file for more film than the file has — the
  /// button turns red, and its popover says by how much.
  final bool isReferenceSourceShort;

  /// Whether this row's movie is one the memory allowance had no room to
  /// open — the row stands blank, and its name wears the warning
  /// ([_nameText]).
  final bool isMoviePastAllowance;

  /// AE-style property-lane twirl-down: layers with lanes get a chevron
  /// leading the row; rows without lanes keep an empty slot so labels stay
  /// column-aligned.
  final bool hasLanes;
  final bool lanesExpanded;
  final ValueChanged<LayerId>? onToggleLanes;

  /// Whether the row stands BIG (I-187) — [timelineBigRowRows] rows across
  /// — and its button's press; null mounts no button.
  final bool big;
  final ValueChanged<LayerId>? onToggleBigRow;

  /// The pictures a big row shows under its first line ([RowPicture]) —
  /// its host's, wired once as its verbs are; none, and the room stays
  /// empty.
  final RowPictures? pictures;

  /// The row's cel on its one line ([LayerRowCel]); null shows none.
  final LayerRowCel? cel;

  /// Folder nesting indent (0 = top level).
  final int depth;

  /// GROUP-FOLD twirl after the name: an attach base folding its attach
  /// rows (UI-R20 #9) — by halves since I-175 ([GroupFoldFace]) — or a
  /// FOLDER folding its members (R28 #13 put the folder's fold in exactly
  /// this slot — "일단은 통일해서 이름 오른쪽에"). They are one control: a
  /// row that holds other rows, folding them. Null [onToggleGroupFold]
  /// hides the twirl entirely. Transposed (R5 #2), the rail's "right of the
  /// name" is the column's "below the name".
  final GroupFoldFace groupFold;

  /// What a press on the group fold does: [side] null on a folder's twirl,
  /// a half's side on a base's ([TimelineGroupFold.onToggle]).
  final void Function(LayerId layerId, AttachedPlacement? side)?
  onToggleGroupFold;

  /// Which way this row's attach ARROW points in the sheet column, null on
  /// rows that are not part of an attach group (R10 R3). Precomputed by
  /// the host through [attachArrowPlacement] — a folder's direction is
  /// STACK ORDER against its base, and a row widget holds no stack.
  final AttachedPlacement? attachArrowPlacement;

  /// The AE-style fx switch as a MASTER over the row's per-group switches
  /// (R8: model state, so it survives a reload and reaches every composite
  /// route through the cut itself).
  /// R9: this row wears its BASE's composite (an attach row, or the 공정
  /// organizer folder holding attach rows), so it authors no fx of its own
  /// — see [attachRowWearsBaseComposite]. A LAYER-level fact: the kind
  /// cannot answer it, because a folder is a folder either way.
  final bool wearsBaseComposite;

  final LayerFxState fxState;
  final ValueChanged<LayerId>? onToggleLayerFx;

  /// Per-layer onion skin (UI-R17 #5, TVPaint style): whether THIS
  /// layer's ghosts composite, and the row toggle. Null hides the slot's
  /// button (non-drawing rows keep the empty slot for column alignment).
  final bool onionSkinEnabled;
  final ValueChanged<LayerId>? onToggleLayerOnionSkin;

  /// The session's live opacity-drag preview (UI-R6 #2): while the master
  /// bar (or another surface) drags THIS layer's opacity, the row's slider
  /// follows live instead of waiting for the release commit.
  final ValueListenable<({Set<LayerId> layerIds, double opacity})?>?
  opacityDragPreview;

  /// Link badge (L4): the rows this layer shares its pictures with — its
  /// link group's other members, each as a row reads ([linkPartnerLines]) —
  /// shown as a small chain icon after the name whose tooltip names them.
  /// Empty: not linked, no badge.
  ///
  /// 🗣️유저 2026-09-25: 「링크버튼통해서 어디랑 링크되고있는지만 제대로
  /// 표시하게」. ↩️It was a bool, and the tooltip a fixed sentence.
  final List<String> linkPartners;

  /// The cut this row's cut is in the other timelines, when the row is one
  /// they share — a 동기컷 (I-150-Q3: 「배지에도 겸용이란 이름이아니라
  /// 동기컷? 뭐 그런식으로 따로 표시」): the sync badge's, beside the link's
  /// ([_linkBadge]).
  final List<String> syncPartners;

  /// R27 #6: the blend-mode dropdown lives in the LABEL now (rightmost
  /// slot, past the opacity bar) instead of the timeline toolbar. Null
  /// keeps the slot reserved but inert (passive hosts).
  final void Function(LayerId layerId, LayerBlendMode mode)?
  onLayerBlendModeSelected;

  /// Paint the CONTENTS and no ground: no fill, no active wash, no seams.
  ///
  /// For the collapsed overlay, which lies over the artwork. Everything the
  /// row draws INSIDE stays exactly as it is — that is the whole point, and
  /// it is why this is a flag here rather than a second row somewhere else
  /// re-listing the same twelve slots.
  final bool chromeless;

  /// The header graphs' verbs (I-89 ③) — the HOST's, the same on every
  /// row: null mounts no graph button.
  final LaneGraphVerbs? laneGraphVerbs;

  /// Whether this row heads a header graph — the camera row, the row being
  /// its own Transform group (㉙) — and whether it stands open. A row that
  /// heads none leaves the button's room to the name.
  final bool headsGraph;
  final bool graphOpen;

  bool get _horizontal => axis == Axis.horizontal;

  double get _mainExtent => mainExtent ?? metrics.railRowExtent;

  /// The row's cross extent is the layer row's on both surfaces — a column
  /// is as wide as a row is tall (`xsheet_transposed_metrics_test`) — a big
  /// row's three ([TimelineGridMetrics.layerRowExtent]).
  Size get _size => sizeAlong(
    axis,
    along: _mainExtent,
    across: metrics.layerRowExtent(big: big),
  );

  /// A BIG row's controls keep its FIRST line, and its plate — the line the
  /// rows are told apart by with it — stands the whole row.
  ///
  /// 🗣️I-187-Q3 (유저 2026-12-02): 「R2 R1 + 그 아래 이 행의 지금 프레임
  /// 그림 한 장」 — R1 being 「펼쳐도 컨트롤 줄이 안 움직인다」 — with 「레이어를
  /// 구분짓는 가로선을 제대로 영역 아래에 오게. 지금 시안보면 프레임 그림
  /// 위에있음」.
  ///
  /// 🗣️The colour label leaves the first line and stands the whole row in its
  /// own slot, written out (I-187-Q7 memo, 유저 2026-12-02: 「다만 띠는
  /// 레이어 길이만큼 늘리도록. 그래서 안에 글자가 늘어나게」; Q9: 「(나)
  /// 줄이지 않은 이름」). The first line keeps the slot reserved, so nothing
  /// after it moves.
  ///
  /// Under the first line, past the label, the row's picture ([pictures]):
  /// Q3's 「그 아래 이 행의 지금 프레임 그림 한 장」, held to the left (Q7
  /// 「왼쪽에 한 장」), [rowPictureInset] clear of the room's edges.
  Widget _onTheFirstLine(Widget controls, KeptSlots slots) {
    if (!big) return controls;
    final line = metrics.layerRowHeight;
    final labelStart = layerRailLabelSlotStart(
      includeSectionSlot: _hasSectionSlot,
    );
    final pictures = this.pictures;
    return Stack(
      children: [
        Align(
          alignment: AlignmentDirectional.topStart,
          child: acrossBox(axis, line, child: controls),
        ),
        _labelDownTheRow(slots),
        if (pictures != null)
          placedAlong(
            axis,
            along: labelStart + layerLabelSlotWidth + rowPictureInset,
            across: line + rowPictureInset,
            alongExtent: math.max(
              0,
              _mainExtent -
                  labelStart -
                  layerLabelSlotWidth -
                  rowPictureInset * 2,
            ),
            acrossExtent: math.max(
              0,
              metrics.layerRowExtent(big: true) - line - rowPictureInset * 2,
            ),
            child: RowPicture(layer: layer.id, pictures: pictures),
          ),
      ],
    );
  }

  @override
  State<TimelineLayerControlsRow> createState() =>
      TimelineLayerControlsRowState();

  Widget _built(BuildContext context, KeptSlots slots) {
    final colorScheme = Theme.of(context).colorScheme;

    // 🚨T10 — the row picks on the PRESS, exactly like a frame cell.
    //
    // 유저 확정 2026-08-14: 「행이든 뭐든 동일하게」. This row used to pick on
    // `InkWell.onTap` — the release — while the cells moved to the press,
    // and two surfaces answering the same gesture differently is the
    // complaint the user has made more than once (「제발 규칙다른거
    // 그만좀하자」). Both wear the same widget-level policy now, device gate
    // included. The sheet's columns read it through the same widget: an
    // `InkWell.onTap` fires on the RELEASE, which was F-26's report.
    final doubleClick = labelDoubleClick;
    final surface = _surface(context, colorScheme, slots);
    final strip = InstantTapRegion(
      pressSeeksFor: AppInput.timelineCellPressSeeks,
      // The PICK. Whether it also CLEARS is the session's call — see
      // `standOnRow`, which holds the selection when the press landed inside
      // it, because that press is most likely the start of a move.
      onTap: (_) => onSelectLayer(layerIdNow(context, layer.id)),
      // And when the press turned out to be a tap, the selection goes —
      // 유저: 「클릭하고 떼면 뭐든 비우게」.
      onSettledTap: onSettledPress == null ? null : (_) => onSettledPress!(),
      // I-48: the label's double click, INSIDE the pick — the deeper
      // listener hears a press first, so its record reads the selection
      // before the pick can change it.
      child: doubleClick == null
          ? surface
          : timelineLabelDoubleTapDetector(
              layerId: () => layerIdNow(context, layer.id),
              doubleClick: doubleClick,
              child: surface,
            ),
    );

    // R10 R3: a folder row used to carry rename + dissolve on a context
    // menu. Rename is the Layer ▾ menu's first entry and a folder is a
    // layer, so it was always a second door to the same dialog; dissolve
    // is waiting on the layer-label drag system, and Delete on a folder
    // row already dissolves it.
    // 🚨T1 — the selection is NOT drawn here any more.
    //
    // ㊴ put a ring around each selected row, and 유저 2026-08-13 read the
    // result back: 「외곽선이 레이어 하나마다 들어오는데, 그게아니라 프레임셀
    // 처럼 연결된 레이어들 선택하면 **한 외곽선, 바탕**이 되도록. 그리고 지금
    // **외곽선이 왼쪽 섹션부분의 선이 없음**」 — two symptoms, one cause. A
    // per-row box seams every boundary inside one selection, and the only box
    // a row can draw is its INNER container, which stops short of the section
    // gutter where the band lives.
    //
    // ★So it moved to where the cells' band already was: an overlay across
    // the rail ([TimelineRowSelectionBands]) — one shape per contiguous run
    // over the LAYER area (A2 2026-08-17 pulled the band back out of the
    // section zone). ⛔F-26: the sheet retired its ring
    // per column (「하나하나 실루엣 선택」) for exactly this reason (T1) — the
    // grid lays one band per contiguous run over the header strip instead,
    // through the same widget.
    // 🚨★★★THE WHOLE ROW IS 「레이어 쪽」 (유저 확정 2026-08-30): 「**레이어
    // 쪽 버튼은 탭다운, 헤더쪽은 손떼면**으로 충분할거같은데 맞지?」.
    //
    // ⛔Mounting this on the swipe columns alone was not enough, and the gap
    // was visible on one row: the group-fold twirl is not a swipe column, so
    // it acted on the RELEASE while the eye and the fx beside it acted on the
    // press. The rule the user stated is about the row, so it is stated on
    // the row — and the column-title header (`timeline_layer_controls_
    // header.dart`), which is a different widget, keeps the default. In the
    // x-sheet a layer's own strip is THIS widget stood up: the sheet is the
    // rail transposed, so a layer's toggles sit at the head of its column
    // instead of along its row — and 「헤더쪽은 손떼면」 does NOT mean it.
    // 🚨The row stands on a layer of its own, in its own size, as a cells
    // row does (`timelineGatedRow`): a stand rebuilds the plates of the two
    // rows it moved between ([RailStand]), and rebuilt in the rail's layout
    // scope they laid the rail out again and repainted the timeline panel
    // around them — the dock drawn live on every click
    // (a-row-pick-breaks-the-timeline-dock-image, 11-06).
    // 🚨And the strip on a layer of its own INSIDE that one, as a panel's
    // host keeps its panel ([TickLayer.host]): a layout of the row's scope
    // paints its whole layer, and a cut switch lays out every row of the
    // same face handed back whole (I-57 ㉣) — its eyes and its plate asked
    // again of the layer it stands for now. 🔬Card
    // a-cut-change-lands-in-21-ms (12-13): 752 render objects drawn again
    // on twelve rows for nothing changed, and on the user's AMMI_OP every
    // row of every neighbouring cut is one of the same face (738 of 738).
    return SizedBox.fromSize(
      size: _size,
      child: TickLayer(
        child: RepaintBoundary(
          child: PressFireScope(
            fireOn: PressFire.down,
            // 🗣️I-188: right-clicked or held, the strip opens the row's
            // press menu after the very pick its tap makes. Its controls
            // keep their presses — a press a control owns opens nothing.
            child: PressMenuRegion(
              onMenu: (menuContext, held) {
                final id = layerIdNow(context, layer.id);
                return PressMenuScope.maybeOf(menuContext)?.row(
                      menuContext,
                      held,
                      address ?? LayerRowAddress(id),
                      pick: () => onSelectLayer(id),
                    ) ??
                    false;
              },
              child: strip,
            ),
          ),
        ),
      ),
    );
  }

  /// The strip itself — its plate and its twelve slots.
  ///
  /// ⛔Its tap is held in the arena and answers nothing, which is not
  /// decoration: scroll slop over a row behaves the way it always has
  /// ([ArenaTapHold]). The painted cells do the identical thing for the
  /// identical reason. No hover glow on the ROW surface (UI-R24 #6):
  /// selection speaks through the background alone; only the buttons may
  /// brighten.
  ///
  /// 🚨NAMES, NOT KEYS (I-57, 10-13): the row's handles are names
  /// ([NamesItself] — the tap hold and the plate wear theirs). A
  /// key spelled from the layer made a cut switch remount the row, and the
  /// selected row's key — there while the row was active, gone when it was
  /// not — remade the row's whole content whenever the selection moved.
  Widget _surface(
    BuildContext context,
    ColorScheme colorScheme,
    KeptSlots slots,
  ) =>
      ArenaTapHold(
        name: _rowName,
        child: _StoodPlate(
          row: this,
          colorScheme: colorScheme,
          // R10 R6 — THE RAIL ROW, STOOD UP. The sheet's column is the
          // shared skeleton in the shared order at the shared extents,
          // running downward: the same list the rail's rows and the legend
          // above read.
          child: _twoLines
              ? _onTwoLines(context, colorScheme, slots)
              : _onTheFirstLine(
                  _alongTheRow([
                    ..._leadingCells(context, slots),
                    ?_celPicture(),
                    ?_depthGuides(colorScheme),
                    _nameArea(context, colorScheme, slots),
                    ..._trailingCells(context, colorScheme, slots),
                  ]),
                  slots,
                ),
        ),
      );

  Widget _alongTheRow(
    List<Widget> cells, {
    MainAxisSize extent = MainAxisSize.max,
  }) => Flex(
    direction: axis,
    mainAxisSize: extent,
    crossAxisAlignment: _crossAxisAlignment,
    children: cells,
  );

  bool get _twoLines => cel?.twoLines ?? false;

  /// The row's controls on two lines, each half its height
  /// ([LayerRowCel.twoLines]). The label and the picture are the row's
  /// whole height, as a big row's label is.
  Widget _onTwoLines(
    BuildContext context,
    ColorScheme colorScheme,
    KeptSlots slots,
  ) {
    Widget lines(Widget upper, [Widget lower = const SizedBox.shrink()]) =>
        Flex(
          direction: flipAxis(axis),
          children: [
            Expanded(child: upper),
            Expanded(child: lower),
          ],
        );
    return Stack(
      children: [
        _alongTheRow([
          lines(
            _alongTheRow(
              _leadingCells(context, slots),
              extent: MainAxisSize.min,
            ),
          ),
          ?_celPicture(),
          Expanded(
            child: lines(
              _alongTheRow([
                ?_depthGuides(colorScheme),
                _nameArea(context, colorScheme, slots),
                ..._trailingCells(context, colorScheme, slots),
              ]),
              _alongTheRow([const Spacer(), ..._blendCells(context, slots)]),
            ),
          ),
        ]),
        _labelDownTheRow(slots),
      ],
    );
  }

  /// The colour label the whole row tall, its name written out.
  Widget _labelDownTheRow(KeptSlots slots) => stripAlong(
    axis,
    along: layerRailLabelSlotStart(includeSectionSlot: _hasSectionSlot),
    alongExtent: layerLabelSlotWidth,
    child: layerRailSlot(
      axis,
      layerLabelSlotWidth,
      _markChip(slots, writtenOut: true),
    ),
  );

  /// `timeline-folder-row-…` / `xsheet-layer-row-…`: the kind's word and the
  /// surface's word, one grammar.
  String get _rowName =>
      '$keyPrefix-${layer.kind.groupsLayers ? 'folder' : 'layer'}'
      '-row-${layer.id}';

  /// The section band hugs the row's LEFT edge (UI-R6 #5); the 8px
  /// breathing room moves between the band and the lane chevron, and the
  /// row's end keeps the rail's ([layerRailEndPadding]). No padding on a
  /// column: a 28px column has none to give, and the shared slot skeleton
  /// already carries the row's gaps.
  EdgeInsets get _padding => _horizontal
      ? const EdgeInsets.only(right: layerRailEndPadding)
      : EdgeInsets.zero;

  /// `stretch` down a column: a reserved (childless) slot keeps its extent
  /// either way, but a POPULATED one would take its intrinsic width under
  /// `center` and could out-grow a 28px column. Stretch makes every slot
  /// exactly one column wide, which is what the rail's row gets from its row
  /// height.
  CrossAxisAlignment get _crossAxisAlignment =>
      _horizontal ? CrossAxisAlignment.center : CrossAxisAlignment.stretch;

  /// CHROMELESS drops the ground and keeps the contents — the row over
  /// the artwork when the panel is folded (유저 확정: 바탕 없이 내용만).
  /// A flag on the real row rather than a second row that lists the
  /// same slots: the collapsed overlay then follows this widget by
  /// construction, including whatever column it grows next.
  BoxDecoration? _plate(ColorScheme colorScheme, {required bool active}) {
    if (chromeless) return null;
    return _horizontal
        ? _rowPlate(colorScheme, active: active)
        : _columnPlate(colorScheme, active: active);
  }

  /// CONSTANT 1px side/bottom borders (UI-R10 #20). Selection speaks
  /// through the BACKGROUND alone now (UI-R18 #5) — the accent border
  /// doubled the signal for nothing.
  /// ㊴ (유저 08-12): the wash is the ACTIVE row's alone. The selection used
  /// to share it, defensible on paper — both mean "the verbs act here" —
  /// and wrong on screen, where it left nothing to tell the two apart. The
  /// wash answers "where am I standing", the band answers "what is
  /// selected", the way a selected frame run always has, and a row can
  /// honestly be both. Shared with the property lanes' own "you are
  /// standing here" wash ([railSelectedRowColor]) so the two cannot drift
  /// apart.
  BoxDecoration _rowPlate(ColorScheme colorScheme, {required bool active}) =>
      layerRowPlate(colorScheme, active: active);

  /// R5 #17: the SAME wash the rail rows wear, resolved against this
  /// surface's own resting colour so the column stays opaque (the rail lays
  /// its translucent wash over `surface`; the sheet's headers sit on
  /// `surfaceContainerHighest`). One value, one saturation — the sheet used
  /// to paint `secondaryContainer` at full strength and read a shade louder
  /// than the rail for the same state.
  ///
  /// CONSTANT 1px borders, right/top/bottom only (UI-R10 #20): side-by-side
  /// headers kept doubling their shared seam. The left line is the
  /// neighbor's right (the frame rail closes the first column). And constant
  /// in COLOUR too: the accent outline the active column drew was retired
  /// from the timeline rows long ago (UI-R18 #5) and survived here alone.
  BoxDecoration _columnPlate(ColorScheme colorScheme, {required bool active}) {
    final ground = colorScheme.surfaceContainerHighest;
    final borderColor = colorScheme.outlineVariant;
    return BoxDecoration(
      color: active
          ? Color.alphaBlend(railSelectedRowColor(colorScheme), ground)
          : ground,
      border: Border(
        right: BorderSide(color: borderColor),
        top: BorderSide(color: borderColor),
        bottom: BorderSide(color: borderColor),
      ),
    );
  }

  // ── the leading run ───────────────────────────────────────────────────

  /// The rail's shared column skeleton (R9 #22): slot order and widths come
  /// from ONE place, so the storyboard's rows, the legend header and the
  /// sheet's columns cannot drift from these again. ⛔`depth` no longer
  /// belongs here: nesting moved into the NAME column so the buttons keep
  /// one x at every depth. The sheet keeps no section slot — its band is
  /// the strip above, not a cell in here.
  List<Widget> _leadingCells(
    BuildContext context,
    KeptSlots slots,
  ) => layerRailLeadingCells(
    axis: axis,
    includeSectionSlot: _hasSectionSlot,
    bigRow: slots._keep(
      _Slot.bigRow,
      big,
      _bigRowCell(context),
    ),
    laneToggle: slots._keep(
      _Slot.laneToggle,
      (lanesExpanded, cel == null),
      _laneToggle(context),
    ),
    timesheet: slots._keep(
      _Slot.timesheet,
      (
        layer.onTimesheet,
        attachArrowPlacement,
        isAttachedLayer(layer),
        isSyncedAttachedLayer(layer),
        onToggleAttachSynced == null,
      ),
      _timesheetCell(),
    ),
    // A big row's label stands the whole row instead ([_labelDownTheRow]),
    // and one on two lines. One as tall as its picture writes its name out
    // as theirs do (I-187-Q9).
    mark: big || _twoLines
        ? null
        : _markChip(slots, writtenOut: (cel?.pictureHeight ?? 0) > 0),
    typeButton: slots._keep(
      _Slot.typeButton,
      (
        layer.kind,
        layer.collapsed,
        turnsBetweenKinds(layer),
        layerColorShownBy(layer),
        kindMenu == null,
        onOpenLayerColor == null,
      ),
      _typeButton(context),
    ),
  );

  Widget? _bigRowCell(BuildContext context) => layerRailBigRowCell(
    name: '$keyPrefix-big-row-${layer.id}',
    axis: axis,
    big: big,
    onPressed: switch (onToggleBigRow) {
      final onToggle? => () => onToggle(layerIdNow(context, layer.id)),
      null => null,
    },
  );

  Widget? _timesheetCell() => layerRailTimesheetCell(
    keyPrefix: keyPrefix,
    layer: layer,
    onToggle: onToggleLayerTimesheet,
    attachArrow: switch (attachArrowPlacement) {
      final placement? => (
        placement: placement,
        onToggleSynced: onToggleAttachSynced,
      ),
      null => null,
    },
  );

  /// The sheet keeps no section slot — its band is the strip above the
  /// headers, not a cell in here.
  bool get _hasSectionSlot => _horizontal;

  /// I-1: a leading toggle COLUMN owns drags that start on it, exactly as
  /// the trailing three do — the strong claim, kept in step with the grid's
  /// swipe column list (see [RailSwipeColumnPointer]).
  Widget? _laneToggle(BuildContext context) {
    final onToggle = onToggleLanes;
    if (!hasLanes || onToggle == null) return null;
    return RailSwipeColumnPointer(
      column: RailSwipeColumn.laneToggle,
      child: LayerFoldTwirl(
        name: '$keyPrefix-lane-toggle-${layer.id}',
        axis: axis,
        expanded: lanesExpanded,
        tooltip: cel == null
            ? layerLaneTwirlTooltip(expanded: lanesExpanded)
            : layerCelTwirlTooltip(expanded: lanesExpanded),
        onToggle: () => onToggle(layerIdNow(context, layer.id)),
      ),
    );
  }

  /// The stood-up header's slot is 14px TALL, so the plate wears no upright
  /// text there (A6) — the chip reads the axis.
  ///
  /// Its plate dims with the eye (F-56), so it reads the eye the way the eye
  /// does — [_visibilityToggle] — a folder above that hides the row included
  /// (F-185: 「색라벨도 동일하게 비활성화색」).
  Widget? _markChip(KeptSlots slots, {required bool writtenOut}) => slots._keep(
    _Slot.mark,
    (layer.mark, writtenOut),
    RailEyeBuilder(
      layer: layer,
      builder: (context, eye) => LayerMarkChip.forLayer(
        layer,
        keyPrefix: keyPrefix,
        onMarkSelected: onLayerMarkSelected,
        axis: axis,
        isVisible: eye.shown,
        writtenOut: writtenOut,
      ),
    ),
  );

  /// The TYPE BUTTON (UI-R24 #7): the kind icon in its OWN fixed slot, a
  /// control separate from the name. One slot for every row kind, ALWAYS
  /// the kind (R10 R3): the arrow that used to take this slot on attach
  /// rows now rides the sheet column.
  ///
  /// 🗣️F-613 (유저 2026-11-19): 「레이어의 아이콘 누르면 변경가능한 대상
  /// 뜨고 변경가능하게」 — a row that [turnsBetweenKinds] opens the kinds it
  /// can turn into; any other still picks the row, as every row's did while
  /// the button had no verb of its own (R26 #30-1 moved the blend list
  /// away; 「tap selects for now」).
  ///
  /// A row shown in one colour wears its two on it ([LayerColorDots]).
  Widget _typeButton(BuildContext context) {
    final menu = kindMenu;
    final button = LayerTypeButton(
      keyPrefix: keyPrefix,
      idValue: '${layer.id}',
      kind: layer.kind,
      folderCollapsed: layer.collapsed,
      onTap: () => onSelectLayer(layerIdNow(context, layer.id)),
      kindChoices: menu == null || !turnsBetweenKinds(layer)
          ? null
          : () => layerKindChoiceEntries(
              BerthRow.at(context) ?? layer,
              keyPrefix: keyPrefix,
              menu: menu,
            ),
    );
    return switch (layerColorShownBy(layer)) {
      final shown? => LayerColorDots(
        axis: axis,
        keyPrefix: keyPrefix,
        idValue: '${layer.id}',
        color: shown,
        onOpen: switch (onOpenLayerColor) {
          final open? => (anchor, ofThePair) =>
              open(anchor, layerIdNow(context, layer.id), ofThePair),
          null => null,
        },
        child: button,
      ),
      null => button,
    };
  }

  /// The picture of the cel the row stands on, where its rail shows one on
  /// the line ([LayerRowCel]) — a control's slot it is not, so the row is
  /// grabbed by it.
  Widget? _celPicture() {
    final pictures = this.pictures;
    final height = cel?.pictureHeight ?? 0;
    if (pictures == null || height <= 0) return null;
    return alongBox(
      axis,
      layerRowPictureSlot(height),
      child: Align(
        alignment: centerStartAlong(axis),
        child: SizedBox.fromSize(
          size: sizeAlong(
            axis,
            along: layerRowPictureSlot(height) - rowPictureInset,
            across: height,
          ),
          child: RowPicture(layer: layer.id, pictures: pictures),
        ),
      ),
    );
  }

  // ── nesting and the name ──────────────────────────────────────────────

  /// 🚨★★★NESTING LIVES HERE NOW, AND ONLY HERE — THE SAME ON BOTH SURFACES.
  ///
  /// 유저 2026-08-29: the leading run used to spend a 16px cell per level
  /// plus a ↳ cell, which pushed every button right and 「계속밀려서 제대로
  /// 안보이게」 되었다. The buttons keep one x at every depth now; the NAME is
  /// what gives ground, and a clipped name still reads while a clipped button
  /// cannot be pressed. Transposed (유저 2026-08-27: 「x시트 로직적으로 통일하는거
  /// 절대잊지말고」): depth used to be cells in the sheet's LEADING run, which
  /// ran down the very length the name is written in — a two-level cap or
  /// the name clipped to nothing. The guides say the depth — one hairline per
  /// level, drawn inside the name's own box.
  Widget? _depthGuides(ColorScheme colorScheme) =>
      layerRailDepthGuides(axis, depth, colorScheme: colorScheme);

  /// 🚨F-26 (유저 2026-08-24): 「레이어 클릭하고 이름영역 클릭시 **선택되는
  /// 애니메이션같은거 발동**하는데, 없애고 해당영역 클릭시 레이어라벨 빈공간
  /// 클릭이랑 마찬가지로 레이어 자체가 밝아지는 애니메이션 적용되도록.
  /// **규칙단순화**」.
  ///
  /// ⛔The name used to be an InkWell of its own, selecting the layer a
  /// SECOND time on top of the row's press-seek. Two consequences, both the
  /// report: it rippled where the rest of the row does not, and it picked on
  /// the RELEASE where the row picks on the DOWN (T10) — so the same click
  /// meant two different moments depending on which pixel it landed on.
  /// ★The row's own [InstantTapRegion] already covers every pixel of this
  /// area. Taking the InkWell away is not removing a behaviour; it is
  /// removing a SECOND one.
  ///
  /// 🚨F-29 (유저 2026-08-24): 「접기 펼치기 아이콘 위치 조정. 지금 레이어이름
  /// 옆에 붙어있는데, 그게아니라 위치는 항상 고정으로 두고싶기때문에 레이어
  /// 이름영역의 오른쪽정렬로 고정」. ⛔The twirl used to be the last child of
  /// a MIN-width Row inside a left Align, so it sat wherever the name ended
  /// — a different x on every row, and a moving x on a rename. The NAME
  /// takes the space now and the twirl trails it at the region's far edge,
  /// which is the one place it can be that does not depend on what the row
  /// is called.
  ///
  /// I-89 Q1 (유저 2026-10-12): a row's own buttons take their room out of
  /// the name, right-aligned — 「추가로 공간 만드는게아니라 이름공간을 줄여서
  /// 오른쪽정렬로」 — the link among them, beside the reference when a row
  /// has both (「참조/링크가 동시에 될수있는거 말되니까 그런식으로 중복되는
  /// 상황은 중복되도록」). The order was left to me (「버튼별 순서는 알아서
  /// 맡김」): the graph last, so it ends the name as a header's does.
  /// ↩️The link trailed the name's letters, wherever a name happened to end.
  ///
  /// 🗣️F-454 (유저 2026-10-23): 「어태치 접기/펼치기버튼도 사실상 있는것만
  /// 있는 버튼이면서 레전드에도 존재하지않는 버튼이기때문에, 어태치
  /// 접기/펼치기 버튼도 포함해서 위치정하도록. 즉 어태치있으면 접기버튼이
  /// 지금처럼 가장 오른쪽에 오고, 참조버튼 그 왼쪽에 오고. 카메라 레이어는
  /// … 그 자리에 그래프버튼,그왼쪽에 경로버튼」 — the twirl is the last of
  /// the row's own buttons, there only on a row that folds. ↩️Its slot was
  /// reserved on every row (F-29), so a row's own buttons stood a twirl
  /// short of the name's end on the rows that fold nothing.
  ///
  /// 🗣️F-577 (유저 2026-11-10): the S row's speaker and the camera row's
  /// path and graph left the name for the BLEND column, which those rows
  /// leave empty ([_blendCell]). ↩️They stood here (F-443 · F-454).
  Widget _nameArea(
    BuildContext context,
    ColorScheme colorScheme,
    KeptSlots slots,
  ) => Expanded(
    child: Named(
      '$keyPrefix-layer-name-${layer.id}',
      child: Flex(
        direction: axis,
        children: [
          // The letters as long as they are: the ground past them is the
          // name's too, a double click there the label's. ↩️A Flex of one
          // Flexible stood here, which lays its one child exactly as this
          // does — an element more on every row, on every panel reopen
          // (card frame-panels-build-in-one-frame, 2026-10-25).
          Expanded(
            child: Align(
              alignment: centerStartAlong(axis),
              child: slots._keep(
                _Slot.name,
                (
                  layer.name,
                  layer.kind == LayerKind.unread,
                  layer.unreadEntries.isEmpty,
                  isMovieReference(layer),
                  isMoviePastAllowance,
                  cel,
                ),
                _nameText(context),
              ),
            ),
          ),
          ?_linkBadge(colorScheme, LinkKind.link, linkPartners),
          ?_linkBadge(colorScheme, LinkKind.sync, syncPartners),
          ?_referenceButton(),
          ?slots._keep(
            _Slot.foldTwirl,
            groupFold,
            _foldTwirl(context),
          ),
        ],
      ),
    ),
  );

  /// Selection reads by COLOR only (user rule): no bold flip, so the text
  /// never reflows on select — one style on both surfaces
  /// ([layerRowNameStyle], F-26 #1226). Down a column the name is a name you
  /// READ, so the letters stand up and the column begins at the top — the
  /// rail's left-aligned name, transposed (user, 2026-08-08). It used to lie
  /// down AND float in the middle of its own column.
  ///
  /// It dims with the eye, as the colour label beside it does (I-62) — so it
  /// reads the eye the way that label does ([_markChip]), and a flip
  /// rebuilds the name and not the row.
  ///
  /// A row of a kind this build has no word for reads as a hidden row's
  /// does, its warning lit after it (🗣️유저 12-10, card
  /// files-open-across-versions-from-the-public-release -Q3: 「이름 + 경고
  /// 아이콘 행」 — [WarningGlyph]); a row holding timeline entries of types
  /// it has no word for wears the warning alone ([Layer.unreadEntries],
  /// -Q6).
  ///
  /// A movie row keeps the same warning's place, lit while its movie is past
  /// the memory allowance ([isMoviePastAllowance]): 🗣️유저 12-10
  /// (a-session-opens-at-most-eight-movies-Q2 = 1): 「넘는 동영상 행은 빈
  /// 종이 + ⚠ 경고(행 이름 옆, 다른 경고 행과 같은 모양)」 — what makes it
  /// show is the row's 「래스터라이즈」. Kept unlit otherwise: the allowance
  /// moves, and the name does not.
  Widget _nameText(BuildContext context) => RailEyeBuilder(
    layer: layer,
    builder: (context, eye) {
      final unread = layer.kind == LayerKind.unread;
      final movie = isMovieReference(layer);
      final style = layerRowNameStyleFor(
        layerRowNameStyle(context),
        shown: eye.shown && !unread,
      );
      final cel = this.cel;
      final name = cel == null
          ? readableText(axis, layer.name, style: style)
          : SlicedListenableBuilder<String>(
              listenable: cel.moves,
              slice: () => cel.wordOf(layerIdNow(context, layer.id)),
              builder: (context, word) =>
                  readableText(axis, '${layer.name}$word', style: style),
            );
      if (!unread && layer.unreadEntries.isEmpty && !movie) {
        return name;
      }
      final colours = Theme.of(context).colorScheme;
      return Flex(
        direction: axis,
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(child: name),
          if (unread || layer.unreadEntries.isNotEmpty)
            WarningGlyph(
              colours,
              key: ValueKey<String>('layer-unread-${layer.id.value}'),
            ),
          if (movie)
            WarningGlyph(
              colours,
              key: ValueKey<String>('layer-past-allowance-${layer.id.value}'),
              lit: isMoviePastAllowance,
            ),
        ],
      );
    },
  );

  /// The box every glyph button of a row's own stands in — at the end of
  /// the name the link badge and a reference row's file, in the blend
  /// column an SE row's speaker and the camera's path (F-577) — the header
  /// graph's ([LaneGraphToggle]), so the five are one button.
  ///
  /// 🚨F-409 (유저 2026-10-19): 「카메라랑 참조레이어의 참조버튼. 얘네만 다른
  /// 버튼 사용하는거 눈에띄는게 얘네만 누르면 버튼 실루엣이 강조색됨.
  /// 같은버튼 공용화된거 쓰도록」. ↩️The reference and the path wore the box's
  /// edge in an 18px box and lit while their window was open (the 09-11
  /// mockup: beside the name a button had to read as a button, not as a
  /// badge), and the badge stood in an 18px box of its own.
  AppIconButtonBox get _nameButtonBox => railSlotBox(
    axis,
    slot: layerGraphSlotWidth,
    across: layerRailCellAcross,
    iconSize: 15,
  );

  /// One of the buttons at the end of the name, `layer-[slug]` in
  /// [_nameButtonBox] in its [look] — pressed under its own context, so a
  /// popover it opens lands on it.
  Widget _nameButton({
    required String slug,
    required String tooltip,
    required _NameButtonLook look,
    required void Function(BuildContext context)? onPressed,
  }) => Builder(
    builder: (context) => RailGlyphButton(
      name: '$keyPrefix-layer-$slug-${layer.id}',
      tooltip: tooltip,
      size: _nameButtonBox,
      glyph: look.glyph,
      danger: look.danger,
      onPressed: onPressed == null ? null : () => onPressed(context),
    ),
  );

  /// 🗣️I-25 (유저 2026-09-14): 「레이어도 똑같이 버튼누르면 링크 대상 리스트
  /// 표시」 — the badge is the entrance to the link window, a rail button
  /// like the reference button beside it: [kind]'s, while [partners] names
  /// any — the link's, and a 동기컷's row's sync beside it ([LinkKind]).
  Widget? _linkBadge(
    ColorScheme colorScheme,
    LinkKind kind,
    List<String> partners,
  ) {
    if (partners.isEmpty) return null;
    final onOpen = onOpenLayerLinks;
    return _nameButton(
      slug: '${kind.name}-badge',
      tooltip: [kind.title, ...partners].join('\n'),
      // The link reads in the accent whatever the button's own rest
      // colour: it says the row is linked before anything is pressed.
      look: _NameButtonLook(
        RailIconGlyph(kind.glyph, color: colorScheme.primary),
      ),
      onPressed: onOpen == null
          ? null
          : (context) => onOpen(context, layerIdNow(context, layer.id), kind),
    );
  }

  /// The reference button (유저 2026-09-11) at the name area's far end,
  /// right before the fold where the row folds (「레이어 이름 영역의
  /// 오른쪽정렬. 최종적으로 폴더 접기 펼치기가 오른쪽정렬로 마지막에 있을텐데,
  /// 그거 왼쪽」; F-454) — so it stands at one x on every reference row,
  /// whatever the row is called.
  ///
  /// The FILE glyph, icon only (미디어 배치 라운드 3~5 — 「아이콘만(이름은
  /// 툴팁)」), and the press opens the row's reference popover instead of
  /// baking at once. Not the chain: the chain already means "linked layer"
  /// on this same label.
  ///
  /// A row that asks its file for more film than the file has wears
  /// [AppColors.danger] (유저 2026-09-12: 「참조버튼을 빨갛게 만들고, 그걸
  /// 누르면 팝오버 항목중 하나로 내용 띄우도록 하자」). ⛔The BUTTON says it,
  /// not a new badge beside it: the slot is already there on every reference
  /// row, and red on a control the user can press is what makes the popover
  /// the place the detail lives.
  Widget? _referenceButton() {
    final onOpen = onOpenLayerReference;
    if (layer.mediaReference == null || onOpen == null) {
      return null;
    }
    return _nameButton(
      slug: 'reference',
      tooltip: AppText.strings.tlLayerReference,
      look: _NameButtonLook(
        const RailIconGlyph(Icons.insert_drive_file_outlined),
        danger: isReferenceSourceShort,
      ),
      onPressed: (context) => onOpen(context, layerIdNow(context, layer.id)),
    );
  }

  /// An S row's SPEAKER — a mute toggle and nothing more.
  ///
  /// 🗣️F-577 (유저 2026-11-10): 「사운드버튼안의 총볼륨 필요없어지니 삭제하고
  /// 음소거나 솔로버튼도 그냥 삭제. 사운드버튼은 단순하게 음소거/비음소거 역할만
  /// 하는 토글버튼되도록」. ↩️It was a DOOR (R10 R3) to the SE mixer — mute,
  /// solo and the Total — and showed solo in the accent; the Total is the
  /// bar beside it now ([layerTotalVolumeField]) and solo is gone.
  Widget? _speaker() {
    final onToggle = onToggleLayerMute;
    if (layer.kind != LayerKind.se || onToggle == null) return null;
    return _nameButton(
      slug: 'mute',
      tooltip: AppText.strings.audioMute,
      look: _NameButtonLook(
        RailIconGlyph(
          layer.muted ? Icons.volume_off_outlined : Icons.volume_up,
        ),
      ),
      onPressed: (context) => onToggle(layerIdNow(context, layer.id)),
    );
  }

  /// An S row's Total, the opacity bar to 200 % ([layerTotalVolumeField]).
  Widget? _totalVolumeBar() {
    final onEnd = onLayerTotalVolumeChangeEnd;
    if (layer.kind != LayerKind.se || onEnd == null) return null;
    return layerTotalVolumeField(
      layer: layer,
      keyPrefix: keyPrefix,
      axis: axis,
      onChangeEnd: onEnd,
    );
  }

  /// The camera row's path button (I-89 ④, 유저 2026-10-12: 「카메라
  /// 경로표시 설정은 카메라 레이어에 두고싶어. 거기에 버튼으로서. 카메라는
  /// 지금 비지블이랑 불투명도가 어차피 글로벌이라서 이 경로도 글로벌 취급」):
  /// it opens how the canvas shows the camera's path under itself — one value
  /// for every open project, as the row's eye and its dim are. In the blend
  /// column since F-577 ([_cameraBlendCell]).
  Widget? _cameraPathButton() {
    final onOpen = onOpenCameraPath;
    if (!layer.kind.carriesCameraPath || onOpen == null) {
      return null;
    }
    return _nameButton(
      slug: 'camera-path',
      tooltip: AppText.strings.cameraPath,
      look: const _NameButtonLook(RailIconGlyph(Icons.route)),
      onPressed: onOpen,
    );
  }

  /// The camera row's graph button (I-89 ③) — the row being its own
  /// Transform group (㉙), the button its header's. It turns the graph of
  /// the layer the row stands for at the press ([BerthRow]).
  Widget? _graphToggle(BuildContext context) {
    final verbs = laneGraphVerbs;
    if (verbs == null || !headsGraph) return null;
    return LaneGraphToggle(
      kind: LaneGraphToggleKind.graph,
      name: '$keyPrefix-layer-graph-${layer.id}',
      axis: axis,
      on: graphOpen,
      onToggle: () {
        if (laneGraphHeadedBy(BerthRow.at(context) ?? layer, null)
            case final key?) {
          verbs.toggle(key);
        }
      },
    );
  }

  /// The group fold ([groupFold]), shown only when the group exists — the
  /// rail's ONE twirl glyph ([layerRailTwirlIcon]; this arm used to spell
  /// the pair out by hand while the x-sheet read the helper). Same key
  /// grammar on both surfaces so a folder and an attach base read alike
  /// anywhere.
  ///
  /// 🗣️I-175 (유저 2026-11-15): 「어태치 접기/펼치기버튼을 위아래로 나눠서
  /// 위 펼치기 아래 펼치기 이렇게 두개 두고싶음. 위에만 어태치있으면 아래쪽은
  /// 비어있고」 — a base's twirl is two halves in the folder twirl's box, the
  /// upper its rows above and the lower its rows below, a side with none an
  /// empty place (⛔없다가 생기는 UI 금지). The sheet's is the rail's turned
  /// a quarter clockwise (I-175-Q4: 「엑스시트는 그냥 90도 회전시키면
  /// 되잖아」), glyph and all — the upper half to the right, where the sheet
  /// sets the rows above, open pointing there (▸), its lower half open
  /// pointing left (◂), and either shut pointing down (▾).
  ///
  /// A drag from it sweeps the folds down the rail as the eye's does its
  /// column (F-475) — from a half, that half's side.
  Widget? _foldTwirl(BuildContext context) {
    final onToggle = onToggleGroupFold;
    if (!groupFold.has || onToggle == null) return null;
    if (groupFold.folder case final expanded?) {
      return _FoldTwirl(
        name: '$keyPrefix-folder-twirl-${layer.id}',
        layer: layer,
        axis: axis,
        expanded: expanded,
        onToggle: (id) => onToggle(id, null),
      );
    }
    Widget half(AttachedPlacement side, bool? expanded) => switch (expanded) {
      null => const SizedBox(
        width: layerLaneToggleSlotWidth,
        height: railHalfAcross,
      ),
      final expanded => _FoldTwirl(
        name: '$keyPrefix-attach-twirl-${side.name}-${layer.id}',
        layer: layer,
        side: side,
        expanded: expanded,
        onToggle: (id) => onToggle(id, side),
      ),
    };
    return railSlotHalves(
      axis,
      upper: half(AttachedPlacement.above, groupFold.above),
      lower: half(AttachedPlacement.below, groupFold.below),
    );
  }

  // ── the trailing run ──────────────────────────────────────────────────

  List<Widget> _trailingCells(
    BuildContext context,
    ColorScheme colorScheme,
    KeptSlots slots,
  ) => layerRailTrailingCells(
    axis: axis,
    columns: metrics.railColumns,
    optionalColumns: (
      onion: onToggleLayerOnionSkin != null,
      blend: onLayerBlendModeSelected != null && !_twoLines,
    ),
    clip: slots._keep(
      _Slot.clip,
      layer.clipsToBelow,
      _clipToggle(context),
    ),
    matte: slots._keep(_Slot.matte, matteFace, _matteButton()),
    fx: slots._keep(_Slot.fx, fxState, _fxSwitch(context)),
    onion: slots._keep(
      _Slot.onion,
      onionSkinEnabled,
      _onionToggle(context, colorScheme),
    ),
    visibility: slots._keep(_Slot.visibility, null, _visibilityToggle()),
    opacity: slots._keep(
      _Slot.opacity,
      (
        layer.opacity,
        ByIdentity(opacityDragPreview),
        onLayerOpacityChangeEnd == null,
      ),
      _opacitySlot(),
    ),
    blendStep: _keptBlendSteps(slots),
    blend: _keptBlendCell(context, slots),
  );

  Widget? _keptBlendSteps(KeptSlots slots) => slots._keep(
    _Slot.blendStep,
    (layer.blendMode, layer.kind.groupsLayers),
    _blendSteps(),
  );

  Widget? _keptBlendCell(BuildContext context, KeptSlots slots) => slots._keep(
    _Slot.blend,
    (
      layer.kind,
      layer.blendMode,
      layer.muted,
      layer.seSound.totalVolume,
      metrics.railColumns.opacity,
      cel,
      (headsGraph, graphOpen, laneGraphVerbs == null),
      onToggleLayerMute == null,
      onLayerTotalVolumeChangeEnd == null,
      onOpenCameraPath == null,
    ),
    _blendCell(context),
  );

  /// The blend column's cells on a line of their own ([_onTwoLines]).
  List<Widget> _blendCells(
    BuildContext context,
    KeptSlots slots,
  ) => layerRailBlendCells(
    axis: axis,
    columns: metrics.railColumns,
    step: _keptBlendSteps(slots),
    blend: _keptBlendCell(context, slots),
  );

  /// Clip to layer below (I-92): every row that can clip
  /// ([LayerKind.takesClipping]) — every OTHER kind reserves the slot so the
  /// legend header's column icons line up over one Excel-style grid
  /// (R-toolbar round).
  ///
  /// A toggle COLUMN, as the eye's is (F-475, 유저 2026-10-26: 「클리핑버튼도
  /// 위아래 드래그로 여러 버튼 동시조작 가능하게」) — kept in step with the
  /// grid's swipe column list, see [RailSwipeColumnPointer].
  Widget? _clipToggle(BuildContext context) {
    final onToggle = onToggleLayerClip;
    if (onToggle == null || !layer.kind.takesClipping) return null;
    return RailSwipeColumnPointer(
      column: RailSwipeColumn.clip,
      child: ClipButton(
        name: '$keyPrefix-layer-clip-${layer.id}',
        isOn: layer.clipsToBelow,
        size: railSlotBox(
          axis,
          slot: layerClipSlotWidth,
          across: layerRailCellAcross,
          iconSize: 16,
        ),
        onPressed: () => onToggle(layerIdNow(context, layer.id)),
      ),
    );
  }

  /// The track matte's button: every row that can have one
  /// ([LayerKind.joinsMatte]), the slot kept on the others as the clip's is.
  /// No toggle column: it opens a list, or is drawn onto a row.
  Widget? _matteButton() {
    final hands = matte;
    if (hands == null || !layer.kind.joinsMatte) return null;
    return LayerMatteButton(
      keyPrefix: keyPrefix,
      layer: layer,
      face: matteFace,
      hands: hands,
      size: railSlotBox(
        axis,
        slot: layerMatteSlotWidth,
        across: layerRailCellAcross,
        iconSize: 16,
      ),
    );
  }

  /// Attach rows and their 공정 organizer folder hide the fx switch — the
  /// BASE's switch governs what they show, in BOTH orientations: a flip here
  /// would burn an undo step writing a flag nothing reads
  /// ([layerRowWearsFxSwitch], which the sweep and the spread read too).
  ///
  /// I-1: the three toggle COLUMNS own drags that start on them, so a
  /// press-and-drag paints the column down the rows instead of moving the
  /// row. Kept in step with the grid's swipe column list — see
  /// [RailSwipeColumnPointer].
  Widget? _fxSwitch(BuildContext context) {
    final onToggle = onToggleLayerFx;
    if (onToggle == null ||
        !layerRowWearsFxSwitch(
          layer.kind,
          wearsBaseComposite: wearsBaseComposite,
        )) {
      return null;
    }
    return RailSwipeColumnPointer(
      column: RailSwipeColumn.fx,
      child: FxToggleButton(
        name: '$keyPrefix-layer-fx-${layer.id}',
        state: fxState,
        onToggle: () => onToggle(layerIdNow(context, layer.id)),
      ),
    );
  }

  /// Per-layer onion toggle (UI-R17 #5) beside the eye — only brush-holding
  /// rows get the button; rows keep the slot so the control columns stay
  /// aligned; hosts without the callback (no header cell either) skip the
  /// column whole. The sheet went without it until R10 R6's "싹다 넣어".
  Widget? _onionToggle(BuildContext context, ColorScheme colorScheme) {
    final onToggle = onToggleLayerOnionSkin;
    if (onToggle == null || !layer.kind.takesOnionSkin) {
      return null;
    }
    return RailSwipeColumnPointer(
      column: RailSwipeColumn.onion,
      child: RailGlyphButton(
        name: '$keyPrefix-layer-onion-${layer.id}',
        tooltip: onionSkinEnabled
            ? AppText.strings.railOnionSkinOn
            : AppText.strings.railOnionSkin,
        size: railSlotBox(
          axis,
          slot: layerOnionSlotWidth,
          across: layerRailCellAcross,
          iconSize: 15,
        ),
        glyph: RailIconGlyph(
          iconWhileOn(DrawnIcons.onionSkin, on: onionSkinEnabled),
          color: onionSkinEnabled
              ? colorScheme.primary
              : colorScheme.outline.withValues(alpha: 0.45),
        ),
        onPressed: () => onToggle(layerIdNow(context, layer.id)),
      ),
    );
  }

  /// Built from [RailEyes], not from [layer]: a memoized row keeps the
  /// [Layer] it was built with, and the eye is the one thing a flip changes
  /// — so it is the one thing a flip rebuilds (an-eye-rebuilds-its-whole-row).
  Widget _visibilityToggle() => RailSwipeColumnPointer(
    column: RailSwipeColumn.visibility,
    child: RailEyeBuilder(
      layer: layer,
      builder: (context, eye) => LayerVisibilityToggleButton(
        name: '$keyPrefix-layer-visibility-${layer.id}',
        isVisible: eye.on,
        hiddenAbove: eye.hiddenAbove,
        onToggle: () => onToggleLayerVisibility(layerIdNow(context, layer.id)),
      ),
    ),
  );

  /// The camera row's slider drives the camera-view DIM opacity (unified
  /// layer controls); every row shrinks alike so the control columns stay
  /// aligned. Down a column the fader is centred in its slot, because the
  /// column's `stretch` would otherwise widen it to the column.
  Widget? _opacitySlot() {
    if (!layerKindShowsOpacityControl(layer.kind)) return null;
    final field = _opacityField();
    return _horizontal ? field : Center(child: field);
  }

  /// What the BLEND column holds on this row: the mode where the row
  /// composites, and on the two rows that do not, their own buttons.
  ///
  /// 🗣️F-577 (유저 2026-11-10): 「s행은 블렌드행이 비어있으니 그 행 왼쪽에
  /// 사운드버튼두고, 그 오른쪽에 총 볼륨 막대 둠 … 블렌드영역의 중앙정렬로」 ·
  /// 「카메라행도 블렌드행에 경로/그래프버튼 이동. 레전드행의 블렌드 일괄조작은
  /// 지금처럼 카메라랑 s행 무시. 블렌드열이지만 다른게 섞여있다는 느낌으로
  /// 문제없음」.
  Widget? _blendCell(BuildContext context) => switch (layer.kind) {
    LayerKind.se => _ownCell(buttons: [_speaker()], bar: _totalVolumeBar()),
    _ when layer.kind.carriesCameraPath => _cameraBlendCell(context),
    _ => _blendChip(context),
  };

  /// The camera row's path and graph, the graph last as it ended the name
  /// (F-454: 「그 자리에 그래프버튼,그왼쪽에 경로버튼」).
  Widget? _cameraBlendCell(BuildContext context) =>
      _ownCell(buttons: [_cameraPathButton(), _graphToggle(context)]);

  /// A row's own [buttons] and then its [bar], side by side along the rail
  /// and centred in the column; null when none stands. Each keeps its own
  /// size — a button the box the eye stands in, the bar the opacity bar's
  /// length ([layerRailPlateLength]) — and the column is wide enough for
  /// both ([layerBlendSlotWidth]). ↩️The bar stood half again that length
  /// from F-606 (2026-11-16) till I-177 (11-17).
  Widget? _ownCell({required List<Widget?> buttons, Widget? bar}) {
    final standing = buttons.nonNulls.toList();
    if (standing.isEmpty && bar == null) return null;
    final length = layerRailPlateLength(metrics.railColumns.opacity);
    return Center(
      child: Flex(
        direction: axis,
        mainAxisSize: MainAxisSize.min,
        children: [
          ...standing,
          if (bar != null)
            alongBox(
              axis,
              length,
              child: _horizontal ? bar : Center(child: bar),
            ),
        ],
      ),
    );
  }

  /// R27 #6: the blend mode, RIGHTMOST — the user's placement. Within a
  /// host that HAS the column, non-compositing kinds keep the slot so rows
  /// and the legend header stay aligned — two of them fill it with their
  /// own buttons ([_blendCell], F-577); a host without it skips the column
  /// outright, exactly like the onion cell (↩️the storyboard's track rail
  /// was one until I-73, 2026-10-08).
  Widget? _blendChip(BuildContext context) {
    final onSelected = onLayerBlendModeSelected;
    if (onSelected == null || !layerKindShowsBlendControl(layer.kind)) {
      return null;
    }
    Widget chip({required bool passes}) => LayerBlendModeChip(
      axis: axis,
      name: '$keyPrefix-layer-blend-${layer.id}',
      optionKeyPrefix: '$keyPrefix-layer-blend-option-',
      blendMode: layer.blendMode,
      isGroup: layer.kind.groupsLayers,
      passes: passes,
      onBlendModeSelected: (mode) =>
          onSelected(layerIdNow(context, layer.id), mode),
    );
    return switch (cel) {
      null => chip(passes: false),
      (:final passes, :final moves, twoLines: _, pictureHeight: _, wordOf: _) =>
        SlicedListenableBuilder<bool>(
          listenable: moves,
          slice: () => passes(layerIdNow(context, layer.id)),
          builder: (context, now) => chip(passes: now),
        ),
    };
  }

  /// The blend's STEPS ([LayerBlendSteps]) — where the chip is, so the conte
  /// panel's rows — the timeline's own row — wear them too.
  Widget? _blendSteps() {
    final onSelected = onLayerBlendModeSelected;
    if (onSelected == null || !layerKindShowsBlendControl(layer.kind)) {
      return null;
    }
    return LayerBlendSteps(
      nameOf: (way) => '$keyPrefix-layer-blend-step-$way-${layer.id}',
      now: (mode: layer.blendMode, isGroup: layer.kind.groupsLayers),
      axis: axis,
      onSelected: (context, mode) =>
          onSelected(layerIdNow(context, layer.id), mode),
    );
  }

  /// The row's opacity slider, live-following the session's drag preview
  /// when it targets this layer (the master bar sweep, UI-R6 #2). Stood up
  /// like every other control in a column: the fader fills upward and its
  /// readout reads down the column, lying on its side (유저 2026-09-10:
  /// 「x시트의 불투명도바는 세로쓰기 세로표기로」). ⚠️The BAR is still not a
  /// `RotatedBox` — only its writing is; see [FieldSlider.axis].
  Widget _opacityField() => layerOpacityField(
    layer: layer,
    keyPrefix: keyPrefix,
    axis: axis,
    dragPreview: opacityDragPreview,
    onChanged: onLayerOpacityChanged,
    onChangeEnd: onLayerOpacityChangeEnd,
  );
}

/// The row, with what stands in its slots kept from one build to the next
/// ([KeptSlots]).
class TimelineLayerControlsRowState extends State<TimelineLayerControlsRow> {
  /// What the row's slots hold.
  final KeptSlots slots = KeptSlots();

  @override
  Widget build(BuildContext context) {
    slots._of(widget, context);
    return widget._built(context, slots);
  }
}

/// The slots of a layer's controls row that are kept each by itself
/// ([KeptSlots]).
enum _Slot {
  bigRow,
  laneToggle,
  timesheet,
  mark,
  typeButton,
  name,
  foldTwirl,
  clip,
  matte,
  fx,
  onion,
  visibility,
  opacity,
  blendStep,
  blend,
}

/// 🚨A ROW THAT SHOWS SOMETHING ELSE BUILDS THE SLOTS THAT SHOW IT, AND NO
/// OTHER: what stands in each slot is handed back while what IT shows holds
/// ([keptWhileSame]) — the row memo's law ([ControlsRowFace]) one size down.
///
/// 🔬Card a-frames-build-takes-a-fifth-of-a-second-under-the-hand (12-31): on
/// the user's S5_BA a cut and the next show not one row in thirty alike —
/// another name, another label — while of a row's slots nine in thirteen are:
/// the eye, the onion, the fx, the blend. The row's own memo kept none of
/// them, and those buttons were a third of all that a cut change built.
///
/// ⛔A SLOT'S FACTS ARE ALL THAT IT READS OF THE ROW. A verb follows R13-2 as
/// the row's own keep has it: whether there is one is the fact, never which.
/// What a slot reads for itself — the eyes, the theme's faces — it hears
/// itself. Which layer the row stands for is asked at the press
/// ([layerIdNow]), of the berth it stands in — a row in none is its host's to
/// build whole, and keeps nothing.
final class KeptSlots {
  final Map<_Slot, Kept<Object?>> _held = {};
  Object? _readWith;

  /// The layers what is held was built for: a handle in a slot is spelled
  /// with its layer's id, as a kept row's is ([BerthRow]).
  @visibleForTesting
  Iterable<LayerId> get debugBuiltFor => _builtFor.values;
  final Map<_Slot, LayerId> _builtFor = {};
  late LayerId _for;

  /// Reads the slots of [row] from here on: none is kept that was read on
  /// another side or in other colours, and none in a row with no berth.
  void _of(TimelineLayerControlsRow row, BuildContext context) {
    _for = row.layer.id;
    final readWith = (
      row.axis,
      row.keyPrefix,
      ByIdentity(Theme.of(context).colorScheme),
      ByIdentity(BerthRow.at(context) == null ? row : null),
    );
    if (_readWith != readWith) {
      _readWith = readWith;
      _held.clear();
      _builtFor.clear();
    }
  }

  /// What stands in [slot]: [built] — or what was built there before, while
  /// [shown] is what that shows.
  Widget? _keep(_Slot slot, Object? shown, Widget? built) {
    if (built == null) {
      _held.remove(slot);
      _builtFor.remove(slot);
      return null;
    }
    return keptWhileSame(_held, slot, shown, () {
      _builtFor[slot] = _for;
      return built;
    });
  }
}

/// ONE fold twirl as the row shows it ([GroupFoldFace]): open or shut,
/// pressed for the layer the row stands for at the press, and in the colour
/// of what it folds.
///
/// 🗣️I-175 (유저 2026-11-15): 「펼치기버튼은 그걸 기본으로 하고싶으니까
/// (fx펼치기는 제외) … 폴더 비지블off시키면 해당 버튼 비활성화색으로. 이렇게
/// 통일되야 사용자입장에서 알기쉬움」 — lit while a row it folds is SHOWN,
/// off-coloured once none is: a folder by its own eye (I-175-Q2 (나):
/// 「눈이 꺼져있는데 안이 보이는상황이 문제인거임」), a half by the rows on its
/// side ([RailEyes.sideShown]). ⛔The lanes' twirls keep their plain colour
/// — the fx twirl is out by the user's word, not forgotten. Heard past the
/// row memo and kept as the eye is ([RailEyesReader]): a flip of an eye
/// rebuilds the twirl alone, and a cut crossed rebuilds it only where what
/// it shows changed.
class _FoldTwirl extends StatelessWidget {
  const _FoldTwirl({
    required this.name,
    required this.layer,
    required this.expanded,
    required this.onToggle,
    this.axis = Axis.horizontal,
    this.side,
  });

  final String name;
  final Layer layer;
  final bool expanded;
  final ValueChanged<LayerId> onToggle;
  final Axis axis;

  /// The half's side, or null on a folder's twirl.
  final AttachedPlacement? side;

  @override
  Widget build(BuildContext context) {
    final half = side;
    Widget twirl(BuildContext context, bool lit) => LayerFoldTwirl(
      name: name,
      axis: axis,
      expanded: expanded,
      side: half,
      across: half == null ? layerRailCellAcross : railHalfAcross,
      iconSize: half == null ? 16 : railHalfIcon,
      lit: lit,
      onToggle: () => onToggle(layerIdNow(context, layer.id)),
    );
    return RailSwipeColumnPointer(
      column: switch (half) {
        null => RailSwipeColumn.groupFold,
        AttachedPlacement.above => RailSwipeColumn.groupFoldAbove,
        AttachedPlacement.below => RailSwipeColumn.groupFoldBelow,
      },
      child: half == null
          ? RailEyeBuilder(
              layer: layer,
              builder: (context, eye) => twirl(context, eye.shown),
            )
          : RailSideBuilder(
              layer: layer,
              side: half,
              builder: twirl,
            ),
    );
  }
}

/// What a row's group fold SHOWS (I-175): a folder's one twirl ([folder]),
/// or a base's two halves — [above] the upper, folding its rows above, and
/// [below] the lower. Each says open or shut, and null where the row has
/// no such twirl: a half whose side holds no row is an empty place. A
/// value, so the row memo can compare it.
typedef GroupFoldFace = ({bool? folder, bool? above, bool? below});

/// The face of a row that folds nothing.
const GroupFoldFace noGroupFold = (folder: null, above: null, below: null);

/// Whether a [GroupFoldFace] shows a twirl at all.
extension GroupFoldShown on GroupFoldFace {
  bool get has => folder != null || above != null || below != null;
}

/// One fold twirl, answered ONCE (UI-R20 #9): a folder folds its members, an
/// attach base folds its attach rows — by side since I-175 — and a twirl
/// shows only where there are rows to fold.
///
/// Three answers — is there a twirl, is it open, what does it toggle — and
/// both grids' headers derived all three inline, each with its own
/// `row.isFolder ? … : …`, until the x-sheet's copy was found with the
/// comment "the rail's rule verbatim" on it. Verbatim is a copy; this is the
/// rule. `one_fold_twirl_test` keeps it the only one.
///
/// [openOn] is the one predicate's answer for a press on a side — null for
/// a folder's twirl ([groupFoldOpenOn]) — which the face reads and a sweep
/// paints by; [onToggle] the host's one verb, told the side.
typedef TimelineGroupFold = ({
  GroupFoldFace face,
  bool? Function(AttachedPlacement? side) openOn,
  void Function(LayerId layerId, AttachedPlacement? side)? onToggle,
});

/// [row]'s fold over [attachGroups], worked out where the model order is
/// in hand. ↩️It took the rail's own list, which the horizontal rail shows
/// turned over, so an attach folder above its base read as one below it
/// and a half appeared on a side with no row (reported by the 캔버스
/// 베이스 패널 session, 2026-11-19).
TimelineGroupFold timelineGroupFoldFor({
  required TimelineDisplayRow row,
  required AttachGroups attachGroups,
  required void Function(LayerId layerId, AttachedPlacement? side)? onToggle,
}) {
  final sides = attachGroupSidesIn(attachGroups, row.layer.id);
  bool? openOn(AttachedPlacement? side) =>
      groupFoldOpenOn(row.layer, sides, side: side);
  return (
    face: row.isFolder
        ? (folder: openOn(null), above: null, below: null)
        : (
            folder: null,
            above: openOn(AttachedPlacement.above),
            below: openOn(AttachedPlacement.below),
          ),
    openOn: openOn,
    onToggle: onToggle,
  );
}

/// What a button at the end of a name looks like
/// ([TimelineLayerControlsRow]): its glyph, and whether it warns — the
/// reference button, red while its file is short of film.
/// A row's plate, as the row stood on wears it: the one piece of the row a
/// stand changes, so it alone hears one ([RailStand]) — [child],
/// the row's contents, stands as the row built it.
class _StoodPlate extends StatelessWidget {
  const _StoodPlate({
    required this.row,
    required this.colorScheme,
    required this.child,
  });

  final TimelineLayerControlsRow row;
  final ColorScheme colorScheme;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final active =
        RailStand.standsOnRow(context, address: row.address) ?? row.active;
    final plate = row._plate(colorScheme, active: active);
    // What the row's chips stand on: its plate over the panel — and,
    // chromeless over the artwork, no one colour (Q12, [FaceGround]).
    return FaceGround(
      ground: switch (plate?.color) {
        final wash? => FaceGround.washedIn(context, wash),
        null => null,
      },
      child: RowPlate(
        name: active ? '${row.keyPrefix}-selected-layer' : null,
        width: row._size.width,
        height: row._size.height,
        padding: row._padding,
        decoration: plate,
        // The program language's word, as the conte's own rows say it.
        label: active
            ? AppText.strings.semSelectedLayer
            : AppText.strings.semLayer,
        child: child,
      ),
    );
  }
}

final class _NameButtonLook {
  const _NameButtonLook(this.glyph, {this.danger = false});

  final RailIconGlyph glyph;
  final bool danger;
}

/// The blend's STEPS, right of the opacity bar — 🗣️I-203 (유저
/// 2026-12-09): 「불투명도 막대, 오른쪽에 위아래 버튼 추가. 위아래버튼은
/// 같은 칸 안에 위 아래 공간 나눠서. 어태치 버튼 위아래처럼. 내용은 레이어
/// 현재 블렌드 모드 변경. 블렌드 리스트 순서기준 위/아래로 누를때마다
/// 변경」 — the attach fold's split slot ([railSlotHalves]), ▲ a mode up
/// the chip's list ([LayerBlendMode.steppedFrom]) and ▼ one down, picked
/// as the chip picks; a half past an end is dark.
class LayerBlendSteps extends StatefulWidget {
  const LayerBlendSteps({
    super.key,
    required this.nameOf,
    required this.now,
    this.axis = Axis.horizontal,
    required this.onSelected,
  });

  /// What a finder calls the half going 'up' or 'down'.
  final String Function(String way) nameOf;
  final ({LayerBlendMode mode, bool isGroup}) now;
  final Axis axis;

  /// Picks a mode; the context is where the press landed ([layerIdNow]).
  final void Function(BuildContext context, LayerBlendMode mode) onSelected;

  @override
  State<LayerBlendSteps> createState() => _LayerBlendStepsState();
}

class _LayerBlendStepsState extends State<LayerBlendSteps> {
  /// The mode a press counts from: the one picked last, shown yet or not
  /// (F-748 — two presses inside a frame moved one mode).
  final _picked = HandedOver<LayerBlendMode>();

  LayerBlendMode? _nextTo(LayerBlendMode mode, int by) =>
      LayerBlendMode.steppedFrom(
        mode,
        isGroup: widget.now.isGroup,
        by: by,
      );

  void _stepBy(int by) {
    final next = _nextTo(_picked.orBuilt(widget.now.mode), by);
    if (next != null) {
      _picked.note(next);
      widget.onSelected(context, next);
    }
  }

  Widget _half(String way, IconData glyph, String tooltip, int by) =>
      RailGlyphButton(
        name: widget.nameOf(way),
        tooltip: tooltip,
        glyph: RailIconGlyph(glyph),
        onPressed: _nextTo(widget.now.mode, by) == null
            ? null
            : () => _stepBy(by),
        size: railSlotBox(
          Axis.horizontal,
          slot: layerBlendStepSlotWidth,
          across: railHalfAcross,
          iconSize: railHalfIcon,
        ),
      );

  @override
  Widget build(BuildContext context) => railSlotHalves(
    widget.axis,
    upper: _half(
      'up',
      Icons.arrow_drop_up,
      AppText.strings.railBlendModeUp,
      -1,
    ),
    lower: _half(
      'down',
      Icons.arrow_drop_down,
      AppText.strings.railBlendModeDown,
      1,
    ),
  );
}

/// A rail row's ground and its lines — a layer's, and a cel's under it in
/// the layer panel.
BoxDecoration layerRowPlate(ColorScheme colorScheme, {required bool active}) {
  final line = BorderSide(color: colorScheme.outlineVariant);
  return BoxDecoration(
    color: active ? railSelectedRowColor(colorScheme) : colorScheme.surface,
    border: Border(
      left: line.copyWith(width: timelineLayerRowLeadingBorder),
      right: line,
      bottom: line,
    ),
  );
}
