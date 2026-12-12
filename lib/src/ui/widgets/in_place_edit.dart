import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// THE LAW OF AN EDIT OPENED IN PLACE — a readout turned into a field
/// (`InlineEditField`), the number pad's number, a sheet's words typed on
/// its paper (`SheetTextEditLayer`). Each wrote its own of this, and they
/// had drifted (card text-fields-share-one-set-of-habits, 유저 12-12:
/// 「사본으로 보이니 이런 텍스트관련 싹 통일하도록」).
///
/// - It settles ONCE: Enter and the focus loss it causes can both land for
///   one edit, and a host that makes a commit an undo step must not get
///   two.
/// - Escape abandons it.
/// - A press away commits what was typed, and abandons an edit that would
///   land what it opened on. The seed goes stale the instant the host's
///   value moves under an open field, and the press that closes the field
///   is often the one that moved it: open the hex field, pick on the
///   wheel, and a commit would write the old hex over the colour just
///   chosen.
/// - It takes the keyboard from whoever holds it as it opens ([open]) and
///   holds it until it goes (F-353). ↩️`autofocus` takes it from NOBODY:
///   with a text typed on the canvas, the readout's field opened without
///   the keyboard, and a sheet's words did until this law was theirs too.
///
/// ⛔Not the text tool's letters: Escape there lets go of them and what was
///   typed stays (`CelTextField`), and they have no seed to fall back to.
final class InPlaceEdit {
  InPlaceEdit({
    required this.seed,
    required ValueChanged<String> onCommit,
    required VoidCallback onAbandon,
    String Function(String typed) read = _asTyped,
  }) : _onCommit = onCommit,
       _onAbandon = onAbandon,
       _read = read;

  /// What the edit opened on.
  final String seed;

  final ValueChanged<String> _onCommit;
  final VoidCallback _onAbandon;

  /// What typed words land as — a number's numerals half-width, trimmed.
  final String Function(String typed) _read;

  /// The keyboard the edit holds, from [open] until it goes — made for the
  /// edit that asks: the number pad's keys are its popup's, a scope of its
  /// own that nobody held (`autofocus`).
  FocusNode get keyboard =>
      _keyboard ??= FocusNode(debugLabel: 'in-place-edit');
  FocusNode? _keyboard;

  bool _settled = false;

  /// Whether it has committed or abandoned.
  bool get settled => _settled;

  static String _asTyped(String typed) => typed;

  /// Takes the keyboard from whoever holds it — asked before the field
  /// that holds [keyboard] is built, it lands once that field is.
  void open() => keyboard.requestFocus();

  void dispose() => _keyboard?.dispose();

  /// [typed] lands, read as the host reads it.
  void commit(String typed) => _settle(() => _onCommit(_read(typed)));

  void abandon() => _settle(_onAbandon);

  /// A press away, or the field going: [typed] lands unless it would land
  /// what the edit opened on.
  void leave(String typed) =>
      _read(typed) == _read(seed) ? abandon() : commit(typed);

  /// Escape abandons — a `Focus.onKeyEvent` around the field.
  KeyEventResult escapeAbandons(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent ||
        event.logicalKey != LogicalKeyboardKey.escape) {
      return KeyEventResult.ignored;
    }
    abandon();
    return KeyEventResult.handled;
  }

  void _settle(VoidCallback how) {
    if (_settled) {
      return;
    }
    _settled = true;
    how();
  }
}
