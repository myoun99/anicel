import '../../models/attached_layer_resolve.dart'
    show attachRowWearsBaseComposite;
import '../../models/cut_id.dart';
import '../../models/fx_plugin_description.dart';
import '../../models/layer.dart';
import '../../models/layer_effect.dart';
import '../../models/layer_id.dart';
import '../../models/layer_kind.dart';
import '../../models/timeline_row_address.dart';
import '../../models/rows_of_numbers.dart' show effectsCopied;
import '../../models/track_burn_in.dart';
import '../../models/track_id.dart';
import '../../models/track_transform_lane_carrier.dart';
import '../../services/command.dart';
import '../../services/commands/update_layer_se_sound_command.dart';
import '../../services/commands/update_layer_transform_enabled_command.dart';
import '../../services/commands/update_track_fx_command.dart';
import '../timeline/effect_lane_editing.dart'
    show effectsInOneFolder, effectsWithAdded;
import '../timeline/effect_lane_policy.dart' show effectHeaderLaneIds;
import 'active_cut_edits.dart';
import 'row_written_by_id.dart';
import 'session_roles.dart';

/// The EFFECTS AND THE FX SWITCHES — the effect chains a layer or a track
/// carries, their key names, and the switches that bypass a layer's, a
/// track's or every layer's effects — as their own object.
///
/// 🚨A collaborator carved out of `EditorSessionManager` (the audit's SRP cut,
/// 2026-09-02). Measured before cutting: one field of its own and sixteen
/// session members touched. It names the roles it needs in its constructor.
class EffectsAndFx {
  EffectsAndFx({
    required ProjectAccess project,
    required SelectionAccess selection,
    required ChangeSink changes,
    required ActiveCutEdits activeCut,
    required List<LayerId> Function(bool Function(Layer layer) keep)
    selectedRowsWhere,
    required Command? Function(LayerId row, String laneId) laneGroupShown,
  }) : _project = project,
       _selection = selection,
       _changes = changes,
       _activeCut = activeCut,
       _selectedRowsWhere = selectedRowsWhere,
       _laneGroupShown = laneGroupShown;

  final ActiveCutEdits _activeCut;

  /// The selected rows a verb of the rows acts on
  /// ([LayerVerbs.selectedLayerIdsWhere]).
  final List<LayerId> Function(bool Function(Layer layer) keep)
  _selectedRowsWhere;

  /// The step that shows a row's lane group — its lanes twirled down and
  /// the group open among them; null where it already shows (F-396).
  final Command? Function(LayerId row, String laneId) _laneGroupShown;

  final ProjectAccess _project;
  final SelectionAccess _selection;
  final ChangeSink _changes;

  /// [cutId]'s owning track's EFFECT chain — the V row's fx, which every
  /// route that draws this cut filters its finished picture through. Empty
  /// for an orphan, and empty is the zero-cost path.
  List<LayerEffect> trackEffectsForCut(CutId cutId) =>
      _project.trackOwningCut(cutId)?.effects ?? const [];

  /// Replaces [layerId]'s EFFECT CHAIN (R6 — the color/blur lanes); one
  /// undo step, no-op when unchanged.
  void updateLayerEffects(
    LayerId layerId,
    List<LayerEffect> effects, {
    String description = 'Edit layer effects',
  }) => _activeCut.onCutOfRowQuietly(
    layerId,
    (cutId) => _project.cutCommandCoordinator.updateLayerEffects(
      cutId: cutId,
      layerId: layerId,
      effects: effects,
      description: description,
    ),
  );

