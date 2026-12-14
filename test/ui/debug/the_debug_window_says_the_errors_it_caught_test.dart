import 'dart:io' show FileSystemException, Platform;
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/core/caught_errors.dart';
import 'package:anicel/src/ui/debug/debug_window.dart';
import 'package:anicel/src/ui/debug/measurement_mode.dart';
import 'package:anicel/src/ui/diagnostics/memory_census.dart';

import '../../helpers/app_faces.dart';

/// 🗣️F-655-Q1 (유저 2026-12-08): 「디버그 창에 「잡힌 예외」 줄」 — the
/// errors the app caught and went on past are kept from the first frame,
/// and the debug window writes them, its rows always there (「없으면
/// 「없음」」), and its copy button takes them.
void main() {
  setUp(CaughtErrors.forget);
  tearDown(CaughtErrors.forget);

  test('with none caught its rows stand blank under a none, as many as '
      'when they are full', () {
    final rows = CaughtErrors.lines();
    expect(rows.first, startsWith('CAUGHT'));
    expect(rows[1], ' none');
    expect(rows.skip(2).every((row) => row.isEmpty), isTrue);

    for (var n = 0; n < CaughtErrors.kept + 1; n += 1) {
      _theGateThrew('error $n');
    }
    expect(CaughtErrors.lines(), hasLength(rows.length));
  });

  test('an error caught says what it said and the calls it came down, the '
      'newest first, the oldest let go past the kept', () {
    for (var n = 0; n < CaughtErrors.kept + 1; n += 1) {
      _theGateThrew('error $n');
    }
    final rows = CaughtErrors.lines().skip(1).toList();

    expect(rows.first, contains('error ${CaughtErrors.kept}'));
    expect(rows.join('\n'), contains('_theGateThrew'));
    expect(rows.join('\n'), isNot(contains('error 0')), reason: 'let go');
  });

  test('where it says it was is the app\'s own call — not the library\'s '
      'nearer one — and every call where none is the app\'s', () {
    CaughtErrors.hear(
      StateError('Bad state: No element'),
      StackTrace.fromString(
        '#0      Iterable.single (dart:core/iterable.dart:694:25)\n'
        '#1      TimelineToolbarPanelContext.canMerge '
        '(package:anicel/src/ui/timeline/toolbar_panel_context.dart:346:3)\n',
      ),
    );
    expect(CaughtErrors.lines()[1], contains('canMerge'));
    expect(CaughtErrors.lines()[1], isNot(contains('single')));

    CaughtErrors.hear(
      StateError('a library\'s own'),
      StackTrace.fromString('#0      Iterable.single (dart:core/x.dart:1:1)\n'),
    );
    expect(CaughtErrors.lines()[1], contains('single'));
  });

  // 🗣️the-debug-windows-caught-row-can-show-a-files-place-Q1 = mask (유저
  // 2026-12-15, 「제안대로하자.」): the window is sent as a picture, so the
  // user's home — on Windows their name — is written ~.
  final home =
      Platform.environment['USERPROFILE'] ?? Platform.environment['HOME'];
  test('a file\'s error names its path from the user\'s home as ~, '
      'either separator — the folders under it and its name stay, and '
      'another\'s folder beside it is not folded', () {
    final sep = Platform.pathSeparator;
    String heard(String path) {
      CaughtErrors.hear(FileSystemException('Cannot open file', path), null);
      return CaughtErrors.lines()[1];
    }

    final row = heard('$home${sep}Documents${sep}cut.anicel');
    expect(row, contains('~${sep}Documents${sep}cut.anicel'));
    expect(row.toLowerCase(), isNot(contains(home!.toLowerCase())));

    final slashed = home.replaceAll(r'\', '/');
    expect(heard('$slashed/Documents/cut.anicel'), contains(
      '~/Documents/cut.anicel',
    ));

    expect(heard('${home}x${sep}cut.anicel'), contains('${home}x'));
    expect(heard('x$home${sep}cut.anicel'), contains('x$home'));
    if (Platform.isWindows) {
      expect(heard('${home.toUpperCase()}${sep}cut.anicel'), contains(
        '~${sep}cut.anicel',
      ), reason: 'a Windows path is one in any case');
    }
  }, skip: home == null ? 'no home in this environment' : false);

  test('installed, it hears a build that threw and a future failed with '
      'no one to hear it — and each door still tells whom it told', () {
    final told = <Object>[];
    final reported = FlutterError.onError;
    final uncaught = PlatformDispatcher.instance.onError;
    FlutterError.onError = (details) => told.add(details.exception);
    PlatformDispatcher.instance.onError = (error, _) {
      told.add(error);
      return true;
    };
    addTearDown(() {
      FlutterError.onError = reported;
      PlatformDispatcher.instance.onError = uncaught;
    });
    CaughtErrors.install();

    FlutterError.reportError(
      FlutterErrorDetails(exception: StateError('a build threw')),
    );
    PlatformDispatcher.instance.onError!(
      StateError('a future failed'),
      StackTrace.empty,
    );

    final said = CaughtErrors.lines().join('\n');
    expect(said, contains('a build threw'));
    expect(said, contains('a future failed'));
    expect(told, hasLength(2), reason: 'each door told its own too');
  });

  testWidgets('the window writes them, and the copy takes them with the '
      'rest', (tester) async {
    await loadTheAppFaces();
    addTearDown(MeasurementMode.reset);
    Finder said(Pattern words) => find.descendant(
      of: find.byKey(DebugWindow.linesKey),
      matching: find.textContaining(words),
    );

    await tester.pumpWidget(
      const MaterialApp(home: DebugWindowHost(child: SizedBox())),
    );
    MeasurementMode.debugWindow.value = true;
    await tester.pump();
    expect(said(CaughtErrors.lines().first), findsOneWidget);
    expect(said(RegExp(r'^ none$')), findsOneWidget);

    final rows = CaughtErrors.lines();
    final DebugReading reading = (
      stats: null,
      census: const MemoryCensus(
        footprintBytes: 0,
        items: [],
        gpuMemoryIsRam: false,
        videoMemory: null,
      ),
      blocks: null,
      stages: null,
      clocked: false,
      paths: const [],
      engine: const [],
      budgets: const [],
      stroke: const [],
      press: const [],
      caught: rows,
    );
    expect(everyLine(reading), containsAllInOrder(rows));
  });
}

void _theGateThrew(String said) {
  try {
    throw StateError(said);
  } on StateError catch (error, stack) {
    CaughtErrors.hear(error, stack);
  }
}
