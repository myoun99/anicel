import 'dart:ui' show DisplayFeature, DisplayFeatureState, DisplayFeatureType;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/ui/effective_device_pixel_ratio.dart';
import 'package:anicel/src/ui/layout/device_grid.dart';
import 'package:anicel/src/ui/ui_scale.dart';

void main() {
  group('AppUiScale ladder', () {
    test('is ascending, positive and contains 100%', () {
      expect(AppUiScale.ladder, contains(1.0));
      expect(AppUiScale.ladder.first, greaterThan(0));
      for (var i = 1; i < AppUiScale.ladder.length; i += 1) {
        expect(
          AppUiScale.ladder[i],
          greaterThan(AppUiScale.ladder[i - 1]),
          reason: 'the settings row renders the ladder in order',
        );
      }
    });

    test('snap returns the nearest stop, and a stop is its own nearest', () {
      for (final stop in AppUiScale.ladder) {
        expect(AppUiScale.snap(stop), stop);
      }
      expect(AppUiScale.snap(1.02), 1.0);
      expect(AppUiScale.snap(1.19), 1.2);
      expect(AppUiScale.snap(0.83), 0.8);
      expect(AppUiScale.snap(0.2), 0.5, reason: 'clamps below the ladder');
      expect(AppUiScale.snap(9.0), 1.5, reason: 'clamps above the ladder');
    });

    test('🆕I-11: 50% is a stop, and it is the bottom one', () {
      // 유저 2026-08-29: 「**50%같은 더 낮은수도 넣어도 괜찮을거같은데.**
      // 데스크톱은 쓰기 힘들지만 dpr높은 디바이스는 쾌적하니까」.
      expect(AppUiScale.ladder, contains(0.5));
      expect(AppUiScale.ladder.first, 0.5);
    });

    test('🎯100% is what 80% was, and the rest are shares of it', () {
      // 🗣️유저 2026-12-20: 「이 기준을 지금의 80%를 100%기준으로
      // 할수있나?」
      addTearDown(() => AppUiScale.stop.value = AppUiScale.defaultStop);
      AppUiScale.stop.value = 1.0;
      expect(AppUiScale.drawn, 0.8);
      AppUiScale.stop.value = 0.7;
      expect(AppUiScale.drawn, closeTo(0.56, 1e-9));
      AppUiScale.stop.value = 1.5;
      expect(AppUiScale.drawn, closeTo(1.2, 1e-9));
    });

    test('🎯a stop of before goes where the table says, each one of them', () {
      // 🗣️The table the user was shown and settled (2026-12-20, 「좋아
      // 그렇게하자」): 100% stays 100% — whoever never touched it too — and
      // the rest land on the stop that draws nearest to what they had.
      final table = {
        0.5: 0.6,
        0.6: 0.8,
        0.7: 0.9,
        0.8: 1.0,
        0.9: 1.1,
        1.0: 1.0,
        1.1: 1.4,
        1.2: 1.5,
        1.3: 1.5,
        1.4: 1.5,
        1.5: 1.5,
      };
      expect({
        for (final before in AppUiScale.ladder)
          before: AppUiScale.fromBeforeTheBase(before),
      }, table);
    });

    group('🚨I-11: the first-run scale', () {
      // 유저 2026-08-31 on how often it may decide: 「**초기값은 첫 실행
      // 때만**」. 🗣️2026-12-28 on what it says, of a phone of 3 to one:
      // 「지금보니 그정도면 60%로 충분해보여서 … 그 사이도 알아서 맞추고」
      // — 60% on such a phone, the 70% of before on one less fine, and 100%
      // on every other device.
      const held = [TargetPlatform.android, TargetPlatform.iOS];

      test('🎯a phone of three to one starts at 60%, one less fine at 70%', () {
        // 2.75 is half way between the two: the larger, so no letter is
        // smaller than asked. 2.8125 is Android's 450 dots an inch.
        final table = {
          1.0: 0.7,
          2.0: 0.7,
          2.5: 0.7,
          2.625: 0.7,
          2.75: 0.7,
          2.8125: 0.6,
          3.0: 0.6,
          3.5: 0.6,
          4.0: 0.6,
        };
        expect({
          for (final ratio in table.keys)
            ratio: AppUiScale.firstRunStopFor(
              (size: const Size(411, 923), ratio: ratio),
              platform: TargetPlatform.android,
            ),
        }, table);
      });

      test('🎯a phone is one upright or on its side', () {
        for (final platform in held) {
          for (final phone in const [
            Size(360, 640),
            Size(390, 844),
            Size(440, 956),
          ]) {
            for (final screen in [phone, phone.flipped]) {
              expect(
                AppUiScale.firstRunStopFor(
                  (size: screen, ratio: 3),
                  platform: platform,
                ),
                0.6,
                reason: '$platform $screen',
              );
            }
          }
        }
      });

      test('🎯a tablet starts at 100%, Android and iPad alike', () {
        // The ratio does not tell them apart: a Galaxy Tab and a phone
        // share 2.5 and up.
        for (final platform in held) {
          for (final tablet in const [
            Size(600, 960),
            Size(744, 1133),
            Size(800, 1280),
            Size(1032, 1376),
          ]) {
            for (final screen in [tablet, tablet.flipped]) {
              expect(
                AppUiScale.firstRunStopFor(
                  (size: screen, ratio: 3),
                  platform: platform,
                ),
                1.0,
                reason: '$platform $screen',
              );
            }
          }
        }
      });

      test('⛔a desktop starts at 100%, however small its screen', () {
        for (final platform in TargetPlatform.values) {
          if (held.contains(platform)) {
            continue;
          }
          expect(
            AppUiScale.firstRunStopFor(
              (size: const Size(500, 400), ratio: 3),
              platform: platform,
            ),
            1.0,
            reason: '$platform',
          );
        }
      });

      test('a screen nothing has told yet is no phone', () {
        // The first launch decides once. Read before the platform says a
        // size, an empty one is as narrow as they come.
        for (final platform in held) {
          expect(
            AppUiScale.firstRunStopFor(
              (size: Size.zero, ratio: 3),
              platform: platform,
            ),
            1.0,
          );
        }
      });

      testWidgets('🎯the screen is the DISPLAY: an app beside another on an '
          'iPad is no phone', (tester) async {
        // Split in three, an iPad gives an app 375 of its 1024.
        final display = tester.platformDispatcher.displays.first;
        addTearDown(display.reset);
        addTearDown(tester.view.reset);
        display
          ..size = const Size(1536, 2048)
          ..devicePixelRatio = 2;
        tester.view
          ..physicalSize = const Size(750, 2048)
          ..devicePixelRatio = 2;
        expect(
          AppUiScale.screenSaidBy(tester.platformDispatcher),
          (size: const Size(768, 1024), ratio: 2.0),
        );

        // Where no display says a size, the window's is the next best.
        display.size = Size.zero;
        expect(
          AppUiScale.screenSaidBy(tester.platformDispatcher),
          (size: const Size(375, 1024), ratio: 2.0),
        );
      });
    });

    test('snap refuses values that would make the ratio a bad divisor', () {
      // The scale multiplies into a number every quantizer DIVIDES by.
      expect(AppUiScale.snap(0), AppUiScale.defaultStop);
      expect(AppUiScale.snap(-1.25), AppUiScale.defaultStop);
      expect(AppUiScale.snap(double.nan), AppUiScale.defaultStop);
      expect(AppUiScale.snap(double.infinity), AppUiScale.defaultStop);
    });


    test('label reads as a percentage with no trailing zero', () {
      expect(AppUiScale.label(1.0), '100%');
      expect(AppUiScale.label(0.9), '90%');
      expect(AppUiScale.label(1.25), '125%');
    });
  });

  group('scaledViewConfiguration', () {
    const physical = BoxConstraints.tightFor(width: 2400, height: 1600);

    test('multiplies the ratio and divides the logical box by the scale', () {
      final config = scaledViewConfiguration(
        physicalConstraints: physical,
        rawDevicePixelRatio: 1.5,
        uiScale: 1.25,
      );
      expect(config.devicePixelRatio, 1.5 * 1.25);
      // 🚨The pair that must move together: scaling the chrome up without
      // shrinking the logical box lays a window's worth of UI out past the
      // window's edge.
      expect(config.logicalConstraints.maxWidth, 2400 / (1.5 * 1.25));
      expect(config.logicalConstraints.maxHeight, 1600 / (1.5 * 1.25));
      expect(config.physicalConstraints, physical);
    });

    test('at 100% it matches what the framework would have produced', () {
      final scaled = scaledViewConfiguration(
        physicalConstraints: physical,
        rawDevicePixelRatio: 1.75,
        uiScale: 1.0,
      );
      expect(scaled.devicePixelRatio, 1.75);
      expect(scaled.logicalConstraints, physical / 1.75);
    });

    test('a hostile ratio or scale degrades to 1 rather than to infinity', () {
      for (final bad in <double>[0, -2, double.nan, double.infinity]) {
        expect(
          scaledViewConfiguration(
            physicalConstraints: physical,
            rawDevicePixelRatio: bad,
            uiScale: 1.25,
          ).devicePixelRatio,
          1.25,
        );
        expect(
          scaledViewConfiguration(
            physicalConstraints: physical,
            rawDevicePixelRatio: 1.25,
            uiScale: bad,
          ).devicePixelRatio,
          1.25,
        );
      }
    });
  });

  group('scaleMediaQueryData', () {
    const base = MediaQueryData(
      size: Size(1000, 800),
      devicePixelRatio: 1.5,
      padding: EdgeInsets.only(top: 24, bottom: 16),
      viewPadding: EdgeInsets.only(top: 24, bottom: 34),
      viewInsets: EdgeInsets.only(bottom: 300),
      systemGestureInsets: EdgeInsets.only(left: 20, right: 20),
    );

    test('every LENGTH divides and only the ratio multiplies', () {
      final scaled = scaleMediaQueryData(base, 1.25);
      expect(scaled.size, const Size(1000 / 1.25, 800 / 1.25));
      expect(scaled.devicePixelRatio, 1.5 * 1.25);
      expect(scaled.padding.top, 24 / 1.25);
      expect(scaled.viewPadding.bottom, 34 / 1.25);
      expect(scaled.viewInsets.bottom, 300 / 1.25);
      expect(scaled.systemGestureInsets.left, 20 / 1.25);
    });

    test('the corrected size matches the box the binding hands the child', () {
      // The whole point: `MediaQuery.sizeOf` must agree with the logical
      // constraints. Physical 2400 at raw 1.5, scaled 1.25.
      const physical = BoxConstraints.tightFor(width: 2400, height: 1600);
      final config = scaledViewConfiguration(
        physicalConstraints: physical,
        rawDevicePixelRatio: 1.5,
        uiScale: 1.25,
      );
      final raw = base.copyWith(size: const Size(2400 / 1.5, 1600 / 1.5));
      final scaled = scaleMediaQueryData(raw, 1.25);
      expect(
        scaled.size.width,
        closeTo(config.logicalConstraints.maxWidth, 1e-9),
      );
      expect(
        scaled.size.height,
        closeTo(config.logicalConstraints.maxHeight, 1e-9),
      );
    });

    test('is identity at 100% and at a hostile scale', () {
      expect(scaleMediaQueryData(base, 1.0), base);
      expect(scaleMediaQueryData(base, 0), base);
      expect(scaleMediaQueryData(base, double.nan), base);
    });

    test('carries a foldable hinge with everything else', () {
      final folded = base.copyWith(
        displayFeatures: const <DisplayFeature>[
          DisplayFeature(
            bounds: Rect.fromLTRB(495, 0, 505, 800),
            type: DisplayFeatureType.hinge,
            state: DisplayFeatureState.postureFlat,
          ),
        ],
      );
      final scaled = scaleMediaQueryData(folded, 1.25);
      expect(
        scaled.displayFeatures.single.bounds,
        const Rect.fromLTRB(396, 0, 404, 640),
      );
      expect(scaled.displayFeatures.single.type, DisplayFeatureType.hinge);
    });
  });

  group('EffectiveDevicePixelRatioScope mounts both halves', () {
    testWidgets('the ratio is the product and MediaQuery agrees with it', (
      tester,
    ) async {
      late double gridRatio;
      late Size mediaSize;
      late double mediaRatio;
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(
            size: Size(1000, 800),
            devicePixelRatio: 1.5,
            padding: EdgeInsets.only(top: 30),
          ),
          child: EffectiveDevicePixelRatioScope(
            uiScale: 1.25,
            child: Builder(
              builder: (context) {
                gridRatio = DeviceGrid.of(context).ratio;
                mediaSize = MediaQuery.sizeOf(context);
                mediaRatio = MediaQuery.devicePixelRatioOf(context);
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );
      expect(gridRatio, 1.5 * 1.25);
      expect(mediaRatio, 1.5 * 1.25);
      expect(mediaSize, const Size(1000 / 1.25, 800 / 1.25));
    });

    testWidgets('the product is built ONCE, not compounded by its own output', (
      tester,
    ) async {
      // Regression guard for the ordering inside `build`: the raw ratio is
      // read before the corrected MediaQuery is mounted. Reading it after
      // would give `raw × scale × scale`.
      late double gridRatio;
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(size: Size(400, 400), devicePixelRatio: 2),
          child: EffectiveDevicePixelRatioScope(
            uiScale: 1.5,
            child: Builder(
              builder: (context) {
                gridRatio = DeviceGrid.of(context).ratio;
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );
      expect(gridRatio, 3.0);
      expect(gridRatio, isNot(4.5));
    });

    testWidgets('moving off 100% does NOT rebuild the subtree from scratch', (
      tester,
    ) async {
      // ⛔The MediaQuery must be mounted unconditionally. Mounting it only
      // when the scale differs from 1 changes the widget type at that slot,
      // which deactivates every element below — in the app, the entire
      // editor session.
      Widget app(double scale) => MediaQuery(
        data: const MediaQueryData(size: Size(800, 600), devicePixelRatio: 1.5),
        child: EffectiveDevicePixelRatioScope(
          uiScale: scale,
          child: const _InitCounter(),
        ),
      );
      _InitCounterState.inits = 0;
      await tester.pumpWidget(app(1.0));
      expect(_InitCounterState.inits, 1);
      await tester.pumpWidget(app(1.25));
      await tester.pumpWidget(app(1.5));
      await tester.pumpWidget(app(1.0));
      expect(
        _InitCounterState.inits,
        1,
        reason: 'the scoped subtree survives every scale change',
      );
    });

    testWidgets('with no ambient MediaQuery it still publishes a ratio', (
      tester,
    ) async {
      // 🚨`wrapWithView: false` + `RawView`, and that is the whole point of
      // this pin. `pumpWidget` normally wraps in `View`, which mounts a
      // `MediaQuery` of its own — so this case used to run WITH an ambient
      // one and proved nothing about the branch it is named after. A test
      // that reports on a path it never takes is worse than no test: it
      // reads as coverage.
      //
      // `RawView` is the half of `View` that attaches the render tree
      // WITHOUT the MediaQuery, which is the only way to stand a subtree in
      // a context that genuinely has none.
      late double gridRatio;
      late double rawRatio;
      await tester.pumpWidget(
        wrapWithView: false,
        RawView(
          view: tester.view,
          child: EffectiveDevicePixelRatioScope(
            uiScale: 1.25,
            child: Builder(
              builder: (context) {
                expect(
                  MediaQuery.maybeOf(context),
                  isNull,
                  reason: 'the branch under test has to actually be taken',
                );
                gridRatio = DeviceGrid.of(context).ratio;
                rawRatio = EffectiveDevicePixelRatio.rawViewRatioOf(context);
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );
      // Falls through to the View's own ratio × the scale.
      expect(gridRatio, closeTo(tester.view.devicePixelRatio * 1.25, 1e-9));
      // And the scope's own input fell through the same way — the scale is
      // applied once, to a hardware number nobody rewrote.
      expect(rawRatio, closeTo(tester.view.devicePixelRatio, 1e-9));
    });
  });
}

class _InitCounter extends StatefulWidget {
  const _InitCounter();

  @override
  State<_InitCounter> createState() => _InitCounterState();
}

class _InitCounterState extends State<_InitCounter> {
  static int inits = 0;

  @override
  void initState() {
    super.initState();
    inits += 1;
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
