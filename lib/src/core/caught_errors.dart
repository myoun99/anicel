import 'dart:io' show Directory, Platform;

import 'package:flutter/foundation.dart';

import 'call_chain.dart';
import 'stroke_by_the_span.dart';
import 'the_newest_kept.dart';

/// 🗣️F-655-Q1 (유저 2026-12-08): 「디버그 창에 「잡힌 예외」 줄」 — THE NEWEST
/// ERRORS THE APP CAUGHT AND WENT ON PAST, each with the calls it came down:
/// a build that threw (a release build leaves its grey box in the picture
/// and says nothing else — F-655's pill, 「알약 일부분이 버튼이 사라짐」), a
/// gate read in one, a future failed with no one to hear it. The debug
/// window writes them, its rows always there, and its copy button takes
/// them with the rest.
///
/// 🚨COUNTED ALWAYS, as a press's aftermath is ([PressAftermath]): the
/// window is opened after what it is asked about. What a hearing costs:
/// its words and its stack, kept for the newest [kept].
abstract final class CaughtErrors {
  /// How many are kept — a row each, under the heading: what the system
  /// column has room for on the Galaxy Tab's screen (관제 2026-11-24:
  /// 「갤탭 한 화면에 잘림 없이」).
  static const int kept = 2;

  static final List<({String said, List<String> calls})> _heard = [];

  /// Hears what both doors report, for the app's lifetime: `main`, once —
  /// each still tells whom it told.
  ///
  /// ⛔SECOND: `EngineRefusals.install` wraps the same two doors. Two, so
  /// not merged (3의 규칙, CLAUDE.md 절대명령 1); a third merges the three.
  static void install() {
    final reported = FlutterError.onError;
    FlutterError.onError = (details) {
      hear(details.exception, details.stack);
      reported?.call(details);
    };
    final uncaught = PlatformDispatcher.instance.onError;
    PlatformDispatcher.instance.onError = (error, stack) {
      hear(error, stack);
      return uncaught?.call(error, stack) ?? false;
    };
  }

  /// [error], thrown down [stack], kept as the newest: its first line, the
  /// user's home in it written `~` ([_homeFolded]), and the calls it came
  /// down by their names ([callChainOf]) — the app's own, which say where
  /// in it, or every one where none of them is.
  static void hear(Object error, StackTrace? stack) => keepTheNewest(
    _heard,
    (said: _homeFolded('$error'.split('\n').first), calls: _callsOf(stack)),
    kept,
  );

  /// 🗣️the-debug-windows-caught-row-can-show-a-files-place-Q1 = mask (유저
  /// 2026-12-15, 「제안대로하자.」): a bug is reported with a picture of
  /// this window, and a file's error names its path — on Windows
  /// `C:\Users\<name>\…`, the user's name. The home is written `~` once,
  /// as it is heard, so the window and its copy say the same: the folders
  /// under it and the file's name stay, for finding the cause.
  static String _homeFolded(String said) => _homes.fold(
    said,
    (folded, home) => folded.replaceAll(home, '~'),
  );

  /// The homes a path may begin with, each as it may be written — either
  /// separator, and on Windows any case: `%USERPROFILE%`, `$HOME` (on iOS
  /// the app's own container) and on Android, where neither is set, the
  /// app's own folder. Read here, where the error is heard, as
  /// `dart:io` tells them.
  static final List<RegExp> _homes = [
    for (final home in [
      Platform.environment['USERPROFILE'],
      Platform.environment['HOME'],
      if (Platform.isAndroid) Directory.systemTemp.parent.path,
    ])
      ?_pathAt(home),
  ];

  /// [home] wherever it starts a path: not inside a longer folder's name
  /// on either side. None for a home of fewer than two parts (`/`, `C:`),
  /// which would fold what is no one's.
  static RegExp? _pathAt(String? home) {
    final parts = (home ?? '').split(RegExp(r'[\\/]'));
    while (parts.isNotEmpty && parts.last.isEmpty) {
      parts.removeLast();
    }
    if (parts.length < 2) {
      return null;
    }
    return RegExp(
      '(?<![\\w.\\-])${parts.map(RegExp.escape).join(r'[\\/]')}'
      r'''(?=[\\/'"\s,;)\]]|$)''',
      caseSensitive: !Platform.isWindows,
    );
  }

  static List<String> _callsOf(StackTrace? stack) {
    if (stack == null) {
      return const [];
    }
    final own = callChainOf(stack, within: 'package:anicel/');
    return own.isEmpty ? callChainOf(stack) : own;
  }

  /// The window's rows: its heading, then one to each of the [kept] —
  /// newest first, what it said and the calls it came down — the ones not
  /// caught yet blank, and none said while none was.
  static List<String> lines() => [
    'CAUGHT  error  < where',
    for (var row = 0; row < kept; row += 1)
      switch (_heard.reversed.elementAtOrNull(row)) {
        final caught? => callChainRows(
          ' ${caught.said}  ',
          caught.calls,
          width: StrokeByTheSpan.rowWidth,
          rows: 1,
        ).first,
        null when row == 0 => ' none',
        null => '',
      },
  ];

  /// Lets go of what was heard: a test's start.
  @visibleForTesting
  static void forget() => _heard.clear();
}
