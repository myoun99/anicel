import 'package:collection/collection.dart' show IterableExtension;
import 'package:flutter/foundation.dart';

import '../../models/cel_layers.dart';
import '../../models/cel_layers_edited.dart';
import '../../models/cel_pictures.dart'
    show cutWithLayersHung, rowWithLayersHung;
import '../../models/cut.dart';
import '../../models/cut_id.dart';
import '../../models/frame.dart';
import '../../models/frame_id.dart';
import '../../models/layer.dart';
import '../../models/layer_id.dart';
import '../../models/project.dart';
import '../../services/canvas_read_source.dart';
import '../../services/cel_layers_laid.dart' show celLayersShown;
import '../../services/command.dart';
import '../../services/commands/update_layer_timeline_command.dart';
import '../../services/cut_frame_composite_plan.dart' show exposedCelIdAt;
import '../../services/project_lookup.dart'
    show CelOnRow, celOnEachRowSharing, celOnRow;
import '../../services/project_repository.dart';

/// Which of its layers the hand stands on in each cel: the one it last
/// picked there — what a stroke draws into, a pixel verb with no range takes
/// and a tool that reads the current layer reads.
///
/// 🗣️유저 2026-12-29 (card a-cel-holds-layers-of-its-own): 「다른셀로가는건
/// 클튜기준으로 하고싶은데. 클튜가 마지막에 선택했던 레이어려나?」 — so each
/// cel has its own answer, by the cel ([celOnRow]): the rows and cuts that
/// share it stand on the one layer. The run's alone: no file says it.
///
/// 🔬In a cel come to for the first time it is the one named as the layer
/// stood on just before, and the topmost where none is — Clip Studio Paint
/// EX's own (검증/메인PC 2026-12-30: by its name and not its place, told
/// apart in a cel with the middle one deleted).
final class StandingCelLayers {
  StandingCelLayers({
    required Project Function() project,
    required CutId? Function() standing,
  }) : _project = project,
       _standing = standing;

  final Project Function() _project;
  final CutId? Function() _standing;

  /// The number picked in each cel, under every row that shares it
  /// ([celOnEachRowSharing]) and read under its home's ([celOnRow]): a row
  /// whose link is cut stands where the cel it shared did, and from then on
  /// by itself. ↩️It was kept by the cel's id alone, which the two keep
  /// (F-759, 검증 2027-01-01): a layer pressed in the one row moved the
  /// other's next stroke to another of its layers.
  final Map<CelOnRow, int> _picked = {};

  int? _pickedIn(LayerId row, FrameId cel) =>
      _picked[celOnRow(_project(), row, cel, standing: _standing())];

  /// Keeps [number] as the one picked in [row]'s cel [cel], or none where it
  /// is null.
  void _keep(LayerId row, FrameId cel, int? number) {
    for (final at in celOnEachRowSharing(
      _project(),
      row,
      cel,
      standing: _standing(),
    )) {
      if (number == null) {
        _picked.remove(at);
      } else {
        _picked[at] = number;
      }
    }
  }

  /// The name of the layer the hand stood on last, in whichever cel.
  Object? _lastName;

  /// How many times the answer here moved with no cel written: another
  /// layer picked in a cel, or another name to go by in one not come to yet.
  ///
  /// 🚨What draws into cels the hand has not come to hears it by itself — the
  /// conte, whose pen does: a seek is no news of the session's. The canvas
  /// draws in the one stood on, and hears the answer there
  /// (`EditorCanvasArea.shownBy`). Heard by neither, a layer pressed lit in
  /// the layer panel while the canvas drew on into the one before (검증/서피스
  /// 2026-12-31).
  ValueListenable<int> get turns => _turns;
  final ValueNotifier<int> _turns = ValueNotifier(0);

  /// The hand picks the layer [number] of [row]'s cel [cel]. ⚠️Nobody is
  /// told: a hand that only stands goes through `CelLayerVerbs.standOn`, and
  /// one that writes the cel stands by its step ([hangingStepOf]).
  void pick(LayerId row, FrameId cel, int number) =>
      _stand(row, {cel: number});

  /// THE ONE STEP THAT GIVES CELS THAT STAY OTHER LAYERS: [row]'s with those
  /// [hung] gives each — null where every one holds them already. ⛔No other
  /// writes them (`which_picture_of_a_cel_has_one_answer_test`): an undo of
  /// one that does leaves the hand on another layer than it drew on, and the
  /// next stroke goes there.
  ///
  /// [handedOn] says the layer the hand is left on in a cel — null where
  /// every layer of it is another now, and it is come to as for the first
  /// time. In the others it stays.
  ///
  /// 🔬An undo of the change stands the hand where it stood right before it,
  /// and a redo where it was left right after — wherever it was put in
  /// between: Clip Studio Paint EX's own (검증/메인PC 2027-01-01: from 1 a
  /// new layer, 2 pressed, undone: on 1).
  Command? hangingStepOf(
    ProjectRepository repository,
    Layer row,
    Map<FrameId, CelLayers> hung, {
    Map<FrameId, int?> handedOn = const {},
  }) {
    final after = rowWithLayersHung(row, hung);
    if (identical(after, row)) {
      return null;
    }
    return oneStepOf('Hang layers in cels', [
      _StandsInCels(this, row.id, [
        for (final MapEntry(key: cel, value: layers) in hung.entries)
          if (row.frameById(cel)?.layers != layers) cel,
      ], handedOn: handedOn),
      UpdateLayerTimelineCommand(
        repository: repository,
        before: row,
        after: after,
      ),
    ]);
  }

