import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_camera.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/ui/canvas/canvas_touch_contacts.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/storyboard_tab_host.dart';

import '../../helpers/named_finders.dart';
import '../../helpers/storyboard_host.dart';
import '../../helpers/timeline_host.dart';

/// 🗣️I-182 (유저 2026-11-30): 「레이어 선택, 일반적인 프로툴처럼 쉬프트
/// 누른채로 대상레이어 선택하면 현재랑 대상이랑 범위선택하는기능. 이는
/// 범위선택가능한 곳 모두」.
///
/// A Shift press on a rail row selects from the row the rail stands on to
/// the row pressed — the sweep's own span, over the rows the rail draws —
/// and stands nowhere new; Shift held into a drag sweeps on from the same
/// row and moves nothing. On the timeline's rail and the conte's alike: one
/// row widget (`LayerRowDragTarget`) answers both.
///
/// ⚠️Every press is a real pointer on a row's NAME (`timeline-layer-name-…`)
/// — the pick a Shift press must not make is the name's own.
const _track = TrackId('i182-track');

Layer _row(String id, {LayerKind kind = LayerKind.animation}) =>
    Layer(id: LayerId(id), name: id.toUpperCase(), kind: kind, frames: const []);

Project _project() => Project(
  id: const ProjectId('i182'),
  name: 'I-182',
  createdAt: DateTime.utc(2026, 11, 30),
  tracks: [
    Track(
      id: _track,
      name: 'V1',
      cuts: [
        Cut(
          id: const CutId('i182-cut'),
          name: 'c1',
          duration: 12,
          canvasSize: const CanvasSize(width: 640, height: 360),
          camera: CutCamera.empty(),
          layers: [_row('a'), _row('b'), _row('c'), _row('d')],
        ),
      ],
      seLayers: [
        _row('s1', kind: LayerKind.se),
        _row('s2', kind: LayerKind.se),
        _row('s3', kind: LayerKind.se),
      ],
    ),
  ],
);

Set<TimelineRowAddress> _rows(List<String> ids) => {
  for (final id in ids) LayerRowAddress(LayerId(id)),
};

Set<SelectableRowAddress> _selected(EditorSessionManager session) =>
    session.rowSelectionVerbs.rowSelection.value.toSet();

Future<void> _press(
  WidgetTester tester,
  Finder at, {
  PointerDeviceKind kind = PointerDeviceKind.mouse,
}) async {
  final gesture = await tester.startGesture(tester.getCenter(at), kind: kind);
  await tester.pump();
  await gesture.up();
  await tester.pumpAndSettle();
}

Future<void> _shiftPress(WidgetTester tester, Finder at) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
  await _press(tester, at);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
}

/// A finger resting on the glass, as the app's census hears one.
void _restAFinger() {
  CanvasTouchContacts.noteAppWide(
    const PointerDownEvent(pointer: 77, kind: PointerDeviceKind.touch),
  );
  addTearDown(
    () => CanvasTouchContacts.noteAppWide(
      const PointerUpEvent(pointer: 77, kind: PointerDeviceKind.touch),
    ),
  );
}

void main() {
  group("the timeline's rail", () {
    Finder name(String id) => find.named('timeline-layer-name-$id');
    List<String> order(EditorSessionManager session) => [
      for (final layer in session.requireActiveCut.layers)
        if (layer.kind == LayerKind.animation) layer.id.value,
    ];

    testWidgets('a Shift press selects from the row you stand on to the row '
        'pressed, and stands where it stood', (tester) async {
      final session = await pumpTimelineHost(tester, _project());
      await _press(tester, name('b'));
      expect(session.currentRow, const LayerRowAddress(LayerId('b')));
      expect(_selected(session), isEmpty, reason: '⛔전제: a click selects none');

      await _shiftPress(tester, name('d'));

      expect(_selected(session), _rows(['b', 'c', 'd']));
      expect(
        session.currentRow,
        const LayerRowAddress(LayerId('b')),
        reason: 'the press selects, it does not stand',
      );
    });

    testWidgets('Shift held into a drag sweeps on from the row you stand on, '
        'and moves no row — from inside the selection too', (tester) async {
      final session = await pumpTimelineHost(tester, _project());
      await _press(tester, name('d'));
      await _shiftPress(tester, name('b'));
      expect(_selected(session), _rows(['b', 'c', 'd']), reason: '⛔전제');
      final before = order(session);

      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      final from = tester.getCenter(name('c'));
      final to = tester.getCenter(name('a'));
      final gesture = await tester.startGesture(
        from,
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      for (var step = 1; step <= 4; step += 1) {
        await gesture.moveTo(Offset.lerp(from, to, step / 4)!);
        await tester.pump();
      }
      await gesture.up();
      await tester.pumpAndSettle();
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);

      expect(_selected(session), _rows(['a', 'b', 'c', 'd']));
      expect(order(session), before, reason: 'a Shift drag never moves rows');
      expect(session.currentRow, const LayerRowAddress(LayerId('d')));
    });

    testWidgets("a pen's press beside a resting finger is the Shift press", (
      tester,
    ) async {
      final session = await pumpTimelineHost(tester, _project());
      await _press(tester, name('a'));
      _restAFinger();

      await _press(tester, name('c'), kind: PointerDeviceKind.stylus);

      expect(_selected(session), _rows(['a', 'b', 'c']));
      expect(session.currentRow, const LayerRowAddress(LayerId('a')));
    });

    testWidgets('a plain press after it stands there and lets the range go, '
        'as every press does (T10)', (tester) async {
      final session = await pumpTimelineHost(tester, _project());
      await _press(tester, name('a'));
      await _shiftPress(tester, name('c'));
      expect(_selected(session), _rows(['a', 'b', 'c']), reason: '⛔전제');

      await _press(tester, name('d'));

      expect(_selected(session), isEmpty);
      expect(session.currentRow, const LayerRowAddress(LayerId('d')));
    });
  });

  group("the conte's rail", () {
    final rail = find.byKey(
      const ValueKey<String>('storyboard-track-label-rail'),
    );
    Finder name(String text) =>
        find.descendant(of: rail, matching: find.text(text)).first;
    EditorSessionManager sessionOf(WidgetTester tester) => tester
        .widget<StoryboardTabHost>(find.byType(StoryboardTabHost))
        .session;

    testWidgets('a Shift press selects from the row the conte stands on to '
        'the row pressed', (tester) async {
      await pumpStoryboardHost(
        tester,
        _project(),
        surface: const Size(1400, 1300),
      );
      final session = sessionOf(tester);
      await _press(tester, name('S1'));
      final standing = session.currentRow;
      expect(_selected(session), isEmpty, reason: '⛔전제');

      await _shiftPress(tester, name('S3'));

      expect(_selected(session), _rows(['s1', 's2', 's3']));
      expect(session.currentRow, standing);
    });

    testWidgets('a Shift press on the V row''s label selects from the S row '
        'stood on down to it', (tester) async {
      await pumpStoryboardHost(
        tester,
        _project(),
        surface: const Size(1400, 1300),
      );
      final session = sessionOf(tester);
      await _press(tester, name('S1'));

      await _shiftPress(
        tester,
        find.byKey(
          const ValueKey<String>('storyboard-track-label-row-i182-track'),
        ),
      );

      expect(_selected(session), {
        const LayerRowAddress(LayerId('s1')),
        const TrackRowAddress(_track),
      });
    });
  });
}
