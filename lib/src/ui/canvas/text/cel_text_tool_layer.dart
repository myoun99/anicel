import 'dart:async';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HardwareKeyboard, KeyEvent;

import '../../../models/app_input_settings.dart';
import '../../../models/brush_frame_key.dart';
import '../../../models/canvas_point.dart';
import '../../../models/cel_text.dart';
import '../../../services/history_run.dart';
import '../../../services/input/pen_path.dart';
import '../../input/value_control_pointers.dart' show controlOwnsTap;
import '../../shortcuts/focused_text_field.dart';
import '../../text/canvas_letter_faces.dart';
import '../../theme/app_theme.dart';
import '../../widgets/handle_mark.dart';
import '../box_press.dart' show boxHandleAt;
import '../canvas_drag_in_flight.dart';
import '../canvas_press.dart';
import '../canvas_touch_contacts.dart';
import 'cel_text_chrome.dart';
import 'cel_text_field.dart';
import 'cel_text_press.dart';
import 'cel_text_stage.dart';
import 'cel_text_tool.dart';

/// THE TEXT TOOL ON THE CANVAS (R9-rest): the layer that owns every press
/// while the tool is in hand, the box and the caret it draws over the text
/// it holds ([CelTextChromePainter]), and the field the keyboard types into
/// ([CelTextField]).
///
/// 🗣️유저 2026-10-02: 「텍스트툴로 캔버스에 클릭하면 텍스트 박스가 생김.
/// 거기서 입력」 · 「텍스트박스는 텍스트툴 선택해서만 보이거나 조작가능」.
/// What each press means is the press table ([celTextPressAt]).
///
/// It is OPAQUE — the tool in hand owns the canvas, and a press it does
/// nothing with must not fall through to the stroke below (the law the
/// guide tool's layer states) — and it hides only what is under it in the
/// panel's deck: panning, zooming and the flip live in an ancestor.
class CelTextToolLayer extends StatefulWidget {
  const CelTextToolLayer({
    super.key,
    required this.tool,
    required this.stage,
    required this.cel,
    required this.onPressNeedsCel,
    this.markMakesItsOwnCel,
    this.seatAt,
    this.onTakenUp,
    required this.onDragActive,
    required this.wearsItsCursor,
    this.oneFingerAction,
  });

  final CelTextTool tool;
  final CelTextStage stage;

  /// The cel a press sets a text on or takes one from — null where there
  /// is none under the playhead, or its row takes no marks.
  final CelTextCel? cel;

  /// A press with no cel under it asks for one; true when one was made, and
  /// [cel] then arrives a frame later (`MainCanvasBrushHost`'s door — the
  /// one a stroke's press takes). The press goes on meanwhile: on an empty
  /// frame a click and a drag are the click and the drag they are anywhere
  /// else.
  final bool Function()? onPressNeedsCel;

  /// Whether [cel] gives way to a cel of the press's own — the auto toggle
  /// on a held cell (I-113, `InteractiveBrushEditCanvasView.
  /// markMakesItsOwnCel`): the press then asks as it does where there is
  /// none.
  final bool Function()? markMakesItsOwnCel;

  /// The cel a press at a point of this layer is on, over content that is
  /// not one cel, and where it lies — null where it is on none. [cel] and
  /// [stage] are what the last press was answered.
  final ({CelTextCel cel, CelTextStage stage})? Function(Offset local)? seatAt;

  /// A press is this layer's: the tool is the hand the app's text verbs
  /// reach.
  final VoidCallback? onTakenUp;

  /// A press began or ended: the panel holds its pans and zooms meanwhile.
  final ValueChanged<bool> onDragActive;

  /// Whether the caret's cursor is worn here — false on a row the marking
  /// tools have nothing to do with (the panel's `toolCursorsEnabled`), where
  /// the system's default shows. 🗣️F-285 (유저 2026-10-17): 「도구가 연관이
  /// 없는 곳에선 기본커서 … 전부」.
  final bool wearsItsCursor;

