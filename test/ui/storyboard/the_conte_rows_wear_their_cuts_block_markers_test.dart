import 'package:flutter/gestures.dart'
    show PointerDeviceKind, kSecondaryMouseButton;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/attached_mode.dart';
import 'package:anicel/src/models/attached_placement.dart';
import 'package:anicel/src/models/block_marker.dart';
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
import 'package:anicel/src/models/ruler_marker.dart' show RulerMarkerColor;
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_conte_row.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/storyboard_panel.dart';
import 'package:anicel/src/ui/timeline/row_picture.dart' show RowPictures;
import 'package:anicel/src/ui/timeline/timeline_block_markers.dart'
    show BlockMarkerRibbonPainter;

import '../../helpers/storyboard_host.dart';

/// 🗣️I-186-Q2 (유저 2026-12-04): 「블록이 있는 모든 행」 — the conte panel's
/// conte rows too (block-markers-5). Each lays every cut's own row, so a
/// marker there is its cut's row's, on that row's frames — and the hand
/// sees one row: a marker drags on into the next cut's panel
/// (🗣️I-186-Q3: 「다른 블록으로도」), the two cuts' rows one step.
const _trackId = TrackId('bm5c-track');
final _conte = trackConteRowId(_trackId);
final _riding = trackConteRowId(_trackId, seat: 1);
const _pink = BlockMarker(color: RulerMarkerColor.pink);

/// [cut]'s conte: two panels of eight, the first holding [first] — and
/// on the second, what the rows synced on it put there ([mirrors]).
Layer _conteOf(
  String cut, {
  Map<int, BlockMarker> first = const {},
  Map<FrameId, Map<int, BlockMarker>> mirrors = const {},
}) => Layer(
  id: LayerId('$cut-conte'),
  name: '$cut-conte',
  kind: LayerKind.storyboard,
  frames: [
    for (final start in [0, 8])
      Frame(id: FrameId('$cut-conte-$start'), duration: 1),
  ],
  timeline: {
    0: TimelineExposure.drawing(
      FrameId('$cut-conte-0'),
      length: 8,
      markers: first,
    ),
    8: TimelineExposure.drawing(
      FrameId('$cut-conte-8'),
      length: 8,
      mirrorMarkers: mirrors,
    ),
  },
);

/// Two cuts of sixteen. One's conte holds a marker on its first panel's
/// third cell (the track's 2); two's has a row synced on it, whose marker
/// stands on its second panel's second cell (the track's 25).
Project _project() => Project(
  id: const ProjectId('bm5c-project'),
  name: 'Conte markers',
  createdAt: DateTime.utc(2026, 12, 9),
  tracks: [
    Track(
      id: _trackId,
      name: 'Video',
      cuts: [
        Cut(
          id: const CutId('one'),
          name: 'one',
          duration: 16,
          canvasSize: const CanvasSize(width: 640, height: 360),
          layers: [
            _conteOf('one', first: const {2: _pink}),
          ],
        ),
        Cut(
          id: const CutId('two'),
          name: 'two',
          duration: 16,
          canvasSize: const CanvasSize(width: 640, height: 360),
          layers: [
            _conteOf(
              'two',
              mirrors: const {
                FrameId('two-over-8'): {1: _pink},
              },
            ),
            Layer(
              id: const LayerId('two-over'),
              name: 'two-over',
              kind: LayerKind.storyboard,
              attachedToLayerId: const LayerId('two-conte'),
              attachedPlacement: AttachedPlacement.above,
              attachedMode: AttachedMode.synced,
              frames: [
                for (final start in [0, 8])
                  Frame(id: FrameId('two-over-$start'), duration: 1),
              ],
              baseFrameLinks: const {
                FrameId('two-conte-0'): FrameId('two-over-0'),
                FrameId('two-conte-8'): FrameId('two-over-8'),
              },
              timeline: const {},
            ),
          ],
        ),
      ],
    ),
  ],
);

