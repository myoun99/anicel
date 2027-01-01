import 'dart:ui' show Offset, VoidCallback;

import 'package:flutter/foundation.dart' show Listenable;

import '../../models/drawn_value.dart';
import '../../models/effect_handles.dart' show handlesOfEffect;
import '../../models/effect_layout.dart';
import '../../models/effect_layouts.dart' show lanesUnder, layoutOf;
import '../../models/fx_basis.dart';
import '../../models/fx_plugin_description.dart';
import '../../models/key_line.dart';
import '../../models/key_mark.dart';
import '../../models/layer.dart';
import '../../models/layer_effect.dart';
import '../../models/layer_id.dart';
import '../../models/mask_outline.dart';
import '../../models/mesh_shape.dart';
import '../../models/property_track.dart';
import '../../models/rows_of_numbers.dart' show effectRowName;
import '../../models/string_id.dart';
import '../../models/transform_track.dart' show TransformPose;
import '../../services/fx_plugins/fx_plugin_outcomes.dart';
import '../text/app_strings.dart';
import '../text/model_vocabulary.dart';
import '../text/readout_text.dart';
import '../theme/lane_curve_palette.dart';
import 'drawn_value_text.dart';
import 'property_lane_model.dart';
import 'scale_lane_form.dart';
import 'se_name_tag_lane_editing.dart' show parseBoolInput;
import 'transform_lane_policy.dart'
    show transformPositionLane, transformPropertyLanes;

// EFFECT LANES (R6) on the same lane substrate the Transform group uses.
//
// [PropertyLaneRow] was built generic for exactly this ("transform lanes
// today, layer-FX property lanes on the same base soon"), so an effect
// contributes one GROUP HEADER row per effect instance plus one member lane
// per parameter — and the grid, the key diamonds, the value editor, the
// scrubbing and the range move all work with no changes.
//
// Lane ids carry the effect's identity, because a layer holds a LIST of
// effects and two Blurs must not share a lane:
//   `fx-group:<effectId>`      the effect's header row
//   `fx:<effectId>:<paramId>`  one parameter lane
//   `fx:<effectId>:@<partId>`  the header of a PART of its values
//                              ([EffectPart.lane]): a lane of the effect
//                              that keeps nothing itself
// The transform lanes keep their bare ids ('position', …), so the two
// address spaces cannot collide.

const String _groupPrefix = 'fx-group:';
const String _parameterPrefix = 'fx:';

String effectGroupLaneId(EffectId effectId) => '$_groupPrefix${effectId.value}';

String effectLaneId(EffectId effectId, String parameterId) =>
    effectRowName(effectId, parameterId);

/// The effect (and parameter, for a member lane) a lane id addresses; null
/// when [laneId] is not an effect lane at all — which is how every existing
/// transform-lane path keeps working untouched.
({EffectId effectId, String? parameterId})? parseEffectLaneId(String laneId) {
  if (laneId.startsWith(_groupPrefix)) {
    final value = laneId.substring(_groupPrefix.length);
    if (value.isEmpty) {
      return null;
    }
    return (effectId: EffectId(value), parameterId: null);
  }
  if (!laneId.startsWith(_parameterPrefix)) {
    return null;
  }
  final rest = laneId.substring(_parameterPrefix.length);
  final separator = rest.lastIndexOf(':');
  if (separator <= 0 || separator == rest.length - 1) {
    return null;
  }
  return (
    effectId: EffectId(rest.substring(0, separator)),
    parameterId: rest.substring(separator + 1),
  );
}

/// The effect whose header [laneId] is, and the [part] of its values it
/// heads — null for the header over all of them. Null for a lane that heads
/// nothing.
({EffectId effectId, String? part})? effectHeaderOf(String laneId) =>
    switch (parseEffectLaneId(laneId)) {
      (:final effectId, parameterId: final part)
          when part == null || EffectPart.isRowOf(part) =>
        (effectId: effectId, part: part),
      _ => null,
    };

/// Every header [effect]'s rows may show: its own, then its parts'.
List<String> effectHeaderLaneIds(LayerEffect effect) => [
  effectGroupLaneId(effect.id),
  for (final part in layoutOf(effect.kind, effect.plugin).parts)
    effectLaneId(effect.id, part.lane),
];

