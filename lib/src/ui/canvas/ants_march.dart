import 'dart:async' show Timer, unawaited;

import 'package:flutter/animation.dart';
import 'package:flutter/scheduler.dart' show SchedulerBinding;
import 'package:flutter/widgets.dart' show AppLifecycleListener;

import '../dashed_path.dart' show antsDashes;
import 'ants.dart';
import 'picture_up_view.dart';

/// THE ONE MARCH OF A CANVAS'S ANTS — a selection's that stands, a line's in
/// the hand, one from another start —, and who draws them: the canvas's
/// picture where it is seen beneath the window, and the app where it is not,
/// or where the picture cannot ([areNow]).
///
/// By the display's frames while the app draws any, and by a timer while the
/// picture alone does. ⛔Not by the display's then: a ticker asks the app for
/// a frame at each of them, and those keep the picture's own waiting.
/// 🔬Surface Pro 11, 2027-01-01: a lasso in the hand stood 10 ms behind the
/// pen with the ticker and 6.9 without, and with it a picture in ten was not
/// seen at all; a stroke drawn within a selection was seen in half of its.
///
/// ⚠️Neither while the app draws no frame — its window put away, another app
/// over it. A ticker stands then by itself; a timer goes on, and the engine
/// would draw a picture at every step of it for nobody.
final class AntsMarch {
  AntsMarch(TickerProvider vsync, this.picture)
    : _byFrames = AnimationController(vsync: vsync, duration: _aPeriod) {
    _byFrames.addListener(_byFramesOnTo);
    picture.addListener(_keep);
    _window = AppLifecycleListener(onStateChange: (_) => _keep());
  }

  /// How long the ants take to come where the next of them were.
  static const Duration _aPeriod = Duration(milliseconds: 600);

  static const Duration _aStep = Duration(milliseconds: 16);
  static final double _onAStep =
      antsDashes.period * (_aStep.inMicroseconds / _aPeriod.inMicroseconds);

  /// The canvas's picture, which has the ants in it that are told it.
  final PictureUpView picture;

  final AnimationController _byFrames;
  Timer? _byTimer;
  late final AppLifecycleListener _window;

  /// How far along a period the ants the app draws are: what their painters
  /// repaint by.
  Animation<double> get inTheApp => _byFrames;

  /// Whose ants the app draws.
  final Set<Object> _drawnByTheApp = Set.identity();

  /// [teller]'s ants are now [inThePicture], where that is seen beneath the
  /// window, and [byTheApp] says whether the app draws any of [teller]'s.
  void areNow(
    Object teller, {
    List<Ants> inThePicture = const [],
    required bool byTheApp,
  }) {
    if (byTheApp) {
      _drawnByTheApp.add(teller);
    } else {
      _drawnByTheApp.remove(teller);
    }
    picture.ants.areNow(teller, inThePicture);
    _keep();
  }

  void _keep() {
    if (_disposed) {
      return;
    }
    final byFrames = _drawnByTheApp.isNotEmpty;
    if (byFrames && !_byFrames.isAnimating) {
      // On from where the picture's are: they are seen to go from one to the
      // other.
      _byFrames.value = picture.ants.phase / antsDashes.period;
      unawaited(_byFrames.repeat());
    } else if (!byFrames && _byFrames.isAnimating) {
      _byFrames.stop();
    }
    if (!byFrames &&
        picture.holdsTheAnts &&
        !picture.ants.isEmpty &&
        SchedulerBinding.instance.framesEnabled) {
      _byTimer ??= Timer.periodic(
        _aStep,
        (_) => picture.ants.marchTo(
          (picture.ants.phase + _onAStep) % antsDashes.period,
        ),
      );
    } else {
      _byTimer?.cancel();
      _byTimer = null;
    }
  }

  void _byFramesOnTo() =>
      picture.ants.marchTo(_byFrames.value * antsDashes.period);

  bool _disposed = false;

  void dispose() {
    _disposed = true;
    picture.removeListener(_keep);
    _window.dispose();
    _byTimer?.cancel();
    _byFrames.dispose();
  }
}
