import 'dart:math' as math;
import 'dart:ui' show Offset, Rect;

import 'package:flutter/gestures.dart' show PointerDeviceKind, PointerDownEvent;
import 'package:flutter/services.dart' show TextSelection;

import '../../../models/canvas_point.dart';
import '../../../models/cel_text.dart';
import '../../../services/cel_text_box_edits.dart';
import '../../../services/input/pen_sidecars.dart';
import '../../../services/transform_box_law.dart';
import '../../text/cel_text_layout.dart';
import '../../shortcuts/tool_modifier.dart';
import '../../shortcuts/tool_modifier_held.dart';
import '../../timeline/axis_turn.dart' show extentAcross, extentAlong;
import '../box_press.dart';
import '../canvas_touch_contacts.dart';
import 'cel_text_session.dart';
import 'cel_text_stage.dart';
import 'cel_text_tool.dart';

/// What a press on the text tool's layer works on: the hand, the stage it
/// is on, the cel under it — and what a press on nothing hands back, the
/// box it traces and the text it begins.
class CelTextScene {
  const CelTextScene({
    required this.tool,
    required this.stage,
    required this.cel,
    required this.onTraced,
    required this.onBegin,
  });

  final CelTextTool tool;
  final CelTextStage stage;

  /// The cel under the press — null for the press that ASKED for one: the
  /// cel it made is a frame away, and nothing of it is needed until the
  /// press comes up ([onBegin]).
  final CelTextCel? cel;

  /// The box an empty drag is tracing on the artwork — null once it has
  /// none.
  final void Function(Rect? box) onTraced;

  /// A press on nothing came up: a text begins at [anchor], as wide as
  /// [wrapWidth] and at least [minHeight] tall, or growing with what is
  /// typed — on the cel under the tool THEN, which for the press that made
  /// its cel is not [cel].
  final void Function(
    CanvasPoint anchor, {
    double? wrapWidth,
    double? minHeight,
  })
  onBegin;
}

/// THE PRESS TABLE (R9-rest, taken by 유저 on 2026-10-06): what a press at
/// [artwork] takes hold of, by what the tool has in hand. Null when the
/// press has done all it does by going down.
///
/// · NOTHING in hand: on a text → take it (a drag then moves it) · on
///   nothing → a text begins there when the press comes up, growing for a
///   click and as wide as the drag for a drag. ⚠️A frame with NO CEL is
///   that last case and no other law: the press asked for the cel, and is
///   the press on nothing it would have been with one (유저 2026-09-20:
///   the same code answers whatever is there — as a stroke's press on an
///   empty frame is still that stroke, `_BrushEditCelPress`).
/// · A text by its LETTERS: inside it → the caret, and dragged a selection
///   · on another text → confirm, take that one · on nothing → confirm and
///   let go.
/// · A text by its BOX — the one order every box on the canvas keeps
///   ([boxPressAt], F-222): its cross → the cross is carried · a corner →
///   scale · a side edge (a box only) → its width · inside → move, or let
///   go where it went down, its letters · outside → another text if one is
///   there, else the turn, or let go where it went down.
/// · A text by its LETTERS with Ctrl held, or a finger on the glass
///   ([celTextHandWearsTheBox]): the row above, the letters staying held.
///
/// 🗣️The cross's row is 유저's of 2026-10-07 (R9-rest-Q2 「끌어서 중심을
/// 옮긴다」 — 「앵커포인트? 랑 같은 개념인거같은데 최대한 같은 법 쓰면서」):
/// it is the anchor point a box on the canvas wears, taken first because it
/// is drawn on top, and what a turn goes round ([celTextCrossOf]).
/// ↩️Until then the table had no row for it and the cross only marked the
/// middle: a press on it was a press inside the box.
CelTextPress? celTextPressAt(
  CelTextScene scene,
  PointerDownEvent event,
  Offset artwork,
) {
  final cel = scene.cel;
  if (cel == null) {
    return _EmptyPress(event, artwork);
  }
  final pressed = (scene: scene, cel: cel, event: event, artwork: artwork);
  final session = scene.tool.session;
  if (session == null) {
    return _takeOr(pressed, () => _EmptyPress(event, artwork));
  }
  return scene.tool.hold == CelTextHold.letters &&
          !celTextHandWearsTheBox(event.pointer)
      ? _pressWhileTyping(pressed, session)
      : _pressOnBox(pressed, session);
}