/// Whether [laneId] stands under [headerLaneId] of [effects]: a value in the
/// part it heads, or anything of what stands in the folder it is.
bool laneIsUnderHeader(
  String laneId,
  String headerLaneId,
  List<LayerEffect> effects,
) {
  final header = effectHeaderOf(headerLaneId);
  final lane = parseEffectLaneId(laneId);
  if (header == null || lane == null) {
    return false;
  }
  if (header.part == null) {
    return effects
        .subtreeMembersOf(header.effectId)
        .any((held) => held.id == lane.effectId);
  }
  return lane.effectId == header.effectId &&
      effects
          .headedBy(header.effectId)
          .any(
            (effect) =>
                lanesUnder(effect, header.part).contains(lane.parameterId),
          );
}

/// The effect of [effects] the CANVAS's box drives while [laneId] is stood
/// on, and the [lane] of it stood on, null on its header — R5 #10, 「an fx
/// declares its own manipulators」 (`canvasManipulatorsForLane`): an
/// effect on and drawing declares, on its header and on the lanes its
/// keys keep as a transform's ([LayerEffect.transformLaneAt]), the box
/// over the picture it draws — where it stands — as a transform's header
/// and its Position and Scale declare the row's; any other, the marks its
/// values are touched by ([handlesOfEffect]) — on its header every one's,
/// on a part's those of the part, on a value's lane that value's
/// ([lanesUnder]). Null for every other lane.
///
/// 🗣️the-fx-system-grows-with-its-users-Q1 (유저 2026-12-29): 「캔버스에서
/// 최대한 조작하게하고싶어서. 물론 … 헤더에 섰을때 얘기지만」. ↩️Only a point
/// was touched on the canvas; its colours and numbers declared none.
///
/// 🗣️every-path-is-bent-where-its-key-stands (유저 2026-12-20): 「머리줄엔
/// 조작가능한게 전부 나오니까」. ↩️A header declared its FIRST point's cross
/// alone, so a plugin of two points placed one of them from it.
///
/// A MASK declares its shape's box on its header and on every lane of it,
/// once it is drawn (🗣️fx-masks-and-mattes, 유저 2026-12-17: 「한번
/// 작성되면 거기 서있을땐 마스크에 관한 편집」): there is no picture of its
/// own the box would cover up. A MESH its handles as well, whichever of its
/// values is stood on: they are all of one mesh.
///
/// 🗣️F-477 (유저 2026-10-26): 「fx헤더에 서있으면 트랜스폼처럼 조작할수있는거
/// 캔버스에 뜨고 조작가능하고, 키에 서도 해당 키 조작가능한거면 가능할수
/// 있게」. ↩️Only the transform's lanes declared one, so a cel number's
/// header and its Position and Scale drew nothing on the canvas.
({LayerEffect effect, String? lane})? effectBoxedOn(
  List<LayerEffect> effects,
  String? laneId,
) {
  final address = laneId == null ? null : parseEffectLaneId(laneId);
  if (address == null) {
    return null;
  }
  for (final effect in effects) {
    if (effect.id != address.effectId) {
      continue;
    }
    final lane = address.parameterId;
    final declares = switch (effect.kind) {
      EffectKind.mask => effect.drawn != null,
      EffectKind.meshWarp => true,
      final kind when kind.drawsItsOwnPicture =>
        lane == null || effect.transformLaneAt(lane) != null,
      _ => switch (lanesUnder(effect, lane)) {
        final headed => handlesOfEffect(effect).any(
          (handle) => handle.carries.any(headed.contains),
        ),
      },
    };
    return effects.isOn(effect) && declares
        ? (effect: effect, lane: lane)
        : null;
  }
  return null;
}

/// How this device's plugin runs went ([FxPluginOutcomes]), asked of the
/// chain of [owner] — the row, or the V row's track, whose lanes they are.
typedef PluginOutcomesOf = ({FxPluginOutcomes outcomes, StringId owner});

/// A plugin header's on a rail not told how runs went, or of an effect that
/// does not run: its slot, never filled.
const PluginRunFailures _neverFailed = (changes: _Still(), failedAt: _never);