  final CanvasTouchDragAction? oneFingerAction;

  @override
  State<CelTextToolLayer> createState() => _CelTextToolLayerState();
}

class _CelTextToolLayerState extends State<CelTextToolLayer> {
  final FocusNode _fieldFocus = FocusNode(debugLabel: 'cel-text-field');

  /// The press in flight, and the scene it went down on.
  ({CelTextPress press, CelTextScene scene})? _following;

  /// A text whose press came up before the cel it had asked for arrived:
  /// it begins when the cel does ([_celChanged]).
  ({CanvasPoint anchor, double? wrapWidth, double? minHeight})?
  _textAwaitingCel;

  /// The run a press began that made the cel its text is to be set on —
  /// until that text begins, and the two land as one step
  /// ([CelTextTool.beginText]).
  HistoryRun? _celMade;

  /// The key of the held cel a press gave way beside (I-113) — the cel
  /// under the tool until the one the press made arrives, which a text is
  /// not to be set on meanwhile ([_beginText]).
  BrushFrameKey? _gaveWay;

  /// The box an empty drag is tracing, on the artwork.
  Rect? _tracedBox;

  /// Whether the caret is in the lit half of its blink.
  final ValueNotifier<bool> _caretLit = ValueNotifier<bool>(true);
  Timer? _caretBlink;

  /// Whether the hand holds the box of a text held by its letters
  /// ([celTextHandWearsTheBox]), as it was last heard ([_askTheHand]).
  bool _wearsTheBox = false;

  /// The texts the cel under the tool carried when this was last built —
  /// what a build is measured against, to say when they are others
  /// ([_tellOfTextsChanged]).
  List<CelText> _textsSeen = const [];

  CelTextTool get _tool => widget.tool;

  @override
  void initState() {
    super.initState();
    _tool.addListener(_toolChanged);
    CanvasLetterFaces.changes.addListener(_facesChanged);
    HardwareKeyboard.instance.addHandler(_heardKey);
    CanvasTouchContacts.addAppWideTouchListener(_askTheHand);
    CanvasTouchContacts.addAppWideLiftListener(_askTheHand);
    _syncField();
  }

