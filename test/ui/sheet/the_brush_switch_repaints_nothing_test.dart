@Tags(['impeller'])
library;

import '../../helpers/a_canvas_standing_on_a_frame.dart';
import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderBox, RenderRepaintBoundary;
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/core/sync_image_upload.dart' show pictureOfUploads;
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/brush_dab.dart';
import 'package:anicel/src/models/brush_frame_cache_invalidation.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/brush_tip_shape.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/conte/conte_ink_keys.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/cut_metadata.dart';
import 'package:anicel/src/models/envelope/cut_envelope_ink_keys.dart';
import 'package:anicel/src/models/exposure_memo.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/timesheet_document.dart';
import 'package:anicel/src/models/timesheet_ink_keys.dart';
import 'package:anicel/src/models/timesheet_sheet_kind.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/brush_frame_store.dart';
import 'package:anicel/src/services/brush_stroke_commit_data.dart';
import 'package:anicel/src/ui/brush/brush_tool_state.dart';
import 'package:anicel/src/ui/conte/conte_ink.dart';
import 'package:anicel/src/ui/conte/conte_picture_ink.dart';
import 'package:anicel/src/ui/conte/conte_tab_host.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/engine_screen_texture.dart'
    show debugOpenEngineScreen;
import 'package:anicel/src/ui/envelope/cut_envelope_ink.dart';
import 'package:anicel/src/ui/envelope/cut_envelope_tab_host.dart';
import 'package:anicel/src/ui/sheet/sheet_image_cache.dart'
    show SheetImageLookup;
import 'package:anicel/src/ui/storyboard_cut_thumbnail_store.dart';
import 'package:anicel/src/ui/timesheet/timesheet_document_painter.dart';
import 'package:anicel/src/ui/timesheet/timesheet_ink_controller.dart';
import 'package:anicel/src/ui/timesheet_tab_host.dart';
import 'package:anicel/src/ui/widgets/still_raster.dart' show StillRaster;

import '../../helpers/cel_photo_fixture.dart';
import '../../helpers/cels_parked_cold.dart';
import '../../helpers/raster_parity.dart' show parityRoundingTolerance;
import '../../helpers/settle_async.dart';

