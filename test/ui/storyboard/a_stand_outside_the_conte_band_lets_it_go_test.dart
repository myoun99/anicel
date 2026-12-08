import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/attached_mode.dart';
import 'package:anicel/src/models/attached_placement.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/menu/editor_top_strip.dart';
import 'package:anicel/src/ui/storyboard_cut_thumbnail_store.dart'
    show StoryboardThumbnails;
import 'package:anicel/src/ui/storyboard_panel.dart';
import 'package:anicel/src/ui/storyboard_tab_host.dart';

import '../../helpers/a_canvas_standing_on_a_frame.dart'
    show theFrameIsShown;
import '../../helpers/a_move_lands.dart';
import '../../helpers/draw_on_current_frame.dart';
import '../../helpers/key_chords.dart';
import '../../helpers/named_finders.dart';
import '../../helpers/until_the_brushes_land.dart';
import '../../helpers/until_the_panel_pictures_land.dart';
import '../storyboard_conte_row_probe.dart';

/// Card a-stand-outside-the-conte-band-keeps-it (I-73-cross-cut-sweep): a
/// band lives on the rows it covers — the conte panel's band over the
/// track as the cut's band does. 🗣️-Q1 (유저 2026-12-04 「되돌리기만 띠를
/// 그대로 · 접기와 숨김은 두 띠 다 풀기」): a fold that swallows the row
/// stood on lets both go when it lands outside them, and an undo's walk
/// keeps every range as it is (I-41).
const _track = TrackId('stand');

Layer _row(
  String id,
  Map<int, int> blocks, {
  LayerKind kind = LayerKind.storyboard,
  LayerId? folder,
}) => Layer(
  id: LayerId(id),
  name: id,
  kind: kind,
  folderId: folder,
  attachedPlacement: AttachedPlacement.above,
  attachedMode: AttachedMode.free,
  frames: [
    for (final start in blocks.keys)
      Frame(id: FrameId('$id-$start'), duration: 1),
  ],
  timeline: {
    for (final MapEntry(key: start, value: length) in blocks.entries)
      start: TimelineExposure.drawing(FrameId('$id-$start'), length: length),
  },
);

/// A cut of eight frames: its conte in a folder, and a drawing row.
Cut _cut(String id) => Cut(
  id: CutId(id),
  name: id,
  duration: 8,
  canvasSize: const CanvasSize(width: 640, height: 360),
  layers: [
    _row('$id-folder', {}, kind: LayerKind.folder),
    _row('$id-conte', {0: 4, 4: 4}, folder: LayerId('$id-folder')),
    _row('$id-cel', {0: 8}, kind: LayerKind.animation),
  ],
);

Project _project() => Project(
  id: const ProjectId('stand-project'),
  name: 'Stand',
  createdAt: DateTime.utc(2026, 12, 4),
  tracks: [
    Track(id: _track, name: 'Video', cuts: [_cut('one'), _cut('two')]),
  ],
);