  /// Whether [layer], a row of the cut, can take an effect of [kind]: one
  /// that carries
  /// its own FX — and, for a kind that draws a cel number
  /// ([EffectKind.drawsItsOwnPicture]), one whose drawings carry one
  /// ([LayerKind.numbersItsDrawings]): the letters print it. A sound's
  /// filter goes on a row that plays sound and a picture's on any other
  /// ([EffectKind.isTakenByARow] — Q3 of audio-fx-grows-like-the-pros).
  ///
  /// ↩️A track-owned SE row was fenced off here since R6a (2026-07-30: 「its
  /// display clone strips FX」). The clone projects the track's chain now,
  /// and 유저's law for a global row is that every cut can work it (F-102:
  /// 「로컬에서도 조작은 가능」) — so the chain goes where the row lives
  /// ([ProjectAccess.commitLayerById]).
  bool _rowCanTake(Layer layer, EffectKind kind) =>
        // A row that wears its BASE's fx has no lanes of its own — the
        // effect belongs on the base. ↩️It asked `attachedToLayerId` alone,
        // so a 공정 organizer folder took an effect no lane could reach
        // (I-99).
        !attachRowWearsBaseComposite(
          layer,
          _project.activeCutOrNull?.layers ?? const [],
        ) &&
        layerTakesEffect(layer, kind);

  /// [canAddEffect] where the cut's rows hold the chain.
  bool canAddEffectToActiveLayer(EffectKind kind) =>
      canAddEffect(const ActiveRowChain(), kind);

  /// Whether [layer]'s own chain can hold an effect of [kind] — what an add
  /// to the active row and a drop on any row both ask
  /// ([LaneVerbs.rowTakesEffects]).
  bool layerTakesEffect(Layer layer, EffectKind kind) =>
      layer.kind.hasLayerEffects &&
      kind.isTakenByARow(playsSound: layer.kind.playsSound) &&
      (!kind.drawsItsOwnPicture || layer.kind.numbersItsDrawings);

  /// [addEffect] where the cut's rows hold the chain.
  void addEffectToActiveLayer(
    EffectKind kind, {
    FxPluginDescription? plugin,
  }) => addEffect(const ActiveRowChain(), kind, plugin: plugin);

  /// The chains an add lands on: the selected rows' it can go on, each of
  /// them — or, with none such selected, [holder]'s where it can.
  ///
  /// 🗣️F-574 (유저 2026-11-08): 「이런 로직은 모두 복수선택이면 복수선택에
  /// 적용이 기본임. 물론 선택한 레이어중 가능한레이어만」. ↩️The row stood on
  /// alone took an add, a paste and a preset, whatever was selected.
  List<_Chain> _chainsOf(
    EffectChainHolder holder,
    bool Function(_Chain chain) canGo,
  ) {
    final selected = [
      for (final id in _selectedRowsWhere((_) => true))
        if (_project.layerById(id) case final row?) _chainOfRow(row),
      for (final row in _selection.rowSelection.value)
        if (row case TrackRowAddress(:final trackId)) ?_chainOfTrack(trackId),
    ].where(canGo).toList();
    if (selected.isNotEmpty) {
      return selected;
    }
    final held = switch (holder) {
      ActiveRowChain() => switch (_selection.activeLayer) {
        final active? => _chainOfRow(active),
        null => null,
      },
      TrackChain(:final trackId) => _chainOfTrack(trackId),
    };
    return [if (held != null && canGo(held)) held];
  }

  /// The chain of the cut's [row].
  ///
  /// ⚠️Read from the row that HOLDS the chain, not from the cut's: an SE
  /// row in the cut is a projection, whose keys sit on the cut's frames —
  /// appending to that would write them back onto the track's row at the
  /// wrong frames.
  _Chain _chainOfRow(Layer row) {
    Layer held() => _project.commitLayerById(row.id) ?? row;
    return (
      takes: (kind) => _rowCanTake(row, kind),
      effects: () => held().effects,
      append: (effects, description) =>
          _appendToRow(held(), effects, description: description),
      owner: row.id.value,
    );
  }

  _Chain? _chainOfTrack(TrackId id) {
    final track = _project.trackById(id);
    if (track == null) {
      return null;
    }
    return (
      takes: (kind) => canAddEffectToTrack(id, kind),
      effects: () => _project.trackById(id)?.effects ?? const [],
      append: (effects, description) =>
          _appendToTrack(id, effects, description: description),
      owner: id.value,
    );
  }

