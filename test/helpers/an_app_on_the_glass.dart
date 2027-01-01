import 'dart:typed_data';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart'
    show ContainerLayer, Layer, RenderBox, TextureLayer;
import 'package:flutter/scheduler.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/app_gpu_settings.dart';
import 'package:anicel/src/native/app_gpu_engine.dart' show appGpuEngine;
import 'package:anicel/src/native/beneath_the_window.dart';
import 'package:anicel/src/native/screen_texture.dart';
import 'package:anicel/src/services/persistence/versioned_settings_file.dart'
    show removeVersionedSettings;
import 'package:anicel/src/ui/brush/brush_hand_settings_store.dart';
import 'package:anicel/src/ui/brush/brush_tool_state.dart';
import 'package:anicel/src/ui/brush/canvas_selection_commands.dart';
import 'package:anicel/src/ui/canvas/picture_up_view.dart'
    show PictureUpViewScope;
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/engine_screen_texture.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/playback/frame_picture_view.dart';

import 'a_canvas_standing_on_a_frame.dart';
import 'a_shown_surface.dart';
import 'panel_finders.dart' show frameOneToOne, visibleCanvasPoint;
import 'settle_async.dart';

/// The app whole, on one frame of a cut, and what the user sees of the
/// canvas's picture there, one after another ([seen]): the frame of the
/// app's that is up shows its texture — or, through the hole it laid, the
/// picture beneath the window as it is then ([BeneathTheWindow]).
///
/// ⚠️Each is up at once here, in the order it was handed over: how the two
/// compositors time it is a real window's to say.
class AppOnTheGlass {
  AppOnTheGlass._(this.tester, this._workspace, {required bool forAPhoto})
    : _forAPhoto = forAPhoto;

  final WidgetTester tester;
  final EditorWorkspace _workspace;

  /// Whether it is photographed whole: no ink is counted then, and a picture
  /// beneath may be another panel's than the canvas's.
  final bool _forAPhoto;

  EditorSessionManager get session => _workspace.session;
  CanvasSelectionCommands get selection => _workspace.canvasSelectionCommands!;

  /// How much is drawn in each picture seen, one after another: its texels
  /// that are not the bare canvas's.
  final List<int> seen = [];

  /// How many of them were put up beneath the window.
  int putBeneath = 0;

  /// How many of those were another than the one seen there, put up where the
  /// app's last frame laid the hole they are seen through: seen by no frame of
  /// the app's, whatever that has drawn over the one before.
  int putUnderTheHole = 0;

  /// How many frames the app's screens drew since it was opened.
  static int framesDrawn = 0;

  /// What the GPU is through with a frame drawn from here on by — null, at
  /// once.
  static Future<void>? throughWithIt;

  /// How often the engine sent work to the GPU for each of those, since the
  /// one before was read: its own read, which takes along what is not sent
  /// yet, is the last.
  final List<int> submitsOfEach = [];
  int _submitted = 0;

  /// The picture beneath the window as it is, where it is and how wide —
  /// null till one is seen there.
  ({Uint8List pixels, PlaceBeneath place, int width})? beneathNow;

  Uint8List? _bare;
  int _beneath = 0;
  bool _hole = false;

  /// Whether the frame up lays a hole over the canvas.
  bool get seesThrough => _hole;

