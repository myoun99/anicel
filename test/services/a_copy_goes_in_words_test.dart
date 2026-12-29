import 'dart:convert';
import 'dart:io' show zlib;

import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/services/clipboard/copy_in_words.dart';
import 'package:anicel/src/services/clipboard/effects_in_words.dart';
import 'package:anicel/src/services/persistence/settings_file.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/an_effect_held.dart';

/// 🗣️the-fx-system-grows-with-its-users-Q5 (유저 2026-12-29): a copy goes as
/// text too — through messages and mails, which break its lines and set
/// their own words round it — and is read back whole, or not at all.
void main() {
  final effects = [
    effectHeld(EffectKind.blur, const {'blurriness': 12.5}),
    effectHeld(EffectKind.mosaic),
  ];
  final text = effectsInWords('빛 [둘]', effects);
  final packed = text.substring(text.lastIndexOf(':') + 1, text.length - 1);

  List<LayerEffect>? readFrom(String text) => switch (readCopyInWords(text)) {
    final copy? => effectsHeldBy(copy),
    null => null,
  };

  test('it says what it is and holds all of it, in letters no messenger '
      'turns into others', () {
    expect(text, startsWith('빛 [둘] [anicel '));
    expect(text, endsWith(']'));
    expect(text, isNot(contains('\n')));
    expect(packed, matches(RegExp(r'^[A-Za-z0-9+/]+=*$')));
    expect(readFrom(text), effects);
  });

  test('with words round it and its lines broken it is read still — the '
      'first of two', () {
    final broken = [
      for (var at = 0; at < text.length; at += 60)
        text.substring(at, (at + 60).clamp(0, text.length)),
    ].join('\r\n  ');
    expect(readFrom('이거 써 봐!\n$broken\n— 보냄'), effects);
    final other = effectsInWords('다른 것', [effects.last]);
    expect(readFrom('$text\n$other'), effects);
  });

  test('🚨one that is not whole holds nothing', () {
    final at = text.indexOf(packed);
    for (final (name, broken) in [
      ('its end left out', text.substring(0, text.length - 9)),
      ('a letter lost', text.replaceRange(at + 20, at + 21, '')),
      ('four lost', text.replaceRange(at + 20, at + 24, '')),
      ('letters changed', text.replaceRange(at + 20, at + 24, 'AAAA')),
      ('more than there is', text.replaceFirst('[anicel ', '[anicel 1')),
      (
        'less than there is',
        text.replaceFirst(RegExp(r'\[anicel \d+'), '[anicel 40'),
      ),
      ('of no size a copy has', '[anicel 999999999:$packed]'),
      ('none', '[anicel 12:]'),
      ('another text', 'nothing here'),
      ('no text', ''),
    ]) {
      expect(readCopyInWords(broken), isNull, reason: name);
    }
  });

  test('one larger than any copy is not read, whatever it holds', () {
    final file = encodeSettingsFile(readCopyInWords(text)!.documents);
    String told(int length) {
      final bytes = utf8.encode(file.padRight(length));
      return '[anicel $length:${base64Encode(zlib.encode(bytes))}]';
    }

    expect(readFrom(told(1 << 20)), effects);
    expect(readCopyInWords(told((1 << 24) + 1)), isNull);
  });

  test('a preset file\'s own text is one too, and one of other settings '
      'holds no effect', () {
    final file = encodeSettingsFile(readCopyInWords(text)!.documents);
    expect(readFrom(file), effects);
    expect(readFrom(encodeSettingsFile(const {'other.json': {}})), isEmpty);
  });
}
