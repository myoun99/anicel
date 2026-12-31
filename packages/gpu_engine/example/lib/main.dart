// GPU ENGINE PROBE — stage 0 of the GPU engine (gpu-engine-skeleton): a
// wgpu compute pass fills a texture that Flutter shows without a copy.
// Measures on THIS device: whether Flutter takes the texture as it is
// (Windows: whether ANGLE does; Android: whether the device makes a
// storable AHardwareBuffer image, `screen:`), the round trip of a frame,
// memory, and whether the
// screen shows the very bytes the GPU wrote. Whether the GPU wrote the
// pinned bytes is the crate's `cargo test`, against
// test/fixtures/fingerprints.json.
//
//   flutter run -d windows --release --dart-define=GPU_OUT=<dir>
//   flutter run -d <android device> --release
//   flutter build macos|linux, and run the built app, as the GPU engine's
//   CI does (.github/workflows/gpu-engine.yml)
//
// Writes `report.txt` into GPU_OUT (default: gpu_probe_out in the system
// temp folder — the app's own cache on Android), prints it, and exits. On
// Windows the window opens behind everything without taking focus.
// Measurement, not a feature.
// ignore_for_file: avoid_print
import 'dart:async';
import 'dart:developer' show Timeline;
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:gpu_engine/gpu_engine.dart';

const _outDir = String.fromEnvironment('GPU_OUT', defaultValue: '');

/// The surface the round trip is measured on.
const _side = 1024;

/// The surface read back off the screen, shown one texel per pixel.
const _shotSide = 256;

/// Frames an arm is measured over, in [_rounds] turns of [_blockFrames]
/// ([_ProbeAppState._measureArms] has why turns).
const _frames = _rounds * _blockFrames;
const _rounds = 12;
const _blockFrames = 20;
const _seed = 1;

/// One way a frame reaches the screen: [fill] fills frame i and returns
/// its submit-to-done time, [show] hands it to Flutter through texture
/// [textureId].
typedef _Arm = ({
  String name,
  int textureId,
  Duration Function(int i) fill,
  void Function(int i) show,
});

/// What an arm's blocks left: per frame its fill, its period and when it
/// was handed over; per block when it began and ended.
class _Taken {
  final fills = <int>[];
  final periods = <int>[];
  final shownAt = <int>[];
  final blocks = <({int from, int to})>[];
}

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const _ProbeApp());
}

class _ProbeApp extends StatefulWidget {
  const _ProbeApp();

  @override
  State<_ProbeApp> createState() => _ProbeAppState();
}

class _ProbeAppState extends State<_ProbeApp> {
  final _boundary = GlobalKey();
  int? _textureId;
  double _textureSide = 0;

