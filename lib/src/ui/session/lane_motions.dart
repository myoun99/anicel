import 'dart:math' as math;

import 'package:flutter/foundation.dart' show Listenable, ValueNotifier;

import '../../core/expression.dart';
import '../../models/cut.dart';
import '../../models/layer.dart';
import '../../models/layer_id.dart';
import '../../models/layer_kind.dart';
import '../../models/property_track.dart';
import '../../models/rows_by_expressions.dart';
import '../../models/track.dart';
import '../../models/track_transform_lane_carrier.dart';
import '../../models/value_motion.dart';
import '../timeline/effect_lane_policy.dart' show parseEffectLaneId;
import '../text/app_strings.dart' show AppText;
import '../timeline/property_lane_model.dart'
    show LaneSaid, PropertyLaneRow, laneGroupKey;
import 'active_cut_edits.dart';
import 'lane_homes.dart';
import 'lane_verbs.dart';
import 'session_roles.dart';

/// A row another may follow: what its expression calls it, and what the
/// list of them does.
typedef FollowableRow = ({String name, String label});

/// The rows of one layer another may follow, under the layer's name.
typedef FollowableRows = ({String of, List<FollowableRow> rows});

/// A row, the rows an expression of it may ask for, and what those ask for.
typedef _Among = ({Layer layer, List<Layer> layers, RowsAsked asked});

/// What was typed for a row and is wrong, over what it goes by meanwhile.
typedef _Draft = ({String text, ValueExpression? over});

/// HOW A ROW'S VALUE GOES ON BY ITSELF, as the letter after its last key
/// picks it (`ValueMotion`): what it goes by written, and the rows there
/// are to follow.
class LaneMotions {
  LaneMotions({
    required ProjectAccess project,
    required ActiveCutEdits activeCut,
    required LaneVerbs lanes,
  }) : _project = project,
       _activeCut = activeCut,
       _lanes = lanes;

  void dispose() => _drafts.dispose();

  final ValueNotifier<Map<(LayerId, String), _Draft>> _drafts = ValueNotifier(
    const {},
  );

  /// Told when what was typed for a row is kept, or let go.
  Listenable get drafts => _drafts;

  final ProjectAccess _project;
  final ActiveCutEdits _activeCut;
  final LaneVerbs _lanes;

  /// Has the value of lane [laneId] of [layerId] go by what [text] says —
  /// by its keys alone for null — one undo.
  ///
  /// What it was thrown by stays: the same wiggle, its numbers changed or
  /// written over, moves as it did. ⛔A row given its first is given a throw
  /// of its own here, and not at zero: rows alike are told apart by where
  /// they stand, so moving one over another would trade their motions.
  void goBy(
    LayerId layerId,
    String laneId,
    String? text, {
    required String description,
  }) {
    final layer = _lanes.laneVerbLayerFor(layerId);
    if (layer == null) {
      return;
    }
    final subject = _lanes.laneEditSubjectOf(layer);
    final edit = rowLaneHomesEdited(
      subject,
      rowLaneHomes(subject.keys, [laneId]),
      <T>(home) => home.edited(<U>(lane) {
        final next = lane.withExpression(_saying(lane.expression, text));
        return next == lane ? null : next;
      }),
    );
    if (!edit.isEmpty) {
      subject.commit(edit, description);
    }
  }

  static ValueExpression? _saying(ValueExpression? was, String? text) =>
      text == null
      ? null
      : was?.saying(text) ??
            ValueExpression(text, seed: 1 + math.Random().nextInt(1 << 30));

  ValueExpression? _goesBy(LayerId layerId, String laneId) {
    final layer = _lanes.laneVerbLayerFor(layerId);
    return layer == null
        ? null
        : rowLaneExpression(
            _lanes.laneEditSubjectOf(layer).keys,
            laneId,
          );
  }

  /// The words lane [laneId] of [layerId] goes by, the rows it follows by
  /// the names they show — `value` where its keys alone say.
  String wordsOf(LayerId layerId, String laneId) {
    final goesBy = _goesBy(layerId, laneId);
    final said = goesBy?.expression;
    return said == null || said.follows.isEmpty
        ? goesBy?.text ?? ValueMotion.hold.text!
        : said.textFollowing(
            (row) => labelOf(layerId, row) ?? row,
          );
  }

