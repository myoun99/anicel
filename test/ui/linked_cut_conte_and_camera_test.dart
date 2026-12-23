import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/camera_pose.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/property_track.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/models/transform_track.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';

/// 겸용컷 — the CONTE row and the CAMERA row link too (F-84, 유저
/// 2026-09-11: 「확인말한거 그대로 맞아. 내가 원하던게 그거야. 그리고 겸용컷
/// 지금 카메라레이어가 없네」). A cut holds one of each, so they pair by kind;
/// the conte row shares its pictures like any drawing row, and the camera
/// keeps the transform law — lanes each cut's own, a NAMED key one value
/// across the group (「트랜스폼이나 카메라나 똑같으니까 법 싹 하나로
/// 통일해줘」).
void main() {
  late EditorSessionManager session;

  setUp(() {
    session = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(session.dispose);
  });

  Cut cutById(CutId cutId) =>
      session.activeTrack.cuts.firstWhere((cut) => cut.id == cutId);

  List<Layer> rowsOf(CutId cutId, LayerKind kind) => [
    for (final layer in cutById(cutId).layers)
      if (layer.kind == kind) layer,
  ];

  Layer cameraOf(CutId cutId) => rowsOf(cutId, LayerKind.camera).single;

  CanvasPoint cameraAt(CutId cutId, int frame) =>
      cutById(cutId).camera.track.position.keyAt(frame)!.value;

  /// Keys [cutId]'s camera position at [points] (frame → point), named as
  /// [names] says, standing in that cut.
  void keyCameraIn(
    CutId cutId,
    Map<int, CanvasPoint> points, {
    Map<int, String> names = const {},
  }) {
    session.selectCut(cutId);
    var position = PropertyTrack<CanvasPoint>();
    for (final MapEntry(key: frame, value: point) in points.entries) {
      position = position.withKey(frame, point);
    }
    for (final MapEntry(key: frame, value: name) in names.entries) {
      position = position.withKeyName(frame, name);
    }
    session.camera.updateCameraTrack(
      cameraOf(cutId).id,
      TransformTrack.empty().copyWith(position: position),
    );
  }

  /// [cutId]'s camera key at [frame] JOINS the name [name] its 겸용 sibling
  /// holds — taking the value the name holds.
  void joinName(CutId cutId, int frame, String name) {
    session.selectCut(cutId);
    session.standOnRow(
      LaneRowAddress(cameraOf(cutId).id, 'position'),
      frameIndex: frame,
    );
    session.laneVerbs.linkLaneKeyNamesForSelection(name);
  }

  /// Makes the active cut 겸용 with a fresh sibling (which becomes active).
  ({CutId source, CutId linked}) makeLinkedPair() {
    final source = session.requireActiveCut.id;
    session.cutVerbs.createLinkedCutFromActiveCut();
    return (source: source, linked: session.requireActiveCut.id);
  }

  test("a 겸용 cut gets a CAMERA row — a linked copy of the source's — and "
      'an EMPTY camera: its keys stay behind', () {
    final source = session.requireActiveCut.id;
    keyCameraIn(source, {
      0: CanvasPoint(x: 0, y: 0),
      6: CanvasPoint(x: 60, y: 0),
    });

    final pair = makeLinkedPair();

    expect(
      rowsOf(pair.linked, LayerKind.camera),
      hasLength(1),
      reason: 'the 겸용 cut has its camera row',
    );
    expect(
      session.layerVerbs.isLayerLinked(cameraOf(pair.linked).id),
      isTrue,
      reason: "linked to the source's — one camera, two uses",
    );
    // 🗣️유저 2026-10-09 (I-73-camera-row-Q6): 「겸용컷이 키를 복사하는게
    // 의도한게아님. 겸용컷은 소재는 링크되도 타임라인은 초기화되어야하는건데」.
    expect(
      cutById(pair.linked).camera.track.isEmpty,
      isTrue,
      reason: 'the timeline starts empty, the camera\'s too',
    );
    expect(
      cutById(pair.source).camera.track.position.keys.keys,
      [0, 6],
      reason: 'the source keeps its own',
    );
  });

  test('a NAMED camera key moved in one cut moves in its 겸용 sibling — an '
      "unnamed one stays each cut's own, and one undo takes both", () {
    final pair = makeLinkedPair();
    keyCameraIn(
      pair.source,
      {0: CanvasPoint(x: 0, y: 0), 6: CanvasPoint(x: 60, y: 0)},
      names: {0: 'A'},
    );
    keyCameraIn(pair.linked, {
      0: CanvasPoint(x: 1, y: 1),
      6: CanvasPoint(x: 60, y: 0),
    });
    joinName(pair.linked, 0, 'A');
    expect(cameraAt(pair.linked, 0), CanvasPoint(x: 0, y: 0), reason: 'joined');

    session.selectCut(pair.source);
    final track = cutById(pair.source).camera.track;
    session.camera.updateCameraTrack(
      cameraOf(pair.source).id,
      track.copyWith(
        position: track.position
            .withKey(0, CanvasPoint(x: 5, y: 5))
            .withKey(6, CanvasPoint(x: 70, y: 0)),
      ),
    );

    expect(
      cameraAt(pair.linked, 0),
      CanvasPoint(x: 5, y: 5),
      reason: 'same name, same value',
    );
    expect(
      cameraAt(pair.linked, 6),
      CanvasPoint(x: 60, y: 0),
      reason: "an unnamed key is that cut's own lane",
    );

    session.undo();
    expect(cameraAt(pair.source, 0), CanvasPoint(x: 0, y: 0));
    expect(
      cameraAt(pair.linked, 0),
      CanvasPoint(x: 0, y: 0),
      reason: 'one undo step for the whole group',
    );
  });

  test("a camera lane's names span the 겸용 group: a name held only in the "
      'sibling is TAKEN here, and joining adopts its value', () {
    final pair = makeLinkedPair();
    keyCameraIn(pair.source, {0: CanvasPoint(x: 0, y: 0)});
    // The linked cut keys its own, unnamed key — nothing crosses.
    keyCameraIn(pair.linked, {0: CanvasPoint(x: 9, y: 9)});
    expect(cameraAt(pair.source, 0), CanvasPoint(x: 0, y: 0));

    void standOnKey(CutId cutId) {
      session.selectCut(cutId);
      session.standOnRow(
        LaneRowAddress(cameraOf(cutId).id, 'position'),
        frameIndex: 0,
      );
    }

    standOnKey(pair.source);
    expect(session.laneVerbs.setLaneKeyNamesForSelection('B'), isFalse);

    standOnKey(pair.linked);
    expect(
      session.laneVerbs.setLaneKeyNamesForSelection('B'),
      isTrue,
      reason: "held by the sibling's camera — the group is one naming space",
    );
    expect(
      cutById(pair.linked).camera.track.position.keyAt(0)!.name,
      isNull,
      reason: 'a collision writes nothing',
    );

    session.laneVerbs.linkLaneKeyNamesForSelection('B');
    final joined = cutById(pair.linked).camera.track.position.keyAt(0)!;
    expect(joined.name, 'B');
    expect(
      joined.value,
      CanvasPoint(x: 0, y: 0),
      reason: 'joining ADOPTS the value the name holds',
    );
  });

  test('a canvas pose write keeps the key HOLD — and the 겸용 sibling '
      'follows in value AND type', () {
    final pair = makeLinkedPair();
    keyCameraIn(pair.source, {0: CanvasPoint(x: 0, y: 0)}, names: {0: 'A'});
    session.standOnRow(
      LaneRowAddress(cameraOf(pair.source).id, 'position'),
      frameIndex: 0,
    );
    session.laneVerbs.setLaneKeyTypeForSelection(
      const KeyTypePick(sides: KeySidesEdit.hold),
    );
    keyCameraIn(pair.linked, {0: CanvasPoint(x: 1, y: 1)});
    joinName(pair.linked, 0, 'A');

    // The canvas gizmo's write: a POSE at the playhead, no type in hand.
    session.selectCut(pair.source);
    session.camera.setCameraKeyframeAtCurrentFrame(
      CameraPose(center: CanvasPoint(x: 12, y: 12), scale: 1),
    );

    PropertyKey<CanvasPoint> keyOf(CutId cutId) =>
        cutById(cutId).camera.track.position.keyAt(0)!;
    expect(
      keyOf(pair.source).outgoing,
      KeyExit.hold,
      reason: '「홀드인상태서 … 값 바꾸면 홀드가 리니어로 돌아와」 — no longer',
    );
    expect(keyOf(pair.linked).value, CanvasPoint(x: 12, y: 12));
    expect(
      keyOf(pair.linked).outgoing,
      KeyExit.hold,
      reason: 'the sibling holds the same key, type included',
    );
  });

  test('the TYPE alone crosses the 겸용 group on a named key', () {
    final pair = makeLinkedPair();
    keyCameraIn(pair.source, {0: CanvasPoint(x: 0, y: 0)}, names: {0: 'A'});
    keyCameraIn(pair.linked, {0: CanvasPoint(x: 1, y: 1)});
    joinName(pair.linked, 0, 'A');

    session.standOnRow(
      LaneRowAddress(cameraOf(pair.linked).id, 'position'),
      frameIndex: 0,
    );
    session.laneVerbs.setLaneKeyTypeForSelection(
      const KeyTypePick(sides: KeySidesEdit.hold),
    );

    expect(
      cutById(pair.source).camera.track.position.keyAt(0)!.outgoing,
      KeyExit.hold,
      reason: '「겸용컷끼리 홀드/리니어타입 … 싹다링크해야하는데」',
    );
  });

  test('the CONTE row links too — one per cut, the same pictures, and a '
      'fresh panel covering the 겸용 cut', () {
    session.layerStack.addLayerOfKind(LayerKind.storyboard);
    final source = session.requireActiveCut.id;
    final panelsBefore = {
      for (final exposure
          in rowsOf(source, LayerKind.storyboard).single.timeline.values)
        exposure.frameId,
    };

    final pair = makeLinkedPair();

    final conte = rowsOf(pair.linked, LayerKind.storyboard);
    expect(conte, hasLength(1));
    expect(session.layerVerbs.isLayerLinked(conte.single.id), isTrue);
    expect(
      [for (final frame in conte.single.frames) frame.id],
      [
        for (final frame in rowsOf(source, LayerKind.storyboard).single.frames)
          frame.id,
      ],
      reason: 'the pictures are one',
    );
    // ↩️F-99 (유저 2026-09-12): 「겸용컷 생성시 컷1에 콘티레이어가 있을때
    // 컷2에도 컷레이어 존재는 하는데 프레임 블록이 비어있음. 콘티레이어
    // 생성시 기본적으로 프레임 생성되는데 그 법 그대로 재사용/통일」. This
    // pinned the row EMPTY — "the 겸용 cut exposes the shared bank on its
    // own" — and a conte row has no empty cell in its world: it is born
    // covering its cut with a fresh panel, which joins the shared bank.
    final covering = conte.single.timeline;
    expect(covering.keys, [0]);
    expect(covering[0]!.length, cutById(pair.linked).duration);
    expect(panelsBefore, isNot(contains(covering[0]!.frameId)));
  });

  test('a conte row added to a 겸용 cut appears in the sibling that has none '
      '— and a sibling with its own keeps just that one', () {
    final pair = makeLinkedPair();

    session.layerStack.addLayerOfKind(LayerKind.storyboard);
    expect(
      rowsOf(pair.source, LayerKind.storyboard),
      hasLength(1),
      reason: 'existence is shared: the sibling gains the conte row too',
    );

    // Part them: the linked cut's conte row goes its own way, then goes.
    // A row of a 겸용 cut cannot leave alone through 독립시키기 (F-573), so
    // the parting is the command's own — the diverged structure the
    // mirror stands down for, however it came.
    session.cutCommandCoordinator.unlinkLayer(
      cutId: pair.linked,
      layerId: session.activeLayerId!,
    );
    session.layerVerbs.deleteActiveLayer();
    expect(rowsOf(pair.linked, LayerKind.storyboard), isEmpty);
    expect(rowsOf(pair.source, LayerKind.storyboard), hasLength(1));

    session.layerStack.addLayerOfKind(LayerKind.storyboard);
    expect(rowsOf(pair.linked, LayerKind.storyboard), hasLength(1));
    expect(
      rowsOf(pair.source, LayerKind.storyboard),
      hasLength(1),
      reason: 'a cut holds ONE conte row: the sibling with its own keeps it',
    );
  });
}