/// The header of an effect of a kind this build has no word for
/// (`EffectKind.unread`): failed at every frame, for it draws at none —
/// its warning lit for good (🗣️-Q3 12-10, card
/// files-open-across-versions-from-the-public-release: 「못 불러온 항목만
/// 빨간색/경고 아이콘」).
const PluginRunFailures _neverDrawn = (changes: _Still(), failedAt: _always);

bool _never(int frameIndex) => false;

bool _always(int frameIndex) => true;

final class _Still implements Listenable {
  const _Still();

  @override
  void addListener(VoidCallback listener) {}

  @override
  void removeListener(VoidCallback listener) {}
}

/// The lane rows for [effects]: each effect's header — a folder's over those
/// it holds, a step in from it, while it is twirled open — and its lanes while
/// [isExpanded] says the header is twirled open (AE group collapse, exactly
/// like the Transform group) — where it stands first, on a kind that draws
/// its own picture ([LayerEffect.lanes]), then its parameters, those that
/// stand together under a header of their own ([EffectPart]).
///
/// [valueAt] resolves a parameter's value at a time — the blue value
/// column's at its frame, a header graph's curve between frames too (I-89
/// ③); the caller owns it because the sample must come from the same
/// resolver the composite uses. [standAt] is where the keys a lane of an
/// effect keeps as a transform's ([LayerEffect.transformLaneAt]) stand at
/// a time — where it stands its picture, a point ([effectStandPose]) —
/// the caller knows the paper. Null for either leaves its lanes unvalued:
/// a rail with no cut to read them in.
///
/// [cutRows] are the rows a row parameter ([EffectParameterUnit.layer])
/// may name: the cut's — 🗣️I-132-Q16 a 「같은 컷의 행」 — none for a
/// track's chain, which is no cut's.
///
/// [hasPlugin] says whether this device has the plugin an effect is of
/// (`InstalledFxPlugins.has`) — the header of one it has not greys
/// ([PropertyLaneRow.notOnDevice]). Null on a rail that is not told
/// the device's plugins: its headers read as the app's own.
///
/// [pluginOutcomes] says how this device's plugin runs went — a plugin's
/// header reads it at the frame it stands on, as its value column reads
/// that frame's value ([PropertyLaneRow.failures]). Null on a rail
/// that is not told it: its plugin headers keep their slot, never filled.
/// So is the slot of an effect that does not run — switched off, or of a
/// plugin this device has not: the record of a run before it is not the
/// frame's (card a-cached-failed-picture-loses-its-mark).
///
/// [rowHasBlocks] says whether the row the chain rides has blocks of its
/// own to step on ([Layer.fxBlocks]) — each header then wears its effect's
/// basis chip ([PropertyLaneRow.groupBasis], I-120-Q9). A track's chain has
/// none.
///
/// [shownFrame] is the frame whose value the canvas shows at a frame for an
/// effect read by a basis — its value column prints that one, its line
/// stays the keys' (I-120-Q12, `transformPropertyLanes`). Null: each frame
/// its own.
List<PropertyLaneRow> effectPropertyLanes(
  List<LayerEffect> effects, {
  List<Layer> cutRows = const [],
  required bool Function(String headerLaneId) isExpanded,
  double Function(EffectId effectId, String parameterId, double time)?
  valueAt,
  TransformPose Function(EffectId effectId, String lane, double time)?
  standAt,
  bool Function(FxPluginDescription plugin)? hasPlugin,
  PluginOutcomesOf? pluginOutcomes,
  bool rowHasBlocks = false,
  int Function(FxBasis basis, int frame)? shownFrame,
}) {
  if (effects.isEmpty) {
    return const [];
  }
  final rows = <PropertyLaneRow>[];
  for (final effect in effects) {
    final folders = effects.ancestryOf(effect.folderId);
    if (!folders.every((folder) => isExpanded(effectGroupLaneId(folder.id)))) {
      continue;
    }
    final expanded = isExpanded(effectGroupLaneId(effect.id));
    final shown = shownFrame == null
        ? null
        : (int frame) => shownFrame(effect.basis, frame);
    final lanes = [
      for (final headed in effects.headedBy(effect.id))
        for (final lane in headed.lanes) headed.laneTrack(lane)!,
    ];
    final notOnDevice = switch ((effect.plugin, hasPlugin)) {
      _ when effect.unread != null => true,
      (final plugin?, final has?) => !has(plugin),
      _ => false,
    };
    rows.add(
      PropertyLaneRow(
        laneId: effectGroupLaneId(effect.id),
        // F-37 (유저 2026-09-15, F-37-Q1: 「전부 번역 — 레인 이름도
        // 한국어로」): the effect's name in the program language — the same
        // words its Add entry reads.
        label: effect.labelFor(AppText.language),
        aside: effect.kind.groupsEffects
            ? '${effects.headedBy(effect.id).length}'
            : effect.name == null
            ? null
            : effect.kindWords(AppText.language),
        // AE's per-effect eyeball: the header carries this effect's own
        // on/off switch as the shared `fx` glyph. A bypassed effect keeps
        // its keys and says so HERE, rather than looking like a broken
        // parameter.
        groupEnabled: effect.enabled,
        groupBasis: rowHasBlocks && !effect.kind.groupsEffects
            ? effect.basis
            : null,
        notOnDevice: notOnDevice,
        failures: switch ((effect.plugin, pluginOutcomes)) {
          _ when effect.unread != null => _neverDrawn,
          (null, _) => null,
          (_, null) => _neverFailed,
          _ when !effects.isOn(effect) || notOnDevice => _neverFailed,
          (_, (:final outcomes, :final owner)) => (
            changes: outcomes,
            failedAt: (frame) => outcomes.failedAt(
              (owner: owner, effect: effect.id),
              shown?.call(frame) ?? frame,
            ),
          ),
        },
        // The header carries its members' key union (UI-R20 #13), so one
        // glance finds the effect's keys while it stays collapsed — with
        // the marks they wear and the names they carry, the same unions the
        // Transform header draws ([unionKeyMarks], [unionKeyNames]).
        keyMarks: unionKeyMarks([for (final lane in lanes) keyMarksOf(lane)]),
        keyLineStretches: unionKeyLineStretches(lanes.map(keyLineStretchesOf)),
        keyNames: unionKeyNames(lanes),
        showsKeyNavigator: false,
        isGroupHeader: true,
        groupExpanded: expanded,
        headsAGraph: !effect.kind.groupsEffects,
        depth: folders.length,
        headsAFolder: effect.kind.groupsEffects,
      ),
    );
    if (!expanded) {
      continue;
    }
    rows.addAll(
      _RowsUnderAnEffect(
        effect,
        cutRows: cutRows,
        isExpanded: isExpanded,
        valueAt: valueAt,
        standAt: standAt,
        shown: shown,
        depth: folders.length + 1,
      ).all(),
    );
  }
  return rows;
}

