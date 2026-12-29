import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/app_language.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/brush_history_policy.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/brush_frame_edit_session_store.dart';
import 'package:anicel/src/services/brush_frame_editing_coordinator.dart';
import 'package:anicel/src/services/brush_frame_store.dart'
    show BrushFrameStore, CelKeptIn, CelReadMiss, CelUnreadableNow;
import 'package:anicel/src/ui/dialogs/unread_cel_window.dart';
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/widgets/app_tooltip.dart';
import 'package:anicel/src/ui/theme/app_theme.dart' show buildAppTheme;
import 'package:anicel/src/ui/widgets/app_window.dart';

import '../../helpers/a_cel_of_one_tile.dart';
import '../../helpers/app_faces.dart';
import '../../helpers/cels_kept_in_a_file.dart';

/// The window a cel whose picture would not read opens — an edit's four
/// ways out and an export's two, in ONE window (cards an-edit-can-start-
/// from-an-empty-cel-when-its-room-file-misses-a-read-Q2 ·
/// an-export-goes-out-without-a-cel-it-could-not-read-a-moment-Q1).
void main() {
  const what = ['Cut 3 · A · cel 2 (frame 5)'];
  const window = ValueKey<String>('unread-cel-window');
  const cancel = ValueKey<String>('unread-cel-cancel');
  const reset = ValueKey<String>('unread-cel-reset');
  const lastSaved = ValueKey<String>('unread-cel-last-saved');
  const fromHistory = ValueKey<String>('unread-cel-from-history');
  const readAgain = ValueKey<String>('unread-cel-read-again');

  test('🚨an edit asks of every cel it reaches, not of the first — those '
      'that would not read, and none that does', () {
    const canvas = CanvasSize(width: 64, height: 64);
    BrushFrameKey cel(String frame) => BrushFrameKey(
      projectId: const ProjectId('p'),
      trackId: const TrackId('t'),
      cutId: const CutId('c'),
      layerId: const LayerId('l'),
      pictureId: PictureId.first(FrameId(frame)),
    );
    final (reads, gone, goneToo) = (cel('1'), cel('2'), cel('3'));
    final store = BrushFrameStore();
    addTearDown(store.dispose);
    keepInAFileThatIsGone(store, {
      gone: aCelOfManyColours(canvas, 0),
      goneToo: aCelOfManyColours(canvas, 1),
    });
    store.storeBakedSurface(reads, aCelOfManyColours(canvas, 2));

    final unread = UnreadCelsOfAnEdit.among(
      BrushFrameEditingCoordinator(
        initialFrameKey: reads,
        frameStore: store,
        sessionStore: BrushFrameEditSessionStore(canvasSize: canvas),
        historyPolicy: const BrushHistoryPolicy(),
      ),
      [reads, gone, goneToo],
    );
    expect(unread.cels, [gone, goneToo]);
  });

  test('the window says why of the cel that says the most — gone over '
      'busy, then the first — in the file it was kept in', () {
    CelUnreadableNow miss(String frame, CelReadMiss why, CelKeptIn keptIn) =>
        CelUnreadableNow(
          BrushFrameKey(
            projectId: const ProjectId('p'),
            trackId: const TrackId('t'),
            cutId: const CutId('c'),
            layerId: const LayerId('l'),
            pictureId: PictureId.first(FrameId(frame)),
          ),
          why: why,
          keptIn: keptIn,
        );
    final strings = AppText.strings;
    const gone = CelReadMiss.gone;
    const busy = CelReadMiss.busy;
    const torn = CelReadMiss.torn;
    final (file, room) = (CelKeptIn.projectFile, CelKeptIn.runsRoom);

    expect(unreadCelWhyWords([miss('1', gone, file)]), strings.unreadCelFileGone);
    expect(unreadCelWhyWords([miss('1', busy, file)]), strings.unreadCelFileBusy);
    expect(unreadCelWhyWords([miss('1', torn, file)]), strings.unreadCelFileTorn);
    expect(unreadCelWhyWords([miss('1', gone, room)]), strings.unreadCelRoomGone);
    expect(unreadCelWhyWords([miss('1', busy, room)]), strings.unreadCelRoomBusy);
    expect(unreadCelWhyWords([miss('1', torn, room)]), strings.unreadCelRoomBusy);
    expect(
      unreadCelWhyWords([miss('1', busy, file), miss('2', gone, room)]),
      strings.unreadCelRoomGone,
      reason: 'a gone one is said over a busy one before it',
    );
    expect(
      unreadCelWhyWords([
        miss('1', busy, room),
        miss('2', torn, file),
      ]),
      strings.unreadCelFileTorn,
      reason: 'and a torn one: no wait brings it back',
    );
    expect(
      unreadCelWhyWords([
        miss('1', torn, file),
        miss('2', gone, file),
      ]),
      strings.unreadCelFileGone,
    );
    expect(
      unreadCelWhyWords([miss('1', busy, room), miss('2', busy, file)]),
      strings.unreadCelRoomBusy,
      reason: 'of two alike, the first',
    );
  });
  const leaveOut = ValueKey<String>('unread-cel-leave-out');

  Future<void> open(
    WidgetTester tester,
    List<UnreadCelWay> Function() ways,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        // ⚠️In the middle: a tap on the barrier's corner must not land on
        // the button that opens the window again.
        home: Scaffold(
          body: Center(
            child: Builder(
              builder: (context) => TextButton(
                onPressed: () => unawaited(
                  askOfAnUnreadCel(
                    context,
                    what: what,
                    why: AppText.strings.unreadCelRoomGone,
                    ways: ways(),
                  ),
                ),
                child: const Text('go'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    expect(find.byKey(window), findsOneWidget, reason: '⛔premise: open');
  }

  AppWindowAction action(WidgetTester tester, Key key) => tester
      .widget<AppWindowActionButton>(
        find.byWidgetPredicate(
          (widget) =>
              widget is AppWindowActionButton && widget.action.actionKey == key,
        ),
      )
      .action;

  String tooltipOf(WidgetTester tester, Key key) => tester
      .widget<AppTooltip>(
        find.ancestor(of: find.byKey(key), matching: find.byType(AppTooltip)),
      )
      .message;

  List<Key?> order(WidgetTester tester) => [
    for (final button in tester.widgetList<AppWindowActionButton>(
      find.byType(AppWindowActionButton),
    ))
      button.action.actionKey,
  ];

  group('an edit', () {
    var reads = 0;
    var readsAs = false;
    var taken = 0;
    var blanked = 0;
    var restored = 0;
    var takes = true;
    var restores = true;
    late Completer<bool> holdTheRead;

    setUp(() {
      reads = 0;
      readsAs = false;
      taken = 0;
      blanked = 0;
      restored = 0;
      takes = true;
      restores = true;
      holdTheRead = Completer<bool>()..complete(false);
    });

    List<UnreadCelWay> edit({
      bool saved = true,
      bool held = true,
      bool onDisk = false,
    }) => waysToDrawOnAnUnreadCel(
      readAgain: () {
        reads += 1;
        return holdTheRead.isCompleted
            ? Future.value(readsAs)
            : holdTheRead.future;
      },
      takeLastSaved: saved ? () async => (taken += 1) > 0 && takes : null,
      takeHeld: held ? () => (restored += 1) > 0 && restores : null,
      historyHoldsThemOnDisk: onDisk,
      startBlank: () => blanked += 1,
    );

    testWidgets('says WHAT would not read and WHY, and its five ways out — '
        'cancel, reset, the last saved, from the history, read again — each '
        'with what it leaves behind', (tester) async {
      await open(tester, edit);
      expect(find.text(AppText.strings.unreadCelTitle), findsOneWidget);
      expect(find.text(AppText.strings.unreadCelRoomGone), findsOneWidget);
      expect(
        find.text(what.single),
        findsOneWidget,
        reason: 'the fold over what would not read starts open — the list '
            'is what the window is about',
      );
      expect(order(tester), [
        cancel,
        reset,
        lastSaved,
        fromHistory,
        readAgain,
      ]);
      expect(
        [
          for (final key in [cancel, reset, lastSaved, fromHistory, readAgain])
            tooltipOf(tester, key),
        ],
        [
          AppText.strings.unreadCelCancelTip,
          AppText.strings.unreadCelResetTip,
          AppText.strings.unreadCelLastSavedTip,
          AppText.strings.unreadCelFromHistoryTip,
          AppText.strings.unreadCelReadAgainToDraw,
        ],
      );
      expect(action(tester, readAgain).emphasis, AppWindowActionEmphasis.primary);
      expect(
        [action(tester, reset).emphasis, action(tester, lastSaved).emphasis],
        everyElement(AppWindowActionEmphasis.danger),
        reason: 'both throw work away',
      );
    });

    testWidgets('a read that reads nothing leaves the window over the same '
        'picture; one that reads takes it down', (tester) async {
      await open(tester, edit);
      await tester.tap(find.byKey(readAgain));
      await tester.pumpAndSettle();
      expect(reads, 1);
      expect(find.byKey(window), findsOneWidget);
      expect(find.text(what.single), findsOneWidget);

      readsAs = true;
      await tester.tap(find.byKey(readAgain));
      await tester.pumpAndSettle();
      expect(reads, 2);
      expect(find.byKey(window), findsNothing);
      expect([taken, blanked, restored], [0, 0, 0]);
    });

    // 🚨관제 12-18 20:0x (투명화 원칙): a way that did not take says so —
    // the window's title, in the place of the one it opened with.
    for (final (way, says) in [
      (readAgain, () => AppText.strings.unreadCelStillUnread),
      (lastSaved, () => AppText.strings.unreadCelLastSavedUnread),
      (fromHistory, () => AppText.strings.unreadCelFromHistoryFailed),
    ]) {
      testWidgets('🚨$way that did not take says so, the window up over the '
          'same picture', (tester) async {
        takes = false;
        restores = false;
        await open(tester, edit);
        expect(find.text(AppText.strings.unreadCelTitle), findsOneWidget);

        await tester.tap(find.byKey(way));
        await tester.pumpAndSettle();
        expect(find.byKey(window), findsOneWidget);
        // ⛔Mutation: the title left as it opened → pressed, and nothing
        // said it was tried.
        expect(find.text(says()), findsOneWidget);
        expect(find.text(AppText.strings.unreadCelTitle), findsNothing);
        expect(find.text(what.single), findsOneWidget);
      });
    }

    testWidgets('while it reads again, no other way can be pressed — a '
        'reset does not land under a read', (tester) async {
      holdTheRead = Completer<bool>();
      await open(tester, edit);
      await tester.tap(find.byKey(readAgain));
      await tester.pump();
      expect(
        [for (final key in [cancel, reset, lastSaved, fromHistory, readAgain])
          action(tester, key).onPressed],
        everyElement(isNull),
      );
      await tester.tap(find.byKey(reset), warnIfMissed: false);
      await tester.pump();
      expect(blanked, 0);

      holdTheRead.complete(false);
      await tester.pumpAndSettle();
      expect(find.byKey(window), findsOneWidget);
      expect(action(tester, reset).onPressed, isNotNull, reason: 'back');
    });

    testWidgets('reset starts it blank, the last saved takes it, the '
        'history restores it, cancel changes nothing — each takes the window '
        'down', (tester) async {
      for (final (key, expected) in [
        (reset, [0, 1, 0]),
        (lastSaved, [1, 0, 0]),
        (fromHistory, [0, 0, 1]),
        (cancel, [0, 0, 0]),
      ]) {
        taken = 0;
        blanked = 0;
        restored = 0;
        await open(tester, edit);
        await tester.tap(find.byKey(key));
        await tester.pumpAndSettle();
        expect([taken, blanked, restored], expected, reason: '$key');
        expect(find.byKey(window), findsNothing, reason: '$key');
        expect(reads, 0);
      }
    });

    testWidgets('a picture the project file keeps no saved one of keeps the '
        'button where it is, greyed, saying why', (tester) async {
      await open(tester, () => edit(saved: false));
      expect(order(tester), [
        cancel,
        reset,
        lastSaved,
        fromHistory,
        readAgain,
      ]);
      expect(action(tester, lastSaved).onPressed, isNull);
      expect(
        tooltipOf(tester, lastSaved),
        AppText.strings.unreadCelNoLastSavedTip,
      );
      await tester.tap(find.byKey(lastSaved), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(find.byKey(window), findsOneWidget);
      expect(taken, 0);
    });

    for (final (onDisk, tip) in [
      (true, () => AppText.strings.unreadCelHistoryOnDiskTip),
      (false, () => AppText.strings.unreadCelNoHistoryTip),
    ]) {
      testWidgets('a picture the history holds in no RAM keeps 기록에서 '
          '되살리기 where it is, greyed, saying '
          '${onDisk ? 'it is on disk' : 'there is no step of it'} (-Q4 a)', (
        tester,
      ) async {
        await open(tester, () => edit(held: false, onDisk: onDisk));
        expect(order(tester), [
          cancel,
          reset,
          lastSaved,
          fromHistory,
          readAgain,
        ]);
        expect(action(tester, fromHistory).onPressed, isNull);
        expect(tooltipOf(tester, fromHistory), tip());
        await tester.tap(find.byKey(fromHistory), warnIfMissed: false);
        await tester.pumpAndSettle();
        expect(find.byKey(window), findsOneWidget);
        expect(restored, 0);
      });
    }

    testWidgets('a restore that would not take leaves the window over the '
        'same picture', (tester) async {
      await open(
        tester,
        () => waysToDrawOnAnUnreadCel(
          readAgain: () async => false,
          takeLastSaved: null,
          takeHeld: () => (restored += 1) < 0,
          historyHoldsThemOnDisk: false,
          startBlank: () => blanked += 1,
        ),
      );
      await tester.tap(find.byKey(fromHistory));
      await tester.pumpAndSettle();
      expect(restored, 1);
      expect(find.byKey(window), findsOneWidget);
    });
  });

  /// The ways out of the window that are none of its buttons.
  final walkingAway = <(String, Future<void> Function(WidgetTester))>[
    ('a tap on the barrier', (tester) => tester.tapAt(const Offset(3, 3))),
    ('escape', (tester) => tester.sendKeyEvent(LogicalKeyboardKey.escape)),
  ];

  for (final (way, leave) in walkingAway) {
    testWidgets('⛔premise: $way takes an edit\'s window down, doing nothing '
        '— as its cancel does', (tester) async {
      var did = 0;
      await open(
        tester,
        () => waysToDrawOnAnUnreadCel(
          readAgain: () async => (did += 1) < 0,
          takeLastSaved: () async => (did += 1) > 0,
          takeHeld: () => (did += 1) > 0,
          historyHoldsThemOnDisk: false,
          startBlank: () => did += 1,
        ),
      );
      await leave(tester);
      await tester.pumpAndSettle();
      expect(find.byKey(window), findsNothing);
      expect(did, 0);
    });
  }

  group('an export', () {
    var left = 0;
    var reads = 0;
    List<UnreadCelWay> export() => waysToExportPastAnUnreadCel(
      readAgain: () async {
        reads += 1;
        return false;
      },
      leaveOut: () => left += 1,
    );

    setUp(() {
      left = 0;
      reads = 0;
    });

    testWidgets('has two ways — leave it out, read again — and stands till '
        'one is pressed', (tester) async {
      await open(tester, export);
      expect(order(tester), [leaveOut, readAgain]);
      expect(tooltipOf(tester, leaveOut), AppText.strings.unreadCelLeaveOutTip);
      expect(
        tooltipOf(tester, readAgain),
        AppText.strings.unreadCelReadAgainToExport,
      );

      for (final (way, leave) in walkingAway) {
        await leave(tester);
        await tester.pumpAndSettle();
        expect(find.byKey(window), findsOneWidget, reason: way);
      }

      await tester.tap(find.byKey(readAgain));
      await tester.pumpAndSettle();
      expect([reads, left], [1, 0]);
      expect(find.byKey(window), findsOneWidget);
      expect(find.text(AppText.strings.unreadCelStillUnread), findsOneWidget);

      await tester.tap(find.byKey(leaveOut));
      await tester.pumpAndSettle();
      expect([reads, left], [1, 1]);
      expect(find.byKey(window), findsNothing);
    });
  });

  for (final language in AppLanguage.values) {
    testWidgets('${language.name}: the five ways fit the window', (
      tester,
    ) async {
      await loadTheAppFaces();
      // Five share the footer evenly: on a screen as wide as the smallest the
      // app is measured on — the Galaxy Tab stands at 1691 logical (2960 px
      // at 280 dpi), wider still at its 70% UI — never the test's 800.
      await tester.binding.setSurfaceSize(const Size(1200, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      AppText.settings.value = AppLanguageSettings(
        programLanguage: language,
        notationLanguage: language,
      );
      addTearDown(() => AppText.settings.value = const AppLanguageSettings());
      await open(
        tester,
        () => waysToDrawOnAnUnreadCel(
          readAgain: () async => false,
          takeLastSaved: () async => true,
          takeHeld: () => true,
          historyHoldsThemOnDisk: false,
          startBlank: () {},
        ),
      );
      expect(tester.takeException(), isNull);
      // One line each, as the cancel beside them: a label the footer's
      // even share wraps reads as two buttons stacked.
      final oneLine = tester.getSize(find.text(AppText.strings.commonCancel));
      for (final label in [
        AppText.strings.unreadCelReset,
        AppText.strings.unreadCelLastSaved,
        AppText.strings.unreadCelFromHistory,
        AppText.strings.unreadCelReadAgain,
      ]) {
        expect(
          tester.getSize(find.text(label)).height,
          oneLine.height,
          reason: label,
        );
      }
    });
  }
}
