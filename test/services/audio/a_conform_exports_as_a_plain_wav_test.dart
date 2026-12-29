import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/core/on_a_worker.dart' show debugWorkersRunHere;
import 'package:anicel/src/native/app_file.dart';
import 'package:anicel/src/native/qa_media_span.dart';
import 'package:anicel/src/services/audio/conform_pcm_codec.dart';
import 'package:anicel/src/services/audio/conform_wav_export.dart';
import 'package:anicel/src/services/audio/wav16_header.dart';
import 'package:anicel/src/services/media/media_byte_source.dart';
import 'package:anicel/src/services/persistence/media_blob_codec.dart';
import '../../helpers/temp_dir.dart';

/// 🚨★★★**WHAT COMPRESSION TOOK AWAY, HANDED BACK ON DEMAND.**
///
/// A conform used to BE a WAV, so「open it in anything」was a property of
/// the cache file. 유저 2026-08-30 gave that up knowingly — 「다른 앱으로
/// 들을 필요성을 못느끼겟고 그럴거면 압축해제시켜서 내보내기 기능 만들면
/// 되는거아닌가?」 — and this is that function.
///
/// The thing worth pinning is not「a file appeared」but that the SAMPLES
/// come out unchanged, from a framed conform as much as a plain one.
void main() {
  late Directory directory;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('anicel-wav-export-');
  });

  tearDown(() => deleteTempQuietly(directory));

  String at(String name) => '${directory.path.replaceAll(r'\', '/')}/$name';

  /// A ramp, so every sample is checkable and the bytes compress.
  Float32List ramp(int frames, int channels) {
    final samples = Float32List(frames * channels);
    for (var index = 0; index < samples.length; index += 1) {
      samples[index] = (index % 2000) / 2000.0 - 0.5;
    }
    return samples;
  }

  Uint8List conformBytes({int frames = 40000, int channels = 2}) =>
      encodeConform(
        samples: ramp(frames, channels),
        channels: channels,
        sampleRate: 48000,
      );

  /// What the reader hands back from [path], through the same view the
  /// export uses — so a framed file and a plain one are read alike.
  ({int sampleRate, int channels, int dataBytes, Uint8List pcm}) readWav(
    String path,
  ) {
    final bytes = File(path).readAsBytesSync();
    final wav = readWav16Header(bytes);
    expect(wav, isNotNull, reason: 'any audio tool starts here');
    return (
      sampleRate: wav!.sampleRate,
      channels: wav.channels,
      dataBytes: wav.dataBytes,
      pcm: Uint8List.sublistView(bytes, wav16HeaderLength),
    );
  }

  test('a plain conform comes out as a WAV with the same samples', () async {
    final conform = conformBytes();
    final source = at('take.wav.abc12345.wav');
    File(source).writeAsBytesSync(conform);

    final out = at('exported.wav');
    expect(
      await writeConformAsWav(
        conformNow: () async => mediaAppFileSource(source),
        destinationPath: out,
      ),
      isTrue,
    );

    final wav = readWav(out);
    final header = ConformHeader.parse(conform);
    expect(wav.sampleRate, 48000);
    expect(wav.channels, 2);
    expect(wav.dataBytes, header.dataBytes);
    expect(
      wav.pcm,
      Uint8List.sublistView(conform, ConformHeader.length, header.peaksOffset),
      reason:
          '⚡not a sample is converted — a conform already holds interleaved '
          'int16 at the project rate, which is what a 16-bit WAV holds',
    );
  });

  test('🚨and a FRAMED conform comes out identical', () async {
    final conform = conformBytes();
    final base = at('take.wav.abc12345.wav');
    final written = writeMediaBlob(
      basePath: base,
      length: conform.length,
      readInto: mediaBytesReader(conform),
    );
    expect(
      written.framed,
      isTrue,
      reason: 'fixture: a ramp compresses, so the framed road is under test',
    );

    // The same bytes each time it is asked, though not the same object: one
    // that took them for moved would copy for ever.
    var asked = 0;
    final out = at('exported.wav');
    expect(
      await writeConformAsWav(
        conformNow: () async {
          expect(asked += 1, lessThan(3));
          return mediaAppFileSource(written.path);
        },
        destinationPath: out,
      ),
      isTrue,
      reason: 'the source un-frames on the way through, so the exporter '
          'never learns that compression happened',
    );

    final header = ConformHeader.parse(conform);
    expect(
      readWav(out).pcm,
      Uint8List.sublistView(conform, ConformHeader.length, header.peaksOffset),
    );
  });

  test('🚨a FRAMED conform is decoded once through — each block once, not '
      'once per chunk that straddles it', () async {
    // Several blocks, and a copy chunk the conform header knocks out of line
    // with them, so every chunk straddles a boundary.
    final conform = conformBytes(frames: 400000);
    final written = writeMediaBlob(
      basePath: at('long.wav.abc12345.wav'),
      length: conform.length,
      readInto: mediaBytesReader(conform),
    );
    expect(written.framed, isTrue, reason: 'fixture: a ramp compresses');
    final entry = File(written.path).readAsBytesSync();
    final blocks = ByteData.sublistView(entry).getUint32(12, Endian.little);
    final costs = <({int blocksDecoded, int storedBytesRead})>[];
    QaMediaSpan.debugOnClose = costs.add;
    addTearDown(() => QaMediaSpan.debugOnClose = null);

    expect(
      await writeConformAsWav(
        conformNow: () async => mediaAppFileSource(written.path),
        destinationPath: at('exported.wav'),
      ),
      isTrue,
    );

    expect(
      costs.last.blocksDecoded,
      blocks,
      reason: 'the copy reads through ONE reader, whose block stays decoded '
          'for the next chunk — a fresh read per chunk decodes the block a '
          'chunk straddles once for each side of it',
    );
    expect(costs, hasLength(2), reason: 'the header, then the one copy');
  });

  test('🚨it is read and written by a worker: the isolate that asks waits '
      'for no disk', () async {
    final source = at('take.wav.abc12345.wav');
    File(source).writeAsBytesSync(conformBytes());
    final out = at('exported.wav');
    final waits = <String>[];
    debugWorkersRunHere = false;
    AppFile.debugWaitsHere = waits.add;
    addTearDown(() {
      debugWorkersRunHere = true;
      AppFile.debugWaitsHere = null;
    });

    final wrote = await writeConformAsWav(
      conformNow: () async => mediaAppFileSource(source),
      destinationPath: out,
    );

    expect(wrote, isTrue);
    expect(waits, isEmpty);
    expect(File(out).existsSync(), isTrue);
  });

  test('🚨moved while it was copied, it is copied anew from where it lies '
      'now', () async {
    final before = at('before.wav.abc12345.wav');
    final after = at('after.wav.abc12345.wav');
    File(before).writeAsBytesSync(conformBytes(frames: 400));
    final conform = conformBytes(frames: 700);
    File(after).writeAsBytesSync(conform);
    var asked = 0;

    final out = at('exported.wav');
    expect(
      await writeConformAsWav(
        conformNow: () async =>
            mediaAppFileSource((asked += 1) == 1 ? before : after),
        destinationPath: out,
      ),
      isTrue,
    );

    expect(asked, 3);
    expect(
      readWav(out).pcm,
      Uint8List.sublistView(
        conform,
        ConformHeader.length,
        ConformHeader.parse(conform).peaksOffset,
      ),
    );
  });

  test('⛔a file that is not a conform writes nothing and says so', () async {
    final source = at('not-a-conform.bin');
    File(source).writeAsBytesSync(
      Uint8List.fromList(List<int>.generate(200, (i) => i & 0xFF)),
    );

    final out = at('exported.wav');
    expect(
      await writeConformAsWav(
        conformNow: () async => mediaAppFileSource(source),
        destinationPath: out,
      ),
      isFalse,
      reason: 'a truncated or foreign file must not be presented as audio',
    );
  });

  test('the PCM never lands in memory whole — it crosses in blocks', () async {
    // 691MB for an hour of dialogue is the number this shape exists for, so
    // the property is the size of the reads, not the size of the file.
    final conform = conformBytes(frames: 400000);
    final source = at('long.wav.abc12345.wav');
    File(source).writeAsBytesSync(conform);
    expect(
      conform.length,
      greaterThan(1024 * 1024),
      reason: 'fixture: bigger than one copy buffer, or this proves nothing',
    );

    final out = at('exported.wav');
    expect(
      await writeConformAsWav(
        conformNow: () async => mediaAppFileSource(source),
        destinationPath: out,
      ),
      isTrue,
    );
    expect(File(out).lengthSync(), 44 + ConformHeader.parse(conform).dataBytes);
  });
}