/// Where a value's row stands under its effect's header: how deep
/// ([PropertyLaneRow.depth]), and what it reads there
/// ([PropertyLaneRow.shortLabel]).
typedef _Seat = ({int depth, String? shortLabel});

/// The rows under one [effect]'s header ([effectPropertyLanes]), its header
/// twirled open.
class _RowsUnderAnEffect {
  _RowsUnderAnEffect(
    this.effect, {
    required this.cutRows,
    required this.isExpanded,
    required this.valueAt,
    required this.standAt,
    required this.shown,
    required this.depth,
  }) : layout = layoutOf(effect.kind, effect.plugin);

  final LayerEffect effect;
  final EffectLayout layout;
  final List<Layer> cutRows;
  final bool Function(String headerLaneId) isExpanded;
  final double Function(EffectId effectId, String parameterId, double time)?
  valueAt;
  final TransformPose Function(EffectId effectId, String lane, double time)?
  standAt;

  /// The frame whose value is shown at a frame — null: its own.
  final int Function(int frame)? shown;

  /// How deep its values stand ([PropertyLaneRow.depth]): under its header,
  /// and its folders'. A part's stand one deeper, under that one's.
  final int depth;

  /// Every row, a part's where the first of its values stands.
  List<PropertyLaneRow> all() {
    final shownLanes = effect.lanes.toSet();
    final specs = [
      for (final (index, spec) in effect.specs.indexed)
        if (shownLanes.contains(spec.id))
          (index: index, spec: spec, part: layout.partOf(spec.id)),
    ];
    final headed = <EffectPart>{};
    final rows = <PropertyLaneRow>[
      if (effect.kind.drawsItsOwnPicture)
        ..._standLanes(effect, standAt, shown, depth: depth),
    ];
    for (final (:index, :spec, :part) in specs) {
      if (part == null) {
        rows.add(_rowOf(spec, index, (depth: depth, shortLabel: null)));
        continue;
      }
      if (!headed.add(part)) {
        continue;
      }
      final header = _headerOf(part);
      rows.add(header);
      if (header.groupExpanded) {
        rows.addAll([
          for (final each in specs)
            if (each.part == part)
              _rowOf(each.spec, each.index, (
                depth: depth + 1,
                shortLabel: part.called[each.spec.id]?.labelFor(
                  AppText.language,
                ),
              )),
        ]);
      }
    }
    return rows;
  }

