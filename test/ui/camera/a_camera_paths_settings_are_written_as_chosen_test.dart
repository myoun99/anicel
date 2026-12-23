import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/camera_path_settings.dart';
import 'package:anicel/src/ui/camera/camera_path_settings_rows.dart';
import 'package:anicel/src/ui/timeline/frame_ruler_view.dart';
import 'package:anicel/src/ui/widgets/panel_flyout.dart';
import 'package:anicel/src/ui/widgets/pill_strip.dart';
import '../../helpers/number_pad_keyboard.dart';

/// I-89 ④ — how the canvas shows a path, as rows of a list
/// ([pathSettingsRows]): the camera's by one value and the fx's by another,
/// in the same rows (every-path-is-bent-where-its-key-stands, 유저
/// 2026-12-20). What is chosen there is written whole, the
/// chosen one is the one tinted, and a count of frames is one at least
/// (유저 2026-10-10: 「점은 1f2f3f 정하는게아니라 커스텀으로 … 6f든 뭐든」)
/// and reads as every length reads on the rulers' view — the bare count
/// (R27 #3: 「프레임이라고 해서 뒤에 f붙이지마. 그냥 숫자만」), or its seconds
/// and its koma in boxes of their own (I-24).
///
/// The camera's opens from the camera row's path button (④-Q1, 유저 2026-10-12:
/// 「카메라 경로표시 설정은 카메라 레이어에 두고싶어. 거기에 버튼으로서」), the
/// fx's from the Fx button's last row; here the rows open from a trigger of their own.
void main() {
  void reset() {
    CameraPathSettings.settings.value = const CameraPathSettings();
    CameraPathSettings.ofFx.value = const CameraPathSettings();
  }

  setUp(reset);
  tearDown(reset);

  // Each where the app opens it: the camera's under its row's button, the
  // fx's as a level of the Fx button's list.
  for (final (of, hand, live, title, under) in [
    (
      'camera-path',
      PathSettingsHand.ofCamera,
      CameraPathSettings.settings,
      'Camera path',
      null,
    ),
    (
      'fx-path',
      PathSettingsHand.ofFx,
      CameraPathSettings.ofFx,
      'Motion path',
      'Fx settings',
    ),
  ]) {
    group(of, () => _rowsOf(of, hand, live, title, under: under));
  }
}

