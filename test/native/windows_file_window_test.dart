import 'package:anicel/src/native/windows_file_window.dart';
import 'package:file_selector_platform_interface/file_selector_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';

/// [WindowsFileWindow]: how the app's kinds of file are told to Windows'
/// window. The window itself is `native/file_window`'s own tests'.
void main() {
  test('each kind of file is told by its name and its patterns, one after '
      'the other — one that takes every file shows every file', () {
    expect(
      WindowsFileWindow.filterWords(const [
        XTypeGroup(label: '그림', extensions: ['png', 'jpg']),
        XTypeGroup(extensions: ['anicel']),
        XTypeGroup(label: 'All'),
      ]),
      ['그림', '*.png;*.jpg', '', '*.anicel', 'All', '*.*'],
    );
  });

  test('a kind named in no word Windows knows is refused: it would show every '
      'file, unasked', () {
    expect(
      () => WindowsFileWindow.filterWords(const [
        XTypeGroup(label: 'Pictures', mimeTypes: ['image/png']),
      ]),
      throwsArgumentError,
    );
  });
}
