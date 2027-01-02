import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/services.dart';

import '../../native/windows_key_state.dart';
import '../flutter_test_run.dart';
import 'modifier_keys.dart';

/// A KEY PRESSED, AND WHETHER IT IS STILL DOWN — made as its press is heard.
///
/// 🚨NOT THE ENGINE'S RECORD ALONE. The record holds a key till its release
/// is handed to the app, and a release can come late or not at all: 🗣️유저
/// 2026-12-30 (card a-key-let-go-under-load-repeats-for-ever), 「애니셀은
/// 하라는거 해도 다 안되서 강제종료했어」 — Q up, the app going on as if it
/// were down. So on Windows the keyboard itself is asked too
/// ([windowsKeyIsDownNow]), and either one's word lets the key go.
///
/// ⚠️Each one's word counts only for a press it knew of as it was heard. A
/// press the keyboard knows nothing of — a message some tool posted — goes
/// by the record; one the record has lost already goes by the keyboard
/// alone.
///
/// 🚨The second is a key a program presses with no scan code (card
/// a-held-key-sent-without-its-scan-code-is-never-let-go). Windows' engine
/// (Flutter 3.47.4, `keyboard_key_embedder_handler.cc`) gives it the place
/// nought — and a modifier or a lock the keyboard has no scan code for too
/// (`InitCriticalKeys`): the right Ctrl and Alt of the Korean one, the
/// Japanese one's Caps Lock. As the key goes down, that other is found
/// pressed where Windows says it is not, and is let go of with it, before
/// the app hears the press; and the real release is dropped as one of a key
/// not down.
///
/// ⚠️A widget test never touches the machine's keyboard: [debugIsDownNow]
/// stands in for it, on any machine.
final class KeyInTheHand {
  KeyInTheHand(KeyEvent press)
    : key = press.physicalKey,
      _recorded = _record.contains(press.physicalKey),
      _virtualKeys = underFlutterTest
          ? const {}
          : virtualKeysOf(press, isDown: windowsKeyIsDownNow);

  final PhysicalKeyboardKey key;

  /// Whether the record held the key as its press was heard.
  final bool _recorded;
  final Set<int> _virtualKeys;

  static Set<PhysicalKeyboardKey> get _record =>
      ModifierKeys.keyboard.physicalKeysPressed;

  /// What a test says of the keyboard itself, in place of the machine's.
  @visibleForTesting
  static bool Function(PhysicalKeyboardKey key)? debugIsDownNow;

  bool get isDown =>
      (!_recorded || _record.contains(key)) &&
      (debugIsDownNow?.call(key) ??
          (_recorded && _virtualKeys.isEmpty ||
              _virtualKeys.any(windowsKeyIsDownNow)));

  /// The virtual keys down that [press] is of: those its place names, and
  /// where none of them is down, those its name does — a key a program
  /// presses with no scan code has no place (card
  /// a-held-key-sent-without-its-scan-code-is-never-let-go).
  @visibleForTesting
  static Set<int> virtualKeysOf(
    KeyEvent press, {
    required bool Function(int virtualKey) isDown,
  }) {
    final byPlace = kWindowsToPhysicalKey.entries
        .where((scanCode) => scanCode.value == press.physicalKey)
        .expand((scanCode) => windowsVirtualKeysOf(scanCode.key))
        .where(isDown)
        .toSet();
    return byPlace.isNotEmpty
        ? byPlace
        : {
            for (final MapEntry(key: virtualKey, value: name)
                in kWindowsToLogicalKey.entries)
              if (name == press.logicalKey && isDown(virtualKey)) virtualKey,
          };
  }
}
