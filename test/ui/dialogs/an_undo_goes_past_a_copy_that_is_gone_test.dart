import 'dart:async';

import 'package:anicel/src/models/app_language.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/brush_frame_store.dart'
    show CelKeptIn, CelReadMiss, CelUnreadableNow;
import 'package:anicel/src/ui/dialogs/unread_cel_window.dart';
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/theme/app_theme.dart' show buildAppTheme;
import 'package:anicel/src/ui/widgets/app_window.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/app_faces.dart';

/// 🗣️an-edit-can-start-from-an-empty-cel-when-its-room-file-misses-a-read-Q5
/// a (유저 2026-12-18): an undo or a redo that stops on a copy its step kept,
/// and that is gone, can let the steps left that way go — and only there: a
/// copy that is held for a moment reads again, and a cel's own picture is
/// not the history's to let go of.
void main() {
  const cel = BrushFrameKey(
    projectId: ProjectId('p'),
    trackId: TrackId('t'),
    cutId: CutId('c'),
    layerId: LayerId('l'),
    pictureId: PictureId.first(FrameId('f')),
  );
  const window = ValueKey<String>('unread-cel-window');
  const cancel = ValueKey<String>('unread-cel-cancel');
  const clear = ValueKey<String>('unread-cel-clear-history');
  const readAgain = ValueKey<String>('unread-cel-read-again');

  late int taken;
  late List<bool> letGo;
  setUp(() {
    taken = 0;
    letGo = [];
  });

  /// A step — an [undo] or a redo — that stops on [cel] every time, pressed.
  Future<void> pressed(
    WidgetTester tester, {
    required CelReadMiss why,
    required CelKeptIn keptIn,
    bool undo = true,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: Scaffold(
          body: Center(
            child: Builder(
              builder: (context) => TextButton(
                onPressed: () => unawaited(
                  takePastAnUnreadPicture(
                    context,
                    () async {
                      taken += 1;
                      throw CelUnreadableNow(cel, why: why, keptIn: keptIn);
                    },
                    unread: const _ReadsAgain(),
                    pastAGoneStep: wayToLetStepsGo(
                      undo: undo,
                      letGo: () => letGo.add(undo),
                    ),
                  ),
                ),
                child: const Text('step'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('step'));
    await tester.pumpAndSettle();
    expect(find.byKey(window), findsOneWidget, reason: '⛔premise');
  }

  List<Key?> ways(WidgetTester tester) => [
    for (final button in tester.widgetList<AppWindowActionButton>(
      find.byType(AppWindowActionButton),
    ))
      button.action.actionKey,
  ];

  for (final undo in [true, false]) {
    testWidgets('🚨${undo ? 'an undo' : 'a redo'} whose copy is gone lets the '
        'steps left go, and is not taken again', (tester) async {
      await pressed(
        tester,
        why: CelReadMiss.gone,
        keptIn: CelKeptIn.history,
        undo: undo,
      );

      expect(ways(tester), [cancel, clear, readAgain]);
      final strings = AppText.strings;
      expect(
        find.text(
          undo ? strings.unreadCelClearUndo : strings.unreadCelClearRedo,
        ),
        findsOneWidget,
      );
      await tester.tap(find.byKey(clear));
      await tester.pumpAndSettle();

      expect(letGo, [undo]);
      expect(find.byKey(window), findsNothing);
      expect(taken, 1);
    });
  }

  testWidgets('read again where it is gone still, the way is there again',
      (tester) async {
    await pressed(
      tester,
      why: CelReadMiss.gone,
      keptIn: CelKeptIn.history,
    );

    await tester.tap(find.byKey(readAgain));
    await tester.pumpAndSettle();

    expect(taken, 2, reason: '⛔premise: taken anew');
    // ⛔Mutation: not handed on → the second window has two ways.
    expect(ways(tester), [cancel, clear, readAgain]);
    expect(letGo, isEmpty);
  });

  for (final (:why, :keptIn, :said) in [
    (
      why: CelReadMiss.busy,
      keptIn: CelKeptIn.history,
      said: 'a copy held for a moment',
    ),
    (
      why: CelReadMiss.gone,
      keptIn: CelKeptIn.runsRoom,
      said: 'a cel whose own picture is gone',
    ),
  ]) {
    testWidgets('⛔$said has two ways: no step goes for it', (tester) async {
      await pressed(tester, why: why, keptIn: keptIn);

      expect(ways(tester), [cancel, readAgain]);
    });
  }

  for (final (language, undo) in [
    for (final language in AppLanguage.values)
      for (final undo in [true, false]) (language, undo),
  ]) {
    testWidgets('${language.name}: the three ways of ${undo ? 'an undo' : 'a '
        'redo'} fit the window', (tester) async {
      await loadTheAppFaces();
      AppText.settings.value = AppLanguageSettings(
        programLanguage: language,
        notationLanguage: language,
      );
      addTearDown(() => AppText.settings.value = const AppLanguageSettings());
      await pressed(
        tester,
        why: CelReadMiss.gone,
        keptIn: CelKeptIn.history,
        undo: undo,
      );

      expect(tester.takeException(), isNull);
      final strings = AppText.strings;
      // One line each, as the cancel beside them.
      final oneLine = tester.getSize(find.text(strings.commonCancel));
      for (final label in [
        if (undo) strings.unreadCelClearUndo else strings.unreadCelClearRedo,
        strings.unreadCelReadAgain,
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

/// Every picture read again reads: a step's copy is no cel's own, so its cel
/// reads while the copy is gone.
final class _ReadsAgain implements UnreadPictures {
  const _ReadsAgain();

  @override
  Map<BrushFrameKey, String> namesOf(Iterable<BrushFrameKey> cels) => {
    for (final cel in cels) cel: 'A · cel 1',
  };

  @override
  Future<bool> readAgain(BrushFrameKey cel) async => true;
}