void main() {
  late EditorSessionManager session;
  StoryboardThumbnails? thumbnails;

  Future<void> open(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(1600, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(home: HomePage(initialProject: _project())),
    );
    await tester.pumpAndSettle();
    session = tester
        .widget<EditorTopStrip>(find.byType(EditorTopStrip).first)
        .projects
        .sessions
        .first;
    thumbnails = null;
  }

  /// Every picture the app asked of the engine landed — a test ends with
  /// each screen it made freed (test/flutter_test_config.dart).
  Future<void> theirPicturesLand(WidgetTester tester) async {
    await untilTheBrushesLand(tester);
    if (thumbnails case final asked?) {
      await untilThePanelPicturesLand(tester, asked);
    }
    await theFrameIsShown(tester);
  }

  Future<void> tapKey(WidgetTester tester, String key) async {
    await tester.tap(find.byKey(ValueKey<String>(key)).first);
    await tester.pumpAndSettle();
  }

  Future<void> tapName(WidgetTester tester, String name) async {
    await tester.tap(find.named(name).first);
    await tester.pumpAndSettle();
  }

  /// A mouse sweep on the conte panel's conte row from the track's frame 1
  /// to 10 — over both cuts — and back on the timeline.
  Future<void> sweepTheConte(WidgetTester tester) async {
    await tapKey(tester, 'timeline-mode-storyboard-button');
    thumbnails = tester
        .widget<StoryboardTabHost>(find.byType(StoryboardTabHost))
        .thumbnails;
    await theirPicturesLand(tester);
    final ppf = tester
        .widget<StoryboardPanel>(find.byType(StoryboardPanel))
        .pixelsPerFrame;
    final conte = conteRowRect(tester, _track.value);
    final gesture = await tester.startGesture(
      Offset(conte.left + 1.5 * ppf, conte.center.dy),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    await gesture.moveBy(Offset(9 * ppf, 0));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
    await tapKey(tester, 'timeline-mode-timeline-button');
    expect(
      session.trackFrameRangeSelection.value,
      isNotNull,
      reason: '⛔premise: the band is up',
    );
  }

  /// A mouse sweep over the first frames of the timeline's conte row: the
  /// cut's band.
  Future<void> sweepTheCutsConte(WidgetTester tester) async {
    final row = tester.getRect(
      find.named('timeline-row-cells-one-conte').first,
    );
    final gesture = await tester.startGesture(
      Offset(row.left + 4, row.center.dy),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    await gesture.moveBy(const Offset(60, 0));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
    expect(
      session.frameRangeSelection.value,
      isNotNull,
      reason: '⛔premise: the band is up',
    );
  }

  /// An edit made standing on the drawing row, for an undo to walk to.
  Future<void> editTheDrawingRow(WidgetTester tester) async {
    await tapName(tester, 'timeline-layer-name-one-cel');
    drawOnCurrentFrame(session);
    await tester.pumpAndSettle();
  }

  Future<void> undoWalksToTheDrawingRow(WidgetTester tester) async {
    await pressCtrl(tester, LogicalKeyboardKey.keyZ);
    await theMoveLands(tester, session);
    await tester.pumpAndSettle();
    expect(
      session.activeLayerId,
      const LayerId('one-cel'),
      reason: '⛔premise: the undo walked to its edit, outside the band',
    );
  }

  testWidgets('a fold that swallows the row stood on into a row outside the '
      'conte panel\'s band lets the band go', (tester) async {
    await open(tester);
    await sweepTheConte(tester);
    expect(
      session.activeLayerId,
      const LayerId('one-conte'),
      reason: '⛔premise: the sweep stood on the conte, inside the band',
    );

    await tapName(tester, 'timeline-folder-twirl-one-folder');

    expect(
      session.activeLayerId,
      const LayerId('one-folder'),
      reason: '⛔premise: the fold stood on the folder that swallowed it',
    );
    expect(session.trackFrameRangeSelection.value, isNull);
    await theirPicturesLand(tester);
  });

  testWidgets('an undo\'s walk keeps the conte panel\'s band it lands '
      'outside of', (tester) async {
    await open(tester);
    await editTheDrawingRow(tester);
    await sweepTheConte(tester);

    await undoWalksToTheDrawingRow(tester);

    expect(session.trackFrameRangeSelection.value, isNotNull);
    await theirPicturesLand(tester);
  });

  testWidgets('an undo\'s walk keeps the cut\'s band it lands outside of',
      (tester) async {
    await open(tester);
    await editTheDrawingRow(tester);
    await sweepTheCutsConte(tester);
    expect(
      session.activeLayerId,
      const LayerId('one-conte'),
      reason: '⛔premise: the sweep stood on the conte',
    );

    await undoWalksToTheDrawingRow(tester);

    expect(session.frameRangeSelection.value, isNotNull);
    await theirPicturesLand(tester);
  });
}
