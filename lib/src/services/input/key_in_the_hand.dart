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
/// ⚠️The keyboard's word counts only for a key it said was down as the press
/// was heard: one that Windows does not know by its place — a press some
/// tool made up — goes by the record.
///
/// ⚠️A widget test never touches the machine's keyboard: [debugIsDownNow]
/// stands in for it, on any machine.
final class KeyInTheHand {
  KeyInTheHand(this.key)
    : _virtualKeys = underFlutterTest
          ? const {}
          : _virtualKeysOf(key).where(windowsKeyIsDownNow).toSet();

  final PhysicalKeyboardKey key;
  final Set<int> _virtualKeys;

  /// What a test says of the keyboard itself, in place of the machine's.
  @visibleForTesting
  static bool Function(PhysicalKeyboardKey key)? debugIsDownNow;

  bool get isDown =>
      ModifierKeys.keyboard.physicalKeysPressed.contains(key) &&
      (debugIsDownNow?.call(key) ??
          (_virtualKeys.isEmpty || _virtualKeys.any(windowsKeyIsDownNow)));

  static Iterable<int> _virtualKeysOf(PhysicalKeyboardKey key) =>
      kWindowsToPhysicalKey.entries
          .where((scanCode) => scanCode.value == key)
          .expand((scanCode) => windowsVirtualKeysOf(scanCode.key));
}
