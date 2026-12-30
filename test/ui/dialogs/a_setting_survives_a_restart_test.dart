import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/app_input_settings.dart';
import 'package:anicel/src/models/pixel_verb_settings.dart';
import 'package:anicel/src/services/persistence/app_input_settings_store.dart';
import 'package:anicel/src/services/persistence/app_pixel_verb_settings_store.dart';
import 'package:anicel/src/ui/dialogs/preferences_dialog.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/widgets/field_slider.dart';
import 'package:anicel/src/ui/session/editor_app_settings.dart';
import 'package:anicel/src/ui/timeline/timeline_action_toolbar.dart';
import 'package:anicel/src/ui/timeline/toolbar_panel_context.dart';

import '../../helpers/a_session_of_painted_rows.dart'
    show standUpTheCanvasOn;
import '../../helpers/draw_on_current_frame.dart';
import '../flyout_test_helpers.dart' show tapCommandButton;

/// 🗣️F-191 (유저 2026-09-27): 「환경설정에서 필압곡선이나 속도곡선이 앱
/// 재기동하면 초기화되있음. 앱 설정으로서 저장하게하고 설정창 등
/// 다른곳에서도 문제파악」.
///
/// A RUN is the settings object the shell builds and restores once; the
/// next run is a new one on the SAME store. What the user set in one must
/// be what the next opens with — asked through the real controls: a drag
/// on the Preferences sliders, a press on the toolbar's toggle.
void main() {
  tearDown(() => AppInput.settings.value = AppInputSettings.testCorpusBaseline);

  /// A run: the app's settings on [store] (and [pixelVerbs]), restored, and
  /// a session on them.
  EditorSessionManager run(
    _RecordingInputStore store, {
    AppPixelVerbSettingsStore? pixelVerbs,
  }) {
    final settings = EditorAppSettings(
      inputSettingsStore: store,
      pixelVerbSettingsStore: pixelVerbs,
    )..restore();
    addTearDown(settings.dispose);
    final session = EditorSessionManager(
      initialProject: createDefaultProject(),
      appSettings: settings,
    );
    addTearDown(session.dispose);
    return session;
  }

  /// The next run on [store], with the live value put back first — or a
  /// restore could "pass" on the notifier still holding the last pick.
  Future<void> restart(WidgetTester tester, _RecordingInputStore store) async {
    AppInput.settings.value = AppInputSettings.testCorpusBaseline;
    run(store);
    await tester.pump();
  }

  Future<void> openInputPreferences(
    WidgetTester tester,
    EditorSessionManager session,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showPreferencesDialog(
                context,
                session: session,
                openSessions: [session],
                initialSection: PreferencesSection.input,
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  /// The timeline's toolbar on [session], on a window wide enough for it,
  /// under its shared pill.
  Future<void> pumpTheToolbar(
    WidgetTester tester,
    EditorSessionManager session,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1600, 700));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SharedCommandPill(
                session: session,
                panelContext: TimelineToolbarPanelContext(session),
              ),
              Row(
                children: [
                  TimelineActionToolbar(
                    session: session,
                    panelContext: TimelineToolbarPanelContext(session),
                    onAddLayer: () {},
                    onDeleteLayer: () {},
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder barOf(String key) => find.descendant(
    of: find.byKey(ValueKey<String>(key)),
    matching: find.byType(FieldSliderTrack),
  );

  testWidgets('the pressure curve bent in Preferences is the one the next '
      'run opens with', (tester) async {
    final store = _RecordingInputStore();
    await openInputPreferences(tester, run(store));
    final before = AppInput.settings.value.pressureCurve;

    // F-480: the row opens the graph; a press in its middle adds a point
    // there, and the hand pulls it up a step at a time.
    await tester.tap(
      find.byKey(const ValueKey<String>('settings-pressure-curve')),
    );
    await tester.pumpAndSettle();
    final graph = tester.getRect(
      find.byKey(const ValueKey<String>('pen-response-graph')),
    );
    final hand = await tester.startGesture(graph.center);
    await tester.pump();
    for (var step = 0; step < 4; step += 1) {
      await hand.moveBy(Offset(0, -graph.height * 0.08));
      await tester.pump();
    }
    expect(store.saves, 0, reason: 'the steps preview');
    await hand.up();
    await tester.pumpAndSettle();
    final dragged = AppInput.settings.value.pressureCurve;
    expect(dragged, isNot(before), reason: 'premise: the drag moved it');
    expect(
      store.saved?.pressureCurve,
      dragged,
      reason: 'the release writes it down — the drag had already previewed '
          'the same value, and the guard used to take that for "saved"',
    );

    expect(
      store.saves,
      1,
      reason: 'ONE write for the drag — the steps preview, the release '
          'commits (the guard\'s own reason: a disk touch per step)',
    );

    await restart(tester, store);
    expect(AppInput.settings.value.pressureCurve, dragged);

    // What the next run read back is what the file holds: setting it again
    // writes nothing. (The restore reads the store asynchronously — asked
    // before it lands, nothing is held yet and the first commit writes.)
    final session = run(store);
    await tester.pump();
    session.setInputSettings(AppInput.settings.value);
    await tester.pump();
    expect(store.saves, 1, reason: 'the restored value is already held');
  });

  // The window's bars are one code (`_SettingsBar`) — the rotation snap is
  // the one left (↩️the speed reference's bar went with F-480-Q1).
  testWidgets('so is a bar\'s number — the rotation snap', (tester) async {
    final store = _RecordingInputStore();
    await openInputPreferences(tester, run(store));
    final before = AppInput.settings.value.rotationSnapDegrees;
    final bar = barOf('settings-snap-rotation');
    await tester.ensureVisible(bar);
    await tester.pumpAndSettle();

    await tester.drag(bar, const Offset(60, 0));
    await tester.pumpAndSettle();
    final dragged = AppInput.settings.value.rotationSnapDegrees;
    expect(dragged, isNot(before), reason: 'premise: the drag moved it');
    expect(store.saved?.rotationSnapDegrees, dragged);

    await restart(tester, store);
    expect(AppInput.settings.value.rotationSnapDegrees, dragged);
  });

  testWidgets('the 「프레임」 list\'s 프레임 자동 생성 is written down too', (
    tester,
  ) async {
    final store = _RecordingInputStore();
    await pumpTheToolbar(tester, run(store));
    final before = AppInput.settings.value.autoCreateFrameOnDraw;

    await tapCommandButton(
      tester,
      const ValueKey<String>('auto-frame-toggle-button'),
    );
    expect(AppInput.settings.value.autoCreateFrameOnDraw, !before);
    expect(store.saved?.autoCreateFrameOnDraw, !before);

    await restart(tester, store);
    expect(AppInput.settings.value.autoCreateFrameOnDraw, !before);
  });

  /// The 색 편집 list, open in a run that keeps its settings in [pixelVerbs].
  Future<void> openTheColourEditList(
    WidgetTester tester,
    _RecordingPixelVerbStore pixelVerbs,
  ) async {
    addTearDown(
      () => PixelVerbSettings.settings.value = const PixelVerbSettings(),
    );
    final session = run(_RecordingInputStore(), pixelVerbs: pixelVerbs);
    // The list opens on a cel with a drawing in it, with the editing stack
    // the canvas hands the pixel verbs (`PixelEditing`) — no canvas is up
    // here to hand it.
    drawOnCurrentFrame(session);
    final cel = session.editingCanvas.activeBrushEditorSelection!;
    standUpTheCanvasOn(
      session,
      session.brushFrameKeyForCut(
        session.requireActiveCut,
        cel.layerId,
        cel.pictureId,
      ),
    );
    await pumpTheToolbar(tester, session);
    final head = find.byKey(
      const ValueKey<String>('shared-colour-edit-button'),
    );
    await tester.ensureVisible(head);
    await tester.pumpAndSettle();
    await tester.tap(head);
    await tester.pumpAndSettle();
  }

  /// 🗣️I-13-Q2 (유저 2026-10-16): 「기억한다(앱 설정에 저장)」 — the knob in
  /// 2치화's row of the 색 편집 list, which previews its drag through the
  /// live value exactly as the Preferences sliders do.
  testWidgets('2치화\'s cut turned in the 색 편집 list is the one the next '
      'run opens with', (tester) async {
    final pixelVerbs = _RecordingPixelVerbStore();
    await openTheColourEditList(tester, pixelVerbs);

    final drag = await tester.startGesture(
      tester.getCenter(
        find.byKey(const ValueKey<String>('shared-binarize-cut')),
      ),
    );
    await drag.moveBy(const Offset(-30, 0));
    await tester.pump();
    final turned = PixelVerbSettings.settings.value.binarizeThreshold;
    expect(turned, lessThan(128), reason: 'the drag previews as it goes');
    expect(pixelVerbs.saves, 0, reason: 'and writes nothing until let go');

    await drag.up();
    await tester.pumpAndSettle();
    expect(pixelVerbs.saved?.binarizeThreshold, turned);
    expect(pixelVerbs.saves, 1, reason: 'ONE write for the drag');

    PixelVerbSettings.settings.value = const PixelVerbSettings();
    run(_RecordingInputStore(), pixelVerbs: pixelVerbs);
    await tester.pump();
    expect(PixelVerbSettings.settings.value.binarizeThreshold, turned);
  });

  /// The same list's 「대상 색 변환」 (I-235): the colour its chip holds, by
  /// the same law — live while its window is up, written once as it closes.
  testWidgets('the target colour picked in its chip\'s window is the one the '
      'next run opens with', (tester) async {
    final pixelVerbs = _RecordingPixelVerbStore();
    await openTheColourEditList(tester, pixelVerbs);
    await tester.tap(
      find.byKey(const ValueKey<String>('shared-replace-target-colour')),
    );
    await tester.pumpAndSettle();
    final wheel = tester.getRect(
      find.byKey(const ValueKey<String>('color-picker-wheel')),
    );
    await tester.tapAt(wheel.center);
    await tester.pumpAndSettle();
    final picked = PixelVerbSettings.settings.value.targetColour;
    expect(
      picked,
      isNot(PixelVerbSettings.defaultTargetColour),
      reason: '⛔premise: a press in the wheel picks',
    );
    expect(pixelVerbs.saves, 0, reason: 'nothing written while it is up');

    await tester.tapAt(const Offset(5, 695));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>('color-picker-wheel')),
      findsNothing,
    );
    expect(pixelVerbs.saved?.targetColour, picked);
    expect(pixelVerbs.saves, 1);

    PixelVerbSettings.settings.value = const PixelVerbSettings();
    run(_RecordingInputStore(), pixelVerbs: pixelVerbs);
    await tester.pump();
    expect(PixelVerbSettings.settings.value.targetColour, picked);
  });
}

/// An input store that keeps what it was handed instead of writing a file —
/// the round trip through a real file is `editor_app_settings_test`'s.
class _RecordingInputStore extends AppInputSettingsStore {
  _RecordingInputStore() : super(filePath: 'unused/input_settings.json');

  AppInputSettings? saved;
  int saves = 0;

  @override
  Future<AppInputSettings?> load() async => saved;

  @override
  Future<void> save(AppInputSettings settings) async {
    saved = settings;
    saves += 1;
  }
}

/// [_RecordingInputStore] for the colour edit list's knobs.
class _RecordingPixelVerbStore extends AppPixelVerbSettingsStore {
  _RecordingPixelVerbStore()
    : super(filePath: 'unused/pixel_verb_settings.json');

  PixelVerbSettings? saved;
  int saves = 0;

  @override
  Future<PixelVerbSettings?> load() async => saved;

  @override
  Future<void> save(PixelVerbSettings settings) async {
    saved = settings;
    saves += 1;
  }
}
