import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_camera.dart';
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

import '../../helpers/storyboard_host.dart';

/// An S row the rail keeps as it stood ([KeptPiece]) holds its track's
/// band whole — the rows a move of it walks among them — so an S row added
/// to the track over it is one its sound can be carried onto. ↩️(card
/// the-track-band-a-row-takes-part-in-is-one-object, 12-17) Nothing held
/// the band's rows among the kept row's facts: with them left out, the S
/// row stood kept, walking the rows of the track as it was.
///
/// Two S rows, top to bottom S2 · S1, S2's sound on its first two frames;
/// then an S row is added, which goes over them.
const _track = TrackId('t');
const _s1 = LayerId('S1');
const _s2 = LayerId('S2');
const _cell = 30.0;

Layer _sound(LayerId id, int at) => Layer(
  id: id,
  name: id.value,
  kind: LayerKind.se,
  frames: [Frame(id: FrameId('${id.value}-f'), duration: 2, name: id.value)],
  timeline: {
    at: TimelineExposure.drawing(FrameId('${id.value}-f'), length: 2),
  },
);

Project _project() => Project(
  id: const ProjectId('p'),
  name: 'P',
  createdAt: DateTime.utc(2026, 12, 17),
  tracks: [
    Track(
      id: _track,
      name: 'V',
      cuts: [
        Cut(
          id: const CutId('c'),
          name: 'C',
          duration: 24,
          canvasSize: const CanvasSize(width: 64, height: 64),
          camera: CutCamera.empty(),
          layers: [
            Layer(
              id: const LayerId('conte'),
              name: 'Conte',
              kind: LayerKind.storyboard,
              frames: const [],
            ),
          ],
        ),
      ],
      // Slot 0 sits just above the V row: the last is the top.
      seLayers: [_sound(_s1, 10), _sound(_s2, 0)],
    ),
  ],
);

/// The S row of [slot], counted from the V row up.
Finder _row(int slot) =>
    find.byKey(ValueKey<String>('storyboard-se-row-0-${slot + 1}'));

/// [frame]'s column on [strip], half way down it.
Offset _at(WidgetTester tester, Finder strip, int frame) {
  final rect = tester.getRect(strip);
  return Offset(
    rect.left + _cell * frame + _cell / 2,
    rect.top + rect.height / 2,
  );
}

List<int> _sounds(EditorSessionManager s, LayerId id) => s
    .activeTrack
    .seLayers
    .firstWhere((layer) => layer.id == id)
    .timeline
    .keys
    .toList();

void main() {
  testWidgets('🎯a sound carried from a kept S row onto an S row added over '
      'it since lands on that row', (tester) async {
    final s = await pumpStoryboardHost(
      tester,
      _project(),
      surface: const Size(1400, 1200),
      pixelsPerFrame: _cell,
    );

    s.layerStack.addLayerOfKind(LayerKind.se);
    await tester.pumpAndSettle();
    final added = s.activeTrack.seLayers.last.id;
    expect(
      (
        s.activeTrack.seLayers.length,
        tester.getRect(_row(2)).bottom <= tester.getRect(_row(1)).top,
      ),
      (3, true),
      reason: '⛔전제: an S row stands over S2',
    );

    final sweep = await tester.startGesture(
      _at(tester, _row(1), 0),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    await sweep.moveBy(const Offset(_cell, 0));
    await tester.pump();
    await sweep.up();
    await tester.pumpAndSettle();
    expect(s.trackFrameRangeSelection.value, isNotNull, reason: '⛔전제');

    final at = _at(tester, _row(1), 1);
    final carry = await tester.startGesture(
      at,
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    final to = _at(tester, _row(2), 1).dy;
    await carry.moveTo(Offset(at.dx, (at.dy + to) / 2));
    await tester.pump();
    await carry.moveTo(Offset(at.dx, to));
    await tester.pump();
    await carry.up();
    await tester.pumpAndSettle();

    expect(
      [_sounds(s, added), _sounds(s, _s2), _sounds(s, _s1)],
      [
        [0],
        <int>[],
        [10],
      ],
    );
  });
}