  /// [part]'s header: its values' keys as one, as the effect's own shows
  /// all of them.
  PropertyLaneRow _headerOf(EffectPart part) {
    final laneId = effectLaneId(effect.id, part.lane);
    final lanes = [
      for (final lane in lanesUnder(effect, part.lane)) effect.laneTrack(lane)!,
    ];
    return PropertyLaneRow(
      laneId: laneId,
      label: part.labelFor(AppText.language),
      keyMarks: unionKeyMarks([for (final lane in lanes) keyMarksOf(lane)]),
      keyLineStretches: unionKeyLineStretches(lanes.map(keyLineStretchesOf)),
      keyNames: unionKeyNames(lanes),
      showsKeyNavigator: false,
      isGroupHeader: true,
      groupExpanded: isExpanded(laneId),
      depth: depth,
      headsAPart: true,
    );
  }

  /// Whether value [id] is read at a frame ([EffectLayout.readsNow]) — null
  /// where it always is, or where there is no value to ask.
  bool Function(int frame)? _readAt(String id) {
    final valueAt = this.valueAt;
    if (valueAt == null || !layout.reads.containsKey(id)) {
      return null;
    }
    return (frame) => layout.readsNow(
      id,
      (asked) => valueAt(effect.id, asked, _shownAt(frame)),
    );
  }

  double _shownAt(int frame) => (shown?.call(frame) ?? frame).toDouble();

  /// The row of value [spec], the [index]th of the effect's.
  PropertyLaneRow _rowOf(EffectParameterSpec spec, int index, _Seat seat) {
    // A point is a Position of its own: the transform's row of it.
    if (effect.points[spec.id] case final point?) {
      final standAt = this.standAt;
      return transformPositionLane(
        point,
        laneId: effectLaneId(effect.id, spec.id),
        label: spec.labelFor(AppText.language),
        poseAt: standAt == null
            ? null
            : (time) => standAt(effect.id, spec.id, time),
        shownFrame: shown,
        readAt: _readAt(spec.id),
        depth: seat.depth,
      );
    }
    if (effect.layers.containsKey(spec.id)) {
      return _rowLane(spec, seat);
    }
    if (spec.unit == EffectParameterUnit.command) {
      return _commandLane(spec, seat);
    }
    if (effect.handDrawn[spec.id] case final keys?) {
      return _drawnLane(spec, keys, seat);
    }
    return _valueLane(spec, index, seat);
  }

