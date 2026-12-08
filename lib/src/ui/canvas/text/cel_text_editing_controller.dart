import 'package:flutter/widgets.dart';

import '../../../core/the_newest_kept.dart';
import '../../../models/cel_text.dart';
import '../../../models/text_cel_style.dart';
import '../../../services/cel_text_edits.dart';
import '../../text/cel_text_layout.dart';

/// THE LETTERS OF A TEXT WHILE IT IS TYPED INTO (R9-rest): what a keyboard
/// edits, kept as the text's own runs — each letter with how it is set.
///
/// A keyboard — an IME most of all — hands over the text it LEFT, never the
/// edit it made, and knows nothing of styles. So every new value is read
/// back into one replacement ([textReplacementBetween]) and made on the
/// runs ([celTextWithLetters]): a letter typed wears what stands beside
/// it, and the rest keep what they wore.
///
/// 🚨IT KEEPS ITS OWN STEPS BACK. The field's own undo holds texts alone:
/// it would put letters back by typing them again, in the style of
/// whatever stands beside them now — a red word taken out and undone would
/// come back black. A step here is the runs themselves, so [undo] puts
/// back exactly what was there.
///
/// ONE STEP IS ONE RUN OF TYPING: letters set one after another with no
/// space or break among them — a word — however an IME sets them again on
/// the way (a syllable growing, a clause converted). The run ends where
/// the caret is moved or a composition is committed; and anything that is
/// not typing — a letter taken out, a paste, a space, a break, a change of
/// setting — is a step of its own.
///
/// ↩️A run used to go on for as long as EITHER side of an edit was
/// composing, and under a Korean or a Japanese IME one side always is: a
/// whole paragraph was one step, and one Ctrl+Z took all of it (found
/// reading it back, 2026-10-06).
class CelTextEditingController extends TextEditingController {
  CelTextEditingController({
    required CelTextContent content,
    required TextLetterStyle nextLetterStyle,
    TextSelection? selection,
  }) : _content = content,
       _nextLetterStyle = nextLetterStyle,
       super.fromValue(
         TextEditingValue(
           text: content.text,
           selection:
               selection ??
               TextSelection.collapsed(offset: content.text.length),
         ),
       );

  /// The text as it stands: the field's letters, in their runs.
  CelTextContent get content => _content;
  CelTextContent _content;

  /// What the first letter typed into a text with none will wear — the
  /// tool's setting, or what the last letter taken out of this one wore.
  TextLetterStyle get nextLetterStyle => _nextLetterStyle;
  TextLetterStyle _nextLetterStyle;

  /// How far along the lines the arrows ACROSS them aim, and the place the
  /// last of them landed: the next such arrow from that very place aims the
  /// same, so a caret taken down past a short line comes back as far along
  /// the longer ones as it set out — as a field's own up and down do
  /// (`CelTextField`, which answers those arrows itself). From anywhere
  /// else an arrow aims where the caret stands.
  ///
  /// ⚠️The place WITH its affinity: where a line wrapped, the end of the
  /// line above and the head of the one below are one offset, and a
  /// selection does not keep which — the end of one reads as whichever its
  /// direction says (`TextSelection.extent`). So an arrow with Shift goes
  /// on from the line it landed on.
  ({TextPosition landed, double along})? arrowAim;

  final List<_Step> _stepsBack = [];
  final List<_Step> _stepsForward = [];

  /// The edit before this one, while a run of typing can still go on from
  /// it.
  _Typed? _lastEdit;

  /// How many steps back are kept: beyond it the oldest is let go.
  static const int _stepsKept = 200;

  bool get canUndo => _stepsBack.isNotEmpty;
  bool get canRedo => _stepsForward.isNotEmpty;

  @override
  set value(TextEditingValue newValue) {
    final old = value;
    final committed = old.composing.isValid && !newValue.composing.isValid;
    if (newValue.text == old.text) {
      // The caret moved, or a composition was committed where it stood: a
      // letter typed after either is a run of its own.
      if (committed || newValue.selection != old.selection) {
        _lastEdit = null;
      }
      super.value = newValue;
      return;
    }
    final caret = newValue.selection;
    final edit = textReplacementBetween(
      old.text,
      newValue.text,
      caretAfter: caret.isValid && caret.isCollapsed
          ? caret.extentOffset
          : null,
    );
    final typed = _typingOf(edit, from: old, to: newValue);
    if (!_goesOnFromLast(typed)) {
      _keepStep(old);
    }
    _stepsForward.clear();
    // A composition committed ends the run it was typed in.
    _lastEdit = committed ? null : typed;
    _setLetters(edit);
    super.value = newValue;
  }

