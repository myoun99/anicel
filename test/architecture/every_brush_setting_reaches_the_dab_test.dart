import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/source_brackets.dart';

/// 🚨★★★**A SETTING THAT NEVER REACHES A DAB IS A CONTROL THAT DOES
/// NOTHING** — and the pixel tests cannot see the hop, because they all
/// build their dabs by hand.
///
/// Measured 2026-09-09, and it had been true for a while: the brush's
/// アンチエイリアス step and the dual mask's density were written by the
/// panel, stored on `BrushShape`, forwarded by every settings bag — and
/// then dropped. Neither live builder passed them. The pin that was
/// supposed to catch exactly this watched `BrushDab.fromInputSample`, an
/// offline factory NOTHING in the app called, so it stayed green while the
/// canvas ignored the setting.
///
/// ⇒ The rule is the INTERSECTION, not a list somebody remembers to
/// extend: every field `BrushShape` and `BrushDab` both declare must be
/// passed by name where a dab is built for the screen. What it is set to is
/// the builder's business (F-12 deliberately passes `opacity: 1`, and the
/// preview picks its own colour); that the parameter is there at all is
/// this test's.
void main() {
  /// Every value a model exposes by name — stored (`final … name;`) AND
  /// derived (`… get name`).
  ///
  /// ⚠️THE GETTERS COUNT. `BrushShape.textureMask` is derived (the picked
  /// texture with its levels baked in) and a stored-fields-only scan lost
  /// it the moment it stopped being a field — silently widening the hole
  /// this test exists to close.
  /// ⚠️`@override` members are skipped: `hashCode` is declared by both
  /// models and is not a brush setting — it is the object protocol.
  Set<String> namesIn(String path) {
    final names = <String>{};
    var overridden = false;
    for (final line in File(path).readAsLinesSync()) {
      final trimmed = line.trim();
      if (trimmed.isEmpty || trimmed.startsWith('///')) {
        continue;
      }
      if (trimmed == '@override') {
        overridden = true;
        continue;
      }
      final field = RegExp(
        r'^\s*final\s+[\w<>,?\s]+\s+(\w+);\s*$',
      ).firstMatch(line);
      final getter = RegExp(
        r'^\s*[\w<>,?\s]+\s+get\s+(\w+)\s*[={]',
      ).firstMatch(line);
      if (!overridden) {
        if (field != null) {
          names.add(field.group(1)!);
        } else if (getter != null) {
          names.add(getter.group(1)!);
        }
      }
      overridden = false;
    }
    return names;
  }

  test('🚨every setting a dab can carry is passed where one is built', () {
    final shared =
        namesIn('lib/src/models/brush_shape.dart')
          ..retainAll(namesIn('lib/src/models/brush_dab.dart'));
    expect(
      shared,
      containsAll(['antiAlias', 'textureMask']),
      reason: 'fixture premise: the two models really do share fields',
    );

    // Where a dab is built for the SCREEN: the pen's, for the canvas and
    // the sheets alike, and the settings' preview, which is private to its
    // cache — the reason this is a source scan.
    const builders = [
      'lib/src/services/brush_stroke_dabs.dart',
      'lib/src/ui/brush/brush_stroke_preview_cache.dart',
    ];

    final missing = <String>[];
    for (final builder in builders) {
      final source = File(builder).readAsStringSync();
      final at = source.indexOf('BrushDab(');
      expect(at, isNot(-1), reason: '$builder builds no BrushDab any more');
      final dab = at + 'BrushDab'.length;
      expect(
        callArguments(source, dab),
        isNotNull,
        reason: '$builder has an unbalanced BrushDab( — cannot read its '
            'arguments',
      );
      for (final field in shared) {
        // The dab's OWN argument by name: `minOpacity:` is not `opacity:`,
        // and one inside another call is not the dab's.
        if (namedArgument(source, dab, field) == null) {
          missing.add('$builder: $field');
        }
      }
    }

    expect(
      missing,
      isEmpty,
      reason:
          'these are brush settings the panel can change and the canvas '
          'never sees. Pass them where the dab is built — and if one is '
          'deliberately not a dab\'s business, take it off BrushDab.',
    );
  });
}
