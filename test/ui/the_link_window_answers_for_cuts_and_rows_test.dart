import 'dart:ui' as ui;

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RendererBinding;
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/cut_sync.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/project_timeline.dart';
import 'package:anicel/src/models/timeline_id.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/ui/dialogs/link_window.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/timeline/timeline_frame_window.dart';

import 'storyboard_cut_block_probe.dart';
import '../helpers/pill_row_clipboard.dart';
import '../helpers/named_finders.dart';
import '../helpers/app_icon_button_probe.dart';
import '../helpers/painted_glyph_boxes.dart';
import '../helpers/storyboard_host.dart';
import '../helpers/timeline_host.dart';

/// 🗣️I-25 (유저 2026-09-14): 「링크컷/링크레이어 등 좀 더 알기쉽게. 우선
/// 링크컷이 발생해있는 경우, 모든 컷에 적용. 내용은 컷블록에서 컷 이름 오른쪽에
/// 링크아이콘(레이어에서 사용하는거랑 똑같은 것) 사용. 그리고 해당 버튼 클릭시
/// 공용창 띄움. 링크된 대상의 리스트(보기만). 그리고 링크해제 버튼. 해제버튼은
/// 현재 컷을 독립시킴. 레이어도 똑같이 버튼누르면 링크 대상 리스트 표시.
/// 여기서 링크컷일경우엔 링크해제버튼 비활성화하고 툴팁으로 링크컷이기때문에
/// 불가능하다고 띄움. 링크컷아니면 해제해도 되니까 해제버튼 활성화. 그리고
/// 레이어 버튼의 링크해제는 필요없어졌으니 삭제. 그리고 레이어 여러개 선택후
/// 작동하는건 참조버튼 그대로 공용화된거 사용」.
void main() {
  EditorSessionManager session() {
    final s = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(s.dispose);
    return s;
  }

  Finder keyed(String key) => find.byKey(ValueKey<String>(key));

  /// A cut and its linked copy, each in a timeline of its own — the first
  /// one open — and, [synced], one 동기컷 (I-150-Q3).
  ({EditorSessionManager s, CutId source, String elsewhere}) apart({
    required bool synced,
  }) {
    final made = session();
    final source = made.requireActiveCut.id;
    made.cutVerbs.createLinkedCutFromActiveCut();
    final linked = made.requireActiveCut.id;
    final project = made.repository.requireProject();
    final track = project.tracks.single;
    Track holding(CutId cut, String trackId) => track.copyWith(
      id: TrackId(trackId),
      cuts: [for (final held in track.cuts) if (held.id == cut) held],
    );
    final s = EditorSessionManager(
      initialProject: project.copyWith(
        timelines: [
          ProjectTimeline(
            id: const TimelineId('main'),
            number: 1,
            tracks: [holding(source, 'main-v')],
          ),
          ProjectTimeline(
            id: const TimelineId('pv'),
            number: 2,
            name: '예고',
            tracks: [holding(linked, 'pv-v')],
          ),
        ],
        currentTimelineId: const TimelineId('main'),
        linkRegistry: synced
            ? project.linkRegistry.copyWith(
                syncs: [CutSync(id: 's', cuts: [source, linked])],
              )
            : null,
      ),
    );
    addTearDown(s.dispose);
    return (s: s, source: source, elsewhere: '예고 · ${s.cutById(linked)!.name}');
  }

  group('the session', () {
    test('a linked cut is named by its partner, and its rows cannot leave '
        'alone', () {
      final s = session();
      final source = s.requireActiveCut.id;
      expect(s.cutVerbs.linkedCutIds, isEmpty);
      expect(s.layerVerbs.activeCutIsLinkedCut, isFalse);

      s.cutVerbs.createLinkedCutFromActiveCut();
      final linked = s.requireActiveCut.id;

      expect(s.cutVerbs.linkedCutIds, {source, linked});
      expect(s.cutVerbs.linkedCutLines(source), [s.cutById(linked)!.name]);
      expect(s.layerVerbs.activeCutIsLinkedCut, isTrue);
    });

    // 🗣️I-150 (유저 2026-11-03): 「그런 소재위치 표시할때 트랙위치도 표시」.
    test('a partner in another timeline is named after that timeline', () {
      final (:s, :source, :elsewhere) = apart(synced: false);

      expect(s.cutVerbs.linkedCutLines(source), [elsewhere]);
      expect(s.cutVerbs.syncedCutLines(source), isEmpty);
      expect(s.layerVerbs.activeCutIsLinkedCut, isTrue);

      final depth = s.historyManager.undoCount;
      s.cutVerbs.unsyncCut(source);
      expect(
        s.cutVerbs.linkedCutLines(source),
        [elsewhere],
        reason: '동기 해제 parts no 겸용',
      );
      expect(s.historyManager.undoCount, depth);
    });

    // 🗣️I-150-Q3 (유저 2026-11-03): 「배지에도 겸용이란 이름이아니라
    // 동기컷? 뭐 그런식으로 따로 표시」 — and Q6 (11-04): 「동기 해제 = 독립
    // 컷」, which is the one way they part.
    test("a 동기컷's other cut is no 겸용 of it: listed apart, and nothing "
        'for 링크 해제 to part', () {
      final (:s, :source, :elsewhere) = apart(synced: true);
      final row = s.activeLayerId!;
      expect(s.requireActiveCut.id, source, reason: '⛔전제');

      expect(s.cutVerbs.linkedCutLines(source), isEmpty);
      expect(s.cutVerbs.syncedCutLines(source), [elsewhere]);
      expect(
        s.cutVerbs.linkedCutIds,
        isEmpty,
        reason: 'no link button — the sync has its own',
      );
      expect(s.cutVerbs.syncedCutIds, {source});
      expect(s.cutVerbs.cutIsLinked(source), isFalse);
      expect(s.layerVerbs.linkPartnersOf(row), isEmpty);
      expect(s.layerVerbs.syncPartnersOf(row), [elsewhere]);
      expect(s.layerVerbs.activeCutIsLinkedCut, isFalse);
      expect(s.layerVerbs.linkedSelectedLayerIds(), isEmpty);
      final direction = s.layers
          .singleWhere((layer) => layer.kind == LayerKind.instruction)
          .id;
      expect(s.layerVerbs.syncPartnersOf(direction), [elsewhere]);
      for (final sound in s.activeTrack.seLayers) {
        expect(
          s.layerVerbs.syncPartnersOf(sound.id),
          isEmpty,
          reason: 'a row of the track is no cut\'s, and wears no sync',
        );
      }
    });

    test('a link duplicate is not a linked cut, and its rows unlink as one '
        'undo', () {
      final s = session();
      final row = s.activeLayerId!;
      final before = {for (final layer in s.layers) layer.id};
      linkDuplicateActiveRow(s);
      // The duplicate leaves you standing on the row you duplicated (the
      // standing law, `the_row_you_acted_on_stays_active_test`): the copy
      // is the row that was not there before.
      final copy = s.layers
          .map((layer) => layer.id)
          .firstWhere((id) => !before.contains(id));
      expect(
        s.layerVerbs.isLayerLinked(copy),
        isTrue,
        reason: 'the premise: two linked rows',
      );
      expect(s.layerVerbs.activeCutIsLinkedCut, isFalse);
      final depth = s.historyManager.undoCount;

      s.layerVerbs.unlinkLayers([row, copy]);

      expect(
        [s.layerVerbs.isLayerLinked(row), s.layerVerbs.isLayerLinked(copy)],
        [false, false],
      );
      expect(s.historyManager.undoCount, depth + 1);
    });
  });

  group('the window', () {
    Future<void> pump(
      WidgetTester tester, {
      LinkKind kind = LinkKind.link,
      List<String> targets = const ['C002 · A', 'C003 · A'],
      required VoidCallback? action,
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showLinkWindow(
                  context,
                  LinkWindow(
                    kind: kind,
                    targets: targets,
                    action: action == null
                        ? null
                        : (step: action, landsOn: () => const []),
                    actionOffReason: 'why not',
                  ),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
    }

    testWidgets('lists the linked places and unlinks', (tester) async {
      var unlinked = 0;
      await pump(tester, action: () => unlinked += 1);
      expect(find.text('C002 · A'), findsOneWidget);
      expect(find.text('C003 · A'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey<String>('link-window-unlink')));
      await tester.pumpAndSettle();

      expect(unlinked, 1);
      expect(find.byKey(const ValueKey<String>('link-window')), findsNothing);
    });

    // 🗣️유저 2026-11-04: 「동기컷이 지금 링크랑 같은 버튼인데, 그거말고 그냥
    // 버튼나누자. 동기 대상 뭐 이런식? 아이콘도 다른거쓰고」.
    testWidgets("the sync's window: 동기 대상 under the sync glyph, and its one "
        'button 동기 해제', (tester) async {
      var unsynced = 0;
      await pump(
        tester,
        kind: LinkKind.sync,
        targets: const ['예고 · C001'],
        action: () => unsynced += 1,
      );
      expect(keyed('link-window'), findsNothing);
      expect(
        find.descendant(
          of: keyed('sync-window'),
          matching: find.text(AppText.strings.syncedWith),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: keyed('sync-window'),
          matching: find.byIcon(Icons.sync),
        ),
        findsOneWidget,
      );
      expect(
        tester.widget<Text>(keyed('sync-window-target-0')).data,
        '예고 · C001',
      );
      expect(keyed('link-window-unlink'), findsNothing);
      await tester.tap(keyed('sync-window-unsync'));
      await tester.pumpAndSettle();

      expect(unsynced, 1);
      expect(keyed('sync-window'), findsNothing);
    });

    testWidgets('an unlink it may not do stays in place, off, and says why', (
      tester,
    ) async {
      await pump(tester, action: null);
      final button = tester.widget<FilledButton>(
        find.byKey(const ValueKey<String>('link-window-unlink')),
      );
      expect(button.onPressed, isNull);
      expect(find.tooltipSaying('why not'), findsOneWidget);
    });
  });

  group('the entrances', () {
    const roomy = Size(1600, 1000);

    Future<void> timeline(WidgetTester tester, EditorSessionManager s) =>
        pumpTimelineHostOn(tester, s, surface: roomy, pixelsPerFrame: 24);

    Finder badge(LayerId row, [LinkKind kind = LinkKind.link]) =>
        find.named('timeline-layer-${kind.name}-badge-${row.value}');

    Future<void> openBadge(
      WidgetTester tester,
      LayerId row, [
      LinkKind kind = LinkKind.link,
    ]) async {
      await tester.tap(badge(row, kind));
      await tester.pumpAndSettle();
    }

    testWidgets('a linked row\'s badge opens the window, and its button '
        'unlinks every selected row', (tester) async {
      final s = session();
      final row = s.activeLayerId!;
      linkDuplicateActiveRow(s);
      final copy = s.activeLayerId!;
      s.rowSelection.value = [LayerRowAddress(row), LayerRowAddress(copy)];
      await timeline(tester, s);

      await openBadge(tester, row);
      expect(find.byKey(const ValueKey<String>('link-window')), findsOneWidget);
      expect(
        find.text('${s.requireActiveCut.name} · ${s.layerById(copy)!.name}'),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey<String>('link-window-unlink')));
      await tester.pumpAndSettle();

      expect(
        [s.layerVerbs.isLayerLinked(row), s.layerVerbs.isLayerLinked(copy)],
        [false, false],
        reason: '「참조버튼 그대로 공용화된거」 — pressed inside the selection',
      );
    });

    testWidgets('on a linked cut the row\'s button is off and says why', (
      tester,
    ) async {
      final s = session();
      s.cutVerbs.createLinkedCutFromActiveCut();
      await timeline(tester, s);

      await openBadge(tester, s.activeLayerId!);

      final button = tester.widget<FilledButton>(
        find.byKey(const ValueKey<String>('link-window-unlink')),
      );
      expect(button.onPressed, isNull);
      expect(
        find.tooltipSaying(AppText.strings.linkWindowUnlinkLinkedCut),
        findsOneWidget,
      );
    });

    // 🗣️유저 2026-11-04: 「동기컷이 지금 링크랑 같은 버튼인데, 그거말고 그냥
    // 버튼나누자. 동기 대상 뭐 이런식? 아이콘도 다른거쓰고」.
    testWidgets("a 동기컷's row wears the sync's own badge, not the link's; "
        'its window lists the cut, and 동기 해제 parts them', (tester) async {
      final (:s, source: _, :elsewhere) = apart(synced: true);
      final row = s.activeLayerId!;
      await timeline(tester, s);
      final synced = badge(row, LinkKind.sync);
      expect(tester.appIconButton(synced).icon, Icons.sync);
      expect(badge(row), findsNothing, reason: 'it has no 겸용');

      await openBadge(tester, row, LinkKind.sync);
      expect(keyed('sync-window'), findsOneWidget);
      expect(find.text(elsewhere), findsOneWidget);
      await tester.tap(keyed('sync-window-unsync'));
      await tester.pumpAndSettle();

      expect(s.repository.requireProject().linkRegistry.syncs, isEmpty);
      expect(s.layerVerbs.isLayerLinked(row), isFalse);
      expect(synced, findsNothing, reason: 'a cut of its own');
    });

    testWidgets("a 동기컷's row with a 겸용 too wears both badges, each "
        'opening its own window', (tester) async {
      final (:s, source: _, :elsewhere) = apart(synced: true);
      final row = s.activeLayerId!;
      linkDuplicateActiveRow(s);
      expect(s.layerVerbs.linkPartnersOf(row), isNotEmpty, reason: '⛔전제');
      await timeline(tester, s);
      expect(tester.appIconButton(badge(row)).icon, Icons.link);
      expect(tester.appIconButton(badge(row, LinkKind.sync)).icon, Icons.sync);

      await openBadge(tester, row);
      expect(keyed('link-window'), findsOneWidget);
      expect(keyed('sync-window'), findsNothing);
      expect(find.text(elsewhere), findsNothing, reason: 'the sync is apart');
      await tester.tapAt(Offset.zero);
      await tester.pumpAndSettle();

      await openBadge(tester, row, LinkKind.sync);
      expect(keyed('sync-window'), findsOneWidget);
      expect(keyed('link-window'), findsNothing);
      expect(find.text(elsewhere), findsOneWidget);
    });

    testWidgets("a 동기컷's block wears the sync's own button, and its window "
        'parts it as the row\'s does', (tester) async {
      final (:s, :source, :elsewhere) = apart(synced: true);
      await pumpStoryboardHostOn(tester, s, surface: roomy, pixelsPerFrame: 12);
      final button = find.named('storyboard-cut-sync-${source.value}');
      expect(cutBlocksPainter(tester).badgesOf(source), [LinkKind.sync]);
      expect(tester.appIconButton(button).icon, Icons.sync);
      expect(find.named('storyboard-cut-link-${source.value}'), findsNothing);

      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(keyed('sync-window'), findsOneWidget);
      expect(find.text(elsewhere), findsOneWidget);
      await tester.tap(keyed('sync-window-unsync'));
      await tester.pumpAndSettle();

      expect(s.repository.requireProject().linkRegistry.syncs, isEmpty);
      expect(s.cutVerbs.syncedCutIds, isEmpty);
      expect(button, findsNothing);
    });

    testWidgets("a 동기컷 with a 겸용 wears the link's square and the sync's "
        'right after it, each opening its own window', (tester) async {
      final (:s, :source, :elsewhere) = apart(synced: true);
      s.cutVerbs.createLinkedCutFromActiveCut();
      final partner = s.requireActiveCut.id;
      await pumpStoryboardHostOn(tester, s, surface: roomy, pixelsPerFrame: 12);
      final painter = cutBlocksPainter(tester);
      expect(painter.badgesOf(source), [LinkKind.link, LinkKind.sync]);
      final squares = painter.badgeSquaresOf(painter.blockForCut(source)!);
      expect([for (final (kind, _) in squares) kind], [
        LinkKind.link,
        LinkKind.sync,
      ]);
      expect(squares.last.$2.left, squares.first.$2.right);

      await tester.tap(find.named('storyboard-cut-link-${source.value}'));
      await tester.pumpAndSettle();
      expect(keyed('link-window'), findsOneWidget);
      expect(find.text(s.cutById(partner)!.name), findsWidgets);
      expect(find.text(elsewhere), findsNothing);
      await tester.tapAt(Offset.zero);
      await tester.pumpAndSettle();

      await tester.tap(find.named('storyboard-cut-sync-${source.value}'));
      await tester.pumpAndSettle();
      expect(keyed('sync-window'), findsOneWidget);
      expect(find.text(elsewhere), findsOneWidget);
    });

    testWidgets('a name too long for its band narrows into what its badges '
        'leave it, and never runs under them', (tester) async {
      final (:s, :source, elsewhere: _) = apart(synced: true);
      s.cutVerbs.createLinkedCutFromActiveCut();
      s.cutVerbs.renameCuts({source: 'W' * 60});
      await pumpStoryboardHostOn(tester, s, surface: roomy, pixelsPerFrame: 12);
      final painter = cutBlocksPainter(tester);
      final block = painter.blockForCut(source)!;
      final squares = painter.badgeSquaresOf(block);
      expect(
        [for (final (kind, _) in squares) kind],
        [LinkKind.link, LinkKind.sync],
        reason: '⛔전제',
      );

      final canvas = _WordBoxes();
      painter.paint(canvas, tester.getSize(cutBlocksFinder()));
      final name = [
        for (final box in canvas.boxes)
          if (block.topBand.contains(box.center)) box,
      ];
      expect(name, isNotEmpty, reason: '⛔전제: the name is painted');
      for (final box in name) {
        expect(box.right, lessThanOrEqualTo(squares.first.$2.left + 0.01));
      }
    });

    testWidgets('a linked cut\'s name wears the link icon, which opens the '
        'window, whose button makes the cut independent', (tester) async {
      final s = session();
      final source = s.requireActiveCut.id;
      s.cutVerbs.createLinkedCutFromActiveCut();
      final linked = s.requireActiveCut.id;
      await pumpStoryboardHostOn(tester, s, surface: roomy, pixelsPerFrame: 12);

      final painter = cutBlocksPainter(tester);
      final block = painter.blockForCut(source)!;
      expect(block.badges, [LinkKind.link]);
      final (_, icon) = painter.badgeSquaresOf(block).single;
      expect(
        icon.left,
        greaterThan(block.topBand.left),
        reason: 'right of the name, in the top band',
      );
      await tester.tapAt(
        tester.getTopLeft(cutBlocksFinder()) + icon.center,
      );
      await tester.pumpAndSettle();
      expect(find.text(s.cutById(linked)!.name), findsWidgets);

      await tester.tap(find.byKey(const ValueKey<String>('link-window-unlink')));
      await tester.pumpAndSettle();

      expect(s.cutVerbs.cutIsLinked(source), isFalse, reason: '독립시킴');
      expect(s.cutVerbs.linkedCutIds, isNot(contains(CutId(source.value))));
    });

    // 🗣️I-150 (유저 2026-11-03): 「컷블록의 링크버튼 타임라인의 레이어의
    // 링크버튼이랑 조작감이 다름. 타임라인은 커서가 손가락커서된다거나」.
    testWidgets("the icon is the layer badge's button: the hand over it, "
        'and its press opens the window and stands on no cut', (
      tester,
    ) async {
      final s = session();
      final source = s.requireActiveCut.id;
      s.cutVerbs.createLinkedCutFromActiveCut();
      s.cutVerbs.createCut();
      final plain = s.requireActiveCut.id;
      await pumpStoryboardHostOn(tester, s, surface: roomy, pixelsPerFrame: 12);
      final button = find.named('storyboard-cut-link-${source.value}');
      expect(
        find.named('storyboard-cut-link-${plain.value}'),
        findsNothing,
        reason: 'a cut that is not linked has none',
      );
      expect(
        cutBlocksPainter(tester).drawsLinkGlyphs,
        isFalse,
        reason: 'the button draws the glyph — one glyph, not two',
      );

      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: tester.getTopLeft(button));
      addTearDown(mouse.removePointer);
      await mouse.moveTo(tester.getCenter(button));
      await tester.pump();
      expect(
        // A test mouse is device 1, whatever its pointer.
        RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(1),
        SystemMouseCursors.click,
      );
      final hovered = hoverWashOnScreen(tester);
      expect(
        hovered != null &&
            washLiesOverCut(tester, hovered.rect, source.value),
        isTrue,
        reason: 'the block stays hovered under its button',
      );
      await mouse.moveTo(const Offset(-10, -10));
      await tester.pump();
      expect(
        hoverWashOnScreen(tester),
        isNull,
        reason: 'and leaves it when the pointer leaves the row from there',
      );

      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey<String>('link-window')), findsOneWidget);
      expect(
        s.requireActiveCut.id,
        plain,
        reason: "the press is the button's — not the block's under it",
      );
    });

    testWidgets('a linked cut the view widens onto wears its button, as the '
        'paint draws it there', (tester) async {
      // The first cut as long as the frame window of a view as wide as the
      // whole surface reaches — more than the view is — so its linked copy
      // starts out of the window ([timelineFrameWindowFor]).
      final reached = timelineFrameWindowFor(
        bucket: 0,
        cellExtent: 40,
        viewportExtent: 900,
      ).endIndexExclusive;
      final made = createDefaultProject();
      final s = EditorSessionManager(
        initialProject: made.copyWith(
          tracks: [
            for (final track in made.tracks)
              track.copyWith(
                cuts: [
                  for (final cut in track.cuts) cut.copyWith(duration: reached),
                ],
              ),
          ],
        ),
      );
      addTearDown(s.dispose);
      s.cutVerbs.createLinkedCutFromActiveCut();
      final linked = s.requireActiveCut.id;
      await pumpStoryboardHostOn(
        tester,
        s,
        surface: const Size(900, 800),
        pixelsPerFrame: 40,
      );
      final far = find.named('storyboard-cut-link-${linked.value}');
      expect(
        cutBlocksPainter(tester).blockForCut(linked),
        isNull,
        reason: 'not vacuous: it starts out of the window',
      );
      expect(far, findsNothing);

      await tester.binding.setSurfaceSize(const Size(9000, 800));
      await tester.pump();

      expect(cutBlocksPainter(tester).blockForCut(linked), isNotNull);
      expect(far, findsOneWidget);
    });
  });
}

/// [PaintedGlyphBoxes], and the box a word drawn from its bake stands in.
class _WordBoxes extends PaintedGlyphBoxes {
  @override
  void drawImageRect(ui.Image image, Rect src, Rect dst, Paint paint) =>
      boxes.add(
        MatrixUtils.transformRect(Matrix4.fromFloat64List(getTransform()), dst),
      );
}