  @override
  void didUpdateWidget(covariant CelTextToolLayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.tool, widget.tool)) {
      oldWidget.tool.removeListener(_toolChanged);
      widget.tool.addListener(_toolChanged);
    }
    if (oldWidget.cel?.key != widget.cel?.key) {
      _celChanged();
    }
  }

  /// Another cel is under the tool: what was in hand is the cel's it was
  /// set on (유저 2026-10-06: 「주인은 셀임」), and it lands there. After the
  /// frame — a landing tells listeners, and this is a build. ⚠️A walk the
  /// user took landed it already, at the door (`HistoryPlaces.onLeave`):
  /// what is left for here is a cel that went some other way.
  void _celChanged() {
    final awaited = _textAwaitingCel;
    _textAwaitingCel = null;
    final followed = _following?.scene.cel;
    if (followed != null && followed.key != widget.cel?.key) {
      // The press in flight was on the cel that left. ⚠️Not the press that
      // ASKED for a cel, which went down on none: that one goes on, and
      // its text begins on the cel that came ([_beginText]).
      _following = null;
      _tracedBox = null;
      _dragActive(false);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      // A press on content that is not one cel took its text already.
      if (_tool.session?.key != widget.cel?.key) {
        _tool.confirm();
      }
      if (awaited != null && widget.cel != null) {
        // The press that made this cel came up before it was here.
        _beginText(
          awaited.anchor,
          wrapWidth: awaited.wrapWidth,
          minHeight: awaited.minHeight,
        );
      }
    });
  }

  /// A press on nothing came up: its text begins on the cel under the tool
  /// — or, where the press made that cel and it is not here yet, when it
  /// comes ([_celChanged]). [on] is the cel the press went down on, where
  /// it was on one: a press that took another can come up before the frame
  /// that hands it down.
  void _beginText(
    CanvasPoint anchor, {
    CelTextCel? on,
    double? wrapWidth,
    double? minHeight,
  }) {
    final cel = on ?? widget.cel;
    if (cel == null || cel.key == _gaveWay) {
      _textAwaitingCel = (
        anchor: anchor,
        wrapWidth: wrapWidth,
        minHeight: minHeight,
      );
      return;
    }
    final celMade = _celMade;
    _celMade = null;
    _gaveWay = null;
    _tool.beginText(
      cel,
      anchor,
      wrapWidth: wrapWidth,
      minHeight: minHeight,
      celMade: celMade,
    );
  }

  @override
  void dispose() {
    // A press followed as the layer goes — another tool came under the
    // hand — ends with it: the moves still on their way find no press to
    // follow, and nothing waits for it any more.
    if (_following != null) {
      _following = null;
      _dragActive(false);
    }
    _tool.removeListener(_toolChanged);
    CanvasLetterFaces.changes.removeListener(_facesChanged);
    HardwareKeyboard.instance.removeHandler(_heardKey);
    CanvasTouchContacts.removeAppWideTouchListener(_askTheHand);
    CanvasTouchContacts.removeAppWideLiftListener(_askTheHand);
    _caretBlink?.cancel();
    _caretLit.dispose();
    _fieldFocus.dispose();
    // Another tool is in hand: what this one held lands. After the frame —
    // a landing tells listeners, and this tree is being torn down.
    final tool = _tool;
    WidgetsBinding.instance.addPostFrameCallback((_) => tool.confirm());
    super.dispose();
  }

  void _toolChanged() {
    if (mounted) {
      setState(_syncField);
    }
  }

  /// The faces letters are set in are others — one arrived in the engine,
  /// one left the device: which texts the tool can reach, and where their
  /// boxes stand, is read again, here and by whoever lists them
  /// ([CelTextTool.takeableOn]).
  void _facesChanged() => _tool.celTextsChanged();

  /// The letters the keyboard was last handed to ([_syncField]).
  TextEditingController? _lettersKeyed;

  /// The keyboard is the text's while its letters are held, and the caret
  /// blinks only then.
  ///
  /// 🚨F-353 (유저 2026-10-14: 「텍스트 편집중인 상황에서 크기쪽 연필누르면
  /// 텍스트 선택되지 않은 상태」): letters TAKEN UP take the keyboard — the
  /// person pressed into a text. While they stay in hand it is taken back
  /// from NOBODY only — from no text field: a field the person opened to
  /// type a number into keeps it until it closes, and the keyboard comes
  /// back as it leaves (`InlineEditField`). ↩️It was taken back at every
  /// change of the tool — a bake landing, a setting set — from whoever held
  /// it.
  void _syncField() {
    final letters = _tool.letters;
    if (letters == null) {
      _lettersKeyed = null;
      _caretBlink?.cancel();
      _caretBlink = null;
      return;
    }
    _caretLit.value = true;
    _caretBlink ??= Timer.periodic(
      const Duration(milliseconds: 500),
      (_) => _caretLit.value = !_caretLit.value,
    );
    final taken = !identical(letters, _lettersKeyed);
    _lettersKeyed = letters;
    if (!_fieldFocus.hasFocus) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted &&
            _tool.letters != null &&
            (taken || focusedTextField() == null)) {
          _fieldFocus.requestFocus();
        }
      });
    }
  }

  /// A key [event] as the keyboard hears it (`HardwareKeyboard.addHandler`).
  /// Always false — the key goes on to the field and the shortcuts.
  bool _heardKey(KeyEvent event) {
    _askTheHand();
    return false;
  }

  /// Asks whether the hand holds the box. ⛔Not while a press is in flight:
  /// the box it took hold of stays worn until it comes up ([_endPress]).
  ///
  /// ⚠️A pen's or a mouse's hover asks too: on Windows a pen hovering lets a
  /// key go in the engine's record, and the real release after it is never
  /// heard (I-61, `ModifierKeys`).
  void _askTheHand() {
    final worn = celTextHandWearsTheBox(null);
    if (_following == null && worn != _wearsTheBox) {
      setState(() => _wearsTheBox = worn);
    }
  }

  // ── presses ─────────────────────────────────────────────────────────

  /// Whether [event] is a press this layer takes.
  bool _takesPress(PointerDownEvent event) {
    // A press that landed on a control floating over the canvas is that
    // control's (`control_press_claim.dart`, 유저 2026-09-22).
    if (controlOwnsTap(event.pointer)) {
      return false;
    }
    if (_following != null) {
      // A second finger is the view's: what the first was doing goes back
      // to where it began, and the pair pans or zooms.
      if (event.kind == PointerDeviceKind.touch) {
        _cancelPress();
      }
      return false;
    }
    // The two doors every tool's layer asks, as the selection layer asks
    // them: a finger drives a tool only while the one-finger slot says draw
    // (TS9), and the press is the tool's own — the plain primary contact,
    // not a mapped button's and not a pen's tail (no pen's tail holds the
    // text tool).
    return AppInput.toolAcceptsPointer(
          event.kind,
          oneFinger: widget.oneFingerAction,
        ) &&
        canvasPressIsTheTools(event, tailsToolInHand: (_) => false);
  }

  void _pointerDown(PointerDownEvent event) {
    if (!_takesPress(event)) {
      return;
    }
    widget.onTakenUp?.call();
    final seat = widget.seatAt?.call(event.localPosition);
    if (seat == null && widget.seatAt != null) {
      return;
    }
    final stage = seat?.stage ?? widget.stage;
    final artwork = stage.artworkAt(event.localPosition);
    if (artwork == null) {
      return;
    }
    // A held cel that gives way to the press's own is none to set on
    // (I-113): the press asks as it does where there is none.
    final givesWay = widget.markMakesItsOwnCel?.call() ?? false;
    final cel = givesWay ? null : seat?.cel ?? widget.cel;
    if (cel == null) {
      // Nothing to set a text on: ask for a cel, as a stroke's press does
      // (`_BrushEditCelPress`). The press then goes on as the press on
      // nothing it is, and its text begins on the cel once both are here
      // ([_beginText]). ⚠️The run begins AFTER the asking — the door
      // settles a cel an earlier press left unclaimed before it makes
      // this one.
      if (!(widget.onPressNeedsCel?.call() ?? false)) {
        return;
      }
      _celMade = _tool.beginRun();
      _gaveWay = givesWay ? widget.cel?.key : null;
    }
    final scene = CelTextScene(
      tool: _tool,
      stage: stage,
      cel: cel,
      onTraced: (box) => setState(() => _tracedBox = box),
      onBegin: (anchor, {wrapWidth, minHeight}) => _beginText(
        anchor,
        on: cel,
        wrapWidth: wrapWidth,
        minHeight: minHeight,
      ),
    );
    final press = celTextPressAt(scene, event, artwork);
    if (press == null) {
      return;
    }
    _following = (press: press, scene: scene);
    _dragActive(true);
  }

  /// Every point the OS saw of the move ([PenPath]), one step each: a turn
  /// counts its windings (`TransformBoxLaw.turn`), and a stall that merged
  /// three quarters round into one move read a quarter back (card
  /// every-path-takes-every-point-the-os-saw ⓐ⑥).
  void _pointerMove(PointerMoveEvent event) {
    final following = _following;
    if (following == null || following.press.pointer != event.pointer) {
      return;
    }
    final stage = widget.seatAt == null
        ? widget.stage
        : following.scene.stage;
    for (final point in PenPath.eventsOf(event)) {
      final artwork = stage.artworkAt(point.localPosition);
      if (artwork != null) {
        following.press.moveTo(following.scene, point.localPosition, artwork);
      }
    }
  }

  void _pointerUp(PointerUpEvent event) {
    final following = _following;
    if (following == null || following.press.pointer != event.pointer) {
      return;
    }
    _endPress();
    following.press.up(following.scene, event.localPosition);
  }

  void _pointerCancel(PointerCancelEvent event) {
    if (_following?.press.pointer == event.pointer) {
      _cancelPress();
    }
  }

  void _cancelPress() {
    final following = _following;
    if (following == null) {
      return;
    }
    _endPress();
    following.press.cancel(following.scene);
  }

  /// The press this layer follows goes up ([active]) or lands: told to the
  /// host, and to the window — a key held down in it is its own, and the
  /// mapped buttons wait it out rather than take the tool from under it
  /// ([CanvasDragInFlight]).
  void _dragActive(bool active) {
    widget.onDragActive(active);
    CanvasDragInFlight.report(this, active: active);
  }

  void _endPress() {
    setState(() {
      _following = null;
      _tracedBox = null;
      _wearsTheBox = celTextHandWearsTheBox(null);
    });
    _dragActive(false);
  }

  // ── the tree ────────────────────────────────────────────────────────

  /// The cel under the tool carries other texts than at the last build — a
  /// step of history, another frame: the tool tells whoever lists them
  /// ([CelTextTool.celTextsChanged]). After the frame — this is a build.
  ///
  /// ⚠️A cel's picture reaches the canvas by the panel being built again,
  /// and tells nobody else; this build is where that is seen.
  void _tellOfTextsChanged(List<CelText> texts) {
    if (listEquals(texts, _textsSeen)) {
      return;
    }
    _textsSeen = texts;
    final tool = _tool;
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => tool.celTextsChanged(),
    );
  }

  /// The held box's handle a press at [local] takes ([celTextHeldChrome]).
  int? _handleAt(Offset local) => switch (celTextHeldChrome(
    _tool,
    widget.stage,
    wearsTheBox: _wearsTheBox,
  )) {
    final chrome? => boxHandleAt(chrome, local),
    null => null,
  };

  @override
  Widget build(BuildContext context) {
    final session = _tool.session;
    final letters = _tool.letters;
    final cel = widget.cel;
    final picture = cel?.coordinator.currentSurfaceOf(cel.key);
    _tellOfTextsChanged(picture?.texts ?? const []);
    return Stack(
      children: [
        Positioned.fill(
          child: MouseRegion(
            // The caret's own cursor where a press would set letters; a
            // text held by its box is moved and sized, as a row's box is.
            cursor:
                widget.wearsItsCursor &&
                    (session == null || (letters != null && !_wearsTheBox))
                ? SystemMouseCursors.text
                : MouseCursor.defer,
            // H79: the handle the hand is on is drawn as big as it is
            // taken.
            child: MarkUnderHand<int>(
              takes: _handleAt,
              builder: (context, underHand) => Listener(
                key: const ValueKey<String>('cel-text-tool-layer'),
                behavior: HitTestBehavior.opaque,
                onPointerHover: (_) => _askTheHand(),
                onPointerDown: _pointerDown,
                onPointerMove: _pointerMove,
                onPointerUp: _pointerUp,
                onPointerCancel: _pointerCancel,
                child: CustomPaint(
                  painter: CelTextChromePainter(
                    tool: _tool,
                    stage: widget.stage,
                    restingBoxes: cel == null || picture == null
                        ? const []
                        : _tool.onCanvas.restingBoxesOn(cel.key, picture),
                    tracedBox: _tracedBox,
                    caretLit: _caretLit,
                    color: AppColors.accent,
                    wearsTheBox: _wearsTheBox,
                    handleUnderHand: underHand,
                  ),
                  child: const SizedBox.expand(),
                ),
              ),
            ),
          ),
        ),
        if (session != null && letters != null)
          Positioned(
            left: 0,
            top: 0,
            child: CelTextField(
              letters: letters,
              focusNode: _fieldFocus,
              stage: widget.stage,
              shown: session.shown.layout,
              onEscape: _tool.stopTyping,
            ),
          ),
      ],
    );
  }
}