/// A press that went down on a cel: where, and on what.
typedef _Pressed = ({
  CelTextScene scene,
  CelTextCel cel,
  PointerDownEvent event,
  Offset artwork,
});

/// A press on another text takes it — a drag then moves it; with none
/// there, [otherwise].
CelTextPress? _takeOr(_Pressed pressed, CelTextPress? Function() otherwise) {
  final (:scene, :cel, :event, :artwork) = pressed;
  final other = celTextAt(scene.tool, cel, artwork);
  if (other == null) {
    return otherwise();
  }
  scene.tool.takeText(cel, other);
  return _InsidePress(event, artwork, held: false);
}

CelTextPress? _pressWhileTyping(_Pressed pressed, CelTextSession session) {
  final scene = pressed.scene;
  final artwork = pressed.artwork;
  final layout = session.shown.layout;
  if (layout.boxContains(artwork)) {
    final at = layout.positionAt(artwork).offset;
    scene.tool.typeAt(TextSelection.collapsed(offset: at));
    return _LetterPress(pressed.event, base: at);
  }
  return _takeOr(pressed, () {
    scene.tool.confirm();
    return null;
  });
}

/// Whether a text held by its letters is held by its box for as long as the
/// hand says so: [ToolModifier.grabTextBox]'s key (F-714-Q4 a) — Ctrl, ⌘
/// on a Mac or an iPad, where Ctrl is ⌘ (`canvasRotateHold`'s note) — or a
/// finger resting on the glass beside [pointer], a tablet's Ctrl. What a
/// press asks as it goes down, and what the chrome wears, so what is seen
/// is what is grabbed.
///
/// 🗣️F-523 (유저 2026-11-01): 「컨트롤누를때 이동가능한거, 그게아니라 애초에
/// 변형 가능한 상태로 진입하게 … 누른동안 꼭짓점에 사각형생기고 그런거」.
/// ↩️I-96 (유저 2026-10-12: 「편집중이던 뭐던 컨트롤 누르고 상자 이동
/// 가능하도록. ae에도 있던 기능인거같은데」) gave it the move alone. ⛔The hold
/// itself stays the letters': [CelTextTool.stopTyping] at the key would close
/// the visit and take the field away, and Ctrl+A or Ctrl+V with it.
///
/// 🗣️I-96-Q3 (유저 2026-10-16, a): 「손가락도 — 늘 켜짐(변형 · 도형처럼)」 —
/// no switch, as the transform handle's finger and the shape's have none.
/// ⚠️Its cost was named with the answer: a palm on the glass while the pen
/// picks letters carries the box instead.
bool celTextHandWearsTheBox(int? pointer) =>
    ToolModifier.grabTextBox.isHeld ||
    CanvasTouchContacts.aFingerDownBesides(pointer);

/// How far the hand went on the cel, [from] → [to], for a press that
/// MOVES something — the box, the cross: kept to one way while the
/// constraint is held (I-136, [TransformBoxLaw.oneWay] —
/// [ToolModifier.constrain], F-714-Q4 a), asked at every move.
///
/// ⚠️The KEY alone: a finger beside the press is the text's grab already
/// ([celTextHandWearsTheBox]), and one that carries the box rests on through
/// the drag — read as the constraint too, every carry by finger would keep
/// to one way.
CanvasPoint _movedOnTheCel(Offset from, Offset to) {
  final travel = CanvasPoint(x: to.dx - from.dx, y: to.dy - from.dy);
  return ToolModifier.constrain.isHeld
      ? TransformBoxLaw.oneWay(travel)
      : travel;
}

