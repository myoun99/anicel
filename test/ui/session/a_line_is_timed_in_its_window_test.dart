import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/timeline_coverage.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/timeline/instance_editor_commands.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/a_conte_with_words.dart';
import '../../helpers/number_pad_keyboard.dart';
import '../../helpers/text_finders.dart';

/// 🗣️유저 2026-12-29 (card the-conte-paper-is-edited-on-the-paper): 「현재
/// 편집창은 시간은 조절안하니까 추가로 se블록의 시간도 조절할수있는 항목
/// 넣고 … 패널 기준 시작위치항목도 넣자」 · 「시작 0+3이고 길이 2+0이면
/// 패널기준 0+3위치에서 2+0의 블록이 생기는거지」.
///
/// The film ([aConteWithWords]): cut a [0, 8) with panels at 0 and 4, cut c
/// [8, 16) with one, cut d [16, 24) with no conte.
void main() {
  const row = LayerId('se');

  /// The film with [lines] on its S row: where each starts on the track and
  /// how long it is.
  EditorSessionManager filmWith(Map<int, int> lines) {
    final film = aConteWithWords();
    final s = EditorSessionManager(
      initialProject: film.copyWith(
        tracks: [
          film.tracks.single.copyWith(
            seLayers: [
              Layer(
                id: row,
                name: 'S1',
                kind: LayerKind.se,
                frames: [
                  for (final start in lines.keys)
                    Frame(
                      id: FrameId('line-$start'),
                      duration: 1,
                      name: 'line $start',
                      seName: 'A子',
                    ),
                ],
                timeline: {
                  for (final MapEntry(key: start, value: length)
                      in lines.entries)
                    start: TimelineExposure.drawing(
                      FrameId('line-$start'),
                      length: length,
                    ),
                },
              ),
            ],
          ),
        ],
      ),
    );
    addTearDown(s.dispose);
    return s;
  }

  List<TimelineDrawingBlock> blocksOf(EditorSessionManager s) =>
      drawingBlocks(s.activeTrack.seLayers.single.timeline);

  /// Each line: the cel it is, where it stands and how long.
  List<(FrameId, int, int)> linesOf(EditorSessionManager s) => [
    for (final block in blocksOf(s))
      (block.frameId, block.startIndex, block.length),
  ];

  /// Stands the first line of [s] at [start], [length] long.
  void place(
    EditorSessionManager s, {
    required int start,
    required int length,
  }) {
    final line = blocksOf(s).first;
    s.seEntries.placeSeLine(
      row,
      (start: line.startIndex, length: line.length),
      start: start,
      length: length,
    );
  }

  test('a line is counted from the head of the conte panel it starts in — '
      'its cut\'s where that has no conte, the track\'s past every cut', () {
    final s = filmWith({5: 2});
    int from(int frame) => s.seEntries.panelStartOf(row, frame);

    expect([from(0), from(3), from(4), from(7)], [0, 0, 4, 4]);
    expect([from(8), from(15)], [8, 8]);
    expect([from(16), from(23)], [16, 16]);
    expect(from(24), 0);
  });

  test('🎯a line stands where it is put, as long as it is given — one undo, '
      'and none for the place it has', () {
    final s = filmWith({5: 2});

    place(s, start: 5, length: 2);
    expect(s.historyManager.canUndo, isFalse);

    place(s, start: 9, length: 5);
    expect(linesOf(s), [(const FrameId('line-5'), 9, 5)]);

    s.historyManager.undo();
    expect(linesOf(s), [(const FrameId('line-5'), 5, 2)]);
  });

  test('a line made shorter goes as far as its new length lets it, before '
      'the one after it', () {
    final s = filmWith({0: 3, 4: 2});
    place(s, start: 2, length: 2);
    expect(linesOf(s), [
      (const FrameId('line-0'), 2, 2),
      (const FrameId('line-4'), 4, 2),
    ]);
  });

  test('a line made longer goes there first, and then pushes the one after '
      'it as its comma does', () {
    final s = filmWith({0: 1, 4: 2});
    place(s, start: 2, length: 5);
    expect(linesOf(s), [
      (const FrameId('line-0'), 2, 5),
      (const FrameId('line-4'), 7, 2),
    ]);
  });

  /// The number a count of the window shows.
  String shown(WidgetTester tester, String key) => tester
      .widget<Text>(
        find
            .descendant(
              of: find.byKey(ValueKey<String>(key)),
              matching: find.anyText(),
            )
            .first,
      )
      .data!;

  Future<void> press(WidgetTester tester, String key) async {
    await tester.tap(find.byKey(ValueKey<String>(key)));
    await tester.pumpAndSettle();
  }

  for (final (door, open) in [
    (
      'the timeline\'s',
      (BuildContext context, EditorSessionManager s) {
        s.selectCut(const CutId('a'));
        s.selectLayer(row);
        s.selectFrameIndex(6);
        return editActiveInstance(context, s);
      },
    ),
    (
      'the storyboard\'s',
      (BuildContext context, EditorSessionManager s) =>
          editSeEntryInstance(context, s, layerId: row, globalFrame: 6),
    ),
  ]) {
    testWidgets('🎯$door window gives the line\'s start in its panel and its '
        'length, and OK stands it there in one undo with the rest', (
      tester,
    ) async {
      final s = filmWith({5: 2});
      late BuildContext context;
      await tester.binding.setSurfaceSize(const Size(900, 1000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (c) {
                context = c;
                return const SizedBox();
              },
            ),
          ),
        ),
      );

      final closed = open(context, s);
      await tester.pumpAndSettle();
      await press(tester, 'se-line-start-entry-frames');
      await press(tester, 'se-line-length-entry-frames');
      expect(shown(tester, 'se-line-start-field'), '1');
      expect(shown(tester, 'se-line-length-field'), '2');

      await typeOnThePad(tester, 'se-line-start-field', '6');
      expect(shown(tester, 'se-line-length-field'), '2', reason: 'it moves');
      await typeOnThePad(tester, 'se-line-length-field', '3');
      await tester.enterText(
        find.byKey(const ValueKey<String>('se-dialogue-field')),
        'やめて',
      );
      expect(linesOf(s), [
        (const FrameId('line-5'), 5, 2),
      ], reason: 'nothing before OK');
      await press(tester, 'instance-edit-ok-button');
      await closed;

      expect(linesOf(s), [(const FrameId('line-5'), 10, 3)]);
      expect(s.activeTrack.seLayers.single.frames.single.name, 'やめて');

      s.historyManager.undo();
      expect(linesOf(s), [(const FrameId('line-5'), 5, 2)]);
      expect(s.activeTrack.seLayers.single.frames.single.name, 'line 5');
    });
  }

  // The window grew two rows with the line's time: what it shows no longer
  // fits a phone, and a finger has to get to all of it.
  for (final (where, screen, keyboard) in [
    ('a phone on its side', const Size(800, 360), 0.0),
    ('a phone with its keyboard up', const Size(400, 800), 320.0),
  ]) {
    testWidgets('🎯on $where a finger gets to the line\'s start and length, '
        'and OK and Cancel stay in sight the while', (tester) async {
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = screen
        ..viewInsets = FakeViewPadding(bottom: keyboard);
      addTearDown(tester.view.reset);
      final s = filmWith({5: 2});
      late BuildContext context;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (c) {
                context = c;
                return const SizedBox();
              },
            ),
          ),
        ),
      );
      final closed = editSeEntryInstance(
        context,
        s,
        layerId: row,
        globalFrame: 6,
      );
      await tester.pumpAndSettle();

      Rect at(String key) => tester.getRect(find.byKey(ValueKey<String>(key)));
      final seen = Rect.fromLTRB(
        0,
        0,
        screen.width,
        screen.height - keyboard,
      );
      bool within(Rect whole, Rect part) =>
          whole.contains(part.topLeft) &&
          whole.contains(part.bottomRight - const Offset(0.01, 0.01));
      void theButtonsAreSeen() {
        for (final key in [
          'instance-edit-ok-button',
          'instance-edit-cancel-button',
        ]) {
          expect(within(seen, at(key)), isTrue, reason: '$key ${at(key)}');
        }
      }

      final body = tester.getRect(
        find
            .descendant(
              of: find.byKey(const ValueKey<String>('instance-edit-dialog')),
              matching: find.byType(SingleChildScrollView),
            )
            .first,
      );
      expect(within(seen, body), isTrue, reason: 'the body $body');
      theButtonsAreSeen();
      expect(
        within(body, at('se-line-start-field')) &&
            within(body, at('se-line-length-field')) &&
            within(body, at('se-dialogue-field')),
        isFalse,
        reason: '⛔전제: the window is taller than this screen',
      );

      // By the body's own edge, which no control stands on.
      for (final key in ['se-line-start-field', 'se-line-length-field']) {
        for (var swipes = 0; !within(body, at(key)); swipes += 1) {
          expect(swipes, lessThan(40), reason: '$key is never reached');
          final down = at(key).bottom > body.bottom;
          await tester.dragFrom(
            body.centerLeft + const Offset(2, 0),
            Offset(0, down ? -40 : 40),
          );
          await tester.pumpAndSettle();
          theButtonsAreSeen();
        }
        expect(find.byKey(ValueKey<String>(key)).hitTestable(), findsOneWidget);
      }

      await press(tester, 'instance-edit-ok-button');
      await closed;
      expect(find.byKey(const ValueKey('instance-edit-dialog')), findsNothing);
      expect(linesOf(s), [
        (const FrameId('line-5'), 5, 2),
      ], reason: 'the way there changed nothing');
    });
  }
}