  /// What the row of lane [laneId]'s text shows: the words last typed while
  /// they are wrong, or [wordsOf] it — and why they are.
  LaneSaid said(LayerId layerId, String laneId) {
    final draft = _drafts.value[(layerId, laneId)];
    final text = draft != null && draft.over == _goesBy(layerId, laneId)
        ? draft.text
        : wordsOf(layerId, laneId);
    return (text: text, fault: _read(layerId, laneId, text).fault);
  }

  /// Has lane [laneId] of [layerId] go by [typed], a row it follows called
  /// by the name it shows — and answers whether it can. Where it cannot, it
  /// goes on by what it went by, and [typed] is kept for its text's row.
  ///
  /// 🗣️유저 2026-12-29 「A 전부.」, of the mock: 「고칠 때까지는 마지막으로
  /// 맞던 식이 계속 움직이고, 적던 글은 지워지지 않습니다」.
  bool write(
    LayerId layerId,
    String laneId,
    String typed, {
    required String description,
  }) {
    final (:text, :fault) = _read(layerId, laneId, typed);
    _keep((layerId, laneId), fault == null
        ? null
        : (text: typed, over: _goesBy(layerId, laneId)));
    if (fault != null) {
      return false;
    }
    goBy(
      layerId,
      laneId,
      ValueMotion.of(ValueExpression(text)) == ValueMotion.hold ? null : text,
      description: description,
    );
    return true;
  }

  void _keep((LayerId, String) lane, _Draft? draft) {
    if (_drafts.value[lane] != draft) {
      _drafts.value = {
        for (final MapEntry(:key, :value) in _drafts.value.entries)
          if (key != lane) key: value,
        lane: ?draft,
      };
    }
  }

  /// [typed] as it is written — each row it follows by its own name — or
  /// what is wrong with it.
  ({String text, String? fault}) _read(
    LayerId layerId,
    String laneId,
    String typed,
  ) {
    final (:expression, :fault) = Expression.tryRead(typed);
    final among = _among(layerId);
    if (expression == null || expression.follows.isEmpty || among == null) {
      return (
        text: typed.trim(),
        fault: fault == null ? null : _wordsOfFault(fault),
      );
    }
    final labels = _labelsAmong(among);
    final names = {
      for (final MapEntry(:key, :value) in labels.entries) value: key,
    };
    final own = _ownerOf(among.layer);
    String whole(String name) => name.contains('/') ? name : '$own/$name';
    for (final row in expression.follows) {
      final name = whole(names[row] ?? row);
      if (!among.asked.holds(name)) {
        return (text: typed, fault: AppText.strings.tlFaultUnknownRow(row));
      }
      final way = among.asked.wayBetween(name, '$own/$laneId');
      if (way != null) {
        return (
          text: typed,
          fault: AppText.strings.tlFaultCircle(
            ['$own/$laneId', ...way]
                .map((each) => labels[_short(each, own)] ?? each)
                .join(' → '),
          ),
        );
      }
    }
    return (
      text: expression.textFollowing((row) => names[row] ?? row).trim(),
      fault: null,
    );
  }

  static String _wordsOfFault(ExpressionFault fault) {
    final strings = AppText.strings;
    final said = fault.said;
    return switch (fault.kind) {
      ExpressionFaultKind.empty => strings.tlFaultEmpty,
      ExpressionFaultKind.tooLong => strings.tlFaultTooLong,
      ExpressionFaultKind.tooDeep => strings.tlFaultTooDeep,
      ExpressionFaultKind.outOfPlace => strings.tlFaultOutOfPlace(said),
      ExpressionFaultKind.notClosed when said.isEmpty =>
        strings.tlFaultEndsShort,
      ExpressionFaultKind.notClosed => strings.tlFaultNotClosed(said),
      ExpressionFaultKind.unknownName ||
      ExpressionFaultKind.unknownLoop => strings.tlFaultUnknownName(said),
      ExpressionFaultKind.nameTaken => strings.tlFaultNameTaken(said),
      ExpressionFaultKind.wrongCount => strings.tlFaultWrongCount(said),
    };
  }

