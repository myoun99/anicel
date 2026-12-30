import 'dart:typed_data';

import '../../core/progress_share.dart';
import '../../native/app_file.dart';

/// Bytes to be copied: how many, and what gives them — up to `size` of them
/// from `position` on, answering how many it gave.
typedef BytesToCopy = ({
  int length,
  int Function(Uint8List buffer, int position, int size) readInto,
});

/// [bytes] written on at the end of [out], [pieceBytes] at a time however
/// long they are — false where they end before their length.
///
/// What a project keeps as it is and what is taken out of it again go
/// through this one: a medium verbatim into the store, a pool file and a
/// sound out to the user.
bool copyOut(
  AppFile out,
  BytesToCopy bytes, {
  int pieceBytes = 512 * 1024,
  void Function(double fraction)? onCopied,
}) {
  final length = bytes.length;
  final buffer = Uint8List(pieceBytes);
  var at = 0;
  while (at < length) {
    final want = length - at < pieceBytes ? length - at : pieceBytes;
    final got = bytes.readInto(buffer, at, want);
    if (got <= 0) {
      return false;
    }
    out.writeFromSync(buffer, 0, got);
    at += got;
    onCopied?.call(doneShare(at, length));
  }
  return true;
}
