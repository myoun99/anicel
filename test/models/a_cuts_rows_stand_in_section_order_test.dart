// A CUT'S ROWS STAND IN SECTION ORDER, HOWEVER THEY WERE HANDED IN — THE
// ORDER EVERY ROUTE THAT PAINTS THEM WALKS.
//
// 🗣️F-596 (user, 2026-11-15): 「디렉션레이어는 위치적으로 이거보다 위
// 레이어는 없기때문에 액션란들 그림보다 항상 위에 있어야하는데 그게
// 아닌거같음」.
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/layer_section_defaults.dart';
import 'package:anicel/src/services/editing/default_cut_helpers.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';

void main() {
  const cutId = CutId('cut');
  Layer drawing(String name) => Layer(
    id: LayerId(name),
    name: name,
    frames: const [],
    timeline: const {},
  );
  final direction = createInstructionLayer(cutId: cutId);
  final camera = createCameraLayer(cutId: cutId);
  List<String> namesOf(List<Layer> layers) => [
    for (final layer in layers) layer.name,
  ];

  test('handed in with drawing rows above the direction row, a cut stands '
      'them under it — and under the camera', () {
    final cut = Cut(
      id: cutId,
      name: 'C1',
      layers: [direction, drawing('A'), camera, drawing('B')],
      duration: 24,
      canvasSize: const CanvasSize(width: 100, height: 100),
    );
    expect(namesOf(cut.layers), [
      'A',
      'B',
      direction.name,
      camera.name,
    ]);

    expect(
      namesOf(
        cut.copyWith(layers: [...cut.layers, drawing('C')]).layers,
      ),
      ['A', 'B', 'C', direction.name, camera.name],
      reason: 'a row added past the camera, as a copy is handed it',
    );

    expect(
      namesOf(
        cut.copyWith(layers: [drawing('A'), camera, direction]).layers,
      ),
      ['A', direction.name, camera.name],
      reason: 'the camera on top of its section, over the direction row '
          '(A5-4) — a list whose sections alone are in order',
    );
  });

  // A folder's rows are one run with the folder row right above them, and
  // the picture is gathered so (`sectionedLayerOrder` has why).
  test('a row in a folder stands where its outermost folder stands — a '
      'direction row put in a drawing folder stays in it, the folder '
      'whole', () {
    const folderId = LayerId('F');
    Layer inF(String name, LayerKind kind) => Layer(
      id: LayerId(name),
      name: name,
      kind: kind,
      folderId: folderId,
      frames: const [],
      timeline: const {},
    );
    final folder = Layer(
      id: folderId,
      name: 'F',
      kind: LayerKind.folder,
      frames: const [],
      timeline: const {},
    );

    final cut = Cut(
      id: cutId,
      name: 'C1',
      layers: [
        direction,
        inF('A', LayerKind.animation),
        inF('memo', LayerKind.instruction),
        folder,
        camera,
        drawing('B'),
      ],
      duration: 24,
      canvasSize: const CanvasSize(width: 100, height: 100),
    );

    expect(namesOf(cut.layers), [
      'A',
      'memo',
      'F',
      'B',
      direction.name,
      camera.name,
    ]);
  });

  // A group is one run (R26 #36): what rides a row goes where it goes.
  test('a row that rides another stands where its base stands — a drawing '
      'row riding the direction row stays by it, in a folder of its group '
      'or not', () {
    Layer riding(LayerId base, {LayerId? inside}) => Layer(
      id: const LayerId('rider'),
      name: 'rider',
      frames: const [],
      timeline: const {},
      attachedToLayerId: base,
      folderId: inside,
    );
    List<String> standing(List<Layer> rows) => namesOf(
      Cut(
        id: cutId,
        name: 'C1',
        layers: [drawing('A'), ...rows, camera, drawing('B')],
        duration: 24,
        canvasSize: const CanvasSize(width: 100, height: 100),
      ).layers,
    );
    expect(standing([riding(direction.id), direction]), [
      'A',
      'B',
      'rider',
      direction.name,
      camera.name,
    ]);

    const organizer = LayerId('G');
    final folder = Layer(
      id: organizer,
      name: 'G',
      kind: LayerKind.folder,
      frames: const [],
      timeline: const {},
    );
    expect(
      standing([riding(direction.id, inside: organizer), folder, direction]),
      ['A', 'B', 'rider', 'G', direction.name, camera.name],
    );

    // The base stands where its folder does, and so does what rides it.
    expect(
      standing([
        riding(direction.id),
        direction.copyWith(folderId: organizer),
        folder,
      ]),
      ['A', 'rider', direction.name, 'G', 'B', camera.name],
    );

    expect(
      standing([direction, riding(const LayerId('B'))]),
      ['A', 'rider', 'B', direction.name, camera.name],
      reason: 'and a row riding a drawing row by that one',
    );
  });

  test('a row made with ＋ in a NEW cut — its direction row and camera, '
      'nothing else — stands under the direction row', () {
    final session = EditorSessionManager(initialProject: newUntitledProject());
    addTearDown(session.dispose);
    session.cutVerbs.createCut();
    expect(
      session.activeLayer?.kind,
      LayerKind.instruction,
      reason: '⛔premise: a new cut stands on its direction row',
    );

    session.layerStack.addLayerOfKind(LayerKind.animation);
    session.layerStack.addLayerOfKind(LayerKind.animation);

    expect(
      [for (final layer in session.requireActiveCut.layers) layer.kind],
      [
        LayerKind.animation,
        LayerKind.animation,
        LayerKind.instruction,
        LayerKind.camera,
      ],
    );
  });
}
