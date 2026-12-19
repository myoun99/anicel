import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/attached_placement.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/ui/timeline/berth_row.dart';
import 'package:anicel/src/ui/timeline/rail_eyes.dart';
import 'package:anicel/src/ui/timeline/rail_stand.dart';

/// I-57 ㉣ (10-13): every pass hands each kept row's berth its layer again
/// ([BerthRow]) — a fresh Layer instance, mostly the same layer. A reader
/// of the berth (an eye, a drag's preview) is built again when the row
/// stands for ANOTHER layer, and only then: told at every pass, each eye
/// of the window would be built again at every commit.
void main() {
  Layer layer(String id, {String? name}) =>
      Layer(id: LayerId(id), name: name ?? id, frames: const []);

  testWidgets('a reader hears the berth stand for another layer, and '
      'nothing else', (tester) async {
    var builds = 0;
    Layer? read;
    final reader = Builder(
      builder: (context) {
        builds += 1;
        read = BerthRow.of(context);
        return const SizedBox();
      },
    );
    Future<void> stand(Layer layer) =>
        tester.pumpWidget(BerthRow(layer: layer, child: reader));

    await stand(layer('one'));
    expect(builds, 1, reason: 'LIVENESS: the reader was built');

    await stand(layer('one', name: 'renamed'));
    expect(
      builds,
      1,
      reason: 'the same layer handed again — another instance, another '
          'face — is no news to a reader: the face is the memo\'s',
    );

    await stand(layer('two'));
    expect(builds, 2, reason: 'the berth stands for another layer');
    expect(read?.id, const LayerId('two'));
  });

  testWidgets('at an event the berth is read without being heard', (
    tester,
  ) async {
    var builds = 0;
    late BuildContext at;
    final reader = Builder(
      builder: (context) {
        builds += 1;
        at = context;
        return const SizedBox();
      },
    );
    await tester.pumpWidget(BerthRow(layer: layer('one'), child: reader));
    expect(layerIdNow(at, const LayerId('built-for')), const LayerId('one'));

    await tester.pumpWidget(BerthRow(layer: layer('two'), child: reader));
    expect(builds, 1, reason: 'reading at an event depends on nothing');
    expect(layerIdNow(at, const LayerId('built-for')), const LayerId('two'));

    await tester.pumpWidget(reader);
    expect(
      layerIdNow(at, const LayerId('built-for')),
      const LayerId('built-for'),
      reason: 'where no berth stands, the row stands for what it was built for',
    );
  });

  /// The types built again from now on ([debugOnRebuildDirtyWidget]).
  List<Type> listen(WidgetTester tester) {
    final rebuilt = <Type>[];
    debugOnRebuildDirtyWidget = (element, _) =>
        rebuilt.add(element.widget.runtimeType);
    addTearDown(() => debugOnRebuildDirtyWidget = null);
    return rebuilt;
  }

  // 🔬Card a-cut-change-rebuilds-the-conte-seats-looking-up-every-layer
  // (12-09): the conte rail's heads stand under no stand, and their plates
  // heard every layer a crossing handed them, for an answer of null.
  testWidgets('a plate under no grid\'s stand hears no berth: another layer '
      'builds it nowhere — under a stand it asks by the layer', (
    tester,
  ) async {
    bool? stood;
    final plate = Builder(
      builder: (context) {
        stood = RailStand.standsOnRow(context);
        return const SizedBox();
      },
    );
    await tester.pumpWidget(BerthRow(layer: layer('one'), child: plate));
    expect(stood, isNull, reason: 'no stand, no answer');

    final rebuilt = listen(tester);
    await tester.pumpWidget(BerthRow(layer: layer('two'), child: plate));
    expect(rebuilt, isNot(contains(Builder)), reason: 'nothing to hear');

    final stand = ValueNotifier<LayerId?>(const LayerId('two'));
    addTearDown(stand.dispose);
    Widget stoodOn(String id) => RailStand<LayerId>(
      stood: stand,
      child: BerthRow(layer: layer(id), child: plate),
    );
    await tester.pumpWidget(stoodOn('one'));
    expect(stood, isFalse, reason: '⛔premise: the stand is on another');
    rebuilt.clear();
    await tester.pumpWidget(stoodOn('two'));
    expect(rebuilt, contains(Builder), reason: 'the berth is the stand now');
    expect(stood, isTrue);
  });

  testWidgets('a row handed its own eyes hears what they show, and never '
      'which layer its berth stands for', (tester) async {
    RailEye? seen;
    bool? sideSeen;
    final eyeReader = RailEyeBuilder(
      layer: layer('built-for'),
      builder: (context, eye) {
        seen = eye;
        return const SizedBox();
      },
    );
    final half = RailSideBuilder(
      layer: layer('built-for'),
      side: AttachedPlacement.above,
      builder: (context, shown) {
        sideSeen = shown;
        return const SizedBox();
      },
    );
    const on = (on: true, hiddenAbove: false);
    Future<void> wear(
      String id, {
      RailEye eye = on,
      Set<AttachedPlacement> sides = const {AttachedPlacement.above},
    }) => tester.pumpWidget(
      RowEyes(
        eye: eye,
        sidesShown: sides,
        child: BerthRow(
          layer: layer(id),
          child: Column(children: [eyeReader, half]),
        ),
      ),
    );
    await wear('one');
    expect(seen, on, reason: 'LIVENESS: the row\'s own eye');
    expect(sideSeen, isTrue);

    final rebuilt = listen(tester);
    await wear('two');
    expect(
      rebuilt,
      isNot(anyOf(contains(RailEyeBuilder), contains(RailSideBuilder))),
      reason: 'another layer, the same eye and halves: nothing to show',
    );

    await wear('two', eye: (on: true, hiddenAbove: true), sides: const {});
    expect(rebuilt, contains(RailEyeBuilder), reason: 'the eye changed');
    expect(seen, (on: true, hiddenAbove: true));
    expect(sideSeen, isFalse, reason: 'and the half says it');
  });
}
