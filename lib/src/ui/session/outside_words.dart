import '../../native/os_clipboard.dart';
import '../../services/clipboard/copy_in_words.dart';
import '../../services/persistence/settings_file.dart';

/// The text another program put on the OS's clipboard, which may be a copy
/// of the app's in words ([readCopyInWords]) — someone's, out of a message.
///
/// 🗣️the-fx-system-grows-with-its-users-Q5 (유저 2026-12-29) = B: 「그 글을
/// 메신저나 메일로 보내고, 받은 사람은 복사해서 앱에 붙이면 끝이다」.
///
/// ⛔ONLY READING IT SAYS WHETHER IT IS ONE, AND ONLY A PASTE READS IT: the
/// iPad asks the person before an app may, Android tells them one did, and a
/// text copied elsewhere — a password — is none of the app's. So until then
/// it only [mayHold] one, and a hand that holds a copy of its own is not let
/// go of for it.
class OutsideWords {
  /// The clipboard's number this was let go at or read at last.
  int? _doneWith;

  /// Whether text was copied elsewhere after the app's last copy, and has not
  /// been read.
  bool get mayHold {
    final clipboard = OsClipboard.here;
    return clipboard.hasWords &&
        !clipboard.hasPicture &&
        clipboard.change != _doneWith &&
        clipboard.change != clipboard.ownChange;
  }

  /// The app took a copy of its own.
  void letGo() => _doneWith = OsClipboard.here.change;

  /// The copy the text on the clipboard holds, read once — null where it is
  /// none.
  Future<SettingsFile?> take() async {
    letGo();
    final text = await OsClipboard.here.readWords();
    return text == null ? null : readCopyInWords(text);
  }
}
