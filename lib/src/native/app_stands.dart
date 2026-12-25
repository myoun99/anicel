// The engine's Rust library carries the watch on the app's threads
// (rust/src/lib.rs), and its name is found in that code asset.
@DefaultAsset(gpuEngineAsset)
library;

import 'dart:convert';
import 'dart:ffi';

import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;

import 'gpu_engine_asset.dart';

@Native<Int32 Function(Int32, Pointer<Uint8>, Int32)>(symbol: 'qa_stands_beat')
external int _beat(int more, Pointer<Uint8> out, int room);

@Native<Int32 Function(Pointer<Int32>)>(symbol: 'qa_stands_cursor')
external int _cursor(Pointer<Int32> out);

/// The system's cursor: where it is, in the screen's pixels, and what the
/// system says of its picture — 0 hidden, 1 shown, 2 kept off the screen for
/// a finger or a pen (Windows' `CURSORINFO.flags`).
typedef SystemCursorPlace = ({int x, int y, int flags});

/// Where the app's threads stood while one of them gave no turn
/// (native/stands).
abstract final class AppStands {
  /// Room for what is told at once: native/stands' `ROOM`.
  static const int _room = 64 * 1024;
  static final Pointer<Uint8> _out = malloc<Uint8>(_room);
  static final Pointer<Int32> _place = malloc<Int32>(3);

  /// Test seam: what answers a beat in the engine's place.
  @visibleForTesting
  static String? Function({required bool more})? debugBeat;

  /// This thread has a turn, and — [more] — another beat follows within a
  /// few tens of milliseconds: one that does not is a stand. Answers what
  /// the stands over by now told, once; null where there was none.
  static String? beat({required bool more}) {
    final said = debugBeat;
    if (said != null) {
      return said(more: more);
    }
    final length = _beat(more ? 1 : 0, _out, _room);
    return length == 0
        ? null
        : utf8.decode(_out.asTypedList(length), allowMalformed: true);
  }

  /// Test seam: what answers [cursor] in the system's place.
  @visibleForTesting
  static SystemCursorPlace? Function()? debugCursor;

  /// Where the system's cursor is now — null where the system does not say.
  static SystemCursorPlace? cursor() {
    final said = debugCursor;
    if (said != null) {
      return said();
    }
    return _cursor(_place) == 0
        ? null
        : (x: _place[0], y: _place[1], flags: _place[2]);
  }
}
