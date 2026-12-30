import 'dart:async';

import 'package:flutter/foundation.dart' show visibleForTesting;

import '../../models/brush_frame_key.dart';
import '../../models/movie_cel.dart' show movieCelOf;
import '../../services/brush_frame_store.dart' show BrushFrameStore;
import '../../services/cel_content_notes.dart' show UnreadableCels;
import '../../services/flutter_test_run.dart';
import '../dialogs/unread_cel_window.dart' show UnreadPictures;

/// The cels that could not be read read again by the app, [every] so
/// often while any is — a making of it threw ([UnreadableCels]) or its
/// kept bytes would not read the last time they were read
/// ([BrushFrameStore.celsRefusedThisMoment]) —, each where [unread] keeps
/// it: whatever shows it told of one that reads, its note taken back, and so
/// it comes back with nothing said (the app solved it) — one another reader
/// read meanwhile too ([_waiting]).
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
    required List<BrushFrameStore> stores,
    required UnreadPictures unread,
    this.every = const Duration(seconds: 2),
  }) : _noted = noted,
       _stores = stores,
       _unread = unread {
    _noted.revision.addListener(_heard);
    for (final store in _stores) {
      store.refusedThisMomentMoved.addListener(_heard);
    }
    _heard();
  }

  /// Whether a session reads its unread cels again by itself — the app's
  /// way, and a test's that asks. ⛔Off by itself under a test's clock, as
  /// the walk is (`RenderCaches.walkFollowsHistory`): a cel left unread at
  /// the end of a test leaves the next pass's timer set, and the binding's
  /// timer invariant trips on it before the session's tearDown disposes it
  /// — the export windows' tests of a cel that will not read, 2026-12-19.
  /// ⛔Not a zero wait, as the warm debounce has: a pass that ends with a
  /// cel still unread sets the next.
  @visibleForTesting
  static bool byItself = !underFlutterTest;

  /// A session's reader, where it reads by itself ([byItself]).
  static UnreadCelsReadAgain? ofASession({
    required UnreadableCels noted,
    required List<BrushFrameStore> stores,
    required UnreadPictures unread,
  }) => byItself
      ? UnreadCelsReadAgain(noted: noted, stores: stores, unread: unread)
      : null;

  final UnreadableCels _noted;

  /// Every store a cel of the project can live in
  /// (`RenderCaches.celStores`). ↩️The drawings' alone till 2026-12-27: a
  /// sheet's handwriting that would not read stood unread till something
  /// else happened to ask for it (card
  /// sheet-and-viewer-writing-that-would-not-read-is-not-read-again).
  final List<BrushFrameStore> _stores;
  final UnreadPictures _unread;

  /// Every cel that could not be read, as of now — but a movie's: what a
  /// movie that did not open turned out to be is remembered, and its file
  /// asked again only where the hand asks (`MovieCelHydrator.readAgain`,
  /// 「갱신」). Opened again every two seconds, one this PC has no decoder
  /// of would cost a try of it for ever.
  Set<BrushFrameKey> get _unreadNow => {
    for (final cel in _noted.noted)
      if (movieCelOf(cel.pictureId.cel) == null) cel,
    for (final store in _stores) ...store.celsRefusedThisMoment,
  };

  /// The cels heard to be unread whose reading none was told of yet. ⛔Not
  /// only those unread still: one a step of the playhead or a save read
  /// meanwhile is unread no more, and what was drawn without it and asks
  /// again only as it is told — a cut's thumbnail (`_rendered` there
  /// remembers a failure at what it was asked of) — stood without it till
  /// the next edit.
  final Set<BrushFrameKey> _waiting = {};

  /// How long the app waits between passes.
  final Duration every;

  Timer? _next;
  bool _reading = false;
  bool _disposed = false;

  /// Whether a pass is set to come — a test's word that none runs while
  /// no cel is noted.
  bool get isSet => _next != null || _reading;

  void _heard() {
    if (_disposed) {
      return;
    }
    _waiting.addAll(_unreadNow);
    if (_next != null || _reading || _waiting.isEmpty) {
      return;
    }
    _next = Timer(every, _pass);
  }

  Future<void> _pass() async {
    _next = null;
    _reading = true;
    try {
      for (final cel in [..._waiting]) {
        if (_disposed) {
          return;
        }
        if (await _unread.readAgain(cel) && !_disposed) {
          _waiting.remove(cel);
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
    for (final store in _stores) {
      store.refusedThisMomentMoved.removeListener(_heard);
    }
    _next?.cancel();
    _next = null;
  }
}
