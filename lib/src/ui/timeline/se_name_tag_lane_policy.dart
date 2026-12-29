import 'dart:math' as math;
import 'dart:ui' show Offset;

import '../../models/fx_basis.dart';
import '../../models/key_line.dart';
import '../../models/key_mark.dart';
import '../../models/property_track.dart' show PropertyTrackKeys;
import '../../models/se_name_tag.dart';
import '../../models/transform_track.dart';
import '../../services/cel_text_box_edits.dart' show celTextMinFontSize;
import '../text/app_strings.dart' show AppText;
import 'property_lane_lens.dart';
import '../text/readout_text.dart';
import 'property_lane_model.dart';

/// The SE row's NAME TAG group (R5 #7) — a fixed group, auto-present on
/// every SE row and never removable, whose members hold the row's pose
/// too ([SeNameTagPose]).
///
/// Not an entry in the effect chain: like `Layer.transformTrack`, the tag
/// is a field the row simply HAS, so there is no add, no delete, and no
/// reorder to offer. The lane ids are plain names for that reason — an
/// effect lane carries an EffectId because a row may hold two Blurs; a row
/// has exactly one name tag.
const String seNameTagGroupLaneId = 'name-tag-group';

/// The member lane ids, in display order.
const String seNameTagSizeLaneId = 'name-tag:size';
const String seNameTagTrackingLaneId = 'name-tag:tracking';
const String seNameTagBoldLaneId = 'name-tag:bold';
const String seNameTagItalicLaneId = 'name-tag:italic';
const String seNameTagUnderlineLaneId = 'name-tag:underline';
const String seNameTagStrikethroughLaneId = 'name-tag:strikethrough';
const String seNameTagNameInkLaneId = 'name-tag:name-ink';
const String seNameTagBoxColorLaneId = 'name-tag:box-color';
const String seNameTagLineInkLaneId = 'name-tag:line-ink';
const String seNameTagShowLineLaneId = 'name-tag:show-line';

/// ⚠️The letter switches stand where the text tool's do — bold, then the
/// lean, the line under and the line through (`text_tool_settings.dart`).
const List<String> seNameTagLaneDisplayOrder = [
  seNameTagSizeLaneId,
  seNameTagTrackingLaneId,
  seNameTagBoldLaneId,
  seNameTagItalicLaneId,
  seNameTagUnderlineLaneId,
  seNameTagStrikethroughLaneId,
  seNameTagNameInkLaneId,
  seNameTagBoxColorLaneId,
  seNameTagLineInkLaneId,
  seNameTagShowLineLaneId,
];

/// …and those of them a tag of [kind] has: a burn-in says no line, so it has
/// no ink for one and no switch ([SeNameTagKind.burnIn]).
List<String> seNameTagLanesOf(SeNameTagKind kind) => switch (kind) {
  SeNameTagKind.speaker => seNameTagLaneDisplayOrder,
  SeNameTagKind.burnIn => _burnInLanes,
};

final List<String> _burnInLanes = [
  for (final laneId in seNameTagLaneDisplayOrder)
    if (laneId != seNameTagLineInkLaneId && laneId != seNameTagShowLineLaneId)
      laneId,
];

/// The rows as SELECTION sees them: the header leads, like Transform's.
List<String> get seNameTagLaneSelectionOrder => [
  seNameTagGroupLaneId,
  ...seNameTagLaneDisplayOrder,
];

/// Whether [laneId] belongs to the name-tag group (header included) — the
/// predicate every routing switch asks instead of matching every member's.
bool laneIsSeNameTag(String? laneId) =>
    laneId == seNameTagGroupLaneId ||
    (laneId != null && laneId.startsWith('name-tag:'));

