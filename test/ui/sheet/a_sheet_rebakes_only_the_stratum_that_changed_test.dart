import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/app_language.dart';
import 'package:anicel/src/models/brush_dab.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/brush_tip_shape.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/conte/conte_ink_keys.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/envelope/cut_envelope_ink_keys.dart';
import 'package:anicel/src/models/exposure_memo.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/timeline_coverage.dart'
    show TimelineBlockEdge;
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/timesheet_ink_keys.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/brush_stroke_commit_data.dart';
import 'package:anicel/src/ui/brush/brush_tool_state.dart';
import 'package:anicel/src/models/conte/conte_sheet_layout.dart';
import 'package:anicel/src/ui/conte/conte_book_page.dart';
import 'package:anicel/src/ui/conte/conte_ink.dart';
import 'package:anicel/src/ui/conte/conte_tab_host.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/envelope/cut_envelope_ink.dart';
import 'package:anicel/src/ui/envelope/cut_envelope_tab_host.dart';
import 'package:anicel/src/ui/sheet/sheet_ink_controller.dart';
import 'package:anicel/src/ui/sheet/sheet_ink_layer.dart';
import 'package:anicel/src/ui/sheet/sheet_strata.dart';
import 'package:anicel/src/ui/timeline/timeline_drag_preview.dart'
    show CutTrimDragPreview;
import 'package:anicel/src/ui/timesheet/timesheet_ink_controller.dart';
import 'package:anicel/src/ui/timesheet_tab_host.dart';
import 'package:anicel/src/ui/widgets/static_raster.dart';

import '../../helpers/cel_photo_fixture.dart';

