import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_camera.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/pill_subject.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/property_track.dart';
import 'package:anicel/src/models/se_name_tag.dart';
import 'package:anicel/src/models/se_sound.dart';
import 'package:anicel/src/models/storyboard_video_row_name.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/timeline_frame_range.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_camera_row.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/models/track_transform_lane_carrier.dart';
import 'package:anicel/src/models/transform_track.dart';
import 'package:anicel/src/models/working_panel.dart';
import 'package:anicel/src/ui/dialogs/frame_name_conflict_dialog.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/session/cell_verbs.dart';
import 'package:anicel/src/ui/session/lane_verbs.dart';
import 'package:anicel/src/ui/text/app_strings.dart' show AppText;
import 'package:anicel/src/ui/timeline/effect_lane_policy.dart'
    show effectLaneId;
import 'package:anicel/src/ui/timeline/instance_editor_commands.dart'
    show editActiveInstance;
import 'package:anicel/src/ui/timeline/se_name_tag_lane_policy.dart';
import 'package:anicel/src/ui/timeline/se_sound_lane_policy.dart';
import 'package:anicel/src/ui/timeline/toolbar_panel_context.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/conte_track_fixture.dart';
import '../../helpers/pill_row_clipboard.dart';
import '../../helpers/reference_to.dart';

/// 🗣️유저 2026-12-22: 「지금 프레임블록은 링크독립으로 해당블록만 이름없애는거
/// 가능한데 키(카메라의 키나 fx의 키 등)는 독립버튼 작동안되거든? 같은 규칙으로
/// 작동하게하자」.
///
/// A key's NAME is its link (「same name, same value」), so 링크 독립 un-names
/// it: the key pressed alone, its value and its sides as they were, in one
/// undo — and, as a block's, only where the name is also held OUTSIDE what
/// the press covers.
const _cut = CutId('cut');
const _track = TrackId('track');
const _cel = LayerId('cel');
const _camera = LayerId('camera');
const _se = LayerId('se');
const _effect = EffectId('e1');
final _v = trackTransformLaneCarrierId(_track);
final _blur = effectLaneId(_effect, 'blurriness');

/// N at 2 and 8, M at 11 and 14, and at 5 a name nobody else holds. N's
/// keys hold, so that a side un-named with its key would show.
PropertyTrack<T> _named<T>(T n, T solo, T m) => PropertyTrack<T>(
  keys: {
    2: PropertyKey<T>(n, outgoing: KeyExit.hold, name: 'N'),
    5: PropertyKey<T>(solo, name: 'solo'),
    8: PropertyKey<T>(n, outgoing: KeyExit.hold, name: 'N'),
    11: PropertyKey<T>(m, name: 'M'),
    14: PropertyKey<T>(m, name: 'M'),
  },
);

final _points = _named(
  CanvasPoint(x: 1, y: 2),
  CanvasPoint(x: 3, y: 4),
  CanvasPoint(x: 5, y: 6),
);

LayerEffect _blurOf(PropertyTrack<double> track) => LayerEffect(
  id: _effect,
  kind: EffectKind.blur,
  parameters: {'blurriness': EffectParameter(track: track)},
);

