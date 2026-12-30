import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/effect_handle.dart';
import 'package:anicel/src/models/effect_handles.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/services/effect_handle_places.dart';
import 'package:flutter_test/flutter_test.dart';

/// Where the marks and the lines of a shape are on its row's paper
/// ([EffectHandlePlaces]) — on the very corners and edges the effect draws.
void main() {
  const paper = CanvasSize(width: 800, height: 600);
  final middle = CanvasPoint(x: 400, y: 300);

  EffectHandlePlaces placesOf(
    List<EffectHandle> handles,
    Map<String, double> values,
  ) => EffectHandlePlaces(
    handles,
    number: (id) => values[id]!,
    point: (_) => middle,
    paper: paper,
  );

  Matcher standsAt(double x, double y) => isA<CanvasPoint>()
      .having((point) => point.x, 'x', closeTo(x, 1e-6))
      .having((point) => point.y, 'y', closeTo(y, 1e-6));

  test('🎯a star\'s inner length is on its inner corner, half a step from '
      'the outer one, and its line is through every corner', () {
    final star = placesOf(effectHandlesOf(EffectKind.irisWipe), {
      'irisPoints': 4,
      'irisUsesInner': 1,
      'irisOuter': 200,
      'irisInner': 100,
      'irisTurn': 45,
      'irisFeather': 10,
    });
    final inner = star.shown().singleWhere(
      (place) => place.handle.value == 'irisInner',
    );
    // Four outer corners on the diagonals, four inner ones on the axes: the
    // first inner one straight up.
    expect(inner.at, standsAt(400, 200));

    final line = star
        .guides()
        .singleWhere((guide) => guide.handle.mark == EffectMark.corner)
        .line;
    expect(line, hasLength(8));
    const far = 200 * 0.7071067811865476;
    expect(line[0], standsAt(400 + far, 300 - far));
    expect(line[1], standsAt(500, 300));
    expect(line[2], standsAt(400 + far, 300 + far));
    expect(line[7], standsAt(400, 200));
  });

  test('an ellipse\'s line is as far across as the one length and as far '
      'down as the other; of one length, a circle', () {
    const across = EffectHandle.size('across');
    const down = EffectHandle.size('down', way: 0);
    List<CanvasPoint> lineOf(List<EffectHandle> handles) => placesOf(
      handles,
      {'across': 100, 'down': 40},
    ).guides().first.line;

    final both = lineOf(const [across, down]);
    expect(both[0], standsAt(400, 260));
    expect(both[both.length ~/ 4], standsAt(500, 300));
    final alone = lineOf(const [down]);
    expect(alone[0], standsAt(400, 260));
    expect(alone[alone.length ~/ 4], standsAt(440, 300));
  });

  test('a length that is a share of the paper is as long as that share', () {
    for (final (of, long) in [
      (EffectScale.across, 200.0),
      (EffectScale.down, 150.0),
      (EffectScale.longer, 200.0),
      (EffectScale.shorter, 150.0),
    ]) {
      final handle = EffectHandle.size('share', of: of);
      final places = placesOf([handle], {'share': 0.25});
      expect(
        places.shown().single.at,
        standsAt(400 + long, 300),
        reason: of.name,
      );
      expect(
        places.carried(handle, CanvasPoint(x: 400 + 2 * long, y: 300)),
        {'share': closeTo(0.5, 1e-9)},
        reason: of.name,
      );
    }
  });
}
