import 'dart:collection';

import '../../models/attached_placement.dart';
import '../../models/audio_clip.dart';
import '../../models/camera_instruction.dart';
import '../../models/frame.dart';
import '../../models/fx_basis.dart';
import '../../models/layer.dart';
import '../../models/layer_blend_mode.dart';
import '../../models/layer_color.dart';
import '../../models/layer_effect.dart';
import '../../models/layer_kind.dart';
import '../../models/layer_mark.dart';
import '../../models/media_reference.dart';
import '../../models/se_name_tag.dart';
import '../../models/se_sound.dart';
import '../../models/timeline_exposure.dart';
import '../../models/transform_track.dart';
import '../../models/track_matte.dart';

/// What "copy layer" carries: EVERYTHING about the row that a standalone
/// copy can mean (user, 2026-07-30 — "합성포함해서 싹다").
///
/// That includes the composite-time state the payload used to drop — the
/// blend mode, the transform track and the R6 effect chain — so a pasted
/// layer looks like the one you copied instead of an un-styled version of
/// it.
///
/// What it deliberately cannot carry is STRUCTURAL POINTERS, because they
/// name rows that the paste target may not have:
/// - [Layer.folderId]: the target cut has no such folder row;
/// - the attach linkage ([Layer.attachedToLayerId] and its cell links): a
///   copy has no base, so it pastes as a row of its own;
///
/// ↩️SE-only state (mute, gain/pan, the on-canvas name tag) was left out
/// too, while SE rows refused the clipboard outright: the row board holds
/// them now (a-cut-of-a-selected-conte-row-takes-the-frame-Q2), and an S
/// row pasted back without them would play at another level.
class LayerCopyPayload {
  LayerCopyPayload({
    required this.name,
    required this.kind,
    required this.isVisible,
    required this.opacity,
    required List<Frame> frames,
    required Map<int, TimelineExposure> timeline,
    Map<int, InstructionEvent> instructions = const {},
    List<AudioClip> audioClips = const [],
    this.muted = false,
    this.seSound = const SeSound(),
    this.seNameTag,
    this.mediaReference,
    this.blendMode = LayerBlendMode.normal,
    TransformTrack? transformTrack,
    this.transformEnabled = true,
    this.transformBasis = FxBasis.frame,
    List<LayerEffect> effects = const [],
    this.mark = LayerMark.none,
    this.onTimesheet = true,
    this.clipsToBelow = false,
    this.matte,
    this.layerColor,
    this.collapsed = false,
    Set<AttachedPlacement> foldedAttaches = const {},
    this.lanesExpanded = false,
    Set<String> expandedLaneGroups = const {},
  }) : frames = List.unmodifiable(frames),
       foldedAttaches = Set.unmodifiable(foldedAttaches),
       expandedLaneGroups = Set.unmodifiable(expandedLaneGroups),
       timeline = UnmodifiableMapView(
         SplayTreeMap<int, TimelineExposure>.of(timeline),
       ),
       instructions = UnmodifiableMapView(
         SplayTreeMap<int, InstructionEvent>.of(instructions),
       ),
       audioClips = List.unmodifiable(audioClips),
       transformTrack = transformTrack ?? TransformTrack.empty(),
       effects = List.unmodifiable(effects);

  final String name;
  final LayerKind kind;
  final bool isVisible;
  final double opacity;
  final List<Frame> frames;
  final Map<int, TimelineExposure> timeline;

  /// Instruction spans ride copies so duplicating a CAM row keeps its data.
  final Map<int, InstructionEvent> instructions;

  /// Audio clips ride copies so duplicating an SE row keeps its sound.
  final List<AudioClip> audioClips;

  /// The row's speaker ([Layer.muted]), the sound's counterpart of
  /// [isVisible].
  final bool muted;

  /// An S row's volume and pan ([Layer.seSound]) and where its name tag
  /// sits on the canvas ([Layer.seNameTag]) — an S row's own, as its
  /// [audioClips] are.
  final SeSound seSound;
  final SeNameTag? seNameTag;

  /// The media reference rides copies so duplicating a referenced layer
  /// keeps its picture (the copy shows the same library asset).
  final MediaReference? mediaReference;

  /// The row's composite blend (R26 #30).
  final LayerBlendMode blendMode;