/// The cel is shown at 0 and again at 6.
Project _project() => Project(
  id: const ProjectId('keys'),
  name: 'Keys',
  createdAt: DateTime.utc(2026, 12, 22),
  tracks: [
    Track(
      id: _track,
      name: 'V',
      effects: [_blurOf(_named(1, 2, 3))],
      cuts: [
        Cut(
          id: _cut,
          name: '1',
          duration: 24,
          canvasSize: const CanvasSize(width: 32, height: 32),
          camera: CutCamera.fromTrack(
            TransformTrack.empty().copyWith(position: _points),
          ),
          layers: [
            Layer(
              id: _cel,
              name: 'A',
              frames: [Frame(id: const FrameId('f'), duration: 1, name: '1')],
              timeline: {
                0: const TimelineExposure.drawing(FrameId('f'), length: 3),
                6: const TimelineExposure.drawing(FrameId('f'), length: 3),
              },
              transformTrack: TransformTrack.empty().copyWith(
                rotation: _named(10, 20, 30),
              ),
              effects: [_blurOf(_named(4, 5, 6))],
              mediaReference: referenceTo('media/a.png').copyWith(
                fx: TransformTrack.empty().copyWith(position: _points),
              ),
            ),
            Layer(
              id: _camera,
              name: 'Camera',
              kind: LayerKind.camera,
              frames: const [],
              timeline: const {},
            ),
          ],
        ),
      ],
      seLayers: [
        Layer(
          id: _se,
          name: 'S1',
          kind: LayerKind.se,
          frames: const [],
          timeline: const {},
          transformTrack: TransformTrack.empty().copyWith(position: _points),
          effects: [_blurOf(_named(7, 8, 9))],
          seNameTag: SeNameTag(
            track: SeNameTagTrack(fontSize: _named(10, 11, 12)),
          ),
          seSound: SeSound(volume: _named(0.1, 0.2, 0.3)),
        ),
      ],
    ),
  ],
);

typedef _Lane = ({
  LayerId row,
  String laneId,
  PropertyTrack<Object?> Function(EditorSessionManager s) read,
});

Track _trackOf(EditorSessionManager s) =>
    s.repository.requireProject().tracks.single;

PropertyTrack<Object?> _blurIn(List<LayerEffect> effects) =>
    effects.single.parameters['blurriness']!.track;