/// The value shown in a member's readout at [tag]'s RESOLVED state.
///
/// Colours read as `#RRGGBB` — the form the value editor parses back, and
/// short enough for the fixed value column. A missing box colour reads
/// `none`, which is a real state (the アフレコ box turned off) rather than
/// an absent one.
String formatSeNameTagLaneValue(String laneId, SeNameTag resolved) {
  const hex = formatLaneColorValue;
  return switch (laneId) {
    seNameTagSizeLaneId => columnValueText(resolved.style.fontSize),
    seNameTagTrackingLaneId => columnValueText(
      resolved.style.letterSpacing,
    ),
    seNameTagBoldLaneId => flagLaneWord(resolved.style.bold),
    seNameTagItalicLaneId => flagLaneWord(resolved.style.italic),
    seNameTagUnderlineLaneId => flagLaneWord(resolved.style.underline),
    seNameTagStrikethroughLaneId => flagLaneWord(resolved.style.strikethrough),
    seNameTagNameInkLaneId => hex(resolved.style.color),
    seNameTagBoxColorLaneId => hex(resolved.style.backgroundColor),
    seNameTagLineInkLaneId => hex(resolved.lineStyle.color),
    seNameTagShowLineLaneId => flagLaneWord(resolved.showLine),
    _ => '',
  };
}

/// The name-tag family's lane table: where each member lane lives on the
/// track — the name-tag twin of `transformLaneLens`, and the family's arm
/// of the lane-scoped range move (UI-R23 #3 part 2) through
/// `LaneKeysShift.keysShifted`. Null for the header and for any id that is
/// not a member lane.
PropertyLaneLens<SeNameTagTrack, Object?>? seNameTagLaneLens(String laneId) =>
    switch (laneId) {
      seNameTagSizeLaneId => PropertyLaneLens<SeNameTagTrack, double>(
        get: (keys) => keys.fontSize,
        set: (keys, lane) => keys.copyWith(fontSize: lane),
        numbers: numbersAsHeld,
      ),
      seNameTagTrackingLaneId => PropertyLaneLens<SeNameTagTrack, double>(
        get: (keys) => keys.letterSpacing,
        set: (keys, lane) => keys.copyWith(letterSpacing: lane),
        numbers: numbersAsHeld,
      ),
      seNameTagBoldLaneId => PropertyLaneLens<SeNameTagTrack, bool>(
        get: (keys) => keys.bold,
        set: (keys, lane) => keys.copyWith(bold: lane),
      ),
      seNameTagItalicLaneId => PropertyLaneLens<SeNameTagTrack, bool>(
        get: (keys) => keys.italic,
        set: (keys, lane) => keys.copyWith(italic: lane),
      ),
      seNameTagUnderlineLaneId => PropertyLaneLens<SeNameTagTrack, bool>(
        get: (keys) => keys.underline,
        set: (keys, lane) => keys.copyWith(underline: lane),
      ),
      seNameTagStrikethroughLaneId => PropertyLaneLens<SeNameTagTrack, bool>(
        get: (keys) => keys.strikethrough,
        set: (keys, lane) => keys.copyWith(strikethrough: lane),
      ),
      seNameTagNameInkLaneId => PropertyLaneLens<SeNameTagTrack, int>(
        get: (keys) => keys.nameInk,
        set: (keys, lane) => keys.copyWith(nameInk: lane),
      ),
      seNameTagBoxColorLaneId => PropertyLaneLens<SeNameTagTrack, int>(
        get: (keys) => keys.boxColor,
        set: (keys, lane) => keys.copyWith(boxColor: lane),
      ),
      seNameTagLineInkLaneId => PropertyLaneLens<SeNameTagTrack, int>(
        get: (keys) => keys.lineInk,
        set: (keys, lane) => keys.copyWith(lineInk: lane),
      ),
      seNameTagShowLineLaneId => PropertyLaneLens<SeNameTagTrack, bool>(
        get: (keys) => keys.showLine,
        set: (keys, lane) => keys.copyWith(showLine: lane),
      ),
      _ => null,
    };