CelTextPress? _pressOnBox(_Pressed pressed, CelTextSession session) {
  final (:scene, :cel, :event, :artwork) = pressed;
  final layout = session.shown.layout;
  final cross = celTextCrossOf(scene.tool, layout);
  final hit = boxPressAt(
    event.localPosition,
    crosses: [scene.stage.onPanel(cross)],
    handles: [
      for (final handle in celTextHandlesOf(layout))
        scene.stage.onPanel(handle),
    ],
    inside: (at) {
      final point = scene.stage.artworkAt(at);
      return point != null && layout.boxContains(point);
    },
    onStage: scene.stage.onStage,
  );
  // 🚨THE TWO CENTRES ARE TWO QUESTIONS (유저 2026-09-20, the anchor
  // point's law — `SelectionAffine`): a corner sizes the text about the
  // middle of its BOX, 「항상 상자의 중심」, wherever the cross was carried;
  // the turn goes round the CROSS.
  final centre = layout.onCanvas.centre;
  // What the field holds while the letters are held ([CelTextTool
  // .contentInHand]): a box's edit is made on the letters typed.
  final start = scene.tool.contentInHand!;
  return switch (hit?.press) {
    BoxPress.anchor => _CrossPress(
      event,
      artwork,
      start: scene.tool.crossOffCentre,
    ),
    BoxPress.handle when hit!.handle < _leadingEdgeHandle => _ScalePress(
      event,
      start: start,
      centre: centre,
      reach: _reachOf(scene, event.localPosition, centre),
    ),
    BoxPress.handle when hit!.handle < _leadingDepthHandle => _WidthPress(
      event,
      artwork,
      start: start,
      byLeadingEdge: hit.handle == _leadingEdgeHandle,
    ),
    BoxPress.handle => _DepthPress(
      event,
      artwork,
      start: start,
      lettersDepth: layout.lettersDepth,
      byLeadingEdge: hit!.handle == _leadingDepthHandle,
    ),
    BoxPress.inside => _InsidePress(event, artwork, held: true),
    // Outside the box: another text if one is there. Else on stage it is
    // the turn — and off it nothing to turn about, so the press lets go.
    BoxPress.turn || null => _takeOr(pressed, () {
      if (hit == null) {
        scene.tool.confirm();
        return null;
      }
      return _TurnPress(event, artwork, start: start, about: cross);
    }),
    // A row's position path is bent on its row's box (I-89 ④); a text's box
    // is handed no tangents.
    BoxPress.tangent => throw StateError('A text box bends no path.'),
    // An effect's marks are its row's box's.
    BoxPress.mark => throw StateError('A text box wears no mark.'),
  };
}

/// Where the cross of the text [tool] holds by its box stands on the
/// artwork, [layout] being that text as it is shown: the middle of the box,
/// or as far off it as a hand has carried the cross
/// ([CelTextTool.crossOffCentre]).
///
/// ⛔ONE DERIVATION (as `SelectionAffine.anchorCanvas` is the transform
/// tool's): the chrome draws the cross here, a press is asked of it here,
/// and the turn goes round it here.
Offset celTextCrossOf(CelTextTool tool, CelTextLayout layout) =>
    layout.onCanvas.crossAt(tool.crossOffCentre);

/// How far [local] is from [centre] on the panel — never zero: a press on
/// the centre itself would make every ratio endless.
double _reachOf(CelTextScene scene, Offset local, Offset centre) =>
    math.max((local - scene.stage.onPanel(centre)).distance, 0.001);

/// The topmost text of [cel] whose box [artwork] is in — the newest is on
/// top (유저 2026-10-02) — leaving out the one in [tool]'s hand.
CelText? celTextAt(CelTextTool tool, CelTextCel cel, Offset artwork) {
  final inHand = tool.session?.textId;
  for (final text in tool.takeableOn(cel).reversed) {
    if (text.id == inHand) {
      continue;
    }
    if (celTextBoxOf(text.content).contains(artwork)) {
      return text;
    }
  }
  return null;
}

/// The handles of the two edges a box's letters run between follow the four
/// corners in [celTextHandlesOf] — the edge its anchor is on first.
const int _leadingEdgeHandle = 4;

/// The handles of the two edges a box's lines stack between follow those —
/// the edge its anchor is on first.
const int _leadingDepthHandle = 6;

/// Where a text held by its box can be taken, on the artwork: its four
/// corners — the scale — and, for a box, the middle of each edge: the two
/// its letters run between, its room — the side edges of a text in lines,
/// the top and the bottom of one in columns — and the two its lines stack
/// between, how tall it is at least (F-317). The chrome draws these and a
/// press is asked of them, so what is seen is what is grabbed.
List<Offset> celTextHandlesOf(CelTextLayout layout) {
  final corners = layout.boxCorners;
  if (layout.content.wrapWidth == null) {
    return corners;
  }
  // Top left, top right, bottom right, bottom left.
  final [topLeft, topRight, bottomRight, bottomLeft] = corners;
  final top = (topLeft + topRight) / 2;
  final bottom = (bottomLeft + bottomRight) / 2;
  final left = (topLeft + bottomLeft) / 2;
  final right = (topRight + bottomRight) / 2;
  return [
    ...corners,
    ...layout.content.vertical
        ? [top, bottom, right, left]
        : [left, right, top, bottom],
  ];
}