/// Every home a named key lives in ([rowLaneHomes]), on every kind of row
/// that has one.
final Map<String, _Lane> _lanes = {
  'a layer\'s transform': (
    row: _cel,
    laneId: 'rotation',
    read: (s) => s.layerById(_cel)!.transformTrack.rotation,
  ),
  'a layer\'s fx': (
    row: _cel,
    laneId: _blur,
    read: (s) => _blurIn(s.layerById(_cel)!.effects),
  ),
  'a reference\'s fx': (
    row: _cel,
    laneId: 'reference:position',
    read: (s) => s.layerById(_cel)!.mediaReference!.fx.position,
  ),
  'the camera': (
    row: _camera,
    laneId: 'position',
    read: (s) => _trackOf(s).cuts.single.camera.track.position,
  ),
  'an S row\'s transform': (
    row: _se,
    laneId: 'position',
    read: (s) => _trackOf(s).seLayers.single.transformTrack.position,
  ),
  'an S row\'s fx': (
    row: _se,
    laneId: _blur,
    read: (s) => _blurIn(_trackOf(s).seLayers.single.effects),
  ),
  'a name tag': (
    row: _se,
    laneId: seNameTagSizeLaneId,
    read: (s) => _trackOf(s).seLayers.single.seNameTag!.track!.fontSize,
  ),
  'a sound': (
    row: _se,
    laneId: seSoundVolumeLaneId,
    read: (s) => _trackOf(s).seLayers.single.seSound.volume,
  ),
  'the V row\'s fx': (
    row: _v,
    laneId: _blur,
    read: (s) => _blurIn(_trackOf(s).effects),
  ),
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  EditorSessionManager session([Project? project]) {
    final s = EditorSessionManager(initialProject: project ?? _project());
    addTearDown(s.dispose);
    return s;
  }

  // The collaborators by their OWN types, so the mutation runner names this
  // file as their witness.
  LaneVerbs lanesOf(EditorSessionManager s) => s.laneVerbs;
  CellVerbs cellsOf(EditorSessionManager s) => s.cells;

  void sweep(EditorSessionManager s, _Lane lane, int start, int endExclusive) {
    s.laneRangeSelection.value = TimelineLaneSelection(
      layerId: lane.row,
      laneId: lane.laneId,
      startIndex: start,
      endIndexExclusive: endExclusive,
    );
  }

  /// [keys] with those at [frames] un-named, and nothing else of them.
  Map<int, PropertyKey<Object?>> unnamed(
    Map<int, PropertyKey<Object?>> keys,
    Set<int> frames,
  ) => {
    for (final MapEntry(key: frame, value: key) in keys.entries)
      frame: frames.contains(frame) ? key.copyWith(name: () => null) : key,
  };

  final panels = <String, ToolbarPanelContext Function(EditorSessionManager)>{
    'the timeline': TimelineToolbarPanelContext.new,
    'the conte panel': StoryboardToolbarPanelContext.new,
  };

  for (final MapEntry(key: where, value: lane) in _lanes.entries) {
    group('on $where', () {
      for (final MapEntry(key: panel, value: pillOf) in panels.entries) {
        test('a key swept on $panel leaves its link — un-named, its value '
            'and its hold its own, the other key and the other names as they '
            'were, one undo', () {
          final s = session();
          final before = lane.read(s).keys;
          sweep(s, lane, 2, 3);
          final pill = pillOf(s);
          expect(pill.canUnlink, isTrue);
          final steps = s.historyManager.undoCount;

          pill.unlink();

          expect(lane.read(s).keys, unnamed(before, {2}));
          expect(s.historyManager.undoCount, steps + 1);
          expect(pill.canUnlink, isFalse, reason: 'it is linked no more');
          s.undo();
          expect(lane.read(s).keys, before);
        });
      }

      test('only a name held outside the sweep is a link to leave: one nobody '
          'else holds keeps its name, and so do two swept together', () {
        final s = session();
        final pill = TimelineToolbarPanelContext(s);
        final before = lane.read(s).keys;
        final steps = s.historyManager.undoCount;
        for (final (start, end) in [(5, 6), (2, 9)]) {
          sweep(s, lane, start, end);
          expect(pill.canUnlink, isFalse, reason: '$start..$end');
          pill.unlink();
        }
        expect(lane.read(s).keys, before);
        expect(s.historyManager.undoCount, steps);

        sweep(s, lane, 2, 12);
        expect(pill.canUnlink, isTrue, reason: 'M is held at 14 too');
        pill.unlink();
        expect(lane.read(s).keys, unnamed(before, {11}));
      });

      test('given the name again it links again: the name is asked about, and '
          'joining takes its value', () {
        final s = session();
        final lanes = lanesOf(s);
        sweep(s, lane, 2, 3);
        TimelineToolbarPanelContext(s).unlink();

        expect(lanes.setLaneKeyNamesForSelection('N'), isTrue);
        lanes.linkLaneKeyNamesForSelection('N');

        expect(lane.read(s).keys[2], lane.read(s).keys[8]);
        expect(TimelineToolbarPanelContext(s).canUnlink, isTrue);
      });
    });
  }

  group('stood on, with nothing selected', () {
    test('on the timeline the key under the playhead leaves its link', () {
      final s = session();
      final lane = _lanes['a layer\'s fx']!;
      final before = lane.read(s).keys;
      s.standOnRow(LaneRowAddress(lane.row, lane.laneId), frameIndex: 8);
      final pill = TimelineToolbarPanelContext(s);
      expect(s.unlinkSubject, PillSubject.cells);

      pill.unlink();

      expect(lane.read(s).keys, unnamed(before, {8}));
      s.standOnRow(LaneRowAddress(lane.row, lane.laneId), frameIndex: 9);
      expect(pill.canUnlink, isFalse, reason: 'no key under the playhead');
    });

    test('the camera row is its header: the key under the playhead', () {
      final s = session();
      final lane = _lanes['the camera']!;
      final before = lane.read(s).keys;
      s.standOnRow(const LayerRowAddress(_camera), frameIndex: 8);

      TimelineToolbarPanelContext(s).unlink();

      expect(lane.read(s).keys, unnamed(before, {8}));
    });

    test('on the conte panel\'s camera row, the camera\'s', () {
      final s = session();
      final lane = _lanes['the camera']!;
      final before = lane.read(s).keys;
      s.standOnRow(
        LayerRowAddress(trackCameraRowId(_track)),
        panel: WorkingPanel.storyboard,
        globalFrameIndex: 8,
      );
      final pill = StoryboardToolbarPanelContext(s);
      expect(pill.canUnlink, isTrue);

      pill.unlink();

      expect(lane.read(s).keys, unnamed(before, {8}));
    });

    for (final where in ['a name tag', 'a sound', 'the V row\'s fx']) {
      test('on the conte panel, on $where', () {
        final s = session();
        final lane = _lanes[where]!;
        final before = lane.read(s).keys;
        s.standOnRow(
          LaneRowAddress(lane.row, lane.laneId),
          panel: WorkingPanel.storyboard,
          globalFrameIndex: 8,
        );
        final pill = StoryboardToolbarPanelContext(s);
        expect(pill.canUnlink, isTrue);

        pill.unlink();

        expect(lane.read(s).keys, unnamed(before, {8}));
      });
    }

    test('⛔rows selected in the timeline are no press of the conte panel\'s: '
        'the lane stood on there answers for its keys', () {
      final s = session();
      final lane = _lanes['a sound']!;
      final before = lane.read(s).keys;
      s.selectLayer(_cel);
      linkDuplicateActiveRow(s);
      s.standOnRow(
        LaneRowAddress(lane.row, lane.laneId),
        panel: WorkingPanel.storyboard,
        globalFrameIndex: 8,
      );
      s.rowSelectionVerbs.beginRowSelection(const LayerRowAddress(_cel));
      expect(s.unlinkSubject, PillSubject.layers, reason: '⛔전제');
      final pill = StoryboardToolbarPanelContext(s);
      expect(pill.canUnlink, isTrue);

      pill.unlink();

      expect(lane.read(s).keys, unnamed(before, {8}));
      expect(s.layerVerbs.isLayerLinked(_cel), isTrue);
    });

    test('a lane stood on in the timeline is the conte panel\'s where its '
        'rail shows that lane — of a row of the cut, the rail stands on the '
        'cut', () {
      final s = session();
      for (final (where, onTheConte) in [
        ('a sound', isTrue),
        ('a layer\'s fx', isFalse),
      ]) {
        final lane = _lanes[where]!;
        s.standOnRow(LaneRowAddress(lane.row, lane.laneId), frameIndex: 8);
        expect(TimelineToolbarPanelContext(s).canUnlink, isTrue);
        expect(StoryboardToolbarPanelContext(s).canUnlink, onTheConte);
      }
    });
  });

  group('a band over cells and keys', () {
    void band(EditorSessionManager s, List<TimelineRowAddress> rows) =>
        s.updateFrameRangeSelectionDrag(
          layerId: _cel,
          anchorIndex: 0,
          headIndex: 2,
          spanRows: rows,
        );

    for (final MapEntry(key: panel, value: pillOf) in panels.entries) {
      test('on $panel takes both out of their links — one undo', () {
        final s = session();
        final lane = _lanes['a layer\'s fx']!;
        final before = lane.read(s).keys;
        band(s, [
          const LayerRowAddress(_cel),
          LaneRowAddress(_cel, _blur),
        ]);
        expect(cellsOf(s).canUnlinkCells, isTrue);
        final pill = pillOf(s);
        expect(pill.drawingsUnlinked, hasLength(1), reason: 'the wait\'s');
        final steps = s.historyManager.undoCount;

        pill.unlink();

        final row = s.layerById(_cel)!;
        expect(row.timeline[0]!.frameId, isNot(const FrameId('f')));
        expect(row.timeline[6]!.frameId, const FrameId('f'));
        expect(lane.read(s).keys, unnamed(before, {2}));
        expect(s.historyManager.undoCount, steps + 1);
        s.undo();
        expect(s.layerById(_cel)!.timeline[0]!.frameId, const FrameId('f'));
        expect(lane.read(s).keys, before);
      });
    }

    test('⛔a track\'s band over an S row\'s cells holds no link of the conte '
        'panel\'s: the linked block under the timeline\'s playhead stays', () {
      final s = session();
      s.selectLayer(_cel);
      s.selectFrameIndex(0);
      s.updateTrackRowRangeSelectionByFrame(
        layerId: _se,
        anchorGlobalFrame: 0,
        headGlobalFrame: 2,
        anchorRow: const LayerRowAddress(_se),
        spanRows: const [LayerRowAddress(_se)],
      );
      final pill = StoryboardToolbarPanelContext(s);

      expect(pill.canUnlink, isFalse);
      pill.unlink();

      expect(s.layerById(_cel)!.timeline[0]!.frameId, const FrameId('f'));
    });

    test('over the cells alone, the keys keep their names', () {
      final s = session();
      final lane = _lanes['a layer\'s fx']!;
      final before = lane.read(s).keys;
      band(s, const [LayerRowAddress(_cel)]);

      TimelineToolbarPanelContext(s).unlink();

      expect(
        s.layerById(_cel)!.timeline[0]!.frameId,
        isNot(const FrameId('f')),
      );
      expect(lane.read(s).keys, before);
    });

    test('two linked rows under one band leave each other, whichever is '
        'written first', () {
      final s = session();
      s.selectLayer(_cel);
      linkDuplicateActiveRow(s);
      final rows = [
        for (final layer in s.layers)
          if (layer.kind == LayerKind.animation) layer.id,
      ];
      expect(rows, hasLength(2), reason: '⛔전제');
      for (final row in rows) {
        s.laneVerbs.updateLayerTransformTrack(
          row,
          TransformTrack.empty().copyWith(
            rotation: PropertyTrack<double>(
              keys: {2: const PropertyKey(7, name: 'K')},
            ),
          ),
        );
      }
      s.updateFrameRangeSelectionDrag(
        layerId: rows.first,
        anchorIndex: 2,
        headIndex: 2,
        spanRows: [for (final row in rows) LaneRowAddress(row, 'rotation')],
      );

      TimelineToolbarPanelContext(s).unlink();

      for (final row in rows) {
        expect(
          s.layerById(row)!.transformTrack.rotation.keys,
          {2: const PropertyKey<double>(7)},
          reason: '$row',
        );
      }
    });

    for (final MapEntry(key: panel, value: pillOf) in panels.entries) {
      test('⛔a track\'s band over a lane is the press on $panel: the linked '
          'block under the timeline\'s playhead stays', () {
        final s = session();
        final lane = _lanes['a sound']!;
        final before = lane.read(s).keys;
        s.selectLayer(_cel);
        s.selectFrameIndex(0);
        expect(s.unlinkSubject, PillSubject.cells, reason: '⛔전제: 칸도 링크다');
        s.updateTrackRowRangeSelectionByFrame(
          layerId: _se,
          anchorGlobalFrame: 0,
          headGlobalFrame: 2,
          anchorRow: LaneRowAddress(_se, lane.laneId),
          spanRows: [LaneRowAddress(_se, lane.laneId)],
        );

        final pill = pillOf(s);
        expect(pill.canUnlink, isTrue);
        pill.unlink();

        expect(lane.read(s).keys, unnamed(before, {2}));
        expect(s.layerById(_cel)!.timeline[0]!.frameId, const FrameId('f'));
      });
    }
  });

  test('a lane range on the conte panel is the press, not the linked cut '
      'under the cursor', () {
    final s = session();
    s.cutVerbs.createLinkedCutFromActiveCut();
    s.selectTrackRow(_track);
    final pill = StoryboardToolbarPanelContext(s);
    expect(pill.canUnlink, isTrue, reason: '⛔전제: the cut is linked');
    final cut = s.requireActiveCut.id;
    expect(s.cutVerbs.cutIsLinked(cut), isTrue);
    final before = _blurIn(_trackOf(s).effects).keys;

    sweep(s, _lanes['the V row\'s fx']!, 2, 3);
    s.selectTrackRow(_track);
    sweep(s, _lanes['the V row\'s fx']!, 2, 3);
    pill.unlink();

    expect(_blurIn(_trackOf(s).effects).keys, unnamed(before, {2}));
    expect(s.cutVerbs.cutIsLinked(cut), isTrue);
  });

  group('across cuts', () {
    /// The row of [cutId] linked to [_cel], keyed alone at frame 0.
    Layer rowIn(EditorSessionManager s, CutId cutId) => _trackOf(s).cuts
        .singleWhere((cut) => cut.id == cutId)
        .layers
        .firstWhere((layer) => layer.kind == LayerKind.animation);

    for (final (what, laneId, write, read) in [
      (
        'transform',
        'rotation',
        (EditorSessionManager s, LayerId row, double value, String? name) =>
            s.laneVerbs.updateLayerTransformTrack(
              row,
              TransformTrack.empty().copyWith(
                rotation: PropertyTrack<double>(
                  keys: {0: PropertyKey(value, name: name)},
                ),
              ),
            ),
        (Layer row) => row.transformTrack.rotation.keys[0]!,
      ),
      (
        'fx',
        _blur,
        (EditorSessionManager s, LayerId row, double value, String? name) =>
            s.effectsAndFx.updateLayerEffects(row, [
              _blurOf(
                PropertyTrack<double>(
                  keys: {0: PropertyKey(value, name: name)},
                ),
              ),
            ]),
        (Layer row) =>
            row.effects.single.parameters['blurriness']!.track.keys[0]!,
      ),
    ]) {
      test('a $what key linked to a 겸용 cut\'s leaves it: the other keeps '
          'the name, and a value given either crosses no more', () {
        final s = session();
        final source = s.requireActiveCut.id;
        s.cutVerbs.createLinkedCutFromActiveCut();
        final linked = s.requireActiveCut.id;
        write(s, rowIn(s, linked).id, 3, null);
        s.selectCut(source);
        write(s, rowIn(s, source).id, 5, 'A');
        s.selectCut(linked);
        s.standOnRow(
          LaneRowAddress(rowIn(s, linked).id, laneId),
          frameIndex: 0,
        );
        final pill = TimelineToolbarPanelContext(s);
        expect(pill.canUnlink, isFalse, reason: 'it goes by no name yet');
        s.laneVerbs.linkLaneKeyNamesForSelection('A');
        expect(read(rowIn(s, linked)).value, 5.0, reason: '⛔전제: joined');

        expect(pill.canUnlink, isTrue);
        pill.unlink();

        expect(read(rowIn(s, linked)), const PropertyKey<double>(5));
        expect(read(rowIn(s, source)).name, 'A');
        s.selectCut(source);
        write(s, rowIn(s, source).id, 9, 'A');
        expect(read(rowIn(s, linked)).value, 5.0);
      });

      test('⛔in a 동기컷 the key is itself in both cuts: alone it is linked '
          'to nothing, and its own name is free to it — two of a row are, '
          'and one leaves in both', () {
        final s = session(conteTrackProject());
        s.selectGlobalFrame(1);
        s.selectTrackRow(conteTrackId);
        StoryboardToolbarPanelContext(s).copyFrame();
        s.timelineVerbs.addTimeline();
        StoryboardToolbarPanelContext(s).pasteLinkedFrame();
        s.clearFrameRangeSelection();
        final project = s.repository.requireProject();
        final made = project.tracks.single.cuts.last;
        expect(project.linkRegistry.syncOf(made.id), isNotNull, reason: '⛔전제');
        s.selectCut(made.id);
        final row = made.layers.first.id;
        write(s, row, 3, 'K');
        s.standOnRow(LaneRowAddress(row, laneId), frameIndex: 0);
        final pill = TimelineToolbarPanelContext(s);

        expect(pill.canUnlink, isFalse);
        expect(lanesOf(s).setLaneKeyNamesForSelection('K'), isFalse);

        s.laneVerbs.createLaneKeysForSelection(
          TimelineLaneSelection(
            layerId: row,
            laneId: laneId,
            startIndex: 4,
            endIndexExclusive: 5,
          ),
        );
        s.standOnRow(LaneRowAddress(row, laneId), frameIndex: 4);
        s.laneVerbs.linkLaneKeyNamesForSelection('K');
        s.standOnRow(LaneRowAddress(row, laneId), frameIndex: 0);
        expect(pill.canUnlink, isTrue, reason: 'the key at 4 holds K too');
        pill.unlink();

        final cuts = [
          for (final timeline in s.repository.requireProject().timelines)
            for (final track in timeline.tracks)
              for (final cut in track.cuts)
                if (project.linkRegistry.syncOf(made.id)!.cuts.contains(cut.id))
                  cut,
        ];
        expect(cuts, hasLength(2), reason: '⛔전제');
        for (final cut in cuts) {
          expect(read(cut.layers.first).name, isNull, reason: '${cut.id}');
        }
      });
    }

    test('the camera\'s, too', () {
      final s = session();
      final source = s.requireActiveCut.id;
      s.cutVerbs.createLinkedCutFromActiveCut();
      final linked = s.requireActiveCut;
      final camera = linked.layers.cameraLayer!.id;
      s.camera.updateCameraTrack(
        camera,
        TransformTrack.empty().copyWith(
          position: PropertyTrack<CanvasPoint>(
            keys: {0: PropertyKey(CanvasPoint(x: 0, y: 0))},
          ),
        ),
      );
      s.standOnRow(LaneRowAddress(camera, 'position'), frameIndex: 0);
      s.laneVerbs.linkLaneKeyNamesForSelection('solo');
      PropertyKey<CanvasPoint> keyIn(CutId cutId, int frame) => _trackOf(s)
          .cuts
          .singleWhere((cut) => cut.id == cutId)
          .camera
          .track
          .position
          .keys[frame]!;
      expect(keyIn(linked.id, 0).value, CanvasPoint(x: 3, y: 4));

      TimelineToolbarPanelContext(s).unlink();

      expect(keyIn(linked.id, 0).name, isNull);
      expect(keyIn(linked.id, 0).value, CanvasPoint(x: 3, y: 4));
      expect(keyIn(source, 5).name, 'solo');
    });
  });

  // The names of an fx key on a track's own row: that row is in no cut, and
  // the search for who holds the name threw on it.
  for (final where in ['an S row\'s fx', 'the V row\'s fx']) {
    test('a key of $where takes a name — and one held there is asked about',
        () {
      final s = session();
      final lane = _lanes[where]!;
      sweep(s, lane, 5, 6);
      expect(lanesOf(s).setLaneKeyNamesForSelection('fresh'), isFalse);
      expect(lane.read(s).keys[5]!.name, 'fresh');
      expect(lanesOf(s).setLaneKeyNamesForSelection('M'), isTrue);
    });
  }

  // 검증/서피스 2026-12-22: the window read 「링크할 프레임 (0)」 over a key of
  // the V row — it looked for the row among the layers.
  for (final MapEntry(key: where, value: lane) in _lanes.entries) {
    testWidgets('the link window over a key of $where says the row the key '
        'is on, in the keys\' words', (tester) async {
      final s = session();
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => editActiveInstance(context, s),
              child: const Text('edit'),
            ),
          ),
        ),
      );
      sweep(s, lane, 5, 6);
      await tester.tap(find.text('edit'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey<String>('rename-frame-text-field')),
        'M',
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('rename-frame-ok-button')),
      );
      await tester.pumpAndSettle();

      final window = tester.widget<FrameNameConflictDialog>(
        find.byType(FrameNameConflictDialog),
      );
      expect(window.subject, LinkSubject.keys);
      expect(window.targets, [
        switch (lane.row) {
          _cel => '1 · A',
          _camera => '1 · Camera',
          _se => 'V · S1',
          _ => storyboardVideoRowName(0),
        },
      ]);
      expect(find.text(AppText.strings.keyNameConflictBody), findsOneWidget);
    });
  }
}