void _rowsOf(
  String of,
  PathSettingsHand Function(ValueChanged<CameraPathSettings> write) hand,
  ValueNotifier<CameraPathSettings> live,
  String title, {
  required String? under,
}) {
  /// Opens the rows — beside the row named [under] where there is one —
  /// their counts read on [ruler] at 24 a second. What they write lands in the list returned, and on the live value, as the
  /// app's settings write it.
  Future<List<CameraPathSettings>> open(
    WidgetTester tester, {
    ValueNotifier<FrameRulerView>? ruler,
  }) async {
    final view = ruler ?? ValueNotifier(FrameRulerView.frames);
    final written = <CameraPathSettings>[];
    List<PanelFlyoutEntry> rows() => pathSettingsRows(
      hand((settings) {
        written.add(settings);
        live.value = settings;
      }),
      rulerView: view,
      countingBase: 24,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: PanelFlyoutTrigger(
              key: const ValueKey<String>('open'),
              entriesBuilder: () => under == null
                  ? rows()
                  : [
                      PanelFlyoutItem(
                        keyValue: 'under',
                        label: under,
                        submenuBuilder: rows,
                      ),
                    ],
              child: const Icon(Icons.tune),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey<String>('open')));
    await tester.pumpAndSettle();
    if (under != null) {
      await tester.tap(find.text(under));
      await tester.pumpAndSettle();
    }
    return written;
  }

  /// The pill tinted in the row [row].
  String chosenIn(WidgetTester tester, String row) => tester
      .widget<PillStrip>(
        find.descendant(
          of: find.byKey(ValueKey<String>(row)),
          matching: find.byType(PillStrip),
        ),
      )
      .items
      .singleWhere((item) => item.selected)
      .keyValue;

  Future<void> tap(WidgetTester tester, String key) async {
    await tester.tap(find.byKey(ValueKey<String>(key)));
    await tester.pump();
  }

  testWidgets('what is chosen is written whole, and is the one tinted', (
    tester,
  ) async {
    final written = await open(tester);
    expect(find.text(title), findsOneWidget);
    expect(
      chosenIn(tester, '$of-show'),
      '$of-show-spaceAndTime',
    );
    expect(chosenIn(tester, '$of-range'), '$of-range-allKeys');

    await tap(tester, '$of-show-space');
    await tap(tester, '$of-range-aroundPlayhead');
    expect(written, const [
      CameraPathSettings(show: CameraPathShow.space),
      CameraPathSettings(
        show: CameraPathShow.space,
        range: CameraPathRange.aroundPlayhead,
      ),
    ]);
    expect(chosenIn(tester, '$of-show'), '$of-show-space');
    expect(
      chosenIn(tester, '$of-range'),
      '$of-range-aroundPlayhead',
    );
    expect(
      [CameraPathSettings.settings.value, CameraPathSettings.ofFx.value],
      containsAll([const CameraPathSettings(), written.last]),
      reason: 'the other one\'s value stands',
    );
  });

  Finder readout(String row, String text) => find.descendant(
    of: find.byKey(ValueKey<String>('$row-row')),
    matching: find.text(text),
  );

  Future<void> type(WidgetTester tester, String box, String text) async {
    await tap(tester, '$box-edit');
    await openThePadsKeyboard(tester);
    await tester.enterText(find.byKey(ValueKey<String>('$box-input')), text);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
  }

  testWidgets('a count of frames reads as the bare count, steps by one, '
      'takes what is typed — and is one at least', (tester) async {
    await open(tester);
    expect(readout('$of-tick-every', '1'), findsOneWidget);
    expect(readout('$of-around', '12'), findsOneWidget);
    expect(readout('$of-around', '12f'), findsNothing);

    await tap(tester, '$of-tick-every-step-up');
    await tap(tester, '$of-around-step-down');
    expect(
      live.value,
      const CameraPathSettings(tickEvery: 2, around: 11),
    );
    expect(readout('$of-tick-every', '2'), findsOneWidget);
    expect(readout('$of-around', '11'), findsOneWidget);

    await type(tester, '$of-tick-every', '6');
    expect(live.value.tickEvery, 6);
    await type(tester, '$of-around', '0');
    expect(live.value.around, 1);

    await type(tester, '$of-tick-every', '1');
    await tap(tester, '$of-tick-every-step-down');
    expect(live.value.tickEvery, 1);
  });

  // As the end line's row reads its length under the rulers' seconds
  // view: a box of seconds and a box of koma, a `+` between — a step of
  // the seconds a second, a koma typed counting on into the seconds.
  testWidgets('under the seconds view a count reads as its seconds and its '
      'koma, each its own box — and back with the view', (tester) async {
    final ruler = ValueNotifier(FrameRulerView.secondsPlusFrames);
    await open(tester, ruler: ruler);
    for (final (box, text) in [
      ('$of-around-seconds', '0'),
      ('$of-around-koma', '12'),
      ('$of-tick-every-seconds', '0'),
      ('$of-tick-every-koma', '1'),
    ]) {
      expect(
        find.descendant(
          of: find.byKey(ValueKey<String>(box)),
          matching: find.text(text),
        ),
        findsOneWidget,
        reason: box,
      );
    }
    expect(readout('$of-around', '+'), findsOneWidget);

    await tap(tester, '$of-around-seconds-step-up');
    expect(live.value.around, 36);
    await type(tester, '$of-around-koma', '30');
    expect(live.value.around, 54);
    await type(tester, '$of-around-seconds', '0');
    expect(live.value.around, 6);
    await type(tester, '$of-tick-every-koma', '0');
    expect(
      live.value.tickEvery,
      1,
      reason: 'one at least',
    );

    ruler.value = FrameRulerView.frames;
    await tester.pump();
    expect(readout('$of-around', '6'), findsOneWidget);
    expect(
      find.byKey(ValueKey<String>('$of-around-koma')),
      findsNothing,
    );
  });

  testWidgets('a list left open writes from the value as it is at the '
      'press, never the one it opened on', (tester) async {
    final written = await open(tester);
    live.value = const CameraPathSettings(
      range: CameraPathRange.aroundPlayhead,
    );
    await tester.pump();
    await tap(tester, '$of-show-off');
    expect(
      written.single,
      const CameraPathSettings(
        show: CameraPathShow.off,
        range: CameraPathRange.aroundPlayhead,
      ),
    );
  });
}