  /// The row of a value that is a number, a menu's word, a colour or on and
  /// off.
  PropertyLaneRow _valueLane(EffectParameterSpec spec, int index, _Seat seat) {
    // A colour's keys are its own ([LayerEffect.colors]); a number's its
    // parameter's.
    final keys = effect.laneTrack(spec.id)!;
    final valueAt = this.valueAt;
    final valueKind = switch (spec.unit) {
      EffectParameterUnit.choice => PropertyLaneValueKind.choice,
      // As an SE name tag's inks are: the shared colour swatch.
      EffectParameterUnit.color => PropertyLaneValueKind.color,
      // As a name tag's Bold is: a ring a tap flips.
      EffectParameterUnit.flag => PropertyLaneValueKind.boolean,
      _ => PropertyLaneValueKind.number,
    };
    // A menu has nothing between its words to scrub through, nor a line
    // to lay on a header graph — a flag's lane, with words for a ring.
    // Nor has a colour: its line would be a number no one reads. Nor, of
    // course, a flag.
    final numbered = valueKind == PropertyLaneValueKind.number;
    final look = layout.looks[spec.id];
    return PropertyLaneRow(
      laneId: effectLaneId(effect.id, spec.id),
      label: spec.labelFor(AppText.language),
      shortLabel: seat.shortLabel,
      keyMarks: keyMarksOf(keys),
      keyLineStretches: keyLineStretchesOf(keys),
      keyNames: keys.namedKeysByFrame,
      valueKind: valueKind,
      choices: [
        for (final choice in spec.choices) choice.labelFor(AppText.language),
      ],
      valueLabel: valueAt == null
          ? null
          : (frame) => formatEffectLaneValue(
              spec,
              valueAt(effect.id, spec.id, _shownAt(frame)),
            ),
      scrubValue: !numbered
          ? null
          : (label, delta) => scrubEffectLaneValue(spec, label, delta),
      bar: effectLaneBar(spec, look: look),
      hasDial: look != EffectLook.value,
      readAt: _readAt(spec.id),
      depth: seat.depth,
      motion: numbered ? laneMotionOf(keys) : null,
      curve: valueAt == null || !numbered
          ? null
          : (
              parts: [LaneCurvePalette.effectParameter(index)],
              at: (time) => [valueAt(effect.id, spec.id, time)],
              sides: keys.sidesByFrame,
              pace: (from) => keys.paceFrom(from, spec.keySpace),
              way: null,
            ),
    );
  }

  /// The lane of row parameter [spec] ([EffectParameterUnit.layer]): a
  /// menu, as a choice's, of none and [cutRows] by name, whose pick writes
  /// the row's id ([effectLaneRowText]) — one row at every
  /// frame, and no keys to walk to, as the SE audio lane has none
  /// (🗣️I-132-Q16 a: 「없음 + 행 이름들, 키 없음」).
  PropertyLaneRow _rowLane(EffectParameterSpec spec, _Seat seat) {
    final named = effectLaneRowNamed(effect.layers[spec.id], cutRows);
    final none = AppText.strings.commonNone;
    return PropertyLaneRow(
      laneId: effectLaneId(effect.id, spec.id),
      label: spec.labelFor(AppText.language),
      shortLabel: seat.shortLabel,
      keyMarks: const {},
      showsKeyNavigator: false,
      valueKind: PropertyLaneValueKind.choice,
      choices: [none, for (final row in cutRows) row.name],
      choiceValues: [
        effectLaneRowText(null),
        for (final row in cutRows) effectLaneRowText(row.id),
      ],
      choiceHeld: effectLaneRowText(named?.id),
      depth: seat.depth,
      valueLabel: (_) => named?.name ?? none,
    );
  }

  /// The lane of command [spec] ([EffectParameterUnit.command]): its
  /// button, reading its name, and no key to walk to.
  PropertyLaneRow _commandLane(EffectParameterSpec spec, _Seat seat) {
    final label = spec.labelFor(AppText.language);
    return PropertyLaneRow(
      laneId: effectLaneId(effect.id, spec.id),
      label: label,
      keyMarks: const {},
      showsKeyNavigator: false,
      valueKind: PropertyLaneValueKind.command,
      depth: seat.depth,
      valueLabel: (_) => label,
    );
  }

  /// The lane of [spec], drawn by hand ([DrawnValue]): its [keys], and what
  /// is drawn at the frame it is read at ([shown]'s of one read by a basis) —
  /// a curve and a strip of colours as their cell shows them, what is drawn
  /// on the canvas by how much of it there is: a mask's corners, and how many
  /// of a mesh's handles are carried.
  PropertyLaneRow _drawnLane(
    EffectParameterSpec spec,
    PropertyTrack<DrawnValue> keys,
    _Seat seat,
  ) => PropertyLaneRow(
    laneId: effectLaneId(effect.id, spec.id),
    label: spec.labelFor(AppText.language),
    keyMarks: keyMarksOf(keys),
    keyLineStretches: keyLineStretchesOf(keys),
    keyNames: keys.namedKeysByFrame,
    valueKind: spec.isDrawnOnTheCanvas
        ? PropertyLaneValueKind.readout
        : PropertyLaneValueKind.drawn,
    drawnBy: spec.isDrawnOnTheCanvas ? null : spec,
    depth: seat.depth,
    valueLabel: (frame) => switch (drawnAt(effect, spec, _shownAt(frame))) {
      MaskPath(:final points) => AppText.strings.drawnPoints(points.length),
      MeshShape(:final carried) => AppText.strings.drawnPoints(carried),
      final drawn => drawnValueText(drawn),
    },
  );
}

