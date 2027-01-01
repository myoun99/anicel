import '../widgets/angle_dial.dart';
import '../widgets/app_icon_button.dart';
import '../widgets/boolean_dot.dart';
import '../widgets/color_strip_popup.dart' show ColorStripButton;
import '../widgets/tone_curve_button.dart';
import '../widgets/value_box_row.dart';
import '../widgets/drag_value_label.dart';
import '../widgets/field_slider.dart' show FieldSlider;
import 'layer_opacity_field.dart' show layerRailBarHeightIn;
import '../widgets/instant_tap_region.dart';
import '../widgets/press_menu_region.dart';
import 'press_menu_scope.dart';
import '../widgets/panel_flyout.dart'
    show
        PanelFlyoutButton,
        PanelFlyoutChip,
        PanelFlyoutChoice,
        PanelFlyoutValueChoices;
import '../widgets/rail_glyph_button.dart';
import '../widgets/scale_chain_button.dart';
import '../widgets/tick_layer.dart';
import '../widgets/warning_glyph.dart';
import '../sliced_value_listenable_builder.dart' show SlicedListenableBuilder;
import '../playback/playback_stillness.dart';
import 'dart:math' as math;
import 'dart:ui' show ClipOp;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

import '../../models/app_input_settings.dart' show AppInput;
import '../../models/color_strip.dart';
import '../../models/drawn_value.dart';
import '../../models/effect_parameter_spec.dart' show EffectParameterSpec;
import '../../models/fx_basis.dart';
import '../../models/key_mark.dart' show KeyMark;
import '../../models/lane_key_walk.dart' show keysAbout;
import '../../models/layer.dart';
import '../../models/layer_kind.dart';
import '../../models/value_motion.dart' show ValueMotion;
import '../../models/timeline_frame_range.dart' show TimelineLaneSelection;
import '../../models/timeline_row_address.dart';
import '../../models/tone_curve.dart';
import '../theme/app_theme.dart' show AppColors, AppShapes;
import 'drawn_value_text.dart';
import 'layer_kind_icon.dart' show layerKindIcon;
import 'layer_label_controls.dart'
    show
        LayerSectionBandCell,
        RailChoiceChip,
        RailSwipeColumn,
        RailSwipeColumnPointer,
        fxGlyph,
        layerLaneChipsSlotWidth,
        layerLanePinSlotWidth,
        layerLaneToggleSlotWidth,
        layerMarkColor,
        layerRailColumnWidthsIn,
        railSelectedRowColor;
import 'timeline_block_look.dart';
import 'timeline_current_row.dart';
import 'se_name_tag_lane_preview.dart' show SeNameTagLanePreview;
import '../text/app_strings.dart' show AppText;
import '../text/model_vocabulary.dart' show FxBasisWords;
import '../text/readout_text.dart'
    show
        ReadoutPart,
        columnValueOf,
        joinReadoutParts,
        readoutParts,
        readsTurns,
        turnsReadoutText;
import 'layer_rail_columns.dart'
    show
        LayerFoldTwirl,
        LayerRailOptionalColumns,
        layerRailDepthGuides,
        layerRailEndPadding,
        layerRailNameIndent,
        layerRailTrailingCells,
        noOptionalRailColumns;
import 'key_mark_glyph.dart' show keyMarkIsHollow, paintKeyMark;
import 'lane_graph.dart'
    show LaneGraphVerbs, LaneGraphsView, TimelineGraphSeat;
import 'lane_graph_seats.dart'
    show laneGraphDrawnLanes, laneGraphHeadedBy, lanePinOf;
import 'lane_graph_toggle.dart';
import 'property_lane_model.dart';
import 'se_name_tag_lane_editing.dart' show parseArgbInput;
import '../widgets/color_swatch_button.dart' show ColorSwatchButton;
import 'transform_lane_policy.dart' show laneSelectionPicksKey;
import 'timeline_block_word.dart';
import '../repaint_props.dart';
import 'timeline_cell_style.dart'
    show
        TimelineBlockWordGrowth,
        timelineBlockNameFontSize,
        timelineBlockWordStyle,
        timelineFittedGlyphFontSize,
        timelineJoiningLineWidth;
import 'timeline_frame_coordinate_policy.dart' show timelineFrameEdge;
import 'timeline_frame_range_gesture.dart'
    show TimelineLaneRangeCallbacks, TimelineLaneRangeGestureLayer;
import 'timeline_frame_span_layout.dart'
    show
        TimelineFrameSpan,
        TimelineFrameSpanLayout,
        TimelineFrameSpanPlacement;
import 'timeline_grid_metrics.dart';
import 'lane_expression_cell.dart' show LaneExpressionCell;
import 'lane_motion.dart';
import 'lane_motion_letter.dart'
    show LaneMotionLetter, laneMotionLetterSpan;
import 'timeline_span_name.dart' show TimelineSpanName;
import 'axis_turn.dart';
import 'still_row.dart';
import 'timeline_frame_geometry.dart'
    show
        TimelineFrameAxisBox,
        TimelineFrameGeometry,
        TimelineFrameGeometryHandle;
import 'timeline_row_built_to.dart'
    show TimelineRowBuiltTo, timelineLaneBuiltTo;
import 'memo_token.dart' show ByIdentity, ByList;
import 'rail_row_presses.dart';

/// A selected lane key rings in ACCENT 1 with a thin silhouette stroke
/// (UI-R23 #4): two-thirds of the old 2px so the ring reads as a hairline,
/// not a second block edge.
const double _selectedLaneKeyBorderWidth = 4 / 3;

/// The ring a key inside the live lane selection wears — every key mark
/// on the frame axis that shows one: a lane's row's, and a header graph's
/// (I-3), where its keys are pressed and carried.
({Color color, double width}) get selectedLaneKeyRing =>
    (color: AppColors.accent, width: _selectedLaneKeyBorderWidth);

/// How short a stood-up lane label may get before its column sheds a
/// control instead — two frame rows of vertical writing, the same floor the
/// x-sheet's layer heading keeps (R10 R6). Long names pack into it; what
/// they must not do is pack into three pixels.
const double _laneLabelFloor = 2 * timelineFrameCellWidth;

/// The stood-up navigator: three 20px buttons.
///
/// ↩️It carried a leading gap of 4 from when the navigator stood under the
/// name (R10 R6). Above the name since I-89-Q17, its gap is the one after
/// it ([_laneStoodNavigatorGap]) — and the column paid that 4 twice, so the
/// navigator stood 4px later than it fit (found by a mutant, 2026-10-16).
const double _laneNavigatorExtent = 3 * _laneKeyButtonHeight;

/// One of a lane's key buttons, the same box on either axis.
const double _laneKeyButtonWidth = 16;
const double _laneKeyButtonHeight = 20;

/// The stood-up switch of a lane's value, its chain or what tells it apart
/// — [AppIconButtonSize.micro]'s height.
const double _laneValueLinkExtent = 18;

/// Between a lane's value and what stands before it, on either axis.
const double _laneValueGap = 4;

/// Between a stood-up lane's navigator and what stands after it.
const double _laneStoodNavigatorGap = 4;

/// A member cell's padding at its END along the rail, past the value.
const double _laneMemberEndPadding = 8;

/// A stood-up cell's padding at either end of its column.
const double _laneColumnEndPadding = 4;

/// A curve chip (I-89 ③) and the gap between two: the colours a lane's
/// numbers are drawn in, at the mock's size (5판).
const double _laneChipSize = 9;
const double _laneChipGap = 2;

/// Between a lane's key buttons and its name, along the rail.
const double _laneNavigatorGap = 6;

/// What the rail lays before a header's twirl, past the section band.
const double _headerLead = 10;

/// A folder's glyph between its twirl and its name, with the gap it keeps
/// from it — a layer row's icon does —, and the gap to the small word after
/// a name ([PropertyLaneRow.aside]).
const double _folderGlyphSize = 14;
const double _folderGlyphGap = 4;
const double _asideGap = 6;

/// The frame a lane row stands on — where its ◆ keys and its value is read
/// and set: its cursor's, or the first without one. A rail's bulk-drag
/// presses a lane it crosses at the same frame (F-475).
int laneRowFrame(ValueListenable<int?>? cursor) => cursor?.value ?? 0;

/// The label cell of one property lane: an AE-style property name, the
/// keyframe navigator (◀ previous key · ◆ toggle key at the playhead · ▶
/// next key) and the property's value at the playhead — tappable to type a
/// new value (which keys it, AE-style) or draggable to scrub it.
///
/// Axis rule: one widget serves both orientations. Horizontal = a rail row
/// under the layer's controls row (the timeline); vertical = a column
/// header cell beside the layer's header (the X-sheet), stacking the same
/// controls vertically.
class TimelineLaneControlsRow extends StatefulWidget {
  const TimelineLaneControlsRow({
    super.key,
    required this.layer,
    required this.lane,
    required this.metrics,
    this.frameCursor,
    this.onSelectFrame,
    this.keyWalk,
    this.laneEdit,
    this.onToggleLaneGroup,
    this.onToggleLaneGroupEnabled,
    this.onSetLaneGroupBasis,
    this.onRasterizeLaneGroup,
    this.onResetLaneGroup,
    this.laneSpan,
    this.axis = Axis.horizontal,
    this.keyPrefix = 'timeline',
    this.width,
    this.height,
    this.leadingInset = 0,
    this.currentRowHooks,
    this.optionalColumns = noOptionalRailColumns,
    this.laneGraphs = LaneGraphsView.none,
    this.laneGraphVerbs,
    this.seat,
    this.folded = false,
  });

  final Layer layer;
  final PropertyLaneRow lane;
  final TimelineGridMetrics metrics;

  /// The frame the row reads its lane AT — the playhead. The row subscribes
  /// to it itself, on a layer of its own (see [build]); null reads frame 0.
  final ValueListenable<int?>? frameCursor;

  /// Extra leading indent (horizontal axis only): the timeline rail's
  /// inline section-tag slot (UI-R5) so lane labels stay aligned with
  /// their layer row's content.
  final double leadingInset;
  final ValueChanged<int>? onSelectFrame;

  /// Where the navigator's ARROWS walk, where it is not the lane's own keys
  /// about [frameCursor] ([LaneKeyWalk]): the conte's projection rows walk
  /// every cut's keys on the film (F-625). Null walks the lane's own — the
  /// timeline's, where a cut's keys are walked inside the cut. The ◆ and
  /// the value stay the lane's, at [frameCursor], either way.
  final LaneKeyWalk? keyWalk;
  final PropertyLaneEditCallbacks? laneEdit;

  /// Group headers: tapping the CHEVRON twirls its member lanes open/closed
  /// (AE group collapse); null leaves the chevron inert. The rest of the
  /// header stands on the row — see [currentRowHooks].
  final void Function(Layer layer, PropertyLaneRow lane)? onToggleLaneGroup;

  /// The group header's own ON/OFF switch (R6: AE's per-effect eyeball).
  /// Only reached for headers whose [PropertyLaneRow.groupEnabled] is set.
  final void Function(Layer layer, PropertyLaneRow lane)?
  onToggleLaneGroupEnabled;

  /// The group header's basis chip (I-120-Q10): what the group reads its
  /// keys by. Only reached for headers whose [PropertyLaneRow.groupBasis]
  /// is set; null leaves the chip out, as [onResetLaneGroup] does its reset.
  final void Function(Layer layer, PropertyLaneRow lane, FxBasis basis)?
  onSetLaneGroupBasis;

  /// The group header's RASTERIZE (I-120 round ②) as the host answers it:
  /// none for a header that has none, its press null where it bakes
  /// nothing now (the slot stays, Q8). Null leaves it out everywhere.
  final LaneGroupPress? onRasterizeLaneGroup;

  /// The group header's RESET (R5, AE's group Reset) as the host answers it,
  /// as [onRasterizeLaneGroup] is. Never deletes a key: it puts the group's
  /// members back to their defaults at the playhead — or at the keys a live
  /// lane-range selection covers.
  final LaneGroupPress? onResetLaneGroup;

  /// The lane-range selection — what a group header's RESET and RASTERIZE
  /// act over ([frameCursor] where none covers the group): the two are
  /// asked again as either moves, so a press that would change nothing is
  /// out at once (F-583). Null asks them as the row is built.
  final ValueListenable<TimelineLaneSelection?>? laneSpan;

  /// Which optional columns the OWNING surface carries, so a group header
  /// lays its trailing controls on the same grid its layer rows do (R5 #7,
  /// user: "그걸 원한 거야").
  ///
  /// A header used to put its fx switch straight after the label, so the
  /// switch landed at a different x on every header — wherever that
  /// header's name happened to end. It rides
  /// [layerRailTrailingCells] now, which is the same skeleton the layer row
  /// above it uses: matching the answer is what keeps the two in ONE column,
  /// and hand-placing it is exactly how it drifted before.
  final LayerRailOptionalColumns optionalColumns;

  /// The rail's header graphs (I-89 ③): which stand open, which lanes are
  /// pinned — what a header's graph button and a member's pin show.
  final LaneGraphsView laneGraphs;

  /// What those buttons tell; null mounts none.
  final LaneGraphVerbs? laneGraphVerbs;

  /// The open header graph this lane is drawn in — its row's
  /// [TimelineDisplayRow.graph] — or null. A seated lane wears its curve's
  /// chips while the graph draws it, and its name fades while it does not.
  final TimelineGraphSeat? seat;

  /// Whether the enlarged graph folds this lane to a thin strip — its row's
  /// [TimelineDisplayRow.folded]: its plate alone, still the lane's to
  /// stand on (the mock's 5판 empties a thinned lane's rail and keeps it
  /// pressable).
  final bool folded;

  /// The owning grid's frame-axis direction (drives only the cell's
  /// composition; every control behaves identically).
  final Axis axis;

  /// Key namespace ('timeline' | 'xsheet') so tests address one
  /// orientation.
  final String keyPrefix;

  /// Explicit cell size; defaults to the horizontal rail-row geometry.
  final double? width;
  final double? height;

  /// Which row the verbs act on, and how to make it THIS one by pressing
  /// the label (R10 #19's rail half). Null leaves the label inert and
  /// unwashed, which is what a passive host wants.
  final TimelineCurrentRowHooks? currentRowHooks;

  /// What the row is built from, each as the row reads it — THE facts
  /// every host keeps a lane's row by: the timeline's rail, the sheet's
  /// headers turned on their side, the conte's rail. ONE list, beside
  /// the fields it lists, so a field added here is a fact there.
  ///
  /// 🚨Card a-rail-lane-row-is-drawn-again-on-every-host-pass (2026-11-07):
  /// lane rows were built again at every pass of their host — a runway step
  /// past the cut's end, a notify that changed nothing — and a row's tick
  /// layer, handed a new child, was laid out and painted again: the row's
  /// still region threw its image away and took another (🔬the six lane rows
  /// of one twirled-open layer, at one runway step). ↩️They stood unkept
  /// because their lane models were new objects at every pass; a host that
  /// hands its lanes back as the same objects while what they are read from
  /// holds (`KeptLaneLists`) makes a lane a fact by identity, as a
  /// listenable is. A host that reads them anew builds its lane rows anew,
  /// as every pass did before. 🔬Card the-conte-rails-lane-rows-are-built-
  /// again-with-the-rail (11-08): the conte's rail was that host — a pick
  /// of an S row drew both tracks' fx heads again — and the third to keep
  /// the row, so its facts came here from the timeline's grids
  /// (`laneControlsRowFacts`, read off a grid's hooks).
  ///
  /// ⛔Its VERBS are not facts: a host binds them once, closing over the
  /// stable session (R13-2, `KeptPiece.facts`), so whether there is one is
  /// the fact, never which. Of [metrics] the row reads the four below and
  /// no other — a zoom step moves none of them.
  Object? get facts => (
    // The lane is made of its layer.
    layer: ByIdentity(layer),
    lane: ByIdentity(lane),
    seat: seat,
    folded: folded,
    layerRowHeight: metrics.layerRowHeight,
    layerControlsWidth: metrics.layerControlsWidth,
    sectionLabelGutterWidth: metrics.sectionLabelGutterWidth,
    railColumns: metrics.railColumns,
    axis: axis,
    keyPrefix: keyPrefix,
    width: width,
    height: height,
    leadingInset: leadingInset,
    optionalColumns: optionalColumns,
    laneGraphs: laneGraphs,
    // What the row listens to itself: the frame it reads its value at and
    // the row stood on.
    frameCursor: ByIdentity(frameCursor),
    // And the frames its arrows walk, where they are not the lane's, with
    // where the walk stands among them — its way to one is a verb, and
    // whether there is a walk is told here: one has a cursor.
    keyWalk: (
      ByIdentity(keyWalk?.cursor),
      keyWalk?.offset,
      keyWalk?.last,
      ByIdentity(keyWalk?.frames),
    ),
    laneSpan: ByIdentity(laneSpan),
    currentRow: ByIdentity(currentRowHooks?.currentRow),
    verbs: (
      onSelectFrame != null,
      laneEdit != null,
      laneEdit?.valueLink != null,
      laneEdit?.onTellApart != null,
      laneEdit?.command != null,
      onToggleLaneGroup != null,
      onToggleLaneGroupEnabled != null,
      onSetLaneGroupBasis != null,
      onRasterizeLaneGroup != null,
      onResetLaneGroup != null,
      laneGraphVerbs != null,
      currentRowHooks?.onStandOnLane != null,
      currentRowHooks?.onSettledPress != null,
    ),
  );