/// A press the layer is following: which pointer, where it went down on
/// the panel, whether it has travelled far enough to be a drag — and what
/// it does as the hand moves, comes up, or goes away.
sealed class CelTextPress {
  CelTextPress(PointerDownEvent event)
    : pointer = event.pointer,
      down = event.localPosition,
      _kind = event.kind;

  final int pointer;
  final Offset down;

  final PointerDeviceKind _kind;

  /// How far a press may wander and still be a click — the device's own
  /// (`computeHitSlop`): a pen never comes up exactly where it went down.
  /// Asked as the hand moves, of the kind the pen law reads
  /// ([PenSidecars.kindOf]): a pen the OS calls a mouse is the pen while
  /// its driver says it is down. ↩️Asked once at the press, of the
  /// event's own kind — one pixel for that pen, and at the press the
  /// driver's newest word can still be the hover's (H43).
  double get _slop => PenSidecars.hitSlopOf(_kind, null);

  /// Whether the press has left where it went down. It does not go back: a
  /// drag that returns is still a drag.
  bool dragged = false;

  /// The hand is at [local] on the panel — [artwork] on the cel.
  void moveTo(CelTextScene scene, Offset local, Offset artwork) {
    if ((local - down).distance > _slop) {
      dragged = true;
    }
    _move(scene, local, artwork);
  }

  void _move(CelTextScene scene, Offset local, Offset artwork);

  /// The hand came up at [local].
  void up(CelTextScene scene, Offset local);

  /// The press went away with nothing to keep: what it was showing goes
  /// back to where it began.
  void cancel(CelTextScene scene) {}
}

/// On the letters of the text in hand: the caret, and dragged, a selection
/// from [base].
final class _LetterPress extends CelTextPress {
  _LetterPress(super.event, {required this.base});

  final int base;

  @override
  void _move(CelTextScene scene, Offset local, Offset artwork) {
    final session = scene.tool.session;
    if (session == null || !dragged) {
      return;
    }
    scene.tool.typeAt(
      TextSelection(
        baseOffset: base,
        extentOffset: session.shown.layout.positionAt(artwork).offset,
      ),
    );
  }

  @override
  void up(CelTextScene scene, Offset local) {}
}

/// Inside a text's box: dragged, it moves — in whole pixels, as a hand on
/// the canvas does (09-22); let go where it went down on a text that was
/// [held] before the press, it opens the letters there.
final class _InsidePress extends CelTextPress {
  _InsidePress(super.event, this.artwork, {required this.held});

  final Offset artwork;
  final bool held;

  @override
  void _move(CelTextScene scene, Offset local, Offset artwork) {
    if (!dragged) {
      return;
    }
    final travel = TransformBoxLaw.wholePixels(
      _movedOnTheCel(this.artwork, artwork),
    );
    scene.tool.carry(dx: travel.x.toInt(), dy: travel.y.toInt());
  }

  @override
  void up(CelTextScene scene, Offset local) {
    final session = scene.tool.session;
    if (scene.tool.carrying) {
      scene.tool.landEdit();
    } else if (held && session != null) {
      scene.tool.typeAt(
        TextSelection.collapsed(
          offset: session.shown.layout.positionAt(artwork).offset,
        ),
      );
    }
  }

  @override
  void cancel(CelTextScene scene) {
    if (scene.tool.carrying) {
      scene.tool
        ..carry(dx: 0, dy: 0)
        ..landEdit();
    }
  }
}

/// On the cross of a text held by its box: the cross is carried as far as
/// the hand has gone since the press — and nothing else is. No letter of
/// the text moves, whichever way it is turned, and nothing lands: the cross
/// is the hold's ([CelTextTool.crossOffCentre]).
///
/// 🚨THE ANCHOR POINT'S OWN LAW, as the transform tool's box keeps it
/// (`TransformHandle.anchor`): it travels by the hand's DELTA, so a press
/// that lands off the middle of the cross does not snap it under the pen
/// (F-127); it is not set on whole pixels as a move is, because that box's
/// anchor is not; and NOTHING CLAMPS IT to the box (유저 2026-09-20: 「그건
/// 유저가 그렇게 하고싶지않으면 생각해서 할일」).
///
/// ⚠️Let go where it went down, it has done nothing: the cross is drawn on
/// top, so it is the cross that was pressed (`boxPressAt`) and not the
/// letters under it.
final class _CrossPress extends CelTextPress {
  _CrossPress(super.event, this.artwork, {required this.start});

