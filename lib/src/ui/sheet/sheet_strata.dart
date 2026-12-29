import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import '../../models/sheet_paint_layer.dart';
import '../../services/diagnostics/kept_log.dart';
import '../effective_device_pixel_ratio.dart';
import '../widgets/static_raster.dart';

export '../../models/sheet_paint_layer.dart' show SheetStratum;

/// A sheet's strata, each baked on its own ([StaticRaster]) and re-recorded
/// only when what IT prints changes — the one shell the three canvas-base
/// sheets print through (유저 2026-09-25: 「그림 수정하거나 텍스트 바뀌거나
/// 하는데 용지 리빌드하면 너무 비효율적이잖아」 · 「캔버스베이스패널은 다
/// 통일해줘」).
///
/// Each painter is the sheet's own, drawing its stratum's layers
/// ([SheetStratum.layers]) and comparing only what those layers read. A
/// stratum the sheet does not have is absent from [painters].
///
/// ⛔One bake for the whole page re-recorded the form for a typed letter,
/// a landed thumbnail and every stroke (the conte and the envelope); two
/// bakes whose form compared the whole document did the same for letters
/// (the timesheet).
class SheetStrata extends StatelessWidget {
  const SheetStrata({
    super.key,
    required this.sheet,
    required this.painters,
    this.liveNow,
    this.liveChanges,
  });

  /// The sheet's name in the strata's keys and bake labels:
  /// `<sheet>-<stratum>` and `<sheet>-<stratum>-paint`.
  final String sheet;

  /// Each stratum's painter.
  final Map<SheetStratum, CustomPainter> painters;

  /// Whether [stratum] changes on every step right now — the ink under a
  /// pen that is down, the values under a drag they follow — so its bake
  /// stands down meanwhile: a capture per step costs a full paint and a
  /// full copy, and saves nothing. Read again when [liveChanges] notifies.
  final bool Function(SheetStratum stratum)? liveNow;
  final Listenable? liveChanges;

  static final Map<String, Timer> _rests = {};

  /// Measuring only: once the sheet has stood a second, its strata over
  /// white made one opaque picture of the device's pixels and read back,
  /// six times.
  void _wholeRead(BuildContext context) {
    _rests[sheet]?.cancel();
    final ratio = EffectiveDevicePixelRatio.of(context);
    _rests[sheet] = Timer(const Duration(seconds: 1), () async {
      if (!context.mounted) {
        return;
      }
      final box = context.findRenderObject();
      if (box is! RenderBox || !box.hasSize || box.size.isEmpty) {
        return;
      }
      final size = box.size;
      final width = (size.width * ratio).ceil();
      final height = (size.height * ratio).ceil();
      final took = <String>[];
      for (var i = 0; i < 6; i++) {
        final clock = Stopwatch()..start();
        final recorder = ui.PictureRecorder();
        final canvas = Canvas(recorder)
          ..drawColor(const Color(0xFFFFFFFF), BlendMode.src)
          ..scale(ratio);
        for (final stratum in SheetStratum.values) {
          painters[stratum]?.paint(canvas, size);
        }
        final picture = recorder.endRecording();
        final recorded = clock.elapsedMicroseconds;
        final making = picture.toImage(width, height);
        final asked = clock.elapsedMicroseconds;
        final image = await making;
        final made = clock.elapsedMicroseconds;
        final reading = image.toByteData();
        final read = clock.elapsedMicroseconds;
        final bytes = await reading;
        took.add(
          'recorded ${recorded}us asked ${asked - recorded}us '
          'made ${made - asked}us read-asked ${read - made}us '
          'there ${clock.elapsedMicroseconds - read}us '
          'whole ${clock.elapsedMicroseconds}us '
          '${bytes?.lengthInBytes} bytes',
        );
        image.dispose();
        picture.dispose();
        await Future<void>.delayed(const Duration(milliseconds: 200));
      }
      const KeptLog('paper-copy-log.txt').write(
        'whole $sheet ${width}x$height',
        took,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    _wholeRead(context);
    final changes = liveChanges;
    // ⛔Paint only — the strata take no press. A `CustomPaint` answers every
    // hit inside its box, and a book lays its pages one over another across
    // the whole panel (F-201): the page laid after took each press meant
    // for a cell of the page above it (F-214, 유저 2026-09-28: 「85%밑
    // 줌에서는 클릭해도 편집ui가 안열림 … 열리다가 안열리다가」 — below that
    // zoom the view meets two pages).
    return IgnorePointer(
      child: changes == null
          ? _strata()
          : ListenableBuilder(
              listenable: changes,
              builder: (context, _) => _strata(),
            ),
    );
  }

  Widget _strata() {
    final live = liveNow;
    return Stack(
      children: [
        for (final stratum in SheetStratum.values)
          if (painters[stratum] case final painter?)
            Positioned.fill(
              child: StaticRaster(
                debugLabel: '$sheet-${stratum.name}',
                enabled: !(live?.call(stratum) ?? false),
                child: CustomPaint(
                  key: ValueKey<String>('$sheet-${stratum.name}-paint'),
                  painter: painter,
                  child: const SizedBox.expand(),
                ),
              ),
            ),
      ],
    );
  }
}
