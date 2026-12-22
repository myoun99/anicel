import 'dart:ffi';

import 'package:ffi/ffi.dart';

/// The app's window and Flutter's in it, as the runner makes them
/// (windows/runner/win32_window.cpp and Flutter's own name their classes),
/// in a test's process: composed as any window that is up, and seen by
/// nobody — cloaked before it is shown, and never the one in front.
///
/// Windows alone. Its thread is the test's: what the system asks of it is
/// answered while [answersFor] runs.
final class UnseenAppWindow {
  UnseenAppWindow._(this._window);

  /// One of 800 × 600 that is [white] where nothing is seen beneath it, as
  /// the app's is — which paints over what is —, or draws nothing.
  factory UnseenAppWindow.open({required bool white}) => using((arena) {
    Pointer<Utf16> named(String name) => name.toNativeUtf16(allocator: arena);
    final app = named('FLUTTER_RUNNER_WIN32_WINDOW');
    final flutters = named('FLUTTERVIEW');
    for (final (name, brush) in [(app, 0), (flutters, white ? 6 : 0)]) {
      _unregister(name, 0);
      final asked = arena<_WindowClass>()
        ..ref.answers = _user32.lookup('DefWindowProcW')
        ..ref.background = brush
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
    made(flutters, _child | _visible, window);
    return UnseenAppWindow._(window);
  });

  final int _window;

  /// Answers what is asked of its thread for as long as [time]: the
  /// compositor's print of it waits for that.
  Future<void> answersFor(Duration time) async {
    final asked = calloc<Uint8>(64);
    try {
      final spent = Stopwatch()..start();
      while (spent.elapsed < time) {
        while (_peek(asked, 0, 0, 0, 1) != 0) {
          _dispatch(asked);
        }
        await Future<void>.delayed(const Duration(milliseconds: 2));
      }
    } finally {
      calloc.free(asked);
    }
  }

  void close() => _destroy(_window);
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
