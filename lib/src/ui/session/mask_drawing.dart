import 'package:flutter/foundation.dart';

import '../../models/layer_effect.dart';
import '../../models/layer_id.dart';
import '../../models/mask_outline.dart';
import '../../models/timeline_row_address.dart';
import '../../services/mask_cut.dart' show MaskOutline;
import '../timeline/effect_lane_editing.dart' show maskKeyedAt;
import 'lane_verbs.dart';

/// Which mask the canvas waits for a shape of: its row, and the mask among
/// that row's effects.
typedef MaskBeingDrawn = ({LayerId row, EffectId mask});

/// A MASK'S SHAPE DRAWN ON THE CANVAS (fx-masks-and-mattes) — from the press
/// of its 「作成」 till a shape is drawn, the canvas takes the next one for
/// it, whatever tool is in hand.
///
/// 🗣️유저 2026-12-17: 「작성버튼 누르면 해당 타입대로 마스크 작성」 · 「왜
/// 작성버튼으로 작성하게 하냐면, 새 도구를 만들고싶지 않아서」.
///
/// It belongs to the row it was pressed on: standing on another lets go of
/// it, as the button pressed again does — and as a tool put down does, the
/// law of an outline half traced (the panel's `_followStructure`).
final class MaskDrawing extends ChangeNotifier {
  MaskDrawing({
    required LaneVerbs laneVerbs,
    required ValueListenable<TimelineRowAddress?> standing,
  }) : _laneVerbs = laneVerbs,
       _standing = standing;

  final LaneVerbs _laneVerbs;
  final ValueListenable<TimelineRowAddress?> _standing;

  MaskBeingDrawn? get now => _now;
  MaskBeingDrawn? _now;

  bool isOn(LayerId row, EffectId mask) => _now == (row: row, mask: mask);

  /// The canvas waits for the shape of [mask] of [row] — the row stood on.
  void waitFor(LayerId row, EffectId mask) {
    if (_now == null) {
      _standing.addListener(_onStanding);
    }
    _now = (row: row, mask: mask);
    notifyListeners();
  }

  /// The canvas waits for no shape any more.
  void letGo() {
    if (_now == null) {
      return;
    }
    _standing.removeListener(_onStanding);
    _now = null;
    notifyListeners();
  }

  void _onStanding() {
    if (_standing.value?.owningLayerId != _now?.row) {
      letGo();
    }
  }

  /// What the mask waited for is drawn as: the word its Shape menu holds at
  /// the playhead — read as it is asked, so a word picked while the canvas
  /// waits is the shape it waits for. Null while none is waited for, and
  /// for a mask gone from its row since.
  MaskShape? get shape {
    final now = _now;
    final mask = now == null
        ? null
        : _laneVerbs.effectAtPlayhead(now.row, now.mask);
    return mask == null
        ? null
        : maskShapeAt(mask.effect, mask.frame.toDouble());
  }

  /// [outline], drawn for the mask waited for: the mask cuts by it, keyed at
  /// the playhead, one undo — and the canvas is the tool's again. A drag of
  /// no area (null) draws nothing, and the canvas waits on.
  void drawn(MaskOutline? outline, {required String description}) {
    final now = _now;
    if (now == null || outline == null) {
      return;
    }
    letGo();
    _laneVerbs.editEffectAtPlayhead(
      now.row,
      now.mask,
      (mask, frame) => maskKeyedAt(
        mask,
        frame,
        center: outline.center,
        width: outline.width,
        height: outline.height,
        rotation: outline.rotation,
        drawn: outline.drawn,
      ),
      description: description,
    );
  }

  @override
  void dispose() {
    _standing.removeListener(_onStanding);
    super.dispose();
  }
}