  @override
  State<TimelineLaneControlsRow> createState() =>
      _TimelineLaneControlsRowState();
}

class _TimelineLaneControlsRowState extends State<TimelineLaneControlsRow> {
  Layer get layer => widget.layer;
  PropertyLaneRow get lane => widget.lane;
  String get _keyPrefix => widget.keyPrefix;

  @override
  void dispose() {
    // A label taken away mid-scrub (its row folded under it) never sees the
    // release: what it was showing is dropped once the tree settles — a
    // notifier fired while the tree is being torn down would be too soon.
    final endPreview = widget.laneEdit?.onEndPreview;
    if (_scrubbed != null && endPreview != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => endPreview());
    }
    super.dispose();
  }

  /// The lane's keys about [frame] as its key buttons show them: whether
  /// one stands on it, and the nearest before and after — of the lane's
  /// own, or of the frames its [TimelineLaneControlsRow.keyWalk] walks,
  /// about the frame that walk stands on. ONE search ([keysAbout]).
  _KeysAround _keysAround(int frame) {
    final keyed = lane.keyedFrames;
    final walk = widget.keyWalk;
    final about = walk == null
        ? keysAbout(keyed, frame)
        : keysAbout(walk.frames, _laneKeyWalkFrame(walk));
    return (
      keyed: keyed.contains(frame),
      previous: about.previous,
      next: about.next,
    );
  }

  // AE-style value scrubbing, ONE NUMBER AT A TIME: a number's own box
  // moves it and no other ([_valueBoxes]) by the drag's
  // whole travel, on the label captured where the drag began — and the
  // release commits ONCE through the normal onSetValue path: one undo.
  // ↩️One drag of the whole value moved its first number along x and its
  // second along y, so a hand off its line moved both (유저 2026-10-10:
  // 「x랑 y값 안그래도 같이움직여서 불편했고」).
  //
  // 🚨F-195 (유저 2026-09-27 「레이어에서 값편집이든 … 실시간으로 화면에
  // 보이도록」): each step is SHOWN through the host's preview, not here.
  // This row used to print the scrubbed text on its own while the picture,
  // the handles and every other panel's copy of the value waited for the
  // release; now the value in flight is the session's, and this label reads
  // it back through the row gate like everything else that shows the row.
  // What stays is the gesture's own accounting — where it started, and the
  // last value it reached, for the release to write.
  String? _scrubBaseLabel;
  double _scrubTravel = 0;
  String? _scrubbed;

  void _startScrub(String currentLabel) {
    _scrubBaseLabel = currentLabel;
    _scrubTravel = 0;
    _scrubbed = null;
  }

  /// The number at [part] dragged [pixels] further. The lane's scrub reads
  /// its first number along x and its second along y, so a number hands
  /// its travel to its own axis alone.
  void _scrubPart(int part, double pixels) {
    final base = _scrubBaseLabel;
    final scrub = lane.scrubValue;
    if (base == null || scrub == null) {
      return;
    }
    _scrubTravel += pixels;
    final value = scrub(
      base,
      offsetAlong(
        part == 0 ? Axis.horizontal : Axis.vertical,
        along: _scrubTravel,
        across: 0,
      ),
    );
    // A move inside one step of the value changes nothing to show.
    _show(value);
  }

  /// [value], reached by the operation in hand — a scrub, a turn of the
  /// dial, a colour the wheel passes — SHOWN, for the release to write
  /// ([_endScrub]). One that changes nothing shows nothing new.
  void _show(String? value) {
    if (value == null || value == _scrubbed) {
      return;
    }
    _scrubbed = value;
    widget.laneEdit?.onPreviewValue?.call(layer, lane, _frame, value);
  }

  void _endScrub() {
    final value = _scrubbed;
    _scrubBaseLabel = null;
    _scrubTravel = 0;
    _scrubbed = null;
    if (value != null) {
      widget.laneEdit?.onSetValue?.call(layer, lane, _frame, value);
    } else {
      widget.laneEdit?.onEndPreview?.call();
    }
  }

  /// [typed] in place of the number at [part], and the rest of the value as
  /// it reads — put back in the text form the lane's parser has always
  /// read, so nothing downstream learns about boxes.
  void _typePart(List<ReadoutPart> parts, int part, String typed) =>
      widget.laneEdit?.onSetValue?.call(
        layer,
        lane,
        _frame,
        joinReadoutParts([
          for (final (index, each) in parts.indexed)
            if (index == part)
              (number: typed.trim(), unit: each.unit)
            else
              each,
        ]),
      );

  Widget _navigator(ColorScheme colorScheme) => _onTheFrame(
    _keysAround,
    (context, keys) => _keyButtons(colorScheme, keys),
    // The arrows read the frame their walk stands on, where they have one.
    also: widget.keyWalk?.cursor,
  );

  Widget _keyButtons(ColorScheme colorScheme, _KeysAround keys) {
    final keyedNow = keys.keyed;
    final previousKey = keys.previous;
    final nextKey = keys.next;
    // The arrows go where their walk goes — the lane's own keys otherwise.
    final onSelectFrame =
        widget.keyWalk?.onSelectFrame ?? widget.onSelectFrame;
    final laneEdit = widget.laneEdit;

    // R10 R6: stood up with the rest of the x-sheet header. The three
    // buttons are ~65px side by side and the sheet's columns are 28 — the
    // navigator was the widest thing in a column that no longer exists.
    // Chevrons follow the axis too: on the sheet the previous key is UP.
    final horizontal = widget.axis == Axis.horizontal;
    return Flex(
      direction: widget.axis,
      mainAxisSize: MainAxisSize.min,
      children: [
        _NavigatorButton(
          buttonKey: ValueKey<String>(
            '$_keyPrefix-lane-prev-key-${layer.id}-${lane.laneId}',
          ),
          icon: horizontal ? Icons.chevron_left : Icons.keyboard_arrow_up,
          enabled: previousKey != null && onSelectFrame != null,
          onTap: () => onSelectFrame!(previousKey!),
        ),
        // A drag from the ◆ sweeps the keys down the rail (F-475); the
        // arrows beside it act, they do not switch.
        RailSwipeColumnPointer(
          column: RailSwipeColumn.laneKey,
          child: _NavigatorButton(
            buttonKey: ValueKey<String>(
              '$_keyPrefix-lane-key-toggle-${layer.id}-${lane.laneId}',
            ),
            enabled: laneEdit != null,
            onTap: () => laneEdit!.onToggleKeyAt(layer, lane, _frame),
            child: Transform.rotate(
              angle: 0.785398,
              child: Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(
                  color: keyedNow ? colorScheme.primary : Colors.transparent,
                  border: Border.all(
                    color: keyedNow
                        ? colorScheme.primary
                        : colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
          ),
        ),
        _NavigatorButton(
          buttonKey: ValueKey<String>(
            '$_keyPrefix-lane-next-key-${layer.id}-${lane.laneId}',
          ),
          icon: horizontal ? Icons.chevron_right : Icons.keyboard_arrow_down,
          enabled: nextKey != null && onSelectFrame != null,
          onTap: () => onSelectFrame!(nextKey!),
        ),
      ],
    );
  }

  /// The value cell at the cursor, built again when its label changes.
  Widget _value() => _onTheFrame(
    lane.valueLabel!,
    (context, label) => _valueCell(label),
  );

  /// The VALUE column: the property's value at the playhead — a flag's
  /// ring, a colour's swatch, or its numbers in boxes ([_valueBoxes]). A
  /// drag scrubs a number, a step steps it, and its pencil types it
  /// (Enter commits and keys the value there).
  Widget _valueCell(String valueLabel) {
    final laneEdit = widget.laneEdit;
    // 🚨F-22 (유저 2026-08-24): 「fx의 멤버 편집, **타입에 따라 확실하게
    // 나누기. 지금 싹 다 텍스트임.** … **Bold같은 불리언 타입은 그냥 누르면
    // 전환되는 버튼**이도록」.
    //
    // A flag has two states and no digits, so the value cell IS the
    // control: a tap flips it, and nothing here has to open a text box for
    // someone to type the word `on`. Scrubbing is off for the same reason —
    // there is nothing between the two states to scrub through.
    if (lane.valueKind == PropertyLaneValueKind.boolean &&
        laneEdit?.onSetValue != null) {
      final on = valueLabel == flagLaneWord(true);
      void flip() =>
          laneEdit!.onSetValue!.call(layer, lane, _frame, flagLaneWord(!on));
      // A drag from the ring sweeps the flags down the rail (F-475).
      //
      // 🚨A CLEAR PLATE, as a list's door is (`PanelFlyoutTrigger`): its
      // hover fills its shape under the ring, on the sheet the timeline
      // stands on — and the dock keeps its image (card an-ink-well-
      // repaints-its-material-for-a-hover-it-lays-no-ink-for, 2026-11-25).
      // ↩️An [InkWell], whose highlight had a [Material] paint again.
      return _atValueEnd(
        RailSwipeColumnPointer(
          column: RailSwipeColumn.laneFlag,
          child: RailPlateButton(
            key: ValueKey<String>(
              '$_keyPrefix-lane-toggle-${layer.id}-${lane.laneId}',
            ),
            tooltip: '',
            onPressed: flip,
            shape: AppShapes.container(AppShapes.wellRadius),
            // The app's one boolean (guide-sym ⑥⑧ — 유저 named this very
            // cell: 「네임태그fx의 bold랑 쇼 다이얼로그」). It drew a check
            // box, and a CHECK MARK is what 「선택 표시는 색상만」 names
            // outright.
            child: SizedBox.square(
              dimension: FieldSlider.defaultHeight,
              child: Center(child: BooleanDot(value: on, size: 14)),
            ),
          ),
        ),
      );
    }
    // 🚨A COLOUR IS A SWATCH, NOT A WORD (유저 2026-08-26: 「아직도 멤버의
    // 색부분이 텍스트편집임. **색버튼으로**」). The same round control the
    // canvas surfaces and the onion tints are chosen with, so 「how do I
    // pick a colour」 has one answer everywhere.
    //
    // ⚠️`none` IS a value here, not a missing one, and the swatch says so
    // with its own face — the box behind a name can be turned off, and
    // [ColorSwatchButton.onNone] is the way back to that. The lane knows
    // whether absence is possible; nothing here switches on a lane id.
    //
    // A pick in its window is ONE operation, as a scrub and a turn of the
    // dial are (F-195 · I-132-Q18 b): every colour the wheel passes is shown,
    // and the one it rests on is written once the window closes — one undo.
    // ↩️Every colour the wheel passed was written as it came, a step of
    // history each and the whole cut's pictures asked again for each
    // (F-620-Q1, 유저 2026-11-19: 「레인에서 색 바꿀때 컬러휠 드래그할때」).
    if (lane.valueKind == PropertyLaneValueKind.color &&
        laneEdit?.onSetValue != null) {
      return _atValueEnd(
        ColorSwatchButton(
          keyValue: '$_keyPrefix-lane-color-${layer.id}-${lane.laneId}',
          color: parseArgbInput(valueLabel),
          onChanged: (argb) => _show(formatLaneColorValue(argb)),
          onNone: lane.colorCanBeNone ? () => _show('none') : null,
          onSettled: _endScrub,
        ),
      );
    }
    // 🗣️I-132-Q6 (유저 2026-10-27): 「레인 하나 — 값이 메뉴, 키프레임은
    // 계단」. A menu value has no digits to scrub or type, so the cell is
    // the app's one list picker, and a pick keys the word there.
    if (lane.valueKind == PropertyLaneValueKind.choice &&
        laneEdit?.onSetValue != null) {
      final words = lane.choices;
      final values = lane.choiceValues.isEmpty ? words : lane.choiceValues;
      final held = lane.choiceHeld ?? valueLabel;
      return Padding(
        padding: const EdgeInsets.only(right: FieldSlider.handsReach),
        child: PanelFlyoutButton(
          key: ValueKey<String>(
            '$_keyPrefix-lane-choice-${layer.id}-${lane.laneId}',
          ),
          label: valueLabel,
          expand: true,
          axis: widget.axis,
          entriesBuilder: () => [
            for (var index = 0; index < words.length; index++) index,
          ].asFlyoutValueChoices(
            current: values.indexOf(held),
            choiceOf: (index) => PanelFlyoutChoice(
              key: '$_keyPrefix-lane-choice-${layer.id}-${lane.laneId}-$index',
              label: words[index],
            ),
            onPicked: (index) => laneEdit!.onSetValue!.call(
              layer,
              lane,
              _frame,
              values[index],
            ),
          ),
        ),
      );
    }
    if (lane.valueKind == PropertyLaneValueKind.command) {
      return _commandButton(valueLabel);
    }
    if (lane.drawnBy case final spec?) {
      return _drawnCell(spec, valueLabel);
    }
    if (lane.valueKind == PropertyLaneValueKind.readout) {
      return _atValueEnd(
        Text(
          valueLabel,
          key: ValueKey<String>(_valueKey(0)),
          maxLines: 1,
          softWrap: false,
          style: TextStyle(fontSize: 12, color: AppColors.text),
        ),
      );
    }
    if (lane.bar case final bar?) {
      return _valueBar(bar, valueLabel);
    }
    return _valueBoxes(valueLabel);
  }

  /// What is drawn by hand ([PropertyLaneValueKind.drawn]) as it is — a
  /// curve in its button, a strip of colours as long as the cell — and a
  /// press on it opens the window it is drawn in. A hand there is one
  /// operation, as a scrub is: shown as it goes, written once it lets go.
  Widget _drawnCell(EffectParameterSpec spec, String valueLabel) {
    final editable = widget.laneEdit?.onSetValue != null;
    final keyValue = '$_keyPrefix-lane-drawn-${layer.id}-${lane.laneId}';
    void show(DrawnValue drawn) => _show(drawnValueText(drawn));
    return switch ((drawnValueOf(spec, valueLabel), spec.restsDrawn)) {
      (final ToneCurve curve, _) => _atValueEnd(
        ToneCurveButton(
          keyValue: keyValue,
          title: lane.label,
          curve: curve,
          enabled: editable,
          onChanged: show,
          onSettled: _endScrub,
        ),
      ),
      (final ColorStrip strip, final ColorStrip rest) => Padding(
        padding: const EdgeInsets.only(right: FieldSlider.handsReach),
        child: ColorStripButton(
          keyValue: keyValue,
          title: lane.label,
          strip: strip,
          rest: rest,
          enabled: editable,
          onChanged: show,
          onSettled: _endScrub,
        ),
      ),
      _ => const SizedBox.shrink(),
    };
  }

  /// A COMMAND's button ([PropertyLaneValueKind.command]) — a mask's 「作成」
  /// — in the face of the list the Shape above it is picked from. While what
  /// it asked for is waited on its word wears the accent: colour alone, as
  /// every selection is told.
  ///
  /// 🗣️fx-masks-and-mattes-Q4 (유저 2026-12-17 「그림대로 만든다」): 「레인 값
  /// 칸의 「作成」 명령 버튼」.
  Widget _commandButton(String word) {
    final command = widget.laneEdit?.command;
    Widget button({required bool on}) => RailPlateButton(
      key: ValueKey<String>(
        '$_keyPrefix-lane-command-${layer.id}-${lane.laneId}',
      ),
      tooltip: '',
      onPressed: command == null ? null : () => command.toggle(layer, lane),
      shape: PanelFlyoutChip.faceOf(context, enabled: command != null),
      child: PanelFlyoutChip(
        label: word,
        labelColor: on ? AppColors.accent : null,
        expand: true,
        axis: widget.axis,
        enabled: command != null,
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(right: FieldSlider.handsReach),
      child: command == null
          ? button(on: false)
          : ListenableBuilder(
              listenable: command.changes,
              builder: (context, _) => button(on: command.isOn(layer, lane)),
            ),
    );
  }

  /// Whether a hand sets the value here: not where it is another row's
  /// ([ValueMotion.follow]), which no key of this one moves.
  bool get _takesANumber =>
      widget.laneEdit?.onSetValue != null &&
      laneValueMotion(lane) != ValueMotion.follow;

  /// The value as a BAR ([LaneValueBar]): the settings bar where its cell
  /// has the room for one — its ± and its pencil after it, its name in the
  /// row's name cell, not again inside it — and the micro bar, its number
  /// alone, where it has not ([FieldSlider.narrowestIn]). One bar, its form
  /// the room's (🗣️I-199-Q1, 유저 2026-12-08: 「자리가 넓어지면 보이는것도
  /// 바뀌게」). A drag, a step and a typed number are each one operation,
  /// as a scrub is: shown as it goes, written once when it ends.
  Widget _valueBar(LaneValueBar bar, String valueLabel) {
    final editable = _takesANumber;
    final words = bar.words;
    // The key the value's box wore: it IS that value.
    FieldSlider slider(BuildContext context, {String? label}) => FieldSlider(
      key: ValueKey<String>(_valueKey(0)),
      value: (bar.read(valueLabel) ?? bar.min)
          .clamp(bar.min, bar.max)
          .toDouble(),
      min: bar.min,
      max: bar.max,
      unit: bar.unit,
      fillOrigin: bar.origin,
      valueTextBuilder: words == null ? null : (value, _) => words(value),
      label: label,
      nameInside: false,
      height: layerRailBarHeightIn(context),
      onChanged: editable ? (value) => _show(bar.write(value)) : null,
      onChangeEnd: editable ? (_) => _endScrub() : null,
    );
    return LayoutBuilder(
      builder: (context, room) {
        final settings = slider(context, label: lane.label);
        return room.maxWidth >= settings.narrowestIn(context)
            ? settings
            : slider(context);
      },
    );
  }

  /// The value as the tool settings' NUMBER BOXES ([DragValueLabel.box]),
  /// one for each number, side by side, each with its hands after it — a
  /// single number's box filling the column, so its hands stand where a
  /// pair's second box has its own. The sheet writes the same row, turned
  /// ([_memberColumn]). A drag on a box scrubs its number alone
  /// ([_scrubPart]), a step steps it alone, and its pencil opens it alone
  /// on its number — the whole box a field, no name and no unit.
  ///
  /// 🚨F-22 (유저 2026-08-24): 「**단위 같은 고정요소를 편집창에서 제거**」,
  /// 「**포지션 등 2요소는 각각 편집**(온점 없이)」 — and tool-settings-
  /// panel-tidy (유저 2026-10-10): 「fx에도 텍스트편집하는거 있는데 거기도
  /// 사용하는거 어떻지? x랑 y값 안그래도 같이움직여서 불편했고」 → 「A로하고」;
  /// 「x시트랑 타임라인이랑 동일하게 박스두도록 가능한가? 작아도되니까」;
  /// 「회전의 박스가 다른 박스랑 길이가 살짝 짧거든? … 행 열 느낌나게」.
  /// ↩️The value was blue text shrunk into an 80px column and stacked in
  /// lines down the sheet; a tap opened a field for each number in its
  /// place, and one drag moved both numbers.
  ///
  /// An angle ([readsTurns]) is its turns and its degrees, unnamed, the
  /// dial before them ([_withDial]).
  Widget _valueBoxes(String valueLabel) {
    final parts = readoutParts(valueLabel);
    final turns = readsTurns(parts);
    // A pair prints its unit once, after its second number (`150, 80%` —
    // After Effects' print); each box of the pair wears it.
    final pairUnit = parts.last.unit;
    Widget box(int index, ReadoutPart part) => DragValueLabel.box(
      keyValue: _valueKey(index),
      name: parts.length == 2 && !turns ? _pairNames[index] : null,
      text: '${part.number}${part.unit.isEmpty ? pairUnit : part.unit}',
      turned: widget.axis == Axis.vertical,
      enabled: _takesANumber,
      onOperationStart: () => _startScrub(valueLabel),
      onDragDelta: (pixels) => _scrubPart(index, pixels),
      onOperationEnd: _endScrub,
      onEditSubmit: (typed) => _typePart(parts, index, typed),
    );
    return ValueBoxRow(
      boxes: [
        for (final (index, part) in parts.indexed)
          if (turns && index == 0 && lane.hasDial)
            _withDial(box(index, part), valueLabel)
          else
            box(index, part),
      ],
    );
  }

  /// The angle's dial ([AngleDial]) and its [turns] box after it, in the
  /// place a pair's first box has: the turns are a few digits, and the
  /// degrees keep the second's whole place, so the columns stay columns.
  ///
  /// 🗣️I-132-Q18 b (유저 2026-10-28): 「레인 줄에 작은 다이얼」. A turn of it
  /// is one operation, as a scrub is: shown as it goes, written once on the
  /// release. Upright in the sheet, which stands the value cell up.
  Widget _withDial(Widget turns, String valueLabel) {
    return Row(
      children: [
        RotatedBox(
          quarterTurns: widget.axis == Axis.vertical ? 3 : 0,
          child: AngleDial(
            key: ValueKey<String>(
              '$_keyPrefix-lane-dial-${layer.id}-${lane.laneId}',
            ),
            degrees: columnValueOf(valueLabel) ?? 0,
            enabled: _takesANumber,
            onTurnStart: () => _startScrub(valueLabel),
            onTurned: _turnDial,
            onTurnEnd: _endScrub,
          ),
        ),
        const SizedBox(width: ValueBoxRow.gap),
        Expanded(child: turns),
      ],
    );
  }

  /// The angle where the scrub began, turned [degrees] further by the dial.
  void _turnDial(double degrees) {
    final base = switch (_scrubBaseLabel) {
      final label? => columnValueOf(label),
      null => null,
    };
    if (base == null) {
      return;
    }
    _show(turnsReadoutText(base + degrees));
  }

  /// Where a ring or a swatch stands in the column: at its END, where every
  /// box of the column ends — short of the boxes' hands, as a settings ring
  /// stands short of the grid's end column (`ToolSettingSurface`). ↩️In the
  /// middle, which in a column made for two boxes left it floating; then
  /// at the column's very end, past the boxes.
  Widget _atValueEnd(Widget control) => Padding(
    padding: const EdgeInsets.only(right: FieldSlider.handsReach),
    child: Align(alignment: Alignment.centerRight, child: control),
  );

  /// What a pair's two boxes are called inside them — across, then down.
  static const List<String> _pairNames = ['X', 'Y'];

  /// The key a number's readout wears. The first keeps the key the whole
  /// value had: it IS that value on every lane that holds one number.
  String _valueKey(int part) => part == 0
      ? '$_keyPrefix-lane-value-${layer.id}-${lane.laneId}'
      : '$_keyPrefix-lane-value-${layer.id}-${lane.laneId}-$part';

  /// Pressing anywhere on the label stands on this lane — on the PRESS, as
  /// the layer row's label picks, so a sweep started here stands here first
  /// ([TimelineCurrentRowHooks.onStandOnLane], F-476). OPAQUE so the
  /// padding and the gaps stand too; the navigator buttons, the group
  /// twirl and the value editor sit DEEPER and claim their own presses
  /// (`controlOwnsTap`), which is what makes one press surface over the
  /// whole cell safe.
  Widget _standable(Widget cell) {
    final hooks = widget.currentRowHooks;
    final stand = hooks?.onStandOnLane;
    if (stand == null) {
      return cell;
    }
    final settled = hooks?.onSettledPress;
    // I-188: held or right-clicked, the lane's row menu — after the label's
    // own pick, with the lane the row its verbs take.
    return PressMenuRegion(
      onMenu: (menuContext, held) =>
          PressMenuScope.maybeOf(menuContext)?.row(
            menuContext,
            held,
            LaneRowAddress(layer.id, lane.laneId),
            pick: () => stand(layer.id, lane.laneId),
          ) ??
          false,
      child: InstantTapRegion(
        key: ValueKey<String>(
          '$_keyPrefix-lane-stand-cell-${layer.id}-${lane.laneId}',
        ),
        behavior: HitTestBehavior.opaque,
        pressSeeksFor: AppInput.timelineCellPressSeeks,
        onTap: (_) => stand(layer.id, lane.laneId),
        onSettledTap: settled == null ? null : (_) => settled(),
        child: cell,
      ),
    );
  }

  /// The cell SUBSCRIBES to the current row rather than being rebuilt from
  /// above with it: the claim that moves the row fires on pointer-down
  /// inside gestures that must not notify, and only two rows change
  /// appearance when it moves — so it is built again only when what it
  /// shows of the current row changes ([_shownOf]), as what it shows of the
  /// frame is ([_onTheFrame]). 🔬Card a-rail-lane-row-is-drawn-again-on-
  /// every-host-pass (the Surface, 11-08): built again at every move, every
  /// lane cell laid its layout builders out again, and every lane row of
  /// the rail drew itself again and let its image go — a pick of another
  /// layer changed none of them.
  @override
  Widget build(BuildContext context) {
    final hooks = widget.currentRowHooks;
    // 🚨A TICK LAYER (I-22 ③): the row shows its lane AT the cursor. Its
    // three hosts — the rail, the sheet's header, the storyboard's rail —
    // each subscribed for it, and each rebuild landed bare in the host's
    // layout scope: the rail laid out again and the panel around it
    // repainted on every playback frame. It subscribes itself, inside a
    // layer of its own box's size.
    // 🚨T26 (2026-10-30, measured on the device with every lane open: play
    // p95 22–29ms): only what SHOWS the frame listens to it — the value,
    // the key buttons, a group's preview — each through the app's one law
    // for "built again when what it shows changes" ([_onTheFrame]). A lane
    // that holds still builds nothing as the playhead runs, a moving one
    // its value alone, and the key buttons as a key is crossed.
    // ↩️The whole row was built again on every frame the cursor moved to.
    // ↩️F-587 (유저 2026-11-13): that is the playhead moved by a HAND. While
    // a run moves it, none of the three is asked — each keeps what it
    // showed before the run ([PlaybackStillness]).
    return SizedBox(
      width: _cellWidth,
      height: _cellHeight,
      child: TickLayer(
        // 🚨A LANE ROW IS 「레이어 쪽」 too (유저 확정 2026-08-30): 「레이어
        // 쪽 버튼은 탭다운, 헤더쪽은 손떼면」. Said once for the whole row,
        // so the lane's twirl and its value button cannot drift from the
        // swipe columns standing beside them.
        child: railRowPresses(
          onMenu: null,
          child: hooks == null
              ? _buildCell(context, _shownOf(null))
              : SlicedListenableBuilder<_ShownOfTheCurrentRow>(
                  listenable: hooks.currentRow,
                  slice: () => _shownOf(hooks.currentRow.value),
                  builder: _buildCell,
                ),
        ),
      ),
    );
  }

  /// The frame the cursor stands on now — read by what [_onTheFrame]
  /// builds, and by a press when it lands.
  int get _frame => laneRowFrame(widget.frameCursor);

  /// [builder] over what the row shows of the frame the cursor stands on
  /// ([slice] of it), built again only when that changes — and kept as it
  /// was while a run moves the cursor (F-587, [PlaybackStillness]). A press
  /// reads [_frame] itself, as it lands.
  ///
  /// [also] is a second cursor [slice] reads — a walk's. It is heard as
  /// ONE channel with the row's own where the two are one object, as the
  /// conte's are (its walk stands on the cursor its row reads), or where
  /// the row has none. ⚠️Two different ones are merged at every build,
  /// and the gate under them made anew with the merge: no host hands two.
  Widget _onTheFrame<S>(
    S Function(int frame) slice,
    Widget Function(BuildContext context, S shown) builder, {
    Listenable? also,
  }) {
    final cursor = widget.frameCursor;
    final heard = cursor == null || also == null || identical(cursor, also)
        ? (cursor ?? also)
        : Listenable.merge([cursor, also]);
    if (heard == null) {
      return builder(context, slice(_frame));
    }
    return SlicedListenableBuilder<S>(
      listenable: heard,
      slice: () => slice(_frame),
      stillWhile: PlaybackStillness.of(context),
      builder: builder,
    );
  }

  /// What the cell shows of [currentRow]: whether its plate is lit
  /// ([_plate]), and — on a graph's seat — whether the graph draws its lane.
  _ShownOfTheCurrentRow _shownOf(TimelineRowAddress? currentRow) {
    final seat = widget.seat;
    return (
      lit:
          currentRowIsLane(currentRow, layer.id, lane.laneId) ||
          (lane.isGroupHeader &&
              currentRowIsInsideGroup(
                currentRow,
                layer.id,
                lane.laneId,
                effects: layer.effects,
              )),
      drawn: seat == null
          ? null
          : laneGraphDrawnLanes(seat, currentRow).contains(lane.laneId),
    );
  }

  Widget _buildCell(BuildContext context, _ShownOfTheCurrentRow shown) {
    final colorScheme = Theme.of(context).colorScheme;
    final plate = _plate(colorScheme, lit: shown.lit);
    return _standable(
      lane.isGroupHeader
          ? _headerCell(context, colorScheme, plate)
          : lane.valueKind == PropertyLaneValueKind.expression &&
                !widget.folded
          ? _wordsCell(colorScheme, plate)
          : _memberCell(colorScheme, plate, drawn: shown.drawn),
    );
  }

  /// The lane's PLATE: the shared "you are standing here" wash while this
  /// row is the verbs' subject — or while you are standing INSIDE the group
  /// it leads, so the rail reads as the chain it is (layer ▸ Blur ▸ Radius
  /// all lit, user 2026-08-07).
  Color _plate(ColorScheme colorScheme, {required bool lit}) =>
      lit ? railSelectedRowColor(colorScheme) : AppColors.washDown;

  /// The cell's size, the same for a header and a member: the rail's row
  /// width (the sheet's column) and the row height. Horizontal: the section
  /// bracket occupies the leading gutter beside the rail, and lane labels
  /// indent past the twirl-down chevron slot.
  double get _cellWidth => widget.width ?? widget.metrics.railRowExtent;

  /// What this row has beyond its rail's own row: the room a wider place
  /// gives it — the effects panel's (I-199) — which its VALUE column takes,
  /// the name keeping the rail's. None on a rail, which lays its rows at
  /// its own width. 🗣️I-199-Q1 (유저 2026-12-08), the answer's 「패널만
  /// 가진 것은 「자리」뿐: 값 칸이 넓다」.
  double get _spareRoom =>
      math.max(0, _cellWidth - widget.metrics.railRowExtent);
  double get _cellHeight => widget.height ?? widget.metrics.layerRowHeight;

  /// The cell's box, the same for a header and a member: the plate and its
  /// hairline, filling the size [build] gives the row. A lane row is a
  /// PLATE belonging to the layer above it, not one of the three chrome
  /// surfaces — the same reading its frame-side half takes.
  Widget _cellBox({
    required Color plate,
    required ColorScheme colorScheme,
    required EdgeInsets padding,
    Alignment? alignment,
    required Widget child,
  }) => Container(
    key: ValueKey<String>('$_keyPrefix-lane-label-${layer.id}-${lane.laneId}'),
    padding: padding,
    decoration: BoxDecoration(
      color: plate,
      border: Border.all(color: colorScheme.outlineVariant, width: 0.5),
    ),
    alignment: alignment,
    // What the cell's chips stand on: its plate over the panel (Q12,
    // [FaceGround]).
    child: Builder(
      builder: (context) => FaceGround(
        ground: FaceGround.washedIn(context, plate),
        child: child,
      ),
    ),
  );

  /// The rows' section band continues through lane rows (UI-R6 #5); the
  /// lane indent follows it by [gap]. Null off the rail (the sheet has no
  /// leading inset).
  List<Widget>? _sectionLead(double gap) {
    if (widget.axis != Axis.horizontal || widget.leadingInset <= 0) {
      return null;
    }
    return [LayerSectionBandCell(), SizedBox(width: gap)];
  }

  // ── the group header ──────────────────────────────────────────────────

  /// AE group header ('Transform', an effect): a structural label one indent
  /// LEFT of its member lanes, no navigator/value. The chevron twirls the
  /// group open/closed (default collapsed); pressing the header itself
  /// stands on it. R10 R6: stood up on the sheet, like every other header.
  Widget _headerCell(
    BuildContext context,
    ColorScheme colorScheme,
    Color plate,
  ) {
    Widget laid(double extent) => Flex(
      direction: widget.axis,
      // START on BOTH axes (user, 2026-08-08): the sheet's headers used
      // to center their contents while the rail's began at the leading
      // edge, so the twirl and the name sat at a different place on each
      // surface for no reason either of them has.
      mainAxisAlignment: MainAxisAlignment.start,
      children: [
        ...?_sectionLead(_headerLead),
        _groupTwirl(),
        if (lane.depth > 0) ...[
          SizedBox.square(dimension: _headerNameGap(extent)),
          ?_depthGuides(colorScheme),
        ],
        if (lane.headsAFolder) ...[
          Icon(
            layerKindIcon(LayerKind.folder),
            size: _folderGlyphSize,
            color: colorScheme.onSurface,
          ),
          const SizedBox.square(dimension: _folderGlyphGap),
        ],
        // The name takes the leftover; the controls after it are a fixed
        // grid, so `Expanded` (not `Flexible`) — the trailing run has to
        // start at the same place on every header, and shrink-wrapping
        // the name is what made it start wherever a name happened to end.
        Expanded(child: _headerName(colorScheme)),
        ?_groupGraph(),
        ..._headerTrailing(context, colorScheme),
      ],
    );
    return _cellBox(
      plate: plate,
      colorScheme: colorScheme,
      padding: _headerPadding,
      child: lane.depth == 0 ? laid(0) : _inItsExtent(laid),
    );
  }

  /// The lines a name stands in behind, one a row it was opened out of
  /// ([PropertyLaneRow.depth]) — a folder's own ([layerRailDepthGuides]), in
  /// the name's room: no button moves for them.
  Widget? _depthGuides(ColorScheme colorScheme) =>
      layerRailDepthGuides(widget.axis, lane.depth, colorScheme: colorScheme);

  /// Where a lane's name begins, its lines before it, in a cell [extent]
  /// long: past the key buttons, whether the lane has them or not.
  ///
  /// 🗣️F-774: one place for every row that was opened out of another, so the
  /// lines run on from row to row — a value with no key, and a header among
  /// values, stand theirs where their neighbours do. (The picture shown to
  /// the user 2027-01-01.)
  double _nameSeat(double extent) => widget.axis == Axis.horizontal
      ? 3 * _laneKeyButtonWidth + _laneNavigatorGap
      : _stoodShows(extent, hasValue: true, hasLink: false).navigator
      ? _laneNavigatorExtent + _laneStoodNavigatorGap
      : 0;

  /// What a header leaves between its twirl and its name to begin it there.
  double _headerNameGap(double extent) => math.max(
    0,
    _nameSeat(extent) -
        layerLaneToggleSlotWidth -
        (_sectionLead(_headerLead) == null ? 0 : _headerLead),
  );

  /// [laid] in a cell as long as this one is — asked of the cell on the sheet
  /// alone, where a short one sheds its key buttons ([_stoodShows]).
  Widget _inItsExtent(Widget Function(double extent) laid) =>
      widget.axis == Axis.horizontal
      ? laid(_cellWidth)
      : LayoutBuilder(
          builder: (context, constraints) => laid(constraints.maxHeight),
        );

  EdgeInsets get _headerPadding => widget.axis == Axis.horizontal
      ? const EdgeInsets.only(right: layerRailEndPadding)
      // Along the column only ([_memberPadding]): the lines before its name
      // run on into the next one's.
      : const EdgeInsets.symmetric(vertical: _laneColumnEndPadding);

  /// The TWIRL is the chevron's, not the whole header's (R10 #19's rail
  /// half). A header is a row you stand on and — next round — grab to
  /// reorder the chain; a label that toggles instead would have to be
  /// excluded from both, and that exclusion is exactly the kind of
  /// surface-local rule this rail keeps paying for.
  ///
  /// The app's one twirl, as small as the glyph it was — and a drag from it
  /// sweeps the group twirls down the rail, as the eye's does its column
  /// (F-475).
  Widget _groupTwirl() {
    final onToggleGroup = widget.onToggleLaneGroup;
    return RailSwipeColumnPointer(
      column: RailSwipeColumn.laneGroupToggle,
      child: LayerFoldTwirl(
        name: '$_keyPrefix-lane-group-toggle-${layer.id}-${lane.laneId}',
        axis: widget.axis,
        expanded: lane.groupExpanded,
        across: 16,
        onToggle: onToggleGroup == null
            ? null
            : () => onToggleGroup(layer, lane),
      ),
    );
  }

  /// 'Transform', 'Gaussian Blur' — property names a person reads, so they
  /// stand up on the sheet (user, 2026-08-08).
  ///
  /// An effect of a plugin this device has not greys as the rail's off
  /// glyphs do (🗣️I-132-Q28 a 「회색으로 남고」) — and so does one whose
  /// plugin [failed] to draw.
  Widget _headerLabel(ColorScheme colorScheme, {required bool failed}) {
    final name = readableText(
      widget.axis,
      lane.label,
      style: TextStyle(
        fontSize: 12,
        fontWeight: lane.headsAPart ? null : FontWeight.w600,
        color: lane.notOnDevice || failed
            ? colorScheme.onSurface.withValues(alpha: 0.35)
            : colorScheme.onSurface,
      ),
    );
    final aside = lane.aside;
    return aside == null
        ? name
        : Flex(
            direction: widget.axis,
            spacing: _asideGap,
            children: [
              Flexible(child: name),
              Flexible(
                child: readableText(
                  widget.axis,
                  aside,
                  style: TextStyle(
                    fontSize: 10,
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          );
  }

  /// The header's name, and on a plugin's effect the ⚠ after it —
  /// 🗣️a-failed-plugin-shows-the-cel-silently-Q1 (유저 2026-11-08): 「원래
  /// 셀 + 머리를 회색으로, 이름 뒤 ⚠ 칸은 늘 잡아 둔다」. The mark is always
  /// laid, clear while the plugin drew at the frame the row stands on: only
  /// its colour changes, as the record button's clip mark's does, so the
  /// name never narrows and widens with it.
  ///
  /// Whether it failed at that frame is one more thing the row shows of the
  /// frame: built again where the answer turns — it is asked on the
  /// failures' own news too ([PluginRunFailures]), which the cursor alone
  /// does not carry. ⛔Not kept through a run as the rest of the row's are
  /// ([_onTheFrame]): a warning lights the moment a plugin fails under the
  /// run (🗣️유저 11-14 F-587-Q1, [PlaybackStillness]).
  Widget _headerName(ColorScheme colorScheme) {
    final failures = lane.failures;
    if (failures == null) {
      return _headerLabel(colorScheme, failed: false);
    }
    final cursor = widget.frameCursor;
    return SlicedListenableBuilder<bool>(
      listenable: cursor == null
          ? failures.changes
          : Listenable.merge([failures.changes, cursor]),
      slice: () => failures.failedAt(laneRowFrame(cursor)),
      builder: (context, failed) => Flex(
        direction: widget.axis,
        children: [
          Expanded(child: _headerLabel(colorScheme, failed: failed)),
          WarningGlyph(
            colorScheme,
            key: ValueKey<String>(
              '$_keyPrefix-lane-group-plugin-failed-'
              '${layer.id}-${lane.laneId}',
            ),
            lit: failed,
          ),
        ],
      ),
    );
  }

  /// R5 #7: the group's switch sits in the LAYER ROW'S fx column, through
  /// the layer row's own skeleton. R6 put it straight after the label, which
  /// put it at a different x on every header. The shared `fx` glyph either
  /// way, so restyling fx still happens in exactly one place.
  List<Widget> _headerTrailing(BuildContext context, ColorScheme colorScheme) =>
      layerRailTrailingCells(
        axis: widget.axis,
        columns: widget.metrics.railColumns,
        visibility: _groupRasterize(colorScheme),
        matte: _groupReset(),
        fx: _groupFx(context),
        blend: _groupBasis(),
        optionalColumns: widget.optionalColumns,
        trailingRegion: _groupPreview(),
      );

  /// I-89 ③: the group's graph button — its lanes as one graph, in their
  /// own place, and back — at the end of the header's name, out of its room
  /// (I-89 Q1: 「이름공간을 줄여서 오른쪽정렬로」).
  Widget? _groupGraph() {
    final verbs = widget.laneGraphVerbs;
    final key = laneGraphHeadedBy(layer, lane);
    if (verbs == null || key == null) return null;
    return LaneGraphToggle(
      kind: LaneGraphToggleKind.graph,
      name: '$_keyPrefix-lane-group-graph-${layer.id}-${lane.laneId}',
      axis: widget.axis,
      on: widget.laneGraphs.open.containsKey(key),
      onToggle: () => verbs.toggle(key),
    );
  }

  /// R5: AE's group Reset, in the slot immediately left of fx — the one the
  /// track matte's button owns on layer rows, and the two never appear on
  /// the same row.
  ///
  /// Lit in the accent where it would change something (I-176), out where
  /// it would not (F-583). ↩️Its glyph wore a fixed `onSurfaceVariant`,
  /// which outranked the ink, so an out reset looked as live as a lit one.
  Widget? _groupReset() => _groupPress(
    widget.onResetLaneGroup,
    atThePlayhead: true,
    (press) => RailGlyphButton(
      name: '$_keyPrefix-lane-group-reset-${layer.id}-${lane.laneId}',
      tooltip: AppText.strings.tlResetGroup,
      size: AppIconButtonSize.micro,
      onPressed: press,
      resets: true,
      glyph: const RailIconGlyph(Icons.settings_backup_restore),
    ),
  );

  /// A group header's [verb] — its RASTERIZE or its RESET — as [button]
  /// draws its answer, asked again as what it acts over moves (the
  /// [TimelineLaneControlsRow.laneSpan], and the playhead where it acts
  /// [atThePlayhead]): a press that would change nothing is out at once
  /// (F-583). Its slot is laid either way.
  ///
  /// Drawn again only where the answer turns — shown or not, lit or out
  /// ([SlicedListenableBuilder]) — and a lit press does what the answer
  /// says when it is pressed. ↩️It was drawn again at each step of the
  /// playhead it is asked at, which took a rail's rows off their images
  /// while the playhead ran: 🔬2026-11-11, fourteen of the conte's headers
  /// redrawn through a growth of the runway
  /// (`a_conte_row_keeps_its_image_while_the_runway_grows_test`).
  /// ↩️F-587 (유저 2026-11-13): and where the answer would turn under a run,
  /// it is not asked — the button keeps what it showed before the run
  /// ([PlaybackStillness]).
  Widget? _groupPress(
    LaneGroupPress? verb,
    Widget Function(VoidCallback? press) button, {
    required bool atThePlayhead,
  }) {
    if (verb == null) return null;
    ({bool shown, bool lit}) answer() => switch (verb(layer, lane)) {
      null => (shown: false, lit: false),
      (:final press) => (shown: true, lit: press != null),
    };
    void press() => verb(layer, lane)?.press?.call();
    Widget asked(({bool shown, bool lit}) answer) => answer.shown
        ? button(answer.lit ? press : null)
        : const SizedBox.shrink();
    final scope = [
      if (atThePlayhead) ?widget.frameCursor,
      ?widget.laneSpan,
    ];
    return scope.isEmpty
        ? asked(answer())
        : SlicedListenableBuilder(
            listenable: Listenable.merge(scope),
            slice: answer,
            stillWhile: PlaybackStillness.of(context),
            builder: (_, answer) => asked(answer),
          );
  }

  Widget? _groupFx(BuildContext context) {
    final enabled = lane.groupEnabled;
    if (enabled == null) return null;
    final onToggle = widget.onToggleLaneGroupEnabled;
    return RailSwipeColumnPointer(
      column: RailSwipeColumn.fx,
      child: RailGlyphButton(
        name: '$_keyPrefix-lane-group-fx-${layer.id}-${lane.laneId}',
        tooltip:
            (enabled
                    ? AppText.strings.tlBypassLaneTemplate
                    : AppText.strings.tlApplyLaneTemplate)
                .replaceAll('{name}', lane.label),
        onPressed: onToggle == null ? null : () => onToggle(layer, lane),
        size: AppIconButtonSize.bar,
        glyph: fxGlyph(context, enabled ? LayerFxState.on : LayerFxState.off),
      ),
    );
  }

  /// 🗣️I-120-Q10 「A」: the group's RASTERIZE in the EYE column — a header
  /// has no eye, so the column is free — wearing the hatch the reference
  /// rasterize's window wears, its tooltip naming what it bakes.
  Widget? _groupRasterize(ColorScheme colorScheme) => _groupPress(
    widget.onRasterizeLaneGroup,
    atThePlayhead: false,
    (press) => RailGlyphButton(
      name: '$_keyPrefix-lane-group-rasterize-${layer.id}-${lane.laneId}',
      tooltip: AppText.strings.tlRasterizeFxTemplate.replaceAll(
        '{name}',
        lane.label,
      ),
      size: AppIconButtonSize.micro,
      onPressed: press,
      glyph: RailIconGlyph(
        Icons.texture_outlined,
        color: colorScheme.onSurfaceVariant,
      ),
    ),
  );

  /// I-120-Q10: what the group reads its keys by — each frame, or the head
  /// of the block a frame is in — as a list in the BLEND column (the
  /// user's layout A: a header has no blend, so the column is free). Its
  /// tooltip says what it is the basis of (「적용 대상」 — the user's word).
  Widget? _groupBasis() {
    final basis = lane.groupBasis;
    final onPick = widget.onSetLaneGroupBasis;
    if (basis == null || onPick == null) return null;
    final language = AppText.language;
    final name = '$_keyPrefix-lane-group-basis-${layer.id}-${lane.laneId}';
    return RailChoiceChip<FxBasis>(
      name: name,
      tooltip: AppText.strings.tlFxBasisTemplate.replaceAll(
        '{name}',
        lane.label,
      ),
      optionKeyPrefix: '$name-option-',
      value: basis,
      options: () => FxBasis.values,
      labelOf: (value) => value.labelFor(language),
      marked: basis != FxBasis.frame,
      onPicked: (picked) => onPick(layer, lane, picked),
      axis: widget.axis,
    );
  }

  /// R5 #7: the preview fills the slots RIGHT OF fx as ONE region,
  /// right-aligned — the user's placement ②. It goes through the skeleton
  /// rather than beside it, so it cannot drift from the fx column the way a
  /// hand-placed run did.
  Widget? _groupPreview() {
    final preview = lane.previewText;
    if (preview == null) return null;
    return Align(
      alignment: centerEndAlong(widget.axis),
      child: _onTheFrame(
        preview.tagAt,
        (context, tag) => SeNameTagLanePreview(
          key: ValueKey<String>(
            '$_keyPrefix-lane-group-preview-${layer.id}-${lane.laneId}',
          ),
          name: preview.name,
          // The dialogue SAMPLE follows the Show Dialogue member — the one
          // thing a fixed-string preview does track.
          line: tag.showLine ? preview.line : '',
          tag: tag,
          axis: widget.axis,
        ),
      ),
    );
  }

  // ── a member lane ─────────────────────────────────────────────────────

  Widget _memberCell(
    ColorScheme colorScheme,
    Color plate, {
    required bool? drawn,
  }) {
    if (widget.folded) {
      return _cellBox(
        plate: plate,
        colorScheme: colorScheme,
        padding: EdgeInsets.zero,
        child: const SizedBox.shrink(),
      );
    }
    final hasValue = lane.valueLabel != null;
    final ink = colorScheme.onSurfaceVariant;
    // A lane's name reads down its column on the sheet, through the shared
    // vertical-writing table ([readableText]). One its graph does not draw
    // reads OFF, in the app's one off language (the mock's 0.45, 5판).
    final label = readableText(
      widget.axis,
      lane.shortLabel ?? lane.label,
      whole: lane.label,
      style: TextStyle(
        fontSize: 12,
        color: drawn == false
            ? ink.withValues(alpha: AppColors.offAlpha)
            : ink,
      ),
    );
    final content = _offWhileUnread(
      widget.axis == Axis.horizontal
          ? _memberRow(colorScheme, label, drawn, hasValue: hasValue)
          : _memberColumn(colorScheme, label, drawn, hasValue: hasValue),
    );
    // Right after the section band, not an indent past it (F-409, 유저
    // 2026-10-19: 「fx(변형이든 카메라든 뭐든)의 멤버, < 마름모 > 이름 이거,
    // 이거 다 왼쪽정렬로 왼쪽에 붙어있도록. 공간만들고싶은거임」). ↩️It stood
    // 24 in — one indent right of its group's header.
    final lead = _sectionLead(0);
    return _cellBox(
      plate: plate,
      colorScheme: colorScheme,
      padding: _memberPadding,
      // The rail's `centerLeft` transposed: the START of the main axis,
      // centered across it. The sheet centered on BOTH axes, which is what
      // made its lane names float in the middle of a column whose rail twin
      // begins at the leading edge.
      alignment: centerStartAlong(widget.axis),
      child: lead == null
          ? content
          : Row(
              children: [
                ...lead,
                Expanded(child: content),
              ],
            ),
    );
  }

  /// An expression's row: its name, and its text over the rest of it — on
  /// its side in the sheet, as a lane's value is.
  Widget _wordsCell(ColorScheme colorScheme, Color plate) {
    final words = widget.laneEdit?.words;
    Widget laid(double extent) => Row(
      children: [
        ...?_sectionLead(0),
        SizedBox(width: _nameSeat(extent)),
        ?layerRailDepthGuides(
          Axis.horizontal,
          lane.depth,
          colorScheme: colorScheme,
        ),
        Text(
          lane.label,
          style: TextStyle(fontSize: 12, color: colorScheme.onSurfaceVariant),
        ),
        const SizedBox(width: _laneValueGap),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: words == null
                ? null
                : ListenableBuilder(
                    listenable: words.changes,
                    builder: (context, _) => LaneExpressionCell(
                      name: '$_keyPrefix-lane-words-${layer.id}-${lane.laneId}',
                      said: words.said(layer, lane),
                      onSubmit: (text) => words.write(layer, lane, text),
                    ),
                  ),
          ),
        ),
      ],
    );
    return _cellBox(
      plate: plate,
      colorScheme: colorScheme,
      padding: _memberPadding,
      alignment: centerStartAlong(widget.axis),
      child: _inItsExtent(
        (extent) => widget.axis == Axis.horizontal
            ? laid(extent)
            : RotatedBox(quarterTurns: 1, child: laid(extent)),
      ),
    );
  }

  /// [content] in the app's one off look at the frames its value is not read
  /// at ([PropertyLaneRow.readAt]) — off, and still there to be set.
  ///
  /// The ground the cell stands on ([FaceGround]) is laid over it by what
  /// the off look takes away: the pixels an `Opacity` draws there, with no
  /// layer of its own — a boundary inside a panel costs it its bake
  /// (`an_opacity_is_a_boundary_test`).
  Widget _offWhileUnread(Widget content) => switch (lane.readAt) {
    null => content,
    final readAt => _onTheFrame(
      readAt,
      // Built where it stands: a row with no cursor hands its own context,
      // from above the cell's ground.
      (_, isRead) => Builder(
        builder: (context) => DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            color: isRead
                ? null
                : (FaceGround.of(context) ?? AppColors.surface).withValues(
                    alpha: 1 - AppColors.offAlpha,
                  ),
          ),
          child: content,
        ),
      ),
    ),
  };

  /// Along the cell only, never across it — on the sheet as on the rail.
  /// The sheet's column holds the rail's value row turned on its side, so
  /// it gives it the rail row's breadth: a settings bar's 24 between the
  /// cell's two hairlines, with nothing spent beside it. ↩️8 → 2 a side
  /// (R10 R6: a 28px column cannot spend 16 of it on side padding), and
  /// then 2 left the turned bar 23 and it ran over by one (2026-10-11).
  EdgeInsets get _memberPadding {
    if (widget.axis != Axis.horizontal) {
      return const EdgeInsets.symmetric(vertical: _laneColumnEndPadding);
    }
    return const EdgeInsets.only(right: _laneMemberEndPadding);
  }

  /// Along the rail: navigator, name, value. The NAME takes the leftover and
  /// ellipsises; the VALUE is a fixed column at the end (R5 #20). Two flex
  /// children of equal weight is what put the numbers at a different x on
  /// every row — each was right-aligned inside HALF of whatever its name
  /// left over, and names are not the same length.
  ///
  /// I-89 ③: on a rail that carries the header graphs, the curve's chips
  /// and the pin at the end of the name, before the value, each in a slot
  /// every lane keeps — so the name starts right after the key buttons and
  /// the chips and the pins stand in one column whichever lanes wear them
  /// (I-89-Q17, 유저 2026-10-12: 「키쪽에 기준점같은 이름 텍스트 딱 붙여서
  /// 공간만듬」). On both axes ([_memberColumn]).
  ///
  /// ↩️The chips stood before the name, between it and the key buttons,
  /// and the rail paid the two slots, 44 wider, from 2026-10-11 to 10-12: a
  /// row's own buttons come out of its name (I-89 Q1, 「이름공간을 줄여서
  /// 오른쪽정렬로 … 즉 레이어 이름행이 2개분 줄어드는거지」).
  Widget _memberRow(
    ColorScheme colorScheme,
    Widget label,
    bool? drawn, {
    required bool hasValue,
  }) {
    final graphs = _drawsGraphs;
    return Row(
      children: [
        if (lane.showsKeyNavigator) ...[
          _navigator(colorScheme),
          const SizedBox(width: _laneNavigatorGap),
        ] else
          SizedBox(width: _nameSeat(_cellWidth)),
        ?_depthGuides(colorScheme),
        Expanded(child: label),
        ?_valueSwitch(),
        if (graphs) ...[
          SizedBox(width: layerLaneChipsSlotWidth, child: _curveChips(drawn)),
          SizedBox(width: layerLanePinSlotWidth, child: _lanePin()),
        ],
        const SizedBox(width: _laneValueGap),
        SizedBox(
          // As wide as its boxes' widest number where the rail is shown: a
          // truncated coordinate is a WRONG coordinate. ↩️The readout shrank
          // into a fixed 80 instead.
          width: layerRailColumnWidthsIn(context).laneValue + _spareRoom,
          // Reserved even with nothing to show, so the column survives the
          // rows that carry no readout (the Excel-grid rule the control
          // slots already follow).
          child: hasValue ? _value() : null,
        ),
      ],
    );
  }

  /// The one switch beside a lane's value: its chain, or what tells it
  /// apart — no lane has both.
  Widget? _valueSwitch() => _valueLink() ?? _apartSwitch();

  /// The switch that tells a position apart into its X and its Y, and puts
  /// the two together — After Effects' Separate Dimensions, on the lane
  /// itself where a Scale wears its chain. Always on the rows that have it,
  /// on and off told by colour ([PropertyLaneRow.apart]).
  Widget? _apartSwitch() {
    final tellApart = widget.laneEdit?.onTellApart;
    final apart = lane.apart;
    if (apart == null || tellApart == null) {
      return null;
    }
    return AppIconButton(
      keyValue: '$_keyPrefix-lane-apart-${layer.id}-${lane.laneId}',
      tooltip: AppText.strings.tlLaneTellApart,
      size: AppIconButtonSize.micro,
      isSelected: apart,
      onPressed: () => tellApart(layer, apart: !apart),
      icon: const Icon(Icons.call_split),
    );
  }

  /// THE CHAIN of a lane whose value is a linked pair — a layer's Scale
  /// ([ScaleChainButton], the one the transform tool wears). One press flips
  /// the switch the rail handed over. Always on the row that has one: what a
  /// press changes is its colour, never whether it is there.
  ///
  /// Null on every lane that is not [PropertyLaneRow.linkable], and on a
  /// rail that was handed no chain.
  Widget? _valueLink() {
    final link = widget.laneEdit?.valueLink;
    if (!lane.linkable || link == null) {
      return null;
    }
    return ListenableBuilder(
      listenable: link.changes,
      builder: (context, _) => ScaleChainButton(
        keyValue: '$_keyPrefix-lane-value-link-${layer.id}-${lane.laneId}',
        isOn: link.isOn(),
        onPressed: link.toggle,
      ),
    );
  }

  /// I-89 ③: the colours this lane's numbers are drawn in, while its
  /// group's graph [drawn] it — the graph's key, in the lane's own row
  /// (시안 5판). Nothing while it is not drawn, its slot kept.
  ///
  /// The corner is [AppShapes]' control family, which scales with its size:
  /// the mock's chip at 9px, where a container's absolute corner would
  /// have rounded it into a dot.
  Widget? _curveChips(bool? drawn) {
    final curve = lane.curve;
    if (drawn != true || curve == null) {
      return null;
    }
    return Flex(
      direction: widget.axis,
      children: [
        for (final (index, colour) in curve.parts.indexed) ...[
          if (index > 0) const SizedBox.square(dimension: _laneChipGap),
          DecoratedBox(
            key: ValueKey<String>(
              '$_keyPrefix-lane-chip-${layer.id}-${lane.laneId}-$index',
            ),
            decoration: ShapeDecoration(
              color: colour,
              shape: AppShapes.control(_laneChipSize),
            ),
            child: const SizedBox.square(dimension: _laneChipSize),
          ),
        ],
      ],
    );
  }

  /// Whether this rail draws header graphs at all (I-89 ③) — what keeps a
  /// member's chips and pin slots, whichever lanes wear them.
  bool get _drawsGraphs => widget.laneGraphVerbs != null;

  /// I-89 ③: the lane PINNED to every open graph, or let go — AE's graph
  /// editor set, the one way a lane reaches another group's graph. On a
  /// lane that draws a curve ([lanePinOf]).
  Widget? _lanePin() {
    final verbs = widget.laneGraphVerbs;
    final key = lanePinOf(layer, lane);
    if (verbs == null || key == null) {
      return null;
    }
    return LaneGraphToggle(
      kind: LaneGraphToggleKind.pin,
      name: '$_keyPrefix-lane-pin-${layer.id}-${lane.laneId}',
      axis: widget.axis,
      on: widget.laneGraphs.pinned.contains(key),
      onToggle: () => verbs.togglePin(key),
    );
  }

  /// X-sheet lane column header: the same controls stacked vertically, and
  /// the same rule the LAYER heading beside it follows — the NAME is what a
  /// heading is for, so it is paid first and the controls shed.
  ///
  /// R10 R6: without that, the label was simply `Expanded` over whatever the
  /// navigator and the value left, and at the default dock height 'Position'
  /// packed into 35px — 2.6px per glyph, against the layer heading's
  /// guaranteed 48 one column to its left.
  ///
  /// THE RAIL ROW'S ORDER, TRANSPOSED (user, 2026-08-08): navigator, then
  /// the name, then the value at the far end. The sheet used to lead with
  /// the name and put the navigator after it, so the same three controls
  /// read in two different orders depending on which way the panel was
  /// turned. Value first in the GATE (it is a readout, and the same number
  /// is on the timeline rail), then the navigator (whose diamond is also on
  /// the frame axis). The gaps count too: without them the label's floor
  /// was 4px short of what the gate promised at every rung, and nothing
  /// noticed while the label could still pack.
  ///
  /// THE VALUE IS THE RAIL'S VALUE COLUMN, TURNED: its row as the rail
  /// writes it, a quarter on its side, as Latin turns in vertical writing —
  /// the same length the rail gives it (유저 2026-10-11: 「진짜로
  /// 90도눕혀서 쓰는것처럼 하면 길이 다 타임라인이랑 똑같이 들어갈거같은데
  /// 그렇게하자. 약간 워드에서도 세로쓰기 있는데 뭐 검증된 방식이잖아」).
  /// The steps and the pencil turn with it, − reading as a bar: asked
  /// whether to stand them upright, the user kept them turned (유저
  /// 2026-10-11 「여쭐것 둘다 문제없음」).
  /// ↩️Stood up: two small boxes one under the other, each with its pencil
  /// under it, and no ± (2026-10-10).
  ///
  /// The name starts right under the key buttons, on one line across a
  /// group's columns (I-89-Q17, 유저 2026-10-12: 「x시트만 뒤죽박죽인데
  /// 일정하게 위쪽정렬되도록」): the chips stand at its end with the pin.
  /// ↩️Above it, they pushed it down in the columns long enough to pay them
  /// and not in the rest — a chained lane pays them later.
  Widget _memberColumn(
    ColorScheme colorScheme,
    Widget label,
    bool? drawn, {
    required bool hasValue,
  }) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final link = hasValue ? _valueSwitch() : null;
        final shows = _stoodShows(
          constraints.maxHeight,
          hasValue: hasValue,
          hasLink: link != null,
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (shows.navigator) ...[
              SizedBox(
                height: _laneNavigatorExtent,
                child: lane.showsKeyNavigator ? _navigator(colorScheme) : null,
              ),
              const SizedBox(height: _laneStoodNavigatorGap),
            ],
            ?_depthGuides(colorScheme),
            Expanded(child: label),
            if (shows.link)
              SizedBox(
                height: _laneValueLinkExtent,
                child: Center(child: link),
              ),
            if (shows.chips)
              SizedBox(
                height: layerLaneChipsSlotWidth,
                child: _curveChips(drawn),
              ),
            if (shows.pin)
              SizedBox(
                height: layerLanePinSlotWidth,
                child: Center(child: _lanePin()),
              ),
            if (shows.value) ...[
              const SizedBox(height: _laneValueGap),
              SizedBox(
                height: layerRailColumnWidthsIn(context).laneValue,
                child: RotatedBox(quarterTurns: 1, child: _value()),
              ),
            ],
          ],
        );
      },
    );
  }

  /// What a stood-up member column [extent] long shows: the NAME is paid
  /// first, then each control in turn, and what does not fit is shed.
  ///
  /// 🚨ONE LAW FOR EVERY CONTROL, written once: each is paid after every
  /// control before it that the LANE HAS — not after the ones this column
  /// is showing — so what a column grew to show stays as it grows on. The
  /// order is the gate's (2026-08-08): the value, the navigator, the
  /// chain, the pin, the chips.
  ///
  /// The chain is paid after the value and the navigator, once everything
  /// the column already showed has its room: it links the value, so it is
  /// never there without it, and no key button is shed to make it room.
  /// Asked of the navigator the LANE has, not of whether it is showing — or
  /// the chain would come and go and come again as the column grew.
  ///
  /// I-89 ③: the graph's pin and chips are paid after the chain, asked the
  /// same way — of what the lane HAS, the value it will show among it — so
  /// carrying them sheds nothing the column showed before they came.
  /// ↩️Asked of what was showing, the pin stood in a column too short for
  /// the value and went again as the column grew to take it — a window the
  /// turned value column, as long as the rail's value cell is wide, opened
  /// (2026-10-11).
  /// ↩️The navigator was the last one asked of the value SHOWING: it stood
  /// in a column too short for the value, made way when the value came and
  /// stood again further up (10-11 to 10-16, board:
  /// xsheet-stood-navigator-comes-and-goes). Each control spelled its own
  /// floor then, and the one that drifted is why they are one walk now.
  _StoodShows _stoodShows(
    double extent, {
    required bool hasValue,
    required bool hasLink,
  }) {
    // The lines it stands in behind are the name's own ([_depthGuides]).
    var floor = _laneLabelFloor + layerRailNameIndent(lane.depth);
    bool paid(bool has, double slot) {
      final fits = has && extent >= floor + slot;
      if (has) {
        floor += slot;
      }
      return fits;
    }

    final value = paid(
      hasValue,
      _laneValueGap + layerRailColumnWidthsIn(context).laneValue,
    );
    // Laid on a lane without one too ([_nameSeat]).
    final navigator = paid(
      true,
      _laneStoodNavigatorGap + _laneNavigatorExtent,
    );
    final link = paid(hasValue && hasLink, _laneValueLinkExtent);
    final graphs = _drawsGraphs;
    final pin = paid(graphs, layerLanePinSlotWidth);
    final chips = paid(graphs, layerLaneChipsSlotWidth);
    return (
      value: value,
      navigator: navigator,
      link: link,
      pin: pin,
      chips: chips,
    );
  }
}

