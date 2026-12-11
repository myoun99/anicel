import 'package:flutter/foundation.dart';

import '../models/timesheet_sheet_kind.dart';
import '../models/user_sheet_form.dart';
import 'sheet_form_file.dart';
import 'sheet_form_library_service.dart';

/// THE COMPANY PAPERS ON THIS DEVICE (I-197), as the app reads them: the
/// list, a paper kept — brought in, or fitted again — and one taken away.
///
/// The pictures and their index are [SheetFormLibraryService]'s. A cut that
/// prints on a paper carries its own copy (`CompanySheet`), so nothing done
/// here changes a sheet already printed on one.
class SheetFormLibrary extends ChangeNotifier {
  SheetFormLibrary({SheetFormLibraryService? service})
    : _service = service ?? SheetFormLibraryService();

  final SheetFormLibraryService _service;
  List<UserSheetForm> _forms = const [];
  bool _disposed = false;

  /// An id for a paper made on this device — what it is known by on every
  /// device its file reaches ([keep]): the moment it was made, as an export
  /// preset's and a project's are.
  static String mintPaperId() =>
      'paper-${DateTime.now().microsecondsSinceEpoch}';

  /// The papers, in the order they were brought.
  List<UserSheetForm> get forms => _forms;

  /// Reads the library — at the start, and again when a settings file put
  /// it back in place (`SettingsReader.sheetForms`).
  Future<void> load() async {
    final forms = await _service.loadIndex();
    if (_disposed) {
      return;
    }
    _forms = forms;
    notifyListeners();
  }

  /// Keeps [form]: in the place of the paper of its id where there is one
  /// — fitted again — and at the end where there is none. With a [picture]
  /// the paper is kept on it, under a name minted for it; without, on the
  /// picture the paper of its id was kept on.
  Future<UserSheetForm> keep(UserSheetForm form, {Uint8List? picture}) async {
    final before = _forms.where((kept) => kept.id == form.id).firstOrNull;
    final name = picture == null ? before?.picture : _service.mintPictureName();
    if (name == null) {
      throw ArgumentError.value(form.id, 'form', 'has no picture to keep');
    }
    if (picture != null) {
      await _service.writePicture(name, picture);
    }
    final kept = form.withPicture(name);
    final forms = [
      for (final paper in _forms)
        if (paper.id == form.id) kept else paper,
      if (before == null) kept,
    ];
    await _service.saveIndex(forms);
    if (before != null && before.picture != name) {
      await _service.deletePicture(before.picture);
    }
    _forms = forms;
    if (!_disposed) {
      notifyListeners();
    }
    return kept;
  }

  /// Takes the paper of [id] off this device, its picture with it.
  Future<void> remove(String id) async {
    final gone = _forms.where((paper) => paper.id == id).firstOrNull;
    if (gone == null) {
      return;
    }
    final forms = [
      for (final paper in _forms)
        if (paper.id != id) paper,
    ];
    await _service.saveIndex(forms);
    await _service.deletePicture(gone.picture);
    _forms = forms;
    if (!_disposed) {
      notifyListeners();
    }
  }

  /// [form] as a cut prints on it — on its picture by the file's path on
  /// this device: what a project carries a copy of when one of its cuts
  /// picks the paper (I-197-Q1, `MediaPool.carryPaper`).
  CompanySheet paperOf(UserSheetForm form) =>
      CompanySheet(form.withPicture(_service.picturePathOf(form.picture)));

  /// The picture [form] was kept on — null where it is gone.
  Future<Uint8List?> pictureOf(UserSheetForm form) =>
      _service.readPicture(form.picture);

  /// [form] as the file it leaves this device in (`.anisheet`) — null where
  /// its picture is gone.
  Future<SheetFormFile?> fileOf(UserSheetForm form) async {
    final picture = await pictureOf(form);
    return picture == null ? null : (form: form, picture: picture);
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
