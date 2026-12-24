import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/camera_instruction.dart';
import 'package:anicel/src/models/camera_moves.dart';
import 'package:anicel/src/models/camera_pose.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/cut_camera.dart';
import 'package:anicel/src/models/property_track.dart';
import 'package:anicel/src/models/transform_track.dart';

/// 🗣️I-73 ⑤ (유저 2026-10-08): 「이 선 중앙에 카메라 움직임에 따라 지시명도
/// 적을거거든? 상하좌우로만 움직이면 팬, 확대가 있으면 상화좌우 있더라도
/// T.U, 축소면 같은규칙으로 T.B」 — the camera's move over each stretch
/// between two keys, judged by what plays. 🗣️I-89 (유저 2026-10-10):
/// 「그리고 회전은 모아트기준대로 하자」 — the turn alone is 回転, and a
/// move the turn changes along with is written after it. ↩️「3. 회전도
/// PAN으로 인식하도록」(10-08).
void main() {
  CameraPose at(double x, {double scale = 1, double turn = 0}) => CameraPose(
    center: CanvasPoint(x: x, y: 0),
    scale: scale,
    rotationDegrees: turn,
  );

  TransformTrack keyed(Map<int, CameraPose> poses) =>
      CutCamera(keyframes: poses).track;

  test('the frame shrinking is T.U and growing T.B, whatever moves with it — '
      'the turn changing with it says so', () {
    expect(
      cameraMoves(
        keyed({0: at(0), 10: at(0, scale: 0.5), 20: at(50, scale: 0.75, turn: 9)}),
      ),
      [
        (from: 0, to: 10, term: 'tu', turning: false),
        (from: 10, to: 20, term: 'tb', turning: true),
      ],
    );
  });

  test('🎯the position alone is PAN, the turn alone 回転, and the two '
      'together a PAN that turns', () {
    expect(
      cameraMoves(
        keyed({
          0: at(0),
          10: at(30),
          20: at(30, turn: 15),
          30: at(60, turn: 40),
        }),
      ),
      [
        (from: 0, to: 10, term: 'pan', turning: false),
        (from: 10, to: 20, term: cameraTurnTerm, turning: false),
        (from: 20, to: 30, term: 'pan', turning: true),
      ],
    );
  });

  test('a move is written in the glossary\'s words, after 回転 where it '
      'turns — 「回転 T.B」', () {
    final glossary = CameraInstructionSet.standard;
    String word(String term, {bool turning = false}) => cameraMoveWord((
      from: 0,
      to: 1,
      term: term,
      turning: turning,
    ), glossary.defById);

    expect(word('tb'), 'T.B');
    expect(word(cameraTurnTerm), '回転');
    expect(word('tb', turning: true), '回転 T.B');
    expect(word('pan', turning: true), '回転 PAN');
  });

  test('🎯the turn is written 回転 though the list a direction row picks from '
      'holds no turn, and in a vocabulary\'s own word where one does', () {
    // 🗣️I-225-Q1 a (유저 2026-12-15): off the list, on the sheet still.
    expect(CameraInstructionSet.standard.defById(cameraTurnTerm), isNull);
    final named = CameraInstructionSet(
      defs: [
        ...CameraInstructionSet.standard.defs,
        const CameraInstructionDef(
          id: cameraTurnTerm,
          name: 'ROT',
          iconKey: 'rotate',
        ),
      ],
    );
    String word(CameraInstructionSet glossary, {bool turning = false}) =>
        cameraMoveWord((
          from: 0,
          to: 1,
          term: turning ? 'tu' : cameraTurnTerm,
          turning: turning,
        ), glossary.defById);

    expect(word(CameraInstructionSet.standard), '回転');
    expect(word(CameraInstructionSet.standard, turning: true), '回転 T.U');
    expect(word(named), 'ROT');
    expect(word(named, turning: true), 'ROT T.U');
  });

  test('a stretch that does not move has no term — only its line', () {
    expect(cameraMoves(keyed({0: at(5), 10: at(5), 20: at(9)})), [
      (from: 10, to: 20, term: 'pan', turning: false),
    ]);
    expect(cameraMoves(keyed({4: at(5)})), isEmpty, reason: 'one key');
  });

  test('🚨judged by what plays: after a HOLD key the camera jumps to the next '
      'one, it does not move', () {
    final track = keyed({0: at(0), 10: at(40), 20: at(80)});
    final held = track.copyWith(
      position: PropertyTrack(
        keys: {
          for (final MapEntry(key: frame, value: key)
              in track.position.keys.entries)
            frame: frame == 0
                ? key.copyWith(outgoing: KeyExit.hold)
                : key,
        },
      ),
    );

    expect(cameraMoves(held), [
      (from: 10, to: 20, term: 'pan', turning: false),
    ]);
  });

  test('…and so does a stretch of one frame: the next key is a cut, not a '
      'move', () {
    expect(cameraMoves(keyed({0: at(0), 1: at(40), 9: at(80)})), [
      (from: 1, to: 9, term: 'pan', turning: false),
    ]);
  });

  // 🗣️I-232-Q1 (유저 2026-12-22): 「이어지면 생략할때 A->C PAN 이런식으로」 ·
  // 유저 2026-12-24: 「이어지면 한 줄로」 — 「방향이 바뀌거나 멈추면 거기서
  // 나뉩니다」.
  group('🎯moves that go on through a key are called once', () {
    List<(int, int, String)> called(TransformTrack track) => [
      for (final move in cameraMovesRunTogether(cameraMoves(track), track))
        (move.from, move.to, '${move.turning ? 'turning ' : ''}${move.term}'),
    ];
    CameraPose place(double x, double y) =>
        CameraPose(center: CanvasPoint(x: x, y: y));

    test('from the first\'s key to the last\'s, however many', () {
      expect(called(keyed({0: at(0), 10: at(30), 20: at(90), 24: at(99)})), [
        (0, 24, 'pan'),
      ]);
      expect(
        called(
          keyed({
            0: at(0),
            10: at(0, scale: 0.8),
            20: at(0, scale: 0.5),
          }),
        ),
        [(0, 20, 'tu')],
      );
      expect(
        called(keyed({0: at(0), 10: at(0, turn: 9), 20: at(0, turn: 40)})),
        [(0, 20, cameraTurnTerm)],
      );
    });

    test('⛔another term is another move, and a stop parts two', () {
      expect(
        called(
          keyed({
            0: at(0),
            10: at(0, scale: 0.5),
            20: at(0, scale: 0.8),
            30: at(40, scale: 0.8),
          }),
        ),
        [(0, 10, 'tu'), (10, 20, 'tb'), (20, 30, 'pan')],
      );
      expect(called(keyed({0: at(0), 10: at(30), 14: at(30), 20: at(90)})), [
        (0, 10, 'pan'),
        (14, 20, 'pan'),
      ]);
    });

    test('⛔a pan that turns back is two, and so is one round a corner', () {
      expect(called(keyed({0: at(0), 10: at(40), 20: at(0)})), [
        (0, 10, 'pan'),
        (10, 20, 'pan'),
      ]);
      expect(
        called(keyed({0: place(0, 0), 10: place(40, 0), 20: place(40, 40)})),
        [(0, 10, 'pan'), (10, 20, 'pan')],
      );
    });

    test('three keys laid by hand in a row are one pan, and so is a path that '
        'bends through its keys, however far round it runs', () {
      expect(
        called(keyed({0: place(0, 0), 10: place(40, 3), 20: place(90, 0)})),
        [(0, 20, 'pan')],
      );
      // Half a circle in two quarters: each a quarter turn from the other,
      // the path one curve through the key between.
      const reach = 55.23;
      final round = TransformTrack.empty().copyWith(
        position: PropertyTrack(
          keys: {
            0: PropertyKey(
              CanvasPoint(x: 0, y: 0),
              path: SplitPath(
                ahead: CanvasPoint(x: 0, y: -reach),
                behind: CanvasPoint(x: 0, y: 0),
              ),
            ),
            10: PropertyKey(
              CanvasPoint(x: 100, y: -100),
              path: SplitPath(
                ahead: CanvasPoint(x: reach, y: 0),
                behind: CanvasPoint(x: -reach, y: 0),
              ),
            ),
            20: PropertyKey(
              CanvasPoint(x: 200, y: 0),
              path: SplitPath(
                ahead: CanvasPoint(x: 0, y: 0),
                behind: CanvasPoint(x: 0, y: -reach),
              ),
            ),
          },
        ),
      );
      expect(called(round), [(0, 20, 'pan')]);
    });

    test('⛔a turn that turns back is two, alone and with a pan that goes on',
        () {
      expect(
        called(keyed({0: at(0), 10: at(0, turn: 30), 20: at(0, turn: 5)})),
        [(0, 10, cameraTurnTerm), (10, 20, cameraTurnTerm)],
      );
      expect(
        called(keyed({0: at(0), 10: at(30, turn: 30), 20: at(60, turn: 5)})),
        [(0, 10, 'turning pan'), (10, 20, 'turning pan')],
      );
    });

    test('a T.U goes on whatever moves with it', () {
      expect(
        called(
          keyed({
            0: at(0),
            10: at(40, scale: 0.8),
            20: at(0, scale: 0.5),
          }),
        ),
        [(0, 20, 'tu')],
      );
    });

    test('where every key is marked, a move wears its word on its longest '
        'stretch, the first of two as long', () {
      List<(int, int)> worded(TransformTrack track) => [
        for (final move in cameraMovesWorded(cameraMoves(track), track))
          (move.from, move.to),
      ];
      expect(worded(keyed({0: at(0), 6: at(30), 20: at(90), 24: at(99)})), [
        (6, 20),
      ]);
      expect(
        worded(
          keyed({
            0: at(0),
            10: at(40),
            20: at(80),
            25: at(80, scale: 0.8),
            40: at(80, scale: 0.5),
          }),
        ),
        [(0, 10), (25, 40)],
      );
    });
  });

  test('a lane keyed alone moves the stretches it changes over', () {
    final scaleOnly = keyed({0: at(0), 10: at(0)}).copyWith(
      scale: PropertyTrack(
        keys: {
          4: PropertyKey(uniformScale(1)),
          8: PropertyKey(uniformScale(0.5)),
        },
      ),
    );

    expect(cameraMoves(scaleOnly), [
      (from: 4, to: 8, term: 'tu', turning: false),
    ]);
  });
}