/// What a stood-up member column shows of its controls
/// ([_TimelineLaneControlsRowState._stoodShows]).
typedef _StoodShows = ({
  bool value,
  bool navigator,
  bool link,
  bool pin,
  bool chips,
});

/// A lane's keys about the cursor's frame
/// ([_TimelineLaneControlsRowState._keysAround]).
typedef _KeysAround = ({bool keyed, int? previous, int? next});

/// THE FRAMES A LANE'S KEY ARROWS WALK, where they are not the lane's own
/// ([TimelineLaneControlsRow.keyWalk]): [frames], where the walk stands
/// among them ([_laneKeyWalkFrame]), and the way to one ([onSelectFrame]).
///
/// It stands on [cursor]'s frame — which the row listens to itself —
/// [offset] further along [frames]' axis, and no further than [last]: a
/// cut's own frame on the film, held to the cut's own frames, past which
/// the film shows another cut's. A walk that stands on [frames]' own axis
/// has no offset and no last.
///
/// Every part but the way — a verb — is a FACT of the row, [frames] by
/// identity: a host hands the same list back while it holds the same
/// frames, and a new one when a key came or went anywhere it walks — the
/// arrows are asked again then, where the lane itself did not change.
typedef LaneKeyWalk = ({
  ValueListenable<int?> cursor,
  int offset,
  int? last,
  List<int> frames,
  ValueChanged<int> onSelectFrame,
});

