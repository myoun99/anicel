// AN IMPORTED ROW WEARS THE LABEL IT WAS GIVEN (H96). 🗣️유저 2026-11-26:
// 「임포트창에 색라벨 만들어서 레이어로 생성될때 활성화해서 정해서
// 임포트할수있게 … 생 기본은 라벨없음 그대로」.
//
// The window says a file's label; every door that makes rows of pictures
// hands it to the one landing, which puts it on every row it makes — and on
// none where the frames go onto a row that is already there.
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/import/import_destination.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_mark.dart';
import 'package:anicel/src/models/layer_process.dart';
import 'package:anicel/src/services/import/import_layer_spot.dart';
import 'package:anicel/src/services/media/video_decode_worker.dart';
import 'package:anicel/src/services/pdf/pdf_render_service.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/import/import_file_settings.dart';

import '../../helpers/fake_pdf_document.dart';
import '../../helpers/fake_video_backend.dart';
import '../../helpers/placed_sound_conform.dart';
import '../../helpers/psd_fixture.dart';
import '../../helpers/solid_png_fixture.dart';
import '../../helpers/stand_in_movie.dart';
import '../../helpers/temp_dir.dart';

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('anicel-h96-door');
  });

  tearDown(() {
    PdfRenderService.debugResetForTests();
    debugVideoDecodeBackend = null;
    deleteTempQuietly(tempDir);
  });

  const given = LayerMark(
    process: LayerProcess.key,
    revise: LayerRevise.animationDirector,
  );

  EditorSessionManager session() {
    final s = EditorSessionManager(
      initialProject: createDefaultProject(),
      audioConformStore: soundConformStore(),
    );
    addTearDown(s.dispose);
    s.playbackRig.prerenderScheduler.beginInputHold();
    return s;
  }

  /// The rows the import made, by id: the default cut has rows of its own.
  Future<List<Layer>> madeBy(
    WidgetTester tester,
    EditorSessionManager s,
    Future<Object?> Function() import,
  ) async {
    final before = {for (final layer in s.requireActiveCut.layers) layer.id};
    final answer = await tester.runAsync(import);
    expect(answer, isNot(anyOf(isNull, isFalse)), reason: 'it imported');
    await tester.pump();
    return [
      for (final layer in s.requireActiveCut.layers)
        if (!before.contains(layer.id)) layer,
    ];
  }

  String file(String name) => '${tempDir.path}${Platform.pathSeparator}$name';

  testWidgets('a picture comes in wearing the label it was given — into '
      'the open cut and into a cut of its own alike', (tester) async {
    final s = session();
    final picture = (await tester.runAsync(
      () => writeSolidPng(tempDir, 'A1s.png'),
    ))!;

    final intoTheCut = await madeBy(
      tester,
      s,
      () => s.importDoors.importImageFile(
        path: picture,
        destination: ImportDestination.activeCutLayer,
        copyIntoProject: false,
        mark: given,
      ),
    );
    expect([for (final layer in intoTheCut) layer.mark], [given]);

    final ofItsOwn = await madeBy(
      tester,
      s,
      () => s.importDoors.importImageFile(
        path: picture,
        destination: ImportDestination.newCut,
        copyIntoProject: false,
        mark: given,
      ),
    );
    expect(
      [
        for (final layer in ofItsOwn)
          if (layer.frames.any((frame) => frame.name == '1'))
            (layer.name, layer.mark),
      ],
      [('A', given)],
      reason: 'the new cut\'s row of the file',
    );
  });

  testWidgets('a picture given no label comes in with none, as an import '
      'always did', (tester) async {
    final s = session();
    final picture = (await tester.runAsync(
      () => writeSolidPng(tempDir, 'A1s.png'),
    ))!;

    final made = await madeBy(
      tester,
      s,
      () => s.importDoors.importImageFile(
        path: picture,
        destination: ImportDestination.activeCutLayer,
        copyIntoProject: false,
      ),
    );
    expect([for (final layer in made) layer.mark], [LayerMark.none]);
  });

  testWidgets('a numbered run\'s one row wears its file\'s label', (
    tester,
  ) async {
    final s = session();
    final pictures = (await tester.runAsync(
      () async => [
        await writeSolidPng(tempDir, 'A1s.png', rgba: 0x112233FF),
        await writeSolidPng(tempDir, 'A2s.png', rgba: 0x445566FF),
      ],
    ))!;

    final made = await madeBy(
      tester,
      s,
      () => s.importDoors.importPictureRun(
        files: [
          (path: pictures[0], label: '1'),
          (path: pictures[1], label: '2'),
        ],
        name: 'As',
        settings: const ImportFileSettings(mark: given),
      ),
    );
    expect([for (final layer in made) layer.mark], [given]);
  });

  testWidgets('a PDF\'s row wears the label it was given', (tester) async {
    PdfRenderService.debugOpenerOverride = (_) async =>
        FakePdfDocument(pageSizes: const [ui.Size(100, 50)]);
    final s = session();
    final path = file('conte.pdf');
    await tester.runAsync(
      () => File(path).writeAsBytes(const [0x25, 0x50, 0x44, 0x46]),
    );

    final made = await madeBy(
      tester,
      s,
      () => s.importDoors.importPdfFile(
        path: path,
        destination: ImportDestination.activeCutLayer,
        copyIntoProject: false,
        mark: given,
      ),
    );
    expect([for (final layer in made) layer.mark], [given]);
  });

  testWidgets('every row an expanded PSD makes wears its file\'s label', (
    tester,
  ) async {
    final s = session();
    final path = file('stack.psd');
    await tester.runAsync(
      () => File(path).writeAsBytes(
        buildPsd(
          width: 8,
          height: 8,
          layers: [
            for (final name in ['under', 'over'])
              PsdTestLayer(
                name: name,
                left: 0,
                top: 0,
                right: 8,
                bottom: 8,
                planes: psdSolidPlanes(8, 8, [10, 20, 30]),
              ),
          ],
          compositePlanes: [Uint8List(64), Uint8List(64), Uint8List(64)],
        ),
      ),
    );

    final made = await madeBy(
      tester,
      s,
      () => s.importDoors.importPsdExpanded(
        path: path,
        destination: ImportDestination.activeCutLayer,
        mark: given,
      ),
    );
    expect(made, isNotEmpty);
    expect({for (final layer in made) layer.mark}, {given});
  });

  testWidgets('a movie\'s row wears the label its row answered', (
    tester,
  ) async {
    debugVideoDecodeBackend = FakeVideoBackend(
      frameCount: 24,
      fpsNumerator: 24,
    );
    final s = session();
    final path = file('take3.mov');
    await tester.runAsync(() => File(path).writeAsBytes(standInMovieBytes));

    final made = await madeBy(
      tester,
      s,
      () => s.importDoors.importVideoFile(
        path: path,
        settings: const ImportFileSettings(
          mode: ImportFileMode.reference,
          movieParts: MovieParts.picture,
          mark: given,
        ),
      ),
    );
    expect([for (final layer in made) layer.mark], [given]);
  });

  testWidgets('frames dropped on a row keep that row\'s own label — the '
      'drop makes no row to wear one', (tester) async {
    final s = session();
    final row = s.requireActiveCut.layers.firstWhere(
      (layer) => s.acceptsPlacedFrames(layer.id),
    );
    final own = row.mark;
    final picture = (await tester.runAsync(
      () => writeSolidPng(tempDir, 'A1s.png'),
    ))!;

    await tester.runAsync(
      () => s.importDoors.importImageFile(
        path: picture,
        destination: ImportDestination.activeCutLayer,
        copyIntoProject: false,
        mark: given,
        spot: RowFramesSpot(layerId: row.id, frameIndex: 0),
      ),
    );
    await tester.pump();

    expect(s.layerById(row.id)!.mark, own);
    expect(own, isNot(given), reason: '⛔fixture: the two tell apart');
  });
}