  /// Appends to each of [chains] what [made] makes for it, each effect
  /// under an id minted for its row — ONE undo step, by [description].
  ///
  /// A row whose chain an earlier one's write already reached — linked rows
  /// wear one chain's shape (`layerEffectsCommands`) — has it, and takes no
  /// second.
  void _appendToEach(
    List<_Chain> chains,
    List<LayerEffect> Function(_Chain chain, EffectId Function() mint) made, {
    required String description,
  }) {
    if (chains.isEmpty) {
      return;
    }
    final before = [for (final chain in chains) chain.effects()];
    _project.historyManager.runAsOneStep(description, () {
      for (final (index, chain) in chains.indexed) {
        if (!identical(chain.effects(), before[index])) {
          continue;
        }
        final effects = made(chain, () => mintEffectId(chain.owner));
        if (effects.isNotEmpty) {
          chain.append(effects, description);
        }
      }
    });
  }

  /// Whether an add of [kind] to [holder]'s chain lands anywhere
  /// ([_chainsOf]).
  bool canAddEffect(EffectChainHolder holder, EffectKind kind) =>
      _chainsOf(holder, (chain) => chain.takes(kind)).isNotEmpty;

  /// Appends a fresh effect of [kind] (every parameter at its default, so
  /// adding one changes nothing until a value moves) — of [plugin], for a
  /// plugin's ([EffectKind.plugin]) — to every chain an add lands on
  /// ([_chainsOf]), and shows it: the row's lanes twirled down and the
  /// effect's header open, in the same undo step ([_laneGroupShown], F-396).
  void addEffect(
    EffectChainHolder holder,
    EffectKind kind, {
    FxPluginDescription? plugin,
  }) => _appendToEach(
    _chainsOf(holder, (chain) => chain.takes(kind)),
    (_, mint) => [
      LayerEffect.defaults(id: mint(), kind: kind, plugin: plugin),
    ],
    description: 'Add ${LayerEffect.labelOf(kind, plugin)}',
  );

  /// Whether any of [effects] lands anywhere ([_chainsOf]) — each by the
  /// gate an add of its kind keeps.
  bool canAddEffectCopies(
    EffectChainHolder holder,
    List<LayerEffect> effects,
  ) => _chainsTakingAnyOf(holder, effects).isNotEmpty;

  List<_Chain> _chainsTakingAnyOf(
    EffectChainHolder holder,
    List<LayerEffect> effects,
  ) => _chainsOf(holder, (chain) => _takenOf(chain, effects).isNotEmpty);

  /// Those of [effects] [chain] takes — a folder with what it holds,
  /// so none of one that would come empty.
  List<LayerEffect> _takenOf(_Chain chain, List<LayerEffect> effects) {
    bool taken(LayerEffect effect) => chain.takes(effect.kind);
    return [
      for (final effect in effects)
        if (taken(effect))
          if (!effect.kind.groupsEffects ||
              effects.headedBy(effect.id).isEmpty ||
              effects.headedBy(effect.id).any(taken))
            effect,
    ];
  }

  /// 🗣️F-476-Q1 (유저 2026-10-27, 「b + 복제도」): a paste of effects is an
  /// ADD of them — each a chain it lands on ([_chainsOf]) takes, a copy
  /// under an id of its
  /// own, at the end of the chain, shown as an add shows it. One undo, by
  /// [description] — a paste's, or a preset's, which adds its bundle as a
  /// paste does (board audio-fx-second-effect-and-presets ②), in one folder
  /// of its name ([inFolderNamed], 🗣️the-fx-system-grows-with-its-users-Q3).
  void addEffectCopies(
    EffectChainHolder holder,
    List<LayerEffect> effects, {
    String description = 'Paste effects',
    String? inFolderNamed,
  }) {
    _appendToEach(
      _chainsTakingAnyOf(holder, effects),
      (chain, mint) {
        final copies = effectsCopied(_takenOf(chain, effects), mint: mint);
        return inFolderNamed == null || copies.isEmpty
            ? copies
            : effectsInOneFolder(copies, inFolderNamed, mint: mint);
      },
      description: description,
    );
  }