/// The frame [walk] stands on now, on its frames' axis.
int _laneKeyWalkFrame(LaneKeyWalk walk) {
  final at = laneRowFrame(walk.cursor) + walk.offset;
  final last = walk.last;
  return last == null || at < last ? at : last;
}

/// What a lane's cell shows of the current row
/// ([_TimelineLaneControlsRowState._shownOf]).
typedef _ShownOfTheCurrentRow = ({bool lit, bool? drawn});

class _NavigatorButton extends StatelessWidget {
  const _NavigatorButton({
    required this.buttonKey,
    required this.enabled,
    required this.onTap,
    this.icon,
    this.child,
  });

  final Key buttonKey;
  final bool enabled;
  final VoidCallback onTap;
  final IconData? icon;
  final Widget? child;

  /// 🚨A CLEAR PLATE, as a list's door is (`PanelFlyoutTrigger`): its
  /// hover fills its shape under the glyph, on the sheet the timeline
  /// stands on — and the dock keeps its image (card an-ink-well-repaints-
  /// its-material-for-a-hover-it-lays-no-ink-for, 2026-11-25). A dead one
  /// shows no hover, as the well did not. ↩️An [InkWell], whose highlight
  /// had a [Material] paint again: a pointer down a lane's keys took the
  /// dock's image again at each.
  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return RailPlateButton(
      key: buttonKey,
      tooltip: '',
      onPressed: enabled ? onTap : null,
      shape: AppShapes.container(AppShapes.wellRadius),
      child: SizedBox(
        width: _laneKeyButtonWidth,
        height: _laneKeyButtonHeight,
        child: Center(
          child:
              child ??
              Icon(
                icon,
                size: 14,
                color: enabled
                    ? colorScheme.onSurfaceVariant
                    : colorScheme.onSurfaceVariant.withValues(alpha: 0.3),
              ),
        ),
      ),
    );
  }
}