/// The member lane's keyed frames (the name-tag twin of
/// `transformLaneKeyFrames`). The lane rows read the keys with the marks
/// they wear ([seNameTagLaneKeyMarks]), through the same table. ↩️What the
/// move machine's keyed gate read, until every home's verbs read their
/// lanes through the lens itself (F-374).
Set<int> seNameTagLaneKeyFrames(SeNameTagTrack keys, String laneId) =>
    seNameTagLaneLens(laneId)?.keyFrames(keys) ?? const {};

/// Whether [name] is already used by member lane [laneId] in [keys] — the
/// read a rename does before it commits, as `transformLaneUsesName` is a
/// transform lane's: a tag's keys name on that tag alone (F-374).
/// [excludeFrames] drops the keys a RANGE rename is about to name — they
/// are the ones joining, so they must not answer for the name.
bool seNameTagLaneUsesName(
  SeNameTagTrack keys,
  String laneId,
  String name, {
  Set<int> excludeFrames = const {},
}) =>
    seNameTagLaneLens(
      laneId,
    )?.get(keys).keyForName(name, excludeFrames: excludeFrames) !=
    null;

/// Whether member lane [laneId]'s keys take the key window's SIDES: a
/// flag's do not — it holds by nature, half a shown line not being a
/// state, so its keys are authored HOLD (#902) and stay so.
bool seNameTagLaneTakesSides(String laneId) =>
    seNameTagLaneValueKind(laneId) != PropertyLaneValueKind.boolean;

/// The member lane's keys with the marks they wear, read through the same
/// table as its frames — so a flag lane's held keys draw as holds.
Map<int, KeyMark> seNameTagLaneKeyMarks(SeNameTagTrack keys, String laneId) {
  final lens = seNameTagLaneLens(laneId);
  return lens == null ? const {} : keyMarksOf(lens.get(keys));
}

/// Member lane [laneId]'s line in [keys] ([keyLineStretchesOf]), through
/// the lens its marks are read through ([seNameTagLaneKeyMarks]).
List<KeyLineStretch> seNameTagLaneKeyLine(SeNameTagTrack keys, String laneId) {
  final lens = seNameTagLaneLens(laneId);
  return lens == null ? const [] : keyLineStretchesOf(lens.get(keys));
}

/// The name tag's POSE — the S row's transform, which moves its tag: its
/// keys, the fx's switch, the basis it reads them by and its member lanes.
///
/// 🗣️audio-fx-grows-like-the-pros-Q3 (유저 2026-11-17 「기존 변형fx는
/// 없애고 이름표fx안에 편입」) and -Q4 (「이름표 머리로 옮긴다」): an S
/// row's transform is no group of its own — its lanes are the name tag's
/// members, and its switch and chip stand on the name tag's header. The
/// chip reads the pose's lanes alone; the switch is the name tag fx's
/// (-Q5 「이름표 전체를 끈다」: off, the tag is not drawn at all —
/// `resolveSeNameTagsAt`).
typedef SeNameTagPose = ({
  TransformTrack track,
  bool enabled,
  FxBasis? basis,
  List<PropertyLaneRow> lanes,
});

