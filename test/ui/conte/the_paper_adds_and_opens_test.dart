import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/track_frame_range.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/storyboard_layer_policy.dart'
    show storyboardLayerForCut;
import 'package:anicel/src/ui/theme/app_theme.dart' show AppColors;
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show OffsetLayer;
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/a_conte_paper.dart';
import '../../helpers/a_conte_with_words.dart';
import '../../helpers/number_pad_keyboard.dart';

/// 🗣️유저 2026-12-29 (card the-conte-paper-is-edited-on-the-paper):
/// 「콘티용지패널은 그냥 컷번호칸쪽의 아래쪽을 패널추가로하고, 컷 추가를 그
/// 왼쪽 여백쪽의 컷 사이에 + 두자 … 그리고 컷이름누르면 컷이름 변경가능하고 …
/// 초던 컷이름이던 누르면 창뜸. 브러시허용켜도 +는 존재하고 조작가능」.
///
/// The film: cut a [0, 8) of two panels, c [8, 16) of one, d [16, 24) with
/// no conte ([aConteWithWords]) — four rows of the page.
void main() {
  List<Cut> cutsOf(EditorSessionManager s) =>
      s.repository.requireProject().tracks.single.cuts;

  List<(String, int)> lengthsOf(EditorSessionManager s) => [
    for (final cut in cutsOf(s)) (cut.name, cut.duration),
  ];

  for (final brush in [false, true]) {
    final how = brush ? 'with the brush on' : 'with the brush off';

    testWidgets('🎯$how, the ＋ between two cuts puts a second of a cut there, '
        'named and stood in as a new cut is — one undo', (tester) async {
      final (s, _) = await pumpContePaper(tester, brush: brush);

      await tester.tap(keyed('conte-add-cut-after-a'));
      await tester.pumpAndSettle();

      expect([for (final (name, _) in lengthsOf(s)) name], [
        'a',
        'B',
        'c',
        'd',
      ]);
      expect(cutsOf(s)[1].duration, 24);
      expect([for (final cut in cutsOf(s)) cut.leadingGapFrames], [0, 0, 0, 0]);
      expect(s.activeCutOrNull?.id, cutsOf(s)[1].id);

      s.historyManager.undo();
      expect(lengthsOf(s), [('a', 8), ('c', 8), ('d', 8)]);
    });

    testWidgets('$how, the ＋ at a cut\'s foot puts a panel at its end, stood '
        'on — one undo', (tester) async {
      final (s, _) = await pumpContePaper(tester, brush: brush);
      s.selectCut(const CutId('d'));
      await tester.pumpAndSettle();

      await tester.tap(keyed('conte-add-panel-a'));
      await tester.pumpAndSettle();

      expect(lengthsOf(s), [('a', 32), ('c', 8), ('d', 8)]);
      final row = storyboardLayerForCut(cutsOf(s).first)!;
      expect(row.timeline.keys, [0, 4, 8]);
      expect(s.activeCutOrNull?.id, const CutId('a'));
      expect(s.currentFrameIndex, 8);
      expect(s.activeLayerId, row.id);

      s.historyManager.undo();
      expect(lengthsOf(s), [('a', 8), ('c', 8), ('d', 8)]);
    });
  }

  // 🗣️F-350 (유저 2026-10-12): 「한번에 바로 삭제해야하는데」.
  for (final add in ['conte-add-panel-a', 'conte-add-cut-after-a']) {
    testWidgets('🎯what the ＋ $add made from another cut stood in goes by one '
        'press of undo, and comes again by one', (tester) async {
      final (s, _) = await pumpContePaper(tester);
      s.selectCut(const CutId('d'));
      await tester.pumpAndSettle();

      await tester.tap(keyed(add));
      await tester.pumpAndSettle();
      final added = lengthsOf(s);
      expect(added, isNot([('a', 8), ('c', 8), ('d', 8)]));

      s.undo();
      await tester.pumpAndSettle();
      expect(lengthsOf(s), [('a', 8), ('c', 8), ('d', 8)]);
      s.redo();
      await tester.pumpAndSettle();
      expect(lengthsOf(s), added);
    });
  }

  testWidgets('a ＋ under the pointer is lifted, a cut\'s with the line its '
      'cut goes in on from its circle on', (tester) async {
    await pumpContePaper(tester);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);

    Future<Color Function(Offset at)> shown() async {
      await tester.pump();
      // The root's layer stands on the view's own pixels.
      final ratio = tester.view.devicePixelRatio;
      final view = tester.binding.renderViews.first;
      final image = (await tester.runAsync(
        () => (view.debugLayer! as OffsetLayer).toImage(
          Offset.zero & view.size * ratio,
        ),
      ))!;
      final bytes = (await tester.runAsync(image.toByteData))!;
      final width = image.width;
      image.dispose();
      return (Offset at) {
        final i =
            ((at.dy * ratio).floor() * width + (at.dx * ratio).floor()) * 4;
        return Color.fromARGB(
          255,
          bytes.getUint8(i),
          bytes.getUint8(i + 1),
          bytes.getUint8(i + 2),
        );
      };
    }

    final ink = AppColors.addGlyph(enabled: true);
    Color over(Color ground, double share) =>
        Color.alphaBlend(ink.withValues(alpha: share), ground);
    Matcher near(Color color) => isA<Color>().having(
      (shown) => [
        for (final (a, b) in [
          (shown.r, color.r),
          (shown.g, color.g),
          (shown.b, color.b),
        ])
          ((a - b) * 255).abs() <= 2,
      ],
      'is near $color',
      everyElement(isTrue),
    );
    for (final (key, line) in const [
      ('conte-add-cut-after-a', true),
      ('conte-add-panel-a', false),
    ]) {
      final middle = tester.getCenter(keyed(key));
      // Over the glyph, inside the circle, and on past the circle.
      final inCircle = middle + const Offset(0, -8);
      final beside = middle + const Offset(14, 0);
      final rest = await shown();
      expect(rest(inCircle), near(over(Colors.white, 0.16)), reason: key);
      await mouse.moveTo(middle);
      final lit = await shown();
      expect(lit(inCircle), near(over(Colors.white, 0.36)), reason: key);
      expect(lit(beside), near(line ? ink : rest(beside)), reason: key);
      await mouse.moveTo(Offset.zero);
      final after = await shown();
      expect(after(inCircle), rest(inCircle), reason: key);
      expect(after(beside), rest(beside), reason: key);
    }
  });

  testWidgets('the first ＋ puts a cut before the film\'s first, the last '
      'after its last', (tester) async {
    final (s, _) = await pumpContePaper(tester);

    await tester.tap(keyed('conte-add-cut-after-'));
    await tester.pumpAndSettle();
    await tester.tap(keyed('conte-add-cut-after-d'));
    await tester.pumpAndSettle();

    final names = [for (final cut in cutsOf(s)) cut.name];
    expect(names, hasLength(5));
    expect(names.sublist(1, 4), ['a', 'c', 'd']);
    expect(s.activeCutOrNull?.id, cutsOf(s).last.id);
  });

  testWidgets('a film with no cut offers one ＋, over its first row, and it '
      'makes the first cut', (tester) async {
    final film = aConteWithWords();
    final (s, _) = await pumpContePaper(
      tester,
      film: film.copyWith(
        tracks: [film.tracks.single.copyWith(cuts: const [])],
      ),
    );

    await tester.tap(keyed('conte-add-cut-after-'));
    await tester.pumpAndSettle();

    expect(lengthsOf(s), [('1', 24)]);
    expect(s.activeCutOrNull?.id, cutsOf(s).single.id);
  });

  testWidgets('🎯a cut\'s name opens the window that names it, over the cut '
      'stood in; under it the box goes to the cell as before', (tester) async {
    final (s, page) = await pumpContePaper(tester);
    final m = page.metrics;
    final x = (m.cutColumnLeft + m.cutColumnRight) / 2;

    await pressPaper(tester, Offset(x, m.rowTop(2) + 12));

    expect(s.activeCutOrNull?.id, const CutId('c'));
    final field = keyed('rename-cut-text-field');
    expect(field, findsOneWidget);
    await tester.enterText(field, '12B');
    await tester.tap(keyed('rename-cut-confirm-button'));
    await tester.pumpAndSettle();
    expect([for (final (name, _) in lengthsOf(s)) name], ['a', '12B', 'd']);

    await pressPaper(tester, Offset(x, m.rowTop(0) + m.rowHeight / 2));
    expect(s.activeCutOrNull?.id, const CutId('a'));
    expect(field, findsNothing);
  });

  /// Presses the length [of] a cell and gives [frames] to the window it
  /// opens — under [prefix].
  Future<void> giveLength(
    WidgetTester tester, {
    required String of,
    required String prefix,
    required int frames,
  }) async {
    await tester.tap(keyed(of));
    await tester.pumpAndSettle();
    expect(keyed('$prefix-dialog'), findsOneWidget);
    await tester.tap(keyed('$prefix-entry-frames'));
    await tester.pump();
    await typeOnThePad(tester, '$prefix-field', '$frames');
    await tester.tap(keyed('$prefix-apply'));
    await tester.pumpAndSettle();
  }

  testWidgets('🎯a length pressed opens the window that sets it: the total at '
      'a cut\'s foot the cut\'s, a panel\'s own the panel\'s', (tester) async {
    final (s, page) = await pumpContePaper(tester);
    Iterable<int?> panels() => storyboardLayerForCut(
      cutsOf(s).first,
    )!.timeline.values.map((panel) => panel.length);

    await giveLength(
      tester,
      of: 'conte-panel-length-of-a-0',
      prefix: 'conte-panel-length',
      frames: 6,
    );
    expect(panels(), [6, 4], reason: 'the first panel\'s');
    expect(lengthsOf(s), [('a', 10), ('c', 8), ('d', 8)]);
    expect(s.activeCutOrNull?.id, const CutId('a'));

    await giveLength(
      tester,
      of: 'conte-panel-length-of-a-1',
      prefix: 'conte-panel-length',
      frames: 5,
    );
    expect(panels(), [6, 5], reason: 'the last panel\'s, over the total');

    await giveLength(
      tester,
      of: 'conte-cut-length-of-a-1',
      prefix: 'cut-end-line',
      frames: 20,
    );
    expect(lengthsOf(s), [('a', 20), ('c', 8), ('d', 8)]);
    expect(panels(), [6, 14]);

    // One panel prints one length: its cut's.
    await giveLength(
      tester,
      of: 'conte-cut-length-of-c-0',
      prefix: 'cut-end-line',
      frames: 9,
    );
    expect(lengthsOf(s), [('a', 20), ('c', 9), ('d', 8)]);
  });

  testWidgets('🎯a panel\'s length is its own: a band held over it and the '
      'next hands it to neither', (tester) async {
    final (s, page) = await pumpContePaper(tester);
    s.trackFrameRangeSelection.value = TrackFrameRangeSelection(
      trackId: wordsTrack,
      anchorRow: conteRowOfWords,
      startFrame: 0,
      endFrameExclusive: 8,
    );
    await tester.pumpAndSettle();

    await giveLength(
      tester,
      of: 'conte-panel-length-of-a-0',
      prefix: 'conte-panel-length',
      frames: 6,
    );
    final row = storyboardLayerForCut(cutsOf(s).first)!;
    expect([for (final panel in row.timeline.values) panel.length], [6, 4]);
    expect(lengthsOf(s), [('a', 10), ('c', 8), ('d', 8)]);

    s.historyManager.undo();
    expect(s.historyManager.canUndo, isFalse, reason: 'it was one');
    s.edgeDrag.setBlockLength(row.id, start: 0, length: 4);
    expect(s.historyManager.canUndo, isFalse, reason: 'it was so already');
  });

  // 🗣️유저 2026-12-29 (-Q5): 「대사는 추천대로 같이가고」.
  testWidgets('🎯what the paper adds or makes longer takes the lines after it '
      'along, in the one undo', (tester) async {
    final film = aConteWithWords();
    final (s, page) = await pumpContePaper(
      tester,
      film: film.copyWith(
        tracks: [
          film.tracks.single.copyWith(
            seLayers: [
              Layer(
                id: const LayerId('se'),
                name: 'S1',
                kind: LayerKind.se,
                frames: [Frame(id: const FrameId('line'), duration: 1)],
                timeline: {
                  9: const TimelineExposure.drawing(
                    FrameId('line'),
                    length: 3,
                  ),
                },
              ),
            ],
          ),
        ],
      ),
    );
    int lineAt() => s.repository
        .requireProject()
        .tracks
        .single
        .seLayers
        .single
        .timeline
        .keys
        .single;

    await tester.tap(keyed('conte-add-cut-after-a'));
    await tester.pumpAndSettle();
    expect(lineAt(), 33);
    s.historyManager.undo();
    expect((lineAt(), cutsOf(s).length), (9, 3));
    await tester.pumpAndSettle();

    await tester.tap(keyed('conte-add-panel-a'));
    await tester.pumpAndSettle();
    expect(lineAt(), 33);
    s.historyManager.undo();
    expect((lineAt(), cutsOf(s).first.duration), (9, 8));
    await tester.pumpAndSettle();

    await giveLength(
      tester,
      of: 'conte-panel-length-of-a-0',
      prefix: 'conte-panel-length',
      frames: 6,
    );
    expect(lineAt(), 11);
    s.historyManager.undo();
    expect((lineAt(), cutsOf(s).first.duration), (9, 8));
    expect(s.historyManager.canUndo, isFalse);
  });

  testWidgets('with the brush on, a press on a name or a length is the '
      'pen\'s', (tester) async {
    final (_, page) = await pumpContePaper(tester, brush: true);
    final m = page.metrics;
    await pressPaper(
      tester,
      Offset((m.cutColumnLeft + m.cutColumnRight) / 2, m.rowTop(0) + 12),
    );
    await pressPaper(
      tester,
      Offset((m.timeLeft + m.bodyRight) / 2, m.rowTop(1) + m.rowHeight * 0.9),
    );
    expect(find.byType(Dialog), findsNothing);
    expect(keyed('rename-cut-text-field'), findsNothing);
    expect(keyed('cut-end-line-dialog'), findsNothing);
  });
}
