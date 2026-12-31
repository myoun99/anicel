import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/ui/timeline/frame_ruler_view.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/working_panel.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/panels/panel_collapsed_scope.dart';
import 'package:anicel/src/ui/session/panel_view_memory.dart';
import 'package:anicel/src/ui/session/tab_rail_wiring.dart';
import 'package:anicel/src/ui/sliced_value_listenable_builder.dart'
    show SlicedListenableBuilder;
import 'package:anicel/src/ui/storyboard/storyboard_rows_channel.dart';
import 'package:anicel/src/ui/storyboard_panel.dart' show StoryboardPanel;
import 'package:anicel/src/ui/storyboard_tab_host.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';
import 'package:anicel/src/ui/timeline/row_picture.dart' show RowPictures;
import 'package:anicel/src/ui/timeline/timeline_frame_ruler.dart'
    show TimelineFrameRuler;

import 'shared_pill.dart';

/// THE STORYBOARD TAB AS THE WORKSPACE HOSTS IT (`workspace_tabs.dart`),
/// with nothing of the app around it: [project] opened in a session, the
/// rail wired to it as the workspace wires it (`TabRailWiring`) and built
/// again when its view moves, the conte at the zoom it opens at unless
/// [pixelsPerFrame] names another — kept as the workspace keeps it, which
/// the zooms it writes move, and heard by [onPixelsPerFrameChanged] when
/// the test asks. [folded] lays it as its region folded lays it, and
/// [sharedPill] stands the pill of shared verbs over it.
///
/// 📏heavy-tests-timeline (2026-10-20): opening the app and turning to the
/// conte was two of a storyboard test's three seconds — 2.1s, against 0.45s
/// for this, warm, on the same project. A contract the APP wires keeps a
/// test that opens the app; one the panel answers pumps this.
Future<EditorSessionManager> pumpStoryboardHost(
  WidgetTester tester,
  Project project, {
  Size surface = const Size(1500, 800),
  double pixelsPerFrame = PanelViewMemory.defaultStoryboardPixelsPerFrame,
  ValueChanged<double> onPixelsPerFrameChanged = _unheard,
  StoryboardRowsChannel? rowsChannel,
  FrameRulerView rulerView = FrameRulerView.frames,
  RowPictures? pictures,
  double conteWordsHeight = StoryboardPanel.defaultConteWordsHeight,
  double Function(double delta)? onResizeConteWords,
  ValueNotifier<double>? conteWordsHeightOf,
  bool folded = false,
  bool sharedPill = false,
}) async {
  final session = EditorSessionManager(initialProject: project);
  addTearDown(session.dispose);
  await pumpStoryboardHostOn(
    tester,
    session,
    surface: surface,
    pixelsPerFrame: pixelsPerFrame,
    onPixelsPerFrameChanged: onPixelsPerFrameChanged,
    rowsChannel: rowsChannel,
    rulerView: rulerView,
    pictures: pictures,
    conteWordsHeight: conteWordsHeight,
    onResizeConteWords: onResizeConteWords,
    conteWordsHeightOf: conteWordsHeightOf,
    folded: folded,
    sharedPill: sharedPill,
  );
  return session;
}

/// [pumpStoryboardHost] on a [session] the test made and set up itself —
/// the test disposes it.
///
/// 📏tests-hand-roll-the-tab-hosts (2026-10-25): seventy test files built
/// the tab themselves, most with a session they had edited first; each
/// told its own part of the workspace's wiring, and what the workspace
/// learned later none of them heard.
///
/// [rowsChannel] is the workspace's, where the ↑/↓ walk and the flip
/// window read the rows while the conte is worked in; [pictures] the big
/// rows' pictures, where the workspace hands its own; [conteWordsHeight]
/// and [onResizeConteWords] the words rows' height and splitter, which the
/// workspace owns (I-219) — or, both in one, the notifier it keeps them in,
/// written as it writes it ([conteWordsHeightOf]).
Future<void> pumpStoryboardHostOn(
  WidgetTester tester,
  EditorSessionManager session, {
  Size surface = const Size(1500, 800),
  double pixelsPerFrame = PanelViewMemory.defaultStoryboardPixelsPerFrame,
  ValueChanged<double> onPixelsPerFrameChanged = _unheard,
  StoryboardRowsChannel? rowsChannel,
  FrameRulerView rulerView = FrameRulerView.frames,
  RowPictures? pictures,
  double conteWordsHeight = StoryboardPanel.defaultConteWordsHeight,
  double Function(double delta)? onResizeConteWords,
  ValueNotifier<double>? conteWordsHeightOf,
  bool folded = false,
  bool sharedPill = false,
}) async {
  await tester.binding.setSurfaceSize(
    surface + Offset(0, sharedPill ? sharedPillRoom : 0),
  );
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final zoom = ValueNotifier(pixelsPerFrame);
  addTearDown(zoom.dispose);
  void write(double next) {
    zoom.value = next;
    onPixelsPerFrameChanged(next);
  }

  Widget pilled(Widget tab) => sharedPill
      ? underItsSharedPill(session, WorkingPanel.storyboard, tab: tab)
      : tab;

  await tester.pumpWidget(
    MaterialApp(
      // A tab is built for one session, as the workspace builds every panel
      // (I-7, `EditorPanelTab.builtFor`): the host takes the session into
      // its State, so another session's tab is a new one.
      key: ObjectKey(session),
      // The app's theme, as `main.dart` lays it over the workspace: it is
      // what keeps a press inkless (`splashFactory`), among the rest.
      theme: buildAppTheme(),
      home: Scaffold(
        body: pilled(
          PanelCollapsedScope(
            collapsed: folded,
            child: ListenableBuilder(
              // The workspace's merge for this tab, less what it owns itself,
              // and the session as the tab prints it.
              listenable: Listenable.merge([
                session.railView.drawn,
                conteWordsHeightOf,
              ]),
              builder: (context, _) => SlicedListenableBuilder<Object?>(
                listenable: session,
                slice: () => StoryboardTabHost.printedBy(session),
                builder: (context, _) => StoryboardTabHost(
                  session: session,
                  rail: TabRailWiring.of(session, pictures: pictures),
                  pixelsPerFrame: zoom.value,
                  pixelsPerFrameListenable: zoom,
                  onPixelsPerFrameChanged: write,
                  rulerView: rulerView,
                  onRulerViewChanged: (_) {},
                  thumbnails: null,
                  rowsChannel: rowsChannel,
                  conteWordsHeight:
                      conteWordsHeightOf?.value ?? conteWordsHeight,
                  onResizeConteWords: conteWordsHeightOf == null
                      ? onResizeConteWords
                      : (delta) {
                          final before = conteWordsHeightOf.value;
                          conteWordsHeightOf.value = math.max(
                            StoryboardPanel.minConteWordsHeight,
                            before + delta,
                          );
                          return conteWordsHeightOf.value - before;
                        },
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// A zoom no one asked about.
void _unheard(double _) {}

/// The zoom the conte panel shows — its ruler's frame cells, as the panel
/// lays them ([TimelineFrameRuler.geometry]). ⛔Not the panel's widget: it
/// hears its place's zoom itself, and a step builds it no more (F-658).
double conteZoomShown(WidgetTester tester) => tester
    .widget<TimelineFrameRuler>(
      find.byKey(const ValueKey<String>('storyboard-frame-ruler')),
    )
    .geometry!
    .value
    .frameCellExtent;