void main() {
  Finder ribbon(LayerId row) => find.byKey(
    ValueKey<String>('storyboard-block-marker-$row-#0'),
  );
  // A marker's paint, in the band of its cell — the rest of the cell is
  // the block's.
  Finder paint(LayerId row) => find.descendant(
    of: ribbon(row),
    matching: find.byWidgetPredicate(
      (widget) =>
          widget is CustomPaint && widget.painter is BlockMarkerRibbonPainter,
    ),
  );
  // Where a hand takes a marker: its paint.
  Offset grip(WidgetTester tester, LayerId row) =>
      tester.getCenter(paint(row));
  double ppfOf(WidgetTester tester) => tester
      .widget<StoryboardPanel>(find.byType(StoryboardPanel))
      .pixelsPerFrame;
  Layer conteOf(EditorSessionManager session, String cut) => session
      .activeTrack
      .cuts
      .firstWhere((each) => each.id == CutId(cut))
      .layers
      .firstWhere((layer) => layer.id == LayerId('$cut-conte'));
  // The markers each panel of [cut]'s conte holds — its own.
  Map<int, Map<int, BlockMarker>> held(
    EditorSessionManager session,
    String cut,
  ) => {
    for (final MapEntry(key: start, value: block)
        in conteOf(session, cut).timeline.entries)
      if (block.markers.isNotEmpty) start: block.markers,
  };
  // The markers the synced row put on each panel of two's conte.
  Map<int, Map<FrameId, Map<int, BlockMarker>>> mirrored(
    EditorSessionManager session,
  ) => {
    for (final MapEntry(key: start, value: block)
        in conteOf(session, 'two').timeline.entries)
      if (block.mirrorMarkers.isNotEmpty) start: block.mirrorMarkers,
  };

  Future<EditorSessionManager> pump(
    WidgetTester tester, {
    RowPictures? pictures,
  }) async {
    final session = await pumpStoryboardHost(
      tester,
      _project(),
      surface: const Size(1900, 800),
      pictures: pictures,
    );
    expect(session.activeCutId, const CutId('one'), reason: '⛔premise');
    return session;
  }

  // [frames] frames along, at this zoom — between whole pixels, so the
  // cells it passes are laid a pixel apart in width.
  Future<void> drag(WidgetTester tester, LayerId row, int frames) async {
    final cell = ppfOf(tester);
    final hand = await tester.startGesture(
      grip(tester, row),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    for (var step = 0; step < frames.abs(); step += 1) {
      await hand.moveBy(Offset(cell * frames.sign, 0));
      await tester.pump();
    }
    await hand.up();
    await tester.pumpAndSettle();
  }

  testWidgets('the conte row wears its cuts\' markers on the track\'s '
      'frames, and the row riding a cut\'s conte its own', (tester) async {
    await pump(tester);
    expect(ribbon(_conte), findsOneWidget);
    expect(ribbon(_riding), findsOneWidget);
    expect(
      tester.getRect(ribbon(_riding)).left -
          tester.getRect(ribbon(_conte)).left,
      moreOrLessEquals(23 * ppfOf(tester), epsilon: 1),
      reason: 'the track\'s 2 and 25',
    );
  });

  testWidgets('🗣️I-186-Q3: a drag along a cut\'s panel moves its marker, '
      'as one step', (tester) async {
    final session = await pump(tester);
    await drag(tester, _conte, 3);
    expect(held(session, 'one'), {
      0: {5: _pink},
    });
    session.undo();
    await tester.pumpAndSettle();
    expect(held(session, 'one'), {
      0: {2: _pink},
    });
  });

  testWidgets('🗣️I-186-Q3: a drag on into the next cut\'s panel moves the '
      'marker to that cut\'s row — the two rows one step', (tester) async {
    final session = await pump(tester);
    await drag(tester, _conte, 16);
    expect(held(session, 'one'), isEmpty);
    expect(held(session, 'two'), {
      0: {2: _pink},
    });
    session.undo();
    await tester.pumpAndSettle();
    expect(held(session, 'one'), {
      0: {2: _pink},
    });
    expect(held(session, 'two'), isEmpty);
  });

  testWidgets('🗣️I-186-Q3: while the hand holds it, the conte row draws the '
      'marker where the drag has it — in the next cut\'s panel too', (
    tester,
  ) async {
    await pump(tester);
    final ppf = ppfOf(tester);
    final before = tester.getRect(ribbon(_conte)).left;
    final hand = await tester.startGesture(
      grip(tester, _conte),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    for (var step = 0; step < 16; step += 1) {
      await hand.moveBy(Offset(ppf, 0));
      await tester.pump();
    }
    expect(
      tester.getRect(ribbon(_conte)).left,
      moreOrLessEquals(before + 16 * ppf, epsilon: 1),
    );
    await hand.up();
    await tester.pumpAndSettle();
  });

  testWidgets('🗣️I-186 (유저 2026-12-08): 「썸네일모드시 … 마커 크기는 유지」 — '
      'a big conte row\'s markers keep their size', (tester) async {
    // A big row is one handed its blocks' pictures (`pictures`): these show
    // none.
    final session = await pump(
      tester,
      pictures: (
        standsAt: (_) => 0,
        at: (_, _, {required shownHeight}) => null,
        noticesFor: (_) => const _Silent(),
        cursor: const _Silent(),
      ),
    );
    final row = tester.getSize(ribbon(_conte)).height;
    final marker = tester.getSize(paint(_conte)).height;
    session.railView.bigRowIds.value = {const LayerId('one-conte')};
    await tester.pumpAndSettle();
    expect(
      tester.getSize(ribbon(_conte)).height,
      greaterThan(row),
      reason: '⛔premise: the row stands big',
    );
    expect(
      tester.getSize(paint(_conte)).height,
      moreOrLessEquals(marker, epsilon: 1),
    );
  });

  testWidgets('a row synced on the conte of a cut not stood in: its marker '
      'drags to its other panel, as one step', (tester) async {
    final session = await pump(tester);
    await drag(tester, _riding, -2);
    expect(mirrored(session), {
      0: {
        const FrameId('two-over-0'): {7: _pink},
      },
    });
    session.undo();
    await tester.pumpAndSettle();
    expect(mirrored(session), {
      8: {
        const FrameId('two-over-8'): {1: _pink},
      },
    });
  });

  testWidgets('🗣️I-202: that row\'s marker opens its own window on a double '
      'tap, and its menu\'s Delete takes it off', (tester) async {
    final session = await pump(tester);
    final at = grip(tester, _riding);
    await tester.tapAt(at);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tapAt(at);
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>('block-marker-text-field')),
      findsOneWidget,
      reason: 'the marker\'s window',
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();

    final hand = await tester.startGesture(
      at,
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await tester.pump();
    await hand.up();
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey<String>('press-menu-marker-delete')),
    );
    await tester.pumpAndSettle();
    expect(mirrored(session), isEmpty);
    expect(ribbon(_riding), findsNothing);
  });
}

class _Silent implements Listenable {
  const _Silent();

  @override
  void addListener(VoidCallback listener) {}

  @override
  void removeListener(VoidCallback listener) {}
}
