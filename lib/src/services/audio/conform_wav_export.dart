import 'dart:io';
import 'dart:typed_data';

import '../../native/app_file.dart';
import '../media/media_byte_source.dart';
import 'conform_pcm_codec.dart';
import 'conform_pcm_stream.dart' show onAWorkerReading;
import 'wav16_header.dart';

/// Uncompressed bytes moved per copy. Big enough that the syscalls are not
/// the cost, small enough that an hour of dialogue never lands in memory.
const int _copyBytes = 512 * 1024;

/// Writes the conform [conformNow] answers to [destinationPath] as a plain
/// 16-bit WAV — the file any audio tool opens.
///
/// 🚨★★★**THIS IS WHAT COMPRESSION TOOK AWAY, HANDED BACK ON DEMAND.** A
/// conform used to BE a WAV, so「open it in anything」was a property of the
/// conform itself. 유저 2026-08-30 gave that up knowingly and named the
/// replacement in the same breath: 「다른 앱으로 들을 필요성을 못느끼겟고
/// 그럴거면 **압축해제시켜서 내보내기 기능 만들면 되는거아닌가?**」.
///
/// ⚡**No sample is converted.** A conform's payload is already interleaved
/// int16 at the project rate — exactly what a 16-bit WAV holds — so this is
/// a header swap and a copy. Going through float32 and back would be slower
/// and would round twice for nothing.
///
/// 🚨**And it STREAMS.** An hour of stereo dialogue at 48kHz is 691MB of
/// PCM; building the WAV in memory would have re-created, in a brand new
/// place, the exact allocation the carry and staging rounds spent
/// themselves removing. One 512KB buffer crosses, however long the take.
///
/// ⛔The header comes from [wav16HeaderBytes] rather than being written
/// here. That function exists because「the app writes a WAV」has to be one
/// place, and an exporter that could disagree with it is how two spellings
/// of a format begin.
///
/// Answers false when there is no conform this build can read whole — the
/// caller says so on screen rather than leaving a broken file.
///
/// 🚨[conformNow] IS ASKED HERE, AND AGAIN ONCE THE COPY IS MADE: a save
/// moves a conform the project carries, while a person looks for a place as
/// while the copy runs, and one read where it lay is of whatever lies there
/// now. Moved meanwhile, it is copied anew. (Card a-carried-sounds-conform-
/// is-read-where-it-lay-before-a-save-packed-the-file, 2026-12-27.)
///
/// ⚠️It takes the SOURCE, not a path: a conform's bytes live in the run's
/// scratch until a save absorbs them and inside the `.anicel` afterwards,
/// and「export the sound I can hear」must work in both. Resolving which of
/// the two spellings a scratch file wears is the finder's job (the store
/// already did it) — doing it again here is how two readers of one format
/// come to disagree.
///
/// On a worker, all of it (card sound-export-trim-and-sheets-use-the-disk-
/// on-the-screens-thread, 2026-12-27). ↩️It was a future that never waited:
/// the sound was read and written whole on the thread the app is drawn on.
Future<bool> writeConformAsWav({
  required Future<MediaByteSource?> Function() conformNow,
  required String destinationPath,
}) async {
  var conform = await conformNow();
  while (conform != null) {
    final written = await _writeOnAWorker(conform, destinationPath);
    final now = await conformNow();
    if (now == conform) {
      return written;
    }
    conform = now;
  }
  return false;
}

/// The worker's job, in a function of its own: the closure's whole context
/// crosses with it, and the asker's holds the session.
Future<bool> _writeOnAWorker(MediaByteSource conform, String destinationPath) =>
    onAWorkerReading([conform], () => _write(conform, destinationPath));

bool _write(MediaByteSource source, String destinationPath) {
  final head = Uint8List(ConformHeader.length);
  final ConformHeader header;
  try {
    if (source.readIntoSync(head, 0, head.length) < head.length) {
      return false;
    }
    header = ConformHeader.parse(head);
  } on Object {
    return false;
  }
  final out = AppFile.openSync(destinationPath, mode: FileMode.write);
  // ⚠️ONE reader for the whole copy: a framed conform's reader keeps the
  // block it decoded, and a fresh read per chunk would open the entry and
  // decode the block a chunk straddles once for each side of it.
  final reader = source.openWindowReader();
  try {
    out.writeFromSync(
      wav16HeaderBytes(
        dataBytes: header.dataBytes,
        sampleRate: header.sampleRate,
        channels: header.channels,
      ),
    );
    final buffer = Uint8List(_copyBytes);
    var at = 0;
    while (at < header.dataBytes) {
      final want = header.dataBytes - at < _copyBytes
          ? header.dataBytes - at
          : _copyBytes;
      final got = reader.readIntoSync(buffer, ConformHeader.length + at, want);
      if (got <= 0) {
        // The conform is shorter than its own header claims. What is
        // written so far is honest audio; the caller is told it failed so
        // nothing presents a truncated file as a finished export.
        return false;
      }
      out.writeFromSync(buffer, 0, got);
      at += got;
    }
  } finally {
    reader.close();
    out.closeSync();
  }
  return true;
}
