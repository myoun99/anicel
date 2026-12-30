import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/services/editing/default_cut_helpers.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/playback/frame_picture_view.dart';

import '../../helpers/a_canvas_standing_on_a_frame.dart';
import '../../helpers/a_move_lands.dart';
import '../../helpers/settle_async.dart';

/// 🗣️H98 (유저 2026-11-26: 「레이어이동도 재생헤드가 진짜 그림 준비되면
/// 이동하는거랑 같은법 적용해서 준비되면 이동하도록? 레이어솔로하고
/// 다른레이어 이동하는 상황이라던가」): a move onto another row that changes
/// what the canvas shows — the solo following it — leaves the row, its
/// eyes and the screen where they are until the picture of the row it goes
/// to is there, and they land together (`StandsWithItsPicture.moveToRow`).
/// One that changes nothing of it seats at once, as it always did.
///
/// Two rows, `b` over `a`, a tile of each painted on both their frames.
void main() {
  const red = [255, 0, 0, 255];
  const blue = [0, 0, 255, 255];

  /// [cut] with its drawing row two: [upper] over [lower].
  Cut withTwoRows(Cut cut, String upper, String lower) {
    final row = cut.layers.firstWhere(layerAcceptsBrushInput);
    Layer named(String id) => row.copyWith(
      id: LayerId(id),
      name: id,
      frames: [
        for (final at in [0, 1])
          Frame(id: FrameId('$id$at'), duration: 1),
      ],
      timeline: {
        for (final at in [0, 1])
          at: TimelineExposure.drawing(FrameId('$id$at'), length: 1),
      },
    );
    return cut.copyWith(
      layers: [
        for (final layer in cut.layers)
          if (layer.id == row.id) ...[named(upper), named(lower)] else layer,
      ],
    );
  }

  /// `b` over `a` — and, [twoCuts] asked, a cut after it of `d` over `c`.
  Project fixture({bool twoCuts = false}) {
    final base = createDefaultProject();
    final track = base.tracks.first;
    final cut = track.cuts.first;
    return base.copyWith(
      tracks: [
        track.copyWith(
          cuts: [
            withTwoRows(cut, 'b', 'a'),
            if (twoCuts)
              withTwoRows(
                createDefaultCut(
                  cutId: const CutId('two'),
                  name: '2',
                  layerId: const LayerId('x'),
                ),
                'd',
                'c',
              ),
          ],
        ),
      ],
    );
  }

  /// Paints tile ([x], 1) of [cel] — of [cut], else the active one — whole
  /// with [rgba].
  void paintTile(
    EditorSessionManager s,
    String cel,
    int x,
    List<int> rgba, {
    Cut? cut,
  }) {
    final key = s.brushFrameKeyForCut(
      cut ?? s.requireActiveCut,
      LayerId(cel.substring(0, 1)),
      PictureId.first(FrameId(cel)),
    );
    final coordinator = s.pixelEditing.coordinator!;
    final base = coordinator.currentSurfaceOf(key);
    final size = base.tileSize;
    final pixels = Uint8List(size * size * 4);
    for (var i = 0; i < pixels.length; i += 4) {
      pixels.setRange(i, i + 4, rgba);
    }
    coordinator.restoreSurfaceSnapshot(
      key,
      base.putTiles([
        (
          coord: TileCoord(x: x, y: 1),
          tile: BitmapTile(size: size, pixels: pixels),
        ),
      ]),
    );
  }

  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await lendBothClocks(
      tester,
      rounds: 6,
      step: const Duration(milliseconds: 20),
    );
    await lendBothClocks(tester, rounds: 2);
  }

  /// The eyes of the cut's rows, by name.
  Map<String, bool> eyes(EditorSessionManager s) => {
    for (final layer in s.requireActiveCut.layers)
      if (layer.id.value.length == 1) layer.id.value: layer.isVisible,
  };

  /// Whether the canvas's view shows the picture of the frame it is handed
  /// — the store's, under the key it asks — and not the frame as it stands.
  bool showsItsPicture(WidgetTester tester) {
    final view = tester.widget<FramePictureView>(theFramesPicture());
    final pictures = view.run.pictures;
    final key = pictures.keyOfStack(view.nodes, view.picture);
    final state = tester.state(theFramesPicture()) as dynamic;
    // ignore: avoid_dynamic_calls
    final asItStands = state.drawnAsItStands as bool;
    return pictures.store.peek(key) != null && !asItStands;
  }

  /// The editor on frame 0 of row `a`, each row's frames painted, its
  /// picture shown — [solo] up on `a` where asked — and no other picture
  /// kept.
  Future<EditorSessionManager> up(
    WidgetTester tester, {
    required bool solo,
    bool twoCuts = false,
  }) async {
    await tester.binding.setSurfaceSize(const Size(1700, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(home: HomePage(initialProject: fixture(twoCuts: twoCuts))),
    );
    await tester.pumpAndSettle();
    final s = tester
        .widget<EditorWorkspace>(find.byType(EditorWorkspace))
        .session;
    s.selectLayer(const LayerId('a'));
    s.selectFrameIndex(0);
    await settle(tester);
    for (final at in [0, 1]) {
      paintTile(s, 'a$at', at, red);
      paintTile(s, 'b$at', at + 2, blue);
      if (s.cutById(const CutId('two')) case final two? when twoCuts) {
        paintTile(s, 'c$at', at, red, cut: two);
        paintTile(s, 'd$at', at + 2, blue, cut: two);
      }
    }
    if (solo) {
      s.visibilitySolo.toggleLayerVisibilitySolo();
    }
    await settle(tester);
    expect(showsItsPicture(tester), isTrue, reason: 'premise: it stands');
    s.playbackRig.framePictures.store.letGoUnpinnedWhere((_) => true);
    expect(s.activeLayerId, const LayerId('a'), reason: 'premise');
    return s;
  }

  testWidgets('🎯in the solo, a move onto another row stands on the row, '
      'its eyes and its picture till the picture of the row it goes to is '
      'there, and they land together', (tester) async {
    final s = await up(tester, solo: true);
    final eyesStood = eyes(s);
    expect(eyesStood, {'b': false, 'a': true}, reason: 'premise: the solo');

    s.selectLayer(const LayerId('b'));
    await tester.pump();

    expect(
      s.standsWithItsPicture.waitsFor.value,
      0,
      reason: "premise: the solo's picture on b is not there yet",
    );
    expect(s.activeLayerId, const LayerId('a'), reason: 'the row stands');
    expect(eyes(s), eyesStood, reason: 'and its eyes, the screen with them');
    expect(showsItsPicture(tester), isTrue, reason: 'no frame drawn bare');

    await theMoveLands(tester, s);

    expect(s.activeLayerId, const LayerId('b'));
    expect(eyes(s), {'b': true, 'a': false});
    expect(
      showsItsPicture(tester),
      isTrue,
      reason: 'the canvas takes the picture the move waited for, on the '
          'frame it lands in',
    );
  });

  // 🎯F-635 (유저 2026-12-01: 「콘티패널에서 콘티레이어의 활성레이어 솔로가
  // 다른컷 콘티레이어 넘어가면 풀림」): the solo stays up across cuts, so a
  // move into another cut shows it there soloed on the row it lands on.
  testWidgets('🎯in the solo, a move into another cut stands where it is '
      'till the picture there — soloed on the row it lands on — is there, '
      'and the canvas takes that picture as it lands', (tester) async {
    final s = await up(tester, solo: true, twoCuts: true);

    s.goToCut(const CutId('two'), 0);
    await tester.pump();

    expect(s.standsWithItsPicture.waitsFor.value, 0, reason: 'premise');
    expect(s.activeCutId, isNot(const CutId('two')), reason: 'it stands');

    await theMoveLands(tester, s);

    expect(s.activeCutId, const CutId('two'));
    expect(s.visibilitySolo.layerVisibilitySoloEnabled, isTrue);
    final landedOn = s.activeLayerId!.value;
    expect(eyes(s), {
      for (final row in ['d', 'c']) row: row == landedOn,
    }, reason: 'the solo up on $landedOn');
    expect(
      showsItsPicture(tester),
      isTrue,
      reason: 'the canvas takes the picture the move waited for',
    );
  });

  testWidgets('a move onto another row that changes nothing the canvas '
      'shows seats at once', (tester) async {
    final s = await up(tester, solo: false);

    s.selectLayer(const LayerId('b'));

    expect(s.standsWithItsPicture.waitsFor.value, isNull);
    expect(s.activeLayerId, const LayerId('b'));
  });

  testWidgets('🎯in the solo, a press on a cell of another row lands the row '
      'and the frame together — the seek it makes after the seat does not '
      'take the seat\'s place', (tester) async {
    final s = await up(tester, solo: true);

    s.standOnRow(const LayerRowAddress(LayerId('b')), frameIndex: 1);
    await tester.pump();

    expect(s.standsWithItsPicture.waitsFor.value, 1, reason: 'premise');
    expect(s.activeLayerId, const LayerId('a'));
    expect(s.currentFrameIndex, 0);

    await theMoveLands(tester, s);

    expect(s.activeLayerId, const LayerId('b'), reason: 'the seat lands too');
    expect(s.currentFrameIndex, 1);
    expect(eyes(s), {'b': true, 'a': false});
    expect(showsItsPicture(tester), isTrue);
  });

  testWidgets('🎯in the solo, the walk of an undo onto another row waits '
      'for the picture shown standing there, and lands with it', (
    tester,
  ) async {
    final s = await up(tester, solo: true);
    var landed = false;

    s.standing.standOn(
      (
        cut: s.activeCutId!,
        layer: const LayerId('b'),
        lane: null,
        rail: null,
        frame: 0,
      ),
      landed: () => landed = true,
    );
    await tester.pump();

    expect(s.standsWithItsPicture.waitsFor.value, 0, reason: 'premise');
    expect(s.activeLayerId, const LayerId('a'));
    expect(landed, isFalse, reason: 'the undo comes once the walk lands');

    await theMoveLands(tester, s);

    expect(landed, isTrue);
    expect(s.activeLayerId, const LayerId('b'));
    expect(eyes(s), {'b': true, 'a': false});
    expect(showsItsPicture(tester), isTrue);
  });

  testWidgets('in the solo, a move back onto the row stood on while one '
      'onto another waits lands there at once, and the other never does', (
    tester,
  ) async {
    final s = await up(tester, solo: true);

    s.selectLayer(const LayerId('b'));
    await tester.pump();
    expect(s.standsWithItsPicture.waitsFor.value, 0, reason: 'premise');
    s.selectLayer(const LayerId('a'));

    expect(s.standsWithItsPicture.waitsFor.value, isNull);
    await settle(tester);
    expect(s.activeLayerId, const LayerId('a'));
    expect(eyes(s), {'b': false, 'a': true});
  });

  testWidgets('a move onto another row that changes nothing the canvas '
      'shows, asked while a seek waits, seats at once — and the seek lands', (
    tester,
  ) async {
    final s = await up(tester, solo: false);

    s.selectFrameIndex(1);
    await tester.pump();
    expect(s.standsWithItsPicture.waitsFor.value, 1, reason: 'premise');
    s.selectLayer(const LayerId('b'));

    expect(s.activeLayerId, const LayerId('b'));
    expect(s.currentFrameIndex, 0, reason: 'the seek still waits');
    await theMoveLands(tester, s);
    expect(s.currentFrameIndex, 1);
    expect(s.activeLayerId, const LayerId('b'));
  });
}