/// The frame-axis band of one property lane: a quiet strip with key markers
/// at keyed frames (AE-style: a half for each side of the key —
/// [paintKeyMark]). The markers are drawings; the band under them takes the
/// press ([TimelineLaneKeyMarker]).
///
/// Horizontal = a row under the layer's frame cells (the timeline);
/// vertical = a column beside the layer's frame cells (the X-sheet).
class TimelineLaneFrameRow extends StatelessWidget {
  const TimelineLaneFrameRow({
    super.key,
    required this.layer,
    required this.lane,
    required this.geometry,
    required this.metrics,
    this.windowIsStill = false,
    this.laneRange,
    this.axis = Axis.horizontal,
    this.keyPrefix = 'timeline',
  });

  final Layer layer;
  final PropertyLaneRow lane;

  /// The LIVE frame-axis geometry its box and its pieces are laid by — the
  /// grid's, as its cells row's ([TimelineFrameCellsRow.geometry]).
  ///
  /// ↩️Its host handed the axis' two ends beside it, as they stood when it
  /// built the row: a wider window left the band with no gesture on the
  /// frames it brought and no key of an S row there (2026-12-22, with its
  /// blocks — `timelineRowBuiltTo`).
  final TimelineFrameGeometryHandle geometry;

  final TimelineGridMetrics metrics;

