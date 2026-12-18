import 'dart:async';

import '../../models/brush_frame_key.dart';
import '../../services/brush_frame_store.dart' show BrushFrameStore;
import '../../services/cel_content_notes.dart' show UnreadableCels;
import '../dialogs/unread_cel_window.dart' show UnreadPictures;

/// The cels that could not be read read again by the app, [every] so
/// often while any is — a making of it threw ([UnreadableCels]) or its
/// kept bytes would not read the last time they were read
/// ([BrushFrameStore.celsRefusedThisMoment]) —, each where [unread] keeps
/// it: the canvas told of one that reads, its note taken back, and so it
/// comes back with nothing said (the app solved it).
///
/// 🗣️an-edit-can-start-from-an-empty-cel-when-its-room-file-misses-a-read-Q6
/// a (유저 2026-12-18: 「a로하자」): 「못 읽은 셀이 있을 때만 2초마다 다시
/// 읽고, 읽히면 조용히 돌아온다」. ↩️A cel the canvas could not read stayed
/// blank, with nothing said, till an edit of it read it again — the
/// surface held its file a moment and let go, and the frame was white
/// paper till the next stroke (검증/서피스 12-18).
///
/// ⛔Not a timer that runs for nothing: it is set only while a note stands,
/// and the next pass waits for this one to end — a cel whose file is busy
/// is tried as a busy file is ([UnreadPictures.readAgain]), off the UI
/// thread.
final class UnreadCelsReadAgain {
  UnreadCelsReadAgain({
    required UnreadableCels noted,
    required BrushFrameStore store,
    required UnreadPictures unread,
    this.every = const Duration(seconds: 2),
  }) : _noted = noted,
       _store = store,
       _unread = unread {
    _noted.revision.addListener(_heard);
    _store.refusedThisMomentMoved.addListener(_heard);
    _heard();
  }

  final UnreadableCels _noted;
  final BrushFrameStore _store;
  final UnreadPictures _unread;

  /// Every cel that could not be read, as of now.
  Set<BrushFrameKey> get _unreadNow => {
    ..._noted.noted,
    ..._store.celsRefusedThisMoment,
  };

  /// How long the app waits between passes.
  final Duration every;

  Timer? _next;
  bool _reading = false;
  bool _disposed = false;

  /// Whether a pass is set to come — a test's word that none runs while
  /// no cel is noted.
  bool get isSet => _next != null || _reading;

  void _heard() {
    if (_disposed || _next != null || _reading || _unreadNow.isEmpty) {
      return;
    }
    _next = Timer(every, _pass);
  }

  Future<void> _pass() async {
    _next = null;
    _reading = true;
    try {
      for (final cel in _unreadNow) {
        if (_disposed) {
          return;
        }
        if (await _unread.readAgain(cel) && !_disposed) {
          _noted.clear(cel);
        }
      }
    } finally {
      _reading = false;
    }
    _heard();
  }

  void dispose() {
    _disposed = true;
    _noted.revision.removeListener(_heard);
    _store.refusedThisMomentMoved.removeListener(_heard);
    _next?.cancel();
    _next = null;
  }
}
