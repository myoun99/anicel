import 'package:anicel/src/models/canvas_viewport.dart';
import 'package:anicel/src/models/conte/conte_page_tabs.dart';
import 'package:anicel/src/models/conte/conte_sheet_layout.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/ui/conte/conte_book_page.dart';
import 'package:anicel/src/ui/conte/conte_paper_tabs.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/storyboard_cut_thumbnail_store.dart'
    show StoryboardThumbnails;
import 'package:anicel/src/ui/widgets/hover_wash.dart' show HoverWash;
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/a_conte_paper.dart';
import '../../helpers/a_conte_with_words.dart';
import '../../helpers/fixed_thumbnails.dart';

/// 🗣️유저 2026-12-29 (card the-conte-paper-is-edited-on-the-paper): 「패널 그림
/// 왼쪽에 그립ui같은거 둬서 그거 잡아서 타임라인에서 선택범위로 선택해서 서로
/// 프레임 바꾸듯이 가능하게. 타임라인이랑 규칙 동일하게 다른컷에도 이동가능
/// 하고 … 컷도 컷번호 왼쪽에 한칸만큼만 그립ui 존재해서 드래그해서 컷 위치
/// 이동가능하게」.
///
/// The film ([aConteWithWords]): cut a of two panels, A 「走る」 and B, four
/// frames each; c of one, C, eight; d with no conte — four rows of the page.
void main() {
  const film = [('a', 0, 4, '走る'), ('a', 4, 4, ''), ('c', 0, 8, '振り向く')];

  List<Cut> cutsOf(EditorSessionManager s) =>
      s.repository.requireProject().tracks.single.cuts;
  List<String> orderOf(EditorSessionManager s) => [
    for (final cut in cutsOf(s)) cut.name,
  ];
  ContePaperTabs layer(WidgetTester tester) =>
      tester.widget(find.byType(ContePaperTabs));

  /// The middle of the handle of a cut ([cut]) or a panel, by its cel
  /// ([cel]), on screen.
  Offset handle(WidgetTester tester, {String? cut, String? cel}) =>
      tester.getTopLeft(find.byType(ContePaperTabs)) +
      layer(tester).tabs
          .singleWhere(
            (shown) => cut == null
                ? shown.tab.of.cel == FrameId(cel!)
                : shown.tab.of == (cutId: cut, cel: null, nth: 0),
          )
          .at
          .center;

  /// Takes the handle at [from] and brings it [cells] rows of the paper down
  /// — a little past, as a hand is — still held.
  Future<TestGesture> carry(
    WidgetTester tester,
    ContePageLayout page,
    Offset from,
    double cells, {
    PointerDeviceKind kind = PointerDeviceKind.mouse,
  }) async {
    final gesture = await tester.startGesture(from, kind: kind);
    final to = (cells + 0.05 * cells.sign) * page.metrics.rowHeight;
    for (var step = 1; step <= 6; step += 1) {
      await gesture.moveTo(from + Offset(0, to * step / 6));
      await tester.pump();
    }
    return gesture;
  }

  Future<void> drop(WidgetTester tester, TestGesture gesture) async {
    await gesture.up();
    await tester.pumpAndSettle();
  }

  /// The words the paper's cells show, in their order.
  List<String> shownCells(WidgetTester tester) => [
    for (final cell
        in tester.widget<ConteBookPage>(keyed('conte-page-2')).page.cells)
      cell.source.action,
  ];

  for (final brush in [false, true]) {
    testWidgets('🎯a panel trades places with the next, the paper showing it '
        'as it goes, written when let go — one undo '
        '(brush ${brush ? 'on' : 'off'})', (tester) async {
      final (s, page) = await pumpContePaper(tester, brush: brush);

      final hand = await carry(tester, page, handle(tester, cel: 'A'), 0.8);
      expect(shownCells(tester).take(2), ['', '走る']);
      expect(panelsOf(s), film, reason: 'nothing is written yet');
      await drop(tester, hand);

      expect(panelsOf(s), [
        ('a', 0, 4, ''),
        ('a', 4, 4, '走る'),
        ('c', 0, 8, '振り向く'),
      ]);
      expect((s.activeCutOrNull?.id, s.currentFrameIndex), (
        const CutId('a'),
        4,
      ));
      s.historyManager.undo();
      expect(panelsOf(s), film);
      expect(s.historyManager.canUndo, isFalse);
    });
  }

  group('🚨the paper\'s pictures go where their panels go (card a-moved-'
      'panels-picture-stays-behind-on-the-conte-paper)', () {
    // The cels whose pictures were painted, cell by cell.
    final painted = <String?>[];
    setUp(painted.clear);

    StoryboardThumbnails pictures({
      Object Function(Cut cut, int frameIndex)? madeOf,
    }) {
      final fixed = fixedThumbnails((
        cut,
        frame, {
        required shownHeight,
        region,
      }) {
        final cel = cut.layers.firstOrNull?.timeline[frame]?.frameId;
        painted.add(cel?.value as String?);
        return null;
      });
      return (
        resolve: fixed.resolve,
        madeOf: madeOf ?? fixed.madeOf,
        noticesFor: fixed.noticesFor,
        landed: fixed.landed,
        pending: fixed.pending,
      );
    }

    testWidgets('🎯under the hand, once let go, undone and done again', (
      tester,
    ) async {
      final (s, page) = await pumpContePaper(tester, thumbnails: pictures());
      expect(painted.take(3), ['A', 'B', 'C'], reason: '⛔premise');

      painted.clear();
      final hand = await carry(tester, page, handle(tester, cel: 'A'), 1);
      expect(painted.reversed.take(4).toList().reversed.take(3), [
        'B',
        'A',
        'C',
      ]);
      painted.clear();
      await drop(tester, hand);
      expect(panelsOf(s).first, ('a', 0, 4, ''), reason: '⛔premise');
      expect(painted.take(3), ['B', 'A', 'C']);

      for (final (step, first) in [(s.undo, 'A'), (s.redo, 'B')]) {
        painted.clear();
        step();
        await tester.pumpAndSettle();
        expect(painted.firstOrNull, first);
      }
    });

    testWidgets('and an edit none of them is made of paints none again', (
      tester,
    ) async {
      final (s, _) = await pumpContePaper(
        tester,
        thumbnails: pictures(madeOf: (cut, _) => cut.id),
      );
      painted.clear();

      s.cutVerbs.renameCut(const CutId('a'), '12B');
      await tester.pumpAndSettle();

      expect(cutsOf(s).first.name, '12B', reason: '⛔premise');
      expect(painted, isEmpty);
    });

    testWidgets('and each is told by what is drawn at its own frame', (
      tester,
    ) async {
      final told = <(String, int)>{};
      await pumpContePaper(
        tester,
        thumbnails: pictures(
          madeOf: (cut, frame) {
            told.add((cut.id.value, frame));
            return cut;
          },
        ),
      );
      expect(told, containsAll([for (final (cut, at, _, _) in film) (cut, at)]));
    });
  });

  // 🗣️F-350 (유저 2026-10-12): 「한번에 바로 삭제해야하는데」 — the user's own
  // undo, which walks to where an edit was made before it takes it back.
  for (final (what, cells) in [('in its cut', 1.0), ('into the next', 2.0)]) {
    testWidgets('🎯a panel carried $what from another cut stood in goes back '
        'by one press, and comes again by one', (tester) async {
      final (s, page) = await pumpContePaper(tester);
      s.selectCut(const CutId('d'));
      await tester.pumpAndSettle();

      await drop(
        tester,
        await carry(tester, page, handle(tester, cel: 'A'), cells),
      );
      final carried = panelsOf(s);
      expect(carried, isNot(film), reason: '⛔premise');

      s.undo();
      await tester.pumpAndSettle();
      expect(panelsOf(s), film);
      s.redo();
      await tester.pumpAndSettle();
      expect(panelsOf(s), carried);
    });
  }

  testWidgets('a handle only pressed says nothing of the edit before it: its '
      'undo walks to where that one was made', (tester) async {
    final (s, page) = await pumpContePaper(tester);
    await drop(
      tester,
      await carry(tester, page, handle(tester, cel: 'A'), 0.8),
    );
    final carried = panelsOf(s);

    await tester.tapAt(handle(tester, cut: 'c'));
    await tester.pumpAndSettle();
    expect(s.activeCutOrNull?.id, const CutId('c'), reason: '⛔premise');

    s.undo();
    await tester.pumpAndSettle();
    expect(s.activeCutOrNull?.id, const CutId('a'));
    expect(panelsOf(s), carried);
    s.undo();
    await tester.pumpAndSettle();
    expect(panelsOf(s), film);
  });

  testWidgets('a panel carried past the next cut\'s joins that cut, and both '
      'cuts are as long as their panels', (tester) async {
    final (s, page) = await pumpContePaper(tester);

    await drop(
      tester,
      await carry(tester, page, handle(tester, cel: 'A'), 2),
    );

    expect(panelsOf(s), [
      ('a', 0, 4, ''),
      ('c', 0, 8, '振り向く'),
      ('c', 8, 4, '走る'),
    ]);
    expect([for (final cut in cutsOf(s)) cut.duration], [4, 12, 8]);
    expect(s.activeCutOrNull?.id, const CutId('c'));
    s.historyManager.undo();
    expect(panelsOf(s), film);
  });

  // ⚖️card a-block-trades-places-by-a-rule-the-hand-expects ⑦ (12-30).
  testWidgets('🎯over the last panel of a cut, the near half is the end of '
      'that cut and the far half the head of the next', (tester) async {
    final (s, page) = await pumpContePaper(tester);

    await drop(
      tester,
      await carry(tester, page, handle(tester, cel: 'A'), 0.8),
    );
    expect(panelsOf(s).take(2), [('a', 0, 4, ''), ('a', 4, 4, '走る')]);
    s.undo();
    await tester.pumpAndSettle();
    expect(panelsOf(s), film);

    await drop(
      tester,
      await carry(tester, page, handle(tester, cel: 'A'), 1.2),
    );
    expect(panelsOf(s), [
      ('a', 0, 4, ''),
      ('c', 0, 4, '走る'),
      ('c', 4, 8, '振り向く'),
    ]);
  });

  testWidgets('a panel at a cut\'s end, its hand not yet over the next, '
      'goes into the next cut, first there', (tester) async {
    final (s, page) = await pumpContePaper(tester);

    await drop(
      tester,
      await carry(tester, page, handle(tester, cel: 'B'), 0.3),
    );

    expect(panelsOf(s), [
      ('a', 0, 4, '走る'),
      ('c', 0, 4, ''),
      ('c', 4, 8, '振り向く'),
    ]);
  });

  // 🗣️유저 2026-12-30 (a-block-trades-places-by-a-rule-the-hand-expects-Q1 →
  // b): 「경계넘으면 방식으로」.
  testWidgets('🎯a cut goes past the next, and up past one of two cells as '
      'the hand comes over either of them — one undo', (tester) async {
    final (s, page) = await pumpContePaper(tester);

    final hand = await carry(tester, page, handle(tester, cut: 'a'), 2);
    expect(shownCells(tester).first, '振り向く');
    expect(orderOf(s), ['a', 'c', 'd']);
    await drop(tester, hand);
    expect(orderOf(s), ['c', 'a', 'd']);
    s.historyManager.undo();
    expect(orderOf(s), ['a', 'c', 'd']);
    await tester.pumpAndSettle();

    await drop(
      tester,
      await carry(tester, page, handle(tester, cut: 'c'), -0.4),
    );
    expect(orderOf(s), ['a', 'c', 'd']);
    expect(s.historyManager.canUndo, isFalse);
    await drop(
      tester,
      await carry(tester, page, handle(tester, cut: 'c'), -0.5),
    );
    expect(orderOf(s), ['c', 'a', 'd']);
  });

  // 🗣️유저 2026-12-29 (-Q5): 「대사는 추천대로 같이가고」.
  testWidgets('🎯the lines of dialogue go with their panel and their cut, '
      'under the hand and once written', (tester) async {
    final base = aConteWithWords();
    final (s, page) = await pumpContePaper(
      tester,
      film: base.copyWith(
        tracks: [
          base.tracks.single.copyWith(
            seLayers: [
              Layer(
                id: const LayerId('se'),
                name: 'S1',
                kind: LayerKind.se,
                frames: [Frame(id: const FrameId('line'), duration: 1)],
                timeline: {
                  1: const TimelineExposure.drawing(
                    FrameId('line'),
                    length: 2,
                  ),
                },
              ),
            ],
          ),
        ],
      ),
    );
    int lineIn(Project project) =>
        project.tracks.single.seLayers.single.timeline.keys.single;
    int lineAt() => lineIn(s.repository.requireProject());

    await drop(
      tester,
      await carry(tester, page, handle(tester, cel: 'A'), 0.8),
    );
    expect(lineAt(), 5);
    s.historyManager.undo();
    expect(lineAt(), 1);
    expect(panelsOf(s), film);
    await tester.pumpAndSettle();

    await drop(
      tester,
      await carry(tester, page, handle(tester, cut: 'a'), 2),
    );
    expect(lineAt(), 9);
    s.historyManager.undo();
    expect((lineAt(), orderOf(s).first), (1, 'a'));
  });

  for (final kind in [PointerDeviceKind.touch, PointerDeviceKind.stylus]) {
    testWidgets('🎯a ${kind.name} on a handle carries it, and the paper '
        'stays where it is', (tester) async {
      final (s, page) = await pumpContePaper(tester);
      CanvasViewport view() =>
          tester.widget<ConteBookPage>(keyed('conte-page-2')).views.live;
      final before = view();

      final hand = await carry(
        tester,
        page,
        handle(tester, cel: 'A'),
        0.8,
        kind: kind,
      );
      expect(shownCells(tester).take(2), ['', '走る']);
      expect(view(), before);
      await drop(tester, hand);

      expect(panelsOf(s).first, ('a', 0, 4, ''));
      expect(view(), before);
    });
  }

  testWidgets('a handle pressed and let go is a press on its cell; brought '
      'back to where it was, it moved nothing', (tester) async {
    final (s, page) = await pumpContePaper(tester);

    await tester.tapAt(handle(tester, cut: 'c'));
    await tester.pumpAndSettle();
    expect(s.activeCutOrNull?.id, const CutId('c'));

    final from = handle(tester, cel: 'A');
    final hand = await carry(tester, page, from, 0.8);
    await hand.moveTo(from);
    await tester.pump();
    expect(shownCells(tester).take(2), ['走る', '']);
    await drop(tester, hand);

    expect(panelsOf(s), film);
    expect(s.historyManager.canUndo, isFalse);
    expect(s.dragPreview.value, isNull);
    expect(layer(tester).held, isNull);
  });

  testWidgets('a paper taken away under the hand leaves no drag behind', (
    tester,
  ) async {
    final (s, page) = await pumpContePaper(tester);
    final hand = await carry(tester, page, handle(tester, cel: 'A'), 0.8);
    expect(s.dragPreview.value, isNotNull);

    await tester.pumpWidget(const SizedBox());
    await hand.up();

    expect(s.dragPreview.value, isNull);
    expect(panelsOf(s), film);
  });

  testWidgets('🎯a press is the handle\'s on the handle one sees and nowhere '
      'beside it', (tester) async {
    final (_, page) = await pumpContePaper(tester);
    final tabs = layer(tester).tabs;
    final a = tabs.firstWhere((shown) => shown.tab.of.cel != null);

    expect(a.at.width, closeTo(conteTabWidth, 0.01));
    expect(a.at.height, closeTo(page.metrics.rowHeight, 0.01));
    for (final (at, its) in [
      (a.at.centerLeft + const Offset(0.5, 0), a.tab),
      (a.at.centerRight - const Offset(0.5, 0), a.tab),
      (a.at.centerLeft - const Offset(0.5, 0), null),
      (a.at.centerRight + const Offset(0.5, 0), null),
    ]) {
      expect(tabAt(tabs, at)?.of, its?.of);
    }
  });

  // 🗣️유저 2026-12-29: 「호버하면 불투명하게. 이런거 층 제대로 나눠야
  // 가벼우니까」.
  testWidgets('🎯the pointer over a handle paints that handle alone, never the '
      'rest of them nor the paper', (tester) async {
    await pumpContePaper(tester);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: const Offset(890, 990));
    await tester.pump();

    final handles = find.descendant(
      of: find.byType(ContePaperTabs),
      matching: find.byType(CustomPaint),
    );
    final resting = tester.renderObject(handles.first);
    final lit = tester.renderObject(
      find.descendant(
        of: find.byType(HoverWash<ConteTabOf>),
        matching: find.byType(CustomPaint),
      ),
    );
    final paper = [
      for (final element in find
          .descendant(
            of: keyed('conte-page-2'),
            matching: find.byType(CustomPaint),
          )
          .evaluate())
        element.renderObject!,
    ];
    final book = tester.renderObject(
      find
          .ancestor(
            of: find.byType(ContePaperTabs),
            matching: find.byType(Stack),
          )
          .first,
    );
    expect(paper, isNotEmpty);
    expect(lit.debugNeedsPaint, isFalse);

    await mouse.moveTo(handle(tester, cel: 'A'));

    expect(lit.debugNeedsPaint, isTrue);
    expect(
      [resting, book, ...paper].any((it) => it.debugNeedsPaint),
      isFalse,
    );
    await tester.pump();
  });

  testWidgets('a hand at the panel\'s foot rolls the book on, and what it '
      'carries goes on with it', (tester) async {
    final (s, page) = await pumpContePaper(
      tester,
      window: const Size(900, 420),
    );
    double top() =>
        tester.widget<ConteBookPage>(keyed('conte-page-2')).views.shown.panY;
    final before = top();
    final box = tester.getRect(find.byType(ContePaperTabs));

    final from = handle(tester, cut: 'a');
    final hand = await tester.startGesture(from);
    for (var step = 1; step <= 60; step += 1) {
      final still = step.isEven ? 1.0 : 0.0;
      await hand.moveTo(Offset(from.dx, box.bottom - 12 + still));
      await tester.pump();
    }
    final rolled = before - top();
    expect(rolled, greaterThan(page.metrics.rowHeight));
    // The hand is where the last row is: the cut is past them all.
    await drop(tester, hand);
    expect(orderOf(s).last, 'a');
  });
}