  /// Whether the row's WINDOW is a still region of its own ([stillRow]) —
  /// every lane row of the dock's grids, as their cells rows' are
  /// ([TimelineFrameCellsRow.windowIsStill]).
  ///
  /// 🗣️a-live-dock-frame-costs-a-whole-draw-Q8 (유저 2026-11-07, 「한다 —
  /// 행 그림 영역을 창 상자로」): the window, not the row's box. 🔬The lane
  /// row was the axis laid whole — its spacers and the frames between — and
  /// a still region round it: the runway a drag past the end grows resized
  /// its pieces and threw away the image of every lane row it showed.
  final bool windowIsStill;

  /// The LANE-scoped selection domain (UI-R23 #3 part 2, superseding the
  /// R22-C owner-layer fallback), and since 2026-08-08 the only thing on
  /// this band that answers a pointer wherever it exists: a tap stands
  /// here, a pan outside the selection selects, a pan inside it moves the
  /// selected keys.
  ///
  /// That is the frame BLOCK's rule, which is the point — the key markers
  /// used to sit above this layer with a drag of their own and move a
  /// single key the instant you pulled one, so the same axis had two
  /// grammars depending on whether you happened to grab a diamond.
  ///
  /// Null keeps the band display-only, for a host that hands no lane verbs.
  /// Every timeline and x-sheet lane has one, camera included since
  /// 2026-08-08, and every lane of the storyboard's rail since R5 ③b.
  /// ↩️It named the storyboard's lanes as the display-only ones.
  final TimelineLaneRangeCallbacks? laneRange;

  /// Frame-axis direction; only the band's composition transposes.
  final Axis axis;

  /// Key namespace ('timeline' | 'xsheet').
  final String keyPrefix;

  /// ⛔NO GROUND, NO GRID, NO SEAM (I-44). This band used to paint all
  /// three — its composited wash (F-7), a grid instance of its own on it
  /// (D43-2 재개 c) and its own bottom border (D43-2 재개 d) — and to light
  /// with the standing row (F-25). The grid sheet under the rows does every
  /// one of them now, with the rail's own test for the light
  /// ([timelineRowGround]); the band is its gesture, the line between its
  /// keys and its markers.
  ///
  /// Its box is the grid's frame-axis box, laid at the window and its
  /// pieces by their frames' edges ([TimelineFrameSpanLayout]), as a cells
  /// row's are: where the axis ends lays none of what it draws again. The
  /// band's gesture stands OVER what it draws and outside its still region
  /// — it reaches the axis' end, and draws nothing.
  @override
  Widget build(BuildContext context) {
    final drawn = _drawn();
    final gesture = _gestureLayer();
    final motions = laneRange?.motions;
    return TimelineFrameAxisBox(
      key: ValueKey<String>('$keyPrefix-lane-row-${layer.id}-${lane.laneId}'),
      geometry: geometry,
      crossAxisExtent: _crossExtent,
      axis: axis,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (windowIsStill) stillRow(drawn) else drawn,
          if (gesture != null || motions != null)
            TimelineFrameSpanLayout(
              geometry: geometry,
              crossAxisExtent: _crossExtent,
              axis: axis,
              children: [
                if (gesture != null)
                  TimelineFrameSpan(
                    // Past every end the axis takes: its box is what ends a
                    // press.
                    placement: TimelineFrameSpanPlacement(
                      startIndex: _firstFrame,
                      endIndexExclusive: TimelineFrameGeometry.noEnd,
                    ),
                    // The layer fills a Stack of its own (it is a
                    // [Positioned]).
                    child: Stack(children: [gesture]),
                  ),
                if (motions != null && lane.motion != null)
                  laneMotionLetterSpan(
                    LaneMotionLetter(
                      keyPrefix: keyPrefix,
                      layer: layer,
                      lane: lane,
                      hooks: motions,
                      geometry: geometry,
                      axis: axis,
                    ),
                    at: math.max(_firstFrame, laneMotionFrame(lane)),
                  ),
              ],
            ),
        ],
      ),
    );
  }

  /// The frame the band's axis begins at.
  int get _firstFrame => geometry.value.frameStartIndex;

  double get _cellExtent => metrics.frameCellWidth;

  /// Cross-axis extent: rail-row height in the timeline, column width in
  /// the X-sheet (the transposed metrics carry both as layerRowHeight).
  double get _crossExtent => metrics.layerRowHeight;

  /// [frame]'s leading boundary along this band — the frame axis' one law
  /// ([timelineFrameEdge]), from the band's first frame.
  double _edge(int frame) =>
      timelineFrameEdge(frame, _cellExtent) -
      timelineFrameEdge(_firstFrame, _cellExtent);

  /// ONE metric law for every marker on this axis — see
  /// [timelineLaneKeyMarkerSize] / [timelineLaneUnionKeyMarkerSize] — in
  /// [frame]'s cell as the axis lays it, between its two boundaries
  /// ([_edge]): the cell a camera row's key fills too ([timelineLaneKeySpan]
  /// reads its laid-out box). Build-time is correct HERE: the band rebuilds
  /// on zoom.
  ///
  /// ↩️It read the zoom ([_cellExtent]), which was the cell while every
  /// zoom was a whole pixel (D39, 08-18); since F-220 a cell is its zoom
  /// give or take a pixel, and the band's union and the camera row's stood
  /// a fraction of one apart (F-403 opens a cut at 19.2).
  Size _markerSizeAt(int frame) => timelineLaneKeyMarkerSizeOf(
    _crossExtent,
    frameCellExtent: _edge(frame + 1) - _edge(frame),
    heads: lane.isGroupHeader,
  );

  /// The mark's box grown by 4px each side, either way held to the row —
  /// the floor yields to the room, as a mark's does ([_markInCell]): a lane
  /// the enlarged graph folds is thinner than it (I-89 ③D).
  Size _hitSizeAt(int frame) {
    double grown(double side) => (side + 8)
        .clamp(math.min(14.0, _crossExtent), _crossExtent)
        .toDouble();
    final mark = _markerSizeAt(frame);
    return Size(grown(mark.width), grown(mark.height));
  }

  /// Whether the band builds [frame]'s key, built to [builtTo].
  bool _builds(int frame, int builtTo) =>
      frame >= _firstFrame && frame < builtTo;

  /// The line between this lane's keys ([TimelineLaneKeysLine]) over each
  /// of its stretches ([timelineKeysLineStretches]) — the part of it the
  /// band is built over, UNDER the markers.
  Iterable<Widget> _keysLines(int builtTo) sync* {
    for (final span in timelineKeysLineStretches(lane)) {
      if (span.last < _firstFrame || span.first >= builtTo) {
        continue;
      }
      final from = math.max(span.first, _firstFrame);
      final past = math.min(span.last + 1, builtTo);
      yield TimelineFrameSpan(
        placement: TimelineFrameSpanPlacement(
          startIndex: from,
          endIndexExclusive: past,
        ),
        child: TimelineLaneKeysLine(
          key: ValueKey<String>(
            '$keyPrefix-lane-keys-line-${layer.id}-${lane.laneId}-'
            '${span.first}',
          ),
          axis: axis,
          cells: past - from,
          layer: layer,
          startsAtKey: from == span.first,
          endsAtKey: past == span.last + 1,
          // The marks the band draws ([_keyMarkers]).
          rings: [
            for (final frame in timelineHollowKeyFrames(lane))
              if (frame >= from && frame < past) (cell: frame - from, band: 1),
          ],
        ),
      );
    }
  }

  bool get _comesRound =>
      laneValueMotion(lane).comesRoundAt(
        lane.keyMarks.keys,
        past: TimelineFrameGeometry.noEnd,
      ).isNotEmpty;

  /// Where the lane's keys come round again past the last of them, hollow.
  Widget _keysAgain() => SlicedListenableBuilder<int>(
    listenable: geometry,
    // A far axis grows by the frame under a drag past its end: they are laid
    // again now and then, not at each.
    slice: () =>
        (geometry.value.frameEndIndexExclusive / _againBy).ceil() * _againBy,
    builder: (context, past) => laneKeysAgainSpan(
      lane: lane,
      at: lane.keyMarks.keys.reduce(math.max),
      past: past,
      axis: axis,
    ),
  );

  static const int _againBy = 480;

  /// The band-wide LANE gesture (UI-R23 #3 part 2), OVER what the band
  /// draws — its line, its marks and its names are drawings, which no
  /// press is for: pans on the band select THIS lane. The GROUP HEADER
  /// band selects too (R26 #3): its anchor spans the WHOLE member group —
  /// the "모두에 적용되는 그 행", collapsed state included.
  Widget? _gestureLayer() {
    final range = laneRange;
    if (range == null) return null;
    return TimelineLaneRangeGestureLayer(
      key: ValueKey<String>(
        '$keyPrefix-lane-range-gesture-${layer.id}-${lane.laneId}',
      ),
      layer: layer,
      laneId: lane.laneId,
      frameStartIndex: _firstFrame,
      frameCellExtent: _cellExtent,
      crossAxisExtent: _crossExtent,
      callbacks: range,
      axis: axis,
    );
  }

  /// What the band draws, laid by its frames' edges — the markers following
  /// the LIVE lane selection (value-only — no row rebuild) so the accent-1
  /// rings track drags per step.
  Widget _drawn() {
    Widget laid(TimelineLaneSelection? selection) => TimelineRowBuiltTo(
      reach: (axisEnd) => timelineLaneBuiltTo(lane, axisEnd),
      geometry: geometry,
      builder: (context, builtTo) => TimelineFrameSpanLayout(
        geometry: geometry,
        crossAxisExtent: _crossExtent,
        axis: axis,
        children: [
          ..._keysLines(builtTo),
          if (_comesRound) _keysAgain(),
          ..._markers(selection, builtTo),
        ],
      ),
    );
    final listenable = laneRange?.selection;
    if (listenable == null) return laid(null);
    return ValueListenableBuilder(
      valueListenable: listenable,
      builder: (context, selection, _) => laid(selection),
    );
  }

  /// R27 #14: the selection BAND is no longer painted here. It rides the
  /// cursor overlay with the cell selection's exact geometry and
  /// decoration, so a key span and a cell span read as one language. (The
  /// band is above the markers there; the key RING below still marks which
  /// keys are in the span.)
  List<Widget> _markers(TimelineLaneSelection? selection, int builtTo) => [
    ..._keyMarkers(selection, builtTo),
    ..._keyNames(builtTo),
  ];

  List<Widget> _keyMarkers(TimelineLaneSelection? selection, int builtTo) => [
    for (final frame in lane.keyedFrames)
      if (_builds(frame, builtTo)) _keyMarker(frame, selection),
  ];

  /// Selected markers ring in ACCENT 1 (UI-R23 #3/#4): the LANE selection
  /// owns the ring now — frame selection is a separate domain and never
  /// rings lane keys. Header union diamonds ring on a whole-group selection
  /// (R26 #3).
  ///
  /// In the middle of its cell, either way: a hit box wider than the cell
  /// (a narrow zoom) stands out past both its edges alike.
  Widget _keyMarker(int frame, TimelineLaneSelection? selection) {
    final hit = _hitSizeAt(frame);
    return TimelineFrameSpan(
      placement: TimelineFrameSpanPlacement(
        startIndex: frame,
        mainExtent: hit.width,
        mainInset: (_edge(frame + 1) - _edge(frame) - hit.width) / 2,
        crossInset: _crossExtent / 2 - hit.height / 2,
        crossExtent: hit.height,
      ),
      child: TimelineLaneKeyMarker(
        key: ValueKey<String>(
          '$keyPrefix-lane-key-${layer.id}-${lane.laneId}-$frame',
        ),
        mark: lane.keyMarkAt(frame),
        axis: axis,
        markerSize: _markerSizeAt(frame),
        layer: layer,
        selected: laneSelectionPicksKey(
          selection,
          layer.id,
          lane.laneId,
          frame,
        ),
      ),
    );
  }

  /// The key's NAME — "same name, same value" made visible where the link
  /// lives (user 2026-07-30), in the middle of its cell over the mark (㉗,
  /// F-17-Q1 답 B).
  ///
  /// ↩️It used to be gone below 14px cells and on the X-sheet — both mine,
  /// 2026-08-11, when the name stood BESIDE the diamond: a word squeezed
  /// between two diamonds read as noise, and a one-cell column had no
  /// "right of the diamond". The name has sat in its own cell since F-17,
  /// so neither reason survived, and the block-word law answers a narrow
  /// cell the way it answers every block: the word keeps its type and
  /// narrows into the cell (B, 유저 2026-09-24 — 「뭐든」).
  List<Widget> _keyNames(int builtTo) => [
    for (final entry in lane.keyNames.entries)
      if (_builds(entry.key, builtTo)) _keyName(entry.key, entry.value),
  ];

  /// ㉗: EVERY key name sits in the middle of its cell — and since F-17
  /// every key name is PRINTED the same way too.
  ///
  /// 🚨THE MEMBER USED TO SIT BESIDE ITS DIAMOND ON MY SAY-SO, not the
  /// user's. 유저 원문 ㉗ said 「**유니언 이름은** 오른쪽 위가 아니라 칸 중앙」
  /// — the union only — and I extended it into a rule for members and wrote
  /// the reason here as if it were theirs. `F-17-Q1` put the real question
  /// to them on 08-26 and the answer was **B — 「마크는 그대로, 이름만 칸
  /// 중앙에」**, with the objection I had assumed waved off in one line:
  /// 「키가 있는건 글자로도 아니까 아무문제없어」.
  ///
  /// ⛔So the 6px mark stays 6px (that was option A, and it was not chosen),
  /// and the name moves to the centre over it. The word itself is what says
  /// a key is there. Display only: the band's own gestures (stand, select,
  /// move) own this axis, and a label is not a second grammar.
  ///
  /// 🚨AND THE MEMBER'S WORD WORE A SECOND RULE — the band's grey and a
  /// smaller type — on my say-so again ("a member's mark is not paper").
  /// 유저 2026-09-01: 「키에 이름 지정시, 헤더엔 제대로 중앙에 검정색으로
  /// 텍스트뜨는데 멤버엔 왜 텍스트가 회색계열인지? … 다른 규칙 두지말라했는데
  /// 왜 자꾸 멋대로 하는거지? 아예 통일하라고」. One print now: the frame
  /// block's type rule, in the paper's ink, one size on the header and the
  /// member alike.
  Widget _keyName(int frame, String text) => TimelineFrameSpan(
    placement: TimelineFrameSpanPlacement(
      startIndex: frame,
      endIndexExclusive: frame + 1,
    ),
    child: IgnorePointer(child: _LaneKeyName(text: text, layer: layer)),
  );
}

