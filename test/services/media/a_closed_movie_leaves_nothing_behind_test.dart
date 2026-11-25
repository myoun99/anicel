import 'dart:ffi';
import 'dart:io';
import 'dart:math';

import 'package:ffi/ffi.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/native/qa_video_decoder.dart';

import '../../helpers/mpeg4_visual_movie.dart';
import '../../helpers/os_video_codec.dart';
import '../../helpers/project_scratch_folder.dart';

/// 🚨★★★**A MOVIE OPENED AND CLOSED LEAVES NOTHING BEHIND.**
///
/// 관제 2026-10-23 (movie-23976-mpeg4-part2-asks-no-speed, then
/// a-closed-movie-leaves-nothing-behind): the two releases the Windows open
/// gained that day — of the stored type the rate is read off
/// (`qa_win_ask_for_the_stored_rate`) and of the samples the end is read off
/// (`qa_win_video_end_100ns`) — each survived its mutant, because nothing
/// asked what an open leaves behind. Without them every open of this movie
/// kept about 1.4KB and about 280KB; with them two hundred more opens kept
/// at most 6KB (measured that day, Windows 11 26200). The open's older
/// releases are counted the same way — the reader's, its attributes', the
/// current type's and the requested type's, the smallest at some 270B an
/// open.
///
/// ⚠️THE HEAPS — NOT THE HANDLES, NOT THE FOOTPRINT. Neither release holds a
/// handle or the file, so both counted the same with and without, and the
/// private working set the memory panel reads moves by whole pages: it
/// wandered half a megabyte over a thousand opens that leaked nothing. What
/// the heaps have handed out and not taken back does not move.
/// ⚠️THE FLOOR OF EACH TWENTY-FIVE OPENS, AND THE MIDDLE OF ITS RISES: Media
/// Foundation takes a block of some 300KB and gives it back every twenty
/// opens or so, so a reading falls either side of it — the lowest of
/// twenty-five opens is the one it gave back. What an open keeps raises
/// every floor after it; what another thread of the process keeps raises
/// one, at the time it is kept — so the rise counted is the middle one of
/// fifteen, not the rise of the whole run.
/// ↩️Till 2026-11-25 the count was the smaller of the rises of the lowest
/// and the highest over two runs of two hundred, and a thread's keeping
/// landed in it whole: 관제 11-25 (flaky-tests) — red at 16KB alone on the
/// main PC once in eight and on the Surface 10-30 · 11-08, the same input
/// green again, and a file before it moved the heaps 17 to 39KB
/// (bundled-files-run-the-gpu-device-out). 🔬Measured that day, twelve runs
/// of 1,230 opens: an open that leaks nothing read at most 4.7KB in two
/// hundred the new way, and a keeping of 190B an open (what the requested
/// type unreleased keeps) at least 32KB — with four more blocks of 6 to
/// 14KB kept by another isolate at random times or without; the old count
/// read 17 to 26KB of that keeping without them and -4 to 19KB with them.
///
/// ⛔WINDOWS ONLY (저장 2026-10-23): the releases this counts are that
/// backend's, and the heaps are read with its `HeapSummary`. The Apple
/// backend frees its own and nothing counts them yet — its reader would be
/// `malloc_zone_statistics`, and a bound set where it never ran is a guess.
void main() {
  final skip = Platform.isWindows
      ? false
      : 'the heaps are read with HeapSummary — Windows only';

  tearDown(QaVideoDecoder.instance.close);

  test('🚨four hundred more opens of the same movie leave the heaps where '
      'the first left them', () {
    final decoder = osVideoDecoderOrSkip();
    if (decoder == null) {
      return;
    }
    final directory = Directory.systemTemp.createTempSync('qa_closed_movie');
    deleteAfterSessionEnds(directory);
    final path = '${directory.path}${Platform.pathSeparator}movie.mov';
    // Two seconds of pictures: every sample is one the end is read off.
    File(path).writeAsBytesSync(mpeg4VisualMovie(frames: 48));
    final heaps = _Heaps();
    addTearDown(heaps.free);

    int floorOver(int opens) {
      int? lowest;
      for (var open = 0; open < opens; open += 1) {
        final document = decoder.openDocument(path);
        if (document == null) {
          fail('open $open: ${decoder.lastError}');
        }
        decoder.closeDocument(document);
        final live = heaps.liveBytes();
        lowest = min(lowest ?? live, live);
      }
      return lowest!;
    }

    // The first opens fill Media Foundation's own pools.
    floorOver(30);
    final floors = [for (var run = 0; run < 16; run += 1) floorOver(25)];
    final rises = [
      for (var run = 1; run < floors.length; run += 1)
        floors[run] - floors[run - 1],
    ]..sort();
    final kept = rises[rises.length ~/ 2] * 200 ~/ 25;
    expect(
      kept,
      lessThan(16 * 1024),
      reason: 'two hundred opens kept ${kept ~/ 1024}KB — measured in two '
          'hundred, the requested type unreleased keeps some 40 to 55KB, '
          'the stored type some 100 to 280KB, the end\'s samples some 55MB, '
          'and an open that leaks nothing at most 5KB',
    );
  }, skip: skip);
}

/// Every heap of this process, asked what it has handed out and not taken
/// back. What it asks with is taken once, so the asking adds nothing.
final class _Heaps {
  static const _most = 256;

  final _handles = calloc<IntPtr>(_most);
  final _summary = calloc<_HeapSummary>();

  int liveBytes() {
    final count = min(_processHeaps(_most, _handles), _most);
    var bytes = 0;
    for (var at = 0; at < count; at += 1) {
      _summary.ref.cb = sizeOf<_HeapSummary>();
      if (_heapSummary(_handles[at], 0, _summary) != 0) {
        bytes += _summary.ref.allocated;
      }
    }
    return bytes;
  }

  void free() {
    calloc.free(_handles);
    calloc.free(_summary);
  }
}

/// `HEAP_SUMMARY` (heapapi.h).
final class _HeapSummary extends Struct {
  @Uint32()
  external int cb;
  @UintPtr()
  external int allocated;
  @UintPtr()
  external int committed;
  @UintPtr()
  external int reserved;
  @UintPtr()
  external int maxReserve;
}

final _kernel32 = DynamicLibrary.open('kernel32.dll');

final _processHeaps = _kernel32.lookupFunction<
  Uint32 Function(Uint32, Pointer<IntPtr>),
  int Function(int, Pointer<IntPtr>)
>('GetProcessHeaps');

final _heapSummary = _kernel32.lookupFunction<
  Int32 Function(IntPtr, Uint32, Pointer<_HeapSummary>),
  int Function(int, int, Pointer<_HeapSummary>)
>('HeapSummary');
