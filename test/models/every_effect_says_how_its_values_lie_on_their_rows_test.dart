import 'package:anicel/src/models/effect_layouts.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:flutter_test/flutter_test.dart';

/// What each kind says of its rows is of values it has. That one that is
/// not read changes nothing is the engine's to answer
/// (`test/native/a_value_that_is_not_read_changes_no_pixel_test.dart`).
void main() {
  for (final kind in EffectKind.values) {
    final layout = effectLayoutOf(kind);
    if (layout.parts.isEmpty && layout.looks.isEmpty && layout.reads.isEmpty) {
      continue;
    }
    final specs = {for (final spec in kind.parameters) spec.id: spec};

    test('${kind.name} lays out the values it has', () {
      final held = [for (final part in layout.parts) ...part.holds];
      expect(specs.keys, containsAll(held));
      expect(held.toSet(), hasLength(held.length), reason: 'one part each');
      expect(
        {for (final part in layout.parts) part.id},
        hasLength(layout.parts.length),
      );
      expect(layout.parts.every((part) => part.holds.length > 1), isTrue);
      for (final MapEntry(key: id, value: look) in layout.looks.entries) {
        expect(look.suits(specs[id]!.unit), isTrue, reason: id);
      }
    });

    test('${kind.name} says what its values are read by', () {
      for (final MapEntry(key: id, value: (id: asked, :words))
          in layout.reads.entries) {
        expect(specs, contains(id));
        expect(asked, isNot(id));
        final spec = specs[asked]!;
        expect(spec.holds, isTrue, reason: asked);
        expect(words, isNotEmpty, reason: id);
        for (final word in words) {
          expect(spec.clamp(word.toDouble()), word, reason: '$asked $word');
        }
        // One that is read at every word is always read.
        expect(words.length, lessThan(spec.maximum + 1), reason: id);
      }
    });
  }
}
