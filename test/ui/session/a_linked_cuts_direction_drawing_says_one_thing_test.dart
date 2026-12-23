import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/camera_instruction.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/direction_spans_normalize.dart';
import 'package:anicel/src/models/exposure_instruction.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/timeline_repeat.dart';
import 'package:anicel/src/services/commands/update_layer_timeline_command.dart';
import 'package:anicel/src/services/project_lookup.dart';
import 'package:anicel/src/ui/editor_command_actions.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';

import '../../helpers/run_edge_fixtures.dart';

/// 🗣️F-744 (유저 2026-12-22): 「겸용컷 디렉션레이어가 링크안되있음」 — and
/// its drawings link by I-72's law: 「시작이름,끝이름,지시 세개 같으면 같은
/// 링크로서 작동하도록」. A 겸용's direction rows hold one bank, so a drawing
/// is one in both cuts and says one thing in both; the blocks and their
/// timing are each cut's own.
void main() {
  late EditorSessionManager session;
  late CutId origin;
  late CutId twin;

  Layer row(CutId cut) => requireCut(
    session.repository.requireProject(),
    cut,
  ).layers.singleWhere((layer) => layer.kind == LayerKind.instruction);

  setUp(() {
    session = EditorSessionManager(initialProject: createDefaultProject());
    origin = session.requireActiveCut.id;
    session.cutVerbs.createLinkedCutFromActiveCut();
    twin = session.requireActiveCut.id;
  });

  tearDown(() => session.dispose());

  void standIn(CutId cut) {
    session.selectCut(cut);
    session.selectLayer(row(cut).id);
  }

  FrameId? say(
    CutId cut,
    int at, {
    String id = 'pan',
    String? from,
    String? to,
  }) {
    standIn(cut);
    return session.instructionVerbs.upsertInstructionEventAt(
      row(cut).id,
      at,
      InstructionEvent(
        instructionId: id,
        length: 1,
        valueA: from,
        valueB: to,
      ),
      createLengthFrames: 1,
    );
  }

  FrameId celAt(CutId cut, int at) => row(cut).timeline[at]!.frameId!;

  (String?, String?, String?) saidAt(CutId cut, int at) {
    final said = row(cut).timeline[at]!.instruction;
    return (said?.instructionId, said?.valueA, said?.valueB);
  }

  List<(FrameId, String?)> bank(CutId cut) => [
    for (final frame in row(cut).frames) (frame.id, frame.name),
  ];

  test('🚨a block told A→B in one cut and one in the other show ONE '
      'drawing', () {
    expect(say(twin, 2, from: 'A', to: 'B'), isNull);
    expect(row(origin).timeline, isEmpty, reason: 'the timing is each cut\'s');
    expect(bank(origin), bank(twin));
    expect(isWrittenDrawingName(bank(origin).single.$2), isTrue);

    expect(say(origin, 5, from: 'A', to: 'B'), isNull);

    expect(celAt(origin, 5), celAt(twin, 2));
    expect(bank(origin), hasLength(1), reason: 'no second drawing');
  });

  test('🚨told otherwise in one cut, the drawing says it in the other — '
      'one name in both banks, and one undo puts both back', () {
    say(twin, 2, from: 'A', to: 'B');
    say(origin, 5, from: 'A', to: 'B');
    final before = bank(origin);
    final depth = session.historyManager.undoCount;

    say(origin, 5, id: 'fo', from: 'A', to: 'C');

    expect(saidAt(twin, 2), ('fo', 'A', 'C'));
    expect(saidAt(origin, 5), ('fo', 'A', 'C'));
    expect(bank(twin), bank(origin));
    expect(bank(origin), isNot(before), reason: '⛔전제: named anew');
    expect(session.historyManager.undoCount, depth + 1);

    session.undo();
    expect(saidAt(twin, 2), ('pan', 'A', 'B'));
    expect(bank(twin), before);
    expect(bank(origin), before);

    session.redo();
    expect(saidAt(twin, 2), ('fo', 'A', 'C'));
    expect(bank(twin), bank(origin));
  });

  test('a drawing only the other cut shows is told of all the same', () {
    say(twin, 2, from: 'A', to: 'B');
    say(origin, 5, from: 'X', to: 'Y');
    expect(row(origin).timeline.keys, [5], reason: '⛔전제');

    say(origin, 5, from: 'X', to: 'Z');

    expect(saidAt(twin, 2), ('pan', 'A', 'B'), reason: 'another drawing');
    expect(bank(twin), bank(origin));
    expect(bank(origin), hasLength(2));
  });

  test('an edit that would say what the other cut\'s drawing says hands '
      'that one back, and the link taken joins it in both', () {
    say(twin, 2, from: 'A', to: 'B');
    say(origin, 5, from: 'X', to: 'Y');
    final own = celAt(origin, 5);

    final held = say(origin, 5, from: 'A', to: 'B');
    expect(held, celAt(twin, 2), reason: 'it asks');
    expect(saidAt(origin, 5), ('pan', 'X', 'Y'), reason: 'and wrote nothing');

    session.instructionVerbs.linkInstructionEventAt(
      row(origin).id,
      5,
      const InstructionEvent(
        instructionId: 'pan',
        length: 1,
        valueA: 'A',
        valueB: 'B',
      ),
      held!,
    );
    expect(celAt(origin, 5), celAt(twin, 2));
    for (final cut in [origin, twin]) {
      expect([for (final (id, _) in bank(cut)) id], isNot(contains(own)));
    }
  });

  test('🚨a block laid again as an older copy of it stood says what its '
      'drawing says by now — in no cut does the drawing wear two names', () {
    say(twin, 2, from: 'A', to: 'B');
    final stale = row(twin).timeline[2]!;
    say(origin, 5, from: 'A', to: 'B');
    say(origin, 5, from: 'A', to: 'C');
    final before = row(origin);

    session.historyManager.execute(
      UpdateLayerTimelineCommand(
        repository: session.repository,
        before: before,
        after: before.copyWith(
          timeline: {...before.timeline, 9: stale},
        ),
      ),
    );

    expect(stale.instruction?.valueB, 'B', reason: '⛔전제: the old words');
    expect(saidAt(origin, 9), ('pan', 'A', 'C'));
    expect(saidAt(twin, 2), ('pan', 'A', 'C'));
    expect(bank(twin), bank(origin));
  });

  test('🚨…and where no block of the row itself shows it, the other cut\'s '
      'do', () {
    say(twin, 2, from: 'A', to: 'B');
    final stale = row(twin).timeline[2]!;
    say(twin, 2, from: 'A', to: 'C');
    final before = row(origin);
    expect(before.timeline, isEmpty, reason: '⛔전제');

    session.historyManager.execute(
      UpdateLayerTimelineCommand(
        repository: session.repository,
        before: before,
        after: before.copyWith(timeline: {9: stale}),
      ),
    );

    expect(saidAt(origin, 9), ('pan', 'A', 'C'));
    expect(bank(origin), bank(twin));
  });

  test('…and where the other cut shows none of it, the row\'s own blocks '
      'do', () {
    say(origin, 5, from: 'A', to: 'B');
    final stale = row(origin).timeline[5]!;
    say(origin, 5, from: 'A', to: 'C');
    final before = row(origin);
    expect(row(twin).timeline, isEmpty, reason: '⛔전제');

    session.historyManager.execute(
      UpdateLayerTimelineCommand(
        repository: session.repository,
        before: before,
        after: before.copyWith(
          timeline: {...before.timeline, 9: stale},
        ),
      ),
    );

    expect(saidAt(origin, 9), ('pan', 'A', 'C'));
    expect(saidAt(origin, 5), ('pan', 'A', 'C'));
  });

  test('what a drawing says is read off the block a person laid, and '
      'written on it — the hold before it says nothing and is told '
      'nothing', () {
    const cel = FrameId('held');
    const words = ExposureInstruction(
      instructionId: 'pan',
      valueA: 'A',
      valueB: 'B',
    );
    const told = ExposureInstruction(instructionId: 'fo');
    final held = rederiveRunBehaviors(
      Layer(
        id: const LayerId('direction'),
        name: 'D',
        kind: LayerKind.instruction,
        frames: [Frame(id: cel, duration: 1)],
        timeline: {
          4: const TimelineExposure.drawing(
            cel,
            length: 2,
            instruction: words,
            startEdge: holdMark,
          ),
        },
      ),
      drawnFrameCount: 12,
    );
    expect(held.timeline[0]!.ghost, isTrue, reason: '⛔전제: it stands first');

    expect(saidByDirectionDrawings(held), {cel: words});

    final after = directionRowSaying(held, {cel: told});
    expect(after.timeline[4]!.instruction, told);
    expect(after.timeline[0], held.timeline[0]);
  });

  test('a new drawing laid with its words — no edit of them — is named in '
      'both cuts', () {
    final before = row(origin);
    const cel = FrameId('laid');

    session.historyManager.execute(
      UpdateLayerTimelineCommand(
        repository: session.repository,
        before: before,
        after: before.copyWith(
          frames: [Frame(id: cel, duration: 1)],
          timeline: {
            3: const TimelineExposure.drawing(
              cel,
              length: 1,
              instruction: ExposureInstruction(
                instructionId: 'pan',
                valueA: 'A',
                valueB: 'B',
              ),
            ),
          },
        ),
      ),
    );

    expect(isWrittenDrawingName(bank(twin).single.$2), isTrue);
    expect(bank(twin), bank(origin));
    expect(say(twin, 1, from: 'A', to: 'B'), isNull);
    expect(celAt(twin, 1), cel, reason: 'found by its name');
  });

  test('a block of a direction row deleted leaves the other cut\'s', () {
    say(twin, 2, from: 'A', to: 'B');
    say(origin, 5, from: 'A', to: 'B');

    standIn(origin);
    session.instructionVerbs.removeInstructionEventAt(row(origin).id, 5);

    expect(row(origin).timeline, isEmpty);
    expect(saidAt(twin, 2), ('pan', 'A', 'B'));
  });

  test('a new block with no words is a drawing of its own, in both banks', () {
    standIn(twin);
    session.selectFrameIndex(1);
    createActiveInstance(session);
    standIn(origin);
    session.selectFrameIndex(1);
    createActiveInstance(session);

    expect(celAt(twin, 1), isNot(celAt(origin, 1)));
    expect(bank(twin), bank(origin));
    expect(bank(origin), hasLength(2));
  });

  test('two cuts made 겸용 by hand: a drawing both say the same with is '
      'the origin\'s, and one that says otherwise joins its bank', () {
    // Two cuts of their own.
    final s = session = EditorSessionManager(
      initialProject: createDefaultProject(),
    );
    origin = s.requireActiveCut.id;
    s.cutVerbs.createCut();
    twin = s.requireActiveCut.id;
    say(origin, 1, from: 'A', to: 'B');
    say(twin, 1, from: 'A', to: 'B');
    say(twin, 4, from: 'X');
    final kept = celAt(origin, 1);
    final own = celAt(twin, 4);
    expect(celAt(twin, 1), isNot(kept), reason: '⛔전제');

    s.selectCut(origin);
    s.cutVerbs.convertActiveCutToLinked(twin);

    expect(celAt(twin, 1), kept);
    expect(celAt(twin, 4), own);
    expect([for (final (id, _) in bank(origin)) id], [kept, own]);
    expect(bank(twin), bank(origin));
    expect(saidAt(twin, 4), ('pan', 'X', null));
  });

  test('🚨…and two with one name that say it in other words say the '
      'origin\'s', () {
    final s = session = EditorSessionManager(
      initialProject: createDefaultProject(),
    );
    origin = s.requireActiveCut.id;
    s.cutVerbs.createCut();
    twin = s.requireActiveCut.id;
    say(origin, 1, from: 'A', to: 'B');
    standIn(twin);
    // The mark's word written out: the same thing said (I-72).
    s.instructionVerbs.upsertInstructionEventAt(
      row(twin).id,
      1,
      InstructionEvent(
        instructionId: 'fix',
        length: 1,
        text: s.camera.cameraInstructionSet.defById('pan')!.name,
        valueA: 'A',
        valueB: 'B',
      ),
      createLengthFrames: 1,
    );
    expect(bank(twin).single.$2, bank(origin).single.$2, reason: '⛔전제');

    s.selectCut(origin);
    s.cutVerbs.convertActiveCutToLinked(twin);

    expect(celAt(twin, 1), celAt(origin, 1));
    expect(saidAt(twin, 1), ('pan', 'A', 'B'));
  });
}