  /// Appends [effects] to the chain [layer] holds, and shows them
  /// ([showEffects]) — one undo.
  void _appendToRow(
    Layer layer,
    List<LayerEffect> effects, {
    required String description,
  }) {
    final history = _project.historyManager;
    _activeCut.onCutOfRowQuietly(
      layer.id,
      (cutId) => history.runAsOneStep(description, () {
        history.executeAsOneStep(
          description,
          _project.cutCommandCoordinator.layerEffectsCommands(
            cutId: cutId,
            layerId: layer.id,
            effects: effects.fold(layer.effects, effectsWithAdded),
            description: description,
          ),
        );
        showEffects(layer.id, effects);
      }),
    );
  }

  /// A fresh id for an effect on [owner]'s chain. Timestamped like the
  /// frame ids: the lane address embeds it, so two effects minted in the
  /// same session must never collide.
  EffectId mintEffectId(String owner) {
    _effectSequence += 1;
    return EffectId(
      'fx-$owner-${DateTime.now().microsecondsSinceEpoch}-$_effectSequence',
    );
  }

  int _effectSequence = 0;

  /// Shows [effects] on [row]: its lanes twirled down and each effect's
  /// header open, with the parts of its values under it (F-396) — each a
  /// step of the caller's ONE, so it runs inside it; one show reads what the
  /// one before it opened.
  void showEffects(LayerId row, Iterable<LayerEffect> effects) {
    for (final effect in effects) {
      for (final header in effectHeaderLaneIds(effect)) {
        final shown = _laneGroupShown(row, header);
        if (shown != null) {
          _project.historyManager.execute(shown);
        }
      }
    }
  }

  /// The row's FX state: its TRANSFORM switch ([Layer.transformEnabled]),
  /// an S row's 音声 switch ([SeSound.enabled]) and every effect's own
  /// switch, read as one answer for the layer-label
  /// button — AE's fx column, and a MASTER over the per-group switches
  /// (user, 2026-07-30: "통합토글버튼").
  ///
  /// [LayerFxState.mixed] is what makes it a master rather than a second
  /// independent bypass: some groups on, some off, and tapping resolves the
  /// whole row one way.
  LayerFxState layerFxState(LayerId layerId) {
    final layer = _project.rowWrittenById(layerId);
    if (layer == null) {
      return LayerFxState.on;
    }
    final switches = <bool>[
      if (layer.kind.hasTransformFxSwitch) layer.transformEnabled,
      if (layer.kind == LayerKind.se) layer.seSound.enabled,
      for (final effect in layer.effects) effect.enabled,
    ];
    if (switches.isEmpty) {
      return LayerFxState.on; // An adjustment row with no effects yet.
    }
    if (switches.every((enabled) => enabled)) {
      return LayerFxState.on;
    }
    if (switches.every((enabled) => !enabled)) {
      return LayerFxState.off;
    }
    return LayerFxState.mixed;
  }

  /// Whether ANY of the row's FX apply — the row-level facet question the
  /// timeline filter asks ("show me the rows that are doing something").
  bool isLayerFxEnabled(LayerId layerId) =>
      fxEnabledFromState(layerFxState(layerId));

  /// Whether the row's TRANSFORM applies. Every reader of a transform
  /// PROPERTY (pose, animated opacity, the position gizmo) asks this and
  /// not [isLayerFxEnabled]: since R8 split the switches per group, a row
  /// can have its transform bypassed while a colour effect still runs —
  /// the master's [LayerFxState.mixed] answer cannot decide the pose.
  bool isLayerTransformFxEnabled(LayerId layerId) =>
      _project.laneRowById(layerId)?.transformEnabled ?? true;