/// 🗣️F-215 (유저 2026-09-28): 「콘티 프리뷰패널에서 브러시 허용 on시 그림들이
/// 리 렌더됨. 그림이 사라졌다가 다시 렌더되서 보이기시작. on하든off하든
/// 바뀌는게 없어야 구조적으로 맞는거아닌가? 다른 캔버스 베이스패널도
/// 확인해서 통일.」
///
/// 🚨THE BRUSH SWITCH TURNS THE PEN ON; IT REPAINTS NOTHING. On every sheet
/// that takes the pen — the timesheet, the conte, the envelope — the frame
/// the switch is drawn in is the frame that settles after it, both ways: no
/// picture and no handwriting goes blank while what shows it live builds.
///
/// The conte's pictures are the one that went wrong. Drawn live while the
/// brush is on, each is a layer stack whose rows other than the one being
/// drawn came from an asynchronous build, and for the frames it took the
/// picture showed its ground alone. The sheets' handwriting never did: a
/// live window shows its cel's tiles, pictured inside the call.
///
/// Switched OFF, the conte's pictures go back to their prints — which a
/// stroke has set rendering again, asynchronously. The pictures stay live
/// until the store owes none, so the frame the conte is switched off in is
/// its live one: nothing of a print from before the stroke ever shows.
///
/// ⚠️ON THE IMPELLER TESTER (`flutter test --enable-impeller`, the
/// `impeller` tag's batch), the engine every build ships but old Android's
/// (renderer-backend-per-platform); on Skia the handwriting's pin skips
/// (`pictureOfUploads`, the door's word for the engine). Below 100% a sheet's
/// window draws each tile from its picture's chain with the display's
/// filter (one-picture-per-frame ②-5b-2), and the envelope's fits at
/// 99.98% on a 1.25 screen — bilinear. 🔬Measured 2026-10-25: the print and
/// the live window draw the same picture through the same matrix with the
/// same paint (each logged), and the tester's Skia composes the two apart
/// by 1/255 at a pixel over the photo and at several over the bare paper;
/// on Impeller they are 0 apart, all 13 here. ↩️It ran on Skia until then:
/// the tiles were drawn nearest between 50% and 100%, whole texels that
/// round alike whatever composes them.
void main() {
  opensTheEnginesScreens();
  const screen = ValueKey<String>('screen');
  late EditorSessionManager session;
  late ValueNotifier<bool> brushAllowed;
  late ValueNotifier<BrushToolState> brushTool;

  /// Whether the photo's file has been decoded — what tells the sheet it
  /// has (the workspace's sheet image cache).
  late ValueNotifier<bool> photoLanded;

  /// One dab at ([at], [down]) — [down] is [at] unless it is said.
  BrushStrokeCommitData oneDab({double at = 20, double? down}) =>
      BrushStrokeCommitData(
        sourceDabs: [
          BrushDab(
            center: CanvasPoint(x: at, y: down ?? at),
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

  /// The screen, at [pixelRatio] image pixels to a logical one.
  Future<_Shot> shoot(WidgetTester tester, {double pixelRatio = 1}) async {
    final render = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(screen),
    );
    return (await tester.runAsync(() async {
      final image = await render.toImage(pixelRatio: pixelRatio);
      final data = await image.toByteData();
      final shot = _Shot(data!.buffer.asUint8List(), image.width);
      image.dispose();
      return shot;
    }))!;
  }

  /// A session over [_project] on a [sheet] timesheet with the cut's art
  /// cel red all over, the brush switch as [brushOn] says — and that cel's
  /// key.
  BrushFrameKey openSession({
    required bool brushOn,
    TimesheetSheetKind sheet = TimesheetSheetKind.sixSeconds,
  }) {
    session = EditorSessionManager(initialProject: _project(sheet: sheet));
    addTearDown(session.dispose);
    final drawn = session.cutById(_drawn)!;
    final key = session.brushFrameKeyForCut(
      drawn,
      _art,
      const PictureId.first(_artFrame),
    );
    parkCold(session.renderCaches.brushFrameStore, {key: _red()});
    brushAllowed = ValueNotifier<bool>(brushOn);
    addTearDown(brushAllowed.dispose);
    photoLanded = ValueNotifier<bool>(true);
    addTearDown(photoLanded.dispose);
    brushTool = ValueNotifier<BrushToolState>(BrushToolState.defaults);
    addTearDown(brushTool.dispose);
    return key;
  }

  // Each sheet's host, and a stroke of handwriting onto it — written once
  // the host has laid its ink out.
  final sheets =
      <
        ({
          String sheet,
          Future<(Widget Function(), void Function())> Function() mount,
        })
      >[
        (
          sheet: 'timesheet',
          mount: () async {
            final store = BrushFrameStore();
            final ink = TimesheetInkController(store: store);
            addTearDown(ink.dispose);
            final photo = await _filled(_magenta);
            addTearDown(photo.dispose);
            return (
              () => TimesheetTabHost(
                session: session,
                inkController: ink,
                brushToolState: brushTool,
                brushAllowed: brushAllowed.value,
                imageFor: _photoFiles(photo, photoLanded),
                imageRepaint: photoLanded,
              ),
              () {
                // On the sheet's FIRST row, where the playhead stands — 20
                // of the sheet's units in from the strip's corner and half
                // a row down, on the page's paper, in the ink's pixels (the
                // paper's, F-294). Its
                // highlight lies over the ink with the brush on as off
                // (board: timesheet-playhead-row-over-ink): it lay over the
                // print and under the live windows, and this dab sat on the
                // second row to stay out of that question.
                final cut = session.requireActiveCut;
                final layout = TimesheetDocumentLayout(
                  document: TimesheetDocument.fromCut(
                    cut: cut,
                    projectName: 'Switch',
                    fps: session.projectSettings.projectFps,
                  ),
                );
                final scale = layout.paperScale;
                final corner =
                    Offset(layout.halfLeft(0, 0), layout.halfRowsTop(0)) -
                    layout.pageRect(0).topLeft;
                final at = CanvasPoint(
                  x: (corner.dx + 20) * scale,
                  y: (corner.dy + TimesheetDocumentLayout.rowHeight / 2) *
                      scale,
                );
                final key = timesheetInkPageKey(cut.id, 0);
                ink.commitStroke(
                  plane: null,
                  key: key,
                  strokeData: oneDab(at: at.x, down: at.y),
                  historyManager: session.historyManager,
                );
                _layPhoto(store, key, under: at);
              },
            );
          },
        ),
        (
          sheet: 'conte',
          mount: () async {
            final store = BrushFrameStore();
            final ink = ConteInkController(rowStore: store);
            addTearDown(ink.dispose);
            final photo = await _filled(_magenta);
            addTearDown(photo.dispose);
            final cels = ContePictureInkController(
              cels: session.renderCaches.brushFrameStore,
            );
            addTearDown(cels.dispose);
            final landed = ChangeNotifier();
            addTearDown(landed.dispose);
            final printed = await _filled(_green);
            addTearDown(printed.dispose);
            return (
              () => ConteTabHost(
                session: session,
                thumbnails: (
                  resolve: (cut, frame, {required shownHeight, region}) => printed,
                  madeOf: (cut, _) => cut,
                  noticesFor: (_) => landed,
                  landed: landed,
                  pending: () => false,
                ),
                inkController: ink,
                pictures: cels,
                brushToolState: brushTool,
                brushAllowed: brushAllowed.value,
                imageFor: _photoFiles(photo, photoLanded),
                imageRepaint: photoLanded,
              ),
              () {
                final key = conteInkRowKey(_drawn, 'ink-0');
                ink.commitStroke(
                  plane: null,
                  key: key,
                  strokeData: oneDab(),
                  historyManager: session.historyManager,
                );
                _layPhoto(store, key, under: CanvasPoint(x: 20, y: 20));
              },
            );
          },
        ),
        (
          sheet: 'envelope',
          mount: () async {
            final store = BrushFrameStore();
            final ink = CutEnvelopeInkController(store: store);
            addTearDown(ink.dispose);
            final photo = await _filled(_magenta);
            addTearDown(photo.dispose);
            return (
              () => CutEnvelopeTabHost(
                session: session,
                inkController: ink,
                brushToolState: brushTool,
                brushAllowed: brushAllowed.value,
                imageFor: _photoFiles(photo, photoLanded),
                imageRepaint: photoLanded,
              ),
              () {
                // A box of the form, near its corner. ⚠️It was 'box', which
                // no form has: the ink went where no window shows it, and
                // the pin compared two pictures with no ink in them — the
                // photo's LIVENESS check below caught it (I-97).
                final key = envelopeInkBoxKey(
                  session.requireActiveCut.id,
                  'sheet-space',
                );
                ink.commitStroke(
                  plane: null,
                  key: key,
                  strokeData: oneDab(),
                  historyManager: session.historyManager,
                );
                _layPhoto(store, key, under: CanvasPoint(x: 20, y: 20));
              },
            );
          },
        ),
      ];

  for (final sheet in sheets) {
    /// The sheet's host, rebuilt on every signal as the workspace rebuilds
    /// it (`workspace_tabs.dart`), with the brush off and all it shows
    /// drawn — on a [kind] timesheet.
    Future<void> mount(
      WidgetTester tester, {
      TimesheetSheetKind kind = TimesheetSheetKind.sixSeconds,
    }) async {
      openSession(brushOn: false, sheet: kind);
      final (host, write) = (await tester.runAsync(sheet.mount))!;
      await tester.binding.setSurfaceSize(const Size(1200, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: RepaintBoundary(
              key: screen,
              child: ListenableBuilder(
                listenable: Listenable.merge([session, brushAllowed]),
                builder: (context, _) => host(),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      write();
      await _settle(tester);
    }

    for (final on in [true, false]) {
      // The conte switched OFF hands its pictures over to their prints, so
      // the frame it is switched off in is its live one (the header).
      final handsOver = sheet.sheet == 'conte' && !on;
      final title = handsOver
          ? 'conte: switched off, the pictures stay live through the '
                'switch\'s own frame and hand over once no print is owed'
          : '${sheet.sheet}: the frame the brush is switched '
                '${on ? 'on' : 'off'} in is the frame that settles';
      testWidgets(title, (tester) async {
        await mount(tester);
        if (!on) {
          brushAllowed.value = true;
          await _settle(tester);
        }

        // On the view's own pixels: a still region's image is a copy on that
        // grid and a resample on any other, where the frame before it drew
        // the region afresh (F-533: the capsule's on this 3.0 view, shot at
        // 1.0, was 300 pixels off it, up to 117/255).
        final ratio = tester.view.devicePixelRatio;
        final before = await shoot(tester, pixelRatio: ratio);
        // ⛔NO COUNT OF FRAMES for the conte's live pictures to come up by:
        // each has a texture to open, in its own time. ↩️Two, till
        // 2027-01-01: red now and then on a machine with much to do.
        final opens = Completer<void>();
        if (sheet.sheet == 'conte' && on) {
          final openAsEver = debugOpenEngineScreen;
          addTearDown(() => debugOpenEngineScreen = openAsEver);
          debugOpenEngineScreen = (engine, width, height) async {
            await opens.future;
            return openAsEver(engine, width, height);
          };
        }
        brushAllowed.value = on;
        await tester.pump();
        var first = await shoot(tester, pixelRatio: ratio);
        if (sheet.sheet == 'conte' && on) {
          await lendBothClocks(tester, rounds: 4);
          first = await shoot(tester, pixelRatio: ratio);
          expect(
            first.differingFrom(before),
            0,
            reason: 'the print stands while the live picture opens',
          );
          opens.complete();
          for (
            var frames = 0;
            frames < 200 && first.differingFrom(before) == 0;
            frames += 1
          ) {
            await lendBothClocks(tester, rounds: 1);
            first = await shoot(tester, pixelRatio: ratio);
          }
        }
        await _settle(tester);
        final settled = await shoot(tester, pixelRatio: ratio);

        if (sheet.sheet == 'conte') {
          // What the page shows of the cut's picture: its print with the
          // brush off, the cut drawn live with it on.
          expect(
            settled.count(on ? _isRed : _isGreen),
            greaterThan(400),
            reason: on
                ? 'fixture: the live pictures show the cut\'s art row'
                : 'fixture: the page prints the pictures',
          );
        }
        if (handsOver) {
          expect(
            first.count(_isRed),
            greaterThan(400),
            reason: 'the store is asked once the switch\'s frame has painted',
          );
          expect(
            settled.count(_isRed),
            0,
            reason: 'no print was owed, so the pictures stood down',
          );
          return;
        }
        // Every still region on screen, in the shot's pixels.
        final regions = [
          for (final element in find.byType(StillRaster).evaluate())
            if (element.renderObject case final RenderBox region
                when region.attached && region.hasSize)
              Rect.fromPoints(
                region.localToGlobal(Offset.zero) * ratio,
                region.localToGlobal(region.size.bottomRight(Offset.zero)) *
                    ratio,
              ),
        ];
        expect(
          first.differingFrom(settled, composited: regions),
          0,
          reason:
              'what the switch drew is what stays on screen, first at '
              '${first.unlike(settled, composited: regions)}',
        );
      });
    }

    // The conte's is pinned with its pictures, beside its other live pins
    // (`a_picture_takes_the_pen_into_its_blocks_cel_test.dart`). The
    // timesheet's twice: the 3-second sheet lays its writing wider than its
    // surface (`SheetInkPlacement.stretch`), the 6-second does not.
    for (final kind in [
      if (sheet.sheet != 'conte') TimesheetSheetKind.sixSeconds,
      if (sheet.sheet == 'timesheet') TimesheetSheetKind.threeSeconds,
    ]) {
      testWidgets('🗣️F-215: ${sheet.sheet}'
          '${sheet.sheet == 'timesheet' ? ' (${kind.name})' : ''}: the '
          'handwriting is the same device pixels with the brush on as off — '
          'printed where and as its live window draws it (유저 2026-10-01: '
          '「허용 on하면 칸 잉크는 선명해지고 살짝오른쪽이동 … 대체 왜?」)', (
        tester,
      ) async {
        // A ratio that leaves the ink's edges inside device pixels, so the
        // print and the live window each have something to snap.
        tester.view.devicePixelRatio = 1.25;
        addTearDown(tester.view.resetDevicePixelRatio);
        await mount(tester, kind: kind);
        final off = await shoot(tester, pixelRatio: 1.25);
        brushAllowed.value = true;
        await _settle(tester);
        final on = await shoot(tester, pixelRatio: 1.25);
        expect(
          off.count(_isMagenta),
          greaterThan(20),
          reason: 'fixture: the photo under the handwriting shows (I-97)',
        );
        expect(
          on.differingFrom(off),
          0,
          reason: 'device pixels the brush switch changed, first at '
              '${on.unlike(off)}',
        );
      }, skip: !pictureOfUploads);
    }

    testWidgets('${sheet.sheet}: with the brush on, a photo shows on its '
        'window the frame its file lands (I-97)', (tester) async {
      await mount(tester);
      photoLanded.value = false;
      brushAllowed.value = true;
      await _settle(tester);
      expect(
        (await shoot(tester)).count(_isMagenta),
        0,
        reason: 'fixture: no file, no photo',
      );

      // As the workspace's cache lands one: nothing is rebuilt for it, and
      // what the window compares is the same as before.
      photoLanded.value = true;
      await tester.pump();

      expect((await shoot(tester)).count(_isMagenta), greaterThan(20));
    });
  }

  /// The conte with its brush on, drawing its prints from [prints] —
  /// rebuilt as the workspace rebuilds it.
  Future<void> mountConte(
    WidgetTester tester,
    StoryboardCutThumbnailStore prints,
  ) async {
    final ink = ConteInkController();
    addTearDown(ink.dispose);
    final cels = ContePictureInkController(
      cels: session.renderCaches.brushFrameStore,
    );
    addTearDown(cels.dispose);
    await tester.binding.setSurfaceSize(const Size(1200, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: RepaintBoundary(
            key: screen,
            child: ListenableBuilder(
              listenable: Listenable.merge([session, brushAllowed]),
              builder: (context, _) => ConteTabHost(
                session: session,
                thumbnails: prints.thumbnails,
                inkController: ink,
                pictures: cels,
                brushToolState: brushTool,
                brushAllowed: brushAllowed.value,
                imageFor: (_, {width}) => null,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  /// The cut's prints from before a stroke (blue) and after it (green).
  Future<(ui.Image, ui.Image)> printsAroundAStroke(WidgetTester tester) async {
    final (before, after) = (await tester.runAsync(
      () async => (await _filled(_blue), await _filled(_green)),
    ))!;
    addTearDown(before.dispose);
    addTearDown(after.dispose);
    return (before, after);
  }

  /// A stroke on [cel]: its cut's signature moves, and the page — which
  /// paints its prints under the live pictures — asks for each again on
  /// the frame the store's word of it sets off.
  Future<void> strike(WidgetTester tester, BrushFrameKey cel) async {
    session.renderCaches.cacheInvalidationHub.invalidateBrushFrame(
      BrushFrameCacheInvalidation.wholeFrame(cel),
    );
    await tester.pump();
    await tester.pump();
  }

  testWidgets('conte: switched off while its prints are still owed, the '
      'pictures stay live until the last of them is in', (tester) async {
    final cel = openSession(brushOn: true);
    final held = _HeldPrints(session);
    addTearDown(held.store.dispose);
    final (before, after) = await printsAroundAStroke(tester);
    await mountConte(tester, held.store);
    await held.landAll(tester, before);
    await _settle(tester);
    // What shows this blue while the pen is in hand — the pictures cover
    // their prints — is what the switch may show of it too.
    final drawing = await shoot(tester);
    final peeking = drawing.count(_isBlue);
    expect(
      peeking,
      lessThan(10),
      reason: 'premise: the live pictures cover their prints '
          '(blue at ${drawing.where(_isBlue)})',
    );

    await strike(tester, cel);
    expect(held.store.pending, isTrue, reason: 'premise: the prints are owed');

    brushAllowed.value = false;
    await tester.pump();
    final switched = await shoot(tester);
    expect(
      switched.count(_isBlue),
      lessThanOrEqualTo(peeking),
      reason: 'the print from before the stroke never shows',
    );
    expect(
      switched.count(_isRed),
      greaterThan(400),
      reason: 'the pictures stay live, as drawn',
    );

    // One print lands. The store empties what was asked, and the page asks
    // again for the one still owed only as it repaints.
    held.landOne(after);
    await tester.pump();
    await tester.pump();
    expect(held.store.pending, isTrue, reason: 'premise: one is still owed');
    expect(
      (await shoot(tester)).count(_isBlue),
      lessThanOrEqualTo(peeking),
      reason: 'a landing is not the last one until the page has asked again',
    );

    await held.landAll(tester, after);
    await _settle(tester);
    final settled = await shoot(tester);
    expect(settled.count(_isBlue), 0);
    expect(settled.count(_isRed), 0, reason: 'the pictures stood down');
    expect(
      settled.count(_isGreen),
      greaterThan(400),
      reason: 'the prints of the cut as drawn took over',
    );
  });
}

/// A real print store whose renders the test lands by hand.
class _HeldPrints {
  _HeldPrints(EditorSessionManager session) {
    store = StoryboardCutThumbnailStore(
      render: (cut, frame, width, region) {
        final render = Completer<ui.Image>();
        _renders.add(render);
        return render.future;
      },
      originalSize: () => const ui.Size(640, 360),
      invalidationHub: session.renderCaches.cacheInvalidationHub,
    );
  }

  late final StoryboardCutThumbnailStore store;
  final List<Completer<ui.Image>> _renders = [];

  /// Lands the render still out, a copy of [print].
  void landOne(ui.Image print) => _renders
      .firstWhere((render) => !render.isCompleted)
      .complete(print.clone());

  /// Lands every print the store owes — the ones each landing sets the
  /// page asking for too.
  ///
  /// ⛔Asked once the frame a landing repaints has painted, as the conte
  /// asks ([StoryboardThumbnails.pending]): a landing empties what was
  /// asked, and the page asks again for the prints still owed only as it
  /// paints. Asked at the landing's own frame, the store owed nothing the
  /// frame before the page asked for the last print, and that print was
  /// never landed — the pictures stayed live for good, whichever frame the
  /// canvas's own repaints happened to land the ask on.
  Future<void> landAll(WidgetTester tester, ui.Image print) async {
    for (var round = 0; round < 10; round += 1) {
      final owed = _renders.where((render) => !render.isCompleted);
      if (owed.isEmpty && !store.pending) {
        break;
      }
      owed.firstOrNull?.complete(print.clone());
      await tester.pump();
      await tester.pump();
    }
    expect(store.pending, isFalse, reason: 'every print landed');
  }
}

const CutId _drawn = CutId('39');
const LayerId _art = LayerId('39-art');
const FrameId _artFrame = FrameId('39-art-0');

/// Every asynchronous build the last change set off, landed and drawn.
Future<void> _settle(WidgetTester tester) async {
  await lendBothClocks(tester, rounds: 10);
  await tester.pumpAndSettle();
}

/// The cut's art cel: red over the whole canvas.
BitmapSurface _red() {
  const size = defaultCelTileSize;
  final pixels = Uint8List(size * size * 4);
  for (var i = 0; i < pixels.length; i += 4) {
    pixels[i] = 0xFF;
    pixels[i + 3] = 0xFF;
  }
  return BitmapSurface(
    canvasSize: _canvas,
    tileSize: size,
    tiles: {
      for (var y = 0; y * size < _canvas.height; y += 1)
        for (var x = 0; x * size < _canvas.width; x += 1)
          TileCoord(x: x, y: y): BitmapTile(size: size, pixels: pixels),
    },
  );
}

/// A picture the page prints for a cell, all [color] — green for the cut as
/// drawn, blue for a print from before a stroke — so each is told from the
/// live one.
Future<ui.Image> _filled(Color color) {
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawColor(color, BlendMode.src);
  return recorder.endRecording().toImage(64, 36);
}

const Color _green = Color(0xFF00FF00);
const Color _blue = Color(0xFF0000FF);

/// The photo every sheet's handwriting lies over (I-97).
const Color _magenta = Color(0xFFFF00FF);
const String _photoPath = 'C:/pool/switch-photo.png';

/// The photo's colour — under the playhead's wash too
/// (`sheetPlayheadTint`, about 0.86 · 0.13 · 0.93 over it): the conte
/// washes the cell the playhead stands on, which is the photo's.
bool _isMagenta(Color color) =>
    color.r > 0.8 && color.b > 0.8 && color.g < 0.2 && color.a > 0.9;

/// The pool's decode of the one photo the sheets hold, [photo] — once it
/// has [landed].
SheetImageLookup _photoFiles(
  ui.Image photo,
  ValueNotifier<bool> landed,
) => (path, {width}) => path == _photoPath && landed.value ? photo : null;

/// A photo laid on [key]'s ink in [store], centred [under] the dab: it lies
/// under the handwriting, and the brush switch moves neither.
void _layPhoto(
  BrushFrameStore store,
  BrushFrameKey key, {
  required CanvasPoint under,
}) => store.storeBakedSurface(
  key,
  store
      .bakedSurfaceOrNull(key)!
      .withPhotos([
        photoOf(
          1,
          path: _photoPath,
          center: under,
          size: const CanvasSize(width: 64, height: 36),
        ),
      ]),
);

bool _isRed(Color color) =>
    color.r > 0.9 && color.g < 0.1 && color.b < 0.1 && color.a > 0.9;

bool _isGreen(Color color) =>
    color.g > 0.9 && color.r < 0.1 && color.b < 0.1 && color.a > 0.9;

bool _isBlue(Color color) =>
    color.b > 0.9 && color.r < 0.1 && color.g < 0.1 && color.a > 0.9;

const CanvasSize _canvas = CanvasSize(width: 640, height: 360);

Project _project({required TimesheetSheetKind sheet}) => Project(
  id: const ProjectId('switch-project'),
  name: 'Switch',
  createdAt: DateTime.utc(2026, 9, 29),
  tracks: [
    Track(
      id: const TrackId('switch-track'),
      name: 'Video',
      cuts: [
        Cut(
          id: _drawn,
          name: '39',
          duration: 10,
          canvasSize: _canvas,
          metadata: CutMetadata(sheetKind: sheet),
          layers: [
            // The block at the cut's start is written on: its band prints,
            // and a live brush's window over it is what stands the print
            // down.
            Layer(
              id: const LayerId('39-sb'),
              name: 'SB',
              kind: LayerKind.storyboard,
              frames: [
                for (final start in const [0, 5])
                  Frame(
                    id: FrameId('39-$start'),
                    duration: 1,
                  ),
              ],
              timeline: {
                for (final start in const [0, 5])
                  start: TimelineExposure.drawing(
                    FrameId('39-$start'),
                    length: 5,
                    memo: start == 0
                        ? const ExposureMemo(inkId: 'ink-0')
                        : null,
                  ),
              },
            ),
            // A row the pictures draw from the image cache — every row but
            // the one the pen draws on.
            Layer(
              id: _art,
              name: 'A',
              kind: LayerKind.animation,
              frames: [Frame(id: _artFrame, duration: 1)],
              timeline: const {
                0: TimelineExposure.drawing(_artFrame, length: 10),
              },
            ),
          ],
        ),
      ],
    ),
  ],
);

/// A capture of the screen.
class _Shot {
  _Shot(this.rgba, this.width);

  final Uint8List rgba;
  final int width;

  Color _at(int i) =>
      Color.fromARGB(rgba[i + 3], rgba[i], rgba[i + 1], rgba[i + 2]);

  /// How many pixels read as [test] says.
  int count(bool Function(Color color) test) {
    var n = 0;
    for (var i = 0; i < rgba.length; i += 4) {
      if (test(_at(i))) {
        n += 1;
      }
    }
    return n;
  }

  /// Where the first [limit] pixels that read as [test] says lie, (x, y).
  List<(int, int)> where(bool Function(Color color) test, {int limit = 8}) {
    final found = <(int, int)>[];
    for (var i = 0; i < rgba.length && found.length < limit; i += 4) {
      if (test(_at(i))) {
        final pixel = i ~/ 4;
        found.add((pixel % width, pixel ~/ width));
      }
    }
    return found;
  }

  /// The pixels that differ from [other]'s, as indices in reading order —
  /// inside [composited], only by more than an image's compositing rounds.
  ///
  /// ⚖️A still region's image is its content drawn onto a surface of its
  /// own and composed over what lies under it, where drawn live it blends
  /// once: the two agree in arithmetic and not in rounding, by up to
  /// [parityRoundingTolerance] at an antialiased edge (`raster_parity.dart`,
  /// the law every still region's parity is held to). A region whose image
  /// was opaque — a capsule with its ground in it — composed back exactly;
  /// one with a sheet in it (card a-hover-in-a-capsule-or-a-dock-takes-the-
  /// regions-image-again, 2026-11-23) holds its rows over the sheet in an
  /// image of their own, and the view pill's moved 954 pixels by 1/255 on
  /// Impeller between the frame the switch was drawn in, live, and the one
  /// that settled on its image. Outside every region the pixels are the
  /// switch's, and there not one may move.
  Iterable<int> _differing(
    _Shot other, {
    List<Rect> composited = const [],
  }) sync* {
    for (var i = 0; i < rgba.length; i += 4) {
      var worst = 0;
      for (var c = 0; c < 4; c += 1) {
        final apart = (rgba[i + c] - other.rgba[i + c]).abs();
        if (apart > worst) {
          worst = apart;
        }
      }
      if (worst == 0) {
        continue;
      }
      final pixel = i ~/ 4;
      final at = Offset((pixel % width) + 0.5, (pixel ~/ width) + 0.5);
      if (worst <= parityRoundingTolerance &&
          composited.any((region) => region.contains(at))) {
        continue;
      }
      yield pixel;
    }
  }

  /// Where the first [limit] pixels that differ from [other]'s lie, (x, y).
  List<(int, int)> unlike(
    _Shot other, {
    int limit = 8,
    List<Rect> composited = const [],
  }) => [
    for (final pixel in _differing(
      other,
      composited: composited,
    ).take(limit))
      (pixel % width, pixel ~/ width),
  ];

  /// How many pixels differ from [other]'s ([_differing]).
  int differingFrom(_Shot other, {List<Rect> composited = const []}) =>
      _differing(other, composited: composited).length;
}
