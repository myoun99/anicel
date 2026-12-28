import 'dart:ui' show Offset;

import '../../native/os_input_trace.dart' show OsPlace, OsPlaces;

/// 🔬EVERY PLACE THE OS HAS FOR THE NEWEST TOUCH, message by message — for
/// the copy alone ([lines]), where the runner says them (iOS's).
///
/// 🗣️F-611, the fourth time (유저 2026-12-28, an iPhone and a finger:
/// 「안고쳐졋어. 제대로 근본적으로 구조적으로 고치고있는거맞나?」). 🔬Their
/// stroke, copied point by point: wherever the finger turned back along an
/// axis, that axis stood still for 6 to 12 samples and then went on at the
/// finger's own pace — some 9 px of play, in what
/// `preciseLocation(in:)` answered of the merged touches. Whether UIKit
/// knows better anywhere is the question: a guess at the next touch that
/// moves while the axis stands would say so.
abstract final class TouchPlaces {
  /// The most messages of a touch kept, its first: twenty seconds of them.
  static const int _most = 2400;

  static int? _contact;
  static final List<OsPlaces> _said = [];

  /// The OS's word of where a touch is: the newest to land is followed, and
  /// any other passed over.
  static void heard(OsPlaces places) {
    if (places.landed) {
      _contact = places.contact;
      _said.clear();
    } else if (places.contact != _contact) {
      return;
    }
    if (_said.length < _most) {
      _said.add(places);
    }
  }

  /// A line a message, in the OS's own points and in milliseconds since the
  /// touch landed: where the touch is; the same in the window, if it is not
  /// the same; how wide it lies; the samples merged into it; and where the OS
  /// guesses it goes next. A finer place follows its own after a `~`, where
  /// there is one. Nothing where no runner says any.
  static List<String> lines() {
    if (_said.isEmpty) {
      return const [];
    }
    final landed = _said.first.own.at;
    String place(Offset at) =>
        '${at.dx.toStringAsFixed(3)},${at.dy.toStringAsFixed(3)}';
    String sample(OsPlace one) =>
        '${((one.at - landed) / 1000).toStringAsFixed(2)}:${place(one.where)}'
        '${one.finer == one.where ? '' : '~${place(one.finer)}'}';
    return [
      'touch places ${_said.length} messages',
      for (final (:own, :window, :radius, :merged, :guessed, contact: _,
              landed: _) in _said)
        [
          sample(own),
          if (window != own.where) 'window=${place(window)}',
          'r=${radius.toStringAsFixed(2)}',
          'merged',
          ...merged.map(sample),
          'guessed',
          ...guessed.map(sample),
        ].join(' '),
    ];
  }

  /// No touch heard yet.
  static void forget() {
    _contact = null;
    _said.clear();
  }
}