  /// The rows lane [laneId] of [layerId] may follow, layer by layer — every
  /// row of numbers it shares its frames with, but those that go by it
  /// already.
  ///
  /// 🗣️유저 2026-12-29 「A 전부.」, of the mock: 「서로 물리게 되는 줄은
  /// 따라가기에 나오지 않습니다」.
  List<FollowableRows> followable(LayerId layerId, String laneId) {
    final among = _among(layerId);
    if (among == null) {
      return const [];
    }
    final own = _ownerOf(among.layer);
    final name = '$own/$laneId';
    return [
      for (final layer in among.layers)
        if (_ownerOf(layer) case final owner)
          (
            of: layer.name,
            rows: [
              for (final (:laneId, :label) in _numbersOf(layer))
                if ('$owner/$laneId' case final other
                    when among.asked.holds(other) &&
                        !among.asked.reaches(other, name))
                  (name: owner == own ? laneId : other, label: label),
            ],
          ),
    ].where((each) => each.rows.isNotEmpty).toList();
  }

  /// What the row an expression of a lane of [layerId] calls [name] shows
  /// itself as — null where it is gone.
  String? labelOf(LayerId layerId, String name) {
    final among = _among(layerId);
    return among == null
        ? null
        : _labelsAmong(among)[_short(name, _ownerOf(among.layer))];
  }

  /// The rows [among] by the name an expression there calls each, with the
  /// name each shows itself as: its own, under its layer's where that is
  /// another — the second of two alike saying so, for a name typed is one
  /// row's.
  Map<String, String> _labelsAmong(_Among among) {
    final own = _ownerOf(among.layer);
    final met = <String, int>{};
    return {
      for (final layer in among.layers)
        if (_ownerOf(layer) case final owner)
          for (final (:laneId, :label) in _numbersOf(layer))
            // No quote in one: an expression writes it between two.
            if ((owner == own ? label : '${layer.name} · $label').replaceAll(
                  '"',
                  "'",
                )
                case final said)
              _short('$owner/$laneId', own):
                  switch (met[said] = (met[said] ?? 0) + 1) {
                    1 => said,
                    final again => '$said ($again)',
                  },
    };
  }

  /// The whole [name] as an expression on a row of [own] writes it.
  static String _short(String name, String own) =>
      name.startsWith('$own/') ? name.substring(own.length + 1) : name;

  /// The rows [layerId]'s stand among: its cut's, or its track's own.
  _Among? _among(
    LayerId layerId,
  ) {
    final layer = _lanes.laneVerbLayerFor(layerId);
    if (layer == null) {
      return null;
    }
    if (_trackHolding(layerId) case final track?) {
      return (
        layer: layer,
        layers: [
          for (final id in [
            trackTransformLaneCarrierId(track.id),
            for (final row in track.seLayers) row.id,
          ])
            ?_lanes.laneVerbLayerFor(id),
        ],
        asked: RowsAsked.onTrack(track),
      );
    }
    final cut = _cutHolding(layerId);
    return cut == null
        ? null
        : (layer: layer, layers: cut.layers, asked: RowsAsked.inCut(cut));
  }

  Track? _trackHolding(LayerId layerId) {
    final carried = trackIdOfTransformLaneCarrier(layerId);
    return _project.repository
        .requireProject()
        .tracks
        .where(
          (track) =>
              track.id == carried ||
              track.seLayers.any((row) => row.id == layerId),
        )
        .firstOrNull;
  }

  Cut? _cutHolding(LayerId layerId) {
    final cutId = _activeCut.cutOfRow(layerId);
    return cutId == null ? null : _project.cutById(cutId);
  }

  /// What the rows of [layer] go by among the others.
  static String _ownerOf(Layer layer) => layer.kind == LayerKind.camera
      ? cameraRowsName
      : trackIdOfTransformLaneCarrier(layer.id) == null
      ? layer.id.value
      : trackRowsName;

  /// [layer]'s rows of numbers, every group of it open — an effect's under
  /// the effect's name.
  Iterable<({String laneId, String label})> _numbersOf(Layer layer) sync* {
    String? effect;
    for (final lane in _everyLaneOf(layer)) {
      if (lane.isGroupHeader) {
        effect = lane.headsAPart
            ? effect
            : parseEffectLaneId(lane.laneId) == null
            ? null
            : lane.label;
      } else if (lane.motion != null) {
        yield (
          laneId: lane.laneId,
          label: effect == null ? lane.label : '$effect · ${lane.label}',
        );
      }
    }
  }

  List<PropertyLaneRow> _everyLaneOf(Layer layer) {
    var open = <String>{};
    while (true) {
      final lanes = _lanes.lanesOf(layer, open);
      final headed = {
        for (final lane in lanes)
          if (lane.isGroupHeader) laneGroupKey(layer.id, lane.laneId),
      };
      if (open.containsAll(headed)) {
        return lanes;
      }
      open = {...open, ...headed};
    }
  }
}
