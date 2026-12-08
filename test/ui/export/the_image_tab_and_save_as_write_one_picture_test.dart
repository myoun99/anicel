import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/app_language.dart';
import 'package:anicel/src/models/export_format_selection.dart';
import 'package:anicel/src/models/export_size_mode.dart';
import 'package:anicel/src/models/export_spec.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/property_track.dart';
import 'package:anicel/src/models/transform_track.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/export/export_frame_renderer.dart';
import 'package:anicel/src/ui/export/frame_image_file.dart';
import 'package:anicel/src/ui/export/still_image_encoders.dart';
import 'package:anicel/src/ui/shortcuts/editor_action_registry.dart';

import '../../helpers/dart_sources.dart';
import '../../helpers/draw_on_current_frame.dart';
import '../../helpers/project_scratch_folder.dart';

/// 🗣️backlog-21-Q7 (유저 2026-09-30): 「다른 이름으로 저장」's PNG · JPG is
/// 「내보내기 「이미지」와 같은 한 장」 (and what that one picture shows,
/// `a_saved_picture_shows_the_screen_test.dart`). The same picture because it
/// is the same code: the frame it is taken of, the ground it is drawn on, the
/// bytes it is written as and the one call that writes it are each spelled
/// once, here pinned — a behaviour test would pass two spellings that agree
/// today.
void main() {
  /// How often each file under `lib/src` calls [call] — `lib/src` spelled
  /// out, for the affected-tests selector.
  Map<String, int> callersOf(String call) => {
    for (final file in dartFilesUnder('lib/src'))
      if (call.allMatches(file.readAsStringSync()).length case final n
          when n > 0)
        libPath(file): n,
  };

  group('one spelling', () {
    test('⛔fixture premise: the scan reaches the calls it counts', () {
      expect(callersOf('ExportFrameRenderer('), isNotEmpty);
    });

    test('🚨a still file is written by two roads only: a run of many, and '
        'ONE frame', () {
      expect(callersOf('.exportImages('), {
        'lib/src/ui/export/export_dialog.dart': 1,
        'lib/src/ui/export/frame_image_file.dart': 1,
      }, reason: 'a lone frame written by hand is a copy of writeFrameImage');
    });

    test('the image tab\'s picture and Save As\'s are that one call', () {
      expect(callersOf('writeFrameImage('), {
        'lib/src/ui/export/export_dialog.dart': 1,
        'lib/src/ui/export/frame_image_file.dart': 1,
        'lib/src/ui/menu/editor_top_strip.dart': 1,
      });
    });

    // The preview's picture is the written frame read back, in the renderer
    // (`renderAsShown` is `asShownFrame`'s, 2026-11-12: the stills went on
    // the engine).
    test('🚨what that call writes and what the image tab previews are one '
        'render (F-547)', () {
      expect(callersOf('.asShownFrame('), {
        'lib/src/ui/export/frame_image_file.dart': 1,
      });
      expect(callersOf('.renderAsShown('), {
        'lib/src/ui/export/export_dialog.dart': 1,
      });
      expect(
        RegExp(
          r'Future<ui\.Image> renderAsShown\([^;]*?=> _handed\(\s*'
          r'await asShownFrame\(',
        ).hasMatch(
          File(
            'lib/src/ui/export/export_frame_renderer.dart',
          ).readAsStringSync(),
        ),
        isTrue,
        reason: 'the preview is the frame the file is written from',
      );
    });

    test('JPG bytes are made in one place', () {
      expect(callersOf('.encodeJpg('), {
        'lib/src/ui/export/still_image_encoders.dart': 1,
      });
    });

    test('a PNG file is laid out in one place — the engine\'s aside', () {
      expect(callersOf("'IHDR'"), {
        'lib/src/services/media/png_writing.dart': 1,
      }, reason: 'F-335 made the third writer; the pieces are spelled once');
    });
  });

  group('the shared pieces', () {
    late EditorSessionManager session;

    setUp(() {
      session = EditorSessionManager(initialProject: createDefaultProject());
    });

    tearDown(() => session.dispose());

    ui.Color groundOf(ExportFormatSelection format, {bool alphaVideo = false}) =>
        ExportFrameRenderer.forFormat(
          session: session,
          format: format,
          layerFx: ExportLayerFx.on,
          cameraLook: cameraLookUnsaid,
          alphaVideo: alphaVideo,
        ).ground;

    test('the ground: none where the file keeps alpha, the format\'s colour '
        'under any other still, white under a video', () {
      const red = 0xFFFF0000;
      expect(
        groundOf(const ExportFormatSelection(kind: ExportMediaKind.still)),
        const ui.Color(0x00000000),
        reason: 'a PNG asked for RGBA',
      );
      expect(
        groundOf(
          const ExportFormatSelection(
            kind: ExportMediaKind.still,
            channels: ExportChannels.rgb,
            backgroundArgb: red,
          ),
        ),
        const ui.Color(red),
      );
      expect(
        groundOf(
          const ExportFormatSelection(
            kind: ExportMediaKind.still,
            stillFormat: ExportStillFormat.jpg,
            backgroundArgb: red,
          ),
        ),
        const ui.Color(red),
        reason: 'a JPG keeps no alpha whatever it is asked',
      );
      expect(
        groundOf(const ExportFormatSelection(backgroundArgb: red)),
        const ui.Color(0xFFFFFFFF),
        reason: 'a video stands on white, not on the still\'s colour',
      );
      expect(
        groundOf(const ExportFormatSelection(), alphaVideo: true),
        const ui.Color(0x00000000),
      );
    });

    test('the frame: the playhead\'s, held inside its cut', () {
      final cut = session.requireActiveCut;
      session.editingFrameCursor.value = cut.duration + 40;
      final task = frameUnderThePlayhead(session)!;
      expect(task.cut.id, cut.id);
      expect(task.frameIndex, cut.duration - 1);

      session.editingFrameCursor.value = 0;
      expect(frameUnderThePlayhead(session)!.frameIndex, 0);
    });

    test('the bytes: a PNG that keeps its alpha is the engine\'s own; one in '
        'RGB (F-335) and a JPG have an encoder; a PSD, which is its rows, '
        'is no one picture\'s', () {
      expect(
        stillEncoderFor(const ExportFormatSelection(kind: ExportMediaKind.still)),
        isNull,
      );
      expect(
        stillEncoderFor(
          const ExportFormatSelection(
            kind: ExportMediaKind.still,
            channels: ExportChannels.rgb,
          ),
        ),
        isNotNull,
      );
      expect(
        stillEncoderFor(
          const ExportFormatSelection(
            kind: ExportMediaKind.still,
            stillFormat: ExportStillFormat.jpg,
          ),
        ),
        isNotNull,
      );
      expect(
        () => stillEncoderFor(
          const ExportFormatSelection(
            kind: ExportMediaKind.still,
            stillFormat: ExportStillFormat.psd,
          ),
        ),
        throwsArgumentError,
        reason: 'the engine\'s PNG in a file named .psd is no document',
      );
    });
  });

  group('the one call', () {
    late Directory folder;
    late EditorSessionManager session;

    setUp(() {
      folder = Directory.systemTemp.createTempSync('frame-image');
      deleteAfterSessionEnds(folder);
      session = EditorSessionManager(initialProject: createDefaultProject());
    });

    tearDown(() => session.dispose());

    const spec = ImageExportSpec(
      format: ExportFormatSelection(kind: ExportMediaKind.still),
      sizeMode: ExportSizeMode.canvas,
    );
    const guideInk = ui.Color(0xFF000000);

    testWidgets('writes the one file and says how far it came', (
      tester,
    ) async {
      final told = <(int, int)>[];
      final written = await tester.runAsync(
        () => writeFrameImage(
          session,
          frameUnderThePlayhead(session)!,
          spec,
          (
            directory: folder.path,
            name: 'frame.png',
            isCancelled: null,
            onProgress: (completed, total) => told.add((completed, total)),
            onLeftOut: null,
          ),
          guideInk: guideInk,
        ),
      );
      expect(written, isTrue);
      expect(File('${folder.path}/frame.png').existsSync(), isTrue);
      expect(told, [(1, 1)]);
    });

    testWidgets('⛔a run stopped before it writes nothing, and says so', (
      tester,
    ) async {
      final written = await tester.runAsync(
        () => writeFrameImage(
          session,
          frameUnderThePlayhead(session)!,
          spec,
          (
            directory: folder.path,
            name: 'frame.png',
            isCancelled: () => true,
            onProgress: null,
            onLeftOut: null,
          ),
          guideInk: guideInk,
        ),
      );
      expect(written, isFalse);
      expect(File('${folder.path}/frame.png').existsSync(), isFalse);
    });

    testWidgets('the tab\'s FX reaches the picture: off, a row its FX '
        'hide is drawn raw', (tester) async {
      drawOnCurrentFrame(session);
      // The dab lies outside the camera's frame, which an open eye dims.
      session.cameraViewMode.toggle();
      final layer = session.requireActiveCut.layers.firstWhere(
        (layer) => layer.kind == LayerKind.animation,
      );
      // Animated opacity 0 at frame 0: with its FX the row is not there.
      session.laneVerbs.updateLayerTransformTrack(
        layer.id,
        TransformTrack.empty().copyWith(
          opacity: PropertyTrack<double>().withKey(0, 0),
        ),
      );
      Future<int> dabAlpha(ExportLayerFx fx) async {
        final name = 'fx-${fx.jsonValue}.png';
        final alpha = await tester.runAsync(() async {
          await writeFrameImage(
            session,
            frameUnderThePlayhead(session)!,
            ImageExportSpec(
              format: const ExportFormatSelection(kind: ExportMediaKind.still),
              sizeMode: ExportSizeMode.canvas,
              layerFx: fx,
            ),
            (
              directory: folder.path,
              name: name,
              isCancelled: null,
              onProgress: null,
              onLeftOut: null,
            ),
            guideInk: guideInk,
          );
          final codec = await ui.instantiateImageCodec(
            File('${folder.path}/$name').readAsBytesSync(),
          );
          final image = (await codec.getNextFrame()).image;
          final data = await image.toByteData(
            format: ui.ImageByteFormat.rawRgba,
          );
          final at = (10 * image.width + 10) * 4 + 3;
          image.dispose();
          return data!.getUint8(at);
        });
        return alpha!;
      }

      expect(await dabAlpha(ExportLayerFx.on), 0);
      expect(await dabAlpha(ExportLayerFx.off), greaterThan(0));
    });

    // 🗣️a-solo-redraws-the-conte-panel-pictures-Q2 (유저 2026-12-02:
    // 「내보내기는 솔로를 안 본다 (전부)」).
    testWidgets('🚨during the solo the file draws the row the solo hides — '
        'the cut tool\'s 「표시」 cuts out of what is shown', (tester) async {
      drawOnCurrentFrame(session);
      // The dab lies outside the camera's frame, which an open eye dims.
      session.cameraViewMode.toggle();
      final drawn = session.activeLayerId!;
      Future<int> shownAlpha() async {
        final shown = await tester.runAsync(
          () => shownFramePicture(session, guideInk: guideInk),
        );
        return shown!.rgba[(10 * shown.width + 10) * 4 + 3];
      }

      expect(
        await shownAlpha(),
        greaterThan(0),
        reason: '⛔premise: 「표시」 cuts the dab while it shows',
      );

      session.layerStack.addLayer();
      expect(session.activeLayerId, isNot(drawn), reason: '⛔premise');
      session.visibilitySolo.toggleLayerVisibilitySolo();
      expect(
        session.requireActiveCut.layers
            .firstWhere((layer) => layer.id == drawn)
            .isVisible,
        isFalse,
        reason: '⛔premise: the solo shut the drawn row',
      );

      final fileAlpha = await tester.runAsync(() async {
        await writeFrameImage(
          session,
          frameUnderThePlayhead(session)!,
          spec,
          (
            directory: folder.path,
            name: 'solo.png',
            isCancelled: null,
            onProgress: null,
            onLeftOut: null,
          ),
          guideInk: guideInk,
        );
        final codec = await ui.instantiateImageCodec(
          File('${folder.path}/solo.png').readAsBytesSync(),
        );
        final image = (await codec.getNextFrame()).image;
        final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
        final at = (10 * image.width + 10) * 4 + 3;
        image.dispose();
        return data!.getUint8(at);
      });
      expect(fileAlpha, greaterThan(0), reason: 'the file is the saved eyes');
      expect(
        await shownAlpha(),
        0,
        reason: '「표시」 is the screen: the solo shut the row',
      );
    });
  });

  test('a picture action is named over the door it stands behind — '
      '「다른 이름으로 저장: PNG」', () {
    expect(
      saveAsImageActionLabel(ExportStillFormat.png, AppLanguage.ko),
      '다른 이름으로 저장: PNG',
    );
    expect(
      saveAsImageActionLabel(ExportStillFormat.jpg, AppLanguage.en),
      'Save as: JPG',
    );
  });
}