/// The lane rows for one tag — an SE row's name tag, a V row's burn-in: the
/// header, and its members
/// — the tag's own, then its [pose]'s — while the group is twirled open.
List<PropertyLaneRow> seNameTagPropertyLanes(
  SeNameTag tag, {
  required bool expanded,
  required SeNameTag Function(int frameIndex) resolveAt,
  required SeNameTagPose pose,
}) {
  final keys = tag.track ?? SeNameTagTrack.empty();
  final members = seNameTagLanesOf(tag.kind);

  return [
    PropertyLaneRow(
      laneId: seNameTagGroupLaneId,
      // F-37: `tlNameTagGroup` was tabled for this header and read by nobody.
      label: switch (tag.kind) {
        SeNameTagKind.speaker => AppText.strings.tlNameTagGroup,
        SeNameTagKind.burnIn => AppText.strings.tlBurnInGroup,
      },
      // The members' key union, the summary every group header shows
      // ([unionKeyMarks], [unionKeyNames]).
      keyMarks: unionKeyMarks([
        for (final laneId in members)
          seNameTagLaneKeyMarks(keys, laneId),
        ...pose.track.lanes.map(keyMarksOf),
      ]),
      keyLineStretches: unionKeyLineStretches([
        for (final laneId in members)
          seNameTagLaneKeyLine(keys, laneId),
        ...pose.track.lanes.map(keyLineStretchesOf),
      ]),
      keyNames: unionKeyNames([
        for (final laneId in members)
          ?seNameTagLaneLens(laneId)?.get(keys),
        ...pose.track.lanes,
      ]),
      showsKeyNavigator: false,
      isGroupHeader: true,
      groupExpanded: expanded,
      headsAGraph: true,
      // The name tag fx's switch and the pose's basis chip
      // ([SeNameTagPose], Q4 · Q5).
      // ↩️It wore none — 「a fixed group has nothing to turn off」 — until
      // Q4's note: 「애초에 이름표fx에 fx버튼이 없던게 버그아닌가? … 뭐든
      // fx라면 있어야한다고생각」.
      groupEnabled: pose.enabled,
      groupBasis: pose.basis,
      // The preview's strings are FIXED and localized: it shows the look,
      // never the block's own text, so it says the same thing wherever the
      // playhead parks (the user: "프리뷰는 그냥 어떤식으로 될지 확인만
      // 하는거니까"). The dialogue sample disappears with the Show
      // Dialogue member, which is the one thing it does follow. A word or
      // two at most: the preview takes what room the header has left.
      previewText: (
        name: switch (tag.kind) {
          SeNameTagKind.speaker => AppText.strings.seNameTagPreviewName,
          SeNameTagKind.burnIn => 'Cut 1',
        },
        line: AppText.strings.seNameTagPreviewLine,
        tagAt: resolveAt,
      ),
    ),
    if (expanded) ...[
      for (final laneId in members)
        PropertyLaneRow(
          laneId: laneId,
          label: seNameTagLaneLabel(laneId, kind: tag.kind),
          keyMarks: seNameTagLaneKeyMarks(keys, laneId),
          keyLineStretches: seNameTagLaneKeyLine(keys, laneId),
          keyNames:
              seNameTagLaneLens(laneId)?.get(keys).namedKeysByFrame ??
              const {},
          valueKind: seNameTagLaneValueKind(laneId),
          colorCanBeNone: seNameTagLaneColorCanBeNone(laneId),
          valueLabel: (frame) =>
              formatSeNameTagLaneValue(laneId, resolveAt(frame)),
          scrubValue: seNameTagLaneValueKind(laneId) ==
                  PropertyLaneValueKind.number
              ? (label, delta) => scrubSeNameTagLaneValue(laneId, label, delta)
              : null,
          motion:
              seNameTagLaneValueKind(laneId) == PropertyLaneValueKind.number
              ? switch (seNameTagLaneLens(laneId)) {
                  final lens? => laneMotionOf(lens.get(keys)),
                  null => null,
                }
              : null,
        ),
      ...pose.lanes,
    ],
  ];
}

/// A member's number scrubbed by a drag on its readout, in the form the
/// value editor parses back — the rate every number lane scrubs at
/// ([scrubbedNumber]). Null for a member that is not a number.
///
/// 🗣️F-407 (유저 2026-10-19): 「S행의 이름표, 크기나 자간 변경하려해도 값
/// 변경 안됨」 — the lanes wore no scrub, so a drag on them did nothing.
/// The size stops at the smallest a text can be set in, as the text tool's
/// size bar does ([celTextMinFontSize]).
String? scrubSeNameTagLaneValue(
  String laneId,
  String currentLabel,
  Offset dragDelta,
) {
  final value = columnValueOf(currentLabel);
  if (value == null) {
    return null;
  }
  final scrubbed = scrubbedNumber(value, dragDelta);
  return switch (laneId) {
    seNameTagSizeLaneId => columnValueText(
      math.max(celTextMinFontSize, scrubbed),
    ),
    seNameTagTrackingLaneId => columnValueText(scrubbed),
    _ => null,
  };
}