  /// The MASTER toggle: off unless the row is already fully off, in which
  /// case it turns everything back on. ONE undo step for the whole row.
  void toggleLayerFx(LayerId layerId) {
    final layer = _project.rowWrittenById(layerId);
    if (layer == null) {
      return;
    }
    final turnOn = layerFxState(layerId) == LayerFxState.off;
    _setLayerFxSwitches([layer], enabled: turnOn);
  }

  /// The TRANSFORM group header's own switch (R8).
  void toggleLayerTransformFx(LayerId layerId) {
    final layer = _project.laneRowById(layerId);
    if (layer == null) {
      return;
    }
    setLayerTransformFx(
      layerId,
      enabled: !layer.transformEnabled,
      description: layer.transformEnabled
          ? 'Bypass transform'
          : 'Apply transform',
    );
  }

  /// Sets [layerId]'s TRANSFORM switch — one undo step, and none at all
  /// when it already reads [enabled].
  void setLayerTransformFx(
    LayerId layerId, {
    required bool enabled,
    String description = 'Toggle transform FX',
  }) {
    // A V row's is its burn-in's (`TrackBurnIn`), whose lanes are what the
    // row's transform carries.
    if (trackIdOfTransformLaneCarrier(layerId) case final trackId?) {
      updateTrackBurnIn(
        trackId,
        (burnIn) => burnIn.copyWith(enabled: enabled),
        description: description,
      );
      return;
    }
    final layer = _project.rowWrittenById(layerId);
    final command = layer == null
        ? null
        : _transformSwitch(layer, enabled: enabled, description: description);
    if (command == null) {
      return;
    }
    _project.historyManager.execute(command);
    // Not a structural cut edit — see [_setLayerFxSwitches].
    _changes.notifyChanged();
  }

  /// The command that sets [layer]'s transform switch, or null when the
  /// row has none or it already reads [enabled].
  UpdateLayerTransformEnabledCommand? _transformSwitch(
    Layer layer, {
    required bool enabled,
    String description = 'Toggle transform FX',
  }) => layer.kind.hasTransformFxSwitch && layer.transformEnabled != enabled
      ? UpdateLayerTransformEnabledCommand(
          repository: _project.repository,
          layerId: layer.id,
          transformEnabled: enabled,
          description: description,
        )
      : null;

  /// The 音声 group's switch of an S row ([SeSound.enabled]) set to
  /// [enabled] — null where the row has none or it reads so already.
  UpdateLayerSeSoundCommand? _soundSwitch(
    Layer layer, {
    required bool enabled,
  }) => layer.kind == LayerKind.se && layer.seSound.enabled != enabled
      ? UpdateLayerSeSoundCommand(
          repository: _project.repository,
          layerId: layer.id,
          seSound: layer.seSound.copyWith(enabled: enabled),
          description: enabled ? 'Apply sound FX' : 'Bypass sound FX',
        )
      : null;

  /// Writes every FX switch of [targets] to [enabled] as ONE undo step.
  void _setLayerFxSwitches(List<Layer> targets, {required bool enabled}) {
    final commands = <Command>[];
    for (final layer in targets) {
      // The camera row is IN: it carries no effects, but its own switch —
      // the one that bypasses the cut camera's work — is this flag.
      final transform = _transformSwitch(layer, enabled: enabled);
      if (transform != null) {
        commands.add(transform);
      }
      final sound = _soundSwitch(layer, enabled: enabled);
      if (sound != null) {
        commands.add(sound);
      }
      if (layer.effects.isEmpty) {
        continue;
      }
      // Through the COORDINATOR, not a hand-built command: it owns the
      // 겸용컷 effect mirror, and a master that built its own would write
      // one cut of a link group and leave its twin permanently `mixed`.
      // A track-owned SE row lives in no cut: its chain is addressed from
      // the cut the user stands in, as every other FX edit of it is
      // ([updateLayerEffects]).
      final cutId = _activeCut.cutOfRow(layer.id);
      if (cutId == null) {
        continue;
      }
      commands.addAll(
        _project.cutCommandCoordinator.layerEffectsCommands(
          cutId: cutId,
          layerId: layer.id,
          effects: [
            for (final effect in layer.effects)
              effect.copyWith(enabled: enabled),
          ],
          description: enabled ? 'Apply layer FX' : 'Bypass layer FX',
        ),
      );
    }
    if (commands.isEmpty) {
      return;
    }
    _project.historyManager.executeAsOneStep(
      enabled ? 'Apply layer FX' : 'Bypass layer FX',
      commands,
    );
    // A bare notify, like every sibling row write (opacity, blend, the
    // transform track, the effect chain): a switch flip is not a structural
    // cut edit, and refreshing as one threw away the frame-range selection
    // the user keeps while A/B-ing the switch.
    _changes.notifyChanged();
  }

