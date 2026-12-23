import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart'
    show ContainerLayer, Layer, TextureLayer;
import 'package:flutter/scheduler.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/app_gpu_settings.dart';
import 'package:anicel/src/native/beneath_the_window.dart';
import 'package:anicel/src/native/screen_texture.dart';
import 'package:anicel/src/ui/brush/brush_hand_settings_store.dart';
import 'package:anicel/src/ui/brush/brush_tool_state.dart';
import 'package:anicel/src/ui/brush/canvas_selection_commands.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/engine_screen_texture.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/playback/frame_picture_view.dart';

import 'a_canvas_standing_on_a_frame.dart';
import 'a_shown_surface.dart';
import 'panel_finders.dart' show visibleCanvasPoint;

/// The app whole, on one frame of a cut, and what the user sees of the
/// canvas's picture there, one after another ([seen]): the frame of the
/// app's that is up shows its texture — or, through the hole it laid, the
/// picture beneath the window as it is then ([BeneathTheWindow]).
///
/// ⚠️Each is up at once here, in the order it was handed over: how the two
/// compositors time it is a real window's to say.
class AppOnTheGlass {
  AppOnTheGlass._(this.tester, this._workspace);

  final WidgetTester tester;
  final EditorWorkspace _workspace;

  EditorSessionManager get session => _workspace.session;
  CanvasSelectionCommands get selection => _workspace.canvasSelectionCommands!;

  /// How much is drawn in each picture seen, one after another: its texels
  /// that are not the bare canvas's.
  final List<int> seen = [];

  /// How many of them were put up beneath the window.
  int putBeneath = 0;

  Uint8List? _bare;
  int _beneath = 0;
  bool _hole = false;

  /// Whether the frame up lays a hole over the canvas.
  bool get seesThrough => _hole;

  /// Mounts the app with the canvas seen [beneath] the window, or in the
  /// app's own frames, at rest on a blank drawing. Its engine's tools are
  /// open ([opensTheEnginesScreens]).
  static Future<AppOnTheGlass> open(
    WidgetTester tester, {
    required bool beneath,
    double devicePixelRatio = 1,
  }) async {
    // What a hand took up before, each brush remembers.
    final hand = File(
      BrushHandSettingsStore.defaultBrushHandSettingsFilePath(),
    );
    if (hand.existsSync()) {
      hand.deleteSync();
    }
    late final AppOnTheGlass app;
    BeneathTheWindow.debugOpen = (_) => (
      show: (picture, x, y) => app._shownBeneath(picture.read()),
      hide: () => app._shownBeneath(null),
      look: () => Future.value(true),
      free: () {},
    );
    final opener = debugOpenEngineScreen;
    debugOpenEngineScreen = (_, width, height) async {
      final surfaces = <int, GpuSurface>{};
      for (var turn = 0; turn < 3; turn += 1) {
        final id = shownScreens.length + 1;
        surfaces[id] = shownScreens[id] = shownSurfaceOf(width, height);
      }
      return ScreenTexture.debugInTurn(surfaces, done: Future.value);
    };
    final shows = debugLayerOfScreen;
    debugLayerOfScreen = TextureLayer.new;
    addTearDown(() {
      debugOpenEngineScreen = opener;
      debugLayerOfScreen = shows;
      BeneathTheWindow.debugForget();
      AppGpu.debugReset();
    });

    // At 1 a texel is a logical pixel: every picture seen is read back whole.
    tester.view.devicePixelRatio = devicePixelRatio;
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.binding.setSurfaceSize(const Size(1600, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: HomePage(initialProject: createDefaultProject()),
      ),
    );
    await tester.pumpAndSettle();
    app = AppOnTheGlass._(
      tester,
      tester.widget<EditorWorkspace>(find.byType(EditorWorkspace)),
    );
    app.session.createDrawingAtCurrentFrame();
    await tester.pumpAndSettle();
    // The run's own settings are read as the app starts.
    AppGpu.settings.value = AppGpuSettings(beneathTheWindow: beneath);
    await app.inRealTime(10);
    app._watches();
    await app.frames(1);
    return app;
  }

  BrushToolState get tool => _workspace.brushTool!.value;
  set tool(BrushToolState taken) => _workspace.brushTool!.value = taken;

  void _shownBeneath(Uint8List? picture) {
    _beneath = picture == null ? 0 : _inkOf(picture);
    putBeneath += picture == null ? 0 : 1;
    if (_hole) {
      seen.add(_beneath);
    }
  }

  /// Every frame of the app's from here on, whoever pumps it.
  void _watches() => SchedulerBinding.instance.addPostFrameCallback((_) {
    if (find.byType(FramePictureView).evaluate().isEmpty) {
      return;
    }
    final texture = _textureLaid();
    _hole = texture == null;
    seen.add(texture == null ? _beneath : _inkOf(texture));
    _watches();
  });

  /// The texture the canvas's picture laid in the frame just painted — null
  /// where it laid a hole.
  Uint8List? _textureLaid() {
    TextureLayer? within(Layer? layer) {
      for (var at = layer; at != null; at = at.nextSibling) {
        final found = switch (at) {
          final TextureLayer texture => texture,
          final ContainerLayer under => within(under.firstChild),
          _ => null,
        };
        if (found != null) {
          return found;
        }
      }
      return null;
    }

    final box = tester.renderObject(theFrameScreenIn(theFramesPicture()));
    final own = box.debugLayer!;
    return shownScreens[within(own.firstChild)?.textureId]?.read();
  }

  int _inkOf(Uint8List picture) {
    final bare = (_bare ??= picture).buffer.asUint32List();
    final shown = picture.buffer.asUint32List();
    if (shown.length != bare.length) {
      throw StateError('a picture of another size than the bare canvas\'s');
    }
    var ink = 0;
    for (var i = 0; i < shown.length; i += 1) {
      if (shown[i] != bare[i]) {
        ink += 1;
      }
    }
    return ink;
  }

  /// [count] frames of the app's, whether or not any is asked for.
  Future<void> frames(int count) async {
    for (var frame = 0; frame < count; frame += 1) {
      tester.binding.scheduleFrame();
      await tester.pump(const Duration(milliseconds: 16));
    }
  }

  /// [rounds] frames, real time gone by before each: the engine's own work
  /// is told.
  Future<void> inRealTime(int rounds) async {
    for (var round = 0; round < rounds; round += 1) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await frames(1);
    }
  }

  /// A pen put down [from] the canvas's middle and moved four times, down
  /// still: a frame after each where [eachSeen], and none at all where not.
  Future<TestGesture> aLine(
    Offset from, {
    Offset step = const Offset(24, 6),
    bool eachSeen = true,
  }) async {
    final pen = await tester.createGesture(kind: PointerDeviceKind.stylus);
    var time = const Duration(seconds: 1);
    await pen.down(visibleCanvasPoint(tester, offset: from), timeStamp: time);
    if (eachSeen) {
      await frames(1);
    }
    for (var move = 0; move < 4; move += 1) {
      time += const Duration(milliseconds: 16);
      await pen.moveBy(step, timeStamp: time);
      await tester.idle();
      if (eachSeen) {
        await frames(1);
      }
    }
    return pen;
  }
}