  /// The row's keyframed transform — the AE Transform lanes.
  ///
  /// Position and anchor keys are ABSOLUTE canvas coordinates, so pasting
  /// into a cut with a different canvas size puts the artwork at the same
  /// numbers rather than the same place. That is what carrying a transform
  /// means; re-centring it would be a different (and equally surprising)
  /// answer, so the numbers travel and the paste is honest about it.
  final TransformTrack transformTrack;

  /// The TRANSFORM group's bypass switch (R8). It rides with the track it
  /// bypasses: a copy of a bypassed row that pasted as APPLIED would put
  /// the artwork at the posed offset while its source sits at identity.
  final bool transformEnabled;

  /// What the Transform bundle's keys are read at — it rides with them as
  /// the switch does.
  final FxBasis transformBasis;

  /// The row's effect chain (R6) — including each effect's own switch, so
  /// the paste is bypassed exactly as far as the source was.
  final List<LayerEffect> effects;

  final LayerMark mark;
  final bool onTimesheet;

  /// Clips to the layer below (I-92).
  final bool clipsToBelow;

  /// The row it is shown through ([Layer.matte]), as it was named.
  final TrackMatte? matte;

  /// The colour the row shows in ([Layer.layerColor]).
  final LayerColor? layerColor;

  /// How the rail is laid out around the row ([Layer.foldsLike]): its group
  /// fold, its twirl-down and the lane groups open in it — the row's own
  /// since F-360, so its copy's too.
  ///
  /// 🗣️F-579 (유저 2026-11-10): 「폴더 복사해서 붙여넣을때, 접어둔 폴더
  /// 복사한건데 펼친채로 붙여넣어지니까 제대로 상태 기억해서 복사하도록」.
  /// ↩️A pasted row came out open: the duplicated cut's rows kept all three
  /// (`duplicateLayerAsIndependentCopy`), and the payload carried none.
  final bool collapsed;
  final Set<AttachedPlacement> foldedAttaches;
  final bool lanesExpanded;
  final Set<String> expandedLaneGroups;

  /// This payload with these replaced — how a paste from another project
  /// re-spells the terms the row names (I-7), and how an attach row lands
  /// with no base under it (`LayerClipboard`).
  LayerCopyPayload copyWith({
    LayerKind? kind,
    Map<int, TimelineExposure>? timeline,
    Map<int, InstructionEvent>? instructions,
  }) => LayerCopyPayload(
    name: name,
    kind: kind ?? this.kind,
    isVisible: isVisible,
    opacity: opacity,
    frames: frames,
    timeline: timeline ?? this.timeline,
    instructions: instructions ?? this.instructions,
    audioClips: audioClips,
    muted: muted,
    seSound: seSound,
    seNameTag: seNameTag,
    mediaReference: mediaReference,
    blendMode: blendMode,
    transformTrack: transformTrack,
    transformEnabled: transformEnabled,
    transformBasis: transformBasis,
    effects: effects,
    mark: mark,
    onTimesheet: onTimesheet,
    clipsToBelow: clipsToBelow,
    matte: matte,
    layerColor: layerColor,
    collapsed: collapsed,
    foldedAttaches: foldedAttaches,
    lanesExpanded: lanesExpanded,
    expandedLaneGroups: expandedLaneGroups,
  );
}

LayerCopyPayload copyLayerToPayload(Layer source) {
  return LayerCopyPayload(
    name: source.name,
    kind: source.kind,
    isVisible: source.isVisible,
    opacity: source.opacity,
    frames: source.frames,
    timeline: source.timeline,
    instructions: source.instructions,
    audioClips: source.audioClips,
    muted: source.muted,
    seSound: source.seSound,
    seNameTag: source.seNameTag,
    mediaReference: source.mediaReference,
    blendMode: source.blendMode,
    transformTrack: source.transformTrack,
    transformEnabled: source.transformEnabled,
    transformBasis: source.transformBasis,
    effects: source.effects,
    mark: source.mark,
    onTimesheet: source.onTimesheet,
    clipsToBelow: source.clipsToBelow,
    matte: source.matte,
    layerColor: source.layerColor,
    collapsed: source.collapsed,
    foldedAttaches: source.foldedAttaches,
    lanesExpanded: source.lanesExpanded,
    expandedLaneGroups: source.expandedLaneGroups,
  );
}