/// 🚨A SHEET RE-RECORDS ONLY THE STRATUM WHOSE PRINT CHANGED.
///
/// 유저 2026-09-25: 「그림 수정하거나 텍스트 바뀌거나 하는데 용지
/// 리빌드하면 너무 비효율적이잖아」 · 「캔버스베이스패널은 다 통일해줘」.
/// Read as each stratum's bake count (`RenderStaticRaster.captureCount` —
/// baked on every engine here): a renamed cut re-records the values alone, a
/// stroke the ink alone, a landed picture the strata that print pictures —
/// and a change of the sheet's shape re-records its form.
///
/// Each host is rebuilt on every signal, as the workspace rebuilds it
/// (`workspace_tabs.dart`): a stratum's inputs have to compare equal across
/// a rebuild, not merely go untouched by one.
void main() {
  late EditorSessionManager session;
  late ChangeNotifier thumbnails;
  late ChangeNotifier images;
  late ValueNotifier<bool> brushAllowed;
  late ValueNotifier<BrushToolState> brushTool;

  BrushStrokeCommitData oneDab() => BrushStrokeCommitData(
    sourceDabs: [
      BrushDab(
        center: CanvasPoint(x: 20, y: 20),
        color: 0xFF000000,
        size: 4,
        opacity: 1,
        flow: 1,
        hardness: 1,
        tipShape: BrushTipShape.round,
        pressure: 1,
        sequence: 0,
      ),
    ],
  );

  // Each sheet's baked strata — every one but the ink, which the engine
  // shows (F-215) —, its host with its ink, and one of its surfaces to
  // write on through the session's history.
  final sheets =
      <
        ({
          String sheet,
          Set<SheetStratum> strata,
          (Widget Function(), _Written) Function() mount,
        })
      >[
        (
          sheet: 'timesheet',
          strata: {SheetStratum.form, SheetStratum.content},
          mount: () {
            final ink = TimesheetInkController();
            addTearDown(ink.dispose);
            return (
              () => TimesheetTabHost(
                session: session,
                inkController: ink,
                brushToolState: brushTool,
                brushAllowed: brushAllowed.value,
                imageFor: (_, {width}) => null,
                imageRepaint: images,
              ),
              (
                ink: ink,
                key: timesheetInkPageKey(session.requireActiveCut.id, 0),
              ),
            );
          },
        ),
        (
          sheet: 'conte',
          strata: {
            SheetStratum.form,
            SheetStratum.content,
            SheetStratum.picture,
          },
          mount: () {
            final ink = ConteInkController();
            addTearDown(ink.dispose);
            return (
              () => ConteTabHost(
                session: session,
                thumbnails: (
                  resolve:
                      (cut, frame, {required shownHeight, region}) =>
                          null,
                  // A cut's name is nothing its pictures are made of, as
                  // the store answers.
                  madeOf: (cut, _) => cut.copyWith(name: ''),
                  noticesFor: (_) => thumbnails,
                  landed: thumbnails,
                  pending: () => false,
                ),
                inkController: ink,
                brushToolState: brushTool,
                brushAllowed: brushAllowed.value,
                imageFor: (_, {width}) => null,
                imageRepaint: images,
              ),
              (ink: ink, key: conteInkRowKey(const CutId('39'), 'ink-0')),
            );
          },
        ),
        (
          sheet: 'envelope',
          strata: {SheetStratum.form, SheetStratum.content},
          mount: () {
            final ink = CutEnvelopeInkController();
            addTearDown(ink.dispose);
            return (
              () => CutEnvelopeTabHost(
                session: session,
                inkController: ink,
                brushToolState: brushTool,
                brushAllowed: brushAllowed.value,
                imageFor: (_, {width}) => null,
                imageRepaint: images,
              ),
              (
                ink: ink,
                key: envelopeInkBoxKey(session.requireActiveCut.id, 'box'),
              ),
            );
          },
        ),
      ];

  for (final sheet in sheets) {
    // Pumps the sheet's host, rebuilt on every signal, and answers how many
    // times each of its strata bakes for a change — and where it is written.
    Future<
      (
        Future<Map<SheetStratum, int>> Function(void Function() change),
        _Written,
      )
    >
    mount(WidgetTester tester) async {
      // The count is the instrument, so the bake is asked for: on Impeller a
      // raster paints through and never counts (`StaticRaster.capturePays`).
      StaticRaster.debugCapturePaysOverride = true;
      addTearDown(() => StaticRaster.debugCapturePaysOverride = null);
      session = EditorSessionManager(initialProject: _project());
      addTearDown(session.dispose);
      thumbnails = ChangeNotifier();
      addTearDown(thumbnails.dispose);
      images = ChangeNotifier();
      addTearDown(images.dispose);
      brushAllowed = ValueNotifier<bool>(false);
      addTearDown(brushAllowed.dispose);
      brushTool = ValueNotifier<BrushToolState>(BrushToolState.defaults);
      addTearDown(brushTool.dispose);
      final (host, written) = sheet.mount();
      await tester.binding.setSurfaceSize(const Size(1200, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ListenableBuilder(
              listenable: Listenable.merge([
                session,
                thumbnails,
                images,
                session.languageSettings,
                brushAllowed,
              ]),
              builder: (context, _) => host(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      Map<SheetStratum, int> bakes() {
        final byLabel = {
          for (final raster in tester.renderObjectList<RenderStaticRaster>(
            _rastersOf(sheet.sheet),
          ))
            raster.debugLabel: raster.captureCount,
        };
        return {
          for (final stratum in sheet.strata)
            stratum: byLabel['${sheet.sheet}-${stratum.name}']!,
        };
      }

      expect(
        bakes().values,
        everyElement(greaterThan(0)),
        reason: 'fixture: every stratum bakes — the instrument reads',
      );
      Future<Map<SheetStratum, int>> rebakes(void Function() change) async {
        final before = bakes();
        change();
        await tester.pumpAndSettle();
        final after = bakes();
        return {
          for (final stratum in sheet.strata)
            stratum: after[stratum]! - before[stratum]!,
        };
      }

      return (rebakes, written);
    }

    Map<SheetStratum, int> only(Set<SheetStratum> rebaked) => {
      for (final stratum in sheet.strata)
        stratum: rebaked.contains(stratum) ? 1 : 0,
    };

    testWidgets('${sheet.sheet}: a renamed cut re-records the values '
        'alone', (tester) async {
      final (rebakes, _) = await mount(tester);
      expect(
        await rebakes(() => session.cutVerbs.renameActiveCut('C-39')),
        only({SheetStratum.content}),
      );
    });

    // A photo put on the ink is ink's (I-97): it shows with the ink, on the
    // engine's screen over the strata — no stratum prints either.
    for (final (what, write) in <(String, void Function(_Written written))>[
      (
        'a stroke',
        (written) => written.ink.commitStroke(
          plane: null,
          key: written.key,
          strokeData: oneDab(),
          historyManager: session.historyManager,
        ),
      ),
      (
        'a photo put',
        (written) => written.ink.putPhoto(
          plane: null,
          key: written.key,
          reference: photoOf(1).reference,
          historyManager: session.historyManager,
        ),
      ),
    ]) {
      testWidgets('${sheet.sheet}: $what, and its undo, re-record no '
          'stratum', (tester) async {
        final (rebakes, written) = await mount(tester);
        expect(await rebakes(() => write(written)), only(const {}));
        expect(await rebakes(session.undo), only(const {}));
      });
    }

    testWidgets('${sheet.sheet}: the brush switched on and off re-records '
        'nothing', (tester) async {
      final (rebakes, _) = await mount(tester);
      // F-215: the switch mounts the views that take the pen and changes no
      // pixel — the ink shows on its screen either way.
      expect(await rebakes(() => brushAllowed.value = true), only(const {}));
      expect(await rebakes(() => brushAllowed.value = false), only(const {}));
    });

    testWidgets('${sheet.sheet}: a stroke stands no stratum down, and its '
        'pen-up bakes none again', (tester) async {
      await mount(tester);
      brushAllowed.value = true;
      await tester.pumpAndSettle();
      final strata = {
        for (final stratum in sheet.strata) '${sheet.sheet}-${stratum.name}',
      };
      List<RenderStaticRaster> baked() => [
        for (final raster in tester.renderObjectList<RenderStaticRaster>(
          _rastersOf(sheet.sheet),
        ))
          if (strata.contains(raster.debugLabel)) raster,
      ];
      expect(baked(), hasLength(strata.length), reason: 'fixture');
      final before = [for (final raster in baked()) raster.captureCount];

      // The middle of the top window that takes the pen, where it lands.
      final layer = tester.widget<SheetInkLayer>(find.byType(SheetInkLayer));
      final at =
          tester.getTopLeft(find.byType(SheetInkLayer)) +
          layer.windows
              .lastWhere((window) => window.refusal == null)
              .screenRect(layer.viewport)
              .center;
      final pen = await tester.startGesture(at, pointer: 7);
      await tester.pump();
      await pen.moveTo(at + const Offset(6, 4));
      await tester.pump();
      expect(
        session.brushInputActive.value,
        isTrue,
        reason: 'fixture: the pen is down on the sheet\'s ink',
      );
      expect(
        [for (final raster in baked()) raster.standDown],
        everyElement(StandDownReason.none),
      );

      await pen.up();
      await tester.pumpAndSettle();
      expect([for (final raster in baked()) raster.captureCount], before);
    });

    testWidgets('${sheet.sheet}: a drag re-records nothing, and the values '
        'that follow it stand down meanwhile', (tester) async {
      final (rebakes, _) = await mount(tester);
      expect(
        await rebakes(
          () => session.dragPreview.value = CutTrimDragPreview(
            previewDurations: {session.requireActiveCut.id: 8},
          ),
        ),
        only(const {}),
      );
      expect(
        tester
            .renderObjectList<RenderStaticRaster>(_rastersOf(sheet.sheet))
            .singleWhere((raster) => raster.debugLabel == '${sheet.sheet}-content')
            .standDown,
        // The envelope prints no length a drag moves.
        sheet.sheet == 'envelope'
            ? StandDownReason.none
            : StandDownReason.disabled,
      );
      session.dragPreview.value = null;
      await tester.pumpAndSettle();
    });

    // sheet-prints-only-its-drags: the sheets heard the drag channel WHOLE.
    // A lane value (F-195) moves nothing a sheet prints, yet the timesheet
    // stood its values down for it and the conte re-printed them — with
    // the bake standing, a capture per step.
    testWidgets('${sheet.sheet}: a lane value in flight re-records nothing '
        'and stands nothing down — it prints none of it', (tester) async {
      final (rebakes, _) = await mount(tester);
      // A drawing row with a cel: the timesheet prints it as a column.
      session.layerStack.addLayerOfKind(LayerKind.animation);
      session.createDrawingAtCurrentFrame();
      await tester.pumpAndSettle();
      final row = session.activeLayer!.id;

      for (final value in ['40, 30', '41, 30']) {
        expect(
          await rebakes(
            () => session.laneVerbs.previewLaneValueAt(
              row,
              'position',
              0,
              value,
              frameIsGlobal: false,
              scaleLinked: false,
            ),
          ),
          only(const {}),
          reason: 'a step of a lane value prints nothing new',
        );
        expect(session.dragPreview.value, isNotNull, reason: '⛔premise');
        expect(
          _contentOf(tester, sheet.sheet).standDown,
          StandDownReason.none,
          reason: 'nor is anything it prints on the move',
        );
        // A rebuild from above mid-drag — the workspace rebuilds its hosts
        // for reasons of its own — stands nothing down either: what decides
        // is what the sheet prints, not that a drag is in flight.
        thumbnails.notifyListeners();
        await tester.pumpAndSettle();
        expect(
          _contentOf(tester, sheet.sheet).standDown,
          StandDownReason.none,
          reason: 'a rebuild mid-drag reads the print, not the channel',
        );
      }
      session.laneVerbs.endLaneEditPreview();
      await tester.pumpAndSettle();
    });

    testWidgets('${sheet.sheet}: a comma stretched on a row stands down the '
        'values it re-prints — and only those', (tester) async {
      final (rebakes, _) = await mount(tester);
      session.layerStack.addLayerOfKind(LayerKind.animation);
      session.createDrawingAtCurrentFrame();
      await tester.pumpAndSettle();
      expect(
        session.edgeDrag.beginExposureEdgeDrag(
          layerId: session.activeLayer!.id,
          blockStartIndex: 0,
          edge: TimelineBlockEdge.end,
        ),
        isTrue,
      );

      expect(
        await rebakes(() => session.edgeDrag.updateExposureEdgeDrag(2)),
        only(const {}),
      );
      expect(
        _contentOf(tester, sheet.sheet).standDown,
        // The timesheet prints the row's cells; the conte and the envelope
        // print no cell of it.
        sheet.sheet == 'timesheet'
            ? StandDownReason.disabled
            : StandDownReason.none,
      );

      session.edgeDrag.endExposureEdgeDrag();
      await tester.pumpAndSettle();
      expect(
        _contentOf(tester, sheet.sheet).standDown,
        StandDownReason.none,
        reason: 'the release prints what the drag showed, and bakes it — the '
            'print of no drag is read against the NEW document',
      );
    });

    testWidgets('${sheet.sheet}: a landed media image re-records the strata '
        'that print media images', (tester) async {
      final (rebakes, _) = await mount(tester);
      expect(
        await rebakes(images.notifyListeners),
        // The photos laid on a sheet's ink show with it, on the engine's
        // screen over the strata (I-97) — no stratum prints them.
        only(switch (sheet.sheet) {
          // The logo is a value; the cover's picture is a picture.
          'conte' => {SheetStratum.content, SheetStratum.picture},
          'timesheet' => const {},
          // The logo and the 도장 are values.
          _ => {SheetStratum.content},
        }),
      );
    });

    // Only the conte prints the film's own pictures.
    if (sheet.sheet == 'conte') {
      testWidgets('conte: a landed thumbnail re-records the pictures alone', (
        tester,
      ) async {
        final (rebakes, _) = await mount(tester);
        expect(
          await rebakes(thumbnails.notifyListeners),
          only({SheetStratum.picture}),
        );
      });
    }

    // The envelope's form prints its preset's words, in no language.
    if (sheet.sheet != 'envelope') {
      testWidgets('${sheet.sheet}: a new notation language re-records the '
          'form', (tester) async {
        final (rebakes, _) = await mount(tester);
        // The app's one setting, not the session's: put back what was there.
        final settings = session.languageSettings;
        final before = settings.value;
        addTearDown(() => settings.value = before);
        final rebaked = await rebakes(
          () => settings.value = before.copyWith(
            notationLanguage: before.notationLanguage == AppLanguage.ko
                ? AppLanguage.ja
                : AppLanguage.ko,
          ),
        );
        expect(rebaked[SheetStratum.form], 1);
      });
    }
  }
}

/// The block at the cut's start is written on: its band prints, and a live
/// brush's window over it is where the pen lands.
Layer _storyboardLayer(String cutId, Map<int, int> divisions) => Layer(
  id: LayerId('$cutId-sb'),
  name: 'SB',
  kind: LayerKind.storyboard,
  frames: [
    for (final start in divisions.keys)
      Frame(id: FrameId('$cutId-$start'), duration: 1),
  ],
  timeline: {
    for (final entry in divisions.entries)
      entry.key: TimelineExposure.drawing(
        FrameId('$cutId-${entry.key}'),
        length: entry.value,
        memo: entry.key == 0 ? const ExposureMemo(inkId: 'ink-0') : null,
      ),
  },
);

Cut _cut(String id, int duration, Map<int, int> divisions) => Cut(
  id: CutId(id),
  name: id,
  duration: duration,
  canvasSize: const CanvasSize(width: 640, height: 360),
  layers: [_storyboardLayer(id, divisions)],
);

Project _project() => Project(
  id: const ProjectId('strata-project'),
  name: 'Strata',
  createdAt: DateTime.utc(2026, 9, 26),
  tracks: [
    Track(
      id: const TrackId('strata-track'),
      name: 'Video',
      cuts: [
        _cut('39', 10, {0: 5, 5: 5}),
        _cut('40', 12, {0: 12}),
      ],
    ),
  ],
);

/// The rasters of the page the test reads. The conte's is its body's
/// first page: the book lies one page under another and the view stops
/// at the paper's end (F-201), so a last page opened fitted shows a
/// sliver of the page above it — with rasters of its own.
Finder _rastersOf(String sheet) => sheet == 'conte'
    ? find.descendant(
        of: find
            .byWidgetPredicate(
              (widget) =>
                  widget is ConteBookPage &&
                  widget.page.kind == ContePageKind.body,
            )
            .first,
        matching: find.byType(StaticRaster),
      )
    : find.byType(StaticRaster);

/// The sheet's values stratum, as [_rastersOf] finds it.
RenderStaticRaster _contentOf(WidgetTester tester, String sheet) => tester
    .renderObjectList<RenderStaticRaster>(_rastersOf(sheet))
    .singleWhere((raster) => raster.debugLabel == '$sheet-content');

/// A sheet's ink, and the surface of it a test writes on.
typedef _Written = ({SheetInkController<Null> ink, BrushFrameKey key});