/// What KIND of value a member holds — the one place that knows, since it
/// is the same place that formats and parses it (F-22).
///
/// 🚨THE THREE INK LANES ARE COLOURS (유저 2026-08-26: 「아직도 멤버의
/// 색부분이 텍스트편집임. **색버튼으로.**」).
///
/// ⚠️They spent a round as [PropertyLaneValueKind.number] for a reason worth
/// keeping in view, because it was real: a colour circle cannot say `none`,
/// which the box colour IS when the アフレコ box is off, and typing the word
/// into the value editor was the only way back to it. Swapping the editor
/// for a circle would have deleted a state.
///
/// `Q-f22-none` put that to the user and the answer was **1번** — the shared
/// picker grows a 「없음」 row, live where absence is a real value and dead
/// where it is not. So all three are circles and the rule is one rule.
PropertyLaneValueKind seNameTagLaneValueKind(String laneId) => switch (laneId) {
  seNameTagBoldLaneId ||
  seNameTagItalicLaneId ||
  seNameTagUnderlineLaneId ||
  seNameTagStrikethroughLaneId ||
  seNameTagShowLineLaneId => PropertyLaneValueKind.boolean,
  seNameTagNameInkLaneId ||
  seNameTagBoxColorLaneId ||
  seNameTagLineInkLaneId => PropertyLaneValueKind.color,
  _ => PropertyLaneValueKind.number,
};

/// Whether this lane's colour can be ABSENT — the box behind the name is
/// the one that can be turned off.
///
/// ⛔Asked of the lane, in the same file that formats and parses it, for the
/// reason [seNameTagLaneValueKind] is: a switch on lane ids anywhere else
/// would be a second place to keep the same knowledge.
bool seNameTagLaneColorCanBeNone(String laneId) =>
    laneId == seNameTagBoxColorLaneId;

/// The member's name in the rail.
///
/// This said 「English here like every other lane label; the localized
/// strings are for controls a person reads as prose.」 ↩️유저 2026-09-15
/// (F-37-Q1): 「전부 번역 — 레인 이름도 한국어로」 — a lane's name is read in
/// the program language like every other word. The two dialogue words were
/// already tabled, for a name tag dialog that no longer exists.
String seNameTagLaneLabel(
  String laneId, {
  SeNameTagKind kind = SeNameTagKind.speaker,
}) => switch (laneId) {
  seNameTagNameInkLaneId when kind == SeNameTagKind.burnIn =>
    AppText.strings.burnInInkLabel,
  seNameTagSizeLaneId => AppText.strings.seNameTagSizeLabel,
  seNameTagTrackingLaneId => AppText.strings.seNameTagTrackingLabel,
  seNameTagBoldLaneId => AppText.strings.seNameTagBoldLabel,
  seNameTagItalicLaneId => AppText.strings.seNameTagItalicLabel,
  seNameTagUnderlineLaneId => AppText.strings.seNameTagUnderlineLabel,
  seNameTagStrikethroughLaneId => AppText.strings.seNameTagStrikethroughLabel,
  seNameTagNameInkLaneId => AppText.strings.seNameTagNameInkLabel,
  seNameTagBoxColorLaneId => AppText.strings.seNameTagBoxColorLabel,
  seNameTagLineInkLaneId => AppText.strings.seNameTagLineInkLabel,
  seNameTagShowLineLaneId => AppText.strings.seNameTagShowLineLabel,
  _ => laneId,
};