  final Offset artwork;

  /// How far the cross stood off the middle of the box when the press went
  /// down — the carry is one sum from here, never a chain of moves.
  final Offset start;

  @override
  void _move(CelTextScene scene, Offset local, Offset artwork) {
    final session = scene.tool.session;
    if (session == null) {
      return;
    }
    final moved = _movedOnTheCel(this.artwork, artwork);
    scene.tool.carryCross(
      start +
          session.shown.layout.onCanvas.alongItsLines(
            Offset(moved.x, moved.y),
          ),
    );
  }

  @override
  void up(CelTextScene scene, Offset local) {}

  @override
  void cancel(CelTextScene scene) => scene.tool.carryCross(start);
}

/// A press that shows the text set differently as the hand moves and lands
/// it when the hand comes up — the scale, the width and the turn.
sealed class _BoxEditPress extends CelTextPress {
  _BoxEditPress(super.event, {required this.start});

  /// The text as it stood when the press went down.
  final CelTextContent start;

  @override
  void up(CelTextScene scene, Offset local) => scene.tool.landEdit();

  @override
  void cancel(CelTextScene scene) => scene.tool
    ..showEdit(start)
    ..landEdit();
}

/// On a corner: the text scales about [centre], by how far the hand is
/// from it against how far it was ([reach]) — distance from the centre
/// scales with the box, so the ratio IS the scale, as a row's box reads its
/// corner.
final class _ScalePress extends _BoxEditPress {
  _ScalePress(
    super.event, {
    required super.start,
    required this.centre,
    required this.reach,
  });

  final Offset centre;
  final double reach;

  @override
  void _move(CelTextScene scene, Offset local, Offset artwork) =>
      scene.tool.showEdit(
        celTextScaledAbout(
          start,
          _reachOf(scene, local, centre) / reach,
          CanvasPoint(x: centre.dx, y: centre.dy),
        ),
      );

  /// 🗣️F-342 (유저 2026-10-12): 「마지막으로 사용한 크기값 기억해서 그거대로
  /// 만들도록」 — the size the corner gave the text is the next text's, as a
  /// size set in the tool settings is: its first letter's.
  @override
  void up(CelTextScene scene, Offset local) {
    super.up(scene, local);
    final sized = scene.tool.contentInHand;
    if (sized == null || sized == start || sized.spans.isEmpty) {
      return;
    }
    final size = sized.spans.first.style.fontSize;
    final host = scene.tool.host;
    host.options = host.options.withLetters(
      (letters) => letters.copyWith(fontSize: size),
    );
  }
}

/// On an edge of a box its letters run between: its room, in whole pixels,
/// by how far the hand has gone along the letters' own way, read in the
/// text's own frame ([celTextTravelAlong]).
final class _WidthPress extends _BoxEditPress {
  _WidthPress(
    super.event,
    this.artwork, {
    required super.start,
    required this.byLeadingEdge,
  });

  final Offset artwork;
  final bool byLeadingEdge;

  @override
  void _move(CelTextScene scene, Offset local, Offset artwork) {
    final along = celTextTravelAlong(start, artwork - this.artwork).letters;
    final width = start.wrapWidth!;
    scene.tool.showEdit(
      celTextBoxWidened(
        start,
        (byLeadingEdge ? width - along : width + along).roundToDouble(),
        byLeadingEdge: byLeadingEdge,
      ),
    );
  }
}

/// On an edge of a box its lines stack between: how tall it is at least, in
/// whole pixels, by how far the hand has gone the way they stack
/// ([celTextTravelAlong]) — never less than its lines, [lettersDepth] tall
/// (F-317).
final class _DepthPress extends _BoxEditPress {
  _DepthPress(
    super.event,
    this.artwork, {
    required super.start,
    required this.lettersDepth,
    required this.byLeadingEdge,
  });

  final Offset artwork;
  final double lettersDepth;
  final bool byLeadingEdge;

  @override
  void _move(CelTextScene scene, Offset local, Offset artwork) {
    final along = celTextTravelAlong(start, artwork - this.artwork).stacking;
    final height = celTextBoxDepth(start, lettersDepth: lettersDepth);
    scene.tool.showEdit(
      celTextBoxDeepened(
        start,
        (byLeadingEdge ? height - along : height + along).roundToDouble(),
        lettersDepth: lettersDepth,
        byLeadingEdge: byLeadingEdge,
      ),
    );
  }
}