  /// [edit] — what the keyboard made of [from] to leave [to] — as typing:
  /// where it began and ended, whether it set what the IME was composing
  /// again, and whether a next letter can go on from it.
  _Typed _typingOf(
    _Edit edit, {
    required TextEditingValue from,
    required TextEditingValue to,
  }) {
    final (:range, :letters) = edit;
    // The edit is INSIDE what the IME was composing — a syllable growing,
    // a clause converted, a letter put into the middle of it: the same
    // typing, however many letters it set again.
    final rewrites =
        from.composing.isValid &&
        range.start >= from.composing.start &&
        range.end <= from.composing.end;
    return (
      start: range.start,
      end: range.start + letters.length,
      rewrites: rewrites,
      // Letters with no space or break among them, set by a keyboard: one
      // after the caret, or whatever an IME is composing.
      goesOn:
          !letters.contains(_break) &&
          (rewrites ||
              to.composing.isValid ||
              (range.start == range.end && letters.length == 1)),
    );
  }

  /// Whether [typed] is more of the run the edit before it was typing: a
  /// next letter can go on from both, and this one set the IME's letters
  /// again or began where that one ended.
  bool _goesOnFromLast(_Typed typed) {
    final last = _lastEdit;
    return last != null &&
        last.goesOn &&
        typed.goesOn &&
        (typed.rewrites || typed.start == last.end);
  }

  /// Makes [edit] on the runs.
  void _setLetters(_Edit edit) {
    final before = _content;
    _content = celTextWithLetters(
      before,
      range: edit.range,
      letters: edit.letters,
      nextLetterStyle: _nextLetterStyle,
    );
    if (_content.isEmpty && !before.isEmpty) {
      // No letter is left to go by: the next one typed wears what the
      // first one taken out wore.
      _nextLetterStyle = celTextStylesOf(before, (start: 0, end: 1)).single;
    }
  }

  /// A space or a break: where a run of typing ends.
  static final RegExp _break = RegExp(r'\s');

  void _keepStep(TextEditingValue fieldValue) {
    keepTheNewest(
      _stepsBack,
      (content: _content, nextLetterStyle: _nextLetterStyle, field: fieldValue),
      _stepsKept,
    );
  }

  /// Sets the text differently with every letter where it is — a change of
  /// a tool setting, of the letters' or of the box's.
  ///
  /// [goesOn] is a value still being dragged: it is the same step as the
  /// change before it, so a slider drawn across its track is one step back
  /// and not one for every value it passed.
  void restyle(
    CelTextContent content, {
    TextLetterStyle? nextLetterStyle,
    bool goesOn = false,
  }) {
    assert(content.text == _content.text, 'a restyle changes no letter');
    final letters = nextLetterStyle ?? _nextLetterStyle;
    if (content == _content && letters == _nextLetterStyle) {
      return;
    }
    if (!goesOn) {
      _keepStep(value);
    }
    _stepsForward.clear();
    _lastEdit = null;
    _content = content;
    _nextLetterStyle = letters;
    notifyListeners();
  }

  /// Takes the last step back: the letters, how they were set and where
  /// the caret stood.
  void undo() => _step(from: _stepsBack, onto: _stepsForward);

  void redo() => _step(from: _stepsForward, onto: _stepsBack);

  void _step({required List<_Step> from, required List<_Step> onto}) {
    if (from.isEmpty) {
      return;
    }
    final step = from.removeLast();
    final left = value;
    onto.add(
      (content: _content, nextLetterStyle: _nextLetterStyle, field: left),
    );
    _lastEdit = null;
    _content = step.content;
    _nextLetterStyle = step.nextLetterStyle;
    // ⚠️Past this class's own setter: the letters are put back as the runs
    // they were, not read back from a text.
    super.value = step.field.copyWith(composing: TextRange.empty);
    if (value == left) {
      // A step that changed only how letters are set moves no letter and
      // no caret, and the field then tells nobody.
      notifyListeners();
    }
  }

  /// The very spans the text on the canvas is set from, so the field
  /// breaks its lines — and moves its caret up and down them — where the
  /// canvas does. It is never seen: the letters on screen are the cel's.
  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) => celTextFieldSpan(_content, nextLetterStyle: _nextLetterStyle);
}

/// The text at one step: its runs, the style a first letter would wear,
/// and the field's letters and caret.
typedef _Step = ({
  CelTextContent content,
  TextLetterStyle nextLetterStyle,
  TextEditingValue field,
});

/// One replacement a keyboard made: the letters of `range` gave way to
/// `letters` ([textReplacementBetween]).
typedef _Edit = ({CelTextRange range, String letters});

/// An edit as TYPING: where it began and ended, whether it set again what
/// the IME was composing, and whether a next letter can go on from it.
typedef _Typed = ({int start, int end, bool rewrites, bool goesOn});
