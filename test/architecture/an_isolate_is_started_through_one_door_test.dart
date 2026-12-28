import 'package:flutter_test/flutter_test.dart';

import '../helpers/dart_sources.dart';
import '../helpers/source_ledger.dart';

/// 🚨**THE APP'S ISOLATES ARE STARTED THROUGH ONE DOOR** —
/// `lib/src/core/on_a_worker.dart`, which counts them.
///
/// Card opening-a-clip-stalls-the-ui-at-its-two-ends (저장 2026-12-29): the
/// Dart VM seats eight of an app's isolates at once and the screen's is one
/// (`workerSeats`), so one started past the count is one the screen may
/// stand for. Sixteen places started their own.
void main() {
  const door = 'lib/src/core/on_a_worker.dart';

  /// The ones that stand by, sitting only while they have something to do:
  /// the count leaves them a seat.
  const ledger = <String, String>{
    'lib/src/services/media/video_decode_worker.dart':
        'the movie decoder\'s own thread: it is asked a picture at a time '
        'and waits between them',
    'lib/src/ui/export/video_export_service.dart':
        'a GIF\'s writer: it is handed a picture at a time and waits between '
        'them',
    'lib/src/services/pdf/pdf_scan_density.dart':
        'pdfrx\'s own worker, the one thread PDFium is called from: the app '
        'starts none here, it asks that one',
    'packages/gpu_engine/lib/gpu_engine.dart':
        'the engine\'s device opens in it, once a launch and once a device '
        'lost — in a package the app\'s door is not in',
  };

  final starts = RegExp(r'\bIsolate\s*\.\s*(run|spawn)\b|\bcompute\s*\(');

  test('the scan sees what it forbids', () {
    expect(starts.hasMatch('await Isolate.run(() => 1)'), isTrue);
    expect(starts.hasMatch('Isolate.spawn(_work, port)'), isTrue);
    expect(starts.hasMatch('final made = Isolate\n    .run(job);'), isTrue);
    expect(starts.hasMatch('compute(_work, asked)'), isTrue);
    expect(starts.hasMatch('onAnIsolateOfItsOwn(job)'), isFalse);
    expect(starts.hasMatch('onAWorker(job)'), isFalse);
  });

  test('no isolate is started outside the door and the ledger', () {
    expectSetMatchesLedger(
      [
        for (final file in [
          ...dartFilesUnder('lib'),
          ...dartFilesUnder('packages/gpu_engine/lib'),
        ])
          if (file.path.replaceAll(r'\', '/') case final path
              when path != door &&
                  starts.hasMatch(codeOfLines(file.readAsStringSync())))
            path,
      ],
      ledger.keys,
      unledgered: 'start it through `onAWorker` — or `onAnIsolateOfItsOwn`, '
          'where a test is to have an isolate too',
      paidOff: 'these start none any more — take them off the ledger',
    );
    expectEveryEntrySaysWhy(ledger);
  });
}
