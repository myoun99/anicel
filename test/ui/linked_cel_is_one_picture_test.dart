// A LINKED CEL IS ONE PICTURE — on every row you can stand on.
//
// 🗣️유저 2026-09-12, with the repro in their own order: an EMPTY cut1 made
// into a 겸용 pair, a cel + drawing in each cut, joined by giving both the
// name "1" — 「여기까지는 그림이 그대로 링크되어 전달됬어. 이제 여기서
// 추가로 그림그려. 그 다음 컷2가서 확인해보면 컷1에서 그린 그림이
// 안그려져있어 … 근데 여기서 재생하면 컷1에서 그린 그림이 표시되네?」
//
// ★THAT SPLIT IS THE ORACLE: playback reads the frame store (which folds
// every key onto the physical cel), while the row you STAND on is painted
// from the edit SESSION. The sessions were held per ROW ADDRESS, so the
// sibling kept the pre-stroke surface for ever. The test therefore asks
// the session — through the sibling's own key — for the same object the
// store calls the truth.
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/brush_dab.dart';
import 'package:anicel/src/models/brush_frame_cache_invalidation.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';

import '../helpers/panel_finders.dart' show visibleCanvasPoint;

typedef _Rig = ({
  EditorSessionManager session,
  void Function(double x) stroke,
  BrushFrameKey Function(CutId cutId) keyOf,
  void Function(CutId cutId, {required String when}) expectOnePicture,
});

/// The app on a default project, with a stroke of ink into the cel stood
/// on and the oracle the file's head names.
Future<_Rig> _rig(WidgetTester tester) async {
  await tester.binding.setSurfaceSize(const Size(1600, 1000));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    MaterialApp(home: HomePage(initialProject: createDefaultProject())),
  );
  await tester.pumpAndSettle();

  final session = tester
      .widget<EditorWorkspace>(find.byType(EditorWorkspace))
      .session;
  final store = session.renderCaches.brushFrameStore;

  Layer rowIn(CutId cutId) => session.activeTrack.cuts
      .firstWhere((cut) => cut.id == cutId)
      .layers
      .firstWhere((layer) => layer.kind == LayerKind.animation);

  BrushFrameKey keyOf(CutId cutId) {
    final layer = rowIn(cutId);
    return BrushFrameKey(
      projectId: session.repository.requireProject().id,
      trackId: session.activeTrack.id,
      cutId: cutId,
      layerId: layer.id,
      pictureId: PictureId.first(layer.timeline[0]!.frameId!),
    );
  }

  void stroke(double x) {
    final outcome = session.pixelEditing.coordinator!.commitSourceStroke(
      sourceDabs: [
        BrushDab(
          center: CanvasPoint(x: x, y: 20),
          color: 0xFF112233,
          size: 8,
          opacity: 1,
          flow: 1,
          hardness: 1,
          pressure: 1,
          sequence: 0,
        ),
      ],
      cacheInvalidationSink: session.renderCaches.cacheInvalidationHub,
    );
    expect(outcome, isNotNull, reason: 'LIVENESS — the stroke landed');
  }

  /// What the canvas would paint standing on [cutId]'s row, against what
  /// the store calls the cel's truth. Same object = one picture.
  void expectOnePicture(CutId cutId, {required String when}) {
    final key = keyOf(cutId);
    final surface = session.pixelEditing.coordinator!.currentSurfaceOf(key);
    expect(
      identical(surface, store.bakedSurfaceOrNull(store.canonicalKeyOf(key))),
      isTrue,
      reason: '⛔$when: the session this row paints from is NOT the cel — '
          'a linked cel has one picture, and the canvas has to see the '
          'same one playback does',
    );
  }

  return (
    session: session,
    stroke: stroke,
    keyOf: keyOf,
    expectOnePicture: expectOnePicture,
  );
}

