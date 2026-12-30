import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/pixel_verb_settings.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/services/cel_pixel_overwrite.dart'
    show CelPixelVerb;
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/shortcuts/editor_action_registry.dart'
    show EditorActionIds;

import '../helpers/shared_pill.dart';
import '../helpers/surface_rgba_in_place.dart';
import '../helpers/wait_window.dart';

/// 🗣️I-235 (유저 2026-12-21): 「대상 색 변환버튼추가. 내용은 선택한 색만
/// 현재 색으로 변환함. 허용치 있고 미리보기 존재.」 — its target a chip in
/// the row (I-235-Q1, 유저 2026-12-22: 「줄에 대상 색 칩을 둔다」).
void main() {
  const a = LayerId('row-a');
  const target = 0xFFC8280A;
  const written = 0xFF0C8CE6;
  const rowButton = ValueKey<String>('shared-replace-target-colour-button');

  /// Four inks along the tile's top, as stored RGBA: the target at two
  /// alphas, one two bytes off it, and another colour.
  const inks = [0xC8280AFF, 0xC8280A64, 0xCA280AFF, 0x323C46FF];

  Project fixture() {
    final base = createDefaultProject();
    final track = base.tracks.first;
    final cut = track.cuts.first;
    final row = cut.layers.firstWhere(layerAcceptsBrushInput);
    final cel = FrameId('${a.value}-0');
    return base.copyWith(
      tracks: [
        track.copyWith(
          cuts: [
            cut.copyWith(
              layers: [
                for (final layer in cut.layers)
                  if (layer.id == row.id)
                    row.copyWith(
                      id: a,
                      name: a.value,
                      frames: [Frame(id: cel, duration: 1)],
                      timeline: {0: TimelineExposure.drawing(cel, length: 1)},
                    )
                  else
                    layer,
              ],
            ),
          ],
        ),
      ],
    );
  }

  BrushFrameKey celOf(EditorSessionManager session) =>
      session.brushFrameKeyForCut(
        session.requireActiveCut,
        a,
        PictureId.first(FrameId('${a.value}-0')),
      );

  List<int> pixelsOf(BitmapSurface surface) => [
    for (var x = 0; x < inks.length; x += 1)
      surfaceRgbaInPlace(surface, x, 0) ?? 0,
  ];

  List<int> stored(EditorSessionManager session) => pixelsOf(
    session.pixelEditing.coordinator!.currentSurfaceOf(celOf(session)),
  );

  /// Stands on the inked cel, the tool holding [target], and opens the
  /// 색 편집 list.
  Future<EditorSessionManager> openTheList(WidgetTester tester) async {
    addTearDown(
      () => PixelVerbSettings.settings.value = const PixelVerbSettings(),
    );
    await tester.binding.setSurfaceSize(const Size(1700, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(home: HomePage(initialProject: fixture())),
    );
    await tester.pumpAndSettle();
    await openSharedPill(tester);
    final workspace = tester.widget<EditorWorkspace>(
      find.byType(EditorWorkspace),
    );
    final session = workspace.session;
    session.selectLayer(a);
    session.selectFrameIndex(0);
    final coordinator = session.pixelEditing.coordinator!;
    final base = coordinator.currentSurfaceOf(celOf(session));
    final pixels = Uint8List(base.tileSize * base.tileSize * 4);
    for (final (x, rgba) in inks.indexed) {
      ByteData.sublistView(pixels).setUint32(x * 4, rgba);
    }
    coordinator.restoreSurfaceSnapshot(
      celOf(session),
      base.putTiles([
        (
          coord: TileCoord(x: 0, y: 0),
          tile: BitmapTile(size: base.tileSize, pixels: pixels),
        ),
      ]),
    );
    workspace.brushTool!.value = workspace.brushTool!.value.copyWith(
      color: target,
    );
    await tester.pumpAndSettle();
    expect(stored(session), inks, reason: '⛔premise: the four inks');
    final head = find.byKey(
      const ValueKey<String>('shared-colour-edit-button'),
    );
    await tester.ensureVisible(head);
    await tester.pumpAndSettle();
    await tester.tap(head);
    await tester.pumpAndSettle();
    return session;
  }

  testWidgets('it stands over 전체 색 변환, its colour a chip whose window '
      'opens over the list and takes the current colour in', (tester) async {
    await openTheList(tester);
    expect(
      tester.getRect(find.byKey(rowButton)).bottom,
      lessThanOrEqualTo(
        tester
            .getRect(
              find.byKey(const ValueKey<String>('shared-replace-colour-button')),
            )
            .top,
      ),
      reason: 'the new row right over the one it came from',
    );

    await tester.tap(
      find.byKey(const ValueKey<String>('shared-replace-target-colour')),
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>('color-picker-wheel')),
      findsOneWidget,
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('color-picker-use-current')),
    );
    await tester.pumpAndSettle();
    expect(PixelVerbSettings.settings.value.targetColour, target);
    expect(find.byKey(rowButton), findsOneWidget, reason: 'the list stays');
  });

  testWidgets('its preview and its press turn the target within its reach '
      'into the current colour, alpha kept, and nothing else — one undo '
      'gives every pixel back', (tester) async {
    final session = await openTheList(tester);
    tester
        .widget<EditorWorkspace>(find.byType(EditorWorkspace))
        .brushTool!
        .value = tester
        .widget<EditorWorkspace>(find.byType(EditorWorkspace))
        .brushTool!
        .value
        .copyWith(color: written);
    PixelVerbSettings.settings.value = const PixelVerbSettings(
      targetColour: target,
    );
    await tester.pumpAndSettle();
    const turned = [0x0C8CE6FF, 0x0C8CE664, 0xCA280AFF, 0x323C46FF];

    await tester.tap(
      find.byKey(
        const ValueKey<String>(
          '${EditorActionIds.editReplaceTargetColour}-preview',
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(session.pixelVerbPreview.verb, CelPixelVerb.replaceTargetColour);
    expect(pixelsOf(session.pixelVerbPreview.cels().values.single), turned);
    expect(stored(session), inks, reason: 'a preview writes nothing');

    PixelVerbSettings.settings.value = PixelVerbSettings.settings.value
        .copyWith(replaceTargetTolerance: 2);
    await tester.pumpAndSettle();
    const reached = [0x0C8CE6FF, 0x0C8CE664, 0x0C8CE6FF, 0x323C46FF];
    expect(pixelsOf(session.pixelVerbPreview.cels().values.single), reached);

    await windowBehind(tester, () => tester.tap(find.byKey(rowButton)));
    expect(stored(session), reached);

    await windowBehind(tester, () async => session.undo());
    expect(stored(session), inks);
  });
}