/// Outside the box, on stage: dragged, the text turns about its cross
/// ([celTextCrossOf] — the middle of the box until a hand carries it), which
/// the turn leaves where it is; let go where it went down, the tool lets go
/// of the text.
final class _TurnPress extends _BoxEditPress {
  _TurnPress(
    super.event,
    Offset artwork, {
    required super.start,
    required Offset about,
  }) : _cross = CanvasPoint(x: about.dx, y: about.dy) {
    _angle = TransformBoxLaw.angleAbout(
      _cross,
      CanvasPoint(x: artwork.dx, y: artwork.dy),
    );
  }

  /// Where the cross stood when the press went down. ⚠️The turn's fixed
  /// point, so it is read once: the box's middle goes round it, and a turn
  /// measured against that would chase a centre its own last move carried
  /// off (the transform tool's `_turnCentreOf`, 2026-09-25).
  final CanvasPoint _cross;

  /// The hand's angle about the cross at the last move, and the turn so
  /// far ([TransformBoxLaw.turn] — canvas angles, folded at the seam).
  late double _angle;
  double _turned = 0;

  @override
  void _move(CelTextScene scene, Offset local, Offset artwork) {
    if (!dragged) {
      return;
    }
    final step = TransformBoxLaw.turn(
      centre: _cross,
      pointer: CanvasPoint(x: artwork.dx, y: artwork.dy),
      lastAngle: _angle,
    );
    _angle = step.angle;
    _turned += step.turned;
    scene.tool.showEdit(celTextTurnedAbout(start, _turned, _cross));
  }

  @override
  void up(CelTextScene scene, Offset local) {
    if (dragged) {
      scene.tool.landEdit();
    } else {
      scene.tool.confirm();
    }
  }
}

/// On nothing: let go where it went down, a text that grows; dragged, a
/// box with the drag's room for its letters — as wide as it for a text in
/// lines, as long as it for one in columns, which hangs from the drag's
/// top RIGHT corner — and at least as tall as it, or in columns as wide
/// (F-317: 「위아래 크기지정도 처음에 사각형 만들때 살린다」). The drag IS
/// the box: its letters go in as far as a box reaches past them
/// ([celTextBoxPad]).
final class _EmptyPress extends CelTextPress {
  _EmptyPress(super.event, this.artwork);

  final Offset artwork;

  @override
  void _move(CelTextScene scene, Offset local, Offset artwork) {
    if (dragged) {
      scene.onTraced(Rect.fromPoints(this.artwork, artwork));
    }
  }

  @override
  void up(CelTextScene scene, Offset local) {
    final traced = _tracedTo(scene.stage.artworkAt(local));
    if (traced == null) {
      scene.onBegin(celTextWholePixel(artwork));
      return;
    }
    // Which way the next text is written, and how large its letters are,
    // is the tool's settings' to say.
    final host = scene.tool.host;
    final columns = host.options.vertical;
    final letters = traced.deflate(
      celTextBoxPad(
        host.options.letters(brushColour: host.brushColour).fontSize,
      ),
    );
    final axis = celTextLettersAxis(vertical: columns);
    scene.onBegin(
      celTextWholePixel(columns ? letters.topRight : letters.topLeft),
      wrapWidth: math.max(
        extentAlong(axis, letters.size).roundToDouble(),
        celTextMinWrapWidth,
      ),
      minHeight: math.max(
        extentAcross(axis, letters.size).roundToDouble(),
        celTextMinWrapWidth,
      ),
    );
  }

  /// The box traced by the time the press came up at [artwork] — null for a
  /// click, or a drag too small to have meant a box (both sides under two
  /// pixels: the marquee's own rule, `MarqueeDrag.shape`).
  Rect? _tracedTo(Offset? artwork) {
    if (!dragged || artwork == null) {
      return null;
    }
    final traced = Rect.fromPoints(this.artwork, artwork);
    return traced.width < 2 && traced.height < 2 ? null : traced;
  }
}

/// A text is set on whole pixels, as a hand on the canvas moves in them.
CanvasPoint celTextWholePixel(Offset artwork) => CanvasPoint(
  x: artwork.dx.roundToDouble(),
  y: artwork.dy.roundToDouble(),
);
