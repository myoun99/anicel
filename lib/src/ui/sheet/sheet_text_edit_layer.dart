import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../models/canvas_viewport.dart';
import '../input/control_press_claim.dart';
import '../theme/app_theme.dart' show AppColors;
import '../widgets/cursor_notice.dart' show cursorNotices;
import '../widgets/hover_wash.dart' show HoverWash;
import '../widgets/in_place_edit.dart';
import 'sheet_hover.dart';
import 'sheet_line.dart';
import '../text/laid_out_glyph.dart' show laidOutWords;
import '../text/typed_text.dart';

/// The frame an open field stands in, on the screen ([SheetTextEditLayer]).
const sheetTextEditFrameKey = ValueKey<String>('sheet-text-edit-frame');

/// How wide that frame is, in screen units at any zoom.
const double sheetTextEditFrameWidth = 2;

/// One place on a sheet whose typed text a tap edits in place.
class SheetTextTarget {
  const SheetTextTarget({
    required this.keyValue,
    required this.box,
    required this.textRect,
    required this.text,
    required this.style,
    required this.onCommitted,
    this.form = SheetTextForm.paragraph,
    this.refusal,
    this.look = SheetHoverLook.blank,
  });

  /// How the sheet sets these words.
  final SheetTextForm form;

  /// The tap zone's key.
  final String keyValue;

  /// What a tap on the paper hits, in paper units.
  final Rect box;

  /// Where the words are printed — the rect the printer sets them in, its
  /// width the width they wrap at: the field is laid out in it, so the
  /// editing happens on the printed glyphs.
  final Rect textRect;

  /// The words as they stand.
  final String text;

  /// The face the sheet PRINTS these words in, its size in paper units: the
  /// field types in it, so the words break while typing where they will
  /// break on the paper.
  final TextStyle style;

  /// Called with the new words — only when they changed.
  final ValueChanged<String> onCommitted;

  /// Why a tap here opens no field, said at the cursor as a press on a
  /// window that refuses the pen says it — null where the words are the
  /// sheet's to take.
  final String? refusal;

  /// What it wears while a pointer hovers it.
  final SheetHoverLook look;
}

/// Tap-to-edit on a sheet: a tap on one of [targets] swaps in a TextField
/// right over it under the panel's viewport — editing in place on the paper.
///
/// ONE in-place editor for the sheets: the timesheet's memo band and the
/// conte's ACTION (유저 2026-09-25: 「액션은 콘티프리뷰에서 해당 칸 누르면
/// 텍스트 편집할수있게」). It was the timesheet's own layer; the conte's
/// ACTION had a field that mounted under the page instead. Those are
/// paragraphs; the timesheet's name box is a line ([SheetTextForm]) — the
/// one header box edited in place again (I-112, 유저 2026-10-19), after
/// 09-25 printed every header box and edited none — and so are the
/// envelope's staff boxes, set as their form sets them (I-127-Q1).
///
/// The layer sits UNDER the ink layer in a sheet's stack, so the sheet's
/// brush switch is the mode switch: brush on → the pen draws (taps
/// included, like a pen on paper); brush off → taps edit text.
class SheetTextEditLayer extends StatefulWidget {
  const SheetTextEditLayer({
    super.key,
    required this.targets,
    required this.viewport,
    required this.fieldKey,
    required this.barrierKey,
    this.paper = const Color(0xFFFFFFFF),
  });

  final List<SheetTextTarget> targets;

  /// The live panel viewport — the transform the sheet's painter applies.
  final CanvasViewport viewport;

  /// The paper the sheet prints on, laid over the printed words while the
  /// field types their replacement. White but where a form says otherwise
  /// (timesheet H4, the conte) — ↩️the envelope's kraft took a white patch
  /// (실기 I-127, 2026-11-01).
  final Color paper;

  /// The editing field's key and the tap-away barrier's.
  final String fieldKey;
  final String barrierKey;

  @override
  State<SheetTextEditLayer> createState() => _SheetTextEditLayerState();
}

class _SheetTextEditLayerState extends State<SheetTextEditLayer> {
  SheetTextTarget? _target;
  TextEditingController? _controller;

  /// The open field's edit: once, Escape, a press away and the keyboard
  /// ([InPlaceEdit]). Its words land trimmed, and only when they are not
  /// what the target already says.
  InPlaceEdit? _edit;

  /// The target hovered, by its key.
  final ValueNotifier<String?> _hover = ValueNotifier(null);

