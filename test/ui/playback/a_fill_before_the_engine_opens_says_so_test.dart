import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/native/engine_frame_tools.dart'
    show appEngineFrameTools;
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/a_fill_on_a_session.dart';
import '../../helpers/the_apps_engine_let_go.dart';

/// A launch holds the hand till the engine is open (`appEngineGetsReady`):
/// a fill asked before it came through a door left open, and fails by
/// name — 🗣️관제 2026-11-08: 「멈춘 화면보다 이름 있는 실패」. ↩️It filled
/// nothing and said nothing: a test that pressed the bucket before the
/// engine opened went red as a fill that missed (card
/// a-fill-before-the-engine-tools-open-says-nothing).
///
/// The name fits every time the engine's tools are not there — a lost
/// device's too, till the new one opens. ↩️It said 「before the engine was
/// open」 then as well (card a-fill-says-before-the-engine-was-open-when-
/// the-engine-was-lost).
void main() {
  // The engine's letters read the app's bundle.
  TestWidgetsFlutterBinding.ensureInitialized();
  final failsByName = throwsA(
    isA<StateError>().having(
      (error) => error.message,
      'message',
      contains('while the engine\'s tools were not open'),
    ),
  );

  EditorSessionManager aSession() => sessionOfRows(
    [drawingRow('A')],
    canvasSize: const CanvasSize(width: 8, height: 8),
    cels: const {},
    standOn: const LayerId('A'),
  );

  test('a fill pressed before the engine is open fails by name', () async {
    theAppHasNoEngineYet();
    final session = aSession();
    expect(
      session.playbackRig.framePictures.store.toolsOpen,
      isNull,
      reason: '⛔premise: nothing opened the engine',
    );

    await expectLater(
      Future.sync(() => fillPressedOn(session, CanvasPoint(x: 2, y: 2))),
      failsByName,
    );
  });

  // ↩️It let a store go with tools it never had — a session made before the
  // engine opened — so it walked the first test's way again (검증/메인PC,
  // 12-16: the pin stayed green with its let-go struck out).
  test('a fill pressed after the app lost its engine\'s device, before the '
      'next engine opens, fails by the same name', () async {
    await appEngineFrameTools;
    final session = aSession();
    final store = session.playbackRig.framePictures.store;
    expect(store.toolsOpen, isNotNull, reason: '⛔premise: the engine open');

    theAppsEngineLostAndLetGo();
    await Future<void>.delayed(Duration.zero);
    expect(
      store.toolsOpen,
      isNull,
      reason: '⛔premise: the store let go, the next engine not open yet',
    );

    await expectLater(
      Future.sync(() => fillPressedOn(session, CanvasPoint(x: 2, y: 2))),
      failsByName,
    );
  });
}
