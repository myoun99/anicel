import 'dart:ffi';

import 'package:ffi/ffi.dart';

/// The app's window and Flutter's in it, as the runner makes them
/// (windows/runner/win32_window.cpp and Flutter's own name their classes),
/// in a test's process: composed as any window that is up, and seen by
/// nobody — cloaked before it is shown, and never the one in front.
///
/// Windows alone. Its thread is the test's: what the system asks of it
/// waits for [answers].
final class UnseenAppWindow {
  UnseenAppWindow._(this._window, this._onTop);

  /// One of 800 × 600 that draws nothing: what lies beneath it is seen —
  /// and nothing is what it puts up on top, as the engine we ship puts
  /// Flutter's pictures (its change 0010).
  factory UnseenAppWindow.open() => using((arena) {
    Pointer<Utf16> named(String name) => name.toNativeUtf16(allocator: arena);
    final app = named('FLUTTER_RUNNER_WIN32_WINDOW');
    final flutters = named('FLUTTERVIEW');
    for (final name in [app, flutters]) {
      _unregister(name, 0);
      final asked = arena<_WindowClass>()
        ..ref.answers = _user32.lookup('DefWindowProcW')
        ..ref.name = name;
      if (_register(asked) == 0) {
        throw StateError('no class of a window ${name.toDartString()}');
      }
    }
    int made(Pointer<Utf16> name, int style, int parent) {
      final window = _create(
        _noActivate | _toolWindow,
        name,
        name,
        style,
        0,
        0,
        800,
        600,
        parent,
        0,
        0,
        nullptr,
      );
      return window != 0
          ? window
          : (throw StateError('no window ${name.toDartString()}'));
    }

    final window = made(app, _popup, 0);
    final cloaked = arena<Int32>()..value = 1;
    if (_setAttribute(window, _cloak, cloaked, 4) != 0) {
      _destroy(window);
      throw StateError('a window that is not cloaked is not shown');
    }
    _show(window, _showNoActivate);
    final view = made(flutters, _child | _visible, window);
    return UnseenAppWindow._(window, _onTopOf(view));
  });

  final int _window;

  /// The compositor's device and its place on top of Flutter's window.
  final List<Pointer<_Com>> _onTop;

  static List<Pointer<_Com>> _onTopOf(int window) => using((arena) {
    final made = arena<Pointer<_Com>>();
    final asked = arena<Uint32>(4)
      ..[0] = 0xC37EA93A
      ..[1] = 0x450DE7AA
      ..[2] = 0x46976FB1
      ..[3] = 0xF30704CB;
    if (_compositor(nullptr, asked, made) != 0) {
      throw StateError('no compositor to ask');
    }
    final device = made.value;
    final create = device.ref.verbs[6]
        .cast<
          NativeFunction<
            Int32 Function(
              Pointer<_Com>,
              IntPtr,
              Int32,
              Pointer<Pointer<_Com>>,
            )
          >
        >()
        .asFunction<
          int Function(Pointer<_Com>, int, int, Pointer<Pointer<_Com>>)
        >();
    if (create(device, window, 1, made) != 0) {
      throw StateError('no place on top of the window');
    }
    return [made.value, device];
  });

  /// Answers what was asked of its thread so far: the compositor's print
  /// of it waits for that.
  void answers() => using((arena) {
    final asked = arena<Uint8>(64);
    while (_peek(asked, 0, 0, 0, 1) != 0) {
      _dispatch(asked);
    }
  });

  void close() {
    for (final object in _onTop) {
      object.ref.verbs[2]
          .cast<NativeFunction<Uint32 Function(Pointer<_Com>)>>()
          .asFunction<int Function(Pointer<_Com>)>()(object);
    }
    _destroy(_window);
  }
}

/// An object of the compositor's, by its table of verbs: the third lets go
/// of it, and an `IDCompositionDevice`'s seventh is `CreateTargetForHwnd`.
final class _Com extends Struct {
  external Pointer<Pointer<Void>> verbs;
}

const _noActivate = 0x08000000;
const _toolWindow = 0x00000080;
const _popup = 0x80000000;
const _child = 0x40000000;
const _visible = 0x10000000;
const _showNoActivate = 4;
const _cloak = 13;

/// `WNDCLASSW`.
final class _WindowClass extends Struct {
  @Uint32()
  external int style;
  external Pointer<Void> answers;
  @Int32()
  external int classBytes;
  @Int32()
  external int windowBytes;
  @IntPtr()
  external int instance;
  @IntPtr()
  external int icon;
  @IntPtr()
  external int cursor;
  @IntPtr()
  external int background;
  external Pointer<Utf16> menu;
  external Pointer<Utf16> name;
}

final _compositor = DynamicLibrary.open('dcomp.dll')
    .lookupFunction<
      Int32 Function(Pointer<Void>, Pointer<Uint32>, Pointer<Pointer<_Com>>),
      int Function(Pointer<Void>, Pointer<Uint32>, Pointer<Pointer<_Com>>)
    >('DCompositionCreateDevice2');

final _user32 = DynamicLibrary.open('user32.dll');

final _register = _user32
    .lookupFunction<
      Uint16 Function(Pointer<_WindowClass>),
      int Function(Pointer<_WindowClass>)
    >('RegisterClassW');

final _unregister = _user32
    .lookupFunction<
      Int32 Function(Pointer<Utf16>, IntPtr),
      int Function(Pointer<Utf16>, int)
    >('UnregisterClassW');

final _create = _user32
    .lookupFunction<
      IntPtr Function(
        Uint32,
        Pointer<Utf16>,
        Pointer<Utf16>,
        Uint32,
        Int32,
        Int32,
        Int32,
        Int32,
        IntPtr,
        IntPtr,
        IntPtr,
        Pointer<Void>,
      ),
      int Function(
        int,
        Pointer<Utf16>,
        Pointer<Utf16>,
        int,
        int,
        int,
        int,
        int,
        int,
        int,
        int,
        Pointer<Void>,
      )
    >('CreateWindowExW');

final _destroy = _user32
    .lookupFunction<Int32 Function(IntPtr), int Function(int)>('DestroyWindow');

final _show = _user32
    .lookupFunction<Int32 Function(IntPtr, Int32), int Function(int, int)>(
      'ShowWindow',
    );

final _peek = _user32
    .lookupFunction<
      Int32 Function(Pointer<Uint8>, IntPtr, Uint32, Uint32, Uint32),
      int Function(Pointer<Uint8>, int, int, int, int)
    >('PeekMessageW');

final _dispatch = _user32
    .lookupFunction<
      IntPtr Function(Pointer<Uint8>),
      int Function(Pointer<Uint8>)
    >('DispatchMessageW');

final _setAttribute = DynamicLibrary.open('dwmapi.dll')
    .lookupFunction<
      Int32 Function(IntPtr, Uint32, Pointer<Int32>, Uint32),
      int Function(int, int, Pointer<Int32>, int)
    >('DwmSetWindowAttribute');