  /// Mounts the app with the canvas seen [beneath] the window, or in the
  /// app's own frames, at rest on a blank drawing. Its engine's tools are
  /// open ([opensTheEnginesScreens]).
  ///
  /// [forAPhoto], its screens are drawn as pictures, which a [photo] of the
  /// window has: what is [seen] is not told then.
  ///
  /// 🚨Else the camera's view is off. Its dim is in the canvas's picture
  /// where that is seen beneath the window, and the app's own to lay over it
  /// where not ([FramePictureView.overBeneath]): ink told off the pictures
  /// alone would be another by all the dim covers, whenever the one way takes
  /// the other's place. A [photo] has both.
  static Future<AppOnTheGlass> open(
    WidgetTester tester, {
    required bool beneath,
    double devicePixelRatio = 1,
    bool forAPhoto = false,
  }) async {
    // What a hand took up before, each brush remembers.
    await tester.runAsync(
      () => removeVersionedSettings(
        BrushHandSettingsStore.defaultBrushHandSettingsFilePath(),
      ),
    );
    // The screen beneath is kept past an app: one opened before is not this
    // one's.
    BeneathTheWindow.debugForget();
    framesDrawn = 0;
    throughWithIt = null;
    late final AppOnTheGlass app;
    BeneathTheWindow.debugOpen = (_) => (
      // Marked, it is looked at by the engine alone, and no ink is on it yet.
      show: (picture, place, {required marked}) {
        if (marked) {
          return;
        }
        final pixels = picture.read();
        final sent = _submits();
        app.submitsOfEach.add(sent - app._submitted);
        app._submitted = sent;
        app._shownBeneath(pixels, place, picture.width);
      },
      reads: (_, _) => Future.value(true),
      look: () => Future.value(true),
      over: () => null,
      free: () {},
    );
    final opener = debugOpenEngineScreen;
    debugOpenEngineScreen = (_, width, height) async {
      final surfaces = <int, GpuSurface>{};
      for (var turn = 0; turn < 3; turn += 1) {
        final id = shownScreens.length + 1;
        surfaces[id] = shownScreens[id] = shownSurfaceOf(width, height);
      }
      return ScreenTexture.debugInTurn(
        surfaces,
        done: () {
          framesDrawn += 1;
          return throughWithIt?.then((_) => null) ?? Future.value();
        },
      );
    };
    final shows = debugLayerOfScreen;
    debugLayerOfScreen = forAPhoto ? screenDrawnAsAPicture : TextureLayer.new;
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
      RepaintBoundary(
        key: _window,
        child: MaterialApp(
          home: HomePage(initialProject: createDefaultProject()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    app = AppOnTheGlass._(
      tester,
      tester.widget<EditorWorkspace>(find.byType(EditorWorkspace)),
      forAPhoto: forAPhoto,
    );
    // The artwork's pixels at their own size: smaller, a line that is only
    // moved covers more texels here and fewer there.
    frameOneToOne(app.session);
    app.session.createDrawingAtCurrentFrame();
    if (!forAPhoto) {
      app.session.cameraViewMode.toggle();
      expect(app.session.cameraViewMode.enabled.value, isFalse);
    }
    await tester.pumpAndSettle();
    // The run's own settings are read as the app starts.
    AppGpu.settings.value = AppGpuSettings(beneathTheWindow: beneath);
    // The brushes are read off the disk. Till they are in, the hand holds none
    // of them, and a brush made of that hand is no brush the library knows:
    // the workspace hands its first one instead, at its own size. ↩️A test
    // that took the hand as the app opened drew every brush as that one on a
    // busy machine (2027-01-01, a land's gate, red twice and green alone).
    expect(
      await settleAsync(tester, () => app.tool.presetId != null),
      isTrue,
      reason: 'LIVENESS: a brush comes to hand',
    );
    await app.inRealTime(10);
    if (!forAPhoto) {
      app._watches();
    }
    await app.frames(1);
    return app;
  }

  /// How often the app's engine has sent work to the GPU, all of it read back.
  static int _submits() {
    final told = appGpuEngine.unfinishedSubmits.trim().split('\n').last;
    return int.parse(RegExp(r'submit #(\d+) ').firstMatch(told)!.group(1)!);
  }

  static final _window = GlobalKey();

  /// The window as the compositor puts it together: what the app draws, and
  /// through what of it is seen through, the picture beneath it, through
  /// which nothing is — and which of its pixels Flutter drew half clear over
  /// that picture.
  Future<({Shot shot, Set<int> halfClear})> photo() async {
    final app = await shotOfBox(
      tester,
      tester.renderObject<RenderBox>(find.byKey(_window)),
    );
    final beneath = beneathNow;
    if (beneath == null) {
      return (shot: app, halfClear: <int>{});
    }
    final (:pixels, :place, width: across) = beneath;
    final photo = Uint8List.fromList(app.rgba);
    final halfClear = <int>{};
    for (var at = 0; at < photo.length; at += 4) {
      final through = 255 - photo[at + 3];
      final x = at ~/ 4 % app.width - place.x;
      final y = at ~/ 4 ~/ app.width - place.y;
      final under = (y * across + x) * 4;
      if (through == 0 ||
          x < 0 ||
          y < 0 ||
          x >= across ||
          under >= pixels.length) {
        continue;
      }
      if (through < 255) {
        halfClear.add(at ~/ 4);
      }
      expect(pixels[under + 3], 255, reason: 'black is seen there else');
      for (var channel = 0; channel < 4; channel += 1) {
        photo[at + channel] =
            (photo[at + channel] + pixels[under + channel] * through / 255)
                .round();
      }
    }
    return (shot: (rgba: photo, width: app.width), halfClear: halfClear);
  }

  BrushToolState get tool => _workspace.brushTool!.value;
  set tool(BrushToolState taken) => _workspace.brushTool!.value = taken;

  /// ⚠️Called as the app draws, in the middle of a pump too: it looks at the
  /// tree itself, never through [tester], which refuses to be asked anything
  /// while a pump it began is on its way.
  void _shownBeneath(Uint8List pixels, PlaceBeneath place, int width) {
    if (beneathNow case final before?
        when !listEquals(before.pixels, pixels) &&
            (PictureUpViewScope.togetherOf(
                  theFramesPicture().evaluate().first,
                )?.seenBeneath ??
                false)) {
      putUnderTheHole += 1;
    }
    beneathNow = (pixels: pixels, place: place, width: width);
    putBeneath += 1;
    if (_forAPhoto) {
      return;
    }
    _beneath = _inkOf(pixels);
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
          SeenThroughAHole(laid: final TextureLayer texture) => texture,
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

  /// How long the screen shows a frame, in the whole milliseconds a line
  /// seen beneath the window is taken on by (`_BrushEditStroke
  /// ._aBeatOfTheScreen`): a steadied line stands where the beats took it,
  /// and lands so — the two ways' ink is one where their beats are.
  static const Duration _aBeat = Duration(milliseconds: 17);

  /// [count] frames of the app's, whether or not any is asked for.
  Future<void> frames(int count) async {
    for (var frame = 0; frame < count; frame += 1) {
      tester.binding.scheduleFrame();
      await tester.pump(_aBeat);
    }
  }

  /// Waits till the canvas is seen beneath the window, where it was opened to
  /// be: the window is looked through first, as often as it takes — however
  /// many frames that is.
  Future<void> goesBeneath() async {
    expect(
      await settleAsync(
        tester,
        () => beneathNow != null,
        everyFrame: () => frames(1),
      ),
      isTrue,
      reason: 'LIVENESS: the canvas at rest goes beneath the window',
    );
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

/// Whether one of [inks] — [AppOnTheGlass.seen] — is less than one before it and one after.
bool goesAndComesBack(List<int> inks) {
  var most = 0;
  var least = 0;
  for (final ink in inks) {
    if (ink > least && least < most) {
      return true;
    }
    if (ink >= most) {
      most = least = ink;
    } else {
      least = ink;
    }
  }
  return false;
}