  /// Whether the cut's fx (the V track's Transform group — the pose AND
  /// the fade, "opacity joins the transform system") apply at DISPLAY
  /// time. R9 #21: the owning TRACK's persisted master is folded in HERE
  /// rather than at each reader — the playback canvas, the multitrack
  /// stack and the editing preview all ask this one question, so the
  /// track switch reaches all three by arriving at the choke point
  /// instead of being threaded to them.
  ///
  /// R10 R3: the per-CUT bypass that used to sit in front of this line is
  /// gone. It was reachable only through a context menu, it never left the
  /// session, and while editing shows one cut at a time it said exactly
  /// what the track switch already says.
  bool isCutFxEnabled(CutId cutId) =>
      _project.trackOwningCut(cutId)?.fxEnabled ?? true;

  /// The V row's fx switch: OFF while the track's flag is down, ON
  /// otherwise. It stays a [LayerFxState] because the button it drives is
  /// the shared one.
  ///
  /// Still never MIXED, now that the row carries an effect chain as well:
  /// unlike a layer's, this master is STORED state rather than a reading of
  /// the switches beneath it, so it reports what it is. A bypassed effect
  /// says so on its own lane header, where the eye already looks.
  LayerFxState trackFxState(TrackId trackId) {
    final track = _project.trackById(trackId);
    if (track == null) {
      return LayerFxState.on;
    }
    return track.fxEnabled ? LayerFxState.on : LayerFxState.off;
  }

  /// Replaces [trackId]'s effect chain; one undo step.
  void updateTrackEffects(
    TrackId trackId,
    List<LayerEffect> effects, {
    String description = 'Edit track effects',
  }) {
    _project.cutCommandCoordinator.updateTrackFx(
      trackId,
      (now) => (
        effects: effects,
        burnIn: now.burnIn,
        fxEnabled: now.fxEnabled,
      ),
      description: description,
    );
    _changes.refreshAfterCutCommand();
    _changes.notifyChanged();
  }

  /// [edit] of [trackId]'s burn-in ([TrackBurnIn]) as it stands now; one
  /// undo step, and none where it changes nothing.
  void updateTrackBurnIn(
    TrackId trackId,
    TrackBurnIn Function(TrackBurnIn burnIn) edit, {
    required String description,
  }) {
    if (_project.trackById(trackId) == null) {
      return;
    }
    _project.cutCommandCoordinator.updateTrackFx(
      trackId,
      (now) => (
        effects: now.effects,
        burnIn: edit(now.burnIn),
        fxEnabled: now.fxEnabled,
      ),
      description: description,
    );
    _changes.notifyChanged();
  }

  /// Whether [trackId]'s V row can take an effect of [kind]: a track that
  /// is there, and not a kind that draws a cel number
  /// ([EffectKind.drawsItsOwnPicture]), by the law the row gate keeps
  /// ([canAddEffectToActiveLayer]): the V row has no drawing whose number
  /// the letters would print — and a picture's alone: it plays no sound
  /// ([EffectKind.isTakenByARow]).
  bool canAddEffectToTrack(TrackId trackId, EffectKind kind) =>
      _project.trackById(trackId) != null &&
      kind.isTakenByARow(playsSound: false) &&
      !kind.drawsItsOwnPicture;

