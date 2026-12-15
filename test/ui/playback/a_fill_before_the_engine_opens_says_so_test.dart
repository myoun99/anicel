import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/a_fill_on_a_session.dart';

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

  test('a fill pressed after the store let go with its lost device\'s '
      'tools fails by the same name', () async {
    final session = aSession();
    session.playbackRig.framePictures.store.letGoWithItsTools();

    await expectLater(
      Future.sync(() => fillPressedOn(session, CanvasPoint(x: 2, y: 2))),
      failsByName,
    );
  });
}