/// A named key's label, centred in its cell — a block word whose block is
/// that one cell ([TimelineBlockText]), in a frame block name's type at
/// every zoom and on every row: it narrows into its cell instead (B, 유저
/// 2026-09-24).
///
/// ↩️Its type was a fixed 8px, sized to sit inside the mark (F-367 —
/// [timelineBlockNameFontSize]).
///
/// ↩️It was CLIPPED to the cell (「the first letters are what tell two names
/// apart」 — mine, 2026-08-11) and its type shrank with the zoom; the law
/// every block word keeps now narrows it instead, so the whole name stays.
///
/// 🪦`nameRoom` (the room before the next diamond) and `_laneKeyNameExtent`
/// (a 9px strip above the mark) went with the beside-the-diamond layout
/// they existed to serve — `F-17-Q1` 답 B.
class _LaneKeyName extends StatelessWidget {
  const _LaneKeyName({required this.text, required this.layer});

  final String text;

  /// The row whose key it names — its ink is the key's ([timelineRowLookOf]).
  final Layer layer;

  @override
  Widget build(BuildContext context) {
    final style = DefaultTextStyle.of(context).style;
    return TimelineBlockText(
      text: text,
      // One cell: the word is centred on both axes whichever way the frame
      // axis runs.
      place: (
        axis: Axis.horizontal,
        cells: 1,
        cellIndex: 0,
        growth: TimelineBlockWordGrowth.towardBlockEnd,
        acrossAlignment: 0,
      ),
      // The frame block's own print — ink, size, weight and the box that
      // makes centring read as centred (유저 2026-09-12: 「내부에 있는 텍스트
      // 디자인? 색도 똑같이 그대로 재사용」).
      style: timelineBlockWordStyle(
        style,
        ink: timelineRowLookOf(context, layer).ink,
        fontSize: timelineBlockNameFontSize(style),
        bold: true,
      ),
    );
  }
}

/// ㉗ (user, 2026-08-12): 「fx(트랜스폼) 헤더의 유니언 마크를 카메라처럼
/// 크게. 멤버 유니언들의 합이라는 느낌이 나야 한다」 — a summary mark
/// stands for several keys at once, so drawing it the size of one of
/// them said the opposite. Relational rather than a second literal: a
/// union is HALF AGAIN a member's key, and it can never outgrow the row
/// it sits in.
///
/// 🚨B4-③ (2026-08-17): these two functions are THE metric law for every
/// key marker on the frame axis — member lanes, the fx transform header's
/// union, and the CAMERA row's union summary. The camera's used to be a
/// text glyph sized by the cell-fit font rule, which is exactly the
/// "subtly different size" the device showed. One constant path now; a
/// size change lands on every mark or on none.
///
/// 🗣️F-367 (유저 2026-10-16): 「fx등의 키가 너무 작은데 최대한 키우도록. 칸
/// 그냥 차지는 마름모라던가. 원도 칸 다 차지한다던가. 헤더는 그렇게하고
/// 멤버키는 작게하는 구분 좋으니 그거보다 좀 더 작게」 — the union FILLS its
/// cell ([timelineLaneUnionKeyMarkerSize]) and a member is the ㉗ step under
/// it. ↩️The member was the row's 0.32 (6–11px) and the union half again
/// that: 8.96 and 13.44px in a 24×28 cell.
///
/// D39 (2026-08-18): the law follows the ZOOM too — 「프레임블록
/// 텍스트/엣지처럼 줌에 따라 작아지게」 — and a mark that fills its cell
/// does it by being the cell. ↩️The row's share ran through
/// [timelineFittedGlyphFontSize] while the marks were sized off the row.
///
/// A box as the timeline lays it — its width along the frame axis, its
/// height across ([keyMarkPath]).
Size timelineLaneKeyMarkerSize(
  double crossExtent, {
  required double frameCellExtent,
}) => _markInCell(
  timelineLaneUnionKeyMarkerSize(
        crossExtent,
        frameCellExtent: frameCellExtent,
      ) /
      _unionStep,
  crossExtent: crossExtent,
  frameCellExtent: frameCellExtent,
);

/// The UNION mark's box — the whole of its cell (F-367): as high as the
/// row, and as wide as the cell where the cell is the narrower
/// (F-367-Q4) — never wider than it is high.
Size timelineLaneUnionKeyMarkerSize(
  double crossExtent, {
  required double frameCellExtent,
}) => Size(math.min(crossExtent, frameCellExtent), crossExtent);

/// How much bigger a union is than a member's key: half again (㉗).
const double _unionStep = 1.5;

/// The size of the key marks of a lane that [heads] a group or not: a
/// header's union ([timelineLaneUnionKeyMarkerSize]), a member's key
/// ([timelineLaneKeyMarkerSize]) — the band's one answer, wherever a lane's
/// keys are drawn ([TimelineLaneFrameRow], the storyboard's camera rows
/// through [timelineLaneKeySpan], the flip window's slots).
Size timelineLaneKeyMarkerSizeOf(
  double crossExtent, {
  required double frameCellExtent,
  required bool heads,
}) => heads
    ? timelineLaneUnionKeyMarkerSize(
        crossExtent,
        frameCellExtent: frameCellExtent,
      )
    : timelineLaneKeyMarkerSize(crossExtent, frameCellExtent: frameCellExtent);

/// 🚨F-367-Q4 (유저 2026-10-18 「세로 유지 · 가로만 줄임(프레임 블록처럼)」,
/// asked at 00:39 「내가 타임라인등 줌 줄이면 프레임블록등이랑 같은 규칙으로
/// 세로길이 최대한 유지한채 가로만 줄이라고 하지않았나?」) — **A KEY MARK
/// KEEPS ITS HEIGHT AND NARROWS WITH ITS CELL**, as a frame block's word
/// does: the row says how high it stands, the cell how wide.
///
/// ↩️🚨D39-2 (유저 스크린샷 3장, 2026-08-22) made it a SQUARE capped by the
/// tighter axis of its cell: 「1-일반상태, 2-**다이아몬드가 종횡비가
/// 이상해지기 시작**, 3-이상해짐. 크기가 종횡비 유지한채로 작아지는게아니라
/// **한 변만 작아지는** 느낌」. What those screenshots stepped through was one
/// `Container` rotated 45° (the halves came with I-89 ②): asked for more
/// than the cell is wide, the parent's constraint squeezed the WIDTH while
/// the height held — a rectangle, and a rotated rectangle is a lozenge, not
/// a diamond. The shapes are DRAWN in their box now ([keyMarkPath]), so a
/// narrowed diamond keeps a point on each of the box's four edges.
///
/// The rule is still said in ONE place rather than as a patch on whichever
/// caller showed it first: [TimelineLaneKeyMarker] asks for a box of an
/// explicit width AND height, and no mark outgrows its cell or its row.
/// (↩️Two sizes had escaped the glyph fit the member ran through: the fit's
/// own 4px floor, and the union's ×1.5 on top.)
///
/// ⚠️The floor yields to the room. A 3px cell gets a mark 3px wide, because
/// a mark that does not fit is not a smaller mark.
Size _markInCell(
  Size wanted, {
  required double crossExtent,
  required double frameCellExtent,
}) => Size(
  _heldIn(wanted.width, frameCellExtent),
  _heldIn(wanted.height, crossExtent),
);

/// [wanted] held inside [room], and above the floor while there is room
/// for it.
double _heldIn(double wanted, double room) {
  final floor = _keyMarkerFloor < room ? _keyMarkerFloor : room;
  return wanted.clamp(floor, room).toDouble();
}

/// The smallest a key mark may be drawn while it still has room — the same
/// floor [timelineFittedGlyphFontSize] holds every other mark to.
const double _keyMarkerFloor = 4.0;

/// A lane key's WORD for one frame — null when the lane names no key
/// there.
///
/// The band's print ([_LaneKeyName]), so the camera row says what every
/// other row says about a named key — [layer]'s.
Widget? _laneKeyWord(PropertyLaneRow lane, Layer layer, {required int frame}) {
  final name = lane.keyNames[frame];
  if (name == null) {
    return null;
  }
  return IgnorePointer(child: _LaneKeyName(text: name, layer: layer));
}

/// The UNION summary markers of one row, as [TimelineFrameSpan] children
/// for the row's span layout — the CAMERA row's key marks (B4).
///
/// The same drawing ([TimelineLaneKeyMarker]), the same metric law
/// ([timelineLaneUnionKeyMarkerSize]) and the same union data
/// ([transformUnionHeader] builds [lane]) as the fx transform header's
/// band. Only the POSITIONING differs by necessity: a cells row keeps its
/// memo through zoom steps, so the markers ride the span layout (placed at
/// LAYOUT time off the live geometry) instead of build-time `Positioned`
/// math.
List<Widget> timelineUnionKeyMarkerSpans({
  required String keyPrefix,
  required Layer layer,
  required PropertyLaneRow lane,
  required double crossExtent,
  required Axis axis,
}) {
  return [
    // UNDER the marks.
    ..._unionKeysLineSpans(
      keyPrefix: keyPrefix,
      layer: layer,
      lane: lane,
      axis: axis,
    ),
    for (final stretch in lane.stretchWords)
      timelineStretchWordSpan(
        keyPrefix: keyPrefix,
        layer: layer,
        stretch: stretch,
        axis: axis,
      ),
    for (final frame in lane.keyedFrames.toList()..sort())
      timelineLaneKeySpan(
        keyPrefix: keyPrefix,
        layer: layer,
        lane: lane,
        frame: frame,
        crossExtent: crossExtent,
        axis: axis,
      ),
  ];
}

/// ONE key of [lane] — its mark and its name — as the span it stands on:
/// the cell of the key at [frame], or the cell [at] where a row draws the
/// key somewhere other than its own frame (the storyboard's camera rows
/// draw each cut's keys at the cut's place on the track, I-73 ④).
///
/// [crossExtent] is the band the mark stands in, across — the row's whole
/// extent, or with [crossInset] the part of it from there (the camera row's
/// upper and lower lines over an O.L). The mark's size reads it, as it
/// reads the row's: one metric law ([timelineLaneKeyMarkerSizeOf] — a
/// header's union, or a member's key, as the band draws them).
///
/// [named] false leaves the key's name off — the camera row's two lines
/// have no room for it (the drawn proposal's 「키 이름은 한 줄일 때만」).
/// [selected] rings the mark, as the band rings a key its lane selection
/// holds.
///
/// ↩️`timelineUnionKeySpan` while the camera row's union was the one lane
/// drawn this way; the storyboard's camera LANES are drawn so too (I-73
/// ④ⓔ).
TimelineFrameSpan timelineLaneKeySpan({
  required String keyPrefix,
  required Layer layer,
  required PropertyLaneRow lane,
  required int frame,
  required double crossExtent,
  required Axis axis,
  int? at,
  double? crossInset,
  bool named = true,
  bool selected = false,
}) {
  final cell = at ?? frame;
  return TimelineFrameSpan(
    key: ValueKey<String>(
      '$keyPrefix-lane-key-span-${layer.id}-${lane.laneId}-$frame',
    ),
    // The FULL cell, resolved at layout time — the cells row keeps its memo
    // through zoom steps (R28 #4), so the marker size must not be baked at
    // build. The child reads the laid-out box and asks the SAME metric law
    // (D39); Center inside the marker puts the diamond on the cell centre
    // exactly as the carved-out box used to.
    placement: TimelineFrameSpanPlacement(
      startIndex: cell,
      endIndexExclusive: cell + 1,
      crossInset: crossInset ?? 0,
      crossExtent: crossInset == null ? null : crossExtent,
    ),
    child: LayoutBuilder(
      builder: (context, constraints) {
        // The box along the frame axis is the cell's zoom-driven extent.
        final markerSize = timelineLaneKeyMarkerSizeOf(
          crossExtent,
          frameCellExtent: extentAlong(axis, constraints.biggest),
          heads: lane.isGroupHeader,
        );
        final marker = TimelineLaneKeyMarker(
          key: ValueKey<String>(
            '$keyPrefix-lane-key-${layer.id}-${lane.laneId}-$frame',
          ),
          mark: lane.keyMarkAt(frame),
          axis: axis,
          markerSize: markerSize,
          layer: layer,
          selected: selected,
        );
        // The NAME rides the same span — 🗣️유저 2026-09-12:
        // 「카메라레이어만 레이어에 인스턴스 이름이 표시안되」: this row drew
        // the mark and left the word to a band it does not have.
        final word = named ? _laneKeyWord(lane, layer, frame: frame) : null;
        return word == null
            ? marker
            : Stack(fit: StackFit.expand, children: [marker, word]);
      },
    ),
  );
}

