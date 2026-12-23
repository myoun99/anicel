import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/export_cel_kind.dart';
import 'package:anicel/src/models/export_overrides.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/models/xdts_sheet_half.dart';
import 'package:anicel/src/services/project_repository.dart';

void main() {
  Project project({ExportProjectOverrides? overrides}) => Project(
    id: const ProjectId('project'),
    name: 'Project',
    tracks: [
      Track(
        id: const TrackId('track'),
        name: 'Track',
        cuts: [
          Cut(
            id: const CutId('a'),
            name: 'Cut A',
            duration: 3,
            canvasSize: const CanvasSize(width: 8, height: 8),
            layers: [
              Layer(id: const LayerId('l1'), name: 'A', frames: const []),
            ],
          ),
        ],
      ),
    ],
    createdAt: DateTime.utc(2026),
    exportOverrides: overrides,
  );

  group('ExportCelsCutDelta', () {
    test('round-trips and drops entries on null override', () {
      final delta = ExportCelsCutDelta()
          .withLayerOverride(const LayerId('l1'), true)
          .withLayerOverride(const LayerId('l2'), false);
      expect(ExportCelsCutDelta.fromJson(delta.toJson()), delta);
      final dropped = delta.withLayerOverride(const LayerId('l1'), null);
      expect(dropped.layerOverrides.keys, [const LayerId('l2')]);
    });

    ExportCelRef ref(String row, String cel) =>
        (row: LayerId(row), cel: FrameId(cel));

    test('a drawing is turned off and back on, one drawing at a time', () {
      // 유저 2026-10-06: 「셀의 프레임버튼 누르면 내보내기 적용/미적용」.
      final off = ExportCelsCutDelta()
          .withCelSkipped(ref('a', 'f1'), true)
          .withCelSkipped(ref('a', 'f2'), true);
      expect(off.skippedCels, {ref('a', 'f1'), ref('a', 'f2')});
      expect(off.isEmpty, isFalse);
      expect(off.leavesTheRules, isTrue);
      final one = off.withCelSkipped(ref('a', 'f1'), false);
      expect(one.skippedCels, {ref('a', 'f2')});
      expect(
        one.withCelSkipped(ref('a', 'f2'), false),
        ExportCelsCutDelta(),
        reason: 'nothing turned off is the empty delta again',
      );
      expect(one, isNot(off));
    });

    test('a row is switched off and back on beside what its drawings say, '
        'and a document\'s as a stack\'s', () {
      // F-745 (유저 2026-12-22): 「행 on/off해도 블록 개별로 한건
      // 남아있도록」.
      const a = LayerId('a');
      final blocks = ExportCelsCutDelta().withCelSkipped(ref('a', 'f1'), true);
      final off = blocks
          .withRowOff(a, true)
          .withDocumentOff(ExportCelKind.timesheet, true);
      expect(off.offRows, {a});
      expect(off.offDocuments, {ExportCelKind.timesheet});
      expect(off.skippedCels, blocks.skippedCels);
      expect(off, isNot(blocks));
      expect(
        off
            .withRowOff(a, false)
            .withDocumentOff(ExportCelKind.timesheet, false),
        blocks,
      );

      for (final one in [
        ExportCelsCutDelta().withRowOff(a, true),
        ExportCelsCutDelta().withDocumentOff(ExportCelKind.envelope, true),
      ]) {
        expect(one.isEmpty, isFalse);
        expect(one, isNot(ExportCelsCutDelta()));
        expect(one.leavesTheRules, isTrue);
        expect(one.hasRowExceptions, isFalse);
        expect(one.withoutRowExceptions(), one);
        expect(one.backOnTheRules().isEmpty, isTrue);
        final back = ExportCelsCutDelta.fromJson(one.toJson());
        expect(back, one);
        expect(back.hashCode, one.hashCode);
      }
      expect(
        ExportCelsCutDelta()
            .withRowOff(const LayerId('b'), true)
            .withRowOff(a, true)
            .toJson()['offRows'],
        ['a', 'b'],
        reason: 'one spelling, whatever order the hand worked in',
      );
      expect(blocks.toJson().keys, isNot(contains('offRows')));
      expect(blocks.toJson().keys, isNot(contains('offDocuments')));
    });

    test('with nothing laid over any drawing, the rest stands', () {
      final cel = ref('a', 'f1');
      final kept = ExportCelsCutDelta()
          .withCelSkipped(ref('a', 'f2'), true)
          .withLayerOverride(const LayerId('b'), false);
      final laid = kept
          .withDirectionOver(cel, ref('dir', 'd1'), true)
          .withCameraOver(cel, true)
          .withGuidesOver(cel, true);
      expect(laid.withNothingLaidOver(), kept);
      expect(
        ExportProjectOverrides(
          excludedCutIds: {const CutId('c2')},
          celsCutDeltas: {const CutId('c1'): laid},
        ).withNothingLaidOver(),
        ExportProjectOverrides(
          excludedCutIds: {const CutId('c2')},
          celsCutDeltas: {const CutId('c1'): kept},
        ),
      );
    });

    test('a direction is laid over ONE drawing, and taken off it', () {
      // 유저 2026-10-06: 「BG의 1번 그림에 디렉션레이어의 1번을
      // 얹고싶다거나」.
      final laid = ExportCelsCutDelta()
          .withDirectionOver(ref('bg', 'b1'), ref('dir', 'd1'), true)
          .withDirectionOver(ref('bg', 'b1'), ref('dir', 'd2'), true)
          .withDirectionOver(ref('a', 'f1'), ref('dir', 'd1'), true);
      expect(laid.directionsOver(ref('bg', 'b1')), {
        ref('dir', 'd1'),
        ref('dir', 'd2'),
      });
      expect(laid.directionsOver(ref('a', 'f1')), {ref('dir', 'd1')});
      expect(laid.directionsOver(ref('bg', 'b2')), isEmpty);
      expect(laid.isEmpty, isFalse);
      expect(
        laid.leavesTheRules,
        isFalse,
        reason: 'what is laid over a drawing is no answer to a rule',
      );
      final less = laid.withDirectionOver(
        ref('bg', 'b1'),
        ref('dir', 'd1'),
        false,
      );
      expect(less.directionsOver(ref('bg', 'b1')), {ref('dir', 'd2')});
      expect(less.directionsOver(ref('a', 'f1')), {ref('dir', 'd1')});
      expect(less, isNot(laid));
    });

    test('the camera\'s work is laid over ONE drawing, and taken off it — '
        'CAM (I-89-Q18)', () {
      final laid = ExportCelsCutDelta()
          .withCameraOver(ref('bg', 'b1'), true)
          .withCameraOver(ref('a', 'f1'), true);
      expect(laid.cameraOver, {ref('bg', 'b1'), ref('a', 'f1')});
      expect(laid.isEmpty, isFalse);
      expect(
        laid.leavesTheRules,
        isFalse,
        reason: 'what is laid over a drawing is no answer to a rule',
      );
      expect(laid.directionsOver(ref('bg', 'b1')), isEmpty);
      final less = laid.withCameraOver(ref('bg', 'b1'), false);
      expect(less.cameraOver, {ref('a', 'f1')});
      expect(less, isNot(laid));
      expect(
        less.withCameraOver(ref('a', 'f1'), false),
        ExportCelsCutDelta(),
        reason: 'nothing laid is the empty delta again',
      );
    });

    test('the cut\'s guides are laid over ONE drawing, and taken off it — '
        '「가이드」 (I-105)', () {
      final laid = ExportCelsCutDelta()
          .withGuidesOver(ref('bg', 'b1'), true)
          .withGuidesOver(ref('a', 'f1'), true);
      expect(laid.guidesOver, {ref('bg', 'b1'), ref('a', 'f1')});
      expect(laid.cameraOver, isEmpty, reason: 'a question of its own');
      expect(laid.isEmpty, isFalse);
      expect(
        laid.leavesTheRules,
        isFalse,
        reason: 'what is laid over a drawing is no answer to a rule',
      );
      final less = laid.withGuidesOver(ref('bg', 'b1'), false);
      expect(less.guidesOver, {ref('a', 'f1')});
      expect(less, isNot(laid));
      expect(less.hashCode, isNot(laid.hashCode));
      expect(
        less.withGuidesOver(ref('a', 'f1'), false),
        ExportCelsCutDelta(),
        reason: 'nothing laid is the empty delta again',
      );
    });

    test('a filter press drops the row answers alone; Reset drops the '
        'drawings turned off too — and what is laid over a drawing stays '
        'through both', () {
      final delta = ExportCelsCutDelta()
          .withLayerOverride(const LayerId('l1'), true)
          .withCelSkipped(ref('a', 'f1'), true)
          .withDirectionOver(ref('a', 'f2'), ref('dir', 'd1'), true)
          .withCameraOver(ref('a', 'f3'), true)
          .withGuidesOver(ref('a', 'f4'), true);

      final refiltered = delta.withoutRowExceptions();
      expect(refiltered.layerOverrides, isEmpty);
      expect(refiltered.skippedCels, {ref('a', 'f1')});
      expect(refiltered.directionsOver(ref('a', 'f2')), {ref('dir', 'd1')});
      expect(refiltered.cameraOver, {ref('a', 'f3')});
      expect(refiltered.guidesOver, {ref('a', 'f4')});

      final reset = delta.backOnTheRules();
      expect(reset.layerOverrides, isEmpty);
      expect(reset.skippedCels, isEmpty);
      expect(reset.leavesTheRules, isFalse);
      expect(reset.directionsOver(ref('a', 'f2')), {ref('dir', 'd1')});
      expect(reset.cameraOver, {ref('a', 'f3')});
      expect(reset.guidesOver, {ref('a', 'f4')});
      expect(reset.isEmpty, isFalse);
    });

    test('🗣️F-618 ①: the film\'s own checks are a hand\'s answer of their '
        'own — kept, round-tripped in one order, and dropped by a filter '
        'press and by Reset', () {
      final delta = ExportCelsCutDelta()
          .withFilmLayer(const LayerId('bg'), true)
          .withFilmLayer(const LayerId('a'), false)
          .withLayerOverride(const LayerId('a'), true);
      expect(delta.filmLayers, {
        const LayerId('bg'): true,
        const LayerId('a'): false,
      });
      expect(delta.leavesTheRules, isTrue);
      final json = delta.toJson();
      expect((json['filmLayers'] as Map).keys, ['a', 'bg']);
      expect(ExportCelsCutDelta.fromJson(json), delta);
      expect(
        delta.withFilmLayer(const LayerId('bg'), null).filmLayers.keys,
        [const LayerId('a')],
      );
      expect(delta.withoutRowExceptions().filmLayers, isEmpty);
      expect(delta.backOnTheRules().filmLayers, isEmpty);
      expect(
        ExportCelsCutDelta().withFilmLayer(const LayerId('a'), true).isEmpty,
        isFalse,
        reason: 'a delta holding a film answer persists',
      );
    });

    // 🗣️H89 (유저 2026-11-26): 「출력창 셀탭 기준레이어 바꿀수있게」.
    test('a stack\'s picked axis is a row exception — 「커스텀」, round-tripped '
        'in one order, dropped by a filter press and by Reset', () {
      final delta = ExportCelsCutDelta()
          .withAxisPick(const LayerId('b'), const LayerId('b-r'))
          .withAxisPick(const LayerId('a'), const LayerId('a-r'));
      expect(delta.axisPicks, {
        const LayerId('a'): const LayerId('a-r'),
        const LayerId('b'): const LayerId('b-r'),
      });
      expect(delta.hasRowExceptions, isTrue);
      expect(delta.leavesTheRules, isTrue);
      expect(delta.isEmpty, isFalse, reason: 'a picked axis persists');
      final json = delta.toJson();
      expect(json['axisPicks'], {'a': 'a-r', 'b': 'b-r'});
      expect((json['axisPicks'] as Map).keys, ['a', 'b']);
      expect(ExportCelsCutDelta.fromJson(json), delta);
      expect(
        ExportCelsCutDelta.fromJson(json).hashCode,
        delta.hashCode,
      );
      expect(
        delta.withAxisPick(const LayerId('a'), null).axisPicks.keys,
        [const LayerId('b')],
      );
      expect(delta.withoutRowExceptions().axisPicks, isEmpty);
      expect(delta.backOnTheRules().axisPicks, isEmpty);
      expect(
        delta,
        isNot(ExportCelsCutDelta().withAxisPick(
          const LayerId('a'),
          const LayerId('a-r'),
        )),
      );
    });

    test('all of it round-trips, written in one order whatever order the '
        'hand worked in', () {
      ExportCelsCutDelta made(List<String> order) {
        var delta = ExportCelsCutDelta().withLayerOverride(
          const LayerId('l1'),
          false,
        );
        for (final cel in order) {
          delta = delta
              .withCelSkipped(ref('a', cel), true)
              .withDirectionOver(ref('bg', cel), ref('dir', 'd1'), true)
              .withDirectionOver(ref('bg', cel), ref('dir', 'd0'), true)
              .withCameraOver(ref('bg', cel), true)
              .withGuidesOver(ref('a', cel), true);
        }
        return delta;
      }

      final forward = made(['f1', 'f2', 'f3']);
      final backward = made(['f3', 'f2', 'f1']);
      expect(backward, forward);
      expect(backward.hashCode, forward.hashCode);
      expect('${backward.toJson()}', '${forward.toJson()}');
      final restored = ExportCelsCutDelta.fromJson(forward.toJson());
      expect(restored, forward);
      expect(restored.skippedCels, hasLength(3));
      expect(restored.cameraOver, {
        ref('bg', 'f1'),
        ref('bg', 'f2'),
        ref('bg', 'f3'),
      });
      expect(restored.guidesOver, {
        ref('a', 'f1'),
        ref('a', 'f2'),
        ref('a', 'f3'),
      });
      expect(restored.directionsOver(ref('bg', 'f2')), {
        ref('dir', 'd0'),
        ref('dir', 'd1'),
      });
      expect(
        ExportCelsCutDelta().toJson().keys,
        ['layerOverrides'],
        reason: 'an empty set is not written',
      );
    });

    group('the cut\'s documents (F-289)', () {
      const page0 = (document: ExportCelKind.timesheet, page: 0, half: null);
      const page2 = (document: ExportCelKind.timesheet, page: 2, half: null);
      const envelope = (document: ExportCelKind.envelope, page: 0, half: null);

      test('a file of a document is turned off and back on, one at a time — '
          'no row exception: the label does not read 「커스텀」 for it', () {
        final skipped = ExportCelsCutDelta()
            .withPageSkipped(page0, true)
            .withPageSkipped(envelope, true);
        expect(skipped.skippedPages, {page0, envelope});
        expect(skipped.isEmpty, isFalse);
        expect(skipped.hasRowExceptions, isFalse);
        expect(skipped.leavesTheRules, isTrue, reason: 'Reset has work to do');
        expect(
          skipped.withPageSkipped(page0, false).skippedPages,
          {envelope},
        );
      });

      test('a filter press drops the layers\' answers and leaves the files '
          'turned off; Reset drops both', () {
        final delta = ExportCelsCutDelta()
            .withLayerOverride(const LayerId('l1'), true)
            .withPageSkipped(page2, true);

        final refiltered = delta.withoutRowExceptions();
        expect(refiltered.layerOverrides, isEmpty);
        expect(refiltered.skippedPages, {page2});
        expect(refiltered.hasRowExceptions, isFalse);

        final reset = delta.backOnTheRules();
        expect(reset.skippedPages, isEmpty);
        expect(reset.isEmpty, isTrue);
      });

      test('they round-trip, written in one order whatever order the hand '
          'worked in — and a kind the file names wrongly is left out', () {
        final a = ExportCelsCutDelta()
            .withPageSkipped(envelope, true)
            .withPageSkipped(page2, true)
            .withPageSkipped(page0, true);
        final b = ExportCelsCutDelta()
            .withPageSkipped(page0, true)
            .withPageSkipped(page2, true)
            .withPageSkipped(envelope, true);
        expect(a, b);
        expect(a.hashCode, b.hashCode);
        expect(a.toJson().toString(), b.toJson().toString());
        expect(a.toJson()['skippedPages'], [
          {'document': 'timesheet', 'page': 0},
          {'document': 'timesheet', 'page': 2},
          {'document': 'envelope', 'page': 0},
        ]);
        expect(ExportCelsCutDelta.fromJson(a.toJson()), a);
        expect(a, isNot(a.withPageSkipped(page2, false)));
        expect(ExportCelsCutDelta().toJson().keys, ['layerOverrides']);

        final strange = ExportCelsCutDelta.fromJson(const {
          'skippedPages': [
            {'document': 'ledger', 'page': 1},
            {'document': 'envelope', 'page': 0},
          ],
        });
        expect(strange.skippedPages, {envelope});
      });

      // 🗣️I-162-Q6: the digital sheet is two files, which are no pages.
      test('a digital sheet file turned off is its own — no page of the '
          'sheet, whichever its place — and it round-trips after the pages',
          () {
        const page1 = (document: ExportCelKind.timesheet, page: 1, half: null);
        const douga = (
          document: ExportCelKind.timesheet,
          page: 1,
          half: XdtsSheetHalf.douga,
        );
        expect(
          ExportCelsCutDelta().withPageSkipped(page1, true).skippedPages,
          isNot(contains(douga)),
        );
        final both = ExportCelsCutDelta()
            .withPageSkipped(douga, true)
            .withPageSkipped(page2, true);
        expect(both.toJson()['skippedPages'], [
          {'document': 'timesheet', 'page': 2},
          {'document': 'timesheet', 'page': 1, 'half': 'douga'},
        ]);
        expect(ExportCelsCutDelta.fromJson(both.toJson()), both);
      });
    });
  });

  group('ExportProjectOverrides', () {
    test('round-trips cut checks and deltas', () {
      final overrides = ExportProjectOverrides()
          .withCutIncluded(const CutId('a'), false)
          .withCutIncluded(const CutId('b'), false)
          .withCelsDelta(
            const CutId('a'),
            ExportCelsCutDelta().withLayerOverride(const LayerId('l1'), false),
          );
      expect(ExportProjectOverrides.fromJson(overrides.toJson()), overrides);
      expect(overrides.cutIncluded(const CutId('a')), isFalse);
      expect(overrides.cutIncluded(const CutId('c')), isTrue);
    });

    test('withAllCutsIncluded keeps the deltas (All resets scope only)', () {
      final overrides = ExportProjectOverrides()
          .withCutIncluded(const CutId('a'), false)
          .withCelsDelta(
            const CutId('a'),
            ExportCelsCutDelta().withLayerOverride(const LayerId('l1'), true),
          )
          .withAllCutsIncluded();
      expect(overrides.excludedCutIds, isEmpty);
      expect(overrides.deltaFor(const CutId('a')), isNotNull);
    });

    test('an empty delta never persists', () {
      final overrides = ExportProjectOverrides().withCelsDelta(
        const CutId('a'),
        ExportCelsCutDelta(),
      );
      expect(overrides.isEmpty, isTrue);
    });
  });

  group('Project serialization', () {
    test('empty overrides stay out of the JSON (legacy files unchanged)', () {
      expect(project().toJson().containsKey('exportOverrides'), isFalse);
    });

    test('non-empty overrides round-trip through Project JSON', () {
      final overrides = ExportProjectOverrides()
          .withCutIncluded(const CutId('a'), false)
          .withCelsDelta(
            const CutId('a'),
            ExportCelsCutDelta().withLayerOverride(const LayerId('l1'), false),
          );
      final json = project(overrides: overrides).toJson();
      expect(json['exportOverrides'], isNotNull);
      final restored = Project.fromJson(json);
      expect(restored.exportOverrides, overrides);
    });

    test('absent key restores as empty', () {
      final restored = Project.fromJson(project().toJson());
      expect(restored.exportOverrides.isEmpty, isTrue);
    });
  });

  group('ProjectRepository.updateExportOverrides', () {
    test('writes through with no other project change', () {
      final repository = ProjectRepository(initialProject: project());
      repository.updateExportOverrides(
        (overrides) => overrides.withCutIncluded(const CutId('a'), false),
      );
      expect(
        repository.requireProject().exportOverrides.cutIncluded(
          const CutId('a'),
        ),
        isFalse,
      );
      // Second update composes over the first.
      repository.updateExportOverrides(
        (overrides) => overrides.withAllCutsIncluded(),
      );
      expect(repository.requireProject().exportOverrides.isEmpty, isTrue);
    });
  });
}