/// The row of [rows] that [row] names — null for none, and for a row that
/// is not among them: deleted, or named in another cut, it reads as none,
/// as a dangling attach does (`attachedBaseOf`).
Layer? effectLaneRowNamed(LayerId? row, List<Layer> rows) =>
    row == null ? null : rows.byId(row);

/// What a row parameter's lane writes for [row]: its id's value, or the
/// empty text for none — read back by [effectLaneRowOf].
String effectLaneRowText(LayerId? row) => row?.value ?? '';

/// The row [input] names, as a row parameter's lane writes it
/// ([effectLaneRowText]) — null for none.
LayerId? effectLaneRowOf(String input) =>
    input.isEmpty ? null : LayerId(input);

/// How the Scale lane where an effect stands its picture reads and is
/// typed: a layer's two, as the transform's (「트랜스폼에 있는거처럼」).
const ScaleLaneForm effectStandScaleForm = TwoScales();

/// [effect]'s lanes of where it stands: the transform's own Position and
/// Scale rows of [LayerEffect.stand] ([transformPropertyLanes]), under the
/// effect's ids, valued where [standAt] stands it.
///
/// 🗣️I-65-Q2 메모 (유저 2026-10-24): 「트랜스폼에 있는거처럼 위치/비율 두개
/// 키. 공용화된거 사용하면서」.
List<PropertyLaneRow> _standLanes(
  LayerEffect effect,
  TransformPose Function(EffectId effectId, String lane, double time)?
  standAt,
  int Function(int frame)? shownFrame, {
  required int depth,
}) {
  final ids = {
    for (final lane in effectStandLanes) effectLaneId(effect.id, lane),
  };
  return [
    for (final row in transformPropertyLanes(
      effect.stand,
      scaleForm: effectStandScaleForm,
      // Any lane of the stand names its keys.
      poseAt: standAt == null
          ? null
          : (time) => standAt(effect.id, effectStandLanes.first, time),
      shownFrame: shownFrame,
      laneIdOf: (lane) => effectLaneId(effect.id, lane),
      depth: depth,
    ))
      if (ids.contains(row.laneId)) row,
  ];
}

/// The display order of ONE effect's member lanes — the order the rail
/// draws them under the effect's group header ([LayerEffect.lanes]).
///
/// 🪦`effectLaneSelectionOrder` (header first, then these) and
/// `effectLaneSpan` (a span sliced out of it, effect-scoped) are gone: the
/// span is sliced out of the rows the rail ACTUALLY DREW
/// (`laneSpanOverDrawnRows`), which carry the header as a row like any
/// other. R9 #20 stands, restated: the header used to sit outside the
/// order and be handled by a branch, so a drag from the header to the
/// SECOND parameter selected every parameter — selection did something
/// other than what the drag drew.
///
/// Of one [part] alone, where the header is a part's ([lanesUnder]).
List<String> effectLaneDisplayOrder(LayerEffect effect, {String? part}) => [
  for (final lane in lanesUnder(effect, part)) effectLaneId(effect.id, lane),
];

/// [spec]'s lane as a bar between its minimum and its maximum
/// ([LaneValueBar]) — null for an angle, whose lane turns a dial, and for a
/// parameter with nothing between its two ends; or as its effect says it
/// [look]s: an angle on a bar, a number in a box alone.
LaneValueBar? effectLaneBar(EffectParameterSpec spec, {EffectLook? look}) {
  if (look == EffectLook.value || look == EffectLook.dial) {
    return null;
  }
  final unit = switch (spec.unit) {
    EffectParameterUnit.degrees when look == EffectLook.slider => '°',
    EffectParameterUnit.number => '',
    EffectParameterUnit.pixels => ' px',
    EffectParameterUnit.hertz => ' Hz',
    EffectParameterUnit.decibels => ' dB',
    EffectParameterUnit.milliseconds => ' ms',
    EffectParameterUnit.ratio => ':1',
    _ => null,
  };
  if (unit == null || spec.maximum <= spec.minimum) {
    return null;
  }
  return (
    min: spec.minimum,
    max: spec.maximum,
    unit: unit,
    origin: null,
    read: (label) => parseEffectLaneValue(spec, label),
    write: (value) => formatEffectLaneValue(spec, value),
    words: null,
  );
}