void main() {
  testWidgets('a stroke made in one 겸용 cut is the SAME picture in the '
      'other — the row you stand on reads it too, not just playback', (
    tester,
  ) async {
    final (:session, :stroke, keyOf: _, :expectOnePicture) =
        await _rig(tester);

    // ① an EMPTY cut1 becomes a 겸용 pair.
    final cut1 = session.requireActiveCut.id;
    session.cutVerbs.createLinkedCutFromActiveCut();
    final cut2 = session.requireActiveCut.id;

    // ② a cel and a drawing in cut2, named "1".
    session.createDrawingAtCurrentFrame();
    await tester.pumpAndSettle();
    stroke(20);
    session.frameVerbs.renameSelectedFrame('1');
    await tester.pumpAndSettle();

    // ③ a cel and a drawing in cut1 — then the join, by the same name.
    session.selectCut(cut1);
    await tester.pumpAndSettle();
    session.createDrawingAtCurrentFrame();
    await tester.pumpAndSettle();
    stroke(60);
    final conflict = session.frameVerbs.renameSelectedFrame('1');
    expect(
      conflict,
      isNotNull,
      reason: 'LIVENESS — the same name has to be caught as a join offer',
    );
    session.frameVerbs.linkSelectedFrame(conflict!);
    await tester.pumpAndSettle();
    expectOnePicture(cut1, when: 'right after the join');
    expectOnePicture(cut2, when: 'right after the join');

    // ④ 「이제 여기서 추가로 그림그려」 — the stroke that used to vanish.
    stroke(100);
    await tester.pumpAndSettle();
    expectOnePicture(cut1, when: 'after the extra stroke, in the cut it was '
        'drawn in');
    expectOnePicture(cut2, when: 'after the extra stroke, seen from the '
        'other cut');

    // ⑤ 「그 다음 컷2가서 확인해보면」 — and standing there changes nothing.
    session.selectCut(cut2);
    await tester.pumpAndSettle();
    expectOnePicture(cut2, when: 'standing in the other cut');
    expectOnePicture(cut1, when: 'standing in the other cut');
  });

  // 🔬검증/서피스 12-16 (card a-cel-named-into-a-made-linked-cut-stops-
  // sharing-after-it-shows): cut1 DRAWN and named first, its 겸용 made with
  // 「兼用カットを作成」 — an empty timeline over the bank — and a cel in it
  // named "1": the picture showed, then neither cut's strokes reached the
  // other. A linked paste's 겸용 shared them.
  testWidgets('a cel named into a 겸용 made from a drawn cut is that cut\'s '
      'picture, before and after either is drawn on', (tester) async {
    final (:session, :stroke, :keyOf, :expectOnePicture) =
        await _rig(tester);
    final store = session.renderCaches.brushFrameStore;

    final cut1 = session.requireActiveCut.id;
    session.createDrawingAtCurrentFrame();
    await tester.pumpAndSettle();
    stroke(20);
    session.frameVerbs.renameSelectedFrame('1');
    await tester.pumpAndSettle();

    session.cutVerbs.createLinkedCutFromActiveCut();
    await tester.pumpAndSettle();
    final cut2 = session.requireActiveCut.id;
    expect(cut2, isNot(cut1), reason: '⛔전제: the 겸용 stands');
    session.createDrawingAtCurrentFrame();
    await tester.pumpAndSettle();
    final conflict = session.frameVerbs.renameSelectedFrame('1');
    expect(conflict, isNotNull, reason: '⛔전제: the bank holds a "1"');
    session.frameVerbs.linkSelectedFrame(conflict!);
    await tester.pumpAndSettle();

    expect(
      store.canonicalKeyOf(keyOf(cut2)),
      store.canonicalKeyOf(keyOf(cut1)),
      reason: 'the cel named "1" in the 겸용 is cut1\'s "1"',
    );
    expectOnePicture(cut2, when: 'as it shows');
    expectOnePicture(cut1, when: 'as it shows');

    // What the screens hear, and the cel each cut's pictures read.
    final told = <CutId>{};
    void hear(BrushFrameCacheInvalidation change) =>
        told.add(change.frameKey.cutId);
    session.renderCaches.cacheInvalidationHub.addBrushFrameListener(hear);
    addTearDown(
      () => session.renderCaches.cacheInvalidationHub
          .removeBrushFrameListener(hear),
    );
    Object? celIn(CutId cutId) {
      final key = keyOf(cutId);
      return session.renderCaches.celSurfaceIn(
        session.cutById(cutId)!,
        key.layerId,
        key.pictureId.cel,
      );
    }

    session.selectCut(cut1);
    await tester.pumpAndSettle();
    told.clear();
    stroke(60);
    await tester.pumpAndSettle();
    expectOnePicture(cut1, when: 'drawn on in cut1');
    expectOnePicture(cut2, when: 'drawn on in cut1, seen from the 겸용');
    expect(told, containsAll([cut1, cut2]), reason: 'the 겸용 hears it');
    expect(identical(celIn(cut2), celIn(cut1)), isTrue);

    session.selectCut(cut2);
    await tester.pumpAndSettle();
    told.clear();
    stroke(100);
    await tester.pumpAndSettle();
    expectOnePicture(cut2, when: 'drawn on in the 겸용');
    expectOnePicture(cut1, when: 'drawn on in the 겸용, seen from cut1');
    expect(told, containsAll([cut1, cut2]), reason: 'cut1 hears it');
    expect(identical(celIn(cut1), celIn(cut2)), isTrue);
  });

  // The same order with the pen on the canvas, as 검증/서피스 drew it: the
  // first cel made by its stroke (the auto frame), every stroke a pointer's.
  testWidgets('a 겸용 made from a cut drawn by pen shares the cel named into '
      'it with that cut, stroke by stroke', (tester) async {
    final (:session, stroke: _, :keyOf, :expectOnePicture) =
        await _rig(tester);
    Future<void> pen(Offset at) async {
      final press = await tester.startGesture(
        visibleCanvasPoint(tester, offset: at),
        kind: PointerDeviceKind.stylus,
      );
      await tester.pump();
      await press.moveBy(const Offset(30, 20));
      await tester.pump();
      await press.up();
      await tester.pumpAndSettle();
    }

    Set<TileCoord> inkIn(CutId cutId) {
      final key = keyOf(cutId);
      return {
        ...?session.renderCaches
            .celSurfaceIn(
              session.cutById(cutId)!,
              key.layerId,
              key.pictureId.cel,
            )
            ?.tiles
            .keys,
      };
    }

    final cut1 = session.requireActiveCut.id;
    session.selectFrameIndex(0);
    session.createDrawingAtCurrentFrame();
    await tester.pumpAndSettle();
    await pen(const Offset(-120, -60));
    session.frameVerbs.renameSelectedFrame('1');
    await tester.pumpAndSettle();
    final first = inkIn(cut1);
    expect(first, isNotEmpty, reason: '⛔전제: it holds the stroke');

    session.cutVerbs.createLinkedCutFromActiveCut();
    await tester.pumpAndSettle();
    final cut2 = session.requireActiveCut.id;
    session.selectFrameIndex(0);
    session.createDrawingAtCurrentFrame();
    await tester.pumpAndSettle();
    final conflict = session.frameVerbs.renameSelectedFrame('1');
    expect(conflict, isNotNull, reason: '⛔전제: the bank holds a "1"');
    session.frameVerbs.linkSelectedFrame(conflict!);
    await tester.pumpAndSettle();
    expect(inkIn(cut2), first, reason: 'it shows cut1\'s "1"');

    session.selectCut(cut1);
    await tester.pumpAndSettle();
    await pen(const Offset(120, 60));
    final both = inkIn(cut1);
    expect(both, isNot(first), reason: '⛔전제: the second stroke landed');
    expectOnePicture(cut1, when: 'penned in cut1');
    expectOnePicture(cut2, when: 'penned in cut1, seen from the 겸용');
    expect(inkIn(cut2), both, reason: 'the 겸용 shows the new stroke');

    session.selectCut(cut2);
    await tester.pumpAndSettle();
    await pen(const Offset(-120, 60));
    final all = inkIn(cut2);
    expect(all, isNot(both), reason: '⛔전제: the third stroke landed');
    expectOnePicture(cut2, when: 'penned in the 겸용');
    expectOnePicture(cut1, when: 'penned in the 겸용, seen from cut1');
    expect(inkIn(cut1), all, reason: 'cut1 shows the 겸용\'s stroke');
  });
}