  /// What Flutter lays over the whole window — null, and it lays nothing.
  Color? _over;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_run()));
  }

  Future<void> _run() async {
    final out = Directory(
      _outDir.isEmpty ? '${Directory.systemTemp.path}/gpu_probe_out' : _outDir,
    );
    await out.create(recursive: true);
    final report = StringBuffer();
    try {
      await _measure(report);
      report.writeln('DONE');
    } on Object catch (e, st) {
      report.writeln('FAILED: $e\n$st');
    }
    await File('${out.path}/report.txt').writeAsString(report.toString());
    print('${out.path}/report.txt\n$report');
    exit(0);
  }

  Future<void> _show(int? textureId, double side) async {
    setState(() {
      _textureId = textureId;
      _textureSide = side;
    });
    for (var i = 0; i < 3; i++) {
      await SchedulerBinding.instance.endOfFrame;
    }
  }

  Future<void> _measure(StringBuffer report) async {
    final engine = GpuEngine.onFlutterAdapter();
    final luid = engine.adapterLuid;
    report
      ..writeln('adapter: ${engine.adapterName}'
          '${luid == null ? '' : ' (LUID ${_hex(luid, digits: 16)})'}')
      ..writeln('video memory at open: ${_videoMemory(engine)}')
      ..writeln('process RSS at open: ${_mib(ProcessInfo.currentRss)}');
    report.writeln('screen: ${engine.screenSaid}');
    for (final bgra in [true, false]) {
      await _measureOrder(report, engine, bgra: bgra);
    }
    if (Platform.isMacOS) {
      await _checkBeneath(report, engine);
    }
    engine.close();
  }

  /// Whether the window shows a picture put up beneath it ([GpuUnder]) where
  /// Flutter lays nothing: read off the app's own window as the display's
  /// compositor has it (macos/Runner/MainFlutterWindow.swift), no reading of
  /// Flutter's having it. A line `beneath: ` and one of
  ///
  /// - SEEN — the picture is there, where it was put, and gone under what
  ///   Flutter lays over it; and it is read for as long as it is up, and no
  ///   more once another is;
  /// - WRONG — it is not, or somewhere else, or no screen beneath was made;
  /// - NOT MEASURED — the window cannot be read here: a colour Flutter itself
  ///   laid is not read back.
  Future<void> _checkBeneath(StringBuffer report, GpuEngine engine) async {
    report.writeln('\n== beneath the window ==');
    const blue = 0xFFFF0000;
    const orange = 0xFF0080FF;
    const cell = 32;
    const side = 128;
    const at = (64, 96);
    Future<void> lay(Color? colour) async {
      setState(() => _over = colour);
      await _show(null, 0);
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }

    Future<String> read(int x, int y) async =>
        _nameOf(await _window.invokeListMethod<int>('pixel', [x, y]));

    await lay(const Color(0xFF00FF00));
    final laid = await read(at.$1 + 8, at.$2 + 8);
    if (laid != 'green') {
      report.writeln('beneath: NOT MEASURED — green laid, $laid read');
      return;
    }
    final GpuUnder under;
    try {
      under = GpuUnder(engine);
    } on GpuRefused catch (refused) {
      report.writeln('beneath: WRONG — no screen: ${refused.message}');
      return;
    }
    // A cell in its corner of one colour, and of the other beside it.
    final composite = GpuComposite(engine);
    final picture = engine.surface(side, side, bgra: true);
    final far = side.toDouble();
    GpuScreen.showStack(
      composite,
      picture,
      [
        GpuShowQuad(
          ((0, 0), (far, 0), (far, far), (0, far)),
          GpuQuadPaint.checker(
            light: blue,
            dark: orange,
            cell: cell.toDouble(),
            origin: (0, 0),
          ),
        ),
      ],
      rects: [(0, 0, side, side)],
    );
    under.show(picture, at.$1, at.$2);
    await engine.done();
    final covered = await read(at.$1 + 8, at.$2 + 8);
    await lay(null);
    final seen = {
      'its first cell': (await read(at.$1 + 8, at.$2 + 8), 'blue'),
      'the cell to its right': (
        await read(at.$1 + cell + 8, at.$2 + 8),
        'orange',
      ),
      'the cell below it': (await read(at.$1 + 8, at.$2 + cell + 8), 'orange'),
      'under what Flutter laid': (covered, 'green'),
    };
    final beside = await read(at.$1 - 8, at.$2 - 8);
    final whileUp = picture.unreadBeneath;
    final next = engine.surface(side, side, bgra: true);
    under.show(next, at.$1, at.$2);
    await engine.done();
    final since = Stopwatch()..start();
    while (picture.unreadBeneath > 0 && since.elapsedMilliseconds < 2000) {
      await Future<void>.delayed(const Duration(milliseconds: 1));
    }
    final letGo = picture.unreadBeneath == 0;
    report.writeln(
      '  read while it is up: $whileUp, meant 1; once another is: '
      '${letGo ? 'let go of within ${since.elapsedMilliseconds} ms' : 'read still'}',
    );
    for (final MapEntry(key: where, value: (got, meant)) in seen.entries) {
      report.writeln('  $where: $got, meant $meant');
    }
    report
      ..writeln('  past its corner: $beside, meant neither of the two')
      ..writeln(
        whileUp == 1 &&
                letGo &&
                seen.values.every((read) => read.$1 == read.$2) &&
                beside != 'blue' &&
                beside != 'orange'
            ? 'beneath: SEEN'
            : 'beneath: WRONG — see the lines above',
      );
    under.free();
    picture.free();
    next.free();
    composite.free();
  }

  static const _window = MethodChannel('gpu_engine_example/window');

  /// What [pixel] — red, green, blue — is of the colours [_checkBeneath]
  /// lays, whatever the display's own primaries make of them.
  static String _nameOf(List<int>? pixel) => switch (pixel) {
    null => 'nothing',
    [< 120, > 180, < 120] => 'green',
    [< 120, < 120, > 180] => 'blue',
    [> 180, > 80 && < 190, < 120] => 'orange',
    _ => pixel.join(','),
  };

  Future<void> _measureOrder(
    StringBuffer report,
    GpuEngine engine, {
    required bool bgra,
  }) async {
    final label = bgra ? 'BGRA' : 'RGBA';
    report.writeln('\n== $label ==');
    final GpuSurface front;
    try {
      front = engine.surface(_side, _side, bgra: bgra);
    } on StateError catch (e) {
      report.writeln('no surface: ${e.message}');
      return;
    }
    report.writeln('video memory with one $_side² surface: '
        '${_videoMemory(engine)}');

    if (Platform.isWindows) {
      _reportWhatAngleSees(report, front);
    }
    if (!await _checkScreen(report, engine, bgra: bgra)) {
      // Timing a texture Flutter does not draw would measure nothing.
      report.writeln('not on screen: round trip not measured');
      front.free();
      return;
    }

    // Two surfaces alternate: through one texture's two slots, so Flutter
    // reopens a handle every frame — or as two textures the widget
    // switches between, each opened once, since Flutter reopens only when
    // a texture's handle changes (external_texture_d3d.cc:84;
    // gpu-engine-feasibility ⑤).
    final back = engine.surface(_side, _side, bgra: bgra);
    GpuSurface slot(int i) => i.isOdd ? back : front;
    final single = await SharedTexture.register(front);
    // Android's texture shows one buffer for its life, and refuses a back.
    SharedTexture? slots;
    try {
      slots = await SharedTexture.register(front, back: back);
    } on GpuRefused catch (refused) {
      report.writeln('$label double: ${refused.message}');
    }
    final apart = [
      await SharedTexture.register(front),
      await SharedTexture.register(back),
    ];
    await _measureArms(report, [
      (
        name: '$label single',
        textureId: single.id,
        fill: (i) => front.fill(_seed + i),
        show: (_) => single.show(0),
      ),
      if (slots case final slots?)
        (
          name: '$label double',
          textureId: slots.id,
          fill: (i) => slot(i).fill(_seed + i),
          show: (i) => slots.show(i & 1),
        ),
      (
        name: '$label two textures',
        textureId: apart.first.id,
        fill: (i) => slot(i).fill(_seed + i),
        show: (i) {
          final texture = apart[i & 1];
          setState(() => _textureId = texture.id);
          texture.show(0);
        },
      ),
    ]);
    await _unregister([single, ?slots, ...apart]);
    report.writeln('video memory with two surfaces: ${_videoMemory(engine)}');
    back.free();
    front.free();
  }

  // ANGLE takes a client texture as it is only when it is renderable and
  // readable; otherwise it refuses it or reads through a copy of its own
  // (Flutter's pinned ANGLE, SwapChain11.cpp:251-257, 343-360).
  void _reportWhatAngleSees(StringBuffer report, GpuSurface surface) {
    final seen = surface.inspect();
    if (seen == null) {
      report.writeln('D3D11 could not open the shared handle');
      return;
    }
    const shaderResource = 0x8, renderTarget = 0x20, unordered = 0x80;
    const shared = 0x2, keyedMutex = 0x100, ntHandle = 0x800;
    String flags(int bits, Map<int, String> names) => [
      for (final MapEntry(key: flag, value: name) in names.entries)
        if (bits & flag != 0) name,
    ].join('|');
    final bind = flags(seen.bindFlags, {
      shaderResource: 'SHADER_RESOURCE',
      renderTarget: 'RENDER_TARGET',
      unordered: 'UNORDERED_ACCESS',
    });
    final misc = flags(seen.miscFlags, {
      shared: 'SHARED',
      keyedMutex: 'SHARED_KEYEDMUTEX',
      ntHandle: 'SHARED_NTHANDLE',
    });
    final direct = seen.bindFlags & renderTarget != 0 &&
        seen.bindFlags & shaderResource != 0;
    report
      ..writeln('D3D11 sees DXGI format ${seen.format}, bind $bind, '
          'misc $misc')
      ..writeln(direct
          ? 'renderable and readable: ANGLE needs no copy of its own '
              '(the format must still be its config\'s)'
          : 'not renderable or not readable: ANGLE refuses it or copies it');
  }

  /// Whether the screen shows exactly the bytes the GPU wrote, through a
  /// shared texture: against the surface's own bytes, read back — no RGBA
  /// surface stands in for a BGRA one, which iOS and macOS alone take.
  Future<bool> _checkScreen(
    StringBuffer report,
    GpuEngine engine, {
    required bool bgra,
  }) async {
    final shot = engine.surface(_shotSide, _shotSide, bgra: bgra);
    shot.fill(_seed);
    final written = shot.fingerprint();
    final texture = (await SharedTexture.register(shot))..show(0);
    final shown = await _screenShows(report, texture.id, written, bgra: bgra);
    await _unregister([texture]);
    shot.free();
    return shown;
  }

  /// Whether texture [textureId], shown one texel per pixel, puts exactly
  /// the bytes whose fingerprint is [written] on the screen. The screen is
  /// read as RGBA and put in the texture's order, BGRA when [bgra].
  Future<bool> _screenShows(
    StringBuffer report,
    int textureId,
    int written, {
    required bool bgra,
  }) async {
    final ratio = View.of(context).devicePixelRatio;
    await _show(textureId, _shotSide / ratio);
    final boundary =
        _boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: ratio);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    final size = '${image.width}×${image.height}';
    image.dispose();
    await _show(null, 0);
    if (bytes == null || size != '$_shotSide×$_shotSide') {
      report.writeln('screen: captured $size, not $_shotSide², not compared');
      return false;
    }
    final texels = bytes.buffer.asUint8List();
    if (bgra) {
      for (var at = 0; at < texels.length; at += 4) {
        final red = texels[at];
        texels[at] = texels[at + 2];
        texels[at + 2] = red;
      }
    }
    final seen = fingerprintBytes(texels);
    report.writeln('screen bytes ${_hex(seen)} vs GPU ${_hex(written)}: '
        '${seen == written ? 'MATCH' : 'MISMATCH'}');
    return seen == written;
  }

  Future<void> _unregister(List<SharedTexture> textures) async {
    for (final texture in textures) {
      texture.unregister();
    }
    await SchedulerBinding.instance.endOfFrame;
  }

  /// Fill → show → the frame that shows it, [_frames] times for each arm,
  /// its texture on screen: an arm's `fill` fills frame i and returns its
  /// submit-to-done time, its `show` hands it to Flutter. Before each
  /// block one frame more is shown, untimed, so the texture is on screen
  /// before the clock starts.
  ///
  /// 🚨THE ARMS TAKE TURNS, [_blockFrames] frames at a time, [_rounds]
  /// rounds — never one arm's frames and then the next's (card
  /// two-registered-textures-triple-the-fill-latency, 보드/인프라
  /// 2026-11-19). The GPU this app wakes runs at its top clock and then
  /// lets it fall under so light a load: RTX 4080, P0 2535 MHz for the
  /// first 3-4 s, then P3/P5 at 640-1140 MHz (nvidia-smi every 250 ms).
  /// Arms measured one after another read that fall, not themselves: the
  /// fill of 「two textures」, always last, came out at three times
  /// 「single」's, always first (0.45 → 1.6 ms on 2026-11-06), and the
  /// same arms in turns came out within 7-12 % of each other, as did the
  /// engine alone with no frame (0.11 ms either way).
  Future<void> _measureArms(StringBuffer report, List<_Arm> arms) async {
    final timings = <FrameTiming>[];
    void collect(List<FrameTiming> batch) => timings.addAll(batch);
    SchedulerBinding.instance.addTimingsCallback(collect);
    final taken = [for (final _ in arms) _Taken()];
    for (var round = 0; round < _rounds; round++) {
      for (final (at, arm) in arms.indexed) {
        await _block(arm, taken[at]);
      }
    }
    // Timings arrive in batches; give the last one time to land.
    await Future<void>.delayed(const Duration(milliseconds: 1500));
    SchedulerBinding.instance.removeTimingsCallback(collect);
    await _show(null, 0);
    for (final (at, arm) in arms.indexed) {
      _reportArm(report, arm.name, taken[at], timings);
    }
  }

  /// [_blockFrames] frames of [arm], kept in [taken].
  Future<void> _block(_Arm arm, _Taken taken) async {
    arm.fill(-1);
    arm.show(-1);
    await _show(arm.textureId, 512);
    final from = Timeline.now;
    for (var i = 0; i < _blockFrames; i++) {
      final start = Timeline.now;
      taken.fills.add(arm.fill(i).inMicroseconds);
      taken.shownAt.add(Timeline.now);
      arm.show(i);
      await SchedulerBinding.instance.endOfFrame;
      taken.periods.add(Timeline.now - start);
    }
    taken.blocks.add((from: from, to: Timeline.now));
  }

  void _reportArm(
    StringBuffer report,
    String name,
    _Taken taken,
    List<FrameTiming> timings,
  ) {
    int rasterStart(FrameTiming t) =>
        t.timestampInMicroseconds(ui.FramePhase.rasterStart);
    // An arm's frames are those whose raster starts inside one of its
    // blocks; the frames that put a block's texture up are no arm's.
    final mine = [
      for (final t in timings)
        if (taken.blocks.any(
          (b) => rasterStart(t) >= b.from && rasterStart(t) < b.to,
        ))
          t,
    ];
    final raster = [for (final t in mine) t.rasterDuration.inMicroseconds];
    // The frame that shows a fill is the first whose raster STARTS after
    // it, because Flutter reads the texture while rastering; a raster
    // already running when the fill landed shows the one before.
    // Timeline.now and FrameTiming both read the monotonic clock; the
    // latency is trusted only if every match lands within a second.
    final latencies = <int>[];
    for (final shown in taken.shownAt) {
      for (final t in timings) {
        if (rasterStart(t) >= shown) {
          latencies.add(
            t.timestampInMicroseconds(ui.FramePhase.rasterFinish) - shown,
          );
          break;
        }
      }
    }
    final trusted = latencies.length == taken.shownAt.length &&
        latencies.every((us) => us < 1000000);
    report
      ..writeln('[$name] $_frames frames in $_rounds turns of $_blockFrames, '
          '${mine.length} timings')
      ..writeln('  fill submit→done   ${_stats(taken.fills)}')
      ..writeln('  fill→frame end     ${_stats(taken.periods)}')
      ..writeln('  raster             ${_stats(raster)}')
      ..writeln(trusted
          ? '  shown→raster done  ${_stats(latencies)}'
          : '  shown→raster done  clocks did not line up '
              '(${latencies.length}/${taken.shownAt.length} matched)');
  }

  @override
  Widget build(BuildContext context) {
    final id = _textureId;
    if (_over case final over?) {
      return ColoredBox(color: over);
    }
    return MaterialApp(
      home: Align(
        alignment: Alignment.topLeft,
        child: RepaintBoundary(
          key: _boundary,
          child: SizedBox.square(
            dimension: _textureSide,
            child: id == null
                ? null
                : Texture(textureId: id, filterQuality: FilterQuality.none),
          ),
        ),
      ),
    );
  }
}

String _hex(int value, {int digits = 8}) =>
    value.toUnsigned(digits * 4).toRadixString(16).padLeft(digits, '0');

String _mib(int bytes) => '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MiB';

/// The engine's video memory — which Android has no call to read.
String _videoMemory(GpuEngine engine) {
  final used = engine.videoMemory.used;
  return used == null ? 'not readable here' : _mib(used);
}

/// p50 / p95 / max, in milliseconds.
String _stats(List<int> micros) {
  if (micros.isEmpty) {
    return 'none';
  }
  final sorted = [...micros]..sort();
  String at(double q) =>
      (sorted[((sorted.length - 1) * q).round()] / 1000).toStringAsFixed(2);
  return 'p50 ${at(0.5)} · p95 ${at(0.95)} · max ${at(1)} ms';
}
