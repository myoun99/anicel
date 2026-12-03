import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/services/audio/wav16_header.dart';

import '../../helpers/foreign_wav.dart';

/// Where another program's WAV keeps its 16-bit samples — what the media
/// writer reads to press a carried WAV as samples (keep-every-save-light,
/// 2026-12-03). A wrong answer costs bytes, never a sample; these pin the
/// answers so the cost stays where it was measured.
void main() {
  final samples = List<int>.filled(8, 7);

  test('the header this app writes says its samples begin at 44', () {
    final ours = wav16Bytes(Int16List(4), sampleRate: 44100, channels: 2);
    expect(
      wav16SamplesIn(ours),
      (channels: 2, sampleRate: 44100, samplesAt: 44),
    );
  });

  test('chunks before the samples are walked past, odd ones with their pad',
      () {
    final wav = foreignWav([
      ('LIST', List<int>.filled(27, 1)),
      ('fmt ', fmtChunk(channels: 2)),
      ('bext', List<int>.filled(10, 2)),
      ('data', samples),
    ]);
    // 12 · LIST 8+27+1 · fmt 8+16 · bext 8+10 · data's own 8.
    expect(
      wav16SamplesIn(wav),
      (channels: 2, sampleRate: 48000, samplesAt: 98),
    );
    expect(wav.sublist(98), samples);
  });

  test('an extensible WAV is read for its PCM sub-format', () {
    Uint8List extensible(int subFormat) => foreignWav([
      ('fmt ', fmtChunk(tag: 0xFFFE, channels: 1, subFormat: subFormat)),
      ('data', samples),
    ]);
    expect(
      wav16SamplesIn(extensible(1)),
      (channels: 1, sampleRate: 48000, samplesAt: 68),
    );
    expect(wav16SamplesIn(extensible(3)), isNull, reason: 'float samples');
  });

  test('samples that are not 16-bit PCM are not named', () {
    Uint8List of(Uint8List fmt) =>
        foreignWav([('fmt ', fmt), ('data', samples)]);
    expect(wav16SamplesIn(of(fmtChunk(channels: 2, bits: 24))), isNull);
    expect(wav16SamplesIn(of(fmtChunk(channels: 2, bits: 8))), isNull);
    final float = fmtChunk(tag: 3, channels: 2, bits: 32);
    expect(wav16SamplesIn(of(float)), isNull);
    final skewed = fmtChunk(channels: 2);
    ByteData.sublistView(skewed).setUint16(12, 6, Endian.little);
    expect(wav16SamplesIn(of(skewed)), isNull, reason: 'a frame of 6 bytes');
    expect(wav16SamplesIn(of(fmtChunk(channels: 0))), isNull);
  });

  test('no answer without a format before the samples, or samples in reach',
      () {
    final fmt = fmtChunk(channels: 2);
    expect(
      wav16SamplesIn(foreignWav([('data', samples), ('fmt ', fmt)])),
      isNull,
    );
    final whole = foreignWav([
      ('LIST', List<int>.filled(64, 1)),
      ('fmt ', fmt),
      ('data', samples),
    ]);
    // The format whole, the samples' chunk not yet in reach.
    expect(wav16SamplesIn(Uint8List.sublistView(whole, 0, 110)), isNull);
    // ⚠️The format itself cut short — by the end of a block, or a size no
    // file has: an answer, never a throw, which would fail the save.
    expect(wav16SamplesIn(Uint8List.sublistView(whole, 0, 100)), isNull);
    final notRiff = Uint8List.fromList(whole)
      ..setRange(0, 4, 'RIFX'.codeUnits);
    expect(wav16SamplesIn(notRiff), isNull);
    expect(wav16SamplesIn(Uint8List(3)), isNull);
    expect(wav16SamplesIn(Uint8List.sublistView(whole, 0, 10)), isNull);
  });
}