  void _stand(LayerId row, Map<FrameId, int?> on) {
    var turned = false;
    for (final MapEntry(key: cel, value: number) in on.entries) {
      turned = turned || _pickedIn(row, cel) != number;
      _keep(row, cel, number);
    }
    if (turned) {
      _turns.value += 1;
    }
  }

  bool _passing = false;

  /// The hand goes [over] cels to the one it is on its way to, and comes to
  /// none of them ([comeTo]): a cut gone into opens on its first frame, and
  /// a row stood on at a frame of its own is stood on where the playhead was
  /// first — the cel there would have said what the one after is stood on
  /// in. What [over] answers.
  T passing<T>(T Function() over) {
    final within = _passing;
    _passing = true;
    try {
      return over();
    } finally {
      _passing = within;
    }
  }

  void dispose() => _turns.dispose();

  /// The hand has come to [row]'s [cel], or stands on in it: its layer stood
  /// on is its own from now, wherever the hand goes after.
  void comeTo(LayerId row, Frame cel) {
    if (_passing) {
      return;
    }
    final number = numberIn(row, cel);
    // What it answered already: no turn.
    _keep(row, cel.id, number);
    final name = _nameOf(
      cel.layers.layers.firstWhereOrNull((layer) => layer.number == number),
    );
    if (_lastName != name) {
      _lastName = name;
      _turns.value += 1;
    }
  }

  /// The number of the layer stood on in [row]'s [cel].
  int numberIn(LayerId row, Frame cel) {
    final layers = cel.layers.layers;
    final picked = _pickedIn(row, cel.id);
    final stood =
        layers.firstWhereOrNull((layer) => layer.number == picked) ??
        layers.firstWhereOrNull((layer) => _nameOf(layer) == _lastName) ??
        layers.lastOrNull;
    return stood?.number ?? CelLayer.first.number;
  }

  /// What [layer] is called: its name, or the number it is read by where a
  /// hand gave it none.
  static Object? _nameOf(CelLayer? layer) => layer?.name ?? layer?.number;

  /// The picture stood on in [row]'s [cel].
  PictureId pictureIn(LayerId row, Frame cel) =>
      PictureId.at(cel.id, numberIn(row, cel));

  /// Whether the layer stood on in [row]'s [cel] shows: its own eye is open, and
  /// the cel's ([celLayersShown]). Where there is no cel none is shut.
  bool showsIn(LayerId row, Frame? cel) =>
      cel == null || celLayersShown(cel.layers).contains(numberIn(row, cel));

  /// [cut] as a tool that reads [source] reads it at [frameIndex]: itself,
  /// or where it reads the current layer alone, with the cel [row] shows
  /// there holding only the layer stood on — as Clip Studio's current layer
  /// is one of a cel's folder, and not the folder.
  Cut readBy(
    CanvasReadSource source,
    Cut cut, {
    required LayerId? row,
    required int frameIndex,
  }) {
    if (source != CanvasReadSource.layer || row == null) {
      return cut;
    }
    final shown = exposedCelIdAt(
      cut: cut,
      layerId: row,
      frameIndex: frameIndex,
    );
    final cel = shown == null
        ? null
        : cut.layers.byId(row)?.frameById(shown);
    if (cel == null || cel.layers.isPlain) {
      return cut;
    }
    return cutWithLayersHung(cut, row, {cel.id: _alone(row, cel)});
  }

  /// [row]'s [cel]'s layers with none but the one stood on, out of its folders and
  /// clipping to nothing: a tool that reads one layer reads it as drawn, as
  /// it reads a clipping row ([layersReadBy]).
  CelLayers _alone(LayerId row, Frame cel) {
    final number = numberIn(row, cel);
    return CelLayers(
      nodes: [
        for (final layer in cel.layers.layers)
          if (layer.number == number)
            CelLayer(
              number: number,
              name: layer.name,
              laying: layer.laying.withClip(clips: false),
            ),
      ],
      laying: cel.layers.laying,
    );
  }
}

/// Where the hand stands in cels of a row a step changes the layers of
/// ([StandingCelLayers.hangingStepOf]).
class _StandsInCels implements Command {
  _StandsInCels(
    this._standing,
    this.row,
    this.cels, {
    required this.handedOn,
  });

  final StandingCelLayers _standing;
  final LayerId row;
  final List<FrameId> cels;
  final Map<FrameId, int?> handedOn;

  /// As the step first ran: what a redo comes back over is not where the
  /// hand was put after the undo.
  late final Map<FrameId, int?> _before = {
    for (final cel in cels) cel: _standing._pickedIn(row, cel),
  };

  @override
  String get description => 'Stand on an inner layer';

  @override
  void execute() => _standing._stand(row, {
    for (final MapEntry(key: cel, value: stood) in _before.entries)
      cel: handedOn.containsKey(cel) ? handedOn[cel] : stood,
  });

  @override
  void undo() => _standing._stand(row, _before);
}
