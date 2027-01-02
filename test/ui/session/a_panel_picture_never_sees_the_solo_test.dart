import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/brush_frame_cache_invalidation.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/canvas_viewport.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/ui/brush/brush_tool_state.dart';
import 'package:anicel/src/ui/conte/conte_ink.dart';
import 'package:anicel/src/ui/conte/conte_picture_ink.dart';
import 'package:anicel/src/ui/conte/conte_picture_live.dart';
import 'package:anicel/src/ui/conte/conte_tab_host.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/session/visibility_solo.dart';
import 'package:anicel/src/ui/storyboard_cut_thumbnail_store.dart';
import 'package:anicel/src/ui/storyboard_tab_host.dart';

import '../../helpers/a_canvas_standing_on_a_frame.dart';
import '../../helpers/conte_book.dart';
import '../../helpers/device_viewport.dart';
import '../../helpers/draw_on_current_frame.dart';
import '../../helpers/the_tree_goes_first.dart';
import '../../helpers/until_the_brushes_land.dart';
import '../../helpers/until_the_panel_pictures_land.dart';

/// 🚨A PANEL'S PICTURE NEVER SEES THE SOLO (🗣️a-solo-redraws-the-conte-
/// panel-pictures-Q1, 유저 2026-12-02: 「활성레이어 솔로하고 시간지나면
/// 콘티패널 그림들 솔로대로 다시만드는데, 솔로 상태일땐 안만드는거 어떻지?」 —
/// 「1번대로」 = 「콘티 패널 그림은 솔로를 안 본다」).
///
/// A picture shows each row's eye from before the solo — the eyes the file
/// keeps — so engaging the solo or leaving it draws none of them again,
/// and a stroke drawn during it lands in them with the other rows showing.
/// The conte sheet's cells are the same pictures (one store), its live
/// picture is its print (F-215, F-533-Q8), and it prints no solo either.
void main() {
  opensTheEnginesScreens();

  /// Held by its own type — `tool/mutation_run.dart` picks a file's
  /// witnesses by which tests IMPORT it.
  VisibilitySolo soloOf(EditorSessionManager s) => s.visibilitySolo;

  EditorSessionManager session() {
    final s = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(s.dispose);
    return s;
  }

  Map<LayerId, bool> eyesOf(Cut cut) => {
    for (final row in cut.layers) row.id: row.isVisible,
  };

  test('a cut without the solo: itself with none up, each row\'s eye from '
      'before it while it stands — one cut for the same cut — and itself '
      'again once it is left', () {
    final s = session();
    // The row stood on, hidden by hand: the solo shows it, its picture not.
    s.layerSwitches.toggleLayerVisibility(s.activeLayerId!);
    final before = s.requireActiveCut;
    expect(
      eyesOf(before)[s.activeLayerId],
      isFalse,
      reason: '⛔premise: hidden',
    );
    expect(soloOf(s).cutAsWithoutSolo(before), same(before));

    soloOf(s).toggleLayerVisibilitySolo();
    final soloed = s.requireActiveCut;
    expect(
      eyesOf(soloed),
      isNot(eyesOf(before)),
      reason: '⛔premise: the solo turned an eye',
    );
    final pictured = soloOf(s).cutAsWithoutSolo(soloed);
    expect(eyesOf(pictured), eyesOf(before));
    expect(
      soloOf(s).cutAsWithoutSolo(soloed),
      same(pictured),
      reason: 'one cut while the solo stands: what the pictures\' '
          'signatures are kept on (I-22)',
    );

    soloOf(s).toggleLayerVisibilitySolo();
    final left = s.requireActiveCut;
    expect(eyesOf(left), eyesOf(before), reason: '⛔premise: left');
    expect(soloOf(s).cutAsWithoutSolo(left), same(left));
  });

  // 🗣️a-solo-redraws-the-conte-panel-pictures-Q2 (유저 2026-12-02:
  // 「내보내기는 솔로를 안 본다 (전부)」) — what every export is drawn from.
  test('the project as the file has it: itself with no solo up, the eyes '
      'from before it while it stands — one project for the same project, '
      'what the export window\'s pages are kept on', () {
    final s = session();
    Map<LayerId, bool> eyes(Project project) =>
        eyesOf(project.tracks.first.cuts.first);
    final before = s.repository.requireProject();
    expect(soloOf(s).projectAsSaved, same(before));

    soloOf(s).toggleLayerVisibilitySolo();
    final soloed = s.repository.requireProject();
    expect(eyes(soloed), isNot(eyes(before)), reason: '⛔premise');
    final asSaved = soloOf(s).projectAsSaved;
    expect(eyes(asSaved), eyes(before));
    expect(soloOf(s).projectAsSaved, same(asSaved));

    soloOf(s).toggleLayerVisibilitySolo();
    expect(soloOf(s).projectAsSaved, same(s.repository.requireProject()));
  });

  Future<ui.Image> tinyImage() async {
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawRect(const Rect.fromLTWH(0, 0, 2, 2), Paint());
    final picture = recorder.endRecording();
    try {
      return await picture.toImage(2, 2);
    } finally {
      picture.dispose();
    }
  }

  /// [paint]'s asks, made again whenever a picture lands, until nothing is
  /// left to render — bounded, so a store that never rests fails here.
  Future<void> shownUntilIdle(
    WidgetTester tester,
    StoryboardCutThumbnailStore store,
    void Function() paint,
  ) async {
    store.addListener(paint);
    try {
      await tester.runAsync(() async {
        paint();
        for (var wait = 0; store.pending; wait += 1) {
          if (wait == 400) {
            fail('the store never came to rest');
          }
          await Future<void>.delayed(const Duration(milliseconds: 5));
        }
      });
    } finally {
      store.removeListener(paint);
    }
  }

  testWidgets('🚨the panel pictures: the solo engaged and left draws none '
      'again, and a stroke drawn during it is drawn with the rows as they '
      'were — the others showing', (tester) async {
    final s = session();
    drawOnCurrentFrame(s);
    final before = s.requireActiveCut;
    final handed = <Cut>[];
    final store = StoryboardCutThumbnailStore(
      originalSize: () => const ui.Size(1920, 1080),
      render: (cut, _, _, _) {
        handed.add(cut);
        return tinyImage();
      },
      asPictured: soloOf(s).cutAsWithoutSolo,
      invalidationHub: s.renderCaches.cacheInvalidationHub,
    );
    addTearDown(store.dispose);
    void paint() => store.thumbnailFor(s.requireActiveCut, 0, shownHeight: 72);
    await shownUntilIdle(tester, store, paint);
    expect(handed, hasLength(1), reason: '⛔premise: the picture is made');

    soloOf(s).toggleLayerVisibilitySolo();
    expect(
      eyesOf(s.requireActiveCut),
      isNot(eyesOf(before)),
      reason: '⛔premise: the solo turned an eye',
    );
    await shownUntilIdle(tester, store, paint);
    expect(handed, hasLength(1), reason: 'engaging the solo draws none');
    final spelled = store.debugSignaturesRead;
    paint();
    paint();
    expect(
      store.debugSignaturesRead,
      spelled,
      reason: 'asked again with the solo up, the cut is spelled once (I-22)',
    );

    // A stroke during the solo: ink in the cel the pen stands on, told as
    // its commit tells it.
    final cel = s.editingCanvas.activeBrushEditorSelection!;
    inkTheCurrentCel(s);
    s.renderCaches.cacheInvalidationHub.invalidateBrushFrame(
      BrushFrameCacheInvalidation(
        frameKey: s.brushFrameKeyForCut(
          s.requireActiveCut,
          cel.layerId,
          cel.pictureId,
        ),
        wholeFrame: true,
      ),
    );
    // What the session's caches take up after it, on the test's clock.
    await tester.pump(Duration.zero);
    await shownUntilIdle(tester, store, paint);
    expect(handed, hasLength(2), reason: 'the stroke is drawn in');
    expect(
      eyesOf(handed.last),
      eyesOf(before),
      reason: 'with the other rows showing, as before the solo',
    );

    soloOf(s).toggleLayerVisibilitySolo();
    await shownUntilIdle(tester, store, paint);
    expect(handed, hasLength(2), reason: 'leaving the solo draws none');
  });

  // 🗣️a-solo-redraws-the-conte-panel-pictures-Q3 (유저 2026-12-05: 「이번주에
  // 고치자」): soloing the conte row drew every cut's block again, in the
  // row's solo.
  test('🚨every cut\'s picture, not the cut stood in alone: soloing its '
      'conte row or a row of its own changes what no cut\'s picture is made '
      'of', () async {
    Layer row(String id, LayerKind kind) => Layer(
      id: LayerId(id),
      name: id,
      kind: kind,
      frames: [Frame(id: FrameId('$id-0'), duration: 1)],
      timeline: {0: TimelineExposure.drawing(FrameId('$id-0'), length: 1)},
    );
    Cut cut(String id) => Cut(
      id: CutId(id),
      name: id,
      duration: 1,
      canvasSize: const CanvasSize(width: 640, height: 360),
      layers: [
        row('sb-$id', LayerKind.storyboard),
        row('a-$id', LayerKind.animation),
        row('b-$id', LayerKind.animation),
      ],
    );
    final s = EditorSessionManager(
      initialProject: Project(
        id: const ProjectId('solo-cuts'),
        name: 'Solo',
        createdAt: DateTime.utc(2026, 12, 5),
        tracks: [
          Track(
            id: const TrackId('track'),
            name: 'Video',
            cuts: [cut('c1'), cut('c2'), cut('c3')],
          ),
        ],
      ),
    );
    addTearDown(s.dispose);
    final store = StoryboardCutThumbnailStore(
      originalSize: () => const ui.Size(1920, 1080),
      render: (_, _, _, _) => tinyImage(),
      asPictured: soloOf(s).cutAsWithoutSolo,
      invalidationHub: s.renderCaches.cacheInvalidationHub,
    );
    addTearDown(store.dispose);
    Map<CutId, Object> made() => {
      for (final cut in s.repository.requireProject().tracks.single.cuts)
        cut.id: store.thumbnails.madeOf(cut, 0),
    };
    List<Map<LayerId, bool>> fileEyes(Project project) => [
      for (final cut in project.tracks.single.cuts) eyesOf(cut),
    ];
    s.selectCut(const CutId('c1'));
    final before = made();
    final eyesBefore = fileEyes(s.repository.requireProject());
    for (final soloed in const [LayerId('sb-c1'), LayerId('a-c1')]) {
      s.selectLayer(soloed);
      soloOf(s).toggleLayerVisibilitySolo();
      expect(
        eyesOf(s.requireActiveCut).containsValue(false),
        isTrue,
        reason: '⛔premise: the solo hid a row',
      );
      expect(made(), before, reason: '${soloed.value} soloed');
      expect(
        fileEyes(soloOf(s).projectAsSaved),
        eyesBefore,
        reason: '${soloed.value} soloed: the file has every cut\'s eyes from '
            'before it (Q2)',
      );
      soloOf(s).toggleLayerVisibilitySolo();
      expect(made(), before, reason: '${soloed.value} left');
    }
  });

  test('the conte sheet prints no solo: engaged or left, it prints the '
      'same — an eye set by hand it prints', () {
    final s = session();
    final printed = ConteTabHost.printedBy(s);

    soloOf(s).toggleLayerVisibilitySolo();
    expect(ConteTabHost.printedBy(s), printed, reason: 'engaged');
    soloOf(s).toggleLayerVisibilitySolo();
    expect(ConteTabHost.printedBy(s), printed, reason: 'left');

    s.layerSwitches.toggleLayerVisibility(s.activeLayerId!);
    expect(ConteTabHost.printedBy(s), isNot(printed));
  });

  testWidgets('the conte sheet\'s live picture is its print: the rows as '
      'they were before the solo', (tester) async {
    const conteRow = LayerId('sb');
    const cutId = CutId('c');
    Layer row(LayerId id, LayerKind kind) => Layer(
      id: id,
      name: id.value,
      kind: kind,
      frames: [
        Frame(id: FrameId('${id.value}-0'), duration: 1),
      ],
      timeline: {
        0: TimelineExposure.drawing(FrameId('${id.value}-0'), length: 1),
      },
    );
    final s = EditorSessionManager(
      initialProject: Project(
        id: const ProjectId('solo-conte'),
        name: 'Solo',
        createdAt: DateTime.utc(2026, 12, 2),
        tracks: [
          Track(
            id: const TrackId('track'),
            name: 'Video',
            cuts: [
              Cut(
                id: cutId,
                name: 'C',
                duration: 1,
                canvasSize: const CanvasSize(width: 640, height: 360),
                layers: [
                  row(conteRow, LayerKind.storyboard),
                  row(const LayerId('a'), LayerKind.animation),
                ],
              ),
            ],
          ),
        ],
      ),
    );
    await itsToolsOpen(tester, s.renderCaches.framePictureStore);
    addTearDown(s.dispose);
    s.selectCut(cutId);
    s.selectLayer(conteRow);
    final ink = ConteInkController();
    addTearDown(ink.dispose);
    final cels = ContePictureInkController(
      cels: s.renderCaches.brushFrameStore,
    );
    addTearDown(cels.dispose);
    final brush = ValueNotifier<BrushToolState>(BrushToolState.defaults);
    addTearDown(brush.dispose);
    await tester.binding.setSurfaceSize(const Size(900, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    theTreeGoesFirst(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListenableBuilder(
            listenable: Listenable.merge([s, ink, cels]),
            builder: (context, _) => ConteTabHost(
              session: s,
              thumbnails: null,
              viewport: seedFromRender(
                tester,
                onConteBody(s, CanvasViewport()),
              ),
              inkController: ink,
              pictures: cels,
              brushToolState: brush,
              brushAllowed: true,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    Map<LayerId, bool> live() => eyesOf(
      tester
          .widget<ContePictureLive>(find.byType(ContePictureLive))
          .pictures
          .single
          .cut,
    );
    final before = live();

    soloOf(s).toggleLayerVisibilitySolo();
    await tester.pumpAndSettle();
    expect(
      eyesOf(s.requireActiveCut),
      isNot(before),
      reason: '⛔premise: the solo turned an eye',
    );
    expect(live(), before);
  });

  testWidgets('🚨in the app: the conte panel and the conte sheet draw no '
      'picture again for the solo, engaged or left, and the sheet is not '
      'built again', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1500, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(home: HomePage(initialProject: createDefaultProject())),
    );
    await tester.pumpAndSettle();
    Future<void> open(String tab) async {
      await tester.tap(find.byKey(ValueKey<String>(tab)));
      await tester.pumpAndSettle();
    }

    await open('timeline-mode-storyboard-button');
    final panel = tester.widget<StoryboardTabHost>(
      find.byType(StoryboardTabHost),
    );
    final thumbnails = panel.thumbnails!;
    final s = panel.session;
    await untilTheBrushesLand(tester);
    await untilThePanelPicturesLand(tester, thumbnails);
    var landed = 0;
    void count() => landed += 1;
    thumbnails.landed.addListener(count);
    addTearDown(() => thumbnails.landed.removeListener(count));
    final made = thumbnails.madeOf(s.requireActiveCut, 0);
    final eyes = eyesOf(s.requireActiveCut);

    /// The solo engaged or left, and what the surfaces ask of the store as
    /// they paint it: nothing to draw.
    Future<void> soloTurned(String where) async {
      soloOf(s).toggleLayerVisibilitySolo();
      await tester.pump();
      expect(thumbnails.pending(), isFalse, reason: '$where: none asked');
      expect(thumbnails.madeOf(s.requireActiveCut, 0), made, reason: where);
      await untilThePanelPicturesLand(tester, thumbnails);
    }

    await soloTurned('the conte panel, engaged');
    expect(
      eyesOf(s.requireActiveCut),
      isNot(eyes),
      reason: '⛔premise: the solo turned an eye',
    );
    await soloTurned('the conte panel, left');

    await open('timeline-mode-conte-button');
    await untilThePanelPicturesLand(tester, thumbnails);
    final sheet = tester.widget<ConteTabHost>(find.byType(ConteTabHost));
    await soloTurned('the conte sheet, engaged');
    await soloTurned('the conte sheet, left');
    expect(
      identical(tester.widget<ConteTabHost>(find.byType(ConteTabHost)), sheet),
      isTrue,
      reason: 'the sheet prints no solo',
    );
    expect(eyesOf(s.requireActiveCut), eyes, reason: '⛔premise: left');
    expect(landed, 0, reason: 'no picture landed: none was drawn');
  });
}