/// AE-style value formatting for an effect parameter.
String formatEffectLaneValue(EffectParameterSpec spec, double value) {
  return switch (spec.unit) {
    EffectParameterUnit.number => columnValueText(value),
    EffectParameterUnit.degrees => turnsReadoutText(value),
    EffectParameterUnit.pixels => '${columnValueText(value)} px',
    EffectParameterUnit.hertz => '${columnValueText(value)} Hz',
    EffectParameterUnit.decibels => '${columnValueText(value)} dB',
    EffectParameterUnit.milliseconds => '${columnValueText(value)} ms',
    EffectParameterUnit.ratio => '${columnValueText(value)}:1',
    EffectParameterUnit.choice =>
      spec.choices[spec.clamp(value).round()].labelFor(AppText.language),
    EffectParameterUnit.color => formatLaneColorValue(value.toInt()),
    EffectParameterUnit.flag => flagLaneWord(effectFlagIsOn(value)),
    // A point prints as the transform's Position does, on its own row
    // ([transformPositionLane]) — it is no number to print here; a row by
    // its name ([_rowLane]), what is drawn by hand as it is ([_drawnLane])
    // and a command by its own ([_commandLane]).
    EffectParameterUnit.point ||
    EffectParameterUnit.layer ||
    EffectParameterUnit.path ||
    EffectParameterUnit.curve ||
    EffectParameterUnit.strip ||
    EffectParameterUnit.mesh ||
    EffectParameterUnit.command => '',
  };
}

/// Parses what the value editor accepts for [spec]: the bare number, with
/// or without its unit suffix, clamped to the parameter's range — or, on a
/// menu, one of its words, in the program's language or the model's
/// English — on a flag, `on` or `off` as its ring writes them. Null on a
/// parse failure (the editor then ignores the input,
/// like the transform lanes).
double? parseEffectLaneValue(EffectParameterSpec spec, String input) {
  if (spec.unit == EffectParameterUnit.choice) {
    final word = input.trim();
    final index = spec.choices.indexWhere(
      (choice) =>
          choice.labelFor(AppText.language) == word || choice.label == word,
    );
    return index < 0 ? null : index.toDouble();
  }
  if (spec.unit == EffectParameterUnit.flag) {
    return switch (parseBoolInput(input)) {
      final on? => on ? 1 : 0,
      null => null,
    };
  }
  final value = columnValueOf(input);
  if (value == null) {
    return null;
  }
  return spec.clamp(value);
}

/// AE-style value scrubbing: the horizontal drag drives the number — an
/// angle's two boxes their own ([scrubbedAngle]) — in the same text form
/// the value editor parses (the release commits through the ordinary
/// onSetValue path, so one drag is one undo).
String? scrubEffectLaneValue(
  EffectParameterSpec spec,
  String currentLabel,
  Offset dragDelta,
) {
  final current = parseEffectLaneValue(spec, currentLabel);
  if (current == null) {
    return null;
  }
  final scrubbed = spec.unit == EffectParameterUnit.degrees
      ? scrubbedAngle(current, dragDelta)
      : scrubbedNumber(current, dragDelta);
  return formatEffectLaneValue(spec, spec.clamp(scrubbed));
}

/// [values] of [specs]' parameters as a drag of a mark on the canvas writes
/// them: to the digit their lanes show, as a scrub there does
/// ([scrubEffectLaneValue]) — a pixel's whole.
///
/// 🗣️유저 2026-09-22: 「캔버스쪽 직접 손으로 끌어서 이동하는거는 소수점은
/// 이동안되게. 즉 스냅. 15다음이 15.2 이런식말고 16되도록」.
Map<String, double> asEffectLanesWrite(
  List<EffectParameterSpec> specs,
  Map<String, double> values,
) => {
  for (final spec in specs)
    if (values[spec.id] case final value?)
      spec.id: switch (spec.unit) {
        EffectParameterUnit.pixels => value.roundToDouble(),
        _ =>
          parseEffectLaneValue(spec, formatEffectLaneValue(spec, value)) ??
              value,
      },
};
