import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/core/on_a_worker.dart';
import 'package:anicel/src/models/media_asset.dart';
import 'package:anicel/src/native/app_file.dart';
import 'package:anicel/src/services/audio/wav16_header.dart';
import 'package:anicel/src/services/pdf/pdf_render_service.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/encoded_movie.dart';
import '../../helpers/fake_pdf_document.dart';
import '../../helpers/temp_dir.dart';

/// 🚨The ROAD THE APP TAKES. `flutter_test_config.dart` cuts every piece
/// inline ([debugWorkersRunHere]) because a widget test's clock
/// cannot await a worker — so without this file nothing would ever run the
/// cut in the isolate production uses, and a closure that reached for
/// something that cannot cross (the session, a callback holding it) would
/// only fail on a device. That exact failure shipped once already, in the
/// save's worker (2026-09-23).
void main() {
  late Directory tempDir;

  /// Every file this isolate waited for the disk to open or to read: none —
  /// nor to write the piece, which a disk takes its time over (card
  /// sound-export-trim-and-sheets-use-the-disk-on-the-screens-thread).
  late List<String> waits;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('anicel-piece-worker');
    debugWorkersRunHere = false;
    waits = [];
    AppFile.debugWaitsHere = waits.add;
  });

  tearDown(() {
    debugWorkersRunHere = true;
    AppFile.debugWaitsHere = null;
    PdfRenderService.debugResetForTests();
    deleteTempQuietly(tempDir);
  });

  EditorSessionManager session() {
    final s = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(s.dispose);
    return s;
  }

  String inTemp(String name) => '${tempDir.path}${Platform.pathSeparator}$name';

  test('a moving picture is encoded in a worker', () async {
    // Two frames, one pixel each: black, white.
    List<int> frame(int lzw) => [
      0x21, 0xF9, 0x04, 0x00, 0x0A, 0x00, 0x00, 0x00,
      0x2C, 0x00, 0x00, 0x00, 0x00, 0x01, 0x00, 0x01, 0x00, 0x00,
      0x02, 0x02, lzw, 0x01, 0x00,
    ];
    final gif = inTemp('two.gif');
    File(gif).writeAsBytesSync([
      ...'GIF89a'.codeUnits,
      0x01, 0x00, 0x01, 0x00, 0x80, 0x00, 0x00,
      0x00, 0x00, 0x00, 0xFF, 0xFF, 0xFF,
      ...frame(0x44), ...frame(0x4C),
      0x3B,
    ]);

    final cut = await session().trimmedPieces.cut(
      gif,
      MediaAssetKind.image,
      inFrame: 1,
    );

    expect(cut?.frames, 1);
    expect(File(cut!.path).existsSync(), isTrue);
    expect(waits, isEmpty);
  });

  test('the pages of a PDF are written by a worker', () async {
    final pdf = inTemp('conte.pdf');
    File(pdf).writeAsBytesSync([1]);
    PdfRenderService.debugOpenerOverride = (_) async =>
        FakePdfDocument(pageSizes: List.filled(5, const ui.Size(1, 1)));
    PdfRenderService.debugPageSpanOverride = (_, first, count) async =>
        Uint8List.fromList([first, count]);

    final cut = await session().trimmedPieces.cut(
      pdf,
      MediaAssetKind.pdf,
      inFrame: 1,
      outFrame: 3,
    );

    expect(cut?.frames, 3);
    expect(File(cut!.path).readAsBytesSync(), [1, 3]);
    expect(waits, isEmpty);
  });

  group('with the engine', () {
    test('a sound is cut in a worker that finds the engine', () async {
      final samples = Int16List(48000 * 2);
      final data = samples.buffer.asUint8List();
      final wav = inTemp('line.wav');
      File(wav).writeAsBytesSync([
        ...wav16HeaderBytes(dataBytes: data.length, sampleRate: 48000, channels: 2),
        ...data,
      ]);

      final pieces = session().trimmedPieces;
      final cut = await pieces.cut(
        wav,
        MediaAssetKind.audio,
        inFrame: 2,
        outFrame: 9,
      );

      expect(cut?.frames, 8);
      // A test's session conforms the sound here, the first time its length
      // is asked: the cut after it asks nothing more of it.
      waits.clear();
      await pieces.cut(wav, MediaAssetKind.audio, inFrame: 2, outFrame: 5);
      expect(waits, isEmpty);
    });

    test('a movie is cut in a worker that finds the engine', () async {
      final movie = inTemp('take.mp4');
      if (!await writeEncodedMovie(movie, frames: 6)) {
        return;
      }

      final heard = <double>[];
      final cut = await session().trimmedPieces.cut(
        movie,
        MediaAssetKind.video,
        inFrame: 1,
        outFrame: 3,
        onProgress: heard.add,
      );

      expect(cut?.frames, 3);
      // 🗣️F-494: the encode is the wait — a minute for two minutes of a
      // big movie — and the window hears it frame by frame from the worker.
      expect(heard, [closeTo(1 / 3, 1e-9), closeTo(2 / 3, 1e-9), 1]);
      expect(waits, isEmpty);
    });
  });
}