  /// [addEffect] where [trackId]'s V row holds the chain.
  void addEffectToTrack(
    TrackId trackId,
    EffectKind kind, {
    FxPluginDescription? plugin,
  }) => addEffect(TrackChain(trackId), kind, plugin: plugin);

  /// Appends [effects] to [trackId]'s chain, as [_appendToRow] does to a
  /// row's — shown on the row's lane carrier
  /// ([trackTransformLaneCarrierId]).
  void _appendToTrack(
    TrackId trackId,
    List<LayerEffect> effects, {
    required String description,
  }) {
    final track = _project.trackById(trackId);
    if (track == null) {
      return;
    }
    final history = _project.historyManager;
    history.runAsOneStep(description, () {
      history.execute(
        UpdateTrackFxCommand(
          repository: _project.repository,
          trackId: trackId,
          fx: (
            effects: effects.fold(track.effects, effectsWithAdded),
            burnIn: track.burnIn,
            fxEnabled: track.fxEnabled,
          ),
          description: description,
        ),
      );
      showEffects(trackTransformLaneCarrierId(trackId), effects);
    });
    _changes.refreshAfterCutCommand();
    _changes.notifyChanged();
  }

  /// The V row's fx toggle, one undoable write.
  void toggleTrackFx(TrackId trackId) {
    final track = _project.trackById(trackId);
    if (track == null) {
      return;
    }
    final turnOn = !track.fxEnabled;
    _project.cutCommandCoordinator.updateTrackFx(
      trackId,
      (now) => (
        effects: now.effects,
        burnIn: now.burnIn,
        fxEnabled: turnOn,
      ),
      description: turnOn ? 'Apply track FX' : 'Bypass track FX',
    );
    _changes.refreshAfterCutCommand();
    _changes.notifyChanged();
  }

  /// The effect chain a lane/fx-header address names: a real layer's — the
  /// row a write of it addresses ([RowWrittenById.rowWrittenById]) — or the
  /// V TRACK's through the carrier id (R4b). Null when neither exists.
  ///
  /// 🗣️I-89 ①ⓓ: the conte rail re-orders an S row's chain on every track
  /// (유저 2026-10-13 「같은 법으로」). ↩️It asked the active cut's rows
  /// alone, so another track's S row found no chain and its drag did
  /// nothing — the fx switch's own trap, measured 09-25.
  List<LayerEffect>? effectChainOf(LayerId layerId) {
    return _project.laneRowById(layerId)?.effects;
  }

  /// Bypasses or restores EVERY layer's fx — the legend's bulk flyout,
  /// through the same persisted switches the per-row master writes, as ONE
  /// undo step (R8).
  void setAllLayersFxBypassed(bool bypassed) {
    _setLayerFxSwitches(_project.layers, enabled: !bypassed);
  }
}

/// One row's effect chain, as an add asks it and writes it.
typedef _Chain = ({
  /// Whether it can hold an effect of a kind.
  bool Function(EffectKind kind) takes,

  /// What it holds now.
  List<LayerEffect> Function() effects,
  void Function(List<LayerEffect> effects, String description) append,

  /// What its effects' ids are minted off.
  String owner,
});

/// The row stood on, whose chain an add of effects lands on where no
/// selected row takes it — the fx menu's, and a paste of effects, which is
/// an add of them (F-476-Q1).
sealed class EffectChainHolder {
  const EffectChainHolder();
}

/// The cut's ACTIVE row ([EffectsAndFx.addEffectToActiveLayer]).
final class ActiveRowChain extends EffectChainHolder {
  const ActiveRowChain();
}

/// [trackId]'s V row ([EffectsAndFx.addEffectToTrack]).
///
/// 🗣️layer-menu-strings-outlive-their-entries-Q1 (유저 2026-10-30, 「공용
/// Fx 가 V행도 받는다」): B7 took the V row's own fx pill away as the same
/// button as the shared Fx (08-17), and the shared one only added to the
/// active row — so nothing reached the V row's chain.
final class TrackChain extends EffectChainHolder {
  const TrackChain(this.trackId);

  final TrackId trackId;
}