  @override
  void dispose() {
    _landOnTheWayOut();
    _disposeEditor();
    _hover.dispose();
    super.dispose();
  }

  /// What the open field holds lands when the layer goes, as a tap away
  /// lands it ([_leave]) — its panel put away is the common way to go: a
  /// panel is built only while it shows (유저 2026-10-14), and ↩️unmounting
  /// dropped the words typed so far. After the frame: dispose runs while the
  /// tree is locked, and a landing is a session edit others rebuild for.
  void _landOnTheWayOut() {
    final edit = _edit;
    final typed = _controller?.text;
    if (edit == null || typed == null) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => edit.leave(typed));
  }

  void _disposeEditor() {
    _controller?.dispose();
    _controller = null;
    _edit?.dispose();
    _edit = null;
  }

  Rect _onScreen(Rect paper) {
    final viewport = widget.viewport;
    return Rect.fromLTWH(
      viewport.panX + viewport.zoom * paper.left,
      viewport.panY + viewport.zoom * paper.top,
      viewport.zoom * paper.width,
      viewport.zoom * paper.height,
    );
  }

  void _beginEdit(SheetTextTarget target) {
    _disposeEditor();
    final controller = _controller = TextEditingController(text: target.text);
    final edit = _edit = InPlaceEdit(
      seed: target.text,
      read: (typed) => typed.trim(),
      onCommit: (words) {
        _close();
        target.onCommitted(words);
      },
      onAbandon: _close,
    )..open();
    // The keyboard taken from the field another way — by another field —
    // is a press away too.
    edit.keyboard.addListener(() {
      if (!edit.keyboard.hasFocus) {
        edit.leave(controller.text);
      }
    });
    // The zones go, and a zone that goes hears no pointer leave it.
    _hover.value = null;
    setState(() => _target = target);
  }

  /// A press away from the open field.
  void _leave() => _edit?.leave(_controller?.text ?? '');

  /// The field shuts — unless the layer went first and its words land on
  /// the way out ([_landOnTheWayOut]).
  void _close() {
    if (mounted) {
      setState(() => _target = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final target = _target;
    return Stack(
      children: [
        if (target == null) ...[
          Positioned.fill(
            child: HoverWash<String>(
              hover: _hover,
              washOf: (key) => switch (_targetKeyed(key)) {
                null => null,
                final target => target.look.over(_onScreen(target.box)),
              },
            ),
          ),
          ..._tapZones(),
        ]
        else ...[
          // Tap-away barrier: clicking anywhere else commits the edit. A
          // claimed press like the zones (H24): the canvas surface under the
          // sheet takes the arena on the first movement, and a plain tap
          // recogniser lost its tap to it whenever the hand moved.
          Positioned.fill(
            child: ControlPressClaim(
              onPressed: _leave,
              child: GestureDetector(
                key: ValueKey<String>(widget.barrierKey),
                behavior: HitTestBehavior.opaque,
                onTap: silentPress(_leave),
              ),
            ),
          ),
          ..._editor(target),
        ],
      ],
    );
  }

  /// The tap zones as they were last built, by their target's key, with
  /// where each stood on the screen ([_tapZones]).
  Map<String, ({Rect onScreen, Widget zone})> _zones = const {};

  /// A zone for each of [SheetTextEditLayer.targets] — the one built before
  /// where it stands where it stood, handed back as it was: a zone asks its
  /// target what it says when it is tapped ([_tapZone]), so only a zone
  /// that moved has news.
  ///
  /// 🔬F-657 (12-11, 타임라인/콘티's census, the app on a test film: 20 cuts
  /// a conte scrub crossed): the envelope's paper, turned over to the cut
  /// stood in, built every box's zone again — five a crossing, each a
  /// press claim and two gesture detectors — for words they do not print.
  Iterable<Widget> _tapZones() {
    final zones = {
      for (final target in widget.targets)
        target.keyValue: switch ((
          _zones[target.keyValue],
          _onScreen(target.box),
        )) {
          (final kept?, final onScreen) when kept.onScreen == onScreen => kept,
          (_, final onScreen) => (
            onScreen: onScreen,
            zone: _tapZone(target.keyValue, onScreen),
          ),
        },
    };
    _zones = zones;
    return zones.values.map((each) => each.zone);
  }

  /// The target keyed [keyValue] as the layer holds it now.
  SheetTextTarget? _targetKeyed(String keyValue) => widget.targets
      .where((target) => target.keyValue == keyValue)
      .firstOrNull;

  Widget _tapZone(String keyValue, Rect rect) {
    void onTap() {
      final target = _targetKeyed(keyValue);
      if (target == null) {
        return;
      }
      if (target.refusal case final refusal?) {
        cursorNotices.show(refusal);
        return;
      }
      _beginEdit(target);
    }

    return Positioned(
      key: ValueKey<String>(keyValue),
      left: rect.left,
      top: rect.top,
      width: rect.width,
      height: rect.height,
      // A cell of the paper, not a button: a press that drags pans.
      child: SheetHoverSpot(
        name: keyValue,
        hover: _hover,
        child: PressFireScope(
          fireOn: PressFire.upInsideOrPan,
          child: ControlPressClaim(
            onPressed: onTap,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: silentPress(onTap),
            ),
          ),
        ),
      ),
    );
  }

  /// 🚨THE EDITOR IS THE PRINTED WORDS, EDITABLE (F-188, 유저 2026-09-26:
  /// 「액션란 메모 시작할때 ui가 써져있는거랑 다름. 뭔가 이동되는느낌?
  /// 최대한 안움직이게하고 ui심플하게. 지금 실루엣 라인이 두개나있음」):
  /// the field sets the words the page printed on the glyphs it printed
  /// them with, so opening it changes nothing on the page but the caret and
  /// the frame that says so.
  ///
  /// The field is laid out ON THE PAPER — at the printed size, the printed
  /// width, no strut and no text scaling, the printer's own layout — and
  /// shown through the panel's view as the paper is. The printed words are
  /// hidden only where they were printed; what the field types replaces
  /// them.
  ///
  /// ↩️It set the words at the SCREEN size with the field's default strut,
  /// which forces every line to the face's own height: lines the printer
  /// sets at their natural heights (a Korean line is set in the fallback
  /// face) moved as the editor opened. And it drew an accent outline round
  /// the box, beside the sheet's own lines.
  ///
  /// 🗣️THE FRAME IS NO PART OF THE FIELD (F-543, 유저 2026-11-02: 「외곽선
  /// 보여줫는데 없으니 제대로 수정중인지 모르겠음. 그냥 오버레이식으로
  /// 보여주도록? 지금처럼 보여지는 텍스트랑 편집들어갈때랑 패딩같은거
  /// 안달라지는게 목표」): that the box is being typed in is said over all of
  /// it, on the box's own line — one line where F-188 counted two — and the
  /// field lays out as if it were not there. ↩️That word was the theme's
  /// focused frame, in the field, until 4ae9e46c0 took it out with the
  /// padding that came in with it.
  List<Widget> _editor(SheetTextTarget target) {
    final line = target.form.isLine;
    final field = Focus(
      onKeyEvent: _edit!.escapeAbandons,
      // H24: a drag in the field selects text — the field's own verb — so it
      // takes the STRONG claim, and the canvas surface under the sheet stands
      // down for it rather than holding the drag.
      child: DragVerbClaim(
        child: MediaQuery.withNoTextScaling(
          child: TextField(
            key: ValueKey<String>(widget.fieldKey),
            controller: _controller,
            focusNode: _edit!.keyboard,
            maxLines: line ? 1 : null,
            expands: !line,
            textAlign: switch (target.form) {
              SheetTextForm.centredLine => TextAlign.center,
              SheetTextForm.rightLine => TextAlign.end,
              SheetTextForm.paragraph ||
              SheetTextForm.leftLine => TextAlign.start,
            },
            // The printer's style and nothing else: a field lays its words
            // out in the theme's input style with this one over it, and
            // whatever this leaves unset — the theme's letter spacing, for
            // one — the printer never had.
            style: target.style.copyWith(
              inherit: false,
              // The baseline a painter sets words on, which a style that
              // inherits nothing has to name.
              textBaseline:
                  target.style.textBaseline ?? TextBaseline.alphabetic,
            ),
            strutStyle: StrutStyle.disabled,
            cursorWidth: _cursorWidth,
            // BARE, all of it: this field sits ON the printed sheet, so it
            // takes nothing of the app-wide boxed field — no fill, no padding,
            // no frame in any state. 🐛It opted out of the fill and the resting
            // border alone, and the theme's 9 by 8 and its focused frame came
            // in: 18 narrower than its print, it scrolled a name the paper
            // prints whole and cut the glyphs top and bottom (실기 I-127,
            // 2026-11-01). As [InlineEditField]'s, the same bug on 10-11 —
            // ⚠️two bare fields; a third is when they share this.
            decoration: const InputDecoration(
              filled: false,
              isCollapsed: true,
              contentPadding: EdgeInsets.zero,
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              disabledBorder: InputBorder.none,
              errorBorder: InputBorder.none,
              focusedErrorBorder: InputBorder.none,
            ),
            inputFormatters: typedText(),
          ),
        ),
      ),
    );
    return [
      Positioned.fromRect(
        rect: _onScreen(_printedWords(target)),
        child: IgnorePointer(child: ColoredBox(color: widget.paper)),
      ),
      // A line stands as the words typed so far will print, so it keeps to
      // its box as they grow (I-127-Q4).
      ValueListenableBuilder<TextEditingValue>(
        valueListenable: _controller!,
        child: field,
        builder: (context, typed, field) {
          final laid = _fieldSize(target, typed.text);
          return Positioned.fromRect(
            rect: _onScreen(_fieldShown(target, typed.text, laid)),
            child: FittedBox(
              fit: BoxFit.fill,
              alignment: Alignment.topLeft,
              child: SizedBox.fromSize(size: laid, child: field),
            ),
          );
        },
      ),
      Positioned.fromRect(
        key: sheetTextEditFrameKey,
        rect: _onScreen(target.box).inflate(sheetTextEditFrameWidth / 2),
        // Over the field: a press in it is the field's.
        child: IgnorePointer(
          child: DecoratedBox(
            decoration: BoxDecoration(
              border: Border.all(
                color: AppColors.accent,
                width: sheetTextEditFrameWidth,
              ),
            ),
          ),
        ),
      ),
    ];
  }

  /// The caret's width, in paper units.
  static const double _cursorWidth = 2;

  /// What a field keeps free after its words for the caret —
  /// `RenderEditable`'s one-pixel gap and the caret's width — which it
  /// takes off the width it breaks its lines at.
  static const double _caretRoom = 1 + _cursorWidth;

  /// How [typed] runs as a line in [target]'s style.
  Size _lineOf(SheetTextTarget target, String typed) =>
      sheetLine(typed, target.style).size;

  /// What the field is laid out in, in paper units. The field sets its words
  /// that much narrower than it is, for the caret after the last glyph; this
  /// much wider, it breaks them where the printer does, and a line wider
  /// than the rect runs its length, so nothing scrolls.
  Size _fieldSize(SheetTextTarget target, String typed) {
    final slot = target.textRect;
    final wide = target.form.isLine
        ? math.max(_lineOf(target, typed).width, slot.width)
        : slot.width;
    return Size(wide + _caretRoom, slot.height);
  }

  /// Where a field [laid] that size is shown, in paper units. From the rect's
  /// left whichever way its words are set: a line that fits centres or ends
  /// where the printer does in the rect the field is laid in less its caret
  /// room, and one that shrinks fills it.
  Rect _fieldShown(SheetTextTarget target, String typed, Size laid) {
    final slot = target.textRect;
    if (!target.form.isLine) {
      return slot.topLeft & laid;
    }
    final place = SheetLinePlace.of(
      _lineOf(target, typed),
      slot,
      target.form,
    );
    return Offset(slot.left, place.rect.top) & laid * place.scale;
  }

  /// Where [target]'s words stand printed, in paper units: the printer's
  /// layout of them in [SheetTextTarget.textRect], and a paper unit round
  /// it for the edges of the glyphs, at the scale the glyphs stand at — but
  /// none above the rect: the printer clips the words to it (`SheetWords`),
  /// and a sheet may print right over it. ⚠️Mine (I-93): the conte's fixed
  /// lines end where a cell's typed words begin, and the unit above hid the
  /// foot of the last one.
  Rect _printedWords(SheetTextTarget target) {
    final slot = target.textRect;
    final (printed, edge) = target.form.isLine
        ? switch (SheetLinePlace.of(
            _lineOf(target, target.text),
            slot,
            target.form,
          )) {
            final place => (place.rect, place.scale),
          }
        : (slot.topLeft & _paragraphOf(target), 1.0);
    final room = slot.inflate(1);
    return printed
        .inflate(edge)
        .intersect(Rect.fromLTRB(room.left, slot.top, room.right, room.bottom));
  }

  /// How [target]'s words run wrapped at its rect's width — measured in the
  /// one glyph cache, as the paper sets them.
  Size _paragraphOf(SheetTextTarget target) => laidOutWords(
    target.text,
    target.style,
    wrapAt: target.textRect.width,
  ).size;
}