/// Where [lane]'s keys come round again past the last of them, hollow — from
/// the frame [at] the row draws that one in to the one before [past].
TimelineFrameSpan laneKeysAgainSpan({
  required PropertyLaneRow lane,
  required int at,
  required int past,
  required Axis axis,
}) {
  final last = laneMotionFrame(lane) - 1;
  final cells = math.max(past - at, 1);
  return TimelineFrameSpan(
    placement: TimelineFrameSpanPlacement(
      startIndex: at,
      endIndexExclusive: at + cells,
    ),
    child: IgnorePointer(
      child: Builder(
        builder: (context) => CustomPaint(
          painter: _KeysAgainPainter(
            cells: cells,
            at: [
              for (final frame in laneValueMotion(
                lane,
              ).comesRoundAt(lane.keyMarks.keys, past: last + cells))
                frame - last,
            ],
            axis: axis,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    ),
  );
}

/// The rings where a loop's keys come round again ([ValueMotion]), in a box
/// of so many [cells] — each at its cell's middle, as a key stands.
class _KeysAgainPainter extends CustomPainter with RepaintOnProps {
  const _KeysAgainPainter({
    required this.cells,
    required this.at,
    required this.axis,
    required this.color,
  });

  final int cells;
  final List<int> at;
  final Axis axis;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final along = extentAlong(axis, size);
    final across = extentAcross(axis, size);
    final cell = along / cells;
    final box = timelineLaneKeyMarkerSize(across, frameCellExtent: cell);
    final rings = Path();
    for (final each in at) {
      final middle = offsetAlong(
        axis,
        along: (each + 0.5) * cell,
        across: across / 2,
      );
      rings.addPolygon([
        for (final (far, wide) in const [(-1, 0), (0, -1), (1, 0), (0, 1)])
          middle +
              offsetAlong(
                axis,
                along: far * (box.width - 1) / 2,
                across: wide * (box.height - 1) / 2,
              ),
      ], true);
    }
    canvas.drawPath(
      rings,
      Paint()
        ..style = PaintingStyle.stroke
        ..color = color,
    );
  }

  @override
  Object get props => (cells, ByList(at), axis, color);
}

/// One word over the line between two of a row's keys ([LaneStretchWord])
/// as the span it is laid out over — from the first key's cell through the
/// next key's, the box an instruction span's name stands in
/// ([TimelineSpanName]), so the word sits over the line's middle. A row
/// that draws its keys somewhere other than their own frames hands the
/// stretch over where it draws it (the storyboard's camera row, I-73 ④).
///
/// The word wears the row's key colour, as its keys' line does (유저
/// 2026-10-12: 「카메라 키 사이 PAN 표시되는거, 보이는데 너무 연해서
/// 있는지도몰랏어. 키 색(즉 색라벨 색)이랑 똑같이」) — ↩️it wore its term's
/// ink from the vocabulary, as a direction row's span does.
TimelineFrameSpan timelineStretchWordSpan({
  required String keyPrefix,
  required Layer layer,
  required LaneStretchWord stretch,
  required Axis axis,
}) => TimelineFrameSpan(
  key: ValueKey<String>(
    '$keyPrefix-lane-stretch-word-${layer.id}-${stretch.from}',
  ),
  placement: TimelineFrameSpanPlacement(
    startIndex: stretch.from,
    endIndexExclusive: stretch.to + 1,
  ),
  child: IgnorePointer(
    child: Builder(
      builder: (context) => TimelineSpanName(
        axis: axis,
        text: stretch.word,
        ink: timelineRowLookOf(context, layer).paper!,
      ),
    ),
  ),
);

/// The line between a union row's keys over each of its stretches
/// ([timelineKeysLineStretches]), as the spans it is laid out over — the
/// band's own drawing ([TimelineLaneKeysLine]), from a stretch's first
/// key's cell through its last's.
Iterable<TimelineFrameSpan> _unionKeysLineSpans({
  required String keyPrefix,
  required Layer layer,
  required PropertyLaneRow lane,
  required Axis axis,
}) sync* {
  for (final span in timelineKeysLineStretches(lane)) {
    yield TimelineFrameSpan(
      key: ValueKey<String>(
        '$keyPrefix-lane-keys-line-span-${layer.id}-${lane.laneId}-'
        '${span.first}',
      ),
      placement: TimelineFrameSpanPlacement(
        startIndex: span.first,
        endIndexExclusive: span.last + 1,
      ),
      child: TimelineLaneKeysLine(
        key: ValueKey<String>(
          '$keyPrefix-lane-keys-line-${layer.id}-${lane.laneId}-'
          '${span.first}',
        ),
        axis: axis,
        cells: span.last - span.first + 1,
        layer: layer,
        rings: [
          for (final frame in timelineHollowKeyFrames(lane))
            if (frame >= span.first && frame <= span.last)
              (cell: frame - span.first, band: 1),
        ],
      ),
    );
  }
}

/// THE STRETCHES the line between [lane]'s keys runs over, each from a key
/// to a later one, both included: the ones the lane says
/// ([PropertyLaneRow.keyLineStretches] — the camera row's moves), else its
/// first key to its last ([timelineKeysLineSpan]), none beside a key alone.
/// Every panel's line between a lane's keys reads this one answer.
List<KeyLineStretch> timelineKeysLineStretches(PropertyLaneRow lane) =>
    timelineKeysLineStretchesOf(lane.keyedFrames, said: lane.keyLineStretches);

/// The stretches the line between [keyedFrames] runs over: the ones [said],
/// else the first key to the last ([timelineKeysLineStretches]) — the flip
/// window's rows, which carry their lane's word, read it here.
List<KeyLineStretch> timelineKeysLineStretchesOf(
  Iterable<int> keyedFrames, {
  List<KeyLineStretch>? said,
}) => said ?? [?timelineKeysLineSpan(keyedFrames)];

/// The frames the line between a row's keys runs over — from its first key
/// to its last, both included — or null while it has no two keys to join.
({int first, int last})? timelineKeysLineSpan(Iterable<int> keyedFrames) {
  int? first;
  int? last;
  for (final frame in keyedFrames) {
    if (first == null || frame < first) {
      first = frame;
    }
    if (last == null || frame > last) {
      last = frame;
    }
  }
  return first == null || last == null || first == last
      ? null
      : (first: first, last: last);
}

/// The frames of [lane]'s keys whose marks are hollow ([keyMarkIsHollow]) —
/// where the line between its keys stops ([TimelineLaneKeysLine.rings]).
Iterable<int> timelineHollowKeyFrames(PropertyLaneRow lane) => [
  for (final MapEntry(key: frame, value: mark) in lane.keyMarks.entries)
    if (keyMarkIsHollow(mark)) frame,
];

/// THE LINE BETWEEN A ROW'S KEYS (I-73, 유저 2026-10-08). A DRAWING, and
/// nothing else — the band beneath it owns every pointer.
///
/// 「슬슬 키가 2개이상일땐 키 끼리 선으로 이어주는거? … 점선말고
/// 이어진선으로하자 … 그 선을 fx나 카메라나 동일하게 적용되는거 맞지? 아무튼
/// 키에도 적용. se 글로벌행도 타임라인패널에서 똑같이」 — and where it runs:
/// 「첫 키 앞은 비움. 근데 키 하나면 여전히 선 안넣고, 두개일때만 처음이랑
/// 마지막 사이에 선 그리도록하자. 즉 마지막 키 뒷부분은 선 안그림. se행이든
/// 트랜스폼이든 카메라든 전부 동일. 즉 사이만 존재하도록」.
///
/// So ONE line from the row's first key to its last ([timelineKeysLineSpan])
/// — every key between them stands on it — and none where a key is not on
/// both sides: before the first, after the last, beside a key alone. One
/// drawing for every key mark on the frame axis, as [TimelineLaneKeyMarker]
/// is: a member lane, a group header's union, the camera row's summary.
///
/// It fills the box of the [cells] it is laid over and strokes from the
/// middle of the first to the middle of the last, where the two marks
/// stand. A box that stops short of a key — a band's window does — has the
/// line run to that edge instead ([startsAtKey], [endsAtKey]).
///
/// It runs across the box at [crossFraction], and where a row draws its
/// keys at another height part of the way along — the storyboard's camera
/// row, whose cut moves to the upper or the lower line where it shares its
/// frames with a neighbour over an O.L (I-73 ④) — it STEPS there
/// ([steps]): 유저 2026-10-08, 「ol쪽 만나면 선을 뭔가 꺾어서 위로 향하게
/// 해서 직선 잇는다던가?」. A step is a slope across its cell edge, as wide
/// as half a cell and never wider than [timelineKeysLineBendReach] on
/// either side, so the line stays one line.
///
/// A HOLLOW mark — a union's ◉, where its members disagree
/// ([keyMarkIsHollow]) — is not run through: the line stops at the edge of
/// its box and goes on past it ([rings]), so its gap stays clear, as the
/// drawing the user picked has it (I-89 ②, option 나 — 유저 2026-10-10
/// 「2. 추천대로」, for the ○ it was then); a ring with the line through it
/// is another mark.
/// ⛔Every other mark stands ON the line, which shows wherever the mark
/// leaves it room — an hourglass's sides, a chevron's notch — as that
/// drawing has it too.
class TimelineLaneKeysLine extends StatelessWidget {
  const TimelineLaneKeysLine({
    super.key,
    required this.axis,
    required this.cells,
    required this.layer,
    this.startsAtKey = true,
    this.endsAtKey = true,
    this.crossFraction = 0.5,
    this.steps = const [],
    this.rings = const [],
  });

  final Axis axis;

  /// How many frame cells the box spans — the cell's extent is DERIVED from
  /// the box, so a zoom step lays this out again and rebuilds nothing.
  final int cells;

  /// The row whose keys it joins — drawn in its COLOUR LABEL as its key
  /// marks take it ([timelineRowLookOf]).
  final Layer layer;

  final bool startsAtKey;
  final bool endsAtKey;

  /// Where across the box the line starts: 0 at the leading side, 1 at the
  /// trailing — the middle, where a key mark stands, unless the row says.
  final double crossFraction;

  /// Where the line moves across, in box order: at the leading edge of the
  /// box's cell [TimelineKeysLineStep.edge] it goes to
  /// [TimelineKeysLineStep.to].
  final List<TimelineKeysLineStep> steps;

  /// The hollow marks standing on the line, where it stops and goes on
  /// past. A ring is a union's — only a union's members can disagree — so
  /// its box is a union mark's ([timelineLaneUnionKeyMarkerSize]).
  final List<TimelineKeysLineRing> rings;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: CustomPaint(
        painter: _KeysLinePainter(
          this,
          color: timelineRowLookOf(context, layer).paper!,
        ),
      ),
    );
  }
}

/// One step of a [TimelineLaneKeysLine]: at the leading edge of the box's
/// cell [edge] — counted from the box's first cell — the line moves across
/// to [to] (0 the leading side, 1 the trailing).
typedef TimelineKeysLineStep = ({int edge, double to});

/// A hollow mark on a [TimelineLaneKeysLine]: the box's [cell] it stands
/// in, counted from the box's first, and how much of the box across the
/// [band] it stands in takes — all of it, but on the camera row's two
/// lines over an O.L. The two a mark's size reads.
typedef TimelineKeysLineRing = ({int cell, double band});

/// How far along the line a step's slope may reach on either side of its
/// edge, at most — half a cell when a cell is narrower than twice this.
const double timelineKeysLineBendReach = 6;

/// THE COURSE [line] strokes through, in a box [along] long and [across]
/// wide: from the middle of the first of its cells (or the box's edge,
/// where it does not start at a key) to the middle of the last (or the far
/// edge), at its cross fraction, and at each of its steps a slope from
/// where it was to where the step sends it — reaching half a cell either
/// side of the step's edge, never more than [timelineKeysLineBendReach],
/// never past the line's own ends. Empty where the box holds no line.
///
/// ★What the painter draws and what a pin reads are this one answer.
List<({double along, double across})> timelineKeysLineCourse(
  TimelineLaneKeysLine line, {
  required double along,
  required double across,
}) {
  final cell = _cellAlong(line, along);
  final from = line.startsAtKey ? cell / 2 : 0.0;
  final to = line.endsAtKey ? along - cell / 2 : along;
  if (to <= from) {
    return const [];
  }
  final reach = math.min(cell / 2, timelineKeysLineBendReach);
  double held(double value) => value.clamp(from, to).toDouble();
  var at = across * line.crossFraction;
  final course = [(along: from, across: at)];
  for (final step in line.steps) {
    final edge = step.edge * cell;
    final next = across * step.to;
    course
      ..add((along: held(edge - reach), across: at))
      ..add((along: held(edge + reach), across: next));
    at = next;
  }
  course.add((along: to, across: at));
  return course;
}

/// How long one of [line]'s cells is, in a box [along] long.
double _cellAlong(TimelineLaneKeysLine line, double along) =>
    line.cells < 1 ? 0.0 : along / line.cells;

/// Where [line] stops for its [TimelineLaneKeysLine.rings], in a box
/// [along] long and [across] wide: each ring's box along the line —
/// centred in its cell, as every mark is, and as long as a union mark in
/// its band is wide.
///
/// ★What the painter keeps the line out of and what a pin reads are this
/// one answer.
List<({double from, double to})> timelineKeysLineGaps(
  TimelineLaneKeysLine line, {
  required double along,
  required double across,
}) {
  final cell = _cellAlong(line, along);
  ({double from, double to}) gapAt(TimelineKeysLineRing ring) {
    final middle = (ring.cell + 0.5) * cell;
    final wide = timelineLaneUnionKeyMarkerSize(
      across * ring.band,
      frameCellExtent: cell,
    ).width;
    return (from: middle - wide / 2, to: middle + wide / 2);
  }

  return [for (final ring in line.rings) gapAt(ring)];
}

/// [stroke]s the line between a row's keys kept out of [hollows] — the
/// boxes of the hollow marks standing on it ([keyMarkIsHollow]) — so each
/// ring stays empty ([TimelineLaneKeysLine]). Every painter of the line
/// strokes through here: the panels' and the flip window's.
void strokeKeysLineClearOf(
  Canvas canvas,
  List<Rect> hollows,
  void Function() stroke,
) {
  if (hollows.isEmpty) {
    stroke();
    return;
  }
  canvas.save();
  for (final box in hollows) {
    canvas.clipRect(box, clipOp: ClipOp.difference);
  }
  stroke();
  canvas.restore();
}

class _KeysLinePainter extends CustomPainter with RepaintOnProps {
  _KeysLinePainter(this.line, {required this.color});

  final TimelineLaneKeysLine line;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final axis = line.axis;
    final along = extentAlong(axis, size);
    final across = extentAcross(axis, size);
    final course = timelineKeysLineCourse(line, along: along, across: across);
    if (course.length < 2) {
      return;
    }
    final points = [
      for (final point in course)
        offsetAlong(axis, along: point.along, across: point.across),
    ];
    final paint = Paint()
      ..color = color
      ..strokeWidth = timelineJoiningLineWidth;
    strokeKeysLineClearOf(
      canvas,
      [
        // The whole box across: a ring on the camera row's upper line or
        // its lower one is kept clear of where the line steps to it.
        for (final gap in timelineKeysLineGaps(
          line,
          along: along,
          across: across,
        ))
          Rect.fromPoints(
            offsetAlong(axis, along: gap.from, across: 0),
            offsetAlong(axis, along: gap.to, across: across),
          ),
      ],
      () => _stroke(canvas, points, paint),
    );
  }

  /// [points] stroked as one line: a straight one where there are two, a
  /// path where it steps.
  static void _stroke(Canvas canvas, List<Offset> points, Paint paint) {
    if (points.length == 2) {
      canvas.drawLine(points.first, points.last, paint);
      return;
    }
    final path = Path()..moveTo(points.first.dx, points.first.dy);
    for (final point in points.skip(1)) {
      path.lineTo(point.dx, point.dy);
    }
    canvas.drawPath(path, paint..style = PaintingStyle.stroke);
  }

  @override
  Object get props => (
    line.axis,
    line.cells,
    color,
    line.startsAtKey,
    line.endsAtKey,
    line.crossFraction,
    ByList(line.steps),
    ByList(line.rings),
  );
}

/// One key marker. A DRAWING, and nothing else.
///
/// It used to own a drag that re-timed its own key the instant you pulled
/// it, which is not how anything else on this axis behaves: a frame block
/// is SELECTED first and the next drag moves the selection. The band
/// beneath has implemented exactly that rule the whole time — press outside
/// the selection to select, press inside it to move, tap to stand — so the
/// fix was to stop competing with it (user, 2026-08-08).
///
/// The camera row kept the old drag for one round, because its lanes had no
/// band to defer to. They do now.
///
/// [IgnorePointer] is load-bearing, not tidiness: a painted mark answers hit
/// tests anywhere inside its box, so a drawn key is a hit target in its own
/// right and the Stack would stop at it with the band never seeing the
/// pointer.
///
/// PUBLIC since B4 (2026-08-17): the camera row's union summary mounts this
/// same drawing — one mark law ([paintKeyMark]) for every key mark on the
/// frame axis.
class TimelineLaneKeyMarker extends StatelessWidget {
  const TimelineLaneKeyMarker({
    super.key,
    required this.mark,
    required this.axis,
    required this.markerSize,
    required this.layer,
    this.selected = false,
  });

  /// 🚨F-17: what the key IS — its two sides' kinds, or a union's
  /// disagreement — resolved once ([PropertyLaneRow.keyMarkAt]), never flags
  /// a caller could combine into a key no lane has.
  final KeyMark mark;

  /// The frame axis the mark stands on — the X-sheet's stands it up, the
  /// half arriving at the key toward the frames before it ([paintKeyMark]).
  final Axis axis;

  /// The mark's box as the timeline lays it — its width along the frame
  /// axis, its height across ([timelineLaneKeyMarkerSizeOf]).
  final Size markerSize;

  /// The row whose key it is: the mark wears its COLOUR LABEL, exactly as
  /// its frame blocks take it (유저 2026-09-12: 「유니언 키 색은
  /// 프레임블록이랑 마찬가지로 색라벨 그대로. 로직 그대로 재사용해서」) —
  /// [layerMarkColor] answers an unmarked row with the same paper the blocks
  /// use, so nothing changes for one — and as its blocks show it, switched
  /// off with its eye ([timelineRowLookOf], I-129).
  final Layer layer;

  /// Inside the live lane selection (UI-R23 #4): the marker rings in the
  /// accent so selected keys — union diamonds included — read at a glance,
  /// and so it is visible which keys the next drag will carry.
  final bool selected;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Center(
        child: CustomPaint(
          size: axis == Axis.vertical ? markerSize.flipped : markerSize,
          painter: _KeyMarkPainter(
            mark: mark,
            standing: axis == Axis.vertical,
            // EVERY key mark fills like the frame blocks (UI-R24 #9 — union
            // headers, member lanes, camera lanes alike), which since
            // 2026-09-12 means the row's COLOUR LABEL: 「유니언 키 색은
            // 프레임블록이랑 마찬가지로 색라벨 그대로. 로직 그대로
            // 재사용해서」.
            color: timelineRowLookOf(context, layer).paper!,
            // ⛔NO outline of its own (유저 2026-09-12: 「지금 실루엣에 외곽선
            // 회색 존재하는거같은데 삭제. 그냥 심플하게 바탕색만 남겨서」). The
            // one ring left is the SELECTION's, in ACCENT 1 (UI-R23 #4) —
            // colour alone, the selection rule.
            ring: selected ? selectedLaneKeyRing : null,
          ),
        ),
      ),
    );
  }
}

class _KeyMarkPainter extends CustomPainter with RepaintOnProps {
  const _KeyMarkPainter({
    required this.mark,
    required this.standing,
    required this.color,
    required this.ring,
  });

  final KeyMark mark;
  final bool standing;
  final Color color;
  final ({Color color, double width})? ring;

  @override
  void paint(Canvas canvas, Size size) => paintKeyMark(
    canvas,
    mark,
    center: size.center(Offset.zero),
    box: standing ? size.flipped : size,
    standing: standing,
    color: color,
    ring: ring,
  );

  @override
  Object get props => (mark, standing, color, ring);
}
